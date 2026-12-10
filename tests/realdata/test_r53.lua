local lu = require("luaunit")
local H = require("realdata.helpers")

-- R53 on the generated data. Pawn Forever weighs melee and ranged weapon
-- damage apart, and so does NeedSense: a melee weapon's DPS line is
-- WEAPON_DPS, a ranged-slot item's (bow, gun, crossbow, thrown, wand)
-- RANGED_DPS. Per DPS point at 60 (Pawn Forever 1.4.2): Arms 7.20, Fury
-- 3.37, Protection 0.77 melee; Beast Mastery and Marksmanship 0.05 melee and
-- 3.29 ranged, Survival 2.47 and 0.20; every Mage, Priest and Warlock spec
-- no melee, and ranged below 60 only: 7, but Discipline 3.72 and Holy 3.98
-- (wands, the owner's choice of upstream's weight; upstream drops it at 60).
-- The unmeasured-weapon guard (a
-- weapon Need by a spec that does not weigh the item's kind of weapon DPS is
-- never recorded) is live for melee weapons in the 13 specs that weigh melee
-- DPS 0 (Balance and Restoration Druid, the Mage, Priest and Warlock specs,
-- Elemental and Restoration Shaman) and for ranged items in every spec but
-- the Hunter, Mage, Priest and Warlock ones. The Frost mage staff test is the
-- guard's real-data check; the warrior, hunter and wand tests pin the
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

-- Fury weighs weapon damage (3.37 per DPS point), so the guard no longer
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

-- The guard on real data: Frost (like every Mage spec) weighs melee weapon
-- DPS 0 in both bands (a staff is a melee weapon; only wands carry the ranged
-- DPS mages weigh), and this staff's only gain for her is weapon DPS (40
-- against her worn 30; its INT and spell damage are lower), so her reading
-- of it is unmeasurable and the Need is never recorded. Judged on its stats
-- alone (the control) the staff is a downgrade and greed for everyone.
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
  lu.assertNil(staff().stats.RANGED_DPS)
  lu.assertNil(roll(mage, { mage }, staff()))
  -- control: judged on its stats alone (no weapon DPS) it is greed for everyone
  local _, o3 = judge(mage, { mage }, staff({ INT = 14, SPELL_DAMAGE = 14 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- A bow with more ranged DPS than the hunter's and the same agility.
-- Marksmanship weighs ranged weapon DPS (3.29 a point), so the bow is a real
-- upgrade (+30%) and the Need is not recorded because it is no greed, not
-- because of the R53 guard.
local function bow(stats)
  return item({ name = "Heartseeker", link = "[Heartseeker]", slot = "RANGED", weaponType = "BOW",
    stats = stats or { AGI = 10, RANGED_DPS = 40 } })
end

local function hunter()
  return player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", talentSpec = "HUNTER_MARKSMANSHIP",
    equipped = { RANGED = eq("RANGED", { AGI = 10, RANGED_DPS = 30 }, { weaponType = "BOW" }) } })
end

function TestRealR53:test_hunter_better_bow_alone()
  local h = hunter()
  lu.assertEquals(NS.Data.Specs.HUNTER_MARKSMANSHIP.weights.RANGED_DPS, 3.29)
  local _, _, v = judge(h, { h }, bow())
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 29.56, 0.05)
  lu.assertNil(roll(h, { h }, bow()))
  -- control: judged on its stats alone it is greed for everyone
  local _, o3 = judge(h, { h }, bow({ AGI = 10 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- A Combat rogue with a weak thrown weapon: the bow is a big upgrade for her
-- on its agility alone (+150%; rogues weigh no ranged DPS). The hunter's own
-- gain is a real upgrade too (+30%), so rule 1 does not record his Need, and
-- the guard does not apply (Marksmanship weighs ranged DPS).
function TestRealR53:test_hunter_bow_with_combat_rogue()
  local h = hunter()
  local rogue = player({ name = "Shiv", class = "ROGUE", lootSpec = "ROGUE_COMBAT", talentSpec = "ROGUE_COMBAT",
    equipped = { RANGED = eq("RANGED", { AGI = 4, RANGED_DPS = 20 }, { weaponType = "THROWN" }) } })
  local players = { h, rogue }
  local o1, o3, v = judge(h, players, bow())
  lu.assertEquals(v.bySpec[1].player.name, "Shiv")
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 150, 0.05)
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
-- -3.7% for the Enhancement shaman.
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
-- DPS): Arms weighs weapon damage (7.20 a point), so the mace is +55% for
-- Brog against -3.7% for Grok and is recorded as a bigger upgrade.
function TestRealR53:test_enh_mace_is_a_bigger_upgrade_for_the_arms_warrior()
  local d = H.data()
  local sham, _, mace, _, brog = enhSetup(30)
  local o1, _, v = judge(sham, { sham, brog }, mace)
  lu.assertEquals(v.bySpec[1].player.name, "Brog")
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 54.64, 0.1)
  lu.assertEquals(o1 and o1.type, "BIGGER_UPGRADE")
  lu.assertEquals(o1.best.name, "Brog")
  lu.assertAlmostEquals(o1.best.gainPct, 54.64, 0.1)
  lu.assertAlmostEquals(o1.rollerGain, -3.67, 0.1)
  local o = NS.Reputation.EvaluateRoll(NS.Reputation.NewRun(), sham, true, mace, { sham, brog }, v, d, H.CTX)
  lu.assertEquals(o and o.type, "BIGGER_UPGRADE")
