local lu = require("luaunit")
local F = require("fixtures")

TestRank = {}

-- An equipped item whose single `stat` amount makes the replaced slot worth
-- newValue / (1 + gain/100) to a spec weighing `stat` at `weight`; the new
-- item (worth newValue) is then exactly `gain` percent better.
local function old(slot, stat, weight, newValue, gain, extra)
  local stats = { [stat] = newValue / (1 + gain / 100) / weight }
  for k, v in pairs(extra or {}) do stats[k] = v end
  return F.item({ slot = slot, stats = stats, name = "Old " .. slot })
end

local function names(list)
  local n = {}
  for i, e in ipairs(list) do n[i] = e.player.name end
  return n
end

function TestRank:test_design_example_clear()
  -- Cloth CHEST, SPELL_DAMAGE 100. Weights: frost/afflic SD 1.0 -> value 100;
  -- holy SD 0.2 -> value 20 (priest is given a HEALING 0.5 old piece).
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "Kaelith", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 22) } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 9) } })
  local priest = F.player({ guid = "p", name = "Pri", class = "PRIEST", lootSpec = "PRIEST_HOLY",
    equipped = { CHEST = old("CHEST", "HEALING", 0.5, 20, 3) } })
  local v = NS.Rank.Evaluate(item, { priest, lock, mage }, F.data)
  lu.assertEquals(v.outcome, "clear")
  lu.assertEquals(v.bySpec[1].player.name, "Kaelith")
  lu.assertEquals(#v.bySpec, 2)
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 22, 1e-6)
  lu.assertAlmostEquals(v.bySpec[2].gainPct, 9, 1e-6)
  lu.assertEquals(v.margin, 5) -- both high agreement
  lu.assertIs(v.item, item)
  lu.assertEquals(v.unscored, false)
end

function TestRank:test_close_call_uses_agreement()
  -- gains 12 vs 9: gap 3. medium agreement -> margin 5 * 1.5 = 7.5 -> close.
  -- Single-source specs: the agreement margin is the design 5.5 fallback.
  local data = F.singleSource(F.clone(F.data), "MAGE_FROST", "WARLOCK_AFFLICTION")
  data.Specs.MAGE_FROST.agreement = "medium"
  data.Specs.WARLOCK_AFFLICTION.agreement = "medium"
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "A", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 12) } })
  local lock = F.player({ guid = "w", name = "B", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 9) } })
  local v = NS.Rank.Evaluate(item, { mage, lock }, data)
  lu.assertEquals(v.margin, 7.5)
  lu.assertEquals(v.outcome, "close")
  -- gap 6 sits between 5 and 7.5: close only because medium widens the margin
  lock.equipped.CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 6)
  v = NS.Rank.Evaluate(item, { mage, lock }, data)
  lu.assertEquals(v.outcome, "close")
  lu.assertEquals(NS.Rank.Evaluate(item, { mage, lock }, F.data).outcome, "clear")
  lock.equipped.CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 9)
  -- with the high-agreement fixture, margin 5 and gap 3 is still close; gap 7 is clear
  lock.equipped.CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 4.5 + 1.5) -- +6, gap 6 > 5
  lu.assertEquals(NS.Rank.Evaluate(item, { mage, lock }, F.data).outcome, "clear")
  -- low agreement on one spec widens margin to 10: gap 6 is close
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  v = NS.Rank.Evaluate(item, { mage, lock }, data)
  lu.assertEquals(v.margin, 10)
  lu.assertEquals(v.outcome, "close")
end

function TestRank:test_missing_or_unknown_agreement_widens_margin()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local function margin(agreement)
    local data = F.singleSource(F.clone(F.data), "MAGE_FROST", "WARLOCK_AFFLICTION")
    data.Specs.MAGE_FROST.agreement = agreement
    data.Specs.WARLOCK_AFFLICTION.agreement = agreement
    local mage = F.player({ guid = "m", name = "A", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 30) } })
    local lock = F.player({ guid = "w", name = "B", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 20) } })
    return NS.Rank.Evaluate(item, { mage, lock }, data)
  end
  lu.assertEquals(margin(nil).margin, 10)
  lu.assertEquals(margin("bogus").margin, 10)
  lu.assertEquals(margin(nil).outcome, "close") -- gap 10 <= 10
end

function TestRank:test_real_upgrade_boundary_is_inclusive()
  -- MM hunter, AGI 20 -> 21 is exactly +5% but computes as 4.9999999999999964
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 21 } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 20 } }) } })
  local v = NS.Rank.Evaluate(item, { hunter }, F.data)
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.outcome, "clear")
end

function TestRank:test_margin_boundary_is_inclusive()
  -- gains 10 vs 5 with high agreement: gap exactly the margin of 5 -> close
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "A", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 10) } })
  local lock = F.player({ guid = "w", name = "B", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 5) } })
  lu.assertEquals(NS.Rank.Evaluate(item, { mage, lock }, F.data).outcome, "close")
  -- gap 5.5 is clear
  lock.equipped.CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 6)
  mage.equipped.CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 11.5)
  lu.assertEquals(NS.Rank.Evaluate(item, { mage, lock }, F.data).outcome, "clear")
end

function TestRank:test_uncallable_player_not_unchecked()
  -- an uninspected mage cannot wear mail: not listed as unchecked
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 10 } })
  local mage = F.player({ name = "Cloth", inspected = false })
  local v = NS.Rank.Evaluate(item, { mage }, F.data)
  lu.assertEquals(v.unchecked, {})
  lu.assertEquals(v.outcome, "none")
end

function TestRank:test_zero_current_role_unclear_skipped()
  -- Mail head HEALING 100 + AGI 10 (Resto fit 50/60, a good fit). Shamy wears
  -- a pure-AGI head: under Resto the current item is worth 0 (zeroCurrent),
  -- so that spec must be skipped; under Enh the item is -90%. A Resto shaman
  -- with a healing head gains +20% and is top.
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { HEALING = 100, AGI = 10 } })
  local shaman = F.player({ guid = "s", name = "Shamy", class = "SHAMAN", roleUnclear = true,
    candidateSpecs = { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" },
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local healer = F.player({ guid = "h", name = "Heals", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { HEAD = old("HEAD", "HEALING", 0.5, 50, 20) } })
  local v = NS.Rank.Evaluate(item, { shaman, healer }, F.data)
  lu.assertEquals(names(v.bySpec), { "Heals" })
  lu.assertEquals(names(v.byBuild), { "Heals" })
  lu.assertEquals(v.poorFit, {})
  -- a player with a known (non-unclear) spec keeps the empty-slot reading
  local resto = F.player({ guid = "r", name = "Resto", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = shaman.equipped })
  v = NS.Rank.Evaluate(item, { resto }, F.data)
  lu.assertTrue(v.bySpec[1].emptySlot)
  -- run 4: the line names the worn item it replaces, not an empty slot
  lu.assertTrue(v.bySpec[1].zeroCurrent)
  lu.assertEquals(v.bySpec[1].replacedName, shaman.equipped.HEAD.name)
end

function TestRank:test_split_by_build()
  -- Mail HEAD: AGI 100 (weight 0.6 -> 60 for MM/Enh) and SPELL_DAMAGE sn.
  -- Shaman (Enh, one equipped item -> no build): old AGI-only head, +14.
  -- Hunter: 4 SD items (neck..chest) + head + 3 AGI items = 8 qualifying,
  -- share 4/8 = 0.5 -> SD weight 0.5 in the build reading.
  --   spec reading: new 60, old 60/1.06 = 56.6038 -> +6
  --   build reading: want +18: sn = (1.18 * 56.6038 - 60) / 0.5 = 13.585
  --   new 60 + 0.5*sn = 66.7925 = 1.18 * 56.6038 (old head has no SD) -> +18
  local sn = (1.18 * (60 / 1.06) - 60) / 0.5
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, SPELL_DAMAGE = sn } })
  local shaman = F.player({ guid = "s", name = "Shamy", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 14) } })
  local eq = { HEAD = old("HEAD", "AGI", 0.6, 60, 6) }
  for _, s in ipairs({ "NECK", "SHOULDER", "BACK", "CHEST" }) do
    eq[s] = F.item({ slot = s, stats = { SPELL_DAMAGE = 20 }, reqLevel = 58 })
  end
  for _, s in ipairs({ "WRIST", "WAIST", "LEGS" }) do
    eq[s] = F.item({ slot = s, stats = { AGI = 10 }, reqLevel = 58 })
  end
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = eq })
  local v = NS.Rank.Evaluate(item, { shaman, hunter }, F.data)
  lu.assertEquals(names(v.bySpec), { "Shamy", "Hunt" })
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 14, 1e-6)
  lu.assertAlmostEquals(v.bySpec[2].gainPct, 6, 1e-6)
  lu.assertEquals(names(v.byBuild), { "Hunt", "Shamy" })
  lu.assertAlmostEquals(v.byBuild[1].gainPct, 18, 1e-6)
  lu.assertEquals(v.byBuild[1].buildStat, "SPELL_DAMAGE")
  lu.assertNil(v.bySpec[2].buildStat)
  lu.assertEquals(v.outcome, "split")
