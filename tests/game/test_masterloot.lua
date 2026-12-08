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

-- Awards in the loot log, on the real path (master-loot design 6.4, 6.5) -------------------------------------------
-- As tests/game/test_reppath.lua: the fake client's gear -> Inspect -> Players.Snapshot -> ItemReader -> Rank ->
-- EverySpec.JudgeAward -> RepTracker -> RepStore, on the generated Data. Leaf (the user, a mage), Zed (party1, a
-- warlock), Kaelith (party2, a mage) and Rook (party3, a warrior) in a party inside Maraudon. An award is the receive
-- line every member sees. Every assertion is on NeedSenseDB. A case that must store nothing is followed by a control
-- that differs from it in the one thing the case is about. Names and GUIDs are invented.
TestMasterLootAwards = {}

local SELF, ZED, KAE, ROOK = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003", "Player-1-00000004"
local ORDER = { SELF, ZED, KAE, ROOK }
local FIRST = { [SELF] = "Leaf", [ZED] = "Zed", [KAE] = "Kaelith", [ROOK] = "Rook" }
local CLASS = { [SELF] = "MAGE", [ZED] = "WARLOCK", [KAE] = "MAGE", [ROOK] = "WARRIOR" }
local PARTY = { [SELF] = 0, [ZED] = 1, [KAE] = 2, [ROOK] = 3 } -- C_PartyInfo.GetLootMethod's party index

