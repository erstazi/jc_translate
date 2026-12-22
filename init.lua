-- init.lua
local modname = core.get_current_modname()
local S = core.get_translator(core.get_current_modname())
local modpath = core.get_modpath(core.get_current_modname())
local http = core.request_http_api and core.request_http_api()
local ESC = core.formspec_escape
local mod_version = modname .. "/1.0.4"
local storage = core.get_mod_storage()

jc_translate = {}

----------------------------------------------------------------
-- Check if HTTP is available for the mod
----------------------------------------------------------------
if not http then
  core.log("error", "[" .. modname .. "] HTTP API is not available.")
  core.log("error", "[" .. modname .. "] Add " .. modname .. " to secure.http_mods in you minetest.conf.")
  return
end

----------------------------------------------------------------
-- Your LibreTranslate API URL
----------------------------------------------------------------
local API_URL = core.settings:get("jc_translate.api_url")
if not API_URL or API_URL == "" then
  core.log("error", "[" .. modname .. "] jc_translate.api_url is not configured.")
end

----------------------------------------------------------------
-- Your LibreTranslate API KEY
----------------------------------------------------------------
local API_KEY = core.settings:get("jc_translate.api_key")
if not API_KEY or API_KEY == "" then
  core.log("error", "[" .. modname .. "] jc_translate.api_key is not configured.")
end

----------------------------------------------------------------
-- Your Timeout for the API
----------------------------------------------------------------
local HTTP_TIMEOUT = tonumber(core.settings:get("jc_translate.timeout")) or 10

----------------------------------------------------------------
-- Supported languages
----------------------------------------------------------------
local LANGUAGES = {
  en = "English",
  es = "Spanish",
  pt = "Portuguese",
  fr = "French",
  de = "German",
  pl = "Polish",
  tr = "Turkish",
  zh = "Chinese",
  vi = "Vietnamese",
  ru = "Russian",
  uk = "Ukrainian",
  nl = "Dutch",
  ko = "Korean",
  -- ar = "Arabic",
  hu = "Hungarian",
}

----------------------------------------------------------------
-- Short hand for languages
----------------------------------------------------------------
local LANGUAGE_ORDER = {
  "en",
  "es",
  "pt",
  "fr",
  "de",
  "pl",
  "tr",
  "zh",
  "vi",
  "ru",
  "uk",
  "nl",
  "ko",
  -- "ar",
  "hu",
}

----------------------------------------------------------------
-- Helper function for normalizing lang
----------------------------------------------------------------
local function normalize_language(lang)
  if not lang or lang == "" then
    return "en"
  end

  lang = lang:gsub("_", "-")
  lang = lang:lower()
  if lang == "zh"
    or lang == "zh-cn"
    or lang == "zh-hans"
    or lang == "zh-hans-cn" then
    return "zh"
  end

  if lang == "pt"
    or lang == "pt-br"
    or lang == "pt-pt" then
    return "pt"
  end

  local base = lang:match("^([a-z][a-z])")
  if base and LANGUAGES[base] then
    return base
  end

  return "en"
end

----------------------------------------------------------------
-- Detect the player's language from Luanti/Minetest
----------------------------------------------------------------
local function get_detected_language(name)
  local info = core.get_player_information(name)
  if not info then
    return "en"
  end

  return normalize_language(info.lang_code)
end

----------------------------------------------------------------
-- Get player's desired language
----------------------------------------------------------------
local function get_player_language(player)
  local meta = player:get_meta()
  local selected = meta:get_string("jc_translate:language")
  if selected ~= "" and LANGUAGES[selected] then
    return selected
  end

  return get_detected_language(player:get_player_name())
end

----------------------------------------------------------------
-- Get players with languages
----------------------------------------------------------------
local function get_players_with_languages()
  local players = {}

  for _, player in ipairs(core.get_connected_players()) do
    local player_name = player:get_player_name()
    local meta = player:get_meta()
    local language = meta:get_string("jc_translate:language")

    if language ~= "" then
      local enabled = meta:get_string("jc_translate:enabled")

      if enabled == "yes" then
        enabled = S("ON")
      else
        enabled = S("OFF")
      end

      players[#players + 1] = {
        name = player_name,
        language = language,
        enabled = enabled,
      }
    end
  end

  table.sort(players, function(a, b)
    return a.name:lower() < b.name:lower()
  end)

  return players