end

function TestRank:test_tier2_only_if_no_tier1_upgrade()
  -- Cloth HEAD with HEALING 100 (value 50 and a perfect fit for both Holy and
  -- Resto). The priest is tier 1 (cloth primary), the shaman tier 2 (mail).
  local item = F.item({ slot = "HEAD", armorType = "CLOTH", stats = { HEALING = 100 } })
  local function build(priestGain)
    local priest = F.player({ guid = "p", name = "Pri", class = "PRIEST", lootSpec = "PRIEST_HOLY",
      equipped = { HEAD = old("HEAD", "HEALING", 0.5, 50, priestGain) } })
    local shaman = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
      equipped = { HEAD = old("HEAD", "HEALING", 0.5, 50, 30) } })
    return NS.Rank.Evaluate(item, { priest, shaman }, F.data)
  end
  local v = build(4) -- priest +4 is not a real upgrade
  lu.assertEquals(names(v.bySpec), { "Sham" })
  lu.assertEquals(v.bySpec[1].tier, 2)
  v = build(10)
  lu.assertEquals(names(v.bySpec), { "Pri" })
end

-- R59: a piece of a class set that names no class (item.setClass) lists its
-- own class first, as the armor rule does. Leather CHEST AGI 100 (value 60
-- for Cat and for Combat): the rogue is listed only when the druid has no
-- real upgrade.
function TestRank:test_set_piece_lists_its_class_first()
  local item = F.item({ slot = "CHEST", armorType = "LEATHER", stats = { AGI = 100 }, setClass = "DRUID" })
  local function build(druidGain)
    local druid = F.player({ guid = "d", name = "Dru", class = "DRUID", lootSpec = "DRUID_FERAL_DPS",
      equipped = { CHEST = old("CHEST", "AGI", 0.6, 60, druidGain) } })
    local rogue = F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
      equipped = { CHEST = old("CHEST", "AGI", 0.6, 60, 30) } })
    return NS.Rank.Evaluate(item, { druid, rogue }, F.data)
  end
  local v = build(10)
  lu.assertEquals(names(v.bySpec), { "Dru" })
  lu.assertEquals(v.bySpec[1].tier, 1)
  v = build(4) -- druid +4 is not a real upgrade
  lu.assertEquals(names(v.bySpec), { "Rog" })
  lu.assertEquals(v.bySpec[1].tier, 2)
  -- control: with no set class both are tier 1 and the bigger gain leads
  item.setClass = nil
  lu.assertEquals(names(build(10).bySpec), { "Rog", "Dru" })
end

function TestRank:test_none_when_all_negative()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "A", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, -10) } })
  local lock = F.player({ guid = "w", name = "B", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, -5) } })
  local v = NS.Rank.Evaluate(item, { mage, lock }, F.data)
  lu.assertEquals(v.outcome, "none")
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 0)
  lu.assertEquals(v.unchecked, {})
end

function TestRank:test_uninspected_and_missing_spec_unchecked()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local a = F.player({ guid = "a", name = "NotInspected", inspected = false })
  local b = F.player({ guid = "b", name = "NoSpecEntry", lootSpec = "MAGE_NOPE" })
  local c = F.player({ guid = "c", name = "NilSpec" })
  c.lootSpec = nil
  local d = F.player({ guid = "d", name = "UnclearNone", roleUnclear = true, candidateSpecs = { "X", "Y" } })
  local e = F.player({ guid = "e", name = "Fine", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 20) } })
  local v = NS.Rank.Evaluate(item, { a, b, c, d, e }, F.data)
  lu.assertEquals(v.unchecked, { "NotInspected", "NoSpecEntry", "NilSpec", "UnclearNone" })
  lu.assertEquals(names(v.bySpec), { "Fine" })
end

function TestRank:test_role_unclear_uses_best_candidate()
  -- Leather HEAD AGI 100: Cat 60, Bear 50; both value AGI (fit 1), so both good
  -- fits. Worn AGI a + STA s: Cat 0.6a = 60/1.2 -> +20; Bear 0.5a + 0.6s =
  -- 50/1.08 -> +8. Best candidate (Cat) is tried first, middle and last;
  -- missing spec skipped.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 } })
  local agi = 60 / 1.2 / 0.6
  local sta = (50 / 1.08 - 0.5 * agi) / 0.6
  local orders = {
    { "DRUID_FERAL_DPS", "DRUID_GHOST", "DRUID_FERAL_TANK" },
    { "DRUID_FERAL_TANK", "DRUID_FERAL_DPS", "DRUID_GHOST" },
    { "DRUID_GHOST", "DRUID_FERAL_TANK", "DRUID_FERAL_DPS" },
  }
  for _, order in ipairs(orders) do
    local druid = F.player({ guid = "d", name = "Dru", class = "DRUID",
      roleUnclear = true, candidateSpecs = order,
      equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = agi, STA = sta } }) } })
    local v = NS.Rank.Evaluate(item, { druid }, F.data)
    lu.assertEquals(#v.bySpec, 1)
    lu.assertEquals(v.bySpec[1].specId, "DRUID_FERAL_DPS")
    lu.assertAlmostEquals(v.bySpec[1].gainPct, 20, 1e-6)
    lu.assertEquals(#v.byBuild, 1)
    lu.assertEquals(v.byBuild[1].specId, "DRUID_FERAL_DPS")
    lu.assertEquals(#v.unchecked, 0)
  end
end

function TestRank:test_empty_slot_sorts_first_and_unscored()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, unscoredEffect = true })
  local mage = F.player({ guid = "m", name = "Zed", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 40) } })
  local lock = F.player({ guid = "w", name = "Amy", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {} })
  local v = NS.Rank.Evaluate(item, { mage, lock }, F.data)
  lu.assertEquals(names(v.bySpec), { "Amy", "Zed" })
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertEquals(v.outcome, "clear")
  lu.assertTrue(v.unscored)
end

-- ===== Task 17: per-item source check (design 5.5) =====

local HUGE = math.huge

local function near(actual, expected)
  lu.assertEquals(type(actual), "number")
  lu.assertAlmostEquals(actual, expected, 1e-6)
end

local function sdChest() return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } }) end

-- Runs fn with some ns.Defaults overridden, restoring them even on failure.
local function withDefaults(overrides, fn)
  local saved = {}
  for k, v in pairs(overrides) do saved[k] = NS.Defaults[k]; NS.Defaults[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do NS.Defaults[k] = v end
  if not ok then error(err, 0) end
end

local function mageAt(gain, newValue)
  return F.player({ guid = "m", name = "Mage", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, newValue or 100, gain) } })
end

