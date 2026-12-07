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

-- R53: true when the spec weighs weapon-damage stat `stat` (WEAPON_DPS or
-- RANGED_DPS) in either band (max or leveling, whatever the player's
-- level) or in any of its sources. Tolerance favours the roller: a weight
-- within it of 0 does not measure weapon damage.
local function measuresDps(specId, stat, data)
  local D = ns.Defaults
  local spec = data.Specs[specId]
  if not spec then return false end
  if (spec.weights[stat] or 0) > D.tolerance then return true end
  if ((spec.levelingWeights or {})[stat] or 0) > D.tolerance then return true end
  for _, source in ipairs(spec.sourceWeights or {}) do
    if (source.weights[stat] or 0) > D.tolerance then return true end
  end
  return false
end

-- R53: `item` carries weapon DPS that `specId` does not weigh, so the spec's
-- reading of it is unmeasurable. The stat that matters is the one the item
-- carries: RANGED_DPS for a ranged-slot item (bow, gun, crossbow, thrown,
-- wand), WEAPON_DPS for any other weapon (ns.TooltipParse decides which).
local function unmeasuredWeapon(item, specId, data)
  local stats = item.stats or {}
  for _, stat in ipairs({ "WEAPON_DPS", "RANGED_DPS" }) do
    if (stats[stat] or 0) > 0 and not measuresDps(specId, stat, data) then return true end
  end
  return false
end

Reputation.UnmeasuredWeapon = unmeasuredWeapon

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

-- One reading (build nil: by spec; else by build). `best` is the entry the
-- caller judges against (the first other of the reading's list) and `margin`
-- the fallback path's gap margin (the verdict's consensus margin). Returns
-- { gain = consensus gain result, best = entry, rollerValue, rollerHigh } or
-- nil; rollerValue and rollerHigh are the values rule 1 judged (0 for a
-- tier-2 roller against a tier-1 best other).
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
function Reputation.Rule1Reading(roller, item, data, build, best, tier2, margin)
  local D = ns.Defaults
  local r = ns.Rank.GainRange(roller, item, roller.lootSpec, build, data, true)
  -- R15: an unmeasurable roller gain means unsure -> no offense.
  if r.value == nil then return nil end
  if not best then return nil end
  -- R51 (owner decision, armor priority): wearers of the item's armor type
  -- come first, so a tier-1 roller is never flagged over a tier-2 best other.
  -- R59: the same holds for the class a class-set piece is built for.
  if not tier2 and best.tier == 2 then return nil end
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
    if not rule1Holds(rollerValue, bestValue, margin) then return nil end
  end
  return { gain = r.consensus, best = best, rollerValue = rollerValue, rollerHigh = rollerHigh }
end

-- Master-loot design 4.2 and 6.6: rule 1's conditions on one entry `best`
-- that can be first in a list when an award's recipient cannot use the item.
-- The recipient counts as gaining 0 and is below every armor tier, so R51
-- never applies. With sources (design 5.5) the consensus value and the range's
-- low end, with the base margin; otherwise agreement and `margin`. nil -> false.
function Reputation.AwardReading(best, data, margin)
  if not best then return false end
  local D = ns.Defaults
  local value = ns.Fit.Adjusted(best, best.statFit)
  if ns.Rank.UsesSources(best.specId, data) then
    return rule1Holds(0, value, D.closeMarginPts) and rule1Holds(0, best.gainLow, D.closeMarginPts)
  end
  return agreementOk(data, best.specId) and rule1Holds(0, value, margin)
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
  if unmeasuredWeapon(item, roller.lootSpec, data) then return nil end -- R53

  local tier2 = ns.Eligibility.Tier(roller, item, data) == 2
  local margin = ns.Rank.ConsensusMargin(verdict.bySpec, data)
  local bySpec = Reputation.Rule1Reading(roller, item, data, nil, firstOther(verdict.bySpec, roller.guid), tier2, margin)
  if not bySpec then return nil end
  local build = ns.Build.Detect(roller, roller.lootSpec, data)
  if not Reputation.Rule1Reading(roller, item, data, build, firstOther(verdict.byBuild, roller.guid), tier2, margin) then return nil end

  -- Evidence keeps the RAW consensus gains: what the players see. (An
  -- incomparable roller gain never gets here: Rule1Reading returns nil, R15.)
  local best = bySpec.best
  local g = bySpec.gain
  local rollerGain = nil
  if not g.emptySlot then rollerGain = g.gainPct end
  return {
    type = "BIGGER_UPGRADE",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = won == true,
    rollerGain = rollerGain,
    best = {
      name = best.player.name, class = best.player.class, specId = best.specId,
      gainPct = best.gainPct, emptySlot = best.emptySlot, zeroCurrent = best.zeroCurrent,
    },
    specSource = roller.lootSpecSource,
  }
