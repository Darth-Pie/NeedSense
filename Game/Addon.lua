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

-- fn(...) receives the event's arguments without the event name.
function Addon.On(event, fn)
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    frame:RegisterEvent(event)
  end
  list[#list + 1] = fn
end

-- The TOC's ## Version, or "dev" when the client offers no metadata API.
function Addon.Version()
  local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  if not getMetadata then return "dev" end
  return getMetadata(addonName, "Version") or "dev"
end

-- Saved settings overlay ns.Defaults: only keys Defaults already has, and only
-- when the saved value has the same Lua type.
local function overlaySettings(settings)
  for key, value in pairs(settings) do
    local default = ns.Defaults[key]
    if default ~= nil and type(value) == type(default) then
      ns.Defaults[key] = value
    end
  end
end

Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  NeedSenseDB = NeedSenseDB or {}
  NeedSenseDB.settings = NeedSenseDB.settings or {}
  overlaySettings(NeedSenseDB.settings)
end)