local function lockAt(gain, newValue)
  return F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, newValue or 100, gain) } })
end

function TestRank:test_low_agreement_clear_when_every_source_agrees()
  -- Both specs low agreement: the old rule's margin is 5 x 2 = 10, so a gap of
  -- 8 was a close call. Every Frost/Affliction source weighs SPELL_DAMAGE
  -- alike, so every source says +22 vs +14: the winner wins under every
  -- combination of guides by more than the base margin of 5.
  local data = F.clone(F.data)
  data.Specs.MAGE_FROST.agreement = "low"
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local v = NS.Rank.Evaluate(sdChest(), { lockAt(14), mageAt(22) }, data)
  lu.assertEquals(v.outcome, "clear")
  lu.assertEquals(v.margin, 5)
  lu.assertEquals(names(v.bySpec), { "Mage", "Lock" })
  near(v.bySpec[1].gainLow, 22)
  near(v.bySpec[1].gainHigh, 22)
  near(v.bySpec[2].gainLow, 14)
  near(v.bySpec[2].gainHigh, 14)
end

function TestRank:test_sources_split_on_item_is_close()
  -- Chest SD 50 + SPELL_CRIT 5. The guides dispute crit (fixture): Frost crit
  -- weight 9.8 / 4.2 / 7 (consensus 7), Affliction 8.4 / 2.8 / 5.6 (5.6).
  -- Consensus: mage new 85 -> +20, warlock new 78 -> +12: gap 8 > 5, so the
  -- old rule (high agreement) said clear. Per source the mage's worst case
  -- (71 -> +0.24%) is far below the warlock's best case (92 -> +32%).
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 50, SPELL_CRIT = 5 } })
  local players = { mageAt(20, 85), lockAt(12, 78) }
  local v = NS.Rank.Evaluate(item, players, F.data)
  lu.assertEquals(v.outcome, "close")
  lu.assertEquals(v.margin, 5)
  near(v.bySpec[1].gainPct, 20)
  near(v.bySpec[1].gainLow, 71 / (85 / 1.2) * 100 - 100)
  near(v.bySpec[1].gainHigh, 99 / (85 / 1.2) * 100 - 100)
  near(v.bySpec[2].gainPct, 12)
  near(v.bySpec[2].gainLow, 64 / (78 / 1.12) * 100 - 100)
  near(v.bySpec[2].gainHigh, 92 / (78 / 1.12) * 100 - 100)
  -- control: with one source each (fallback) the consensus gap of 8 is clear
  local single = F.singleSource(F.clone(F.data), "MAGE_FROST", "WARLOCK_AFFLICTION")
  lu.assertEquals(NS.Rank.Evaluate(item, players, single).outcome, "clear")
end

function TestRank:test_range_margin_boundary_is_inclusive()
  -- Bounds taken from different sources. Frost sources rate crit 0 / 1 and
  -- Affliction sources 1 / 0 (scores); SD weight 1 everywhere. Chest SD 100 +
  -- SPELL_CRIT 1 (crit budget 14). Mage old 100 SD -> gains 0 and +14 ->
  -- low 0; warlock old SD x -> high from the crit-rating source.
  local function data()
    local d = F.clone(F.data)
    F.setSources(d, "MAGE_FROST", { { SPELL_DAMAGE = 1 }, { SPELL_DAMAGE = 1, SPELL_CRIT = 1 } })
    F.setSources(d, "WARLOCK_AFFLICTION", { { SPELL_DAMAGE = 1, SPELL_CRIT = 1 }, { SPELL_DAMAGE = 1 } })
    return d
  end
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPELL_CRIT = 1 } })
  -- mage low = 100/m - 1 ; m chosen so low = mageLow (25% by default).
  -- warlock high = 114/x - 1.
  local function run(lockHigh, mageLow)
    local m = 100 / (1 + (mageLow or 25) / 100)
    local mage = F.player({ guid = "m", name = "Mage", equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = m } }) } })
    local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 114 / (1 + lockHigh / 100) } }) } })
    return NS.Rank.Evaluate(item, { mage, lock }, data())
  end
  local v = run(20) -- low 25 - high 20 = 5: exactly the margin -> close
  near(v.bySpec[1].gainLow, 25)
  near(v.bySpec[2].gainHigh, 20)
  lu.assertEquals(v.outcome, "close")
  lu.assertEquals(run(19.5).outcome, "clear") -- 5.5 > 5
  -- low 20.5 vs high 15.5: exactly the margin, computed as 5.0000000000000089;
  -- the consensus gap (+28.9 vs +7.0) is wide, so only the range decides.
  v = run(15.5, 20.5)
  near(v.bySpec[1].gainPct, 107 / (100 / 1.205) * 100 - 100)
  near(v.bySpec[2].gainPct, 105.6 / (114 / 1.155) * 100 - 100)
  lu.assertEquals(v.outcome, "close")
end

function TestRank:test_single_source_spec_in_top_two_uses_old_rule()
  -- Medium agreement on both specs, gains +12 vs +6 (gap 6). Per-item check:
  -- margin 5 -> clear. If either of the top two has fewer than 2 sources the
  -- old rule applies: margin 5 x 1.5 = 7.5 -> close.
  local function run(mutate, players)
    local data = F.clone(F.data)
    data.Specs.MAGE_FROST.agreement = "medium"
    data.Specs.WARLOCK_AFFLICTION.agreement = "medium"
    mutate(data)
    return NS.Rank.Evaluate(sdChest(), players or { mageAt(12), lockAt(6) }, data)
  end
  local v = run(function() end)
  lu.assertEquals(v.outcome, "clear")
  lu.assertEquals(v.margin, 5)
  for _, mutate in ipairs({
    function(d) F.singleSource(d, "WARLOCK_AFFLICTION") end, -- second has one source
    function(d) F.singleSource(d, "MAGE_FROST") end,         -- top has one source
    function(d) d.Specs.WARLOCK_AFFLICTION.sourceWeights = nil end, -- no sources at all
  }) do
    v = run(mutate)
    lu.assertEquals(v.margin, 7.5)
    lu.assertEquals(v.outcome, "close")
  end
  -- without sources an entry's bounds are its consensus gain
  v = run(function(d) d.Specs.WARLOCK_AFFLICTION.sourceWeights = nil end)
  near(v.bySpec[2].gainLow, 6)
  near(v.bySpec[2].gainHigh, 6)
  -- a single entry: its own source count picks the margin
  v = run(function() end, { mageAt(12) })
  lu.assertEquals(v.margin, 5)
  lu.assertEquals(v.outcome, "clear")
  v = run(function(d) F.singleSource(d, "MAGE_FROST") end, { mageAt(12) })
  lu.assertEquals(v.margin, 7.5)
  lu.assertEquals(v.outcome, "clear")
end

