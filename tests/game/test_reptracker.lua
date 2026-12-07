local lu = require("luaunit")
local F = require("fixtures")

-- Judging and settling in the loot log (Game/LootLog.lua, Game/RepTracker.lua; reputation tracker design 6.2 and
-- 6.3). Each test drives the real handlers in the order the events arrive (WOW.fire, WOW.advance, and
-- LootLog.Judged as Rolls calls it) and asserts on the two stores the flow writes: NeedSenseDB.reputation (through
-- RepTracker.Recorded) and record.marks. The judge reads core fixtures (ns.Data = F.data). Names and GUIDs are
-- invented.
TestRepTracker = {}

local SELF, ZED, KAE, VEX, ROOK = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003",
  "Player-1-00000005", "Player-1-00000006"

-- The roster's names. Kaelith shows as "Kae" here, so a stored "Kaelith" can only come from the judge's snapshot.
local PEOPLE = {
  [SELF] = { first = "Leaf", class = "MAGE" },
  [ZED] = { first = "Zed", last = "Ironfoot", class = "WARLOCK" },
  [KAE] = { first = "Kae", class = "MAGE" },
  [VEX] = { first = "Vexa", class = "PRIEST" },
  [ROOK] = { first = "Rook", class = "HUNTER" },
}

-- guids[1] is the player; the rest are party1, party2, ...
local function groupOf(guids)
  local members = {}
  for i, g in ipairs(guids) do
    local p = PEOPLE[g]
    members[i] = { unit = i == 1 and "player" or ("party" .. (i - 1)), guid = g, first = p.first,
      last = p.last, classToken = p.class, level = 60 }
  end
  return { raid = false, members = members }
end

local EVERYONE = { SELF, ZED, KAE, VEX, ROOK }

local function join(guids)
  WOW.group = groupOf(guids)
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end
local ROBE_API, ROBE_CHAT = apiLink(70031, "Robe of Embers"), chatLink(70031, "Robe of Embers")
local CHARM_API, CHARM_CHAT = apiLink(70032, "Fang Charm"), chatLink(70032, "Fang Charm")
local SIGHT_API, SIGHT_CHAT = apiLink(70033, "Sight Pendant"), chatLink(70033, "Sight Pendant")
local BROOK_API, BROOK_CHAT = apiLink(70034, "Brook Pendant"), chatLink(70034, "Brook Pendant")

local function open(rollID, handle, link)
  WOW.rolls[rollID] = { link = link, name = "item", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", rollID, 60000, handle)
end
local function complete(handle) WOW.fire("LOOT_ROLLS_COMPLETE", handle) end
local function chat(handle, body, guid)
  WOW.fire("CHAT_MSG_LOOT", "|HlootHistory:" .. handle .. "|h[Loot]|h: " .. body, "", "", "", "", "", 0, 0, "", 0,
    7, guid)
end

-- An old item for `slot` whose stats make a spec weighing any of `stats` gain exactly `gain` percent from an item
-- carrying `stats` (value is linear in the amounts).
local function worn(slot, stats, gain)
  local s = {}
  for k, v in pairs(stats) do s[k] = v / (1 + gain / 100) end
  return F.item({ slot = slot, name = "Old " .. slot, stats = s })
end

-- The offense fixture (rule 1 under every spec): a cloth robe, SPELL_DAMAGE 100. The roller is a mage at +2
-- (Frost, the class's one spec in F.data: under rollerMaxPct 5), the other Zed, a warlock at +22 (Affliction, its
-- one spec: at least bigUpgradePct 15); the gap, 20, is above the margin, 5.
local ROBE_STATS = { SPELL_DAMAGE = 100 }
local function robe()
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = ROBE_STATS, name = "Robe of Embers", link = ROBE_API })
end
local function robeGroup(rollerGuid, rollerName)
  return {
    F.player({ guid = rollerGuid or KAE, name = rollerName or "Kaelith", class = "MAGE", lootSpec = "MAGE_FROST",
      equipped = { CHEST = worn("CHEST", ROBE_STATS, 2) } }),
    F.player({ guid = ZED, name = "Zed Ironfoot", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = worn("CHEST", ROBE_STATS, 22) } }),
  }
end

-- The judge callback, as Rolls hands it a verdict for the snapshot taken when the roll opened.
local function judge(ns, handle, item, players)
  ns.LootLog.Judged(handle, ns.Rank.Evaluate(item, players, F.data), players)
end

