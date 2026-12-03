local lu = require("luaunit")

TestSkin = {}

function TestSkin:setUp()
  self.ns = WOW.boot()
  self.skin = self.ns.skin
end

local function hex(c) return string.format("%02x", math.floor(c * 255 + 0.5)) end
local function hexOf(skin, name)
  local r, g, b = skin.color(name)
  return hex(r) .. hex(g) .. hex(b)
end

-- Design section 5.9, Palette A.
function TestSkin:test_palette_matches_design()
  local want = {
    fill = "14161b", border = "3a3f4b", divider = "262a33", control = "2f3440", selected = "232850",
    accent = "9a9cff", accentLight = "c9caff", accentDim = "6f72c8",
    text = "d8dbe3", bright = "eef0f6", dim = "8b90a0",
    warning = "ff9933", danger = "e06060",
    hover = "1b1e28", pressed = "2c3266", textDisabled = "5d6170",
  }
  for name, value in pairs(want) do
    lu.assertEquals(hexOf(self.skin, name), value, name)
  end
  local _, _, _, a = self.skin.color("fill")
  lu.assertAlmostEquals(a, 0.96, 1e-9)
  local _, _, _, a2 = self.skin.color("accent")
  lu.assertEquals(a2, 1)
  lu.assertNil(self.skin.color("profileOriginal"))
  lu.assertNil(self.skin.color("nope"))
  for name in pairs(self.skin.COLORS) do
    lu.assertNotNil(want[name], "unexpected palette colour " .. name)
  end
end

function TestSkin:test_window_builds_hidden_with_title_and_close()
  local w = self.skin.window("NeedSenseTestWindow", 400, 300, "NeedSense")
  lu.assertFalse(WOW.state(w).shown)
  lu.assertIs(_G.NeedSenseTestWindow, w)
  lu.assertEquals(w.titleText:GetText(), "NeedSense")
  lu.assertEquals(WOW.state(w).width, 400)
  lu.assertEquals(WOW.state(w).height, 300)
  lu.assertNotNil(w.page)
  lu.assertNil(w.icon)
  -- the title sits 12 px from the header's left edge
  local p = WOW.state(w.titleText).point
  lu.assertEquals(p[1], "LEFT")
  lu.assertIs(p[2], w.header)
  lu.assertEquals(p[3], "LEFT")
  lu.assertEquals(p[4], 12)
  -- Escape closes it
  local listed = false
  for _, n in ipairs(UISpecialFrames) do if n == "NeedSenseTestWindow" then listed = true end end
  lu.assertTrue(listed)
  -- the close button hides it
  w:Show()
  lu.assertTrue(WOW.state(w).shown)
  w.close:Click()
  lu.assertFalse(WOW.state(w).shown)
end

function TestSkin:test_window_without_uispecialframes_still_builds()
  UISpecialFrames = nil
  local w = self.skin.window("NeedSenseTestWindow2", 100, 100, "X")
  lu.assertFalse(WOW.state(w).shown)
end

function TestSkin:test_builders_build()
  local skin = self.ns.skin
  local parent = CreateFrame("Frame", nil, UIParent)
  local b = skin.button(parent, "Hello", 80, 20)
  lu.assertEquals(b:GetText(), "Hello")
  lu.assertEquals(WOW.state(b).width, 80)
  lu.assertEquals(WOW.state(b).height, 20)
  local clicked = 0
  b:SetScript("OnClick", function() clicked = clicked + 1 end)
  b:Click()
  lu.assertEquals(clicked, 1)
  b:SetEnabled(false)
  b:Click()
  lu.assertEquals(clicked, 1)
  b:SetEnabled(true)
  b:SetSelected(true)
  local nav = skin.navItem(parent, "Group", 100, 24)
  lu.assertEquals(nav:GetText(), "Group")
  nav:SetSelected(true)
  lu.assertTrue(WOW.state(nav.bar).shown)
  nav:SetSelected(false)
  lu.assertFalse(WOW.state(nav.bar).shown)
  lu.assertNotNil(skin.check(parent))
  lu.assertNotNil(skin.scroll(parent))
  lu.assertNotNil(skin.divider(parent, 50))
  lu.assertNotNil(skin.text(parent, "small", "dim", 40))
  local dot = skin.dot(parent, "accent")
  dot:SetColorName("danger")
  lu.assertNotNil(skin.box(parent, skin.RADIUS.window, "fill", "border").edge)
end

local ITEMS = { { label = "Alpha", value = "a" }, { label = "Beta", value = "b" } }

