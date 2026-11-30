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
  ROGUE = { name = "Rogue", armor = { CLOTH = 1, LEATHER = 1 },
    weapons = set({ "DAGGER", "SWORD_1H", "MACE_1H", "BOW", "THROWN" }),
    dualWield = true, shield = false, conversions = {} },
}

local Specs = {}
local function spec(id, class, name, short, role, tree, aliases, scores)
  local weights = {}
  for stat, score in pairs(scores) do weights[stat] = score * Stats[stat].budget end
  Specs[id] = {
    class = class, name = name, short = short, role = role, tree = tree,
    aliases = aliases, scores = scores, weights = weights, caps = {},
    agreement = "high", sources = { "Fixture" }, standins = 0,
  }
end

spec("MAGE_FROST", "MAGE", "Frost", "Frost", "DPS", 3, { "frost" },
  { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.5, INT = 0.3 })
spec("WARLOCK_AFFLICTION", "WARLOCK", "Affliction", "Affli", "DPS", 1, { "affliction", "affli", "affl" },
  { SPELL_DAMAGE = 1.0, SPELL_HIT = 0.8, SPELL_CRIT = 0.4, STA = 0.2 })
spec("PRIEST_HOLY", "PRIEST", "Holy", "Holy", "HEALER", 2, { "holy" },
  { HEALING = 1.0, SPELL_DAMAGE = 0.2, MP5 = 0.6, INT = 0.4 })
spec("HUNTER_MARKSMANSHIP", "HUNTER", "Marksmanship", "MM", "DPS", 2, { "mm", "marks", "marksmanship" },
  { AGI = 0.6, RAP = 0.6, CRIT = 0.5, HIT = 0.5 })
spec("SHAMAN_ENHANCEMENT", "SHAMAN", "Enhancement", "Enh", "DPS", 2, { "enh", "enhance", "enhancement" },
  { AGI = 0.6, STR = 0.5, AP = 0.5, CRIT = 0.5, HIT = 0.5 })
spec("SHAMAN_RESTORATION", "SHAMAN", "Restoration", "Resto", "HEALER", 3, { "resto", "restoration" },
  { HEALING = 1.0, MP5 = 0.6, INT = 0.4, SPELL_CRIT = 0.3 })
spec("DRUID_FERAL_TANK", "DRUID", "Feral (Bear)", "Bear", "TANK", 2, { "bear", "tank" },
  { STA = 0.6, AGI = 0.5, STR = 0.3, DEFENSE = 0.5 })
spec("DRUID_FERAL_DPS", "DRUID", "Feral (Cat)", "Cat", "DPS", 2, { "cat", "feral" },
  { AGI = 0.6, STR = 0.6, AP = 0.5, CRIT = 0.5, HIT = 0.5 })
spec("ROGUE_COMBAT", "ROGUE", "Combat", "Combat", "DPS", 2, { "combat" },
  { AGI = 0.6, STR = 0.4, AP = 0.5, CRIT = 0.5, HIT = 0.5, WEAPON_DPS = 0.8 })

F.data = { Stats = Stats, Classes = Classes, Specs = Specs }

return F
