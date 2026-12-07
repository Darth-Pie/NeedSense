-- Game/MasterLoot.lua (master-loot design 6.1, 6.2, 6.4): the loot method,
-- the master looter, the threshold, which items count, the loot window and
-- who is online.
local lu = require("luaunit")

TestMasterLoot = {}

local function member(unit, guid, first, class, connected)
  return { unit = unit, guid = guid, first = first, classToken = class or "MAGE", level = 60, connected = connected }
end

-- The player and party1, party2.
local function party(p2connected)
  return { raid = false, members = {
    member("player", "G-self", "Self", "WARRIOR"),
    member("party1", "G-p1", "Pia"),
    member("party2", "G-p2", "Pom", "PRIEST", p2connected),
  } }
end

-- raid1..raid3, the player being raid2 (as the client lists a raid: the
-- player is one of the raid units and "player" too).
local function raid()
  return { raid = true, members = {
    member("raid1", "G-r1", "Rai"),
    member("raid2", "Player-1-SELF", "Self", "WARRIOR"),
    member("raid3", "G-r3", "Rho"),
  } }
end

function TestMasterLoot:setUp()
  self.ns = WOW.boot()
end

local function join(group)
  WOW.group = group
  WOW.fire("GROUP_ROSTER_UPDATE")
end

function TestMasterLoot:test_state_enum_number_and_string()
  local ML = self.ns.MasterLoot
  join(party())
  Enum = { LootMethod = { Masterlooter = 7 } }
  WOW.lootMethod = { method = 7, party = 1 }
  lu.assertTrue(ML.State().master)
  WOW.lootMethod = { method = 2, party = 1 }
  lu.assertFalse(ML.State().master) -- with the enum, 2 is some other method
  Enum = nil
  lu.assertTrue(ML.State().master)
  WOW.lootMethod = { method = "master", party = 1 }
  lu.assertTrue(ML.State().master)
  for _, m in ipairs({ "group", 3, "freeforall" }) do
    WOW.lootMethod = { method = m, party = 1 }
    lu.assertFalse(ML.State().master, tostring(m))
    lu.assertNil(ML.State().looter, tostring(m))
  end
end

function TestMasterLoot:test_state_without_or_raising_api()
  local ML = self.ns.MasterLoot
  join(party())
  WOW.lootMethod = { method = "master", party = 1 }
  lu.assertTrue(ML.State().master) -- control
  C_PartyInfo = nil
  lu.assertFalse(ML.State().master)
  C_PartyInfo = { GetLootMethod = function() error("not on this client") end }
  lu.assertFalse(ML.State().master)
  C_PartyInfo = {}
  lu.assertFalse(ML.State().master)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLoot:test_looter_from_party_index()
  local ML = self.ns.MasterLoot
  join(party())
  WOW.lootMethod = { method = "master", party = 0 }
  lu.assertEquals(ML.State().looter, "G-self")
  WOW.lootMethod = { method = "master", party = 2 }
  lu.assertEquals(ML.State().looter, "G-p2")
end

function TestMasterLoot:test_looter_from_raid_index()
  local ML = self.ns.MasterLoot
  join(raid())
  WOW.lootMethod = { method = "master", party = 0, raid = 3 }
  lu.assertEquals(ML.State().looter, "G-r3")
end

-- The roster lists the player once, as "player"; a raid index naming the
-- player still resolves (through the unit's GUID, a roster member's).
function TestMasterLoot:test_looter_is_the_player_in_a_raid()
  local ML = self.ns.MasterLoot
  join(raid())
  lu.assertEquals(self.ns.Roster.Members()["Player-1-SELF"].unit, "player")
  WOW.lootMethod = { method = "master", party = 0, raid = 2 }
  lu.assertEquals(ML.State().looter, "Player-1-SELF")
end

function TestMasterLoot:test_looter_unresolved()
  local ML = self.ns.MasterLoot
  join(party())
  WOW.lootMethod = { method = "master", party = 5 }
  local s = ML.State()
  lu.assertTrue(s.master)
  lu.assertNil(s.looter)
  WOW.lootMethod = { method = "master" }
  lu.assertNil(ML.State().looter)
  -- a GUID the roster does not hold (a secret one, in combat) is not used
  WOW.secrets["G-p2"] = true
  WOW.lootMethod = { method = "master", party = 2 }
  local realMembers = self.ns.Roster.Members
  self.ns.Roster.Members = function() return {} end
  lu.assertNil(ML.State().looter)
  self.ns.Roster.Members = realMembers
end

function TestMasterLoot:test_threshold_present_and_missing()
  local ML = self.ns.MasterLoot
  lu.assertEquals(ML.State().threshold, 2)
  WOW.lootThreshold = 4
  lu.assertEquals(ML.State().threshold, 4)
  WOW.lootThreshold = nil
  lu.assertNil(ML.State().threshold)
  WOW.lootThreshold = 3
  GetLootThreshold = nil
  lu.assertNil(ML.State().threshold)
  GetLootThreshold = function() error("no") end
  lu.assertNil(ML.State().threshold)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLoot:test_counts()
  local ML = self.ns.MasterLoot
  local state = { master = true, looter = "G-self", threshold = 3 }
  local bop = { slot = "CHEST", quality = 3, bop = true }
  local boe = { slot = "CHEST", quality = 4, bop = false }
  lu.assertTrue(ML.Counts(bop, state))
  lu.assertTrue(ML.Counts(boe, state))
  lu.assertFalse(ML.Counts({ slot = "INVTYPE_BAG", quality = 4, bop = true }, state))
  lu.assertFalse(ML.Counts({ slot = "CHEST", quality = 2, bop = true }, state))
  lu.assertFalse(ML.Counts(bop, { master = true, looter = "G-self" }))
  lu.assertFalse(ML.Counts(bop, { master = false, threshold = 3 }))
  lu.assertFalse(ML.Counts({ slot = "CHEST", bop = true }, state)) -- quality unknown
end

function TestMasterLoot:test_loot_window_open()
  local ML = self.ns.MasterLoot
  lu.assertFalse(ML.LootWindowOpen())
  WOW.fire("LOOT_OPENED")
  lu.assertTrue(ML.LootWindowOpen())
  WOW.fire("LOOT_CLOSED")
  lu.assertFalse(ML.LootWindowOpen())
end

function TestMasterLoot:test_present_leaves_out_offline()
  local ML = self.ns.MasterLoot
  join(party(false))
  local players = { { guid = "G-self" }, { guid = "G-p1" }, { guid = "G-p2" }, { guid = "G-gone" } }
  local present = ML.Present(players)
  lu.assertEquals(present, { { guid = "G-self" }, { guid = "G-p1" }, { guid = "G-gone" } })
  lu.assertEquals(#players, 4) -- a new list
  UnitIsConnected = nil
  lu.assertEquals(ML.Present(players), players)
end
