local lu = require("luaunit")

TestMinimap = {}

local SELF, GROM = "G-self", "G-grom"
local DEFAULT_ANGLE = 245
local RADIUS = 140 / 2 + 5 -- the fake Minimap is 140 wide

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
  lu.assertEquals(WOW.printed[#WOW.printed], "NeedSense: minimap button hidden (/ns minimap shows it again)")
  WOW.slash("/ns minimap")
  lu.assertTrue(button():IsShown())
  lu.assertEquals(NeedSenseDB.minimap.hidden, false)
  lu.assertEquals(WOW.printed[#WOW.printed], "NeedSense: minimap button shown")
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
