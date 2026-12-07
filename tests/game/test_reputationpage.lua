local lu = require("luaunit")

-- The Reputation page (UI/ReputationPage.lua, reputation tracker design 6.5 to 6.7): its model, the three writers it
-- calls (pardon one offense, pardon a player, add a note), the Clear button, the empty state and the pooled rows. Every
-- test runs the real writer and asserts on NeedSenseDB.reputation afterwards. Names and GUIDs are invented.
TestReputationPage = {}

local SELF, ZED, KAE, ROOK, VEX = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003",
  "Player-1-00000004", "Player-1-00000005"
local DOT = "\194\183"
local DAY = 86400

local PEOPLE = {
  [SELF] = { first = "Leaf", class = "MAGE" },
  [ZED] = { first = "Zed", last = "Ironfoot", class = "WARLOCK" },
  [KAE] = { first = "Kae", class = "MAGE" },
  [ROOK] = { first = "Rook", class = "HUNTER" },
}

local function groupOf(guids)
  local members = {}
  for i, g in ipairs(guids) do
    local p = PEOPLE[g]
    members[i] = { unit = i == 1 and "player" or ("party" .. (i - 1)), guid = g, first = p.first, last = p.last,
      classToken = p.class, level = 60 }
  end
  return { raid = false, members = members }
end

function TestReputationPage:setUp()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.group = groupOf({ SELF, ZED, KAE, ROOK })
  WOW.fire("GROUP_ROSTER_UPDATE")
  self.page = self.ns.ReputationPage
  self.now = WOW.epoch
end

local function db() return NeedSenseDB.reputation end

-- A stored offense: rule 1 (BIGGER_UPGRADE), won or lost, at `at`.
local function offense(at, won, itemName)
  return { type = "BIGGER_UPGRADE", rollerGain = 2, best = { name = "Zed Ironfoot", gainPct = 22 }, won = won ~= false,
    time = at, instance = "Maraudon", itemName = itemName or "Robe of Embers" }
end

-- Through the real writer: the player's lastSeen is `at`.
local function record(self, guid, name, class, at, won, itemName)
  lu.assertTrue(self.ns.RepStore.Record(db(), guid, name, class, offense(at, won, itemName), at))
end

local function copyOf(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copyOf(x) end
  return t
end

local function times(guid)
  local out = {}
  for i, o in ipairs(db().players[guid].offenses) do out[i] = o.time end
  return out
end

local function hub() return _G.NeedSenseHub end

local function shown(frames)
  local n = 0
  for _, f in ipairs(frames) do
    if f:IsShown() then n = n + 1 end
  end
  return n
end

local function openMenu()
  for _, f in ipairs(WOW.frames) do
    local name = f:GetName()
    if name and name:match("^NeedSenseSkinMenu") and f:IsShown() then return f end
  end
end

-- A target: nil for none; `player` says whether UnitIsPlayer is true for it.
local function setTarget(t)
  local exists, guid, name, class = UnitExists, UnitGUID, UnitName, UnitClass
  UnitExists = function(u)
    if u == "target" then return t ~= nil end
    return exists(u)
  end
  UnitGUID = function(u)
    if u == "target" then return t and t.guid end
    return guid(u)
  end
  UnitName = function(u)
    if u == "target" then return t and t.first, t and t.last end
    return name(u)
  end
  UnitClass = function(u)
    if u == "target" then return t and t.class, t and t.class end
    return class(u)
  end
  UnitIsPlayer = function(u)
    if u == "target" then return t ~= nil and t.player == true end
    return exists(u)
  end
end

-- Model ---------------------------------------------------------------------------------------

function TestReputationPage:test_model_sort_and_texts()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 3 * DAY, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - DAY, false, "Fang Charm")
  record(self, KAE, "Kae", "MAGE", self.now, true)
  record(self, VEX, "Ana", "PRIEST", self.now, true)
  lu.assertTrue(self.ns.RepStore.AddNote(db(), KAE, "Kae", "MAGE", "keeps rolling Need", self.now))
  lu.assertTrue(self.ns.RepStore.AddNote(db(), ROOK, "Rook", "HUNTER", "ninja'd twice", self.now))
  local model = self.page.Model(self.now)
  lu.assertNil(model.emptyText)
  local order = {}
  for i, r in ipairs(model.rows) do order[i] = r.name end
  -- Zed 1.5 points; Ana and Kae 1.0 (by name; Kae has a note too); Rook has a note and no points
  lu.assertEquals(order, { "Zed Ironfoot", "Ana", "Kae", "Rook" })
  local zed = model.rows[1]
  lu.assertEquals(zed.guid, ZED)
  lu.assertEquals(zed.class, "WARLOCK")
  lu.assertEquals(zed.points, 1.5)
  lu.assertNil(zed.noteText)
  lu.assertEquals(zed.lastSeen, "Dec 1")
  -- newest first, each with its stored position
  lu.assertEquals(zed.offenses[1].index, 2)
  lu.assertEquals(zed.offenses[1].text,
    "Needed at most +2% while Zed Ironfoot gained at least +22% " .. DOT .. " Dec 1 " .. DOT .. " Maraudon " .. DOT .. " lost")
  lu.assertEquals(zed.offenses[2].index, 1)
  lu.assertEquals(zed.offenses[2].text,
    "Needed at most +2% while Zed Ironfoot gained at least +22% " .. DOT .. " Nov 29 " .. DOT .. " Maraudon " .. DOT .. " won")
  lu.assertEquals(model.rows[3].noteText, "keeps rolling Need")
  lu.assertEquals(model.rows[3].points, 1.0)
  local rook = model.rows[4]
  lu.assertNil(rook.points)
  lu.assertEquals(rook.noteText, "ninja'd twice")
  lu.assertEquals(rook.offenses, {})
  lu.assertEquals(rook.lastSeen, "Dec 2")
