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
  -- Item: SPELL_DAMAGE 100 + STA 100. Frost scores no STA (weight 0).
  -- Roller old chest: SD = 100/1.02, STA = s. Three more worn items carry STA,
  -- so 4 qualifying items stack STA (buildMinItems 4) -> build stat STA, share 1
  -- -> build weight STA = max(0,1)*budget 1 = 1.
  -- Spec reading: new 100, old 100/1.02 -> +2%.
  -- Build reading: new 200, old 100/1.02 + s = 200/1.18 -> +18%  (s below).
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, STA = 100 },
    name = "Robe", link = "[Robe]" })
  local s = 200 / 1.18 - 100 / 1.02
  local function roller(withBuild)
    local p = F.player({ guid = "m", name = "Roller", equipped = {
      CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, STA = withBuild and s or 0 } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
        p.equipped[slot] = F.item({ slot = slot, stats = { STA = 10 } })
      end
    end
    return p
  end
  -- Warlock: SD value only for him (STA score 0.2 weights STA 0.2: new = 120)
  -- old 120/1.22 via SD*? -> use +22 on his own profile.
  local function warlock()
    return F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = old("CHEST", "SPELL_DAMAGE", 1, 120, 22) } })
  end
  -- Control: without the STA-stacked gear both readings say +2 -> offense.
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
  local item, roller = chest(), mage(2)
  local data = F.clone(F.data)
  data.Specs.WARLOCK_AFFLICTION.agreement = "low"
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.clone(F.data)
  data.Specs.MAGE_FROST.agreement = "low"
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.clone(F.data)
  data.Specs.WARLOCK_AFFLICTION.agreement = nil
  lu.assertNil(R().EvaluateBiggerUpgrade(roller, true, eval(item, { roller, lock(22) }, data), data, CTX))
  data = F.clone(F.data)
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

function TestReputation:test_attribute_spec()
  local sham = function(extra)
    return F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = extra })
  end
  local item = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { HEALING = 100, AGI = 100 } })
  -- loot spec real upgrade: enh new 60 (AGI .6), old 60/1.2 -> +20 -> ENH
  local p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 20) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_ENHANCEMENT")
  -- R17: enh +2 (positive) stays ENH even though resto is +30
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 100 / 1.02, HEALING = 50 / 1.3 / 0.5 } }) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_ENHANCEMENT")
  -- enh -10 (a downgrade): off-spec resto new 50, old 50/1.3 -> +30 real -> RESTO
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 100 / 0.9, HEALING = 50 / 1.3 / 0.5 } }) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_RESTORATION")
  -- enh +0; resto worthless current (zeroCurrent -> emptySlot) beats any number
  p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 0) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_RESTORATION")
  -- exactly +5 on loot spec counts as real (>= 5 - tol)
  p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 5) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_ENHANCEMENT")
  -- nothing comparable: two-hander equipped, off-hand item -> loot spec
  local oh = F.item({ slot = "WEAPON_OH", stats = { AGI = 10 } })
  p = sham({ MAINHAND = F.item({ slot = "WEAPON_2H", stats = { AGI = 5 } }) })
  lu.assertEquals(R().AttributeSpec(p, oh, F.data), "SHAMAN_ENHANCEMENT")
  -- all tied at 0 (nothing gains): alphabetically first spec id wins
  local flat = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { AGI = 100, HEALING = 100 } })
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 100, HEALING = 200 } }) })
  -- enh: 60 vs 60 -> 0 ; resto: 50 vs 100 -> -50 ; enh highest and loot spec
  lu.assertEquals(R().AttributeSpec(p, flat, F.data), "SHAMAN_ENHANCEMENT")
  p.lootSpec = "SHAMAN_RESTORATION"
  -- resto -50 (loot spec, not positive); enh 0 is not a real upgrade -> loot spec
  lu.assertEquals(R().AttributeSpec(p, flat, F.data), "SHAMAN_RESTORATION")
  -- R17: mail belt, enh +4 (positive, not real), healing sliver makes resto
  -- zeroCurrent (emptySlot, real) -> still ENH
  local belt = F.item({ slot = "WAIST", armorType = "MAIL", stats = { AGI = 100, HEALING = 4 } })
  p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 4) })
  lu.assertEquals(R().AttributeSpec(p, belt, F.data), "SHAMAN_ENHANCEMENT")
  -- every spec downgrades (enh -100, resto -50) -> loot spec
  local down = F.item({ slot = "WAIST", armorType = "MAIL", stats = { HEALING = 50 } })
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 50, HEALING = 100 } }) })
  lu.assertEquals(R().AttributeSpec(p, down, F.data), "SHAMAN_ENHANCEMENT")
