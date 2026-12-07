local lu = require("luaunit")
local F = require("fixtures")

-- The loot log (Game/LootLog.lua, design 6.3, 6.5, 6.6). Every test drives the
-- real handlers (the client's events, or LootLog's own entry points) and
-- asserts on the saved table, NeedSenseDB.loot, with the log's other inputs
-- set to disagree with the expected result where they could. Names and GUIDs
-- are invented.
TestLootLog = {}

local SELF, ZED, KAE, GROK = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003",
  "Player-1-00000004"
local SOLVI = "Player-1-00000005"
local SOLVI_NAME = "S\195\184lvi" -- a non-ASCII name: o with a stroke, as UTF-8 bytes

-- No first or last name here occurs in an item name or a fixed string (the nameless copy's tests search for them).
local PEOPLE = {
  [SELF] = { first = "Leaf", class = "DRUID" },
  [ZED] = { first = "Zed", last = "Ironfoot", class = "WARRIOR" },
  [KAE] = { first = "Kaelith", class = "MAGE" },
  [GROK] = { first = "Grok", class = "WARLOCK" },
  [SOLVI] = { first = SOLVI_NAME, class = "MAGE" },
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

local function join(guids)
  WOW.group = groupOf(guids)
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function leaveByRoster()
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
end

-- The roll API's link and the colour-wrapped one chat lines carry (client
-- notes #8): the same item, different strings.
local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end
local PANTS_API, PANTS_CHAT = apiLink(6540, "Willow Pants"), chatLink(6540, "Willow Pants")
local CLOAK_API, CLOAK_CHAT = apiLink(70011, "Thornweave Cloak"), chatLink(70011, "Thornweave Cloak")
local RING_API = apiLink(70012, "Band of Dim Embers")

local function open(rollID, handle, link, bop)
  WOW.rolls[rollID] = { link = link, name = "item", quality = 3, bop = bop == true }
  WOW.fire("START_LOOT_ROLL", rollID, 60000, handle)
end

local function drop(encounterID, handle) WOW.fire("LOOT_HISTORY_UPDATE_DROP", encounterID, handle) end
local function complete(handle) WOW.fire("LOOT_ROLLS_COMPLETE", handle) end

-- One CHAT_MSG_LOOT roll line as the client sends it: the history link, ": ",
-- then the global string's text; the GUID is arg 12.
local function lineText(handle, body) return "|HlootHistory:" .. handle .. "|h[Loot]|h: " .. body end
local function chatRaw(text, guid)
  WOW.fire("CHAT_MSG_LOOT", text, "", "", "", "", "", 0, 0, "", 0, 7, guid)
end
local function chat(handle, body, guid) chatRaw(lineText(handle, body), guid) end

local function runs() return NeedSenseDB.loot.runs end

local function handles(run)
  local out = {}
  for i, rec in ipairs(run.rolls) do out[i] = rec.handle end
  return out
end

local function onlyRecord()
  lu.assertEquals(#runs(), 1)
  lu.assertEquals(#runs()[1].rolls, 1)
  return runs()[1].rolls[1]
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

local function contains(list, value)
  for _, v in ipairs(list) do if v == value then return true end end
  return false
end

-- Core fixtures for the judge callback (as tests/core/test_lootmarks.lua builds
-- them): a cloth robe worth 100 spell damage, and players whose old chest makes
-- it exactly `gain` percent better for them. The test sets ns.Data = F.data, the
-- data LootLog hands LootMarks.
local function oldChest(gain)
  return F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / (1 + gain / 100) }, name = "Old chest" })
end
local function robe()
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, name = "Robe",
    link = PANTS_API })
end
local function mage(guid, name, gain)
  return F.player({ guid = guid, name = name, equipped = { CHEST = oldChest(gain) } })
end
local function lock(guid, name, gain)
  return F.player({ guid = guid, name = name, class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = oldChest(gain) } })
end

local function judgeWith(ns, handle, item, players)
  ns.LootLog.Judged(handle, ns.Rank.Evaluate(item, players, F.data), players)
end

-- A real-data gear item for Rolls.Judge (ItemReader reads it from WOW.items).
local function gearItem(id, name, cached)
  local link = apiLink(id, name)
  WOW.items[link] = { name = name, quality = 3, minLevel = 50, equipLoc = "INVTYPE_CHEST", classID = 4,
    subclassID = 1, bindType = 1, lines = { name, "Binds when picked up", "+10 Intellect" }, cached = cached }
  return link
end

local KNOWN_RECORD_FIELDS = {
  handle = true, itemLink = true, bop = true, encounterID = true, openedAt = true, choices = true,
  winner = true, done = true, gains = true, said = true, marks = true, shared = true,
  gearAt = true, read = true, saidNameless = true,
}

function TestLootLog:setUp()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
end

-- Input 1: START_LOOT_ROLL ----------------------------------------------------

function TestLootLog:test_start_loot_roll_creates_record()
  WOW.zone.name = "Desolace" -- GetRealZoneText disagrees: the run is named by GetInstanceInfo
  WOW.advance(5)
  open(3, 34500001, PANTS_API, true)
  open(4, 34500002, CLOAK_API, false)
  open(5, nil, RING_API) -- no handle: keys nothing
  open(6, 0, RING_API)   -- handle 0 keys nothing either
  lu.assertNotNil(runs()[1].token) -- random: checked in test_new_run_has_a_token
  lu.assertEquals(runs(), { {
    instance = "Maraudon", startedAt = WOW.epoch + 5, bosses = {}, finished = {}, token = runs()[1].token,
    rolls = {
      { handle = 34500001, itemLink = PANTS_API, bop = true, openedAt = WOW.epoch + 5, choices = {},
        done = false, shared = false },
      { handle = 34500002, itemLink = CLOAK_API, bop = false, openedAt = WOW.epoch + 5, choices = {},
        done = false, shared = false },
    },
  } })
end

function TestLootLog:test_no_record_outside_a_group()
  leaveByRoster()
  open(1, 100, PANTS_API)
  drop(425, 101)
  chat("102", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  lu.assertEquals(runs(), {})
end

function TestLootLog:test_instance_name_falls_back_to_zone()
  GetInstanceInfo = nil
  WOW.zone.name = "Desolace" -- differs from the instance name, so the source shows
  open(1, 100, PANTS_API)
  lu.assertEquals(runs()[1].instance, "Desolace")
end

function TestLootLog:test_roll_outside_instance_named_after_zone()
  WOW.zone.instance, WOW.zone.name = nil, "Desolace" -- GetInstanceInfo now says "Kalimdor"
  open(1, 100, PANTS_API)
  lu.assertEquals(runs()[1].instance, "Desolace")
end

-- Input 3: LOOT_HISTORY_UPDATE_DROP ---------------------------------------------

function TestLootLog:test_drop_event_sets_encounter_and_creates_missing_record()
  open(1, 100, PANTS_API)
  drop(425, 100)
  drop(425, 200) -- no roll window for this one (out of range)
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 2)
  lu.assertEquals(rolls[1].encounterID, 425)
  lu.assertEquals(rolls[2], { handle = 200, encounterID = 425, openedAt = WOW.epoch, choices = {},
    done = false, shared = false })
  chat("200", "Zed Ironfoot has selected Greed for: " .. CLOAK_CHAT, ZED)
  lu.assertEquals(rolls[2].itemLink, CLOAK_CHAT)
  lu.assertEquals(#runs()[1].rolls, 2)
end

-- Input 4: CHAT_MSG_LOOT -----------------------------------------------------------

function TestLootLog:test_chat_lines_fill_choices_rolls_winner()
  open(1, 100, PANTS_API)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  -- the player's own selection: the actor is UnitGUID("player") whatever arg 12 says
  chat("100", "You have selected Greed for: " .. PANTS_CHAT, ZED)
  -- no GUID on the line: the name is looked up in the roster
  chat("100", "Kaelith passed on: " .. PANTS_CHAT, nil)
  chat("100", "Need Roll - 47 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
  -- the player's own roll line comes as self = false with the player's name: arg 12 decides
  chat("100", "Greed Roll - 12 for " .. PANTS_CHAT .. " by Leaf", SELF)
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  local rec = onlyRecord()
  lu.assertEquals(rec.choices, {
    [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 47 },
    [SELF] = { name = "Leaf", class = "DRUID", choice = "greed", roll = 12 },
    [KAE] = { name = "Kaelith", class = "MAGE", choice = "pass" },
  })
  lu.assertEquals(rec.winner, ZED)
  lu.assertEquals(rec.itemLink, PANTS_API) -- the chat link does not replace the roll API's
  lu.assertIs(rec.done, true) -- final review 2: a roll with a winner is over
end

-- Final review 2: out of loot range there is no START_LOOT_ROLL and no LOOT_ROLLS_COMPLETE; the chat lines alone
-- make the record. Its "won" line ends the roll, so its encounter can finish (the boss notice) and answerers share it.
function TestLootLog:test_chat_only_won_roll_is_done_and_finishes_its_encounter()
  drop(425, 100) -- the drop event ties it (it may come; LOOT_ROLLS_COMPLETE never does)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", "Need Roll - 47 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)
  lu.assertIs(onlyRecord().done, false, "control: still rolling before the winner")
  lu.assertEquals(runs()[1].finished, {})
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  local rec = onlyRecord()
  lu.assertEquals(rec.winner, ZED)
  lu.assertIs(rec.done, true)
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)
  lu.assertEquals(runs()[1].finished, { [425] = true })
  complete(100) -- a late LOOT_ROLLS_COMPLETE changes nothing
  lu.assertIs(onlyRecord().done, true)
