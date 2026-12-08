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

-- Final review C1: a user whose cached gear is known or presumed out of date (gearStale, which Players.Build sets
-- from Inspect.Current) is read as not inspected, by the judge and by the oracle alike; `inspected` stays true in the
-- snapshot. The robe group above, so without the flag rule 1 holds.
function TestEverySpec:test_gear_stale_user_is_read_as_not_inspected()
  local robe = F.item({ name = "Robe", link = "[Robe]", slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local function group()
    return {
      F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
        equipped = { CHEST = worn("CHEST", robe.stats, 2) } }),
      F.player({ guid = "m", name = "Mage", equipped = { CHEST = worn("CHEST", robe.stats, 25) } }),
    }
  end
  local base = group()
  lu.assertNotNil(judge(robe, base, "w").rule1, "control: rule 1 without the flag")
  lu.assertNotNil(NS.EverySpec.EvaluateRoll(NS.EverySpec.NewRun(), robe, base, "w", F.data, CTX), "control")
  base[2].gearStale = false
  lu.assertNotNil(judge(robe, base, "w").rule1, "false is current, as absent is")
  for _, guid in ipairs({ "w", "m" }) do
    local g = group()
    for _, p in ipairs(g) do
      if p.guid == guid then p.gearStale = true end
    end
    lu.assertFalse(oracle().judge(robe, g, "w", CTX).rule1, guid .. ": the oracle")
    lu.assertEquals(judge(robe, g, "w"), {}, guid .. ": the judge")
    lu.assertFalse(NS.EverySpec.Possible(robe, g, "w", F.data), guid)
    lu.assertNil(NS.EverySpec.EvaluateRoll(NS.EverySpec.NewRun(), robe, g, "w", F.data, CTX), guid)
    lu.assertEquals(NS.EverySpec.ExemptAny(robe, g, "w", "WARLOCK_AFFLICTION", F.data),
      oracle().exemptAny(robe, g, "w", "WARLOCK_AFFLICTION"), guid .. ": ExemptAny against the oracle")
    lu.assertIs(g[1].inspected, true, "the snapshot is not changed")
    lu.assertIs(g[2].inspected, true, "the snapshot is not changed")
  end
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

