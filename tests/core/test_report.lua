local lu = require("luaunit")
local F = require("fixtures")

TestReport = {}

local R = function() return NS.Report end

-- Items for the gear and totals tests: only `link` and `stats` matter here.
local function gear(link, stats)
  return F.item({ link = link, stats = stats or {} })
end

local SHOULDER = "|cff1eff00|Hitem:15210:1900:0:0:0:0:-87:0:60|h[Raider's Shoulders]|h|r"
local PANTS = "|Hitem:6540::::::::60:::::|h[Willow Pants]|h"

-- Three players: gear on two, one empty slot, a negative suffix in the gear, a
-- guessed spec, a gain of 12.5. Every number is at the data line's precision
-- (one decimal), so the round trip is exact.
local function sampleReport()
  local a = R().GearCode({ SHOULDER = gear(SHOULDER), FEET = gear(PANTS) })
  local ta = R().Totals({ SHOULDER = gear(SHOULDER, { STA = 5, SPELL_DAMAGE = 12.5 }),
                          FEET = gear(PANTS, { STA = 2, SPI = -3 }) })
  return {
    addon = "0.9.1", weights = "2026-12-01", build = "62258",
    item = "item:15210:1900:0:0:0:0:-87:1234:60", slot = "SHOULDER",
    stats = { STA = 7, SPELL_DAMAGE = 12.5, MP5 = -2.5 },
    unread = 1, token = "k7x2q",
    players = {
      { n = 1, class = "MAGE", level = 60, specId = "MAGE_FROST", source = "talents", gain = 12.5, buildGain = 14.1,
        canUse = true, emptySlot = false, choice = "need", roll = 87, won = true,
        inspected = true, stale = false, gear = a, totals = ta },
      { n = 2, class = "WARLOCK", level = 58, specId = "WARLOCK_AFFLICTION", source = "user", gain = -3.2,
        canUse = true, emptySlot = false, choice = "greed", roll = 12, won = false,
        inspected = true, stale = true, gear = R().GearCode({ HEAD = gear(PANTS) }) },
      { n = 3, class = "PRIEST", canUse = true, emptySlot = true, inspected = false, stale = false,
        gear = R().GearCode({}) },
    },
  }
end

function TestReport:test_repo_is_the_remote_spelling()
  lu.assertEquals(R().REPO, "https://github.com/Darth-Pie/NeedSense")
end

function TestReport:test_report_defaults()
  local d = NS.Defaults
  lu.assertEquals({ d.reportPastRuns, d.reportPastDays, d.reportDailyCap, d.reportUrlMax, d.reportReasonMax,
    d.reportTopPlayers }, { 5, 7, 20, 7500, 200, 10 })
end

function TestReport:test_encode_keeps_unreserved_and_escapes_the_rest()
  lu.assertEquals(R().Encode("Az09-._~"), "Az09-._~")
  lu.assertEquals(R().Encode("a b&c#d%e+f'g"), "a%20b%26c%23d%25e%2Bf%27g")
  lu.assertEquals(R().Encode("\195\169"), "%C3%A9") -- e acute, UTF-8 bytes
end

function TestReport:test_check_is_stable_and_sensitive()
  lu.assertEquals(R().Check("NSR1"), R().Check("NSR1"))
  lu.assertNotEquals(R().Check("NSR1 a=1"), R().Check("NSR1 a=2"))
  lu.assertStrMatches(R().Check("anything"), "[0-9a-z]+")
  lu.assertStrMatches(R().Check(string.rep("\255", 5000)), "[0-9a-z]+") -- no overflow on long high bytes
end

function TestReport:test_check_is_the_documented_hash()
  -- base 131, modulo 2147483647, base 36: "a" is 97 and "ab" is 97 * 131 + 98 = 12805 = "9vp" in base 36.
  lu.assertEquals(R().Check("a"), "2p")
  lu.assertEquals(R().Check("ab"), "9vp")
  lu.assertEquals(R().Check(""), "0")
end

function TestReport:test_item_code_keeps_id_enchant_suffix()
  lu.assertEquals(R().ItemCode(SHOULDER), "15210.e1900.s-87")
  lu.assertEquals(R().ItemCode(PANTS), "6540")
  lu.assertEquals(R().ItemCode("|Hitem:15210:0:0:0:0:0:-87:1234:60|h[Raider's Shoulders]|h"), "15210.s-87.u1234")
  lu.assertEquals(R().ItemCode("|Hitem:6540:0:0:0:0:0:0:999:60|h[Willow Pants]|h"), "6540") -- unique kept only with a suffix
  lu.assertEquals(R().ItemCode("|Hitem:6540|h[Willow Pants]|h"), "6540")
  lu.assertNil(R().ItemCode("not a link"))
  lu.assertNil(R().ItemCode("|Hitem:|h[x]|h"))
end

function TestReport:test_gear_code_runs_in_slot_order_with_empty_slots()
  local code = R().GearCode({ FEET = gear(PANTS), HEAD = gear(SHOULDER) })
  -- HEAD NECK SHOULDER BACK CHEST WRIST HANDS WAIST LEGS FEET FINGER1 FINGER2 TRINKET1 TRINKET2 MAINHAND OFFHAND RANGED
  lu.assertEquals(code, "15210.e1900.s-87" .. string.rep("_", 9) .. "6540" .. string.rep("_", 7))
  lu.assertEquals(R().GearCode({}), string.rep("_", 16))
  -- RANGED is the last slot; an item with no link reads as an empty slot.
  lu.assertEquals(R().GearCode({ RANGED = gear(PANTS), TRINKET2 = F.item({ link = nil }) }),
    string.rep("_", 16) .. "6540")
end

function TestReport:test_totals_sum_every_equipped_item_and_parse_back()
  local s = R().Totals({ HEAD = F.item({ stats = { STR = 10, STA = 5, MP5 = 2 } }),
                         FEET = F.item({ stats = { STR = 2.25, SPI = -3 } }) })
  lu.assertStrMatches(s, "[A-Za-z0-9._~-]*")
  lu.assertEquals(R().ParseTotals(s), { STR = 12.3, STA = 5, MP5 = 2, SPI = -3 }) -- 12.25 rounds half up
