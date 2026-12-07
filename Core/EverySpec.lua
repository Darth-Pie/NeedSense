local _, ns = ...

-- Design 6.1 (owner, 2026-12-06): a Need is judged under every spec of the
-- class. An assignment gives each player who can use the item (a "user") one
-- spec of their class, every one judged as if their talents showed it; a
-- rule holds under every spec when it gives an offense under every
-- assignment. This file never enumerates assignments: it reasons per player
-- from one-player Rank.Evaluate readings (at most one per spec per user, no
-- group evaluation), exactly as the rule code would decide each assignment.
-- tests/core/everyspec_oracle.lua enumerates them and is the reference.
-- JudgeAward (master-loot design 4.2): an award to a recipient who can use the
-- item is bad when rule 1 holds for him as roller under every assignment; to
-- one in the group who cannot, when under every assignment each list (by spec,
-- by build) has a first entry and every one passes Reputation.AwardReading.
local EverySpec = {}
ns.EverySpec = EverySpec

-- The sorted spec ids of `class`.
function EverySpec.SpecsOf(class, data)
  local ids = {}
  for id, spec in pairs(data.Specs) do
    if spec.class == class then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
end

-- A shallow copy of `player` whose talents show `specId`: everything else
-- (GUID, name, class, level, inspected, equipped) as in the snapshot.
function EverySpec.As(player, specId)
  local c = {}
  for k, v in pairs(player) do c[k] = v end
  c.lootSpec, c.talentSpec, c.lootSpecSource = specId, specId, "talents"
  c.roleUnclear, c.candidateSpecs = false, { specId }
  return c
end

-- Final review C1: a shallow copy of `player` read as not inspected, for a
-- user whose cached gear is known or presumed out of date (gearStale, set by
-- Players.Build from Inspect.Current; absent means current). `inspected`
-- itself is the advice's and stays as the snapshot has it.
local function notInspected(player)
  local c = {}
  for k, v in pairs(player) do c[k] = v end
  c.inspected = false
  return c
end

-- The per-Need readings every rule here works from, computed once per item
-- and group (they do not depend on the roller). users: one per player who can
-- use the item, in group order: { player, index, tier, specs, spec = { [t] =
-- entry or false }, build = { [t] = entry or false } }, where the entries are
-- the bySpec / byBuild entry of a one-player Rank.Evaluate of the player as
-- spec t (false: no real upgrade). Alone, Rank keeps a real entry whatever its
-- tier; in a group, finalize drops a tier-2 one when the list holds a tier-1
-- real one. The tier belongs to the player, not the spec.
-- complete = false when the verdict of every assignment is incomplete: an
-- effect NeedSense cannot score, a user not inspected (a user whose gear is
-- out of date, gearStale, is read as not inspected throughout), or a user
-- whose class has no spec (no assignment exists). The readings are then not made, unless
-- `partial` (ExemptAny, which the lists alone decide): then every user is
-- read as Rank would read him (a user not inspected shows no entry; a user
-- with no spec has an empty `specs`).
local function scan(item, players, data, partial)
  local out = { users = {}, complete = item.unscoredEffect ~= true }
  if not out.complete and not partial then return out end
  for j, p in ipairs(players or {}) do
    if ns.Eligibility.CanUse(p, item, data) then
      if p.gearStale then p = notInspected(p) end
      local specs = EverySpec.SpecsOf(p.class, data)
      if not p.inspected or #specs == 0 then
        out.complete = false
        if not partial then return out end
      end
      out.users[#out.users + 1] = { player = p, index = j, tier = ns.Eligibility.Tier(p, item, data), specs = specs,
        spec = {}, build = {} }
    end
  end
  for _, u in ipairs(out.users) do
    for _, t in ipairs(u.specs) do
      local v = ns.Rank.Evaluate(item, { EverySpec.As(u.player, t) }, data)
      u.spec[t] = v.bySpec[1] or false
      u.build[t] = v.byBuild[1] or false
    end
  end
  return out
