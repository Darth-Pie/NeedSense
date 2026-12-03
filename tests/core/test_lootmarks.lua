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

local function markOf(rollerGuid, item, players, margin)
  local v = eval(item, players)
  if margin then v.margin = margin end
  return M().For(rollerGuid, players, v, F.data), v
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

-- "bigger" ------------------------------------------------------------------

function TestLootMarks:test_bigger_marks_with_defaults()
  local m = markOf("m", chest(), { mage(2), lock(22) })
  lu.assertNotNil(m)
  lu.assertEquals(m.kind, "bigger")
  lu.assertIs(m.guess, false)
  lu.assertEquals(m.best.guid, "w")
  lu.assertEquals(m.best.name, "Zed")
  lu.assertAlmostEquals(m.best.gainPct, 22, 1e-6)
end

function TestLootMarks:test_bigger_roller_max_decides()
  -- Best other +22 (>= 15) and gap >= 16 (> margin 5) in both: only the roller's gain flips.
  lu.assertNotNil(markOf("m", chest(), { mage(4), lock(22) }),
    "roller +4 is under rollerMaxPct 5: marked")
  lu.assertNil(markOf("m", chest(), { mage(6), lock(22) }),
    "roller +6 is not under rollerMaxPct 5: rollerMaxPct decides")
end

function TestLootMarks:test_bigger_big_upgrade_decides()
  -- Roller +2 (under 5) and gap >= 12 (> margin 5) in both: only the best other's gain flips.
  lu.assertNotNil(markOf("m", chest(), { mage(2), lock(16) }),
    "best other +16 reaches bigUpgradePct 15: marked")
  lu.assertNil(markOf("m", chest(), { mage(2), lock(14) }),
    "best other +14 misses bigUpgradePct 15: bigUpgradePct decides")
end

function TestLootMarks:test_bigger_needs_gap_above_margin()
  -- Default margins never let the gap decide (every mark has a gap above 10), so pin the verdict's margin.
  -- Roller +4 (under 5) and best +15 (reaches 15) hold in every case: only the gap (best - roller) vs margin flips.
  lu.assertNil(markOf("m", chest(), { mage(4), lock(15) }, 12),
    "gap 11 does not exceed margin 12: the gap condition decides")
  lu.assertNotNil(markOf("m", chest(), { mage(2), lock(15) }, 12),
    "gap 13 exceeds margin 12: marked")
  lu.assertNotNil(markOf("m", chest(), { mage(4), lock(15) }, 5),
    "gap 11 exceeds margin 5: the same pair is marked once only the margin drops")
  lu.assertNil(markOf("m", chest(), { mage(4), lock(15) }, 11),
    "a gap equal to the margin is a close call, not a mark")
end

-- Armor priority (R51): a Resto shaman (mail is primary: tier 1) against a
-- paladin (plate is primary: mail is tier 2). HEALING weighs 1.0 for both.
local function mailChest() return F.item({ slot = "CHEST", armorType = "MAIL", stats = { HEALING = 100 },
  name = "Hauberk", link = "[Hauberk]" }) end

local function shaman(gain, guid, name)
  return F.player({ guid = guid or "s", name = name or "Shaman", class = "SHAMAN",
    lootSpec = "SHAMAN_RESTORATION",
    equipped = { CHEST = old("CHEST", "HEALING", 1, 100, gain) } })
end

local function paladin(gain)
  return F.player({ guid = "pal", name = "Pally", class = "PALADIN", lootSpec = "PALADIN_HOLY",
    equipped = { CHEST = old("CHEST", "HEALING", 1, 100, gain) } })
end

function TestLootMarks:test_bigger_armor_priority()
  local item = mailChest()
  local m, v = markOf("s", item, { shaman(2), paladin(22) })
  lu.assertEquals(NS.Eligibility.Tier(shaman(2), item, F.data), 1)
  lu.assertEquals(NS.Eligibility.Tier(paladin(22), item, F.data), 2)
  lu.assertEquals(v.bySpec[1].player.name, "Pally") -- she is a real upgrade, and the best
  lu.assertNil(m, "tier 1 roller, tier 2 best other: armor priority decides")
  -- Same gains, but the best other is tier 1 too: marked.
  local m2 = markOf("s", item, { shaman(2), shaman(22, "s2", "Other") })
  lu.assertNotNil(m2, "best other is tier 1 as well: marked")
  lu.assertEquals(m2.kind, "bigger")
  lu.assertEquals(m2.best.name, "Other")
