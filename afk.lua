
-- afk.lua
local S = core.get_translator(core.get_current_modname())
local storage = core.get_mod_storage()

local COOLDOWN = 60
local afk_players = core.deserialize(storage:get_string("afk_players"))
if type(afk_players) ~= "table" then afk_players = {} end
local mention_cooldowns = {}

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

local function send_afk_message(recipient_name, afk_name, message, source_language, greeting)
  local delay = math.random(3, 5)
  core.after(delay, function()
    local recipient = core.get_player_by_name(recipient_name)
    if not recipient then return end

    local target_language = jc_translate.get_language(recipient)
    local standard_message

    if greeting then
      standard_message = S("Hello, @1! I am away from the keyboard right now. This is an automated message.", recipient_name)
    else
      standard_message = recipient_name .. ": " .. S("I am away from the keyboard right now. This is an automated message.")
    end

    local function send_output(output)
      local prefix = jc_translate.get_chat_prefix and jc_translate.get_chat_prefix(afk_name) or ""
      local prefix_text = jc_translate.get_chat_prefix_text and jc_translate.get_chat_prefix_text(afk_name) or ""
      core.log("action", "AFK Message: " .. prefix_text .. "<" .. afk_name .. "> " .. output)
      core.chat_send_player(recipient_name, prefix .. "<" .. afk_name .. "> " .. output)
    end

    if message == "" then
      send_output(standard_message)
      return
    end

    if source_language == target_language or not jc_translate.is_enabled(recipient) then
      send_output(standard_message .. " " .. message)
      return
    end

    jc_translate.translate(message, source_language, target_language, function(result)
      if not core.get_player_by_name(recipient_name) then return end
      send_output(standard_message .. " " .. (result or message))
    end)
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

-- Notify newly joined players about everyone currently AFK.
core.register_on_joinplayer(function(player)
  local joining_name = player:get_player_name()

  core.after(1, function()
    if not core.get_player_by_name(joining_name) then return end

    for afk_name in pairs(afk_players) do
      if afk_name ~= joining_name then
        local message, source_language = get_afk_data(afk_name)
        send_afk_message(joining_name, afk_name, message, source_language, true)
      end
    end
  end)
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

        for _, player in ipairs(core.get_connected_players()) do
          local recipient_name = player:get_player_name()

          if recipient_name ~= afk_name then
            send_afk_message(recipient_name, afk_name, afk_message, source_language, false)
          end
        end
      end
    end
  end
end
