local lu = require("luaunit")
local F = require("fixtures")

TestReputation = {}

local R = function() return NS.Reputation end
local DAY = 86400
local CTX = { time = 1000, instance = "Karazhan" }

-- Old equipped item whose single `stat` makes the replaced slot worth
-- newValue / (1 + gain/100) to a spec weighing `stat` at `weight`; the new
-- item (worth newValue) is then exactly `gain` percent better.
local function old(slot, stat, weight, newValue, gain, extra)
  local stats = { [stat] = newValue / (1 + gain / 100) / weight }
  for k, v in pairs(extra or {}) do stats[k] = v end
  return F.item({ slot = slot, stats = stats, name = "Old " .. slot })
end

-- Cloth CHEST, SPELL_DAMAGE 100. Frost/Afflic weight SD 1.0 -> value 100 each.
local function chest() return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 },
  name = "Robe", link = "[Robe]" }) end

local function mage(gain, overrides)
  local p = F.player({ guid = "m", name = "Roller" })
  if gain then p.equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, gain) } end
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

local function lock(gain)
  return F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, gain) } })
end

local function eval(item, players, data)
  return NS.Rank.Evaluate(item, players, data or F.data)
end

function TestReputation:test_needed_over_bigger_upgrade()
  -- roller mage +2 (2 < 5), warlock +22 (>= 15). margin = 5 (high agreement).
  -- gap = 22 - 2 = 20 > 5. Offense.
  local item, roller = chest(), mage(2)
  local v = eval(item, { roller, lock(22) })
  lu.assertFalse(R().IsExempt("m", v))
  local o = R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  lu.assertEquals(o.specSource, "talents")
  lu.assertEquals(o.itemName, "Robe")
  lu.assertEquals(o.itemLink, "[Robe]")
  lu.assertEquals(o.time, 1000)
  lu.assertEquals(o.instance, "Karazhan")
  lu.assertIs(o.won, true)
  lu.assertAlmostEquals(o.rollerGain, 2, 1e-6)
  lu.assertEquals(o.best.name, "Lock")
  lu.assertEquals(o.best.class, "WARLOCK")
  lu.assertEquals(o.best.specId, "WARLOCK_AFFLICTION")
  lu.assertAlmostEquals(o.best.gainPct, 22, 1e-6)
  lu.assertEquals(o.best.emptySlot, false)
  local lost = R().EvaluateBiggerUpgrade(roller, false, v, F.data, CTX)
  lu.assertIs(lost.won, false)
end

function TestReputation:test_close_call_never_counts()
  -- roller +2, warlock +6: 6 < 15 (not a big upgrade); gap 4 <= margin 5.
  local item, roller = chest(), mage(2)
  local v = eval(item, { roller, lock(6) })
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  -- big-upgrade test alone: warlock +14.9 is just under 15 -> nil
  v = eval(item, { roller, lock(14.9) })
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  -- and +15 exactly is enough (tolerance favours the roller only at roller side;
  -- 15 >= 15 - tol holds)
  v = eval(item, { roller, lock(15) })
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

function TestReputation:test_exempt_when_nobody_else_gains()
  -- enhancement-spec shaman needs a healing-only leather helm. Nobody else
  -- can use/benefit (no healer): bySpec/byBuild contain no other player.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 50, 10) } })
  local m = mage(2)
  local v = eval(item, { sham, m })
  lu.assertTrue(R().IsExempt("s", v))
  lu.assertNil(R().EvaluateBiggerUpgrade(sham, true, v, F.data, CTX))
  -- not exempt once someone else gains
  local item2 = chest()
  local v2 = eval(item2, { mage(2), lock(22) })
  lu.assertFalse(R().IsExempt("m", v2))
  -- only the roller himself in the list -> exempt
  local v3 = eval(item2, { mage(30), lock(1) }) -- warlock +1 is not real
  lu.assertTrue(R().IsExempt("m", v3))
  lu.assertTrue(R().IsExempt("m", eval(item2, { mage(30) })))
end

function TestReputation:test_incomplete_data_records_nothing()
  -- identical to the offense scenario plus one uninspected player who could
  -- use the item -> verdict.unchecked non-empty -> nil.
  local item, roller = chest(), mage(2)
  local ghost = F.player({ guid = "g", name = "Ghost", inspected = false })
  local v = eval(item, { roller, lock(22), ghost })
  lu.assertEquals(#v.unchecked, 1)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  -- roller not inspected -> nil too
  local r2 = mage(2, { inspected = false })
  v = eval(item, { r2, lock(22) })
  lu.assertNil(R().EvaluateBiggerUpgrade(r2, true, v, F.data, CTX))
end

function TestReputation:test_role_unclear_roller_never_offends()
  -- candidateSpecs keeps the roller out of `unchecked`, so only roleUnclear
  -- stops the offense.
  local item = chest()
  local roller = mage(2, { roleUnclear = true, candidateSpecs = { "MAGE_FROST" } })
  local v = eval(item, { roller, lock(22) })
  lu.assertEquals(#v.unchecked, 0)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  local ok = mage(2)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(ok, true, eval(item, { ok, lock(22) }), F.data, CTX))
end

function TestReputation:test_build_reading_protects_roller()
  -- Item: SPELL_DAMAGE 100 + SPI 50. Frost scores no SPI (weight 0).
  -- Roller old chest: SD = 100/1.02, SPI = s. Three more worn items carry SPI,
  -- so 4 qualifying items stack SPI (buildMinItems 4) -> build stat SPI, share 1
  -- -> build weight SPI = max(0,1)*budget 1 = 1. (C3 / R47: stamina, which
  -- this test used before, is never a build.)
  -- Spec reading: new 100, old 100/1.02 -> +2%.
  -- Build reading: new 150, old 100/1.02 + s = 150/1.18 -> +18%  (s below).
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 },
    name = "Robe", link = "[Robe]" })
  local s = 150 / 1.18 - 100 / 1.02
  local function roller(withBuild)
    local p = F.player({ guid = "m", name = "Roller", equipped = {
      CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = withBuild and s or 0 } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
        p.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } })
      end
    end
    return p
  end
  -- Warlock: the SD is all he values (Affliction scores no SPI): new = 100,
  -- +22 on his own profile.
  local function warlock()
    return F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 22) } })
  end
  -- Control: without the SPI-stacked gear both readings say +2 -> offense.
  local r0 = roller(false)
  local o = R().EvaluateBiggerUpgrade(r0, true, eval(item, { r0, warlock() }), F.data, CTX)
  lu.assertNotNil(o)
  -- With the build gear: spec +2, build +18 -> build reading blocks it.
  local r1 = roller(true)
  local v = eval(item, { r1, warlock() })
  lu.assertAlmostEquals(v.byBuild[1].gainPct, 22, 1e-6)
  local roll = v.byBuild[2]
  lu.assertEquals(roll.player.guid, "m")
  lu.assertAlmostEquals(roll.gainPct, 18, 1e-6)
  lu.assertNil(R().EvaluateBiggerUpgrade(r1, true, v, F.data, CTX))
end

function TestReputation:test_tier2_roller_counts()
  -- Cloth helm AGI 100 + SPELL_DAMAGE 100. Hunter (primary MAIL at 60) wears
  -- cloth as tier 2: AGI .6 -> value 60, old 60/1.3 -> +30 (stored evidence),
  -- but counts as 0 in the gap test. Mage: SD 1.0 -> 100, old 100/1.2 -> +20.
  -- Tier-1 real upgrade (mage) hides the hunter from the lists.
  -- best 20 >= 15; gap = 20 - 0 = 20 > 5 -> offense, rollerGain 30.
  local item = F.item({ slot = "HEAD", armorType = "CLOTH", stats = { AGI = 100, SPELL_DAMAGE = 100 },
    name = "Hood", link = "[Hood]" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 30) } })
  local m = F.player({ guid = "m", name = "Mage", equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 100, 20) } })
  local v = eval(item, { hunter, m })
  lu.assertEquals(NS.Eligibility.Tier(hunter, item, F.data), 2)
  lu.assertEquals(#v.bySpec, 1)
  local o = R().EvaluateBiggerUpgrade(hunter, true, v, F.data, CTX)
  lu.assertNotNil(o)
  lu.assertAlmostEquals(o.rollerGain, 30, 1e-6)
  lu.assertEquals(o.best.name, "Mage")
  -- a tier-1 roller with the same +30 gain would not offend
  local h1 = F.player({ guid = "x", name = "Mage2", equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 100, 30) } })
  local v1 = eval(item, { h1, m })
  lu.assertNil(R().EvaluateBiggerUpgrade(h1, true, v1, F.data, CTX))
end

function TestReputation:test_roller_gain_at_threshold_is_not_offense()
  -- roller +5 exactly: low-gain test is gain < 5 - tol -> false -> nil.
  local item = chest()
  local at = mage(5)
  lu.assertNil(R().EvaluateBiggerUpgrade(at, true, eval(item, { at, lock(22) }), F.data, CTX))
  local just = mage(4.9)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(just, true, eval(item, { just, lock(22) }), F.data, CTX))
end

function TestReputation:test_empty_slot_roller_never_offends()
  local item = chest()
  local roller = mage(nil) -- nothing equipped: emptySlot
  local v = eval(item, { roller, lock(22) })
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

function TestReputation:test_low_agreement_blocks()
  -- Design 5.5 fallback: the agreement bar applies when a spec involved has
  -- fewer than 2 sources (here, the spec whose agreement is changed).
  local item, roller = chest(), mage(2)
  local data = F.singleSource(F.clone(F.data), "WARLOCK_AFFLICTION")
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.singleSource(F.clone(F.data), "MAGE_FROST")
  data.Specs.MAGE_FROST.agreement = "low"
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.singleSource(F.clone(F.data), "WARLOCK_AFFLICTION")
  data.Specs.WARLOCK_AFFLICTION.agreement = nil
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.singleSource(F.clone(F.data), "MAGE_FROST", "WARLOCK_AFFLICTION")
  data.Specs.MAGE_FROST.agreement = "medium"
  data.Specs.WARLOCK_AFFLICTION.agreement = "medium"
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
end

function TestReputation:test_unknown_or_unusable_roller_records_nothing()
  local item = chest()
  -- roller spec missing from data
  local r = mage(2, { lootSpec = "MAGE_NOPE" })
  local v = eval(item, { mage(2), lock(22) })
  lu.assertNil(R().EvaluateBiggerUpgrade(r, true, v, F.data, CTX))
  -- roller cannot use the item (leather-only fail: warlock cannot wear mail)
  local mailItem = F.item({ slot = "CHEST", armorType = "MAIL", stats = { SPELL_DAMAGE = 100 } })
  local hunter = F.player({ guid = "h", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP" })
  local lk = lock(22)
  lu.assertNil(R().EvaluateBiggerUpgrade(lk, true, eval(mailItem, { lk, hunter }), F.data, CTX))
end

-- R40 (rule 2): FitSpecs returns, as a set, every spec of the player's class
-- that can explain the roll: the item is a real upgrade (ns.Fit.IsReal, by
-- SPEC fit) under some reading of it.
local function specSet(...)
  local s = {}
  for _, id in ipairs({ ... }) do s[id] = true end
  return s
end

function TestReputation:test_fit_specs()
  local sham = function(extra)
    return F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = extra })
  end
  local fs = function(p, item, data) return R().FitSpecs(p, item, data or F.data) end
  -- Leather belts that fit one spec each (design 5.4): AGI 100 + HEALING 10
  -- (Enh fit 100/105, Resto 5/105), HEALING 100 + AGI 10 (Resto fit 50/60).
  local item = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { AGI = 100, HEALING = 10 } })
  local heal = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { HEALING = 100, AGI = 10 } })
  -- Enh +20 -> {ENH}. Resto reads the AGI-only belt as worthless (zeroCurrent,
  -- an empty slot) but its fit is poor.
  local p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 20) })
  lu.assertEquals(fs(p, item), specSet("SHAMAN_ENHANCEMENT"))
  -- Was R17 (loot spec kept on any positive gain): Fury +2% under every guide
  -- is no real upgrade, Protection's +172% is -> {PROT}
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 12, STA = 10 } })
  local war = F.player({ guid = "x", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { STR = 12 / 1.02 } }) } })
  lu.assertEquals(fs(war, helm), specSet("WARRIOR_PROTECTION"))
  -- enh -10 (a downgrade), resto +30 -> {RESTO}
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 6 / 0.9 / 0.6, HEALING = 50 / 1.3 / 0.5 } }) })
  lu.assertEquals(fs(p, heal), specSet("SHAMAN_RESTORATION"))
  -- enh +0; resto worthless current (zeroCurrent -> emptySlot) -> {RESTO}
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 10 } }) })
  lu.assertEquals(fs(p, heal), specSet("SHAMAN_RESTORATION"))
  -- exactly +5 counts as real (>= 5 - tol)
  p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 5) })
  lu.assertEquals(fs(p, item), specSet("SHAMAN_ENHANCEMENT"))
  -- Was "loot spec" below; now nothing explains the roll -> {}.
  -- nothing comparable: two-hander equipped, off-hand item
  local oh = F.item({ slot = "WEAPON_OH", stats = { AGI = 10 } })
  p = sham({ MAINHAND = F.item({ slot = "WEAPON_2H", stats = { AGI = 5 } }) })
  lu.assertEquals(fs(p, oh), {})
  -- nothing gains: enh 0%, resto -50%
  local flat = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { AGI = 100, HEALING = 100 } })
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 100, HEALING = 200 } }) })
  lu.assertEquals(fs(p, flat), {})
  -- mail belt: enh +4 (positive, not real); the healing sliver makes resto
  -- zeroCurrent, but its fit is 2/102
  local belt = F.item({ slot = "WAIST", armorType = "MAIL", stats = { AGI = 100, HEALING = 4 } })
  p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 4) })
  lu.assertEquals(fs(p, belt), {})
  -- every spec downgrades (enh -100, resto -50)
  local down = F.item({ slot = "WAIST", armorType = "MAIL", stats = { HEALING = 50 } })
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 50, HEALING = 100 } }) })
  lu.assertEquals(fs(p, down), {})
  -- only the player's own class: the mage's SD chest is real for Affliction
  -- and Shadow too, but neither is his
  local robe = chest()
  local m = mage(20)
  lu.assertEquals(fs(m, robe), specSet("MAGE_FROST"))
  lu.assertTrue(fs(lock(20), robe).WARLOCK_AFFLICTION)
end

-- Two-spec scenario helpers.
local function twoSpecWorld()
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 20), WAIST = old("WAIST", "AGI", 0.6, 60, 0) } })
  local rogue = F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 20), WAIST = old("WAIST", "AGI", 0.6, 60, 20) } })
  -- roll 1: leather head AGI 100 -> enh +20, Resto weighs no AGI -> {ENH};
  -- rogue +20
  local head = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 }, name = "Helm", link = "[Helm]" })
  -- roll 2: leather waist HEALING 100 + AGI 10 (Resto fit 50/60); enh -90%,
  -- resto zeroCurrent (emptySlot, good fit) -> {RESTO}: no spec explains
  -- both rolls. The belt is a poor fit for the rogue; the healer's +20 keeps
  -- it non-exempt.
  local waist = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { HEALING = 100, AGI = 10 },
    name = "Belt", link = "[Belt]" })
  local healer = F.player({ guid = "h", name = "Heals", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { WAIST = old("WAIST", "HEALING", 0.5, 50, 20) } })
  return sham, rogue, head, waist, healer
end

function TestReputation:test_two_specs_once_per_run()
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 5000, instance = "SSC", won = true }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  local o = run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, ctx)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
  lu.assertEquals(o.itemName, "Belt")
  lu.assertEquals(o.itemLink, "[Belt]")
  lu.assertEquals(o.time, 5000)
  lu.assertEquals(o.instance, "SSC")
  lu.assertIs(o.won, true)
  lu.assertNil(o.best)
  lu.assertNil(o.rollerGain)
  lu.assertEquals(o.specSource, "talents")
  -- third need: no second offense
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  lu.assertNil(run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, ctx))
  -- once per GUID, not per run: a second two-spec shaman in the same run
  -- gets his own offense (once)
  local twin = F.clone(sham); twin.guid, twin.name = "s2", "Twin"
  lu.assertNil(run:RecordNeed(twin, head, eval(head, { twin, rogue }), F.data, ctx))
  lu.assertEquals(run:RecordNeed(twin, waist, eval(waist, { twin, rogue, healer }), F.data, ctx).type, "TWO_SPECS")
  lu.assertNil(run:RecordNeed(twin, waist, eval(waist, { twin, rogue, healer }), F.data, ctx))
  -- another run starts fresh
  local run2 = R().NewRun()
  lu.assertNil(run2:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  -- won defaults to false unless exactly true
  local run3 = R().NewRun()
  run3:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, { time = 1, instance = "x" })
  local o3 = run3:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, { time = 1, instance = "x" })
  lu.assertIs(o3.won, false)
end

function TestReputation:test_two_specs_survives_lootspec_change()
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 5000, instance = "SSC" }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  -- player re-specs mid-run: loot spec becomes Restoration. The belt is
  -- {RESTO} whatever the loot spec; the head's {ENH} is still remembered.
  sham.lootSpec = "SHAMAN_RESTORATION"
  local o = run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, ctx)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
end

function TestReputation:test_record_need_ignores_unreliable_rolls()
  -- Each ignored roll uses the belt ({RESTO} if counted) in its own run,
  -- then a head roll ({ENH}). If the belt had been remembered, the head roll
  -- would return TWO_SPECS; it must be nil.
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local ctx = { time = 1, instance = "x" }
  local function afterIgnored(player, verdict)
    local run = R().NewRun()
    run:RecordNeed(player, waist, verdict, F.data, ctx)
    return run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx)
  end
  local un = F.clone(sham); un.inspected = false
  lu.assertNil(afterIgnored(un, eval(waist, { sham, rogue, healer })))
  local ru = F.clone(sham); ru.roleUnclear = true
  lu.assertNil(afterIgnored(ru, eval(waist, { sham, rogue, healer })))
  local ghost = F.player({ guid = "g", name = "Ghost", class = "ROGUE", inspected = false })
  lu.assertNil(afterIgnored(sham, eval(waist, { sham, rogue, healer, ghost })))
  lu.assertNil(afterIgnored(sham, eval(waist, { sham }))) -- exempt
  -- control: the same belt roll counted does reach two specs
  lu.assertNotNil(afterIgnored(sham, eval(waist, { sham, rogue, healer })))
  -- R18: unscored-effect belt is ignored
  local u = F.clone(waist); u.unscoredEffect = true
  lu.assertNil(afterIgnored(sham, eval(u, { sham, rogue, healer })))
end

local function rec(offs) return { guid = "g", lastName = "N", offenses = offs } end
local function off(t, won) return { type = "BIGGER_UPGRADE", time = t, won = won } end

function TestReputation:test_points_weights_and_fade()
  local now = 200 * DAY
  -- won 1.0 + lost 0.5 = 1.5; 91-day-old offense = 0
  local r = rec({ off(now - 10 * DAY, true), off(now - 20 * DAY, false), off(now - 91 * DAY, true) })
  lu.assertAlmostEquals(R().ActivePoints(r, now), 1.5, 1e-9)
  -- exactly 90 days old is faded (strictly less than); just inside still counts
  lu.assertEquals(R().ActivePoints(rec({ off(now - 90 * DAY, true) }), now), 0)
  lu.assertEquals(R().ActivePoints(rec({ off(now - 90 * DAY + 1, true) }), now), 1.0)
  lu.assertEquals(R().ActivePoints(rec({}), now), 0)
end

function TestReputation:test_should_warn_threshold()
  local now = 200 * DAY
  local t = now - DAY
  -- 2 won = 2.0 exactly -> true
  lu.assertTrue(R().ShouldWarn(rec({ off(t, true), off(t, true) }), now))
  -- 1 won + 1 lost = 1.5 -> false
  lu.assertFalse(R().ShouldWarn(rec({ off(t, true), off(t, false) }), now))
  -- 4 lost = 2.0 -> true
  lu.assertTrue(R().ShouldWarn(rec({ off(t, false), off(t, false), off(t, false), off(t, false) }), now))
  -- 2 won, one faded -> 1.0 -> false
  lu.assertFalse(R().ShouldWarn(rec({ off(t, true), off(now - 91 * DAY, true) }), now))
end

function TestReputation:test_incomparable_roller_gain_never_offends()
  -- Held-in-off-hand item (a caster orb: HOLDABLE, which every class can
  -- hold; an off-hand weapon would need dual wield, R46). Mage (other) has
  -- an off-hand worth 100/1.2 -> +20 (>= 15). Shaman roller wields a
  -- two-hander: Gain.Compute says incomparable (R15).
  local item = F.item({ slot = "HOLDABLE", stats = { SPELL_DAMAGE = 100 }, name = "Orb", link = "[Orb]" })
  local m = F.player({ guid = "m", name = "Mage", equipped = { OFFHAND = old("OFFHAND", "SPELL_DAMAGE", 1, 100, 20) } })
  local function shaman(mainhand, offhand)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { MAINHAND = mainhand, OFFHAND = offhand } })
  end
  local twoH = F.item({ slot = "WEAPON_2H", stats = { AGI = 5 } })
  local r = shaman(twoH)
  lu.assertEquals(NS.Gain.Compute(r, item, { weights = F.data.Specs.SHAMAN_ENHANCEMENT.weights, caps = {} }, F.data).incomparable, "TWO_HANDER")
  lu.assertNil(R().EvaluateBiggerUpgrade(r, true, eval(item, { r, m }), F.data, CTX))
  -- control: same shaman with a comparable (worthless-to-enh) off-hand -> offense
  local c = shaman(F.item({ slot = "WEAPON_MH", stats = { AGI = 5 } }), F.item({ slot = "WEAPON_OH", stats = { AGI = 10 } }))
  lu.assertNotNil(R().EvaluateBiggerUpgrade(c, true, eval(item, { c, m }), F.data, CTX))
