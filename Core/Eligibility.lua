local _, ns = ...

local Eligibility = {}
ns.Eligibility = Eligibility

local RANK = { CLOTH = 1, LEATHER = 2, MAIL = 3, PLATE = 4 }

-- Highest armor type (CLOTH < LEATHER < MAIL < PLATE) the class can wear at `level`.
function Eligibility.PrimaryArmor(class, level, data)
  local c = data.Classes[class]
  if not c then return nil end
  local best, bestRank = nil, 0
  for armorType, minLevel in pairs(c.armor) do
    local r = RANK[armorType]
    if r and minLevel <= level and r > bestRank then best, bestRank = armorType, r end
  end
  return best
end

function Eligibility.CanUse(player, item, data)
  local c = data.Classes[player.class]
  if not c then return false end
  if item.classes and not item.classes[player.class] then return false end
  if item.armorType then
    local minLevel = c.armor[item.armorType]
    if not minLevel or player.level < minLevel then return false end
  end
  -- R46: an off-hand-only weapon needs dual wield, whatever its type.
  if item.slot == "WEAPON_OH" and not c.dualWield then return false end
  if item.slot == "SHIELD" then
    if not c.shield then return false end
  elseif item.weaponType then
    if not (c.weapons and c.weapons[item.weaponType]) then return false end
  end
  return true
end

-- 1 = item's armor type is the class's primary (or not armor); 2 = lower tier.
-- R59: a piece of a class set that names no class on its tooltip
-- (item.setClass, a Dungeon Set piece) is tier 2 for every other class: its
-- own class comes first, and the others can still use it.
function Eligibility.Tier(player, item, data)
  if item.setClass and item.setClass ~= player.class then return 2 end
  if not item.armorType then return 1 end
  local primary = Eligibility.PrimaryArmor(player.class, player.level, data)
  if primary and item.armorType == primary then return 1 end
  return 2
end