-- Kaelith's Need on the robe (roll `rollID`, handle `handle`), then the judge callback.
local function needAndJudge(ns, rollID, handle)
  open(rollID, handle, ROBE_API)
  chat(handle, "Kae has selected Need for: " .. ROBE_CHAT, KAE)
  judge(ns, handle, robe(), robeGroup())
end

local function won(handle, who, guid) chat(handle, who .. " won: " .. ROBE_CHAT, guid) end

local function players() return NeedSenseDB.reputation.players end

local function offenses(guid)
  local p = players()[guid]
  return p and p.offenses or {}
end

local function points(guid)
  local out = {}
  for i, o in ipairs(offenses(guid)) do out[i] = o.points end
  return out
end

local function record(handle)
  for _, run in ipairs(NeedSenseDB.loot.runs) do
    for _, r in ipairs(run.rolls) do
      if r.handle == handle then return r end
    end
  end
end

local MARK_FIELDS = { type = true, rollerGain = true, best = true, why = true }

-- A mark holds ruling 7's four fields and nothing else.
local function assertMarkShape(mark)
  lu.assertNotNil(mark)
  for field in pairs(mark) do lu.assertTrue(MARK_FIELDS[field], "a mark holds " .. tostring(field)) end
end

function TestRepTracker:setUp()
  self.ns = WOW.boot()
  self.ns.Data = F.data
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join(EVERYONE)
  self.settle = self.ns.Defaults.recapSettleSec
end

-- Event orders --------------------------------------------------------------------------------

