-- Hand-written data and builders shared by core tests. Never mutate F.data in
-- place; use F.clone(F.data) and tweak the copy.
local F = {}

function F.clone(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[F.clone(k)] = F.clone(v) end
  return c
end

local function merge(defaults, overrides)
  for k, v in pairs(overrides or {}) do defaults[k] = v end
  return defaults
end

function F.item(overrides)
  return merge({
    name = "Test Item", link = "[Test Item]", slot = "HEAD",
    armorType = nil, weaponType = nil, stats = {}, quality = 3,
    reqLevel = 60, classes = nil, bop = true, unscoredEffect = false,
  }, overrides)
end

function F.player(overrides)
  return merge({
    guid = "Player-1", name = "Tester", class = "MAGE", level = 60,
    inspected = true, lootSpec = "MAGE_FROST", lootSpecSource = "talents",
    -- Task 19: the spec the client reports right now (in game, from the
    -- specialization ID). Unknown by default.
    talentSpec = nil,
    roleUnclear = false, candidateSpecs = {}, equipped = {},
  }, overrides)
end

local Stats = {
  STR = { name = "Strength", budget = 1 }, AGI = { name = "Agility", budget = 1 },
  STA = { name = "Stamina", budget = 1 }, INT = { name = "Intellect", budget = 1 },
  SPI = { name = "Spirit", budget = 1 },
  AP = { name = "Attack Power", budget = 0.5 }, RAP = { name = "Ranged Attack Power", budget = 0.5 },
  CRIT = { name = "Crit", budget = 14 }, HIT = { name = "Hit", budget = 14 },
  SPELL_HIT = { name = "Spell Hit", budget = 14 }, SPELL_CRIT = { name = "Spell Crit", budget = 14 },
  SPELL_DAMAGE = { name = "Spell Damage", budget = 1 },
  HEALING = { name = "Healing", budget = 0.5 },
  MP5 = { name = "MP5", budget = 2.5 },
  DEFENSE = { name = "Defense", budget = 1 },
  WEAPON_DPS = { name = "Weapon DPS", budget = 1 },
  RANGED_DPS = { name = "Ranged DPS", budget = 1 },
  -- Base armor has a budget in the generated data too; stat fit must skip it
  -- (design 5.4: intrinsic to the item type, not bought from the budget).
  ARMOR = { name = "Armor", budget = 0.1 },
  ARMOR_BONUS = { name = "Bonus Armor", budget = 0.1 },
  BLOCK = { name = "Block (%)", budget = 14 }, BLOCK_VALUE = { name = "Block Value", budget = 0.5 },
  HASTE = { name = "Haste (%)", budget = 14 },
}

local function set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

local CASTER_WEAPONS = { "STAFF", "DAGGER", "SWORD_1H", "WAND" }

local Classes = {
  MAGE = { name = "Mage", armor = { CLOTH = 1 }, weapons = set(CASTER_WEAPONS), dualWield = false, shield = false, conversions = {} },
  WARLOCK = { name = "Warlock", armor = { CLOTH = 1 }, weapons = set(CASTER_WEAPONS), dualWield = false, shield = false, conversions = {} },
  PRIEST = { name = "Priest", armor = { CLOTH = 1 }, weapons = set(CASTER_WEAPONS), dualWield = false, shield = false, conversions = {} },
  HUNTER = { name = "Hunter", armor = { CLOTH = 1, LEATHER = 1, MAIL = 40 },
    weapons = set({ "BOW", "GUN", "AXE_1H", "AXE_2H", "SWORD_1H", "SWORD_2H", "POLEARM", "STAFF", "DAGGER" }),
    dualWield = true, shield = false, conversions = {} },
  SHAMAN = { name = "Shaman", armor = { CLOTH = 1, LEATHER = 1, MAIL = 40 },
    weapons = set({ "MACE_1H", "MACE_2H", "AXE_1H", "AXE_2H", "STAFF", "DAGGER" }),
    dualWield = false, shield = true, conversions = {} },
  DRUID = { name = "Druid", armor = { CLOTH = 1, LEATHER = 1 },
    weapons = set({ "STAFF", "MACE_1H", "MACE_2H", "DAGGER" }),
    dualWield = false, shield = false, conversions = {} },
  PALADIN = { name = "Paladin", armor = { CLOTH = 1, LEATHER = 1, MAIL = 1, PLATE = 40 },
    weapons = set({ "MACE_1H", "MACE_2H", "SWORD_1H", "SWORD_2H", "AXE_1H", "AXE_2H", "POLEARM" }),
    dualWield = false, shield = true, conversions = {} },
  ROGUE = { name = "Rogue", armor = { CLOTH = 1, LEATHER = 1 },
    weapons = set({ "DAGGER", "SWORD_1H", "MACE_1H", "BOW", "THROWN" }),
    dualWield = true, shield = false, conversions = {} },
  WARRIOR = { name = "Warrior", armor = { CLOTH = 1, LEATHER = 1, MAIL = 1, PLATE = 40 },
    weapons = set({ "SWORD_1H", "SWORD_2H", "AXE_1H", "AXE_2H", "MACE_1H", "MACE_2H", "POLEARM", "DAGGER" }),
    dualWield = true, shield = true, conversions = {} },
}

-- Per-point weights from per-budget scores, as the generator makes them.
local function weightsOf(scores)
  local weights = {}
  for stat, score in pairs(scores) do weights[stat] = score * Stats[stat].budget end
  return weights
end

local SOURCE_NAMES = { "Guide A", "Guide B", "Guide C" }
local DISPUTE_SPREAD = 0.2

-- A spec with explicit per-source score tables (`sourceScores`).
local Specs = {}
local function specWithSources(id, class, name, short, role, tree, aliases, scores, sourceScores)
  local sourceWeights, names = {}, {}
  for i, s in ipairs(sourceScores) do
    names[i] = SOURCE_NAMES[i]
    sourceWeights[i] = { name = SOURCE_NAMES[i], weights = weightsOf(s) }
  end
  Specs[id] = {
    class = class, name = name, short = short, role = role, tree = tree,
    aliases = aliases, scores = scores, weights = weightsOf(scores), caps = {},
    agreement = "high", sources = names, standins = 0, sourceWeights = sourceWeights,
  }
end

-- Most fixture specs have `nSources` (2 or 3) sources (design 5.5). They agree
-- on every stat except one secondary `disputed` stat: Guide A rates it
-- DISPUTE_SPREAD above the consensus score, Guide B the same amount below,
-- and Guide C (when present) matches the consensus. So the consensus is their
-- average, items without the disputed stat get the same gain under every
-- source, and items carrying it show a gain range.
local function spec(id, class, name, short, role, tree, aliases, scores, disputed, nSources)
  local sourceScores = {}
  for i = 1, nSources do
    local s = {}
    for stat, score in pairs(scores) do s[stat] = score end
    if i == 1 then s[disputed] = scores[disputed] + DISPUTE_SPREAD end
    if i == 2 then s[disputed] = scores[disputed] - DISPUTE_SPREAD end
    sourceScores[i] = s
  end
  specWithSources(id, class, name, short, role, tree, aliases, scores, sourceScores)
end

spec("MAGE_FROST", "MAGE", "Frost", "Frost", "DPS", 3, { "frost" },
  { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.5, INT = 0.3 }, "SPELL_CRIT", 3)
spec("WARLOCK_AFFLICTION", "WARLOCK", "Affliction", "Affli", "DPS", 1, { "affliction", "affli", "affl" },
  { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.4, STA = 0.2 }, "SPELL_CRIT", 3)
spec("PRIEST_HOLY", "PRIEST", "Holy", "Holy", "HEALER", 2, { "holy" },
  { HEALING = 1.0, SPELL_DAMAGE = 0.2, MP5 = 0.6, INT = 0.4 }, "MP5", 2)
-- R40 (rule 2): the priest's other two trees (the generated data has all
-- three). Each spec values stats the others do not, so an item's spec-fit
-- set can be any one or two of them: Shadow alone values SPELL_DAMAGE and
-- SPELL_HIT, Holy alone HEALING (Discipline scores it 0.2, below
-- buildLowScore), Shadow and Discipline SPELL_CRIT, Holy and Discipline MP5,
-- all three INT.
spec("PRIEST_SHADOW", "PRIEST", "Shadow", "Shadow", "DPS", 3, { "shadow", "spriest" },
  { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.5, INT = 0.3 }, "SPELL_CRIT", 2)