end

-- Wands use upstream's wand weight (owner's decision, 2026-12-02). Since
-- Pawn Forever 1.4.2 that is 7 a point below 60 and nothing at 60, for every
-- Mage, Priest and Warlock spec: a raid wand is judged by its spell stats.
-- The guard reads both bands, so a caster's wand Need is still recorded at
-- 60. A Frost mage's worn wand: INT 6 + spell damage 7 + ranged DPS 40.
-- Before the melee/ranged split a wand's DPS was WEAPON_DPS, which mages
-- weigh 0, and these Needs were left unrecorded by the guard.
local function wandMage(level)
  return player({ name = "Pyra", class = "MAGE", lootSpec = "MAGE_FROST", talentSpec = "MAGE_FROST", level = level,
    equipped = { RANGED = eq("RANGED", { INT = 6, SPELL_DAMAGE = 7, RANGED_DPS = 40 }, { weaponType = "WAND" }) } })
end

local function wand(stats)
  return item({ name = "Ember Wand", link = "[Ember Wand]", slot = "RANGED", weaponType = "WAND", stats = stats })
end

function TestRealR53:test_frost_mage_wand_dps_counts_below_60_only()
  local d = H.data()
  -- more DPS, weaker stats
  local better = wand({ INT = 5, SPELL_DAMAGE = 5, RANGED_DPS = 45 })
  local levelingWand = { MAGE_ARCANE = 7, MAGE_FIRE = 7, MAGE_FROST = 7, PRIEST_DISCIPLINE = 3.7234,
    PRIEST_HOLY = 3.9773, PRIEST_SHADOW = 7, WARLOCK_AFFLICTION = 7, WARLOCK_DEMONOLOGY = 7, WARLOCK_DESTRUCTION = 7 }
  for id, w in pairs(levelingWand) do
    lu.assertNil(NS.Data.Specs[id].weights.RANGED_DPS, id)
    lu.assertAlmostEquals(NS.Data.Specs[id].levelingWeights.RANGED_DPS, w, 0.0001, id)
    lu.assertFalse(NS.Reputation.UnmeasuredWeapon(better, id, d), id)
  end
  -- at 59 the DPS counts: a real upgrade (+11.0%), so no greed
  local young = wandMage(59)
  local _, o3, v = judge(young, { young }, better)
  lu.assertEquals(v.bySpec[1].player.name, "Pyra")
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 10.98, 0.05)
  lu.assertNil(o3)
  lu.assertNil(roll(young, { young }, better))
  -- at 60 only the stats count: -25.3% for her and nobody else gains, so the
  -- Need is greed
  local mage = wandMage(60)
  local o = roll(mage, { mage }, better)
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
  lu.assertAlmostEquals(o.rollerGain, -25.26, 0.05)
end