function TestRank:test_entries_carry_gain_range()
  -- Empty slot: both bounds math.huge, in both lists.
  local v = NS.Rank.Evaluate(sdChest(), { F.player({ guid = "m", name = "Bare" }) }, F.data)
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertEquals(v.bySpec[1].gainLow, HUGE)
  lu.assertEquals(v.bySpec[1].gainHigh, HUGE)
  lu.assertEquals(v.byBuild[1].gainLow, HUGE)
  lu.assertEquals(v.byBuild[1].gainHigh, HUGE)

  -- A source that reads the worn item as worthless (zeroCurrent) counts as
  -- filling an empty slot: high = math.huge. Frost sources: consensus, and one
  -- without INT. Worn chest: INT only; drop: SD 100 + INT 10.
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", {
    F.data.Specs.MAGE_FROST.scores,
    { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.5 } })
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, INT = 10 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = { CHEST = old("CHEST", "INT", 0.3, 103, 20) } })
  v = NS.Rank.Evaluate(item, { mage }, d)
  lu.assertFalse(v.bySpec[1].emptySlot)
  near(v.bySpec[1].gainPct, 20)
  near(v.bySpec[1].gainLow, 20)
  lu.assertEquals(v.bySpec[1].gainHigh, HUGE)
  near(v.byBuild[1].gainLow, 20)
  lu.assertEquals(v.byBuild[1].gainHigh, HUGE)

  -- R29: a zeroCurrent entry (empty slot by consensus) takes its bounds from
  -- each source's own result: a source rating the drop at nothing gives 0.
  d = F.setSources(F.clone(F.data), "WARLOCK_AFFLICTION", {
    F.data.Specs.WARLOCK_AFFLICTION.scores, { STA = 0.2 } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 } }) } })
  v = NS.Rank.Evaluate(sdChest(), { lock }, d)
  lu.assertTrue(v.bySpec[1].emptySlot)
  near(v.bySpec[1].gainLow, 0)
  lu.assertEquals(v.bySpec[1].gainHigh, HUGE)

  -- A spec without sources: the consensus value, math.huge for an empty slot.
  d = F.clone(F.data)
  d.Specs.WARLOCK_AFFLICTION.sourceWeights = nil
  v = NS.Rank.Evaluate(sdChest(), { F.player({ guid = "w", name = "Bare", class = "WARLOCK",
    lootSpec = "WARLOCK_AFFLICTION" }) }, d)
  lu.assertEquals(v.bySpec[1].gainLow, HUGE)
  lu.assertEquals(v.bySpec[1].gainHigh, HUGE)
end

function TestRank:test_one_guide_rating_empty_slot_top_low_is_close()
  -- R29: the warlock's worn chest is worthless to the consensus (zeroCurrent:
  -- an empty slot, sorted first), but one Affliction guide rates the SD drop
  -- at nothing (gain 0). The mage's +40 therefore beats him under that guide:
  -- not a clear win.
  local zero = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 } }) } })
  local d = F.setSources(F.clone(F.data), "WARLOCK_AFFLICTION", {
    F.data.Specs.WARLOCK_AFFLICTION.scores, { STA = 0.2 } })
  local v = NS.Rank.Evaluate(sdChest(), { zero, mageAt(40) }, d)
  lu.assertEquals(names(v.bySpec), { "Lock", "Mage" })
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertEquals(v.outcome, "close")
  near(v.bySpec[1].gainLow, 0)
  -- control: every guide sees the empty slot -> clear
  v = NS.Rank.Evaluate(sdChest(), { zero, mageAt(40) }, F.data)
  lu.assertEquals(v.bySpec[1].gainLow, HUGE)
  lu.assertEquals(v.outcome, "clear")
end

function TestRank:test_two_consensus_empty_slots_stay_close()
  -- The mage's slot is empty. The warlock's worn chest (INT only) is worthless
  -- to the consensus (zeroCurrent), but both his sources weigh INT, so their
  -- own gains are finite. Two empty slots by consensus stay a close call.
  local d = F.clone(F.data)
  local s = F.clone(d.Specs.WARLOCK_AFFLICTION.scores)
  s.INT = 0.3
  F.setSources(d, "WARLOCK_AFFLICTION", { s, s })
  local bare = F.player({ guid = "m", name = "Amy" })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { INT = 10 } }) } })
  local v = NS.Rank.Evaluate(sdChest(), { bare, lock }, d)
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertTrue(v.bySpec[2].emptySlot)
  near(v.bySpec[2].gainHigh, 100 / 3 * 100 - 100)
  lu.assertEquals(v.outcome, "close")
end

function TestRank:test_empty_slots_under_ranges()
  -- two empty slots: close; empty slot vs a number: clear
  local bareM = F.player({ guid = "m", name = "Amy" })
  local bareW = F.player({ guid = "w", name = "Bob", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION" })
  local v = NS.Rank.Evaluate(sdChest(), { bareM, bareW }, F.data)
  lu.assertEquals(v.margin, 5)
  lu.assertEquals(v.outcome, "close")
  v = NS.Rank.Evaluate(sdChest(), { bareM, lockAt(40) }, F.data)
  lu.assertEquals(v.outcome, "clear")
  -- ... unless one source reads the second's worn item as worthless: under
  -- that guide both fill an empty slot, so the empty slot does not win by the
  -- margin under every combination of guides.
  local d = F.setSources(F.clone(F.data), "WARLOCK_AFFLICTION", {
    F.data.Specs.WARLOCK_AFFLICTION.scores, { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.4 } })
  local staLock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "STA", 0.2, 100, 40) } })
  v = NS.Rank.Evaluate(sdChest(), { bareM, staLock }, d)
  near(v.bySpec[2].gainPct, 40)
  lu.assertEquals(v.bySpec[2].gainHigh, HUGE)
  lu.assertEquals(v.outcome, "close")
end

function TestRank:test_role_unclear_range_comes_from_consensus_choice()
  -- Leather head AGI 100 + DEFENSE 10. Bear disputes DEFENSE (0.7 / 0.3,
  -- consensus 0.5): the drop is worth 55 by consensus, 57 by guide A (Bear
  -- fit 1 everywhere). Cat (no DEFENSE, fit 100/110) is +20 under every source.
  -- Worn AGI a + STA s: Bear consensus +17, guide A +21.3. The consensus
  -- picks Cat; its range is reported.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100, DEFENSE = 10 } })
  local agi = 60 / 1.2 / 0.6
  local sta = (55 / 1.17 - 0.5 * agi) / 0.6
  local druid = F.player({ guid = "d", name = "Dru", class = "DRUID", roleUnclear = true,
    candidateSpecs = { "DRUID_FERAL_TANK", "DRUID_FERAL_DPS" },
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = agi, STA = sta } }) } })
  local bear = NS.Rank.GainRange(druid, item, "DRUID_FERAL_TANK", nil, F.data)
  near(bear.value, 17)
  near(bear.high, 57 / (55 / 1.17) * 100 - 100)
  local v = NS.Rank.Evaluate(item, { druid }, F.data)
  lu.assertEquals(v.bySpec[1].specId, "DRUID_FERAL_DPS")
  near(v.bySpec[1].gainLow, 20)
  near(v.bySpec[1].gainHigh, 20)
end

