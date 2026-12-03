local lu = require("luaunit")

TestTooltipParse = {}

function TestTooltipParse:setUp()
  self.ns = WOW.boot()
end

function TestTooltipParse:parse(lines, armorSlot, rangedSlot)
  return self.ns.TooltipParse.Parse(lines, armorSlot, rangedSlot)
end

function TestTooltipParse:stat(line, key, amount)
  local r = self:parse({ line })
  lu.assertEquals(r.stats[key], amount, line)
  lu.assertFalse(r.unscoredEffect, line)
end

function TestTooltipParse:test_primary_stats()
  self:stat("+8 Strength", "STR", 8)
  self:stat("+9 Agility", "AGI", 9)
  self:stat("+10 Stamina", "STA", 10)
  self:stat("+11 Intellect", "INT", 11)
  self:stat("+12 Spirit", "SPI", 12)
end

function TestTooltipParse:test_hit_crit()
  self:stat("Equip: Improves your chance to hit by 2%.", "HIT", 2)
  self:stat("Equip: Improves your chance to get a critical strike by 1%.", "CRIT", 1)
  self:stat("Equip: Improves your chance to hit with spells by 2%.", "SPELL_HIT", 2)
  self:stat("Equip: Improves your chance to get a critical strike with spells by 1%.", "SPELL_CRIT", 1)
end

function TestTooltipParse:test_spell_power_and_healing()
  self:stat("Equip: Increases damage and healing done by magical spells and effects by up to 8.", "SPELL_DAMAGE", 8)
  self:stat("Equip: Increases healing done by spells and effects by up to 22.", "HEALING", 22)
end

-- Run 3, check 28 (Electrocutioner Lagnut): healing N and damage M in one line.
-- Spell Power (SPELL_DAMAGE) counts for damage and healing, and every healer
-- weighs it the same as Healing Power (R36), so M is SPELL_DAMAGE and N - M is
-- HEALING: a healer counts N, a damage caster M.
function TestTooltipParse:test_healing_and_damage_line()
  local r = self:parse({ "Equip: Increases healing done by up to 9 and damage done by up to 3 for all magical spells and effects." })
  lu.assertEquals(r.stats, { SPELL_DAMAGE = 3, HEALING = 6 })
  lu.assertFalse(r.unscoredEffect)
  lu.assertEquals(r.unknown, {})
  -- equal figures: all of it is Spell Power
  r = self:parse({ "Equip: Increases healing done by up to 5 and damage done by up to 5 for all magical spells and effects." })
  lu.assertEquals(r.stats, { SPELL_DAMAGE = 5 })
end

function TestTooltipParse:test_school_damage()
  for _, school in ipairs({ "Fire", "Frost", "Arcane", "Shadow", "Nature", "Holy" }) do
    self:stat("Equip: Increases damage done by " .. school .. " spells and effects by up to 15.",
      school:upper() .. "_SPELL_DAMAGE", 15)
  end
end

function TestTooltipParse:test_attack_power()
  self:stat("Equip: +14 Attack Power.", "AP", 14)
  self:stat("Equip: +12 ranged Attack Power.", "RAP", 12)
end

function TestTooltipParse:test_defense_and_avoidance()
  self:stat("Equip: Increased Defense +6.", "DEFENSE", 6)
  self:stat("Equip: Increases your chance to dodge an attack by 1%.", "DODGE", 1)
  self:stat("Equip: Increases your chance to parry an attack by 1%.", "PARRY", 1)
  self:stat("Equip: Increases your chance to block attacks with a shield by 2%.", "BLOCK", 2)
  self:stat("Equip: Increases the block value of your shield by 9.", "BLOCK_VALUE", 9)
end

function TestTooltipParse:test_regen_and_penetration()
  self:stat("Equip: Restores 4 mana per 5 sec.", "MP5", 4)
  self:stat("Equip: Restores 3 health per 5 sec.", "HP5", 3)
  self:stat("Equip: Decreases the magical resistances of your spell targets by 10.", "SPELL_PENETRATION", 10)
end

function TestTooltipParse:test_weapon_skill()
  local names = {
    "Swords", "Two-Handed Swords", "Axes", "Two-Handed Axes", "Maces",
    "Two-Handed Maces", "Daggers", "Fist Weapons", "Bows", "Guns",
    "Crossbows", "Staves", "Polearms", "Thrown",
  }
  for _, name in ipairs(names) do
    self:stat("Equip: Increased " .. name .. " +3.", "WEAPON_SKILL", 3)
  end
end

function TestTooltipParse:test_increased_non_weapon_skill_is_unknown()
  local line = "Equip: Increased Fishing +5."
  local r = self:parse({ line })
  lu.assertNil(r.stats.WEAPON_SKILL)
  lu.assertTrue(r.unscoredEffect)
  lu.assertEquals(r.unknown, { line })
end

function TestTooltipParse:test_weapon_dps()
  self:stat("(33.2 damage per second)", "WEAPON_DPS", 33.2)
  self:stat("(40 damage per second)", "WEAPON_DPS", 40)
end

