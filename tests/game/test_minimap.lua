local lu = require("luaunit")

TestMinimap = {}

local SELF, GROM = "G-self", "G-grom"
local DEFAULT_ANGLE = 245
local RADIUS = 140 / 2 + 5 -- the fake Minimap is 140 wide
local ICONS = "Interface/AddOns/NeedSense/Media/icons/"
local PRINT_HIDE = "|T" .. ICONS .. "hide.tga:14|t |cffddc07aNeedSense|r "
local ELLIPSIS = "\226\128\166"

local function member(unit, guid, first, class)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, leader = unit == "player" }
end

-- Boots the addon (prepare runs after the fake's reset), loads the saved data and, unless told not to, logs in.
local function start(prepare, noLogin)
  local ns = WOW.boot(function()
    WOW.metadata.NeedSense.Version = "1.2.3"
    if prepare then prepare() end
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  if not noLogin then WOW.fire("PLAYER_LOGIN") end
  return ns
end

local function button() return _G.NeedSenseMinimapButton end

local function textures(frame)
  local found = {}
  for _, region in ipairs(WOW.state(frame).regions or {}) do
    local st = WOW.state(region)
    if st.kind == "Texture" then found[#found + 1] = region end
  end
  return found
end

local function textureNamed(frame, file)
  for _, tex in ipairs(textures(frame)) do
    if WOW.state(tex).texture == file then return tex end
  end
end

local function offset(frame)
  local p = WOW.state(frame).point
  return p[4], p[5], p
end

local function assertPlacedAt(frame, degrees)
  local x, y, p = offset(frame)
  lu.assertEquals(p[1], "CENTER")
  lu.assertIs(p[2], Minimap)
  lu.assertEquals(p[3], "CENTER")
  lu.assertAlmostEquals(x, math.cos(math.rad(degrees)) * RADIUS, 1e-6)
  lu.assertAlmostEquals(y, math.sin(math.rad(degrees)) * RADIUS, 1e-6)
end

local function drag(frame, cx, cy)
  frame:GetScript("OnDragStart")(frame)
  WOW.cursor = { cx, cy }
  local onUpdate = frame:GetScript("OnUpdate")
  lu.assertNotNil(onUpdate, "dragging runs an OnUpdate script")
  onUpdate(frame, 0.016)
  frame:GetScript("OnDragStop")(frame)
end

function TestMinimap:test_button_is_built_at_login_like_forever_settings()
  start(nil, true)
  lu.assertNil(button())
  WOW.fire("PLAYER_LOGIN")
  local b = button()
  lu.assertNotNil(b)
  lu.assertIs(b:GetParent(), Minimap)
  lu.assertEquals(b:GetWidth(), 31)
  lu.assertEquals(b:GetHeight(), 31)
  lu.assertTrue(b:IsShown())
  local icon = textureNamed(b, "Interface/AddOns/NeedSense/Media/icon.tga")
  lu.assertNotNil(icon)
  lu.assertEquals(icon:GetWidth(), 20)
  local ring = textureNamed(b, "Interface/Minimap/MiniMap-TrackingBorder")
  lu.assertNotNil(ring)
  lu.assertEquals(ring:GetWidth(), 53)
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_a_second_login_builds_no_second_button()
  start()
  local first = button()
  local count = #WOW.frames
  WOW.fire("PLAYER_LOGIN")
  lu.assertIs(button(), first)
  lu.assertEquals(#WOW.frames, count)
end

function TestMinimap:test_click_opens_and_closes_the_window()
  start()
  button():Click()
  lu.assertTrue(_G.NeedSenseHub:IsShown())
  button():Click()
  lu.assertFalse(_G.NeedSenseHub:IsShown())
end

function TestMinimap:test_new_button_sits_at_the_default_angle_and_saves_it()
  start()
  assertPlacedAt(button(), DEFAULT_ANGLE)
  lu.assertEquals(NeedSenseDB.minimap.angle, DEFAULT_ANGLE)
  lu.assertEquals(NeedSenseDB.minimap.hidden, false)
end

function TestMinimap:test_drag_moves_the_button_and_saves_the_angle()
  start()
  -- the fake Minimap's centre is (500, 400); a cursor straight above it is 90 degrees
  drag(button(), 500, 470)
  lu.assertAlmostEquals(NeedSenseDB.minimap.angle, 90, 1e-6)
  assertPlacedAt(button(), 90)
  lu.assertNil(button():GetScript("OnUpdate"), "dropping stops following the cursor")
end

function TestMinimap:test_drag_uses_the_minimap_scale()
  start(function() WOW.minimapScale = 2 end)
  -- the cursor is in screen pixels: at scale 2 the point left of the centre is at twice the coordinates
  drag(button(), 2 * 430, 2 * 400)
  lu.assertAlmostEquals(NeedSenseDB.minimap.angle, 180, 1e-6)
end

function TestMinimap:test_saved_place_and_hidden_flag_survive_a_reload()
  start(function() NeedSenseDB = { minimap = { angle = 200, hidden = true } } end)
  lu.assertFalse(button():IsShown())
  assertPlacedAt(button(), 200)
  lu.assertEquals(NeedSenseDB.minimap.angle, 200)
  lu.assertEquals(NeedSenseDB.minimap.hidden, true)
end

function TestMinimap:test_unreadable_saved_values_fall_back_to_the_defaults()
  start(function() NeedSenseDB = { minimap = { angle = "left", hidden = "yes" } } end)
  lu.assertTrue(button():IsShown())
  assertPlacedAt(button(), DEFAULT_ANGLE)
  lu.assertEquals(NeedSenseDB.minimap.angle, DEFAULT_ANGLE)
  lu.assertEquals(NeedSenseDB.minimap.hidden, false)
end

function TestMinimap:test_saved_angle_that_is_not_a_finite_number_falls_back()
  start(function() NeedSenseDB = { minimap = { angle = 1 / 0 } } end)
  lu.assertEquals(NeedSenseDB.minimap.angle, DEFAULT_ANGLE)
end

function TestMinimap:test_slash_minimap_hides_and_shows_and_saves()
  start()
  WOW.slash("/ns minimap")
  lu.assertFalse(button():IsShown())
  lu.assertEquals(NeedSenseDB.minimap.hidden, true)
  -- every local line goes through ns.Print (design 6.1): the hide icon, the coloured name, the text
  lu.assertEquals(WOW.printed[#WOW.printed], PRINT_HIDE .. "minimap button hidden (/ns minimap shows it again)")
  WOW.slash("/ns minimap")
  lu.assertTrue(button():IsShown())
  lu.assertEquals(NeedSenseDB.minimap.hidden, false)
  lu.assertEquals(WOW.printed[#WOW.printed], PRINT_HIDE .. "minimap button shown")
end

function TestMinimap:test_slash_minimap_before_login_is_kept_for_the_button()
  start(nil, true)
  WOW.slash("/ns minimap")
  lu.assertEquals(NeedSenseDB.minimap.hidden, true)
  WOW.fire("PLAYER_LOGIN")
  lu.assertFalse(button():IsShown())
end

function TestMinimap:test_no_minimap_means_no_button_and_no_error()
  start(function() Minimap = nil end)
  lu.assertNil(button())
  lu.assertEquals(#WOW.errors, 0)
  WOW.slash("/ns minimap")
  lu.assertEquals(NeedSenseDB.minimap.hidden, true)
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_drag_without_a_cursor_api_leaves_the_angle()
  start(function() GetCursorPosition = nil end)
  drag(button(), 500, 470)
  lu.assertEquals(NeedSenseDB.minimap.angle, DEFAULT_ANGLE)
end

function TestMinimap:test_tooltip_while_solo()
  start()
  button():GetScript("OnEnter")(button())
  lu.assertIs(WOW.tooltip.owner, button())
  lu.assertEquals(WOW.tooltip.anchor, "ANCHOR_LEFT")
  lu.assertEquals(WOW.tooltip.lines, {
    "NeedSense 1.2.3",
    "Not in a group",
    "Click: open or close. Drag: move.",
    "Right-click: menu",
  })
  lu.assertTrue(WOW.tooltip.shown)
  button():GetScript("OnLeave")(button())
  lu.assertFalse(WOW.tooltip.shown)
end

function TestMinimap:test_tooltip_counts_the_group_and_who_is_inspected()
  local ns = start(function()
    WOW.group = { raid = false, members = { member("player", SELF, "Zed", "WARRIOR"),
      member("party1", GROM, "Grom", "SHAMAN") } }
  end)
  WOW.fire("GROUP_ROSTER_UPDATE")
  ns.Inspect.Get = function(guid)
    if guid == GROM then return { complete = true } end
    if guid == SELF then return { complete = false } end
  end
  button():GetScript("OnEnter")(button())
  lu.assertEquals(WOW.tooltip.lines[2], "2 in group, 1 inspected")
end

function TestMinimap:test_no_tooltip_api_means_no_error()
  start(function() GameTooltip = nil end)
  button():GetScript("OnEnter")(button())
  button():GetScript("OnLeave")(button())
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_help_lists_the_minimap_command()
  start()
  WOW.slash("/ns help")
  local found = false
  for _, line in ipairs(WOW.printed) do
    if line:find("  /ns minimap - show or hide the minimap button", 1, true) then found = true end
  end
  lu.assertTrue(found)
end

-- The right-click menu (design 6.1) ----------------------------------------------------------------------------------

local function party()
  WOW.group = { raid = false, members = { member("player", SELF, "Zed", "SHAMAN"),
    member("party1", GROM, "Grom", "WARRIOR") } }
end

-- The i-th row of a menu, its text taken apart: { label =, icon =, hint =, item = the menu's row }.
local function rowAt(menu, i)
  local item = menu.items[i]
  local icon, rest = item.text:match("^|T(.-):14|t (.*)$")
  local text, hint = (rest or item.text):match("^(.-)  |cff%x%x%x%x%x%x(.*)|r$")
  return { item = item, icon = icon, hint = hint, label = text or rest or item.text,
    Click = function() WOW.pick(item.text) end }
end

local function labelsOf(menu)
  local out = {}
  for i in ipairs(menu.items) do out[i] = rowAt(menu, i).label end
  return out
end

local function rowNamed(menu, text)
  for i in ipairs(menu.items) do
    local row = rowAt(menu, i)
    if row.label == text then return row end
  end
  error("no menu row " .. text)
end

local function marked(row) return row.item.checked ~= nil and row.item.checked() end

local function count(kind)
  local n = 0
  for _, m in ipairs(WOW.addonSent) do
    if m.msg:sub(1, #kind + 1) == kind .. " " then n = n + 1 end
  end
  return n
end

local TAIL = { "Post advice in group chat", "Boss loot notice", "Leaving-instance notice", "Track Need rolls",
  "Match ElvUI or EllesmereUI", "Hide minimap button", "About and help" }

function TestMinimap:test_right_click_opens_menu_left_click_still_toggles()
  start()
  lu.assertEquals(WOW.state(button()).clicks, { "LeftButtonUp", "RightButtonUp" })
  button():Click("RightButton")
  lu.assertIs(WOW.openedMenu().owner, button())
  lu.assertTrue(_G.NeedSenseHub == nil or not _G.NeedSenseHub:IsShown(), "a right-click does not toggle the hub")
  WOW.closeMenu()
  button():Click()
  lu.assertTrue(_G.NeedSenseHub:IsShown())
  lu.assertNil(WOW.openedMenu(), "a left-click opens no menu")
  button():Click()
  lu.assertFalse(_G.NeedSenseHub:IsShown())
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_menu_items_solo()
  local ns = start()
  local menu = ns.Minimap.OpenMenu()
  lu.assertEquals(labelsOf(menu), { "NeedSense 1.2.3", "Group", "Loot recap", "Test an item" .. ELLIPSIS,
    TAIL[1], TAIL[2], TAIL[3], TAIL[4], TAIL[5], TAIL[6], TAIL[7] }) -- no "You roll for" section
  lu.assertEquals(menu.items[1].kind, "title")
  for i, name in pairs({ "die", "group", "loot", "test", [10] = "hide", [11] = "info" }) do
    lu.assertEquals(rowAt(menu, i).icon, ICONS .. name .. ".tga")
  end
  lu.assertEquals(rowAt(menu, 4).hint, "shift-click")
  for i = 5, 9 do
    lu.assertTrue(marked(rowAt(menu, i)), TAIL[i - 4] .. " is on by default")
    lu.assertNil(rowAt(menu, i).icon, "checks draw no icon")
  end
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_menu_items_in_group()
  local ns = start(party)
  local menu = ns.Minimap.OpenMenu()
  -- nothing says which spec Zed plays, so Auto lists the candidates and marks the guess with "?"
  lu.assertEquals(labelsOf(menu), { "NeedSense 1.2.3", "Group", "Loot recap", "Test an item" .. ELLIPSIS,
    "You roll for", "Auto (Ele/Enh/Resto?)", "Elemental", "Enhancement", "Restoration",
    TAIL[1], TAIL[2], TAIL[3], TAIL[4], TAIL[5], TAIL[6], TAIL[7] })
  lu.assertEquals(menu.items[5].kind, "title")
  lu.assertTrue(marked(rowAt(menu, 6)), "no declaration: Auto is the checked radio")
  for i = 7, 9 do
    lu.assertFalse(marked(rowAt(menu, i)))
    lu.assertNil(rowAt(menu, i).icon, "radios draw no icon")
  end
  -- a known talent spec is the guess, with no "?"
  ns.Data.Specs.SHAMAN_ENHANCEMENT.specIds = { 9102 }
  ns.Inspect.Get = function(guid) if guid == SELF then return { specID = 9102, complete = true } end end
  local again = ns.Minimap.OpenMenu()
  lu.assertEquals(rowAt(again, 6).label, "Auto (Enh)")
  lu.assertEquals(#WOW.errors, 0)
end

-- While a spec is picked, the Auto row still shows what NeedSense would guess if Auto were picked again: the
-- candidates while the talents leave it open, the talent spec once known. The picked spec is not the guess.
function TestMinimap:test_auto_row_keeps_guess_while_a_spec_is_picked()
  local ns = start(party)
  ns.Commands.SetLootSpec(SELF, "SHAMAN_RESTORATION", "user")
  local menu = ns.Minimap.OpenMenu()
  lu.assertTrue(marked(rowNamed(menu, "Restoration")), "control: the spec is picked")
  lu.assertEquals(rowAt(menu, 6).label, "Auto (Ele/Enh/Resto?)")
  lu.assertFalse(marked(rowAt(menu, 6)))
  ns.Data.Specs.SHAMAN_ENHANCEMENT.specIds = { 9102 }
  ns.Inspect.Get = function(guid) if guid == SELF then return { specID = 9102, complete = true } end end
  lu.assertEquals(rowAt(ns.Minimap.OpenMenu(), 6).label, "Auto (Enh)")
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_pick_spec_declares_and_refreshes()
  local ns = start(party)
  local refreshed = 0
  ns.Hub.Refresh = function() refreshed = refreshed + 1 end
  local menu = ns.Minimap.OpenMenu()
  rowNamed(menu, "Enhancement"):Click()
  local spec, source = ns.Roster.Declaration(SELF)
  lu.assertEquals(spec, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(source, "user")
  lu.assertEquals(refreshed, 1)
  lu.assertNil(WOW.openedMenu())
  local again = ns.Minimap.OpenMenu()
  lu.assertTrue(marked(rowNamed(again, "Enhancement")))
  lu.assertFalse(marked(rowNamed(again, "Elemental")))
  lu.assertFalse(marked(rowAt(again, 6)), "a declaration unchecks Auto")
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_pick_auto_clears()
  local ns = start(party)
  ns.Commands.SetLootSpec(SELF, "SHAMAN_RESTORATION", "user")
  lu.assertEquals(ns.Roster.Declaration(SELF), "SHAMAN_RESTORATION")
  local refreshed = 0
  ns.Hub.Refresh = function() refreshed = refreshed + 1 end
  local menu = ns.Minimap.OpenMenu()
  lu.assertTrue(marked(rowNamed(menu, "Restoration")))
  rowAt(menu, 6):Click()
  lu.assertNil(ns.Roster.Declaration(SELF))
  lu.assertEquals(refreshed, 1)
  lu.assertTrue(marked(rowAt(ns.Minimap.OpenMenu(), 6)))
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_toggle_announce_from_menu()
  local ns = start(party)
  lu.assertEquals(ns.Defaults.announce, true) -- the file's default; the saved table holds nothing yet
  lu.assertNil(NeedSenseDB.settings.announce)
  local hello = count("HELLO")
  local menu = ns.Minimap.OpenMenu()
  lu.assertTrue(marked(rowNamed(menu, TAIL[1])))
  rowNamed(menu, TAIL[1]):Click()
  lu.assertEquals(NeedSenseDB.settings.announce, false)
  lu.assertEquals(ns.Defaults.announce, false)
  lu.assertEquals(count("BYE"), 1)
  lu.assertEquals(count("HELLO"), hello)
  local sent = #WOW.addonSent
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(30)
  lu.assertEquals(#WOW.addonSent, sent, "nothing goes out after BYE")
  lu.assertFalse(marked(rowNamed(ns.Minimap.OpenMenu(), TAIL[1])))
  -- a fresh boot with the saved data: the file's default is back, the saved value wins, the menu shows it
  local saved = NeedSenseDB
  local ns2 = start(function() party() NeedSenseDB = saved end)
  lu.assertEquals(ns2.Defaults.announce, false)
  local reopened = ns2.Minimap.OpenMenu()
  lu.assertFalse(marked(rowNamed(reopened, TAIL[1])))
  rowNamed(reopened, TAIL[1]):Click()
  lu.assertEquals(NeedSenseDB.settings.announce, true)
  lu.assertEquals(ns2.Defaults.announce, true)
  lu.assertEquals(count("HELLO"), 1)
  lu.assertTrue(marked(rowNamed(ns2.Minimap.OpenMenu(), TAIL[1])))
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_toggle_notices_from_menu()
  local ns = start()
  for _, case in ipairs({ { TAIL[2], "recapBossNotice" }, { TAIL[3], "recapLeaveNotice" } }) do
    local label, key = case[1], case[2]
    lu.assertEquals(ns.Defaults[key], true)
    rowNamed(ns.Minimap.OpenMenu(), label):Click()
    lu.assertEquals(NeedSenseDB.settings[key], false, key .. " saved")
    lu.assertEquals(ns.Defaults[key], false, key .. " live")
    lu.assertFalse(marked(rowNamed(ns.Minimap.OpenMenu(), label)))
    rowNamed(ns.Minimap.OpenMenu(), label):Click()
    lu.assertEquals(NeedSenseDB.settings[key], true)
    lu.assertEquals(ns.Defaults[key], true)
  end
  -- each toggle moved its own key only
  lu.assertTrue(marked(rowNamed(ns.Minimap.OpenMenu(), TAIL[1])))
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_track_need_rolls_check_writes_reputation()
  local ns = start()
  lu.assertEquals(ns.Defaults.reputation, true)
  lu.assertTrue(marked(rowNamed(ns.Minimap.OpenMenu(), TAIL[4])))
  rowNamed(ns.Minimap.OpenMenu(), TAIL[4]):Click()
  lu.assertEquals(NeedSenseDB.settings.reputation, false)
  lu.assertEquals(ns.Defaults.reputation, false)
  lu.assertFalse(marked(rowNamed(ns.Minimap.OpenMenu(), TAIL[4])))
  rowNamed(ns.Minimap.OpenMenu(), TAIL[4]):Click()
  lu.assertEquals(NeedSenseDB.settings.reputation, true)
  lu.assertEquals(ns.Defaults.reputation, true)
  lu.assertNil(NeedSenseDB.settings.announce, "the other settings were not written")
  lu.assertEquals(#WOW.errors, 0)
end

-- The look is picked once, at login: the check is saved, and the player is told what it takes to see it.
function TestMinimap:test_match_check_writes_theme_and_nothing_else_does()
  local ns = start()
  local label = TAIL[5]
  lu.assertNil(NeedSenseDB.settings.theme)
  for _, want in ipairs({ "own", "auto" }) do
    rowNamed(ns.Minimap.OpenMenu(), label):Click()
    lu.assertEquals(NeedSenseDB.settings.theme, want)
    lu.assertEquals(marked(rowNamed(ns.Minimap.OpenMenu(), label)), want == "auto")
    lu.assertStrContains(WOW.printed[#WOW.printed], "/reload")
  end
  NeedSenseDB.settings.theme = nil
  for i = 1, 4 do rowNamed(ns.Minimap.OpenMenu(), TAIL[i]):Click() end
  lu.assertNil(NeedSenseDB.settings.theme)
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_test_an_item_prefills_chat()
  local ns = start()
  local printed = #WOW.printed -- the login in start() prints the first-login notice
  rowNamed(ns.Minimap.OpenMenu(), "Test an item" .. ELLIPSIS):Click()
  lu.assertEquals(#WOW.chatOpened, 1)
  lu.assertEquals(WOW.chatOpened[1].text, "/ns test ")
  lu.assertEquals(#WOW.printed, printed)
end

function TestMinimap:test_test_an_item_without_openchat_prints_usage()
  local ns = start(function() ChatFrame_OpenChat = nil end)
  rowNamed(ns.Minimap.OpenMenu(), "Test an item" .. ELLIPSIS):Click()
  lu.assertEquals(WOW.printed[#WOW.printed],
    "|T" .. ICONS .. "test.tga:14|t |cffddc07aNeedSense|r Usage: /ns test <shift-click an item>")
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_hide_and_about_entries()
  local ns = start()
  local shown = {}
  ns.Hub.Show = function(name) shown[#shown + 1] = name end
  rowNamed(ns.Minimap.OpenMenu(), "Group"):Click()
  rowNamed(ns.Minimap.OpenMenu(), "Loot recap"):Click()
  rowNamed(ns.Minimap.OpenMenu(), "About and help"):Click()
  lu.assertEquals(shown, { "Group", "Loot", "About" })
  rowNamed(ns.Minimap.OpenMenu(), "Hide minimap button"):Click()
  lu.assertEquals(NeedSenseDB.minimap.hidden, true)
  lu.assertFalse(button():IsShown())
  lu.assertEquals(WOW.printed[#WOW.printed], PRINT_HIDE .. "minimap button hidden (/ns minimap shows it again)")
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_menu_entries_open_the_real_pages()
  local ns = start()
  rowNamed(ns.Minimap.OpenMenu(), "Loot recap"):Click()
  lu.assertTrue(_G.NeedSenseHub:IsShown())
  _G.NeedSenseHub:Hide()
  rowNamed(ns.Minimap.OpenMenu(), "About and help"):Click()
  lu.assertTrue(_G.NeedSenseHub:IsShown())
  lu.assertEquals(#WOW.errors, 0)
end

function TestMinimap:test_tooltip_rolling_for_and_right_click_lines()
  local ns = start(party)
  button():GetScript("OnEnter")(button())
  local lines = WOW.tooltip.lines
  lu.assertEquals(#lines, 5)
  lu.assertEquals(lines[1], "NeedSense 1.2.3")
  lu.assertEquals(lines[2]:match("^%d+ in group"), "2 in group")
  lu.assertEquals(lines[3], "Rolling for: Ele/Enh/Resto?")
  lu.assertEquals(lines[4], "Click: open or close. Drag: move.")
  lu.assertEquals(lines[5], "Right-click: menu")
  ns.Commands.SetLootSpec(SELF, "SHAMAN_ENHANCEMENT", "user")
  button():GetScript("OnEnter")(button())
  lu.assertEquals(WOW.tooltip.lines[3], "Rolling for: Enh")
  lu.assertEquals(WOW.tooltip.lines[5], "Right-click: menu")
end
