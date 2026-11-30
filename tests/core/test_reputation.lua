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

function TestReputation:test_attribute_spec()
  local sham = function(extra)
    return F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = extra })
  end
  -- Leather belts that fit one spec each (design 5.4): AGI 100 + HEALING 10
  -- (Enh fit 100/105), HEALING 100 + AGI 10 (Resto fit 50/60).
  local item = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { AGI = 100, HEALING = 10 } })
  local heal = F.item({ slot = "WAIST", armorType = "LEATHER", stats = { HEALING = 100, AGI = 10 } })
  -- loot spec real upgrade: enh new 60 (AGI .6), old 60/1.2 -> +20 -> ENH
  local p = sham({ WAIST = old("WAIST", "AGI", 0.6, 60, 20) })
  lu.assertEquals(R().AttributeSpec(p, item, F.data), "SHAMAN_ENHANCEMENT")
  -- R17: a loot-spec gain that is positive but not real stays put although an
  -- off-spec gains a lot. Warrior, plate helm STR 12 + STA 10 (good fit for
  -- both specs): Fury +2, Protection 16 vs 5.88 -> +172% -> FURY
  local helm = F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 12, STA = 10 } })
  local war = F.player({ guid = "x", class = "WARRIOR", lootSpec = "WARRIOR_FURY",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { STR = 12 / 1.02 } }) } })
  lu.assertEquals(R().AttributeSpec(war, helm, F.data), "WARRIOR_FURY")
  -- enh -10 (a downgrade): off-spec resto new 50, old 50/1.3 -> +30 real -> RESTO
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 6 / 0.9 / 0.6, HEALING = 50 / 1.3 / 0.5 } }) })
  lu.assertEquals(R().AttributeSpec(p, heal, F.data), "SHAMAN_RESTORATION")
  -- enh +0; resto worthless current (zeroCurrent -> emptySlot) beats any number
  p = sham({ WAIST = F.item({ slot = "WAIST", stats = { AGI = 10 } }) })
  lu.assertEquals(R().AttributeSpec(p, heal, F.data), "SHAMAN_RESTORATION")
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
  -- roll 2: leather waist HEALING 100 + AGI 10 (Resto fit 50/60); enh -90%,
  -- resto zeroCurrent (emptySlot, good fit) -> RESTO. The belt is a poor fit
  -- for the rogue; the healer's +20 keeps it non-exempt.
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
  -- player re-specs mid-run: loot spec becomes Restoration. Belt: resto
  -- zeroCurrent -> loot spec real -> RESTO (enh already remembered).
  sham.lootSpec = "SHAMAN_RESTORATION"
  local o = run:RecordNeed(sham, waist, eval(waist, { sham, rogue, healer }), F.data, ctx)
  lu.assertNotNil(o)
  lu.assertEquals(o.type, "TWO_SPECS")
end