function TestRank:test_gain_range_build_reading_uses_each_source_scores()
  lu.assertEquals(type(NS.Rank.GainRange), "function")
  -- MM sources: AGI only; AGI + SD 0.8; AGI + SD 0.3. Worn head AGI 100 (60
  -- under every source). Drop: AGI 100 + SD 10.
  local data = F.setSources(F.clone(F.data), "HUNTER_MARKSMANSHIP", {
    { AGI = 0.6 }, { AGI = 0.6, SPELL_DAMAGE = 0.8 }, { AGI = 0.6, SPELL_DAMAGE = 0.3 } })
  local hunter = F.player({ class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, SPELL_DAMAGE = 10 } })
  -- spec reading: consensus 0 (MM has no SD); sources 0, +8/60, +3/60
  local r = NS.Rank.GainRange(hunter, item, "HUNTER_MARKSMANSHIP", nil, data)
  near(r.consensus.gainPct, 0)
  near(r.low, 0)
  near(r.high, 8 / 60 * 100)
  lu.assertNil(r.profile.buildStat)
  -- build reading, share 0.5: each source boosts SD to max(its own score,
  -- share): 0.5, 0.8 (not lowered to 0.5), 0.5 -> +5/60, +8/60, +5/60
  r = NS.Rank.GainRange(hunter, item, "HUNTER_MARKSMANSHIP", { stat = "SPELL_DAMAGE", share = 0.5 }, data)
  near(r.consensus.gainPct, 5 / 60 * 100)
  near(r.low, 5 / 60 * 100)
  near(r.high, 8 / 60 * 100)
  lu.assertEquals(r.profile.buildStat, "SPELL_DAMAGE")
  -- scores are per budget point: HEALING (budget 0.5) rated 0.8 by a source
  -- is weight 0.4 and score 0.8, so a 0.6 share leaves it at 0.8 x 0.5 = 0.4
  data = F.setSources(F.clone(F.data), "HUNTER_MARKSMANSHIP", { { AGI = 0.6, HEALING = 0.8 }, { AGI = 0.6 } })
  local heal = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, HEALING = 10 } })
  r = NS.Rank.GainRange(hunter, heal, "HUNTER_MARKSMANSHIP", { stat = "HEALING", share = 0.6 }, data)
  near(r.low, 3 / 60 * 100)
  near(r.high, 4 / 60 * 100)
  -- sources use the consensus caps: MM caps HIT at 3 and the hunter's other
  -- gear already has 3, so the drop's HIT 2 credits nothing under any source
  data = F.setSources(F.clone(F.data), "HUNTER_MARKSMANSHIP", { { AGI = 0.6, HIT = 0.5 }, { AGI = 0.6 } })
  data.Specs.HUNTER_MARKSMANSHIP.caps = { HIT = 3 }
  local capped = F.player({ class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = {
    HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }), CHEST = F.item({ slot = "CHEST", stats = { HIT = 3 } }) } })
  local hit = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, HIT = 2 } })
  r = NS.Rank.GainRange(capped, hit, "HUNTER_MARKSMANSHIP", nil, data)
  near(r.low, 0)
  near(r.high, 0)
  -- an incomparable reading has no range
  local oh = F.item({ slot = "WEAPON_OH", stats = { AGI = 10 } })
  local twoH = F.player({ class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { MAINHAND = F.item({ slot = "WEAPON_2H", stats = { AGI = 5 } }) } })
  r = NS.Rank.GainRange(twoH, oh, "HUNTER_MARKSMANSHIP", nil, data)
  lu.assertEquals(r.consensus.incomparable, "TWO_HANDER")
  lu.assertNil(r.low)
  lu.assertNil(r.high)
end

-- ===== R30 / R31 (fix round 1) =====

local function paladin(guid, name, worn)
  return F.player({ guid = guid, name = name, class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = worn }) } })
end

function TestRank:test_consensus_outside_range_still_needs_consensus_gap()
  -- R30. Retribution's consensus is not its sources' mean (STR floor-raised).
  -- Plate helm AGI 22.7. Top: worn STR 10 -> consensus 11.35/10 = +13.5%, but
  -- the guides say 12.712/8 = +58.9% and 9.988/7 = +42.7%. Second: worn AGI
  -- 22.7/1.10 -> +10% under every guide. The ranges are 32.7 points apart,
  -- yet the consensus gap shown in chat is 3.5 points: a close call.
  -- Stat fit is switched off (minStatFit 0) to pin the range mechanics
  -- alone; with it on (checked at the end) nothing changes.
  local item = F.item({ slot = "HEAD", armorType = "PLATE", stats = { AGI = 22.7 } })
  local top = paladin("t", "Top", { STR = 10 })
  local second = paladin("s", "Second", { AGI = 22.7 / 1.10 })
  local far = paladin("s", "Second", { AGI = 22.7 / 1.05 })
  withDefaults({ minStatFit = 0 }, function()
    local v = NS.Rank.Evaluate(item, { top, second }, F.data)
    lu.assertEquals(names(v.bySpec), { "Top", "Second" })
    near(v.bySpec[1].gainPct, 13.5)
    near(v.bySpec[1].gainLow, 0.44 * 22.7 / 7 * 100 - 100)
    near(v.bySpec[1].gainHigh, 0.56 * 22.7 / 8 * 100 - 100)
    near(v.bySpec[2].gainHigh, 10)
    lu.assertEquals(v.margin, 5)
    lu.assertEquals(v.outcome, "close")
    -- control: a second at +5 leaves an 8.5-point consensus gap -> clear
    lu.assertEquals(NS.Rank.Evaluate(item, { top, far }, F.data).outcome, "clear")
  end)
  -- R34: every Retribution guide values AGI (score >= 0.25), so the helm is
  -- a good fit under each and the fit changes nothing.
  local v = NS.Rank.Evaluate(item, { top, second }, F.data)
  near(v.bySpec[1].statFit, 1)
  near(v.bySpec[1].gainLow, 0.44 * 22.7 / 7 * 100 - 100)
  lu.assertEquals(v.outcome, "close")
  lu.assertEquals(NS.Rank.Evaluate(item, { top, far }, F.data).outcome, "clear")
end

function TestRank:test_range_dominance_covers_every_entry()
  -- R31. SD chest. Mage +30 and warlock +20 under every guide. A second
  -- mage's worn chest carries SPELL_CRIT, which the Frost guides dispute
  -- (weights 9.8 / 4.2, consensus 7): +19 by consensus, [+5.8, +36] by guide.
  -- Under the guide that rates crit low he (+36) beats the first mage (+30):
  -- not clear, although the second entry is 10 points behind.
  local crit = (100 / 1.19 - 100 / 1.36) / 2.8
  local sd = 100 / 1.36 - 4.2 * crit
  local mage2 = F.player({ guid = "n", name = "Mage2", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = sd, SPELL_CRIT = crit } }) } })
  local v = NS.Rank.Evaluate(sdChest(), { mageAt(30), lockAt(20), mage2 }, F.data)
  lu.assertEquals(names(v.bySpec), { "Mage", "Lock", "Mage2" })
  near(v.bySpec[3].gainPct, 19)
  near(v.bySpec[3].gainLow, 100 / (sd + 9.8 * crit) * 100 - 100)
  near(v.bySpec[3].gainHigh, 36)
  lu.assertEquals(v.outcome, "close")
  -- control: without the second mage the first wins under every guide
  lu.assertEquals(NS.Rank.Evaluate(sdChest(), { mageAt(30), lockAt(20) }, F.data).outcome, "clear")
end