end

local function hood(extra) return F.item({ slot = "HEAD", armorType = "CLOTH", stats = { AGI = 100 },
  name = "Hood", link = "[Hood]" }) end

function TestReputation:test_tier2_vs_tier2_never_offends()
  -- R16: no cloth wearer; hunter and shaman are both tier 2 (primary mail).
  local item = hood()
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 30) } })
  for _, g in ipairs({ 40, 28 }) do
    local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
      equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, g) } })
    local v = eval(item, { hunter, sham })
    lu.assertEquals(#v.bySpec, 2)
    lu.assertNil(R().EvaluateBiggerUpgrade(hunter, true, v, F.data, CTX))
  end
end

function TestReputation:test_unscored_effect_item_never_offends()
  local item, roller = chest(), mage(2)
  item.unscoredEffect = true
  local v = eval(item, { roller, lock(22) })
  lu.assertTrue(v.unscored)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

local function unclearLock(gain)
  local p = lock(gain)
  p.guid, p.name, p.roleUnclear, p.candidateSpecs = "u", "Unclear", true, { "WARLOCK_AFFLICTION" }
  return p
end

function TestReputation:test_role_unclear_other_never_anchors()
  local item, roller = chest(), mage(2)
  local u = unclearLock(30)
  local v = eval(item, { roller, u })
  lu.assertEquals(v.bySpec[1].player.guid, "u") -- precondition: unclear is in the list
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  lu.assertTrue(R().IsExempt("m", v))
  -- plus a normal +22 other: anchored on the normal one
  local v2 = eval(item, { roller, u, lock(22) })
  lu.assertEquals(v2.bySpec[1].player.guid, "u")
  lu.assertFalse(R().IsExempt("m", v2))
  local o = R().EvaluateBiggerUpgrade(roller, true, v2, F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.best.name, "Lock")
  lu.assertAlmostEquals(o.best.gainPct, 22, 1e-6)
end

function TestReputation:test_build_reading_best_other_weakened_by_build()
  -- Warlock best other: spec +22 but his SPI-stacked gear makes it +10 by
  -- build (< 15). Roller mage +2 either way. Build reading must block.
  -- Affliction scores no SPI (spec weight 0), build weight 1:
  -- old chest SD x + SPI y: x = 100/1.22 ; x + y = 100/1.10.
  local item, roller = chest(), mage(2)
  local x = 100 / 1.22
  local y = 100 / 1.10 - x
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = x, SPI = y } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do w.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  local v = eval(item, { roller, w })
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 22, 1e-6)
  lu.assertAlmostEquals(v.byBuild[1].gainPct, 10, 1e-6)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

function TestReputation:test_incomparable_guard_matters_for_tier2_roller()
  -- cloth HOLDABLE; hunter (tier 2) wields a two-hander -> incomparable;
  -- tier-1 mage +20 is best. Without the guard tier 2 would count as 0.
  local item = F.item({ slot = "HOLDABLE", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 } })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { MAINHAND = F.item({ slot = "WEAPON_2H", stats = { AGI = 5 } }) } })
  local m = F.player({ guid = "m", name = "Mage", equipped = { OFFHAND = F.item({ slot = "HOLDABLE", stats = { SPELL_DAMAGE = 100 / 1.2 } }) } })
  local v = eval(item, { hunter, m })
  lu.assertEquals(v.bySpec[1].player.name, "Mage")
  lu.assertNil(R().EvaluateBiggerUpgrade(hunter, true, v, F.data, CTX))
end

function TestReputation:test_unscored_roll_not_recorded_in_run()
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 1, instance = "x" }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  waist.unscoredEffect = true
  lu.assertNil(run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, ctx))
end

-- ===== Task 15: EvaluateNeedOnGreed (design 5.8 rule 3) =====

local function greed(roller, players, item, data, won, mutate)
  local d = data or F.data
  local v = eval(item, players, d)
  if mutate then mutate(v) end
  return R().EvaluateNeedOnGreed(roller, won == nil and true or won, players, v, d, CTX), v
end

function TestReputation:test_greed_plain_item_is_offense()
  local roller = mage(2)
  local o = greed(roller, { roller, lock(1) }, chest())
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "NEED_ON_GREED")
  lu.assertEquals(o.itemName, "Robe")
  lu.assertEquals(o.itemLink, "[Robe]")
  lu.assertEquals(o.time, 1000)
  lu.assertEquals(o.instance, "Karazhan")
  lu.assertEquals(o.specSource, "talents")
  lu.assertIs(o.won, true)
  lu.assertNil(o.best)
  lu.assertAlmostEquals(o.rollerGain, 2, 1e-6)
  -- won is normalised
  lu.assertIs(greed(roller, { roller, lock(1) }, chest(), nil, false).won, false)
  lu.assertIs(greed(roller, { roller, lock(1) }, chest(), nil, "yes").won, false)
  lu.assertIs(greed(roller, { roller, lock(1) }, chest(), nil, nil).won, true)
end

function TestReputation:test_greed_roller_gain_is_best_over_specs()
  -- shaman roller, leather AGI head: Enh +2, Resto worthless item (-100).
  -- Task 19: his talents show Enh, so both specs are backed.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 }, name = "Cap", link = "[Cap]" })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    talentSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 / 1.02, HEALING = 10 } }) } })
  local o = greed(sham, { sham }, item)
  lu.assertNotNil(o)
  lu.assertAlmostEquals(o.rollerGain, 2, 1e-4)
  -- ... over the backed specs only: with no talent spec, Enh has no backing
  sham.talentSpec = nil
  o = greed(sham, { sham }, item)
  lu.assertNotNil(o)
  lu.assertAlmostEquals(o.rollerGain, -100, 1e-4)
end

function TestReputation:test_greed_healer_example_is_safe()
  -- The owner's healer example: an Enh-loot-spec shaman whose talents show
  -- Restoration Needs a healing helm; no other healer is present (the
  -- hunter gains nothing from it). It is a real upgrade for his Resto spec,
  -- which his talents back (Task 19, design 5.4), so it is not greed for
  -- everyone.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 }, name = "Helm" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local function sham(head)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      talentSpec = "SHAMAN_RESTORATION", equipped = { HEAD = F.item({ slot = "HEAD", stats = head }) } })
  end
  local s = sham({ AGI = 100, HEALING = 50 })
  local o, v = greed(s, { s, hunter }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  lu.assertNil((greed(s, { s }, item)))
  -- control: the same shaman whose worn head is already far better in healing
  -- shows no real gain under any spec -> offense.
  local s2 = sham({ HEALING = 1000, AGI = 100 })
  lu.assertNotNil((greed(s2, { s2, hunter }, item)))
  -- control: without the Resto spec in the data only the loot spec is judged.
  local d = F.clone(F.data)
  d.Specs.SHAMAN_RESTORATION = nil
  lu.assertNotNil((greed(s, { s, hunter }, item, d)))
  -- Task 19: with Enh talents and no healing gear nothing backs Resto -> offense
  local enh = sham({ AGI = 100, HEALING = 50 })
  enh.talentSpec = "SHAMAN_ENHANCEMENT"
  lu.assertNotNil((greed(enh, { enh, hunter }, item)))
end

function TestReputation:test_greed_other_players_offspec_real_upgrade_blocks()
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 }, name = "Helm" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local function sham(head)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { HEAD = F.item({ slot = "HEAD", stats = head }) } })
  end
  local off = sham({ AGI = 100, HEALING = 50 }) -- Resto +100%
  lu.assertNil((greed(hunter, { hunter, off }, item)))
  local no = sham({ HEALING = 1000, AGI = 100 })
  lu.assertNotNil((greed(hunter, { hunter, no }, item)))
end

function TestReputation:test_greed_other_empty_slot_or_zero_current_blocks()
  local roller = mage(2)
  local bare = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = {} })
  lu.assertNil((greed(roller, { roller, bare }, chest())))
  -- zero-current: worn chest worthless to the warlock
  local zero = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 } }) } })
  lu.assertNil((greed(roller, { roller, zero }, chest())))
end

function TestReputation:test_greed_real_upgrade_threshold_favours_player()
  local roller = mage(2)
  lu.assertNil((greed(roller, { roller, lock(5) }, chest())))      -- exactly 5 is real
  lu.assertNotNil((greed(roller, { roller, lock(4.9) }, chest())))
  local r5 = mage(5)
  lu.assertNil((greed(r5, { r5, lock(1) }, chest())))              -- roller at 5 is real
  local r49 = mage(4.9)
  lu.assertNotNil((greed(r49, { r49, lock(1) }, chest())))
end

function TestReputation:test_greed_roller_empty_slot_never_offends()
  local roller = mage(nil)
  lu.assertNil((greed(roller, { roller, lock(1) }, chest())))
end

function TestReputation:test_greed_unchecked_player_records_nothing()
  local roller = mage(2)
  -- the ghost's own gain is small, so only the unchecked guard stops the offense
  local ghost = F.player({ guid = "g", name = "Ghost", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    inspected = false, equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 100, 1) } })
  local o, v = greed(roller, { roller, lock(1), ghost }, chest())
  lu.assertEquals(#v.unchecked, 1)
  lu.assertNil(o)
end

function TestReputation:test_greed_uninspected_roller_records_nothing()
  local roller = mage(2, { inspected = false })
  -- hide it from verdict.unchecked so only the roller guard is under test
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), nil, true, function(v) v.unchecked = {} end)))
end

function TestReputation:test_greed_role_unclear_roller_records_nothing()
  local roller = mage(2, { roleUnclear = true, candidateSpecs = { "MAGE_FROST" } })
  local o, v = greed(roller, { roller, lock(1) }, chest())
  lu.assertEquals(#v.unchecked, 0)
  lu.assertNil(o)
  local ok = mage(2)
  lu.assertNotNil((greed(ok, { ok, lock(1) }, chest())))
end

function TestReputation:test_greed_unscored_item_records_nothing()
  local item = chest()
  item.unscoredEffect = true
  local roller = mage(2)
  local o, v = greed(roller, { roller, lock(1) }, item)
  lu.assertTrue(v.unscored)
  lu.assertNil(o)
end

function TestReputation:test_greed_roller_who_cannot_use_item_records_nothing()
  local item = chest()
  item.classes = { WARLOCK = true }
  local roller = mage(2)
  lu.assertNil((greed(roller, { roller, lock(1) }, item)))
end

function TestReputation:test_greed_player_who_cannot_use_item_is_ignored()
  local item = chest()
  item.classes = { MAGE = true }
  local roller = mage(2)
  lu.assertNotNil((greed(roller, { roller, lock(40) }, item)))
end

function TestReputation:test_greed_low_agreement_gain_blocks()
  -- Design 5.5 fallback: only a spec with fewer than 2 sources keeps the
  -- agreement bar.
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
  d.Specs.MAGE_FROST.agreement = "low"
  local roller = mage(3)
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), d)))
  -- missing agreement behaves like low
  d.Specs.MAGE_FROST.agreement = nil
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), d)))
  -- another player's shaky spec with a +3% gain
  local d2 = F.singleSource(F.clone(F.data), "WARLOCK_AFFLICTION")
  d2.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local r2 = mage(1)
  lu.assertNil((greed(r2, { r2, lock(3) }, chest(), d2)))
  -- no gain (or a loss) under a shaky spec is no reason to hold back
  local d3 = F.singleSource(F.clone(F.data), "MAGE_FROST")
  d3.Specs.MAGE_FROST.agreement = "low"
  lu.assertNotNil((greed(mage(0), { mage(0), lock(1) }, chest(), d3)))
  lu.assertNotNil((greed(mage(-3), { mage(-3), lock(1) }, chest(), d3)))
end

function TestReputation:test_greed_all_roller_specs_incomparable_records_nothing()
  local item = F.item({ slot = "WEAPON_OH", weaponType = "DAGGER", stats = { SPELL_DAMAGE = 100 }, name = "Dirk" })
  local twoH = F.item({ slot = "WEAPON_2H", stats = { SPELL_DAMAGE = 1 }, name = "Staff" })
  local roller = F.player({ guid = "m", name = "Roller", equipped = { MAINHAND = twoH } })
  lu.assertNil((greed(roller, { roller }, item)))
end

-- R28: another player's unmeasurable result is not "no upgrade".
function TestReputation:test_greed_incomparable_other_blocks()
  local twoH = F.item({ slot = "WEAPON_2H", stats = { AGI = 1 }, name = "Greataxe" })
  local shield = F.item({ slot = "SHIELD", stats = { STA = 100 }, name = "Bulwark", link = "[Bulwark]" })
  local function sham(guid, equipped)
    return F.player({ guid = guid, name = guid, class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = equipped })
  end
  local roller = sham("r", { OFFHAND = F.item({ slot = "SHIELD", stats = { AGI = 100 } }) })
  -- control: the other shaman also has a shield worn -> measurable, no gain -> offense
  local calm = sham("o", { OFFHAND = F.item({ slot = "SHIELD", stats = { AGI = 100 } }) })
  local o, v = greed(roller, { roller, calm }, shield)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNotNil(o)
  -- the other wields a 2H: shield vs 2H is incomparable -> unsure -> nil
  local wielder = sham("o", { MAINHAND = twoH })
  lu.assertNil((greed(roller, { roller, wielder }, shield)))
end

-- R25: the by-build reading protects everyone.
-- The test_build_reading_protects_roller numbers: an SPI build (R47).
local function buildFixture()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 },
    name = "Robe", link = "[Robe]" })
  local s = 150 / 1.18 - 100 / 1.02
  local function mageB(guid, withBuild)
    local p = F.player({ guid = guid, name = guid, equipped = {
      CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = withBuild and s or 0 } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
        p.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } })
      end
    end
    return p
  end
  return item, mageB
end

local function emptyLists(v) v.bySpec = {}; v.byBuild = {} end

function TestReputation:test_greed_roller_build_reading_blocks()
  local item, mageB = buildFixture()
  local plain = mageB("p", false)
  -- control: spec +2, no build -> offense
  lu.assertNotNil((greed(plain, { plain }, item)))
  -- P1: spec +2, build +18 on the roller himself
  local r = mageB("m", true)
  local o, v = greed(r, { r }, item)
  lu.assertAlmostEquals(v.byBuild[1].gainPct, 18, 1e-6)
  lu.assertNil(o)
  -- scanSpecs on its own (R25b): with the verdict lists hidden it still blocks
  lu.assertNil((greed(r, { r }, item, nil, true, emptyLists)))
end

function TestReputation:test_greed_other_build_reading_blocks()
  local item, mageB = buildFixture()
  local roller, other = mageB("m", false), mageB("n", true)
  -- P2: another mage's build reading is +18%
  local o, v = greed(roller, { roller, other }, item)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 1)
  lu.assertNil(o)
  -- rules 1 and 3 never both fire on the same roll
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  lu.assertNil(R().NewRun():RecordNeed(roller, item, v, F.data, CTX))
  -- R25b on its own
  lu.assertNil((greed(roller, { roller, other }, item, nil, true, emptyLists)))
end

function TestReputation:test_greed_offspec_build_reading_blocks_when_lists_empty()
  -- Shaman (loot spec Enh, AGI-heavy gear) is not flagged for a build under
  -- Enh (AGI is scored), but under Resto AGI is unscored and stacked -> build
  -- stat AGI. Hunter rolls on an AGI+healing helm.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100, AGI = 100 },
    name = "Cap", link = "[Cap]" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = {
      HEAD = F.item({ slot = "HEAD", stats = { AGI = 50, STR = 100, HEALING = 100 / 1.02 } }),
      NECK = F.item({ slot = "NECK", stats = { AGI = 10 } }),
      BACK = F.item({ slot = "BACK", stats = { AGI = 10 } }),
      WRIST = F.item({ slot = "WRIST", stats = { AGI = 10 } }),
    } })
  local o, v = greed(hunter, { hunter, sham }, item)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 0)
  lu.assertEquals(#v.unchecked, 0)
  lu.assertNil(o)
  -- control: no AGI stacking -> no Resto build -> offense
  sham.equipped.NECK, sham.equipped.BACK, sham.equipped.WRIST = nil, nil, nil
  lu.assertNotNil((greed(hunter, { hunter, sham }, item)))
end

function TestReputation:test_greed_any_real_upgrade_in_lists_blocks()
  local roller = mage(2)
  lu.assertNotNil((greed(roller, { roller, lock(1) }, chest())))
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), nil, true, function(v)
    v.bySpec = { { player = { guid = "x" } } } end)))
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), nil, true, function(v)
    v.byBuild = { { player = { guid = "x" } } } end)))
end

-- R26: role-unclear OTHER players still block.
function TestReputation:test_greed_role_unclear_other_blocks()
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 }, name = "Helm" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local function unclear(head)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      roleUnclear = true, candidateSpecs = { "SHAMAN_ENHANCEMENT" },
      equipped = { HEAD = F.item({ slot = "HEAD", stats = head }) } })
  end
  -- Resto +100%; the verdict lists are genuinely empty (only Enh is a candidate)
  local s = unclear({ AGI = 100, HEALING = 50 })
  local o, v = greed(hunter, { hunter, s }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  -- zeroCurrent variant: worn head has no healing at all
  local z = unclear({ AGI = 100 })
  o, v = greed(hunter, { hunter, z }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  -- control: nothing to gain under any spec -> offense
  local calm = unclear({ HEALING = 1000, AGI = 100 })
  lu.assertNotNil((greed(hunter, { hunter, calm }, item)))
end

-- R27: fail closed on caller misuse.
function TestReputation:test_greed_nil_players_records_nothing()
  local roller = mage(2)
  local v = eval(chest(), { roller, lock(1) })
  lu.assertNil(R().EvaluateNeedOnGreed(roller, true, nil, v, F.data, CTX))
  lu.assertNotNil(R().EvaluateNeedOnGreed(roller, true, { roller, lock(1) }, v, F.data, CTX))
end

function TestReputation:test_greed_uninspected_other_records_nothing()
  local roller = mage(2)
  for _, flag in ipairs({ false, "nil" }) do
    local ghost = lock(1)
    -- (I4: `flag ~= "nil" and flag or nil` turned false into nil, so the
    -- false case was never tested)
    if flag == "nil" then ghost.inspected = nil else ghost.inspected = flag end
    -- hide from verdict.unchecked so only the explicit guard is tested
    lu.assertNil((greed(roller, { roller, ghost }, chest(), nil, true, function(v) v.unchecked = {} end)))
  end
  lu.assertNotNil((greed(roller, { roller, lock(1) }, chest())))
end

-- ===== Task 17: per-item source check (design 5.5) =====

local function near(actual, expected)
  lu.assertEquals(type(actual), "number")
  lu.assertAlmostEquals(actual, expected, 1e-6)
end

-- Cloth chest SD 100 + SPELL_CRIT `crit`. The fixture guides dispute crit:
-- Frost crit weight 9.8 / 4.2 / 7 (consensus 7), Affliction 8.4 / 2.8 / 5.6.
local function critChest(crit)
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPELL_CRIT = crit },
    name = "Robe", link = "[Robe]" })
end

local function sdPlayer(guid, name, class, spec, newValue, gain)
  return F.player({ guid = guid, name = name, class = class, lootSpec = spec,
    equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, newValue, gain) } })
end

-- Each listed spec gets two sources equal to its consensus (full agreement).
local function agreeing(data, ...)
  for _, id in ipairs({ ... }) do
    local s = data.Specs[id].scores
    F.setSources(data, id, { s, s })
  end
  return data
end

-- Runs fn with some ns.Defaults overridden, restoring them even on failure.
local function withDefaults(overrides, fn)
  local saved = {}
  for k, v in pairs(overrides) do saved[k] = NS.Defaults[k]; NS.Defaults[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do NS.Defaults[k] = v end
  if not ok then error(err, 0) end
end

function TestReputation:test_rule1_low_agreement_records_when_every_source_agrees()
  -- Low agreement no longer blocks when the specs have 2+ sources and every
  -- source agrees: SD chest, +2 vs +22 under every Frost/Affliction source.
  local item, roller = chest(), mage(2)
  local data = F.clone(F.data)
  data.Specs.MAGE_FROST.agreement = "low"
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local o = R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX)
  lu.assertNotNil(o)
  near(o.rollerGain, 2)
  near(o.best.gainPct, 22)
  data.Specs.WARLOCK_AFFLICTION.agreement = nil
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
end

