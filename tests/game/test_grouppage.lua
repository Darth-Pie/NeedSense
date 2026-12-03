local lu = require("luaunit")

TestGroupPage = {}

local SELF, GROM, KAEL, ABE = "G-self", "G-grom", "G-kael", "G-abe"
local HELM = "|cffa335ee|Hitem:12640:0:0:0|h[Lionheart Helm]|h|r"
local ARROW = " \226\150\190" -- " ▾"

local function member(unit, guid, first, class, last)
  return { unit = unit, guid = guid, first = first, last = last, classToken = class, level = 60,
    leader = unit == "player" }
end

-- Self is "Zed" so that "self first" and "by name" disagree; Abe's class isn't known yet.
local function group()
  return { raid = false, members = {
    member("player", SELF, "Zed", "WARRIOR"),
    member("party1", GROM, "Grom", "SHAMAN", "Hellscream"),
    member("party2", KAEL, "Kaelith", "MAGE"),
    member("party3", ABE, "Abe", nil),
  } }
end

function TestGroupPage:setUp()
  -- the group exists at load: nothing is queued or read until an event asks
  self.ns = WOW.boot(function()
    WOW.group = group()
    WOW.items[HELM] = { name = "Lionheart Helm", quality = 4, minLevel = 60, equipLoc = "INVTYPE_HEAD",
      classID = 4, subclassID = 4, bindType = 1, lines = { "Lionheart Helm" } }
    WOW.inspectable[GROM] = { spec = 9103, slots = { [1] = HELM } }
    WOW.inspectable[KAEL] = { spec = 0 }
  end)
  local specs = self.ns.Data.Specs
  specs.SHAMAN_ELEMENTAL.specIds = { 9101 }
  specs.SHAMAN_ENHANCEMENT.specIds = { 9102 }
  specs.SHAMAN_RESTORATION.specIds = { 9103 }
  self.posted = nil
  self.ns.Announce.Post = function(lines, key)
    self.posted = self.posted or {}
    self.posted[#self.posted + 1] = { lines = lines, key = key }
    return true
  end
end

-- The queue runs in GUID order: Abe ("G-abe") is inspected before Grom.
local function readGrom()
  WOW.fire("INSPECT_READY", ABE)
  WOW.advance(10)
  WOW.fire("INSPECT_READY", GROM)
end

local function rowsByGuid(model)
  local out = {}
  for _, r in ipairs(model.rows) do out[r.guid] = r end
  return out
end

function TestGroupPage:test_model_rows_sorted_self_first()
  local model = self.ns.GroupPage.Model()
  local names = {}
  for i, r in ipairs(model.rows) do names[i] = r.name end
  lu.assertEquals(names, { "Zed", "Abe", "Grom Hellscream", "Kaelith" })
  local rows = rowsByGuid(model)
  lu.assertEquals(rows[SELF].class, "Warrior")
  lu.assertEquals(rows[GROM].class, "Shaman")
  -- a member whose class isn't known yet still gets a row
  lu.assertEquals(rows[ABE].class, "?")
  lu.assertEquals(rows[ABE].talents, "?")
  lu.assertEquals(rows[ABE].lootSpec, "Auto")
  lu.assertEquals(rows[ABE].lootSource, "talents")
  lu.assertNil(rows[ABE].classToken)
  lu.assertEquals(rows[GROM].classToken, "SHAMAN")
end

function TestGroupPage:test_model_inspect_states()
  local ns = self.ns
  local rows = rowsByGuid(ns.GroupPage.Model())
  for _, guid in ipairs({ SELF, GROM, KAEL, ABE }) do
    lu.assertEquals(rows[guid].inspect, "?", guid) -- nothing queued or read yet
  end
  WOW.fire("PLAYER_ENTERING_WORLD")             -- self read at once, the others queued
  rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[SELF].inspect, "ok")
  lu.assertEquals(rows[ABE].inspect, "\226\128\166")  -- in flight
  lu.assertEquals(rows[GROM].inspect, "\226\128\166") -- queued
  lu.assertEquals(rows[GROM].talents, "?")
  WOW.items[HELM].cached = false
  readGrom()
  rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[GROM].inspect, "\226\128\166") -- items still being read
  lu.assertEquals(rows[GROM].talents, "Resto")        -- the spec is known already
  WOW.cacheItem(HELM)
  rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[GROM].inspect, "ok")
  lu.assertEquals(rows[GROM].lootSpec, "Resto")
  lu.assertEquals(rows[GROM].lootSource, "talents")