-- The tier-1 lead clause, first half (canLead: a tier-2 other never keeps a
-- tier-1 entry from leading, since that entry drops his). Leather jerkin AGI
-- 100 + STA 100.
--   Rogue roller (tier 1): old = jerkin / 1.02 -> +2, not real (no entry).
--   Druid (tier 1): old AGI 71.43 + STA 107.14. Cat (AGI .6): 60 against
--   42.86 -> +40; Bear (STA .6, AGI .5): 110 against 64.29 + 35.71 = 100 ->
--   +10. Both real.
--   Hunter (leather is tier 2): old AGI 83.33 -> MM 60 against 50 -> +20,
--   real; dropped whenever the druid's tier-1 entry is listed.
-- Druid as Cat: first other +40: (A) 2 < 5, (B) 40 >= 15, (C) 38 > 5 ->
-- offense. As Bear: first other +10 (the hunter's +20 dropped): (B) fails.
-- Mixed, so no offense; a judge that let the hunter's +20 keep the Bear
-- entry from leading would judge only the +40 and record one.
function TestEverySpec:test_tier2_other_never_blocks_a_tier1_lead()
  local jerkin = F.item({ name = "Jerkin", link = "[Jerkin]", slot = "CHEST", armorType = "LEATHER",
    stats = { AGI = 100, STA = 100 } })
  local rogue = F.player({ guid = "r", name = "Rogue", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { CHEST = worn("CHEST", jerkin.stats, 2) } })
  local druid = F.player({ guid = "d", name = "Druid", class = "DRUID", lootSpec = "DRUID_FERAL_DPS",
    equipped = { CHEST = F.item({ slot = "CHEST", name = "Old CHEST",
      stats = { AGI = 60 / 0.6 / 1.4, STA = (110 / 1.1 - 0.5 * (60 / 0.6 / 1.4)) / 0.6 } }) } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { CHEST = F.item({ slot = "CHEST", name = "Old CHEST", stats = { AGI = 60 / 0.6 / 1.2 } }) } })
  local players = { rogue, druid, hunter }
  local O = oracle()
  local o = O.judge(jerkin, players, "r", CTX)
  lu.assertEquals(NS.Eligibility.Tier(rogue, jerkin, F.data), 1)
  lu.assertEquals(NS.Eligibility.Tier(druid, jerkin, F.data), 1)
  lu.assertEquals(NS.Eligibility.Tier(hunter, jerkin, F.data), 2)
  local alone = NS.Rank.Evaluate(jerkin, { O.as(hunter, "HUNTER_MARKSMANSHIP") }, F.data)
  lu.assertAlmostEquals(alone.bySpec[1].gainPct, 20, 1e-6)
  lu.assertEquals(#o.results, 2)
  for _, r in ipairs(o.results) do
    local fo = r.firstOther
    lu.assertEquals(fo.player.name, "Druid")
    for _, e in ipairs(r.verdict.bySpec) do lu.assertNotEquals(e.player.name, "Hunt") end
    if r.copies[2].lootSpec == "DRUID_FERAL_TANK" then
      lu.assertAlmostEquals(fo.gainPct, 10, 1e-6)
      lu.assertNil(r.rule1)
    else
      lu.assertAlmostEquals(fo.gainPct, 40, 1e-6)
      lu.assertNotNil(r.rule1)
    end
  end
  lu.assertFalse(o.rule1)
  lu.assertNil(judge(jerkin, players, "r").rule1)
end

-- The tier-1 lead clause, second half (canLead: a tier-1 other keeps a tier-1
-- entry from leading only if every entry he can show comes before it).
-- Neck AGI 100; Enhancement's two sources here are its consensus and one
-- that weighs no AGI.
--   Warrior roller: old = neck / 1.02 -> +2 under Fury (AGI .6) and
--   Protection (AGI .4), not real.
--   Shaman, nothing on the neck. Enhancement (AGI .6): an empty slot, spec
--   fit 1: real, listed first; the AGI-blind source rates it 0 (poor fit), so
--   its gainLow is 0. Restoration weighs no AGI: poor fit, value 0, no entry.
--   Druid: old = neck / 1.3 -> +30 under Bear and Cat, real, tier 1.
-- Every spec here has 2 sources, so rule 1 takes the range path. Shaman as
-- Enhancement: the first other is his empty slot, and (B) fails on its
-- gainLow 0 -> none. As Restoration: the druid's +30: (A) 2 < 5, (B) on 30
-- and gainLow 30, (C) 28 > 5 -> offense. Mixed, so no offense; a judge that
-- let the druid's entries (after the empty slot) keep it from leading would
-- judge only the +30s and record one.
function TestEverySpec:test_tier1_other_after_a_tier1_lead_never_blocks_it()
  local data = F.setSources(F.clone(F.data), "SHAMAN_ENHANCEMENT", {
    { AGI = 0.6, STR = 0.5, AP = 0.5, CRIT = 0.5, HIT = 0.5 }, { STR = 0.5, AP = 0.5, CRIT = 0.5, HIT = 0.5 } })
  local neck = F.item({ name = "Choker", link = "[Choker]", slot = "NECK", stats = { AGI = 100 } })
  local war = F.player({ guid = "w", name = "Warr", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { NECK = worn("NECK", neck.stats, 2) } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT" })
  local druid = F.player({ guid = "d", name = "Druid", class = "DRUID", lootSpec = "DRUID_FERAL_DPS",
    equipped = { NECK = worn("NECK", neck.stats, 30) } })
  local players = { war, sham, druid }
  local O = oracle(data)
  local o = O.judge(neck, players, "w", CTX)
  local enh = NS.Rank.Evaluate(neck, { O.as(sham, "SHAMAN_ENHANCEMENT") }, data).bySpec[1]
  lu.assertTrue(enh.emptySlot)
  lu.assertEquals(enh.gainLow, 0)
  lu.assertEquals(#NS.Rank.Evaluate(neck, { O.as(sham, "SHAMAN_RESTORATION") }, data).bySpec, 0)
  lu.assertEquals(#o.results, 8)
  for _, r in ipairs(o.results) do
    if r.copies[2].lootSpec == "SHAMAN_ENHANCEMENT" then
      lu.assertEquals(r.firstOther.player.name, "Sham")
      lu.assertEquals(r.verdict.bySpec[2].player.name, "Druid")
      lu.assertNil(r.rule1)
    else
      lu.assertEquals(r.firstOther.player.name, "Druid")
      lu.assertAlmostEquals(r.firstOther.gainPct, 30, 1e-6)
      lu.assertNotNil(r.rule1)
    end
  end
  lu.assertFalse(o.rule1)
  lu.assertNil(judge(neck, players, "w", data).rule1)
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
-- least 10 rule-1 offenses, 10 rule-3 offenses, 10 mixed cases and 10 cases
-- where rule 1 is mixed across the OTHER players' specs (the roller held at
-- one spec: where canLead and firstOthers decide).
-- Ruling 1 rests on Possible, which must be sound on every case: true
-- wherever some assignment gives rule 1 or rule 3. It may say true more often
-- (split lists, test_possible_overapproximates_split_lists), which only
-- withholds rule-2 records; on these generated groups it happens to equal the
-- oracle, and that equality is kept as a guard on the generated shapes only.
function TestEverySpec:test_judge_equals_oracle_on_generated_groups()
  local O = oracle()
  local groups = O.groups(20261206, 300, F.data, { minPlayers = 2, maxPlayers = 5 })
  local res = O.compare(groups, function(item, players, guid, ctx)
    return NS.EverySpec.Judge(item, players, guid, F.data, ctx)
  end, CTX, function(item, players, guid)
    return NS.EverySpec.Possible(item, players, guid, F.data)
  end)
  lu.assertEquals(res.mismatches, {})
  lu.assertEquals(res.possibleUnsound, {}, ("Possible is sound: true wherever some assignment gives rule 1 or 3"
    .. " (%d true, %d false cases)"):format(res.possibleTrue, res.possibleFalse))
  lu.assertEquals(res.possibleDiffers, {}, ("Possible equals the oracle on the generated groups (%d true, %d false"
    .. " cases); split-list groups are a known over-approximation, see test_possible_overapproximates_split_lists")
    :format(res.possibleTrue, res.possibleFalse))
  lu.assertTrue(res.rule1 >= 10, res.rule1 .. " rule-1 offenses")
  lu.assertTrue(res.rule3 >= 10, res.rule3 .. " rule-3 offenses")
  lu.assertTrue(res.mixed >= 10, res.mixed .. " mixed cases")
  lu.assertTrue(res.rule1MixedOthers >= 10, res.rule1MixedOthers .. " rule-1 cases mixed across the other players")
  lu.assertTrue(res.possibleTrue >= 10, res.possibleTrue .. " cases with an offense under some assignment")
  lu.assertTrue(res.possibleFalse >= 10, res.possibleFalse .. " cases with an offense under no assignment")
end

-- 40 users of a neck piece (anyone can wear it), and the bound: one
-- one-player evaluation per spec per user.
local function raidNeck()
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
  return neck, players, bound
end

-- Acceptance 4: no Rank.Evaluate per assignment: at most one one-player
-- evaluation per spec per user.
function TestEverySpec:test_raid_cost()
  local neck, players, bound = raidNeck()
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

-- ===== Rule 2 under every spec, and one offense per Need (Task 3) =====

-- Controller ruling P1: ExemptAny is exact. IsExempt needs no other in both
-- lists under the same assignment, so the test is joint per user.
-- Neck DEFENSE 12. Warrior Wall: old neck STA 8 + HIT 1, and four more worn
-- pieces each with DEFENSE 5 + HIT 1 (five qualifying items).
--   Fury scores no DEFENSE: a DEFENSE build (4 of 5 items, weight 0.8). Spec
--   reading 0 against HIT 1 x 8.4 = 8.4 -> -100, spec fit 0: no entry. Build
--   reading 12 x 0.8 = 9.6 against 8.4 -> +14.3, real.
--   Protection scores no HIT: a HIT build (5 of 5, weight 14). Spec reading
--   12 x 0.8 = 9.6 against STA 8 -> +20, real. Build reading 9.6 against
--   8 + 14 = 22 -> -56: no entry.
--   Priest roller: no spec weighs DEFENSE, no entry (so nothing is dropped).
-- Under Fury the warrior is out of the spec list only, under Protection out
-- of the build list only: no assignment is exempt, though each list alone
-- can be emptied. `defense` (default 12) sets the neck's DEFENSE.
local function hiddenPerListGroup(defense)
  local neck = F.item({ name = "Bastion Chain", slot = "NECK", stats = { DEFENSE = defense or 12 } })
  local equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { STA = 8, HIT = 1 } }) }
  for _, slot in ipairs({ "HEAD", "SHOULDER", "CHEST", "WAIST" }) do
    equipped[slot] = F.item({ slot = slot, name = "Old " .. slot, stats = { DEFENSE = 5, HIT = 1 } })
  end
  local wall = F.player({ guid = "w", name = "Wall", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = equipped })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { INT = 10 } }) } })
  return neck, { priest, wall }
