local lu = require("luaunit")
local F = require("fixtures")
local Oracle = require("core.everyspec_oracle")

-- Design 6.1: rules 1 and 3 under every spec of the roller's class. Every
-- hand-built case first shows, on the oracle's per-assignment results, that
-- the fixture has the shape it is named for; then that EverySpec.Judge gives
-- the oracle's answer. The numbers carry their worked checks (observation
-- 475): gains come from `worn`, which scales the item's stats, so every spec
-- weighing at least one of them gains the same percentage.
TestEverySpec = {}

local CTX = { time = 1000, instance = "Test Keep" }

function TestEverySpec:setUp()
  self.evaluate = NS.Rank.Evaluate
end

function TestEverySpec:tearDown()
  NS.Rank.Evaluate = self.evaluate
end

-- An equipped item carrying `stats` scaled so that a spec weighing any of them
-- (uncapped) gains exactly `gain` percent from an item with `stats`:
-- value is linear in the amounts, so new / old = 1 + gain / 100.
local function worn(slot, stats, gain)
  local s = {}
  for k, v in pairs(stats) do s[k] = v / (1 + gain / 100) end
  return F.item({ slot = slot, name = "Old " .. slot, stats = s })
end

local function oracle(data) return Oracle(NS, data or F.data) end

local function judge(item, players, guid, data)
  return NS.EverySpec.Judge(item, players, guid, data or F.data, CTX)
end

-- How many of the oracle's assignments give `key` ("rule1" / "rule3").
local function count(o, key)
  local n = 0
  for _, r in ipairs(o.results) do
    if r[key] then n = n + 1 end
  end
  return n
end

-- The judge gives the oracle's answer on both rules; returns its result.
local function agrees(o, item, players, guid, data)
  local j = judge(item, players, guid, data)
  lu.assertEquals(j.rule1 ~= nil, o.rule1, "rule 1 against the oracle")
  lu.assertEquals(j.rule3 ~= nil, o.rule3, "rule 3 against the oracle")
  return j
end

local function consensus(player, item, specId, data)
  return NS.Rank.GainRange(Oracle(NS, data or F.data).as(player, specId), item, specId, nil, data or F.data, true).consensus
end

function TestEverySpec:test_specs_of_and_as()
  lu.assertEquals(NS.EverySpec.SpecsOf("PRIEST", F.data), { "PRIEST_DISCIPLINE", "PRIEST_HOLY", "PRIEST_SHADOW" })
  lu.assertEquals(NS.EverySpec.SpecsOf("MAGE", F.data), { "MAGE_FROST" })
  lu.assertEquals(NS.EverySpec.SpecsOf("NOBODY", F.data), {})
  local p = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_HOLY", lootSpecSource = "declared",
    talentSpec = nil, roleUnclear = true, candidateSpecs = { "PRIEST_HOLY", "PRIEST_SHADOW" }, level = 58 })
  local c = NS.EverySpec.As(p, "PRIEST_SHADOW")
  lu.assertEquals(c.lootSpec, "PRIEST_SHADOW")
  lu.assertEquals(c.talentSpec, "PRIEST_SHADOW")
  lu.assertEquals(c.lootSpecSource, "talents")
  lu.assertIs(c.roleUnclear, false)
  lu.assertEquals(c.candidateSpecs, { "PRIEST_SHADOW" })
  lu.assertEquals(c.guid, "p")
  lu.assertEquals(c.name, "Priest")
  lu.assertEquals(c.level, 58)
  lu.assertIs(c.equipped, p.equipped)
  -- the snapshot is not changed
  lu.assertEquals(p.lootSpec, "PRIEST_HOLY")
  lu.assertEquals(p.lootSpecSource, "declared")
  lu.assertIs(p.roleUnclear, true)
end

