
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

local function get_afk_message(name)
  return afk_players[name] or ""
end

local function send_afk_message(recipient_name, afk_name, message, greeting)
  local recipient = core.get_player_by_name(recipient_name)
  if not recipient then return end

  local afk_player = core.get_player_by_name(afk_name)
  local source_language = "en"

  if afk_player and jc_translate then
    source_language = jc_translate.get_language(afk_player)
  end

  local target_language = jc_translate and jc_translate.get_language(recipient) or "en"

  local standard_message

  if greeting then
    standard_message = S("Hello, @1! @2 is away from the keyboard right now. This is an automated message.", recipient_name, afk_name)
  else
    standard_message = S("I am away from the keyboard right now. This is an automated message.")
  end

  if message == "" then
    core.chat_send_player(recipient_name, greeting and standard_message or core.colorize("#FFFF00", afk_name .. ": ") .. standard_message)
    return
  end

  if source_language == target_language or not jc_translate then
    local output = standard_message .. " " .. message
    core.chat_send_player(recipient_name, greeting and output or core.colorize("#FFFF00", afk_name .. ": ") .. output)
    return
  end

  jc_translate.translate(message, source_language, target_language, function(result)
    if not core.get_player_by_name(recipient_name) then return end

    local output = standard_message .. " " .. (result or message)
    core.chat_send_player(recipient_name, greeting and output or core.colorize("#FFFF00", afk_name .. ": ") .. output)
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
      afk_players[name] = message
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

    for afk_name, message in pairs(afk_players) do
      if afk_name ~= joining_name then
        send_afk_message(joining_name, afk_name, message, true)
      end
    end
  end)
end)

-- Handle AFK mentions from the jc_translate chat handler.
function jc_translate.handle_afk_chat(name, message)
  local now = core.get_gametime()

  for afk_name, afk_message in pairs(afk_players) do
    if afk_name ~= name and contains_player_name(message, afk_name) then
      local last_reply = mention_cooldowns[afk_name]

      if last_reply == nil or now - last_reply >= COOLDOWN then
        mention_cooldowns[afk_name] = now

        for _, player in ipairs(core.get_connected_players()) do
          local recipient_name = player:get_player_name()

          if recipient_name ~= afk_name then
            send_afk_message(recipient_name, afk_name, afk_message, false)
          end
        end
      end
    end
  end
end