end

function TestEverySpec:test_exempt_any_equals_oracle()
  local O = oracle()
  -- the hand-built case
  local neck, players = hiddenPerListGroup()
  local readings = NS.EverySpec.Readings(neck, players, F.data)
  local wall = readings.users[2]
  lu.assertEquals(wall.player.name, "Wall")
  lu.assertFalse(wall.spec.WARRIOR_FURY)
  lu.assertAlmostEquals(wall.build.WARRIOR_FURY.gainPct, 9.6 / 8.4 * 100 - 100, 1e-6)
  lu.assertAlmostEquals(wall.spec.WARRIOR_PROTECTION.gainPct, 20, 1e-6)
  lu.assertFalse(wall.build.WARRIOR_PROTECTION)
  for _, s in ipairs(O.specsOf("PRIEST")) do
    lu.assertFalse(readings.users[1].spec[s])
    lu.assertFalse(readings.users[1].build[s])
  end
  lu.assertFalse(O.exemptAny(neck, players, "p", "PRIEST_HOLY"))
  for _, s in ipairs(O.specsOf("PRIEST")) do
    lu.assertFalse(NS.EverySpec.ExemptAny(neck, players, "p", s, F.data), s)
  end

  -- 300 seeded groups (Task 2's), every user as roller under each spec of
  -- his class, incomplete groups (a user not inspected, an effect NeedSense
  -- cannot score) included
  local groups = O.groups(20261206, 300, F.data, { minPlayers = 2, maxPlayers = 5 })
  local yes, no, incomplete, bad = 0, 0, 0, {}
  for g, grp in ipairs(groups) do
    local partial = not NS.EverySpec.Readings(grp.item, grp.players, F.data).complete
    for _, p in ipairs(grp.players) do
      if NS.Eligibility.CanUse(p, grp.item, F.data) then
        for _, s in ipairs(O.specsOf(p.class)) do
          local want = O.exemptAny(grp.item, grp.players, p.guid, s)
          local got = NS.EverySpec.ExemptAny(grp.item, grp.players, p.guid, s, F.data)
          if got ~= want then
            bad[#bad + 1] = ("group %d, roller %s as %s: ExemptAny %s, oracle %s"):format(g, p.guid, s,
              tostring(got), tostring(want))
          end
          if want then yes = yes + 1 else no = no + 1 end
          if partial then incomplete = incomplete + 1 end
        end
      end
    end
  end
  lu.assertEquals(bad, {})
  lu.assertTrue(yes >= 10, yes .. " exempt cases")
  lu.assertTrue(no >= 10, no .. " non-exempt cases")
  lu.assertTrue(incomplete >= 10, incomplete .. " cases in incomplete groups")
end

-- Possible's known, allowed slack (controller ruling). rule1Possible looks
-- for a passing leader in each list on its own, so it can pair a spec-list
-- leader and a build-list leader that need different specs of one player (or
-- choices of the other users that conflict). hiddenPerListGroup with neck
-- DEFENSE 16: Wall as Fury has no spec entry and a build entry of
-- 12.8 against 8.4 -> +52.4; as Protection a spec entry of 12.8 against 8 ->
-- +60 and no build entry. Each list alone has a leader that convicts the
-- priest, but no assignment fills both lists, so no assignment gives rule 1
-- (nor rule 3: Wall is always in one list). Possible still says true. The
-- slack only withholds rule-2 records (ruling 1 absorbs the player for the
-- run), never adds one. A joint check per assignment would remove it.
function TestEverySpec:test_possible_overapproximates_split_lists()
  local O = oracle()
  local neck, players = hiddenPerListGroup(16)
  local readings = NS.EverySpec.Readings(neck, players, F.data)
  local wall = readings.users[2]
  lu.assertEquals(wall.player.name, "Wall")
  lu.assertFalse(wall.spec.WARRIOR_FURY)
  lu.assertAlmostEquals(wall.build.WARRIOR_FURY.gainPct, 12.8 / 8.4 * 100 - 100, 1e-6)
  lu.assertAlmostEquals(wall.spec.WARRIOR_PROTECTION.gainPct, 60, 1e-6)
  lu.assertFalse(wall.build.WARRIOR_PROTECTION)
  for _, s in ipairs(O.specsOf("PRIEST")) do
    lu.assertFalse(readings.users[1].spec[s])
    lu.assertFalse(readings.users[1].build[s])
  end

  local o = O.judge(neck, players, "p", CTX)
  lu.assertEquals(#o.results, #O.specsOf("PRIEST") * #O.specsOf("WARRIOR"))
  for _, r in ipairs(o.results) do
    lu.assertNil(r.rule1)
    lu.assertNil(r.rule3)
  end
  lu.assertTrue(NS.EverySpec.Possible(neck, players, "p", F.data))
end

-- One cast for the hand-built runs, each player's gear worn for the whole run.
--   INT neck (INT 20). Shaman Sham, old neck INT 16 + AGI 16: Restoration
--   (INT .4) 8 against 6.4 -> +25, real; Enhancement weighs no INT: 0 against
--   9.6 -> -100. FitSpecs {Restoration} as either spec (no build). Priest,
--   old neck INT 18.18: +10 under all three specs, real, tier 1. Druid: no
--   INT weight, no entry.
--   AGI neck (AGI 20). Sham: Enhancement (AGI .6) 12 against 9.6 -> +25,
--   real; Restoration -100. FitSpecs {Enhancement}. Druid, old neck AGI
--   18.18: +10 under Bear (.5) and Cat (.6). Priest: no entry.
-- On each neck someone else gains really under every spec of theirs, so no
-- assignment is exempt; nobody else reaches 15, so rule 1 fails (B) under
-- every assignment; the lists are never empty, so rule 3 never holds. No
-- assignment gives an offense.
--   Leather vest (AGI 100), Sham (leather is tier 2) and Druid (tier 1) both
--   at +25: as in test_tier2_roller_against_tier1_best, rule 1 under every
--   assignment (the priest cannot wear leather). FitSpecs {Enhancement}.
local SHAMAN_SPECS = { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" }

local function rule2Cast()
  local items = {
    int = F.item({ name = "Sage Pendant", link = "[Sage Pendant]", slot = "NECK", stats = { INT = 20 } }),
    agi = F.item({ name = "Fang Pendant", link = "[Fang Pendant]", slot = "NECK", stats = { AGI = 20 } }),
    vest = F.item({ name = "Hide Vest", link = "[Hide Vest]", slot = "CHEST", armorType = "LEATHER", stats = { AGI = 100 } }),
  }
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = {
    NECK = F.item({ slot = "NECK", name = "Old NECK", stats = { INT = 16, AGI = 16 } }),
    CHEST = worn("CHEST", items.vest.stats, 25) } })
  local priest = F.player({ guid = "p", name = "Priest", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { NECK = worn("NECK", items.int.stats, 10) } })
  local druid = F.player({ guid = "d", name = "Druid", class = "DRUID", lootSpec = "DRUID_FERAL_DPS", equipped = {
    NECK = worn("NECK", items.agi.stats, 10), CHEST = worn("CHEST", items.vest.stats, 25) } })
  return items, { sham, priest, druid }
end

-- The Needs { item, players, rollerGuid } by Sham on items[k] for k in `keys`.
local function needsOf(items, players, keys)
  local out = {}
  for i, k in ipairs(keys) do out[i] = { item = items[k], players = players, rollerGuid = "s" } end
  return out
end

-- Each Need through EverySpec.EvaluateRoll on `run`, in order; the offense
-- types (false: none).
local function play(run, needs)
  local out = {}
  for i, need in ipairs(needs) do
    local off = NS.EverySpec.EvaluateRoll(run, need.item, need.players, need.rollerGuid, F.data, CTX)
    out[i] = off and off.type or false
  end
  return out
end

function TestEverySpec:test_rule2_charges_a_run_every_assignment_fires_unabsorbed()
  local items, players = rule2Cast()
  local O = oracle()
  -- shape: disjoint spec sets under each spec, no exempt assignment, no
  -- offense under any assignment, and every fixed assignment's Run fires at
  -- Need 2, unabsorbed
  for _, s in ipairs(SHAMAN_SPECS) do
    local copy = NS.EverySpec.As(players[1], s)
    lu.assertEquals(NS.Reputation.FitSpecs(copy, items.int, F.data), { SHAMAN_RESTORATION = true })
    lu.assertEquals(NS.Reputation.FitSpecs(copy, items.agi, F.data), { SHAMAN_ENHANCEMENT = true })
  end
  for _, item in ipairs({ items.int, items.agi }) do
    local o = O.judge(item, players, "s", CTX)
    lu.assertEquals(#o.results, 12)
    for _, r in ipairs(o.results) do
      lu.assertFalse(NS.Reputation.IsExempt("s", r.verdict))
      lu.assertNil(r.rule1)
      lu.assertNil(r.rule3)
      lu.assertAlmostEquals(r.firstOther.gainPct, 10, 1e-6)
    end
  end
  local res, n = O.rule2Run(needsOf(items, players, { "int", "agi" }), F.data, CTX), 0
  for _, v in pairs(res) do
    n = n + 1
    lu.assertEquals(v.fireAt, 2)
    lu.assertNil(v.absorbedAt)
  end
  lu.assertEquals(n, 12)
  -- the mechanism
  for _, item in ipairs({ items.int, items.agi }) do
    lu.assertFalse(NS.EverySpec.Possible(item, players, "s", F.data))
    for _, s in ipairs(SHAMAN_SPECS) do lu.assertFalse(NS.EverySpec.ExemptAny(item, players, "s", s, F.data)) end
  end
  local run = NS.EverySpec.NewRun()
  lu.assertNil(NS.EverySpec.EvaluateRoll(run, items.int, players, "s", F.data, CTX))
  local off = NS.EverySpec.EvaluateRoll(run, items.agi, players, "s", F.data, CTX)
  lu.assertEquals(off, {
    type = "TWO_SPECS", itemName = "Fang Pendant", itemLink = "[Fang Pendant]",
    time = 1000, instance = "Test Keep", won = false, specSource = "every",
  })
  for _, s in ipairs(SHAMAN_SPECS) do lu.assertTrue(run.runs[s].fired.s) end
  lu.assertTrue(run.charged.s)
  lu.assertNil(run.absorbed.s)
end

-- R52 under every spec: the vest is rule 1 under every assignment and, after
-- the INT neck, would also fire every per-spec Run: one offense,
-- BIGGER_UPGRADE, and Sham's rule 2 is absorbed for the run (ruling 1).
function TestEverySpec:test_one_offense_per_need_r52()
  local items, players = rule2Cast()
  local O = oracle()
  local o = O.judge(items.vest, players, "s", CTX)
  lu.assertEquals(#o.results, 4)
  lu.assertTrue(o.rule1)
  -- every fixed assignment: the vest fires the Run and takes its place
  local res, n = O.rule2Run(needsOf(items, players, { "int", "vest", "agi" }), F.data, CTX), 0
  for _, v in pairs(res) do
    n = n + 1
    lu.assertEquals(v.fireAt, 2)
    lu.assertEquals(v.absorbedAt, 2)
  end
  lu.assertEquals(n, 12)
  local run = NS.EverySpec.NewRun()
  lu.assertNil(NS.EverySpec.EvaluateRoll(run, items.int, players, "s", F.data, CTX))
  local off = NS.EverySpec.EvaluateRoll(run, items.vest, players, "s", F.data, CTX)
  lu.assertEquals(off.type, "BIGGER_UPGRADE")
  lu.assertEquals(off.specSource, "every")
  lu.assertEquals(off.best.name, "Druid")
  lu.assertTrue(run.absorbed.s)
  -- the AGI neck after it is not charged; without the vest it is
  lu.assertNil(NS.EverySpec.EvaluateRoll(run, items.agi, players, "s", F.data, CTX))
  lu.assertNil(run.charged.s)
  lu.assertEquals(play(NS.EverySpec.NewRun(), needsOf(items, players, { "int", "agi" })), { false, "TWO_SPECS" })
end

function TestEverySpec:test_rule2_once_per_player_per_run()
  local items, players = rule2Cast()
  local run = NS.EverySpec.NewRun()
  lu.assertEquals(play(run, needsOf(items, players, { "int", "agi", "int", "agi", "int" })),
    { false, "TWO_SPECS", false, false, false })
  lu.assertEquals(run.charged, { s = true })
  lu.assertEquals(run.absorbed, {})
end

function TestEverySpec:test_new_run_starts_fresh()
  local items, players = rule2Cast()
  local first = NS.EverySpec.NewRun()
  lu.assertEquals(first, { runs = {}, absorbed = {}, charged = {} })
  lu.assertEquals(play(first, needsOf(items, players, { "int", "agi" })), { false, "TWO_SPECS" })
  -- a charge does not carry over
  local second = NS.EverySpec.NewRun()
  lu.assertEquals(second, { runs = {}, absorbed = {}, charged = {} })
  lu.assertEquals(play(second, needsOf(items, players, { "int", "agi" })), { false, "TWO_SPECS" })
  -- nor does an absorption
  local third = NS.EverySpec.NewRun()
  lu.assertEquals(play(third, needsOf(items, players, { "vest" })), { "BIGGER_UPGRADE" })
  lu.assertTrue(third.absorbed.s)
  lu.assertEquals(play(NS.EverySpec.NewRun(), needsOf(items, players, { "int", "agi" })), { false, "TWO_SPECS" })
  lu.assertEquals(first.charged, { s = true })
  lu.assertEquals(first.absorbed, {})
end

-- Task 2's counter: EvaluateRoll makes no more one-player evaluations than
-- Judge alone (the readings are shared by Judge, Possible and ExemptAny).
function TestEverySpec:test_raid_cost_with_rule2()
  local neck, players, bound = raidNeck()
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
    local judged = calls
    calls = 0
    NS.EverySpec.EvaluateRoll(NS.EverySpec.NewRun(), neck, players, roller, F.data, CTX)
    lu.assertTrue(calls > 0)
    lu.assertTrue(calls <= judged, calls .. " calls, Judge alone " .. judged)
    lu.assertTrue(calls <= bound, calls .. " calls for a bound of " .. bound)
  end
  lu.assertEquals(widest, 1)
end

-- Final review M6: EvaluateRoll's optional per-roll cache. The readings depend on the item and the group, not on the
-- roller, so 15 Needs judged with one cache make them once: at most one one-player evaluation per spec per user in
-- total. Each Need's offense, and the run's rule-2 state, are what they are without the cache.
function TestEverySpec:test_raid_cost_of_15_needs_in_one_roll()
  local neck, players, bound = raidNeck()
  local plainRun, cachedRun = NS.EverySpec.NewRun(), NS.EverySpec.NewRun()
  local plain, cached = {}, {}
  for i = 1, 15 do plain[i] = NS.EverySpec.EvaluateRoll(plainRun, neck, players, "R" .. i, F.data, CTX) or false end
  local calls = 0
  local evaluate = NS.Rank.Evaluate
  NS.Rank.Evaluate = function(item, list, data)
    calls = calls + 1
    return evaluate(item, list, data)
  end
  local cache = {}
  for i = 1, 15 do
    cached[i] = NS.EverySpec.EvaluateRoll(cachedRun, neck, players, "R" .. i, F.data, CTX, cache) or false
  end
  lu.assertTrue(calls > 0)
  lu.assertTrue(calls <= bound, calls .. " calls for 15 Needs; one Need's bound is " .. bound)
  lu.assertEquals(cached, plain)
  lu.assertEquals(cachedRun.absorbed, plainRun.absorbed)
  lu.assertEquals(cachedRun.charged, plainRun.charged)
  local recorded = 0
  for _, o in ipairs(plain) do
    if o then recorded = recorded + 1 end
  end
  lu.assertTrue(recorded > 0, "control: some of the 15 Needs give an offense")
  -- another group with the same cache is read afresh
  local fewer = { players[1], players[2], players[3] }
  calls = 0
  local got = NS.EverySpec.EvaluateRoll(NS.EverySpec.NewRun(), neck, fewer, "R1", F.data, CTX, cache)
  lu.assertTrue(calls > 0, "the readings were made again")
  NS.Rank.Evaluate = evaluate
  lu.assertEquals(got, NS.EverySpec.EvaluateRoll(NS.EverySpec.NewRun(), neck, fewer, "R1", F.data, CTX))
end

-- Rule 2's oracle on seeded runs (acceptance 1): 60 runs of 2 to 5 Needs by
-- one player, among 2 or 3 players of the fixture's PRIEST, PALADIN, SHAMAN,
-- DRUID and WARRIOR specs (O.runs). For each run: the oracle's fixed
-- assignments (rule2Run) and the Needs the mechanism charged. Computed once
-- for the tests below.
local rule2Cache

local function rule2Runs()
  if rule2Cache then return rule2Cache end
  local O = oracle()
  local out = {}
  local runs = O.runs(20261208, 60, F.data, { classes = { "PRIEST", "PALADIN", "SHAMAN", "DRUID", "WARRIOR" } })
  for g, run in ipairs(runs) do
    local mech = NS.EverySpec.NewRun()
    local charges = {}
    for i, t in ipairs(play(mech, run.needs)) do
      if t == "TWO_SPECS" then charges[#charges + 1] = i end
    end
    out[g] = { oracle = O.rule2Run(run.needs, F.data, CTX), charges = charges }
  end
  rule2Cache = out
  return out
end

-- Never charged on a Need before every fixed assignment's Run has fired (or
-- before an assignment's absorption), and at most once per run.
function TestEverySpec:test_rule2_never_before_every_fixed_assignment_fired()
  local charged, bad = 0, {}
  for g, r in ipairs(rule2Runs()) do
    lu.assertTrue(#r.charges <= 1, "run " .. g .. " charged twice")
    local c = r.charges[1]
    if c then
      charged = charged + 1
      for key, v in pairs(r.oracle) do
        if not (v.fireAt and v.fireAt <= c) or (v.absorbedAt and v.absorbedAt > c) then
          bad[#bad + 1] = ("run %d charged at %d; %s fires at %s, absorbed at %s"):format(g, c, key,
            tostring(v.fireAt), tostring(v.absorbedAt))
        end
      end
    end
  end
  lu.assertEquals(bad, {})
  lu.assertTrue(charged >= 5, charged .. " runs charged")
end

-- Never charged in a run where some fixed assignment absorbed rule 2.
function TestEverySpec:test_rule2_never_where_some_assignment_absorbed()
  local absorbed, bad = 0, {}
  for g, r in ipairs(rule2Runs()) do
    local some = false
    for _, v in pairs(r.oracle) do
      if v.absorbedAt then some = true end
    end
    if some then
      absorbed = absorbed + 1
      if r.charges[1] then bad[#bad + 1] = ("run %d charged at %d"):format(g, r.charges[1]) end
    end
  end
  lu.assertEquals(bad, {})
  lu.assertTrue(absorbed >= 5, absorbed .. " runs with an absorbing assignment")
end

-- ===== Master loot: a bad award (master-loot design 4.2, 6.6) =====
-- An award to a recipient who can use the item is rule 1 with him as roller.
-- To one who cannot, it is bad when, under every assignment, each list has a
-- first entry and every such entry passes Reputation.AwardReading (the
-- recipient at 0, no armor tier). Each case checks the oracle (O.award) first.

local function award(item, players, guid, data)
  return NS.EverySpec.JudgeAward(item, players, guid, data or F.data, CTX)
end

-- Plate chest STR 30 + STA 10, a mage who cannot wear it, and a warrior whose
-- chest is the same stats `gain` percent worse: Protection (STA, STR) and
-- Fury (STR) both gain `gain`, under every source (the old item is scaled).
local function plateAward(gain, warriorOverrides, chestOverrides)
  local o = { name = "Plate Chest", link = "[Plate Chest]", slot = "CHEST", armorType = "PLATE",
    stats = { STR = 30, STA = 10 } }
  for k, v in pairs(chestOverrides or {}) do o[k] = v end
  local item = F.item(o)
  local mage = F.player({ guid = "m", name = "Mage" })
  local w = { guid = "w", name = "Warrior", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { CHEST = worn("CHEST", item.stats, gain) } }
  for k, v in pairs(warriorOverrides or {}) do w[k] = v end
  return item, { mage, F.player(w) }
end

local function assertUnusable(off, name, gain)
  lu.assertEquals(off.type, "BIGGER_UPGRADE")
  lu.assertEquals(off.why, "unusable")
  lu.assertEquals(off.rollerGain, 0)
  lu.assertIs(off.won, false)
  lu.assertEquals(off.specSource, "every")
  lu.assertEquals(off.time, 1000)
  lu.assertEquals(off.instance, "Test Keep")
  lu.assertEquals(off.best.name, name)
  lu.assertAlmostEquals(off.best.gainPct, gain, 1e-6)
end

function TestEverySpec:test_award_non_user_tier1_best()
  local item, players = plateAward(30)
  local o = oracle().award(item, players, "m")
  -- shape: the mage cannot use plate; both warrior specs lead both lists at +30
  lu.assertFalse(NS.Eligibility.CanUse(players[1], item, F.data))
  lu.assertEquals(NS.Eligibility.Tier(players[2], item, F.data), 1)
  lu.assertEquals(#o.results, 2)
  for _, r in ipairs(o.results) do
    lu.assertEquals(r.spec.player.name, "Warrior")
    lu.assertAlmostEquals(r.spec.gainPct, 30, 1e-6)
    lu.assertTrue(r.pass)
  end
  lu.assertTrue(o.bad)
  local off = award(item, players, "m")
  assertUnusable(off, "Warrior", 30)
  lu.assertEquals(off.itemName, "Plate Chest")
  lu.assertEquals(off.itemLink, "[Plate Chest]")
  lu.assertEquals(off.best.class, "WARRIOR")
  lu.assertEquals(off.best.specId, oracle().awardEvidence(o).specId)
end

function TestEverySpec:test_award_non_user_tier2_best()
  local item, players = plateAward(30, nil, { name = "Mail Chest", link = "[Mail Chest]", armorType = "MAIL" })
  local o = oracle().award(item, players, "m")
  lu.assertEquals(NS.Eligibility.Tier(players[2], item, F.data), 2)
  lu.assertEquals(#o.results, 2)
  for _, r in ipairs(o.results) do lu.assertEquals(r.spec.tier, 2) end
  lu.assertTrue(o.bad)
  assertUnusable(award(item, players, "m"), "Warrior", 30)
end

function TestEverySpec:test_award_non_user_nobody_at_15()
  local item, players = plateAward(12)
  local o = oracle().award(item, players, "m")
  lu.assertEquals(#o.results, 2)
  lu.assertAlmostEquals(o.results[1].spec.gainPct, 12, 1e-6)
  lu.assertFalse(o.bad)
  lu.assertNil(award(item, players, "m"))
end

function TestEverySpec:test_award_non_user_empty_list_somewhere()
  -- Stamina only: Protection gains 30, Fury values no stamina, so the
  -- assignment with the warrior as Fury leaves both lists empty.
  local item, players = plateAward(30, nil, { stats = { STA = 40 } })
  local o = oracle().award(item, players, "m")
  lu.assertEquals(#o.results, 2)
  local empty, passed = 0, 0
  for _, r in ipairs(o.results) do
    if r.spec == nil then empty = empty + 1 end
    if r.pass then passed = passed + 1 end
  end
  lu.assertEquals(empty, 1)
  lu.assertEquals(passed, 1)
  lu.assertFalse(o.bad)
  lu.assertNil(award(item, players, "m"))
end

-- The build list is judged too. The warrior stacks INT (old chest and three
-- more pieces), which neither warrior spec scores: build INT, weight 1.0. By
-- spec the chest is +30 under both specs (INT unweighted); by build the old
-- chest gains 4.2: Fury 30 against 30/1.3 + 4.2 -> +9.98, Protection 25
-- against 25/1.3 + 4.2 -> +6.70. Real entries, both under 15.
function TestEverySpec:test_award_non_user_build_reading_blocks()
  local item, players = plateAward(30)
  local w = players[2]
  w.equipped.CHEST = F.item({ slot = "CHEST", name = "Old CHEST",
    stats = { STR = 30 / 1.3, STA = 10 / 1.3, INT = 4.2 } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
    w.equipped[slot] = F.item({ slot = slot, name = "Old " .. slot, stats = { INT = 10 } })
  end
  local o = oracle().award(item, players, "m")
  lu.assertEquals(#o.results, 2)
  for _, r in ipairs(o.results) do
    lu.assertEquals(NS.Build.Detect(w, r.spec.specId, F.data).stat, "INT")
    lu.assertAlmostEquals(r.spec.gainPct, 30, 1e-6)
    lu.assertTrue(NS.Reputation.AwardReading(r.spec, F.data, 5))
    lu.assertTrue(r.build.gainPct > 5 and r.build.gainPct < 15, tostring(r.build.gainPct))
    lu.assertFalse(r.pass)
  end
  lu.assertFalse(o.bad)
  lu.assertNil(award(item, players, "m"))
end

function TestEverySpec:test_award_non_user_low_agreement()
  -- One source per warrior spec (the agreement fallback); Fury's agreement low.
  local data = F.singleSource(F.clone(F.data), "WARRIOR_PROTECTION", "WARRIOR_FURY")
  local item, players = plateAward(30)
  -- control: high agreement on both -> bad
  lu.assertTrue(oracle(data).award(item, players, "m").bad)
  lu.assertNotNil(award(item, players, "m", data))
  data.Specs.WARRIOR_FURY.agreement = "low"
  local o = oracle(data).award(item, players, "m")
  lu.assertEquals(#o.results, 2)
  lu.assertFalse(o.bad)
  lu.assertNil(award(item, players, "m", data))
end

function TestEverySpec:test_award_user_is_rule1()
  -- Cloth robe SD 100: the mage gains +2, the warlock +22. The mage can use it.
  local robe = F.item({ name = "Robe", link = "[Robe]", slot = "CHEST", armorType = "CLOTH",
    stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = { CHEST = worn("CHEST", robe.stats, 2) } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = worn("CHEST", robe.stats, 22) } })
  local players = { mage, lock }
  local rule1 = judge(robe, players, "m").rule1
  lu.assertNotNil(rule1)
  lu.assertEquals(award(robe, players, "m"), rule1)
  -- the warlock as recipient: nobody else gains enough
  lu.assertEquals(award(robe, players, "w"), judge(robe, players, "w").rule1)
end

function TestEverySpec:test_award_recipient_absent_or_incomplete()
  local item, players = plateAward(30)
  lu.assertNil(award(item, players, "nobody"))
  lu.assertNil(award(item, players, nil))
  local _, unchecked = plateAward(30, { inspected = false })
  lu.assertFalse(oracle().award(item, unchecked, "m").bad)
  lu.assertNil(award(item, unchecked, "m"))
end

-- 300 seeded groups of 2 to 5 players, each with one player added who cannot
-- use the item (none for an item every class can use); every player tried as
-- recipient: JudgeAward gives rule 1's answer for a user and O.award's for a
-- non-user, with O.awardEvidence's best. The floors keep each arm from
-- passing empty (observation 497).
function TestEverySpec:test_judge_award_equals_oracle_on_generated_groups()
  local O = oracle()
  local groups = O.groups(20261207, 300, F.data, { minPlayers = 2, maxPlayers = 5, nonUser = true })
  local bad, userBad, nonUserBad, nonUserGood = {}, 0, 0, 0
  for g, grp in ipairs(groups) do
    local item, players = grp.item, grp.players
    for _, p in ipairs(players) do
      local where = ("group %d (%s), recipient %s"):format(g, item.slot, p.guid)
      local got = NS.EverySpec.JudgeAward(item, players, p.guid, F.data, CTX)
      if NS.Eligibility.CanUse(p, item, F.data) then
        local want = O.judge(item, players, p.guid, CTX).rule1
        if (got ~= nil) ~= want then bad[#bad + 1] = where .. ": user, judge " .. tostring(got ~= nil) end
        if want then userBad = userBad + 1 end
      else
        local o = O.award(item, players, p.guid)
        if (got ~= nil) ~= o.bad then bad[#bad + 1] = where .. ": non-user, judge " .. tostring(got ~= nil) end
        if o.bad then
          nonUserBad = nonUserBad + 1
          local e = O.awardEvidence(o)
          local a, b = got and got.best.gainPct, e.gainPct
          local sameGain = (a == nil and b == nil) or (a ~= nil and b ~= nil and math.abs(a - b) <= 1e-9)
          if got and not (got.best.name == e.player.name and sameGain and got.best.emptySlot == e.emptySlot) then
            bad[#bad + 1] = ("%s: best %s %s, oracle %s %s"):format(where, got.best.name, got.best.gainPct,
              e.player.name, e.gainPct)
          end
        else
          nonUserGood = nonUserGood + 1
        end
      end
    end
  end
  lu.assertEquals(bad, {})
  lu.assertTrue(nonUserBad >= 10, nonUserBad .. " bad awards to non-users")
  lu.assertTrue(nonUserGood >= 10, nonUserGood .. " awards to non-users that are not bad")
  lu.assertTrue(userBad >= 10, userBad .. " bad awards to users")
end
