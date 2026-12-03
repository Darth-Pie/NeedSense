local _, ns = ...

local Gain = {}
ns.Gain = Gain

local SAME_SLOT = {
  HEAD = "HEAD", NECK = "NECK", SHOULDER = "SHOULDER", BACK = "BACK", CHEST = "CHEST",
  WRIST = "WRIST", HANDS = "HANDS", WAIST = "WAIST", LEGS = "LEGS", FEET = "FEET",
  RANGED = "RANGED",
}

local function isTwoHander(item) return item ~= nil and item.slot == "WEAPON_2H" end

local function isOffhandWeapon(item)
  return item ~= nil and (item.slot == "WEAPON_1H" or item.slot == "WEAPON_OH")
end

-- Sum of stats over all equipped items except those in the excluded slots.
local function gearTotals(equipped, excluded)
  local totals = {}
  for equip, item in pairs(equipped) do
    if not excluded[equip] and item.stats then
      for stat, amount in pairs(item.stats) do
        totals[stat] = (totals[stat] or 0) + amount
      end
    end
  end
  return totals
end

local function toSet(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- An option is a list of EQUIP slots replaced together. Returns its summed
-- value, joined names, and whether anything is equipped there.
local function evalOption(equipped, option, profile)
  local totals = gearTotals(equipped, toSet(option))
  local value, names = 0, {}
  for _, equip in ipairs(option) do
    local item = equipped[equip]
    if item then
      value = value + ns.Value.ItemValue(item.stats, profile, totals)
      names[#names + 1] = item.name
    end
  end
  return { value = value, names = names, totals = totals, empty = #names == 0 }
end

function Gain.Compute(player, item, profile, data)
  local equipped = player.equipped or {}
  local slot = item.slot
  local options -- candidate replaced-slot lists; the lowest-value one is used
  local requireAll = false -- an empty slot in any option means "empty slot"

  if SAME_SLOT[slot] then
    options = { { SAME_SLOT[slot] } }
  elseif slot == "FINGER" then
    options, requireAll = { { "FINGER1" }, { "FINGER2" } }, true
  elseif slot == "TRINKET" then
    options, requireAll = { { "TRINKET1" }, { "TRINKET2" } }, true
  elseif slot == "WEAPON_MH" then
    options = { { "MAINHAND" } }
  elseif slot == "WEAPON_1H" then
    local classes = data and data.Classes
    local class = classes and classes[player.class]
    local dual = class and class.dualWield or false
    if isTwoHander(equipped.MAINHAND) or not dual then
      options = { { "MAINHAND" } }
    else
      options, requireAll = { { "MAINHAND" }, { "OFFHAND" } }, true
    end
  elseif slot == "WEAPON_OH" or slot == "SHIELD" or slot == "HOLDABLE" then
    if isTwoHander(equipped.MAINHAND) then
      return { gainPct = nil, emptySlot = false, replacedName = nil, incomparable = "TWO_HANDER" }
    end
    options = { { "OFFHAND" } }
  elseif slot == "WEAPON_2H" then
    options = { { "MAINHAND", "OFFHAND" } }
  else
    return { gainPct = nil, emptySlot = false, replacedName = nil, incomparable = "UNKNOWN_SLOT" }
  end

  local evals = {}
  for i, option in ipairs(options) do evals[i] = evalOption(equipped, option, profile) end

  -- Dual-wield: a non-weapon OFFHAND item (e.g. shield) is not a candidate.
  if slot == "WEAPON_1H" and #options == 2 and equipped.OFFHAND and not isOffhandWeapon(equipped.OFFHAND) then
    evals[2] = nil
    requireAll = false
  end

  local chosen
  for i = 1, #options do
    local e = evals[i]
    if not e then
      -- dropped candidate
    elseif e.empty then
      if requireAll then return { gainPct = nil, emptySlot = true, replacedName = nil } end
    elseif not chosen or e.value < chosen.value then
      chosen = e
    end
  end
  if not chosen then
    return { gainPct = nil, emptySlot = true, replacedName = nil }
  end

  local newValue = ns.Value.ItemValue(item.stats, profile, chosen.totals)
  if chosen.value == 0 then
    -- Worthless current item: an upgrade if the new one is worth anything.
    if newValue > 0 then
      return { gainPct = nil, emptySlot = true, replacedName = table.concat(chosen.names, " + "),
        zeroCurrent = true }
    end
    -- R49: worthlessCurrent marks a worn item worth 0 here (the slot holds
    -- nothing of value, though the new item adds nothing under this profile).
    return { gainPct = 0, emptySlot = false, replacedName = table.concat(chosen.names, " + "),
      worthlessCurrent = true }
  end
  return {
    gainPct = (newValue - chosen.value) / chosen.value * 100,
    emptySlot = false,
    replacedName = table.concat(chosen.names, " + "),
  }
end