end

-- Writer 6 (Fade) runs before every read of the window: the store set so that a missing Fade shows.
function TestReputationPage:test_model_fades_the_store_first()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 95 * DAY, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 10 * DAY, true)
  record(self, KAE, "Kae", "MAGE", self.now - 100 * DAY, true)
  record(self, ROOK, "Rook", "HUNTER", self.now - 100 * DAY, true)
  lu.assertTrue(self.ns.RepStore.AddNote(db(), ROOK, "Rook", "HUNTER", "a note", self.now - 100 * DAY))
  local model = self.page.Model(self.now)
  lu.assertEquals(times(ZED), { self.now - 10 * DAY })
  lu.assertNil(db().players[KAE], "no offense left and no note: gone")
  lu.assertEquals(db().players[ROOK].offenses, {}, "a note never fades")
  lu.assertEquals(#model.rows, 2)
  lu.assertEquals(#model.rows[1].offenses, 1)
end

function TestReputationPage:test_empty_state()
  local model = self.page.Model(self.now)
  lu.assertEquals(model.rows, {})
  lu.assertEquals(model.emptyText,
    "No one recorded. NeedSense records a Need only when it was unfair under every spec of that player's class.")
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  lu.assertTrue(page.empty:IsShown())
  lu.assertEquals(page.empty:GetText(), model.emptyText)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now, true)
  self.ns.Hub.Refresh()
  lu.assertFalse(page.empty:IsShown())
end

-- Pardon ----------------------------------------------------------------------------------------

-- Stored times now-20, now-10, now-30; the page shows now-10, now-20, now-30. The second-newest is stored first.
function TestReputationPage:test_pardon_one_offense_by_stored_index()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 20, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 10, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 30, true)
  lu.assertEquals(times(ZED), { self.now - 20, self.now - 10, self.now - 30 })
  self.ns.Hub.Show("reputation")
  local model = self.page.Model(self.now)
  local o = model.rows[1].offenses[2]
  lu.assertEquals(o.index, 1, "control: the second shown is the first stored")
  lu.assertTrue(self.page.Pardon(ZED, o.index))
  lu.assertEquals(times(ZED), { self.now - 10, self.now - 30 }, "exactly that one is gone")
  lu.assertEquals(shown(hub().pages.reputation.rows[1].lines), 2, "the page redrew")
end

function TestReputationPage:test_pardon_last_offense_deletes_a_no_note_player_not_a_noted_one()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now, true)
  record(self, KAE, "Kae", "MAGE", self.now, true)
  lu.assertTrue(self.ns.RepStore.AddNote(db(), KAE, "Kae", "MAGE", "a note", self.now))
  lu.assertTrue(self.page.Pardon(ZED, 1))
  lu.assertTrue(self.page.Pardon(KAE, 1))
  lu.assertNil(db().players[ZED])
  lu.assertEquals(db().players[KAE].offenses, {})
  lu.assertEquals(db().players[KAE].note, "a note")
  lu.assertFalse(self.page.Pardon(ZED, 1), "nothing left to pardon")
end

function TestReputationPage:test_pardon_button_on_the_page()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 20, true, "Robe of Embers")
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 10, true, "Fang Charm")
  record(self, KAE, "Kae", "MAGE", self.now - 40, true)
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  lu.assertEquals(shown(page.rows), 2)
  lu.assertEquals(page.rows[1].name:GetText(), "Zed Ironfoot")
  lu.assertStrContains(page.rows[1].lines[1]:GetText(), "Dec 1")
  -- the first line is the newest (Fang Charm, stored second); its button pardons stored position 2
  page.rows[1].pardons[1]:Click()
  lu.assertEquals(times(ZED), { self.now - 20 })
  lu.assertEquals(shown(page.rows[1].lines), 1)
