local lu = require("luaunit")
local F = require("fixtures")

TestBuild = {}

-- Level-60 MM hunter: 8 equipped items req 55+; `sdCount` of them carry SPELL_DAMAGE.
local function hunter(quality, sdCount)
  local slots = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "WAIST", "LEGS" }
  local equipped = {}
  for i, slot in ipairs(slots) do
    local stats = { AGI = 10 }
    if i <= sdCount then stats = { AGI = 10, SPELL_DAMAGE = 20 } end
    equipped[slot] = F.item({ slot = slot, stats = stats, quality = quality, reqLevel = 55 })
  end
  return F.player({ class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = equipped })
end

function TestBuild:test_detects_spell_damage_hunter()
  -- 8 qualifying blue items, 5 carry SPELL_DAMAGE (no MM score) -> share 5/8
  local b = NS.Build.Detect(hunter(3, 5), "HUNTER_MARKSMANSHIP", F.data)
  lu.assertEquals(b.stat, "SPELL_DAMAGE")
  lu.assertAlmostEquals(b.share, 5 / 8, 1e-9)
end

function TestBuild:test_greens_ignored()
  -- quality 2 items do not qualify at all
  lu.assertNil(NS.Build.Detect(hunter(2, 5), "HUNTER_MARKSMANSHIP", F.data))
end

function TestBuild:test_needs_four_items()
  lu.assertNil(NS.Build.Detect(hunter(3, 3), "HUNTER_MARKSMANSHIP", F.data))
end

function TestBuild:test_low_level_items_ignored()
  local p = hunter(3, 5)
  for _, item in pairs(p.equipped) do item.reqLevel = 49 end -- below 60 - 10
  lu.assertNil(NS.Build.Detect(p, "HUNTER_MARKSMANSHIP", F.data))
end

-- Design 5.4 By build: the one rule for which equipped items are evidence
-- (Build.Detect and Evidence.Supports both use it): quality >=
-- buildMinQuality and reqLevel >= level - buildLevelWindow, missing fields
-- counting as 0. Thresholds are read at call time.
function TestBuild:test_qualifies()
  lu.assertEquals(type(NS.Build.Qualifies), "function")
  local p = F.player({ level = 60 })
  local function q(overrides) return NS.Build.Qualifies(p, F.item(overrides)) end
  lu.assertTrue(q({ quality = 3, reqLevel = 50 }))
  lu.assertTrue(q({ quality = 4, reqLevel = 60 }))
  lu.assertFalse(q({ quality = 2, reqLevel = 60 }))
  lu.assertFalse(q({ quality = 3, reqLevel = 49 }))
  local it = F.item(); it.quality = nil
  lu.assertFalse(NS.Build.Qualifies(p, it))
  it = F.item(); it.reqLevel = nil
  lu.assertFalse(NS.Build.Qualifies(p, it))
  -- the window moves with the level; no level counts as level 0
  p.level = 50
  lu.assertTrue(q({ reqLevel = 40 }))
  lu.assertFalse(q({ reqLevel = 39 }))
  p.level = nil
  lu.assertTrue(q({ reqLevel = 0 }))
  lu.assertTrue(q({ reqLevel = -10 }))
  lu.assertFalse(q({ reqLevel = -11 }))
  p.level = 60
  local D = NS.Defaults
  local quality, window = D.buildMinQuality, D.buildLevelWindow
  D.buildMinQuality, D.buildLevelWindow = 4, 0
  local a, b, c = q({ quality = 3, reqLevel = 60 }), q({ quality = 4, reqLevel = 59 }), q({ quality = 4, reqLevel = 60 })
  D.buildMinQuality, D.buildLevelWindow = quality, window
  lu.assertFalse(a)
  lu.assertFalse(b)
  lu.assertTrue(c)
end

function TestBuild:test_tie_goes_to_larger_total_then_key()
  local p = hunter(3, 0)
  local slots = { "HEAD", "NECK", "SHOULDER", "BACK" }
  for _, s in ipairs(slots) do
    p.equipped[s].stats = { SPELL_DAMAGE = 5, SPELL_HIT = 6 }
  end
  -- both on 4 items; SPELL_HIT has score nil for MM, total 24 > 20
  lu.assertEquals(NS.Build.Detect(p, "HUNTER_MARKSMANSHIP", F.data).stat, "SPELL_HIT")
  for _, s in ipairs(slots) do p.equipped[s].stats = { SPELL_DAMAGE = 5, SPELL_HIT = 5 } end
  -- equal counts and totals -> alphabetically first
  lu.assertEquals(NS.Build.Detect(p, "HUNTER_MARKSMANSHIP", F.data).stat, "SPELL_DAMAGE")