end

function TestReport:test_totals_keys_with_digits_and_underscores_and_empty()
  local s = R().Totals({ HEAD = F.item({ stats = { SPELL_DAMAGE = 30, MP5 = 4, FIRE_RES2 = -1.5 } }) })
  lu.assertEquals(s, "FIRE_RES2~-1.5_MP5~4_SPELL_DAMAGE~30") -- keys sorted
  lu.assertEquals(R().ParseTotals(s), { SPELL_DAMAGE = 30, MP5 = 4, FIRE_RES2 = -1.5 })
  lu.assertEquals(R().Totals({}), "")
  lu.assertEquals(R().ParseTotals(""), {})
  lu.assertNil(R().ParseTotals("garbage"))
end

function TestReport:test_data_line_round_trips_and_carries_its_check()
  local r = sampleReport()
  local line = R().DataLine(r)
  lu.assertStrMatches(line, "^NSR1.*")
  lu.assertEquals(R().Decode(line), r)
end

function TestReport:test_data_line_round_trips_text_that_holds_the_separators()
  local r = sampleReport()
  r.token = "a!b;c,d%e f~g"
  r.players[1].class = "!;,"
  local back = R().Decode(R().DataLine(r))
  lu.assertEquals(back, r)
end

function TestReport:test_data_line_costs_only_its_separators_and_escapes_when_encoded_again()
  local r = sampleReport()
  r.item = "itemx" -- no colons: nothing but the separators is reserved
  local line = R().DataLine(r)
  lu.assertEquals(R().Encode(line):len() - line:len(), 2 * select(2, line:gsub("[!;,]", "")))
end

function TestReport:test_empty_strings_read_back_as_nil()
  local r = sampleReport()
  r.players[1].totals = ""
  local back = R().Decode(R().DataLine(r))
  lu.assertNil(back.players[1].totals)
end

function TestReport:test_decode_refuses_an_edited_line()
  local line = R().DataLine(sampleReport())
  local edited = line:gsub("12%.5", "42.5", 1) -- one gain changed by hand (sampleReport has a 12.5)
  lu.assertNotEquals(edited, line)
  local r, err = R().Decode(edited)
  lu.assertNil(r)
  lu.assertEquals(err, "check")
end

function TestReport:test_decode_refuses_lines_that_are_not_data_lines()
  local r, err = R().Decode("hello")
  lu.assertNil(r)
  lu.assertEquals(err, "format")
  -- A line with a valid check over a body of the wrong shape.
  local body = "NSR1!a!b"
  r, err = R().Decode(body .. "!" .. R().Check(body))
  lu.assertNil(r)
  lu.assertEquals(err, "format")
  r, err = R().Decode(nil)
  lu.assertNil(r)
  lu.assertEquals(err, "format")
end

-- ===== Nameless runs, reports, the length budget and the URL =====

-- Names and GUIDs that occur nowhere else (not in item names, instance or
-- boss names, nor any fixed text): "Ash" is a prefix of "Ashley", the third
-- name is not ASCII, "Quixotl" joined after the snapshot, "Tovira" comes only
-- from a shared record, "Halvard" only from a mark.
local ASH, ASHLEY, BRAM = "Player-4211-0A11F00D", "Player-4211-0A22F00D", "Player-4211-0A33F00D"
local ZOR, QUIX, TOVI, HAL = "Player-4211-0A44F00D", "Player-4211-0A55F00D", "Player-4211-0A66F00D",
  "Player-4211-0A77F00D"
local BRAMWEN = "Br\195\161mwen"
local NAMES_AND_GUIDS = { "Ash", "Ashley", BRAMWEN, "Zorvek", "Quixotl", "Tovira", "Halvard",
  ASH, ASHLEY, BRAM, ZOR, QUIX, TOVI, HAL }

local CONTEXT = { addon = "0.2.0-dev", weights = "1.4", build = "1.16.1 62001", locale = "enUS",
  settings = { announce = true, reputation = false, minimap = true } }

local ROBE = "|cffa335ee|Hitem:70013::::::::60:::::|h[Robe of Embers]|h|r"

-- Every key and value in t, keys included (a GUID as a key is a leak too).
local function serialize(t)
  local out = {}
  local function walk(x)
    if type(x) == "table" then
      for k, v in pairs(x) do walk(k); walk(v) end
    else
      out[#out + 1] = tostring(x)
    end
  end
  walk(t)
  return table.concat(out, "\n")
end

local function urlDecode(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function detailsOf(url)
  return urlDecode(url:match("[?&]details=([^&]*)"))
end

local function choice(name, class, c, roll)
  return { name = name, class = class, choice = c, roll = roll }
end

local function robe(link)
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, name = "Robe of Embers",
    link = link or ROBE })
end

-- What a player wears: a chest the Robe beats by `gain` percent for a Frost
-- mage or an Affliction warlock (both weigh spell damage 1.0), and two items
-- without stats that give the gear code an enchant and a random suffix.
local function worn(gain, k)
  return {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / (1 + gain / 100) },
      link = "|Hitem:" .. (9000 + k) .. ":1891:0:0:0:0:0:0:60|h[Old robe]|h" }),
    HEAD = F.item({ slot = "HEAD", link = "|Hitem:16914:1506:0:0:0:0:0:0:60|h[Netherwind Crown]|h" }),
    FINGER1 = F.item({ slot = "FINGER",
      link = "|Hitem:12011:0:0:0:0:0:1185:" .. (40000 + k) .. ":60|h[Forgotten Band]|h" }),
  }
end

