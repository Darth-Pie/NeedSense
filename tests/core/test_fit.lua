local lu = require("luaunit")
local F = require("fixtures")

-- Task 18: stat fit (design 5.4) and the one "real upgrade" test.
TestFit = {}

local HUGE = math.huge

local function near(actual, expected)
  lu.assertEquals(type(actual), "number")
  lu.assertAlmostEquals(actual, expected, 1e-9)
end

local function fitOf(stats, specId, build)
  return NS.Fit.StatFit(stats, NS.Build.Profile(specId, build, F.data), F.data)
end

-- Runs fn with some ns.Defaults overridden, restoring them even on failure.
local function withDefaults(overrides, fn)
  local saved = {}
  for k, v in pairs(overrides) do saved[k] = NS.Defaults[k]; NS.Defaults[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do NS.Defaults[k] = v end
  if not ok then error(err, 0) end
end

-- R34: statFit = budget of the VALUED stats / budget of the COUNTED stats.
-- Counted: stats with a data.Stats budget, except WEAPON_DPS and ARMOR
-- (intrinsic to the item type); STA counts only where valued (R39), else it
-- is neutral. Valued: score = weight / budget >= buildLowScore (0.25) under
-- the profile.

function TestFit:test_armor_stamina_ring_is_poor_for_a_mage()
  -- STA 12 + bonus armor 100: stamina is neutral, bonus armor (budget 10)
  -- is counted and Frost does not value it: 0.
  local fit = fitOf({ STA = 12, ARMOR_BONUS = 100 }, "MAGE_FROST")
  near(fit, 0)
  lu.assertTrue(fit < NS.Defaults.minStatFit)
  -- a tank values bonus armor: 1
  near(fitOf({ STA = 12, ARMOR_BONUS = 100 }, "WARRIOR_PROTECTION"), 1)
  -- the owner's band: a sliver of INT (valued) beside the bonus armor: 5 / 11
  near(fitOf({ STA = 12, INT = 5, ARMOR_BONUS = 60 }, "MAGE_FROST"), 5 / 11)
  -- (R39: Protection values stamina, so it counts for the tank: 18 / 23)
  near(fitOf({ STA = 12, INT = 5, ARMOR_BONUS = 60 }, "WARRIOR_PROTECTION"), 18 / 23)
end

function TestFit:test_good_fits()
  -- caster ring: INT and SD both valued; a SPI sliver (unvalued) dilutes it
  near(fitOf({ INT = 8, SPELL_DAMAGE = 12 }, "MAGE_FROST"), 1)
  near(fitOf({ INT = 8, SPELL_DAMAGE = 12, SPI = 5 }, "MAGE_FROST"), 0.8)
  -- Enhancement AGI/STR/STA helm: stamina neutral, AGI and STR valued
  near(fitOf({ AGI = 15, STR = 15, STA = 18 }, "SHAMAN_ENHANCEMENT"), 1)
  -- healing ring for Restoration (and Holy): INT 10 + HEALING 22 (budget 11)
  near(fitOf({ INT = 10, STA = 8, HEALING = 22 }, "SHAMAN_RESTORATION"), 1)
  near(fitOf({ INT = 10, STA = 8, HEALING = 22 }, "PRIEST_HOLY"), 1)
  -- ... and a poor one for a melee spec
  near(fitOf({ INT = 10, STA = 8, HEALING = 22 }, "SHAMAN_ENHANCEMENT"), 0)
end

function TestFit:test_intrinsic_stats_are_skipped()
  -- Caster staff: SD 30 + INT 10 + SPI 10 + WEAPON_DPS 40 (budget 1 in the
  -- fixture): 40 / 50. Counting the DPS would give 40 / 90, a poor fit.
  near(fitOf({ SPELL_DAMAGE = 30, INT = 10, SPI = 10, WEAPON_DPS = 40 }, "MAGE_FROST"), 0.8)
  -- ... also where the spec weighs weapon DPS (Combat 0.8): AGI of AGI + INT
  near(fitOf({ AGI = 10, INT = 10, WEAPON_DPS = 40 }, "ROGUE_COMBAT"), 0.5)
  -- base armor is skipped even where the spec weighs it (Protection 0.5)
  near(fitOf({ DEFENSE = 10, INT = 10, ARMOR = 500 }, "WARRIOR_PROTECTION"), 0.5)
  -- a wand's or bow's ranged DPS (budget 1 in the fixture) is skipped too
  near(fitOf({ SPELL_DAMAGE = 30, INT = 10, SPI = 10, RANGED_DPS = 40 }, "MAGE_FROST"), 0.8)
  lu.assertNil(fitOf({ RANGED_DPS = 40 }, "MAGE_FROST"))
  lu.assertNil(NS.Fit.ClassFit({ RANGED_DPS = 40 }, "MAGE", F.data))
end

function TestFit:test_nothing_counted_is_nil()
  lu.assertNil(fitOf({}, "MAGE_FROST"))
  lu.assertNil(fitOf({ STA = 30 }, "MAGE_FROST")) -- all stamina, not valued by Frost
  lu.assertNil(fitOf({ STA = 12, ARMOR = 100 }, "MAGE_FROST")) -- stamina + base armor
  lu.assertNil(fitOf({ ARMOR = 500 }, "WARRIOR_PROTECTION"))
  lu.assertNil(fitOf({ WEAPON_DPS = 40 }, "ROGUE_COMBAT"))
  lu.assertNil(fitOf({ MYSTERY = 10 }, "MAGE_FROST")) -- unknown stat
  lu.assertNil(NS.Fit.StatFit(nil, NS.Build.Profile("MAGE_FROST", nil, F.data), F.data))
  -- a stat without a budget is skipped like an unknown one
  local d = F.clone(F.data)
  d.Stats.INT.budget = nil
  lu.assertNil(NS.Fit.StatFit({ INT = 10 }, NS.Build.Profile("MAGE_FROST", nil, d), d))
  -- unknown stats do not dilute the fit of the known ones
  near(fitOf({ SPELL_DAMAGE = 10, MYSTERY = 90 }, "MAGE_FROST"), 1)
end

function TestFit:test_no_positive_budget_is_nil()
  -- A negative stat can cancel the counted budget out (or leave it below
  -- zero): there is no stat budget to judge.
  lu.assertNil(fitOf({ INT = 10, SPI = -10 }, "MAGE_FROST"))
  lu.assertNil(fitOf({ INT = 5, SPI = -10 }, "MAGE_FROST"))
end

function TestFit:test_budget_weighted_and_uncapped()
  -- 1% spell hit costs 14 budget points: SPELL_HIT 1 + SPI 14 is half valued.
  near(fitOf({ SPELL_HIT = 1, SPI = 14 }, "MAGE_FROST"), 0.5)
  -- A cap of 1 hit is ignored: SPELL_HIT 3 + SPI 14 -> 42 / 56 (credited
  -- up to the cap it would be 14 / 28).
  local profile = NS.Build.Profile("MAGE_FROST", nil, F.data)
  profile.caps = { SPELL_HIT = 1 }
  near(NS.Fit.StatFit({ SPELL_HIT = 3, SPI = 14 }, profile, F.data), 0.75)
end

function TestFit:test_valued_means_score_at_least_build_low_score()
  -- Scores are per budget point: SPELL_CRIT weight 2.8 is score 0.2 (not
  -- valued) although the weight itself exceeds 0.25; 3.5 is score 0.25
  -- (valued, inclusive).
  local item = { SPELL_CRIT = 1, SPI = 14 }
  near(NS.Fit.StatFit(item, { weights = { SPELL_CRIT = 2.8 } }, F.data), 0)
  near(NS.Fit.StatFit(item, { weights = { SPELL_CRIT = 3.5 } }, F.data), 0.5)
  -- a stat missing from the profile is not valued
  near(NS.Fit.StatFit({ SPELL_DAMAGE = 10, SPI = 10 }, { weights = { SPELL_DAMAGE = 1 } }, F.data), 0.5)
  -- the cutoff is buildLowScore, read at call time; tolerance favours the
  -- item (0.49 x 14 / 14 computes as 0.48999999999999994)
  withDefaults({ buildLowScore = 0.49 }, function()
    near(NS.Fit.StatFit(item, { weights = { SPELL_CRIT = 0.49 * 14 } }, F.data), 0.5)
    near(NS.Fit.StatFit(item, { weights = { SPELL_CRIT = 0.48 * 14 } }, F.data), 0)
  end)
end

function TestFit:test_fit_follows_the_profile()
  -- A build profile's boosted weight counts: SPI share 0.5 -> score 0.5,
  -- valued. A share below the cutoff leaves SPI unvalued.
  near(fitOf({ SPI = 10, SPELL_DAMAGE = 10 }, "MAGE_FROST"), 0.5)
  near(fitOf({ SPI = 10, SPELL_DAMAGE = 10 }, "MAGE_FROST", { stat = "SPI", share = 0.5 }), 1)
  near(fitOf({ SPI = 10, SPELL_DAMAGE = 10 }, "MAGE_FROST", { stat = "SPI", share = 0.2 }), 0.5)
end

function TestFit:test_is_real_gain_and_fit()
  local IsReal = NS.Fit.IsReal
  lu.assertTrue(IsReal({ gainPct = 5, emptySlot = false }, nil))
  lu.assertTrue(IsReal({ gainPct = 5 - 1e-7, emptySlot = false }, nil)) -- tolerance favours the gain
  lu.assertFalse(IsReal({ gainPct = 4.99, emptySlot = false }, nil))
  lu.assertTrue(IsReal({ gainPct = nil, emptySlot = true }, nil))
  lu.assertFalse(IsReal({ gainPct = nil, emptySlot = false, incomparable = "TWO_HANDER" }, nil))
  -- an incomparable result is never real, whatever else it carries
  lu.assertFalse(IsReal({ gainPct = 50, emptySlot = true, incomparable = "TWO_HANDER" }, nil))
  -- fit: inclusive boundary, with tolerance
  lu.assertTrue(IsReal({ gainPct = 50, emptySlot = false }, 0.5))
  lu.assertTrue(IsReal({ gainPct = 50, emptySlot = false }, 0.5 - 1e-7))
  lu.assertFalse(IsReal({ gainPct = 50, emptySlot = false }, 0.4999))
  lu.assertFalse(IsReal({ gainPct = nil, emptySlot = true }, 0.1))
  lu.assertFalse(IsReal({ gainPct = 2, emptySlot = false }, 0.9))
  -- thresholds are read at call time
  withDefaults({ minStatFit = 0.7 }, function()
    lu.assertFalse(IsReal({ gainPct = 50, emptySlot = false }, 0.6))
  end)
  withDefaults({ realUpgradePct = 60 }, function()
    lu.assertFalse(IsReal({ gainPct = 50, emptySlot = false }, 0.9))
  end)
end

function TestFit:test_adjusted_value_table()
  local A = NS.Fit.Adjusted
  -- fit ok (nil or >= minStatFit - tol): empty slot -> huge, else the gain
  lu.assertEquals(A({ emptySlot = true }, nil), HUGE)
  lu.assertEquals(A({ emptySlot = true }, 0.5 - 1e-7), HUGE)
  near(A({ gainPct = 30, emptySlot = false }, 0.8), 30)
  near(A({ gainPct = -20, emptySlot = false }, nil), -20)
  -- fit poor: empty slot -> 0, else min(gain, 0)
  lu.assertEquals(A({ emptySlot = true }, 0.2), 0)
  lu.assertEquals(A({ gainPct = 30, emptySlot = false }, 0.4999), 0)
  near(A({ gainPct = -20, emptySlot = false }, 0.1), -20)
  -- incomparable (whatever else it carries) or unmeasured: no value
  lu.assertNil(A({ emptySlot = false, incomparable = "TWO_HANDER" }, 0.9))
  lu.assertNil(A({ emptySlot = true, incomparable = "TWO_HANDER" }, 0.9))
  lu.assertNil(A({ emptySlot = false }, 0.1))
  withDefaults({ minStatFit = 0.9 }, function()
    lu.assertEquals(A({ gainPct = 30, emptySlot = false }, 0.8), 0)
  end)
end

-- ===== R39: stamina counts only where valued =====

function TestFit:test_stamina_counts_only_where_valued()
  -- valued (Protection 1.0): counted and valued
  near(fitOf({ STA = 30 }, "WARRIOR_PROTECTION"), 1)
  near(fitOf({ STA = 12, ARMOR_BONUS = 100 }, "PALADIN_PROTECTION"), 12 / 22)
  -- not valued: neutral, never against (Frost: none; Affliction 0.2 < 0.25)
  near(fitOf({ STA = 12, ARMOR_BONUS = 100 }, "MAGE_FROST"), 0)
  near(fitOf({ STA = 10, SPELL_DAMAGE = 10 }, "WARLOCK_AFFLICTION"), 1)
  -- a profile boosted for stamina values it (StatFit takes any profile;
  -- Build.Detect itself never calls stamina a build, R47)
  near(fitOf({ STA = 10, SPI = 10 }, "MAGE_FROST"), 0)
  near(fitOf({ STA = 10, SPI = 10 }, "MAGE_FROST", { stat = "STA", share = 0.5 }), 0.5)
end

-- ===== R38: class fit (accusation safety) =====

local function classFit(stats, class, data, weights)
  return NS.Fit.ClassFit(stats, class, data or F.data, weights)
end

function TestFit:test_class_fit_values_any_weight_in_the_class()
  -- the owner's band: no mage guide weighs STA, ARMOR_BONUS -> 5/11; the
  -- warrior class values STA and bonus armor (Protection), not INT -> 18/23
  near(classFit({ STA = 12, INT = 5, ARMOR_BONUS = 60 }, "MAGE"), 5 / 11)
  near(classFit({ STA = 12, INT = 5, ARMOR_BONUS = 60 }, "WARRIOR"), 18 / 23)
  -- a stat one spec of the class values counts for the class: DEFENSE
  -- (Protection) for a Fury warrior's class
  near(fitOf({ DEFENSE = 20, STR = 2 }, "WARRIOR_FURY"), 2 / 22)
  near(classFit({ DEFENSE = 20, STR = 2 }, "WARRIOR"), 1)
  -- a score of at least classLowScore (0.15) in the consensus or ANY source
  -- counts, even below the spec cutoff (0.25): one Combat guide weighs HASTE
  -- at score 0.2
  local d = F.clone(F.data)
  d.Specs.ROGUE_COMBAT.sourceWeights[3].weights.HASTE = 0.2 * 14
  near(NS.Fit.StatFit({ AGI = 10, HASTE = 1 }, NS.Build.Profile("ROGUE_COMBAT", nil, d), d), 10 / 24)
  near(classFit({ AGI = 10, HASTE = 1 }, "ROGUE", d), 1)
  near(classFit({ AGI = 10, HASTE = 1 }, "ROGUE"), 10 / 24) -- control: no guide weighs HASTE
  -- ... and in the consensus alone
  d = F.clone(F.data)
  d.Specs.ROGUE_COMBAT.weights.HASTE = 0.2 * 14
  near(classFit({ AGI = 10, HASTE = 1 }, "ROGUE", d), 1)
  -- the gap tank: no paladin guide weighs BLOCK
  near(classFit({ STA = 14, DEFENSE = 6, BLOCK = 1, ARMOR = 1600 }, "PALADIN"), 20 / 34)
  -- a class with no spec values nothing
  near(classFit({ SPELL_DAMAGE = 10 }, "NOBODY"), 0)
end

function TestFit:test_class_fit_stamina_and_exclusions()
  -- R39 under class fit: stamina counts only if some spec of the class (its
  -- consensus or a source) scores it >= buildLowScore
  lu.assertNil(classFit({ STA = 30 }, "MAGE"))
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE"), 0)
  local d = F.clone(F.data)
  d.Specs.MAGE_FROST.sourceWeights[2].weights.STA = 0.2 -- score 0.2: weighed, not valued
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE", d), 0)
  d.Specs.MAGE_FROST.sourceWeights[2].weights.STA = 0.3
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE", d), 12 / 22)
  d = F.clone(F.data)
  d.Specs.MAGE_FROST.weights.STA = 0.3
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE", d), 12 / 22)
  -- weapon DPS and base armor are skipped; nothing counted -> nil
  near(classFit({ AGI = 10, INT = 10, WEAPON_DPS = 40 }, "ROGUE"), 0.5)
  lu.assertNil(classFit({ ARMOR = 500, WEAPON_DPS = 40 }, "WARRIOR"))
  lu.assertNil(classFit({ MYSTERY = 10 }, "MAGE"))
  -- budget weighted: 1% spell hit is 14 points
  near(classFit({ SPELL_HIT = 1, SPI = 14 }, "MAGE"), 0.5)
end

function TestFit:test_class_fit_takes_the_reading_profile()
  -- A reading's own profile (e.g. a build boost) counts like one more guide:
  -- a SPI build makes SPI valued for that reading, at a score of at least
  -- classLowScore; stamina still needs its own cutoff.
  near(classFit({ SPI = 10, SPELL_DAMAGE = 2 }, "MAGE"), 2 / 12)
  near(classFit({ SPI = 10, SPELL_DAMAGE = 2 }, "MAGE", nil, { SPI = 0.2 }), 1)
  near(classFit({ SPI = 10, SPELL_DAMAGE = 2 }, "MAGE", nil, { SPI = 0.1 }), 2 / 12)
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE", nil, { STA = 0.2 }), 0)
  near(classFit({ STA = 12, ARMOR_BONUS = 100 }, "MAGE", nil, { STA = 0.3 }), 12 / 22)
end

-- ===== R49: does the item carry anything the class values? =====

function TestFit:test_class_values_any()
  local any = function(stats, class, weights) return NS.Fit.ClassValuesAny(stats, class, F.data, weights) end
  -- stamina: Protection scores it 1.0 (warrior); no mage spec scores it, and
  -- Affliction's 0.2 is below buildLowScore (warlock)
  lu.assertTrue(any({ STA = 10 }, "WARRIOR"))
  lu.assertFalse(any({ STA = 10 }, "MAGE"))
  lu.assertFalse(any({ STA = 10 }, "WARLOCK"))
  -- a score of at least classLowScore for another stat
  lu.assertTrue(any({ STA = 10, INT = 1 }, "MAGE"))
  lu.assertFalse(any({ INT = 8, SPELL_DAMAGE = 9 }, "WARRIOR"))
  -- base armor and weapon DPS count where weighed (an empty slot gains them)
  lu.assertTrue(any({ ARMOR = 300 }, "WARRIOR"))
  lu.assertFalse(any({ ARMOR = 300 }, "MAGE"))
  lu.assertTrue(any({ WEAPON_DPS = 40 }, "ROGUE"))
  -- a zero or negative amount adds nothing; no stats, nothing
  lu.assertFalse(any({ INT = 0, STA = -5 }, "MAGE"))
  lu.assertFalse(any({}, "MAGE"))
  lu.assertFalse(any(nil, "MAGE"))
  -- one guide's score at the class cutoff is enough (0.1 is not)
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", { F.data.Specs.MAGE_FROST.scores, { AGI = 0.2 } })
  lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 5 }, "MAGE", d))
  lu.assertFalse(any({ AGI = 5 }, "MAGE"))
  -- the reading's own profile (a build boost) counts
  lu.assertTrue(any({ SPI = 5 }, "MAGE", { SPI = 0.5 }))
  lu.assertFalse(any({ SPI = 5 }, "MAGE"))