end

-- Two-spec scenario helpers.
local function twoSpecWorld()
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 20), WAIST = old("WAIST", "AGI", 0.6, 60, 0) } })
  local rogue = F.player({ guid = "r", name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT",
    equipped = { HEAD = old("HEAD", "AGI", 0.6, 60, 20), WAIST = old("WAIST", "AGI", 0.6, 60, 20) } })
  -- roll 1: leather head AGI 100 -> enh +20 (loot spec real) -> ENH; rogue +20
  local head = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 }, name = "Helm", link = "[Helm]" })
  -- roll 2: leather waist AGI 100 + HEALING 100; enh +0 (not real), resto
  -- zeroCurrent (emptySlot) -> RESTO; rogue +20 keeps it non-exempt
  local waist = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { AGI = 100, HEALING = 100 },
    name = "Belt", link = "[Belt]" })
  return sham, rogue, head, waist
end

function TestReputation:test_two_specs_once_per_run()
  local sham, rogue, head, waist = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 5000, instance = "SSC", won = true }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  local o = run:RecordNeed(sham, waist, eval(waist, { sham, rogue }), F.data, ctx)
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
  lu.assertNil(run:RecordNeed(sham, waist, eval(waist, { sham, rogue }), F.data, ctx))
  -- another run starts fresh
  local run2 = R().NewRun()
  lu.assertNil(run2:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  -- won defaults to false unless exactly true
  local run3 = R().NewRun()
  run3:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, { time = 1, instance = "x" })
  local o3 = run3:RecordNeed(sham, waist, eval(waist, { sham, rogue }), F.data, { time = 1, instance = "x" })
  lu.assertIs(o3.won, false)
end

function TestReputation:test_two_specs_survives_lootspec_change()
  local sham, rogue, head, waist = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 5000, instance = "SSC" }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  -- player re-specs mid-run: loot spec becomes Restoration. Belt: resto
  -- zeroCurrent -> loot spec real -> RESTO (enh already remembered).
  sham.lootSpec = "SHAMAN_RESTORATION"
  local o = run:RecordNeed(sham, waist, eval(waist, { sham, rogue }), F.data, ctx)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
end

function TestReputation:test_record_need_ignores_unreliable_rolls()
  -- Each ignored roll uses the belt (would be attributed RESTO) in its own run,
  -- then a head roll (ENH). If the belt had been remembered, the head roll
  -- would return TWO_SPECS; it must be nil.
  local sham, rogue, head, waist = twoSpecWorld()
  local ctx = { time = 1, instance = "x" }
  local function afterIgnored(player, verdict)
    local run = R().NewRun()
    run:RecordNeed(player, waist, verdict, F.data, ctx)
    return run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx)
  end
  local un = F.clone(sham); un.inspected = false
  lu.assertNil(afterIgnored(un, eval(waist, { sham, rogue })))
  local ru = F.clone(sham); ru.roleUnclear = true
  lu.assertNil(afterIgnored(ru, eval(waist, { sham, rogue })))
  local ghost = F.player({ guid = "g", name = "Ghost", class = "ROGUE", inspected = false })
  lu.assertNil(afterIgnored(sham, eval(waist, { sham, rogue, ghost })))
  lu.assertNil(afterIgnored(sham, eval(waist, { sham }))) -- exempt
  -- control: the same belt roll counted does reach two specs
  lu.assertNotNil(afterIgnored(sham, eval(waist, { sham, rogue })))
  -- R18: unscored-effect belt is ignored
  local u = F.clone(waist); u.unscoredEffect = true
  lu.assertNil(afterIgnored(sham, eval(u, { sham, rogue })))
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
  -- Off-hand item. Mage (other) has an off-hand worth 100/1.2 -> +20 (>= 15).
  -- Shaman roller wields a two-hander: Gain.Compute says incomparable (R15).
  local item = F.item({ slot = "WEAPON_OH", stats = { SPELL_DAMAGE = 100 }, name = "Orb", link = "[Orb]" })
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
  -- Warlock best other: spec +22 but his STA-stacked gear makes it +10 by
  -- build (< 15). Roller mage +2 either way. Build reading must block.
  -- Warlock STA score 0.2 (spec weight .2), build weight 1:
  -- old chest SD x + STA y: x + .2y = 100/1.22 ; x + y = 100/1.10.
  local item, roller = chest(), mage(2)
  local y = (100 / 1.10 - 100 / 1.22) / 0.8
  local x = 100 / 1.22 - 0.2 * y
  local w = F.player({ guid = "w", name = "Lock", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
    equipped = { CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = x, STA = y } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do w.equipped[slot] = F.item({ slot = slot, stats = { STA = 10 } }) end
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
  local sham, rogue, head, waist = twoSpecWorld()
  local run = R().NewRun()
  local ctx = { time = 1, instance = "x" }
  lu.assertNil(run:RecordNeed(sham, head, eval(head, { sham, rogue }), F.data, ctx))
  waist.unscoredEffect = true
  lu.assertNil(run:RecordNeed(sham, waist, eval(waist, { sham, rogue }), F.data, ctx))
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
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { AGI = 100 }, name = "Cap", link = "[Cap]" })
  local sham = F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_RESTORATION",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 / 1.02, HEALING = 10 } }) } })
  local o = greed(sham, { sham }, item)
  lu.assertNotNil(o)
  lu.assertAlmostEquals(o.rollerGain, 2, 1e-4)
