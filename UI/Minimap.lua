local _, ns = ...

-- The minimap button (design: docs/superpowers/specs/2026-12-02-icon-and-minimap-button-design.md), built like
-- ForeverSettings' (UI.lua): a 31 pixel round button on the minimap's edge, the addon's icon at 20 pixels inside the
-- game's tracking ring.
--   Left-click opens or closes the hub (ns.Hub.Toggle, the same as /ns).
--   Left-drag moves it around the minimap's edge (radius: half the minimap's width plus 5).
--   The tooltip names NeedSense and its version, the group ("N in group, M inspected" or "Not in a group") and the
--   controls.
-- Saved data: NeedSenseDB.minimap = { angle = degrees, hidden = boolean }. What writes it: State() fills in a missing
-- or unreadable value (an angle that is not a finite number, a flag that is not a boolean) and keeps any readable one;
-- a drag writes angle; Toggle writes hidden.
-- Minimap, GameTooltip and GetCursorPosition are not confirmed in docs/forever-client-notes.md, so each is checked
-- before use: without Minimap there is no button (Toggle still saves the flag for later).
--
-- Build() -> the button (global NeedSenseMinimapButton), or nil without a minimap or saved data. Runs at PLAYER_LOGIN;
--   a second call returns the same button.
-- Toggle(): flips and saves hidden, shows or hides the button, prints one line. /ns minimap calls it.
-- State() -> NeedSenseDB.minimap with its values made readable, or nil before the saved data is loaded.
-- TooltipLines() -> the tooltip's lines, in order.
local Button = {}
ns.Minimap = Button

local L = {
  title = "NeedSense %s",
  solo = "Not in a group",
  group = "%d in group, %d inspected",
  hint = "Click: open or close. Drag: move.",
  hidden = "NeedSense: minimap button hidden (/ns minimap shows it again)",
  shown = "NeedSense: minimap button shown",
}

local NAME = "NeedSenseMinimapButton"
local ICON = "Interface/AddOns/NeedSense/Media/icon.tga"
local RING = "Interface/Minimap/MiniMap-TrackingBorder"
local DEFAULT_ANGLE = 245 -- lower left, 30 degrees clear of ForeverSettings' 215
local ATAN2 = math.atan2 or math.atan

local button

local function finite(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function Button.State()
  if type(NeedSenseDB) ~= "table" then return nil end
  local st = NeedSenseDB.minimap
  if type(st) ~= "table" then
    st = {}
    NeedSenseDB.minimap = st
  end
  if not finite(st.angle) then st.angle = DEFAULT_ANGLE end
  if type(st.hidden) ~= "boolean" then st.hidden = false end
  return st
end

local function place()
  local st = Button.State()
  if not (button and st and Minimap) then return end
  local angle = math.rad(st.angle)
  local radius = Minimap:GetWidth() / 2 + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function follow()
  local st = Button.State()
  if not (st and Minimap and GetCursorPosition) then return end
  local mx, my = Minimap:GetCenter()
  local cx, cy = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  if not (mx and my and cx and cy and scale and scale > 0) then return end
  local angle = math.deg(ATAN2(cy / scale - my, cx / scale - mx))
  if finite(angle) then st.angle = angle end
  place()
end

function Button.TooltipLines()
  local lines = { L.title:format(ns.Addon.Version()) }
  if IsInGroup and IsInGroup() then
    local members, inspected = 0, 0
    for guid in pairs(ns.Roster.Members()) do
      members = members + 1
      local entry = ns.Inspect.Get(guid)
      if entry and entry.complete then inspected = inspected + 1 end
    end
    lines[#lines + 1] = L.group:format(members, inspected)
  else
    lines[#lines + 1] = L.solo
  end
  lines[#lines + 1] = L.hint
  return lines
end

local function showTooltip(self)
  if not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  for _, line in ipairs(Button.TooltipLines()) do GameTooltip:AddLine(line) end
  GameTooltip:Show()
end

local function hideTooltip()
  if GameTooltip then GameTooltip:Hide() end
end

function Button.Build()
  if button then return button end
  local st = Button.State()
  if not (st and Minimap) then return nil end
  button = CreateFrame("Button", NAME, Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER")
  local ring = button:CreateTexture(nil, "OVERLAY")
  ring:SetTexture(RING)
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT")
  button:RegisterForClicks("LeftButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnClick", function()
    if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
  end)
  button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", follow) end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", showTooltip)
  button:SetScript("OnLeave", hideTooltip)
  place()
  if st.hidden then button:Hide() end
  return button
end

function Button.Toggle()
  local st = Button.State()
  if not st then return end
  st.hidden = not st.hidden
  Button.Build()
  if button then
    if st.hidden then button:Hide() else button:Show() end
  end
  print(st.hidden and L.hidden or L.shown)
end

ns.Addon.On("PLAYER_LOGIN", function() Button.Build() end)