end

function EverySpec.Readings(item, players, data)
  return scan(item, players, data, false)
end

local function userOf(readings, guid)
  for _, u in ipairs(readings.users) do
    if u.player.guid == guid then return u end
  end
  return nil
end

local LISTS = { "spec", "build" }

-- Ruling 2: rule 1's fallback-path margin (both readings take the spec
-- list's, as in EvaluateBiggerUpgrade) is closeMarginPts x the largest
-- agreement multiplier among every entry that can appear in the spec list
-- (in some assignment). Each verdict's own margin (Rank.ConsensusMargin, its
-- top two) is never larger, so this can only err toward recording nothing.
-- A tier-1 real entry always appears; a tier-2 one only where every other
-- user can show no tier-1 real entry. (Under today's Defaults it decides
-- almost nothing: rule 1 needs the roller under 5 - tolerance and the best
-- other at 15 - tolerance or more, so the gap is above 10, and the gap must
-- exceed the margin + tolerance. Only a margin of 10 (an entry with low or
-- unknown agreement can appear) can decide, for a gap in (10, 10 +
-- tolerance]: there rule 1 records nothing although every assignment's own
-- margin may be 5 or 7.5. That is the safe direction.)
local function judgeMargin(users, data)
  local D = ns.Defaults
  local function avoidsTier1(u)
    if u.tier == 2 then return true end
    for _, t in ipairs(u.specs) do
      if not u.spec[t] then return true end
    end
    return false
  end
  local m
  for _, u in ipairs(users) do
    for _, t in ipairs(u.specs) do
      local e = u.spec[t]
      if e then
        local appears = e.tier == 1
        if not appears then
          appears = true
          for _, other in ipairs(users) do
            if other ~= u and not avoidsTier1(other) then appears = false break end
          end
        end
        if appears then
          local spec = data.Specs[e.specId]
          local mult = D.agreementMultiplier[spec and spec.agreement] or D.agreementMultiplier.low
          if m == nil or mult > m then m = mult end
        end
      end
    end
  end
  return D.closeMarginPts * (m or 1)
end

-- True when every user other than the roller and `owner` has a spec that
-- keeps their entry in `list` from coming before `e`. When e is tier 1 it is
-- listed and tier-2 entries are dropped: their entry is nil, tier 2, or after
-- e. When e is tier 2 it is listed only when no tier-1 real entry is: their
-- entry is nil, or a tier-2 one after e.
local function canLead(e, owner, list, roller, users)
  for _, u in ipairs(users) do
    if u ~= roller and u ~= owner then
      local ok = false
      for _, t in ipairs(u.specs) do
        local x = u[list][t]
        if not x then
          ok = true
        elseif e.tier == 1 then
          ok = u.tier == 2 or ns.Rank.Before(e, x)
        else
          ok = u.tier == 2 and ns.Rank.Before(e, x)
        end
        if ok then break end
      end
      if not ok then return false end
    end
  end
  return true
end

-- True when the roller's own entry in `list` as `s` drops every tier-2 one
-- (a tier-1 real entry; the readings hold real entries only). `roller` may
-- be nil (not a user: no entry).
local function drops(list, s, roller)
  return roller ~= nil and roller[list][s] and roller.tier == 1 or false
end

