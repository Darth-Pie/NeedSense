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

-- C3 / R47: stamina is on nearly every item, and armor and weapon DPS come
-- with the item type (R34, R39). None of them is ever a build, however many
-- qualifying items carry it.
local function geared(class, spec, pieces)
  local equipped = {}
  for slot, stats in pairs(pieces) do equipped[slot] = F.item({ slot = slot, stats = stats }) end
  return F.player({ class = class, lootSpec = spec, equipped = equipped })
end

function TestBuild:test_stamina_armor_and_weapon_dps_are_never_builds()
  -- A blue-geared Fury warrior: stamina on all six pieces, which Fury does
  -- not score.
  local fury = geared("WARRIOR", "WARRIOR_FURY", {
    HEAD = { STR = 18, STA = 14, CRIT = 1 }, SHOULDER = { STR = 14, STA = 10 },
    CHEST = { STR = 20, STA = 16, AGI = 6 }, LEGS = { STR = 18, STA = 15 },
    HANDS = { STR = 12, STA = 9 }, FEET = { STR = 10, STA = 10, AGI = 4 } })
  lu.assertNil(NS.Build.Detect(fury, "WARRIOR_FURY", F.data))
  -- A Frost mage: INT / STA / spell damage on five pieces.
  local frost = geared("MAGE", "MAGE_FROST", {
    HEAD = { INT = 18, STA = 12, SPELL_DAMAGE = 14 }, SHOULDER = { INT = 12, STA = 10, SPELL_DAMAGE = 9 },
    CHEST = { INT = 20, STA = 14, SPELL_DAMAGE = 18 }, LEGS = { INT = 18, STA = 13, SPELL_DAMAGE = 15 },
    HANDS = { INT = 10, STA = 8, SPELL_DAMAGE = 9 } })
  lu.assertNil(NS.Build.Detect(frost, "MAGE_FROST", F.data))
  -- A rogue: base armor on every leather piece.
  local rogue = geared("ROGUE", "ROGUE_COMBAT", {
    HEAD = { AGI = 18, STA = 10, ARMOR = 140 }, SHOULDER = { AGI = 14, ARMOR = 130 },
    CHEST = { AGI = 20, STA = 8, ARMOR = 170 }, LEGS = { AGI = 18, HIT = 1, ARMOR = 150 },
    HANDS = { AGI = 12, ARMOR = 100 } })
  lu.assertNil(NS.Build.Detect(rogue, "ROGUE_COMBAT", F.data))
  -- Weapon DPS on four pieces (MM scores none of these stats).
  local hunter = geared("HUNTER", "HUNTER_MARKSMANSHIP", {
    MAINHAND = { AGI = 5, WEAPON_DPS = 40 }, OFFHAND = { AGI = 5, WEAPON_DPS = 30 },
    RANGED = { AGI = 5, WEAPON_DPS = 45 }, HEAD = { AGI = 5, WEAPON_DPS = 1 } })
  lu.assertNil(NS.Build.Detect(hunter, "HUNTER_MARKSMANSHIP", F.data))
  -- ranged weapon DPS likewise
  hunter = geared("HUNTER", "HUNTER_MARKSMANSHIP", {
    MAINHAND = { AGI = 5, RANGED_DPS = 40 }, OFFHAND = { AGI = 5, RANGED_DPS = 30 },
    RANGED = { AGI = 5, RANGED_DPS = 45 }, HEAD = { AGI = 5, RANGED_DPS = 1 } })
  lu.assertNil(NS.Build.Detect(hunter, "HUNTER_MARKSMANSHIP", F.data))
end

