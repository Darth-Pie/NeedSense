local _, ns = ...

local Rank = {}
ns.Rank = Rank

-- An entry is a real upgrade by ns.Fit.IsReal on its consensus gain and fit.
local function isReal(e)
  return ns.Fit.IsReal(e, e.statFit)
end

-- R33: a player's best spec is chosen by fit-adjusted value (math.huge for
-- an empty slot), so a wrong-stat spec never hides a real upgrade.
local function better(a, b)
  return ns.Fit.Adjusted(a, a.statFit) > ns.Fit.Adjusted(b, b.statFit)
end

local function before(a, b)
  if a.emptySlot ~= b.emptySlot then return a.emptySlot end
  if not a.emptySlot and a.gainPct ~= b.gainPct then return a.gainPct > b.gainPct end
  return a.player.name < b.player.name
end

-- The lists' sort order, for callers that merge or compare entries.
Rank.Before = before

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

-- One reading's gain under `profile`, with the item's fit for that reading
-- (spec fit of the profile; with `classFit`, R38 class fit taking the
-- profile's own weights too), the fit-adjusted value (ns.Fit.Adjusted) and
-- whether it is a real upgrade (ns.Fit.IsReal). The fit reads `fitProfile` (default: `profile`).
local function readingUnder(player, item, profile, spec, data, classFit, fitProfile)
  local g = ns.Gain.Compute(player, item, profile, data)
  fitProfile = fitProfile or profile
  local fit
  if classFit then
    fit = ns.Fit.ClassFit(item.stats, spec.class, data, fitProfile.weights)
  else
    fit = ns.Fit.StatFit(item.stats, fitProfile, data)
  end
  return g, fit, ns.Fit.Adjusted(g, fit), ns.Fit.IsReal(g, fit)
end

-- Design 5.5 gain range. The consensus result of one reading (spec reading
-- when build is nil, else the build reading) plus low/high: the min and max
-- fit-adjusted gain over the spec's sources, each under its own weights, the
-- consensus caps and the same build boost (from that source's own scores).
-- * R33: every profile has its own stat fit (consensus, and each source; spec
--   and build readings alike). Values are fit-adjusted (ns.Fit.Adjusted):
--   with an acceptable fit math.huge for an empty slot, else gainPct; with a
--   poor fit 0 for an empty slot, else min(gainPct, 0).
-- * R29: each source contributes its OWN result. An empty-slot consensus
--   does not force the bounds: one guide rating the drop at 0 makes low 0.
-- * An incomparable source result (no value) is skipped.
-- * With no comparable source, both bounds are the consensus value (nil when
--   the consensus is incomparable).
-- * anyReal / allReal: some / every comparable source is a real upgrade by
--   ns.Fit.IsReal (the consensus's test when no source is comparable).
-- * R38: `classFit` true takes class fit instead of spec fit everywhere: the
--   rules pass it where a poor fit would help accuse. Rank uses spec fit.
-- Returns { consensus = gainResult (raw), fit = consensus fit, value =
-- fit-adjusted consensus, low = n|nil, high = n|nil, anyReal, allReal,
-- profile = p }.
function Rank.GainRange(player, item, specId, build, data, classFit)
  local spec = data.Specs[specId]
  local profile = ns.Build.Profile(specId, build, data, player.level)
  -- Owner's ruling (2026-12-03): the consensus fit reads the spec's level-60 band (what kind of item suits the
  -- spec), never the leveling band, whose stamina-heavy scores left a leveling Bear valuing no tank stat but
  -- stamina. The gain keeps the player's band. Sources are level-60 tables already.
  local fitProfile = ns.Build.Profile(specId, build, data, nil)
  local g, fit, value, real = readingUnder(player, item, profile, spec, data, classFit, fitProfile)
  local low, high
  local anyReal, allReal = false, true
  for _, source in ipairs(spec.sourceWeights or {}) do
    local p = ns.Build.ProfileFrom(source.weights, spec.caps, perBudget(source.weights, data), build, data)
    local _, _, v, sourceReal = readingUnder(player, item, p, spec, data, classFit)
    if v ~= nil then
      if low == nil or v < low then low = v end
      if high == nil or v > high then high = v end
      anyReal = anyReal or sourceReal
      allReal = allReal and sourceReal
    end
  end
  if low == nil then
    low, high, anyReal, allReal = value, value, real, real
  end
  return { consensus = g, fit = fit, value = value, low = low, high = high,
    anyReal = anyReal, allReal = allReal, profile = profile }
end

local function entryFor(player, item, specId, build, tier, data)
  local r = Rank.GainRange(player, item, specId, build, data)
  local g = r.consensus
  if g.incomparable then return nil end
  if g.zeroCurrent and player.roleUnclear then return nil end
  return {
    player = player, specId = specId, gainPct = g.gainPct, emptySlot = g.emptySlot,
    zeroCurrent = g.zeroCurrent, replacedName = g.replacedName, tier = tier, buildStat = r.profile.buildStat,
    gainLow = r.low, gainHigh = r.high, statFit = r.fit,
  }
end

-- A raw real upgrade (gain test alone) that only its consensus fit keeps out.
local function poorFitOnly(e)
  return ns.Fit.IsReal(e, nil) and not isReal(e)
end

-- One player's entries over `specs`: the best by-spec and the best by-build
-- entry (R33 order), and whether a raw real upgrade was kept out only by its
-- fit in either reading. The one place a player's entries are made, for
-- Evaluate and Rank.PlayerGain alike.
local function scanPlayer(player, item, specs, tier, data)
  local bestSpec, bestBuild
  local poorSpec, poorBuild = false, false
  for _, specId in ipairs(specs) do
    local e = entryFor(player, item, specId, nil, tier, data)
    if e and (not bestSpec or better(e, bestSpec)) then bestSpec = e end
    if e and poorFitOnly(e) then poorSpec = true end

    local build = ns.Build.Detect(player, specId, data)
    local b = entryFor(player, item, specId, build, tier, data)
    if b and (not bestBuild or better(b, bestBuild)) then bestBuild = b end
    if b and poorFitOnly(b) then poorBuild = true end
  end
  return bestSpec, bestBuild, poorSpec, poorBuild
end

-- One player's best gain from `item`, over the specs Evaluate would try for
-- them, with no real-upgrade filter (the loot recap shows small gains too).
-- nil when they can't use it, aren't inspected, have no usable spec, or no
-- reading is comparable. `value` is the fit-adjusted gain (R33: math.huge for
-- an empty slot), `real` the ns.Fit.IsReal test, `emptySlot` and `tier` as
-- Evaluate sees them; `buildGainPct` is the best by-build gain; `guess` is
-- the player's roleUnclear (the spec is the best-fitting candidate).
function Rank.PlayerGain(player, item, data)
  if not ns.Eligibility.CanUse(player, item, data) then return nil end
  if not player.inspected then return nil end
  local specs = usableSpecs(player, data)
  if #specs == 0 then return nil end
  local tier = ns.Eligibility.Tier(player, item, data)
  local bestSpec, bestBuild = scanPlayer(player, item, specs, tier, data)
  if not bestSpec then return nil end
  return {
    gainPct = bestSpec.gainPct, specId = bestSpec.specId, guess = player.roleUnclear == true,
    buildGainPct = bestBuild and bestBuild.gainPct or nil,
    emptySlot = bestSpec.emptySlot, tier = tier,
    value = ns.Fit.Adjusted(bestSpec, bestSpec.statFit), real = isReal(bestSpec),
  }
end

-- Returns the listed entries and whether a tier-1 real upgrade exists.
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
  return out, tier1Real
end

-- Verdict.poorFit: names (input order, once each) of players left out of
-- both lists who, in some list, had a raw real upgrade dropped only for its
-- consensus fit (the tier rule would not have dropped it anyway).
local function poorFitNames(candidates, verdict, specTier1Real, buildTier1Real)
  local listed, seen, names = {}, {}, {}
  for _, e in ipairs(verdict.bySpec) do listed[e.player] = true end
  for _, e in ipairs(verdict.byBuild) do listed[e.player] = true end
  for _, c in ipairs(candidates) do
    local kept = (c.bySpec and not (specTier1Real and c.tier == 2))
      or (c.byBuild and not (buildTier1Real and c.tier == 2))
    local name = c.player.name
    if kept and not listed[c.player] and not seen[name] then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  return names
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
-- listed entry by more than the base margin. The bounds are fit-adjusted
-- (R33). A source reading an empty slot is math.huge: the top's huge low
-- minus a number beats any margin, while another's huge high is never beaten
-- (not dominated). That high is checked before subtracting, so huge minus
-- huge (NaN) never reaches the comparison: LuaJIT, which runs the tests and
-- the simulator, compiles a trace recorded on a NaN comparison with the guard
-- of the opposite outcome, and every later call then said "not dominated".
local function rangesDominate(list)
  local D = ns.Defaults
  local top = list[1]
  for i = 2, #list do
    local high = list[i].gainHigh
    if high == math.huge or top.gainLow - high <= D.closeMarginPts + D.tolerance then return false end
  end
  return true
end

function Rank.Evaluate(item, players, data)
  local D = ns.Defaults
  local verdict = {
    item = item, bySpec = {}, byBuild = {}, outcome = "none",
    margin = D.closeMarginPts, unchecked = {}, unscored = false,
    poorFit = {},
  }
  local specList, buildList, poor = {}, {}, {}

  for _, player in ipairs(players) do
    if ns.Eligibility.CanUse(player, item, data) then
      -- P42: an effect NeedSense can't score matters only when someone here can use the item
      verdict.unscored = item.unscoredEffect == true
      local specs = usableSpecs(player, data)
      if not player.inspected or #specs == 0 then
        verdict.unchecked[#verdict.unchecked + 1] = player.name
      else
        local tier = ns.Eligibility.Tier(player, item, data)
        local bestSpec, bestBuild, poorSpec, poorBuild = scanPlayer(player, item, specs, tier, data)
        if bestSpec then specList[#specList + 1] = bestSpec end
        if bestBuild then buildList[#buildList + 1] = bestBuild end
        if poorSpec or poorBuild then
          poor[#poor + 1] = { player = player, tier = tier, bySpec = poorSpec, byBuild = poorBuild }
        end
      end
    end
  end

  local specTier1Real, buildTier1Real
  verdict.bySpec, specTier1Real = finalize(specList)
  verdict.byBuild, buildTier1Real = finalize(buildList)
  verdict.poorFit = poorFitNames(poor, verdict, specTier1Real, buildTier1Real)

  local top = verdict.bySpec
  local usesRanges = perItem(top, data)
  if usesRanges then
    verdict.margin = D.closeMarginPts
  else
    verdict.margin = Rank.ConsensusMargin(top, data)
  end

  if #top == 0 then
    -- R48: a real upgrade by build alone is a split, not "no clear upgrade".
    verdict.outcome = #verdict.byBuild > 0 and "split" or "none"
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