function TestRepTracker:test_need_then_judged_then_winner_records_won()
  WOW.advance(7)
  needAndJudge(self.ns, 1, 100)
  WOW.advance(20) -- the roll goes on: the offense keeps the Need's time
  chat(100, "Need Roll - 47 for " .. ROBE_CHAT .. " by Kae", KAE)
  lu.assertEquals(players(), {}, "nothing is recorded before the winner is known")
  lu.assertNil(record(100).marks, "and no mark")
  won(100, "Kae", KAE)
  local list = offenses(KAE)
  lu.assertEquals(#list, 1)
  lu.assertEquals(list[1].type, "BIGGER_UPGRADE")
  lu.assertIs(list[1].won, true)
  lu.assertEquals(list[1].points, 1.0)
  lu.assertEquals(list[1].time, WOW.epoch + 7)
  lu.assertEquals(list[1].instance, "Maraudon")
  lu.assertEquals(list[1].itemName, "Robe of Embers")
  lu.assertEquals(list[1].best.name, "Zed Ironfoot")
  -- name and class from the snapshot (the roster calls her "Kae"); lastSeen is the moment it was recorded
  lu.assertEquals(players()[KAE].name, "Kaelith")
  lu.assertEquals(players()[KAE].class, "MAGE")
  lu.assertEquals(players()[KAE].lastSeen, WOW.epoch + 27)
  lu.assertNil(players()[ZED])
  local m = record(100).marks[KAE]
  assertMarkShape(m)
  lu.assertEquals(m.type, "BIGGER_UPGRADE")
  lu.assertAlmostEquals(m.rollerGain, 2, 1e-6)
  lu.assertEquals(m.best.name, "Zed Ironfoot")
  lu.assertAlmostEquals(m.best.gainPct, 22, 1e-6)
  lu.assertNil(m.why)
  lu.assertNil(record(100).marks[ZED])
end

function TestRepTracker:test_complete_before_winner_still_won()
  needAndJudge(self.ns, 1, 100)
  complete(100)
  WOW.advance(self.settle - 1)
  lu.assertEquals(players(), {}, "the roll is done, the winner not known yet")
  lu.assertNil(record(100).marks)
  won(100, "Kae", KAE)
  lu.assertEquals(points(KAE), { 1.0 })
  lu.assertIs(offenses(KAE)[1].won, true)
  WOW.advance(10) -- the settle timer runs out on a roll with a winner: nothing more
  lu.assertEquals(points(KAE), { 1.0 })
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE")
end

function TestRepTracker:test_no_winner_records_lost_after_settle()
  needAndJudge(self.ns, 1, 100)
  complete(100)
  WOW.advance(self.settle - 0.5)
  lu.assertEquals(players(), {}, "nothing before recapSettleSec")
  lu.assertNil(record(100).marks)
  WOW.advance(0.5)
  lu.assertEquals(points(KAE), { 0.5 })
  lu.assertIs(offenses(KAE)[1].won, false)
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE")
  -- ruling 4: a winner line after the settle leaves the offense recorded as lost
  won(100, "Kae", KAE)
  lu.assertEquals(record(100).winner, KAE, "control: the log takes the late winner")
  lu.assertEquals(points(KAE), { 0.5 })
  lu.assertIs(offenses(KAE)[1].won, false)
end

-- The judge callback after the roll ended: on a won roll it records at once, as won; on a roll the timer settled
-- as lost, at once, as lost. Either way once.
function TestRepTracker:test_judged_after_done_records_once()
  open(1, 100, ROBE_API)
  chat(100, "Kae has selected Need for: " .. ROBE_CHAT, KAE)
  won(100, "Kae", KAE)
  lu.assertEquals(players(), {}, "no snapshot yet: nothing judged")
  judge(self.ns, 100, robe(), robeGroup())
  lu.assertEquals(points(KAE), { 1.0 })

  open(2, 101, ROBE_API)
  chat(101, "Kae has selected Need for: " .. ROBE_CHAT, KAE)
  complete(101)
  WOW.advance(self.settle)
  lu.assertEquals(points(KAE), { 1.0 }, "the timer settled 101 with nothing judged")
  judge(self.ns, 101, robe(), robeGroup())
  lu.assertEquals(points(KAE), { 1.0, 0.5 })
  lu.assertIs(offenses(KAE)[2].won, false)

  WOW.advance(10)
  judge(self.ns, 100, robe(), robeGroup())
  judge(self.ns, 101, robe(), robeGroup())
  lu.assertEquals(points(KAE), { 1.0, 0.5 })
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(record(101).marks[KAE].type, "BIGGER_UPGRADE")

  -- done, then the judge callback before the settle: the timer records it
  open(3, 102, ROBE_API)
  chat(102, "Kae has selected Need for: " .. ROBE_CHAT, KAE)
  complete(102)
  judge(self.ns, 102, robe(), robeGroup())
  lu.assertEquals(points(KAE), { 1.0, 0.5 }, "judged, not settled")
  WOW.advance(self.settle)
  lu.assertEquals(points(KAE), { 1.0, 0.5, 0.5 })
end

-- Review Focus 1: every end event repeated, and the judge callback again after the end, with another snapshot.
function TestRepTracker:test_end_events_repeated_record_once()
  needAndJudge(self.ns, 1, 100)
  chat(100, "Kae has selected Need for: " .. ROBE_CHAT, KAE) -- the Need line again
  won(100, "Kae", KAE)
  won(100, "Kae", KAE)
  complete(100)
  complete(100)
  WOW.advance(10)
  local other = robeGroup()
  other[1].equipped.CHEST = worn("CHEST", ROBE_STATS, 1)
  judge(self.ns, 100, robe(), other)
  chat(100, "Zed Ironfoot won: " .. ROBE_CHAT, ZED) -- another winner after all that
  WOW.advance(10)
  lu.assertEquals(points(KAE), { 1.0 })
  lu.assertIs(offenses(KAE)[1].won, true)
  lu.assertAlmostEquals(record(100).marks[KAE].rollerGain, 2, 1e-6, "the first verdict's offense, unchanged")
  lu.assertEquals(record(100).winner, KAE)
end

function TestRepTracker:test_shared_record_never_judged()
  -- control: the fixture on our own record is stored
  needAndJudge(self.ns, 1, 100)
  won(100, "Kae", KAE)
  lu.assertEquals(points(KAE), { 1.0 })
  -- a merged record holding the fixture's choices and winner
  local added = self.ns.LootLog.Merge("Maraudon", { {
    handle = 200, itemLink = ROBE_CHAT, encounterID = 0, winner = KAE,
    choices = { [KAE] = { name = "Kae", class = "MAGE", choice = "need", roll = 40 },
      [ZED] = { name = "Zed Ironfoot", class = "WARLOCK", choice = "greed", roll = 12 } },
  } })
  lu.assertEquals(added, 1)
  judge(self.ns, 200, robe(), robeGroup())
  chat(200, "Kae has selected Need for: " .. ROBE_CHAT, KAE)
  won(200, "Kae", KAE)
  complete(200)
  WOW.advance(10)
  judge(self.ns, 200, robe(), robeGroup())
  lu.assertEquals(points(KAE), { 1.0 })
  lu.assertIs(record(200).shared, true)
  lu.assertNil(record(200).marks)
end

-- The user's own Need is judged and marked, never stored (design 6.2).
function TestRepTracker:test_own_need_marked_not_stored()
  open(1, 100, ROBE_API)
  chat(100, "You have selected Need for: " .. ROBE_CHAT, nil)
  judge(self.ns, 100, robe(), robeGroup(SELF, "Leaf"))
  chat(100, "You won: " .. ROBE_CHAT, nil)
  local m = record(100).marks[SELF]
  assertMarkShape(m)
  lu.assertEquals(m.type, "BIGGER_UPGRADE")
  lu.assertEquals(players(), {})
  -- contrast: the same fixture with another roller is stored
  needAndJudge(self.ns, 2, 101)
  won(101, "Kae", KAE)
  lu.assertEquals(points(KAE), { 1.0 })
  lu.assertNil(players()[SELF])
end

-- Tracker off (design 6.2, 6.6): the judge runs and the page marks, the store is not written.
function TestRepTracker:test_tracker_off_marks_but_stores_nothing()
  lu.assertIs(self.ns.Settings.Set("reputation", false), true)
  needAndJudge(self.ns, 1, 100)
  won(100, "Kae", KAE)
  WOW.advance(10)
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(NeedSenseDB.reputation, { version = 1, players = {} })
end

-- Review Focus 2: the setting when the roll ends decides, not the setting at the Need.
function TestRepTracker:test_tracker_turned_off_before_roll_end_stores_nothing()
  needAndJudge(self.ns, 1, 100)
  lu.assertIs(self.ns.Settings.Set("reputation", false), true)
  won(100, "Kae", KAE)
  WOW.advance(10)
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(players(), {})
  -- the other way round: judged while off, on again when the roll ends: stored
  needAndJudge(self.ns, 2, 101)
  lu.assertIs(self.ns.Settings.Set("reputation", true), true)
  complete(101)
  WOW.advance(self.settle)
  lu.assertEquals(points(KAE), { 0.5 })
  lu.assertEquals(offenses(KAE)[1].time, WOW.epoch + 10)
end

-- Ruling 6: a clear also drops the offense of a Need judged before it whose roll ends after it.
function TestRepTracker:test_clear_drops_offenses_judged_before_it()
  WOW.advance(7)
  needAndJudge(self.ns, 1, 100)
  WOW.advance(5)
  self.ns.RepTracker.ConfirmClear()
  _G.NeedSenseConfirmClear.confirm:Click()
  WOW.advance(5)
  won(100, "Kae", KAE)
  WOW.advance(self.settle)
  lu.assertEquals(players(), {}, "the Need came before the clear")
  lu.assertEquals(record(100).marks[KAE].type, "BIGGER_UPGRADE", "the Loot page's mark is not the store's")
  -- contrast: a Need after the clear is stored
  needAndJudge(self.ns, 2, 101)
  won(101, "Kae", KAE)
  lu.assertEquals(#offenses(KAE), 1)
  lu.assertEquals(offenses(KAE)[1].time, WOW.epoch + 17 + self.settle)
  lu.assertTrue(offenses(KAE)[1].time > WOW.epoch + 12, "after the clear at +12")
end

-- Cancel keeps clearedAt where it was: the same Need before the Cancel is stored.
function TestRepTracker:test_cancelled_clear_changes_nothing()
  needAndJudge(self.ns, 1, 100)
  WOW.advance(5)
  self.ns.RepTracker.ConfirmClear()
  _G.NeedSenseConfirmClear.cancel:Click()
  won(100, "Kae", KAE)
  lu.assertEquals(#offenses(KAE), 1)
end

-- Leaving drops the pending offense with the log: a late winner line, even back in a group, records nothing.
function TestRepTracker:test_leaving_group_mid_roll_stores_nothing()
  needAndJudge(self.ns, 1, 100)
  complete(100) -- the settle timer is armed
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  join(EVERYONE)
  won(100, "Kae", KAE)
  judge(self.ns, 100, robe(), robeGroup())
  WOW.advance(10)
  lu.assertEquals(players(), {})
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(WOW.errors, {})
end

-- Rule 2 --------------------------------------------------------------------------------------

-- A priest (three specs in F.data) Needs two necks in one run (probe-checked on the real judge):
--   Sight Pendant (SPELL_HIT 1): only Shadow weighs spell hit, so every spec's fit set is {Shadow}; Kaelith (Frost,
--   SPELL_HIT .8) gains +10, real, so no assignment is exempt; +10 misses bigUpgradePct, so no rule 1 anywhere,
--   and her entry keeps the lists from emptying, so no rule 3.
--   Brook Pendant (MP5 4, AGI 10): Holy and Discipline weigh MP5, Shadow neither stat: {Holy, Discipline}; Rook
--   (Marksmanship, AGI .6) gains +10, real, the same way.
-- The two sets share no spec, so every per-spec Run fires on the second Need: TWO_SPECS.
local function sightPendant()
  return F.item({ slot = "NECK", stats = { SPELL_HIT = 1 }, name = "Sight Pendant", link = SIGHT_API })
end
local function brookPendant()
  return F.item({ slot = "NECK", stats = { MP5 = 4, AGI = 10 }, name = "Brook Pendant", link = BROOK_API })
end
local function priestGroup()
  return {
    F.player({ guid = VEX, name = "Vexa", class = "PRIEST", lootSpec = "PRIEST_HOLY", equipped = {
      NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { SPELL_HIT = 1 / 1.25, MP5 = 4 / 1.25 } }) } }),
    F.player({ guid = KAE, name = "Kaelith", equipped = { NECK = worn("NECK", { SPELL_HIT = 1 }, 10) } }),
    F.player({ guid = ROOK, name = "Rook", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
      equipped = { NECK = worn("NECK", { AGI = 10 }, 10) } }),
  }