end

-- The reviewer's scenario: no drop event either, only the lines.
function TestLootLog:test_chat_only_won_roll_without_drop_is_done()
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  lu.assertIs(onlyRecord().done, true)
end

function TestLootLog:test_chat_line_creates_record_when_no_roll_window()
  chat("300", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("300", "Need Roll - 12 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
  lu.assertEquals(onlyRecord(), {
    handle = 300, itemLink = PANTS_CHAT, openedAt = WOW.epoch, done = false, shared = false,
    choices = { [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 12 } },
  })
end

function TestLootLog:test_unreadable_chat_line_skipped()
  open(1, 100, PANTS_API)
  local known = lineText("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT)
  local unknown = lineText("101", "Zed Ironfoot has selected Need for: " .. CLOAK_CHAT)
  WOW.secrets[known], WOW.secrets[unknown] = true, true
  chatRaw(known, ZED)
  chatRaw(unknown, ZED)
  lu.assertEquals(onlyRecord().choices, {})
  lu.assertEquals(WOW.errors, {})
end

function TestLootLog:test_all_passed_closes_open_record_by_item_id()
  open(1, 100, PANTS_API)
  open(2, 101, CLOAK_API)
  chat("100", "Zed Ironfoot passed on: " .. PANTS_CHAT, ZED)
  -- handle 0 keys nothing: the record is found by item id (chat and API links differ)
  chat("0", "Everyone passed on: " .. PANTS_CHAT, nil)
  chat("0", "Everyone passed on: " .. chatLink(99999, "Nothing Open"), nil)
  local rolls = runs()[1].rolls
  lu.assertEquals(handles(runs()[1]), { 100, 101 })
  lu.assertIs(rolls[1].done, true)
  lu.assertIs(rolls[2].done, false)
end

-- Input 5: LOOT_ROLLS_COMPLETE ------------------------------------------------------

function TestLootLog:test_rolls_complete_sets_done()
  open(1, 100, PANTS_API)
  complete(100)
  complete(555) -- no record for it: none is made
  lu.assertIs(onlyRecord().done, true)
end

-- Input 6: ENCOUNTER_END --------------------------------------------------------------

function TestLootLog:test_encounter_end_names_boss()
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  open(1, 100, PANTS_API)
  drop(425, 100)
  lu.assertEquals(runs()[1].bosses, { [425] = "Celebras the Cursed" })
  -- a boss whose ENCOUNTER_END arrives after its loot is named too
  open(2, 101, CLOAK_API)
  drop(427, 101)
  WOW.fire("ENCOUNTER_END", 427, "Landslide", 1, 5, 1)
  -- trash is never a boss
  open(3, 102, RING_API)
  drop(0, 102)
  WOW.fire("ENCOUNTER_END", 0, "Nobody", 1, 5, 1)
  lu.assertEquals(runs()[1].bosses, { [425] = "Celebras the Cursed", [427] = "Landslide" })
end

function TestLootLog:test_encounter_end_rejected_is_harmless()
  self.ns = WOW.boot(function() WOW.unknownEvents.ENCOUNTER_END = true end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance = "Maraudon"
  join({ SELF, ZED })
  lu.assertTrue(contains(self.ns.Addon.Rejected(), "ENCOUNTER_END"))
  open(1, 100, PANTS_API)
  drop(425, 100)
  complete(100)
  lu.assertEquals(onlyRecord().encounterID, 425)
  lu.assertIs(onlyRecord().done, true)
  lu.assertEquals(runs()[1].bosses, {})
  lu.assertEquals(WOW.errors, {})
end

-- Input 7: runs (design 6.5) ---------------------------------------------------------

function TestLootLog:test_new_instance_starts_new_run()
  open(1, 100, PANTS_API)
  WOW.zone.instance, WOW.zone.name = "Scholomance", "Scholomance"
  WOW.fire("PLAYER_ENTERING_WORLD")
  open(2, 200, CLOAK_API)
  local r = runs()
  lu.assertEquals(#r, 2)
  lu.assertEquals(r[1].instance, "Maraudon")
  lu.assertEquals(handles(r[1]), { 100 })
  lu.assertEquals(r[2].instance, "Scholomance")
  lu.assertEquals(handles(r[2]), { 200 })
end

function TestLootLog:test_reentering_same_instance_continues()
  open(1, 100, PANTS_API)
  WOW.zone.instance, WOW.zone.name = nil, "Desolace" -- out to repair
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("PLAYER_ENTERING_WORLD")
  open(2, 101, CLOAK_API)
  lu.assertEquals(#runs(), 1)
  lu.assertEquals(handles(runs()[1]), { 100, 101 })
end

function TestLootLog:test_finished_encounter_dropping_again_starts_new_run()
  local settle = self.ns.Defaults.recapSettleSec
  open(1, 100, PANTS_API)
  drop(425, 100)
  complete(100)
  open(2, 101, CLOAK_API) -- still open and not yet tied to a boss: holds the finish
  WOW.advance(settle + 1)
  lu.assertNil(runs()[1].finished[425])
  drop(425, 101)
  complete(101)
  WOW.advance(settle - 0.5)
  lu.assertNil(runs()[1].finished[425], "quiet for less than recapSettleSec")
  WOW.advance(1)
  lu.assertEquals(runs()[1].finished, { [425] = true })
  drop(425, 100) -- the same roll's drop again (it fires on every choice): not a reset
  lu.assertEquals(#runs(), 1)
  -- the dungeon is reset and Celebras killed again
  open(3, 102, PANTS_API)
  drop(425, 102)
  open(4, 103, CLOAK_API)
  drop(425, 103)
  open(5, 104, RING_API)
  drop(0, 104) -- trash after the reset
  local r = runs()
  lu.assertEquals(#r, 2)
  lu.assertEquals(r[2].instance, "Maraudon")
  lu.assertEquals(handles(r[1]), { 100, 101 })
  lu.assertEquals(handles(r[2]), { 102, 103, 104 })
  lu.assertEquals(r[2].finished, {})
end

-- Review Focus 2: the same writer run twice -------------------------------------------

function TestLootLog:test_repeated_events_keep_one_record()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  open(1, 100, PANTS_API, false)
  drop(425, 100)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Need Roll - 47 for " .. PANTS_CHAT .. " by Kaelith", KAE)
  judgeWith(self.ns, 100, robe(), players)
  chat("100", "Kaelith won: " .. PANTS_CHAT, KAE) -- the winner settles her Need: its mark and its offense
  local before = copy(onlyRecord())
  lu.assertNotNil(before.gains)
  lu.assertNotNil(before.marks)
  lu.assertEquals(#NeedSenseDB.reputation.players[KAE].offenses, 1)

  -- every input again, with different later data
  WOW.rolls[1] = { link = CLOAK_API, bop = true }
  WOW.fire("START_LOOT_ROLL", 1, 60000, 100)   -- P36: a rollID repeated
  WOW.rolls[9] = { link = CLOAK_API, bop = true }
  WOW.fire("START_LOOT_ROLL", 9, 60000, "100") -- the handle as chat gives it, a string
  drop(427, 100)
  drop(425, "100")
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Need Roll - 3 for " .. PANTS_CHAT .. " by Kaelith", KAE)
  judgeWith(self.ns, "100", robe(), { mage(KAE, "Kaelith", 30), lock(ZED, "Zed Ironfoot", 1) })
  chat("100", "Kaelith won: " .. PANTS_CHAT, KAE)
  complete(100)
  complete("100")
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)

  local rec = onlyRecord()
  lu.assertEquals(rec.winner, KAE)
  lu.assertEquals(#NeedSenseDB.reputation.players[KAE].offenses, 1)
  lu.assertEquals(rec.handle, 100)
  lu.assertEquals(rec.itemLink, PANTS_API)
  lu.assertIs(rec.bop, false)
  lu.assertEquals(rec.encounterID, 425)
  lu.assertEquals(rec.choices, before.choices)
  lu.assertEquals(rec.choices[KAE].roll, 47)
  lu.assertEquals(rec.gains, before.gains)
  lu.assertEquals(rec.marks, before.marks)
  lu.assertIs(rec.done, true)
  lu.assertEquals(WOW.errors, {})
end

-- Input 2: the judge callback -------------------------------------------------------

-- Final review 4, under the every-spec judge: a mark stores the roller's judged (fit-adjusted) value as rollerGain
-- and the poor fit as why = "fit", which the stored Gains row (the raw +30%) disagrees with; the page words the mark
-- from the mark, so it never contradicts its own numbers. A neck with AGI 100 and SPELL_DAMAGE 10: Zed (a Frost mage
-- in the snapshot) gains +30% on the spell damage alone, a poor fit (10 of 110 budget), so rule 1 judges him at 0;
-- Kaelith (a Marksmanship hunter in the snapshot, the class's one spec) gains +22%. (The page's text from these
-- fields is Task 8's.)
function TestLootLog:test_mark_stores_judged_value_and_poor_fit()
  self.ns.Data = F.data
  local charm = F.item({ slot = "NECK", stats = { AGI = 100, SPELL_DAMAGE = 10 }, name = "Fang Charm",
    link = PANTS_API })
  local zed = F.player({ guid = ZED, name = "Zed Ironfoot", equipped = { NECK = F.item({ slot = "NECK",
    stats = { SPELL_DAMAGE = 10 / 1.3 }, name = "Old neck" }) } })
  local kae = F.player({ guid = KAE, name = "Kaelith", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { NECK = F.item({ slot = "NECK", stats = { AGI = 100 / 1.22 }, name = "Old neck" }) } })
  open(1, 100, PANTS_API)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  judgeWith(self.ns, 100, charm, { zed, kae })
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  local rec = onlyRecord()
  lu.assertAlmostEquals(rec.gains[1].gainPct, 30, 1e-6, "the stored Gains row shows the raw gain")
  local m = rec.marks[ZED]
  lu.assertEquals({ m.type, m.rollerGain, m.why, m.best.name }, { "BIGGER_UPGRADE", 0, "fit", "Kaelith" })
  lu.assertAlmostEquals(m.best.gainPct, 22, 1e-6)
  -- Task 8 (ruling P2): the page's text for the mark the flow made is Format.MarkText of that mark.
  local texts = {}
  for _, s in ipairs(self.ns.LootPage.Model().sections) do
    for _, r in ipairs(s.rolls) do
      for _, mk in ipairs(r.marks) do texts[#texts + 1] = mk.text end
    end
  end
  lu.assertEquals(texts, { self.ns.Format.MarkText(m) })
  lu.assertEquals(texts[1], "Needed a poor fit for their class while Kaelith gained at least +22%")
end

function TestLootLog:test_judged_sets_gains_and_marks()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  open(1, 100, PANTS_API)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED) -- Need, but +22% for him: no mark
  chat("100", "You passed on: " .. PANTS_CHAT, nil)
  judgeWith(self.ns, 100, robe(), players)
  local rec = onlyRecord()
  lu.assertEquals(#rec.gains, 2)
  lu.assertEquals(rec.gains[1].guid, KAE)
  lu.assertAlmostEquals(rec.gains[1].gainPct, 2, 1e-6)
  lu.assertEquals(rec.gains[2].guid, ZED)
  lu.assertAlmostEquals(rec.gains[2].gainPct, 22, 1e-6)
  lu.assertNil(rec.marks, "a mark appears when the roll ends, not when the Need is judged")
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  lu.assertEquals(rec.marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(rec.marks[KAE].best.name, "Zed Ironfoot")
  lu.assertNil(rec.marks[ZED])
  lu.assertNil(rec.marks[SELF])
  -- a judge callback for a roll the log doesn't hold writes nothing
  judgeWith(self.ns, 999, robe(), players)
  lu.assertEquals(#runs()[1].rolls, 1)
  -- a reason instead of a verdict (an item that isn't gear, or never read): no gains
  open(2, 101, CLOAK_API)
  chat("101", "Kaelith has selected Need for: " .. CLOAK_CHAT, KAE)
  self.ns.LootLog.Judged(101, "notgear", players)
  lu.assertNil(runs()[1].rolls[2].gains)
  lu.assertNil(runs()[1].rolls[2].marks)
end

-- Final review F5: the report captures (nameless advice, the item as read, gear) come after the roll's marks and are
-- guarded on their own: one that throws is reported, and the marks, the other captures and changed() still happen.
function TestLootLog:test_a_failing_report_capture_keeps_the_marks()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  open(1, 100, PANTS_API)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED) -- settled before the verdict: a mark is recorded at once
  local changes = 0
  self.ns.LootLog.OnChange(function() changes = changes + 1 end)
  self.ns.Report.Tokenize = function() error("tokenize failed") end
  judgeWith(self.ns, 100, robe(), players) -- no error escapes the callback
  local rec = onlyRecord()
  lu.assertEquals(rec.marks[KAE].type, "BIGGER_UPGRADE")
  lu.assertEquals(changes, 1)
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(tostring(WOW.errors[1]), "tokenize failed")
  lu.assertNil(rec.saidNameless)
  lu.assertNotNil(rec.said)
  lu.assertNotNil(rec.read, "the other captures still happen")
  lu.assertNotNil(rec.gearAt)
end

function TestLootLog:test_mark_when_need_arrives_after_judging()
  self.ns.Data = F.data
  join({ SELF, ZED, KAE, GROK })
  -- Grok is a mage in this snapshot, as close to Kaelith as can be
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22), mage(GROK, "Grok", 3) }
  open(1, 100, PANTS_API)
  judgeWith(self.ns, 100, robe(), players)
  lu.assertNotNil(onlyRecord().gains)
  lu.assertNil(onlyRecord().marks)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  lu.assertNil(onlyRecord().marks, "judged, not settled")
  complete(100)
  WOW.advance(self.ns.Defaults.recapSettleSec) -- no winner line: settled as lost
  lu.assertEquals(onlyRecord().marks[KAE].type, "BIGGER_UPGRADE")
  for field in pairs(onlyRecord()) do
    lu.assertTrue(KNOWN_RECORD_FIELDS[field], "the record saves " .. field .. " (the verdict is never saved)")
  end
  -- after a /reload only the saved marks remain: a Need arriving now gets none
  local saved = NeedSenseDB
  self.ns = WOW.boot(function()
    NeedSenseDB = saved
    WOW.zone.instance = "Maraudon"
    WOW.group = groupOf({ SELF, ZED, KAE, GROK })
  end)
  self.ns.Data = F.data
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_ENTERING_WORLD")
  chat("100", "Grok has selected Need for: " .. PANTS_CHAT, GROK)
  chat("100", "Grok won: " .. PANTS_CHAT, GROK)
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)
  local rec = onlyRecord()
  lu.assertEquals(rec.choices[GROK].choice, "need")
  lu.assertEquals(rec.marks[KAE].type, "BIGGER_UPGRADE", "a saved mark in the new shape survives the reload")
  lu.assertNil(rec.marks[GROK])
end

-- The report link's inputs: gear, the item as read, nameless advice, a run token -------

local function sayingsOf(ns, verdict, nameOf)
  local parts = {}
  for _, line in ipairs(ns.Format.Verdict(verdict, ns.Data, nameOf)) do
    parts[#parts + 1] = (tostring(line):gsub("^%[NeedSense%] ", ""))
  end
  return table.concat(parts, " / ")
end

function TestLootLog:test_judged_keeps_gear_once_per_change()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  open(1, 100, PANTS_API)
  open(2, 101, PANTS_API)
  open(3, 102, PANTS_API)
  judgeWith(self.ns, 100, robe(), players)
  judgeWith(self.ns, 101, robe(), players)
  local run = runs()[1]
  lu.assertEquals(#run.gear[KAE], 1)
  lu.assertEquals(#run.gear[ZED], 1)
  lu.assertEquals(run.rolls[1].gearAt[KAE], 1)
  lu.assertEquals(run.rolls[2].gearAt[KAE], 1)
  lu.assertEquals(run.gear[KAE][1].code, self.ns.Report.GearCode(players[1].equipped))
  lu.assertEquals(run.gear[KAE][1].totals, self.ns.Report.Totals(players[1].equipped))
  lu.assertTrue(run.gear[KAE][1].inspected)
  lu.assertEquals(run.gear[KAE][1].stale, false)
  -- Kaelith's gear changes before the third roll; Zed's does not
  local later = { mage(KAE, "Kaelith", 9), players[2] }
  later[1].gearStale = true
  judgeWith(self.ns, 102, robe(), later)
  lu.assertEquals(#run.gear[KAE], 2)
  lu.assertEquals(#run.gear[ZED], 1)
  lu.assertEquals(run.rolls[3].gearAt[KAE], 2)
  lu.assertEquals(run.rolls[3].gearAt[ZED], 1)
  lu.assertEquals(run.rolls[1].gearAt[KAE], 1, "an earlier roll keeps its entry")
  lu.assertEquals(run.gear[KAE][2].totals, self.ns.Report.Totals(later[1].equipped))
  lu.assertEquals(run.gear[KAE][2].stale, true)
  -- the same verdict judged again changes nothing
  judgeWith(self.ns, 102, robe(), players)
  lu.assertEquals(#run.gear[KAE], 2)
  lu.assertEquals(run.rolls[3].gearAt[KAE], 2)
end

function TestLootLog:test_judged_keeps_each_players_level_and_appends_when_it_changes()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  players[1].level = 57
  open(1, 100, PANTS_API)
  open(2, 101, PANTS_API)
  judgeWith(self.ns, 100, robe(), players)
  local run = runs()[1]
  lu.assertEquals(run.gear[KAE][1].level, 57)
  lu.assertEquals(run.gear[ZED][1].level, 60, "the fixture's default level")
  -- same gear, new level: a second entry, and the later roll points at it
  local later = { mage(KAE, "Kaelith", 2), players[2] }
  later[1].level = 58
  judgeWith(self.ns, 101, robe(), later)
  lu.assertEquals(#run.gear[KAE], 2)
  lu.assertEquals(run.gear[KAE][2].level, 58)
  lu.assertEquals(run.rolls[2].gearAt[KAE], 2)
  lu.assertEquals(run.rolls[1].gearAt[KAE], 1)
  lu.assertEquals(#run.gear[ZED], 1, "the same level is no change")
end

function TestLootLog:test_judged_keeps_the_item_as_read()
  self.ns.Data = F.data
  local item = robe()
  item.unreadLines = { "Equip: Something odd 5%.", "Use: Boom." }
  item.unscoredEffect = true
  open(1, 100, PANTS_API)
  judgeWith(self.ns, 100, item, { mage(KAE, "Kaelith", 2) })
  local read = onlyRecord().read
  lu.assertEquals(read.slot, "CHEST")
  lu.assertEquals(read.stats, { SPELL_DAMAGE = 100 })
  lu.assertEquals(read.unread, 2)
  lu.assertEquals(read.unscored, true)
  lu.assertNotIs(read.stats, item.stats)
  item.stats.SPELL_DAMAGE = 1
  lu.assertEquals(onlyRecord().read.stats.SPELL_DAMAGE, 100)
end

function TestLootLog:test_said_nameless_has_tokens_not_names()
  self.ns.Data = F.data
  local players = { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) }
  open(1, 100, PANTS_API)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  local verdict = self.ns.Rank.Evaluate(robe(), players, F.data)
  self.ns.LootLog.Judged(100, verdict, players)
  local rec = onlyRecord()
  lu.assertEquals(rec.said, sayingsOf(self.ns, verdict), "said is what it was")
  lu.assertStrContains(rec.said, "Zed Ironfoot")
  lu.assertStrContains(rec.saidNameless, self.ns.Report.TOKEN_OPEN .. ZED .. self.ns.Report.TOKEN_CLOSE)
  lu.assertEquals(rec.saidNameless, sayingsOf(self.ns, verdict, self.ns.Report.Tokenize(players)))
  for _, person in pairs(PEOPLE) do
    lu.assertNil(rec.saidNameless:find(person.first, 1, true), person.first .. " is in saidNameless")
  end
end

function TestLootLog:test_new_run_has_a_token()
  open(1, 100, PANTS_API)
  local token = runs()[1].token
  lu.assertEquals(type(token), "string")
  lu.assertEquals(#token, 8)
  lu.assertNotNil(token:match("^[0-9a-z]+$"))
  lu.assertEquals(self.ns.LootLog.Token(runs()[1]), token)
end

function TestLootLog:test_old_run_gets_a_token_once()
  open(1, 100, PANTS_API)
  local run = runs()[1]
  run.token = nil
  local first = self.ns.LootLog.Token(run)
  lu.assertEquals(#first, 8)
  lu.assertNotNil(first:match("^[0-9a-z]+$"))
  lu.assertEquals(self.ns.LootLog.Token(run), first)
  lu.assertEquals(runs()[1].token, first, "saved")
end

function TestLootLog:test_shared_records_keep_no_report_inputs()
  self.ns.Data = F.data
  open(1, 100, PANTS_API)
  local rec = onlyRecord()
  rec.shared = true
  judgeWith(self.ns, 100, robe(), { mage(KAE, "Kaelith", 2) })
  lu.assertNil(rec.gearAt)
  lu.assertNil(rec.read)
  lu.assertNil(rec.saidNameless)
  lu.assertNil(runs()[1].gear)
end

-- Review Focus 1: a writer that runs after its guard is gone -------------------------

-- Opens two rolls: 100 on a cached item, judged at once through the real
-- Rolls.Judge (the positive control: it writes gains), and 101 on an item still
-- loading, whose judge callback is pending. Returns the uncached link and the
-- callback's snapshot.
local function openJudgedAndPending(ns)
  local players = ns.Players.Snapshot()
  local cachedLink = gearItem(70021, "Robe of Embers", true)
  local loadingLink = gearItem(70022, "Robe of Ash", false)
  open(1, 100, cachedLink)
  open(2, 101, loadingLink)
  for handle, link in pairs({ [100] = cachedLink, [101] = loadingLink }) do
    ns.Rolls.Judge(link, players, function(_, verdict) ns.LootLog.Judged(handle, verdict, players) end)
  end
  chat("100", "Zed Ironfoot has selected Need for: " .. chatLink(70021, "Robe of Embers"), ZED)
  drop(425, 100)
  complete(100) -- arms the settle timer
  lu.assertNotNil(runs()[1].rolls[1].gains, "control: an in-group judge callback writes gains")
  lu.assertNil(runs()[1].rolls[2].gains, "control: the item is still loading")
  return loadingLink, players
end

local function fireLateWriters(ns, loadingLink, players)
  WOW.cacheItem(loadingLink) -- the pending judge callback runs now
  chat("100", "Zed Ironfoot won: " .. chatLink(70021, "Robe of Embers"), ZED)
  chat("101", "Kaelith has selected Need for: " .. chatLink(70022, "Robe of Ash"), KAE)
  chat("101", "Need Roll - 30 for " .. chatLink(70022, "Robe of Ash") .. " by Kaelith", KAE)
  drop(425, 101)
  complete(101)
  complete(100)
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  ns.LootLog.Judged(100, "uncached", players)
  ns.LootLog.Merge("Maraudon", { { handle = 100, itemLink = PANTS_CHAT, choices = {} } })
  WOW.advance(ns.Defaults.recapSettleSec + 10) -- the settle timer and ItemReader's retries
end

function TestLootLog:test_late_writers_after_group_leave_do_nothing()
  local loadingLink, players = openJudgedAndPending(self.ns)
  -- GROUP_LEFT clears even while IsInGroup() still says true
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(runs(), {})
  leaveByRoster()
  fireLateWriters(self.ns, loadingLink, players)
  -- and rolls that open now, out of the group, write nothing either
  open(3, 102, RING_API)
  drop(426, 103)
  chat("104", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  self.ns.LootLog.Merge("Maraudon", { { handle = 105, itemLink = PANTS_CHAT, choices = {} } })
  lu.assertEquals(runs(), {})
  lu.assertEquals(WOW.errors, {})
end

function TestLootLog:test_leaving_seen_by_roster_rebuild_clears()
  open(1, 100, PANTS_API)
  leaveByRoster() -- no GROUP_LEFT (it may not exist on Forever)
  lu.assertEquals(runs(), {})
  lu.assertEquals(NeedSenseDB.loot.members, {})
end

function TestLootLog:test_late_writers_after_clear_do_nothing()
  local loadingLink, players = openJudgedAndPending(self.ns)
  self.ns.LootLog.Clear()
  lu.assertEquals(runs(), {})
  fireLateWriters(self.ns, loadingLink, players)
  lu.assertEquals(runs(), {})
  -- Clear empties the log; it doesn't stop it: a new roll opens a new run
  open(3, 102, RING_API)
  lu.assertEquals(#runs(), 1)
  lu.assertEquals(handles(runs()[1]), { 102 })
  lu.assertEquals(WOW.errors, {})
end

-- Review Focus 5: the load-time clear --------------------------------------------------

local function savedLoot(members)
  return {
    runs = { {
      instance = "Maraudon", startedAt = 1796100000, bosses = { [425] = "Celebras the Cursed" },
      finished = { [425] = true },
      rolls = { {
        handle = 100, itemLink = PANTS_API, bop = true, encounterID = 425, openedAt = 1796100010,
        choices = { [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 47 } },
        winner = ZED, done = true, shared = false,
      } },
    } },
    members = members,
  }
end

-- A fresh boot with `db` as the saved NeedSenseDB and `guids` as the group
-- (nil: solo), then ADDON_LOADED. The first roster event is the test's to fire.
-- `at`: the clock (WOW.now) the new session starts at; nil: 0, as after a boot.
local function reboot(self, db, guids, at)
  self.ns = WOW.boot(function()
    NeedSenseDB = db
    WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
    WOW.group = guids and groupOf(guids) or nil
    if at then WOW.now = at end
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
end

function TestLootLog:test_reload_in_same_group_keeps_runs()
  local db = { loot = savedLoot({ SELF, ZED, KAE }) }
  local expected = copy(db.loot.runs)
  reboot(self, db, { SELF, ZED, KAE })
  lu.assertEquals(NeedSenseDB.loot.runs, expected)
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(NeedSenseDB.loot.runs, expected)
  -- the log carries on in the kept run
  open(1, 101, CLOAK_API)
  lu.assertEquals(#runs(), 1)
  lu.assertEquals(handles(runs()[1]), { 100, 101 })
end

local LOAD_GRACE_SEC = 10 -- Game/LootLog.lua's grace after the first PLAYER_ENTERING_WORLD

function TestLootLog:test_login_solo_clears()
  local db = { loot = savedLoot({ SELF, ZED, KAE }) }
  reboot(self, db, nil)
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "ADDON_LOADED alone decides nothing")
  WOW.fire("PLAYER_ENTERING_WORLD")
  -- IsInGroup() false may only mean the group isn't known yet: wait out the grace
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "IsInGroup() false at the first rebuild decides nothing")
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, ZED, KAE })
  WOW.advance(LOAD_GRACE_SEC - 0.5)
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "still inside the grace")
  WOW.advance(1)
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(NeedSenseDB.loot.members, {})
end

-- WOW.group for `guids` with the listed GUIDs not known yet (UnitGUID nil):
-- Roster skips those units, so the roster is short of GetNumGroupMembers().
local function groupWithoutGuids(guids, unknown)
  local g = groupOf(guids)
  for _, m in ipairs(g.members) do
    if contains(unknown, m.guid) then m.guid = nil end
  end
  return g
end

function TestLootLog:test_login_group_unknown_at_first_then_saved_member_keeps()
  local db = { loot = savedLoot({ SELF, ZED, KAE }) }
  local expected = copy(db.loot.runs)
  reboot(self, db, nil)
  WOW.fire("GROUP_ROSTER_UPDATE") -- the first rebuild: IsInGroup() still false
  lu.assertEquals(NeedSenseDB.loot.runs, expected)
  WOW.group = groupWithoutGuids({ SELF, ZED, KAE }, { ZED, KAE })
  WOW.fire("GROUP_ROSTER_UPDATE") -- in a group now, but no party GUID known yet
  lu.assertEquals(NeedSenseDB.loot.runs, expected)
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, ZED, KAE }, "members wait for the decision")
  open(1, 101, CLOAK_API) -- undecided: the writers stay inactive
  lu.assertEquals(handles(NeedSenseDB.loot.runs[1]), { 100 })
  WOW.fire("PLAYER_ENTERING_WORLD")
  join({ SELF, ZED, KAE }) -- within the grace: a saved member is here
  WOW.advance(LOAD_GRACE_SEC + 1)
  lu.assertEquals(NeedSenseDB.loot.runs, expected)
  open(2, 102, CLOAK_API)
  lu.assertEquals(handles(NeedSenseDB.loot.runs[1]), { 100, 102 })
end

function TestLootLog:test_login_into_other_group_clears_only_when_roster_complete()
  local db = { loot = savedLoot({ SELF, ZED }) }
  reboot(self, db, nil)
  WOW.group = groupWithoutGuids({ SELF, GROK, KAE }, { GROK, KAE })
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "no party GUID known: nothing decided")
  WOW.group = groupWithoutGuids({ SELF, GROK, KAE }, { KAE })
  WOW.fire("UNIT_NAME_UPDATE", "party1")
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "Kaelith's GUID still unknown: she could be a saved member")
  join({ SELF, GROK, KAE })
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, KAE, GROK }) -- sorted by GUID
end

function TestLootLog:test_login_into_other_group_clears()
  -- the player is in both the saved members and the new group: only others count
  local db = { loot = savedLoot({ SELF, ZED }) }
  reboot(self, db, { SELF, GROK })
  lu.assertEquals(#NeedSenseDB.loot.runs, 1, "ADDON_LOADED alone decides nothing")
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, GROK })
end

function TestLootLog:test_load_repairs_missing_or_malformed_table()
  reboot(self, { loot = { runs = "junk" } }, { SELF, ZED })
  lu.assertEquals(NeedSenseDB.loot, { runs = {}, members = {}, past = {} })
  reboot(self, {}, { SELF, ZED })
  lu.assertEquals(NeedSenseDB.loot, { runs = {}, members = {}, past = {} })
end

function TestLootLog:test_members_follow_roster()
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, ZED, KAE })
  open(1, 100, PANTS_API)
  join({ SELF, ZED }) -- Kaelith leaves: the runs stay, only the player leaving clears them
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, ZED })
  lu.assertEquals(#runs(), 1)
  join({ SELF, ZED, GROK })
  lu.assertEquals(NeedSenseDB.loot.members, { SELF, ZED, GROK })
  lu.assertEquals(#runs(), 1)
end

-- Input 10: caps ---------------------------------------------------------------------------

function TestLootLog:test_caps_trim_oldest()
  lu.assertIs(self.ns.Settings.Set("recapMaxRuns", 2), true)
  lu.assertIs(self.ns.Settings.Set("recapMaxRolls", 3), true)
  open(1, 100, PANTS_API)
  WOW.zone.instance = "Scholomance"
  open(2, 200, CLOAK_API)
  WOW.zone.instance = "Stratholme"
  for i = 0, 3 do open(3 + i, 300 + i, RING_API) end
  local r = runs()
  lu.assertEquals(#r, 2)
  lu.assertEquals(r[1].instance, "Scholomance")
  lu.assertEquals(r[2].instance, "Stratholme")
  lu.assertEquals(handles(r[2]), { 301, 302, 303 })
  -- a late line for a trimmed roll does not bring it back
  chat("300", "Zed Ironfoot has selected Need for: " .. chatLink(70012, "Band of Dim Embers"), ZED)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  lu.assertEquals(#runs(), 2)
  lu.assertEquals(handles(runs()[2]), { 301, 302, 303 })
end

-- Input 8: shared records (Task 11's entry point) --------------------------------------

function TestLootLog:test_merge_adds_missing_records_only()
  self.ns.Data = F.data
  open(1, 100, PANTS_API)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  judgeWith(self.ns, 100, robe(), { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22) })
  local own = copy(onlyRecord())
  local added = self.ns.LootLog.Merge("Maraudon", {
    { handle = "100", itemLink = CLOAK_CHAT, choices = {}, winner = GROK }, -- ours (as a string): kept as is
    { handle = 101, itemLink = CLOAK_CHAT, encounterID = 425, winner = ZED, done = true,
      choices = { [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 40 } },
      gains = { { guid = ZED, gainPct = 9 } }, marks = { [ZED] = { kind = "greed" } } },
  })
  lu.assertEquals(added, 1)
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 2)
  lu.assertEquals(rolls[1], own)
  lu.assertEquals(rolls[2], {
    handle = 101, itemLink = CLOAK_CHAT, encounterID = 425, openedAt = WOW.epoch, winner = ZED, done = true,
    choices = { [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 40 } },
    shared = true,
  })
end

-- Task 11 rulings: a shared record can't complete here (no event for it will come), so
-- it is stored done, and settle() skips shared records: they never hold back an
-- encounter's "finished" and never finish one on their own.
function TestLootLog:test_merge_stores_shared_records_done()
  local added = self.ns.LootLog.Merge("Maraudon", {
    { handle = 201, itemLink = CLOAK_CHAT, encounterID = 425, winner = ZED, done = false, choices = {} },
    { handle = 202, itemLink = PANTS_CHAT, choices = {} }, -- no done field, no encounter
  })
  lu.assertEquals(added, 2)
  lu.assertIs(runs()[1].rolls[1].done, true)
  lu.assertIs(runs()[1].rolls[2].done, true)
end

-- The fallback key (encounterID + item ID + winner) applies only to boss rolls: two
-- trash rolls of one item won by one player are two rolls, matched by handle only.
function TestLootLog:test_merge_fallback_only_for_boss_rolls()
  local function rec(handle, enc)
    return { handle = handle, itemLink = CLOAK_CHAT, encounterID = enc, winner = ZED, choices = {} }
  end
  local added = self.ns.LootLog.Merge("Maraudon", {
    rec(301, 0), rec(302, 0), -- trash, twice
    rec(303, nil), rec(304, nil), -- not tied to an encounter, twice
    rec(305, 425), rec(306, 425), -- a boss: the second is the same roll under another handle
    rec(301, 0), -- the same handle again: still one
  })
  lu.assertEquals(added, 5)
  local handles = {}
  for i, r in ipairs(runs()[1].rolls) do handles[i] = r.handle end
  lu.assertEquals(handles, { 301, 302, 303, 304, 305 })
end

-- A roll everyone passed has no winner to tell it apart: two of one item from one boss are two rolls, so the
-- fallback key needs a winner and such rolls match by handle alone.
function TestLootLog:test_merge_fallback_needs_a_winner()
  local function rec(handle, winner)
    return { handle = handle, itemLink = CLOAK_CHAT, encounterID = 425, winner = winner, choices = {} }
  end
  local added = self.ns.LootLog.Merge("Maraudon", { rec(301), rec(302), rec(303, ZED), rec(304, ZED) })
  lu.assertEquals(added, 3)
  lu.assertEquals(handles(runs()[1]), { 301, 302, 303 }, "the won one still matches under another handle")
end

-- Final review 11: a merged record goes where its openedAt puts it among the run's rolls, so an earlier boss's
-- shared rolls don't show as the newest; the receiver's own records keep their order. No openedAt: now (the end).
function TestLootLog:test_merge_inserts_by_opened_at()
  open(1, 100, PANTS_API) -- opened at epoch + 0
  WOW.advance(100)
  open(2, 101, CLOAK_API) -- epoch + 100
  WOW.advance(100)
  open(3, 102, RING_API) -- epoch + 200
  local function rec(handle, at)
    return { handle = handle, itemLink = chatLink(71000 + handle, "Shared " .. handle), openedAt = at,
      encounterID = 0, winner = ZED, choices = {} }
  end
  local added = self.ns.LootLog.Merge("Maraudon", {
    rec(201, WOW.epoch + 50), rec(202, WOW.epoch - 10), rec(203, nil), rec(204, WOW.epoch + 100),
  })
  lu.assertEquals(added, 4)
  lu.assertEquals(handles(runs()[1]), { 202, 100, 201, 101, 204, 102, 203 }) -- a tie goes after ours
  local at = {}
  for i, r in ipairs(runs()[1].rolls) do at[i] = r.openedAt - WOW.epoch end
  lu.assertEquals(at, { -10, 0, 50, 100, 100, 200, 200 })
end

-- A cap trims the oldest by time, so a shared roll older than ours goes first, not our own.
function TestLootLog:test_merge_then_cap_trims_the_oldest_by_time()
  lu.assertIs(self.ns.Settings.Set("recapMaxRolls", 2), true)
  open(1, 100, PANTS_API)
  WOW.advance(100)
  open(2, 101, CLOAK_API)
  self.ns.LootLog.Merge("Maraudon", { { handle = 201, itemLink = RING_API, openedAt = WOW.epoch - 10,
    encounterID = 0, winner = ZED, choices = {} } })
  lu.assertEquals(handles(runs()[1]), { 100, 101 })
end

-- Final review 5: whatever a caller hands Merge, the stored boss and chooser names carry no "|" and no control
-- character, and are capped (LootChat.Clean).
function TestLootLog:test_merge_stores_clean_names()
  self.ns.LootLog.Merge("Maraudon", {
    { handle = 201, itemLink = CLOAK_CHAT, encounterID = 425, bossName = "Cele|cffff0000bras\n" .. ("b"):rep(80),
      winner = ZED, choices = { [ZED] = { name = "Z|Hx|hed\t", choice = "need", roll = 4 } } },
  })
  local run = runs()[1]
  lu.assertEquals(run.bosses, { [425] = "Celecffff0000bras" .. ("b"):rep(43) })
  lu.assertEquals(run.rolls[1].choices[ZED], { name = "ZHxhed", choice = "need", roll = 4 })
end

-- Shared records are done, so they never hold back an encounter. An encounter known only from shared records
-- finishes too, so a reset is seen when that boss drops again; but no boss notice prints for it (this client
-- never saw that boss's loot).
function TestLootLog:test_settle_finishes_shared_only_encounters_without_a_notice()
  open(1, 100, PANTS_API)
  drop(426, 100)
  self.ns.LootLog.Merge("Maraudon", {
    { handle = 201, itemLink = CLOAK_CHAT, encounterID = 425, bossName = "Celebras the Cursed", winner = ZED,
      choices = {} },
    { handle = 202, itemLink = RING_API, choices = {} }, -- not tied to an encounter
  })
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)
  lu.assertEquals(runs()[1].finished, { [425] = true }, "our own open roll holds back only its own encounter")
  complete(100)
  WOW.advance(self.ns.Defaults.recapSettleSec + 1)
  lu.assertEquals(runs()[1].finished, { [425] = true, [426] = true })
  local notices = {}
  for _, line in ipairs(WOW.printed) do
    if line:find(" items?, %d+ to you") then notices[#notices + 1] = line end
  end
  lu.assertEquals(#notices, 1, "control: our own boss gets its notice")
  lu.assertStrContains(notices[1], "Boss 426")
  -- the dungeon is reset and Celebras killed again: a new run, not more rolls under the old Celebras
  open(2, 102, PANTS_API)
  drop(425, 102)
  lu.assertEquals(#runs(), 2)
  lu.assertEquals(handles(runs()[2]), { 102 })
end

-- The nameless copy of removed runs (report-link design 2; plan Review Focus 1 and 4) -----------
-- The store is NeedSenseDB.loot.past. What reaches it: every remover but Clear (GROUP_LEFT, a rebuild out of a
-- group, the load check clearing from a roster rebuild or from the grace timer, the recapMaxRuns trim), the
-- prune at load and on each add, Clear (empties it), a save from before it existed, and every field a copied
-- record carries. Each test drives the real events and removers and asserts on the saved table.

local DAY = 86400

local function past() return NeedSenseDB.loot.past end

-- Each string that would name a player: every PEOPLE name part and GUID, and the GUID prefix.
local function forbidden()
  local list = { "Player-" }
  for guid, p in pairs(PEOPLE) do
    list[#list + 1] = guid
    list[#list + 1] = p.first
    if p.last then list[#list + 1] = p.last end
  end
  return list
end

-- "path: text" for each key or string value in `t` (walked recursively) that holds a name or a GUID.
local function namesIn(t)
  local found, bad = {}, forbidden()
  local function check(s, path)
    for _, b in ipairs(bad) do
      if s:find(b, 1, true) then found[#found + 1] = path .. ": " .. s end
    end
  end
  local function walk(v, path)
    if type(v) == "string" then
      check(v, path)
    elseif type(v) == "table" then
      for k, x in pairs(v) do
        if type(k) == "string" then check(k, path .. " (key)") end
        walk(x, path .. "." .. tostring(k))
      end
    end
  end
  walk(t, "")
  return found
end

local function assertNoNames(t) lu.assertEquals(namesIn(t), {}) end

-- Plays one run, through the real events, with a name or a GUID in every field a copied record carries:
-- Kaelith, Zed Ironfoot and Solvi choose on a judged roll Zed wins (choice names from the roster, gains rows
-- and said from the snapshot, saidNameless tokens holding GUIDs, Kaelith's mark naming Zed, the winner's GUID,
-- gear by GUID); a shared record merged with short names; a roll still open. Asserts the run holds them.
local function playNamedRun(ns)
  ns.Data = F.data
  join({ SELF, ZED, KAE, SOLVI })
  open(1, 100, PANTS_API)
  drop(425, 100)
  chat("100", "Kaelith has selected Need for: " .. PANTS_CHAT, KAE)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", SOLVI_NAME .. " has selected Greed for: " .. PANTS_CHAT, SOLVI)
  chat("100", "Need Roll - 47 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
  judgeWith(ns, 100, robe(), { mage(KAE, "Kaelith", 2), lock(ZED, "Zed Ironfoot", 22), mage(SOLVI, SOLVI_NAME, 5) })
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  ns.LootLog.Merge("Maraudon", { { handle = 201, itemLink = CLOAK_CHAT, encounterID = 425, winner = GROK,
    choices = { [GROK] = { name = "Grok", class = "WARLOCK", choice = "need", roll = 40 },
      [SOLVI] = { name = SOLVI_NAME, class = "MAGE", choice = "pass" } } } })
  open(3, 102, RING_API)
  chat("102", SOLVI_NAME .. " has selected Need for: " .. chatLink(70012, "Band of Dim Embers"), SOLVI)
  -- control: the run names people in each of those fields
  local run = runs()[1]
  lu.assertEquals(handles(run), { 100, 201, 102 })
  local own, shared, open3 = run.rolls[1], run.rolls[2], run.rolls[3]
  lu.assertEquals(own.choices[ZED].name, "Zed Ironfoot")
  lu.assertEquals(own.choices[SOLVI].name, SOLVI_NAME)
  lu.assertTrue(#namesIn(own.gains) >= 3, "gains rows carry the snapshot's names")
  lu.assertStrContains(own.said, "Zed Ironfoot")
  lu.assertStrContains(own.saidNameless, ZED)
  lu.assertEquals(own.marks[KAE].best.name, "Zed Ironfoot")
  lu.assertEquals(own.winner, ZED)
  lu.assertNotNil(run.gear[SOLVI])
  lu.assertNotNil(own.gearAt[KAE])
  lu.assertIs(shared.shared, true)
  lu.assertEquals(shared.choices[GROK].name, "Grok")
  lu.assertEquals(shared.winner, GROK)
  lu.assertIs(open3.done, false)
  lu.assertEquals(open3.choices[SOLVI].name, SOLVI_NAME)
  lu.assertTrue(contains(NeedSenseDB.loot.members, SOLVI))
end

-- The copy `run` must become: Report.NamelessRun of the run as it stood, plus copiedAt, and nothing else.
local function copyOf(ns, run, at)
  local c = ns.Report.NamelessRun(run)
  c.copiedAt = at
  return c
end

-- What every remover's copy of the named run must look like, besides copyOf: rolls index for index, players
-- numbered, the winner and the advice as "Player N".
local function assertNamelessShape(c, run)
  lu.assertEquals(c.token, run.token)
  lu.assertEquals(c.instance, "Maraudon")
  lu.assertEquals(#c.rolls, 3)
  local won = {}
  for _, p in ipairs(c.rolls[1].players) do
    if p.won then won[#won + 1] = p.n end
  end
  lu.assertEquals(#won, 1)
  lu.assertStrContains(c.rolls[1].said, "Player " .. won[1])
  lu.assertIs(c.rolls[2].shared, true)
  lu.assertIs(c.rolls[3].rolling, true)
end

function TestLootLog:test_leaving_by_group_left_copies_without_names()
  playNamedRun(self.ns)
  WOW.advance(60)
  local before = copy(runs()[1])
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(runs(), {})
  lu.assertEquals(past(), { copyOf(self.ns, before, time()) })
  lu.assertEquals(past()[1].copiedAt, WOW.epoch + 60)
  assertNamelessShape(past()[1], before)
  assertNoNames(past())
  lu.assertIs(self.ns.LootLog.Past(), past())
end

function TestLootLog:test_leaving_by_roster_rebuild_copies_without_names()
  playNamedRun(self.ns)
  local before = copy(runs()[1])
  leaveByRoster() -- no GROUP_LEFT (it may not exist on Forever)
  lu.assertEquals(runs(), {})
  lu.assertEquals(NeedSenseDB.loot.members, {})
  lu.assertEquals(past(), { copyOf(self.ns, before, time()) })
  assertNamelessShape(past()[1], before)
  assertNoNames(past())
end

-- The saved runs, a /reload solo, and the grace timer deciding to clear them.
function TestLootLog:test_load_check_clear_copies_without_names()
  playNamedRun(self.ns)
  local before, at = copy(runs()[1]), WOW.now + 30
  reboot(self, NeedSenseDB, nil, at)
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(past(), {}, "the check waits out the grace")
  WOW.advance(LOAD_GRACE_SEC + 1)
  lu.assertEquals(runs(), {})
  lu.assertEquals(past(), { copyOf(self.ns, before, WOW.epoch + at + LOAD_GRACE_SEC) }) -- copied when the grace ran out
  assertNamelessShape(past()[1], before)
  assertNoNames(past())
end

-- The saved runs, a /reload into a group with none of their members (Grok was only in a shared record): the
-- roster rebuild decides to clear them.
function TestLootLog:test_load_check_into_other_group_copies_without_names()
  playNamedRun(self.ns)
  local before = copy(runs()[1])
  reboot(self, NeedSenseDB, { SELF, GROK }, WOW.now + 30)
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(runs(), {})
  lu.assertEquals(past(), { copyOf(self.ns, before, time()) })
  assertNamelessShape(past()[1], before)
  assertNoNames(past())
end

function TestLootLog:test_trim_copies_the_oldest_run()
  lu.assertIs(self.ns.Settings.Set("recapMaxRuns", 2), true)
  playNamedRun(self.ns)
  WOW.zone.instance = "Scholomance"
  open(5, 300, CLOAK_API)
  lu.assertEquals(past(), {}, "control: within the cap nothing is copied")
  WOW.advance(60)
  local oldest = copy(runs()[1])
  WOW.zone.instance = "Stratholme"
  open(6, 400, RING_API)
  lu.assertEquals(#runs(), 2)
  lu.assertEquals(runs()[1].instance, "Scholomance")
  lu.assertEquals(past(), { copyOf(self.ns, oldest, time()) })
  assertNamelessShape(past()[1], oldest)
  assertNoNames(past())
end

function TestLootLog:test_group_left_then_rebuild_copies_once()
  playNamedRun(self.ns)
  WOW.fire("GROUP_LEFT")
  local first = copy(past())
  lu.assertEquals(#first, 1)
  leaveByRoster() -- the same leave, seen by the rebuild
  WOW.fire("GROUP_LEFT") -- and a second GROUP_LEFT
  lu.assertEquals(past(), first)
  -- a /reload after it: the load check has nothing to clear, and the copy stays as it was
  reboot(self, NeedSenseDB, nil, WOW.now + 30)
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(LOAD_GRACE_SEC + 1)
  lu.assertEquals(past(), first)
end

function TestLootLog:test_reload_in_group_keeps_runs_and_copies_nothing()
  open(9, 900, RING_API)
  leaveByRoster() -- a run copied earlier in the session
  playNamedRun(self.ns)
  local before = copy(past())
  lu.assertEquals(#before, 1, "control: the earlier run was copied")
  reboot(self, NeedSenseDB, { SELF, ZED, KAE, SOLVI }, WOW.now + 30)
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(LOAD_GRACE_SEC + 1)
  lu.assertEquals(handles(runs()[1]), { 100, 201, 102 }, "control: the load check kept the runs")
  lu.assertEquals(past(), before)
end

function TestLootLog:test_clear_empties_past_and_copies_nothing()
  open(9, 900, RING_API)
  leaveByRoster()
  lu.assertEquals(#past(), 1, "control: leaving copied the run")
  local calls = 0
  self.ns.LootLog.OnChange(function() calls = calls + 1 end)
  self.ns.LootLog.Clear() -- no current runs: the past runs still go
  lu.assertEquals(past(), {})
  lu.assertEquals(calls, 1)
  join({ SELF, ZED, KAE })
  open(1, 100, PANTS_API)
  self.ns.LootLog.Clear()
  lu.assertEquals(runs(), {})
  lu.assertEquals(past(), {}, "Clear copies nothing")
end

function TestLootLog:test_past_keeps_five_newest()
  local tokens = {}
  for i = 1, 7 do
    join({ SELF, ZED, KAE })
    open(i, 1000 + i, RING_API)
    tokens[i] = runs()[1].token
    WOW.advance(60)
    leaveByRoster()
  end
  local kept = {}
  for i, c in ipairs(past()) do kept[i] = c.token end
  lu.assertEquals(kept, { tokens[3], tokens[4], tokens[5], tokens[6], tokens[7] })
end

-- A /reload 7 days and a second after the first copy: it goes; the second, 7 days less a second old, stays.
function TestLootLog:test_past_drops_runs_older_than_seven_days()
  open(1, 101, RING_API)
  leaveByRoster()
  WOW.advance(2)
  join({ SELF, ZED, KAE })
  open(2, 102, RING_API)
  leaveByRoster()
  lu.assertEquals(#past(), 2)
  local second = copy(past()[2])
  reboot(self, NeedSenseDB, nil, WOW.now + 7 * DAY - 1)
  lu.assertEquals(past(), { second })
end

function TestLootLog:test_adding_a_copy_drops_runs_older_than_seven_days()
  open(1, 101, RING_API)
  leaveByRoster()
  WOW.advance(7 * DAY + 1)
  join({ SELF, ZED, KAE })
  open(2, 102, RING_API)
  local token = runs()[1].token
  leaveByRoster()
  lu.assertEquals(#past(), 1)
  lu.assertEquals(past()[1].token, token)
end

-- A later version keeping fewer past runs: the next load keeps only the newest.
function TestLootLog:test_load_prunes_past_to_the_newest_runs()
  for i = 1, 3 do
    join({ SELF, ZED, KAE })
    open(i, 100 + i, RING_API)
    leaveByRoster()
  end
  local newest, saved, at = copy(past()[3]), NeedSenseDB, WOW.now
  self.ns = WOW.boot(function()
    NeedSenseDB = saved
    WOW.now = at
  end)
  self.ns.Defaults.reportPastRuns = 1
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(past(), { newest })
end

-- A saved run whose one roll keys nothing is left with no rolls at load: the load check's clear copies only the
-- other run (saved before tokens existed: it gets one).
function TestLootLog:test_empty_run_is_not_copied()
  local db = { loot = savedLoot({ SELF, ZED, KAE }) }
  table.insert(db.loot.runs, 1, { instance = "Scholomance", startedAt = 1796000000, bosses = {}, finished = {},
    rolls = { { handle = 0, itemLink = RING_API, choices = {} } } })
  reboot(self, db, nil)
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(LOAD_GRACE_SEC + 1)
  lu.assertEquals(runs(), {})
  lu.assertEquals(#past(), 1)
  lu.assertEquals(past()[1].instance, "Maraudon")
  lu.assertEquals(#past()[1].token, 8)
  assertNoNames(past())
end

function TestLootLog:test_save_without_past_loads()
  self.ns = WOW.boot()
  lu.assertEquals(self.ns.LootLog.Past(), {}, "before ADDON_LOADED")
  local db = { loot = savedLoot({ SELF, ZED, KAE }) } -- saved before this change: no past
  reboot(self, db, { SELF, ZED, KAE })
  lu.assertEquals(past(), {})
  lu.assertEquals(self.ns.LootLog.Past(), {})
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(#runs(), 1, "control: the check kept the runs")
  leaveByRoster()
  lu.assertEquals(#past(), 1)
  assertNoNames(past())
  reboot(self, { loot = { runs = {}, members = {}, past = "junk" } }, nil)
  lu.assertEquals(past(), {})
  reboot(self, { loot = { runs = {}, members = {}, past = { "junk", { instance = "Maraudon", rolls = {} } } } }, nil)
  lu.assertEquals(past(), {}, "an entry that isn't a copy (no copiedAt) is dropped")
end

-- The copy is extra: when it fails, the runs are still removed and the error is reported.
function TestLootLog:test_a_failed_copy_still_removes_the_runs()
  open(1, 100, PANTS_API)
  self.ns.Report.NamelessRun = function() error("copy failed") end
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(runs(), {})
  lu.assertEquals(past(), {})
  lu.assertEquals(#WOW.errors, 1)
end

-- Final review F1: a copy keeps each player's gear once, not once per roll (spec 1's storage rule, applied to the
-- copy). Each roll still reports the gear it was judged with.

local REPORT_CTX = { addon = "test", weights = "w", build = "b", locale = "enUS" }

local function dataLineOf(ns, c, i)
  return ns.Report.ForRoll(c, i, REPORT_CTX, "").fields.details:match("(NSR1![^\n]*)")
end

-- The lines of serialize(t) (every key and value, one per line) equal to s.
local function occurrences(t, s)
  local n = 0
  local function walk(x)
    if type(x) == "table" then
      for k, v in pairs(x) do walk(k); walk(v) end
    elseif x == s then
      n = n + 1
    end
  end
  walk(t)
  return n
end

function TestLootLog:test_a_copy_keeps_each_gear_entry_once()
  self.ns.Data = F.data
  local function chest(id)
    return F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 90 }, link = apiLink(id, "Old chest") })
  end
  local zed = F.player({ guid = ZED, name = "Zed Ironfoot", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = chest(9100) } })
  -- three rolls judged through the real callback; Kaelith's chest changes after the first and changes back
  for i, id in ipairs({ 9001, 9002, 9001 }) do
    open(i, 100 + i, PANTS_API)
    local kae = F.player({ guid = KAE, name = "Kaelith", equipped = { CHEST = chest(id) } })
    judgeWith(self.ns, 100 + i, robe(), { kae, zed })
  end
  local run = runs()[1]
  lu.assertEquals(#run.gear[KAE], 3, "control: the live record keeps an entry for the swap back")
  lu.assertEquals(#run.gear[ZED], 1, "control: one entry for unchanged gear")
  WOW.fire("GROUP_LEFT")
  local c = past()[1]
  local codes = { kae1 = run.gear[KAE][1].code, kae2 = run.gear[KAE][2].code, zed = run.gear[ZED][1].code }
  for what, code in pairs(codes) do lu.assertEquals(occurrences(c, code), 1, what) end
  -- each roll reports the gear it saw
  local saw = { codes.kae1, codes.kae2, codes.kae1 }
  for i = 1, 3 do
    local line = self.ns.Report.Decode(dataLineOf(self.ns, c, i))
    local gearOf = {}
    for _, p in ipairs(line.players) do gearOf[p.class] = p.gear end
    lu.assertEquals({ gearOf.MAGE, gearOf.WARLOCK }, { saw[i], codes.zed }, "roll " .. i)
  end
  assertNoNames(past())
  lu.assertEquals(WOW.errors, {})
end

-- A copy saved on this branch before F1, with each roll's players carrying their gear (captured from 21f2f13's
-- Report.NamelessRun): it still loads and reads, and gives the data lines it gave then.
local function oldShapeCopy()
  return {
    copiedAt = WOW.epoch, instance = "Maraudon", startedAt = 1796000000, token = "0ldc0py1",
    rolls = {
      { done = true, rolling = false, shared = false, said = "Player 1 is the best fit (+13%)",
        item = "|cff0070dd|Hitem:70012::::::::60:::::|h[Band of Dim Embers]|h|r",
        read = { slot = "FINGER", stats = { SPELL_DAMAGE = 12, STA = 9 }, unread = 0, unscored = false },
        players = {
          { n = 1, class = "MAGE", specId = "MAGE_FROST", source = "talents", gain = 12.5, buildGain = 13,
            canUse = true, emptySlot = false, choice = "need", roll = 77, won = true, inspected = true, stale = false,
            level = 58, gear = "16914.e1506____9001.e1891______12011.s1185.u40001______",
            totals = "SPELL_DAMAGE~82_STA~12" },
          { n = 2, class = "WARRIOR", specId = "WARRIOR_ARMS", source = "declared", gain = 4, canUse = true,
            emptySlot = false, choice = "greed", roll = 5, won = false, inspected = false, stale = false, level = 60,
            gear = "10001____10005_______________", totals = "STR~20" },
        } },
      { done = true, rolling = false, shared = false,
        item = "|cff0070dd|Hitem:70013::::::::60:::::|h[Helm of the Deep]|h|r",
        read = { slot = "HEAD", stats = { STR = 15 }, unread = 2, unscored = true },
        players = {
          { n = 1, class = "MAGE", specId = "MAGE_FROST", source = "talents", gain = 3, canUse = false,
            emptySlot = false, won = false, inspected = true, stale = true, level = 59,
            gear = "16914.e1506____9009.e1891______12011.s1185.u40009______", totals = "SPELL_DAMAGE~90_STA~12" },
          { n = 2, class = "WARRIOR", specId = "WARRIOR_ARMS", source = "declared", canUse = true,
            emptySlot = true, choice = "need", roll = 66, won = true, inspected = false, stale = false, level = 60,
            gear = "10001____10005_______________", totals = "STR~20" },
        } },
    },
  }
end

local OLD_COPY_LINES = { -- captured from 21f2f13 with REPORT_CTX and no reason
  "NSR1!test!w!b!70012!FINGER!SPELL_DAMAGE~12_STA~9!0!0ldc0py1!"
    .. "1,MAGE,58,MAGE_FROST,talents,12.5,13,1,0,need,77,1,1,0,16914.e1506____9001.e1891______12011.s1185.u40001______,"
    .. "SPELL_DAMAGE~82_STA~12;2,WARRIOR,60,WARRIOR_ARMS,declared,4,,1,0,greed,5,0,0,0,10001____10005_______________,"
    .. "STR~20!9sjz8",
  "NSR1!test!w!b!70013!HEAD!STR~15!2!0ldc0py1!"
    .. "2,WARRIOR,60,WARRIOR_ARMS,declared,,,1,1,need,66,1,0,0,10001____10005_______________,STR~20;"
    .. "1,MAGE,59,MAGE_FROST,talents,3,,0,0,,,0,1,1,16914.e1506____9009.e1891______12011.s1185.u40009______,"
    .. "SPELL_DAMAGE~90_STA~12!rxrbwk",
}

function TestLootLog:test_an_old_copy_with_gear_on_each_roll_still_reads()
  local old = oldShapeCopy()
  reboot(self, { loot = { runs = {}, members = {}, past = { old } } }, nil)
  lu.assertEquals(past(), { oldShapeCopy() }, "kept at load, as it was")
  for i, want in ipairs(OLD_COPY_LINES) do lu.assertEquals(dataLineOf(self.ns, past()[1], i), want, "roll " .. i) end
  -- a run copied now sits beside it
  join({ SELF, ZED, KAE })
  open(1, 101, RING_API)
  leaveByRoster()
  lu.assertEquals(#past(), 2)
  lu.assertIs(past()[1], old)
  lu.assertEquals(WOW.errors, {})
end

-- OnChange ------------------------------------------------------------------------------------

function TestLootLog:test_on_change_after_each_write_under_pcall()
  local calls = 0
  self.ns.LootLog.OnChange(function() error("listener failed") end)
  self.ns.LootLog.OnChange(function() calls = calls + 1 end)
  open(1, 100, PANTS_API)
  lu.assertEquals(calls, 1)
  lu.assertEquals(#WOW.errors, 1)
  complete(100)
  lu.assertEquals(calls, 2)
  complete(100) -- nothing new written
  lu.assertEquals(calls, 2)
  self.ns.LootLog.Clear()
  lu.assertEquals(calls, 3)
  lu.assertEquals(self.ns.LootLog.Runs(), {})
end
