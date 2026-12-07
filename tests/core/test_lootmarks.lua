local lu = require("luaunit")
local F = require("fixtures")

TestLootMarks = {}

local M = function() return NS.LootMarks end

-- Old equipped item whose single `stat` makes the replaced slot worth
-- newValue / (1 + gain/100) to a spec weighing `stat` at `weight`; the new
-- item (worth newValue) is then exactly `gain` percent better.
local function old(slot, stat, weight, newValue, gain)
  return F.item({ slot = slot, stats = { [stat] = newValue / (1 + gain / 100) / weight }, name = "Old " .. slot })
end

-- Cloth CHEST, SPELL_DAMAGE 100: Frost and Affliction weigh SD 1.0.
local function chest(overrides)
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 },
    name = "Robe", link = "[Robe]" })
  for k, v in pairs(overrides or {}) do item[k] = v end
  return item
end

local function mage(gain, overrides)
  local p = F.player({ guid = "m", name = "Kaelith",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, gain) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

local function lock(gain, overrides)
  local p = F.player({ guid = "w", name = "Zed", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, gain) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

local function eval(item, players)
  return NS.Rank.Evaluate(item, players, F.data)
end

-- Gains ---------------------------------------------------------------------

function TestLootMarks:test_gains_lists_non_upgrades()
  local item, players = chest(), { mage(2), lock(22) }
  local v = eval(item, players)
  -- The verdict lists only real upgrades: the +2% mage is absent from it.
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Zed")
  local rows = M().Gains(item, players, F.data)
  lu.assertEquals(#rows, 2)
  lu.assertEquals(rows[1].name, "Kaelith") -- snapshot order, not rank order
  lu.assertEquals(rows[1].guid, "m")
  lu.assertEquals(rows[1].class, "MAGE")
  lu.assertEquals(rows[1].specId, "MAGE_FROST")
  lu.assertAlmostEquals(rows[1].gainPct, 2, 1e-6)
  lu.assertIs(rows[1].canUse, true)
  lu.assertIs(rows[1].guess, false)
  lu.assertEquals(rows[2].name, "Zed")
  lu.assertAlmostEquals(rows[2].gainPct, 22, 1e-6)
end

function TestLootMarks:test_gains_unchecked_is_nil()
  local rows = M().Gains(chest(), { mage(2, { inspected = false }) }, F.data)
  lu.assertEquals(#rows, 1)
  lu.assertNil(rows[1].gainPct)
  lu.assertNil(rows[1].specId)
  lu.assertIs(rows[1].canUse, true)
  lu.assertIs(rows[1].guess, false)
end

function TestLootMarks:test_gains_cannot_use()
  local rows = M().Gains(chest({ classes = { WARLOCK = true } }), { mage(2), lock(22) }, F.data)
  lu.assertEquals(#rows, 2)
  lu.assertIs(rows[1].canUse, false)
  lu.assertNil(rows[1].gainPct)
  lu.assertIs(rows[2].canUse, true)
  lu.assertAlmostEquals(rows[2].gainPct, 22, 1e-6)
end

-- The Gains facts the deleted LootMarks.For tests also checked: an undeclared
-- player's row is a guess, a bare slot is an empty slot, and a poor stat fit
-- still shows the raw gain (final review 4: the page's gains line).
function TestLootMarks:test_gains_guess_empty_slot_and_raw_gain()
  local unclearMage = mage(2, { roleUnclear = true, lootSpec = nil, candidateSpecs = { "MAGE_FROST" } })
  lu.assertIs(M().Gains(chest(), { unclearMage }, F.data)[1].guess, true)
  local bare = mage(0, { equipped = {} })
  lu.assertIs(M().Gains(chest(), { bare }, F.data)[1].emptySlot, true)
  -- Healer robe HEALING 200 + SPELL_DAMAGE 10: a Frost mage gains +30% on the spell damage alone (a poor fit)
  local healerRobe = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { HEALING = 200, SPELL_DAMAGE = 10 },
    name = "Healer robe", link = "[Healer robe]" })
  local frostOn = F.player({ guid = "m", name = "Zed", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 10, 30) } })
  lu.assertAlmostEquals(M().Gains(healerRobe, { frostOn }, F.data)[1].gainPct, 30, 1e-6)
end

-- Report link: each row says where the judged spec came from (the Player's
-- lootSpecSource), or "guess" when NeedSense guessed it.
function TestLootMarks:test_gains_rows_carry_the_spec_source()
  local declared = mage(2, { guid = "d", lootSpecSource = "declared" })
  local fromTalents = lock(22)
  local guessed = mage(2, { guid = "g", roleUnclear = true, lootSpec = nil, candidateSpecs = { "MAGE_FROST" } })
  local fromWindow = mage(2, { guid = "u", lootSpecSource = "user", inspected = false })
  local rows = M().Gains(chest(), { declared, fromTalents, guessed, fromWindow }, F.data)
  lu.assertEquals({ rows[1].source, rows[2].source, rows[3].source, rows[4].source },
    { "declared", "talents", "guess", "user" })
  lu.assertIs(rows[3].guess, true)
  lu.assertNil(rows[4].gainPct) -- not judged: the source is still the Player's
end