end

----------------------------------------------------------------
-- Save th player's desired language
----------------------------------------------------------------
local function save_player_language(player, language)
  local meta = player:get_meta()
  meta:set_string("jc_translate:language", language)
end

----------------------------------------------------------------
-- Check to see if the translations are enabled
----------------------------------------------------------------
local function get_translations_enabled(player)
  local meta = player:get_meta()
  local value = meta:get_string("jc_translate:enabled")

  -- Default is enabled.
  if value == "" then
    meta:set_string("jc_translate:enabled", "yes")
    return true
  end

  -- Migrate old values.
  if value == "true" then
    meta:set_string("jc_translate:enabled", "yes")
    return true
  elseif value == "false" then
    meta:set_string("jc_translate:enabled", "no")
    return false
  end

  return value == "yes"
end

----------------------------------------------------------------
-- Save whether the translation service is enabled for player
----------------------------------------------------------------
local function save_translations_enabled(player, enabled)
  local meta = player:get_meta()

  if enabled then
    meta:set_string("jc_translate:enabled", "yes")
  else
    meta:set_string("jc_translate:enabled", "no")
  end
end

----------------------------------------------------------------
-- Get information about player's language
----------------------------------------------------------------
local function get_player_language_info(player)
  local name = player:get_player_name()
  local info = core.get_player_information(name)

  local lang_code = "en"

  if info and info.lang_code and info.lang_code ~= "" then
    lang_code = info.lang_code
  end

  local detected_language = normalize_language(lang_code)
  local translator_language = get_player_language(player)

  local detected_name = LANGUAGES[detected_language]
  local translator_name = LANGUAGES[translator_language]

  local matches = detected_language == translator_language

  return {
    lang_code = lang_code,
    detected_language = detected_language,
    detected_name = detected_name,
    translator_language = translator_language,
    translator_name = translator_name,
    matches = matches,
    translations_enabled = get_translations_enabled(player),
  }
end

----------------------------------------------------------------
-- Get API language
----------------------------------------------------------------
local function get_api_language(language)
  if language == "zh" then
    return "zh-Hans"
  end

  return language
end

