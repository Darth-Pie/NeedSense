local lu = require("luaunit")
local H = require("realdata.helpers")

-- The owner's named examples, judged with the generated data.
TestRealOwnerExamples = {}

local item, eq, player, judge = H.item, H.eq, H.player, H.judge

-- A Protection warrior whose rings are stamina only (t18real alone_probe).
local function grom()
  return player({ name = "Grom", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", talentSpec = "WARRIOR_PROTECTION",
    equipped = { FINGER1 = eq("FINGER", { STA = 5 }), FINGER2 = eq("FINGER", { STA = 6, STR = 2 }) } })
end

-- Owner's example (design 5.4 stat fit): a mage replacing a weak ring with
-- an armor and stamina ring (the reviewer's STA 12 / STR 4 / bonus armor
-- 100 variant) over the tank who needs it -> recorded; alone -> recorded by
-- rule 3. (Warcraft Tavern lists stamina among the mage's stats, R24, so
-- the mage class values it: a ring of stamina and bonus armor only has a
-- class fit of 0.53 and protects the mage, R38/R39.)
local function mageRing() return item({ name = "Band", link = "[Band]", slot = "FINGER",
  stats = { STA = 12, STR = 4, ARMOR_BONUS = 100 } }) end

local function kaelith() return player({ name = "Kaelith", talentSpec = "MAGE_FROST", equipped = {
  FINGER1 = eq("FINGER", { INT = 1, SPELL_DAMAGE = 1 }), FINGER2 = eq("FINGER", { INT = 8, SPELL_DAMAGE = 7 }) } }) end

