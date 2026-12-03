local lu = require("luaunit")
local H = require("realdata.helpers")

-- Regressions the final review reproduced on the generated data
-- (scratchpad probes fp/p1..p9), with the decided outcomes.
TestRealRegressions = {}

local item, eq, player, judge = H.item, H.eq, H.player, H.judge

-- C1 / R45 (fp/p1_talentspec.lua): the owner's healer example with the
-- talent spec unknown and Enhancement declared -> nothing.
function TestRealRegressions:test_c1_healer_with_unknown_talent_spec()
  local ring = item({ name = "Healer Band", link = "[Healer Band]", slot = "FINGER", stats = { HEALING = 33, MP5 = 2 } })
  local function sham(talentSpec)
    return player({ name = "Grok", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", lootSpecSource = "declared",
      talentSpec = talentSpec, equipped = {
        FINGER1 = eq("FINGER", { HEALING = 10, INT = 3 }, { quality = 2, reqLevel = 50 }),
        FINGER2 = eq("FINGER", { AGI = 5, STA = 4 }, { quality = 2, reqLevel = 50 }),
        HEAD = eq("HEAD", { INT = 10, STA = 10, HEALING = 15 }, { quality = 2, reqLevel = 52 }) } })
  end
  local others = {
    player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
      FINGER1 = eq("FINGER", { STR = 8, STA = 6 }), FINGER2 = eq("FINGER", { STR = 7, AGI = 4 }) } }),
    player({ name = "Kaelith", equipped = {
      FINGER1 = eq("FINGER", { INT = 8, SPELL_DAMAGE = 12 }), FINGER2 = eq("FINGER", { INT = 7, SPELL_DAMAGE = 10 }) } }),
    player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
      FINGER1 = eq("FINGER", { AGI = 8, STA = 6 }), FINGER2 = eq("FINGER", { AGI = 7, HIT = 1 }) } }),
  }
  for _, talentSpec in ipairs({ "SHAMAN_RESTORATION", "unknown" }) do
    local roller = sham(talentSpec ~= "unknown" and talentSpec or nil)
    local players = { roller, others[1], others[2], others[3] }
    local o1, o3 = judge(roller, players, ring)
    lu.assertNil(o1, talentSpec)
    lu.assertNil(o3, talentSpec)
  end
end

-- C1 / R45 (fp/p9_rule2.lua): a Protection-talented paladin who declared
-- Retribution, in block-value gear, Needs two tank rings. With the talent
-- spec known or unknown -> no TWO_SPECS.
function TestRealRegressions:test_c1_block_paladin_two_tank_rings()
  local function pal(guid, name, talentSpec, source)
    local function plate(slot, stats) return eq(slot, stats, { armorType = "PLATE" }) end
    return player({ guid = guid, name = name, class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
      lootSpecSource = source, talentSpec = talentSpec, equipped = {
        HEAD = plate("HEAD", { BLOCK_VALUE = 20, DEFENSE = 4 }), SHOULDER = plate("SHOULDER", { BLOCK_VALUE = 15 }),
        CHEST = plate("CHEST", { BLOCK_VALUE = 18, STA = 10 }), LEGS = plate("LEGS", { BLOCK_VALUE = 16, DEFENSE = 5 }),
        HANDS = plate("HANDS", { BLOCK_VALUE = 12 }),
        FINGER1 = eq("FINGER", { STA = 6, DEFENSE = 2 }), FINGER2 = eq("FINGER", { STA = 5, BLOCK_VALUE = 5 }) } })
  end
  local a = item({ name = "Band of Blocking", link = "[A]", slot = "FINGER", stats = { BLOCK_VALUE = 30, STA = 5 } })
  local b = item({ name = "Ring of Defense", link = "[B]", slot = "FINGER", stats = { DEFENSE = 8, STA = 10 } })
  local war = player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = eq("FINGER", { STA = 4 }), FINGER2 = eq("FINGER", { STA = 5 }) } })
  local mage = player({ name = "Kaelith", equipped = {
    FINGER1 = eq("FINGER", { INT = 8, SPELL_DAMAGE = 12 }), FINGER2 = eq("FINGER", { INT = 7, SPELL_DAMAGE = 10 }) } })
  local lux = pal("lux", "Lux", "PALADIN_RETRIBUTION", "talents")
  lux.equipped.FINGER1 = eq("FINGER", { STA = 2 })
  lux.equipped.FINGER2 = eq("FINGER", { STA = 2 })
  local d = H.data()
  for _, talentSpec in ipairs({ "PALADIN_PROTECTION", "unknown" }) do
    local p = pal("lumen", "Lumen", talentSpec ~= "unknown" and talentSpec or nil, "declared")
    local players = { p, war, mage, lux }
    local run = NS.Reputation.NewRun()
    local va, vb = NS.Rank.Evaluate(a, players, d), NS.Rank.Evaluate(b, players, d)
    lu.assertFalse(NS.Reputation.IsExempt(p.guid, va))
    lu.assertFalse(NS.Reputation.IsExempt(p.guid, vb))
    lu.assertNil(NS.Reputation.EvaluateRoll(run, p, true, a, players, va, d, H.CTX), talentSpec)
    lu.assertNil(NS.Reputation.EvaluateRoll(run, p, true, b, players, vb, d, H.CTX), talentSpec)
  end
