local _, ns = ...

-- Design 6.1 (owner, 2026-12-06): a Need is judged under every spec of the
-- class. An assignment gives each player who can use the item (a "user") one
-- spec of their class, every one judged as if their talents showed it; a
-- rule holds under every spec when it gives an offense under every
-- assignment. This file never enumerates assignments: it reasons per player
-- from one-player Rank.Evaluate readings (at most one per spec per user, no
-- group evaluation), exactly as the rule code would decide each assignment.
-- tests/core/everyspec_oracle.lua enumerates them and is the reference.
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

-- The per-Need readings every rule here works from, computed once per item
-- and group (they do not depend on the roller). users: one per player who can
-- use the item, in group order: { player, index, tier, specs, spec = { [t] =
-- entry or false }, build = { [t] = entry or false } }, where the entries are
-- the bySpec / byBuild entry of a one-player Rank.Evaluate of the player as
-- spec t (false: no real upgrade). Alone, Rank keeps a real entry whatever its
-- tier; in a group, finalize drops a tier-2 one when the list holds a tier-1
-- real one. The tier belongs to the player, not the spec.
-- complete = false when the verdict of every assignment is incomplete: an
-- effect NeedSense cannot score, a user not inspected, or a user whose class
-- has no spec (no assignment exists). The readings are then not made.
function EverySpec.Readings(item, players, data)
  local out = { users = {}, complete = item.unscoredEffect ~= true }
  if not out.complete then return out end
  for j, p in ipairs(players or {}) do
    if ns.Eligibility.CanUse(p, item, data) then
      local specs = EverySpec.SpecsOf(p.class, data)
      if not p.inspected or #specs == 0 then
        out.complete = false
        return out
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

local LISTS = { "spec", "build" }

-- Ruling 2: rule 1's fallback-path margin (both readings take the spec
-- list's, as in EvaluateBiggerUpgrade) is closeMarginPts x the largest
-- agreement multiplier among every entry that can appear in the spec list
-- (in some assignment). Each verdict's own margin (Rank.ConsensusMargin, its
-- top two) is never larger, so this can only err toward recording nothing.
-- A tier-1 real entry always appears; a tier-2 one only where every other
-- user can show no tier-1 real entry. (Under today's Defaults it never
-- decides: rule 1 needs the roller under 5 and the best other at 15 or more,
-- a gap above 10.)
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

-- The entries that are the roller's first other in `list` under some
-- assignment with the roller as `s`, or nil when some assignment leaves no
-- other in the list (exempt for that reading: no offense). `drop`: the
-- roller's own tier-1 real entry drops every tier-2 one.
local function firstOthers(list, s, roller, users)
  local mine = roller[list][s]
  local drop = mine and roller.tier == 1 or false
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

-- Rule 3 (Reputation.EvaluateNeedOnGreed) under every assignment: no entry in
-- any reading of any user (else some assignment lists it), and then the
-- verdict of every assignment is V0. The others' scans read every spec of
-- their class whatever spec they show, so the rule is run once per roller
-- spec, the others shown as their class's first spec.
local function rule3(item, players, readings, roller, data, ctx)
  for _, u in ipairs(readings.users) do
    for _, t in ipairs(u.specs) do
      if u.spec[t] or u.build[t] then return nil end
    end
  end
  local v0 = { item = item, bySpec = {}, byBuild = {}, unscored = false, unchecked = {} }
  local others = {}
  for _, u in ipairs(readings.users) do
    if u ~= roller then others[u.index] = EverySpec.As(u.player, u.specs[1]) end
  end
  local gain = nil
  for _, s in ipairs(roller.specs) do
    local group = {}
    for j, p in ipairs(players) do group[j] = others[j] or p end
    local copy = EverySpec.As(roller.player, s)
    group[roller.index] = copy
    local o = ns.Reputation.EvaluateNeedOnGreed(copy, false, group, v0, data, ctx)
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

-- { rule1 = offense|nil, rule3 = offense|nil } for the roller's Need on
-- `item`, each rule judged under every assignment. Empty when the roller is
-- not a user, or the verdict is incomplete in every assignment (Readings).
-- Offenses are settled later (`won` false here); ctx gives time and instance.
function EverySpec.Judge(item, players, rollerGuid, data, ctx)
  ctx = ctx or {}
  local readings = EverySpec.Readings(item, players, data)
  if not readings.complete then return {} end
  local roller
  for _, u in ipairs(readings.users) do
    if u.player.guid == rollerGuid then roller = u break end
  end
  if not roller then return {} end
  return {
    rule1 = rule1(item, readings, roller, data, ctx),
    rule3 = rule3(item, players, readings, roller, data, ctx),
  }
end
