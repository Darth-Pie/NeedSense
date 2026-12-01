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