-- The roll's snapshot: a declared spec, a talent spec, a guessed spec and an
-- uninspected player (who lands in the verdict's unchecked list by name).
local function snapshot()
  return {
    F.player({ guid = ASH, name = "Ash", lootSpecSource = "declared", equipped = worn(22, 1) }),
    F.player({ guid = ASHLEY, name = "Ashley", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = worn(18, 2) }),
    F.player({ guid = BRAM, name = BRAMWEN, roleUnclear = true, lootSpec = nil, candidateSpecs = { "MAGE_FROST" },
      equipped = worn(3, 3) }),
    F.player({ guid = ZOR, name = "Zorvek", inspected = false, equipped = worn(10, 4) }),
  }
end

-- The loot log's `said` form: the lines joined with " / ", no prefix.
local function joined(lines)
  local t = {}
  for i, l in ipairs(lines) do t[i] = (l:gsub("^%[NeedSense%] ", "")) end
  return #t > 0 and table.concat(t, " / ") or nil
end

-- A judged roll as the loot log saves it (the shapes Task 3 writes), made by
-- the real producers: gains from LootMarks.Gains, said and saidNameless from
-- Format.Verdict without and with Report.Tokenize.
local function judgedRoll(run, players, item, choices, winner)
  local v = NS.Rank.Evaluate(item, players, F.data)
  local record = {
    handle = 100 + #run.rolls, itemLink = item.link, bop = true, encounterID = 1234, openedAt = 2000,
    choices = choices, winner = winner, done = true, shared = false,
    gains = NS.LootMarks.Gains(item, players, F.data),
    said = joined(NS.Format.Verdict(v, F.data)),
    saidNameless = joined(NS.Format.Verdict(v, F.data, R().Tokenize(players))),
    marks = { [ZOR] = { type = "BIGGER", rollerGain = 1, best = { guid = ASH, name = "Ash", gainPct = 22 } },
              [HAL] = { type = "TWO_SPECS", best = { guid = HAL, name = "Halvard" } } },
    gearAt = {}, read = { slot = item.slot, stats = F.clone(item.stats), unread = 1, unscored = false },
  }
  run.gear = run.gear or {}
  for _, p in ipairs(players) do
    run.gear[p.guid] = run.gear[p.guid] or { { code = R().GearCode(p.equipped), totals = R().Totals(p.equipped),
      inspected = p.inspected, stale = false, level = p.level } }
    record.gearAt[p.guid] = 1
  end
  run.rolls[#run.rolls + 1] = record
  return record
end

-- Names and GUIDs in every field a record carries: choices, gains, said,
-- saidNameless (as tokens), marks, the winner, a member who joined after the
-- snapshot, and a shared record merged with a short name.
local function namedRun()
  local run = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab",
    bosses = { [1234] = "Darkmaster Gandling" }, finished = {}, rolls = {} }
  judgedRoll(run, snapshot(), robe(), {
    [ASH] = choice("Ash", "MAGE", "need", 87), [ASHLEY] = choice("Ashley", "WARLOCK", "need", 91),
    [BRAM] = choice(BRAMWEN, "MAGE", "greed", 40), [ZOR] = choice("Zorvek", "MAGE", "need", 12),
    [QUIX] = choice("Quixotl", "PRIEST", "pass"),
  }, ASHLEY)
  run.rolls[2] = { handle = 200, itemLink = "item:19019", encounterID = 1234, openedAt = 2100,
    choices = { [TOVI] = choice("Tovira", "ROGUE", "need", 55), [ASH] = choice("Ash", "MAGE", "greed", 3) },
    winner = TOVI, done = true, shared = true }
  return run
end

local function runWithItemName(name)
  local run = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab", rolls = {} }
  judgedRoll(run, snapshot(), robe("|cffa335ee|Hitem:70013::::::::60:::::|h[" .. name .. "]|h|r"),
    { [ASH] = choice("Ash", "MAGE", "need", 87) }, ASH)
  return R().NamelessRun(run)
end

local SLOT_LIST = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET",
  "FINGER1", "FINGER2", "TRINKET1", "TRINKET2", "MAINHAND", "OFFHAND", "RANGED" }
local ENCHANTED = { HEAD = 1506, SHOULDER = 2604, BACK = 849, CHEST = 1891, WRIST = 1885, HANDS = 2564,
  LEGS = 1508, FEET = 911, MAINHAND = 1900 }
local STAT_KEYS = { "STA", "STR", "AGI", "INT", "SPI", "AP", "CRIT", "HIT", "ARMOR", "DEFENSE", "SPELL_DAMAGE", "MP5" }
local RAID_SPECS = { { "MAGE", "MAGE_FROST" }, { "WARLOCK", "WARLOCK_AFFLICTION" }, { "PRIEST", "PRIEST_SHADOW" },
  { "SHAMAN", "SHAMAN_ENHANCEMENT" } }

-- Player k's full set: 17 items (ids unique to the player), nine enchanted, a
-- random-suffix ring, two stats on each item (twelve keys in all).
local function fullSet(k)
  local eq = {}
  for j, slot in ipairs(SLOT_LIST) do
    local suffix, unique = 0, 0
    if slot == "FINGER2" then suffix, unique = 1185, 1000000 + k end
    eq[slot] = F.item({
      link = "|Hitem:" .. (16800 + 40 * k + j) .. ":" .. (ENCHANTED[slot] or 0) .. ":0:0:0:0:" .. suffix .. ":"
        .. unique .. ":60|h[Raid item]|h",
      stats = { [STAT_KEYS[j % 12 + 1]] = 10 + j + k / 10, [STAT_KEYS[(j + 5) % 12 + 1]] = 7.5 * j },
    })
  end
  return eq
end

