local lu = require("luaunit")

-- End to end on the real generated data (NS.Data): a 5-player party whose gear
-- and specs reach the inspect cache the way the game fills it (NotifyInspect ->
-- INSPECT_READY -> ItemReader), then START_LOOT_ROLL -> Rolls -> Core -> chat.
-- The group follows the real-data owner example (tests/realdata/
-- test_owner_examples.lua, R40): an Enhancement shaman in agility/strength
-- mail, a Restoration druid (the player, leading the party), a Combat rogue,
-- a Marksmanship hunter and a Frost mage.
TestRolls = {}

local SELF, SHAM, ROG, HUN, MAG = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003",
  "Player-1-00000004", "Player-1-00000005"

-- Spec IDs seeded per ruling P3 (real Data has none yet).
local SPEC_IDS = {
  SHAMAN_ENHANCEMENT = 9001, DRUID_RESTORATION = 9002, ROGUE_COMBAT = 9003,
  HUNTER_MARKSMANSHIP = 9004, MAGE_FROST = 9005,
}

local CLASS_ARMOR = 4
local SUB = { MISC = 0, CLOTH = 1, LEATHER = 2, MAIL = 3 }
local STAT_TEXT = { AGI = "Agility", STR = "Strength", STA = "Stamina", INT = "Intellect", SPI = "Spirit" }

local nextId = 70000