function TestReputation:test_rule1_one_source_rating_roller_real_blocks()
  -- Crit chest (crit 2). Roller: consensus 114 -> +2, Guide A 119.6 -> +7.0.
  -- Warlock: worn 105.6/1.25 -> +25 even under his lowest source (B).
  local item = critChest(2)
  local roller = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 114, 2)
  local w = sdPlayer("w", "Lock", "WARLOCK", "WARLOCK_AFFLICTION", 105.6, 25)
  local v = eval(item, { roller, w })
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  near(v.bySpec[1].gainLow, 25)
  -- control: Frost guides agreeing on crit -> +2 under every source -> offense
  local d = agreeing(F.clone(F.data), "MAGE_FROST")
  local o = R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, w }, d), d, CTX)
  lu.assertNotNil(o)
  near(o.rollerGain, 2)
end

function TestReputation:test_rule1_one_source_rating_best_other_small_blocks()
  -- Crit chest (crit 2), Frost guides agreeing: roller +2 everywhere. Warlock
  -- worn 111.2/1.2: consensus +20, but Guide B (105.6) only +13.96 < 15.
  local item = critChest(2)
  local d = agreeing(F.clone(F.data), "MAGE_FROST")
  local roller = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 114, 2)
  local w = sdPlayer("w", "Lock", "WARLOCK", "WARLOCK_AFFLICTION", 111.2, 20)
  local v = eval(item, { roller, w }, d)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
  near(v.bySpec[1].gainPct, 20)
  near(v.bySpec[1].gainLow, 105.6 / (111.2 / 1.2) * 100 - 100)
  -- control: Affliction guides agreeing too -> +20 everywhere -> offense
  agreeing(d, "WARLOCK_AFFLICTION")
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, w }, d), d, CTX))
end

function TestReputation:test_rule1_gap_uses_range_bounds_and_base_margin()
  -- Crit chest (crit 1). Roller: consensus 107 -> +2, Guide A 109.8 -> +4.67
  -- (high). Warlock worn 105.6/1.2: consensus +20, Guide B 102.8 -> +16.82
  -- (low). Gap on the bounds 12.15; on the consensus 18.
  local item = critChest(1)
  local roller = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 107, 2)
  local w = sdPlayer("w", "Lock", "WARLOCK", "WARLOCK_AFFLICTION", 105.6, 20)
  withDefaults({ closeMarginPts = 13 }, function()
    local v = eval(item, { roller, w })
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
    near(v.bySpec[1].gainLow, 102.8 / (105.6 / 1.2) * 100 - 100)
  end)
  withDefaults({ closeMarginPts = 12 }, function()
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, w }), F.data, CTX))
  end)
  -- The per-item check uses the base margin, not verdict.margin: a role-unclear
  -- priest with a single-source, medium-agreement spec tops the list, so the
  -- verdict takes the old rule (10 x 1.5 = 15). Rule 1 still compares 12.15 to 10.
  -- Stat fit off (minStatFit 0): the SD chest is a poor fit for Holy, and only
  -- the priest's place at the top matters here.
  withDefaults({ closeMarginPts = 10, minStatFit = 0 }, function()
    local d = F.singleSource(F.clone(F.data), "PRIEST_HOLY")
    d.Specs.PRIEST_HOLY.agreement = "medium"
    local u = F.player({ guid = "u", name = "Unclear", class = "PRIEST", roleUnclear = true,
      candidateSpecs = { "PRIEST_HOLY" }, equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 0.2, 20, 50) } })
    local v = eval(item, { roller, w, u }, d)
    lu.assertEquals(v.bySpec[1].player.guid, "u")
    lu.assertEquals(v.margin, 15)
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
    -- R30: the consensus check uses the base margin too. SD chest, roller +2,
    -- warlock +16 under every guide: gap 14, between the base 10 and the
    -- verdict's 15 -> offense.
    local r2 = mage(2)
    v = eval(chest(), { r2, lock(16), u }, d)
    lu.assertEquals(v.margin, 15)
    lu.assertNotNil(R().EvaluateBiggerUpgrade(r2, true, v, d, CTX))
  end)
end

function TestReputation:test_rule1_empty_slot_best_other_must_hold_under_every_source()
  -- R29: the warlock's worn chest is worthless to the consensus (zeroCurrent,
  -- an empty slot), but one Affliction guide rates the SD drop at nothing.
  -- Under that guide he gains 0, so "much bigger upgrade" does not hold.
  local roller = mage(2)
  local zero = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 } }) } })
  local d = F.setSources(F.clone(F.data), "WARLOCK_AFFLICTION", {
    F.data.Specs.WARLOCK_AFFLICTION.scores, { STA = 0.2 } })
  local v = eval(chest(), { roller, zero }, d)
  lu.assertTrue(v.bySpec[1].emptySlot)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
  near(v.bySpec[1].gainLow, 0)
  -- control: every Affliction guide sees the empty slot -> offense
  local o = R().EvaluateBiggerUpgrade(roller, true, eval(chest(), { roller, zero }), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertTrue(o.best.emptySlot)
end

function TestReputation:test_rule1_gap_boundary_favours_roller()
  -- Margin raised to 20.5: roller +0, warlock +20.5 (computes as
  -- 20.500000000000014). A gap equal to the margin is not "beyond" it.
  local item, roller = chest(), mage(0)
  withDefaults({ closeMarginPts = 20.5 }, function()
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(20.5) }), F.data, CTX))
  end)
  withDefaults({ closeMarginPts = 20 }, function()
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(20.5) }), F.data, CTX))
  end)
end

function TestReputation:test_rule1_single_source_side_keeps_agreement_check()
  -- Both specs low agreement. With 2+ sources each the ranges decide (offense);
  -- if either side has fewer than 2 sources the old agreement bar applies.
  local item, roller = chest(), mage(2)
  local function run(mutate)
    local d = F.clone(F.data)
    d.Specs.MAGE_FROST.agreement = "low"
    d.Specs.WARLOCK_AFFLICTION.agreement = "low"
    mutate(d)
    return R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, d), d, CTX)
  end
  lu.assertNotNil(run(function() end))
  lu.assertNil(run(function(d) F.singleSource(d, "WARLOCK_AFFLICTION") end))
  lu.assertNil(run(function(d) F.singleSource(d, "MAGE_FROST") end))
  lu.assertNil(run(function(d) d.Specs.MAGE_FROST.sourceWeights = nil end))
end

function TestReputation:test_rule1_fallback_keeps_old_margin()
  -- The roller's spec has one source, so rule 1 keeps today's logic, including
  -- today's margin (closeMarginPts x the top two's agreement), although the
  -- verdict itself (two 3-source warlocks on top) uses the per-item margin.
  withDefaults({ closeMarginPts = 8 }, function()
    local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
    d.Specs.WARLOCK_AFFLICTION.agreement = "medium"
    local roller = mage(4)
    local w2 = lock(6)
    w2.guid, w2.name = "w2", "Lock2"
    local v = eval(chest(), { roller, lock(15.5), w2 }, d)
    lu.assertEquals(v.margin, 8)
    -- old margin 8 x 1.5 = 12 >= gap 11.5 -> nil
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
    d.Specs.WARLOCK_AFFLICTION.agreement = "high" -- old margin 8 < 11.5
    v = eval(chest(), { roller, lock(15.5), w2 }, d)
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
  end)
end

function TestReputation:test_rule1_source_reading_roller_slot_as_empty_blocks()
  -- Frost sources: the consensus, and one without INT. The roller's worn chest
  -- carries only INT: worthless under that guide, so there the drop fills an
  -- empty slot for him (gainHigh = math.huge) -> never "needed over a bigger
  -- upgrade". Chest SD 100 + INT 10; consensus +2.
  local d = F.setSources(F.clone(F.data), "MAGE_FROST", {
    F.data.Specs.MAGE_FROST.scores, { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.5 } })
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, INT = 10 },
    name = "Robe", link = "[Robe]" })
  local roller = F.player({ guid = "m", name = "Roller", equipped = { CHEST = old("CHEST", "INT", 0.3, 103, 2) } })
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, d), d, CTX))
  -- control: both Frost sources weigh INT -> +2 everywhere -> offense
  d = agreeing(F.clone(F.data), "MAGE_FROST")
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, d), d, CTX))
end

function TestReputation:test_greed_low_agreement_multi_source_records()
  -- A shaky (low or missing agreement) spec with 2+ sources no longer blocks
  -- rule 3 when no source rates the item a real upgrade.
  local d = F.clone(F.data)
  d.Specs.MAGE_FROST.agreement = "low"
  local roller = mage(3)
  lu.assertNotNil((greed(roller, { roller, lock(1) }, chest(), d)))
  d.Specs.MAGE_FROST.agreement = nil
  lu.assertNotNil((greed(roller, { roller, lock(1) }, chest(), d)))
  d.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local r2 = mage(1)
  lu.assertNotNil((greed(r2, { r2, lock(3) }, chest(), d)))
end

function TestReputation:test_greed_one_source_real_upgrade_for_other_blocks()
  -- Crit chest (crit 2), Frost guides agreeing: roller +2. Warlock worn
  -- 111.2/1.03: consensus +3, but Guide A (116.8) +8.2 -> a real upgrade.
  local item = critChest(2)
  local d = agreeing(F.clone(F.data), "MAGE_FROST")
  local roller = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 114, 2)
  local w = sdPlayer("w", "Lock", "WARLOCK", "WARLOCK_AFFLICTION", 111.2, 3)
  local o, v = greed(roller, { roller, w }, item, d)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNil(o)
  -- control: Affliction guides agreeing -> +3 everywhere -> offense
  agreeing(d, "WARLOCK_AFFLICTION")
  lu.assertNotNil((greed(roller, { roller, w }, item, d)))
  -- inclusive threshold: one source at exactly +5% (it computes as
  -- 4.9999999999999973) is a real upgrade; the consensus is +2.16%.
  local d5 = agreeing(F.clone(F.data), "MAGE_FROST")
  F.setSources(d5, "WARLOCK_AFFLICTION", { F.data.Specs.WARLOCK_AFFLICTION.scores,
    { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.61, STA = 0.2 } })
  local r1 = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 107, 2)
  local w5 = sdPlayer("w", "Lock", "WARLOCK", "WARLOCK_AFFLICTION", 100 + 0.61 * 14, 5)
  lu.assertNil((greed(r1, { r1, w5 }, critChest(1), d5)))
end

function TestReputation:test_rule1_empty_slot_best_other_counts()
  -- The best other fills an empty slot: above any percentage, under the
  -- ranges and under the single-source fallback alike.
  local item, roller = chest(), mage(2)
  local bare = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION" })
  local o = R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, bare }), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertTrue(o.best.emptySlot)
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST", "WARLOCK_AFFLICTION")
  o = R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, bare }, d), d, CTX)
  lu.assertNotNil(o)
  lu.assertTrue(o.best.emptySlot)
end

function TestReputation:test_greed_one_source_real_upgrade_for_roller_blocks()
  -- Crit chest (crit 2): the roller's consensus +2, Guide A +7.0.
  local item = critChest(2)
  local roller = sdPlayer("m", "Roller", "MAGE", "MAGE_FROST", 114, 2)
  lu.assertNil((greed(roller, { roller }, item)))
  local d = agreeing(F.clone(F.data), "MAGE_FROST")
  lu.assertNotNil((greed(roller, { roller }, item, d)))
end

function TestReputation:test_greed_source_reading_slot_as_empty_blocks()
  -- Affliction sources: the consensus, and one without STA. The warlock's worn
  -- chest carries only STA (consensus +1 for an SD chest), so under that
  -- guide the drop fills an empty slot for him.
  local d = F.setSources(F.clone(F.data), "WARLOCK_AFFLICTION", {
    F.data.Specs.WARLOCK_AFFLICTION.scores, { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.4 } })
  local roller = mage(2)
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = old("CHEST", "STA", 0.2, 100, 1) } })
  lu.assertNil((greed(roller, { roller, w }, chest(), d)))
  d = agreeing(F.clone(F.data), "WARLOCK_AFFLICTION")
  lu.assertNotNil((greed(roller, { roller, w }, chest(), d)))
end

function TestReputation:test_greed_source_build_reading_blocks()
  -- Frost sources: the consensus, and one rating SD at 0.5. Drop: chest
  -- SD 100 + SPI 10. The other mage wears an SD 102 chest, 4 SPI pieces and 3
  -- STA pieces -> SPI build (stamina is never one, R47), share 4/8. Spec
  -- reading: -1.96% under every source. Build reading (SPI weight 0.5):
  -- consensus 105/102 -> +2.94%, the half-SD guide 55/51 -> +7.84% (real).
  local function data(halfSD)
    local s = F.data.Specs.MAGE_FROST.scores
    local other = F.clone(s)
    if halfSD then other.SPELL_DAMAGE = 0.5 end
    return F.setSources(F.clone(F.data), "MAGE_FROST", { s, other })
  end
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 10 },
    name = "Robe", link = "[Robe]" })
  local roller = mage(2)
  local n = F.player({ guid = "n", name = "Other", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 102 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do n.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  for _, slot in ipairs({ "HANDS", "WAIST", "FEET" }) do n.equipped[slot] = F.item({ slot = slot, stats = { STA = 1 } }) end
  local o, v = greed(roller, { roller, n }, item, data(true))
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNil(o)
  -- control: both sources rate SD alike -> +2.94% at most -> offense
  lu.assertNotNil((greed(roller, { roller, n }, item, data(false))))
end

-- ===== R30 (fix round 1): the consensus can fall outside [gainLow, gainHigh] =====

-- Retribution (fixture): consensus STR 1.0 / AGI 0.5, guides 0.8 / 0.56 and
-- 0.7 / 0.44. An STR-vs-AGI swap puts the consensus gain outside the range.
local function paladin(guid, name, slot, worn)
  return F.player({ guid = guid, name = name, class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    equipped = { [slot] = F.item({ slot = slot, stats = worn }) } })
end

local function plateHelm(stats) return F.item({ slot = "HEAD", armorType = "PLATE", stats = stats,
  name = "Helm", link = "[Helm]" }) end

function TestReputation:test_rule1_consensus_real_roller_blocks_although_every_source_is_small()
  -- Case A. Plate helm STR 10.7; the roller wears AGI 20: consensus
  -- 10.7/10 = +7.0% (a listed real upgrade), guides -23.6% and -14.9%.
  -- The other wears STR 4: +167.5% under every guide.
  local item = plateHelm({ STR = 10.7 })
  local roller = paladin("r", "Roller", "HEAD", { AGI = 20 })
  local other = paladin("o", "Other", "HEAD", { STR = 4 })
  local v = eval(item, { roller, other })
  lu.assertEquals(v.bySpec[2].player.guid, "r")
  near(v.bySpec[2].gainPct, 7)
  near(v.bySpec[2].gainHigh, 0.7 * 10.7 / (0.44 * 20) * 100 - 100)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

function TestReputation:test_rule1_consensus_best_below_big_blocks_although_every_source_is_big()
  -- Case B. Plate helm AGI 22.7; the roller wears the same (0%). The other
  -- wears STR 10: consensus 11.35/10 = +13.5% (< 15), guides +58.9% / +42.7%.
  -- Stat fit is switched off (minStatFit 0) to pin the range mechanics
  -- alone; with it on (checked at the end) nothing changes.
  local item = plateHelm({ AGI = 22.7 })
  local roller = paladin("r", "Roller", "HEAD", { AGI = 22.7 })
  local other = paladin("o", "Other", "HEAD", { STR = 10 })
  local other9 = paladin("o", "Other", "HEAD", { STR = 9 })
  withDefaults({ minStatFit = 0 }, function()
    local v = eval(item, { roller, other })
    near(v.bySpec[1].gainPct, 13.5)
    near(v.bySpec[1].gainLow, 0.44 * 22.7 / 7 * 100 - 100)
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
    -- control: the other wears STR 9 -> consensus +26.1% -> offense
    local o = R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, other9 }), F.data, CTX)
    lu.assertNotNil(o)
    near(o.best.gainPct, 11.35 / 9 * 100 - 100)
  end)
  -- R34: every Retribution guide values AGI, so with the fit on the results
  -- are the same.
  local v = eval(item, { roller, other })
  near(v.bySpec[1].gainLow, 0.44 * 22.7 / 7 * 100 - 100)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, other9 }), F.data, CTX))
end

function TestReputation:test_rule1_consensus_gap_is_required_too()
  -- Margin raised to 20. Plate helm AGI 23.2; roller 0%. The other wears
  -- STR 10: consensus +16% (gap 16 <= 20), guides +62.4% / +45.8% (gap > 20).
  -- Stat fit off (minStatFit 0) pins the range mechanics alone.
  local item = plateHelm({ AGI = 23.2 })
  local roller = paladin("r", "Roller", "HEAD", { AGI = 23.2 })
  local other = paladin("o", "Other", "HEAD", { STR = 10 })
  withDefaults({ closeMarginPts = 20, minStatFit = 0 }, function()
    local v = eval(item, { roller, other })
    near(v.bySpec[1].gainPct, 16)
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  end)
  withDefaults({ closeMarginPts = 15, minStatFit = 0 }, function()
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, other }), F.data, CTX))
  end)
  -- with the fit on (R34: AGI valued by every guide) the same
  withDefaults({ closeMarginPts = 15 }, function()
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, other }), F.data, CTX))
  end)
end

function TestReputation:test_rule1_fallback_mixed_uses_best_consensus()
  -- The roller's spec has one source, the best other's has two: the fallback
  -- (today's rule) judges the best other by his consensus gain. Cloak AGI
  -- 22.7: mage roller -100%; paladin consensus +13.5% (< 15) although his
  -- guides say +42.7% and more.
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
  local item = F.item({ slot = "BACK", stats = { AGI = 22.7 }, name = "Cloak", link = "[Cloak]" })
  local roller = F.player({ guid = "m", name = "Roller", equipped = { BACK = F.item({ slot = "BACK", stats = { SPELL_DAMAGE = 10 } }) } })
  local v = eval(item, { roller, paladin("o", "Other", "BACK", { STR = 10 }) }, d)
  near(v.bySpec[1].gainLow, 0.44 * 22.7 / 7 * 100 - 100)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
  -- control: consensus +26.1% -> the fallback records
  v = eval(item, { roller, paladin("o", "Other", "BACK", { STR = 9 }) }, d)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
end

function TestReputation:test_greed_consensus_real_upgrade_blocks_for_ranged_spec()
  -- Rule 3 on a 2-source spec: the consensus +7.0% blocks although every
  -- guide says the item is no upgrade (case A numbers). The verdict lists are
  -- hidden so only scanSpecs decides; first for the roller, then for another.
  local item = plateHelm({ STR = 10.7 })
  local roller = paladin("r", "Roller", "HEAD", { AGI = 20 })
  lu.assertNil((greed(roller, { roller }, item, nil, true, emptyLists)))
  local calm = paladin("r", "Roller", "HEAD", { STR = 10.7 }) -- 0% everywhere
  lu.assertNotNil((greed(calm, { calm }, item, nil, true, emptyLists)))
  local cloak = F.item({ slot = "BACK", stats = { STR = 10.7 }, name = "Cloak", link = "[Cloak]" })
  local m = F.player({ guid = "m", name = "Roller", equipped = { BACK = F.item({ slot = "BACK", stats = { SPELL_DAMAGE = 10 } }) } })
  local other = paladin("o", "Other", "BACK", { AGI = 20 })
  lu.assertNil((greed(m, { m, other }, cloak, nil, true, emptyLists)))
  lu.assertNotNil((greed(m, { m, paladin("o", "Other", "BACK", { STR = 10.7 }) }, cloak, nil, true, emptyLists)))
end

function TestReputation:test_rule1_fallback_roller_judged_by_consensus()
  -- Retribution left with one source (Guide A) -> the fallback. Case A: the
  -- roller's consensus is +7.0% (a real upgrade) although that guide says
  -- -23.6%: today's rule judges the consensus -> nil.
  local d = F.clone(F.data)
  d.Specs.PALADIN_RETRIBUTION.sourceWeights = { d.Specs.PALADIN_RETRIBUTION.sourceWeights[1] }
  local item = plateHelm({ STR = 10.7 })
  local other = paladin("o", "Other", "HEAD", { STR = 4 })
  local roller = paladin("r", "Roller", "HEAD", { AGI = 20 })
  local v = eval(item, { roller, other }, d)
  near(v.bySpec[2].gainHigh, 0.8 * 10.7 / (0.56 * 20) * 100 - 100)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
  -- control: worn AGI 30 -> consensus -28.7% -> offense
  roller = paladin("r", "Roller", "HEAD", { AGI = 30 })
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, other }, d), d, CTX))
end

-- ===== Task 18: stat fit (design 5.4, R33) =====

-- The owner's example ring (see test_rank): Frost value 1.5, fit 5/11
-- (poor); Protection value 15, fit 6/11.
local function band() return F.item({ slot = "FINGER", stats = { STA = 12, INT = 5, ARMOR_BONUS = 60 },
  name = "Band", link = "[Band]" }) end

