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
  -- gains 12 vs 9: gap 3. medium agreement -> margin 5 * 1.5 = 7.5 -> close
  local data = F.clone(F.data)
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
    local data = F.clone(F.data)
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
  -- Mail head AGI 100 + HEALING 10. Shaman wears a pure-AGI head: under Resto
  -- the current item is worth 0 (zeroCurrent), so that spec must be skipped;
  -- under Enh the item is +0%, not real. Hunter +160% is top.
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, HEALING = 10 } })
  local shaman = F.player({ guid = "s", name = "Shamy", class = "SHAMAN", roleUnclear = true,
    candidateSpecs = { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" },
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 160) } })
  local v = NS.Rank.Evaluate(item, { shaman, hunter }, F.data)
  lu.assertEquals(names(v.bySpec), { "Hunt" })
  lu.assertEquals(names(v.byBuild), { "Hunt" })
  -- a player with a known (non-unclear) spec keeps the empty-slot reading
  local resto = F.player({ guid = "r", name = "Resto", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = shaman.equipped })
  v = NS.Rank.Evaluate(item, { resto }, F.data)
  lu.assertTrue(v.bySpec[1].emptySlot)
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
  -- Cloth HEAD with SD 100 (mage value 100) and AGI 100 (hunter MM value 60).
  -- Mage is tier 1 (cloth primary), hunter tier 2 (primary mail).
  local item = F.item({ slot = "HEAD", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, AGI = 100 } })
  local function build(mageGain)
    local mage = F.player({ guid = "m", name = "Mage", equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 100, mageGain) } })
    local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
      equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 30) } })
    return NS.Rank.Evaluate(item, { mage, hunter }, F.data)
  end
  local v = build(4) -- mage +4 is not a real upgrade
  lu.assertEquals(names(v.bySpec), { "Hunt" })
  lu.assertEquals(v.bySpec[1].tier, 2)
  v = build(10)
  lu.assertEquals(names(v.bySpec), { "Mage" })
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
  -- Mail HEAD AGI 100 (enh 60) HEALING 100 (resto 50). Enh old +8, resto old +20.
  -- Best candidate (resto) is tried first, middle and last; missing spec skipped.
  local item = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 100, HEALING = 100 } })
  local orders = {
    { "SHAMAN_RESTORATION", "SHAMAN_GHOST", "SHAMAN_ENHANCEMENT" },
    { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION", "SHAMAN_GHOST" },
    { "SHAMAN_GHOST", "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" },
  }
  for _, order in ipairs(orders) do
    local shaman = F.player({ guid = "s", name = "Shamy", class = "SHAMAN",
      roleUnclear = true, candidateSpecs = order,
      equipped = { HEAD = F.item({ slot = "HEAD", stats = {
        AGI = 60 / 1.08 / 0.6, HEALING = 50 / 1.20 / 0.5 } }) } })
    local v = NS.Rank.Evaluate(item, { shaman }, F.data)
    lu.assertEquals(#v.bySpec, 1)
    lu.assertEquals(v.bySpec[1].specId, "SHAMAN_RESTORATION")
    lu.assertAlmostEquals(v.bySpec[1].gainPct, 20, 1e-6)
    lu.assertEquals(#v.byBuild, 1)
    lu.assertEquals(v.byBuild[1].specId, "SHAMAN_RESTORATION")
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
