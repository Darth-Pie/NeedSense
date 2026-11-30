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
