local _, ns = ...

-- Off-spec evidence (design 5.4). Pure Lua; thresholds come from
-- ns.Defaults, read at call time.
local Evidence = {}
ns.Evidence = Evidence

-- R58: Forever words hit and crit one way on melee and caster gear, and a
-- spell spec values that plain line (generated data: HIT = SPELL_HIT,
-- CRIT = SPELL_CRIT). A line every kind of gear carries cannot tell a class's
-- specs apart, so under a profile that weighs the spell key the plain line is
-- left out of the item: it neither counts for the spec nor against it. Melee
-- crit gear is no evidence of Holy; healing gear with a crit line still is.
local SHARED = { SPELL_HIT = "HIT", SPELL_CRIT = "CRIT" }
local function withoutShared(stats, weights)
  local out
  for spell, plain in pairs(SHARED) do
    if weights[spell] ~= nil and stats[plain] ~= nil then
      if not out then
        out = {}
        for k, v in pairs(stats) do out[k] = v end
      end
      out[plain] = nil
    end
  end
  return out or stats
end

-- R43: an item is built for the spec when its SPEC fit (ns.Fit.StatFit)
-- reaches minStatFit under the spec's consensus profile or under any one of
-- its sources' profiles: more evidence means fewer accusations. An item with
-- no fit (no budgeted stats) is no evidence. Tolerance favours the player.
local function builtFor(item, spec, data, level)
  local D = ns.Defaults
  local function fits(weights)
    local stats = withoutShared(item.stats or {}, weights or {})
    local fit = ns.Fit.StatFit(stats, { weights = weights, caps = spec.caps }, data)
    return fit ~= nil and fit >= D.minStatFit - D.tolerance
  end
  if fits((ns.Build.Weights(spec, level))) then return true end
  for _, source in ipairs(spec.sourceWeights or {}) do
    if fits(source.weights) then return true end
  end
  return false
end

-- True when something backs `specId` for `player`:
-- * it is the player's loot spec (defaulted, set, or declared with !ns);
-- * it is the spec their talents show now (player.talentSpec);
-- * or their gear is invested in it: at least buildMinItems equipped items
--   that qualify as evidence (ns.Build.Qualifies, the rule build detection
--   uses) are built for it. Spec fit on purpose: the evidence must tell the
--   specs of one class apart.
function Evidence.Supports(player, specId, data)
  if specId == nil then return false end
  if specId == player.lootSpec or specId == player.talentSpec then return true end
  local spec = data.Specs[specId]
  if not spec then return false end
  local count = 0
  for _, item in pairs(player.equipped or {}) do
    if ns.Build.Qualifies(player, item) and builtFor(item, spec, data, player.level) then count = count + 1 end
  end
  return count >= ns.Defaults.buildMinItems
end