-- An item for the ranged slot (bow, gun, crossbow, thrown, wand: the caller
-- says so) gives its DPS line as RANGED_DPS; any other weapon as WEAPON_DPS.
function TestTooltipParse:test_ranged_slot_dps_is_ranged_dps()
  local r = self:parse({ "(41.5 damage per second)", "+10 Agility" }, false, true)
  lu.assertEquals(r.stats, { RANGED_DPS = 41.5, AGI = 10 })
  r = self:parse({ "(41.5 damage per second)", "+10 Agility" }, false, false)
  lu.assertEquals(r.stats, { WEAPON_DPS = 41.5, AGI = 10 })
end

function TestTooltipParse:test_real_lines_together()
  local r = self:parse({
    "Some Item", "Binds when picked up", "39 - 74 Damage", "Speed 1.70",
    "(33.2 damage per second)", "+8 Strength", "Equip: Increased Defense +6.",
    "Durability 80 / 80", "Requires Level 60",
  })
  lu.assertEquals(r.stats, { WEAPON_DPS = 33.2, STR = 8, DEFENSE = 6 })
  lu.assertFalse(r.unscoredEffect)
  lu.assertEquals(r.unknown, {})
  lu.assertNil(r.classes)
end

function TestTooltipParse:test_armor_slot()
  lu.assertEquals(self:parse({ "120 Armor" }, true).stats, { ARMOR = 120 })
end

function TestTooltipParse:test_ring_armor_is_bonus()
  lu.assertEquals(self:parse({ "30 Armor" }, false).stats, { ARMOR_BONUS = 30 })
  lu.assertEquals(self:parse({ "30 Armor" }).stats, { ARMOR_BONUS = 30 })
end

function TestTooltipParse:test_shield_block_ignored()
  local r = self:parse({ "1500 Armor", "25 Block", "+5 Stamina" }, true)
  lu.assertEquals(r.stats, { ARMOR = 1500, STA = 5 })
  lu.assertFalse(r.unscoredEffect)
end

function TestTooltipParse:test_negative_clamped()
  local r = self:parse({ "-5 Spirit" })
  lu.assertNil(r.stats.SPI)
  lu.assertFalse(r.unscoredEffect)
  r = self:parse({ "-5 Spirit", "+7 Spirit" })
  lu.assertEquals(r.stats.SPI, 7)
end

function TestTooltipParse:test_same_stat_sums()
  local r = self:parse({ "+4 Stamina", "+6 Stamina" })
  lu.assertEquals(r.stats.STA, 10)
end

function TestTooltipParse:test_unknown_equip_marks_unscored()
  local line = "Equip: Slow Fall."
  local r = self:parse({ line, "+3 Agility" })
  lu.assertTrue(r.unscoredEffect)
  lu.assertEquals(r.unknown, { line })
  lu.assertEquals(r.stats, { AGI = 3 })
end

function TestTooltipParse:test_near_miss_equip_is_unscored()
  -- Missing trailing period: exact match required.
  local r = self:parse({ "Equip: +14 Attack Power" })
  lu.assertTrue(r.unscoredEffect)
  lu.assertNil(r.stats.AP)
end

function TestTooltipParse:test_use_and_chance_on_hit_unscored()
  local r = self:parse({ "Use: Restores 100 health.", "Chance on hit: Slows target." })
  lu.assertTrue(r.unscoredEffect)
  lu.assertEquals(#r.unknown, 2)
end

function TestTooltipParse:test_set_line_marks_unscored()
  local r = self:parse({ "(2) Set: +10 Stamina." })
  lu.assertTrue(r.unscoredEffect)
  lu.assertEquals(r.unknown, { "(2) Set: +10 Stamina." })
  lu.assertEquals(r.stats, {})
end

function TestTooltipParse:test_classes_line()
  local r = self:parse({ "Classes: Druid, hunter" })
  lu.assertEquals(r.classes, { DRUID = true, HUNTER = true })
  lu.assertFalse(r.unscoredEffect)
end

function TestTooltipParse:test_classes_unknown_names_ignored()
  lu.assertEquals(self:parse({ "Classes: Mage, Bard" }).classes, { MAGE = true })
  lu.assertNil(self:parse({ "Classes: Bard" }).classes)
end

-- D1: the vanilla "every 5 sec." wording, beside "per 5 sec.".
function TestTooltipParse:test_every_5_sec_regen()
  self:stat("Equip: Restores 6 health every 5 sec.", "HP5", 6)
  self:stat("Equip: Restores 4 mana every 5 sec.", "MP5", 4)
  self:stat("Equip: Restores 3 mana per 5 sec.", "MP5", 3)
  self:stat("Equip: Restores 2 health per 5 sec.", "HP5", 2)
end

-- D2: thousands separators.
function TestTooltipParse:test_comma_numbers()
  local r = self:parse({ "2,089 Armor" }, true)
  lu.assertEquals(r.stats.ARMOR, 2089)
  lu.assertEquals(r.unknown, {})
  self:stat("+1,200 Stamina", "STA", 1200)
  self:stat("Equip: +1,050 Attack Power.", "AP", 1050)
  self:stat("Equip: Restores 1,234,567 mana every 5 sec.", "MP5", 1234567)
  -- not a separator: left alone (and so not read)
  r = self:parse({ "12,34 Armor" }, true)
  lu.assertNil(r.stats.ARMOR)
end