end

function TestLootMarks:test_bigger_armor_priority_drops_tier2_when_tier1_real()
  -- A tier 1 other with a real upgrade (+16) hides the tier 2 paladin (+22), as the verdict's lists do.
  local m = markOf("s", mailChest(), { shaman(2), paladin(22), shaman(16, "s2", "Other") })
  lu.assertNotNil(m)
  lu.assertEquals(m.kind, "bigger")
  lu.assertEquals(m.best.name, "Other")
  lu.assertAlmostEquals(m.best.gainPct, 16, 1e-6)
end

function TestLootMarks:test_guess_flag()
  -- Declared roller and declared best other: no guess.
  lu.assertIs(markOf("m", chest(), { mage(2), lock(22) }).guess, false)
  -- Undeclared roller: judged under the best-fitting candidate spec, a guess.
  local unclearMage = mage(2, { roleUnclear = true, lootSpec = nil, candidateSpecs = { "MAGE_FROST" } })
  local m = markOf("m", chest(), { unclearMage, lock(22) })
  lu.assertNotNil(m)
  lu.assertEquals(m.kind, "bigger")
  lu.assertIs(m.guess, true)
  -- Undeclared best other: a guess too.
  local unclearLock = lock(22, { roleUnclear = true, lootSpec = nil, candidateSpecs = { "WARLOCK_AFFLICTION" } })
  m = markOf("m", chest(), { mage(2), unclearLock })
  lu.assertNotNil(m)
  lu.assertIs(m.guess, true)
  lu.assertEquals(m.best.name, "Zed")
  -- The Gains row says so too.
  lu.assertIs(M().Gains(chest(), { unclearMage }, F.data)[1].guess, true)
end

-- "greed" -------------------------------------------------------------------

function TestLootMarks:test_greed_when_nobody_gains()
  local m, v = markOf("m", chest(), { mage(2), lock(3) })
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 0)
  lu.assertNotNil(m)
  lu.assertEquals(m.kind, "greed")
  lu.assertIs(m.guess, false)
  lu.assertNil(m.best)
  -- Flip the other player's gain only: +6 is a real upgrade, so nobody "needed over nobody".
  lu.assertNil(markOf("m", chest(), { mage(2), lock(6) }),
    "another player's real upgrade (+6) decides: no greed mark")
  -- Flip the roller's own class instead: the mage's spec gains +6.
  lu.assertNil(markOf("m", chest(), { mage(6), lock(3) }),
    "a spec of the roller's class gains +6: no greed mark")
end

function TestLootMarks:test_no_greed_when_off_spec_gains()
  -- A healing mail chest; an Enhancement roller whose Restoration spec would gain 8.
  local item = mailChest()
  local function enh(restoGain)
    return F.player({ guid = "s", name = "Shaman", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { CHEST = old("CHEST", "HEALING", 1, 100, restoGain) } })
  end
  lu.assertNil(markOf("s", item, { enh(8) }),
    "Restoration (a spec the roller is not using) gains 8: no greed mark")
  local m = markOf("s", item, { enh(3) })
  lu.assertNotNil(m, "no spec of the class gains 5: greed")
  lu.assertEquals(m.kind, "greed")
end

-- A roller the verdict lists by build (R48) -----------------------------------
-- Robe SD 100 + SPI 50; the mage stacks SPI: by spec +2%, by build +18% (the
-- test_rank R48 fixture). The posted verdict names him "by build", so the page
-- must not say he needed over a bigger upgrade, or that it was greed for all.
local function robe()
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 },
    name = "Robe", link = "[Robe]" })
end
local function buildMage()
  local s = 150 / 1.18 - 100 / 1.02
  local p = F.player({ guid = "m", name = "Kaelith", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = s } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
    p.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } })
  end
  return p
end

function TestLootMarks:test_no_bigger_mark_on_a_roller_listed_by_build()
  local m, v = markOf("m", robe(), { buildMage(), lock(22) })
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Zed")
  local inBuild = false
  for _, e in ipairs(v.byBuild) do if e.player.guid == "m" then inBuild = true end end
  lu.assertIs(inBuild, true, "the verdict lists the roller by build")
  lu.assertNil(m, "a roller the verdict lists is not marked")
  lu.assertNotNil(markOf("m", chest(), { mage(2), lock(22) }), "control: a +2 roller with no build is marked")