-- On the robe: Kaelith +2%, Zed +100%, Leaf nothing; Rook (a warrior) has no use for spell damage.
local BAD = { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" }

local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end

-- An item registered under its API link and its chat link, as the client reads either.
local function register(id, name, fields)
  local api, chat = apiLink(id, name), chatLink(id, name)
  fields.name = name
  local copy = {}
  for k, v in pairs(fields) do copy[k] = v end
  WOW.items[api], WOW.items[chat] = fields, copy
  return { api = api, chat = chat, name = name }
end

local SD = "Equip: Increases damage and healing done by magical spells and effects by up to %d."

-- A cloth chest with spell damage `sd`; bindType 2 is Bind on Equip.
local function cloth(id, name, sd, bindType)
  bindType = bindType or 1
  return register(id, name, { quality = 3, minLevel = 50, equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    bindType = bindType,
    lines = { name, bindType == 2 and "Binds when equipped" or "Binds when picked up", SD:format(sd) } })
end

-- A plate chest with `n` Strength and `n` Stamina: from one to another every warrior spec gains the same share.
local function plate(id, name, n)
  return register(id, name, { quality = 3, minLevel = 50, equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4,
    bindType = 1, lines = { name, "Binds when picked up", "+" .. n .. " Strength", "+" .. n .. " Stamina" } })
end

local function makeItems()
  return {
    robe = cloth(71001, "Robe of Embers", 100), -- the drop
    boe = cloth(71011, "Tunic of Embers", 100, 2), -- the robe's twin, Bind on Equip
    boeNone = cloth(71012, "Tunic of Fifty", 50, 2), -- Bind on Equip; no one gains
    boe61 = cloth(71013, "Tunic of Sixty One", 61, 2), -- Bind on Equip; Zed +22%
    sd40 = cloth(71008, "Vest of Forty", 40),
    sd50 = cloth(71003, "Vest of Fifty", 50),
    sd98 = cloth(71002, "Vest of Ninety Eight", 98),
    sd120 = cloth(71005, "Vest of One Twenty", 120),
    plate65 = plate(72001, "Breastplate of Ash", 65), -- Rook +30%
    plate56 = plate(72002, "Breastplate of Cinders", 56), -- Rook +12%
    plate50 = plate(72003, "Old Breastplate", 50), -- what Rook wears
    pattern = register(73001, "Pattern: Robe of Embers", { quality = 3, minLevel = 50, equipLoc = "", classID = 9,
      subclassID = 2, bindType = 1, lines = { "Pattern: Robe of Embers", "Binds when picked up" } }),
  }
end

local answered = 0 -- WOW.inspects answered so far (boot resets it)

local function answerNew()
  while answered < #WOW.inspects do
    answered = answered + 1
    WOW.fire("INSPECT_READY", WOW.inspects[answered].guid)
  end
end

-- Answers every inspect the queue has sent or sends, for `seconds` of fake time.
local function answerInspects(seconds)
  answerNew()
  local t = 0
  while t < seconds do
    WOW.advance(2.5)
    t = t + 2.5
    answerNew()
  end
end

-- chests: { [guid] = item key } (Rook wears plate50 unless given); everyone is inspected.
local function boot(self, chests)
  answered = 0
  self.ns = WOW.boot(function()
    self.items = makeItems()
    for _, guid in ipairs(ORDER) do
      WOW.inspectable[guid] = { slots = { [5] = self.items[chests[guid] or "plate50"].api } }
    end
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_LOGIN")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  local members = {}
  for i, guid in ipairs(ORDER) do
    members[i] = { unit = i == 1 and "player" or ("party" .. (i - 1)), guid = guid, first = FIRST[guid],
      classToken = CLASS[guid], level = 60 }
  end
  WOW.group = { raid = false, members = members }
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("PLAYER_ENTERING_WORLD")
  answerInspects(50)
  for _, guid in ipairs(ORDER) do
    local e = self.ns.Inspect.Get(guid)
    lu.assertTrue(e ~= nil and e.complete == true, "control: " .. guid .. " inspected")
  end
end

local function chat(line, guid) WOW.fire("CHAT_MSG_LOOT", line, "", "", "", "", "", 0, 0, "", 0, 7, guid) end

-- The line every member sees when `to` receives item `it`.
local function receive(to, it)
  if to == SELF then
    chat("You receive loot: " .. it.chat .. ".", to)
  else
    chat(FIRST[to] .. " receives loot: " .. it.chat .. ".", to)
  end
  WOW.advance(0.1)
end

local function master(looter) WOW.lootMethod = { method = 2, party = PARTY[looter] } end

-- Under master loot, `looter` gives item `it` to `to`, 3 s after whatever came before (as a master looter hands items
-- out; within Defaults.mlRepeatSec the same item to the same player is the same line printed again).
local function award(looter, to, it)
  master(looter)
  WOW.advance(3)
  receive(to, it)
end

-- A group roll of item `key` (handle = rollID): Kaelith Needs it and wins it, and then receives it, as the client
-- prints. opts.noWin: no winner (and so nothing received); opts.noReceive: no receive line.
local function roll(self, handle, key, opts)
  opts = opts or {}
  local it = self.items[key]
  WOW.rolls[handle] = { link = it.api, name = it.name, quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", handle, 60000, handle)
  WOW.advance(0.1) -- the Rolls queue judges on the next frame
  local H = "|HlootHistory:" .. handle .. "|h[Loot]|h: "
  chat(H .. "Kaelith has selected Need for: " .. it.chat, KAE)
  if not opts.noWin then
    chat(H .. "Kaelith won: " .. it.chat, KAE)
    if not opts.noReceive then receive(KAE, it) end
  end
  WOW.fire("LOOT_ROLLS_COMPLETE", handle)
  WOW.advance(5)
end

local function records()
  local out = {}
  for _, run in ipairs(NeedSenseDB.loot.runs) do
    for _, r in ipairs(run.rolls) do out[#out + 1] = r end
  end
  return out
end

local function masterRecords()
  local out = {}
  for _, r in ipairs(records()) do
    if r.master then out[#out + 1] = r end
  end
  return out
end

local function stored() return NeedSenseDB.reputation.players end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = deepCopy(x) end
  return t
end

function TestMasterLootAwards:test_award_creates_one_master_record()
  boot(self, BAD)
  award(ZED, KAE, self.items.robe)
  local all = records()
  lu.assertEquals(#all, 1)
  local r = all[1]
  lu.assertIs(r.master, true)
  lu.assertTrue(r.handle < 0)
  lu.assertEquals(NeedSenseDB.loot.nextAward, r.handle)
  lu.assertEquals(r.winner, KAE)
  lu.assertEquals(r.looter, ZED)
  lu.assertIs(r.done, true)
  lu.assertIs(r.shared, false)
  lu.assertIs(r.bop, true)
  lu.assertNil(r.encounterID)
  lu.assertEquals(r.itemLink, self.items.robe.chat)
  lu.assertEquals(r.choices, { [KAE] = { name = "Kaelith", class = "MAGE" } })
  local rows = {}
  for _, g in ipairs(r.gains) do rows[g.guid] = true end
  lu.assertEquals(rows, { [SELF] = true, [ZED] = true, [KAE] = true, [ROOK] = true })
  lu.assertEquals(r.read.slot, "CHEST")
  lu.assertNotNil(r.gearAt)
  -- the next award takes the next key down
  award(ZED, KAE, self.items.robe)
  lu.assertEquals(#records(), 2)
  lu.assertEquals(records()[2].handle, r.handle - 1)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_nothing_for_nongear_low_quality_no_threshold_group_loot_solo()
  boot(self, BAD)
  local robe = self.items.robe
  award(ROOK, KAE, self.items.pattern)
  lu.assertEquals(#masterRecords(), 0, "not gear")
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 1, "control: gear")
  WOW.lootThreshold = 4
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 1, "below the threshold")
  WOW.lootThreshold = 3
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 2, "control: at the threshold")
  WOW.lootThreshold = nil
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 2, "no threshold known")
  WOW.lootThreshold = 2
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 3, "control: a threshold")
  WOW.lootMethod = { method = "group" }
  receive(KAE, robe)
  lu.assertEquals(#masterRecords(), 3, "group loot")
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 4, "control: master loot")
  local group = WOW.group
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  award(ROOK, KAE, robe)
  lu.assertEquals(records(), {}, "solo")
  WOW.group = group
  WOW.fire("GROUP_ROSTER_UPDATE")
  award(ROOK, KAE, robe)
  lu.assertEquals(#masterRecords(), 1, "control: in a group")
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_boe_award_listed_and_judged()
  boot(self, BAD)
  award(ROOK, KAE, self.items.boe)
  local r = masterRecords()[1]
  lu.assertNotNil(r)
  lu.assertIs(r.bop, false)
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertEquals(stored()[ROOK].offenses[1].itemName, "Tunic of Embers")
end

function TestMasterLootAwards:test_own_looting_is_not_an_award()
  boot(self, BAD)
  master(ROOK)
  WOW.fire("LOOT_OPENED")
  receive(SELF, self.items.robe)
  lu.assertEquals(records(), {}, "Leaf's own looting")
  WOW.fire("LOOT_CLOSED")
  WOW.advance(3)
  receive(SELF, self.items.robe)
  lu.assertEquals(#masterRecords(), 1, "control: the window closed")
  lu.assertEquals(masterRecords()[1].winner, SELF)
  -- the master looter's own window is open while they hand items out: an award to themselves is one
  master(SELF)
  WOW.advance(3)
  WOW.fire("LOOT_OPENED")
  receive(SELF, self.items.robe)
  lu.assertEquals(#masterRecords(), 2, "the master looter's own award")
  WOW.fire("LOOT_CLOSED")
end

function TestMasterLootAwards:test_bad_award_records_master_looter()
  boot(self, BAD)
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(count(stored()), 1, "only Rook is stored")
  local p = stored()[ROOK]
  lu.assertEquals(#p.offenses, 1)
  lu.assertEquals(p.name, "Rook")
  lu.assertEquals(p.class, "WARRIOR")
  local o = p.offenses[1]
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  lu.assertIs(o.asLooter, true)
  lu.assertIs(o.won, true)
  lu.assertEquals(o.points, 1.0)
  lu.assertEquals(o.itemName, "Robe of Embers")
  lu.assertEquals(o.best.name, "Zed")
  local r = masterRecords()[1]
  lu.assertEquals(r.marks[ROOK].type, "BIGGER_UPGRADE")
  lu.assertIs(r.marks[ROOK].asLooter, true)
  lu.assertNil(r.marks[KAE])
  lu.assertEquals(WOW.errors, {})
end

-- Control run: Kaelith Needs the robe (an offense) and a vest she gains 22% on (none), then the robe again. Then the
-- same run with a bad award to her before the third Need: her entry and her third Need's offense are the same.
function TestMasterLootAwards:test_recipient_entry_and_rule2_state_untouched()
  boot(self, BAD)
  roll(self, 100, "robe")
  roll(self, 101, "sd120")
  roll(self, 102, "robe")
  local want = stored()[KAE].offenses[2]
  lu.assertNotNil(want, "control: the third Need is an offense")
  boot(self, BAD)
  roll(self, 100, "robe")
  roll(self, 101, "sd120")
  lu.assertEquals(#stored()[KAE].offenses, 1, "control: one stored offense and two Needs before the award")
  local before = deepCopy(stored()[KAE])
  award(ROOK, KAE, self.items.robe)
  local r = masterRecords()[1]
  lu.assertNotNil(r.marks and r.marks[ROOK], "control: the award was bad")
  lu.assertNil(r.marks[KAE])
  lu.assertEquals(stored()[KAE], before)
  WOW.lootMethod = { method = "group" }
  roll(self, 102, "robe")
  local got = stored()[KAE].offenses[2]
  lu.assertNotNil(got)
  lu.assertEquals(got.type, want.type)
  lu.assertEquals(got.why, want.why)
  lu.assertEquals(got.points, want.points)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_users_own_guid_as_looter_marks_but_records_nothing()
  boot(self, BAD)
  award(SELF, KAE, self.items.robe)
  local r = masterRecords()[1]
  lu.assertEquals(r.looter, SELF)
  lu.assertEquals(r.marks[SELF].type, "BIGGER_UPGRADE")
  lu.assertIs(r.marks[SELF].asLooter, true)
  lu.assertEquals(stored(), {})
end

function TestMasterLootAwards:test_non_user_award()
  boot(self, BAD)
  award(ZED, KAE, self.items.plate56)
  lu.assertEquals(#masterRecords(), 1, "control: listed")
  lu.assertEquals(stored(), {}, "Rook +12%: no big upgrade given away")
  award(ZED, KAE, self.items.plate65)
  lu.assertEquals(count(stored()), 1)
  local o = stored()[ZED].offenses[1]
  lu.assertEquals(o.why, "unusable")
  lu.assertEquals(o.best.name, "Rook")
  lu.assertIs(o.asLooter, true)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_self_award_listed_only()
  boot(self, { [SELF] = "sd120", [ZED] = "sd98", [KAE] = "sd50" })
  award(ZED, ZED, self.items.robe)
  local r = masterRecords()[1]
  lu.assertEquals(r.winner, ZED)
  lu.assertEquals(r.looter, ZED)
  lu.assertNil(r.marks)
  lu.assertEquals(stored(), {})
  award(ZED, ROOK, self.items.robe) -- control: the same looter gives it to Rook while Kaelith gains +100%
  lu.assertEquals(#stored()[ZED].offenses, 1)
end

function TestMasterLootAwards:test_offline_member_left_out()
  boot(self, BAD)
  WOW.group.members[2].connected = false -- Zed, the only one who gains 15% or more
  award(ROOK, KAE, self.items.robe)
  local r = masterRecords()[1]
  lu.assertEquals(#r.gains, 3)
  for _, g in ipairs(r.gains) do lu.assertNotEquals(g.guid, ZED) end
  lu.assertEquals(stored(), {})
  WOW.group.members[2].connected = nil
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#stored()[ROOK].offenses, 1, "control: Zed online")
end

-- Final review I5: Zed, the only one who gains 15% or more, is out of this client's view (outside the instance, or far
-- off): the master looter may not have been able to give him the item, so nothing is recorded; the gains list him.
function TestMasterLootAwards:test_gainer_out_of_view_left_out_of_the_judgement()
  boot(self, BAD)
  WOW.group.members[2].visible = false
  award(ROOK, KAE, self.items.robe)
  local r = masterRecords()[1]
  lu.assertEquals(#r.gains, 4, "listed with every gain")
  lu.assertNil(r.marks)
  lu.assertEquals(stored(), {})
  WOW.group.members[2].visible = nil
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#stored()[ROOK].offenses, 1, "control: Zed in view")
  WOW.group.members[3].visible = false -- the recipient out of view: not judged
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#stored()[ROOK].offenses, 1, "Kaelith out of view")
  WOW.group.members[3].visible = nil
  local visible = UnitIsVisible
  UnitIsVisible = nil -- a client without the function judges nothing
  award(ROOK, KAE, self.items.robe)
  UnitIsVisible = visible
  lu.assertEquals(#stored()[ROOK].offenses, 1, "no UnitIsVisible")
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#stored()[ROOK].offenses, 2, "control: all in view")
  lu.assertEquals(WOW.errors, {})
end

-- test_reppath's C1: Zed, the only one who gains 15% or more, changes chest and cannot be re-read.
function TestMasterLootAwards:test_stale_other_records_nothing_until_reread()
  boot(self, BAD)
  WOW.inspectable[ZED].inRange = false
  WOW.inspectable[ZED].slots[5] = self.items.sd40.api
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.advance(1)
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#masterRecords(), 1, "listed")
  lu.assertEquals(stored(), {}, "Zed's gear is out of date")
  WOW.inspectable[ZED].inRange = true
  answerInspects(30)
  award(ROOK, KAE, self.items.robe)
  local o = stored()[ROOK].offenses[1]
  lu.assertTrue(o.best.gainPct > 120, "his gain on the true chest: " .. tostring(o.best.gainPct))
end

function TestMasterLootAwards:test_unknown_looter_lists_only()
  boot(self, BAD)
  WOW.lootMethod = { method = 2, party = 7 } -- no such unit
  receive(KAE, self.items.robe)
  local r = masterRecords()[1]
  lu.assertNotNil(r)
  lu.assertNil(r.looter)
  lu.assertNil(r.marks)
  lu.assertEquals(stored(), {})
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(#stored()[ROOK].offenses, 1, "control: the looter known")
end

-- Final review I1: Kaelith (party2) leaves and Rook moves up to party2. The looter's index is live; the roster is not
-- (a rebuild that met a secret value keeps the old one). Rook gives Leaf (no gain) the robe while Zed gains +100%.
local function kaelithLeaves()
  local m = WOW.group.members
  table.remove(m, 3)
  m[3].unit = "party2"
end

function TestMasterLootAwards:test_kept_roster_never_names_the_wrong_looter()
  boot(self, BAD)
  WOW.inCombat = true
  WOW.secrets["Zed"] = true
  kaelithLeaves()
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertTrue(self.ns.Roster.Waiting(), "control: the old roster is kept")
  WOW.lootMethod = { method = 2, party = 2 } -- Rook, by the live index
  receive(SELF, self.items.robe)
  lu.assertEquals(#masterRecords(), 1, "listed")
  lu.assertNil(masterRecords()[1].looter, "no looter while the roster waits")
  lu.assertEquals(stored(), {})
  WOW.inCombat = false
  WOW.secrets["Zed"] = nil
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertFalse(self.ns.Roster.Waiting(), "control: rebuilt")
  WOW.advance(10)
  receive(SELF, self.items.robe)
  lu.assertEquals(count(stored()), 1, "control: the rebuilt roster names Rook")
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertEquals(WOW.errors, {})
end

-- The award line arrives before the roster update that follows the change: the unit's own GUID names the looter.
function TestMasterLootAwards:test_award_before_roster_update_names_the_looter_by_guid()
  boot(self, BAD)
  kaelithLeaves()
  WOW.lootMethod = { method = 2, party = 2 }
  receive(SELF, self.items.robe)
  lu.assertEquals(masterRecords()[1].looter, ROOK)
  lu.assertNil(stored()[KAE])
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_uncached_award_records_when_read_completes()
  boot(self, BAD)
  WOW.items[self.items.robe.chat].cached = false
  award(ROOK, KAE, self.items.robe)
  lu.assertEquals(records(), {}, "not read yet")
  WOW.cacheItem(self.items.robe.chat)
  WOW.advance(0.1)
  lu.assertEquals(#masterRecords(), 1)
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAwards:test_group_roll_receive_line_after_switch_is_not_an_award()
  boot(self, BAD)
  roll(self, 100, "robe", { noReceive = true })
  master(ROOK)
  receive(KAE, self.items.robe) -- the roll's own line, after the switch
  lu.assertEquals(#records(), 1, "the roll only")
  lu.assertEquals(masterRecords(), {})
  boot(self, BAD)
  roll(self, 100, "robe", { noWin = true })
  master(ROOK)
  receive(KAE, self.items.robe)
  lu.assertEquals(#masterRecords(), 1, "control: no winner line, so an award")
end

-- Final review I2: this client holds no record of the roll (no roll window, or a /reload or Clear since it opened),
-- and the leader switches to master loot before its won line. The won line still marks the receive line as the roll's.
function TestMasterLootAwards:test_unseen_rolls_receive_line_is_not_an_award()
  boot(self, BAD)
  master(ROOK)
  local H = "|HlootHistory:300|h[Loot]|h: "
  chat(H .. "Kaelith has selected Need for: " .. self.items.robe.chat, KAE)
  chat(H .. "Kaelith won: " .. self.items.robe.chat, KAE)
  receive(KAE, self.items.robe)
  lu.assertEquals(records(), {})
  lu.assertEquals(stored(), {})
  WOW.advance(10)
  receive(KAE, self.items.robe)
  lu.assertEquals(#masterRecords(), 1, "control: a later line is an award")
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertEquals(WOW.errors, {})
end

-- Final review I3: the same receive line printed twice (design 6.5 leaves open whether the client prints it in two
-- forms) is one award, and a roll's own line printed twice is still the roll's. A line after the window is another.
function TestMasterLootAwards:test_same_receive_line_twice_is_one_award()
  boot(self, BAD)
  master(ROOK)
  local line = "Kaelith receives loot: " .. self.items.robe.chat .. "."
  chat(line, KAE)
  chat(line, KAE)
  WOW.advance(1.9)
  chat(line, KAE)
  lu.assertEquals(#masterRecords(), 1)
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  WOW.advance(2.1)
  chat(line, KAE)
  lu.assertEquals(#masterRecords(), 2, "control: a line after the window is another award")
  boot(self, BAD)
  roll(self, 100, "robe", { noReceive = true })
  master(ROOK)
  chat(line, KAE)
  chat(line, KAE)
  lu.assertEquals(masterRecords(), {}, "the roll's own line, twice")
  lu.assertEquals(WOW.errors, {})
end

-- Zed, the looter, gains +100% and gives the robe to Kaelith (+2%); no one else gains (spec 4.2, call 4).
function TestMasterLootAwards:test_looters_own_gain_counts_as_specified()
  boot(self, BAD)
  award(ZED, KAE, self.items.robe)
  local o = stored()[ZED].offenses[1]
  lu.assertEquals(o.best.name, "Zed")
  lu.assertIs(o.asLooter, true)
end

function TestMasterLootAwards:test_mid_run_switch()
  boot(self, BAD)
  roll(self, 100, "robe")
  award(ROOK, KAE, self.items.robe)
  WOW.lootMethod = { method = "group" }
  roll(self, 101, "robe")
  lu.assertEquals(#NeedSenseDB.loot.runs, 1)
  local rolls = NeedSenseDB.loot.runs[1].rolls
  lu.assertEquals(#rolls, 3)
  lu.assertEquals(rolls[1].handle, 100)
  lu.assertNil(rolls[1].master)
  lu.assertIs(rolls[2].master, true)
  lu.assertTrue(rolls[2].handle < 0)
  lu.assertEquals(rolls[3].handle, 101)
  lu.assertNil(rolls[3].master)
  -- each by its own path: Kaelith's two Needs under her, the award under Rook
  lu.assertEquals(#stored()[KAE].offenses, 2)
  for _, o in ipairs(stored()[KAE].offenses) do lu.assertNil(o.asLooter) end
  lu.assertEquals(rolls[1].marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(rolls[3].marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(#stored()[ROOK].offenses, 1)
  lu.assertIs(stored()[ROOK].offenses[1].asLooter, true)
  lu.assertIs(rolls[2].marks[ROOK].asLooter, true)
  lu.assertEquals(WOW.errors, {})
end

-- The guard (design 6.5): under master loot a loot-history drop or a roll line never creates a record.
function TestMasterLootAwards:test_master_loot_history_drop_creates_nothing()
  boot(self, BAD)
  local won = "|HlootHistory:501|h[Loot]|h: Kaelith won: " .. self.items.robe.chat
  master(ZED)
  WOW.fire("LOOT_HISTORY_UPDATE_DROP", 7, 500)
  chat(won, KAE)
  lu.assertEquals(records(), {})
  WOW.lootMethod = { method = "group" }
  WOW.fire("LOOT_HISTORY_UPDATE_DROP", 7, 500)
  chat(won, KAE)
  lu.assertEquals(#records(), 2, "control: under group loot both create, as before")
end

function TestMasterLootAwards:test_start_loot_roll_under_master_still_creates()
  boot(self, BAD)
  master(ZED)
  WOW.rolls[600] = { link = self.items.robe.api, name = "Robe of Embers", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", 600, 60000, 600)
  WOW.advance(0.1)
  local all = records()
  lu.assertEquals(#all, 1)
  lu.assertEquals(all[1].handle, 600)
  lu.assertNil(all[1].master)
end

-- Advice under master loot (master-loot design 6.3): Leaf is the user, posting is on, and every assertion reads
-- what was sent to group chat.
TestMasterLootAdvice = {}

local function idOf(it) return it.chat:match("item:(%d+):") end

-- The NeedSense lines sent for item `it`.
local function posts(it)
  local n, needle = 0, "item:" .. idOf(it) .. ":"
  for _, s in ipairs(WOW.sent) do
    if s.msg:sub(1, 11) == "[NeedSense]" and s.msg:find(needle, 1, true) then n = n + 1 end
  end
  return n
end

-- This client's loot window opens on items `keys`.
local function openLoot(self, keys)
  local slots = {}
  for i, key in ipairs(keys) do slots[i] = self.items[key].chat end
  WOW.lootSlots = slots
  WOW.fire("LOOT_OPENED")
  WOW.advance(0.1)
end

local function closeLoot()
  WOW.lootSlots = {}
  WOW.fire("LOOT_CLOSED")
end

-- `who` says `text` in group chat (`event`, CHAT_MSG_PARTY by default); arg 12 is their GUID.
local function say(who, text, event)
  WOW.fire(event or "CHAT_MSG_PARTY", text, (FIRST[who] or "Raider") .. "-Realm", "", "", "", "", 0, 0, "", 0, 1, who)
  WOW.advance(0.1)
end

-- A raid of 20 NeedSense users with no leader: Leaf (GUID `leaf`, a mage in sd50) and "Player-1-000000NN" for NN
-- 01-16 and 18-20, raid1..raid19 in that order, all mages in sd50 but NN 20, a warrior in plate50. Leaf is raid20.
-- NN 01 announces; the master looter is raid3 (NN 03). Returns the 19 other GUIDs in order.
local function raidBoot(self, leaf)
  answered = 0
  local others = {}
  for n = 1, 20 do
    if n ~= 17 then others[#others + 1] = ("Player-1-%08d"):format(n) end
  end
  self.ns = WOW.boot(function()
    self.items = makeItems()
    WOW.defaultPlayer = { unit = "player", guid = leaf, first = "Leaf", classToken = "MAGE", level = 60 }
    WOW.inspectable[leaf] = { slots = { [5] = self.items.sd50.api } }
    for i, guid in ipairs(others) do
      WOW.inspectable[guid] = { slots = { [5] = self.items[i == #others and "plate50" or "sd50"].api } }
    end
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_LOGIN")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  local members = {}
  for i, guid in ipairs(others) do
    members[i] = { unit = "raid" .. i, guid = guid, first = "Raider" .. i,
      classToken = i == #others and "WARRIOR" or "MAGE", level = 60 }
  end
  members[20] = { unit = "raid20", guid = leaf, first = "Leaf", classToken = "MAGE", level = 60 }
  WOW.group = { raid = true, members = members }
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("PLAYER_ENTERING_WORLD")
  for _, guid in ipairs(others) do
    WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.2.0 " .. guid, "RAID", WOW.senderName(guid))
  end
  answerInspects(80)
  lu.assertEquals(#self.ns.Announce.Users(), 20, "control: 20 known users")
  lu.assertEquals(self.ns.Announce.Users()[1], others[1], "control: NN 01 announces")
  WOW.lootMethod = { method = 2, raid = 3 }
  lu.assertEquals(self.ns.MasterLoot.State().looter, others[3], "control: NN 03 loots")
  WOW.sent = {}
  return others
end

function TestMasterLootAdvice:test_loot_opened_by_looter_posts_once_per_item()
  boot(self, BAD)
  WOW.sent = {}
  master(SELF)
  openLoot(self, { "robe", "plate65", "boeNone" })
  local it = self.items
  lu.assertEquals({ posts(it.robe), posts(it.plate65), posts(it.boeNone) }, { 1, 1, 0 })
  lu.assertEquals(#WOW.sent, 2)
  closeLoot()
  openLoot(self, { "robe", "plate65", "boeNone" })
  lu.assertEquals(#WOW.sent, 2, "nothing new")
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAdvice:test_loot_opened_by_someone_else_posts_nothing()
  boot(self, BAD)
  WOW.sent = {}
  openLoot(self, { "robe" }) -- group loot
  closeLoot()
  master(ZED)
  openLoot(self, { "robe" })
  closeLoot()
  lu.assertEquals(WOW.sent, {})
  master(SELF)
  openLoot(self, { "robe" })
  lu.assertEquals(posts(self.items.robe), 1, "control: Leaf the looter")
end

function TestMasterLootAdvice:test_looter_link_posts_through_election()
  boot(self, BAD)
  WOW.sent = {}
  master(ZED)
  local it = self.items
  say(KAE, "who wants " .. it.robe.chat .. "?", "CHAT_MSG_RAID") -- not the looter
  local secret = "roll for " .. it.robe.chat
  WOW.secrets[secret] = true
  say(ZED, secret, "CHAT_MSG_RAID")
  say(ZED, "[NeedSense] " .. it.plate65.chat .. " -> Rook (Warrior) +30%", "CHAT_MSG_RAID") -- not a link line
  lu.assertEquals(WOW.sent, {})
  say(ZED, "who wants " .. it.robe.chat .. "?", "CHAT_MSG_RAID")
  lu.assertEquals(posts(it.robe), 1)
  lu.assertEquals(#WOW.sent, 1)
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAdvice:test_looter_link_in_each_group_chat_event()
  boot(self, BAD)
  WOW.sent = {}
  master(ZED)
  local it = self.items
  say(ZED, it.boe61.chat, "CHAT_MSG_SAY") -- not group chat
  lu.assertEquals(WOW.sent, {})
  local events = { CHAT_MSG_PARTY = "robe", CHAT_MSG_PARTY_LEADER = "boe", CHAT_MSG_RAID = "plate65",
    CHAT_MSG_RAID_LEADER = "sd98", CHAT_MSG_RAID_WARNING = "sd120", CHAT_MSG_INSTANCE_CHAT = "sd50",
    CHAT_MSG_INSTANCE_CHAT_LEADER = "sd40" }
  for event, key in pairs(events) do
    say(ZED, it[key].chat, event)
    lu.assertEquals(posts(it[key]), 1, event)
  end
end

function TestMasterLootAdvice:test_link_once_per_600s_and_not_after_award()
  boot(self, BAD)
  WOW.sent = {}
  master(ZED)
  local it = self.items
  say(ZED, it.robe.chat)
  lu.assertEquals(posts(it.robe), 1)
  answerInspects(597.5)
  WOW.advance(1.4) -- 599 s after the post
  say(ZED, it.robe.chat)
  lu.assertEquals(posts(it.robe), 1, "within the repeat window")
  answerInspects(2.5) -- 601.6 s
  say(ZED, it.robe.chat)
  lu.assertEquals(posts(it.robe), 2, "the window is over")
  award(ZED, KAE, it.plate65)
  say(ZED, it.plate65.chat)
  lu.assertEquals(posts(it.plate65), 0, "already given out")
  say(ZED, it.sd98.chat)
  lu.assertEquals(posts(it.sd98), 1, "control: an item not given out")
end

function TestMasterLootAdvice:test_at_most_four_links_per_line()
  boot(self, BAD)
  WOW.sent = {}
  master(ZED)
  local it = self.items
  say(ZED, it.robe.chat .. it.boe.chat .. " " .. it.plate65.chat .. ", " .. it.sd98.chat .. " and " .. it.sd120.chat)
  lu.assertEquals({ posts(it.robe), posts(it.boe), posts(it.plate65), posts(it.sd98), posts(it.sd120) },
    { 1, 1, 1, 1, 0 })
end

-- Review Focus 1: the looter's own NeedSense advised the robe and the vest as it opened the loot.
function TestMasterLootAdvice:test_peer_postown_line_stops_link_advice()
  boot(self, BAD)
  WOW.sent = {}
  master(ZED)
  -- Zed's NeedSense said HELLO: a known user, whose lines count (a typed line wouldn't)
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.2.0 " .. ZED, "PARTY", WOW.senderName(ZED))
  local it = self.items
  say(ZED, "[NeedSense] " .. it.robe.chat .. " -> Zed (Warlock) +100%")
  say(ZED, "[NeedSense] " .. it.sd120.chat .. " -> Zed (Warlock) +140%")
  say(ZED, it.robe.chat)
  lu.assertEquals(posts(it.robe), 0)
  WOW.advance(60) -- past the seen-line window
  say(ZED, it.sd120.chat)
  lu.assertEquals(posts(it.sd120), 0)
  say(ZED, it.sd98.chat)
  lu.assertEquals(posts(it.sd98), 1, "control: an item no one advised")
end

function TestMasterLootAdvice:test_postown_respects_announce_off()
  boot(self, BAD)
  WOW.sent = {}
  self.ns.Settings.Set("announce", false)
  master(SELF)
  openLoot(self, { "robe" })
  lu.assertEquals(WOW.sent, {})
  closeLoot()
  self.ns.Settings.Set("announce", true)
  openLoot(self, { "robe" })
  lu.assertEquals(posts(self.items.robe), 1, "control: posting on")
end

-- Review Focus 2: a backup's link advice never comes after the seen-line window, when the announcer's line no
-- longer holds it back.
function TestMasterLootAdvice:test_link_backup_never_posts_after_seen_window()
  local others = raidBoot(self, "Player-1-00000017") -- the 16th of 19 backups: a 32 s wait
  say(others[3], self.items.plate65.chat, "CHAT_MSG_RAID")
  say(others[1], "[NeedSense] " .. self.items.plate65.chat .. " -> Raider19 (Warrior) +30%", "CHAT_MSG_RAID")
  WOW.advance(60)
  lu.assertEquals(posts(self.items.plate65), 0)
  others = raidBoot(self, "Player-1-000000025") -- between NN 02 and NN 03: the 2nd backup, a 4 s wait
  say(others[3], self.items.plate65.chat, "CHAT_MSG_RAID")
  WOW.advance(3.8)
  lu.assertEquals(posts(self.items.plate65), 0, "3.9 s")
  WOW.advance(0.2)
  lu.assertEquals(posts(self.items.plate65), 1, "4.1 s: no announcer line was seen")
  lu.assertEquals(WOW.errors, {})
end

function TestMasterLootAdvice:test_advice_leaves_out_offline_members()
  boot(self, BAD)
  WOW.sent = {}
  WOW.group.members[2].connected = false -- Zed, the only one who gains 15% or more
  master(SELF)
  openLoot(self, { "robe" })
  lu.assertEquals(posts(self.items.robe), 1)
  lu.assertNil(WOW.sent[1].msg:find("Zed", 1, true))
  boot(self, BAD)
  WOW.sent = {}
  master(SELF)
  openLoot(self, { "robe" })
  lu.assertNotNil(WOW.sent[1].msg:find("Zed", 1, true), "control: Zed online")
end

function TestMasterLootAdvice:test_boe_advice_only_when_someone_gains()
  boot(self, BAD)
  WOW.sent = {}
  master(SELF)
  openLoot(self, { "boeNone", "boe61", "sd50" })
  local it = self.items
  lu.assertEquals({ posts(it.boeNone), posts(it.boe61), posts(it.sd50) }, { 0, 1, 1 })
end