end

-- The sorted specs of the player's class that rule 3 judges (R20): every one
-- for another player; for the ROLLER only those ns.Evidence.Supports backs
-- (Task 19).
local function judgedSpecs(player, data, isRoller)
  local ids = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class and (not isRoller or ns.Evidence.Supports(player, id, data)) then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  return ids
end

-- Scans every spec of the player's class (R20) under both the spec reading and
-- the build reading (R25b). Returns blocked, bestGain, comparable.
-- Task 19 (design 5.4 off-spec evidence): for the ROLLER only the specs that
-- ns.Evidence.Supports backs are scanned (an unbacked off-spec cannot
-- excuse his Need); another player's every spec still counts (it can only
-- block). A roller with no backed comparable spec has comparable 0.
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
  local bestGain, comparable = nil, 0
  for _, id in ipairs(judgedSpecs(player, data, isRoller)) do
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
        -- R49 (fail-safe): the roller's slot holds nothing of value under
        -- this reading's consensus (literally empty, or a worn item worth 0),
        -- and the item carries a stat his class values. Single guides do not
        -- count here: the owner's Retribution example stays recorded.
        if isRoller and (g.emptySlot or g.worthlessCurrent)
            and ns.Fit.ClassValuesAny(item.stats, player.class, data, r.profile.weights) then
          return true
        end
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