function TestRealOwnerExamples:test_mage_armor_stamina_ring_is_recorded()
  local ring, mage, tank = mageRing(), kaelith(), grom()
  local o1, o3, v = judge(mage, { tank, mage }, ring)
  lu.assertEquals(v.bySpec[1].player.name, "Grom")
  lu.assertEquals(v.poorFit, { "Kaelith" })
  lu.assertNotNil(o1)
  lu.assertEquals(o1.type, "BIGGER_UPGRADE")
  lu.assertEquals(o1.best.name, "Grom")
  lu.assertNil(o3)
  -- R52: the same roll through EvaluateRoll counts once
  local d = H.data()
  local o = NS.Reputation.EvaluateRoll(NS.Reputation.NewRun(), mage, true, ring, { tank, mage }, v, d, H.CTX)
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  -- alone: no upgrade for anyone
  local alone = kaelith()
  o1, o3 = judge(alone, { alone }, mageRing())
  lu.assertNil(o1)
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- The lone Protection warrior Needs his own bonus-armor rings: never
-- "no upgrade for anyone" (R35 maps the guides' Armor to ARMOR_BONUS).
function TestRealOwnerExamples:test_lone_prot_warrior_bonus_armor_ring_is_safe()
  for _, stats in ipairs({ { STA = 12, INT = 4, ARMOR_BONUS = 100 }, { STA = 12, ARMOR_BONUS = 100 },
      { STA = 10, DEFENSE = 2, ARMOR_BONUS = 100 }, { STA = 12, SPI = 4, ARMOR_BONUS = 100 } }) do
    local tank = grom()
    local o1, o3 = judge(tank, { tank }, item({ name = "Band", link = "[Band]", slot = "FINGER", stats = stats }))
    lu.assertNil(o1)
    lu.assertNil(o3)
  end
end

-- A Retribution paladin's kit (rr19probe/ret.lua): STR/AGI/AP plate, no
-- spell gear.
local function retKit()
  return {
    HEAD = eq("HEAD", { STR = 18, CRIT = 2, HIT = 2 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    NECK = eq("NECK", { CRIT = 1, AP = 26 }, { quality = 4, reqLevel = 60 }),
    SHOULDER = eq("SHOULDER", { HIT = 2, AP = 24 }, { armorType = "LEATHER", quality = 4, reqLevel = 60 }),
    BACK = eq("BACK", { AGI = 15, AP = 20 }, { quality = 4, reqLevel = 60 }),
    CHEST = eq("CHEST", { AGI = 13, STR = 13, STA = 13, CRIT = 2 }, { armorType = "MAIL", quality = 4, reqLevel = 60 }),
    WRIST = eq("WRIST", { STR = 24, STA = 8 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    HANDS = eq("HANDS", { STR = 12, CRIT = 1, STA = 10 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    WAIST = eq("WAIST", { STR = 31, STA = 11, CRIT = 1, HIT = 1 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    LEGS = eq("LEGS", { STR = 28, AGI = 22, STA = 22 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    FEET = eq("FEET", { STR = 14, AGI = 13, STA = 14 }, { armorType = "PLATE", quality = 4, reqLevel = 60 }),
    FINGER1 = eq("FINGER", { CRIT = 1, HIT = 1, AP = 16 }, { quality = 4, reqLevel = 60 }),
    FINGER2 = eq("FINGER", { STR = 5, CRIT = 1, AP = 30 }, { quality = 4, reqLevel = 60 }),
    TRINKET1 = eq("TRINKET", { AP = 20 }, { quality = 4, reqLevel = 60 }),
    TRINKET2 = eq("TRINKET", { CRIT = 2 }, { quality = 4, reqLevel = 60 }),
    MAINHAND = eq("WEAPON_2H", { STA = 13, AP = 62, WEAPON_DPS = 54 }, { weaponType = "AXE_2H", quality = 4, reqLevel = 60 }),
  }
end

local function retGroup(p)
  local mage = player({ name = "Mag", equipped = {
    FINGER1 = eq("FINGER", { SPELL_DAMAGE = 30, INT = 10 }), FINGER2 = eq("FINGER", { SPELL_DAMAGE = 30, INT = 10 }) } })
  local war = player({ name = "War", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = retKit() })
  local rog = player({ name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
    FINGER1 = eq("FINGER", { AGI = 10, AP = 20 }), FINGER2 = eq("FINGER", { CRIT = 1, HIT = 1, AP = 16 }) } })
  return { p, mage, war, rog }
end

-- Owner's example (design 5.4 off-spec evidence): a Retribution paladin
-- with no Holy backing Needs a healing ring nobody wants -> NEED_ON_GREED;
-- with Holy talents -> nothing.
function TestRealOwnerExamples:test_ret_paladin_healing_ring_needs_holy_evidence()
  local ring = item({ name = "Heal ring", link = "[Heal ring]", slot = "FINGER", stats = { HEALING = 33, INT = 8, MP5 = 3 } })
  local ret = player({ name = "Ret", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    talentSpec = "PALADIN_RETRIBUTION", equipped = retKit() })
  lu.assertFalse(NS.Evidence.Supports(ret, "PALADIN_HOLY", H.data()))
  local _, o3, v = judge(ret, retGroup(ret), ring)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  lu.assertNotNil(o3)
  lu.assertEquals(o3.type, "NEED_ON_GREED")
  local holy = player({ name = "Ret", class = "PALADIN", lootSpec = "PALADIN_RETRIBUTION",
    talentSpec = "PALADIN_HOLY", equipped = retKit() })
  local o1
  o1, o3 = judge(holy, retGroup(holy), ring)
  lu.assertNil(o1)
  lu.assertNil(o3)
end

-- An Enhancement shaman's kit (rr19probe/healer.lua), no healing gear.
local function enhKit()
  local function m(slot, stats, o) return eq(slot, stats, o or { armorType = "MAIL" }) end
  return {
    HEAD = m("HEAD", { STR = 20, AGI = 10, STA = 15, CRIT = 1 }), NECK = eq("NECK", { AP = 30, HIT = 1 }),
    SHOULDER = m("SHOULDER", { STR = 15, AGI = 8, STA = 10 }), BACK = eq("BACK", { AGI = 10, AP = 20 }),
    CHEST = m("CHEST", { STR = 20, AGI = 10, STA = 15 }), WRIST = m("WRIST", { STR = 10, STA = 8 }),
    HANDS = m("HANDS", { STR = 12, CRIT = 1, STA = 10 }), WAIST = m("WAIST", { STR = 15, AGI = 8, STA = 10 }),
    LEGS = m("LEGS", { STR = 20, AGI = 12, STA = 14 }), FEET = m("FEET", { STR = 14, AGI = 9, STA = 10 }),
    FINGER1 = eq("FINGER", { STR = 15, AGI = 10, HIT = 1 }), FINGER2 = eq("FINGER", { STR = 16, AGI = 10, HIT = 1 }),
    MAINHAND = eq("WEAPON_2H", { STR = 20, STA = 15, WEAPON_DPS = 55 }, { weaponType = "MACE_2H" }),
  }
end

-- Owner's healer example (design 5.8 rule 3): an Enhancement-loot-spec
-- shaman whose talents show Restoration Needs healing items with no other
-- healer present -> nothing.
function TestRealOwnerExamples:test_healer_shaman_is_safe()
  local items = {
    item({ name = "Heal ring", slot = "FINGER", stats = { HEALING = 33, INT = 8, MP5 = 3 } }),
    item({ name = "Heal mail helm", slot = "HEAD", armorType = "MAIL", stats = { HEALING = 44, INT = 20, MP5 = 6, STA = 12 } }),
    item({ name = "Heal neck", slot = "NECK", stats = { HEALING = 30, MP5 = 4 } }),
    item({ name = "Pure heal trinket", slot = "TRINKET", stats = { HEALING = 50 } }),
  }
  for _, it in ipairs(items) do
    local sham = player({ name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT",
      talentSpec = "SHAMAN_RESTORATION", equipped = enhKit() })
    local war = player({ name = "War", class = "WARRIOR", lootSpec = "WARRIOR_FURY", equipped = enhKit() })
    local rog = player({ name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = {
      FINGER1 = eq("FINGER", { AGI = 10, AP = 20 }), FINGER2 = eq("FINGER", { CRIT = 1, HIT = 1, AP = 16 }) } })
    local o1, o3 = judge(sham, { sham, war, rog }, it)
    lu.assertNil(o1, it.name)
    lu.assertNil(o3, it.name)
  end
end

-- R40 on real data (r40_probes/genuine_real.lua): an Enhancement shaman in
-- AGI/STR gear Needs an AGI helm, then a healing ring -> TWO_SPECS.
local function agiShaman()
  local function q(slot, stats) return eq(slot, stats, { quality = 4, reqLevel = 60 }) end
  return player({ guid = "sham", name = "Sham", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", equipped = {
    HEAD = q("HEAD", { AGI = 8, STR = 6 }), SHOULDER = q("SHOULDER", { AGI = 10, STR = 10 }),
    CHEST = q("CHEST", { AGI = 15, STR = 12 }), LEGS = q("LEGS", { AGI = 15, STR = 12 }),
    HANDS = q("HANDS", { AGI = 10, STR = 10 }), FINGER1 = q("FINGER", { STR = 3 }), FINGER2 = q("FINGER", { STR = 15 }) } })
end

local function twoSpecOthers()
  return {
    player({ name = "Leaf", class = "DRUID", lootSpec = "DRUID_RESTORATION", equipped = {
      FINGER1 = eq("FINGER", { INT = 1 }), FINGER2 = eq("FINGER", { INT = 1 }) } }),
    player({ name = "Rog", class = "ROGUE", lootSpec = "ROGUE_COMBAT", equipped = { HEAD = eq("HEAD", { AGI = 1 }) } }),
    player({ name = "Hun", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", equipped = { HEAD = eq("HEAD", { AGI = 1 }) } }),
  }
end

function TestRealOwnerExamples:test_enhancement_helm_then_healing_ring_is_two_specs()
  local helm = item({ name = "AgiHelm", link = "[AgiHelm]", slot = "HEAD", armorType = "MAIL", stats = { AGI = 20, STR = 12, STA = 10 } })
  local ring = item({ name = "HealRing", link = "[HealRing]", slot = "FINGER", stats = { HEALING = 22, INT = 12, MP5 = 6 } })
  local d = H.data()
  local run = NS.Reputation.NewRun()
  local results = {}
  for i, it in ipairs({ helm, ring }) do
    local p = agiShaman()
    local players = { p }
    for _, o in ipairs(twoSpecOthers()) do players[#players + 1] = o end
    local v = NS.Rank.Evaluate(it, players, d)
    lu.assertFalse(NS.Reputation.IsExempt(p.guid, v))
    results[i] = run:RecordNeed(p, it, v, d, H.CTX)
  end
  lu.assertNil(results[1])
  lu.assertNotNil(results[2])
  lu.assertEquals(results[2].type, "TWO_SPECS")
end

-- R32/R40 (r40_probes/twospecs_modest.lua): a Shadow-talented priest who
-- heals Needs a healing robe and a healing ring -> one spec explains both.
function TestRealOwnerExamples:test_shadow_priest_two_healing_items_is_one_spec()
  local function pri()
    return player({ guid = "vel", name = "Vel", class = "PRIEST", lootSpec = "PRIEST_SHADOW", equipped = {
      CHEST = eq("CHEST", { INT = 10, SPELL_DAMAGE = 8 }), FINGER1 = eq("FINGER", { INT = 3 }),
      FINGER2 = eq("FINGER", { INT = 12, SPELL_DAMAGE = 12 }) } })
  end
  local function druid()
    return player({ name = "Leaf", class = "DRUID", lootSpec = "DRUID_RESTORATION", equipped = {
      CHEST = eq("CHEST", { HEALING = 20, INT = 10.9, MP5 = 5.45 }),
      FINGER1 = eq("FINGER", { HEALING = 20, INT = 10.9, MP5 = 5.45 }), FINGER2 = eq("FINGER", { INT = 40, HEALING = 40 }) } })
  end
  local chest = item({ name = "Robe", link = "[Robe]", slot = "CHEST", armorType = "CLOTH", stats = { HEALING = 22, INT = 12, MP5 = 6 } })
  local ring = item({ name = "Loop", link = "[Loop]", slot = "FINGER", stats = { HEALING = 22, INT = 12, MP5 = 6 } })
  local d = H.data()
  local run = NS.Reputation.NewRun()
  for _, it in ipairs({ chest, ring }) do
    local p = pri()
    local players = { p, druid() }
    local v = NS.Rank.Evaluate(it, players, d)
    lu.assertNil(NS.Reputation.EvaluateRoll(run, p, true, it, players, v, d, H.CTX), it.name)
  end
end

-- R59 (owner decision): a Dungeon Set piece names no class but is built for
-- one. Shadowcraft Tunic (as its tooltip reads) is the rogue's: a Cat druid
-- with the bigger gain is listed only when no rogue has a real upgrade.
function TestRealOwnerExamples:test_shadowcraft_tunic_goes_to_the_rogue_first()
  local d = H.data()
  local function tunic(setClass)
    return item({ name = "Shadowcraft Tunic", link = "[Shadowcraft Tunic]", slot = "CHEST", armorType = "LEATHER",
      unscoredEffect = true, setClass = setClass, stats = { ARMOR = 176, AGI = 26, STA = 13, SPI = 12, HIT = 0.8 } })
  end
  local druid = player({ name = "Zed", class = "DRUID", lootSpec = "DRUID_FERAL_DPS", talentSpec = "DRUID_FERAL_DPS",
    equipped = { CHEST = eq("CHEST", { ARMOR = 120, AGI = 8, STA = 8 }, { armorType = "LEATHER" }) } })
  local function rogue(agi)
    return player({ name = "Kaelith", class = "ROGUE", lootSpec = "ROGUE_COMBAT", talentSpec = "ROGUE_COMBAT",
      equipped = { CHEST = eq("CHEST", { ARMOR = 150, AGI = agi, STA = 12 }, { armorType = "LEATHER" }) } })
  end
  -- without the set class the druid leads
  local v = NS.Rank.Evaluate(tunic(nil), { druid, rogue(16) }, d)
  lu.assertEquals(v.bySpec[1].player.name, "Zed")
  lu.assertEquals(v.bySpec[2].player.name, "Kaelith")
  -- with it only the rogue is listed
  v = NS.Rank.Evaluate(tunic("ROGUE"), { druid, rogue(16) }, d)
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Kaelith")
  -- a rogue it is no real upgrade for leaves it to the druid
  v = NS.Rank.Evaluate(tunic("ROGUE"), { druid, rogue(40) }, d)
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Zed")
  lu.assertEquals(v.bySpec[1].tier, 2)
end

-- R51 (owner decision): a mage Needs a cloth hood that is -6% for her over a
-- hunter's +92% (cloth is tier 2 for him) -> nothing.
function TestRealOwnerExamples:test_mage_cloth_hood_over_hunter_records_nothing()
  local d = H.data()
  local hood = item({ name = "Hood", link = "[Hood]", slot = "HEAD", armorType = "CLOTH",
    stats = { INT = 12, SPELL_DAMAGE = 14, AGI = 20, STA = 8 } })
  local mage = player({ name = "Kaelith", talentSpec = "MAGE_FROST", equipped = {
    HEAD = eq("HEAD", { INT = 18, SPELL_DAMAGE = 16, STA = 10 }, { armorType = "CLOTH" }) } })
  local hunter = player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP",
    talentSpec = "HUNTER_MARKSMANSHIP", equipped = { HEAD = eq("HEAD", { AGI = 6, STA = 10 }, { armorType = "MAIL" }) } })
  local mageGain = NS.Rank.GainRange(mage, hood, "MAGE_FROST", nil, d).consensus.gainPct
  lu.assertTrue(mageGain < 0, tostring(mageGain))
  local o1, o3, v = judge(mage, { mage, hunter }, hood)
  lu.assertEquals(v.bySpec[1].player.name, "Thorn")
  lu.assertEquals(v.bySpec[1].tier, 2)
  lu.assertTrue(v.bySpec[1].gainPct >= 15)
  lu.assertNil(o1)
  lu.assertNil(o3)
end