local function ringMage(guid, name, gain)
  return F.player({ guid = guid, name = name, equipped = {
    FINGER1 = old("FINGER1", "INT", 0.3, 1.5, gain), FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
end

local function tank(gain)
  return F.player({ guid = "t", name = "Tank", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = old("FINGER1", "STA", 1.0, 15, gain), FINGER2 = F.item({ slot = "FINGER", stats = { STA = 40 } }) } })
end

-- Frost guides: the consensus, and one rating bonus armor like a tank's
-- (ring fit 1 under it, and a value of 7.5).
local function armorGuide()
  local s = F.clone(F.data.Specs.MAGE_FROST.scores)
  s.ARMOR_BONUS = 1.0
  return F.setSources(F.clone(F.data), "MAGE_FROST", { F.data.Specs.MAGE_FROST.scores, s })
end

function TestReputation:test_rule1_poor_fit_roller_over_good_fit_upgrade()
  -- The mage's +50% is a poor fit (no upgrade); the tank's +20% is a good fit.
  local roller = ringMage("m", "Mage", 50)
  local v = eval(band(), { roller, tank(20) })
  lu.assertFalse(R().IsExempt("m", v))
  local o = R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  -- evidence keeps the raw consensus gains: what the player sees
  near(o.rollerGain, 50)
  lu.assertEquals(o.best.name, "Tank")
  lu.assertEquals(o.best.specId, "WARRIOR_PROTECTION")
  near(o.best.gainPct, 20)
  -- control: without the fit rule the mage's +50% is a real upgrade
  withDefaults({ minStatFit = 0 }, function()
    lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(band(), { roller, tank(20) }), F.data, CTX))
  end)
end

function TestReputation:test_rule1_one_good_fit_guide_protects_roller()
  -- Under the bonus-armor guide the ring is a good fit and a huge gain for
  -- the mage: not every guide agrees he gained nothing.
  local d = armorGuide()
  local roller = ringMage("m", "Mage", 50)
  local v = eval(band(), { roller, tank(20) }, d)
  lu.assertEquals(v.poorFit, { "Mage" }) -- the consensus still says poor fit
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
end

function TestReputation:test_rule1_rechecks_best_others_fit()
  -- Rule 1 judges the best other by his own fit too, even when handed a
  -- verdict built under other settings (stat fit off): the mage's +50%
  -- (fit 5/11) is no "much bigger upgrade". Roller: a warlock whose ring is
  -- better (-76%).
  local roller = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local v
  withDefaults({ minStatFit = 0 }, function()
    v = eval(band(), { roller, ringMage("m", "Mage", 50) })
    lu.assertEquals(v.bySpec[1].player.name, "Mage")
    lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX)) -- control
  end)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
end

function TestReputation:test_rule1_best_other_poor_fit_guide_blocks()
  -- The tank's guides: the consensus, and one scoring stamina and bonus
  -- armor 0.2, under the valued cutoff (stamina neutral, ring fit 0, poor;
  -- +44% raw). Under it the tank gains nothing (B fails on gainLow).
  local d = F.setSources(F.clone(F.data), "WARRIOR_PROTECTION", {
    F.data.Specs.WARRIOR_PROTECTION.scores,
    { STA = 0.2, DEFENSE = 0.8, STR = 0.5, AGI = 0.4, ARMOR = 0.5, ARMOR_BONUS = 0.2 } })
  local roller = ringMage("m", "Mage", 50)
  local v = eval(band(), { roller, tank(20) }, d)
  near(v.bySpec[1].gainLow, 0)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, d, CTX))
end

function TestReputation:test_rule1_poor_fit_empty_slot_roller()
  -- R33 table: an empty slot with a poor fit counts 0, so the "fills an empty
  -- slot" shield no longer covers a wrong-stat item. Evidence: no roller gain.
  local roller = F.player({ guid = "m", name = "Mage", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  local v = eval(band(), { roller, tank(20) })
  local o = R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX)
  lu.assertNotNil(o)
  lu.assertNil(o.rollerGain)
  -- control: a good-fit item into the empty slot is never an offense
  local sdRing = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 } })
  local lk = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = old("FINGER1", "SPELL_DAMAGE", 1, 10, 40), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(sdRing, { roller, lk }), F.data, CTX))
end

function TestReputation:test_greed_poor_fit_gain_of_other_does_not_block()
  -- Rule 3. Roller: a warlock whose ring is better (-76%). The other mage's
  -- +50% is a poor fit: nobody gains really -> offense.
  local roller = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local other = ringMage("m", "Mage", 50)
  local o, v = greed(roller, { roller, other }, band())
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertEquals(v.poorFit, { "Mage" })
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "NEED_ON_GREED")
  -- control: without the fit rule the other mage's +50% blocks (lists hidden,
  -- so the scan of the other player decides)
  withDefaults({ minStatFit = 0 }, function()
    lu.assertNil((greed(roller, { roller, other }, band(), nil, true, emptyLists)))
  end)
  -- one guide giving the ring a good fit and a real gain still blocks
  local d = armorGuide()
  local o2, v2 = greed(roller, { roller, other }, band(), d)
  lu.assertEquals(#v2.bySpec + #v2.byBuild, 0)
  lu.assertNil(o2)
end

function TestReputation:test_greed_poor_fit_roller_records_raw_gain()
  -- The owner's case end to end: the mage Needs the ring, nobody gains
  -- really. The evidence keeps his raw +50%.
  local roller = ringMage("m", "Mage", 50)
  local o = greed(roller, { roller }, band())
  lu.assertNotNil(o)
  near(o.rollerGain, 50)
  -- R33 table: an empty ring slot with a poor fit counts 0 too; there is no
  -- raw percentage to show. (R49: the band's INT sliver, which the mage
  -- class values, now protects an empty-slot roller; a ring with nothing a
  -- mage values is still recorded.)
  local bare = F.player({ guid = "m", name = "Mage", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  lu.assertNil((greed(bare, { bare }, band())))
  local stamina = F.item({ slot = "FINGER", stats = { STA = 12, ARMOR_BONUS = 60 }, name = "Band", link = "[Band]" })
  o = greed(bare, { bare }, stamina)
  lu.assertNotNil(o)
  lu.assertNil(o.rollerGain)
  -- the evidence is the best raw gain over the specs that have one: Enh +2,
  -- while Resto reads the helm as an empty slot (worn: nothing Resto weighs).
  -- R38 judges the roller by class fit, so the helm must be a poor fit for
  -- the whole class: SPI (no shaman guide weighs it) dominates, 1.1/41.1.
  local helm = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 1, SPI = 40, INT = 0.1 }, name = "Helm" })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 1 / 1.02 } }) } })
  lu.assertTrue(NS.Rank.GainRange(sham, helm, "SHAMAN_RESTORATION", nil, F.data).consensus.emptySlot)
  o = greed(sham, { sham }, helm)
  lu.assertNotNil(o)
  near(o.rollerGain, 2)
end

function TestReputation:test_greed_shaky_spec_raw_gain_blocks_despite_poor_fit()
  -- A single-source spec with low agreement: its fit comes from the same
  -- shaky weights, so any raw gain still blocks.
  local roller = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local other = ringMage("m", "Mage", 3)
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
  d.Specs.MAGE_FROST.agreement = "low"
  lu.assertNil((greed(roller, { roller, other }, band(), d)))
  -- ... and so does an empty slot
  local bare = F.player({ guid = "b", name = "Bare", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  lu.assertNil((greed(roller, { roller, bare }, band(), d)))
  -- control: the same spec with good agreement -> offense
  d.Specs.MAGE_FROST.agreement = "high"
  lu.assertNotNil((greed(roller, { roller, other }, band(), d)))
  lu.assertNotNil((greed(roller, { roller, bare }, band(), d)))
end

-- ===== R38 / R39: fit never helps accuse (review fix round 1) =====

-- The gap tank (fixture PALADIN_PROTECTION): no paladin guide weighs BLOCK,
-- BLOCK_VALUE or ARMOR_BONUS, as in the generated data.
local function palTank(equipped)
  return F.player({ guid = "t", name = "Tank", class = "PALADIN", lootSpec = "PALADIN_PROTECTION", equipped = equipped })
end

local function judge(roller, players, item, data)
  local d = data or F.data
  local v = eval(item, players, d)
  return R().EvaluateBiggerUpgrade(roller, true, v, d, CTX), R().EvaluateNeedOnGreed(roller, true, players, v, d, CTX), v
end

function TestReputation:test_r38_scen3_tank_items_never_accuse_the_tank()
  -- The reviewer's scen3: the tank Needs his own tank items. Worn shield STA
  -- 10 / DEF 4 / ARMOR 1200; rings STA 6 and 8. R39: Protection values
  -- stamina, so it counts: block shield 20/34, block-value shield 20/27.5,
  -- bonus-armor ring 15/23. (Before, stamina was neutral: 0.30, 0.44, 0.27.)
  local function tank()
    return palTank({ MAINHAND = F.item({ slot = "WEAPON_1H", stats = { STR = 5 } }),
      OFFHAND = F.item({ slot = "SHIELD", stats = { STA = 10, DEFENSE = 4, ARMOR = 1200 } }),
      FINGER1 = F.item({ slot = "FINGER", stats = { STA = 6 } }), FINGER2 = F.item({ slot = "FINGER", stats = { STA = 8 } }) })
  end
  local items = {
    F.item({ slot = "SHIELD", stats = { STA = 14, DEFENSE = 6, BLOCK = 1, ARMOR = 1600 }, name = "Kite" }),
    F.item({ slot = "SHIELD", stats = { STA = 14, DEFENSE = 6, BLOCK_VALUE = 15, ARMOR = 1600 }, name = "Wall" }),
    F.item({ slot = "FINGER", stats = { STA = 12, DEFENSE = 3, ARMOR_BONUS = 80 }, name = "Band" }),
  }
  local fits = { 20 / 34, 20 / 27.5, 15 / 23 }
  for i, item in ipairs(items) do
    local t = tank()
    local players = { t, F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT" }), F.player({ guid = "m", name = "Mag" }) }
    local o1, o3, v = judge(t, players, item)
    lu.assertNil(o1)
    lu.assertNil(o3)
    lu.assertEquals(#v.bySpec, 1)
    lu.assertEquals(v.bySpec[1].player.name, "Tank")
    near(v.bySpec[1].statFit, fits[i])
  end
end

-- scen5/scen6 rings. Bonus armor is scaled to the generated data's budget
-- points (100 x 0.0714 = 7.14; the fixture budget is 0.1).
local function grom()
  return palTank({ FINGER1 = F.item({ slot = "FINGER", stats = { STA = 5 }, name = "Old1" }),
    FINGER2 = F.item({ slot = "FINGER", stats = { STA = 6, STR = 2 }, name = "Old2" }) })
end

local function kaelith(f1)
  return F.player({ guid = "k", name = "Kaelith", equipped = { FINGER1 = F.item({ slot = "FINGER", stats = f1, name = "M1" }),
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 8, SPELL_DAMAGE = 7 }, name = "M2" }) } })
end

function TestReputation:test_r38_scen5_owner_band_variants_never_accuse_the_tank()
  local variants = {
    { STA = 12, INT = 4, ARMOR = 100 },
    { STA = 12, INT = 4, ARMOR_BONUS = 71.4 },
    { STA = 12, SPI = 4, ARMOR = 100 },
    { STA = 12, STR = 4, ARMOR_BONUS = 71.4 },
  }
  for _, stats in ipairs(variants) do
    local band = F.item({ slot = "FINGER", stats = stats, name = "Band", link = "[Band]" })
    local g, k = grom(), kaelith({ INT = 1, SPELL_DAMAGE = 1 })
    local o1, o3, v = judge(g, { g, k }, band)
    lu.assertNil(o1)
    lu.assertNil(o3)
    lu.assertEquals(#v.bySpec, 1)
    lu.assertEquals(v.bySpec[1].player.name, "Tank")
  end
end

function TestReputation:test_r38_scen6_small_stat_does_not_accuse_the_tank()
  -- STA 12 / SD 3 / ARMOR 100. Tank: fit 12/15 (R39), +240%. Mage: fit 1,
  -- +900% over a weak ring. Before, the tank's fit was 0 (stamina neutral,
  -- SD unvalued) and his +240% was recorded as BIGGER_UPGRADE.
  local band = F.item({ slot = "FINGER", stats = { STA = 12, SPELL_DAMAGE = 3, ARMOR = 100 }, name = "Band", link = "[Band]" })
  local g, k = grom(), kaelith({ INT = 1 })
  local o1, o3, v = judge(g, { g, k }, band)
  lu.assertNil(o1)
  lu.assertNil(o3)
  lu.assertEquals(#v.bySpec, 2)
  lu.assertEquals(v.bySpec[1].player.name, "Kaelith")
  lu.assertEquals(v.bySpec[2].player.name, "Tank")
  near(v.bySpec[2].gainPct, 240)
end

function TestReputation:test_r38_owner_case_still_records_the_mage()
  -- The mage Needs a stamina / bonus-armor ring over the tank's real
  -- upgrade. Nothing on it matters to any mage guide (stamina is neutral:
  -- no mage guide scores it >= 0.25): class fit 0 -> BIGGER_UPGRADE.
  -- Reviewer's variant: STA 12 / STR 4 / bonus armor; the mage's -100%.
  local strBand = F.item({ slot = "FINGER", stats = { STA = 12, STR = 4, ARMOR_BONUS = 71.4 }, name = "Band", link = "[Band]" })
  local g, k = grom(), kaelith({ INT = 1, SPELL_DAMAGE = 1 })
  local o = judge(k, { g, k }, strBand)
  lu.assertNotNil(o)
  lu.assertEquals(o.best.name, "Tank")
  near(NS.Fit.ClassFit(strBand.stats, "MAGE", F.data), 0)
  -- ... and with nothing on it: an empty ring slot (worth math.huge with a
  -- good fit) counts 0 with class fit 0
  local bare = F.item({ slot = "FINGER", stats = { STA = 12, ARMOR_BONUS = 71.4 }, name = "Bare", link = "[Bare]" })
  local empty = F.player({ guid = "k", name = "Kaelith", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 8 } }) } })
  local o2, _, v = judge(empty, { grom(), empty }, bare)
  lu.assertEquals(v.bySpec[1].player.name, "Tank")
  lu.assertNotNil(o2)
  lu.assertNil(o2.rollerGain)
  withDefaults({ minStatFit = 0 }, function()
    lu.assertNil((judge(empty, { grom(), empty }, bare)))
  end)
  -- the R33 band (INT sliver, +50% raw) still records too
  local roller = ringMage("m", "Mage", 50)
  lu.assertNotNil((judge(roller, { roller, tank(20) }, band())))
end

-- One Combat guide weighs HASTE at score 0.2 (2.8 per 1%, budget 14):
-- class-valued (at least classLowScore, 0.15) and under the spec cutoff
-- (buildLowScore, 0.25).
local function hasteData()
  local d = F.clone(F.data)
  d.Specs.ROGUE_COMBAT.sourceWeights[3].weights.HASTE = 0.2 * 14
  return d
end

local function hasteRing() return F.item({ slot = "FINGER", stats = { AGI = 10, HASTE = 1, STA = 8 }, name = "Loop", link = "[Loop]" }) end

local function rogue(gain)
  return F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    FINGER1 = old("FINGER1", "AGI", 0.6, 6, gain), FINGER2 = F.item({ slot = "FINGER", stats = { AGI = 40 } }) } })
end

function TestReputation:test_r38_only_beneficiary_with_class_valued_stats_is_not_accused()
  -- Rogue AGI 10 / HASTE 1% / STA 8: spec fit 10/24 (poor), class fit 1;
  -- +40% raw. Alone, he is no NEED_ON_GREED.
  local d = hasteData()
  local r = rogue(40)
  local o1, o3, v = judge(r, { r }, hasteRing(), d)
  lu.assertEquals(v.poorFit, { "Rog" }) -- the advisor still notes the fit
  lu.assertNil(o3)
  -- control: no guide weighs HASTE -> class fit 10/24 too -> recorded
  lu.assertNotNil((select(2, judge(r, { r }, hasteRing()))))
  -- Enhancement AP 40 / HIT 1% / STA 8 with AP scored 0.2 (below the spec
  -- cutoff 0.25, at or above the class cutoff 0.15): spec fit 14/34, class
  -- fit 1; +40% raw.
  local e = F.clone(F.data)
  local enh = e.Specs.SHAMAN_ENHANCEMENT
  enh.scores.AP, enh.weights.AP = 0.2, 0.1
  for _, src in ipairs(enh.sourceWeights) do src.weights.AP = 0.1 end
  local item = F.item({ slot = "FINGER", stats = { AP = 40, HIT = 1, STA = 8 }, name = "Ring", link = "[Ring]" })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = {
    FINGER1 = old("FINGER1", "AGI", 0.6, 8, 40), FINGER2 = F.item({ slot = "FINGER", stats = { AGI = 40 } }) } })
  near(NS.Fit.StatFit(item.stats, NS.Build.Profile("SHAMAN_ENHANCEMENT", nil, e), e), 14 / 34)
  _, o3, v = judge(sham, { sham }, item, e)
  lu.assertEquals(v.poorFit, { "Sham" })
  lu.assertNil(o3)
end

function TestReputation:test_r38_others_class_valued_gain_blocks_rule3()
  -- Warlock roller (the ring is worth nothing to him); the rogue's +40% on
  -- the AGI / HASTE ring is a poor spec fit but real by class fit: blocks.
  local d = hasteData()
  local roller = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 10 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local _, o3, v = judge(roller, { roller, rogue(40) }, hasteRing(), d)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNil(o3)
  -- control: no guide weighs HASTE -> recorded
  lu.assertNotNil((select(2, judge(roller, { roller, rogue(40) }, hasteRing()))))
end

function TestReputation:test_r38_rule1_roller_judged_by_class_fit()
  -- A Fury warrior Needs a tank helm (DEFENSE 20 + STR 2) over a Protection
  -- warrior's +30%. Fury's own fit is 2/22, but his class values DEFENSE:
  -- his +100% stays a gain -> no BIGGER_UPGRADE.
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { DEFENSE = 20, STR = 2 }, name = "Helm", link = "[Helm]" })
  local fury = F.player({ guid = "f", name = "Fury", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { STR = 1 } }) } })
  local prot = F.player({ guid = "p", name = "Prot", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION",
    equipped = { HEAD = old("HEAD", "DEFENSE", 0.8, 17, 30) } })
  local o1, _, v = judge(fury, { fury, prot }, helm)
  lu.assertEquals(v.bySpec[1].player.name, "Prot")
  lu.assertEquals(v.poorFit, { "Fury" })
  lu.assertNil(o1)
  -- control: a ring of a stat no warrior guide weighs (HEALING 40 + STR 2):
  -- class fit 2/22 -> Fury's +100% is no gain, and the priest's +30% (fit
  -- 20/22) is a much bigger upgrade -> recorded
  local ring = F.item({ slot = "FINGER", stats = { HEALING = 40, STR = 2 }, name = "Halo", link = "[Halo]" })
  local f2 = F.player({ guid = "f", name = "Fury", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { STR = 1 } }), FINGER2 = F.item({ slot = "FINGER", stats = { STR = 40 } }) } })
  local pri = F.player({ guid = "p", name = "Pri", class = "PRIEST", lootSpec = "PRIEST_HOLY", equipped = {
    FINGER1 = old("FINGER1", "HEALING", 0.5, 20, 30), FINGER2 = F.item({ slot = "FINGER", stats = { HEALING = 100 } }) } })
  near(NS.Fit.ClassFit(ring.stats, "WARRIOR", F.data), 2 / 22)
  lu.assertNotNil((judge(f2, { f2, pri }, ring)))
end

function TestReputation:test_r38_build_profile_counts_in_class_fit()
  -- A mage with a SPI build (four SPI pieces, share 4/6) Needs a SPI ring
  -- (SPI 12 + SD 2) alone. No mage guide weighs SPI (class fit 2/14), but
  -- his build reading does: there the ring is a real upgrade -> blocked.
  -- The verdict lists are hidden so only the rule-3 scan decides.
  local ring = F.item({ slot = "FINGER", stats = { SPI = 12, SPELL_DAMAGE = 2 }, name = "Ring", link = "[Ring]" })
  local m = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 1 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local plain = F.clone(m)
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do m.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  lu.assertEquals(NS.Build.Detect(m, "MAGE_FROST", F.data).stat, "SPI")
  lu.assertNil((greed(m, { m }, ring, nil, true, emptyLists)))
  -- control: without the SPI pieces (no build) -> recorded
  lu.assertNotNil((greed(plain, { plain }, ring, nil, true, emptyLists)))
end

function TestReputation:test_r38_real_flags_keep_one_real_test()
  -- Minor 1: "a source is real" is ns.Fit.IsReal, not "bound >= threshold".
  -- At realUpgradePct 0 a poor-fit reading (fit-adjusted 0) is still no
  -- real upgrade.
  withDefaults({ realUpgradePct = 0 }, function()
    -- Rule 3: chest SD 10 + SPI 90 (class fit 0.1 for mages and warlocks).
    -- The warlock's +100% raw is no real upgrade; the roller loses 50%.
    local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 10, SPI = 90 }, name = "Robe", link = "[Robe]" })
    local roller = F.player({ guid = "m", name = "Roller", equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 20 } }) } })
    local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 5 } }) } })
    local o, v = greed(roller, { roller, w }, item)
    lu.assertEquals(#v.bySpec + #v.byBuild, 0)
    lu.assertNotNil(o)
    -- (Its R32 half, rule 2, is test_r40_real_means_fit_is_real.)
  end)
end

-- ===== R40: rule 2 fires only when no single spec explains every Need =====
-- (Replaces R17 / R32 single-spec attribution: AttributeSpec is gone.)

-- Plate helm STR 12 + STA 10: STR valued by both warrior specs, stamina
-- counted only where valued (Protection): fit 1 for both.
local function plate() return F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 12, STA = 10 },
  name = "Helm", link = "[Helm]" }) end

