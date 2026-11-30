local _, ns = ...

-- Stat fit (design 5.4) and the one "real upgrade" test. Pure Lua; thresholds
-- come from ns.Defaults, read at call time.
local Fit = {}
ns.Fit = Fit

local HUGE = math.huge

-- Not judged (R34): WEAPON_DPS and ARMOR are intrinsic to the item type,
-- not bought from its stat budget; STA is neutral (on nearly every item, it
-- counts neither for nor against).
local NEUTRAL = { WEAPON_DPS = true, ARMOR = true, STA = true }

-- R34: the share of the item's stat budget spent on stats the profile
-- values. budget x amount of the VALUED stats / budget x amount of the
-- COUNTED stats. Counted: stats with a data.Stats budget, except NEUTRAL
-- ones. Valued: the profile's score (weight / budget, uncapped) reaches
-- buildLowScore, the cutoff build detection uses; tolerance favours the
-- item. nil when no positive counted budget is left (no fit check).
function Fit.StatFit(stats, profile, data)
  local D = ns.Defaults
  local weights = (profile and profile.weights) or {}
  local defs = (data and data.Stats) or {}
  local valued, counted = 0, 0
  for stat, amount in pairs(stats or {}) do
    local def = defs[stat]
    if not NEUTRAL[stat] and def and def.budget then
      local spent = def.budget * amount
      counted = counted + spent
      local w = weights[stat]
      if w and w / def.budget >= D.buildLowScore - D.tolerance then valued = valued + spent end
    end
  end
  if counted <= 0 then return nil end
  return valued / counted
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
