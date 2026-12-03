local lu = require("luaunit")
local H = require("realdata.helpers")

-- R53 on the generated data. Pawn Forever weighs warrior and hunter weapon
-- damage (Arms 6.64, Fury 3.32, Protection 1.25 per DPS point; hunters about
-- 14), so the unmeasured-weapon guard (a weapon Need by a spec that does not
-- weigh weapon DPS is never recorded) is now live only for the 13 specs that
-- weigh it 0: Balance and Restoration Druid, the three Mage, the three Priest,
-- Elemental and Restoration Shaman and the three Warlock specs. The Frost mage
-- test is the guard's real-data check; the warrior and hunter tests pin the
-- verdicts those classes now get.
TestRealR53 = {}

local item, eq, player, judge = H.item, H.eq, H.player, H.judge

-- R52's entry point for one Need, on a fresh run.
local function roll(roller, players, it)
  local d = H.data()
  return NS.Reputation.EvaluateRoll(NS.Reputation.NewRun(), roller, true, it, players,
    NS.Rank.Evaluate(it, players, d), d, H.CTX)
end

-- The R46 regression's off-hand sword and Fury warrior: the sword is worse
-- than his worn off-hand on stats, but its weapon DPS (42 against 41) now
-- counts for Fury.
local function fang(stats)
  return item({ name = "Fang of the Pit", link = "[Fang of the Pit]", slot = "WEAPON_OH", weaponType = "SWORD_1H",
    stats = stats or { STR = 12, AGI = 6, WEAPON_DPS = 42 } })
end

local function fury()
  return player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", talentSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = eq("WEAPON_1H", { STR = 9, CRIT = 1, WEAPON_DPS = 45 }, { weaponType = "SWORD_1H" }),
    OFFHAND = eq("WEAPON_1H", { STR = 13, AGI = 6, WEAPON_DPS = 41 }, { weaponType = "SWORD_1H" }) } })
end

