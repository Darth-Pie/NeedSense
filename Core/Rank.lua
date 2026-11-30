local _, ns = ...

local Rank = {}
ns.Rank = Rank

-- A gain that fills an empty slot ranks above any percentage.
local HUGE = math.huge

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

-- A weight table's own per-budget scores (weight / stat budget).
local function perBudget(weights, data)
  local scores = {}
  for stat, w in pairs(weights or {}) do
    local s = data.Stats and data.Stats[stat]
    if s and s.budget and s.budget ~= 0 then scores[stat] = w / s.budget end
  end
  return scores
end

-- True when the spec has enough sources for the per-item source check
-- (design 5.5); otherwise the agreement fallback applies.
function Rank.UsesSources(specId, data)
  local spec = data.Specs[specId]
  local list = spec and spec.sourceWeights
  return type(list) == "table" and #list >= ns.Defaults.minSources
end

-- A gain result as one number: math.huge for an empty slot (zeroCurrent
-- too), nil when incomparable.
local function gainValue(g)
  if g.emptySlot then return HUGE end
  return g.gainPct
end

-- Design 5.5 gain range. The consensus result of one reading (spec reading
-- when build is nil, else the build reading) plus low/high: the min and max
-- gain over the spec's sources, each under its own weights, the consensus caps
-- and the same build boost (from that source's own scores).
-- * R29: each source contributes its OWN result: math.huge if it fills an
--   empty slot under that source, else its gainPct. An empty-slot consensus
--   does not force the bounds: one guide rating the drop at 0 makes low 0.
-- * An incomparable source result (no gain) is skipped.
-- * With no comparable source, both bounds are the consensus value (nil when
--   the consensus is incomparable).
-- Returns { consensus = gainResult, low = n|nil, high = n|nil, profile = p }.
function Rank.GainRange(player, item, specId, build, data)
  local spec = data.Specs[specId]
  local profile = ns.Build.Profile(specId, build, data)
  local g = ns.Gain.Compute(player, item, profile, data)
  local low, high
  for _, source in ipairs(spec.sourceWeights or {}) do
    local p = ns.Build.ProfileFrom(source.weights, spec.caps, perBudget(source.weights, data), build, data)
    local v = gainValue(ns.Gain.Compute(player, item, p, data))
    if v ~= nil then
      if low == nil or v < low then low = v end
      if high == nil or v > high then high = v end
    end
  end
  if low == nil then
    low = gainValue(g)
    high = low
  end
  return { consensus = g, low = low, high = high, profile = profile }
end

local function entryFor(player, item, specId, build, tier, data)
  local r = Rank.GainRange(player, item, specId, build, data)
  local g = r.consensus
  if g.incomparable then return nil end
  if g.zeroCurrent and player.roleUnclear then return nil end
  return {
    player = player, specId = specId, gainPct = g.gainPct, emptySlot = g.emptySlot,
    replacedName = g.replacedName, tier = tier, buildStat = r.profile.buildStat,
    gainLow = r.low, gainHigh = r.high,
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

-- The old (agreement) close-call margin of a ranked list: closeMarginPts x the
-- larger agreement multiplier of its top two (low when unknown).
function Rank.ConsensusMargin(list, data)
  local D = ns.Defaults
  if #list == 0 then return D.closeMarginPts end
  local m = specMultiplier(list[1], data)
  if #list >= 2 then m = math.max(m, specMultiplier(list[2], data)) end
  return D.closeMarginPts * m
end

-- Design 5.5: the per-item check applies when the top entry (and the second,
-- if any) has enough sources.
local function perItem(top, data)
  if #top == 0 or not Rank.UsesSources(top[1].specId, data) then return false end
  return #top == 1 or Rank.UsesSources(top[2].specId, data)
end

-- The consensus close call: two empty slots, or a gap within the margin.
local function consensusClose(a, b, margin)
  local D = ns.Defaults
  return (a.emptySlot and b.emptySlot)
    or (not a.emptySlot and not b.emptySlot and a.gainPct - b.gainPct <= margin + D.tolerance)
end

-- R31: under every combination of sources the top entry beats EVERY other
-- listed entry by more than the base margin. A source reading an empty slot
-- is math.huge: huge minus a number beats any margin, while huge minus huge
-- is NaN, which never compares greater (not dominated).
local function rangesDominate(list)
  local D = ns.Defaults
  local top = list[1]
  for i = 2, #list do
    if not (top.gainLow - list[i].gainHigh > D.closeMarginPts + D.tolerance) then return false end
  end
  return true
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
          local e = entryFor(player, item, specId, nil, tier, data)
          if e and (not bestSpec or better(e, bestSpec)) then bestSpec = e end

          local build = ns.Build.Detect(player, specId, data)
          local b = entryFor(player, item, specId, build, tier, data)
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
  local usesRanges = perItem(top, data)
  if usesRanges then
    verdict.margin = D.closeMarginPts
  else
    verdict.margin = Rank.ConsensusMargin(top, data)
  end

  if #top == 0 then
    verdict.outcome = "none"
  elseif #verdict.byBuild > 0 and verdict.byBuild[1].player.guid ~= top[1].player.guid then
    verdict.outcome = "split"
  elseif #top >= 2 and (consensusClose(top[1], top[2], verdict.margin)
      or (usesRanges and not rangesDominate(top))) then
    -- R30: on the per-item path (margin = closeMarginPts) a clear win needs
    -- the consensus gap AND the range dominance; the consensus can fall
    -- outside [gainLow, gainHigh] (game-math floor, build boost).
    verdict.outcome = "close"
  else
    verdict.outcome = "clear"
  end
  return verdict
end
