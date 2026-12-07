local lu = require("luaunit")

TestRoster = {}

local function member(unit, guid, first, last, class, level, leader)
  return { unit = unit, guid = guid, first = first, last = last, classToken = class, level = level, leader = leader }
end

local function party()
  return { raid = false, members = {
    member("player", "G-self", "Self", nil, "WARRIOR", 60, false),
    member("party1", "G-grom", "Grom", "Ironhide", "SHAMAN", 58, true),
  } }
end

function TestRoster:setUp()
  self.ns = WOW.boot()
end

function TestRoster:test_solo_roster_has_player()
  local m = self.ns.Roster.Members()
  lu.assertEquals(m["Player-1-SELF"].name, "Self")
  lu.assertEquals(m["Player-1-SELF"].unit, "player")
  lu.assertEquals(m["Player-1-SELF"].class, "WARRIOR")
end

function TestRoster:test_party_members_two_part_names()
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  local m = self.ns.Roster.Members()
  lu.assertEquals(m["G-grom"].name, "Grom Ironhide")
  lu.assertEquals(m["G-grom"].class, "SHAMAN")
  lu.assertEquals(m["G-grom"].level, 58)
  lu.assertEquals(m["G-grom"].unit, "party1")
  lu.assertEquals(m["G-self"].name, "Self") -- no last name: first alone
  lu.assertNil(tostring(m["G-grom"].name):find("-", 1, true))
end

-- Run 4: in combat the client hands addons secret GUIDs (UnitGUID("party1")).
-- A rebuild then keeps the roster it has and runs again when combat ends.
function TestRoster:test_secret_guid_keeps_roster_until_combat_ends()
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertFalse(self.ns.Roster.Waiting())
  local realGuid = UnitGUID
  UnitGUID = function(unit)
    if unit == "party1" then return "SECRET-GUID" end
    return realGuid(unit)
  end
  WOW.secrets["SECRET-GUID"] = true
  WOW.group.members[2].level = 59
  WOW.fire("UNIT_LEVEL", "party1")
  local m = self.ns.Roster.Members()
  lu.assertNil(m["SECRET-GUID"])
  lu.assertEquals(m["G-grom"].level, 58) -- the roster it had
  lu.assertTrue(self.ns.Roster.Waiting(), "Waiting says a rebuild waits (final fix 3)")
  UnitGUID = realGuid
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertEquals(self.ns.Roster.Members()["G-grom"].level, 59)
  lu.assertFalse(self.ns.Roster.Waiting())
end