function TestBuild:test_a_real_build_stat_still_wins_beside_stamina()
  -- Stamina on all six pieces, spell damage on four: the build is spell
  -- damage, its share counted over all six qualifying pieces.
  local war = geared("WARRIOR", "WARRIOR_FURY", {
    HEAD = { STR = 18, STA = 14, SPELL_DAMAGE = 5 }, SHOULDER = { STR = 14, STA = 10, SPELL_DAMAGE = 5 },
    CHEST = { STR = 20, STA = 16, SPELL_DAMAGE = 5 }, LEGS = { STR = 18, STA = 15, SPELL_DAMAGE = 5 },
    HANDS = { STR = 12, STA = 9 }, FEET = { STR = 10, STA = 10 } })
  local b = NS.Build.Detect(war, "WARRIOR_FURY", F.data)
  lu.assertEquals(b.stat, "SPELL_DAMAGE")
  lu.assertAlmostEquals(b.share, 4 / 6, 1e-9)
  -- Bonus armor (bought from the budget) can still be a build.
  local tank = geared("ROGUE", "ROGUE_COMBAT", {
    HEAD = { AGI = 18, ARMOR = 140, ARMOR_BONUS = 50 }, SHOULDER = { AGI = 14, ARMOR = 130, ARMOR_BONUS = 50 },
    CHEST = { AGI = 20, ARMOR = 170, ARMOR_BONUS = 50 }, LEGS = { AGI = 18, ARMOR = 150, ARMOR_BONUS = 50 } })
  lu.assertEquals(NS.Build.Detect(tank, "ROGUE_COMBAT", F.data).stat, "ARMOR_BONUS")
end

-- ===== Pawn Forever bands: which weight table a level reads =====

function TestBuild:test_weights_band_edges()
  local spec = F.data.Specs["MAGE_FROST"]
  local w, s = NS.Build.Weights(spec, 59)
  lu.assertIs(w, spec.levelingWeights)
  lu.assertIs(s, spec.levelingScores)
  w, s = NS.Build.Weights(spec, 60)
  lu.assertIs(w, spec.weights)
  lu.assertIs(s, spec.scores)
  w, s = NS.Build.Weights(spec, nil)
  lu.assertIs(w, spec.weights)
  lu.assertIs(s, spec.scores)
  -- a level of 0 or below is unknown (the client can report 0): max band
  for _, level in ipairs({ 0, -1 }) do
    w, s = NS.Build.Weights(spec, level)
    lu.assertIs(w, spec.weights, level)
    lu.assertIs(s, spec.scores, level)
  end
  -- level 1 is a real level: leveling band
  lu.assertIs(NS.Build.Weights(spec, 1), spec.levelingWeights)
  -- a spec with no leveling band reads its one table at any level
  local plain = F.data.Specs["WARLOCK_AFFLICTION"]
  lu.assertIs(NS.Build.Weights(plain, 20), plain.weights)
  -- a leveling band without its own scores falls back to the spec's scores
  local half = { weights = { a = 1 }, scores = { a = 2 }, levelingWeights = { b = 1 } }
  local hw, hs = NS.Build.Weights(half, 30)
  lu.assertIs(hw, half.levelingWeights)
  lu.assertIs(hs, half.scores)
end

function TestBuild:test_profile_uses_player_level()
  local p59 = NS.Build.Profile("MAGE_FROST", nil, F.data, 59)
  lu.assertEquals(p59.weights.INT, 0.9)
  local p60 = NS.Build.Profile("MAGE_FROST", nil, F.data, 60)
  lu.assertEquals(p60.weights.INT, 0.3)
  lu.assertEquals(NS.Build.Profile("MAGE_FROST", nil, F.data).weights.INT, 0.3)
end

-- Level-`level` mage with 4 blue items that all carry SPELL_CRIT.
local function critMage(level)
  local slots = { "HEAD", "NECK", "SHOULDER", "BACK" }
  local equipped = {}
  for _, slot in ipairs(slots) do
    equipped[slot] = F.item({ slot = slot, stats = { INT = 10, SPELL_CRIT = 5 }, quality = 3, reqLevel = level - 2 })
  end
  return F.player({ level = level, equipped = equipped })
end

function TestBuild:test_detect_uses_band_scores()
  -- SPELL_CRIT is scored 0.5 at 60 but 0.1 below it
  lu.assertNil(NS.Build.Detect(critMage(60), "MAGE_FROST", F.data))
  local b = NS.Build.Detect(critMage(50), "MAGE_FROST", F.data)
  lu.assertEquals(b.stat, "SPELL_CRIT")
end