local function warrior(loot, worn)
  return F.player({ guid = "x", name = "War", class = "WARRIOR", lootSpec = loot,
    equipped = { HEAD = F.item({ slot = "HEAD", stats = worn }) } })
end

function TestReputation:test_r40_any_source_reading_counts()
  -- Was R32's "loot spec gains under some guide". Fury guides rate STA 0.1
  -- and 0.2 while the consensus does not (like a game-math floor); stamina
  -- stays neutral for them (score < buildLowScore). Worn helm STR 12.2:
  -- Fury consensus 12/12.2 = -1.6%, guides +6.6% and +14.8% (fit 1).
  -- Protection: +162%. Both specs explain the roll.
  local d = F.setSources(F.clone(F.data), "WARRIOR_FURY", {
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.1 },
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.2 } })
  local p = warrior("WARRIOR_FURY", { STR = 12.2 })
  local r = NS.Rank.GainRange(p, plate(), "WARRIOR_FURY", nil, d)
  lu.assertTrue(type(r.value) == "number" and r.value < 0)
  near(r.high, 14 / 12.2 * 100 - 100)
  lu.assertEquals(R().FitSpecs(p, plate(), d), specSet("WARRIOR_FURY", "WARRIOR_PROTECTION"))
  -- control: guides agreeing with the consensus -> Fury gains nothing anywhere
  lu.assertEquals(R().FitSpecs(p, plate(), F.data), specSet("WARRIOR_PROTECTION"))
  -- a spec's only source is a reading too (was: ranges only with minSources)
  d = F.setSources(F.clone(F.data), "WARRIOR_FURY", {
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.2 } })
  lu.assertEquals(R().FitSpecs(p, plate(), d), specSet("WARRIOR_FURY", "WARRIOR_PROTECTION"))
end

function TestReputation:test_r40_consensus_reading_counts()
  -- Was R32's "off-spec real under every guide". Loot spec Fury, worn helm
  -- STR 20: -40% under every guide. Protection: consensus 16/10 = +60%, but
  -- a guide rating STA 0.5 / STR 0.9 reads 15.8/18 = -12%. One reading is
  -- enough -> {PROT}.
  local d = F.setSources(F.clone(F.data), "WARRIOR_PROTECTION", {
    F.data.Specs.WARRIOR_PROTECTION.scores, { STA = 0.5, DEFENSE = 0.8, STR = 0.9, AGI = 0.4, ARMOR = 0.5 } })
  local p = warrior("WARRIOR_FURY", { STR = 20 })
  near(NS.Rank.GainRange(p, plate(), "WARRIOR_PROTECTION", nil, d).low, 15.8 / 18 * 100 - 100)
  lu.assertEquals(R().FitSpecs(p, plate(), d), specSet("WARRIOR_PROTECTION"))
  -- The consensus alone: Retribution's consensus is not its guides' mean
  -- (the R30 fixture). Plate helm STR 10 over AGI 20/1.1: consensus +10%,
  -- guides -21.4% and -12.5% -> {RET} by its consensus reading only.
  -- (Protection reads -17.5%.)
  local ret = F.player({ guid = "r", name = "Ret", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 20 / 1.1 } }) } })
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 10 } })
  local r = NS.Rank.GainRange(ret, helm, "PALADIN_RETRIBUTION", nil, F.data)
  near(r.value, 10)
  near(r.high, -12.5)
  lu.assertFalse(r.anyReal)
  lu.assertEquals(R().FitSpecs(ret, helm, F.data), specSet("PALADIN_RETRIBUTION"))
end

function TestReputation:test_r40_spec_fit_decides()
  -- Was R38's class fit on R32's loot side. Spec fit is the discriminator
  -- ("whose stats are these?"). Loot spec Fury, helm DEFENSE 20 + STR 2:
  -- by class fit (the warrior class values DEFENSE) Fury gains +100%, but
  -- Fury's own fit is 2/22 -> only Protection (+3300%) explains the roll.
  local item = F.item({ slot = "HEAD", armorType = "PLATE", stats = { DEFENSE = 20, STR = 2 } })
  local p = warrior("WARRIOR_FURY", { STR = 1 })
  near(NS.Rank.GainRange(p, item, "WARRIOR_FURY", nil, F.data, true).value, 100)
  lu.assertEquals(R().FitSpecs(p, item, F.data), specSet("WARRIOR_PROTECTION"))
  -- an off-spec raw upgrade with a poor fit explains nothing: Enh loot spec,
  -- mail head AGI 50 + HEALING 10. Enh -16.7%; Resto +400% raw, fit 5/55
  -- (1 by class fit) -> {}
  local head = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 50, HEALING = 10 } })
  local sham = F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 60, HEALING = 2 } }) } })
  lu.assertEquals(R().FitSpecs(sham, head, F.data), {})
  -- ... also for a spec with a single source
  local d = F.singleSource(F.clone(F.data), "SHAMAN_RESTORATION")
  lu.assertEquals(R().FitSpecs(sham, head, d), {})
end

function TestReputation:test_r40_every_explaining_spec_is_in_the_set()
  -- Was R32's tie rule (first spec id wins). A third warrior spec (a copy of
  -- Fury) and Fury both read the helm as filling an empty slot (worn STA 30
  -- is worthless to them); Protection loses (16 vs 30). Both explain it.
  local d = F.clone(F.data)
  d.Specs.WARRIOR_ARMS = F.clone(d.Specs.WARRIOR_FURY)
  d.Specs.WARRIOR_ARMS.name, d.Specs.WARRIOR_ARMS.short = "Arms", "Arms"
  local p = warrior("WARRIOR_PROTECTION", { STA = 30 })
  lu.assertEquals(NS.Rank.GainRange(p, plate(), "WARRIOR_FURY", nil, d).value, math.huge)
  lu.assertEquals(R().FitSpecs(p, plate(), d), specSet("WARRIOR_ARMS", "WARRIOR_FURY"))
end

function TestReputation:test_r40_build_reading_counts()
  -- A mage with a SPI build (four SPI pieces, share 4/6) Needs a SPI ring
  -- (SPI 12 + SD 2). Spec reading: +100% raw, fit 2/14. Build reading: SPI
  -- is valued, +900% -> {FROST}. Without the SPI pieces (no build) -> {}.
  local ring = F.item({ slot = "FINGER", stats = { SPI = 12, SPELL_DAMAGE = 2 }, name = "Ring", link = "[Ring]" })
  local m = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 1 } }), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local plain = F.clone(m)
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do m.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  lu.assertEquals(NS.Build.Detect(m, "MAGE_FROST", F.data).stat, "SPI")
  lu.assertEquals(R().FitSpecs(m, ring, F.data), specSet("MAGE_FROST"))
  lu.assertEquals(R().FitSpecs(plain, ring, F.data), {})
  -- ... and the spec reading still counts when the build reading is no
  -- upgrade: SD chest over a worn SD 50 + SPI 100 chest. Spec +100%; build
  -- (SPI on all five pieces, share 1) 100 vs 150 -> {FROST}
  local robe = chest()
  local b = F.player({ guid = "b", name = "Spirit", equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 50, SPI = 100 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do b.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  local build = NS.Build.Detect(b, "MAGE_FROST", F.data)
  lu.assertEquals(build.share, 1)
  lu.assertTrue(NS.Rank.GainRange(b, robe, "MAGE_FROST", build, F.data).value < 0)
  lu.assertEquals(R().FitSpecs(b, robe, F.data), specSet("MAGE_FROST"))
end

function TestReputation:test_r40_real_means_fit_is_real()
  -- Minor 1 carried over: "a reading is real" is ns.Fit.IsReal, not
  -- "bound >= threshold". At realUpgradePct 0, a Resto scoring HEALING 0.2
  -- (consensus and guides; below buildLowScore) reads the healing head as
  -- an empty slot with fit 0: fit-adjusted 0, still no real upgrade -> {}.
  withDefaults({ realUpgradePct = 0 }, function()
    local head = F.item({ slot = "HEAD", armorType = "MAIL", stats = { HEALING = 100, AGI = 10 } })
    local sham = F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
    local d = F.clone(F.data)
    local resto = d.Specs.SHAMAN_RESTORATION
    resto.scores.HEALING, resto.weights.HEALING = 0.2, 0.1
    F.setSources(d, "SHAMAN_RESTORATION", { resto.scores, resto.scores })
    local r = NS.Rank.GainRange(sham, head, "SHAMAN_RESTORATION", nil, d)
    lu.assertTrue(r.consensus.emptySlot)
    near(r.high, 0)
    lu.assertEquals(R().FitSpecs(sham, head, d), {})
    -- control: one guide scoring HEALING 0.3 (valued) -> {RESTO}
    F.setSources(d, "SHAMAN_RESTORATION", { resto.scores, { HEALING = 0.3, MP5 = 0.6, INT = 0.4, SPELL_CRIT = 0.3 } })
    lu.assertEquals(R().FitSpecs(sham, head, d), specSet("SHAMAN_RESTORATION"))
  end)
end

-- Priest scenarios (fixture PRIEST_SHADOW / HOLY / DISCIPLINE). A Shadow
-- loot spec; worn: a caster chest (INT 10 + SD 8), a weak INT 3 ring, a
-- strong INT 12 + SD 12 ring and an INT 2 neck.
local function priest()
  return F.player({ guid = "v", name = "Vel", class = "PRIEST", lootSpec = "PRIEST_SHADOW", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { INT = 10, SPELL_DAMAGE = 8 } }),
    FINGER1 = F.item({ slot = "FINGER", stats = { INT = 3 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 12, SPELL_DAMAGE = 12 } }),
    NECK = F.item({ slot = "NECK", stats = { INT = 2 } }) } })
end

-- Others who keep the rolls non-exempt, in INT 1 pieces: a Resto shaman
-- (healing items are real upgrades for him) and a mage (caster items).
local function weakly(p)
  for _, slot in ipairs({ "CHEST", "FINGER1", "FINGER2", "NECK" }) do
    p.equipped[slot] = F.item({ slot = slot:gsub("%d", ""), stats = { INT = 1 } })
  end
  return p
end
local function leaf() return weakly(F.player({ guid = "l", name = "Leaf", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION" })) end
local function mag() return weakly(F.player({ guid = "g", name = "Mag" })) end
local function others(p) return { p, leaf(), mag() } end

local function healRing() return F.item({ slot = "FINGER", stats = { HEALING = 22, INT = 12, MP5 = 6 },
  name = "Loop", link = "[Loop]" }) end

function TestReputation:test_r40_priest_two_healing_items_is_one_spec()
  -- The reviewer's twospecs_modest on fixture data. A Shadow-talented priest
  -- who heals Needs a healing robe, then a ring of the same stats over his
  -- weak INT 3 ring. Shadow reads that ring at +300% raw, but its spec fit
  -- is 12/38 (Shadow values only the INT): Holy and Discipline explain both
  -- rolls -> no TWO_SPECS. (R32 + R38 put the ring on SHADOW by class fit.)
  local robe = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { HEALING = 22, INT = 12, MP5 = 6 },
    name = "Robe", link = "[Robe]" })
  local ring = healRing()
  local p = priest()
  local shadow = NS.Rank.GainRange(p, ring, "PRIEST_SHADOW", nil, F.data)
  near(shadow.consensus.gainPct, 300)
  near(shadow.fit, 12 / 38)
  lu.assertEquals(R().FitSpecs(p, robe, F.data), specSet("PRIEST_DISCIPLINE", "PRIEST_HOLY"))
  lu.assertEquals(R().FitSpecs(p, ring, F.data), specSet("PRIEST_DISCIPLINE", "PRIEST_HOLY"))
  local run = R().NewRun()
  for _, item in ipairs({ robe, ring, robe }) do
    local v = eval(item, others(p))
    lu.assertFalse(R().IsExempt(p.guid, v))
    lu.assertNil(run:RecordNeed(p, item, v, F.data, CTX))
  end
end

function TestReputation:test_r40_enh_shaman_two_healing_items_is_one_spec()
  -- The reviewer's twospecs_fixture. An Enh-loot shaman Needs a healing neck
  -- (Enh -100%; Resto fills a worthless slot), then a cloak of HEALING 20 +
  -- AGI 2 over his AGI 1 cloak: Enh +100% raw, spec fit 2/12. Resto explains
  -- both -> no TWO_SPECS. (R32 + R38 put the cloak on ENH by class fit.)
  local s = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = {
    BACK = F.item({ slot = "BACK", stats = { AGI = 1 } }), NECK = F.item({ slot = "NECK", stats = { AGI = 20 } }) } })
  local pri = F.player({ guid = "p", name = "Pri", class = "PRIEST", lootSpec = "PRIEST_HOLY", equipped = {
    BACK = F.item({ slot = "BACK", stats = { HEALING = 5 } }), NECK = F.item({ slot = "NECK", stats = { HEALING = 5 } }) } })
  local neck = F.item({ slot = "NECK", stats = { HEALING = 20, MP5 = 4 }, name = "Pendant", link = "[Pendant]" })
  local cloak = F.item({ slot = "BACK", stats = { HEALING = 20, AGI = 2 }, name = "Cape", link = "[Cape]" })
  local enh = NS.Rank.GainRange(s, cloak, "SHAMAN_ENHANCEMENT", nil, F.data)
  near(enh.consensus.gainPct, 100)
  near(enh.fit, 2 / 12)
  lu.assertEquals(R().FitSpecs(s, neck, F.data), specSet("SHAMAN_RESTORATION"))
  lu.assertEquals(R().FitSpecs(s, cloak, F.data), specSet("SHAMAN_RESTORATION"))
  local run = R().NewRun()
  for _, item in ipairs({ neck, cloak }) do
    local v = eval(item, { s, pri })
    lu.assertFalse(R().IsExempt(s.guid, v))
    lu.assertNil(run:RecordNeed(s, item, v, F.data, CTX))
  end
end

function TestReputation:test_r40_genuine_two_spec_roller_is_caught()
  -- An Enh shaman Needs an AGI helm ({ENH}), then a healing ring with an AGI
  -- sliver over his STR 1 ring: Enh +140% raw, but spec fit 2/40; only Resto
  -- explains it -> TWO_SPECS. (R32 + R38 put both rolls on ENH.) His rings
  -- carry STR. AGI rings would change nothing: R42 gives a build reading only
  -- to his loot spec and talent spec, so Resto gets no AGI build from them
  -- (test_r42_off_spec_build_from_main_gear_explains_nothing).
  local sham, rogue, head = twoSpecWorld()
  sham.equipped.FINGER1 = F.item({ slot = "FINGER", stats = { STR = 1 } })
  sham.equipped.FINGER2 = F.item({ slot = "FINGER", stats = { STR = 20 } })
  local ring = F.item({ slot = "FINGER", stats = { HEALING = 22, INT = 12, MP5 = 6, AGI = 2 }, name = "Loop", link = "[Loop]" })
  near(NS.Rank.GainRange(sham, ring, "SHAMAN_ENHANCEMENT", nil, F.data).consensus.gainPct, 140)
  lu.assertEquals(R().FitSpecs(sham, head, F.data), specSet("SHAMAN_ENHANCEMENT"))
  lu.assertEquals(R().FitSpecs(sham, ring, F.data), specSet("SHAMAN_RESTORATION"))
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, CTX))
  local o = run:RecordNeed(sham, ring, eval(ring, { sham, leaf() }), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
  lu.assertEquals(o.itemName, "Loop")
end

function TestReputation:test_r42_off_spec_build_from_main_gear_explains_nothing()
  -- R42: genuine_real.lua on fixture data. The Enh shaman wears four AGI
  -- pieces (head, waist, both rings), a stat Resto does not weigh: Resto's
  -- build reading would value AGI and "explain" the AGI helm. A build is
  -- playstyle in one's own spec, so only the loot spec (and the talent spec,
  -- when known) gets a build reading: helm {ENH}, then a healing ring with
  -- an AGI sliver over his AGI 1 ring (Enh +100% raw, fit 2/40) {RESTO} ->
  -- TWO_SPECS.
  local sham, rogue, head = twoSpecWorld()
  sham.equipped.FINGER1 = F.item({ slot = "FINGER", stats = { AGI = 1 } })
  sham.equipped.FINGER2 = F.item({ slot = "FINGER", stats = { AGI = 20 } })
  local ring = F.item({ slot = "FINGER", stats = { HEALING = 22, INT = 12, MP5 = 6, AGI = 2 }, name = "Loop", link = "[Loop]" })
  local build = NS.Build.Detect(sham, "SHAMAN_RESTORATION", F.data)
  lu.assertEquals(build.stat, "AGI")
  lu.assertTrue(NS.Fit.IsReal(NS.Rank.GainRange(sham, head, "SHAMAN_RESTORATION", build, F.data).consensus,
    NS.Rank.GainRange(sham, head, "SHAMAN_RESTORATION", build, F.data).fit))
  near(NS.Rank.GainRange(sham, ring, "SHAMAN_ENHANCEMENT", nil, F.data).consensus.gainPct, 100)
  lu.assertEquals(R().FitSpecs(sham, head, F.data), specSet("SHAMAN_ENHANCEMENT"))
  lu.assertEquals(R().FitSpecs(sham, ring, F.data), specSet("SHAMAN_RESTORATION"))
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, CTX))
  local o = run:RecordNeed(sham, ring, eval(ring, { sham, leaf() }), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
  -- the talent spec's build reading counts (R42; player.talentSpec):
  -- a Resto-talented shaman with the same gear -> helm {ENH, RESTO}, so
  -- Resto explains both Needs
  local talented = F.clone(sham); talented.talentSpec = "SHAMAN_RESTORATION"
  lu.assertEquals(R().FitSpecs(talented, head, F.data), specSet("SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION"))
  run = R().NewRun()
  lu.assertNil(run:RecordNeed(talented, head, eval(head, { talented, rogue }), F.data, CTX))
  lu.assertNil(run:RecordNeed(talented, ring, eval(ring, { talented, leaf() }), F.data, CTX))
end

function TestReputation:test_r40_shadow_item_then_healing_item_is_two_specs()
  -- The reviewer's twospecs_mirror on fixture data: the priest Needs a
  -- Shadow robe (SD 30 + INT 12: Holy and Discipline value only its INT,
  -- 12/42), then the healing ring (Shadow 12/38) -> TWO_SPECS: the owner's
  -- rule. (R32 + R38 put both rolls on SHADOW.)
  local robe = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 30, INT = 12 },
    name = "Shroud", link = "[Shroud]" })
  local ring = healRing()
  local p = priest()
  lu.assertEquals(R().FitSpecs(p, robe, F.data), specSet("PRIEST_SHADOW"))
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(p, robe, eval(robe, others(p)), F.data, CTX))
  local o = run:RecordNeed(p, ring, eval(ring, others(p)), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
  lu.assertEquals(o.itemName, "Loop")
end

function TestReputation:test_r40_unexplained_roll_is_ignored()
  -- The gap tank (no paladin guide weighs BLOCK_VALUE or ARMOR_BONUS) Needs
  -- a shield of BLOCK_VALUE 20 + ARMOR_BONUS 100 + STA 8: +100% raw for
  -- Protection, but spec fit 8/28 (Protection) and 0/20 (Retribution): no
  -- spec explains it -> ignored. Stored (as an empty set), it would make
  -- his next Need a TWO_SPECS.
  local pal = palTank({ OFFHAND = F.item({ slot = "SHIELD", stats = { STA = 4 } }),
    HANDS = F.item({ slot = "HANDS", stats = { STR = 2 } }), HEAD = F.item({ slot = "HEAD", stats = { STR = 2 } }) })
  local shield = F.item({ slot = "SHIELD", stats = { BLOCK_VALUE = 20, ARMOR_BONUS = 100, STA = 8 }, name = "Wall", link = "[Wall]" })
  local gloves = F.item({ slot = "HANDS", armorType = "PLATE", stats = { STR = 10, CRIT = 2 }, name = "Grips", link = "[Grips]" })
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { DEFENSE = 15, STA = 10 }, name = "Visor", link = "[Visor]" })
  local war = F.player({ guid = "w", name = "War", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    OFFHAND = F.item({ slot = "SHIELD", stats = { STA = 4 } }), HEAD = F.item({ slot = "HEAD", stats = { STA = 4 } }) } })
  local fury = F.player({ guid = "f", name = "Fury", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    HANDS = F.item({ slot = "HANDS", stats = { STR = 2 } }) } })
  local prot = NS.Rank.GainRange(pal, shield, "PALADIN_PROTECTION", nil, F.data)
  near(prot.consensus.gainPct, 100)
  near(prot.fit, 8 / 28)
  lu.assertEquals(R().FitSpecs(pal, shield, F.data), {})
  lu.assertEquals(R().FitSpecs(pal, gloves, F.data), specSet("PALADIN_RETRIBUTION"))
  lu.assertEquals(R().FitSpecs(pal, helm, F.data), specSet("PALADIN_PROTECTION"))
  local run = R().NewRun()
  local v = eval(shield, { pal, war })
  lu.assertFalse(R().IsExempt(pal.guid, v)) -- the warrior's real upgrade
  lu.assertNil(run:RecordNeed(pal, shield, v, F.data, CTX))
  lu.assertNil(run:RecordNeed(pal, gloves, eval(gloves, { pal, fury }), F.data, CTX))
  -- control: the run is live; a Protection Need after the Retribution one
  local o = run:RecordNeed(pal, helm, eval(helm, { pal, war }), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.itemName, "Visor")