end

function TestGroupPage:test_model_declared_shows_source()
  local ns = self.ns
  WOW.fire("PLAYER_ENTERING_WORLD")
  readGrom()
  ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  local rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[GROM].talents, "Resto")
  lu.assertEquals(rows[GROM].lootSpec, "Enh")
  lu.assertEquals(rows[GROM].lootSource, "declared")
  -- no talents known and nothing declared: Auto
  lu.assertEquals(rows[KAEL].talents, "?")
  lu.assertEquals(rows[KAEL].lootSpec, "Auto")
  lu.assertEquals(rows[KAEL].lootSource, "talents")
  ns.Roster.Declare(KAEL, "MAGE_FROST", "user")
  rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[KAEL].lootSpec, "Frost")
  lu.assertEquals(rows[KAEL].lootSource, "user")
  -- a declaration on a member whose class isn't known doesn't show
  ns.Roster.Declare(ABE, "MAGE_FROST", "user")
  rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[ABE].lootSpec, "Auto")
  lu.assertEquals(rows[ABE].lootSource, "talents")
end

function TestGroupPage:test_model_needs_no_frames()
  local before = #WOW.frames
  self.ns.GroupPage.Model()
  lu.assertEquals(#WOW.frames, before)
end

-- Rendering ----------------------------------------------------------------

local function lootButton(guid)
  for _, f in ipairs(WOW.frames) do
    if f.lootButton and f.guid == guid and f:IsShown() and f:GetParent():IsShown() then return f end
  end
end

local function shownRows()
  local out = {}
  for _, f in ipairs(WOW.frames) do
    if f.groupRow and f:IsShown() then out[#out + 1] = f end
  end
  return out
end

local function openMenu()
  for _, f in ipairs(WOW.frames) do
    local name = f:GetName()
    if name and name:match("^NeedSenseSkinMenu") and f:IsShown() then return f end
  end
end

local function menuItems(menu)
  local out = {}
  for _, f in ipairs(WOW.frames) do
    if f:GetParent() == menu and f:IsShown() then out[#out + 1] = f end
  end
  return out
end

local function labels(buttons)
  local out = {}
  for i, b in ipairs(buttons) do out[i] = b:GetText() end
  return out
end

local function pick(menu, label)
  for _, b in ipairs(menuItems(menu)) do
    if b:GetText() == label then b:Click() return end
  end
  error("no menu item " .. label)
end

function TestGroupPage:test_dropdown_pick_declares_and_posts()
  local ns = self.ns
  WOW.fire("PLAYER_ENTERING_WORLD")
  readGrom()
  ns.Hub.Show("Group")
  local button = lootButton(GROM)
  lu.assertEquals(button:GetText(), "Resto" .. ARROW)
  button:Click()
  local menu = openMenu()
  lu.assertNotNil(menu)
  lu.assertEquals(labels(menuItems(menu)), { "Auto (talents)", "Elemental", "Enhancement", "Restoration" })
  pick(menu, "Enhancement")
  lu.assertFalse(menu:IsShown())
  lu.assertEquals({ ns.Roster.Declaration(GROM) }, { "SHAMAN_ENHANCEMENT", "user" })
  lu.assertEquals(#self.posted, 1)
  lu.assertNil(self.posted[1].key)
  lu.assertEquals(self.posted[1].lines, { ns.Format.LootSpecSet("Grom Hellscream", "SHAMAN_ENHANCEMENT", ns.Data) })
  lu.assertEquals(lootButton(GROM):GetText(), "Enh" .. ARROW) -- the page shows it at once
  -- picking the same spec again changes nothing and posts nothing
  lootButton(GROM):Click()
  pick(openMenu(), "Enhancement")
  lu.assertEquals(#self.posted, 1)
end

function TestGroupPage:test_auto_clears_declaration()
  local ns = self.ns
  WOW.fire("PLAYER_ENTERING_WORLD")
  readGrom()
  ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  ns.Hub.Show("Group")
  lu.assertEquals(lootButton(GROM):GetText(), "Enh" .. ARROW)
  lootButton(GROM):Click()
  pick(openMenu(), "Auto (talents)")
  lu.assertNil(ns.Roster.Declaration(GROM))
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.printed, 0)
  lu.assertEquals(lootButton(GROM):GetText(), "Resto" .. ARROW)
end

function TestGroupPage:test_unknown_class_row_has_no_dropdown()
  self.ns.Hub.Show("Group")
  lu.assertNil(lootButton(ABE))
  lu.assertNotNil(lootButton(KAEL))
  local abeRow
  for _, row in ipairs(shownRows()) do
    if row.guid == ABE then abeRow = row end
  end
  lu.assertEquals(abeRow.lootText:GetText(), "Auto")
  lu.assertTrue(abeRow.lootText:IsShown())
end

function TestGroupPage:test_cell_colours()
  local ns = self.ns
  local skin = ns.skin
  ns.Roster.Declare(KAEL, "MAGE_FROST", "user")
  ns.Hub.Show("Group")
  local rows = {}
  for _, row in ipairs(shownRows()) do rows[row.guid] = row end
  lu.assertEquals(WOW.state(rows[GROM].talents).textColor, { skin.color("dim") })   -- "?"
  lu.assertEquals(WOW.state(rows[GROM].class).textColor, { skin.color("text") })
  lu.assertEquals(WOW.state(rows[KAEL].button.label).textColor, { skin.color("accent") })
  lu.assertEquals(WOW.state(rows[GROM].button.label).textColor, { skin.color("text") })
  -- hovering repaints the button; a declared spec keeps the accent
  rows[KAEL].button:GetScript("OnEnter")(rows[KAEL].button)
  rows[KAEL].button:GetScript("OnLeave")(rows[KAEL].button)
  lu.assertEquals(WOW.state(rows[KAEL].button.label).textColor, { skin.color("accent") })
end

-- Class icons (loot recap, Task 10) ------------------------------------------

local CLASS_SHEET = "Interface/Glues/CharacterCreate/UI-CharacterCreate-Classes"

local function rowsShown()
  local rows = {}
  for _, row in ipairs(shownRows()) do rows[row.guid] = row end
  return rows
end

function TestGroupPage:test_class_icon_from_class_spec_info()
  local ns = self.ns
  -- the class's own spec ID answers with an icon; the stock sheet disagrees, the spec-info icon wins
  WOW.specInfo[1482] = { name = "", role = "DAMAGER", classFile = "MAGE", icon = 135770 }
  CLASS_ICON_TCOORDS.MAGE = { 0.1, 0.2, 0.3, 0.4 }
  local rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[KAEL].classIcon, { 135770, 0, 1, 0, 1 })
  lu.assertEquals(rows[SELF].classIcon[1], CLASS_SHEET) -- Warrior's ID has no answer: the sheet
  ns.Hub.Show("Group")
  local row = rowsShown()[KAEL]
  local st = WOW.state(row.icon)
  lu.assertEquals(st.texture, 135770)
  lu.assertEquals(st.texCoord, { 0, 1, 0, 1 })
  lu.assertTrue(row.icon:IsShown())
  lu.assertEquals(st.width, 16)
  lu.assertEquals(st.height, 16)
  -- the class text moves right of the icon
  lu.assertTrue(WOW.state(row.class).point[4] > 140)
end

function TestGroupPage:test_class_icon_falls_back_to_tcoords()
  local ns = self.ns
  -- no answer for Mage's or Shaman's ID; Warrior's answers with no usable icon (the fake gives 0)
  WOW.specInfo[1491] = { name = "", role = "DAMAGER", classFile = "WARRIOR" } -- the fake's icon is 0
  local rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[KAEL].classIcon, { CLASS_SHEET, 0.25, 0.49609375, 0, 0.25 })
  lu.assertEquals(rows[SELF].classIcon, { CLASS_SHEET, 0, 0.25, 0, 0.25 })
  lu.assertEquals(rows[GROM].classIcon, { CLASS_SHEET, 0.25, 0.49609375, 0.25, 0.5 })
  ns.Hub.Show("Group")
  local st = WOW.state(rowsShown()[KAEL].icon)
  lu.assertEquals(st.texture, CLASS_SHEET)
  lu.assertEquals(st.texCoord, { 0.25, 0.49609375, 0, 0.25 })
  -- a class missing from the sheet's table gets nothing from it
  CLASS_ICON_TCOORDS.MAGE = nil
  lu.assertNil(rowsByGuid(ns.GroupPage.Model())[KAEL].classIcon)
end

function TestGroupPage:test_no_icon_keeps_name_in_place()
  local ns = self.ns
  CLASS_ICON_TCOORDS = nil
  GetSpecializationInfoByID = nil
  local rows = rowsByGuid(ns.GroupPage.Model())
  for _, guid in ipairs({ SELF, GROM, KAEL, ABE }) do lu.assertNil(rows[guid].classIcon, guid) end
  ns.Hub.Show("Group")
  local shown = rowsShown()
  for _, guid in ipairs({ SELF, GROM, KAEL, ABE }) do
    lu.assertFalse(shown[guid].icon:IsShown(), guid)
    lu.assertEquals(WOW.state(shown[guid].class).point, { "LEFT", shown[guid], "LEFT", 140, 0 }, guid)
  end
  -- a pooled row that had an icon loses it again
  GetSpecializationInfoByID = function() return 1491, "", "", 135770 end
  ns.Hub.Refresh()
  shown = rowsShown()
  lu.assertTrue(shown[KAEL].icon:IsShown())
  lu.assertEquals(WOW.state(shown[KAEL].icon).texture, 135770)
  GetSpecializationInfoByID = nil
  ns.Hub.Refresh()
  shown = rowsShown()
  lu.assertFalse(shown[KAEL].icon:IsShown())
  lu.assertEquals(WOW.state(shown[KAEL].class).point, { "LEFT", shown[KAEL], "LEFT", 140, 0 })
  -- a member whose class isn't known never has one
  lu.assertFalse(shown[ABE].icon:IsShown())
end

function TestGroupPage:test_class_icon_survives_a_raising_spec_info()
  local ns = self.ns
  GetSpecializationInfoByID = function() error("boom") end
  local rows = rowsByGuid(ns.GroupPage.Model())
  lu.assertEquals(rows[KAEL].classIcon[1], CLASS_SHEET) -- the sheet still answers
  lu.assertNil(rows[ABE].classIcon)                      -- no class, no icon
end

function TestGroupPage:test_row_count_follows_model_and_rows_are_pooled()
  local ns = self.ns
  ns.Hub.Show("Group")
  lu.assertEquals(#shownRows(), 4)
  local frames = #WOW.frames
  for _ = 1, 50 do ns.Hub.Refresh() end
  lu.assertEquals(#WOW.frames, frames)
  -- two leave: two rows hide, nothing new is built
  WOW.group.members[4] = nil
  WOW.group.members[3] = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#shownRows(), 2)
  lu.assertEquals(#WOW.frames, frames)
  -- they come back: the hidden rows are reused
  WOW.group = group()
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#shownRows(), 4)
  lu.assertEquals(#WOW.frames, frames)
end