end

-- PardonPlayer --------------------------------------------------------------------------------

function TestReputationPage:test_player_pardon_cancel_keeps_confirm_deletes()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now, true)
  record(self, KAE, "Kae", "MAGE", self.now, false)
  lu.assertTrue(self.ns.RepStore.AddNote(db(), KAE, "Kae", "MAGE", "a note", self.now))
  local before = copyOf(db())
  self.page.PardonPlayer(KAE)
  local popup = _G.NeedSensePardonPlayer
  lu.assertTrue(popup:IsShown())
  lu.assertEquals(db(), before, "asking changes nothing")
  popup.cancel:Click()
  lu.assertFalse(popup:IsShown())
  lu.assertEquals(db(), before, "Cancel leaves the store as it was")
  -- the other player is not the one the popup holds
  self.page.PardonPlayer(KAE)
  popup.confirm:Click()
  lu.assertFalse(popup:IsShown())
  lu.assertNil(db().players[KAE], "a player with a note and offenses goes whole")
  lu.assertEquals(db().players[ZED], before.players[ZED])
end

function TestReputationPage:test_player_pardon_popup_names_the_player_and_raises()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now, true)
  record(self, KAE, "Kae", "MAGE", self.now, true)
  self.page.PardonPlayer(ZED)
  local popup = _G.NeedSensePardonPlayer
  lu.assertStrContains(popup.text:GetText(), "Zed Ironfoot")
  lu.assertEquals(popup.guid, ZED)
  popup.cancel:Click()
  local raised = 0
  popup.Raise = function() raised = raised + 1 end
  self.page.PardonPlayer(KAE)
  lu.assertEquals(raised, 1, "shown above the hub")
  lu.assertStrContains(popup.text:GetText(), "Kae")
  popup.confirm:Click()
  lu.assertNil(db().players[KAE])
  lu.assertNotNil(db().players[ZED], "the popup took the guid it was last opened for")
end

function TestReputationPage:test_player_pardon_unknown_guid_opens_nothing()
  self.page.PardonPlayer("Player-9-99999999")
  lu.assertTrue(_G.NeedSensePardonPlayer == nil or not _G.NeedSensePardonPlayer:IsShown())
end

function TestReputationPage:test_confirm_clear_raises()
  self.ns.RepTracker.ConfirmClear()
  local popup = _G.NeedSenseConfirmClear
  popup:Hide()
  local raised = 0
  popup.Raise = function() raised = raised + 1 end
  self.ns.RepTracker.ConfirmClear()
  lu.assertEquals(raised, 1)
end

function TestReputationPage:test_clear_button_goes_through_the_popup()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now, true)
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  local before = copyOf(db())
  page.clear:Click()
  lu.assertTrue(_G.NeedSenseConfirmClear:IsShown())
  lu.assertEquals(db(), before, "nothing is deleted by the button itself")
  _G.NeedSenseConfirmClear.cancel:Click()
  lu.assertEquals(db(), before)
  page.clear:Click()
  _G.NeedSenseConfirmClear.confirm:Click()
  lu.assertEquals(db().players, {})
  lu.assertTrue(page.empty:IsShown(), "the page redraws")
end

-- Add -------------------------------------------------------------------------------------------

function TestReputationPage:test_add_for_a_group_member_target()
  setTarget({ guid = KAE, first = "Kae", class = "MAGE", player = true })
  lu.assertTrue(self.page.Add("  keeps rolling Need  "))
  local p = db().players[KAE]
  lu.assertEquals(p.note, "keeps rolling Need")
  lu.assertEquals(p.name, "Kae")
  lu.assertEquals(p.class, "MAGE")
  lu.assertEquals(p.offenses, {})
  lu.assertEquals(p.lastSeen, self.now)
  lu.assertNil(openMenu())
end

function TestReputationPage:test_add_for_a_player_target_outside_the_group()
  setTarget({ guid = VEX, first = "Vexa", class = "PRIEST", player = true })
  lu.assertTrue(self.page.Add("ninja'd"))
  lu.assertEquals(db().players[VEX].note, "ninja'd")
  lu.assertEquals(db().players[VEX].name, "Vexa")
  lu.assertEquals(db().players[VEX].class, "PRIEST")
end