end

function TestLootMarks:test_no_greed_mark_on_a_roller_listed_by_build()
  local m, v = markOf("m", robe(), { buildMage(), lock(3) })
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 1)
  lu.assertEquals(v.byBuild[1].player.guid, "m")
  lu.assertNil(m, "a real upgrade by build is not greed for everyone")
  lu.assertEquals(markOf("m", chest(), { mage(2), lock(3) }).kind, "greed", "control: without the build it is greed")
end

-- No mark -------------------------------------------------------------------

function TestLootMarks:test_unscored_item()
  local item = chest({ unscoredEffect = true })
  local players = { mage(2), lock(22) }
  local v = eval(item, players)
  lu.assertIs(v.unscored, true)
  lu.assertNil(M().For("m", players, v, F.data))
  local g = eval(chest({ unscoredEffect = true }), { mage(2), lock(3) })
  lu.assertNil(M().For("m", { mage(2), lock(3) }, g, F.data), "no greed mark for an unscored item either")
end

function TestLootMarks:test_unchecked_player_who_can_use()
  local priest = F.player({ guid = "p", name = "Pri", class = "PRIEST", lootSpec = "PRIEST_HOLY", inspected = false })
  local players = { mage(2), lock(22), priest }
  local v = eval(chest(), players)
  lu.assertEquals(#v.unchecked, 1)
  lu.assertNil(M().For("m", players, v, F.data), "someone the item suits went unchecked")
  lu.assertNotNil(markOf("m", chest(), { mage(2), lock(22) }), "control: without the unchecked player it marks")
end

function TestLootMarks:test_roller_not_in_snapshot()
  local players = { mage(2), lock(22) }
  local v = eval(chest(), players)
  lu.assertNotNil(M().For("m", players, v, F.data))
  lu.assertNil(M().For("nobody", players, v, F.data))
end

function TestLootMarks:test_roller_who_cannot_use_gets_no_mark()
  local item = chest({ classes = { WARLOCK = true } })
  local players = { mage(2), lock(22) }
  local v = eval(item, players)
  lu.assertNil(M().For("m", players, v, F.data))
end

function TestLootMarks:test_empty_slot_roller_is_not_under_the_max()
  -- An empty slot is an unbounded gain: the roller is no "small gain".
  local bare = mage(0, { equipped = {} })
  lu.assertIs(M().Gains(chest(), { bare }, F.data)[1].emptySlot, true)
  lu.assertNil(markOf("m", chest(), { bare, lock(22) }), "an empty slot is not under rollerMaxPct")
  lu.assertNotNil(markOf("m", chest(), { mage(2), lock(22) }), "control: a +2 roller is marked")
end

-- Final review 4: the rule judges the roller's fit-adjusted value; under a poor stat fit that is min(gainPct, 0)
-- while the Gains row shows the raw gainPct. The mark stores what it judged (value) and the poor fit, so the page
-- can say why "+30%" was still marked.
local function healerRobe()
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { HEALING = 200, SPELL_DAMAGE = 10 },
    name = "Healer robe", link = "[Healer robe]" })
end
local function holy(gain)
  -- Holy weighs HEALING 0.5 and SPELL_DAMAGE 0.2 per point: the robe is worth 102 to her
  return F.player({ guid = "p", name = "Kaelith", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { CHEST = old("CHEST", "HEALING", 0.5, 102, gain) } })
end

function TestLootMarks:test_bigger_mark_records_the_judged_value_and_poor_fit()
  local frostOn = F.player({ guid = "m", name = "Zed", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 10, 30) } })
  local players = { frostOn, holy(22) }
  local rows = M().Gains(healerRobe(), players, F.data)
  lu.assertAlmostEquals(rows[1].gainPct, 30, 1e-6) -- the raw gain the page shows
  local m = markOf("m", healerRobe(), players)
  lu.assertNotNil(m, "judged at 0 (a poor fit), not +30: marked")
  lu.assertEquals(m.kind, "bigger")
  lu.assertEquals(m.best.name, "Kaelith")
  lu.assertEquals(m.value, 0)
  lu.assertIs(m.poorFit, true)
  -- control: an acceptable fit judges the raw gain, and says so
  local good = markOf("m", chest(), { mage(2), lock(22) })
  lu.assertAlmostEquals(good.value, 2, 1e-6)
  lu.assertIs(good.poorFit, false)
end