end

function TestReputation:test_greed_healer_example_is_safe()
  -- Enh-loot-spec shaman Needs a healing helm; no healer present. It is a
  -- real upgrade for the shaman's Resto spec, so it is not greed for everyone.
  local item = F.item({ slot = "HEAD", armorType = "LEATHER", stats = { HEALING = 100 }, name = "Helm" })
  local function sham(head)
    return F.player({ guid = "s", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { HEAD = F.item({ slot = "HEAD", stats = head }) } })
  end
  local s = sham({ AGI = 100, HEALING = 50 })
  lu.assertNil((greed(s, { s }, item)))
  -- control: the same shaman whose worn head is already far better in healing
  -- shows no real gain under any spec -> offense.
  local s2 = sham({ HEALING = 1000, AGI = 100 })
  lu.assertNotNil((greed(s2, { s2 }, item)))
  -- control: without the Resto spec in the data only the loot spec is judged.
  local d = F.clone(F.data)
  d.Specs.SHAMAN_RESTORATION = nil
  lu.assertNotNil((greed(s, { s }, item, d)))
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
  local d = F.clone(F.data)
  d.Specs.MAGE_FROST.agreement = "low"
  local roller = mage(3)
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), d)))
  -- missing agreement behaves like low
  d.Specs.MAGE_FROST.agreement = nil
  lu.assertNil((greed(roller, { roller, lock(1) }, chest(), d)))
  -- another player's shaky spec with a +3% gain
  local d2 = F.clone(F.data)
  d2.Specs.WARLOCK_AFFLICTION.agreement = "low"
  local r2 = mage(1)
  lu.assertNil((greed(r2, { r2, lock(3) }, chest(), d2)))
  -- no gain (or a loss) under a shaky spec is no reason to hold back
  local d3 = F.clone(F.data)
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
local function buildFixture()
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, STA = 100 },
    name = "Robe", link = "[Robe]" })
  local s = 200 / 1.18 - 100 / 1.02
  local function mageB(guid, withBuild)
    local p = F.player({ guid = guid, name = guid, equipped = {
      CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, STA = withBuild and s or 0 } }) } })
    if withBuild then
      for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do
        p.equipped[slot] = F.item({ slot = slot, stats = { STA = 10 } })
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
    ghost.inspected = flag ~= "nil" and flag or nil
    -- hide from verdict.unchecked so only the explicit guard is tested
    lu.assertNil((greed(roller, { roller, ghost }, chest(), nil, true, function(v) v.unchecked = {} end)))
  end
  lu.assertNotNil((greed(roller, { roller, lock(1) }, chest())))
end