local function menuButtons(menu)
  local out = {}
  for _, f in ipairs(WOW.frames) do
    if WOW.state(f).parent == menu and f.navItem == nil and f.GetText and f:GetText() then
      out[#out + 1] = f
    end
  end
  return out
end

function TestSkin:test_menu_pick_calls_back_and_hides()
  local owner = CreateFrame("Button", nil, UIParent)
  local picked = {}
  local menu = self.skin.menu(owner, ITEMS, function(v) picked[#picked + 1] = v end)
  lu.assertTrue(WOW.state(menu).shown)
  local buttons = menuButtons(menu)
  lu.assertEquals(#buttons, 2)
  lu.assertEquals(buttons[1]:GetText(), "Alpha")
  lu.assertEquals(buttons[2]:GetText(), "Beta")
  -- anchored below the owner
  local p = WOW.state(menu).point
  lu.assertEquals(p[1], "TOPLEFT")
  lu.assertIs(p[2], owner)
  lu.assertEquals(p[3], "BOTTOMLEFT")
  buttons[2]:Click()
  lu.assertEquals(picked, { "b" })
  lu.assertFalse(WOW.state(menu).shown)
  lu.assertFalse(WOW.state(menu.catcher).shown)
end

function TestSkin:test_menu_pick_error_goes_to_error_handler_and_menu_hides()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, ITEMS, function() error("boom") end)
  menuButtons(menu)[1]:Click()
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(WOW.errors[1], "boom")
  lu.assertFalse(WOW.state(menu).shown)
end

function TestSkin:test_menu_escape_hides()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, ITEMS, function() end)
  local name
  for _, n in ipairs(UISpecialFrames) do
    if _G[n] == menu then name = n end
  end
  lu.assertNotNil(name, "menu must be in UISpecialFrames")
  _G[name]:Hide() -- what the client does on Escape
  lu.assertFalse(WOW.state(menu).shown)
  lu.assertFalse(WOW.state(menu.catcher).shown)
end

function TestSkin:test_menu_works_without_uispecialframes()
  UISpecialFrames = nil
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, ITEMS, function() end)
  lu.assertTrue(WOW.state(menu).shown)
end

function TestSkin:test_menu_click_outside_hides_and_calls_nothing()
  local owner = CreateFrame("Button", nil, UIParent)
  local picked = 0
  local menu = self.skin.menu(owner, ITEMS, function() picked = picked + 1 end)
  lu.assertTrue(WOW.state(menu.catcher).shown)
  menu.catcher:Click()
  lu.assertFalse(WOW.state(menu).shown)
  lu.assertFalse(WOW.state(menu.catcher).shown)
  lu.assertEquals(picked, 0)
end

function TestSkin:test_opening_a_second_menu_closes_the_first()
  local o1 = CreateFrame("Button", nil, UIParent)
  local o2 = CreateFrame("Button", nil, UIParent)
  local m1 = self.skin.menu(o1, ITEMS, function() end)
  local m2 = self.skin.menu(o2, ITEMS, function() end)
  lu.assertFalse(WOW.state(m1).shown)
  lu.assertFalse(WOW.state(m1.catcher).shown)
  lu.assertTrue(WOW.state(m2).shown)
end

function TestSkin:test_reopening_a_menu_rebuilds_its_items()
  local owner = CreateFrame("Button", nil, UIParent)
  local m1 = self.skin.menu(owner, ITEMS, function() end)
  local m2 = self.skin.menu(owner, { { label = "Only", value = 1 } }, function() end)
  lu.assertTrue(WOW.state(m2).shown)
  local labels = {}
  for _, b in ipairs(menuButtons(m2)) do
    if WOW.state(b).shown then labels[#labels + 1] = b:GetText() end
  end
  lu.assertEquals(labels, { "Only" })
  lu.assertIs(m1, m2) -- one menu frame per owner, rebuilt
end

function TestSkin:test_empty_menu_opens_nothing()
  local o1 = CreateFrame("Button", nil, UIParent)
  local m1 = self.skin.menu(o1, ITEMS, function() end)
  local m = self.skin.menu(o1, {}, function() end)
  lu.assertNil(m)
  lu.assertFalse(WOW.state(m1).shown)
  lu.assertFalse(WOW.state(m1.catcher).shown)
  for _, f in ipairs(WOW.frames) do
    lu.assertFalse(WOW.state(f).kind == "Frame" and f.catcher ~= nil and WOW.state(f).shown)
  end
end

-- A pooled item button forgets the hover and pressed state it had when its menu was
-- last open (it was hidden under the mouse, so OnLeave / OnMouseUp never came).
function TestSkin:test_reused_menu_button_resets_hover_and_pressed()
  local owner = CreateFrame("Button", nil, UIParent)
  local m = self.skin.menu(owner, ITEMS, function() end)
  local b = menuButtons(m)[1]
  WOW.state(b).scripts.OnEnter(b)
  WOW.state(b).scripts.OnMouseDown(b)
  lu.assertTrue(b.skinState.hover)
  lu.assertTrue(b.skinState.pressed)
  m:Hide()
  local again = self.skin.menu(owner, ITEMS, function() end)
  lu.assertIs(menuButtons(again)[1], b)
  lu.assertFalse(b.skinState.hover)
  lu.assertFalse(b.skinState.pressed)
end

-- skin.menu rows with icons, marks, hints and kinds (Task 2). The Group page's plain items stay as they were.
local function shown(obj) return obj ~= nil and WOW.state(obj).shown == true end

function TestSkin:test_menu_plain_items_unchanged()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, ITEMS, function() end)
  lu.assertEquals(WOW.state(menu).width, 120)
  lu.assertEquals(WOW.state(menu).height, 2 * 22 + 2 * 4)
  lu.assertEquals(#menu.rows, 2)
  for i, row in ipairs(menu.rows) do
    lu.assertEquals(WOW.state(row).width, 120 - 8)
    lu.assertEquals(WOW.state(row).height, 22)
    lu.assertFalse(shown(row.icon))
    lu.assertFalse(shown(row.mark))
    lu.assertFalse(shown(row.hint))
    lu.assertEquals(WOW.state(row).point[5], -(4 + (i - 1) * 22))
  end
  local p = WOW.state(menu).point
  lu.assertEquals({ p[1], p[3], p[4], p[5] }, { "TOPLEFT", "BOTTOMLEFT", 0, -2 })
end

function TestSkin:test_menu_icon_shown()
  local owner = CreateFrame("Button", nil, UIParent)
  local path = "Interface/AddOns/NeedSense/Media/icons/group.tga"
  local menu = self.skin.menu(owner, { { label = "Group", value = "g", icon = path, kind = nil, hint = "x" } }, function() end)
  local row = menu.rows[1]
  lu.assertTrue(shown(row.icon))
  lu.assertEquals(WOW.state(row.icon).texture, path)
  -- the same pooled row without an icon hides it again
  local again = self.skin.menu(owner, { { label = "Group", value = "g" } }, function() end)
  lu.assertIs(again.rows[1], row)
  lu.assertFalse(shown(row.icon))
end

function TestSkin:test_menu_check_and_radio_state()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, {
    { label = "On", value = 1, kind = "check", checked = true },
    { label = "Off", value = 2, kind = "check", checked = false },
    { label = "Picked", value = 3, kind = "radio", checked = true },
    { label = "Other", value = 4, kind = "radio", checked = false },
  }, function() end)
  lu.assertTrue(shown(menu.rows[1].mark))
  lu.assertFalse(shown(menu.rows[2].mark))
  lu.assertTrue(shown(menu.rows[3].mark))
  lu.assertFalse(shown(menu.rows[4].mark))
  -- the check's box is a skin.check, the radio's mark a skin.dot (8 pixels)
  lu.assertEquals(WOW.state(menu.rows[1].mark).width, 16)
  lu.assertEquals(WOW.state(menu.rows[3].mark).width, 8)
  -- reopened with the states swapped, a pooled row follows the new item
  local again = self.skin.menu(owner, {
    { label = "On", value = 1, kind = "check", checked = false },
    { label = "Off", value = 2, kind = "check", checked = true },
    { label = "Picked", value = 3 },
  }, function() end)
  lu.assertFalse(shown(again.rows[1].mark))
  lu.assertTrue(shown(again.rows[2].mark))
  lu.assertFalse(shown(again.rows[3].mark))
  lu.assertIsNil(again.rows[4])
end

function TestSkin:test_menu_check_and_radio_pick_and_close()
  local owner = CreateFrame("Button", nil, UIParent)
  local picked = {}
  local menu = self.skin.menu(owner, {
    { label = "On", value = "c", kind = "check", checked = true },
    { label = "Picked", value = "r", kind = "radio", checked = false },
  }, function(v) picked[#picked + 1] = v end)
  menu.rows[1]:Click()
  lu.assertFalse(WOW.state(menu).shown)
  self.skin.menu(owner, {
    { label = "On", value = "c", kind = "check", checked = true },
    { label = "Picked", value = "r", kind = "radio", checked = false },
  }, function(v) picked[#picked + 1] = v end)
  menu.rows[2]:Click()
  lu.assertEquals(picked, { "c", "r" })
end

function TestSkin:test_menu_header_label_divider_not_clickable()
  local owner = CreateFrame("Button", nil, UIParent)
  local picked = 0
  local menu = self.skin.menu(owner, {
    { label = "NeedSense 1.0", value = "h", kind = "header", icon = "Interface/AddOns/NeedSense/Media/icons/die.tga" },
    { label = "You roll for", value = "l", kind = "label" },
    { kind = "divider" },
    { label = "Go", value = "go" },
  }, function() picked = picked + 1 end)
  for i = 1, 3 do
    local row = menu.rows[i]
    lu.assertNil(WOW.state(row).scripts.OnClick)
    row:Click()
  end
  lu.assertEquals(picked, 0)
  lu.assertTrue(WOW.state(menu).shown)
  lu.assertTrue(WOW.state(menu.catcher).shown)
  lu.assertEquals(menu.rows[1].label:GetText(), "NeedSense 1.0")
  lu.assertTrue(shown(menu.rows[1].icon))
  lu.assertEquals(menu.rows[2].label:GetText(), "You roll for")
  lu.assertEquals(WOW.state(menu.rows[3]).height, 9)
  lu.assertFalse(shown(menu.rows[3].label))
  -- the menu is as tall as its rows
  lu.assertEquals(WOW.state(menu).height, 22 + 22 + 9 + 22 + 2 * 4)
  menu.rows[4]:Click()
  lu.assertEquals(picked, 1)
end

function TestSkin:test_menu_rows_stack_by_their_own_heights()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, {
    { label = "A", value = 1 }, { kind = "divider" }, { label = "B", value = 2, hint = "h" },
  }, function() end)
  lu.assertEquals(WOW.state(menu.rows[1]).point[5], -4)
  lu.assertEquals(WOW.state(menu.rows[2]).point[5], -(4 + 22))
  lu.assertEquals(WOW.state(menu.rows[3]).point[5], -(4 + 22 + 9))
  -- a pooled slot that was a divider becomes a button, and the other way round, without leaving the old row shown
  local again = self.skin.menu(owner, { { kind = "divider" }, { label = "A", value = 1 }, { label = "B", value = 2 } }, function() end)
  lu.assertEquals(#again.rows, 3)
  lu.assertFalse(shown(menu.buttons[1]))
  lu.assertFalse(shown(menu.plain[2]))
  lu.assertTrue(shown(again.rows[1]))
  lu.assertTrue(shown(again.rows[2]))
end

function TestSkin:test_menu_disabled_item()
  local owner = CreateFrame("Button", nil, UIParent)
  local picked = 0
  local menu = self.skin.menu(owner, { { label = "No", value = 1, disabled = true }, { label = "Yes", value = 2 } },
    function() picked = picked + 1 end)
  menu.rows[1]:Click()
  lu.assertEquals(picked, 0)
  lu.assertTrue(WOW.state(menu).shown)
  -- a pooled row that was disabled is enabled again for the next item
  local again = self.skin.menu(owner, { { label = "Yes", value = 2 } }, function() picked = picked + 1 end)
  again.rows[1]:Click()
  lu.assertEquals(picked, 1)
end

function TestSkin:test_menu_hint_text()
  local owner = CreateFrame("Button", nil, UIParent)
  local menu = self.skin.menu(owner, { { label = "Test an item", value = 1, hint = "shift-click" }, { label = "Plain", value = 2 } },
    function() end)
  lu.assertTrue(shown(menu.rows[1].hint))
  lu.assertEquals(menu.rows[1].hint:GetText(), "shift-click")
  lu.assertFalse(shown(menu.rows[2].hint))
  lu.assertEquals(WOW.state(menu).width, 220)
end

function TestSkin:test_menu_left_anchor()
  local owner = CreateFrame("Button", nil, UIParent)
  owner:SetSize(31, 31)
  local menu = self.skin.menu(owner, { { label = "A", value = 1, kind = "check", checked = true } }, function() end, "left")
  local p = WOW.state(menu).point
  lu.assertEquals(p[1], "TOPRIGHT")
  lu.assertIs(p[2], owner)
  lu.assertEquals(p[3], "BOTTOMLEFT")
  -- the default and an explicit "below" place it under the owner as before
  local below = self.skin.menu(owner, ITEMS, function() end, "below")
  lu.assertEquals(WOW.state(below).point[1], "TOPLEFT")
  lu.assertEquals(WOW.state(below).point[3], "BOTTOMLEFT")
end
