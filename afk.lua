-- afk.lua
local S = core.get_translator(core.get_current_modname())
local storage = core.get_mod_storage()

local function clean_message(message)
  return (message or ""):gsub("[\r\n]+", " "):gsub("%s+", " "):trim()
end

local COOLDOWN = 60
local afk_players = {}
local mention_cooldowns = {}

-- Clear AFK statuses after a server restart.
storage:set_string("afk_players", core.serialize(afk_players))

local function save_players()
  storage:set_string("afk_players", core.serialize(afk_players))
end

local function get_afk_data(name)
  local entry = afk_players[name]

  -- Migrate entries saved by the previous string-only format.
  if type(entry) == "string" then
    entry = {message = entry, language = "en"}
    afk_players[name] = entry
    save_players()
  end

  if type(entry) ~= "table" then
    return "", "en"
  end

  return entry.message or "", entry.language or "en"
end

local function contains_player_name(message, player_name)
  local lower_message = message:lower()
  local lower_name = player_name:lower()
  local start_pos = 1

  while true do
    local first, last = lower_message:find(lower_name, start_pos, true)

    if not first then
      return false
    end

    local before = first > 1 and lower_message:sub(first - 1, first - 1) or ""
    local after = lower_message:sub(last + 1, last + 1)

    if not before:match("[%w_]") and not after:match("[%w_]") then
      return true
    end

    start_pos = last + 1
  end
end

local function send_afk_message(afk_name, message, source_language, greeting_name)
  local delay = math.random(3, 5)

  core.after(delay, function()
    local recipients = {}
    local languages_needed = {}

    for _, player in ipairs(core.get_connected_players()) do
      local recipient_name = player:get_player_name()
      local target_language = jc_translate.get_language(player)
      local translations_enabled = jc_translate.is_enabled(player)

      recipients[recipient_name] = {
        language = target_language,
        translations_enabled = translations_enabled,
      }

      if message ~= "" and translations_enabled and target_language ~= source_language then
        languages_needed[target_language] = true
      end
    end

    local function send_output(recipient_name, custom_message)
      local recipient = core.get_player_by_name(recipient_name)
      if not recipient then return end

      local standard_message

      if greeting_name then
        standard_message = S("Hello, @1! I am away from the keyboard right now. This is an automated message.", greeting_name)
      else
        standard_message = recipient_name .. ": " .. S("I am away from the keyboard right now. This is an automated message.")
      end

      local output = clean_message(standard_message)

      if custom_message ~= "" then
        custom_message = clean_message(custom_message)
        output = output .. " " .. custom_message
      end

      local prefix = jc_translate.get_chat_prefix and jc_translate.get_chat_prefix(afk_name) or ""
      local prefix_text = jc_translate.get_chat_prefix_text and jc_translate.get_chat_prefix_text(afk_name) or ""

      core.log("action", "AFK Message: " .. prefix_text .. "<" .. afk_name .. "> " .. output)
      core.chat_send_player(recipient_name, prefix .. "<" .. afk_name .. "> " .. output)
    end

    -- Send the original message to recipients who don't need translation.
    for recipient_name, recipient in pairs(recipients) do
      if message == "" or not recipient.translations_enabled or recipient.language == source_language then
        send_output(recipient_name, message)
      end
    end

    -- Translate once for each target language.
    for target_language in pairs(languages_needed) do
      jc_translate.translate(message, source_language, target_language, function(result)
        local translated_message = result or message

        if not result then
          core.log("warning", "[jc_translate] AFK translation failed: " .. source_language .. " -> " .. target_language)
        end

        for recipient_name, recipient in pairs(recipients) do
          if recipient.translations_enabled and recipient.language == target_language then
            send_output(recipient_name, translated_message)
          end
        end
      end)
    end
  end)
end

core.register_chatcommand("afk", {
  params = "on [message] | off",
  description = S("Enable or disable AFK status."),
  func = function(name, param)
    param = (param or ""):trim()

    local command, message = param:match("^(%S+)%s*(.*)$")

    if command == "on" then
      message = (message or ""):trim()
      local player = core.get_player_by_name(name)
      local language = player and jc_translate.get_language(player) or "en"
      afk_players[name] = {message = message, language = language}
      save_players()
      mention_cooldowns[name] = nil

      return true, S("Your AFK status is now enabled.")

    elseif command == "off" and (message or ""):trim() == "" then
      afk_players[name] = nil
      mention_cooldowns[name] = nil
      save_players()

      return true, S("Your AFK status is now disabled.")
    end

    return false, S("Usage: /afk on [message] | /afk off")
  end,
})

-- Notify all connected players when someone joins, greeting the joining player by name.
core.register_on_joinplayer(function(player)
  local joining_name = player:get_player_name()

  core.after(1, function()
    if not core.get_player_by_name(joining_name) then return end

    for afk_name in pairs(afk_players) do
      local message, source_language = get_afk_data(afk_name)
      send_afk_message(afk_name, message, source_language, joining_name)
    end
  end)
end)

-- Automatically disable AFK status when a player disconnects.
core.register_on_leaveplayer(function(player)
  local name = player:get_player_name()

  if afk_players[name] then
    afk_players[name] = nil
    mention_cooldowns[name] = nil
    save_players()
  end
end)

-- Handle AFK mentions from the jc_translate chat handler.
function jc_translate.handle_afk_chat(name, message)
  local now = core.get_gametime()

  for afk_name in pairs(afk_players) do
    if afk_name ~= name and contains_player_name(message, afk_name) then
      local last_reply = mention_cooldowns[afk_name]

      if last_reply == nil or now - last_reply >= COOLDOWN then
        mention_cooldowns[afk_name] = now
        local afk_message, source_language = get_afk_data(afk_name)

        send_afk_message(afk_name, afk_message, source_language)
      end
    end
  end
end