spec("PRIEST_DISCIPLINE", "PRIEST", "Discipline", "Disc", "HEALER", 1, { "disc", "discipline" },
  { INT = 0.7, MP5 = 0.8, SPELL_CRIT = 0.4, HEALING = 0.2 }, "MP5", 2)
spec("HUNTER_MARKSMANSHIP", "HUNTER", "Marksmanship", "MM", "DPS", 2, { "mm", "marks", "marksmanship" },
  { AGI = 0.6, RAP = 0.6, CRIT = 0.5, HIT = 0.5 }, "HIT", 2)
spec("SHAMAN_ENHANCEMENT", "SHAMAN", "Enhancement", "Enh", "DPS", 2, { "enh", "enhance", "enhancement" },
  { AGI = 0.6, STR = 0.5, AP = 0.5, CRIT = 0.5, HIT = 0.5 }, "HIT", 2)
spec("SHAMAN_RESTORATION", "SHAMAN", "Restoration", "Resto", "HEALER", 3, { "resto", "restoration" },
  { HEALING = 1.0, MP5 = 0.6, INT = 0.4, SPELL_CRIT = 0.3 }, "SPELL_CRIT", 2)
spec("DRUID_FERAL_TANK", "DRUID", "Feral (Bear)", "Bear", "TANK", 2, { "bear", "tank" },
  { STA = 0.6, AGI = 0.5, STR = 0.3, DEFENSE = 0.5 }, "DEFENSE", 2)
spec("DRUID_FERAL_DPS", "DRUID", "Feral (Cat)", "Cat", "DPS", 2, { "cat", "feral" },
  { AGI = 0.6, STR = 0.6, AP = 0.5, CRIT = 0.5, HIT = 0.5 }, "HIT", 2)
