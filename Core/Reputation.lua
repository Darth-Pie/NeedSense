local _, ns = ...

local Reputation = {}
ns.Reputation = Reputation

local DAY_SECONDS = 86400

local function isRealGain(g)
  local D = ns.Defaults
  return g.emptySlot or (g.gainPct ~= nil and g.gainPct >= D.realUpgradePct - D.tolerance)
end

local function specProfile(spec)
  return { weights = spec.weights, caps = spec.caps }
end

-- R19: role-unclear players never anchor an accusation and never make a roll
-- non-exempt.
local function firstOther(list, guid)
  for _, e in ipairs(list or {}) do
    if e.player.guid ~= guid and not e.player.roleUnclear then return e end
  end
  return nil
end

-- True when nobody else gains really from the item under either reading.
function Reputation.IsExempt(rollerGuid, verdict)
  return firstOther(verdict.bySpec, rollerGuid) == nil and firstOther(verdict.byBuild, rollerGuid) == nil
end

local function agreementOk(data, specId)
  local spec = data.Specs[specId]
  local a = spec and spec.agreement
  return a ~= nil and a ~= "low" and ns.Defaults.agreementMultiplier[a] ~= nil
end

-- Rule 1's three conditions on one set of numbers: (A) the roller's gain is
-- below rollerMaxPct; (B) the best other's gain reaches bigUpgradePct, or he
-- fills an empty slot; (C) the gap exceeds `margin`. Tolerance favours the
-- roller on A and C.
local function rule1Holds(rollerGain, bestGain, bestEmpty, margin)
  local D = ns.Defaults
  if not (rollerGain < D.rollerMaxPct - D.tolerance) then return false end
  if bestEmpty then return true end
  if not (bestGain ~= nil and bestGain >= D.bigUpgradePct - D.tolerance) then return false end
  return bestGain - rollerGain > margin + D.tolerance
end