end

function TestReputation:test_r40_fires_when_no_spec_explains_every_need()
  -- {SHADOW, DISC}, then {DISC, HOLY}: Discipline explains both. A third
  -- Need for {HOLY} leaves no spec that explains all three -> TWO_SPECS on
  -- the third roll.
  local band = F.item({ slot = "FINGER", stats = { SPELL_CRIT = 2, SPELL_DAMAGE = 10 }, name = "Band", link = "[Band]" })
  local ring = healRing()
  local pendant = F.item({ slot = "NECK", stats = { HEALING = 30 }, name = "Pendant", link = "[Pendant]" })
  local p = priest()
  lu.assertEquals(R().FitSpecs(p, band, F.data), specSet("PRIEST_DISCIPLINE", "PRIEST_SHADOW"))
  lu.assertEquals(R().FitSpecs(p, ring, F.data), specSet("PRIEST_DISCIPLINE", "PRIEST_HOLY"))
  lu.assertEquals(R().FitSpecs(p, pendant, F.data), specSet("PRIEST_HOLY"))
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(p, band, eval(band, others(p)), F.data, CTX))
  lu.assertNil(run:RecordNeed(p, ring, eval(ring, others(p)), F.data, CTX))
  local o = run:RecordNeed(p, pendant, eval(pendant, others(p)), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.itemName, "Pendant")
  -- Every two Needs sharing a spec is not enough: {SHADOW, DISC}, {DISC,
  -- HOLY}, then a seal valued by Shadow and Holy only (SPELL_HIT 1 +
  -- HEALING 24 + INT 4: fits 18/30 and 16/30; Discipline 4/30)
  local seal = F.item({ slot = "NECK", stats = { SPELL_HIT = 1, HEALING = 24, INT = 4 }, name = "Seal", link = "[Seal]" })
  lu.assertEquals(R().FitSpecs(p, seal, F.data), specSet("PRIEST_HOLY", "PRIEST_SHADOW"))
  run = R().NewRun()
  lu.assertNil(run:RecordNeed(p, band, eval(band, others(p)), F.data, CTX))
  lu.assertNil(run:RecordNeed(p, ring, eval(ring, others(p)), F.data, CTX))
  o = run:RecordNeed(p, seal, eval(seal, others(p)), F.data, CTX)
  lu.assertNotNil(o)
  lu.assertEquals(o.itemName, "Seal")
end

function TestReputation:test_rule1_roller_range_takes_class_fit()
  -- X14 (round-1 re-review): the roller's RANGE, like his consensus, takes
  -- class fit. Fury loot spec; one Fury guide scores DEFENSE 0.2 (below
  -- buildLowScore: Fury's spec fit does not value it; the warrior class
  -- does). Helm DEFENSE 20 + STR 2 over STR 2/1.02: Fury consensus +2%,
  -- that guide +206% (class fit 1: a gain; spec fit 2/22: none). The
  -- Protection warrior's +110%..+117% is big under every guide; the
  -- roller's range still protects him -> no BIGGER_UPGRADE.
  local d = F.setSources(F.clone(F.data), "WARRIOR_FURY", {
    F.data.Specs.WARRIOR_FURY.scores, { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, DEFENSE = 0.2 } })
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { DEFENSE = 20, STR = 2 }, name = "Helm", link = "[Helm]" })
  local fury = F.player({ guid = "f", name = "Fury", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { STR = 2 / 1.02 } }) } })
  local prot = F.player({ guid = "p", name = "Prot", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { DEFENSE = 10 } }) } })
  local byClass = NS.Rank.GainRange(fury, helm, "WARRIOR_FURY", nil, d, true)
  near(byClass.value, 2)
  near(byClass.high, 6 / (2 / 1.02) * 100 - 100)
  near(NS.Rank.GainRange(fury, helm, "WARRIOR_FURY", nil, d).high, 0) -- by spec fit: no gain
  local o1, _, v = judge(fury, { fury, prot }, helm, d)
  lu.assertEquals(v.bySpec[1].player.name, "Prot")
  near(v.bySpec[1].gainLow, 110)
  lu.assertNil(o1)
  -- control: Fury's guides as in F.data (no DEFENSE) -> +2% everywhere -> recorded
  lu.assertNotNil((judge(fury, { fury, prot }, helm)))
end

-- ===== Task 19: off-spec evidence (design 5.4; 5.8 rule 3) =====
-- For the ROLLER, rule 3 scans only the specs that something backs
-- (ns.Evidence.Supports): his loot spec, his talent spec, or a spec his
-- qualifying gear is built for. Other players still scan every spec.

-- The owner's example. A Retribution paladin (talents and loot spec) in STR
-- gear Needs a spell-damage ring. Retribution and Protection read it as
-- -100% (his worn STR ring is worth something to them, the ring nothing);
-- Holy reads his STR rings as worthless, so the ring fills an empty slot:
-- a real upgrade. The mage's SD 40 rings are far better (-45.5%).
local function sdRing() return F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 20, INT = 6 },
  name = "Seal", link = "[Seal]" }) end

local function ret(overrides)
  local p = F.player({ guid = "p", name = "Pal", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    talentSpec = "PALADIN_RETRIBUTION", equipped = {
      FINGER1 = F.item({ slot = "FINGER", stats = { STR = 8 } }), FINGER2 = F.item({ slot = "FINGER", stats = { STR = 10 } }),
      HEAD = F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 20, CRIT = 1 } }) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

local function sdMage() return F.player({ guid = "m", name = "Mag", equipped = {
  FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }),
  FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } }) end

-- Healing pieces (HEALING 20 + INT 10): Holy fit 1, Retribution fit 0.
local function holyGear(p, n)
  local slots = { "NECK", "BACK", "WRIST", "WAIST", "FEET" }
  for i = 1, n do p.equipped[slots[i]] = F.item({ slot = slots[i], stats = { HEALING = 20, INT = 10 } }) end
  return p
end

function TestReputation:test_t19_owner_ret_example()
  local item = sdRing()
  -- Ret talents + Ret loot spec, no spell gear, nobody else wants it: Holy
  -- has no backing -> NEED_ON_GREED
  local p = ret()
  lu.assertFalse(NS.Evidence.Supports(p, "PALADIN_HOLY", F.data))
  local holy = NS.Rank.GainRange(p, item, "PALADIN_HOLY", nil, F.data, true)
  lu.assertTrue(NS.Fit.IsReal(holy.consensus, holy.fit))
  local o, v = greed(p, { p, sdMage() }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "NEED_ON_GREED")
  lu.assertEquals(o.itemName, "Seal")
  near(o.rollerGain, -100)
  -- three healing pieces are not enough
  local three = holyGear(ret(), 3)
  lu.assertFalse(NS.Evidence.Supports(three, "PALADIN_HOLY", F.data))
  lu.assertNotNil((greed(three, { three, sdMage() }, item)))
  -- four good-fit Holy pieces back Holy -> nil
  local geared = holyGear(ret(), 4)
  lu.assertTrue(NS.Evidence.Supports(geared, "PALADIN_HOLY", F.data))
  lu.assertNil((greed(geared, { geared, sdMage() }, item)))
  -- he declared Holy (!ns holy): his loot spec gains, so the verdict lists
  -- hold him; with them hidden his loot spec still backs Holy -> nil
  local declared = ret({ lootSpec = "PALADIN_HOLY", lootSpecSource = "declared" })
  lu.assertNil((greed(declared, { declared, sdMage() }, item)))
  lu.assertNil((greed(declared, { declared, sdMage() }, item, nil, true, emptyLists)))
  -- his talents show Holy (loot spec still Ret) -> nil
  local talented = ret({ talentSpec = "PALADIN_HOLY" })
  o, v = greed(talented, { talented, sdMage() }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNil(o)
end

function TestReputation:test_t19_other_players_unbacked_offspec_still_blocks()
  -- The mage Needs the ring at +2%. The Ret paladin has nothing backing Holy,
  -- yet his Holy reading (an empty slot) is a real upgrade: the cautious
  -- side, it blocks.
  local item = sdRing()
  local m = F.player({ guid = "m", name = "Mag", equipped = {
    FINGER1 = old("FINGER1", "SPELL_DAMAGE", 1, 21.8, 2), FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  local p = ret()
  lu.assertFalse(NS.Evidence.Supports(p, "PALADIN_HOLY", F.data))
  local o, v = greed(m, { m, p }, item)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  -- control: a paladin whose Holy rings are already better gains nothing
  -- under any spec -> offense
  local calm = ret()
  calm.equipped.FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40, INT = 10 } })
  calm.equipped.FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40, INT = 10 } })
  o = greed(m, { m, calm }, item)
  lu.assertNotNil(o)
  near(o.rollerGain, 2)
end

function TestReputation:test_t19_roller_without_a_backed_comparable_spec_records_nothing()
  -- The roller's loot and talent spec are missing from the data, and his
  -- gear backs neither Protection (three STR pieces) nor Holy: nothing
  -- measures his gain -> nil, like "every roller spec incomparable". (The
  -- verdict's unchecked list is hidden so only the scan decides.) Under every
  -- paladin spec the STR 5 ring is no upgrade (Prot -37.5%, Holy 0%).
  local d = F.clone(F.data)
  d.Specs.PALADIN_RETRIBUTION = nil
  local item = F.item({ slot = "FINGER", stats = { STR = 5 }, name = "Loop", link = "[Loop]" })
  local hide = function(v) v.unchecked = {} end
  local p = ret()
  lu.assertFalse(NS.Evidence.Supports(p, "PALADIN_PROTECTION", d))
  lu.assertFalse(NS.Evidence.Supports(p, "PALADIN_HOLY", d))
  lu.assertNil((greed(p, { p }, item, d, true, hide)))
  -- control: a fourth STR piece backs Protection -> measured -> offense
  local q = ret()
  q.equipped.WRIST = F.item({ slot = "WRIST", stats = { STR = 10 } })
  lu.assertTrue(NS.Evidence.Supports(q, "PALADIN_PROTECTION", d))
  local o = greed(q, { q }, item, d, true, hide)
  lu.assertNotNil(o)
  near(o.rollerGain, -37.5)
end

-- ===== Task 18 carry-overs: K9 and N9 (rule 2) =====

function TestReputation:test_k9_loot_spec_build_reading_counts_when_talents_differ()
  -- A Shadow-loot-spec priest whose talents show Holy. Four pieces carry
  -- SPI (unscored by Shadow: build SPI, share 4/6); every piece carries SD
  -- (Holy scores it 0.2: Holy's build stat is SD). He Needs a SPI ring
  -- (SPI 12 + SD 2) over his SD 1 ring. Shadow: spec fit 2/14, but the SPI
  -- build reads +900% at fit 1. Holy: fit 0 by spec, 2/14 by its SD build.
  -- Only the loot spec's build reading explains it -> {SHADOW}.
  local ring = F.item({ slot = "FINGER", stats = { SPI = 12, SPELL_DAMAGE = 2 }, name = "Ring", link = "[Ring]" })
  local p = F.player({ guid = "v", name = "Vel", class = "PRIEST", lootSpec = "PRIEST_SHADOW", talentSpec = "PRIEST_HOLY",
    equipped = { FINGER1 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 1 } }),
      FINGER2 = F.item({ slot = "FINGER", stats = { SPELL_DAMAGE = 40 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do
    p.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10, SPELL_DAMAGE = 5 } })
  end
  lu.assertEquals(NS.Build.Detect(p, "PRIEST_SHADOW", F.data).stat, "SPI")
  lu.assertEquals(NS.Build.Detect(p, "PRIEST_HOLY", F.data).stat, "SPELL_DAMAGE")
  local spec = NS.Rank.GainRange(p, ring, "PRIEST_SHADOW", nil, F.data)
  lu.assertFalse(NS.Fit.IsReal(spec.consensus, spec.fit) or spec.anyReal)
  lu.assertEquals(R().FitSpecs(p, ring, F.data), specSet("PRIEST_SHADOW"))
  -- the same with no talent spec known
  local plain = F.clone(p); plain.talentSpec = nil
  lu.assertEquals(R().FitSpecs(plain, ring, F.data), specSet("PRIEST_SHADOW"))
end

function TestReputation:test_n9_run_keys_players_by_guid_not_name()
  -- Forever's dual names are not unique (design 5.8 Storage). Two shamans
  -- share the name "Sham": one Needs the Enh helm, the other the Resto belt.
  -- Neither rolled for two specs.
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local namesake = F.clone(sham); namesake.guid = "s2"
  lu.assertEquals(namesake.name, sham.name)
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, CTX))
  lu.assertNil(run:RecordNeed(namesake, waist, eval(waist, { namesake, rogue, healer }), F.data, CTX))
  -- each one's own second spec does fire, once per GUID
  lu.assertEquals(run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, CTX).type, "TWO_SPECS")
  lu.assertEquals(run:RecordNeed(namesake, head, eval(head, { namesake, rogue }), F.data, CTX).type, "TWO_SPECS")
end

-- ===== Final review fix wave (C1-C3, I2, I4) =====

-- C1 / R45: a declared or user-set loot spec with no known talent spec.
-- The client can report spec ID 0 (forever-client-notes #4), so talentSpec
-- may stay nil; rule 3's off-spec backing and rule 2's build reading would
-- then judge the player without the spec his talents show. Rules 2 and 3
-- fail closed: nothing is recorded, and rule 2 stores nothing.
function TestReputation:test_c1_unknown_talent_spec_never_accused_by_rule3()
  -- The owner's healer example (test_greed_healer_example_is_safe) with the
  -- talent spec unknown: Resto is unbacked, so without the guard the
  -- healing helm reads as greed for everyone.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 }, name = "Helm" })
  local hunter = F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
  local function sham(source)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      lootSpecSource = source, talentSpec = nil,
      equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100, HEALING = 50 } }) } })
  end
  for _, source in ipairs({ "declared", "user" }) do
    local s = sham(source)
    local o, v = greed(s, { s, hunter }, item)
    lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
    lu.assertNil(o)
  end
  -- controls: a loot spec that came from his talents is his talent spec;
  -- a declared loot spec with Enhancement talents known is judged as usual
  local t = sham("talents")
  lu.assertNotNil((greed(t, { t, hunter }, item)))
  local d = sham("declared")
  d.talentSpec = "SHAMAN_ENHANCEMENT"
  lu.assertNotNil((greed(d, { d, hunter }, item)))
end

-- A Protection-talented paladin who declared Retribution, in gear stacked
-- with block value (no paladin spec scores it: build BLOCK_VALUE, share
-- 6/7). Ring A (BLOCK_VALUE 30 + STA 5) is real only through a build
-- reading; ring B (DEFENSE 8 + STA 10) only through Protection's spec
-- reading. With his talent spec known, Protection's build reading explains
-- both (R42); unknown, rule 2 would see {RET} then {PROT}.
local function blockPaladin(source, talentSpec, overrides)
  local function piece(slot, stats) return F.item({ slot = slot, armorType = "PLATE", stats = stats }) end
  local p = F.player({ guid = "l", name = "Lumen", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    lootSpecSource = source, talentSpec = talentSpec, equipped = {
      HEAD = piece("HEAD", { BLOCK_VALUE = 20, DEFENSE = 4 }), SHOULDER = piece("SHOULDER", { BLOCK_VALUE = 15 }),
      CHEST = piece("CHEST", { BLOCK_VALUE = 18, STA = 10 }), LEGS = piece("LEGS", { BLOCK_VALUE = 16, DEFENSE = 5 }),
      HANDS = piece("HANDS", { BLOCK_VALUE = 12 }),
      FINGER1 = F.item({ slot = "FINGER", stats = { STA = 6, DEFENSE = 2 } }),
      FINGER2 = F.item({ slot = "FINGER", stats = { STA = 5, BLOCK_VALUE = 5 } }) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

local function blockRings()
  local a = F.item({ slot = "FINGER", stats = { BLOCK_VALUE = 30, STA = 5 }, name = "Band of Blocking", link = "[A]" })
  local b = F.item({ slot = "FINGER", stats = { DEFENSE = 8, STA = 10 }, name = "Ring of Defense", link = "[B]" })
  -- others: a Prot warrior (ring B is his real upgrade) and a Ret paladin
  -- with the same block gear (ring A is his build-reading upgrade)
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { STA = 4 } }), FINGER2 = F.item({ slot = "FINGER", stats = { STA = 5 } }) } })
  local lux = blockPaladin("talents", "PALADIN_RETRIBUTION", { guid = "x", name = "Lux" })
  lux.equipped.FINGER1 = F.item({ slot = "FINGER", stats = { STA = 2 } })
  lux.equipped.FINGER2 = F.item({ slot = "FINGER", stats = { STA = 2 } })
  return a, b, war, lux
end

function TestReputation:test_c1_unknown_talent_spec_never_accused_by_rule2()
  local a, b, war, lux = blockRings()
  local function needBoth(p)
    local players = { p, war, lux }
    local va, vb = eval(a, players), eval(b, players)
    lu.assertFalse(R().IsExempt(p.guid, va))
    lu.assertFalse(R().IsExempt(p.guid, vb))
    local run = R().NewRun()
    return run:RecordNeed(p, a, va, F.data, CTX), run:RecordNeed(p, b, vb, F.data, CTX)
  end
  -- talents known (Protection): one spec explains both rings -> nothing
  local known = blockPaladin("declared", "PALADIN_PROTECTION")
  lu.assertEquals(R().FitSpecs(known, a, F.data), specSet("PALADIN_PROTECTION", "PALADIN_RETRIBUTION"))
  lu.assertEquals(R().FitSpecs(known, b, F.data), specSet("PALADIN_PROTECTION"))
  local o1, o2 = needBoth(known)
  lu.assertNil(o1)
  lu.assertNil(o2)
  -- talents unknown, Retribution declared or set by the user -> nothing
  for _, source in ipairs({ "declared", "user" }) do
    local p = blockPaladin(source, nil)
    lu.assertEquals(R().FitSpecs(p, a, F.data), specSet("PALADIN_RETRIBUTION"))
    lu.assertEquals(R().FitSpecs(p, b, F.data), specSet("PALADIN_PROTECTION"))
    o1, o2 = needBoth(p)
    lu.assertNil(o1)
    lu.assertNil(o2)
  end
  -- controls: Retribution from his talents, or declared with Retribution
  -- talents known, is a known talent spec -> TWO_SPECS
  for _, p in ipairs({ blockPaladin("talents", nil), blockPaladin("declared", "PALADIN_RETRIBUTION") }) do
    o1, o2 = needBoth(p)
    lu.assertNil(o1)
    lu.assertEquals(o2 and o2.type, "TWO_SPECS")
  end
end

function TestReputation:test_c1_ignored_roll_is_not_stored()
  -- The guarded roll stores nothing: the head roll ({ENH}) made while his
  -- talent spec was unknown is forgotten, so the belt roll ({RESTO}) after
  -- his talents arrive is his first counted Need.
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local unknown = F.clone(sham); unknown.lootSpecSource = "declared"; unknown.talentSpec = nil
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(unknown, head, eval(head, { unknown, rogue }), F.data, CTX))
  local known = F.clone(unknown); known.talentSpec = "SHAMAN_ENHANCEMENT"
  lu.assertNil(run:RecordNeed(known, waist, eval(waist, { known, rogue, healer }), F.data, CTX))
  -- control: counted, the head roll would have made the belt roll TWO_SPECS
  local run2 = R().NewRun()
  lu.assertNil(run2:RecordNeed(known, head, eval(head, { known, rogue }), F.data, CTX))
  lu.assertEquals(run2:RecordNeed(known, waist, eval(waist, { known, rogue, healer }), F.data, CTX).type, "TWO_SPECS")
end