-- Shortcut step 1: refusals that hold under every assignment. Cloth robe
-- SPELL_DAMAGE 100; warlock roller +2, mage +25: an offense when complete
-- (2 < 5, 25 >= 15, gap 23 > 5; Frost's sources differ only on SPELL_CRIT).
function TestEverySpec:test_refusals_hold_under_every_assignment()
  local robe = F.item({ name = "Robe", link = "[Robe]", slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local function group()
    return {
      F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
        equipped = { CHEST = worn("CHEST", robe.stats, 2) } }),
      F.player({ guid = "m", name = "Mage", equipped = { CHEST = worn("CHEST", robe.stats, 25) } }),
    }
  end
  local players = group()
  local o = oracle().judge(robe, players, "w", CTX)
  lu.assertTrue(o.rule1)
  lu.assertNotNil(agrees(o, robe, players, "w").rule1)
  -- a roller who is not in the group, or cannot use the item
  lu.assertEquals(judge(robe, players, "nobody"), {})
  local plate = F.item({ slot = "CHEST", armorType = "PLATE", stats = { SPELL_DAMAGE = 100 } })
  lu.assertFalse(oracle().judge(plate, players, "w", CTX).rule1)
  lu.assertEquals(judge(plate, players, "w"), {})
  -- a user not inspected (the roller, or another)
  for _, guid in ipairs({ "w", "m" }) do
    local g = group()
    for _, p in ipairs(g) do
      if p.guid == guid then p.inspected = false end
    end
    lu.assertFalse(oracle().judge(robe, g, "w", CTX).rule1)
    lu.assertEquals(judge(robe, g, "w"), {})
  end
  -- an effect NeedSense cannot score
  local odd = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, unscoredEffect = true })
  lu.assertFalse(oracle().judge(odd, players, "w", CTX).rule1)
  lu.assertEquals(judge(odd, players, "w"), {})
end

-- R16: a tier-2 roller is judged at 0 against a tier-1 best other.
-- Leather cap AGI 100. Shaman (mail primary at 60): leather is tier 2.
--   Enhancement AGI .6: new 60, old 76.92 x .6 = 46.15 -> +30 (real, tier 2:
--   dropped under the druid's tier-1 entry).
--   Restoration weighs no AGI: 0 against 0 -> worthless current, +0.
-- Druid (leather primary): Bear AGI .5, Cat AGI .6, old AGI 80 -> +25 under
-- both, real, tier 1.
-- Every assignment (2 x 2): the druid is the first other and R16 puts the
-- roller at 0: (A) 0 < 5; (B) 25 >= 15; (C) 25 - 0 = 25 > 5; ranges: the
-- druid's sources differ only on DEFENSE / HIT, which the cap lacks, so
-- gainLow = 25 > 0 + 5. As Enhancement R16 decides: +30 would fail (A).
function TestEverySpec:test_tier2_roller_against_tier1_best()
  local cap = F.item({ name = "Hide Cap", link = "[Hide Cap]", slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = worn("HEAD", cap.stats, 30) } })
  local druid = F.player({ guid = "d", name = "Druid", class = "DRUID", lootSpec = "DRUID_FERAL_DPS",
    equipped = { HEAD = worn("HEAD", cap.stats, 25) } })
  local players = { sham, druid }
  local o = oracle().judge(cap, players, "s", CTX)
  -- shape: 4 assignments, every one an offense against the druid's tier-1
  -- entry, and the Enhancement reading's raw gain is +30
  lu.assertEquals(NS.Eligibility.Tier(sham, cap, F.data), 2)
  lu.assertAlmostEquals(consensus(sham, cap, "SHAMAN_ENHANCEMENT").gainPct, 30, 1e-6)
  lu.assertEquals(#o.results, 4)
  lu.assertEquals(count(o, "rule1"), 4)
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.firstOther.player.name, "Druid")
    lu.assertEquals(r.firstOther.tier, 1)
  end
  local j = agrees(o, cap, players, "s")
  local off = j.rule1
  lu.assertEquals(off.type, "BIGGER_UPGRADE")
  lu.assertEquals(off.why, "armor")
  lu.assertEquals(off.specSource, "every")
  lu.assertIs(off.won, false)
  lu.assertEquals(off.itemName, "Hide Cap")
  lu.assertEquals(off.itemLink, "[Hide Cap]")
  lu.assertEquals(off.time, 1000)
  lu.assertEquals(off.instance, "Test Keep")
  lu.assertEquals(off.best.name, "Druid")
  lu.assertEquals(off.best.class, "DRUID")
  lu.assertAlmostEquals(off.best.gainPct, 25, 1e-6)
  lu.assertEquals(off.best.emptySlot, false)
  -- rule 1 judged the roller at 0 under both specs
  lu.assertEquals(off.rollerGain, 0)
  lu.assertNil(j.rule3)
end

