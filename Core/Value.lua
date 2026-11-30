local _, ns = ...

local Value = {}
ns.Value = Value

-- Weighted stat sum. A capped stat only credits points below the cap, given
-- the amount already provided by the rest of the player's gear.
function Value.ItemValue(stats, profile, gearTotals)
  if not stats then return 0 end
  local weights = profile.weights or {}
  local caps = profile.caps or {}
  local totals = gearTotals or {}
  local sum = 0
  for stat, amount in pairs(stats) do
    local w = weights[stat]
    if w then
      local credited = amount
      local cap = caps[stat]
      if cap then
        credited = math.max(0, math.min(amount, cap - (totals[stat] or 0)))
      end
      sum = sum + w * credited
    end
  end
  return sum
end