-- The entries that are the roller's first other in `list` under some
-- assignment with the roller as `s` (each list on its own).
local function leaders(list, s, roller, users)
  local drop = drops(list, s, roller)
  local out = {}
  for _, u in ipairs(users) do
    if u ~= roller then
      for _, t in ipairs(u.specs) do
        local e = u[list][t]
        if e and not (e.tier == 2 and drop) and canLead(e, u, list, roller, users) then out[#out + 1] = e end
      end
    end
  end
  return out
end

-- The leaders of `list` as `s`, or nil when some assignment leaves no other
-- in the list (exempt for that reading: no offense).
local function firstOthers(list, s, roller, users)
  local drop = drops(list, s, roller)
  -- "No other" is feasible when every other user can show nothing here.
  local noOther = true
  for _, u in ipairs(users) do
    if u ~= roller then
      local hidden = u.tier == 2 and drop
      if not hidden then
        for _, t in ipairs(u.specs) do
          if not u[list][t] then hidden = true break end
        end
      end
      if not hidden then noOther = false break end
    end
  end
  if noOther then return nil end
  return leaders(list, s, roller, users)
end

-- Exact, never an over-approximation (unlike Possible below): true exactly
-- when some assignment of the other users' specs, with the roller as `s`,
-- makes the roll exempt (Reputation.IsExempt: no other in either list).
-- Both lists must be empty under the SAME assignment, so each other user
-- needs one spec that keeps him out of both: in each list no entry, or a
-- tier-2 one the roller's own tier-1 entry drops (in an exempt assignment no
-- other tier-1 entry is listed, so only the roller's can drop it). `roller`
-- nil: not a user.
local function exemptAny(users, roller, s)
  local dropS, dropB = drops("spec", s, roller), drops("build", s, roller)
  for _, u in ipairs(users) do
    if u ~= roller then
      local out = false
      for _, t in ipairs(u.specs) do
        if (not u.spec[t] or (u.tier == 2 and dropS)) and (not u.build[t] or (u.tier == 2 and dropB)) then
          out = true
          break
        end
      end
      if not out then return false end
    end
  end
  return true
end

-- Rule 1 (Reputation.EvaluateBiggerUpgrade) under every assignment. Its
-- verdict decides each assignment through the first other of each list
-- alone (an empty list fails Rule1Reading, which covers IsExempt), so it
-- holds when, for every roller spec s, the weapon is measurable and every
-- entry that can be the first other passes Rule1Reading in both lists.
-- Evidence (design 6.1) from the spec list's candidates over every s.
local function rule1(item, readings, roller, data, ctx)
  local users = readings.users
  local tier2 = roller.tier == 2
  local margin = judgeMargin(users, data)
  local judged = {} -- the spec-list readings, every s
  for _, s in ipairs(roller.specs) do
    if not data.Specs[s] or ns.Reputation.UnmeasuredWeapon(item, s, data) then return nil end -- R53
    local copy = EverySpec.As(roller.player, s)
    for _, list in ipairs(LISTS) do
      local candidates = firstOthers(list, s, roller, users)
      if not candidates then return nil end
      local build = nil
      if list == "build" then build = ns.Build.Detect(copy, s, data) end
      for _, e in ipairs(candidates) do
        local r = ns.Reputation.Rule1Reading(copy, item, data, build, e, tier2, margin)
        if not r then return nil end
        if list == "spec" then judged[#judged + 1] = r end
      end
    end
  end

  -- rollerGain: the highest value rule 1 judged for the roller (nil for an
  -- empty slot); why: "armor" when a tier-2 roller met only tier-1 entries,
  -- else "fit" when his raw gain is real under some spec; best: the entry
  -- least favourable to the accusation (last in Rank's order).
  local rollerGain, emptySlot, allTier1, fit, best = nil, false, true, false, nil
  for _, r in ipairs(judged) do
    local v = math.max(r.rollerValue, r.rollerHigh or r.rollerValue)
    if rollerGain == nil or v > rollerGain then rollerGain = v end
    if r.gain.emptySlot then emptySlot = true end
    if r.best.tier ~= 1 then allTier1 = false end
    if ns.Fit.IsReal(r.gain, nil) then fit = true end
    if best == nil or ns.Rank.Before(best, r.best) then best = r.best end
  end
  if emptySlot then rollerGain = nil end
  local why = nil
  if tier2 and allTier1 then why = "armor" elseif fit then why = "fit" end
  return {
    type = "BIGGER_UPGRADE",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = false,
    rollerGain = rollerGain,
    best = {
      name = best.player.name, class = best.player.class, specId = best.specId,
      gainPct = best.gainPct, emptySlot = best.emptySlot, zeroCurrent = best.zeroCurrent,
    },
    why = why,
    specSource = "every",
  }
end

-- Rule 3 (Reputation.EvaluateNeedOnGreed) with the roller as `s` under an
-- assignment whose lists are both empty (verdict V0). The others' scans read
-- every spec of their class whatever spec they show, so they are shown as
-- their class's first spec: the result is that of every such assignment.
local function greedUnder(item, players, readings, roller, s, data, ctx)
  local v0 = { item = item, bySpec = {}, byBuild = {}, unscored = false, unchecked = {} }
  local group = {}
  for j, p in ipairs(players) do group[j] = p end
  for _, u in ipairs(readings.users) do
    if u ~= roller then group[u.index] = EverySpec.As(u.player, u.specs[1]) end
  end
  local copy = EverySpec.As(roller.player, s)
  group[roller.index] = copy
  return ns.Reputation.EvaluateNeedOnGreed(copy, false, group, v0, data, ctx)
end

-- Rule 3 under every assignment: no entry in any reading of any user (else
-- some assignment lists it), and then the verdict of every assignment is V0.
local function rule3(item, players, readings, roller, data, ctx)
  for _, u in ipairs(readings.users) do
    for _, t in ipairs(u.specs) do
      if u.spec[t] or u.build[t] then return nil end
    end
  end
  local gain = nil
  for _, s in ipairs(roller.specs) do
    local o = greedUnder(item, players, readings, roller, s, data, ctx)
    if not o then return nil end
    if o.rollerGain ~= nil and (gain == nil or o.rollerGain > gain) then gain = o.rollerGain end
  end
  return {
    type = "NEED_ON_GREED",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = false,
    rollerGain = gain, best = nil, why = nil,
    specSource = "every",
  }
end

-- Rule 1 under SOME assignment, over-approximated (only toward true): for
-- some roller spec s past the fixed checks, each list has an entry that can
-- be the first other (leaders, each list on its own) and passes Rule1Reading
-- at the smallest margin any verdict can have (closeMarginPts x the smallest
-- agreement multiplier; Rule1Reading only gets easier as the margin falls).
-- The lists are searched apart, so the two leaders may need different specs
-- of one player, or other users' choices that conflict: then no assignment
-- gives rule 1 and this still says true (test_possible_overapproximates_split_lists).
local function rule1Possible(item, readings, roller, data)
  local D = ns.Defaults
  local mult
  for _, m in pairs(D.agreementMultiplier) do
    if mult == nil or m < mult then mult = m end
  end
  local margin = D.closeMarginPts * (mult or 1)
  local tier2 = roller.tier == 2
  for _, s in ipairs(roller.specs) do
    if data.Specs[s] and not ns.Reputation.UnmeasuredWeapon(item, s, data) then
      local copy = EverySpec.As(roller.player, s)
      local holds = true
      for _, list in ipairs(LISTS) do
        local build = nil
        if list == "build" then build = ns.Build.Detect(copy, s, data) end
        local found = false
        for _, e in ipairs(leaders(list, s, roller, readings.users)) do
          if ns.Reputation.Rule1Reading(copy, item, data, build, e, tier2, margin) then
            found = true
            break
          end
        end
        if not found then
          holds = false
          break
        end
      end
      if holds then return true end
    end
  end
  return false
end

-- Rule 3 under SOME assignment, exactly: both lists empty needs every user to
-- show a spec with no entry in either reading; then some such spec of the
-- roller must give the offense (greedUnder).
local function rule3Possible(item, players, readings, roller, data, ctx)
  for _, u in ipairs(readings.users) do
    if u ~= roller then
      local empty = false
      for _, t in ipairs(u.specs) do
        if not u.spec[t] and not u.build[t] then empty = true break end
      end
      if not empty then return false end
    end
  end
  for _, s in ipairs(roller.specs) do
    if not roller.spec[s] and not roller.build[s] and greedUnder(item, players, readings, roller, s, data, ctx) then
      return true
    end
  end
  return false
end

local function possible(item, players, readings, roller, data, ctx)
  return rule1Possible(item, readings, roller, data) or rule3Possible(item, players, readings, roller, data, ctx)
end

local function judge(item, players, readings, roller, data, ctx)
  return {
    rule1 = rule1(item, readings, roller, data, ctx),
    rule3 = rule3(item, players, readings, roller, data, ctx),
  }
end

-- { rule1 = offense|nil, rule3 = offense|nil } for the roller's Need on
-- `item`, each rule judged under every assignment. Empty when the roller is
-- not a user, or the verdict is incomplete in every assignment (Readings).
-- Offenses are settled later (`won` false here); ctx gives time and instance.
function EverySpec.Judge(item, players, rollerGuid, data, ctx)
  ctx = ctx or {}
  local readings = EverySpec.Readings(item, players, data)
  if not readings.complete then return {} end
  local roller = userOf(readings, rollerGuid)
  if not roller then return {} end
  return judge(item, players, readings, roller, data, ctx)
end

-- See exemptAny. Exact on any group: a user not inspected shows no entry, a
-- class with no spec leaves no assignment (false).
function EverySpec.ExemptAny(item, players, rollerGuid, specId, data)
  local readings = scan(item, players, data, true)
  return exemptAny(readings.users, userOf(readings, rollerGuid), specId)
end

-- True when rule 1 or rule 3 could hold under at least one assignment.
-- Sound: true wherever some assignment gives either rule. It over-approximates
-- (rule1Possible) when one player's leaders sit in different lists under
-- different specs, or the other users' choices conflict; that slack only
-- withholds rule 2 (ruling 1 absorbs the player), never records an offense.
-- False when the verdict is incomplete in every assignment or the roller is
-- not a user: then neither rule holds anywhere.
function EverySpec.Possible(item, players, rollerGuid, data)
  local readings = EverySpec.Readings(item, players, data)
  if not readings.complete then return false end
  local roller = userOf(readings, rollerGuid)
  if not roller then return false end
  return possible(item, players, readings, roller, data, {})
end

-- One instance run's rule-2 state: an addon Reputation Run per spec (runs[s],
-- made on first use: the roller's talents show s in it) and, per GUID,
-- absorbed (ruling 1: never charged in this run) and charged (once per
-- player per run).
function EverySpec.NewRun()
  return { runs = {}, absorbed = {}, charged = {} }
end

-- Design 6.1 and R52 under every spec: the entry point for a Need. Returns at
-- most one offense, rule 1, else rule 3, else rule 2 (TWO_SPECS):
-- 1. Judge (rules 1 and 3 under every assignment).
-- 2. Ruling 1: a Need that rule 1 or 3 holds on under some assignment
--    (Possible) absorbs the player's rule 2 for the run.
-- 3. Unless absorbed or charged, the Need is stored in the Run of each roller
--    spec s that no assignment makes exempt (Run:Add on the roller as s).
-- 4. Rule 2 holds under every spec once every one of those Runs has fired:
--    charged on this Need, once per player per run.
-- Nothing is stored or judged when the verdict is incomplete in every
-- assignment or the roller is not a user. The readings are made once and
-- shared, so no step adds a Rank.Evaluate call.
-- cache (optional, final review M6): a table the caller keeps for one roll's
-- verdict. The readings do not depend on the roller, so the first Need makes
-- them and every later Need judged with the same cache, item, group and data
-- reuses them; another item, group or data makes them afresh.
local function readingsFor(cache, item, players, data)
  if type(cache) ~= "table" then return EverySpec.Readings(item, players, data) end
  if cache.readings == nil or cache.item ~= item or cache.players ~= players or cache.data ~= data then
    cache.item, cache.players, cache.data = item, players, data
    cache.readings = EverySpec.Readings(item, players, data)
  end
  return cache.readings
end

function EverySpec.EvaluateRoll(run, item, players, rollerGuid, data, ctx, cache)
  ctx = ctx or {}
  local readings = readingsFor(cache, item, players, data)
  if not readings.complete then return nil end
  local roller = userOf(readings, rollerGuid)
  if not roller then return nil end
  local j = judge(item, players, readings, roller, data, ctx)
  if j.rule1 or j.rule3 or (not run.absorbed[rollerGuid] and not run.charged[rollerGuid]
      and possible(item, players, readings, roller, data, ctx)) then
    run.absorbed[rollerGuid] = true
  end
  local twoSpecs = nil
  if not run.absorbed[rollerGuid] and not run.charged[rollerGuid] then
    for _, s in ipairs(roller.specs) do
      if not exemptAny(readings.users, roller, s) then
        run.runs[s] = run.runs[s] or ns.Reputation.NewRun()
        run.runs[s]:Add(EverySpec.As(roller.player, s), item, data, ctx)
      end
    end
    local all = true
    for _, s in ipairs(roller.specs) do
      if not (run.runs[s] and run.runs[s].fired[rollerGuid]) then all = false break end
    end
    if all then
      run.charged[rollerGuid] = true
      twoSpecs = {
        type = "TWO_SPECS",
        itemName = item.name, itemLink = item.link,
        time = ctx.time, instance = ctx.instance, won = false,
        rollerGain = nil, best = nil, why = nil,
        specSource = "every",
      }
    end
  end
  return j.rule1 or j.rule3 or twoSpecs
end

-- Master-loot design 4.2 for a recipient who cannot use the item: under every
-- assignment each list has a first entry and every one passes the award
-- reading. firstOthers with no roller gives, per list, nil when some
-- assignment leaves the list empty, else the entries first under some
-- assignment. Evidence: the spec list's candidate least favourable to the
-- record (last in Rank's order), as rule1 picks it.
local function awardRule(item, readings, data, ctx)
  local users = readings.users
  local margin = judgeMargin(users, data)
  local best = nil
  for _, list in ipairs(LISTS) do
    local candidates = firstOthers(list, nil, nil, users)
    if not candidates or #candidates == 0 then return nil end
    for _, e in ipairs(candidates) do
      if not ns.Reputation.AwardReading(e, data, margin) then return nil end
      if list == "spec" and (best == nil or ns.Rank.Before(best, e)) then best = e end
    end
  end
  return {
    type = "BIGGER_UPGRADE",
    itemName = item.name, itemLink = item.link,
    time = ctx.time, instance = ctx.instance, won = false,
    rollerGain = 0,
    best = {
      name = best.player.name, class = best.player.class, specId = best.specId,
      gainPct = best.gainPct, emptySlot = best.emptySlot, zeroCurrent = best.zeroCurrent,
    },
    why = "unusable",
    specSource = "every",
  }
end

-- Master-loot design 4.2 and 6.6: the offense of a master-loot award of
-- `item` to `recipientGuid`, or nil. A recipient who can use the item is
-- judged as rule 1's roller (rule1, unchanged); one in `players` who cannot,
-- by awardRule; one not in `players` never. nil too when the readings are
-- incomplete. cache: as EvaluateRoll's (readingsFor). Touches no run state.
function EverySpec.JudgeAward(item, players, recipientGuid, data, ctx, cache)
  ctx = ctx or {}
  local present = false
  for _, p in ipairs(players or {}) do
    if recipientGuid ~= nil and p.guid == recipientGuid then present = true break end
  end
  if not present then return nil end
  local readings = readingsFor(cache, item, players, data)
  if not readings.complete then return nil end
  local roller = userOf(readings, recipientGuid)
  if roller then return rule1(item, readings, roller, data, ctx) end
  return awardRule(item, readings, data, ctx)
end
