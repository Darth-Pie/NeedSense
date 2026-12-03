local _, ns = ...

-- The settings writer (design 6.4): the only runtime writer of NeedSenseDB.settings.
-- The load-time overlay in Game/Addon.lua is the only reader of the saved table.
--
-- Set(key, value) -> bool. Writes NeedSenseDB.settings[key] and ns.Defaults[key]
--   (the live value everything reads). false, writing nothing, for a key
--   ns.Defaults lacks or a value of another type than its default (a table
--   default is never written: those merge at load, P15). `announce` also has
--   election side effects, done by Announce.SetAnnounce (BYE or HELLO).
-- Get(key) -> the live value (ns.Defaults[key]), nil for an unknown key.
-- OnChange(fn): fn(key, value) after every Set that wrote, each under pcall (LootShare
--   follows `announce`: on asks for the recap, off drops its requests).
local Settings = {}
ns.Settings = Settings

local listeners = {}

function Settings.OnChange(fn) listeners[#listeners + 1] = fn end

function Settings.Get(key)
  if key == nil then return nil end
  return ns.Defaults[key]
end

function Settings.Set(key, value)
  if key == nil then return false end
  local default = ns.Defaults[key]
  if default == nil or type(default) == "table" or type(value) ~= type(default) then return false end
  if key == "announce" then
    -- BYE must leave while announcing is still on (P31), HELLO after it is on:
    -- Announce owns that order and flips the live flag itself.
    ns.Announce.SetAnnounce(value)
  end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  if type(NeedSenseDB.settings) ~= "table" then NeedSenseDB.settings = {} end
  NeedSenseDB.settings[key] = value
  ns.Defaults[key] = value
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn, key, value)
    if not ok then geterrorhandler()(err) end
  end
  return true
end