spec("ROGUE_COMBAT", "ROGUE", "Combat", "Combat", "DPS", 2, { "combat" },
  { AGI = 0.6, STR = 0.4, AP = 0.5, CRIT = 0.5, HIT = 0.5, WEAPON_DPS = 0.8 }, "HIT", 3)
-- Task 18: a class that values stamina and armor (the stat-fit examples).
spec("WARRIOR_PROTECTION", "WARRIOR", "Protection", "Prot", "TANK", 3, { "prot", "protection" },
  { STA = 1.0, DEFENSE = 0.8, STR = 0.5, AGI = 0.4, ARMOR = 0.5, ARMOR_BONUS = 0.5 }, "DEFENSE", 2)
spec("WARRIOR_FURY", "WARRIOR", "Fury", "Fury", "DPS", 2, { "fury" },
  { STR = 1.0, AGI = 0.6, CRIT = 0.6, HIT = 0.6, AP = 0.5 }, "CRIT", 2)

-- R38 fixture gap: a tank spec that, like the generated data, weighs no
-- BLOCK, BLOCK_VALUE or ARMOR_BONUS in its consensus or any source (and no
-- other paladin spec does either).
spec("PALADIN_PROTECTION", "PALADIN", "Protection", "Prot", "TANK", 2, { "prot", "protection" },
  { STA = 0.8, DEFENSE = 0.7, STR = 0.3, AGI = 0.2, ARMOR = 0.4 }, "DEFENSE", 2)

-- R30: a consensus that is NOT the sources' mean, like the generator's
-- game-math floor (applied after averaging). The sources' mean is STR 0.75,
-- AGI 0.5; the floor raises STR to 1.0. The consensus STR:AGI ratio (2) lies
-- outside both sources' (1.43 and 1.59), so for an STR-vs-AGI swap the
-- consensus gain falls OUTSIDE [gainLow, gainHigh].
specWithSources("PALADIN_RETRIBUTION", "PALADIN", "Retribution", "Ret", "DPS", 3, { "ret", "retribution" },
  { STR = 1.0, AGI = 0.5, CRIT = 0.5, HIT = 0.5 },
  { { STR = 0.8, AGI = 0.56, CRIT = 0.5, HIT = 0.5 }, { STR = 0.7, AGI = 0.44, CRIT = 0.5, HIT = 0.5 } })

-- Task 19 (off-spec evidence): the paladin healer. Like the generated data
-- it values spell damage, so a spell-damage item is a real upgrade for a
-- Retribution paladin's Holy off-spec. Unlike the generated data, the
-- fixture Retribution does not value spell damage or INT, so the owner's
-- example is clean. Like the other paladin specs it weighs no BLOCK,
-- BLOCK_VALUE or ARMOR_BONUS.
spec("PALADIN_HOLY", "PALADIN", "Holy", "Holy", "HEALER", 1, { "holy" },
  { HEALING = 1.0, SPELL_DAMAGE = 0.5, INT = 0.6, MP5 = 0.6, SPELL_CRIT = 0.4 }, "MP5", 2)

-- Forever specialization IDs (values are test-only). Every spec gets a
-- specIds list (empty by default, like the generated data before the probe);
-- the two feral specs share 1484 as bear and cat do in game.
for _, sp in pairs(Specs) do sp.specIds = {} end
Specs["SHAMAN_ENHANCEMENT"].specIds = { 263 }
Specs["SHAMAN_RESTORATION"].specIds = { 264 }
Specs["DRUID_FERAL_TANK"].specIds = { 1484 }
Specs["DRUID_FERAL_DPS"].specIds = { 1484 }

-- Pawn Forever's below-60 band: Frost mage levels on INT and haste and rates
-- crit low, where the level-60 band wants spell damage and crit.
Specs["MAGE_FROST"].levelingScores = { SPELL_DAMAGE = 0.2, SPELL_HIT = 0.8, SPELL_CRIT = 0.1, INT = 0.9, HASTE = 0.6 }
Specs["MAGE_FROST"].levelingWeights = weightsOf(Specs["MAGE_FROST"].levelingScores)

F.data = { Stats = Stats, Classes = Classes, Specs = Specs }

-- Replaces a spec's sources in `data` (a clone, never F.data) with one source
-- per score table, weighted like the consensus. Returns data.
function F.setSources(data, specId, scoreTables)
  local list = {}
  for i, scores in ipairs(scoreTables) do
    list[i] = { name = "Source " .. i, weights = weightsOf(scores) }
  end
  data.Specs[specId].sourceWeights = list
  return data
end

-- Leaves each listed spec in `data` (a clone) with one source equal to its
-- consensus: the fewer-than-2-sources fallback of design 5.5. Returns data.
function F.singleSource(data, ...)
  for _, id in ipairs({ ... }) do
    data.Specs[id].sourceWeights = { { name = "Only", weights = F.clone(data.Specs[id].weights) } }
  end
  return data
end

return F