-- Registers a fake item (tooltip lines built from stats) and returns its link.
-- o = { name, equipLoc, armor = "MAIL"|..., quality, minLevel, bindType, stats,
--       extraLines, cached, classID, subclassID }
local function makeItem(o)
  nextId = nextId + 1
  local quality = o.quality or 4
  local colour = quality == 4 and "a335ee" or "0070dd"
  local link = "|cff" .. colour .. "|Hitem:" .. nextId .. "::::::::60:::::|h[" .. o.name .. "]|h|r"
  local lines = { o.name }
  if o.bindType == 1 then lines[#lines + 1] = "Binds when picked up" end
  local keys = {}
  for k in pairs(o.stats or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do lines[#lines + 1] = "+" .. o.stats[k] .. " " .. STAT_TEXT[k] end
  for _, l in ipairs(o.extraLines or {}) do lines[#lines + 1] = l end
  WOW.items[link] = {
    name = o.name, quality = quality, minLevel = o.minLevel or 60, equipLoc = o.equipLoc,
    classID = o.classID or CLASS_ARMOR, subclassID = o.subclassID or SUB[o.armor or "MISC"],
    bindType = o.bindType or 1, lines = lines, cached = o.cached,
  }
  return link
end

-- Inventory slot ids (Inspect.lua's SLOTS) for the gear below.
local INV = { HEAD = 1, SHOULDER = 3, CHEST = 5, LEGS = 7, HANDS = 10, FINGER1 = 11, FINGER2 = 12 }
local EQUIP_LOC = { HEAD = "INVTYPE_HEAD", SHOULDER = "INVTYPE_SHOULDER", CHEST = "INVTYPE_CHEST",
  LEGS = "INVTYPE_LEGS", HANDS = "INVTYPE_HAND", FINGER1 = "INVTYPE_FINGER", FINGER2 = "INVTYPE_FINGER" }

local SLOT_NAME = { HEAD = "Helm", SHOULDER = "Spaulders", CHEST = "Hauberk", LEGS = "Legguards",
  HANDS = "Gauntlets", FINGER1 = "Band", FINGER2 = "Signet" }

-- { [slot] = { stats, armor } } -> { [invSlot] = link }
local function kit(who, pieces)
  local slots = {}
  for slot, p in pairs(pieces) do
    slots[INV[slot]] = makeItem({ name = who .. "'s " .. SLOT_NAME[slot], equipLoc = EQUIP_LOC[slot], armor = p.armor,
      stats = p.stats, quality = p.quality or 4, minLevel = p.minLevel or 60, bindType = 2 })
  end
  return slots
end

local function member(unit, guid, first, class, leader)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, leader = leader == true }
end

-- The R40 shaman's quality-4 AGI/STR mail (realdata agiShaman()).
local function shamanKit()
  local function m(stats) return { stats = stats, armor = "MAIL" } end
  return kit("Sham", {
    HEAD = m({ AGI = 8, STR = 6 }), SHOULDER = m({ AGI = 10, STR = 10 }), CHEST = m({ AGI = 15, STR = 12 }),
    LEGS = m({ AGI = 15, STR = 12 }), HANDS = m({ AGI = 10, STR = 10 }),
    FINGER1 = { stats = { STR = 3 } }, FINGER2 = { stats = { STR = 15 } },
  })
end

-- The others' light kits (realdata twoSpecOthers(), quality 3 level 58).
local function lightKit(who, pieces)
  for _, p in pairs(pieces) do p.quality, p.minLevel = 3, 58 end
  return kit(who, pieces)
end

-- Builds the party and drives every inspect to completion.
local function formGroup(ns)
  WOW.inspectable[SELF] = { spec = SPEC_IDS.DRUID_RESTORATION,
    slots = lightKit("Leaf", { FINGER1 = { stats = { INT = 1 } }, FINGER2 = { stats = { INT = 1 } } }) }
  WOW.inspectable[SHAM] = { spec = SPEC_IDS.SHAMAN_ENHANCEMENT, slots = shamanKit() }
  WOW.inspectable[ROG] = { spec = SPEC_IDS.ROGUE_COMBAT,
    slots = lightKit("Rog", { HEAD = { stats = { AGI = 1 }, armor = "LEATHER" } }) }
  WOW.inspectable[HUN] = { spec = SPEC_IDS.HUNTER_MARKSMANSHIP,
    slots = lightKit("Hun", { HEAD = { stats = { AGI = 18, STA = 10, INT = 6 }, armor = "MAIL" } }) }
  WOW.inspectable[MAG] = { spec = SPEC_IDS.MAGE_FROST,
    slots = lightKit("Mag", { HEAD = { stats = { INT = 5, SPI = 3 }, armor = "CLOTH" } }) }
  WOW.group = { raid = false, members = {
    member("player", SELF, "Leaf", "DRUID", true),
    member("party1", SHAM, "Sham", "SHAMAN"),
    member("party2", ROG, "Rog", "ROGUE"),
    member("party3", HUN, "Hun", "HUNTER"),
    member("party4", MAG, "Mag", "MAGE"),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  -- answer each NotifyInspect as the client does, one at a time
  local answered = 0
  for _ = 1, 20 do
    if answered < #WOW.inspects then
      answered = answered + 1
      WOW.fire("INSPECT_READY", WOW.inspects[answered].guid)
    end
    WOW.advance(ns.Defaults.inspectGapSec)
  end
  for _, guid in ipairs({ SELF, SHAM, ROG, HUN, MAG }) do
    local e = ns.Inspect.Get(guid)
    assert(e and e.complete, "inspect incomplete for " .. guid)
  end
  WOW.advance(ns.Defaults.introDelaySec) -- let the intro line go out
  WOW.sent = {}
end

-- The mail agility helm from the R40 example: AGI 20, STR 12, STA 10, BoP.
local function helm(cached)
  return makeItem({ name = "Stormrider Helm", equipLoc = "INVTYPE_HEAD", armor = "MAIL",
    stats = { AGI = 20, STR = 12, STA = 10 }, cached = cached })
end

-- Opens a roll window on `link` the way the client does.
local function openRoll(rollID, link, bop, rollTimeMs)
  local it = WOW.items[link]
  WOW.rolls[rollID] = { link = link, name = it and it.name, quality = it and it.quality or 4, bop = bop ~= false }
  WOW.fire("START_LOOT_ROLL", rollID, rollTimeMs or 180000, 29168131 + rollID)
end

-- What NeedSense should say: Core's own verdict on the read item and players.
local function expectedLines(ns, link, players)
  local item
  ns.ItemReader.Read(link, function(it) item = it end)
  assert(item, "item not readable")
  local v = ns.Rank.Evaluate(item, players or ns.Players.Snapshot(), ns.Data)
  return ns.Format.Verdict(v, ns.Data), v
end

local function sentTexts()
  local out = {}
  for i, m in ipairs(WOW.sent) do out[i] = m.msg end
  return out
end

function TestRolls:setUp()
  self.ns = WOW.boot()
  for key, id in pairs(SPEC_IDS) do self.ns.Data.Specs[key].specIds = { id } end
  formGroup(self.ns)
end

-- Other gear for the multi-roll tests.
local function clothHelm()
  return makeItem({ name = "Hood of Frost", equipLoc = "INVTYPE_HEAD", armor = "CLOTH",
    stats = { INT = 22, STA = 10 }, extraLines = {
      "Equip: Increases damage and healing done by magical spells and effects by up to 20." } })
end
local function leatherHelm()
  return makeItem({ name = "Shadowstalker Cowl", equipLoc = "INVTYPE_HEAD", armor = "LEATHER",
    stats = { AGI = 22, STA = 12 } })
end
local function ring()
  return makeItem({ name = "Band of the Wild", equipLoc = "INVTYPE_FINGER", stats = { AGI = 12, STR = 8 } })
end

-- Lines of several expected verdicts, in order, as one list.
local function concat(...)
  local out = {}
  for _, list in ipairs({ ... }) do
    for _, l in ipairs(list) do out[#out + 1] = l end
  end
  return out
end

local function party(lines)
  local out = {}
  for i, l in ipairs(lines) do out[i] = { msg = l, chatType = "PARTY" } end
  return out
end

function TestRolls:test_bop_roll_posts_one_verdict()
  local ns, link = self.ns, helm()
  local lines, v = expectedLines(ns, link)
  -- the engine's own result on the real data: the Enhancement shaman is best
  lu.assertEquals(v.outcome, "clear")
  lu.assertEquals(v.bySpec[1].player.guid, SHAM)
  lu.assertEquals(v.bySpec[1].specId, "SHAMAN_ENHANCEMENT")
  lu.assertEquals(#lines, 1)
  lu.assertStrContains(lines[1], "Sham (Shaman-Enh)")
  openRoll(1, link)
  lu.assertEquals(WOW.sent, {}) -- judged on the next frame, not inside the event
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(lines))
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(lines))
  lu.assertEquals(WOW.errors, {})
end

-- The loot log decides whether it is active after ADDON_LOADED and a roster event.
local function logOn()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function savedRolls() return NeedSenseDB.loot.runs[1].rolls end

local function boeHelm(cached)
  return makeItem({ name = "Boots of Ease", equipLoc = "INVTYPE_HEAD", armor = "MAIL",
    stats = { AGI = 20, STR = 12, STA = 10 }, bindType = 2, cached = cached })
end

-- Owner decision 2026-12-07: every drop is evaluated, and a Bind-on-Equip roll is posted like a
-- Bind-on-Pickup one, except a "no clear upgrade" verdict (trash BoE greens stay quiet).
function TestRolls:test_boe_roll_with_an_upgrade_posts()
  local ns = self.ns
  logOn()
  local link = boeHelm()
  local lines, v = expectedLines(ns, link)
  lu.assertEquals(v.outcome, "clear") -- someone gains: there is advice to post
  openRoll(1, link, false)
  local record = savedRolls()[1]
  lu.assertNil(record.gains) -- not judged yet
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(lines))
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(lines)) -- once, no backup repeat
  lu.assertEquals(WOW.errors, {})
  lu.assertFalse(record.bop)
  lu.assertEquals(#record.gains, 5)
  local gain
  for _, row in ipairs(record.gains) do
    if row.guid == SHAM then gain = row.gainPct end
  end
  lu.assertTrue(gain ~= nil and gain > 0)
  -- what NeedSense would have said, as plain text with no prefix and no marks
  lu.assertEquals(record.said, (table.concat(lines, " / "):gsub("^%[NeedSense%] ", "")))
  lu.assertStrContains(record.said, "Sham (Shaman-Enh)")
  lu.assertNil(record.said:find("[NeedSense]", 1, true))
end

function TestRolls:test_bop_roll_saves_said_and_posts()
  local ns = self.ns
  logOn()
  local link = helm()
  local lines = expectedLines(ns, link)
  openRoll(1, link, true)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(lines))
  local record = savedRolls()[1]
  lu.assertTrue(record.bop)
  lu.assertEquals(record.said, (table.concat(lines, " / "):gsub("^%[NeedSense%] ", "")))
  lu.assertEquals(#record.gains, 5)
end

-- A BoE mail helm worth less than what the two mail wearers have: "none", so not posted.
function TestRolls:test_boe_roll_with_no_clear_upgrade_not_posted()
  local ns = self.ns
  logOn()
  local link = makeItem({ name = "Scaled Coif", equipLoc = "INVTYPE_HEAD", armor = "MAIL", stats = { STA = 4 },
    bindType = 2 })
  local lines, v = expectedLines(ns, link)
  lu.assertEquals(v.outcome, "none")
  lu.assertEquals(v.unchecked, {})
  lu.assertTrue(#lines > 0) -- a BoP roll would post this "greed away" line
  openRoll(1, link, false)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
  local record = savedRolls()[1]
  lu.assertFalse(record.bop)
  lu.assertNotNil(record.gains) -- still evaluated for the Loot page
  lu.assertEquals(record.said, (table.concat(lines, " / "):gsub("^%[NeedSense%] ", "")))
end

-- The reported case: one boss drops a BoE and a BoP item with upgrades; both are posted, in roll order.
function TestRolls:test_boe_and_bop_together_both_post()
  local ns = self.ns
  logOn()
  local boe, bop = leatherHelm(), helm()
  local boeLines, boeVerdict = expectedLines(ns, boe)
  lu.assertNotEquals(boeVerdict.outcome, "none")
  local bopLines = expectedLines(ns, bop)
  local posted = {}
  local post = ns.Announce.Post
  ns.Announce.Post = function(lines, key, deadline)
    posted[#posted + 1] = key
    return post(lines, key, deadline)
  end
  local frames = {}
  local after = C_Timer.After
  C_Timer.After = function(sec, fn)
    if sec == 0 then frames[#frames + 1] = fn else after(sec, fn) end
  end
  openRoll(1, boe, false, 2000)
  openRoll(2, bop, true, 2000)
  table.remove(frames, 1)() -- the BoE's frame
  lu.assertEquals(WOW.sent, party(boeLines))
  table.remove(frames, 1)() -- the BoP's frame
  C_Timer.After = after
  lu.assertEquals(WOW.sent, party(concat(boeLines, bopLines)))
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(concat(boeLines, bopLines))) -- no backup repeats
  lu.assertEquals(posted, { boe, bop })
  lu.assertEquals(WOW.errors, {})
  local rolls = savedRolls()
  lu.assertEquals(#rolls, 2)
  lu.assertFalse(rolls[1].bop)
  lu.assertTrue(rolls[2].bop)
  lu.assertNotNil(rolls[1].gains)
  lu.assertNotNil(rolls[2].gains)
end

function TestRolls:test_non_gear_roll_recorded_without_gains()
  local ns = self.ns
  logOn()
  local recipe = makeItem({ name = "Recipe: Elixir of Brute Force", equipLoc = "", classID = 9, subclassID = 6 })
  local evaluated = 0
  local evaluate = ns.Rank.Evaluate
  ns.Rank.Evaluate = function(...) evaluated = evaluated + 1; return evaluate(...) end
  openRoll(1, recipe, false)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(evaluated, 0)
  local record = savedRolls()[1]
  lu.assertNotNil(record)
  lu.assertNil(record.gains)
  lu.assertNil(record.said)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
end

function TestRolls:test_judged_called_with_snapshot_taken_at_open()
  local ns, link = self.ns, boeHelm(false)
  logOn()
  local atOpen = ns.Players.Snapshot()
  openRoll(1, link, false)
  -- the shaman leaves before the roll is judged or read
  table.remove(WOW.group.members, 2)
  for i = 2, #WOW.group.members do WOW.group.members[i].unit = "party" .. (i - 1) end
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(ns.Inspect.Get(SHAM))
  WOW.advance(0)
  lu.assertNil(savedRolls()[1].gains) -- still loading
  WOW.cacheItem(link)
  local read
  ns.ItemReader.Read(link, function(it) read = it end)
  local expected = ns.LootMarks.Gains(read, atOpen, ns.Data)
  local gains = savedRolls()[1].gains
  lu.assertEquals(#gains, 5)
  lu.assertEquals(gains, expected)
  local sham
  for _, row in ipairs(gains) do
    if row.guid == SHAM then sham = row end
  end
  lu.assertTrue(sham ~= nil and sham.gainPct ~= nil and sham.gainPct > 0)
  -- a BoE roll with an upgrade is posted (owner decision 2026-12-07), from the snapshot taken at open
  lu.assertEquals(WOW.sent, party(ns.Format.Verdict(ns.Rank.Evaluate(read, atOpen, ns.Data), ns.Data)))
end

function TestRolls:test_bop_non_gear_roll_ignored()
  local ns = self.ns
  local recipe = makeItem({ name = "Recipe: Elixir of Brute Force", equipLoc = "", classID = 9, subclassID = 6 })
  local tabard = makeItem({ name = "Tabard of the Wild", equipLoc = "INVTYPE_TABARD" })
  local mount = makeItem({ name = "Reins of the Raptor", equipLoc = "", classID = 15, subclassID = 5 })
  openRoll(1, recipe)
  openRoll(2, tabard)
  openRoll(3, mount)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
  for _, link in ipairs({ recipe, tabard, mount }) do
    local got
    ns.Rolls.Judge(link, ns.Players.Snapshot(), function(...) got = { ... } end)
    lu.assertEquals(got, { nil, "notgear" })
  end
end

function TestRolls:test_uncached_item_posts_after_item_info()
  local ns, link = self.ns, helm(false)
  openRoll(1, link)
  WOW.advance(0)
  WOW.advance(1)
  lu.assertEquals(WOW.sent, {}) -- never a half-read item
  WOW.cacheItem(link) -- GET_ITEM_INFO_RECEIVED
  local lines = expectedLines(ns, link)
  lu.assertEquals(WOW.sent, party(lines))
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(lines))
end

function TestRolls:test_item_that_never_reads_posts_nothing()
  openRoll(1, helm(false))
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
end

function TestRolls:test_four_rolls_same_frame_each_posted_once_in_order()
  local ns = self.ns
  local links = { helm(), clothHelm(), leatherHelm(), ring() }
  -- judgements counted per frame: each After(0) callback judges one roll
  local evaluated = 0
  local evaluate = ns.Rank.Evaluate
  ns.Rank.Evaluate = function(...) evaluated = evaluated + 1; return evaluate(...) end
  local frames = {}
  local after = C_Timer.After
  C_Timer.After = function(sec, fn)
    if sec == 0 then frames[#frames + 1] = fn else after(sec, fn) end
  end
  -- the client may open the windows in any order within the frame
  for _, id in ipairs({ 3, 1, 4, 2 }) do openRoll(id, links[id]) end
  lu.assertEquals(WOW.sent, {})
  local ran = 0
  while #frames > 0 do
    local before = evaluated
    table.remove(frames, 1)()
    ran = ran + 1
    lu.assertEquals(evaluated, before + 1, "frame " .. ran)
  end
  lu.assertEquals(ran, 4)
  C_Timer.After = after
  ns.Rank.Evaluate = evaluate
  local expected = {}
  for i, link in ipairs(links) do
    local lines = expectedLines(ns, link)
    lu.assertTrue(#lines > 0, "roll " .. i .. " has a line")
    expected[i] = lines
  end
  lu.assertEquals(sentTexts(), concat(expected[1], expected[2], expected[3], expected[4]))
  WOW.advance(200)
  lu.assertEquals(#WOW.sent, #concat(expected[1], expected[2], expected[3], expected[4]))
end

function TestRolls:test_loading_item_does_not_hold_up_later_rolls()
  local ns = self.ns
  local slow, fast = helm(false), clothHelm()
  openRoll(1, slow)
  openRoll(2, fast)
  WOW.advance(0)
  lu.assertEquals(sentTexts(), expectedLines(ns, fast))
  WOW.cacheItem(slow)
  lu.assertEquals(sentTexts(), concat(expectedLines(ns, fast), expectedLines(ns, slow)))
end

function TestRolls:test_snapshot_at_roll_open()
  local ns, link = self.ns, helm(false)
  local atOpen = ns.Players.Snapshot()
  openRoll(1, link)
  -- the shaman leaves in the same frame, before the roll is judged or read
  table.remove(WOW.group.members, 2)
  for i = 2, #WOW.group.members do WOW.group.members[i].unit = "party" .. (i - 1) end -- as the client renumbers
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(ns.Inspect.Get(SHAM))
  lu.assertEquals(#ns.Players.Snapshot(), 4)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, {})
  WOW.cacheItem(link)
  local lines = expectedLines(ns, link, atOpen)
  lu.assertStrContains(lines[1], "Sham (Shaman-Enh)")
  lu.assertEquals(WOW.sent, party(lines))
  lu.assertEquals(WOW.errors, {})
end

function TestRolls:test_not_announcer_posts_nothing()
  local ns, link = self.ns, helm()
  -- the shaman leads and runs NeedSense too: the election makes them announcer
  WOW.group.members[1].leader = false
  WOW.group.members[2].leader = true
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.2.0 " .. SHAM, "PARTY", WOW.senderName(SHAM))
  lu.assertFalse(ns.Announce.IsAnnouncer())
  local lines = expectedLines(ns, link)
  openRoll(1, link)
  WOW.advance(0)
  WOW.advance(1)
  -- the announcer's line arrives before our backup would fire
  WOW.fire("CHAT_MSG_PARTY", lines[1], "Sham", "", "", "", "", 0, 0, "", 0, 1, SHAM)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_verdict_after_roll_time_not_posted()
  local link = helm(false)
  openRoll(1, link, true, 3000)
  WOW.advance(0)
  WOW.advance(3.5)
  WOW.cacheItem(link) -- read completes after the 3 s roll closed
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
end

function TestRolls:test_same_roll_id_judged_once()
  local ns, link = self.ns, helm()
  local lines = expectedLines(ns, link)
  openRoll(7, link)
  openRoll(7, link)
  WOW.advance(0)
  openRoll(7, link)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(lines))
end

function TestRolls:test_nil_link_roll_ignored()
  local reads = 0
  local read = self.ns.ItemReader.Read
  self.ns.ItemReader.Read = function(...) reads = reads + 1; return read(...) end
  WOW.rolls[1] = { name = "Mystery", quality = 4, bop = true }
  WOW.fire("START_LOOT_ROLL", 1, 180000, 5)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(reads, 0)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.errors, {})
end

-- An error while judging roll 1 goes to the error handler; roll 2 still posts.
local function assertErrorIsolated(ns, module, fnName)
  local bad, good = helm(), clothHelm()
  local goodLines = expectedLines(ns, good)
  expectedLines(ns, bad) -- cached: judged synchronously inside the queue's frame
  local original = ns[module][fnName]
  ns[module][fnName] = function(a, b, ...)
    local first = fnName == "Evaluate" and a or fnName == "Verdict" and a.item or b
    local isBad = (type(first) == "table" and first.link == bad) or first == bad
    if isBad then error(module .. "." .. fnName .. " exploded") end
    return original(a, b, ...)
  end
  openRoll(1, bad)
  openRoll(2, good)
  WOW.advance(0)
  WOW.advance(200)
  ns[module][fnName] = original
  lu.assertEquals(#WOW.errors, 1, module)
  lu.assertStrContains(tostring(WOW.errors[1]), module .. "." .. fnName .. " exploded")
  lu.assertEquals(sentTexts(), goodLines)
end

function TestRolls:test_core_error_does_not_stop_queue()
  assertErrorIsolated(self.ns, "Rank", "Evaluate")
end

function TestRolls:test_format_error_does_not_stop_queue()
  assertErrorIsolated(self.ns, "Format", "Verdict")
end

function TestRolls:test_announce_error_does_not_stop_queue()
  assertErrorIsolated(self.ns, "Announce", "Post")
end

function TestRolls:test_error_after_async_read_goes_to_error_handler()
  local ns, link = self.ns, helm(false)
  local original = ns.Rank.Evaluate
  ns.Rank.Evaluate = function() error("late explosion") end
  openRoll(1, link)
  WOW.advance(0)
  WOW.cacheItem(link)
  ns.Rank.Evaluate = original
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(tostring(WOW.errors[1]), "late explosion")
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_empty_lines_not_posted()
  local ns = self.ns
  ns.Defaults.announceNone = false
  local plate = makeItem({ name = "Lionheart Helm", equipLoc = "INVTYPE_HEAD", classID = CLASS_ARMOR,
    subclassID = 4, stats = { STR = 18, STA = 12 } })
  local lines, v = expectedLines(ns, plate)
  lu.assertEquals(v.outcome, "none")
  lu.assertEquals(lines, {})
  local posted = 0
  local post = ns.Announce.Post
  ns.Announce.Post = function(...) posted = posted + 1; return post(...) end
  openRoll(1, plate)
  WOW.advance(0)
  lu.assertEquals(posted, 0)
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_judge_calls_back_without_posting()
  local ns, link = self.ns, helm()
  local expected, ev = expectedLines(ns, link)
  local got
  ns.Rolls.Judge(link, ns.Players.Snapshot(), function(lines, verdict) got = { lines, verdict } end)
  lu.assertEquals(got[1], expected)
  lu.assertEquals(got[2].outcome, ev.outcome)
  lu.assertEquals(got[2].bySpec[1].player.guid, SHAM)
  lu.assertEquals(WOW.sent, {})
  ns.Rolls.Judge("not a link", {}, function(...) got = { ... } end)
  lu.assertEquals(got, { nil, "badlink" })
  got = nil
  ns.Rolls.Judge(helm(false), ns.Players.Snapshot(), function(...) got = { ... } end)
  lu.assertNil(got)
  WOW.advance(30)
  lu.assertEquals(got, { nil, "uncached" })
  lu.assertEquals(WOW.sent, {})
end

-- P42/P43: the roll path posts nothing where NeedSense has no ground to stand on.
-- Judge (and /ns test) still return the lines.

-- Makes the inspect cache forget `guids` (as if never inspected) from now on.
local function uninspected(ns, guids)
  local skip = {}
  for _, g in ipairs(guids) do skip[g] = true end
  local get = ns.Inspect.Get
  ns.Inspect.Get = function(guid) if not skip[guid] then return get(guid) end end
end

local function judged(ns, link)
  local got
  ns.Rolls.Judge(link, ns.Players.Snapshot(), function(lines, v) got = { lines = lines, verdict = v } end)
  return got
end

local EFFECT = "Equip: 2% chance on melee hit to gain 1 extra attack."

local function plateHelm(extra)
  return makeItem({ name = "Lionheart Helm", equipLoc = "INVTYPE_HEAD", classID = CLASS_ARMOR,
    subclassID = 4, stats = { STR = 18, STA = 12 }, extraLines = extra })
end

-- A mail helm that is no upgrade for the two mail wearers, with an effect NeedSense can't score.
local function effectMailHelm()
  return makeItem({ name = "Scaled Cap", equipLoc = "INVTYPE_HEAD", armor = "MAIL", stats = { STA = 4 },
    extraLines = { EFFECT } })
end

-- P42, amended 2026-12-09 (owner, after an in-game run where Hand of Justice got no line): a Bind-on-Pickup
-- "no clear upgrade" with an effect NeedSense can't score is posted, worded as a reading of the stats alone.
function TestRolls:test_unscored_none_posted_without_greed_away()
  local ns = self.ns
  local link = effectMailHelm()
  local got = judged(ns, link)
  lu.assertEquals(got.verdict.outcome, "none")
  lu.assertEquals(got.verdict.unchecked, {})
  lu.assertTrue(got.verdict.unscored)
  openRoll(1, link)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(got.lines))
  lu.assertStrContains(WOW.sent[1].msg, "no clear upgrade by its stats (has an effect not scored)")
  lu.assertNil(WOW.sent[1].msg:find("greed away", 1, true))
end

-- The in-game case: two drops from one boss open in one frame, both "no clear upgrade", one of them with an
-- unscored effect (Emperor Dagran Thaurissan: Guiding Stave of Wisdom and Hand of Justice). Both are posted.
function TestRolls:test_two_none_drops_one_with_unscored_effect_both_posted()
  local ns = self.ns
  local plain = makeItem({ name = "Plain Coif", equipLoc = "INVTYPE_HEAD", armor = "MAIL", stats = { STA = 4 } })
  local effect = effectMailHelm()
  local plainLines, effectLines = expectedLines(ns, plain), expectedLines(ns, effect)
  openRoll(1, plain)
  openRoll(2, effect)
  WOW.advance(0)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(sentTexts(), concat(plainLines, effectLines))
end

-- The Bind-on-Equip rule (owner decision 2026-12-07) still comes first: a BoE "no clear upgrade" stays
-- unposted with an unscored effect too.
function TestRolls:test_boe_unscored_none_not_posted()
  local ns = self.ns
  local link = effectMailHelm()
  lu.assertTrue(judged(ns, link).verdict.unscored)
  openRoll(1, link, false)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
end

-- In-game run 2026-12-03 (Girdle of Extracted Answers): a plate item with an unscored effect in a group where
-- nobody can wear plate. The effect can't matter to anyone here, so "greed away" is no fake certainty (P42).
function TestRolls:test_unscored_none_posted_when_nobody_can_use_it()
  local ns, link = self.ns, plateHelm({ EFFECT })
  local got = judged(ns, link)
  lu.assertEquals(got.verdict.outcome, "none")
  lu.assertFalse(got.verdict.unscored)
  lu.assertTrue(#got.lines > 0)
  openRoll(1, link)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(got.lines))
  lu.assertStrContains(WOW.sent[1].msg, "greed away")
end

function TestRolls:test_effect_only_item_not_posted()
  local ns = self.ns
  local trinket = makeItem({ name = "Hand of Chaos", equipLoc = "INVTYPE_TRINKET", extraLines = { EFFECT } })
  local got = judged(ns, trinket)
  lu.assertTrue(got.verdict.unscored)
  lu.assertEquals(next(got.verdict.item.stats), nil)
  lu.assertNotEquals(got.verdict.outcome, "none") -- empty trinket slots: a "fill" verdict
  lu.assertTrue(#got.lines > 0)
  openRoll(1, trinket)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_unscored_effect_on_a_scored_upgrade_still_posted()
  local ns = self.ns
  local link = makeItem({ name = "Stormrider Helm", equipLoc = "INVTYPE_HEAD", armor = "MAIL",
    stats = { AGI = 20, STR = 12, STA = 10 }, extraLines = { EFFECT } })
  local got = judged(ns, link)
  lu.assertTrue(got.verdict.unscored)
  lu.assertEquals(got.verdict.outcome, "clear")
  openRoll(1, link)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(got.lines))
end

-- A mail helm worth less than what the two mail wearers have: "none".
local function weakMailHelm()
  return makeItem({ name = "Scaled Cap", equipLoc = "INVTYPE_HEAD", armor = "MAIL", stats = { STA = 4 } })
end

function TestRolls:test_none_with_everyone_checked_still_posted()
  local ns, link = self.ns, weakMailHelm()
  local got = judged(ns, link)
  lu.assertEquals(got.verdict.outcome, "none")
  lu.assertEquals(got.verdict.unchecked, {})
  openRoll(1, link)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(got.lines))
end

function TestRolls:test_none_with_someone_unchecked_not_posted()
  local ns, link = self.ns, weakMailHelm()
  uninspected(ns, { HUN })
  local got = judged(ns, link)
  lu.assertEquals(got.verdict.outcome, "none")
  lu.assertEquals(got.verdict.unchecked, { "Hun" })
  lu.assertTrue(#got.lines > 0)
  openRoll(1, link)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_unchecked_outnumbering_checked_not_posted()
  local ns, link = self.ns, clothHelm()
  uninspected(ns, { SHAM, ROG, HUN }) -- 3 unchecked, 2 checked
  local got = judged(ns, link)
  lu.assertEquals(#got.verdict.unchecked, 3)
  lu.assertNotEquals(got.verdict.outcome, "none")
  openRoll(1, link)
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
end

function TestRolls:test_unchecked_minority_still_posted()
  local ns, link = self.ns, clothHelm()
  uninspected(ns, { SHAM, ROG }) -- 2 unchecked, 3 checked
  local got = judged(ns, link)
  lu.assertEquals(#got.verdict.unchecked, 2)
  lu.assertNotEquals(got.verdict.outcome, "none")
  openRoll(1, link)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(got.lines))
end

-- A5: the state the live client is in until spec IDs are recorded.
local SPEC_NAMES = {
  [9001] = { name = "Enhancement", role = "DAMAGER", classFile = "SHAMAN" },
  [9002] = { name = "Restoration", role = "HEALER", classFile = "DRUID" },
  [9003] = { name = "Combat", role = "DAMAGER", classFile = "ROGUE" },
  [9004] = { name = "Marksmanship", role = "DAMAGER", classFile = "HUNTER" },
  [9005] = { name = "Frost", role = "DAMAGER", classFile = "MAGE" },
}

function TestRolls:test_no_spec_ids_no_client_answer_marks_guess()
  local ns = WOW.boot() -- no seeded spec IDs
  GetSpecializationInfoByID = nil
  formGroup(ns)
  openRoll(1, helm())
  WOW.advance(0)
  lu.assertEquals(#WOW.sent, 1)
  lu.assertStrMatches(WOW.sent[1].msg, ".* — Sham %(Shaman%-%a+%?%) .*")
end

function TestRolls:test_no_spec_ids_client_answers_no_guess()
  local ns = WOW.boot() -- no seeded spec IDs
  for id, info in pairs(SPEC_NAMES) do WOW.specInfo[id] = info end
  formGroup(ns)
  openRoll(1, helm())
  WOW.advance(0)
  lu.assertEquals(#WOW.sent, 1)
  lu.assertStrContains(WOW.sent[1].msg, "Sham (Shaman-Enh) +")
  lu.assertNil(WOW.sent[1].msg:find("?", 1, true))
end

-- P49: Rolls hands its deadline to Announce, so a backup can't post after the roll.
local function shamAnnounces(ns)
  WOW.group.members[1].leader = false
  WOW.group.members[2].leader = true
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.2.0 " .. SHAM, "PARTY", WOW.senderName(SHAM))
  lu.assertFalse(ns.Announce.IsAnnouncer())
end

function TestRolls:test_post_gets_the_roll_deadline()
  local ns = self.ns
  local got
  ns.Announce.Post = function(lines, key, deadline) got = { key = key, deadline = deadline } end
  local link = helm()
  local opened = GetTime()
  openRoll(1, link, true, 60000)
  WOW.advance(0)
  lu.assertEquals(got, { key = link, deadline = opened + 60 })
end

function TestRolls:test_backup_after_roll_closed_not_posted()
  local ns = self.ns
  shamAnnounces(ns)
  local wait = ns.Defaults.announceBackupSec
  openRoll(1, helm(), true, (wait - 0.5) * 1000) -- closes before the backup's turn
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, {})
  local link = clothHelm()
  local lines = expectedLines(ns, link)
  openRoll(2, link, true, (wait + 0.5) * 1000) -- still open when the backup fires
  WOW.advance(0)
  WOW.advance(200)
  lu.assertEquals(WOW.sent, party(lines))
end

-- C4: a roll's seen mark ends with its deadline.
function TestRolls:test_seen_mark_expires_after_deadline()
  local ns = self.ns
  local link = helm()
  local lines = expectedLines(ns, link)
  openRoll(7, link, true, 3000)
  WOW.advance(0)
  openRoll(7, link, true, 3000) -- within its time: the same roll
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(lines))
  WOW.advance(4) -- the roll is over; a reused ID is a new roll
  openRoll(7, link, true, 3000)
  WOW.advance(0)
  lu.assertEquals(WOW.sent, party(concat(lines, lines)))
  -- a BoE roll's mark expires too (with an upgrade, the BoE roll is posted as well)
  openRoll(8, link, false, 3000)
  WOW.advance(0)
  lu.assertEquals(#WOW.sent, 3 * #lines)
  WOW.advance(4)
  openRoll(8, link, true, 3000)
  WOW.advance(0)
  lu.assertEquals(#WOW.sent, 4 * #lines)
end
