local lu = require("luaunit")
local F = require("fixtures")

-- Task 19: off-spec evidence (design 5.4). A spec is backed when it is the
-- player's loot spec or talent spec, or when enough of their qualifying gear
-- (ns.Build.Qualifies: blue or better, within buildLevelWindow levels) is
-- built for it: SPEC fit >= minStatFit under its consensus profile or any
-- one of its guides' profiles (R43).
TestEvidence = {}

local function supports(player, specId, data)
  return NS.Evidence.Supports(player, specId, data or F.data)
end

-- Runs fn with some ns.Defaults overridden, restoring them even on failure.
local function withDefaults(overrides, fn)
  local saved = {}
  for k, v in pairs(overrides) do saved[k] = NS.Defaults[k]; NS.Defaults[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do NS.Defaults[k] = v end
  if not ok then error(err, 0) end
end

-- Holy (fixture) values HEALING, SPELL_DAMAGE, INT, MP5 and SPELL_CRIT;
-- Retribution and Protection value none of them. A healing piece
-- (HEALING 20 + INT 10) has Holy fit 1 and Retribution fit 0.
local SLOTS = { "NECK", "BACK", "WRIST", "WAIST", "FEET" }
local function healPiece(slot, extra)
  local item = F.item({ slot = slot, stats = { HEALING = 20, INT = 10 } })
  for k, v in pairs(extra or {}) do item[k] = v end
  return item
end

-- A Retribution paladin (loot spec and talents) wearing `n` healing pieces.
local function pal(n, overrides)
  local p = F.player({ guid = "p", name = "Pal", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    talentSpec = "PALADIN_RETRIBUTION", equipped = {} })
  for i = 1, n do p.equipped[SLOTS[i]] = healPiece(SLOTS[i]) end
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

function TestEvidence:test_loot_spec_and_talent_spec_are_backed()
  local p = pal(0, { lootSpec = "PALADIN_HOLY", talentSpec = "PALADIN_PROTECTION" })
  lu.assertTrue(supports(p, "PALADIN_HOLY"))
  lu.assertTrue(supports(p, "PALADIN_PROTECTION"))
  lu.assertFalse(supports(p, "PALADIN_RETRIBUTION"))
  -- with no talent spec only the loot spec is backed
  p.talentSpec = nil
  lu.assertTrue(supports(p, "PALADIN_HOLY"))
  lu.assertFalse(supports(p, "PALADIN_PROTECTION"))
end

function TestEvidence:test_four_good_fit_items_back_a_spec()
  -- The owner's example: no spell gear, no declaration -> Holy has no backing.
  lu.assertFalse(supports(pal(0), "PALADIN_HOLY"))
  lu.assertFalse(supports(pal(3), "PALADIN_HOLY"))
  lu.assertTrue(supports(pal(4), "PALADIN_HOLY"))
  lu.assertTrue(supports(pal(5), "PALADIN_HOLY"))
  -- the gear backs only the spec it is built for
  lu.assertFalse(supports(pal(5), "PALADIN_PROTECTION"))
end

function TestEvidence:test_spec_fit_not_class_fit()
  -- Holy loot spec, five healing pieces. The paladin CLASS values every stat
  -- on them (through Holy), but Retribution's own fit is 0: the evidence
  -- must tell the specs apart.
  local p = pal(5, { lootSpec = "PALADIN_HOLY" })
  p.talentSpec = nil
  lu.assertEquals(NS.Fit.ClassFit(p.equipped.NECK.stats, "PALADIN", F.data), 1)
  lu.assertFalse(supports(p, "PALADIN_RETRIBUTION"))
  lu.assertFalse(supports(p, "PALADIN_PROTECTION"))
end

function TestEvidence:test_any_guide_profile_counts()
  -- R43: an item counts when its spec fit reaches minStatFit under the
  -- consensus OR any one guide (more evidence, fewer accusations). One Holy
  -- guide values STR; the consensus and the other guide do not. Four STR
  -- pieces back Holy, wherever that guide sits in the list.
  local base = F.data.Specs.PALADIN_HOLY.scores
  local s = F.clone(base)
  s.STR = 1.0
  local p = pal(0)
  for i = 1, 4 do p.equipped[SLOTS[i]] = F.item({ slot = SLOTS[i], stats = { STR = 10 } }) end
  lu.assertEquals(NS.Fit.StatFit(p.equipped.NECK.stats, NS.Build.Profile("PALADIN_HOLY", nil, F.data), F.data), 0)
  lu.assertTrue(supports(p, "PALADIN_HOLY", F.setSources(F.clone(F.data), "PALADIN_HOLY", { base, s })))
  lu.assertTrue(supports(p, "PALADIN_HOLY", F.setSources(F.clone(F.data), "PALADIN_HOLY", { s, base })))
  -- control: no guide values STR -> no backing
  lu.assertFalse(supports(p, "PALADIN_HOLY"))
  -- each item on its own: two pieces fit only under the STR guide, two only
  -- under an AGI guide -> four items count
  local a = F.clone(base)
  a.AGI = 1.0
  p.equipped.WRIST = F.item({ slot = "WRIST", stats = { AGI = 10 } })
  p.equipped.WAIST = F.item({ slot = "WAIST", stats = { AGI = 10 } })
  lu.assertTrue(supports(p, "PALADIN_HOLY", F.setSources(F.clone(F.data), "PALADIN_HOLY", { s, a })))
  lu.assertFalse(supports(p, "PALADIN_HOLY", F.setSources(F.clone(F.data), "PALADIN_HOLY", { s, base })))
end

-- Hit and crit are worded one way on melee and caster gear, and a spell spec
-- values the plain line (generated data: HIT = SPELL_HIT, CRIT = SPELL_CRIT).
-- A line every kind of gear carries cannot tell a class's specs apart, so for
-- evidence it is left out of the item under a profile that weighs the spell key.
function TestEvidence:test_plain_hit_and_crit_are_no_evidence_for_a_spell_spec()
  local d = F.clone(F.data)
  local holy = d.Specs.PALADIN_HOLY
  holy.weights.CRIT, holy.weights.HIT = holy.weights.SPELL_CRIT, 14
  holy.weights.SPELL_HIT = 14
  d.Specs.PALADIN_HOLY.sourceWeights = { { name = "Only", weights = F.clone(holy.weights) } }
  local function wearing(stats)
    local p = pal(0)
    for i = 1, 4 do p.equipped[SLOTS[i]] = F.item({ slot = SLOTS[i], stats = stats }) end
    return p
  end
  -- the profile does value the plain lines
  lu.assertEquals(NS.Fit.StatFit({ STR = 10, CRIT = 2 }, holy, d), 28 / 38)
  -- melee crit and hit gear is not Holy gear
  lu.assertFalse(supports(wearing({ STR = 10, CRIT = 2 }), "PALADIN_HOLY", d))
  lu.assertFalse(supports(wearing({ STR = 10, HIT = 2 }), "PALADIN_HOLY", d))
  -- nothing else on the item: no fit, no evidence
  lu.assertFalse(supports(wearing({ CRIT = 2 }), "PALADIN_HOLY", d))
  -- healing gear with a crit line still is (crit counted against it would be 10 / 38)
  lu.assertTrue(supports(wearing({ HEALING = 20, CRIT = 2 }), "PALADIN_HOLY", d))
  -- a melee spec keeps its hit and crit: they are its own stats
  lu.assertTrue(supports(pal(0, { lootSpec = "PALADIN_HOLY", talentSpec = "PALADIN_HOLY",
    equipped = wearing({ STR = 5, CRIT = 2 }).equipped }), "PALADIN_RETRIBUTION", d))
end

function TestEvidence:test_consensus_profile_counts_too()
  -- The consensus is a reading of its own: guides that value only INT do
  -- not stop healing pieces (HEALING 20 + STR 5) from fitting it (consensus
  -- fit 10/15; every guide 0).
  local d = F.setSources(F.clone(F.data), "PALADIN_HOLY", { { INT = 0.6 }, { INT = 0.6 } })
  local p = pal(0)
  for i = 1, 4 do p.equipped[SLOTS[i]] = F.item({ slot = SLOTS[i], stats = { HEALING = 20, STR = 5 } }) end
  lu.assertTrue(supports(p, "PALADIN_HOLY", d))
  -- control: a STR-heavier piece fits nothing
  for i = 1, 4 do p.equipped[SLOTS[i]] = F.item({ slot = SLOTS[i], stats = { HEALING = 20, STR = 20 } }) end
  lu.assertFalse(supports(p, "PALADIN_HOLY", d))
end

function TestEvidence:test_one_qualifying_rule()
  -- Build.Detect and Evidence.Supports share one qualifying-item rule,
  -- Build.Qualifies: overriding it changes both. Five healing pieces give
  -- the Ret paladin a HEALING build and back Holy.
  local p = pal(5)
  lu.assertEquals(NS.Build.Detect(p, "PALADIN_RETRIBUTION", F.data).stat, "HEALING")
  lu.assertTrue(supports(p, "PALADIN_HOLY"))
  local real = NS.Build.Qualifies
  NS.Build.Qualifies = function() return false end
  local ok, err = pcall(function()
    lu.assertNil(NS.Build.Detect(p, "PALADIN_RETRIBUTION", F.data))
    lu.assertFalse(supports(p, "PALADIN_HOLY"))
  end)
  NS.Build.Qualifies = real
  if not ok then error(err, 0) end
end

function TestEvidence:test_fit_threshold_favours_the_player()
  -- HEALING 20 + STR 10: Holy fit 10/20 = 0.5 exactly (minStatFit) counts;
  -- a hair below, within tolerance, still counts; clearly below does not.
  local function with(str)
    local p = pal(3)
    p.equipped.FEET = F.item({ slot = "FEET", stats = { HEALING = 20, STR = str } })
    return p
  end
  lu.assertEquals(NS.Fit.StatFit({ HEALING = 20, STR = 10 }, NS.Build.Profile("PALADIN_HOLY", nil, F.data), F.data), 0.5)
  lu.assertTrue(supports(with(10), "PALADIN_HOLY"))
  lu.assertTrue(supports(with(10 + 4e-8), "PALADIN_HOLY"))   -- fit 0.5 - 1e-9
  lu.assertFalse(supports(with(10.1), "PALADIN_HOLY"))
end

function TestEvidence:test_only_qualifying_items_count()
  -- Same rule as build detection: quality >= buildMinQuality (3) and
  -- reqLevel >= level - buildLevelWindow (60 - 10 = 50).
  local function fourth(overrides)
    local p = pal(3)
    p.equipped.FEET = healPiece("FEET", overrides)
    return p
  end
  lu.assertTrue(supports(fourth({ quality = 3 }), "PALADIN_HOLY"))
  lu.assertTrue(supports(fourth({ quality = 4 }), "PALADIN_HOLY"))
  lu.assertFalse(supports(fourth({ quality = 2 }), "PALADIN_HOLY"))     -- a leveling green
  lu.assertTrue(supports(fourth({ reqLevel = 50 }), "PALADIN_HOLY"))
  lu.assertFalse(supports(fourth({ reqLevel = 49 }), "PALADIN_HOLY"))   -- too old
  -- no quality, or no required level: like build detection, it does not
  -- qualify
  local noQuality = fourth()
  noQuality.equipped.FEET.quality = nil
  lu.assertFalse(supports(noQuality, "PALADIN_HOLY"))
  local noLevel = fourth()
  noLevel.equipped.FEET.reqLevel = nil
  lu.assertFalse(supports(noLevel, "PALADIN_HOLY"))
  -- a lower-level player: the window moves with the level
  local low = fourth({ reqLevel = 40 })
  low.level = 50
  for _, item in pairs(low.equipped) do item.reqLevel = 40 end
  lu.assertTrue(supports(low, "PALADIN_HOLY"))
end

function TestEvidence:test_items_without_a_fit_do_not_count()
  -- Base armor and weapon DPS are intrinsic: no fit, no evidence.
  local p = pal(3)
  p.equipped.FEET = F.item({ slot = "FEET", stats = { ARMOR = 500 } })
  p.equipped.MAINHAND = F.item({ slot = "WEAPON_2H", stats = { WEAPON_DPS = 50 } })
  p.equipped.HEAD = F.item({ slot = "HEAD", stats = {} })
  lu.assertFalse(supports(p, "PALADIN_HOLY"))
end

function TestEvidence:test_thresholds_read_at_call_time()
  withDefaults({ buildMinItems = 3 }, function()
    lu.assertTrue(supports(pal(3), "PALADIN_HOLY"))
    lu.assertFalse(supports(pal(2), "PALADIN_HOLY"))
  end)
  withDefaults({ minStatFit = 1.01 }, function()
    lu.assertFalse(supports(pal(5), "PALADIN_HOLY"))
  end)
  withDefaults({ buildMinQuality = 4 }, function()
    lu.assertFalse(supports(pal(5), "PALADIN_HOLY"))
  end)
  withDefaults({ buildLevelWindow = 0 }, function()
    local p = pal(4)
    p.equipped.NECK.reqLevel = 59
    lu.assertFalse(supports(p, "PALADIN_HOLY"))
  end)
  -- control: the defaults are back
  lu.assertTrue(supports(pal(4), "PALADIN_HOLY"))
end

function TestEvidence:test_missing_inputs_back_nothing()
  -- No spec id is never "the loot spec", even for a player without one.
  local bare = F.player({ guid = "b", name = "Bare", class = "PALADIN" })
  bare.lootSpec, bare.talentSpec = nil, nil
  lu.assertFalse(supports(bare, nil))
  -- a spec missing from the data, no equipped table
  local p = pal(0)
  p.equipped = nil
  lu.assertFalse(supports(p, "PALADIN_HOLY"))
  lu.assertFalse(supports(pal(5), "PALADIN_NOPE"))
end

-- Pawn Forever bands: gear counts as built for a spec by the band of the
-- player's level. Fixture Frost levels on INT/haste, not on spell damage.
function TestEvidence:test_built_for_reads_the_players_band()
  local function mage(level)
    local equipped = {}
    for _, slot in ipairs({ "HEAD", "NECK", "SHOULDER", "BACK" }) do
      equipped[slot] = F.item({ slot = slot, stats = { HASTE = 10 }, quality = 3, reqLevel = level })
    end
    return F.player({ level = level, class = "MAGE", lootSpec = "MAGE_FROST", equipped = equipped })
  end
  -- haste is valued only below 60: Frost is backed at 59 (as a non-loot spec
  -- by gear) and not at 60
  local function viaGear(level)
    local p = mage(level)
    p.lootSpec = "SOMETHING_ELSE"
    return supports(p, "MAGE_FROST")
  end
  lu.assertTrue(viaGear(59))
  lu.assertFalse(viaGear(60))
end