function TestRank:test_range_dominance_holds_after_a_jit_trace_of_two_empty_slots()
  -- R31 under LuaJIT (the test runner and the local simulator; the game's Lua has no JIT). The top's low and
  -- another's high both read an empty slot (math.huge): not dominated. The check once got that from huge minus
  -- huge being NaN, and LuaJIT 2.1 compiles a trace recorded on a NaN comparison with the guard of the opposite
  -- outcome: once the check's own trace was recorded on that case, every later call said "not dominated" and
  -- clear wins came out close. Which call got traced depended on the JIT's hot counters, which differ per
  -- process: the occasional red runs. Here the check is entered straight from a function the JIT skips, so its
  -- trace is recorded on the two empty slots every time; a clear win must stay clear afterwards. The trace
  -- guards on the shape of the tables it was recorded on, so the empty slots are set on a real verdict's entries.
  -- The check is local to Rank; it is reached through Evaluate's upvalue of the same name.
  local rangesDominate
  local i = 1
  while true do
    local name, value = debug.getupvalue(NS.Rank.Evaluate, i)
    if name == nil then break end
    if name == "rangesDominate" then rangesDominate = value end
    i = i + 1
  end
  lu.assertEquals(type(rangesDominate), "function", "Rank.Evaluate has no upvalue named rangesDominate")
  local jit = rawget(_G, "jit")
  if jit then
    jit.flush() -- no trace of the check left by earlier tests
    jit.on(rangesDominate) -- nor a blacklisting
  end
  local v = NS.Rank.Evaluate(sdChest(), { mageAt(30), lockAt(20) }, F.data)
  lu.assertEquals(v.outcome, "clear") -- +30 vs +20 under every guide
  local top, other = v.bySpec[1], v.bySpec[2]
  local low, high = top.gainLow, other.gainHigh
  local dominated = 0
  local function warm()
    top.gainLow, other.gainHigh = HUGE, HUGE
    for _ = 1, 300 do
      if rangesDominate(v.bySpec) then dominated = dominated + 1 end
    end
    top.gainLow, other.gainHigh = low, high
  end
  if jit then jit.off(warm) end -- interpreted, so the check gets its own trace, recorded on the empty slots
  local ok, err = pcall(function()
    warm()
    lu.assertEquals(dominated, 0)
    lu.assertTrue(rangesDominate(v.bySpec)) -- the same entries, back to +30 vs +20
    lu.assertEquals(NS.Rank.Evaluate(sdChest(), { mageAt(30), lockAt(20) }, F.data).outcome, "clear")
  end)
  if jit then jit.flush() end -- leave later tests no trace recorded here
  if not ok then error(err, 0) end
end

-- ===== Task 18: stat fit (design 5.4, R33) =====

-- The owner's example: a ring of stamina and bonus armor with a sliver of
-- INT. Frost values it at 1.5 (INT 0.3); R34 fit: stamina is neutral, so INT
-- 5 of the 11 counted budget points (bonus armor 60 x 0.1): 5/11, poor. A
-- Protection warrior values it at 15 (STA 12 + ARMOR_BONUS 60 x 0.05), fit
-- 18/23 (R39: stamina and bonus armor valued, INT not).
local function band() return F.item({ slot = "FINGER", stats = { STA = 12, INT = 5, ARMOR_BONUS = 60 },
  name = "Band", link = "[Band]" }) end

-- A mage whose weaker ring is worth 1.5 / (1 + gain/100) to Frost.
local function ringMage(guid, name, gain)
  return F.player({ guid = guid, name = name, equipped = {
    FINGER1 = old("FINGER1", "INT", 0.3, 1.5, gain), FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
end

local function tank(gain)
  return F.player({ guid = "t", name = "Tank", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = old("FINGER1", "STA", 1.0, 15, gain), FINGER2 = F.item({ slot = "FINGER", stats = { STA = 40 } }) } })
end

function TestRank:test_poor_fit_upgrade_is_not_listed()
  local v = NS.Rank.Evaluate(band(), { ringMage("m", "Mage", 50), tank(20) }, F.data)
  lu.assertEquals(names(v.bySpec), { "Tank" })
  lu.assertEquals(names(v.byBuild), { "Tank" })
  near(v.bySpec[1].gainPct, 20)
  near(v.bySpec[1].statFit, 18 / 23)
  near(v.byBuild[1].statFit, 18 / 23)
  lu.assertEquals(v.poorFit, { "Mage" })
  lu.assertEquals(v.outcome, "clear")
  -- alone, the mage's +50% is no upgrade at all
  v = NS.Rank.Evaluate(band(), { ringMage("m", "Mage", 50) }, F.data)
  lu.assertEquals(v.outcome, "none")
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertEquals(v.poorFit, { "Mage" })
  -- control: a good-fit verdict has an empty poorFit list
  lu.assertEquals(NS.Rank.Evaluate(sdChest(), { mageAt(20) }, F.data).poorFit, {})
end

function TestRank:test_poor_fit_list_only_holds_real_gains()
  -- +2 is no upgrade whatever its fit: not "dropped only because of fit"
  local v = NS.Rank.Evaluate(band(), { ringMage("m", "Mage", 2) }, F.data)
  lu.assertEquals(v.poorFit, {})
  -- an empty ring slot with a poor fit is listed as poor fit
  local bare = F.player({ guid = "b", name = "Bare", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  v = NS.Rank.Evaluate(band(), { bare }, F.data)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(v.poorFit, { "Bare" })
  -- the gain test is inclusive: exactly +5 counts
  lu.assertEquals(NS.Rank.Evaluate(band(), { ringMage("m", "Mage", 5) }, F.data).poorFit, { "Mage" })
  lu.assertEquals(NS.Rank.Evaluate(band(), { ringMage("m", "Mage", 4.9) }, F.data).poorFit, {})
end

function TestRank:test_poor_fit_order_dedupe_and_listed_players()
  -- input order, each name once
  local zed, amy = ringMage("z", "Zed", 50), ringMage("a", "Amy", 30)
  local v = NS.Rank.Evaluate(band(), { zed, amy, zed }, F.data)
  lu.assertEquals(v.poorFit, { "Zed", "Amy" })
  -- a player listed by build is left out. Stacker: 4 bonus-armor pieces
  -- (ARMOR_BONUS build, share 4/6, score 2/3 -> valued) -> build fit 1 and a
  -- big gain.
  local stacker = ringMage("s", "Stacker", 50)
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do
    stacker.equipped[slot] = F.item({ slot = slot, stats = { ARMOR_BONUS = 10 } })
  end
  v = NS.Rank.Evaluate(band(), { stacker, zed }, F.data)
  lu.assertEquals(names(v.bySpec), {})
  lu.assertEquals(names(v.byBuild), { "Stacker" })
  near(v.byBuild[1].statFit, 1)
  lu.assertEquals(v.poorFit, { "Zed" })
  -- players without a GUID are handled too
  stacker.guid, zed.guid = nil, nil
  lu.assertEquals(NS.Rank.Evaluate(band(), { stacker, zed }, F.data).poorFit, { "Zed" })
end

function TestRank:test_poor_fit_respects_the_tier_rule()
  -- Cloth head SD 100 + AGI 10: Frost fit 100/110; MM fit 10/110 (poor). The
  -- hunter (tier 2 for cloth) gains +900% raw. With a tier-1 real upgrade he
  -- would be dropped anyway, so he is not "dropped only because of fit".
  local item = F.item({ slot = "HEAD", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, AGI = 10 } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 1 } }) } })
  local function mage(gain)
    return F.player({ guid = "m", name = "Mage", equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 100, gain) } })
  end
  local v = NS.Rank.Evaluate(item, { hunter, mage(20) }, F.data)
  lu.assertEquals(names(v.bySpec), { "Mage" })
  lu.assertEquals(v.poorFit, {})
  -- no tier-1 real upgrade: only the fit keeps the hunter out
  v = NS.Rank.Evaluate(item, { hunter, mage(2) }, F.data)
  lu.assertEquals(names(v.bySpec), {})
  lu.assertEquals(v.poorFit, { "Hunt" })
end

function TestRank:test_poor_fit_tier1_upgrade_does_not_hide_tier2()
  -- R33: a tier-1 "upgrade" with a poor fit is no real upgrade, so it does
  -- not push a tier-2 real upgrade off the list. Cloth head AGI 100 + SD 5:
  -- MM fit 100/105; Frost fit 5/105 (the mage's +100% is raw only).
  local item = F.item({ slot = "HEAD", armorType = "CLOTH", stats = { AGI = 100, SPELL_DAMAGE = 5 } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 30) } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 5, 100) } })
  local v = NS.Rank.Evaluate(item, { hunter, mage }, F.data)
  lu.assertEquals(names(v.bySpec), { "Hunt" })
  lu.assertEquals(v.bySpec[1].tier, 2)
  lu.assertEquals(v.poorFit, { "Mage" })
end

function TestRank:test_source_fit_bounds_the_range()
  -- R33: each source's reading is fit-adjusted under that source's profile.
  -- Ring SD 10 + INT 10. Frost sources: SD 1.0 / INT 0.3 (both valued, fit
  -- 1) and SD 0.2 / INT 0.2 (neither valued, fit 0). Mage's weaker ring
  -- SD 13/1.2: consensus +20%; the poor-fit source reads +85% raw, adjusted
  -- to 0.
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", {
    { SPELL_DAMAGE = 1.0, INT = 0.3 }, { SPELL_DAMAGE = 0.2, INT = 0.2 } })
  local ring = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10, INT = 10 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 13 / 1.2 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 100 } }) } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 / 1.1 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 100 } }) } })
  local r = NS.Rank.GainRange(mage, ring, "MAGE_FROST", nil, d)
  near(r.fit, 1)
  near(r.value, 20)
  near(r.low, 0)
  near(r.high, 20)
  local v = NS.Rank.Evaluate(ring, { mage, lock }, d)
  lu.assertEquals(names(v.bySpec), { "Mage", "Lock" })
  near(v.bySpec[1].gainLow, 0)
  near(v.bySpec[2].gainHigh, 10)
  -- the consensus gap (20 vs 10) is clear; under the poor-fit guide the
  -- mage gains nothing: a close call
  lu.assertEquals(v.outcome, "close")
  lu.assertEquals(NS.Rank.Evaluate(ring, { mage, lock }, F.data).outcome, "clear")