-- Fury weighs weapon damage (3.32 per DPS point), so the guard no longer
-- fires: the sword is a +1.5% gain, under the real-upgrade line, and the Need
-- is judged NEED_ON_GREED. (It was a -5.7% gain and unrecorded when no
-- warrior guide weighed weapon DPS.)
function TestRealR53:test_fury_offhand_sword_alone_is_need_on_greed()
  local war = fury()
  lu.assertTrue(NS.Data.Specs.WARRIOR_FURY.weights.WEAPON_DPS > 0)
  local o = roll(war, { war }, fang())
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
  lu.assertAlmostEquals(o.rollerGain, 1.53, 0.05)
  -- control: judged on its stats alone (no weapon DPS) it is greed too, as a downgrade
  local _, o3 = judge(war, { war }, fang({ STR = 12, AGI = 6 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- The guard on real data: Frost (like every Mage spec) weighs weapon DPS 0 in
-- both bands, and this staff's only gain for her is weapon DPS (40 against
-- her worn 30; its INT and spell damage are lower), so her reading of it is
-- unmeasurable and the Need is never recorded. Were weapon DPS weighed, the
-- staff would be a small downgrade and judged NEED_ON_GREED.
local function frost()
  return player({ name = "Pyra", class = "MAGE", lootSpec = "MAGE_FROST", talentSpec = "MAGE_FROST", equipped = {
    MAINHAND = eq("WEAPON_2H", { INT = 15, SPELL_DAMAGE = 20, WEAPON_DPS = 30 }, { weaponType = "STAFF" }) } })
end

local function staff(stats)
  return item({ name = "Staff of Embers", link = "[Staff of Embers]", slot = "WEAPON_2H", weaponType = "STAFF",
    stats = stats or { INT = 14, SPELL_DAMAGE = 14, WEAPON_DPS = 40 } })
end

function TestRealR53:test_frost_mage_staff_with_unmeasured_weapon_damage()
  local mage = frost()
  local spec = NS.Data.Specs.MAGE_FROST
  lu.assertEquals(spec.weights.WEAPON_DPS or 0, 0)
  lu.assertEquals(spec.levelingWeights.WEAPON_DPS or 0, 0)
  lu.assertNil(roll(mage, { mage }, staff()))
  -- control: judged on its stats alone (no weapon DPS) it is greed for everyone
  local _, o3 = judge(mage, { mage }, staff({ INT = 14, SPELL_DAMAGE = 14 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- A bow with more weapon DPS than the hunter's and the same agility. Hunters
-- weigh weapon DPS (about 14 a point), so the bow is a real upgrade (+32%) and
-- the Need is not recorded because it is no greed, not because of the R53 guard.
local function bow(stats)
  return item({ name = "Heartseeker", link = "[Heartseeker]", slot = "RANGED", weaponType = "BOW",
    stats = stats or { AGI = 10, WEAPON_DPS = 40 } })
end

local function hunter()
  return player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", talentSpec = "HUNTER_MARKSMANSHIP",
    equipped = { RANGED = eq("RANGED", { AGI = 10, WEAPON_DPS = 30 }, { weaponType = "BOW" }) } })
end

function TestRealR53:test_hunter_better_bow_alone()
  local h = hunter()
  lu.assertNil(roll(h, { h }, bow()))
  -- control: judged on its stats alone it is greed for everyone
  local _, o3 = judge(h, { h }, bow({ AGI = 10 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- A Combat rogue with a weak thrown weapon: the bow is a big upgrade for her
-- (its agility alone is). The hunter's own gain is a real upgrade too, so the
-- Need is not unrecorded by the guard.
function TestRealR53:test_hunter_bow_with_combat_rogue()
  local h = hunter()
  local rogue = player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", talentSpec = "ROGUE_COMBAT",
    equipped = { RANGED = eq("RANGED", { AGI = 4, WEAPON_DPS = 20 }, { weaponType = "THROWN" }) } })
  local players = { h, rogue }
  local o1, o3, v = judge(h, players, bow())
  lu.assertEquals(v.bySpec[1].player.name, "Shiv")
  lu.assertTrue(v.bySpec[1].gainLow >= NS.Defaults.bigUpgradePct)
  lu.assertNil(o1)
  lu.assertNil(o3)
  lu.assertNil(roll(h, players, bow()))
end

-- R56 regression: an Enhancement shaman Needs an Enhancement helm, then a
-- two-hand mace slightly worse for Enhancement (weapon DPS 48 against his
-- 50). Elemental and Restoration weigh weapon DPS 0 and cannot measure the
-- mace; R53's inclusive set made it {ELE, RESTO}, a false "two specs". A
-- hunter keeps the helm Need non-exempt, and an Arms warrior whose gain from
-- the mace is a middling +9% (no bigger-upgrade record) the mace Need.
local function enhSetup(brogWeaponDps)
  local sham = player({ name = "Grok", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", talentSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = eq("HEAD", { AGI = 5, STR = 5 }, { armorType = "MAIL" }),
      MAINHAND = eq("WEAPON_2H", { STR = 20, AGI = 10, WEAPON_DPS = 50 }, { weaponType = "MACE_2H" }) } })
  local helm = item({ name = "Stormhelm", link = "[Stormhelm]", slot = "HEAD", armorType = "MAIL", stats = { AGI = 20, STR = 20 } })
  local mace = item({ name = "Earthshaker", link = "[Earthshaker]", slot = "WEAPON_2H", weaponType = "MACE_2H",
    stats = { STR = 20, AGI = 10, WEAPON_DPS = 48 } })
  local thorn = player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", talentSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = eq("HEAD", { AGI = 5 }, { armorType = "MAIL" }) } })
  local brog = player({ name = "Brog", class = "WARRIOR", lootSpec = "WARRIOR_ARMS", talentSpec = "WARRIOR_ARMS",
    equipped = { MAINHAND = eq("WEAPON_2H", { STR = 18, AGI = 10, WEAPON_DPS = brogWeaponDps }, { weaponType = "MACE_2H" }) } })
  return sham, helm, mace, thorn, brog
end

-- Brog's worn two-hander has 44 weapon DPS: the mace is +9.0% for him, and
-- -3.9% for the Enhancement shaman.
function TestRealR53:test_enh_helm_then_slightly_worse_mace()
  local d = H.data()
  local sham, helm, mace, thorn, brog = enhSetup(44)
  lu.assertEquals(H.keys(NS.Reputation.FitSpecs(sham, helm, d)), { "SHAMAN_ENHANCEMENT" })
  lu.assertEquals(H.keys(NS.Reputation.FitSpecs(sham, mace, d)), {})
  local run = NS.Reputation.NewRun()
  for _, need in ipairs({ { helm, { sham, thorn } }, { mace, { sham, brog } } }) do
    local it, players = need[1], need[2]
    local v = NS.Rank.Evaluate(it, players, d)
    lu.assertFalse(NS.Reputation.IsExempt(sham.guid, v), it.name)
    lu.assertNil(NS.Reputation.EvaluateRoll(run, sham, true, it, players, v, d, H.CTX), it.name)
    if it == mace then
      -- the warrior's gain is real but not a big upgrade, so rule 1 stays out
      lu.assertEquals(#v.bySpec, 1)
      lu.assertEquals(v.bySpec[1].player.name, "Brog")
      local gain = v.bySpec[1].gainPct
      lu.assertTrue(gain > 5 and gain < 15, gain)
      lu.assertAlmostEquals(gain, 8.98, 0.1)
      lu.assertTrue(gain < NS.Defaults.bigUpgradePct)
      lu.assertNil(NS.Reputation.EvaluateBiggerUpgrade(sham, true, v, d, H.CTX))
    end
  end
  lu.assertEquals(#run.sets[sham.guid], 1)
end

-- The same shaman and mace with the original worn warrior mace (30 weapon
-- DPS): Arms weighs weapon damage (6.64 a point), so the mace is +54% for
-- Brog against -3.9% for Grok and is recorded as a bigger upgrade.
function TestRealR53:test_enh_mace_is_a_bigger_upgrade_for_the_arms_warrior()
  local d = H.data()
  local sham, _, mace, _, brog = enhSetup(30)
  local o1, _, v = judge(sham, { sham, brog }, mace)
  lu.assertEquals(v.bySpec[1].player.name, "Brog")
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 54.24, 0.1)
  lu.assertEquals(o1 and o1.type, "BIGGER_UPGRADE")
  lu.assertEquals(o1.best.name, "Brog")
  lu.assertAlmostEquals(o1.best.gainPct, 54.24, 0.1)
  lu.assertAlmostEquals(o1.rollerGain, -3.87, 0.1)
  local o = NS.Reputation.EvaluateRoll(NS.Reputation.NewRun(), sham, true, mace, { sham, brog }, v, d, H.CTX)
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
end
