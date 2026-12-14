local _, ns = ...

-- The minimap button (from the icon and minimap button design of 2026-12-02), built like
-- ForeverSettings' (UI.lua): a 31 pixel round button on the minimap's edge, the addon's icon at 20 pixels inside the
-- game's tracking ring.
--   Left-click opens or closes the hub (ns.Hub.Toggle, the same as /ns).
--   Right-click opens a menu (design 6.1, "Right-click menu"): the hub's pages, a test prompt, the player's loot spec
--   in a group, the chat settings, hide and help.
--   Left-drag moves it around the minimap's edge (radius: half the minimap's width plus 5).
--   The tooltip names NeedSense and its version, the group ("N in group, M inspected" or "Not in a group"), in a group
--   "Rolling for: <the player's spec>" (a declared spec, else the guess: the talent spec, or the candidates joined by "/"
--   and ended with "?"), and the controls.
-- Saved data: NeedSenseDB.minimap = { angle = degrees, hidden = boolean }. What writes it: State() fills in a missing
-- or unreadable value (an angle that is not a finite number, a flag that is not a boolean) and keeps any readable one;
-- a drag writes angle; Toggle writes hidden.
-- Minimap, GameTooltip and GetCursorPosition are not confirmed in docs/forever-client-notes.md, so each is checked
-- before use: without Minimap there is no button (Toggle still saves the flag for later).
--
-- Build() -> the button (global NeedSenseMinimapButton), or nil without a minimap or saved data. Runs at PLAYER_LOGIN;
--   a second call returns the same button.
-- Toggle(): flips and saves hidden, shows or hides the button, prints one line (ns.Print). /ns minimap calls it.
-- State() -> NeedSenseDB.minimap with its values made readable, or nil before the saved data is loaded.
-- TooltipLines() -> the tooltip's lines, in order.
-- MenuItems() -> the right-click menu's items for skin.menu, in the design's order. The "You roll for" section (a
--   title, an "Auto (<guess>)" radio, the guess from talents even while a spec is picked, and one radio per spec of
--   the player's class) is there only in a group where the player's class is known. Settings rows are checks over
--   ns.Settings (announce, recapBossNotice, recapLeaveNotice, reputation, and theme: "auto" when ticked, "own" when not).
-- OpenMenu() -> the menu (skin.menu), or nil without a button. Picking a row acts as
--   the design's table says: pages through ns.Hub.Show, "Test an item" through ChatFrame_OpenChat("/ns test ") (else the
--   usage line), specs through ns.GroupPage.Pick, settings through ns.Settings.Set, hide through Toggle.
local Button = {}
ns.Minimap = Button