-- Review scenario A2 (final review, 2026-12-02): an Arms warrior Needs an
-- agility polearm that is a sidegrade for him (+1.2%) while a Beast Mastery
-- hunter carries a melee stat stick with the same agility. When hunters
-- valued melee DPS at their ranged rate (14 a point) the polearm was "clear"
-- for the hunter at +82.6% and the warrior got a BIGGER_UPGRADE record.
-- Beast Mastery now weighs melee DPS 0.05 (upstream's weight): the hunter's
-- whole gain is the polearm's 26 more DPS x 0.05 over a stat stick worth
-- about 21, +6.1%, a real upgrade but far from a big one, so no record.
function TestRealR53:test_review_a2_arms_polearm_with_bm_hunter_stat_stick()
  local d = H.data()
  local war = player({ name = "Brog3", class = "WARRIOR", lootSpec = "WARRIOR_ARMS", talentSpec = "WARRIOR_ARMS",
    equipped = { MAINHAND = eq("WEAPON_2H", { STR = 22, AGI = 12, WEAPON_DPS = 55 }, { weaponType = "POLEARM" }) } })
  local hunt = player({ name = "Thorn3", class = "HUNTER", lootSpec = "HUNTER_BEAST_MASTERY", talentSpec = "HUNTER_BEAST_MASTERY",
    equipped = { MAINHAND = eq("WEAPON_2H", { AGI = 15, STA = 10, WEAPON_DPS = 30 }, { weaponType = "STAFF" }) } })
  local pole = item({ name = "AgiPolearm", link = "[AgiPolearm]", slot = "WEAPON_2H", weaponType = "POLEARM",
    stats = { STR = 15, AGI = 15, STA = 10, WEAPON_DPS = 56 } })
  lu.assertEquals(NS.Data.Specs.HUNTER_BEAST_MASTERY.weights.WEAPON_DPS, 0.05)
  local o1, o3, v = judge(war, { war, hunt }, pole)
  lu.assertAlmostEquals(NS.Rank.GainRange(war, pole, "WARRIOR_ARMS", nil, d, true).consensus.gainPct, 1.18, 0.05)
  lu.assertEquals(#v.bySpec, 1)
  lu.assertEquals(v.bySpec[1].player.name, "Thorn3")
  lu.assertAlmostEquals(v.bySpec[1].gainPct, 6.08, 0.05)
  lu.assertTrue(v.bySpec[1].gainPct < NS.Defaults.bigUpgradePct)
  lu.assertNil(o1)
  lu.assertNil(o3)
  lu.assertNil(roll(war, { war, hunt }, pole))
end

-- Review scenario B2: a Marksmanship hunter Needs a bow that is +2.3% for
-- him while a Fury warrior's worn bow has the same agility and less DPS.
-- When warriors valued a bow's DPS at their melee rate the bow was "clear"
-- for the warrior at +94.3% and the hunter got a BIGGER_UPGRADE record. Fury
-- weighs no ranged DPS: the bow is +0% for him, nobody has a real upgrade,
-- and the hunter's +2.3% Need is judged by rule 3 like any sub-5% sidegrade
-- (as the Fury off-hand sword above).
function TestRealR53:test_review_b2_mm_bow_with_fury_warrior_bow()
  local d = H.data()
  local h = player({ name = "Ash4", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", talentSpec = "HUNTER_MARKSMANSHIP",
    equipped = { RANGED = eq("RANGED", { AGI = 10, RANGED_DPS = 40 }, { weaponType = "BOW" }) } })
  local w = player({ name = "Grim4", class = "WARRIOR", lootSpec = "WARRIOR_FURY", talentSpec = "WARRIOR_FURY",
    equipped = { RANGED = eq("RANGED", { AGI = 10, RANGED_DPS = 20 }, { weaponType = "BOW" }) } })
  local b = item({ name = "Bow", link = "[Bow]", slot = "RANGED", weaponType = "BOW", stats = { AGI = 10, RANGED_DPS = 41 } })
  lu.assertNil(NS.Data.Specs.WARRIOR_FURY.weights.RANGED_DPS)
  local o1, o3, v = judge(h, { h, w }, b)
  lu.assertAlmostEquals(NS.Rank.GainRange(w, b, "WARRIOR_FURY", nil, d, true).consensus.gainPct, 0, 1e-9)
  lu.assertEquals(#v.bySpec, 0)
  lu.assertEquals(v.outcome, "none")
  lu.assertNil(o1)
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
  lu.assertAlmostEquals(o3.rollerGain, 2.28, 0.05)
  local o = roll(h, { h, w }, b)
  lu.assertEquals(o and o.type, "NEED_ON_GREED")
end
