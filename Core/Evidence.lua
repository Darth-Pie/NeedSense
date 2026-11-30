local _, ns = ...

-- Off-spec evidence (design 5.4). Pure Lua; thresholds come from
-- ns.Defaults, read at call time.
local Evidence = {}
ns.Evidence = Evidence

-- True when something backs `specId` for `player`:
-- * it is the player's loot spec (defaulted, set, or declared with !ns);
-- * it is the spec their talents show now (player.talentSpec);
-- * or their gear is invested in it: at least buildMinItems equipped items
--   that qualify as build evidence (the same rule as ns.Build.Detect:
--   quality >= buildMinQuality, reqLevel >= level - buildLevelWindow) have a
--   SPEC fit (ns.Fit.StatFit under the spec's consensus profile) of at least
--   minStatFit. Spec fit on purpose: the evidence must tell the specs of one
--   class apart. An item with no fit (no budgeted stats) is no evidence.
-- Tolerance favours the player.
function Evidence.Supports(player, specId, data)
  if specId == nil then return false end
  if specId == player.lootSpec or specId == player.talentSpec then return true end
  local spec = data.Specs[specId]
  if not spec then return false end
  local D = ns.Defaults
  local profile = ns.Build.Profile(specId, nil, data)
  local minReq = (player.level or 0) - D.buildLevelWindow
  local count = 0
  for _, item in pairs(player.equipped or {}) do
    if (item.quality or 0) >= D.buildMinQuality and (item.reqLevel or 0) >= minReq then
      local fit = ns.Fit.StatFit(item.stats, profile, data)
      if fit ~= nil and fit >= D.minStatFit - D.tolerance then count = count + 1 end
    end
  end
  return count >= D.buildMinItems
end