-- One reading (build nil: by spec; else by build). Returns
-- { gain = consensus gain result, best = entry } or nil.
-- Design 5.5: when the roller's and the best other's specs both have enough
-- sources, rule 1 must hold on the consensus gains (R30: the consensus can
-- fall outside the range) AND on the ranges (the roller's highest gain, the
-- best other's lowest; his empty slot counts only through gainLow, R29), both
-- with the base margin. Otherwise today's rule: consensus gains, the agreement
-- margin of the top two, and no offense on low agreement.
local function reading(roller, item, verdict, data, build, list, tier2)
  local D = ns.Defaults
  local r = ns.Rank.GainRange(roller, item, roller.lootSpec, build, data)
  local g = r.consensus
  -- R15: an unmeasurable roller gain means unsure -> no offense.
  if g.incomparable then return nil end
  local best = firstOther(list, roller.guid)
  if not best then return nil end
  -- R16: a tier-2 roller counts as 0 only against a tier-1 best other.
  local rollerGain, rollerHigh
  if tier2 and best.tier == 1 then
    rollerGain, rollerHigh = 0, 0
  elseif g.emptySlot or g.gainPct == nil then
    return nil
  else
    rollerGain, rollerHigh = g.gainPct, r.high
  end
  if ns.Rank.UsesSources(roller.lootSpec, data) and ns.Rank.UsesSources(best.specId, data) then
    if not rule1Holds(rollerGain, best.gainPct, best.emptySlot, D.closeMarginPts) then return nil end
    if not rule1Holds(rollerHigh, best.gainLow, false, D.closeMarginPts) then return nil end
  else
    if not (agreementOk(data, roller.lootSpec) and agreementOk(data, best.specId)) then return nil end
    local margin = ns.Rank.ConsensusMargin(verdict.bySpec, data)
    if not rule1Holds(rollerGain, best.gainPct, best.emptySlot, margin) then return nil end
  end
  return { gain = g, best = best }
end

function Reputation.EvaluateBiggerUpgrade(roller, won, verdict, data, ctx)
  local item = verdict.item
  if verdict.unscored then return nil end -- R18
  if #verdict.unchecked > 0 then return nil end
  if not roller.inspected or roller.roleUnclear then return nil end
  local spec = data.Specs[roller.lootSpec]
  if not spec then return nil end
  if not ns.Eligibility.CanUse(roller, item, data) then return nil end
  if Reputation.IsExempt(roller.guid, verdict) then return nil end

  local tier2 = ns.Eligibility.Tier(roller, item, data) == 2
  local bySpec = reading(roller, item, verdict, data, nil, verdict.bySpec, tier2)
  if not bySpec then return nil end
  local build = ns.Build.Detect(roller, roller.lootSpec, data)
  if not reading(roller, item, verdict, data, build, verdict.byBuild, tier2) then return nil end

  local best = bySpec.best
  local g = bySpec.gain
  local rollerGain = nil
  if not g.emptySlot and not g.incomparable then rollerGain = g.gainPct end
  return {
    type = "BIGGER_UPGRADE",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = won,
    rollerGain = rollerGain,
    best = {
      name = best.player.name, class = best.player.class, specId = best.specId,
      gainPct = best.gainPct, emptySlot = best.emptySlot,
    },
    specSource = roller.lootSpecSource,
  }
end

-- Scans every spec of the player's class (R20) under both the spec reading and
-- the build reading (R25b). Returns blocked, bestGain, comparable.
-- blocked = true when any reading shows a real upgrade (empty slot and
-- zero-current count) or, for a spec with fewer than minSources sources, a
-- shaky positive gain. For a spec with enough sources (design 5.5) a reading
-- blocks when the consensus OR ANY source rates the item a real upgrade or an
-- empty slot (R30: the consensus can fall outside the range), and agreement
-- is not consulted. An incomparable reading of
-- ANOTHER player blocks too (R28); the roller's own incomparable readings are
-- skipped. bestGain/comparable describe the roller's spec readings.
local function scanSpecs(player, item, data, isRoller)
  local D = ns.Defaults
  local ids = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class then ids[#ids + 1] = id end
  end
  table.sort(ids)
  local bestGain, comparable = nil, 0
  for _, id in ipairs(ids) do
    local ranged = ns.Rank.UsesSources(id, data)
    local readings = { { build = nil, bySpec = true }, { build = ns.Build.Detect(player, id, data), bySpec = false } }
    for _, rd in ipairs(readings) do
      local r = ns.Rank.GainRange(player, item, id, rd.build, data)
      local g = r.consensus
      if g.incomparable then
        if not isRoller then return true end
      else
        if rd.bySpec then comparable = comparable + 1 end
        if g.emptySlot or g.gainPct == nil then return true end
        if isRealGain(g) then return true end
        if ranged then
          if r.high >= D.realUpgradePct - D.tolerance then return true end
        elseif g.gainPct > D.tolerance and not agreementOk(data, id) then
          return true
        end
        if rd.bySpec and (bestGain == nil or g.gainPct > bestGain) then bestGain = g.gainPct end
      end
    end
  end
  return false, bestGain, comparable
end

-- Design 5.8 rule 3: Need on an item that was no upgrade for anyone under any
-- spec of their class. Any doubt -> nil.
function Reputation.EvaluateNeedOnGreed(roller, won, players, verdict, data, ctx)
  local item = verdict.item
  if type(players) ~= "table" then return nil end -- R27
  if verdict.unscored then return nil end
  if #verdict.unchecked > 0 then return nil end
  if not roller.inspected or roller.roleUnclear then return nil end
  if not ns.Eligibility.CanUse(roller, item, data) then return nil end
  -- R25a: both lists hold only real upgrades; anyone having one means the item
  -- was not greed for everyone (and keeps rules 1-3 mutually exclusive).
  if #verdict.bySpec > 0 or #verdict.byBuild > 0 then return nil end

  local blocked, rollerGain, comparable = scanSpecs(roller, item, data, true)
  if blocked or comparable == 0 then return nil end
  for _, p in ipairs(players) do
    if p.guid ~= roller.guid and ns.Eligibility.CanUse(p, item, data) then
      if p.inspected ~= true then return nil end -- R27
      if scanSpecs(p, item, data, false) then return nil end
    end
  end
  return {
    type = "NEED_ON_GREED",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = won == true,
    rollerGain = rollerGain, best = nil, specSource = roller.lootSpecSource,
  }
end

function Reputation.AttributeSpec(player, item, data)
  local D = ns.Defaults
  local loot = player.lootSpec
  local lootDef = data.Specs[loot]
  -- R17: off-spec only when the loot spec gains nothing (or is unmeasurable).
  if lootDef then
    local g = ns.Gain.Compute(player, item, specProfile(lootDef), data)
    if not g.incomparable and (g.emptySlot or (g.gainPct ~= nil and g.gainPct > D.tolerance)) then
      return loot
    end
  end

  local ids = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class then ids[#ids + 1] = id end
  end
  table.sort(ids)

  local bestId, bestGain, bestEmpty
  for _, id in ipairs(ids) do
    local g = ns.Gain.Compute(player, item, specProfile(data.Specs[id]), data)
    if not g.incomparable and isRealGain(g) then
      if g.emptySlot then
        if not bestEmpty then bestId, bestEmpty, bestGain = id, true, nil end
      elseif not bestEmpty and g.gainPct ~= nil and (bestGain == nil or g.gainPct > bestGain) then
        bestId, bestGain = id, g.gainPct
      end
    end
  end
  return bestId or loot
end

local Run = {}
Run.__index = Run

function Reputation.NewRun()
  return setmetatable({ specs = {}, counts = {}, fired = {} }, Run)
end

function Run:RecordNeed(player, item, verdict, data, ctx)
  if verdict.unscored then return nil end -- R18
  if #verdict.unchecked > 0 then return nil end
  if not player.inspected or player.roleUnclear then return nil end
  if Reputation.IsExempt(player.guid, verdict) then return nil end

  local specId = Reputation.AttributeSpec(player, item, data)
  if not specId then return nil end
  local guid = player.guid
  local set = self.specs[guid]
  if not set then set = {}; self.specs[guid] = set; self.counts[guid] = 0 end
  if not set[specId] then
    set[specId] = true
    self.counts[guid] = self.counts[guid] + 1
  end
  if self.counts[guid] >= 2 and not self.fired[guid] then
    self.fired[guid] = true
    return {
      type = "TWO_SPECS",
      itemName = item.name, itemLink = item.link,
      time = ctx.time, instance = ctx.instance, won = ctx.won == true,
      rollerGain = nil, best = nil, specSource = player.lootSpecSource,
    }
  end
  return nil
end

function Reputation.ActivePoints(record, now)
  local D = ns.Defaults
  local window = D.fadeDays * DAY_SECONDS
  local points = 0
  for _, o in ipairs(record.offenses or {}) do
    if now - o.time < window then
      points = points + (o.won and D.winWeight or D.lossWeight)
    end
  end
  return points
end

function Reputation.ShouldWarn(record, now)
  local D = ns.Defaults
  return Reputation.ActivePoints(record, now) >= D.warnPoints - D.tolerance
end
