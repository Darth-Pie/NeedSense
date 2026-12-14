local lu = require("luaunit")

TestSkin = {}

function TestSkin:setUp()
  self.ns = WOW.boot()
  self.skin = self.ns.skin
  WOW.login()
end

local function shown(obj) return WOW.state(obj).shown == true end
local function firstThree(t) return { t[1], t[2], t[3] } end

function TestSkin:test_named_colours_come_from_the_theme()
  local roles = { divider = "faint", accent = "accent", selected = "accent", pressed = "accent", text = "text",
    hover = "text", dim = "dim", textDisabled = "faint" }
  for name, role in pairs(roles) do
    lu.assertEquals(firstThree({ self.skin.color(name) }), { self.ns.Theme.Color(role) }, name)
  end
  lu.assertEquals({ self.skin.color("warning") }, { 1, 0.6, 0.2, 1 })
  lu.assertEquals(select(4, self.skin.color("accent")), 1)
  lu.assertTrue(select(4, self.skin.color("hover")) < select(4, self.skin.color("pressed")))
  lu.assertNil(self.skin.color("nope"))
end

-- Windows --------------------------------------------------------------------------------------------------------------

function TestSkin:test_window_builds_hidden_with_title_and_close()
  local w = self.skin.window("NeedSenseTestWindow", 400, 300, "NeedSense")
  lu.assertFalse(shown(w))
  lu.assertIs(_G.NeedSenseTestWindow, w)
  lu.assertEquals(WOW.state(w).template, "ButtonFrameTemplate")
  lu.assertEquals(w.titleText:GetText(), "NeedSense")
  lu.assertEquals({ WOW.state(w).width, WOW.state(w).height }, { 400, 300 })
  -- the title sits 12 px from the header's left edge
  local p = WOW.state(w.titleText).point
  lu.assertEquals({ p[1], p[3], p[4] }, { "LEFT", "LEFT", 12 })
  lu.assertIs(p[2], w.header)
  -- the dark inset covers exactly the page
  for i = 1, 2 do
    local inset, page = WOW.state(w.Inset).points[i], WOW.state(w.page).points[i]
    lu.assertEquals({ inset[1], inset[4] }, { page[1], page[4] })
  end
  -- Escape closes it, and building it twice lists it once
  self.skin.window("NeedSenseTestWindow", 400, 300, "NeedSense")
  local listed = 0
  for _, n in ipairs(UISpecialFrames) do if n == "NeedSenseTestWindow" then listed = listed + 1 end end
  lu.assertEquals(listed, 1)
  w:Show()
  w.close:Click()
  lu.assertFalse(shown(w))
end

function TestSkin:test_window_without_uispecialframes_still_builds()
  UISpecialFrames = nil
  local w = self.skin.window("NeedSenseTestWindow2", 100, 100, "X")
  lu.assertFalse(shown(w))
end

-- Parts ----------------------------------------------------------------------------------------------------------------

function TestSkin:test_a_button_is_the_games_own_and_clicks()
  local b = self.skin.button(UIParent, "Hello", 80, 20)
  lu.assertEquals(WOW.state(b).template, "UIPanelButtonTemplate")
  lu.assertEquals(b:GetText(), "Hello")
  lu.assertEquals({ WOW.state(b).width, WOW.state(b).height }, { 80, 20 })
  local clicked = 0
  b:SetScript("OnClick", function() clicked = clicked + 1 end)
  b:Click()
  b:SetEnabled(false)
  b:Click()
  lu.assertEquals(clicked, 1)
end

-- ElvUI's borders are black, on grounds that are nearly black.
function TestSkin:test_a_divider_can_be_seen_under_elvui()
  local ns = WOW.boot(function() WOW.installElvUI() end)
  WOW.login()
  local r, g, b = ns.skin.color("divider")
  lu.assertTrue(r + g + b > 1)
end

function TestSkin:test_nav_item_states()
  local row = self.skin.navItem(UIParent, "Group", 100, 24)
  lu.assertEquals(row:GetText(), "Group")
  lu.assertFalse(shown(row.bg))
  lu.assertFalse(shown(row.bar))
  WOW.run(row, "OnEnter")
  lu.assertTrue(shown(row.bg))
  lu.assertEquals(WOW.state(row.bg).color, { self.skin.color("hover") })
  WOW.run(row, "OnLeave")
  lu.assertFalse(shown(row.bg))
  row:SetSelected(true)
  lu.assertTrue(shown(row.bar))
  lu.assertEquals(WOW.state(row.bg).color, { self.skin.color("selected") })
  row:SetSelected(false)
  lu.assertFalse(shown(row.bar))