-- C2 / R46: a class that cannot dual wield cannot use an off-hand weapon.
-- Before R46 its empty off-hand slot made it the best other, and the
-- player who can wield it was accused of Needing over it.
function TestReputation:test_c2_offhand_sword_never_lists_a_paladin()
  -- Off-hand sword STR 12 + AGI 6 (+ weapon DPS). The Ret paladin's off
  -- hand is empty (no dual wield); the Fury warrior's worn off-hand reads
  -- 15.6 / 16.6 = -6%.
  local oh = F.item({ slot = "WEAPON_OH", weaponType = "SWORD_1H", stats = { STR = 12, AGI = 6, WEAPON_DPS = 42 },
    name = "Fang", link = "[Fang]" })
  local pal = F.player({ guid = "p", name = "Lumen", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    equipped = { MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 10, STA = 6, WEAPON_DPS = 40 } }) } })
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 9, CRIT = 1, WEAPON_DPS = 45 } }),
    OFFHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 13, AGI = 6, WEAPON_DPS = 41 } }) } })
  local v = eval(oh, { pal, war })
  lu.assertNil(R().EvaluateBiggerUpgrade(war, true, v, F.data, CTX))
  -- nil for two reasons now: no listed spec, and R56 (a Fury warrior's class has a spec that doesn't measure weapon DPS)
  lu.assertNil(R().NewRun():RecordNeed(war, oh, v, F.data, CTX))
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertTrue(R().IsExempt("w", v))
  -- control: a Fury warrior with an empty off hand is the best other
  local war2 = F.player({ guid = "x", name = "Brog", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 9 } }) } })
  local v2 = eval(oh, { pal, war, war2 })
  lu.assertEquals(#v2.bySpec, 1)
  lu.assertEquals(v2.bySpec[1].player.name, "Brog")
  -- R53: no Fury guide weighs weapon DPS, so rule 1 does not judge Thrak's
  -- Need on a weapon; once one Fury guide does, rule 1 records it
  lu.assertNil(R().EvaluateBiggerUpgrade(war, true, v2, F.data, CTX))
  local d = F.clone(F.data)
  d.Specs.WARRIOR_FURY.sourceWeights[2].weights.WEAPON_DPS = 0.001
  lu.assertNotNil(R().EvaluateBiggerUpgrade(war, true, eval(oh, { pal, war, war2 }, d), d, CTX))
end

function TestReputation:test_c2_offhand_dagger_never_lists_a_mage()
  -- An off-hand dagger with weapon DPS only (no budgeted stat: no fit). The
  -- mage's off hand is empty; the rogue's worn off-hand reads 32.8 / 35.6.
  local dirk = F.item({ slot = "WEAPON_OH", weaponType = "DAGGER", stats = { WEAPON_DPS = 41 }, name = "Dirk", link = "[Dirk]" })
  local mage = F.player({ guid = "m", name = "Kaelith", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "DAGGER", stats = { INT = 8, SPELL_DAMAGE = 12, WEAPON_DPS = 20 } }) } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { AGI = 8, WEAPON_DPS = 45 } }),
    OFFHAND = F.item({ slot = "WEAPON_1H", weaponType = "DAGGER", stats = { AGI = 6, STA = 4, WEAPON_DPS = 40 } }) } })
  local v = eval(dirk, { mage, rog })
  lu.assertNil(R().EvaluateBiggerUpgrade(rog, true, v, F.data, CTX))
  lu.assertNil(R().NewRun():RecordNeed(rog, dirk, v, F.data, CTX))
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
end

-- I2 / R49 (fail-safe; the owner may override): a roller whose replaced
-- slot holds nothing of value (literally empty, or a worn item worth 0 under
-- the reading) is not told "no upgrade for anyone" when the item carries any
-- stat his class values (R38 class rule: weight > 0 for some spec of the
-- class, in its consensus or any source; stamina only where scored >=
-- buildLowScore, R39). The fixture warrior class values STA (Protection)
-- but no INT or spell damage.
local function fireNeck(extra)
  local stats = { STA = 10, INT = 8, SPELL_DAMAGE = 9 }
  for k, v in pairs(extra or {}) do stats[k] = v end
  return F.item({ slot = "NECK", stats = stats, name = "Choker", link = "[Choker]" })
end

local function furyWithNeck(neck)
  return F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    talentSpec = "WARRIOR_FURY", equipped = {
      HEAD = F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 18, STA = 14 } }), NECK = neck } })
end

local function neckRogue()
  return F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    talentSpec = "ROGUE_COMBAT", equipped = { NECK = F.item({ slot = "NECK", stats = { AGI = 10, STA = 6 } }) } })
end

function TestReputation:test_i2_empty_slot_roller_gaining_a_class_stat_is_not_accused()
  -- No neck at all: the choker fills an empty slot, class fit 10/27 (poor).
  local war = furyWithNeck(nil)
  near(NS.Fit.ClassFit(fireNeck().stats, "WARRIOR", F.data), 10 / 27)
  local o, v = greed(war, { war, neckRogue() }, fireNeck())
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  -- control: nothing on the choker matters to any warrior spec -> recorded
  local plain = F.item({ slot = "NECK", stats = { INT = 8, SPELL_DAMAGE = 9 }, name = "Choker", link = "[Choker]" })
  o = greed(war, { war, neckRogue() }, plain)
  lu.assertNotNil(o)
  lu.assertNil(o.rollerGain)
end

function TestReputation:test_i2_worthless_current_roller_gaining_a_class_stat_is_not_accused()
  -- A spirit neck is worth 0 to every warrior spec. Fury values nothing on
  -- the choker either (0 -> 0: gain 0, not an empty slot), yet the slot holds
  -- nothing of value and the choker carries stamina.
  local war = furyWithNeck(F.item({ slot = "NECK", stats = { SPI = 10 } }))
  local g = NS.Rank.GainRange(war, fireNeck(), "WARRIOR_FURY", nil, F.data, true).consensus
  lu.assertEquals(g.gainPct, 0)
  lu.assertFalse(g.emptySlot)
  lu.assertNil((greed(war, { war, neckRogue() }, fireNeck())))
  -- with a strength sliver Fury reads it as zeroCurrent (an empty slot with
  -- a poor class fit, 11/28)
  local sliver = fireNeck({ STR = 1 })
  lu.assertTrue(NS.Rank.GainRange(war, sliver, "WARRIOR_FURY", nil, F.data, true).consensus.zeroCurrent)
  lu.assertNil((greed(war, { war, neckRogue() }, sliver)))
  -- control: a worn neck worth something to Fury (STR 5) -> -100% -> recorded
  local worn = furyWithNeck(F.item({ slot = "NECK", stats = { STR = 5 } }))
  lu.assertNotNil((greed(worn, { worn, neckRogue() }, fireNeck())))
end

function TestReputation:test_i2_judges_each_reading_by_its_consensus()
  -- Fury guides: the consensus, and one that weighs no AGI. The worn AGI 5
  -- neck is worth 3 by consensus (-100% for the choker) and nothing under
  -- that guide alone. R49 reads the consensus only: one guide finding the
  -- worn item worthless is no reason (on the generated data that would
  -- clear the owner's Retribution example, tests/realdata).
  local noAgi = F.clone(F.data.Specs.WARRIOR_FURY.scores); noAgi.AGI = nil
  local d = F.setSources(F.clone(F.data), "WARRIOR_FURY", { F.data.Specs.WARRIOR_FURY.scores, noAgi })
  local war = furyWithNeck(F.item({ slot = "NECK", stats = { AGI = 5 } }))
  lu.assertNotNil((greed(war, { war, neckRogue() }, fireNeck(), d)))
  -- the same neck worth 0 by consensus (a guide-less AGI) does block
  local zero = F.clone(d)
  zero.Specs.WARRIOR_FURY.weights.AGI = nil
  lu.assertNil((greed(war, { war, neckRogue() }, fireNeck(), zero)))
end

function TestReputation:test_i2_owner_mage_ring_still_recorded()
  -- The owner's mage example under rule 3: a weak (not empty) worn ring, a
  -- stamina / bonus-armor ring nobody else wants -> recorded. Even with an
  -- empty ring slot it is recorded: no mage guide weighs either stat.
  local bare = F.item({ slot = "FINGER", stats = { STA = 12, ARMOR_BONUS = 71.4 }, name = "Bare", link = "[Bare]" })
  local weak = F.player({ guid = "k", name = "Kaelith", talentSpec = "MAGE_FROST", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { INT = 1, SPELL_DAMAGE = 1 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 8, SPELL_DAMAGE = 7 } }) } })
  local o = greed(weak, { weak }, bare)
  lu.assertNotNil(o)
  near(o.rollerGain, -100)
  local empty = F.player({ guid = "k", name = "Kaelith", talentSpec = "MAGE_FROST", equipped = {
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 8, SPELL_DAMAGE = 7 } }) } })
  lu.assertNotNil((greed(empty, { empty }, bare)))
end

-- ===== I4: pin the accusation guards =====

-- M1 / R25b: in rule 3's scan, a reading's own consensus real upgrade
-- blocks under the BUILD reading too. A single-source spec with good
-- agreement isolates that clause (no source range, no agreement clause);
-- the verdict lists are hidden so only the scan decides.
function TestReputation:test_i4_scan_build_reading_consensus_real_blocks()
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
  local item, mageB = buildFixture()
  -- another mage's build reading is +18% (his spec reading +2%)
  local roller, other = mageB("m", false), mageB("n", true)
  lu.assertNil((greed(roller, { roller, other }, item, d, true, emptyLists)))
  -- ... and the roller's own
  local r = mageB("m", true)
  lu.assertNil((greed(r, { r }, item, d, true, emptyLists)))
  -- control: no build -> +2% under both readings -> recorded
  lu.assertNotNil((greed(roller, { roller, mageB("n", false) }, item, d, true, emptyLists)))
end

-- R25b, build-only zeroCurrent: the other mage's worn chest (STR 10) is worth
-- nothing to Frost; the drop (SPI 20) is worth nothing by spec (0 -> 0, no
-- upgrade) but fills an empty slot by his SPI build (fit 1).
function TestReputation:test_i4_scan_build_only_zero_current_blocks()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPI = 20 }, name = "Robe", link = "[Robe]" })
  local function other(withBuild)
    local p = F.player({ guid = "n", name = "Other", equipped = { CHEST = F.item({ slot = "CHEST", stats = { STR = 10 } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do p.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
    end
    return p
  end
  local roller = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 50 } }) } })
  local o2 = other(true)
  local spec = NS.Rank.GainRange(o2, item, "MAGE_FROST", nil, F.data, true).consensus
  lu.assertEquals(spec.gainPct, 0)
  local build = NS.Rank.GainRange(o2, item, "MAGE_FROST", NS.Build.Detect(o2, "MAGE_FROST", F.data), F.data, true).consensus
  lu.assertTrue(build.zeroCurrent)
  for _, d in ipairs({ F.data, F.singleSource(F.clone(F.data), "MAGE_FROST") }) do
    lu.assertNil((greed(roller, { roller, o2 }, item, d, true, emptyLists)))
    -- control: no SPI build -> nothing for anyone -> recorded
    lu.assertNotNil((greed(roller, { roller, other(false) }, item, d, true, emptyLists)))
  end
end

-- M3 / R25b, build-only low agreement: under a spec with fewer than 2
-- sources and low agreement, ANY raw gain blocks, by build too. Robe SD 100
-- + SPI 50; the other mage's chest SD 100 + SPI s and three SPI pieces:
-- by spec 0%, by build +3% (not real).
function TestReputation:test_i4_scan_build_only_low_agreement_gain_blocks()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 },
    name = "Robe", link = "[Robe]" })
  local s = 150 / 1.03 - 100
  local other = F.player({ guid = "n", name = "Other", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100, SPI = s } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do other.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  local roller = mage(-3)
  local d = F.singleSource(F.clone(F.data), "MAGE_FROST")
  d.Specs.MAGE_FROST.agreement = "low"
  near(NS.Rank.GainRange(other, item, "MAGE_FROST", nil, d, true).consensus.gainPct, 0)
  near(NS.Rank.GainRange(other, item, "MAGE_FROST", NS.Build.Detect(other, "MAGE_FROST", d), d, true).consensus.gainPct, 3)
  lu.assertNil((greed(roller, { roller, other }, item, d, true, emptyLists)))
  -- control: good agreement -> +3% is no upgrade -> recorded
  d.Specs.MAGE_FROST.agreement = "high"
  lu.assertNotNil((greed(roller, { roller, other }, item, d, true, emptyLists)))
end

-- M4 / R19: a role-unclear player never anchors the BUILD reading either.
-- The warlock's spec reading is +22% but his SPI build makes it +10%; a
-- role-unclear warlock leads both lists with +30%.
function TestReputation:test_i4_role_unclear_never_anchors_the_build_reading()
  local item, roller = chest(), mage(2)
  local x = 100 / 1.22
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = x, SPI = 100 / 1.10 - x } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do w.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  local v = eval(item, { roller, unclearLock(30), w })
  lu.assertEquals(v.bySpec[1].player.guid, "u")
  lu.assertEquals(v.byBuild[1].player.guid, "u")
  near(v.byBuild[2].gainPct, 10)
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX))
  -- control: without the build, Lock's +22% anchors both readings
  local plain = eval(item, { roller, unclearLock(30), lock(22) })
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, plain, F.data, CTX))
end

-- M5: IsExempt needs nobody else in EITHER list (R19: role-unclear others
-- do not count).
function TestReputation:test_i4_is_exempt_reads_both_lists()
  local function e(guid, unclear) return { player = { guid = guid, roleUnclear = unclear or false } } end
  lu.assertTrue(R().IsExempt("m", { bySpec = { e("m") }, byBuild = { e("m") } }))
  lu.assertFalse(R().IsExempt("m", { bySpec = { e("m") }, byBuild = { e("m"), e("x") } }))
  lu.assertFalse(R().IsExempt("m", { bySpec = { e("x") }, byBuild = {} }))
  lu.assertTrue(R().IsExempt("m", { bySpec = { e("u", true) }, byBuild = { e("u", true) } }))
  -- end to end: another mage gains only by build (the build fixture), so
  -- the roller's Need is not exempt and counts for rule 2
  local item, mageB = buildFixture()
  local roller, other = mageB("m", false), mageB("n", true)
  local v = eval(item, { roller, other })
  lu.assertEquals(#v.bySpec, 0)
  lu.assertFalse(R().IsExempt("m", v))
end

-- ===== R51 (owner decision): armor priority in rule 1 =====
-- Wearers of an item's armor type come first: a roller for whom the item
-- is tier 1 is never flagged when that reading's best other is tier 2.
-- Cloth hood AGI 100 + SD 100 (test_tier2_roller_counts' hood; fit 1/2 for
-- both classes): the mage reads -6%, the hunter (cloth is tier 2 for him)
-- +92%.
local function clothHood() return F.item({ slot = "HEAD", armorType = "CLOTH", stats = { AGI = 100, SPELL_DAMAGE = 100 },
  name = "Hood", link = "[Hood]" }) end

local function hoodMage(gain) return F.player({ guid = "m", name = "Mage",
  equipped = { HEAD = old("HEAD", "SPELL_DAMAGE", 1, 100, gain) } }) end

local function hoodHunter(gain) return F.player({ guid = "h", name = "Hunt", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
  equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, gain) } }) end

function TestReputation:test_r51_tier1_roller_over_tier2_best_other_records_nothing()
  local m, h = hoodMage(-6), hoodHunter(92)
  local v = eval(clothHood(), { m, h })
  lu.assertEquals(v.bySpec[1].player.name, "Hunt")
  lu.assertEquals(v.bySpec[1].tier, 2)
  near(v.bySpec[1].gainPct, 92)
  lu.assertNil(R().EvaluateBiggerUpgrade(m, true, v, F.data, CTX))
  -- per reading: a warlock's +22% (tier 1) anchors the spec reading, but his
  -- SPI build makes it +4% by build, so the hunter leads the build list
  local x = 100 / 1.22
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { SPELL_DAMAGE = x, SPI = 100 / 1.04 - x } }) } })
  for _, slot in ipairs({ "NECK", "BACK", "WRIST" }) do w.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  v = eval(clothHood(), { m, h, w })
  lu.assertEquals(v.bySpec[1].player.name, "Lock")
  lu.assertEquals(v.byBuild[1].player.name, "Hunt")
  lu.assertNil(R().EvaluateBiggerUpgrade(m, true, v, F.data, CTX))
end

function TestReputation:test_r51_keeps_tier1_and_r16_offenses()
  -- tier-1 roller, tier-1 best other: still an offense (the mage +2%, a
  -- warlock +22%)
  local item, roller = chest(), mage(2)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }), F.data, CTX))
  -- R16: a tier-2 roller (the hunter, +30% counted as 0) over a tier-1
  -- best other (the mage, +20%): still an offense
  local h, m = hoodHunter(30), hoodMage(20)
  local v = eval(clothHood(), { h, m })
  lu.assertEquals(v.bySpec[1].tier, 1)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(h, true, v, F.data, CTX))
  -- R16: a tier-2 roller over a tier-2 best other is judged on his real
  -- gain: the hunter +2%, the shaman (mail is his tier 1; cloth tier 2) +30%
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 30) } })
  local h2 = hoodHunter(2)
  v = eval(clothHood(), { h2, sham })
  lu.assertEquals(v.bySpec[1].tier, 2)
  lu.assertNotNil(R().EvaluateBiggerUpgrade(h2, true, v, F.data, CTX))
end

-- ===== R52 (owner decision): one roll counts once =====
-- Reputation.EvaluateRoll runs rules 1, 3 and 2 (run:RecordNeed) on one
-- Need and returns at most one offense: BIGGER_UPGRADE > NEED_ON_GREED >
-- TWO_SPECS. RecordNeed still stores the roll's spec set, and a TWO_SPECS
-- suppressed by a higher offense still marks the GUID fired for the run.

-- twoSpecWorld, with a rogue for whom the helm is +10% (real, so the helm
-- is not exempt, but no big upgrade: the leather helm is tier 2 for the
-- shaman, and against the rogue's +20% R16 makes it a BIGGER_UPGRADE).
local function r52World()
  local sham, rogue, head, waist, healer = twoSpecWorld()
  rogue.equipped.HEAD = old("HEAD", "AGI", 0.6, 60, 10)
  return sham, rogue, head, waist, healer
end

local function roll(run, roller, won, item, players, data)
  local d = data or F.data
  lu.assertEquals(type(R().EvaluateRoll), "function")
  return R().EvaluateRoll(run, roller, won, item, players, eval(item, players, d), d, CTX)
end

function TestReputation:test_r52_rule1_and_rule2_on_one_roll_count_once()
  local sham, rogue, head, waist, healer = r52World()
  local run = R().NewRun()
  lu.assertNil(roll(run, sham, true, head, { sham, rogue }))
  -- the belt roll is a BIGGER_UPGRADE (the healer's +20%) and would also
  -- be the TWO_SPECS: one offense only
  local waistPlayers = { sham, rogue, healer }
  lu.assertNotNil(R().EvaluateBiggerUpgrade(sham, true, eval(waist, waistPlayers), F.data, CTX))
  local o = roll(run, sham, true, waist, waistPlayers)
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  -- TWO_SPECS was suppressed but counts as fired: a later innocent roll
  -- (the Enh helm again) does not trigger it
  lu.assertNil(roll(run, sham, true, head, { sham, rogue }))
end

function TestReputation:test_r52_rule1_roll_still_stores_its_spec_set()
  -- The BIGGER_UPGRADE belt roll comes first; its {RESTO} set is stored, so
  -- the innocent Enh helm afterwards is the TWO_SPECS.
  local sham, rogue, head, waist, healer = r52World()
  local run = R().NewRun()
  lu.assertEquals(roll(run, sham, true, waist, { sham, rogue, healer }).type, "BIGGER_UPGRADE")
  lu.assertEquals(roll(run, sham, false, head, { sham, rogue }).type, "TWO_SPECS")
end

function TestReputation:test_r52_single_rules_pass_through()
  -- rule 3 alone
  local roller = mage(2)
  local o = roll(R().NewRun(), roller, true, chest(), { roller, lock(1) })
  lu.assertEquals(o.type, "NEED_ON_GREED")
  -- rule 2 alone: a healer with a +10% belt keeps the belt non-exempt but is
  -- no big upgrade
  local sham, rogue, head, waist = r52World()
  local modest = F.player({ guid = "h", name = "Heals", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { WAIST = old("WAIST", "HEALING", 0.5, 50, 10) } })
  local run = R().NewRun()
  lu.assertNil(roll(run, sham, true, head, { sham, rogue }))
  o = roll(run, sham, true, waist, { sham, rogue, modest })
  lu.assertEquals(o.type, "TWO_SPECS")
  -- rule 1 alone
  local r2 = mage(2)
  lu.assertEquals(roll(R().NewRun(), r2, true, chest(), { r2, lock(22) }).type, "BIGGER_UPGRADE")
  -- nothing at all
  lu.assertNil(roll(R().NewRun(), mage(30), true, chest(), { mage(30), lock(22) }))
end

function TestReputation:test_r52_won_is_a_boolean()
  local sham, rogue, head, waist, healer = r52World()
  for _, case in ipairs({ { true, true }, { false, false }, { nil, false }, { "yes", false } }) do
    local won, want = case[1], case[2]
    local r1 = mage(2)
    lu.assertIs(roll(R().NewRun(), r1, won, chest(), { r1, lock(22) }).won, want)
    local r3 = mage(2)
    lu.assertIs(roll(R().NewRun(), r3, won, chest(), { r3, lock(1) }).won, want)
    local run = R().NewRun()
    roll(run, sham, won, head, { sham, rogue })
    local modest = F.clone(healer); modest.equipped.WAIST = old("WAIST", "HEALING", 0.5, 50, 10)
    lu.assertIs(roll(run, sham, won, waist, { sham, rogue, modest }).won, want)
  end
  lu.assertNil(CTX.won) -- the caller's ctx is left alone
end

-- Minor (final review): BIGGER_UPGRADE's won is a boolean, like the other
-- offenses': true only when exactly true.
function TestReputation:test_bigger_upgrade_won_is_a_boolean()
  local item, roller = chest(), mage(2)
  local v = eval(item, { roller, lock(22) })
  lu.assertIs(R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX).won, true)
  lu.assertIs(R().EvaluateBiggerUpgrade(roller, false, v, F.data, CTX).won, false)
  lu.assertIs(R().EvaluateBiggerUpgrade(roller, nil, v, F.data, CTX).won, false)
  lu.assertIs(R().EvaluateBiggerUpgrade(roller, "yes", v, F.data, CTX).won, false)
end

-- ===== R53: weapon rolls are only judged where weapon damage is measured =====
-- No fixture warrior spec weighs WEAPON_DPS, in its consensus or any source
-- (like the generated Warrior, Retribution and Hunter guides); Combat does.
-- A weapon reading by a spec that does not weigh it is unmeasurable: rules
-- 1 and 3 record nothing. R56 replaces R53's rule-2 clause: rule 2 stores
-- nothing for a weapon Need when ANY spec of the class cannot measure it,
-- and FitSpecs lists only the specs that explain the item.

-- A copy of F.data in which Guide B of each listed spec weighs WEAPON_DPS
-- at `w` per point (0.001 measures it without moving any gain past a
-- threshold here).
local function dpsGuides(w, ...)
  local d = F.clone(F.data)
  for _, id in ipairs({ ... }) do d.Specs[id].sourceWeights[2].weights.WEAPON_DPS = w end
  return d
end

-- Main-hand sword AGI 20 + weapon DPS 50: Fury reads the worn STR 11.76
-- sword as +2%; Combat values it 12 + 40 = 52 over a worn 37.1 (+40%).
local function r53Blade() return F.item({ slot = "WEAPON_MH", weaponType = "SWORD_1H",
  stats = { AGI = 20, WEAPON_DPS = 50 }, name = "Blade", link = "[Blade]" }) end

-- test_c2's off-hand sword STR 12 + AGI 6 + weapon DPS 42 (only a dual
-- wielder can use it) and its Fury warrior, whose worn off-hand (STR 13 +
-- AGI 6) makes it -6% for Fury and -5.6% for Protection.
local function r53Fang() return F.item({ slot = "WEAPON_OH", weaponType = "SWORD_1H",
  stats = { STR = 12, AGI = 6, WEAPON_DPS = 42 }, name = "Fang", link = "[Fang]" }) end