-- R45: rules 2 and 3 judge a player through the spec his talents show
-- (off-spec backing, the talent spec's build reading). When it is unknown
-- (the client can report spec ID 0) and the loot spec did not come from his
-- talents, that judgement is incomplete: fail closed.
local function talentSpecUnknown(player)
  return player.talentSpec == nil and player.lootSpecSource ~= "talents"
end

-- Design 5.8 rule 3: Need on an item that was no upgrade for anyone under any
-- spec of their class (for the roller: any backed spec, Task 19). Any doubt
-- -> nil; so is a roller with no backed comparable spec (unmeasurable).
function Reputation.EvaluateNeedOnGreed(roller, won, players, verdict, data, ctx)
  local item = verdict.item
  if type(players) ~= "table" then return nil end -- R27
  if verdict.unscored then return nil end
  if #verdict.unchecked > 0 then return nil end
  if not roller.inspected or roller.roleUnclear then return nil end
  if talentSpecUnknown(roller) then return nil end -- R45
  if not ns.Eligibility.CanUse(roller, item, data) then return nil end
  -- R25a: both lists hold only real upgrades; anyone having one means the item
  -- was not greed for everyone (and keeps rules 1-3 mutually exclusive).
  if #verdict.bySpec > 0 or #verdict.byBuild > 0 then return nil end
  -- R53: a weapon that any backed spec of the roller cannot measure.
  for _, id in ipairs(judgedSpecs(roller, data, true)) do
    if unmeasuredWeapon(item, id, data) then return nil end
  end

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

-- Rule 2 (R40): the specs of the player's class that can explain a Need on
-- `item`, as a set { [specId] = true }. A spec is in it when the item is a
-- real upgrade (ns.Fit.IsReal) under ANY reading of that spec: the consensus
-- or any source, under the spec profile or, for the player's own spec, the
-- build profile. SPEC fit (the question is "whose stats are these?");
-- fit-adjusted ranges come from ns.Rank.GainRange (anyReal: some source is
-- real).
-- R42: "own spec" is the loot spec and, when known, the talent spec. A
-- build is playstyle shown in one's own spec; an off-spec "build" made of
-- main-spec gear would explain main-spec items.
-- R56 (replaces R53's clause here): only the specs that explain the item;
-- a spec that cannot measure a weapon's DPS is not added for that.
-- Run:RecordNeed stores nothing for such a weapon instead.
local function explains(player, item, specId, build, data)
  local r = ns.Rank.GainRange(player, item, specId, build, data)
  return ns.Fit.IsReal(r.consensus, r.fit) or r.anyReal
end

function Reputation.FitSpecs(player, item, data)
  local set = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class
        and (explains(player, item, id, nil, data)
          or ((id == player.lootSpec or id == player.talentSpec)
            and explains(player, item, id, ns.Build.Detect(player, id, data), data))) then
      set[id] = true
    end
  end
  return set
end

-- R56 (refines R53 for rule 2): true when `item` carries weapon DPS that
-- some spec of the player's class cannot measure. Rule 2 then stores
-- nothing, which works like a wildcard set: a Need that might be for that
-- spec never narrows the intersection.
local function weaponUnmeasuredForClass(player, item, data)
  for id, spec in pairs(data.Specs) do
    if spec.class == player.class and unmeasuredWeapon(item, id, data) then return true end
  end
  return false
end

-- True when some spec is in every set of `sets`.
local function hasCommonSpec(sets)
  for id in pairs(sets[1]) do
    local all = true
    for i = 2, #sets do
      if not sets[i][id] then all = false break end
    end
    if all then return true end
  end
  return false
end

local Run = {}
Run.__index = Run

function Reputation.NewRun()
  return setmetatable({ sets = {}, fired = {} }, Run)
end

-- Design 5.8 rule 2 (R40): every counted Need stores its FitSpecs set per
-- GUID for this run; TWO_SPECS (once per GUID per run) when the player has
-- two or more sets and no single spec explains every one of those Needs
-- (their intersection is empty). A Need that no spec explains (empty set)
-- is ignored. Loot spec changes do not matter: only what was Needed counts.
function Run:RecordNeed(player, item, verdict, data, ctx)
  if verdict.unscored then return nil end -- R18
  if #verdict.unchecked > 0 then return nil end
  if not player.inspected or player.roleUnclear then return nil end
  if talentSpecUnknown(player) then return nil end -- R45: ignored, nothing stored
  if Reputation.IsExempt(player.guid, verdict) then return nil end
  return self:Add(player, item, data, ctx)
end

-- The storing half of RecordNeed, without the guards about the verdict or the
-- player: the R56 check, FitSpecs, the set stored per GUID, and TWO_SPECS
-- fired when no spec explains every stored set. (R56 and IsExempt both only
-- refuse, so their order changes no result.)
function Run:Add(player, item, data, ctx)
  if weaponUnmeasuredForClass(player, item, data) then return nil end -- R56: nothing stored
  local set = Reputation.FitSpecs(player, item, data)
  if next(set) == nil then return nil end
  local guid = player.guid
  local sets = self.sets[guid]
  if not sets then sets = {}; self.sets[guid] = sets end
  sets[#sets + 1] = set
  if #sets >= 2 and not self.fired[guid] and not hasCommonSpec(sets) then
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

-- R52 (owner decision): one roll counts once. The entry point for a Need:
-- runs rule 1, rule 3 and rule 2 (run:RecordNeed, which always stores the
-- roll's spec set) and returns at most one offense, by priority
-- BIGGER_UPGRADE > NEED_ON_GREED > TWO_SPECS. A TWO_SPECS that loses to a
-- higher offense still marks the GUID fired for the run (RecordNeed does),
-- so a later innocent roll cannot trigger it. `won` is passed on as a
-- boolean; ctx is not modified.
function Reputation.EvaluateRoll(run, roller, won, item, players, verdict, data, ctx)
  won = won == true
  local bigger = Reputation.EvaluateBiggerUpgrade(roller, won, verdict, data, ctx)
  local greed = Reputation.EvaluateNeedOnGreed(roller, won, players, verdict, data, ctx)
  local runCtx = {}
  for k, v in pairs(ctx or {}) do runCtx[k] = v end
  runCtx.won = won
  local twoSpecs = run:RecordNeed(roller, item, verdict, data, runCtx)
  return bigger or greed or twoSpecs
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