end

function TestSkin:test_a_text_box_lets_go_on_escape()
  local box = self.skin.editbox(UIParent, 100, 22)
  lu.assertEquals(WOW.state(box).template, "InputBoxTemplate")
  box:SetFocus()
  WOW.run(box, "OnEscapePressed")
  lu.assertFalse(WOW.state(box).focused)
end

-- A list 300 tall in a box of 100: 200 out of sight.
function TestSkin:test_scroll_area_and_its_bar_move_together()
  local parent = CreateFrame("Frame", nil, UIParent)
  local scroll = self.skin.scroll(parent)
  local child = CreateFrame("Frame", nil, scroll)
  scroll:SetSize(100, 100)
  child:SetHeight(80)
  scroll:SetScrollChild(child)
  WOW.layoutScroll(scroll)
  lu.assertFalse(shown(scroll.bar)) -- everything fits
  child:SetHeight(300)
  WOW.layoutScroll(scroll)
  lu.assertTrue(shown(scroll.bar))
  WOW.run(scroll, "OnMouseWheel", -1)
  lu.assertAlmostEquals(scroll:GetVerticalScroll(), 40, 1e-6)
  lu.assertAlmostEquals(scroll.bar:GetScrollPercentage(), 0.2, 1e-6)
  WOW.dragBar(scroll.bar, 1)
  lu.assertAlmostEquals(scroll:GetVerticalScroll(), 200, 1e-6)
  -- the list gets shorter while it is scrolled to its end: no empty space is left below it
  child:SetHeight(150)
  WOW.layoutScroll(scroll)
  lu.assertAlmostEquals(scroll:GetVerticalScroll(), 50, 1e-6)
  lu.assertEquals(#WOW.errors, 0)
end

-- Menus ----------------------------------------------------------------------------------------------------------------

local ITEMS = { { label = "Alpha", value = "a" }, { label = "Beta", value = "b" } }
local function owner() return CreateFrame("Button", nil, UIParent) end

function TestSkin:test_menu_pick_calls_back_and_closes()
  local o, picked = owner(), {}
  self.skin.menu(o, ITEMS, function(v) picked[#picked + 1] = v end)
  lu.assertIs(WOW.openedMenu().owner, o)
  lu.assertEquals(WOW.menuTexts(), { "Alpha", "Beta" })
  WOW.pick("Beta")
  lu.assertEquals(picked, { "b" })
  lu.assertNil(WOW.openedMenu())
end

function TestSkin:test_menu_pick_error_goes_to_error_handler_and_the_menu_closes()
  self.skin.menu(owner(), ITEMS, function() error("boom") end)
  WOW.pick("Alpha")
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(WOW.errors[1], "boom")
  lu.assertNil(WOW.openedMenu())
end

function TestSkin:test_empty_menu_opens_nothing()
  lu.assertNil(self.skin.menu(owner(), {}, function() end))
  lu.assertNil(WOW.openedMenu())
end

function TestSkin:test_menu_kinds()
  local picked = {}
  local items = {
    { label = "You roll for", kind = "title" },
    { label = "On", value = "c", kind = "check", checked = true },
    { label = "Off", value = "d", kind = "check", checked = false },
    { label = "Picked", value = "r", kind = "radio", checked = true },
    { label = "Other", value = "s", kind = "radio" },
  }
  local function open() self.skin.menu(owner(), items, function(v) picked[#picked + 1] = v end) end
  open()
  local kinds, checks = {}, {}
  for i, item in ipairs(WOW.openedMenu().items) do
    kinds[i] = item.kind
    if item.checked then checks[#checks + 1] = item.checked() end
  end
  lu.assertEquals(kinds, { "title", "check", "check", "radio", "radio" })
  lu.assertEquals(checks, { true, false, true, false })
  -- a check box or radio closes the menu too, which the game's own do not
  WOW.pick("Off")
  lu.assertNil(WOW.openedMenu())
  open()
  WOW.pick("Other")
  lu.assertNil(WOW.openedMenu())
  lu.assertEquals(picked, { "d", "s" })
end

function TestSkin:test_menu_row_with_an_icon_and_a_hint()
  local items = { { label = "Test an item", value = 1, icon = "some/path.tga", hint = "shift-click" } }
  self.skin.menu(owner(), items, function() end)
  lu.assertEquals(WOW.menuTexts(), { "|Tsome/path.tga:14|t Test an item  |cff9dac9fshift-click|r" })
end

-- The tooltip ----------------------------------------------------------------------------------------------------------

function TestSkin:test_a_tooltip_the_client_forbids_is_left_alone()
  lu.assertIs(self.skin.tooltip(UIParent, "ANCHOR_TOP"), GameTooltip)
  GameTooltip:Show()
  WOW.tooltipForbidden = true
  lu.assertNil(self.skin.tooltip(CreateFrame("Frame"), "ANCHOR_TOP"))
  self.skin.hideTooltip()
  lu.assertIs(WOW.tooltip.owner, UIParent)
  lu.assertTrue(WOW.tooltip.shown)
end

-- Thin lines -----------------------------------------------------------------------------------------------------------

-- A 1440 line screen where a unit is 1.2 pixels: a line one unit high covers one pixel row in some places and two in others.
local function unevenScreen()
  WOW.screen = { 2560, 1440 }
  UIParent:SetScale(0.64)
end

-- How many pixels of the screen a side of a region covers.
local function pixels(region, side)
  return WOW.state(region)[side] * region:GetEffectiveScale() * WOW.screen[2] / 768
end

function TestSkin:test_thin_lines_are_whole_pixels()
  unevenScreen()
  local skin = self.skin
  lu.assertAlmostEquals(pixels(skin.divider(UIParent), "height"), 1, 1e-9)
  lu.assertAlmostEquals(pixels(skin.divider(UIParent, nil, true), "width"), 1, 1e-9)
  for i, line in ipairs(self.ns.Theme.Outline(CreateFrame("Frame", nil, UIParent))) do
    lu.assertAlmostEquals(pixels(line, i <= 2 and "height" or "width"), 1, 1e-9)
  end
  lu.assertAlmostEquals(pixels(skin.navItem(UIParent, "x", 80, 20).bar, "width"), 2, 1e-9)
end

function TestSkin:test_a_divider_takes_its_length_along_the_way_it_runs()
  lu.assertEquals(WOW.state(self.skin.divider(UIParent, 50)).width, 50)
  lu.assertEquals(WOW.state(self.skin.divider(UIParent, 50, true)).height, 50)
end

-- Every line the window draws, whoever drew it.
function TestSkin:test_every_thin_line_in_the_window_is_whole_pixels()
  unevenScreen()
  for _, page in ipairs({ "group", "loot", "reputation", "about" }) do self.ns.Hub.Show(page) end
  local seen = 0
  for _, frame in ipairs(WOW.frames) do
    for _, region in ipairs(WOW.state(frame).regions or {}) do
      for _, side in ipairs({ "width", "height" }) do
        local size = WOW.state(region)[side]
        if region:GetObjectType() == "Texture" and size and size <= 2.5 then
          seen = seen + 1
          local px = pixels(region, side)
          lu.assertAlmostEquals(px, math.floor(px + 0.5), 1e-9)
        end
      end
    end
  end
  lu.assertTrue(seen > 10, "only " .. seen .. " lines found")
end

function TestSkin:test_a_thin_line_never_vanishes_on_a_small_scale()
  UIParent:SetScale(0.3)
  lu.assertAlmostEquals(pixels(self.skin.divider(UIParent), "height"), 1, 1e-9)
end

function TestSkin:test_a_window_fits_its_lines_again_when_it_opens_after_the_scale_changed()
  local w = self.skin.window("NeedSenseTestWindow", 400, 300, "NeedSense")
  local line = self.skin.divider(w)
  w:Show()
  w:Hide()
  unevenScreen()
  w:Show()
  lu.assertAlmostEquals(pixels(line, "height"), 1, 1e-9)
end

-- A change of the player's UI while the window is open ------------------------------------------------------------------

function TestSkin:test_drawn_art_follows_a_live_change()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  -- built before the look is decided: repainted then, and again on a change
  local line = ns.skin.divider(UIParent, 50)
  local rule, picture = UIParent:CreateTexture(), UIParent:CreateTexture()
  ns.skin.paint(rule, "accent")
  ns.skin.tint(picture, "accent")
  WOW.login()
  lu.assertEquals(WOW.state(line).color, { 0.45, 0.45, 0.45, 0.5 })
  host.accent = { 1, 0, 0 }
  host.looksChanged()
  lu.assertEquals(WOW.state(rule).color, { 1, 0, 0, 1 })
  lu.assertEquals(WOW.state(picture).vertexColor, { 1, 0, 0, 1 })
end
