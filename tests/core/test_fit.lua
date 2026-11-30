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

function TestFit:test_armor_stamina_ring_is_poor_for_a_mage()
  -- Ring STA 12 + INT 5 + ARMOR 60. Frost weighs INT 0.3 and nothing else
  -- here; ARMOR is skipped: 1.5 / 17.
  local ring = { STA = 12, INT = 5, ARMOR = 60 }
  local fit = fitOf(ring, "MAGE_FROST")
  near(fit, 1.5 / 17)
  lu.assertTrue(fit < NS.Defaults.minStatFit)
  -- the same ring suits a tank: STA 1.0 -> 12 / 17 (armor still skipped)
  near(fitOf(ring, "WARRIOR_PROTECTION"), 12 / 17)
end

function TestFit:test_caster_ring_is_a_good_fit()
  -- INT 8 + SPELL_DAMAGE 12: (0.3 x 8 + 12) / 20 = 0.72
  local fit = fitOf({ INT = 8, SPELL_DAMAGE = 12 }, "MAGE_FROST")
  near(fit, 0.72)
  lu.assertTrue(fit > NS.Defaults.minStatFit)
end

function TestFit:test_weapon_dps_is_skipped()
  -- Caster staff: SD 30 + INT 10 + WEAPON_DPS 40 (budget 1 in the fixture).
  -- Judged on its stats: 33 / 40. Counting the DPS would give 33 / 80, a
  -- poor fit.
  near(fitOf({ SPELL_DAMAGE = 30, INT = 10, WEAPON_DPS = 40 }, "MAGE_FROST"), 33 / 40)
  -- ... also where the spec weighs weapon DPS (Combat 0.8): AGI only, 6 / 10
  near(fitOf({ AGI = 10, WEAPON_DPS = 40 }, "ROGUE_COMBAT"), 0.6)
end

function TestFit:test_no_budgeted_stats_is_nil()
  lu.assertNil(fitOf({}, "MAGE_FROST"))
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
  -- A negative stat can cancel the budget out (or leave it below zero):
  -- there is no stat budget to judge.
  lu.assertNil(fitOf({ STA = 10, INT = -10 }, "MAGE_FROST"))
  lu.assertNil(fitOf({ STA = 5, INT = -10 }, "MAGE_FROST"))
end

function TestFit:test_budget_weighted_and_uncapped()
  -- SPELL_HIT 3 (budget 14, weight 11.2) + SD 10: (33.6 + 10) / 52. A cap of
  -- 1 hit is ignored (credited, it would give 21.2 / 52, a poor fit).
  local profile = NS.Build.Profile("MAGE_FROST", nil, F.data)
  profile.caps = { SPELL_HIT = 1 }
  near(NS.Fit.StatFit({ SPELL_HIT = 3, SPELL_DAMAGE = 10 }, profile, F.data), 43.6 / 52)
end

function TestFit:test_fit_follows_the_profile()
  -- A build profile's boosted weight counts: STA share 1 -> STA weight 1.
  near(fitOf({ STA = 12, INT = 5 }, "MAGE_FROST", { stat = "STA", share = 1 }), 13.5 / 17)
  -- a stat missing from the profile weighs 0
  near(NS.Fit.StatFit({ STA = 10, SPELL_DAMAGE = 10 }, { weights = { SPELL_DAMAGE = 1 } }, F.data), 0.5)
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