end

-- C2 / R46 (fp/p4b.lua, fp/p4_offhand.lua): classes without dual wield are
-- never listed for an off-hand weapon, and the player who can wield it is
-- not accused of Needing over their empty off hand.
function TestRealRegressions:test_c2_offhand_sword_and_dagger()
  local fang = item({ name = "Fang of the Pit", link = "[Fang of the Pit]", slot = "WEAPON_OH", weaponType = "SWORD_1H",
    stats = { STR = 12, AGI = 6, WEAPON_DPS = 42 } })
  local ret = player({ name = "Lumen", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION", equipped = {
    MAINHAND = eq("WEAPON_1H", { STR = 10, STA = 6, WEAPON_DPS = 40 }, { weaponType = "SWORD_1H" }) } })
  local war = player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = eq("WEAPON_1H", { STR = 9, CRIT = 1, WEAPON_DPS = 45 }, { weaponType = "SWORD_1H" }),
    OFFHAND = eq("WEAPON_1H", { STR = 13, AGI = 6, WEAPON_DPS = 41 }, { weaponType = "SWORD_1H" }) } })
  lu.assertFalse(NS.Eligibility.CanUse(ret, fang, H.data()))
  local o1, _, v = judge(war, { ret, war }, fang)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNil(o1)
  lu.assertNil(NS.Reputation.NewRun():RecordNeed(war, fang, v, H.data(), H.CTX))
  -- a mage's empty off hand and an off-hand dagger with weapon DPS only
  local dirk = item({ name = "Plain Dirk", link = "[Plain Dirk]", slot = "WEAPON_OH", weaponType = "DAGGER", stats = { WEAPON_DPS = 41 } })
  local mage = player({ name = "Kaelith", equipped = {
    MAINHAND = eq("WEAPON_1H", { INT = 8, SPELL_DAMAGE = 12, WEAPON_DPS = 20 }, { weaponType = "DAGGER" }) } })
  local rog = player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    MAINHAND = eq("WEAPON_1H", { AGI = 8, WEAPON_DPS = 45 }, { weaponType = "SWORD_1H" }),
    OFFHAND = eq("WEAPON_1H", { AGI = 6, STA = 4, WEAPON_DPS = 40 }, { weaponType = "DAGGER" }) } })
  lu.assertFalse(NS.Eligibility.CanUse(mage, dirk, H.data()))
  o1, _, v = judge(rog, { mage, rog }, dirk)
  lu.assertEquals(#v.bySpec + #v.byBuild, 0)
  lu.assertNil(o1)
end

-- C3 / R47 (fp/p2_stabuild.lua, fp/p3_armorbuild.lua): stamina and base
-- armor are never builds, so ordinary stamina / armor items are not
-- listed as build upgrades.
function TestRealRegressions:test_c3_no_stamina_or_armor_builds()
  local function plate(slot, stats) return eq(slot, stats, { armorType = "PLATE" }) end
  local function cloth(slot, stats) return eq(slot, stats, { armorType = "CLOTH" }) end
  local fury = player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = {
    HEAD = plate("HEAD", { STR = 18, STA = 14, CRIT = 1 }), SHOULDER = plate("SHOULDER", { STR = 14, STA = 10 }),
    CHEST = plate("CHEST", { STR = 20, STA = 16, AGI = 6 }), LEGS = plate("LEGS", { STR = 18, STA = 15 }),
    HANDS = plate("HANDS", { STR = 12, STA = 9 }), FEET = plate("FEET", { STR = 10, STA = 10, AGI = 4 }) } })
  local mage = player({ name = "Kaelith", equipped = {
    HEAD = cloth("HEAD", { INT = 18, STA = 12, SPELL_DAMAGE = 14 }), SHOULDER = cloth("SHOULDER", { INT = 12, STA = 10, SPELL_DAMAGE = 9 }),
    CHEST = cloth("CHEST", { INT = 20, STA = 14, SPELL_DAMAGE = 18 }), LEGS = cloth("LEGS", { INT = 18, STA = 13, SPELL_DAMAGE = 15 }),
    HANDS = cloth("HANDS", { INT = 10, STA = 8, SPELL_DAMAGE = 9 }) } })
  local d = H.data()
  lu.assertNil(NS.Build.Detect(fury, "WARRIOR_FURY", d))
  lu.assertNil(NS.Build.Detect(mage, "MAGE_FROST", d))
  local hood = item({ name = "Cloth Hood", link = "[Cloth Hood]", slot = "HEAD", armorType = "CLOTH",
    stats = { INT = 12, STA = 26, SPELL_DAMAGE = 10 } })
  local v = NS.Rank.Evaluate(hood, { fury, mage }, d)
  lu.assertEquals(#v.byBuild, 0)
  lu.assertEquals(v.outcome, "none")
  local function leather(slot, stats) return eq(slot, stats, { armorType = "LEATHER" }) end
  local rogue = player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    HEAD = leather("HEAD", { AGI = 18, STA = 10, ARMOR = 140 }), SHOULDER = leather("SHOULDER", { AGI = 14, ARMOR = 130 }),
    CHEST = leather("CHEST", { AGI = 20, STA = 8, ARMOR = 170 }), LEGS = leather("LEGS", { AGI = 18, HIT = 1, ARMOR = 150 }),
    HANDS = leather("HANDS", { AGI = 12, ARMOR = 100 }) } })
  lu.assertNil(NS.Build.Detect(rogue, "ROGUE_COMBAT", d))
  local thick = item({ name = "Thick Hood", link = "[Thick Hood]", slot = "HEAD", armorType = "LEATHER",
    stats = { AGI = 12, STA = 8, ARMOR = 260 } })
  local hunter = player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = {
    HEAD = eq("HEAD", { AGI = 16, STA = 10, ARMOR = 280 }, { armorType = "MAIL" }) } })
  v = NS.Rank.Evaluate(thick, { rogue, hunter }, d)
  lu.assertEquals(#v.byBuild, 0)
end

-- I1 / R48: a real upgrade by build only is announced as a split. An MM
-- hunter in spell-damage gear (no hunter guide scores it) and a mail helm
-- of agility and spell damage.
function TestRealRegressions:test_i1_build_only_upgrade_is_announced()
  local function mail(slot, stats) return eq(slot, stats, { armorType = "MAIL" }) end
  local hunter = player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = {
    HEAD = mail("HEAD", { AGI = 20, SPELL_DAMAGE = 2 }), SHOULDER = mail("SHOULDER", { AGI = 10, SPELL_DAMAGE = 12 }),
    CHEST = mail("CHEST", { AGI = 14, SPELL_DAMAGE = 16 }), LEGS = mail("LEGS", { AGI = 12, SPELL_DAMAGE = 14 }),
    HANDS = mail("HANDS", { AGI = 8, SPELL_DAMAGE = 10 }) } })
  local helm = item({ name = "Spellsight Coif", link = "[Spellsight Coif]", slot = "HEAD", armorType = "MAIL",
    stats = { AGI = 20, SPELL_DAMAGE = 25 } })
  local d = H.data()
  lu.assertEquals(NS.Build.Detect(hunter, "HUNTER_MARKSMANSHIP", d).stat, "SPELL_DAMAGE")
  local v = NS.Rank.Evaluate(helm, { hunter }, d)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(#v.byBuild, 1)
  lu.assertEquals(v.outcome, "split")
  local lines = NS.Format.Verdict(v, d)
  lu.assertEquals(lines[1], "[NeedSense] [Spellsight Coif] \226\128\148 by spec: no clear upgrade")
  lu.assertStrMatches(lines[2], "%[NeedSense%] by build: Thorn %(Hunter, spell power build%) %+%d+%%")
end

-- I2 / R49 (fp/p8_empty.lua): a warrior with no necklace Needs a stamina /
-- caster neck nobody else wants -> nothing.
function TestRealRegressions:test_i2_empty_neck_warrior()
  local neck = item({ name = "Choker of the Fire Lord", link = "[Choker]", slot = "NECK",
    stats = { STA = 10, INT = 8, SPELL_DAMAGE = 9 } })
  local war = player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", talentSpec = "WARRIOR_FURY", equipped = {
    HEAD = eq("HEAD", { STR = 18, STA = 14 }, { armorType = "PLATE" }) } })
  local rogue = player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", talentSpec = "ROGUE_COMBAT", equipped = {
    NECK = eq("NECK", { AGI = 10, STA = 6 }) } })
  lu.assertTrue(NS.Fit.ClassFit(neck.stats, "WARRIOR", H.data()) < NS.Defaults.minStatFit)
  local o1, o3 = judge(war, { war, rogue }, neck)
  lu.assertNil(o1)
  lu.assertNil(o3)