-- A judged roll of n players in full gear, made nameless. Player k is
-- "Player k"; gains fall one point per player from +40.5; the last n/8 (five
-- of 40) cannot use the item; the winner is player `winner` (by gain).
local function raidRun(n, winner)
  local O, C = R().TOKEN_OPEN, R().TOKEN_CLOSE
  local run = { instance = "Molten Core", startedAt = 1000, token = "r41dr41d", gear = {}, rolls = {} }
  local record = { itemLink = ROBE, done = true, shared = false, gains = {}, choices = {}, gearAt = {},
    winner = "raid-" .. winner,
    read = { slot = "CHEST", stats = { SPELL_DAMAGE = 100 }, unread = 0, unscored = false },
    saidNameless = "[Robe of Embers] \226\128\148 close call: 1. " .. O .. "raid-1" .. C .. " (Mage-Frost) +41% / 2. "
      .. O .. "raid-2" .. C .. " (Warlock-Affli) +40% / 3. " .. O .. "raid-3" .. C
      .. " (Priest-Shadow) +39% (couldn't check: " .. O .. "raid-" .. n .. C .. ")" }
  local cannot = math.floor(n / 8)
  for k = 1, n do
    local guid, spec = "raid-" .. k, RAID_SPECS[(k - 1) % #RAID_SPECS + 1]
    local canUse = k <= n - cannot
    record.gains[k] = { guid = guid, name = "Raider" .. k, class = spec[1], specId = spec[2], source = "talents",
      guess = false, gainPct = canUse and (41.5 - k) or nil, canUse = canUse, emptySlot = false }
    record.choices[guid] = choice("Raider" .. k, spec[1], canUse and "need" or "greed", (k * 37) % 100 + 1)
    local eq = fullSet(k)
    run.gear[guid] = { { code = R().GearCode(eq), totals = R().Totals(eq), inspected = true, stale = false } }
    record.gearAt[guid] = 1
  end
  run.rolls[1] = record
  return R().NamelessRun(run)
end

function TestReport:test_tokenize_gives_tokens_for_players_and_exact_names_only()
  local O, C = R().TOKEN_OPEN, R().TOKEN_CLOSE
  lu.assertEquals({ O, C }, { string.char(31) .. "P", string.char(31) })
  local players = { { guid = ASH, name = "Ash" }, { guid = ASHLEY, name = "Ashley" },
    { guid = "twin-1", name = "Twin" }, { guid = "twin-2", name = "Twin" } }
  local nameOf = R().Tokenize(players)
  lu.assertEquals(nameOf(players[2]), O .. ASHLEY .. C)
  lu.assertEquals(nameOf({ guid = ZOR, name = "Zorvek" }), O .. ZOR .. C) -- a player table: its own GUID
  lu.assertEquals(nameOf("Ash"), O .. ASH .. C) -- exactly "Ash", not the start of "Ashley"
  lu.assertEquals(nameOf("Ashley"), O .. ASHLEY .. C)
  lu.assertEquals(nameOf("Twin"), "a player") -- two players share it
  lu.assertEquals(nameOf("Nobody"), "a player")
  lu.assertEquals(nameOf("ash"), "a player")
end

function TestReport:test_nameless_run_keeps_no_name_or_guid()
  local run = namedRun()
  lu.assertStrContains(run.rolls[1].said, "Ash (Mage-Frost)") -- the input does name them
  lu.assertStrContains(run.rolls[1].said, "Zorvek")
  lu.assertStrContains(run.rolls[1].saidNameless, ASH)
  local past = R().NamelessRun(run)
  local text = serialize(past)
  for _, s in ipairs(NAMES_AND_GUIDS) do lu.assertNotStrContains(text, s) end
  lu.assertNotStrContains(text, R().TOKEN_CLOSE)
  lu.assertStrContains(past.rolls[1].said, "1. Player 1 (Mage-Frost) +22%")
  lu.assertStrContains(past.rolls[1].said, "(couldn't check: Player 4)")
  -- nothing else of the record is carried: no choices, gains, marks, handles
  local allowed = { item = true, bop = true, read = true, said = true, shared = true, done = true, rolling = true,
    players = true }
  for _, roll in ipairs(past.rolls) do
    for k in pairs(roll) do lu.assertTrue(allowed[k], k) end
  end
  lu.assertEquals({ past.instance, past.startedAt, past.token }, { "Scholomance", 1000, "k7x2q9ab" })
  -- the first roll's players, as the snapshot judged them
  local p = past.rolls[1].players
  lu.assertEquals(#p, 5)
  lu.assertEquals({ p[1].n, p[1].class, p[1].specId, p[1].source, p[1].choice, p[1].roll, p[1].won },
    { 1, "MAGE", "MAGE_FROST", "declared", "need", 87, false })
  lu.assertAlmostEquals(p[1].gain, 22, 1e-6)
  -- gear: each player points at the run's entry the roll saw (the copy keeps each entry once)
  local g1 = past.gear[p[1].gearAt]
  lu.assertEquals({ g1.gear, g1.totals, g1.inspected, g1.stale },
    { R().GearCode(worn(22, 1)), R().Totals(worn(22, 1)), true, false })
  lu.assertEquals({ p[2].n, p[2].won, p[3].source, past.gear[p[4].gearAt].inspected }, { 2, true, "guess", false })
  lu.assertEquals({ p[5].n, p[5].class, p[5].choice, p[5].gearAt }, { 5, "PRIEST", "pass", nil })
end

function TestReport:test_nameless_run_carries_each_players_level_from_its_gear_entry()
  local run = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab", rolls = {} }
  local players = snapshot()
  players[1].level = 57
  judgedRoll(run, players, robe(), {}, ASH)
  judgedRoll(run, players, robe(), {}, ASH)
  -- a later roll sees the first player at a new level (a second gear entry)
  run.gear[ASH][2] = F.clone(run.gear[ASH][1])
  run.gear[ASH][2].level = 58
  run.rolls[2].gearAt[ASH] = 2
  -- a snapshot player with no level, and an old save's entry with no level key
  run.gear[ASHLEY][1].level = nil
  run.gear[BRAM][1].level = nil
  local past = R().NamelessRun(run)
  local function levelOf(roll, n)
    for _, p in ipairs(past.rolls[roll].players) do
      if p.n == n then return past.gear[p.gearAt].level end
    end
  end
  lu.assertEquals(levelOf(1, 1), 57)
  lu.assertEquals(levelOf(2, 1), 58)
  lu.assertNil(levelOf(1, 2), "the snapshot player had no level")
  lu.assertNil(levelOf(1, 3), "an old save's gear entry has no level")
  lu.assertEquals(levelOf(1, 4), 60) -- the fixture's default level
end

function TestReport:test_player_numbers_hold_across_a_run()
  local O, C = R().TOKEN_OPEN, R().TOKEN_CLOSE
  local run = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab", rolls = {
    { itemLink = ROBE, done = true, winner = "g-b",
      gains = { { guid = "g-a", class = "MAGE" }, { guid = "g-b", class = "WARLOCK" } },
      choices = { ["g-c2"] = choice("Cee two", "PRIEST", "pass"), ["g-c1"] = choice("Cee one", "ROGUE", "greed", 9),
        ["g-a"] = choice("Aye", "MAGE", "need", 50) } },
    { itemLink = ROBE, done = true, winner = "g-d",
      gains = { { guid = "g-b", class = "WARLOCK" }, { guid = "g-a", class = "MAGE" } },
      saidNameless = "1. " .. O .. "g-b" .. C .. " then " .. O .. "g-e" .. C .. " and " .. O .. "g-a" .. C },
  } }
  local past = R().NamelessRun(run)
  local function numbers(roll)
    local t = {}
    for i, p in ipairs(roll.players) do t[i] = p.n end
    return t
  end
  -- roll 1: gains rows in order, then choices only (by GUID), the winner already listed
  lu.assertEquals(numbers(past.rolls[1]), { 1, 2, 3, 4 })
  lu.assertEquals({ past.rolls[1].players[3].choice, past.rolls[1].players[4].choice }, { "greed", "pass" })
  lu.assertIs(past.rolls[1].players[2].won, true)
  -- roll 2: the same GUIDs keep their numbers; a GUID first seen as winner gets the next
  lu.assertEquals(numbers(past.rolls[2]), { 2, 1, 5 })
  lu.assertIs(past.rolls[2].players[3].won, true)
  -- a token whose GUID has no number yet gets the next one
  lu.assertEquals(past.rolls[2].said, "1. Player 2 then Player 6 and Player 1")