----------------------------------------------------------------
-- Show the formspec for the player
----------------------------------------------------------------
local function show_language_formspec(name)
  local player = core.get_player_by_name(name)
  if not player then
    return
  end

  local current = get_player_language(player)
  local translations_enabled = get_translations_enabled(player)

  local language_list = {}
  local current_index = 1

  for index, code in ipairs(LANGUAGE_ORDER) do
    table.insert(language_list, S(LANGUAGES[code]))

    if code == current then
      current_index = index
    end
  end

  local current_language = S(LANGUAGES[current] or current)

  local players_with_languages = get_players_with_languages()
  local player_rows = {}

  for _, player_data in ipairs(players_with_languages) do
    local player_data_language = ""

    if player_data.language ~= "" then
      player_data_language = " (" .. player_data.language .. ")"
    end

    player_rows[#player_rows + 1] = ESC(player_data.name .. player_data_language .. " - " .. player_data.enabled)
  end

  local formspec = table.concat({
    "formspec_version[6]",
    "size[13,8]",
    "label[0.5,0.4;" .. S("Your Current Language: @1.", core.colorize("#FFFF00", ESC(current_language))) .. "]",

    "label[0.5,1.1;" .. ESC(S("Choose Your Language:")) .. "]",
    "dropdown[0.5,1.4;6.5,0.8;language;" .. table.concat(language_list, ",") .. ";" .. current_index .. ";false]",
    "checkbox[0.5,2.7;enable;" .. ESC(S("Enable Translations?")) .. ";" .. (translations_enabled and "true" or "false") .. "]",

    "label[7.5,0.4;" .. ESC(S("Players with Languages")) .. "]",
    "textlist[7.5,0.8;5,5.2;players;" .. table.concat(player_rows, ",") .. ";0;false]",

    "button_exit[0.5,6.8;3,1;cancel;" .. ESC(S("Cancel")) .. "]",
    "button_exit[4,6.8;3,1;save;" .. ESC(S("Save")) .. "]",
  })

  core.show_formspec(name, "jc_translate:language", formspec )
end

----------------------------------------------------------------
-- Command /lang for player
----------------------------------------------------------------
core.register_chatcommand("lang", {
  params = "",
  description = S("Choose Your Language"),
  func = function(name, param)
    show_language_formspec(name)
    return true
  end,
})

----------------------------------------------------------------
-- Command /setlang for server administrators
----------------------------------------------------------------
core.register_chatcommand("setlang", {
  params = "<player> <language>",
  description = S("Set a player's translation language"),
  privs = {server = true},

  func = function(name, param)
    local target_name, language = param:match("^(%S+)%s+(%S+)$")

    if not target_name or not language then
      return false, S("Usage: /setlang <player> <language>")
    end

    language = language:lower()

    if not LANGUAGES[language] then
      local available = table.concat(LANGUAGE_ORDER, ", ")
      return false, S("Invalid language. Available languages: @1", available)
    end

    local player = core.get_player_by_name(target_name)

    if player then
      -- Player is online: update metadata immediately.
      save_player_language(player, language)
    else
      -- Player is offline: save an override for their next join.
      storage:set_string("offline_language:" .. target_name, language)
    end

    core.log("action", "[" .. modname .. "] " .. name .. " set " .. target_name .. "'s translation language to " .. language )

    return true, S( "Set @1's translation language to @2.", target_name, S(LANGUAGES[language]) )
  end,
})

----------------------------------------------------------------
-- Receive fields from formspec
----------------------------------------------------------------
local pending_translations_enabled = {}

core.register_on_player_receive_fields(function(player, formname, fields)
  if formname ~= "jc_translate:language" then
    return
  end

  local name = player:get_player_name()

  if fields.enable then
    pending_translations_enabled[name] = fields.enable
    core.log("action", "[" .. modname .. "] CHECKBOX: " .. name .. " fields.enable = " .. tostring(fields.enable))
    return
  end

  if fields.cancel then
    pending_translations_enabled[name] = nil
    return
  end

  if not fields.save then
    return
  end

  core.log("action", "[" .. modname .. "] SAVE: " .. name .. " pending enable = " .. tostring(pending_translations_enabled[name]))

  local selected_name = fields.language

  if not selected_name or selected_name == "" then
    core.chat_send_player(name, S("Invalid language selection."))
    return
  end

  local selected_code

  for _, code in ipairs(LANGUAGE_ORDER) do
    if S(LANGUAGES[code]) == selected_name then
      selected_code = code
      break
    end
  end

  if not selected_code then
    core.chat_send_player(name, S("Invalid language selection."))
    return
  end

  local checkbox_value = pending_translations_enabled[name]

  if checkbox_value == nil then
    checkbox_value = get_translations_enabled(player) and "true" or "false"
  end

  local translations_enabled = checkbox_value == "true"

  core.log("action", "[" .. modname .. "] SAVE: " .. name .. " checkbox_value = " .. tostring(checkbox_value) .. ", translations_enabled = " .. tostring(translations_enabled))

  save_player_language(player, selected_code)
  save_translations_enabled(player, translations_enabled)

  local stored_value = player:get_meta():get_string("jc_translate:enabled")

  core.log("action", "[" .. modname .. "] SAVE: " .. name .. " stored jc_translate:enabled = " .. tostring(stored_value))

  pending_translations_enabled[name] = nil

  if translations_enabled then
    core.chat_send_player(name, S("Translation language set to @1.", S(LANGUAGES[selected_code])))
    core.chat_send_player(name, S("Translations are enabled."))
  else
    core.chat_send_player(name, S("Translations are disabled."))
  end
end)

----------------------------------------------------------------
-- Handle when the player joins and set by default their
-- preferred language from Luanti/Minetest
----------------------------------------------------------------
core.register_on_joinplayer(function(player)
  local name = player:get_player_name()
  local meta = player:get_meta()

  -- Apply an administrator's offline language change.
  local offline_language = storage:get_string("offline_language:" .. name)

  if offline_language ~= "" and LANGUAGES[offline_language] then
    save_player_language(player, offline_language)
    storage:set_string("offline_language:" .. name, "")

    core.log("action", "[" .. modname .. "] Applied offline language change for " .. name .. ": " .. offline_language )
  end

  local stored = meta:get_string("jc_translate:language")

  if stored == "" then
    local detected = get_detected_language(name)

    save_player_language(player, detected)

    core.log("action", "[" .. modname .. "] " .. name .. " detected language: " .. detected )
  else
    stored = normalize_language(stored)
    save_player_language(player, stored)

    core.log("action", "[" .. modname .. "] " .. name .. " stored language: " .. stored )
  end

  local language_info = get_player_language_info(player)

  for _, staff in ipairs(core.get_connected_players()) do
    local staff_name = staff:get_player_name()

    if core.check_player_privs(staff_name, {ban = true}) then
      local client_language

      if language_info.detected_name then
        client_language = language_info.detected_name .. " (" .. language_info.lang_code .. ")"
      else
        client_language = language_info.lang_code
      end

      local translator_language

      if language_info.translator_name then
        translator_language = language_info.translator_name .. " (" .. language_info.translator_language .. ")"
      else
        translator_language = language_info.translator_language
      end

      local match_text

      if language_info.matches then
        match_text = S("YES")
      else
        match_text = S("NO")
      end

      local translation_status

      if language_info.translations_enabled then
        translation_status = S("YES")
      else
        translation_status = S("NO")
      end

      core.chat_send_player(
        staff_name,
        core.colorize(
          "#FFFFFF",
          S(
            "*** LANGUAGE: @1 is using @2. Translator language: @3. Matches client language: @4. Translations enabled: @5.",
            core.colorize("#00FF00", name),
            core.colorize("#FFFF00", client_language),
            core.colorize("#FFFF00", translator_language),
            core.colorize("#FFFF00", match_text),
            core.colorize("#FFFF00", translation_status)
          )
        )
      )
    end
  end
end)

----------------------------------------------------------------
-- Chat prefix text from ranks mod
----------------------------------------------------------------
local function get_chat_prefix_text(name)
  if core.get_modpath("ranks") and type(ranks) == "table" and ranks.get_rank and ranks.get_def then
    local rank = ranks.get_rank(name)
    if rank then
      local def = ranks.get_def(rank)
      if def and def.prefix_text then
        return def.prefix_text .. " "
      end
    end
  end
  return ""
end

----------------------------------------------------------------
-- Color code the chat prefix from the chat prefix text
----------------------------------------------------------------
local function get_chat_prefix(name)
  if core.get_modpath("ranks") and type(ranks) == "table" and ranks.get_rank and ranks.get_def then
    local rank = ranks.get_rank(name)
    if rank then
      local def = ranks.get_def(rank)
      if def and def.prefix and def.colour then
        local colour
        if type(def.colour) == "table" and core.rgba then
          colour = core.rgba(
            def.colour.r,
            def.colour.g,
            def.colour.b,
            def.colour.a
          )
        elseif type(def.colour) == "string" then
          colour = def.colour
        else
          colour = "#ffffff"
        end
        return core.colorize(colour, def.prefix) .. " "
      end
    end
  end

  return ""
end

-- Expose chat prefix for AFK messages.
jc_translate.get_chat_prefix = get_chat_prefix

----------------------------------------------------------------
-- Escape any XML/HTML entered in from chat
----------------------------------------------------------------
local function escape_html(text)
  text = text:gsub("&", "&amp;")
  text = text:gsub("<", "&lt;")
  text = text:gsub(">", "&gt;")
  text = text:gsub('"', "&quot;")
  text = text:gsub("'", "&#39;")

  return text
end


----------------------------------------------------------------
-- Protect URLs, usernames, and /commands from translation
----------------------------------------------------------------
local function protect_urls_and_usernames(text)
  text = escape_html(text)

  -- Protect URLs first.
  text = text:gsub(
    "https?://[%w%-%._~:/%?#%[%]@!$&'()*+,;=%%]+",
    function(url)
      return '<span translate="no">' .. url .. '</span>'
    end
  )

  -- Protect server commands.
  text = text:gsub(
    "(/[%w_%-]+)",
    function(command)
      return '<span translate="no">' .. command .. '</span>'
    end
  )

  local names = {}

  for _, player in ipairs(core.get_connected_players()) do
    local name = player:get_player_name()

    if name ~= "" then
      table.insert(names, name)
    end
  end

  table.sort(names, function(a, b)
    return #a > #b
  end)

  for _, name in ipairs(names) do
    local escaped_name = escape_html(name)

    escaped_name = escaped_name:gsub(
      "([%%%^%$%(%)%.%[%]%*%+%-%?])",
      "%%%1"
    )

    -- Protect the username and punctuation immediately following it.
    text = text:gsub(
      "(" .. escaped_name .. ")([,%.!%?:;]?)",
      function(username, punctuation)
        return '<span translate="no">'
          .. username
          .. punctuation
          .. '</span>'
      end
    )
  end

  return text
end

----------------------------------------------------------------
-- Remove the <span translate="no">blah</span> whe it comes back
----------------------------------------------------------------
local function remove_translate_no_spans(text)
  text = text:gsub('<span%s+translate%s*=%s*"no"%s*>(.-)</span>', "%1" )
  text = text .. " "

  return text
end

----------------------------------------------------------------
-- Translate the text (the meat of it)
----------------------------------------------------------------
--[[
local function translate_text(text, source_language, target_language, callback)
  if source_language == target_language then
    callback(text)
    return
  end

  local protected_text = protect_urls_and_usernames(text)

  if not API_KEY or API_KEY == "" then
    callback(nil, "API key is not configured")
    return
  end

  local source = get_api_language(source_language)
  local target = get_api_language(target_language)

  local request_data = core.write_json({
    q = protected_text,
    source = source,
    target = target,
    format = "html",
    api_key = API_KEY,
  })

  http.fetch({
    url = API_URL,
    method = "POST",
    data = request_data,
    timeout = HTTP_TIMEOUT,
    extra_headers = {
      "Content-Type: application/json",
      "Accept: application/json",
    },
    user_agent = mod_version,
  }, function(result)

    if not result.succeeded then
      callback(nil, "HTTP request failed")
      return
    end

    if result.code ~= 200 then
      callback(nil, "HTTP " .. tostring(result.code))
      return
    end

    local data = core.parse_json(result.data)

    if not data or not data.translatedText then
      callback(nil, "Invalid LibreTranslate response")
      return
    end

    local restored = remove_translate_no_spans(data.translatedText)

    callback(restored)
  end)
end
]]

local function translate_text(text, source_language, target_language, callback)
  if source_language ~= "auto" and source_language == target_language then
    callback(text)
    return
  end

  local protected_text = protect_urls_and_usernames(text)

  if not API_KEY or API_KEY == "" then
    callback(nil, "API key is not configured")
    return
  end

  local source = source_language == "auto" and "auto" or get_api_language(source_language)

  local target = get_api_language(target_language)

  local request_data = core.write_json({
    q = protected_text,
    source = source,
    target = target,
    format = "html",
    api_key = API_KEY,
  })

  http.fetch({
    url = API_URL,
    method = "POST",
    data = request_data,
    timeout = HTTP_TIMEOUT,
    extra_headers = {
      "Content-Type: application/json",
      "Accept: application/json",
    },
    user_agent = mod_version,
  }, function(result)

    if not result.succeeded then
      callback(nil, "HTTP request failed")
      return
    end

    if result.code ~= 200 then
      callback(nil, "HTTP " .. tostring(result.code))
      return
    end

    local data = core.parse_json(result.data)

    if not data or not data.translatedText then
      callback(nil, "Invalid LibreTranslate response")
      return
    end

    local restored = remove_translate_no_spans(data.translatedText)

    callback(restored)
  end)
end

local function detect_language(text, callback)
  if not API_KEY or API_KEY == "" then
    callback(nil, "API key is not configured")
    return
  end

  local protected_text = protect_urls_and_usernames(text)

  local request_data = core.write_json({
    q = protected_text,
    api_key = API_KEY,
  })

  http.fetch({
    url = API_URL:gsub("/translate$", "/detect"),
    method = "POST",
    data = request_data,
    timeout = HTTP_TIMEOUT,
    extra_headers = {
      "Content-Type: application/json",
      "Accept: application/json",
    },
    user_agent = mod_version,
  }, function(result)
    if not result.succeeded then
      callback(nil, "HTTP request failed")
      return
    end

    if result.code ~= 200 then
      callback(nil, "HTTP " .. tostring(result.code))
      return
    end

    local data = core.parse_json(result.data)

    if type(data) ~= "table" or not data[1] then
      callback(nil, "Invalid LibreTranslate response")
      return
    end

    local detected = data[1]

    if not detected.language then
      callback(nil, "No language detected")
      return
    end

    callback( normalize_language(detected.language), nil, tonumber(detected.confidence) or 0 )
  end)
end

function jc_translate.detect_language(text, callback)
  detect_language(text, callback)
end

function jc_translate.translate(text, source_language, target_language, callback)
  translate_text(text, source_language, target_language, callback)
end

function jc_translate.get_language(player)
  return get_player_language(player)
end

function jc_translate.is_enabled(player)
  return get_translations_enabled(player)
end

----------------------------------------------------------------
-- Handle the chat messages
----------------------------------------------------------------
core.register_on_chat_message(function(name, message)
  local sender = core.get_player_by_name(name)

  if not sender then
    return true
  end

  local source_language = get_player_language(sender)

  local players = core.get_connected_players()

  local recipients = {}

  local languages_needed = {}

  for _, player in ipairs(players) do
    local recipient_name = player:get_player_name()
    local target_language = get_player_language(player)
    local translations_enabled = get_translations_enabled(player)

    recipients[recipient_name] = {
      language = target_language,
      translations_enabled = translations_enabled,
    }

    if translations_enabled then
      languages_needed[target_language] = true
    end
  end

  local prefix = get_chat_prefix(name)
  local prefix_text = get_chat_prefix_text(name)

  -- Log the original message exactly as typed.
  core.log("action", "CHAT: " .. prefix_text .. "<" .. name .. "> " .. message)

  -- Check for AFK player mentions.
  if jc_translate.handle_afk_chat then
    jc_translate.handle_afk_chat(name, message)
  end

  -- Send the original message immediately to players
  -- who have translations disabled.
  for recipient_name, recipient in pairs(recipients) do
    if not recipient.translations_enabled then
      core.chat_send_player(recipient_name, prefix .. "<" .. name .. "> " .. message )
    elseif recipient.language == source_language then
      -- Same language does not require translation.
      core.chat_send_player(recipient_name, prefix .. "<" .. name .. "> " .. message )
    end
  end

  -- Translate once per required target language.
  for target_language in pairs(languages_needed) do
    if target_language ~= source_language then

      translate_text(
        message,
        source_language,
        target_language,
        function(result)

          local output = result or message

          if not result then
            core.log("warning", "[" .. modname .. "] Translation failed: " .. source_language .. " -> " .. target_language )
          end

          -- Send this translation immediately to everyone
          -- who has translations enabled and uses this language.
          for recipient_name, recipient in pairs(recipients) do
            if recipient.translations_enabled and recipient.language == target_language then
              core.chat_send_player(recipient_name, prefix .. "<" .. name .. "> " .. output)
            end
          end
        end
      )
    end
  end

  return true
end)

----------------------------------------------------------------
-- Swap out the /msg from Luanti/Minetest with our
-- own implementation so we can translate messages too
----------------------------------------------------------------
local original_msg_command = core.registered_chatcommands["msg"]

if original_msg_command then
  core.unregister_chatcommand("msg")
end

core.register_chatcommand("msg", {
  params = "<player> <message>",
  description = S("Send a private message"),
  privs = {shout = true},
  func = function(name, param)
    local sendto, message = param:match("^(%S+)%s(.+)$")

    if not sendto then
      return false, S("Invalid usage, see /help msg.")
    end

    local sender = core.get_player_by_name(name)
    local recipient = core.get_player_by_name(sendto)

    if not sender then
      return false, S("Player not found.")
    end

    if not recipient then
      return false, S("The player @1 is not online.", sendto)
    end

    local source_language = get_player_language(sender)
    local target_language = get_player_language(recipient)
    local translations_enabled = get_translations_enabled(recipient)

    -- Add the original PM to chat history.
    if chat_history and chat_history.add_message then
      chat_history.add_message(name, sendto, message)
    end

    -- Play the mailbox chime for the recipient.
    if core.get_modpath("chat_history") then
      core.sound_play("mailbox_chime", {to_player = sendto, gain = 0.5, loop = false})
    end

    -- Log the original PM exactly as sent.
    core.log("action", "PM from " .. name .. " to " .. sendto .. ": " .. message)

    -- If the recipient has translations disabled, send the original.
    if not translations_enabled then
      core.chat_send_player(sendto, "DM from " .. name .. ": " .. message)
      core.chat_send_player(name, "DM to " .. sendto .. ": " .. message)

      return true, S("Message sent.")
    end

    -- Same language does not need translation.
    if source_language == target_language then
      core.chat_send_player(sendto, "DM from " .. name .. ": " .. message)
      core.chat_send_player(name, "DM to " .. sendto .. ": " .. message)

      return true, S("Message sent.")
    end

    -- Translate the PM for the recipient.
    translate_text(
      message,
      source_language,
      target_language,
      function(result)

        local output = result or message

        if not result then
          core.log("warning", "[" .. modname .. "] PM translation failed: " .. source_language .. " -> " .. target_language)
        end

        core.chat_send_player(sendto, "DM from " .. name .. ": " .. output)
        core.chat_send_player(name, "DM to " .. sendto .. ": " .. message)
      end
    )

    return true, S("Message sent.")
  end,
})

----------------------------------------------------------------
-- Use /say to say something without
-- translation directly in chat
----------------------------------------------------------------
core.register_chatcommand("say", {
  params = "<message>",
  description = S("Say something without translation"),
  privs = {shout = true},

  func = function(name, param)
    if param == "" then
      return false, S("Invalid usage, see /help say.")
    end

    local prefix = get_chat_prefix(name)
    local prefix_text = get_chat_prefix_text(name)

    -- Log the original message exactly as sent.
    core.log("action", "SAY: " .. prefix_text .. "<" .. name .. ">: " .. param)

    -- Send exactly what the player typed to everyone.
    core.chat_send_all(prefix .. "<" .. name .. "> " .. param)

    return true
  end,
})

----------------------------------------------------------------
-- Use /cmsg to message something without
-- translation directly in direct message
----------------------------------------------------------------
core.register_chatcommand("cmsg", {
  params = "<player> <message>",
  description = S("Send a private message without translation"),
  privs = {shout = true},

  func = function(name, param)
    local sendto, message = param:match("^(%S+)%s(.+)$")

    if not sendto then
      return false, S("Invalid usage, see /help cmsg.")
    end

    local sender = core.get_player_by_name(name)
    local recipient = core.get_player_by_name(sendto)

    if not sender then
      return false, S("Player not found.")
    end

    if not recipient then
      return false, S("The player @1 is not online.", sendto)
    end

    -- Log the original PM exactly as sent.
    core.log("action", "cmsg from " .. name .. " to " .. sendto .. ": " .. message)

    -- Send exactly what the player typed. No translation.
    core.chat_send_player(sendto, "PM from " .. name .. ": " .. message)

    return true, S("Message sent.")
  end,
})

dofile(core.get_modpath(modname) .. "/afk.lua")