function TestRoster:test_raid_units()
  local members = { member("player", "G-self", "Self", nil, "WARRIOR", 60, true) }
  for i = 1, 10 do
    members[#members + 1] = member("raid" .. i, "G-r" .. i, "Raider" .. i, nil, "MAGE", 60, false)
  end
  WOW.group = { raid = true, members = members }
  WOW.fire("GROUP_ROSTER_UPDATE")
  local m = self.ns.Roster.Members()
  lu.assertEquals(m["G-r10"].unit, "raid10")
  lu.assertEquals(m["G-r1"].name, "Raider1")
  lu.assertNotNil(m["G-self"])
end

function TestRoster:test_player_listed_as_raid_unit_appears_once()
  WOW.group = { raid = true, members = {
    member("raid1", "Player-1-SELF", "Self", nil, "WARRIOR", 60, true),
    member("raid2", "G-b", "Bob", nil, "MAGE", 60, false),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  local m, n = self.ns.Roster.Members(), 0
  for _ in pairs(m) do n = n + 1 end
  lu.assertEquals(n, 2)
  lu.assertEquals(m["Player-1-SELF"].unit, "player")
end

function TestRoster:test_leader_flag()
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  local m = self.ns.Roster.Members()
  lu.assertIs(m["G-grom"].leader, true)
  lu.assertIs(m["G-self"].leader, false)
end

function TestRoster:test_unloaded_unit_skipped_and_unknown_class_listed()
  local g = party()
  g.members[2].guid = nil
  g.members[#g.members + 1] = member("party2", "G-x", "Xan", nil, nil, nil, false)
  WOW.group = g
  WOW.fire("GROUP_ROSTER_UPDATE")
  local m = self.ns.Roster.Members()
  lu.assertNotNil(m["G-x"])
  lu.assertNil(m["G-x"].class)
  lu.assertNil(m["G-grom"])
end

function TestRoster:test_events_rebuild()
  WOW.group = party()
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertNotNil(self.ns.Roster.Members()["G-grom"])
  WOW.group.members[2].level = 59
  WOW.fire("UNIT_LEVEL", "party1")
  lu.assertEquals(self.ns.Roster.Members()["G-grom"].level, 59)
end

function TestRoster:test_session_exists_from_load()
  local s = self.ns.Roster.Session()
  lu.assertEquals(s.id, 1)
  lu.assertEquals(s.declarations, {})
  lu.assertIs(s.introDone, false)
end

function TestRoster:test_declarations_reset_on_leaving_group()
  local R = self.ns.Roster
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  R.Declare("G-grom", 262, "declared")
  R.Session().introDone = true
  local before = R.Session().id
  WOW.group = nil
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(R.Session().declarations, {})
  lu.assertIs(R.Session().introDone, false)
  WOW.group = { raid = false, members = { member("player", "G-self", "Self", nil, "WARRIOR", 60, false),
    member("party1", "G-new", "New", nil, "MAGE", 60, false) } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(R.Session().declarations, {})
  lu.assertIs(R.Session().introDone, false)
  lu.assertNil(R.Declaration("G-grom"))
  lu.assertTrue(R.Session().id > before)
end

function TestRoster:test_leaving_detected_from_roster_update_alone()
  local R = self.ns.Roster
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  R.Declare("G-grom", 262, "user")
  local id = R.Session().id
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertTrue(R.Session().id > id)
  lu.assertNil(R.Declaration("G-grom"))
end

function TestRoster:test_leaving_detected_from_entering_world()
  local R = self.ns.Roster
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  R.Declare("G-grom", 262, "user")
  WOW.group = nil
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertNil(R.Declaration("G-grom"))
end

function TestRoster:test_session_replaced_before_listeners_run()
  local R = self.ns.Roster
  local ids = {}
  R.OnChange(function() ids[#ids + 1] = R.Session().id end)
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("GROUP_ROSTER_UPDATE") -- no transition: same session
  lu.assertEquals(ids[1], 2)
  lu.assertEquals(ids[2], 2)
end

function TestRoster:test_declaration_survives_roster_change_within_group()
  local R = self.ns.Roster
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  R.Declare("G-grom", 262, "declared")
  local id = R.Session().id
  local grom = table.remove(WOW.group.members, 2) -- leaves
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(R.Members()["G-grom"])
  table.insert(WOW.group.members, grom) -- rejoins
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(R.Session().id, id)
  local spec, source = R.Declaration("G-grom")
  lu.assertEquals(spec, 262)
  lu.assertEquals(source, "declared")
  lu.assertNil(R.Declaration("G-unknown"))
end

function TestRoster:test_declare_overwrites_current_session_only()
  local R = self.ns.Roster
  R.Declare("G-a", 1, "declared")
  R.Declare("G-a", 2, "user")
  lu.assertEquals(R.Session().declarations["G-a"], { specId = 2, source = "user" })
end

function TestRoster:test_onchange_after_every_rebuild_and_errors_isolated()
  local R = self.ns.Roster
  local calls = 0
  R.OnChange(function() error("boom") end)
  R.OnChange(function() calls = calls + 1 end)
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("UNIT_LEVEL", "player")
  lu.assertEquals(calls, 2)
  lu.assertEquals(#WOW.errors, 2)
  lu.assertStrContains(WOW.errors[1], "boom")
end

function TestRoster:test_group_left_event_rejected_by_client()
  local ns = WOW.boot(function() WOW.unknownEvents.GROUP_LEFT = true end)
  local R = ns.Roster
  WOW.group = party()
  WOW.fire("GROUP_ROSTER_UPDATE")
  R.Declare("G-grom", 262, "user")
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(R.Declaration("G-grom"))
  lu.assertEquals(#WOW.errors, 0)
end

function TestRoster:test_unit_level_for_other_units_ignored()
  local calls = 0
  self.ns.Roster.OnChange(function() calls = calls + 1 end)
  WOW.fire("UNIT_LEVEL", "target")
  WOW.fire("UNIT_LEVEL", "nameplate3")
  lu.assertEquals(calls, 0)
  WOW.fire("UNIT_LEVEL", "party2")
  WOW.fire("UNIT_LEVEL", "raid40")
  WOW.fire("UNIT_LEVEL", "player")
  lu.assertEquals(calls, 3)
end

function TestRoster:test_clear_removes_a_declaration()
  local R = self.ns.Roster
  R.Declare("G-a", "SHAMAN_ENHANCEMENT", "user")
  R.Declare("G-b", "MAGE_FROST", "declared")
  R.Clear("G-a")
  lu.assertNil(R.Declaration("G-a"))
  lu.assertEquals(R.Declaration("G-b"), "MAGE_FROST")
  R.Clear("G-a") -- nothing declared: a no-op
  R.Clear("G-nobody")
  lu.assertNil(R.Declaration("G-a"))
  lu.assertEquals(R.Declaration("G-b"), "MAGE_FROST")
  lu.assertEquals(#WOW.errors, 0)
end

-- C3: names that arrive late, and empty surnames.
function TestRoster:test_unit_name_update_rebuilds()
  WOW.group = party()
  WOW.group.members[2].first, WOW.group.members[2].last = "Unknown", nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(self.ns.Roster.Members()["G-grom"].name, "Unknown")
  WOW.group.members[2].first, WOW.group.members[2].last = "Grom", "Ironhide"
  WOW.fire("UNIT_NAME_UPDATE", "party1")
  lu.assertEquals(self.ns.Roster.Members()["G-grom"].name, "Grom Ironhide")
  local calls = 0
  self.ns.Roster.OnChange(function() calls = calls + 1 end)
  WOW.fire("UNIT_NAME_UPDATE", "target")
  WOW.fire("UNIT_NAME_UPDATE", "nameplate2")
  lu.assertEquals(calls, 0)
  WOW.fire("UNIT_NAME_UPDATE", "player")
  WOW.fire("UNIT_NAME_UPDATE", "raid12")
  lu.assertEquals(calls, 2)
end

function TestRoster:test_unit_name_update_rejected_is_fine()
  local ns = WOW.boot(function() WOW.unknownEvents.UNIT_NAME_UPDATE = true end)
  lu.assertEquals(ns.Addon.Rejected(), { "UNIT_NAME_UPDATE" })
  lu.assertNotNil(ns.Roster.Members()["Player-1-SELF"])
  lu.assertEquals(#WOW.errors, 0)
end

function TestRoster:test_empty_surname_counts_as_none()
  WOW.group = party()
  WOW.group.members[2].last = ""
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(self.ns.Roster.Members()["G-grom"].name, "Grom")
end