local L = {
  title = "NeedSense %s",
  solo = "Not in a group",
  group = "%d in group, %d inspected",
  hint = "Click: open or close. Drag: move.",
  rightClick = "Right-click: menu",
  rolling = "Rolling for: %s",
  hidden = "minimap button hidden (/ns minimap shows it again)",
  shown = "minimap button shown",
  -- the menu
  menuGroup = "Group",
  menuLoot = "Loot recap",
  menuTest = "Test an item\226\128\166", -- "Test an item" and an ellipsis
  menuTestHint = "shift-click",
  menuRoll = "You roll for",
  menuAuto = "Auto",
  menuAutoGuess = "Auto (%s)",
  menuAnnounce = "Post advice in group chat",
  menuBoss = "Boss loot notice",
  menuLeave = "Leaving-instance notice",
  menuRep = "Track Need rolls",
  menuTheme = "Match ElvUI or EllesmereUI",
  themeReload = "type /reload to see the change",
  menuHide = "Hide minimap button",
  menuAbout = "About and help",
  testChat = "/ns test ",
  usageTest = "Usage: /ns test <shift-click an item>",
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

local function shortOf(specId)
  local spec = specId and ns.Data.Specs[specId]
  return spec and spec.short or nil
end

-- The player's own spec guess from talents alone, a declaration aside (Players.TalentGuess), as the verdict lines
-- write it: the talent spec, or while the talents leave it open the candidates ("Ele/Enh?"). nil when NeedSense has
-- nothing to go on.
local function guessOf(guid)
  local talentSpec, roleUnclear, candidates = ns.Players.TalentGuess(guid)
  if talentSpec then return shortOf(talentSpec) end
  local shorts = {}
  for _, id in ipairs(roleUnclear and candidates or {}) do shorts[#shorts + 1] = shortOf(id) end
  if #shorts > 0 then return table.concat(shorts, "/") .. "?" end
end

-- guid, player (ns.Players.Build) for the player in a group; nil outside a group or while the class is unknown.
local function playerNow()
  if not (IsInGroup and IsInGroup() and UnitGUID) then return nil end
  local guid = UnitGUID("player")
  local player = guid and ns.Players.Build(guid)
  if player then return guid, player end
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
    local guid, player = playerNow()
    if player then
      local declared = player.lootSpecSource ~= "talents"
      local spec = declared and shortOf(player.lootSpec) or guessOf(guid)
      lines[#lines + 1] = L.rolling:format(spec or L.menuAuto)
    end
  else
    lines[#lines + 1] = L.solo
  end
  lines[#lines + 1] = L.hint
  lines[#lines + 1] = L.rightClick
  return lines
end

local function showTooltip(self)
  local tip = ns.skin.tooltip(self, "ANCHOR_LEFT")
  if not tip then return end
  for _, line in ipairs(Button.TooltipLines()) do tip:AddLine(line) end
  tip:Show()
end

-- The menu ---------------------------------------------------------------------------------------------------------

local SETTINGS = { announce = true, recapBossNotice = true, recapLeaveNotice = true, reputation = true } -- the menu's check values

function Button.MenuItems()
  local icons = ns.ICONS
  local items = {
    { label = L.title:format(ns.Addon.Version()), kind = "title", icon = icons.die },
    { label = L.menuGroup, value = "group", icon = icons.group },
    { label = L.menuLoot, value = "loot", icon = icons.loot },
    { label = L.menuTest, value = "test", icon = icons.test, hint = L.menuTestHint },
  }
  local guid, player = playerNow()
  if player then
    local declared, source = ns.Roster.Declaration(guid)
    items[#items + 1] = { label = L.menuRoll, kind = "title" }
    local guess = guessOf(guid)
    items[#items + 1] = { label = guess and L.menuAutoGuess:format(guess) or L.menuAuto, value = ns.GroupPage.AUTO,
      kind = "radio", checked = declared == nil }
    local specs = ns.GroupPage.MenuItems(player.class)
    for i = 2, #specs do
      items[#items + 1] = { label = specs[i].label, value = specs[i].value, kind = "radio",
        checked = declared == specs[i].value }
    end
  end
  items[#items + 1] = { label = L.menuAnnounce, value = "announce", kind = "check", checked = ns.Settings.Get("announce") }
  items[#items + 1] = { label = L.menuBoss, value = "recapBossNotice", kind = "check",
    checked = ns.Settings.Get("recapBossNotice") }
  items[#items + 1] = { label = L.menuLeave, value = "recapLeaveNotice", kind = "check",
    checked = ns.Settings.Get("recapLeaveNotice") }
  items[#items + 1] = { label = L.menuRep, value = "reputation", kind = "check",
    checked = ns.Settings.Get("reputation") }
  items[#items + 1] = { label = L.menuTheme, value = "theme", kind = "check", checked = ns.Settings.Get("theme") ~= "own" }
  items[#items + 1] = { label = L.menuHide, value = "hide", icon = icons.hide }
  items[#items + 1] = { label = L.menuAbout, value = "about", icon = icons.info }
  return items
end

local function showPage(name)
  if ns.Hub and ns.Hub.Show then ns.Hub.Show(name) end
end

local function pick(guid, value)
  if SETTINGS[value] then
    ns.Settings.Set(value, not ns.Settings.Get(value))
  elseif value == "theme" then
    ns.Settings.Set("theme", ns.Settings.Get("theme") == "own" and "auto" or "own")
    ns.Print(L.themeReload, "info")
  elseif value == "group" then
    showPage("Group")
  elseif value == "loot" then
    showPage("Loot")
  elseif value == "about" then
    showPage("About")
  elseif value == "hide" then
    Button.Toggle()
  elseif value == "test" then
    if type(ChatFrame_OpenChat) == "function" then ChatFrame_OpenChat(L.testChat) else ns.Print(L.usageTest, "test") end
  elseif guid then
    ns.GroupPage.Pick(guid, value) -- the Auto row's value or a spec ID
  end
end

function Button.OpenMenu()
  if not button then return nil end
  ns.skin.hideTooltip()
  local guid = UnitGUID and UnitGUID("player") -- the player drawn now, whatever the roster does while the menu is open
  return ns.skin.menu(button, Button.MenuItems(), function(value) pick(guid, value) end)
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
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnClick", function(_, mouseButton)
    if mouseButton == "RightButton" then
      Button.OpenMenu()
    elseif ns.Hub and ns.Hub.Toggle then
      ns.Hub.Toggle()
    end
  end)
  button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", follow) end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", showTooltip)
  button:SetScript("OnLeave", ns.skin.hideTooltip)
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
  ns.Print(st.hidden and L.hidden or L.shown, "hide")
end

ns.Addon.On("PLAYER_LOGIN", function()
  ns.Theme.Start(ns.Settings.Get("theme"))
  Button.Build()
end)
