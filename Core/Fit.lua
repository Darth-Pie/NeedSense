local _, ns = ...

-- Stat fit (design 5.4) and the one "real upgrade" test. Pure Lua; thresholds
-- come from ns.Defaults, read at call time.
local Fit = {}
ns.Fit = Fit

local HUGE = math.huge

-- Intrinsic to the item type, not bought from its stat budget (R34): melee
-- and ranged weapon DPS, base armor.
local INTRINSIC = { WEAPON_DPS = true, RANGED_DPS = true, ARMOR = true }

-- R34 core: the share of the item's stat budget (budget x amount) spent on
-- valued stats, over the counted stats: those with a data.Stats budget,
-- except INTRINSIC ones. R39: stamina is on nearly every item, so it counts
-- only where valued (then for the item); otherwise it is neutral. nil when
-- no positive counted budget is left (no fit check).
local function share(stats, data, isValued)
  local defs = (data and data.Stats) or {}
  local valued, counted = 0, 0
  for stat, amount in pairs(stats or {}) do
    local def = defs[stat]
    if not INTRINSIC[stat] and def and def.budget then
      local ok = isValued(stat, def)
      if ok or stat ~= "STA" then
        local spent = def.budget * amount
        counted = counted + spent
        if ok then valued = valued + spent end
      end
    end
  end
  if counted <= 0 then return nil end
  return valued / counted
end

-- A profile values a stat when its score (weight / budget, uncapped)
-- reaches buildLowScore, the cutoff build detection uses; tolerance favours
-- the item.
local function scoreValued(w, def)
  local D = ns.Defaults
  return w ~= nil and w / def.budget >= D.buildLowScore - D.tolerance
end

-- The same test at the class rule's cutoff (R38): classLowScore.
local function classScoreValued(w, def)
  local D = ns.Defaults
  return w ~= nil and w / def.budget >= D.classLowScore - D.tolerance
end

-- Spec fit (R34, R39) under one profile: what Rank and the advisor use, and
-- what the rules use where a GOOD fit would help accuse (R38).
function Fit.StatFit(stats, profile, data)
  local weights = (profile and profile.weights) or {}
  return share(stats, data, function(stat, def) return scoreValued(weights[stat], def) end)
end

-- R38's class rule: a stat is valued when ANY spec of `class` scores it at
-- least classLowScore (weight / budget) in either band, its consensus or any
-- source, or `weights` (the reading's own profile, e.g. a build boost) does.
-- Stamina keeps its own cutoff, buildLowScore (R39). A stat with no budget
-- keeps "weight above 0". Returns isValued(stat, def).
local function classValuer(class, data, weights)
  local tables = {}
  for _, spec in pairs((data and data.Specs) or {}) do
    if spec.class == class then
      if spec.weights then tables[#tables + 1] = spec.weights end
      if spec.levelingWeights then tables[#tables + 1] = spec.levelingWeights end
      for _, source in ipairs(spec.sourceWeights or {}) do tables[#tables + 1] = source.weights end
    end
  end
  if weights then tables[#tables + 1] = weights end
  return function(stat, def)
    for _, w in ipairs(tables) do
      if stat == "STA" then
        if def and def.budget and scoreValued(w[stat], def) then return true end
      elseif def and def.budget then
        if classScoreValued(w[stat], def) then return true end
      elseif (w[stat] or 0) > 0 then
        return true
      end
    end
    return false
  end
end

-- R38 class fit, for the checks where a POOR fit would help accuse: the
-- class rule above, with the same exclusions as StatFit.
function Fit.ClassFit(stats, class, data, weights)
  return share(stats, data, classValuer(class, data, weights))
end

-- R49: true when the item carries a positive amount of any stat `class`
-- values by the class rule (stamina included where scored, base armor and
-- weapon DPS included: an empty slot gains them too).
function Fit.ClassValuesAny(stats, class, data, weights)
  local defs = (data and data.Stats) or {}
  local isValued = classValuer(class, data, weights)
  for stat, amount in pairs(stats or {}) do
    if amount > 0 and isValued(stat, defs[stat]) then return true end
  end
  return false
end

-- No fit (nothing to judge) passes; tolerance favours the item.
local function fitOk(fit)
  local D = ns.Defaults
  return fit == nil or fit >= D.minStatFit - D.tolerance
end

-- THE real-upgrade test: a gain result (Gain.Compute's, or a Rank entry)
-- that fills an empty slot or reaches realUpgradePct, with an acceptable fit.
-- An incomparable result is never real.
function Fit.IsReal(result, fit)
  local D = ns.Defaults
  if result.incomparable then return false end
  if not (result.emptySlot or (result.gainPct ~= nil and result.gainPct >= D.realUpgradePct - D.tolerance)) then
    return false
  end
  return fitOk(fit)
end

-- R33: a gain result as one fit-adjusted number. With an acceptable fit:
-- math.huge for an empty slot, else gainPct. With a poor fit: 0 for an empty
-- slot, else min(gainPct, 0) (a wrong-stat item gains nothing, a loss stays
-- a loss). nil when incomparable.
function Fit.Adjusted(result, fit)
  if result.incomparable then return nil end
  local ok = fitOk(fit)
  if result.emptySlot then return ok and HUGE or 0 end
  if result.gainPct == nil then return nil end
  if ok then return result.gainPct end
  return math.min(result.gainPct, 0)
end
