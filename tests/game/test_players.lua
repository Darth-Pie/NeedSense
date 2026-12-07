local lu = require("luaunit")

TestPlayers = {}

local function member(unit, guid, first, class, role)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, role = role }
end

function TestPlayers:setUp()
  self.ns = WOW.boot()
  local specs = self.ns.Data.Specs
  specs.SHAMAN_ENHANCEMENT.specIds = { 9001 }
  specs.SHAMAN_RESTORATION.specIds = { 9002 }
  WOW.group = { raid = false, members = {
    member("player", "G-self", "Self", "WARRIOR", "TANK"),
    member("party1", "G-grom", "Grom", "SHAMAN", "NONE"),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
end

function TestPlayers:cache(guid, specID, complete, items)
  self.ns.Inspect.Get = function(g)
    if g == guid then return { at = 0, specID = specID, items = items or {}, complete = complete } end
  end
end

function TestPlayers:test_build_uses_spec_id()
  self:cache("G-grom", 9001, true, { HEAD = { link = "[H]", stats = { STR = 5 } } })
  local p = self.ns.Players.Build("G-grom")
  lu.assertEquals(p.name, "Grom")
  lu.assertEquals(p.class, "SHAMAN")
  lu.assertEquals(p.level, 60)
  lu.assertEquals(p.talentSpec, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(p.lootSpec, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(p.lootSpecSource, "talents")
  lu.assertFalse(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ENHANCEMENT" })
  lu.assertTrue(p.inspected)
  lu.assertEquals(p.equipped.HEAD.link, "[H]")
end

function TestPlayers:test_declaration_overrides_talents_but_keeps_talentSpec()
  self:cache("G-grom", 9002, true)
  self.ns.Roster.Declare("G-grom", "SHAMAN_ENHANCEMENT", "declared")
  local p = self.ns.Players.Build("G-grom")
  lu.assertEquals(p.lootSpec, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(p.lootSpecSource, "declared")
  lu.assertEquals(p.talentSpec, "SHAMAN_RESTORATION")
  lu.assertFalse(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ENHANCEMENT" })
end

-- TalentGuess: what Build gives a member with no declaration, whether or not one is declared.
function TestPlayers:test_talent_guess_ignores_declaration()
  self:cache("G-grom", 4242, true)
  local undeclared = self.ns.Players.Build("G-grom")
  self.ns.Roster.Declare("G-grom", "SHAMAN_ENHANCEMENT", "user")
  local talentSpec, roleUnclear, candidates = self.ns.Players.TalentGuess("G-grom")
  lu.assertNil(talentSpec)
  lu.assertTrue(roleUnclear)
  lu.assertEquals(candidates, undeclared.candidateSpecs)
  lu.assertTrue(#candidates > 1)
  lu.assertEquals(self.ns.Players.Build("G-grom").candidateSpecs, { "SHAMAN_ENHANCEMENT" },
    "control: Build still gives the declaration")
  self:cache("G-grom", 9002, true)
  lu.assertEquals({ self.ns.Players.TalentGuess("G-grom") }, { "SHAMAN_RESTORATION", false, { "SHAMAN_RESTORATION" } })
  lu.assertNil(self.ns.Players.TalentGuess("G-nobody"))
end

function TestPlayers:test_unknown_spec_id_role_unclear()
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertNil(p.lootSpec)
  lu.assertEquals(p.lootSpecSource, "talents")
  lu.assertTrue(p.roleUnclear)
  lu.assertTrue(#p.candidateSpecs > 1)
end

function TestPlayers:test_no_cache_entry()
  self.ns.Inspect.Get = function() return nil end
  local p = self.ns.Players.Build("G-grom")
  lu.assertFalse(p.inspected)
  lu.assertEquals(p.equipped, {})
  lu.assertNil(p.talentSpec)
end

function TestPlayers:test_not_inspected_until_complete()
  self:cache("G-grom", 9001, false, { HEAD = { link = "[H]", stats = {} } })
  local p = self.ns.Players.Build("G-grom")
  lu.assertFalse(p.inspected)
  lu.assertEquals(p.equipped.HEAD.link, "[H]")
  self:cache("G-grom", 9001, true, { HEAD = { link = "[H]", stats = {} } })
  lu.assertTrue(self.ns.Players.Build("G-grom").inspected)
end

-- Final review C1: Build sets gearStale on every Player, true unless Inspect.Current says the cached gear is current.
-- `inspected` is left alone (advice reads it); the every-spec judge reads gearStale. Snapshot copies it.
function TestPlayers:test_gear_stale_comes_from_inspect_current()
  self:cache("G-grom", 9001, true, { HEAD = { link = "[H]", stats = {} } })
  self.ns.Inspect.Current = function(g) return g == "G-grom" end
  local p = self.ns.Players.Build("G-grom")
  lu.assertTrue(p.inspected)
  lu.assertIs(p.gearStale, false)
  self.ns.Inspect.Current = function() return false end
  p = self.ns.Players.Build("G-grom")
  lu.assertTrue(p.inspected, "advice still sees the complete entry")
  lu.assertIs(p.gearStale, true)
  local grom
  for _, s in ipairs(self.ns.Players.Snapshot()) do
    if s.guid == "G-grom" then grom = s end
  end
  lu.assertIs(grom.gearStale, true)
end

function TestPlayers:test_unknown_guid_and_unknown_class_give_nil()
  lu.assertNil(self.ns.Players.Build("G-nobody"))
  WOW.group.members[2].classToken = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(self.ns.Players.Build("G-grom"))
  local snap = self.ns.Players.Snapshot()
  lu.assertEquals(#snap, 1)
  lu.assertEquals(snap[1].guid, "G-self")
end

function TestPlayers:test_assigned_role_settles_shared_spec_id()
  local ns = self.ns
  ns.Data.Specs.DRUID_FERAL_TANK.specIds = { 9100 }
  ns.Data.Specs.DRUID_FERAL_DPS.specIds = { 9100 }
  WOW.group.members[2].classToken = "DRUID"
  self:cache("G-grom", 9100, true)
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertTrue(ns.Players.Build("G-grom").roleUnclear)
  WOW.group.members[2].role = "TANK"
  lu.assertEquals(ns.Players.Build("G-grom").talentSpec, "DRUID_FERAL_TANK")
  WOW.group.members[2].role = "DAMAGER"
  lu.assertEquals(ns.Players.Build("G-grom").talentSpec, "DRUID_FERAL_DPS")
end

function TestPlayers:test_missing_role_api_means_no_role()
  local ns = self.ns
  ns.Data.Specs.DRUID_FERAL_TANK.specIds = { 9100 }
  ns.Data.Specs.DRUID_FERAL_DPS.specIds = { 9100 }
  WOW.group.members[2].classToken = "DRUID"
  WOW.group.members[2].role = "TANK"
  WOW.fire("GROUP_ROSTER_UPDATE")
  self:cache("G-grom", 9100, true)
  UnitGroupRolesAssigned = nil
  local p = ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
end

function TestPlayers:test_snapshot_sorted_by_name_then_guid()
  WOW.group.members[#WOW.group.members + 1] = member("party2", "G-a2", "Grom", "MAGE", "NONE")
  WOW.group.members[#WOW.group.members + 1] = member("party3", "G-a1", "Grom", "MAGE", "NONE")
  WOW.fire("GROUP_ROSTER_UPDATE")
  local order = {}
  for i, p in ipairs(self.ns.Players.Snapshot()) do order[i] = p.guid end
  lu.assertEquals(order, { "G-a1", "G-a2", "G-grom", "G-self" })
end

function TestPlayers:test_solo_snapshot_is_just_the_player()
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  local snap = self.ns.Players.Snapshot()
  lu.assertEquals(#snap, 1)
  lu.assertEquals(snap[1].guid, "Player-1-SELF")
end

function TestPlayers:test_snapshot_is_isolated_from_later_changes()
  local ns = self.ns
  local item = { link = "[H]", stats = { STR = 5 } }
  local entry = { at = 0, specID = 9001, items = { HEAD = item }, complete = true }
  ns.Inspect.Get = function(g) if g == "G-grom" then return entry end end
  local snap = ns.Players.Snapshot()
  local grom
  for _, p in ipairs(snap) do if p.guid == "G-grom" then grom = p end end
  -- changes after the snapshot do not show through
  item.stats.STR = 99
  entry.items.CHEST = { link = "[C]", stats = {} }
  ns.Roster.Declare("G-grom", "SHAMAN_RESTORATION", "user")
  WOW.group.members[2].first = "Renamed"
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(grom.equipped.HEAD.stats.STR, 5)
  lu.assertNil(grom.equipped.CHEST)
  lu.assertEquals(grom.lootSpec, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(grom.name, "Grom")
  -- edits to the snapshot do not reach the cache or the next snapshot
  grom.equipped.HEAD.stats.STR = 1
  grom.candidateSpecs[1] = "X"
  lu.assertEquals(item.stats.STR, 99)
  lu.assertNotNil(grom.equipped.HEAD)
  lu.assertNotIs(grom.equipped.HEAD, item)
  lu.assertNotIs(grom.equipped, entry.items)
end

-- P41: a spec ID the table doesn't know is asked of the client.
function TestPlayers:test_unknown_spec_id_resolved_through_client()
  WOW.specInfo[4242] = { name = "Restoration", role = "HEALER", classFile = "SHAMAN" }
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertEquals(p.talentSpec, "SHAMAN_RESTORATION")
  lu.assertEquals(p.lootSpec, "SHAMAN_RESTORATION")
  lu.assertFalse(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_RESTORATION" })
end

function TestPlayers:test_client_role_alone_resolves()
  -- a name the data doesn't use: the shaman's one healer spec by role
  WOW.specInfo[4242] = { name = "Tidecaller", role = "HEALER", classFile = "SHAMAN" }
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertEquals(p.talentSpec, "SHAMAN_RESTORATION")
  lu.assertFalse(p.roleUnclear)
  -- DAMAGER maps to DPS: two shaman DPS specs, still a guess between them
  WOW.specInfo[4242] = { name = "Tidecaller", role = "DAMAGER", classFile = "SHAMAN" }
  p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ELEMENTAL", "SHAMAN_ENHANCEMENT" })
end

-- Forever's answers (probe pass 2, 2026-12-01): one ID per class, named after
-- the class, role DAMAGER for every class. Neither tells the spec.
function TestPlayers:test_forever_class_id_keeps_every_spec_a_candidate()
  WOW.specInfo[1489] = { name = "Shaman", role = "DAMAGER", classFile = "SHAMAN" }
  self:cache("G-grom", 1489, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ELEMENTAL", "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestPlayers:test_forever_class_id_does_not_settle_a_priest_as_shadow()
  WOW.group.members[2].classToken = "PRIEST"
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.specInfo[1487] = { name = "Priest", role = "DAMAGER", classFile = "PRIEST" }
  self:cache("G-grom", 1487, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertNil(p.lootSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "PRIEST_DISCIPLINE", "PRIEST_HOLY", "PRIEST_SHADOW" })
end

function TestPlayers:test_client_answer_for_another_class_ignored()
  WOW.specInfo[4242] = { name = "Frost", role = "DAMAGER", classFile = "MAGE" }
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ELEMENTAL", "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestPlayers:test_client_without_spec_info_api()
  WOW.specInfo[4242] = { name = "Restoration", role = "HEALER", classFile = "SHAMAN" }
  GetSpecializationInfoByID = nil
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(p.candidateSpecs, { "SHAMAN_ELEMENTAL", "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestPlayers:test_spec_info_api_error_behaves_as_without()
  GetSpecializationInfoByID = function() error("boom") end
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
  lu.assertEquals(WOW.errors, {})
end

function TestPlayers:test_spec_info_without_name_behaves_as_without()
  WOW.specInfo[4242] = { role = "HEALER", classFile = "SHAMAN" }
  self:cache("G-grom", 4242, true)
  local p = self.ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
end

function TestPlayers:test_spec_id_table_wins_over_client()
  WOW.specInfo[9001] = { name = "Restoration", role = "HEALER", classFile = "SHAMAN" }
  self:cache("G-grom", 9001, true)
  lu.assertEquals(self.ns.Players.Build("G-grom").talentSpec, "SHAMAN_ENHANCEMENT")
end

function TestPlayers:test_spec_id_zero_not_asked()
  local asked = 0
  GetSpecializationInfoByID = function() asked = asked + 1 end
  self:cache("G-grom", 0, true)
  self.ns.Players.Build("G-grom")
  lu.assertEquals(asked, 0)
end

function TestPlayers:test_shared_table_entry_wins_over_client()
  -- the table knows 9100 (bear and cat share it): the client isn't asked
  local ns = self.ns
  ns.Data.Specs.DRUID_FERAL_TANK.specIds = { 9100 }
  ns.Data.Specs.DRUID_FERAL_DPS.specIds = { 9100 }
  WOW.group.members[2].classToken = "DRUID"
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.specInfo[9100] = { name = "Feral", role = "TANK", classFile = "DRUID" }
  self:cache("G-grom", 9100, true)
  local p = ns.Players.Build("G-grom")
  lu.assertNil(p.talentSpec)
  lu.assertTrue(p.roleUnclear)
end

function TestPlayers:test_snapshot_sort_tolerates_a_nil_name()
  WOW.group.members[#WOW.group.members + 1] = member("party2", "G-noname", nil, "MAGE", "NONE")
  WOW.fire("GROUP_ROSTER_UPDATE")
  local snap = self.ns.Players.Snapshot()
  lu.assertEquals(#snap, 3)
  lu.assertEquals(snap[1].guid, "G-noname") -- a nil name sorts as ""
  lu.assertEquals(snap[2].guid, "G-grom")
end