end

function TestRank:test_source_poor_fit_empty_slot_is_zero()
  -- A source that reads the worn ring as worthless fills an "empty slot", but
  -- with a poor fit under that source it counts 0, not math.huge. Frost
  -- sources: the consensus, and SD 0.2 only (ring fit 0). Worn ring INT 10.
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", { F.data.Specs.MAGE_FROST.scores, { SPELL_DAMAGE = 0.2 } })
  local ring = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10, INT = 10 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { INT = 10 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 100 } }) } })
  local r = NS.Rank.GainRange(mage, ring, "MAGE_FROST", nil, d)
  near(r.value, 13 / 3 * 100 - 100)
  near(r.low, 0)
  near(r.high, 13 / 3 * 100 - 100)
end

function TestRank:test_role_unclear_best_spec_uses_fit()
  -- Mail head HEALING 100 + AGI 10. Enh: worn AGI 1 -> +900% raw, fit 10/60
  -- (poor). Resto: +25%, fit 50/60. The fit-adjusted values pick Resto.
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { HEALING = 100, AGI = 10 } })
  local shaman = F.player({ guid = "s", name = "Shamy", class = "SHAMAN", roleUnclear = true,
    candidateSpecs = { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" },
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 1, HEALING = 80 } }) } })
  local v = NS.Rank.Evaluate(item, { shaman }, F.data)
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].specId, "SHAMAN_RESTORATION")
  near(v.bySpec[1].gainPct, 25)
  near(v.bySpec[1].statFit, 50 / 60)
  lu.assertEquals(v.byBuild[1].specId, "SHAMAN_RESTORATION")
  lu.assertEquals(v.poorFit, {})
end

function TestRank:test_poor_fit_per_reading()
  -- Spec reading only: worn FINGER1 INT 1/0.3 + AGI 20, four AGI pieces (AGI
  -- build, share 5/6; stamina, used here before, is never a build: R47). A
  -- SPI + INT ring: by spec +50% raw, fit 5/17; by build the AGI-rich
  -- FINGER1 outvalues FINGER2, which is replaced: -87.5%.
  local ring = F.item({ slot = "FINGER", stats = { SPI = 12, INT = 5 } })
  local a = F.player({ guid = "a", name = "SpecOnly", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { INT = 1 / 0.3, AGI = 20 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do a.equipped[slot] = F.item({ slot = slot, stats = { AGI = 10 } }) end
  local v = NS.Rank.Evaluate(ring, { a }, F.data)
  near(NS.Rank.GainRange(a, ring, "MAGE_FROST", nil, F.data).consensus.gainPct, 50)
  near(NS.Rank.GainRange(a, ring, "MAGE_FROST", NS.Build.Detect(a, "MAGE_FROST", F.data), F.data).consensus.gainPct, -87.5)
  lu.assertEquals(v.poorFit, { "SpecOnly" })
  -- Build reading only: ring SPI 2 + INT 1 + bonus armor 60, by spec +2% (no
  -- upgrade). Four SPI pieces among nine (SPI build, share 4/9) make it
  -- +304% by build; there SPI is valued, but bonus armor (6 of 9 budget
  -- points) is not: fit 3/9. The three STA pieces only dilute the share.
  local sring = F.item({ slot = "FINGER", stats = { SPI = 2, INT = 1, ARMOR_BONUS = 60 } })
  local b = F.player({ guid = "b", name = "BuildOnly", equipped = {
    FINGER1 = old("FINGER1", "INT", 0.3, 0.3, 2), FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do b.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  for _, slot in ipairs({ "HANDS", "WAIST", "FEET" }) do b.equipped[slot] = F.item({ slot = slot, stats = { STA = 1 } }) end
  v = NS.Rank.Evaluate(sring, { b }, F.data)
  local r = NS.Rank.GainRange(b, sring, "MAGE_FROST", NS.Build.Detect(b, "MAGE_FROST", F.data), F.data)
  lu.assertEquals(r.profile.buildStat, "SPI")
  lu.assertTrue(r.consensus.gainPct > 300)
  near(r.fit, 3 / 9)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertEquals(v.poorFit, { "BuildOnly" })
end

function TestRank:test_sourceless_range_is_fit_adjusted()
  -- Without sources both bounds are the fit-adjusted consensus value.
  local d = F.clone(F.data)
  d.Specs.MAGE_FROST.sourceWeights = nil
  local r = NS.Rank.GainRange(ringMage("m", "Mage", 50), band(), "MAGE_FROST", nil, d)
  near(r.consensus.gainPct, 50)
  near(r.value, 0)
  near(r.low, 0)
  near(r.high, 0)
end

-- ===== R38: class fit is for accusations; Rank keeps spec fit =====

-- One Combat guide weighs HASTE at score 0.2 (2.8 per 1%, budget 14): at
-- least classLowScore (0.15), so class fit values it, and under the spec
-- cutoff buildLowScore (0.25), so spec fit does not.
local function hasteData()
  local d = F.clone(F.data)
  d.Specs.ROGUE_COMBAT.sourceWeights[3].weights.HASTE = 0.2 * 14
  return d
end

function TestRank:test_rank_keeps_spec_fit()
  -- Ring AGI 10 + HASTE 1%: spec fit 10/24 (poor), class fit 1. The rogue's
  -- weaker ring is worth 6/1.4: +40% by consensus.
  local d = hasteData()
  local ring = F.item({ slot = "FINGER", stats = { AGI = 10, HASTE = 1 } })
  local rog = F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    FINGER1 = old("FINGER1", "AGI", 0.6, 6, 40), FINGER2 = F.item({ slot = "FINGER", stats = { AGI = 40 } }) } })
  local v = NS.Rank.Evaluate(ring, { rog }, d)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertEquals(v.poorFit, { "Rog" })
  local spec = NS.Rank.GainRange(rog, ring, "ROGUE_COMBAT", nil, d)
  near(spec.fit, 10 / 24)
  near(spec.value, 0)
  near(spec.high, 0)
  local class = NS.Rank.GainRange(rog, ring, "ROGUE_COMBAT", nil, d, true)
  near(class.fit, 1)
  near(class.value, 40)
  near(class.low, 40)
  near(class.high, 8.8 /(6 / 1.4) * 100 - 100) -- the HASTE guide
  lu.assertEquals(class.consensus.gainPct, spec.consensus.gainPct)
end

function TestRank:test_gain_range_real_flags()
  -- anyReal / allReal: some / every comparable source is a real upgrade by
  -- ns.Fit.IsReal under the reading's fit. Frost guides: SD 1.0 / INT 0.3
  -- (fit 1, +20%) and SD 0.2 / INT 0.2 (fit 0: not real).
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", {
    { SPELL_DAMAGE = 1.0, INT = 0.3 }, { SPELL_DAMAGE = 0.2, INT = 0.2 } })
  local ring = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10, INT = 10 } })
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 13 / 1.2 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 100 } }) } })
  local r = NS.Rank.GainRange(mage, ring, "MAGE_FROST", nil, d)
  lu.assertTrue(r.anyReal)
  lu.assertFalse(r.allReal)
  -- class fit (the mage class values SD and INT) makes both guides real
  r = NS.Rank.GainRange(mage, ring, "MAGE_FROST", nil, d, true)
  lu.assertTrue(r.anyReal)
  lu.assertTrue(r.allReal)
  -- no source at all: both flags are the consensus test
  d.Specs.MAGE_FROST.sourceWeights = nil
  r = NS.Rank.GainRange(mage, ring, "MAGE_FROST", nil, d)
  lu.assertTrue(r.anyReal)
  lu.assertTrue(r.allReal)
  local flat = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 13 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 100 } }) } })
  r = NS.Rank.GainRange(flat, ring, "MAGE_FROST", nil, d)
  lu.assertFalse(r.anyReal)
  lu.assertFalse(r.allReal)
  -- incomparable: nothing is real
  local oh = F.item({ slot = "WEAPON_OH", stats = { SPELL_DAMAGE = 10 } })
  local twoH = F.player({ guid = "m", name = "Mage", equipped = { MAINHAND = F.item({ slot = "WEAPON_2H", stats = { INT = 5 } }) } })
  r = NS.Rank.GainRange(twoH, oh, "MAGE_FROST", nil, F.data)
  lu.assertFalse(r.anyReal)
  lu.assertFalse(r.allReal)
