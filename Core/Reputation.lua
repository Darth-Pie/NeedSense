local _, ns = ...

local Reputation = {}
ns.Reputation = Reputation

local DAY_SECONDS = 86400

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

-- Rule 1's three conditions on one pair of fit-adjusted values (R33; an
-- empty slot is math.huge): (A) the roller's value is below rollerMaxPct;
-- (B) the best other's reaches bigUpgradePct; (C) the gap exceeds `margin`.
-- Tolerance favours the roller on A and C.
local function rule1Holds(rollerValue, bestValue, margin)
  local D = ns.Defaults
  if not (rollerValue < D.rollerMaxPct - D.tolerance) then return false end
  if not (bestValue ~= nil and bestValue >= D.bigUpgradePct - D.tolerance) then return false end
  return bestValue - rollerValue > margin + D.tolerance
end

-- One reading (build nil: by spec; else by build). Returns
-- { gain = consensus gain result, best = entry } or nil.
-- Every value is fit-adjusted (R33, ns.Fit.Adjusted). R38: the roller's own
-- values take CLASS fit (his gain is no gain only when the item's stats
-- matter to no spec of his class under any guide); the best other's come from
-- the verdict lists, by SPEC fit.
-- Design 5.5: when the roller's and the best other's specs both have enough
-- sources, rule 1 must hold on the consensus values (R30: the consensus can
-- fall outside the range) AND on the ranges (the roller's highest value, the
-- best other's lowest; his empty slot counts only through gainLow, R29), both
-- with the base margin. Otherwise today's rule: consensus values, the
-- agreement margin of the top two, and no offense on low agreement.
local function reading(roller, item, verdict, data, build, list, tier2)
  local D = ns.Defaults
  local r = ns.Rank.GainRange(roller, item, roller.lootSpec, build, data, true)
  -- R15: an unmeasurable roller gain means unsure -> no offense.
  if r.value == nil then return nil end
  local best = firstOther(list, roller.guid)
  if not best then return nil end
  -- R16: a tier-2 roller counts as 0 only against a tier-1 best other. An
  -- empty slot with an acceptable fit is math.huge and fails (A).
  local rollerValue, rollerHigh
  if tier2 and best.tier == 1 then
    rollerValue, rollerHigh = 0, 0
  else
    rollerValue, rollerHigh = r.value, r.high
  end
  local bestValue = ns.Fit.Adjusted(best, best.statFit)
  if ns.Rank.UsesSources(roller.lootSpec, data) and ns.Rank.UsesSources(best.specId, data) then
    if not rule1Holds(rollerValue, bestValue, D.closeMarginPts) then return nil end
    if not rule1Holds(rollerHigh, best.gainLow, D.closeMarginPts) then return nil end
  else
    if not (agreementOk(data, roller.lootSpec) and agreementOk(data, best.specId)) then return nil end
    local margin = ns.Rank.ConsensusMargin(verdict.bySpec, data)
    if not rule1Holds(rollerValue, bestValue, margin) then return nil end
  end
  return { gain = r.consensus, best = best }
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

  -- Evidence keeps the RAW consensus gains: what the players see.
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
-- R38: every reading here takes CLASS fit, for the roller (a poor fit would
-- help accuse him) and for the others (their real upgrades block).
-- blocked = true when the consensus of any reading is a real upgrade by
-- ns.Fit.IsReal (an empty slot or zero-current with an acceptable fit
-- counts). For a spec with enough sources (design 5.5) a reading also blocks
-- when ANY source is a real upgrade by ns.Fit.IsReal (R30, R33: anyReal);
-- agreement is not consulted. For a spec with fewer than minSources sources
-- and shaky agreement, any raw gain (or empty slot) blocks: its stat fit
-- comes from the same shaky weights, so a poor fit cannot clear it. An incomparable
-- reading of ANOTHER player blocks too (R28); the roller's own incomparable
-- readings are skipped. bestGain (raw) and comparable describe the roller's
-- spec readings.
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
      local r = ns.Rank.GainRange(player, item, id, rd.build, data, true)
      local g = r.consensus
      if g.incomparable then
        if not isRoller then return true end
      elseif r.value == nil then
        return true -- comparable yet unmeasured: unsure
      else
        if rd.bySpec then comparable = comparable + 1 end
        if ns.Fit.IsReal(g, r.fit) then return true end
        if ranged then
          if r.anyReal then return true end
        elseif not agreementOk(data, id) and (g.emptySlot or g.gainPct > D.tolerance) then
          return true
        end
        if rd.bySpec and g.gainPct ~= nil and (bestGain == nil or g.gainPct > bestGain) then bestGain = g.gainPct end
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

-- Rule 2: the spec a Need roll is for (spec readings, fit-adjusted values).
-- R17/R32: an off-spec only when BOTH hold, else the loot spec:
-- * the loot spec gains nothing: its consensus value is <= tolerance and,
--   with enough sources (design 5.5), so is its highest source value
--   (unmeasurable counts as nothing). R38: CLASS fit (a poor fit would help
--   move the roll to another spec);
-- * the off-spec is a real upgrade by its consensus (ns.Fit.IsReal) and,
--   with enough sources, by every source (allReal). SPEC fit (a good fit
--   would help).
-- Among qualifying off-specs the highest consensus value wins (an empty slot
-- above any number); ties go to the first spec id in sorted order.
function Reputation.AttributeSpec(player, item, data)
  local D = ns.Defaults
  local loot = player.lootSpec
  if data.Specs[loot] then
    local r = ns.Rank.GainRange(player, item, loot, nil, data, true)
    if r.value ~= nil then
      if r.value > D.tolerance then return loot end
      if ns.Rank.UsesSources(loot, data) and r.high > D.tolerance then return loot end
    end
  end

  local ids = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class then ids[#ids + 1] = id end
  end
  table.sort(ids)

  local bestId, bestValue
  for _, id in ipairs(ids) do
    local r = ns.Rank.GainRange(player, item, id, nil, data)
    if ns.Fit.IsReal(r.consensus, r.fit)
        and (not ns.Rank.UsesSources(id, data) or r.allReal)
        and (bestValue == nil or r.value > bestValue) then
      bestId, bestValue = id, r.value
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