end

-- In-game run 2026-12-03 (Alcaz Willcrusher, Alcaz Prison): a level-50 Bear druid was named only as a "poor
-- stat fit". The leveling band scores Strength, Dodge and Crit all under buildLowScore (stamina carries it), so
-- the fit read 0. The owner's ruling: stat fit reads the spec's level-60 weights (what kind of item suits the
-- spec); the gain still reads the player's band.
function TestRealRegressions:test_willcrusher_fits_a_leveling_bear()
  local d = H.data()
  local mace = item({ name = "Alcaz Willcrusher", link = "[Alcaz Willcrusher]", slot = "WEAPON_2H",
    weaponType = "MACE_2H", reqLevel = 47, stats = { STR = 20, DODGE = 1, CRIT = 1, WEAPON_DPS = 45 } })
  local bear = player({ name = "Pie Mange", class = "DRUID", lootSpec = "DRUID_FERAL_TANK", level = 50, equipped = {
    MAINHAND = eq("WEAPON_2H", { STR = 8, STA = 8, WEAPON_DPS = 30 }, { weaponType = "STAFF", reqLevel = 40 }) } })
  lu.assertTrue(NS.Eligibility.CanUse(bear, mace, d))
  local v = NS.Rank.Evaluate(mace, { bear }, d)
  lu.assertEquals(v.poorFit, {})
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Pie Mange")
  -- the gain is the leveling band's: the same as a level-50 GainRange
  local r = NS.Rank.GainRange(bear, mace, "DRUID_FERAL_TANK", nil, d)
  lu.assertAlmostEquals(v.bySpec[1].gainPct, r.consensus.gainPct, 1e-9)
  lu.assertTrue(r.fit >= NS.Defaults.minStatFit)
end