end

-- Pawn Forever bands: the class rule counts a stat either band weighs. The
-- fixture's Frost mage weighs HASTE only in its below-60 band.
function TestFit:test_class_rule_counts_either_band()
  near(classFit({ HASTE = 10 }, "MAGE"), 1)
  near(classFit({ HASTE = 10, SPELL_DAMAGE = 10 }, "MAGE"), 1)
  -- a stat in neither band stays unvalued
  near(classFit({ AGI = 10 }, "MAGE"), 0)
end

-- Class rule cutoff: a stat is class-valued only when some spec of the class
-- scores it (weight / budget) at least Defaults.classLowScore. AGI has budget 1
-- and CRIT budget 14 in the fixture, so a weight of 0.11 * budget scores 0.11.
local function classWith(spec)
  local d = F.clone(F.data)
  d.Specs.TEST_ONLY = { class = "TESTER", weights = spec.weights, levelingWeights = spec.levelingWeights }
  return d
end

function TestFit:test_class_rule_ignores_a_stat_scored_below_class_low_score()
  local d = classWith({ weights = { AGI = 0.11, CRIT = 0.11 * 14 } })
  lu.assertEquals(NS.Defaults.classLowScore, 0.15)
  near(classFit({ AGI = 10, CRIT = 1 }, "TESTER", d), 0)
  lu.assertFalse(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
  lu.assertFalse(NS.Fit.ClassValuesAny({ CRIT = 1 }, "TESTER", d))
end

function TestFit:test_class_rule_counts_a_stat_scored_above_class_low_score()
  local d = classWith({ weights = { AGI = 0.20, CRIT = 0.20 * 14 } })
  near(classFit({ AGI = 10, CRIT = 1 }, "TESTER", d), 1)
  lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
  lu.assertTrue(NS.Fit.ClassValuesAny({ CRIT = 1 }, "TESTER", d))
  -- exactly at the cutoff counts (tolerance favours the item)
  d = classWith({ weights = { AGI = 0.15 } })
  lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
end

function TestFit:test_class_rule_reads_the_leveling_band_with_the_cutoff()
  local d = classWith({ weights = {}, levelingWeights = { AGI = 0.20 } })
  lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
  d = classWith({ weights = {}, levelingWeights = { AGI = 0.11 } })
  lu.assertFalse(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
  -- the reading's own weights follow the same cutoff, and the cutoff is tunable
  lu.assertFalse(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d, { AGI = 0.11 }))
  lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d, { AGI = 0.2 }))
  withDefaults({ classLowScore = 0.1 }, function()
    lu.assertTrue(NS.Fit.ClassValuesAny({ AGI = 10 }, "TESTER", d))
  end)
end