local function r53Fury(overrides)
  local p = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 9, CRIT = 1, WEAPON_DPS = 45 } }),
    OFFHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H", stats = { STR = 13, AGI = 6, WEAPON_DPS = 41 } }) } })
  for k, v in pairs(overrides or {}) do p[k] = v end
  return p
end

function TestReputation:test_r53_rule1_unmeasured_dps_never_offends()
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { MAINHAND = old("WEAPON_MH", "STR", 1, 12, 2) } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { MAINHAND = old("WEAPON_MH", "AGI", 0.6, 52, 40) } })
  local v = eval(r53Blade(), { war, rog })
  lu.assertEquals(v.bySpec[1].player.name, "Shiv")
  near(v.bySpec[1].gainPct, 40)
  lu.assertNil(R().EvaluateBiggerUpgrade(war, true, v, F.data, CTX))
  -- a weight within tolerance of 0 does not measure it either
  local d = dpsGuides(NS.Defaults.tolerance, "WARRIOR_FURY")
  lu.assertNil(R().EvaluateBiggerUpgrade(war, true, eval(r53Blade(), { war, rog }, d), d, CTX))
  -- control: once one Fury guide weighs weapon DPS, the same roll (+2.5%
  -- at most) is an offense
  d = dpsGuides(0.001, "WARRIOR_FURY")
  local o = R().EvaluateBiggerUpgrade(war, true, eval(r53Blade(), { war, rog }, d), d, CTX)
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
end

function TestReputation:test_r53_rule3_unmeasured_dps_never_offends()
  local war = r53Fury()
  local o, v = greed(war, { war }, r53Fang())
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o)
  -- control: once a Fury guide weighs weapon DPS, it was greed for everyone
  local d = dpsGuides(0.001, "WARRIOR_FURY")
  o = greed(war, { war }, r53Fang(), d)
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
  -- ANY backed spec that cannot measure it is enough: his talents show
  -- Protection, whose guides do not weigh it
  local prot = r53Fury({ talentSpec = "WARRIOR_PROTECTION" })
  lu.assertNil((greed(prot, { prot }, r53Fang(), d)))
  d = dpsGuides(0.001, "WARRIOR_FURY", "WARRIOR_PROTECTION")
  o = greed(prot, { prot }, r53Fang(), d)
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
end

-- Melee and ranged weapon damage are separate stats: a ranged-slot item
-- (bow, gun, crossbow, thrown, wand) carries RANGED_DPS, every other weapon
-- WEAPON_DPS, and R53 asks whether the spec weighs the one the item carries.
-- A thrown axe AGI 20 + ranged DPS 50: Fury reads the worn STR 11.76 thrown
-- weapon as +2%; Combat (no RANGED_DPS weight) values 12 over 8.57 (+40%).
-- The fixture's warriors get thrown weapons here.
local function r53Axe() return F.item({ slot = "RANGED", weaponType = "THROWN",
  stats = { AGI = 20, RANGED_DPS = 50 }, name = "Axe", link = "[Axe]" }) end

local function r53RangedPair()
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { RANGED = old("RANGED", "STR", 1, 12, 2) } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { RANGED = old("RANGED", "AGI", 0.6, 12, 40) } })
  return war, rog
end

-- dpsGuides for `stat` (WEAPON_DPS or RANGED_DPS), warriors able to throw.
local function guidesFor(stat, w, ...)
  local d = F.clone(F.data)
  d.Classes.WARRIOR.weapons.THROWN = true
  for _, id in ipairs({ ... }) do d.Specs[id].sourceWeights[2].weights[stat] = w end
  return d
end

function TestReputation:test_r53_ranged_item_is_measured_by_the_ranged_weight()
  local war, rog = r53RangedPair()
  local function rule1(d)
    local v = eval(r53Axe(), { war, rog }, d)
    lu.assertEquals(v.bySpec[1].player.name, "Shiv")
    near(v.bySpec[1].gainPct, 40)
    return R().EvaluateBiggerUpgrade(war, true, v, d, CTX)
  end
  -- no Fury guide weighs either kind of weapon damage: unmeasured
  lu.assertNil(rule1(guidesFor("RANGED_DPS", 0, "WARRIOR_FURY")))
  -- a Fury guide weighs MELEE weapon damage: the axe's ranged DPS is still unmeasured
  lu.assertNil(rule1(guidesFor("WEAPON_DPS", 0.001, "WARRIOR_FURY")))
  -- control: once a Fury guide weighs ranged weapon damage, the roll is an offense
  local o = rule1(guidesFor("RANGED_DPS", 0.001, "WARRIOR_FURY"))
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
end

function TestReputation:test_r53_melee_item_is_measured_by_the_melee_weight()
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { MAINHAND = old("WEAPON_MH", "STR", 1, 12, 2) } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { MAINHAND = old("WEAPON_MH", "AGI", 0.6, 52, 40) } })
  -- a Fury guide weighs RANGED weapon damage only: the blade's DPS is unmeasured
  local d = guidesFor("RANGED_DPS", 0.001, "WARRIOR_FURY")
  lu.assertNil(R().EvaluateBiggerUpgrade(war, true, eval(r53Blade(), { war, rog }, d), d, CTX))
  -- control (as test_r53_rule1_unmeasured_dps_never_offends): melee weight -> offense
  d = guidesFor("WEAPON_DPS", 0.001, "WARRIOR_FURY")
  local o = R().EvaluateBiggerUpgrade(war, true, eval(r53Blade(), { war, rog }, d), d, CTX)
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
end

-- R53's weight check reads both Pawn Forever bands: a spec weighs the stat
-- when its max band (`weights`) OR its leveling band (`levelingWeights`) does
-- (beyond tolerance), whatever the roller's level. Here only the spec's own
-- tables are set (no guide weighs it), for melee and ranged alike.
function TestReputation:test_r53_either_band_measures_weapon_damage()
  local melee = { stat = "WEAPON_DPS", item = r53Blade, players = function()
    return F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
      equipped = { MAINHAND = old("WEAPON_MH", "STR", 1, 12, 2) } }),
      F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
        equipped = { MAINHAND = old("WEAPON_MH", "AGI", 0.6, 52, 40) } })
  end }
  local ranged = { stat = "RANGED_DPS", item = r53Axe, players = r53RangedPair }
  for _, k in ipairs({ melee, ranged }) do
    local war, rog = k.players()
    local function rule1(field, w)
      local d = guidesFor(k.stat, 0, "WARRIOR_FURY")
      local spec = d.Specs.WARRIOR_FURY
      spec[field] = spec[field] or {}
      spec[field][k.stat] = w
      local o = R().EvaluateBiggerUpgrade(war, true, eval(k.item(), { war, rog }, d), d, CTX)
      return o and o.type
    end
    lu.assertNil(rule1("weights", 0), k.stat)
    lu.assertNil(rule1("weights", NS.Defaults.tolerance), k.stat)
    lu.assertNil(rule1("levelingWeights", NS.Defaults.tolerance), k.stat)
    lu.assertEquals(rule1("weights", 0.001), "BIGGER_UPGRADE", k.stat)
    -- only the leveling band weighs it, and the roller is level 60 (max band)
    lu.assertEquals(war.level, 60)
    lu.assertEquals(rule1("levelingWeights", 0.001), "BIGGER_UPGRADE", k.stat)
  end
end

-- r53Fury over a weak off-hand (STR 9 + AGI 6 + STA 5): Fang is +23.8%
-- for Fury and -29% for Protection.
local function r56Fury()
  local p = r53Fury()
  p.equipped.OFFHAND = F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H",
    stats = { STR = 9, AGI = 6, STA = 5, WEAPON_DPS = 41 } })
  return p
end

function TestReputation:test_r56_fitspecs_lists_only_explaining_specs()
  -- neither warrior spec weighs weapon DPS, and Fang is no real upgrade for
  -- either (-6%, -5.6%): nothing explains the Need
  lu.assertEquals(R().FitSpecs(r53Fury(), r53Fang(), F.data), {})
  -- a real upgrade for Fury only: Protection is not added for being unable
  -- to measure weapon DPS
  lu.assertEquals(R().FitSpecs(r56Fury(), r53Fang(), F.data), specSet("WARRIOR_FURY"))
end

-- R56: Thrak (r56Fury) Needs Fang ({FURY}) over a Combat rogue's weak
-- off-hand (+114%), then a Protection-only ring ({PROT}) over Grom's weak
-- rings. Both Needs are non-exempt; their sets are disjoint.
function TestReputation:test_r56_weapon_need_with_unmeasured_class_spec_stores_nothing()
  local war = r56Fury()
  war.equipped.FINGER1 = F.item({ slot = "FINGER", stats = { STR = 5 } })
  war.equipped.FINGER2 = F.item({ slot = "FINGER", stats = { STR = 5 } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    MAINHAND = F.item({ slot = "WEAPON_1H", weaponType = "DAGGER", stats = { AGI = 8, WEAPON_DPS = 40 } }),
    OFFHAND = F.item({ slot = "WEAPON_1H", weaponType = "DAGGER", stats = { AGI = 6, WEAPON_DPS = 20 } }) } })
  local grom = F.player({ guid = "g", name = "Grom", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { STA = 2 } }), FINGER2 = F.item({ slot = "FINGER", stats = { STA = 2 } }) } })
  local ward = F.item({ slot = "FINGER", stats = { STA = 12, DEFENSE = 6 }, name = "Ward", link = "[Ward]" })
  -- Records the Fang Need, then the ring Need, on a fresh run.
  local function needs(d)
    local fangV, wardV = eval(r53Fang(), { war, rog }, d), eval(ward, { war, grom }, d)
    lu.assertFalse(R().IsExempt("w", fangV))
    lu.assertFalse(R().IsExempt("w", wardV))
    lu.assertEquals(R().FitSpecs(war, r53Fang(), d), specSet("WARRIOR_FURY"))
    lu.assertEquals(R().FitSpecs(war, ward, d), specSet("WARRIOR_PROTECTION"))
    local run = R().NewRun()
    local first = run:RecordNeed(war, r53Fang(), fangV, d, CTX)
    return first, run:RecordNeed(war, ward, wardV, d, CTX), run
  end
  -- no warrior guide weighs weapon DPS: the Fang Need stores nothing
  local a, b, run = needs(F.data)
  lu.assertNil(a)
  lu.assertNil(b)
  lu.assertEquals(#run.sets.w, 1)
  -- ANY spec of the class is enough: Fury's guides weigh it, Protection's not
  a, b, run = needs(dpsGuides(0.001, "WARRIOR_FURY"))
  lu.assertNil(a)
  lu.assertNil(b)
  lu.assertEquals(#run.sets.w, 1)
  -- control: once every warrior spec weighs it, the two Needs are two specs
  a, b, run = needs(dpsGuides(0.001, "WARRIOR_FURY", "WARRIOR_PROTECTION"))
  lu.assertNil(a)
  lu.assertEquals(b and b.type, "TWO_SPECS")
  lu.assertEquals(#run.sets.w, 2)
end

function TestReputation:test_r53_non_weapon_unchanged()
  -- rule 1: a ring AGI 20, Fury +2% over Combat +40% -> still an offense
  local loop = F.item({ slot = "FINGER", stats = { AGI = 20 }, name = "Loop", link = "[Loop]" })
  local war = F.player({ guid = "w", name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    FINGER1 = old("FINGER", "STR", 1, 12, 2), FINGER2 = old("FINGER", "STR", 1, 12, 2) } })
  local rog = F.player({ guid = "r", name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    FINGER1 = old("FINGER", "AGI", 0.6, 12, 40), FINGER2 = old("FINGER", "AGI", 0.6, 12, 40) } })
  local o = R().EvaluateBiggerUpgrade(war, true, eval(loop, { war, rog }), F.data, CTX)
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
  -- rules 3 and 2: Fang's stats on a ring, Fury alone (-6% for Fury,
  -- -5.6% for Protection) -> greed for everyone, and no spec explains it
  local signet = F.item({ slot = "FINGER", stats = { STR = 12, AGI = 6 }, name = "Signet", link = "[Signet]" })
  local alone = r53Fury({ equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { STR = 13, AGI = 6 } }),
    FINGER2 = F.item({ slot = "FINGER", stats = { STR = 13, AGI = 6 } }) } })
  o = greed(alone, { alone }, signet)
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
  lu.assertEquals(R().FitSpecs(alone, signet, F.data), {})
end

-- ===== Entry points the every-spec judge reuses =====
-- The judge calls the rule pieces with copies of players and entries it picks
-- itself, so the exports must agree with what EvaluateBiggerUpgrade uses.
local function firstOtherEntry(list, guid)
  for _, e in ipairs(list) do
    if e.player.guid ~= guid and not e.player.roleUnclear then return e end
  end
  return nil
end

-- Rule1Reading under the spec reading and the build reading, as
-- EvaluateBiggerUpgrade drives them: the first other of each list, and the
-- verdict's consensus margin. Returns the spec reading, and whether both hold.
local function bothReadings(roller, item, v, data)
  local tier2 = NS.Eligibility.Tier(roller, item, data) == 2
  local margin = NS.Rank.ConsensusMargin(v.bySpec, data)
  local bySpec = R().Rule1Reading(roller, item, data, nil, firstOtherEntry(v.bySpec, roller.guid), tier2, margin)
  local build = NS.Build.Detect(roller, roller.lootSpec, data)
  local byBuild = R().Rule1Reading(roller, item, data, build, firstOtherEntry(v.byBuild, roller.guid), tier2, margin)
  return bySpec, bySpec ~= nil and byBuild ~= nil
end

function TestReputation:test_rule1_reading_is_what_evaluate_uses()
  local function agrees(roller, item, v)
    local bySpec, both = bothReadings(roller, item, v, F.data)
    local evaluated = R().EvaluateBiggerUpgrade(roller, true, v, F.data, CTX) ~= nil
    lu.assertEquals(both, evaluated)
    return bySpec
  end
  -- offense
  local item, roller = chest(), mage(2)
  local r = agrees(roller, item, eval(item, { roller, lock(22) }))
  lu.assertNotNil(r)
  lu.assertEquals(r.best.player.name, "Lock")
  lu.assertAlmostEquals(r.rollerValue, 2, 1e-6)
  -- close call
  local close = mage(2)
  lu.assertNil(agrees(close, item, eval(item, { close, lock(6) })))
  -- R51: tier-1 roller over a tier-2 best other
  local m, h = hoodMage(-6), hoodHunter(92)
  lu.assertNil(agrees(m, clothHood(), eval(clothHood(), { m, h })))
  -- R16: a tier-2 roller over a tier-1 best other is judged at 0
  local h2, m2 = hoodHunter(30), hoodMage(20)
  local r16 = agrees(h2, clothHood(), eval(clothHood(), { h2, m2 }))
  lu.assertNotNil(r16)
  lu.assertEquals(r16.rollerValue, 0)
  lu.assertEquals(r16.rollerHigh, 0)
  -- no other: nil
  lu.assertNil(R().Rule1Reading(roller, item, F.data, nil, nil, false, 5))
end

function TestReputation:test_unmeasured_weapon_is_exported()
  local dagger = F.item({ slot = "MAINHAND", stats = { WEAPON_DPS = 40 } })
  lu.assertIs(type(R().UnmeasuredWeapon), "function")
  lu.assertIs(R().UnmeasuredWeapon(chest(), "MAGE_FROST", F.data), false)
  -- a spec that weighs no weapon damage cannot measure a weapon
  local weigh = F.data.Specs.MAGE_FROST.weights.WEAPON_DPS or 0
  lu.assertIs(R().UnmeasuredWeapon(dagger, "MAGE_FROST", F.data), weigh <= NS.Defaults.tolerance)
end

function TestReputation:test_run_add_stores_without_the_exemption_guard()
  -- the test_exempt_when_nobody_else_gains fixture: nobody else gains, so
  -- RecordNeed stores nothing; Add stores the set all the same.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 } })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 50, 10) } })
  local v = eval(item, { sham, mage(2) })
  lu.assertTrue(R().IsExempt("s", v))
  lu.assertFalse(next(R().FitSpecs(sham, item, F.data)) == nil)
  local run = R().NewRun()
  lu.assertNil(run:RecordNeed(sham, item, v, F.data, CTX))
  lu.assertNil(run.sets["s"])
  lu.assertNil(run:Add(sham, item, F.data, CTX))
  lu.assertEquals(#run.sets["s"], 1)
end

function TestReputation:test_run_add_fires_two_specs_and_keeps_r56()
  local sham, rogue, head, waist, healer = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 5000, instance = "SSC", won = true }
  lu.assertNil(run:Add(sham, head, F.data, ctx))
  local o = run:Add(sham, waist, F.data, ctx)
  lu.assertEquals(o and o.type, "TWO_SPECS")
  lu.assertEquals(o.itemName, "Belt")
  -- R56: an unmeasurable weapon stores nothing
  local blade = F.item({ slot = "MAINHAND", stats = { WEAPON_DPS = 40 } })
  local run2 = R().NewRun()
  local unmeasured = false
  for id, spec in pairs(F.data.Specs) do
    if spec.class == "SHAMAN" and R().UnmeasuredWeapon(blade, id, F.data) then unmeasured = true end
  end
  run2:Add(sham, blade, F.data, ctx)
  lu.assertEquals(run2.sets["s"] ~= nil, not unmeasured)
end

-- ===== Master loot: the award reading (master-loot design 4.2, 6.6) =====
-- The recipient of an award cannot use the item and counts as gaining 0, so
-- rule 1's conditions are read on the entry alone. Unless a test says so, the
-- warlock's spec has one source (the fallback path: agreement and the margin
-- passed in) and high agreement.

local function oneSource()
  return F.singleSource(F.clone(F.data), "WARLOCK_AFFLICTION")
end

-- The warlock's spec-list entry for the robe, worn gear `gain` percent worse.
local function awardEntry(gain, data)
  return eval(chest(), { lock(gain) }, data).bySpec[1]
end

function TestReputation:test_award_reading_big_gain()
  local data = oneSource()
  local e = awardEntry(22, data)
  lu.assertFalse(NS.Rank.UsesSources("WARLOCK_AFFLICTION", data))
  near(e.gainPct, 22)
  lu.assertTrue(R().AwardReading(e, data, 5))
  -- the margin is read: 22 points is not more than a 25-point one
  lu.assertFalse(R().AwardReading(e, data, 25))
end

function TestReputation:test_award_reading_under_15()
  local data = oneSource()
  local e = awardEntry(14, data)
  near(e.gainPct, 14)
  lu.assertFalse(R().AwardReading(e, data, 5))
end

function TestReputation:test_award_reading_low_agreement()
  local data = oneSource()
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local e = awardEntry(22, data)
  near(e.gainPct, 22)
  lu.assertFalse(R().AwardReading(e, data, 5))
end

function TestReputation:test_award_reading_sources_use_gain_low()
  -- F.data's Affliction has two sources: the range's low end must reach 15
  -- too, with the base margin, whatever margin is passed in.
  local e = awardEntry(22, F.data)
  lu.assertTrue(NS.Rank.UsesSources("WARLOCK_AFFLICTION", F.data))
  near(e.gainPct, 22)
  e.gainLow = 12
  lu.assertFalse(R().AwardReading(e, F.data, 5))
  e.gainLow = 16
  lu.assertTrue(R().AwardReading(e, F.data, 5))
  lu.assertTrue(R().AwardReading(e, F.data, 25))
end

function TestReputation:test_award_reading_empty_slot()
  local data = oneSource()
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", equipped = {} })
  local e = eval(chest(), { w }, data).bySpec[1]
  lu.assertTrue(e.emptySlot)
  lu.assertTrue(R().AwardReading(e, data, 5))
end

function TestReputation:test_award_reading_nil()
  lu.assertFalse(R().AwardReading(nil, F.data, 5))
end