function TestReputation:test_record_need_ignores_unreliable_rolls()
  -- Each ignored roll uses the belt (would be attributed RESTO) in its own run,
  -- then a head roll (ENH). If the belt had been remembered, the head roll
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
  -- SD 100 + STA 10. The other mage wears an SD 102 chest, 4 STA pieces and 3
  -- SPI pieces -> STA build, share 4/8. Spec reading: -1.96% under every
  -- source. Build reading (STA weight 0.5): consensus 105/102 -> +2.94%, the
  -- half-SD guide 55/51 -> +7.84% (real).
  local function data(halfSD)
    local s = F.data.Specs.MAGE_FROST.scores
    local other = F.clone(s)
    if halfSD then other.SPELL_DAMAGE = 0.5 end
    return F.setSources(F.clone(F.data), "MAGE_FROST", { s, other })
  end
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, STA = 10 },
    name = "Robe", link = "[Robe]" })
  local roller = mage(2)
  local n = F.player({ guid = "n", name = "Other", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 102 } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK", "WRIST" }) do n.equipped[slot] = F.item({ slot = slot, stats = { STA = 10 } }) end
  for _, slot in ipairs({ "HANDS", "WAIST", "FEET" }) do n.equipped[slot] = F.item({ slot = slot, stats = { SPI = 1 } }) end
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
  -- raw percentage to show
  local bare = F.player({ guid = "m", name = "Mage", equipped = { FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  o = greed(bare, { bare }, band())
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

-- ===== R32: robust off-spec attribution (rule 2) =====

-- Plate helm STR 12 + STA 10: stamina is neutral, STR valued by both: fit 1.
local function plate() return F.item({ slot = "HEAD", armorType = "PLATE", stats = { STR = 12, STA = 10 },
  name = "Helm", link = "[Helm]" }) end

local function warrior(loot, worn)
  return F.player({ guid = "x", name = "War", class = "WARRIOR", lootSpec = loot,
    equipped = { HEAD = F.item({ slot = "HEAD", stats = worn }) } })
end

function TestReputation:test_r32_loot_spec_gain_under_any_guide_keeps_loot_spec()
  -- The reviewer's case. Fury guides rate STA 0.1 and 0.2 while the
  -- consensus does not (like a game-math floor). Worn helm STR 12.2:
  -- Fury consensus 12/12.2 = -1.6%, guides +6.6% and +14.8%. Protection:
  -- +162% under every guide.
  local d = F.setSources(F.clone(F.data), "WARRIOR_FURY", {
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.1 },
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.2 } })
  local p = warrior("WARRIOR_FURY", { STR = 12.2 })
  local r = NS.Rank.GainRange(p, plate(), "WARRIOR_FURY", nil, d)
  lu.assertTrue(type(r.value) == "number" and r.value < 0)
  near(r.low, 13 / 12.2 * 100 - 100)
  lu.assertEquals(R().AttributeSpec(p, plate(), d), "WARRIOR_FURY")
  -- control: guides agreeing with the consensus -> Fury gains nothing anywhere
  lu.assertEquals(R().AttributeSpec(p, plate(), F.data), "WARRIOR_PROTECTION")
end

function TestReputation:test_r32_off_spec_must_be_real_under_every_guide()
  -- Loot spec Fury, worn helm STR 20: -40% under every guide. Protection:
  -- consensus 16/10 = +60%, but a guide rating STA 0.5 / STR 0.9 reads
  -- 15.8/18 = -12% (fit 1, a good fit): not real under every guide.
  local d = F.setSources(F.clone(F.data), "WARRIOR_PROTECTION", {
    F.data.Specs.WARRIOR_PROTECTION.scores, { STA = 0.5, DEFENSE = 0.8, STR = 0.9, AGI = 0.4, ARMOR = 0.5 } })
  local p = warrior("WARRIOR_FURY", { STR = 20 })
  local r = NS.Rank.GainRange(p, plate(), "WARRIOR_PROTECTION", nil, d)
  near(r.value, 60)
  near(r.low, 15.8 / 18 * 100 - 100)
  lu.assertEquals(R().AttributeSpec(p, plate(), d), "WARRIOR_FURY")
  lu.assertEquals(R().AttributeSpec(p, plate(), F.data), "WARRIOR_PROTECTION")
  -- inclusive: a guide reading exactly +5% is enough (STA 0.5 / STR 0.6:
  -- the helm is worth 12.2, worn STR 12.2/1.05/0.6 -> +5%, which computes as
  -- 4.9999999999999973)
  local d5 = F.setSources(F.clone(F.data), "WARRIOR_PROTECTION", {
    F.data.Specs.WARRIOR_PROTECTION.scores, { STA = 0.5, DEFENSE = 0.8, STR = 0.6, AGI = 0.4, ARMOR = 0.5 } })
  local p5 = warrior("WARRIOR_FURY", { STR = 12.2 / 1.05 / 0.6 })
  local low5 = NS.Rank.GainRange(p5, plate(), "WARRIOR_PROTECTION", nil, d5).low
  near(low5, 5)
  lu.assertTrue(low5 < 5)
  lu.assertEquals(R().AttributeSpec(p5, plate(), d5), "WARRIOR_PROTECTION")
end

function TestReputation:test_r32_ranges_apply_only_with_enough_sources()
  -- The reviewer's case with Fury left to one (disagreeing) source: the
  -- design 5.5 fallback judges the consensus only -> Protection.
  local d = F.setSources(F.clone(F.data), "WARRIOR_FURY", {
    { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5, STA = 0.2 } })
  lu.assertEquals(R().AttributeSpec(warrior("WARRIOR_FURY", { STR = 12.2 }), plate(), d), "WARRIOR_PROTECTION")
  -- ... and an off-spec with one (disagreeing) source is judged by its
  -- consensus: Protection +60% although that source reads -12%
  d = F.setSources(F.clone(F.data), "WARRIOR_PROTECTION", {
    { STA = 0.5, DEFENSE = 0.8, STR = 0.9, AGI = 0.4, ARMOR = 0.5 } })
  lu.assertEquals(R().AttributeSpec(warrior("WARRIOR_FURY", { STR = 20 }), plate(), d), "WARRIOR_PROTECTION")
end

function TestReputation:test_r32_attribution_uses_fit()
  -- R38: "the loot spec gains nothing" is judged by CLASS fit. Loot spec
  -- Fury, helm DEFENSE 20 + STR 2: Fury's own fit is 2/22, but the warrior
  -- class values DEFENSE (Protection): class fit 1, so Fury's +100% (worn
  -- STR 1) is a gain -> stays FURY (Protection would be +3300%).
  local item = F.item({ slot = "HEAD", armorType = "PLATE", stats = { DEFENSE = 20, STR = 2 } })
  lu.assertEquals(R().AttributeSpec(warrior("WARRIOR_FURY", { STR = 1 }), item, F.data), "WARRIOR_FURY")
  -- an off-spec raw upgrade with a poor fit is no reason to move: Enh loot
  -- spec, mail head AGI 50 + HEALING 10. Enh -16.7%; Resto +400% raw, fit
  -- 5/55 (poor) -> Enh.
  local head = F.item({ slot = "HEAD", armorType = "MAIL", stats = { AGI = 50, HEALING = 10 } })
  local sham = F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 60, HEALING = 2 } }) } })
  lu.assertEquals(R().AttributeSpec(sham, head, F.data), "SHAMAN_ENHANCEMENT")
  -- ... also for an off-spec with a single source (judged by its consensus)
  local d = F.singleSource(F.clone(F.data), "SHAMAN_RESTORATION")
  lu.assertEquals(R().AttributeSpec(sham, head, d), "SHAMAN_ENHANCEMENT")
