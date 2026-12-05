local _, ns = ...

-- Pure tooltip parser (no WoW API): turns an item tooltip's left-side text
-- lines into stats and flags. English only; every mapping lives in PATTERNS.
-- R55: negative stat amounts count as 0, a shield's base block is intrinsic
-- and ignored, and any `Equip:` or "+N ..." stat line we can't read marks the
-- item "has an effect not scored" (keeps reputation off it, R18; resistances
-- are read and left out). Thousands separators
-- inside numbers ("2,089 Armor") are dropped before matching.
-- Two sources of wordings: lines seen in the client, and the ones Wowhead's
-- Forever database shows (decimal percentages such as "1.0%", "Dodge" with a
-- capital, green stat lines with no "Equip:"). Both are read.
local TooltipParse = {}
ns.TooltipParse = TooltipParse

-- Each entry: { anchored pattern, stat key or false, sign }.
--   stat = false: recognised and ignored.
--   signed = true: the first capture is "+" or "-", the second the amount.
--   Otherwise the single capture is the amount (decimals allowed).
-- "armor" is resolved per slot by Parse (ARMOR vs ARMOR_BONUS), and so is
-- "dps" (RANGED_DPS vs WEAPON_DPS).
local PATTERNS = {
  { "^([%+%-])(%d+) Strength$", "STR", true },
  { "^([%+%-])(%d+) Agility$", "AGI", true },
  { "^([%+%-])(%d+) Stamina$", "STA", true },
  { "^([%+%-])(%d+) Intellect$", "INT", true },
  { "^([%+%-])(%d+) Spirit$", "SPI", true },
  { "^(%d+) Armor$", "armor" },
  { "^%+(%d+) Armor$", "ARMOR_BONUS" },
  { "^(%d+) Block$", false },
  { "^%+%d+ %a+ Resistance$", false },
  { "^%+%d+ All Resistances$", false },
  { "^%+%d+ to All Resistances$", false },
  { "^Equip: Improves your chance to hit by (%d+%.?%d*)%%%.$", "HIT" },
  { "^Equip: Improves your chance to get a critical strike by (%d+%.?%d*)%%%.$", "CRIT" },
  { "^Equip: Improves your chance to hit with spells by (%d+%.?%d*)%%%.$", "SPELL_HIT" },
  { "^Equip: Improves your chance to get a critical strike with spells by (%d+%.?%d*)%%%.$", "SPELL_CRIT" },
  { "^Equip: Increases your attack speed and casting speed by (%d+%.?%d*)%%%.$", "HASTE" },
  { "^Equip: Increases damage and healing done by magical spells and effects by up to (%d+)%.$", "SPELL_DAMAGE" },
  { "^Equip: Increases healing done by spells and effects by up to (%d+)%.$", "HEALING" },
  { "^Equip: Increases healing done by magical spells and effects by up to (%d+)%.$", "HEALING" },
  { "^Equip: Increases damage done by Fire spells and effects by up to (%d+)%.$", "FIRE_SPELL_DAMAGE" },
  { "^Equip: Increases damage done by Frost spells and effects by up to (%d+)%.$", "FROST_SPELL_DAMAGE" },
  { "^Equip: Increases damage done by Arcane spells and effects by up to (%d+)%.$", "ARCANE_SPELL_DAMAGE" },
  { "^Equip: Increases damage done by Shadow spells and effects by up to (%d+)%.$", "SHADOW_SPELL_DAMAGE" },
  { "^Equip: Increases damage done by Nature spells and effects by up to (%d+)%.$", "NATURE_SPELL_DAMAGE" },
  { "^Equip: Increases damage done by Holy spells and effects by up to (%d+)%.$", "HOLY_SPELL_DAMAGE" },
  { "^Equip: %+(%d+) Attack Power%.$", "AP" },
  { "^Equip: %+(%d+) ranged Attack Power%.$", "RAP" },
  { "^%+(%d+) Ranged Attack Power$", "RAP" },
  { "^Equip: Increased Defense %+(%d+)%.$", "DEFENSE" },
  { "^Equip: Increases your chance to [Dd]odge an attack by (%d+%.?%d*)%%%.$", "DODGE" },
  { "^Equip: Increases your chance to [Pp]arry an attack by (%d+%.?%d*)%%%.$", "PARRY" },
  { "^Equip: Increases your chance to [Bb]lock attacks with a shield by (%d+%.?%d*)%%%.$", "BLOCK" },
  { "^Equip: Increases the block value of your shield by (%d+)%.$", "BLOCK_VALUE" },
  { "^%+(%d+) Block Value$", "BLOCK_VALUE" },
  -- The client capitalises Mana and Health (run 6); Wowhead and vanilla don't.
  { "^Equip: Restores (%d+) [Mm]ana per 5 sec%.$", "MP5" },
  { "^Equip: Restores (%d+) [Hh]ealth per 5 sec%.$", "HP5" },
  { "^Equip: Restores (%d+) [Mm]ana every 5 sec%.$", "MP5" },
  { "^Equip: Restores (%d+) [Hh]ealth every 5 sec%.$", "HP5" },
  { "^Restores %+(%d+) [Mm]ana per 5 sec%.$", "MP5" },
  { "^Restores %+(%d+) [Hh]ealth per 5 sec%.$", "HP5" },
  { "^Equip: Decreases the magical resistances of your spell targets by (%d+)%.$", "SPELL_PENETRATION" },
  { "^Equip: Your spells pierce (%d+) Magical Resistance%.$", "SPELL_PENETRATION" },
  { "^%((%d+%.?%d*) damage per second%)$", "dps" },
}