-- R51: a tier-1 roller is never flagged over a tier-2 best other.
-- Cloth hood AGI 100 + SPELL_DAMAGE 100.
--   Mage (cloth primary, tier 1): SD 1.0 -> 100 against 106.38 -> -6, not
--   real; class fit 100 / 200 = 0.5 is acceptable, so its value is -6.
--   Hunter (cloth is tier 2): AGI .6 -> 60 against 31.25 -> +92, spec fit 0.5,
--   real. Nothing tier-1 is real, so the hunter is listed: the first other.
-- Without R51: (A) -6 < 5, (B) 92 >= 15, (C) 98 > 5 would be an offense.
function TestEverySpec:test_tier1_roller_against_tier2_best()
  local hood = F.item({ name = "Hood", link = "[Hood]", slot = "HEAD", armorType = "CLOTH",
    stats = { AGI = 100, SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = { HEAD = worn("HEAD", hood.stats, -6) } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = worn("HEAD", hood.stats, 92) } })
  local players = { mage, hunter }
  local o = oracle().judge(hood, players, "m", CTX)
  lu.assertEquals(NS.Eligibility.Tier(mage, hood, F.data), 1)
  lu.assertEquals(#o.results, 1)
  lu.assertEquals(o.results[1].firstOther.player.name, "Hunt")
  lu.assertEquals(o.results[1].firstOther.tier, 2)
  lu.assertAlmostEquals(o.results[1].firstOther.gainPct, 92, 1e-6)
  lu.assertEquals(count(o, "rule1"), 0)
  local j = agrees(o, hood, players, "m")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- Cloth circlet AGI 50 + INT 50.
--   Priest (tier 1): old AGI 40 + INT 40, so +25 under every spec (Holy INT
--   .4, Shadow .3, Discipline .7, none weighs AGI); spec fit 50 / 100 = 0.5:
--   real, tier 1 in every assignment.
--   Hunter (cloth is tier 2): AGI .6, old AGI 25 + INT 25 -> +100, real.
-- The priest's tier-1 real entry drops the hunter's tier-2 one from both lists
-- in all 3 assignments: the roll is exempt, never an offense.
function TestEverySpec:test_tier2_other_hidden_by_rollers_tier1_entry()
  local circlet = F.item({ name = "Circlet", slot = "HEAD", armorType = "CLOTH", stats = { AGI = 50, INT = 50 } })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { HEAD = worn("HEAD", circlet.stats, 25) } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = worn("HEAD", circlet.stats, 100) } })
  local players = { priest, hunter }
  local O = oracle()
  local o = O.judge(circlet, players, "p", CTX)
  -- shape: the hunter has a real entry alone, yet no assignment lists him
  local alone = NS.Rank.Evaluate(circlet, { O.as(hunter, "HUNTER_MARKSMANSHIP") }, F.data)
  lu.assertEquals(#alone.bySpec, 1)
  lu.assertEquals(alone.bySpec[1].tier, 2)
  lu.assertEquals(#o.results, 3)
  for _, r in ipairs(o.results) do
    lu.assertNil(r.firstOther)
    lu.assertTrue(NS.Reputation.IsExempt("p", r.verdict))
  end
  local j = agrees(o, circlet, players, "p")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- Shield STR 10 + INT 10 + STA 10.
--   Shaman roller: old = shield / 1.02 -> +2 under Enhancement (STR) and
--   Restoration (INT); class fit 1 (STA weighed by no shaman spec: neutral).
--   Paladin: old = shield / 1.25 -> +25 under Protection (STR, STA), Retribution
--   (STR) and Holy (INT); spec fits 0.67, 0.5, 0.5: real, tier 1.
--   Warrior: a two-hander in the main hand, so the shield is incomparable
--   under both specs: no entry ever.
-- All 2 x 3 x 2 = 12 assignments: the paladin is the first other, (A) 2 < 5,
-- (B) 25 >= 15, (C) 23 > 5; the disputed stats (HIT, SPELL_CRIT, DEFENSE, MP5,
-- Retribution's STR scaling) leave every range at the consensus.
local function shieldGroup(palGain)
  local shield = F.item({ name = "Bulwark", link = "[Bulwark]", slot = "SHIELD", stats = { STR = 10, INT = 10, STA = 10 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { OFFHAND = worn("SHIELD", shield.stats, 2) } })
  local pal = F.player({ guid = "pal", name = "Pala", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    equipped = { OFFHAND = worn("SHIELD", shield.stats, palGain) } })
  local war = F.player({ guid = "war", name = "Warr", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { MAINHAND = F.item({ name = "Old 2H", slot = "WEAPON_2H", weaponType = "SWORD_2H", stats = { STR = 30 } }) } })
  return shield, sham, pal, war
end

function TestEverySpec:test_player_with_no_comparable_spec()
  local shield, sham, pal, war = shieldGroup(25)
  local players = { sham, pal, war }
  local o = oracle().judge(shield, players, "s", CTX)
  -- shape: the warrior is incomparable under both specs and never listed; the
  -- roll is an offense in all 12 assignments
  for _, t in ipairs({ "WARRIOR_FURY", "WARRIOR_PROTECTION" }) do
    lu.assertEquals(consensus(war, shield, t).incomparable, "TWO_HANDER")
  end
  lu.assertEquals(#o.results, 12)
  lu.assertEquals(count(o, "rule1"), 12)
  for _, r in ipairs(o.results) do
    for _, e in ipairs(r.verdict.bySpec) do lu.assertNotEquals(e.player.guid, "war") end
    for _, e in ipairs(r.verdict.byBuild) do lu.assertNotEquals(e.player.guid, "war") end
  end
  local j = agrees(o, shield, players, "s")
  lu.assertNotNil(j.rule1)
  lu.assertEquals(j.rule1.best.name, "Pala")
  lu.assertNil(j.rule3)
end

-- The contrasting case (R28): the same shield +2 for the paladin too, so it
-- is no real upgrade for anyone. Without the warrior every assignment is a
-- rule-3 offense (the roller's scan: +2 under class fit, not real, no empty
-- slot, no source real; the paladin's: +2 under each spec). The warrior's
-- incomparable readings block rule 3 in every assignment, though both lists
-- are empty there.
function TestEverySpec:test_player_with_no_comparable_spec_blocks_rule3()
  local shield, sham, pal, war = shieldGroup(2)
  local O = oracle()
  local without = O.judge(shield, { sham, pal }, "s", CTX)
  lu.assertEquals(#without.results, 6)
  lu.assertEquals(count(without, "rule3"), 6)
  local o = O.judge(shield, { sham, pal, war }, "s", CTX)
  lu.assertEquals(#o.results, 12)
  lu.assertEquals(count(o, "rule3"), 0)
  for _, r in ipairs(o.results) do
    lu.assertEquals(#r.verdict.bySpec, 0)
    lu.assertEquals(#r.verdict.byBuild, 0)
  end
  lu.assertNotNil(agrees(without, shield, { sham, pal }, "s").rule3)
  local j = agrees(o, shield, { sham, pal, war }, "s")
  lu.assertNil(j.rule3)
  lu.assertNil(j.rule1)
end

-- Cloth cowl INT 30 + SPELL_DAMAGE 30.
--   Mage roller: old = cowl / 1.02 -> +2 (INT .3, SD 1.0), class fit 1.
--   Priest: nothing on the head: an empty slot under every spec. Spec fits:
--   Holy 30 / 60 = 0.5 (INT; SD .2 is below .25), Shadow 1, Discipline 0.5:
--   real (math.huge), tier 1.
-- All 3 assignments: (A) 2 < 5, (B) huge >= 15, (C) huge - 2 > 5; every
-- source reads the empty slot too, so gainLow is huge.
function TestEverySpec:test_empty_slot_best_other()
  local cowl = F.item({ name = "Cowl", slot = "HEAD", armorType = "CLOTH", stats = { INT = 30, SPELL_DAMAGE = 30 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = { HEAD = worn("HEAD", cowl.stats, 2) } })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_HOLY" })
  local players = { mage, priest }
  local o = oracle().judge(cowl, players, "m", CTX)
  lu.assertEquals(#o.results, 3)
  lu.assertEquals(count(o, "rule1"), 3)
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.firstOther.player.name, "Priest")
    lu.assertTrue(r.firstOther.emptySlot)
  end
  local j = agrees(o, cowl, players, "m")
  lu.assertEquals(j.rule1.best.name, "Priest")
  lu.assertTrue(j.rule1.best.emptySlot)
  lu.assertNil(j.rule1.best.gainPct)
  lu.assertAlmostEquals(j.rule1.rollerGain, 2, 1e-6)
  lu.assertNil(j.rule3)
end

-- R49 (rule 3's fail-safe): pendant SPELL_DAMAGE 100 + AGI 5.
--   Rogue roller, nothing on the neck: an empty slot. Combat weighs AGI, not
--   SD: spec fit 5 / 105 is poor, so no entry; class fit is poor too, so the
--   reading's value is 0 (not real). The slot holds nothing and the item
--   carries AGI, which the class values: R49 blocks rule 3.
--   Priest: old = pendant / 1.02 -> +2 under Shadow (SD 1.0) and Holy (SD .2,
--   spec fit 0, not real); Discipline weighs neither: worthless, +0.
-- Every assignment (3) has both lists empty, so only R49 stops rule 3.
-- Contrast: the rogue wearing pendant / 1.02 (+2, class fit poor -> value 0,
-- nothing empty or worthless) is a rule-3 offense in every assignment.
function TestEverySpec:test_roller_empty_slot_r49()
  local pendant = F.item({ name = "Pendant", slot = "NECK", stats = { SPELL_DAMAGE = 100, AGI = 5 } })
  local rogue = F.player({ guid = "r", name = "Rogue", class = "ROGUE", lootSpec = "ROGUE_COMBAT" })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_SHADOW",
    equipped = { NECK = worn("NECK", pendant.stats, 2) } })
  local players = { rogue, priest }
  local O = oracle()
  local o = O.judge(pendant, players, "r", CTX)
  lu.assertTrue(consensus(rogue, pendant, "ROGUE_COMBAT").emptySlot)
  lu.assertEquals(#o.results, 3)
  for _, r in ipairs(o.results) do
    lu.assertEquals(#r.verdict.bySpec, 0)
    lu.assertEquals(#r.verdict.byBuild, 0)
  end
  lu.assertEquals(count(o, "rule3"), 0)
  local j = agrees(o, pendant, players, "r")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
  -- contrast: a worn pendant
  local wearing = F.player({ guid = "r", name = "Rogue", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { NECK = worn("NECK", pendant.stats, 2) } })
  local o2 = O.judge(pendant, { wearing, priest }, "r", CTX)
  lu.assertEquals(count(o2, "rule3"), 3)
  local j2 = agrees(o2, pendant, { wearing, priest }, "r")
  lu.assertEquals(j2.rule3.type, "NEED_ON_GREED")
  lu.assertEquals(j2.rule3.specSource, "every")
  lu.assertIs(j2.rule3.won, false)
  lu.assertNil(j2.rule3.best)
  lu.assertNil(j2.rule3.why)
  lu.assertAlmostEquals(j2.rule3.rollerGain, 2, 1e-6)
end

-- R53: a weapon one spec of the roller's class cannot measure. The fixture
-- weighs WEAPON_DPS for Combat only, so this copy of the data gives Fury
-- (consensus and both sources) a WEAPON_DPS weight of 0.8; Protection has none.
-- Greatsword STR 20 + WEAPON_DPS 40.
--   Warrior roller: old = sword / 1.02 -> +2 under Fury (STR 1.0, WEAPON_DPS
--   .8) and Protection (STR .5).
--   Second warrior: old = sword / 1.25 -> +25 under both, spec fit 1 (weapon
--   DPS is intrinsic), real, tier 1.
-- Roller as Fury: (A) 2 < 5, (B) 25 >= 15, (C) 23 > 5 -> offense. Roller as
-- Protection: R53 -> none. Mixed, so no offense under every spec.
function TestEverySpec:test_unmeasurable_weapon()
  local data = F.clone(F.data)
  local fury = data.Specs.WARRIOR_FURY
  fury.scores.WEAPON_DPS, fury.weights.WEAPON_DPS = 0.8, 0.8
  for _, source in ipairs(fury.sourceWeights) do source.weights.WEAPON_DPS = 0.8 end
  local sword = F.item({ name = "Greatsword", slot = "WEAPON_2H", weaponType = "SWORD_2H", stats = { STR = 20, WEAPON_DPS = 40 } })
  local war = F.player({ guid = "w", name = "Warr", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { MAINHAND = worn("WEAPON_2H", sword.stats, 2) } })
  local brute = F.player({ guid = "b", name = "Brute", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION",
    equipped = { MAINHAND = worn("WEAPON_2H", sword.stats, 25) } })
  local players = { war, brute }
  local o = oracle(data).judge(sword, players, "w", CTX)
  lu.assertFalse(NS.Reputation.UnmeasuredWeapon(sword, "WARRIOR_FURY", data))
  lu.assertTrue(NS.Reputation.UnmeasuredWeapon(sword, "WARRIOR_PROTECTION", data))
  lu.assertEquals(#o.results, 4)
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.rule1 ~= nil, r.roller.lootSpec == "WARRIOR_FURY")
  end
  local j = agrees(o, sword, players, "w", data)
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- Rule 1 under some specs only. Cloth robe SPELL_DAMAGE 100.
--   Warlock roller: old = robe / 1.02 -> +2.
--   Priest: old = robe / 1.25. Shadow (SD 1.0): +25, real. Holy (SD .2,
--   score below .25): +25 raw but spec fit 0, not real. Discipline weighs no
--   SD: worthless, +0.
-- Priest as Shadow: (A) 2 < 5, (B) 25 >= 15, (C) 23 > 5 -> offense. As Holy or
-- Discipline nobody else is listed -> none. Rule 3: Shadow's real reading
-- blocks it in every assignment.
function TestEverySpec:test_rule1_under_some_specs_only()
  local robe = F.item({ name = "Robe", slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = worn("CHEST", robe.stats, 2) } })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_SHADOW",
    equipped = { CHEST = worn("CHEST", robe.stats, 25) } })
  local players = { lock, priest }
  local O = oracle()
  local o = O.judge(robe, players, "w", CTX)
  lu.assertEquals(#o.results, 3)
  lu.assertTrue(O.mixed(o, "rule1"))
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.rule1 ~= nil, r.copies[2].lootSpec == "PRIEST_SHADOW")
  end
  local j = agrees(o, robe, players, "w")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- Rule 3 under some specs only. Amulet HEALING 50 (HEALING's budget is 0.5,
-- so a score of 1.0 is a weight of 0.5).
--   Shaman roller, old HEALING 40 + AGI 10. Restoration: 25 against 20 -> +25,
--   real: the list is not empty. Enhancement weighs no HEALING: 0 against
--   AGI .6 x 10 = 6 -> -100, not real, the old amulet is not worthless (no
--   R49), and Restoration is not backed (one item): rule 3 holds as
--   Enhancement.
--   Mage, old INT 20: 0 against 6 -> -100, class fit 0, not real: no block.
function TestEverySpec:test_rule3_under_some_specs_only()
  local amulet = F.item({ name = "Amulet", slot = "NECK", stats = { HEALING = 50 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { HEALING = 40, AGI = 10 } }) } })
  local mage = F.player({ guid = "m", name = "Mage",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { INT = 20 } }) } })
  local players = { sham, mage }
  local O = oracle()
  local o = O.judge(amulet, players, "s", CTX)
  lu.assertEquals(#o.results, 2)
  lu.assertTrue(O.mixed(o, "rule3"))
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.rule3 ~= nil, r.roller.lootSpec == "SHAMAN_ENHANCEMENT")
  end
  local j = agrees(o, amulet, players, "s")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- The build reading under every spec (R25b; test_build_reading_protects_roller
-- in test_reputation.lua, with a priest roller). Robe SPELL_DAMAGE 100 + SPI 50;
-- no fixture spec scores SPI.
--   Priest roller, old robe SD 100/1.02 + SPI s, s = 150/1.18 - 100/1.02 =
--   29.08. Spec readings: Shadow (SD 1.0) 100 against 98.04 -> +2; Holy (SD
--   .2) 20 against 19.61 -> +2; Discipline weighs neither: worthless, +0.
--   With three more worn pieces carrying SPI (four qualifying items), every
--   priest spec detects an SPI build (share 1, weight 1). Build readings:
--   Shadow 150 against 127.12 -> +18; Holy 70 against 47.69 -> +46.8;
--   Discipline 50 against 29.08 -> +72: each fails (A), so no offense under
--   any spec, though the spec reading alone (+2 or +0 against the warlock's
--   +22, the first other in both lists) would give one under every spec.
--   Warlock: old SD 100/1.22 -> +22 (no SPI, no build).
-- Control: the same roller with no SPI anywhere is an offense under every spec.
function TestEverySpec:test_build_reading_protects_roller_under_every_spec()
  local robe = F.item({ name = "Robe", slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 } })
  local s = 150 / 1.18 - 100 / 1.02
  local function priest(withBuild)
    local p = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_SHADOW", equipped = {
      CHEST = F.item({ slot = "CHEST", name = "Old CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = withBuild and s or nil } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
        p.equipped[slot] = F.item({ slot = slot, name = "Old " .. slot, stats = { SPI = 10 } })
      end
    end
    return p
  end
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = worn("CHEST", { SPELL_DAMAGE = 100 }, 22) } })
  local O = oracle()
  -- control: no build, an offense under all three priest specs
  local plain = { priest(false), lock }
  local o0 = O.judge(robe, plain, "p", CTX)
  lu.assertEquals(count(o0, "rule1"), 3)
  lu.assertNotNil(agrees(o0, robe, plain, "p").rule1)
  -- with the build: the spec reading passes in every assignment, the build
  -- reading fails in every one
  local players = { priest(true), lock }
  local o = O.judge(robe, players, "p", CTX)
  lu.assertEquals(#o.results, 3)
  lu.assertEquals(count(o, "rule1"), 0)
  for _, r in ipairs(o.results) do
    lu.assertEquals(NS.Build.Detect(r.roller, r.roller.lootSpec, F.data).stat, "SPI")
    lu.assertEquals(r.firstOther.player.name, "Lock")
    local margin = NS.Rank.ConsensusMargin(r.verdict.bySpec, F.data)
    lu.assertNotNil(NS.Reputation.Rule1Reading(r.roller, robe, F.data, nil, r.firstOther, false, margin))
  end
  local j = agrees(o, robe, players, "p")
  lu.assertNil(j.rule1)
  lu.assertNil(j.rule3)
end

-- Evidence bounds. Torc INT 40 (no empty slot anywhere).
--   Shaman roller, old torc SPELL_CRIT 0.1 + AGI 5 + INT x, x = (16/1.02 -
--   0.42) / 0.4. Restoration: INT .4, SPELL_CRIT weights 4.2 (consensus),
--   7 and 1.4 (its two sources disagree on it): old 15.69, 15.97, 15.41
--   against new 16 -> +2 (consensus), +0.21, +3.85 (the range's high).
--   Enhancement weighs no INT: 0 against AGI .6 x 5 = 3 -> -100.
--   Priest Aria, old INT 25 + HEALING 4 (weights: Holy .5, Discipline .1):
--   Shadow 12 against 7.5 -> +60; Holy 16 against 12 -> +33.33; Discipline 28
--   against 17.9 -> +56.42. All real, tier 1.
--   Paladin Bryn, old INT 40/1.4: Holy (INT .6) -> +40, real; Protection and
--   Retribution weigh no INT: worthless, +0.
-- Apart from the roller's SPELL_CRIT, the disputed stats (MP5, SPELL_CRIT,
-- HIT, DEFENSE) are in no item, so every other range is its consensus.
-- 2 x 3 x 3 = 18 assignments, each an offense: the first other is Aria (+60,
-- +56.42, or +33.33 when Bryn is not Holy) or Bryn (+40, over Aria's +33.33):
-- at least 33.33 >= 15; the roller's +2 / -100 and highs +3.85 / -100 are
-- below 5 and more than 5 under 33.33. Least favourable: Aria at +33.33.
-- Highest value judged for the roller: the high, +3.85.
function TestEverySpec:test_evidence_bounds()
  local torc = F.item({ name = "Torc", slot = "NECK", stats = { INT = 40 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK",
      stats = { INT = (16 / 1.02 - 0.42) / 0.4, AGI = 5, SPELL_CRIT = 0.1 } }) } })
  local aria = F.player({ guid = "a", name = "Aria", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { INT = 25, HEALING = 4 } }) } })
  local bryn = F.player({ guid = "b", name = "Bryn", class = "PALADIN", lootSpec = "PALADIN_HOLY",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { INT = 40 / 1.4 } }) } })
  local players = { sham, aria, bryn }
  local o = oracle().judge(torc, players, "s", CTX)
  lu.assertEquals(#o.results, 18)
  lu.assertEquals(count(o, "rule1"), 18)
  local names, lowest, lowestName, highest, highAbove = {}, nil, nil, nil, false
  local tier2 = NS.Eligibility.Tier(sham, torc, F.data) == 2
  for _, r in ipairs(o.results) do
    local e = r.firstOther
    lu.assertFalse(e.emptySlot)
    names[e.player.name] = true
    if lowest == nil or e.gainPct < lowest then lowest, lowestName = e.gainPct, e.player.name end
    local margin = NS.Rank.ConsensusMargin(r.verdict.bySpec, F.data)
    local rd = NS.Reputation.Rule1Reading(r.roller, torc, F.data, nil, e, tier2, margin)
    local v = math.max(rd.rollerValue, rd.rollerHigh or rd.rollerValue)
    if highest == nil or v > highest then highest = v end
    if rd.rollerHigh > rd.rollerValue + 1 then highAbove = true end
  end
  -- shape: the first other changes with the assignment, and the range's high
  -- is above the consensus value somewhere
  lu.assertTrue(names.Aria and names.Bryn)
  lu.assertTrue(highAbove)
  lu.assertAlmostEquals(lowest, 100 / 3, 1e-6)
  lu.assertEquals(lowestName, "Aria")
  lu.assertAlmostEquals(highest, 16 / (16 / 1.02 - 0.42 + 0.14) * 100 - 100, 1e-6)
  local j = agrees(o, torc, players, "s")
  lu.assertAlmostEquals(j.rule1.best.gainPct, lowest, 1e-9)
  lu.assertEquals(j.rule1.best.name, lowestName)
  lu.assertEquals(j.rule1.best.class, "PRIEST")
  lu.assertEquals(j.rule1.best.specId, "PRIEST_HOLY")
  lu.assertAlmostEquals(j.rule1.rollerGain, highest, 1e-9)
  lu.assertNil(j.rule1.why)
end

-- 300 seeded groups of 2 to 5 players, every user tried as roller: the judge
-- gives the oracle's answer on both rules, and the oracle's evidence on every
-- offense. The generator (not these floors) is tuned until the run holds at
-- least 10 rule-1 offenses, 10 rule-3 offenses and 10 mixed cases.
function TestEverySpec:test_judge_equals_oracle_on_generated_groups()
  local O = oracle()
  local groups = O.groups(20261206, 300, F.data, { minPlayers = 2, maxPlayers = 5 })
  local res = O.compare(groups, function(item, players, guid, ctx)
    return NS.EverySpec.Judge(item, players, guid, F.data, ctx)
  end, CTX)
  print(("  everyspec (fixtures): %d cases, rule 1 %d, rule 3 %d, mixed %d, mismatches %d"):format(
    res.cases, res.rule1, res.rule3, res.mixed, #res.mismatches))
  lu.assertEquals(res.mismatches, {})
  lu.assertTrue(res.rule1 >= 10, res.rule1 .. " rule-1 offenses")
  lu.assertTrue(res.rule3 >= 10, res.rule3 .. " rule-3 offenses")
  lu.assertTrue(res.mixed >= 10, res.mixed .. " mixed cases")
end

-- Acceptance 4: no Rank.Evaluate per assignment. 40 users of a neck piece
-- (anyone can wear it): at most one one-player evaluation per spec per user.
function TestEverySpec:test_raid_cost()
  local classes = { "MAGE", "WARLOCK", "PRIEST", "HUNTER", "SHAMAN", "DRUID", "ROGUE", "WARRIOR", "PALADIN" }
  local neck = F.item({ name = "Choker", slot = "NECK", stats = { INT = 20, STA = 10, AGI = 10 } })
  local players, bound = {}, 0
  for i = 1, 40 do
    local class = classes[(i - 1) % #classes + 1]
    local first
    for id, spec in pairs(F.data.Specs) do
      if spec.class == class then
        bound = bound + 1
        if first == nil or id < first then first = id end
      end
    end
    players[i] = F.player({ guid = "R" .. i, name = ("Raider%02d"):format(i), class = class, lootSpec = first,
      equipped = { NECK = worn("NECK", neck.stats, (i * 7) % 30 - 5) } })
  end
  local calls, widest = 0, 0
  local evaluate = NS.Rank.Evaluate
  NS.Rank.Evaluate = function(item, list, data)
    calls = calls + 1
    if #list > widest then widest = #list end
    return evaluate(item, list, data)
  end
  for _, roller in ipairs({ "R1", "R3", "R5" }) do
    calls = 0
    NS.EverySpec.Judge(neck, players, roller, F.data, CTX)
    lu.assertTrue(calls > 0)
    lu.assertTrue(calls <= bound, calls .. " calls for a bound of " .. bound)
  end
  lu.assertEquals(widest, 1)
end