end

function TestReputation:test_r32_ties_keep_spec_order()
  -- A third warrior spec (a copy of Fury) ties with Fury: both read the helm
  -- as filling an empty slot (worn STA 30 is worthless to them). Protection,
  -- the loot spec, loses (16 vs 30). The first spec id in sorted order wins.
  local d = F.clone(F.data)
  d.Specs.WARRIOR_ARMS = F.clone(d.Specs.WARRIOR_FURY)
  d.Specs.WARRIOR_ARMS.name, d.Specs.WARRIOR_ARMS.short = "Arms", "Arms"
  local p = warrior("WARRIOR_PROTECTION", { STA = 30 })
  lu.assertEquals(NS.Rank.GainRange(p, plate(), "WARRIOR_FURY", nil, d).value, math.huge)
  lu.assertEquals(R().AttributeSpec(p, plate(), d), "WARRIOR_ARMS")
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

-- One Combat guide weighs HASTE at score 0.1 (class-valued, below the spec
-- cutoff), like the generated data's 0.06 / 0.17.
local function hasteData()
  local d = F.clone(F.data)
  d.Specs.ROGUE_COMBAT.sourceWeights[3].weights.HASTE = 0.1 * 14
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
  -- Enhancement AP 40 / HIT 1% / STA 8 with AP scored 0.05 (the generated
  -- data: 0.06 / 0.17): spec fit 14/34, class fit 1; +40% raw.
  local e = F.clone(F.data)
  local enh = e.Specs.SHAMAN_ENHANCEMENT
  enh.scores.AP, enh.weights.AP = 0.05, 0.025
  for _, src in ipairs(enh.sourceWeights) do src.weights.AP = 0.025 end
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
    -- R32: Enh loot spec -90%; Resto fills an empty slot by its consensus
    -- (good fit) but its second guide scores HEALING 0.2 (fit 0): not real
    -- under every guide -> Enh
    local head = F.item({ slot = "HEAD", armorType = "MAIL", stats = { HEALING = 100, AGI = 10 } })
    local sham = F.player({ guid = "s", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      equipped = { HEAD = F.item({ slot = "HEAD", stats = { AGI = 100 } }) } })
    local d = F.setSources(F.clone(F.data), "SHAMAN_RESTORATION", { F.data.Specs.SHAMAN_RESTORATION.scores,
      { HEALING = 0.2, MP5 = 0.6, INT = 0.4, SPELL_CRIT = 0.3 } })
    near(NS.Rank.GainRange(sham, head, "SHAMAN_RESTORATION", nil, d).low, 0)
    lu.assertEquals(R().AttributeSpec(sham, head, d), "SHAMAN_ENHANCEMENT")
    -- control: that guide scoring HEALING 0.3 (valued) -> Resto
    d = F.setSources(F.clone(F.data), "SHAMAN_RESTORATION", { F.data.Specs.SHAMAN_RESTORATION.scores,
      { HEALING = 0.3, MP5 = 0.6, INT = 0.4, SPELL_CRIT = 0.3 } })
    lu.assertEquals(R().AttributeSpec(sham, head, d), "SHAMAN_RESTORATION")
  end)
end