end

-- Final review F10: the advice holds the item's link as the client wrote it; the
-- nameless text has the bracketed name instead, with no escape code left.
function TestReport:test_said_shows_an_item_link_as_its_bracketed_name()
  local run = namedRun()
  lu.assertStrContains(run.rolls[1].saidNameless, "|cffa335ee|Hitem:70013:") -- control: the advice carries the link
  -- and a chat-style link (a named colour) in a second roll's advice
  run.rolls[2].saidNameless = "|cnIQ4:|Hitem:19019::::::::60:1484::1:1:12731:::|h[Thunderfury]|h|r " .. "\226\128\148 "
    .. R().TOKEN_OPEN .. ASH .. R().TOKEN_CLOSE .. " +9%"
  local past = R().NamelessRun(run)
  local head = "[Robe of Embers] \226\128\148 close call: 1. Player 1 "
  lu.assertEquals(past.rolls[1].said:sub(1, #head), head)
  lu.assertEquals(past.rolls[2].said, "[Thunderfury] \226\128\148 Player 1 +9%")
  for i = 1, 2 do
    local details = R().ForRoll(past, i, CONTEXT, "").fields.details
    lu.assertStrContains(details, "NeedSense said: [")
    for _, code in ipairs({ "|c", "|H", "|h", "|r", "|" }) do
      lu.assertNotStrContains(past.rolls[i].said, code, false, "roll " .. i)
      lu.assertNotStrContains(details, code, false, "roll " .. i)
    end
  end
end

-- A token cut short (no closing byte) never lets the rest of a GUID through.
function TestReport:test_nameless_said_ends_at_a_token_cut_short()
  local O, C = R().TOKEN_OPEN, R().TOKEN_CLOSE
  local run = { rolls = { { itemLink = ROBE, done = true,
    saidNameless = "1. " .. O .. ASH .. C .. " +22% (couldn't check: " .. O .. ASHLEY:sub(1, 15) } } }
  local said = R().NamelessRun(run).rolls[1].said
  lu.assertEquals(said, "1. Player 1 +22% (couldn't check: ...")
end

function TestReport:test_url_names_no_one_and_never_sets_labels()
  local past = R().NamelessRun(namedRun())
  for i = 1, #past.rolls do
    local url = R().Fit(past, i, CONTEXT, "looks wrong")
    for _, s in ipairs(NAMES_AND_GUIDS) do
      lu.assertNotStrContains(url, s)
      lu.assertNotStrContains(url, R().Encode(s))
      lu.assertNotStrContains(url, R().Encode(R().Encode(s))) -- as the data line inside the details would hold it
    end
    lu.assertNotStrContains(url, "labels=")
    lu.assertStrContains(url, "template=graded-wrong.yml")
    lu.assertEquals(url:sub(1, #R().REPO + 12), R().REPO .. "/issues/new?")
  end
end

function TestReport:test_special_characters_survive()
  local url = R().Fit(runWithItemName("Ash & Fire #2 100% +5 '\195\169'"), 1, CONTEXT, "a&b #c")
  lu.assertEquals(urlDecode(url:match("[?&]title=([^&]*)")), "Graded wrong: Ash & Fire #2 100% +5 '\195\169' (70013)")
  lu.assertEquals(urlDecode(url:match("[?&]reason=([^&]*)")), "a&b #c")
  -- nothing raw that would end a value or the URL: four "&" between the five parameters, no "#", no space
  lu.assertEquals(select(2, url:gsub("&", "")), 4)
  lu.assertNil(url:find("[# ]"))
  lu.assertStrContains(detailsOf(url), "Ash & Fire #2 100% +5 '\195\169'") -- in what NeedSense said
end

function TestReport:test_raid_roll_is_trimmed_to_the_budget()
  local past = raidRun(40, 25)
  lu.assertTrue(#R().Url("graded-wrong.yml", "t", R().ForRoll(past, 1, CONTEXT, "").fields) > 7500) -- precondition
  local url, left = R().Fit(past, 1, CONTEXT, "")
  lu.assertTrue(#url <= 7500, "length " .. #url)
  lu.assertTrue(left > 0)
  local details = detailsOf(url)
  lu.assertStrContains(details, "+" .. left .. (left == 1 and " player" or " players") .. " not included")
  local line = R().Decode(details:match("(NSR1![^\n]*)"))
  lu.assertNotNil(line) -- still a whole data line: its check value matches
  lu.assertEquals(#line.players, 40 - left)
  local kept = {}
  for _, p in ipairs(line.players) do kept[p.n] = p end
  -- the winner and the top ten by gain stay, with their gear; the lowest go first
  for _, n in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 25 }) do
    lu.assertNotNil(kept[n], "player " .. n)
    lu.assertEquals(kept[n].gear, R().GearCode(fullSet(n)), "player " .. n)
  end
  lu.assertNil(kept[40])
  lu.assertStrContains(details, "Player 25: ")
end

-- Long text outside the players (a 200-letter reason of four-byte letters, a
-- long advice text): the kept players give way too, but never the winner or
-- the top gainer, and the URL still fits.
function TestReport:test_raid_roll_fits_even_with_long_text()
  local past = raidRun(40, 25)
  past.rolls[1].said = string.rep("Player 12 (Mage-Frost) +20% / ", 50)
  local url, left = R().Fit(past, 1, CONTEXT, string.rep("\240\159\152\128", 200))
  lu.assertTrue(#url <= 7500, "length " .. #url)
  lu.assertTrue(left > 29, "left " .. left) -- more than the 29 outside the winner and the top ten
  local line = R().Decode(detailsOf(url):match("(NSR1![^\n]*)"))
  local kept = {}
  for _, p in ipairs(line.players) do kept[p.n] = p end
  lu.assertEquals(kept[1].gear, R().GearCode(fullSet(1)))
  lu.assertEquals(kept[25].gear, R().GearCode(fullSet(25)))
  lu.assertEquals(#line.players, 40 - left)
end

function TestReport:test_five_player_group_fits_with_all_gear()
  local past = raidRun(5, 2)
  local reason = string.rep("\195\169", 200) -- the longest reason the box takes, in two-byte letters
  local url, left = R().Fit(past, 1, CONTEXT, reason)
  lu.assertEquals(left, 0)
  lu.assertEquals(url, R().Url("graded-wrong.yml", R().ForRoll(past, 1, CONTEXT, reason).title,
    R().ForRoll(past, 1, CONTEXT, reason).fields)) -- nothing trimmed
  lu.assertTrue(#url <= 7500, "length " .. #url)
  for k = 1, 5 do lu.assertStrContains(detailsOf(url), R().GearCode(fullSet(k))) end
end

function TestReport:test_problem_report_carries_versions_and_settings()
  local r = R().ForProblem(CONTEXT, "frame stuck")
  lu.assertEquals(r.title, "Problem report")
  lu.assertEquals(r.fields.reason, "frame stuck")
  for _, s in ipairs({ "0.2.0-dev", "1.4", "62001", "enUS" }) do lu.assertStrContains(r.fields.version, s) end
  lu.assertStrContains(r.fields.details, "posting on")
  lu.assertStrContains(r.fields.details, "reputation tracking off")
  lu.assertStrContains(r.fields.details, "minimap button shown")
  local other = R().ForProblem({ addon = "0.2.0-dev", weights = "1.4", build = "1.16.1 62001", locale = "enUS",
    settings = { announce = false, reputation = true, minimap = false } }, "")
  lu.assertStrContains(other.fields.details, "posting off")
  lu.assertStrContains(other.fields.details, "reputation tracking on")
  lu.assertStrContains(other.fields.details, "minimap button hidden")
  local url = R().Url("bug.yml", r.title, r.fields)
  lu.assertStrContains(url, "template=bug.yml")
  lu.assertNotStrContains(url, "labels=")
end

function TestReport:test_old_shared_open_and_all_passed_rolls_still_report()
  -- one run saved before this change (no token): a record with no gear, read or
  -- saidNameless, a shared record, a roll still open, a roll everyone passed
  local oldRows = NS.LootMarks.Gains(robe(), snapshot(), F.data)
  for _, row in ipairs(oldRows) do row.source = nil end -- gains rows before `source`
  local run = { instance = "Scholomance", startedAt = 1000, rolls = {
    { itemLink = ROBE, done = true, winner = ASHLEY, gains = oldRows, said = "Ash said nothing nameless",
      choices = { [ASHLEY] = choice("Ashley", "WARLOCK", "need", 91) } },
    { itemLink = "item:19019", done = true, shared = true, winner = TOVI,
      choices = { [TOVI] = choice("Tovira", "ROGUE", "need", 55) } },
    { itemLink = ROBE, done = false, choices = { [ASH] = choice("Ash", "MAGE", "need", 20) } },
    { itemLink = ROBE, done = true,
      choices = { [ASH] = choice("Ash", "MAGE", "pass"), [ASHLEY] = choice("Ashley", "WARLOCK", "pass") } },
  } }
  local past = R().NamelessRun(run)
  lu.assertEquals(#past.rolls, 4) -- every roll, in the run's order
  lu.assertNil(past.token)
  lu.assertEquals({ past.rolls[2].shared, past.rolls[3].rolling, past.rolls[4].done }, { true, true, true })
  local want = {
    { has = { "no advice recorded", "gear not recorded" }, hasNot = { "no snapshot", "still rolling", "no winner" } },
    { has = { "no snapshot" }, hasNot = { "gear not recorded", "still rolling", "no winner" } },
    { has = { "still rolling" }, hasNot = { "no snapshot", "no winner" } },
    { has = { "no winner (everyone passed)" }, hasNot = { "no snapshot", "still rolling" } },
  }
  for i, w in ipairs(want) do
    local url = R().Fit(past, i, CONTEXT, "")
    lu.assertTrue(#url <= 7500)
    local details = detailsOf(url)
    for _, s in ipairs(w.has) do lu.assertStrContains(details, s, false, "roll " .. i) end
    for _, s in ipairs(w.hasNot) do lu.assertNotStrContains(details, s, false, "roll " .. i) end
    lu.assertNotNil(R().Decode(details:match("(NSR1![^\n]*)")), "roll " .. i)
  end
  lu.assertStrContains(urlDecode(R().Fit(past, 2, CONTEXT, ""):match("[?&]title=([^&]*)")), "(19019)")
end

-- Past copies keep each gear entry once (final review F1) --------------------------------------------------------
-- The constraint: a report made from the copy gives, for the same roll, the data line it gave before gear entries
-- were kept once per copy. The golden lines below were captured from the code at 21f2f13, before that change.

-- Three rolls in which the first player's gear changes: roll 2 sees a new set (a new level, flagged stale), roll 3
-- the first set again (a swap back, a third entry in the run with the first one's content). The other players keep
-- one set throughout.
local function gearChangeRun()
  local run = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab", rolls = {} }
  local players = snapshot()
  judgedRoll(run, players, robe(), { [ASH] = choice("Ash", "MAGE", "need", 87),
    [ASHLEY] = choice("Ashley", "WARLOCK", "greed", 40) }, ASH)
  judgedRoll(run, players, robe(), { [ASHLEY] = choice("Ashley", "WARLOCK", "need", 91),
    [ZOR] = choice("Zorvek", "MAGE", "need", 12) }, ASHLEY)
  judgedRoll(run, players, robe(), { [BRAM] = choice(BRAMWEN, "MAGE", "greed", 40) }, BRAM)
  local swapped = worn(30, 9)
  run.gear[ASH][2] = { code = R().GearCode(swapped), totals = R().Totals(swapped), inspected = true, stale = true,
    level = 61 }
  run.rolls[2].gearAt[ASH] = 2
  run.gear[ASH][3] = F.clone(run.gear[ASH][1])
  run.rolls[3].gearAt[ASH] = 3
  return run
end

-- Captured from 21f2f13: each roll's data line, and its details after the "NeedSense said" line.
local GEAR_CHANGE_LINES = {
  "NSR1!0.2.0-dev!1.4!1.16.1%2062001!70013!CHEST!SPELL_DAMAGE~100!1!k7x2q9ab!"
    .. "1,MAGE,60,MAGE_FROST,declared,22,22,1,0,need,87,1,1,0,"
    .. "16914.e1506____9001.e1891______12011.s1185.u40001______,SPELL_DAMAGE~82;"
    .. "2,WARLOCK,60,WARLOCK_AFFLICTION,talents,18,18,1,0,greed,40,0,1,0,"
    .. "16914.e1506____9002.e1891______12011.s1185.u40002______,SPELL_DAMAGE~84.7;"
    .. "3,MAGE,60,MAGE_FROST,guess,3,3,1,0,,,0,1,0,"
    .. "16914.e1506____9003.e1891______12011.s1185.u40003______,SPELL_DAMAGE~97.1;"
    .. "4,MAGE,60,,talents,,,1,0,,,0,0,0,"
    .. "16914.e1506____9004.e1891______12011.s1185.u40004______,SPELL_DAMAGE~90.9!7xqu68",
  "NSR1!0.2.0-dev!1.4!1.16.1%2062001!70013!CHEST!SPELL_DAMAGE~100!1!k7x2q9ab!"
    .. "1,MAGE,61,MAGE_FROST,declared,22,22,1,0,,,0,1,1,"
    .. "16914.e1506____9009.e1891______12011.s1185.u40009______,SPELL_DAMAGE~76.9;"
    .. "2,WARLOCK,60,WARLOCK_AFFLICTION,talents,18,18,1,0,need,91,1,1,0,"
    .. "16914.e1506____9002.e1891______12011.s1185.u40002______,SPELL_DAMAGE~84.7;"
    .. "3,MAGE,60,MAGE_FROST,guess,3,3,1,0,,,0,1,0,"
    .. "16914.e1506____9003.e1891______12011.s1185.u40003______,SPELL_DAMAGE~97.1;"
    .. "4,MAGE,60,,talents,,,1,0,need,12,0,0,0,"
    .. "16914.e1506____9004.e1891______12011.s1185.u40004______,SPELL_DAMAGE~90.9!nr6qja",
  "NSR1!0.2.0-dev!1.4!1.16.1%2062001!70013!CHEST!SPELL_DAMAGE~100!1!k7x2q9ab!"
    .. "1,MAGE,60,MAGE_FROST,declared,22,22,1,0,,,0,1,0,"
    .. "16914.e1506____9001.e1891______12011.s1185.u40001______,SPELL_DAMAGE~82;"
    .. "2,WARLOCK,60,WARLOCK_AFFLICTION,talents,18,18,1,0,,,0,1,0,"
    .. "16914.e1506____9002.e1891______12011.s1185.u40002______,SPELL_DAMAGE~84.7;"
    .. "3,MAGE,60,MAGE_FROST,guess,3,3,1,0,greed,40,1,1,0,"
    .. "16914.e1506____9003.e1891______12011.s1185.u40003______,SPELL_DAMAGE~97.1;"
    .. "4,MAGE,60,,talents,,,1,0,,,0,0,0,"
    .. "16914.e1506____9004.e1891______12011.s1185.u40004______,SPELL_DAMAGE~90.9!pvecx0",
}
local GEAR_CHANGE_DETAILS = {
  "Player 1: Mage, Frost, +22%, can use, Need 87, won\n"
    .. "Player 2: Warlock, Affliction, +18%, can use, Greed 40\n"
    .. "Player 3: Mage, Frost (guessed), +3%, can use\n"
    .. "Player 4: Mage, can use, not inspected\n"
    .. "Item as read: CHEST; SPELL_DAMAGE 100; 1 line not scored\n" .. GEAR_CHANGE_LINES[1],
  "Player 1: Mage, Frost, +22%, can use, gear not current\n"
    .. "Player 2: Warlock, Affliction, +18%, can use, Need 91, won\n"
    .. "Player 3: Mage, Frost (guessed), +3%, can use\n"
    .. "Player 4: Mage, can use, Need 12, not inspected\n"
    .. "Item as read: CHEST; SPELL_DAMAGE 100; 1 line not scored\n" .. GEAR_CHANGE_LINES[2],
  "Player 1: Mage, Frost, +22%, can use\n"
    .. "Player 2: Warlock, Affliction, +18%, can use\n"
    .. "Player 3: Mage, Frost (guessed), +3%, can use, Greed 40, won\n"
    .. "Player 4: Mage, can use, not inspected\n"
    .. "Item as read: CHEST; SPELL_DAMAGE 100; 1 line not scored\n" .. GEAR_CHANGE_LINES[3],
}

-- Captured from 21f2f13: Fit's trimmed URL for raidRun(40, 25) with no reason (length, players left out, check).
local RAID_FIT = { 7373, 21, "3gubzz" }

local function dataLine(details) return details:match("(NSR1![^\n]*)") end

local function afterSaid(details) return (details:gsub("^[^\n]*\n", "")) end

function TestReport:test_a_copy_reports_each_roll_as_before_gear_was_kept_once()
  local run = gearChangeRun()
  lu.assertNotEquals(run.gear[ASH][1].code, run.gear[ASH][2].code, "control: the gear changed")
  local past = R().NamelessRun(run)
  local lines, details = {}, {}
  for i = 1, 3 do
    local d = R().ForRoll(past, i, CONTEXT, "looks wrong").fields.details
    lines[i], details[i] = dataLine(d), afterSaid(d)
    lu.assertEquals(dataLine(detailsOf(R().Fit(past, i, CONTEXT, "looks wrong"))), lines[i], "Fit, roll " .. i)
  end
  lu.assertEquals(lines, GEAR_CHANGE_LINES)
  lu.assertEquals(details, GEAR_CHANGE_DETAILS)
end

function TestReport:test_a_trimmed_raid_report_is_as_before_gear_was_kept_once()
  local url, left = R().Fit(raidRun(40, 25), 1, CONTEXT, "")
  lu.assertEquals({ #url, left, R().Check(url) }, RAID_FIT)
end

-- Each distinct gear entry (its code, its totals) is in the copy once, however many rolls saw it.
function TestReport:test_a_copy_holds_each_gear_entry_once()
  local function count(t, s)
    local n = 0
    for line in (serialize(t) .. "\n"):gmatch("([^\n]*)\n") do
      if line == s then n = n + 1 end
    end
    return n
  end
  -- three rolls, gear unchanged: one entry per player
  local steady = { instance = "Scholomance", startedAt = 1000, token = "k7x2q9ab", rolls = {} }
  for _ = 1, 3 do judgedRoll(steady, snapshot(), robe(), {}, ASH) end
  local past = R().NamelessRun(steady)
  lu.assertEquals(#past.rolls[3].players, 4, "control: every roll lists the four players")
  for _, guid in ipairs({ ASH, ASHLEY, BRAM, ZOR }) do
    local entry = steady.gear[guid][1]
    lu.assertEquals(count(past, entry.code), 1, guid)
    lu.assertEquals(count(past, entry.totals), 1, guid)
  end
  -- the first player's gear changes and changes back: two entries for that player, the swap back shares the first
  local run = gearChangeRun()
  past = R().NamelessRun(run)
  for _, e in ipairs({ run.gear[ASH][1], run.gear[ASH][2], run.gear[ASHLEY][1] }) do
    lu.assertEquals(count(past, e.code), 1, e.code)
    lu.assertEquals(count(past, e.totals), 1, e.totals)
  end
end

-- ===== Master loot (master-loot design 6.8) =====

local LOOTER, ZED, KAE = "Player-1-00000009", "Player-1-00000002", "Player-1-00000003"

-- A run holding one master-loot award as the loot log saves it: a synthetic
-- negative handle, the master looter's GUID, the recipient in choices with no
-- choice or roll, and the gains of the group (names included).
local function masterRun(winner)
  local run = { instance = "Molten Core", startedAt = 1000, token = "m4st3r00", rolls = {} }
  run.rolls[1] = { handle = -1, master = true, looter = LOOTER, itemLink = ROBE, bop = true, openedAt = 2000,
    choices = { [ZED] = { name = "Zed", class = "WARLOCK" } }, winner = winner, done = true, shared = false,
    gains = {
      { guid = KAE, name = "Kae", class = "MAGE", specId = "MAGE_FROST", source = "talents", guess = false,
        gainPct = 25, canUse = true, emptySlot = false },
      { guid = ZED, name = "Zed", class = "WARLOCK", specId = "WARLOCK_AFFLICTION", source = "talents",
        guess = false, gainPct = 3, canUse = true, emptySlot = false },
      { guid = LOOTER, name = "Mel", class = "PRIEST", specId = "PRIEST_SHADOW", source = "talents", guess = false,
        gainPct = 1, canUse = true, emptySlot = false },
    },
    read = { slot = "CHEST", stats = { SPELL_DAMAGE = 100 }, unread = 0, unscored = false } }
  return run
end

function TestReport:test_nameless_copy_of_master_record()
  local past = R().NamelessRun(masterRun(ZED))
  local roll = past.rolls[1]
  lu.assertIs(roll.master, true)
  lu.assertIs(roll.rolling, false)
  lu.assertIs(roll.done, true)
  local winners = {}
  for _, p in ipairs(roll.players) do
    if p.won then winners[#winners + 1] = p end
  end
  lu.assertEquals(#winners, 1)
  lu.assertEquals(type(winners[1].n), "number")
  lu.assertEquals(winners[1].class, "WARLOCK")
  local text = serialize(past)
  for _, s in ipairs({ LOOTER, ZED, KAE, "Zed", "Kae", "Mel" }) do lu.assertNotStrContains(text, s) end
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do lu.assertNotEquals(line, LOOTER) end
end

function TestReport:test_copy_of_roll_has_no_master_field()
  local past = R().NamelessRun(namedRun())
  lu.assertEquals(#past.rolls, 2)
  for _, roll in ipairs(past.rolls) do lu.assertNil(roll.master) end
end

function TestReport:test_report_for_master_roll()
  local details = R().ForRoll(R().NamelessRun(masterRun(ZED)), 1, CONTEXT, "test").fields.details
  lu.assertStrContains(details, "Item as read: CHEST; SPELL_DAMAGE 100\nMaster loot (no roll)\n")
  lu.assertNotStrContains(details, "still rolling")
  lu.assertNotStrContains(details, "no winner (everyone passed)")
  -- no one passed under master loot, even where the recipient is not known
  details = R().ForRoll(R().NamelessRun(masterRun(nil)), 1, CONTEXT, "test").fields.details
  lu.assertStrContains(details, "Master loot (no roll)")
  lu.assertNotStrContains(details, "no winner (everyone passed)")
end