end

-- I1 / R48: a real upgrade by build only is not "no clear upgrade". Robe SD
-- 100 + SPI 50; the mage stacks SPI (build share 1): by spec +2%, by build
-- +18% (the test_reputation build fixture).
function TestRank:test_build_only_upgrade_is_a_split()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 } })
  local s = 150 / 1.18 - 100 / 1.02
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = s } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do mage.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  local v = NS.Rank.Evaluate(item, { mage }, F.data)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(names(v.byBuild), { "Mage" })
  near(v.byBuild[1].gainPct, 18)
  lu.assertEquals(v.outcome, "split")
  -- control: without the build both lists are empty -> none
  local plain = F.player({ guid = "m", name = "Mage", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02 } }) } })
  lu.assertEquals(NS.Rank.Evaluate(item, { plain }, F.data).outcome, "none")
end

-- Pawn Forever bands: Rank values the item by the band of the player's level.
function TestRank:test_profile_uses_player_level()
  local old = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 10 } })
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { INT = 10 } })
  -- level 60: INT 0.3 x 10 = 3 against SPELL_DAMAGE 1.0 x 10 = 10, a loss
  local p60 = F.player({ level = 60, equipped = { CHEST = old } })
  lu.assertTrue(NS.Rank.GainRange(p60, item, "MAGE_FROST", nil, F.data).consensus.gainPct < 0)
  -- level 59: INT 0.9 x 10 = 9 against SPELL_DAMAGE 0.2 x 10 = 2, a gain
  local p59 = F.player({ level = 59, equipped = { CHEST = old } })
  lu.assertTrue(NS.Rank.GainRange(p59, item, "MAGE_FROST", nil, F.data).consensus.gainPct > 0)
end

-- Owner's ruling (2026-12-03): stat fit reads the level-60 band, the gain the player's band. Frost's leveling
-- band scores SPELL_DAMAGE 0.2 (under buildLowScore), its level-60 band 1.0: a spell damage item is a good fit at
-- level 59, and its gain is still the leveling band's.
function TestRank:test_fit_reads_level_60_band_gain_reads_players_band()
  local old = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 10 } })
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 20 } })
  local p59 = F.player({ level = 59, equipped = { CHEST = old } })
  local r = NS.Rank.GainRange(p59, item, "MAGE_FROST", nil, F.data)
  lu.assertAlmostEquals(r.fit, 1, 1e-9)
  lu.assertTrue(r.allReal)
  local leveling = NS.Build.Profile("MAGE_FROST", nil, F.data, 59)
  lu.assertAlmostEquals(r.consensus.gainPct, NS.Gain.Compute(p59, item, leveling, F.data).gainPct, 1e-9)
  lu.assertTrue(NS.Fit.StatFit(item.stats, leveling, F.data) < NS.Defaults.minStatFit) -- the old reading
end

-- Rank.PlayerGain: one player's best gain, by the same entries Evaluate ranks.
local function gainChest() return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } }) end

local function gainMage(gain, overrides)
  local p = F.player({ guid = "m", name = "Kaelith",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, gain) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

function TestRank:test_playergain_matches_the_verdict_entry()
  local item = gainChest()
  local lock = F.player({ guid = "w", name = "Zed", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 22) } })
  local v = NS.Rank.Evaluate(item, { gainMage(9), lock }, F.data)
  local g = NS.Rank.PlayerGain(lock, item, F.data)
  lu.assertEquals(g.specId, v.bySpec[1].specId)
  lu.assertAlmostEquals(g.gainPct, v.bySpec[1].gainPct, 1e-9)
  lu.assertEquals(g.specId, "WARLOCK_AFFLICTION")
  lu.assertAlmostEquals(g.gainPct, 22, 1e-6)
  lu.assertIs(g.guess, false)
  lu.assertEquals(#v.byBuild, 2)
  lu.assertAlmostEquals(g.buildGainPct, v.byBuild[1].gainPct, 1e-9)
end

function TestRank:test_playergain_has_no_real_upgrade_filter()
  local item = gainChest()
  local p = gainMage(2)
  local v = NS.Rank.Evaluate(item, { p }, F.data)
  lu.assertEquals(#v.bySpec, 0) -- +2 is not a real upgrade
  local g = NS.Rank.PlayerGain(p, item, F.data)
  lu.assertAlmostEquals(g.gainPct, 2, 1e-6)
end

function TestRank:test_playergain_nil_cases()
  local item = gainChest()
  lu.assertNil(NS.Rank.PlayerGain(gainMage(2, { inspected = false }), item, F.data), "not inspected")
  local noSpec = gainMage(2)
  noSpec.lootSpec = nil -- an override of nil would be skipped by the builder
  lu.assertNil(NS.Rank.PlayerGain(noSpec, item, F.data), "no usable spec")
  lu.assertNil(NS.Rank.PlayerGain(gainMage(2, { lootSpec = "NO_SUCH_SPEC" }), item, F.data), "spec not in the data")
  lu.assertNil(NS.Rank.PlayerGain(gainMage(2), F.item({ slot = "CHEST", armorType = "PLATE",
    stats = { SPELL_DAMAGE = 100 } }), F.data), "cannot use")
end

function TestRank:test_playergain_undeclared_uses_candidate_specs_and_flags_guess()
  local item = F.item({ slot = "CHEST", armorType = "MAIL", stats = { HEALING = 100 } })
  local p = F.player({ guid = "s", name = "Shaman", class = "SHAMAN", lootSpec = nil, roleUnclear = true,
    candidateSpecs = { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" },
    equipped = { CHEST = old("CHEST", "HEALING", 1, 100, 8) } })
  local g = NS.Rank.PlayerGain(p, item, F.data)
  lu.assertEquals(g.specId, "SHAMAN_RESTORATION")
  lu.assertAlmostEquals(g.gainPct, 8, 1e-6)
  lu.assertIs(g.guess, true)
end

function TestRank:test_rank_before_is_the_list_order()
  -- a gain order, an empty slot (first), and a name tie-break
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local mage = F.player({ guid = "m", name = "Kaelith", equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 22) } })
  local lock = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 9) } })
  local bare = F.player({ guid = "b", name = "Zed", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION" })
  local v = NS.Rank.Evaluate(item, { lock, mage, bare }, F.data)
  lu.assertEquals(#v.bySpec, 3)
  lu.assertEquals(names(v.bySpec), { "Zed", "Kaelith", "Lock" })
  for i = 1, #v.bySpec - 1 do
    lu.assertTrue(NS.Rank.Before(v.bySpec[i], v.bySpec[i + 1]))
    lu.assertFalse(NS.Rank.Before(v.bySpec[i + 1], v.bySpec[i]))
  end
  -- equal gains fall back to the name
  local a = { player = { name = "Aa" }, emptySlot = false, gainPct = 5 }
  local b = { player = { name = "Bb" }, emptySlot = false, gainPct = 5 }
  lu.assertTrue(NS.Rank.Before(a, b))
  lu.assertFalse(NS.Rank.Before(b, a))
end