end

local function priestNeed(ns, rollID, handle, link, chatText, item)
  open(rollID, handle, link)
  chat(handle, "Vexa has selected Need for: " .. chatText, VEX)
  judge(ns, handle, item, priestGroup())
end

function TestRepTracker:test_rule2_across_two_rolls_in_one_run()
  priestNeed(self.ns, 1, 100, SIGHT_API, SIGHT_CHAT, sightPendant())
  chat(100, "Vexa won: " .. SIGHT_CHAT, VEX)
  lu.assertEquals(players(), {}, "one Need is no offense")
  lu.assertNil(record(100).marks)
  priestNeed(self.ns, 2, 101, BROOK_API, BROOK_CHAT, brookPendant())
  chat(101, "Rook won: " .. BROOK_CHAT, ROOK) -- a winner line that is not hers: lost
  lu.assertEquals(#NeedSenseDB.loot.runs, 1)
  local list = offenses(VEX)
  lu.assertEquals(#list, 1)
  lu.assertEquals(list[1].type, "TWO_SPECS")
  lu.assertEquals(list[1].itemName, "Brook Pendant")
  lu.assertIs(list[1].won, false)
  lu.assertEquals(list[1].points, 0.5)
  lu.assertEquals(players()[VEX].class, "PRIEST")
  lu.assertEquals(record(101).marks, { [VEX] = { type = "TWO_SPECS" } })
  lu.assertNil(record(100).marks)
end

function TestRepTracker:test_new_run_resets_rule2()
  priestNeed(self.ns, 1, 100, SIGHT_API, SIGHT_CHAT, sightPendant())
  chat(100, "Vexa won: " .. SIGHT_CHAT, VEX)
  WOW.zone.instance, WOW.zone.name = "Scholomance", "Scholomance"
  WOW.fire("PLAYER_ENTERING_WORLD")
  priestNeed(self.ns, 2, 101, BROOK_API, BROOK_CHAT, brookPendant())
  chat(101, "Rook won: " .. BROOK_CHAT, ROOK)
  WOW.advance(10)
  lu.assertEquals(#NeedSenseDB.loot.runs, 2, "control: the second roll opened a new run")
  lu.assertEquals(players(), {})
  lu.assertNil(record(101).marks)
end

-- Load ----------------------------------------------------------------------------------------

-- A fresh boot with `db` as the saved NeedSenseDB, in the group, then ADDON_LOADED and the first rebuild.
local function reboot(self, db)
  self.ns = WOW.boot(function()
    NeedSenseDB = db
    WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
    WOW.group = groupOf(EVERYONE)
  end)
  self.ns.Data = F.data
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_ENTERING_WORLD")
end

local function savedRoll(handle, marks)
  return {
    handle = handle, itemLink = ROBE_API, bop = true, encounterID = 0, openedAt = WOW.epoch - 600, done = true,
    shared = false, winner = KAE,
    choices = { [KAE] = { name = "Kae", class = "MAGE", choice = "need", roll = 47 },
      [ZED] = { name = "Zed Ironfoot", class = "WARLOCK", choice = "need", roll = 12 } },
    marks = marks,
  }
end

-- Review Focus 3 (ruling 10): marks saved in the old shape (no `type`) are dropped at load; marks in the new shape
-- stay.
function TestRepTracker:test_old_marks_dropped_at_load()
  local db = { loot = { members = { SELF, ZED, KAE }, runs = { {
    instance = "Maraudon", startedAt = WOW.epoch - 900, bosses = {}, finished = {},
    rolls = {
      savedRoll(100, { [KAE] = { kind = "bigger", guess = false, best = { guid = ZED, name = "Zed Ironfoot",
        gainPct = 22 } } }),
      savedRoll(101, { [KAE] = { kind = "greed", guess = false },
        [ZED] = { type = "NEED_ON_GREED", rollerGain = 1 } }),
      savedRoll(102, "junk"),
    },
  } } } }
  reboot(self, db)
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "control: the run is kept (a saved member is here)")
  lu.assertNil(record(100).marks)
  lu.assertEquals(record(101).marks, { [ZED] = { type = "NEED_ON_GREED", rollerGain = 1 } })
  lu.assertNil(record(102).marks)
  lu.assertEquals(record(100).choices[KAE].choice, "need", "the rest of the record stays")
end

-- The store's load (design 6.3, inputs 6 and 7): RepStore.Init repairs the saved table, then RepStore.Fade drops
-- offenses past fadeDays. Store() is nil until then.
function TestRepTracker:test_load_inits_and_fades_the_store()
  local day = 86400
  local now = WOW.epoch
  local function offense(age) return { type = "NEED_ON_GREED", time = now - age, points = 0.5, won = false } end
  local db = { reputation = { version = 1, players = {
    [ZED] = { name = "Zed Ironfoot", class = "WARLOCK", lastSeen = now - day,
      offenses = { offense(91 * day), offense(10 * day) } },
    [KAE] = { name = "Kaelith", class = "MAGE", lastSeen = now - 100 * day, offenses = { offense(95 * day) } },
    [VEX] = "junk",
  } } }
  self.ns = WOW.boot(function() NeedSenseDB = db end)
  lu.assertNil(self.ns.RepTracker.Store(), "nothing to read before ADDON_LOADED")
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(NeedSenseDB.reputation, { version = 1, players = {
    [ZED] = { name = "Zed Ironfoot", class = "WARLOCK", lastSeen = now - day, offenses = { offense(10 * day) } },
  } })
  lu.assertIs(self.ns.RepTracker.Store(), NeedSenseDB.reputation)
end

-- Observation 492: what the page shows and what the store keeps --------------------------------

-- A fixture that gives every compared field a value: a neck with AGI 100 and SPELL_DAMAGE 10. Kaelith (Frost)
-- gains +30 raw on the spell damage alone, but the fit is poor (10 of 110 budget), so rule 1 judges her at 0 and
-- says why = "fit"; Rook (Marksmanship, AGI .6, fit 100 of 110) gains +22.
function TestRepTracker:test_mark_and_store_agree()
  local charm = F.item({ slot = "NECK", stats = { AGI = 100, SPELL_DAMAGE = 10 }, name = "Fang Charm", link = CHARM_API })
  local group = {
    F.player({ guid = KAE, name = "Kaelith", equipped = { NECK = worn("NECK", { SPELL_DAMAGE = 10 }, 30) } }),
    F.player({ guid = ROOK, name = "Rook", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
      equipped = { NECK = worn("NECK", { AGI = 100 }, 22) } }),
  }
  open(1, 100, CHARM_API)
  chat(100, "Kae has selected Need for: " .. CHARM_CHAT, KAE)
  judge(self.ns, 100, charm, group)
  chat(100, "Kae won: " .. CHARM_CHAT, KAE)
  local o = offenses(KAE)[1]
  local m = record(100).marks[KAE]
  assertMarkShape(m)
  lu.assertEquals({ m.type, m.why, m.rollerGain, m.best }, { o.type, o.why, o.rollerGain, o.best })
  -- the fixture holds a value in each field, so the comparison is not nil against nil
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  lu.assertEquals(o.why, "fit")
  lu.assertEquals(o.rollerGain, 0)
  lu.assertEquals(o.best.name, "Rook")
  lu.assertAlmostEquals(o.best.gainPct, 22, 1e-6)
  lu.assertAlmostEquals(record(100).gains[1].gainPct, 30, 1e-6, "the gains line keeps the raw +30")
end
