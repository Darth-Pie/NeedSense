local _, ns = ...

local Rank = {}
ns.Rank = Rank

local function isReal(e)
  return e.emptySlot or (e.gainPct ~= nil and e.gainPct >= ns.Defaults.realUpgradePct - ns.Defaults.tolerance)
end

local function better(a, b)
  if a.emptySlot ~= b.emptySlot then return a.emptySlot end
  if a.emptySlot then return false end
  return a.gainPct > b.gainPct
end

local function before(a, b)
  if a.emptySlot ~= b.emptySlot then return a.emptySlot end
  if not a.emptySlot and a.gainPct ~= b.gainPct then return a.gainPct > b.gainPct end
  return a.player.name < b.player.name
end

local function usableSpecs(player, data)
  local ids = {}
  if player.roleUnclear then
    ids = player.candidateSpecs or {}
  elseif player.lootSpec then
    ids = { player.lootSpec }
  end
  local out = {}
  for _, id in ipairs(ids) do
    if data.Specs[id] then out[#out + 1] = id end
  end
  return out
end

local function entryFor(player, item, specId, profile, tier, buildStat, data)
  local g = ns.Gain.Compute(player, item, profile, data)
  if g.incomparable then return nil end
  if g.zeroCurrent and player.roleUnclear then return nil end
  return {
    player = player, specId = specId, gainPct = g.gainPct, emptySlot = g.emptySlot,
    replacedName = g.replacedName, tier = tier, buildStat = buildStat,
  }
end

local function finalize(list)
  local tier1Real = false
  for _, e in ipairs(list) do
    if e.tier == 1 and isReal(e) then tier1Real = true break end
  end
  local out = {}
  for _, e in ipairs(list) do
    if isReal(e) and not (tier1Real and e.tier == 2) then out[#out + 1] = e end
  end
  table.sort(out, before)
  return out
end

local function specMultiplier(entry, data)
  local D = ns.Defaults
  local spec = data.Specs[entry.specId]
  return D.agreementMultiplier[spec and spec.agreement] or D.agreementMultiplier.low
end

function Rank.Evaluate(item, players, data)
  local D = ns.Defaults
  local verdict = {
    item = item, bySpec = {}, byBuild = {}, outcome = "none",
    margin = D.closeMarginPts, unchecked = {}, unscored = item.unscoredEffect == true,
  }
  local specList, buildList = {}, {}

  for _, player in ipairs(players) do
    if ns.Eligibility.CanUse(player, item, data) then
      local specs = usableSpecs(player, data)
      if not player.inspected or #specs == 0 then
        verdict.unchecked[#verdict.unchecked + 1] = player.name
      else
        local tier = ns.Eligibility.Tier(player, item, data)
        local bestSpec, bestBuild
        for _, specId in ipairs(specs) do
          local spec = data.Specs[specId]
          local e = entryFor(player, item, specId, { weights = spec.weights, caps = spec.caps }, tier, nil, data)
          if e and (not bestSpec or better(e, bestSpec)) then bestSpec = e end

          local build = ns.Build.Detect(player, specId, data)
          local profile = ns.Build.Profile(specId, build, data)
          local b = entryFor(player, item, specId, profile, tier, profile.buildStat, data)
          if b and (not bestBuild or better(b, bestBuild)) then bestBuild = b end
        end
        if bestSpec then specList[#specList + 1] = bestSpec end
        if bestBuild then buildList[#buildList + 1] = bestBuild end
      end
    end
  end

  verdict.bySpec = finalize(specList)
  verdict.byBuild = finalize(buildList)

  local top = verdict.bySpec
  if #top >= 1 then
    local m = specMultiplier(top[1], data)
    if #top >= 2 then m = math.max(m, specMultiplier(top[2], data)) end
    verdict.margin = D.closeMarginPts * m
  end

  if #top == 0 then
    verdict.outcome = "none"
  elseif #verdict.byBuild > 0 and verdict.byBuild[1].player.guid ~= top[1].player.guid then
    verdict.outcome = "split"
  elseif #top >= 2 and ((top[1].emptySlot and top[2].emptySlot)
      or (not top[1].emptySlot and not top[2].emptySlot
          and top[1].gainPct - top[2].gainPct <= verdict.margin + D.tolerance)) then
    verdict.outcome = "close"
  else
    verdict.outcome = "clear"
  end
  return verdict
end
