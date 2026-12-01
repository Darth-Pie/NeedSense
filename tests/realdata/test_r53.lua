local lu = require("luaunit")
local H = require("realdata.helpers")

-- R53 on the generated data: no Warrior or Hunter guide weighs weapon DPS
-- (only the Rogue, Feral and Enhancement guides do), so a weapon Need by a
-- Fury warrior or a hunter is unmeasurable and never recorded.
TestRealR53 = {}

local item, eq, player, judge = H.item, H.eq, H.player, H.judge

-- R52's entry point for one Need, on a fresh run.
local function roll(roller, players, it)
  local d = H.data()
  return NS.Reputation.EvaluateRoll(NS.Reputation.NewRun(), roller, true, it, players,
    NS.Rank.Evaluate(it, players, d), d, H.CTX)
end

-- The R46 regression's off-hand sword and Fury warrior: the sword is worse
-- than his worn off-hand under every Fury guide.
local function fang(stats)
  return item({ name = "Fang of the Pit", link = "[Fang of the Pit]", slot = "WEAPON_OH", weaponType = "SWORD_1H",
    stats = stats or { STR = 12, AGI = 6, WEAPON_DPS = 42 } })
end

local function fury()
  return player({ name = "Thrak", class = "WARRIOR", lootSpec = "WARRIOR_FURY", talentSpec = "WARRIOR_FURY", equipped = {
    MAINHAND = eq("WEAPON_1H", { STR = 9, CRIT = 1, WEAPON_DPS = 45 }, { weaponType = "SWORD_1H" }),
    OFFHAND = eq("WEAPON_1H", { STR = 13, AGI = 6, WEAPON_DPS = 41 }, { weaponType = "SWORD_1H" }) } })
end

function TestRealR53:test_fury_offhand_sword_alone()
  local war = fury()
  lu.assertNil(roll(war, { war }, fang()))
  -- control: judged on its stats alone (no weapon DPS) it is greed for everyone
  local _, o3 = judge(war, { war }, fang({ STR = 12, AGI = 6 }))
  lu.assertEquals(o3 and o3.type, "NEED_ON_GREED")
end

-- A bow with more weapon DPS than the hunter's and the same agility: 0%
-- under every hunter guide, which do not weigh weapon DPS.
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

-- A Combat rogue with a weak thrown weapon: the bow is a big upgrade under
-- every Combat guide (its agility alone is), and the hunter reads it as 0%.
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

-- R56 regression: an Enhancement shaman (the only shaman spec whose guides
-- weigh weapon DPS) Needs an Enhancement helm, then a two-hand mace slightly
-- worse for Enhancement (weapon DPS 48 against his 50). Elemental and
-- Restoration cannot measure the mace; R53's inclusive set made it
-- {ELE, RESTO}, a false "two specs". A hunter keeps the helm Need
-- non-exempt, an Arms warrior (+7.8%, no big upgrade) the mace Need.
function TestRealR53:test_enh_helm_then_slightly_worse_mace()
  local d = H.data()
  local sham = player({ name = "Grok", class = "SHAMAN", lootSpec = "SHAMAN_ENHANCEMENT", talentSpec = "SHAMAN_ENHANCEMENT",
    equipped = { HEAD = eq("HEAD", { AGI = 5, STR = 5 }, { armorType = "MAIL" }),
      MAINHAND = eq("WEAPON_2H", { STR = 20, AGI = 10, WEAPON_DPS = 50 }, { weaponType = "MACE_2H" }) } })
  local helm = item({ name = "Stormhelm", link = "[Stormhelm]", slot = "HEAD", armorType = "MAIL", stats = { AGI = 20, STR = 20 } })
  local mace = item({ name = "Earthshaker", link = "[Earthshaker]", slot = "WEAPON_2H", weaponType = "MACE_2H",
    stats = { STR = 20, AGI = 10, WEAPON_DPS = 48 } })
  local thorn = player({ name = "Thorn", class = "HUNTER", lootSpec = "HUNTER_MARKSMANSHIP", talentSpec = "HUNTER_MARKSMANSHIP",
    equipped = { HEAD = eq("HEAD", { AGI = 5 }, { armorType = "MAIL" }) } })
  local brog = player({ name = "Brog", class = "WARRIOR", lootSpec = "WARRIOR_ARMS", talentSpec = "WARRIOR_ARMS",
    equipped = { MAINHAND = eq("WEAPON_2H", { STR = 18, AGI = 10, WEAPON_DPS = 30 }, { weaponType = "MACE_2H" }) } })
  lu.assertEquals(H.keys(NS.Reputation.FitSpecs(sham, helm, d)), { "SHAMAN_ENHANCEMENT" })
  lu.assertEquals(H.keys(NS.Reputation.FitSpecs(sham, mace, d)), {})
  local run = NS.Reputation.NewRun()
  for _, need in ipairs({ { helm, { sham, thorn } }, { mace, { sham, brog } } }) do
    local it, players = need[1], need[2]
    local v = NS.Rank.Evaluate(it, players, d)
    lu.assertFalse(NS.Reputation.IsExempt(sham.guid, v), it.name)
    lu.assertNil(NS.Reputation.EvaluateRoll(run, sham, true, it, players, v, d, H.CTX), it.name)
  end
  lu.assertEquals(#run.sets[sham.guid], 1)
end