function TestReputationPage:test_add_without_a_player_target_picks_from_the_group()
  setTarget({ guid = "Creature-0-1", first = "Boar", class = "WARRIOR", player = false })
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  page.noteBox:SetText("a note")
  page.add:Click()
  lu.assertEquals(db().players, {}, "nothing is written until a member is picked")
  local menu = openMenu()
  lu.assertNotNil(menu)
  local labels = {}
  for i = 1, 3 do labels[i] = menu.buttons[i]:GetText() end
  lu.assertEquals(labels, { "Kae", "Rook", "Zed Ironfoot" }, "every member but the player, by name")
  lu.assertFalse(menu.buttons[4] and menu.buttons[4]:IsShown() or false)
  menu.buttons[3]:Click()
  lu.assertEquals(db().players[ZED].note, "a note")
  lu.assertEquals(db().players[ZED].class, "WARLOCK")
  lu.assertEquals(page.noteBox:GetText(), "", "the note was used")
  lu.assertEquals(shown(page.rows), 1)
  -- no target at all: the same
  setTarget(nil)
  page.noteBox:SetText("second")
  page.add:Click()
  openMenu().buttons[1]:Click()
  lu.assertEquals(db().players[KAE].note, "second")
end

function TestReputationPage:test_add_ignores_the_player_as_target_and_empty_notes()
  setTarget({ guid = SELF, first = "Leaf", class = "MAGE", player = true })
  lu.assertFalse(self.page.Add("a note"))
  lu.assertEquals(db().players, {}, "the user is never recorded")
  lu.assertNotNil(openMenu(), "the dropdown opens instead")
  setTarget({ guid = KAE, first = "Kae", class = "MAGE", player = true })
  lu.assertFalse(self.page.Add("   "))
  lu.assertEquals(db().players, {})
end

function TestReputationPage:test_add_when_alone_says_so()
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  setTarget(nil)
  WOW.printed = {}
  lu.assertFalse(self.page.Add("a note"))
  lu.assertEquals(db().players, {})
  lu.assertEquals(#WOW.printed, 1)
end

-- Ruling 5: the tracker off stops recording, not these.
function TestReputationPage:test_pardon_and_add_work_with_the_tracker_off()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 20, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 10, true)
  lu.assertIs(self.ns.Settings.Set("reputation", false), true)
  lu.assertTrue(self.page.Pardon(ZED, 1))
  lu.assertEquals(times(ZED), { self.now - 10 })
  setTarget({ guid = KAE, first = "Kae", class = "MAGE", player = true })
  lu.assertTrue(self.page.Add("a note"))
  lu.assertEquals(db().players[KAE].note, "a note")
  self.page.PardonPlayer(ZED)
  _G.NeedSensePardonPlayer.confirm:Click()
  lu.assertNil(db().players[ZED])
  lu.assertEquals(WOW.errors, {})
end

-- Rows ------------------------------------------------------------------------------------------

function TestReputationPage:test_rows_are_pooled()
  for i = 1, 25 do
    local guid = ("Player-2-%08d"):format(i)
    record(self, guid, ("Name%02d"):format(i), "MAGE", self.now - i, true)
  end
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  lu.assertEquals(#page.rows, 25)
  lu.assertEquals(shown(page.rows), 25)
  for i = 1, 22 do
    lu.assertTrue(self.page.Pardon(("Player-2-%08d"):format(i), 1))
  end
  lu.assertEquals(#page.rows, 25, "the rows are kept")
  lu.assertEquals(shown(page.rows), 3)
  lu.assertEquals(page.rows[1].name:GetText(), "Name23")
  lu.assertEquals(WOW.errors, {})
end

function TestReputationPage:test_a_pooled_row_keeps_nothing_of_its_last_player()
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 20, true)
  record(self, ZED, "Zed Ironfoot", "WARLOCK", self.now - 10, true)
  lu.assertTrue(self.ns.RepStore.AddNote(db(), ZED, "Zed Ironfoot", "WARLOCK", "a note", self.now))
  record(self, KAE, "Kae", "MAGE", self.now - 40, true)
  self.ns.Hub.Show("reputation")
  local page = hub().pages.reputation
  lu.assertEquals(page.rows[1].name:GetText(), "Zed Ironfoot")
  lu.assertTrue(page.rows[1].note:IsShown())
  lu.assertEquals(shown(page.rows[1].lines), 2)
  lu.assertTrue(self.page.Pardon(ZED, 1))
  lu.assertTrue(self.page.Pardon(ZED, 1))
  -- a note keeps the player, now with no points: Kae is first and Zed second, the row Zed's offenses filled before
  lu.assertEquals(page.rows[2].name:GetText(), "Zed Ironfoot")
  lu.assertEquals(shown(page.rows[2].lines), 0)
  self.page.PardonPlayer(ZED)
  _G.NeedSensePardonPlayer.confirm:Click()
  lu.assertEquals(page.rows[1].name:GetText(), "Kae")
  lu.assertFalse(page.rows[1].note:IsShown())
  lu.assertEquals(shown(page.rows[1].lines), 1)
  lu.assertFalse(page.rows[2]:IsShown())
end