-- Weapon skill lines: "Equip: Increased <Name> +N." for these names only.
local WEAPON_SKILLS = {
  "Swords", "Two-Handed Swords", "Axes", "Two-Handed Axes", "Maces",
  "Two-Handed Maces", "Daggers", "Fist Weapons", "Bows", "Guns",
  "Crossbows", "Staves", "Polearms", "Thrown",
}
for _, name in ipairs(WEAPON_SKILLS) do
  PATTERNS[#PATTERNS + 1] = { "^Equip: Increased " .. name:gsub("%-", "%%-") .. " %+(%d+)%.$", "WEAPON_SKILL" }
end

-- "Equip: Increases healing done by up to N and damage done by up to M for all
-- magical spells and effects." Spell Power (SPELL_DAMAGE) counts for damage and
-- healing, and every healer weighs it the same as Healing Power (R36), so M is
-- SPELL_DAMAGE and N - M is HEALING: a healer counts N, a damage caster M.
local HEALING_AND_DAMAGE =
  "^Equip: Increases healing done by up to (%d+) and damage done by up to (%d+) for all magical spells and effects%.$"

local function addStat(stats, stat, amount)
  if amount > 0 then stats[stat] = (stats[stat] or 0) + amount end
end

-- Lines that mark an effect NeedSense doesn't score. The last one is a stat
-- line ("+N ...", "-N ...") no pattern above read: marked, never dropped in
-- silence, so an unknown wording shows up under /ns test.
local UNSCORED_PREFIXES = { "^Use:", "^Chance on hit:", "^%(%d+%) Set:", "^Equip:", "^[%+%-]%d" }

local CLASSES_PATTERN = "^Classes: (.+)$"

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Thousands separators out of numbers ("2,089 Armor" -> "2089 Armor"): a comma
-- between a digit and exactly three digits. Repeated for "1,234,567".
local function stripSeparators(s)
  local n
  repeat
    s, n = s:gsub("(%d),(%d%d%d)%f[%D]", "%1%2")
  until n == 0
  return s
end

local function parseClasses(list)
  local classes
  for name in list:gmatch("[^,]+") do
    name = trim(name):lower()
    for token, info in pairs(ns.Data.Classes) do
      if info.name:lower() == name then
        classes = classes or {}
        classes[token] = true
      end
    end
  end
  return classes
end

-- lines: array of left-side tooltip strings.
-- isArmorSlot: true for head, shoulder, back, chest, wrist, hands, waist,
--   legs, feet and shield (the caller decides; base armor there is ARMOR,
--   anywhere else it is a bonus, ARMOR_BONUS).
-- isRangedSlot: true for an item that goes in the ranged slot (bow, gun,
--   crossbow, thrown weapon, wand; the caller decides from the equip
--   location). Its "(N damage per second)" line is RANGED_DPS; any other
--   weapon's is WEAPON_DPS (Pawn Forever weighs them apart).
-- Returns { stats = {[STAT]=number}, unscoredEffect = bool,
--           classes = {[CLASS]=true}|nil, unknown = {string...} }.
function TooltipParse.Parse(lines, isArmorSlot, isRangedSlot)
  local result = { stats = {}, unscoredEffect = false, classes = nil, unknown = {} }
  local stats = result.stats

  for _, line in ipairs(lines or {}) do
    if type(line) == "string" then
      local handled = false
      local text = stripSeparators(line)
      local heal, damage = text:match(HEALING_AND_DAMAGE)
      if heal then
        handled = true
        heal, damage = tonumber(heal), tonumber(damage)
        addStat(stats, "SPELL_DAMAGE", damage)
        addStat(stats, "HEALING", heal - damage)
      end
      for _, p in ipairs(handled and {} or PATTERNS) do
        local a, b = text:match(p[1])
        if a then
          handled = true
          local stat = p[2]
          if stat == "armor" then
            stat = isArmorSlot and "ARMOR" or "ARMOR_BONUS"
          elseif stat == "dps" then
            stat = isRangedSlot and "RANGED_DPS" or "WEAPON_DPS"
          end
          if stat then
            local amount
            if p[3] then
              amount = (a == "-") and 0 or tonumber(b)
            else
              amount = tonumber(a)
            end
            if amount > 0 then
              stats[stat] = (stats[stat] or 0) + amount
            end
          end
          break
        end
      end

      if not handled then
        local list = line:match(CLASSES_PATTERN)
        if list then
          result.classes = parseClasses(list)
        else
          for _, prefix in ipairs(UNSCORED_PREFIXES) do
            if line:find(prefix) then
              result.unscoredEffect = true
              result.unknown[#result.unknown + 1] = line
              break
            end
          end
        end
      end
    end
  end
  return result
end
