local addonName, ns = ...

-- The addon's event bus and lifecycle (R54: plain frames, no Ace3).
-- One hidden frame registers each event the first time a handler wants it.
local Addon = {}
ns.Addon = Addon

local handlers = {} -- event -> { fn, ... } in registration order
local frame = CreateFrame("Frame")
frame:Hide()

-- Each handler runs in its own pcall: an error goes to the client's error
-- handler and never stops the handlers after it.
frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  local n = #list -- handlers added during dispatch run from the next event on
  for i = 1, n do
    local ok, err = pcall(list[i], ...)
    if not ok then geterrorhandler()(err) end
  end
end)

-- On(event, fn) -> bool. fn(...) receives the event's arguments without the event
-- name. Never raises (P47): returns false when the client rejects the event name
-- (nothing is recorded, so a later On for it can retry) and remembers the name for
-- Rejected(); true once the event is registered.
local rejected = {} -- [event] = true: the client refused to register it

function Addon.On(event, fn)
  local list = handlers[event]
  if not list then
    -- register first: if the client rejects the event, nothing is recorded
    if not pcall(frame.RegisterEvent, frame, event) then
      rejected[event] = true
      return false
    end
    rejected[event] = nil
    list = {}
    handlers[event] = list
  end
  list[#list + 1] = fn
  return true
end

-- Rejected() -> { name, ... }: the event names this client refused, sorted, once each.
function Addon.Rejected()
  local out = {}
  for event in pairs(rejected) do out[#out + 1] = event end
  table.sort(out)
  return out
end

-- Readable(v) -> bool: v is a string NeedSense may index. During a boss fight
-- the client hands addons party chat (text, sender name, GUID) as secret
-- values: type() still says "string", but indexing one raises (run 2). Checked
-- with issecretvalue when the client has it, else by indexing it once (a
-- method call, the operation that raised in run 2).
local function indexOnce(v) return v:byte(1) end

function Addon.Readable(v)
  if type(v) ~= "string" then return false end
  if type(issecretvalue) == "function" and issecretvalue(v) then return false end
  return (pcall(indexOnce, v))
end

-- The small icons (Media/icons, 32 by 32; made by tools/make-icon.js), as full texture paths.
local ICON_DIR = "Interface/AddOns/NeedSense/Media/icons/"
ns.ICONS = {}
for _, key in ipairs({ "die", "group", "test", "hide", "info", "loot", "post", "copy" }) do
  ns.ICONS[key] = ICON_DIR .. key .. ".tga"
end

-- ns.Print(text, iconKey): one local chat line, "<icon> NeedSense <text>". iconKey is a
-- key of ns.ICONS (default "die"). A leading "NeedSense: ", "NeedSense " or "[NeedSense] "
-- (a verdict line's tag; final review 8) on `text` is dropped, so the name is not said twice.
function ns.Print(text, iconKey)
  text = tostring(text):gsub("^%[NeedSense%] ", ""):gsub("^NeedSense:? ", "")
  print("|T" .. ns.ICONS[iconKey or "die"] .. ":14|t |cff9a9cffNeedSense|r " .. text)
end

-- The TOC's ## Version, or "dev" when the client offers no metadata API.
function Addon.Version()
  local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  if not getMetadata then return "dev" end
  return getMetadata(addonName, "Version") or "dev"
end

-- Copies onto `target` each key of `saved` that `target` already has with the
-- same Lua type. Tables are never copied as values: when both sides are tables
-- the caller merges them (one level only, P15).
local function copyKnownScalars(target, saved)
  for key, value in pairs(saved) do
    local default = target[key]
    if default ~= nil and type(default) ~= "table" and type(value) == type(default) then
      target[key] = value
    end
  end
end

-- Saved settings overlay ns.Defaults: only keys Defaults already has, with the
-- same Lua type. A saved table never replaces a default table: it is merged
-- one level deep by the same rule (P15), since SavedVariables outlive versions.
local function overlaySettings(settings)
  copyKnownScalars(ns.Defaults, settings)
  for key, value in pairs(settings) do
    local default = ns.Defaults[key]
    if type(default) == "table" and type(value) == "table" then
      copyKnownScalars(default, value)
    end
  end
end

Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  if type(NeedSenseDB.settings) ~= "table" then NeedSenseDB.settings = {} end
  overlaySettings(NeedSenseDB.settings)
end)