end

function TestBuild:test_profile_boost_and_no_mutation()
  local data = F.clone(F.data)
  local before = F.clone(data.Specs.HUNTER_MARKSMANSHIP)
  local prof = NS.Build.Profile("HUNTER_MARKSMANSHIP", { stat = "SPELL_DAMAGE", share = 0.5 }, data)
  lu.assertEquals(prof.weights.SPELL_DAMAGE, 0.5) -- max(0, 0.5) * budget 1
  lu.assertEquals(prof.buildStat, "SPELL_DAMAGE")
  lu.assertEquals(prof.weights.AGI, 0.6)
  lu.assertEquals(data.Specs.HUNTER_MARKSMANSHIP, before)
  local plain = NS.Build.Profile("HUNTER_MARKSMANSHIP", nil, data)
  lu.assertNil(plain.buildStat)
  lu.assertNil(plain.weights.SPELL_DAMAGE)
  local unknown = NS.Build.Profile("HUNTER_MARKSMANSHIP", { stat = "NOPE", share = 1 }, data)
  lu.assertNil(unknown.buildStat)
end

-- Design 5.5: the same boost for any weight table (a source's own weights).
function TestBuild:test_profile_from_boosts_any_weight_table()
  lu.assertEquals(type(NS.Build.ProfileFrom), "function")
  local data = F.clone(F.data)
  local weights = { AGI = 0.6, SPELL_DAMAGE = 0.3 }
  local caps = { HIT = 9 }
  local scores = { AGI = 0.6, SPELL_DAMAGE = 0.3 }
  local wBefore, cBefore = F.clone(weights), F.clone(caps)
  -- the table's own score 0.3 is below the share 0.5 -> share wins
  local p = NS.Build.ProfileFrom(weights, caps, scores, { stat = "SPELL_DAMAGE", share = 0.5 }, data)
  lu.assertEquals(p.weights.SPELL_DAMAGE, 0.5)
  lu.assertEquals(p.weights.AGI, 0.6)
  lu.assertEquals(p.caps, { HIT = 9 })
  lu.assertEquals(p.buildStat, "SPELL_DAMAGE")
  -- the table's own score 0.8 beats the share 0.5 (never lowered to the share)
  p = NS.Build.ProfileFrom({ SPELL_DAMAGE = 0.8 }, {}, { SPELL_DAMAGE = 0.8 },
    { stat = "SPELL_DAMAGE", share = 0.5 }, data)
  lu.assertEquals(p.weights.SPELL_DAMAGE, 0.8)
  -- the score is scaled by the stat's budget (HEALING budget 0.5)
  p = NS.Build.ProfileFrom({}, {}, {}, { stat = "HEALING", share = 0.6 }, data)
  lu.assertEquals(p.weights.HEALING, 0.3)
  -- no build or an unknown stat: a plain copy, no buildStat
  p = NS.Build.ProfileFrom(weights, caps, scores, nil, data)
  lu.assertEquals(p.weights, weights)
  lu.assertNotIs(p.weights, weights)
  lu.assertNotIs(p.caps, caps)
  lu.assertNil(p.buildStat)
  p = NS.Build.ProfileFrom(weights, caps, scores, { stat = "NOPE", share = 1 }, data)
  lu.assertNil(p.buildStat)
  lu.assertEquals(p.weights, weights)
  -- nil scores mean 0
  p = NS.Build.ProfileFrom({ SPELL_DAMAGE = 0.8 }, {}, nil, { stat = "SPELL_DAMAGE", share = 0.5 }, data)
  lu.assertEquals(p.weights.SPELL_DAMAGE, 0.5)
  -- inputs untouched
  lu.assertEquals(weights, wBefore)
  lu.assertEquals(caps, cBefore)
end

function TestBuild:test_profile_uses_spec_scores_through_profile_from()
  -- Build.Profile keeps its signature and the consensus scores: MM scores
  -- AGI 0.6, so a share of 0.5 does not lower it.
  local prof = NS.Build.Profile("HUNTER_MARKSMANSHIP", { stat = "AGI", share = 0.5 }, F.data)
  lu.assertEquals(prof.weights.AGI, 0.6)
  lu.assertEquals(prof.buildStat, "AGI")
  prof = NS.Build.Profile("HUNTER_MARKSMANSHIP", { stat = "AGI", share = 0.9 }, F.data)
  lu.assertEquals(prof.weights.AGI, 0.9)
end
