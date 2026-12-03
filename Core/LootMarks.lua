local _, ns = ...

-- Per-player gains and the loot recap's display-only "Needed" marks (design
-- section 5, "Where the recap's Needed test comes from"). Pure: it judges the
-- snapshot and verdict taken when a roll opened. Marks are never stored in
-- reputation, shared or posted.
local LootMarks = {}
ns.LootMarks = LootMarks

-- Every player in snapshot order with what the item would do for them:
-- { guid, name, class, gainPct|nil, specId|nil, guess, buildGainPct|nil,
--   canUse, emptySlot }. A player who can use it but can't be judged
-- (uninspected, no usable spec) has gainPct nil and canUse true; an empty
-- slot also has gainPct nil, with emptySlot true.
function LootMarks.Gains(item, players, data)
  local rows = {}
  for _, p in ipairs(players) do
    local g = ns.Rank.PlayerGain(p, item, data)
    rows[#rows + 1] = {
      guid = p.guid, name = p.name, class = p.class,
      gainPct = g and g.gainPct or nil, specId = g and g.specId or nil,
      guess = g and g.guess or false, buildGainPct = g and g.buildGainPct or nil,
      canUse = ns.Eligibility.CanUse(p, item, data),
      emptySlot = g and g.emptySlot or false,
    }
  end
  return rows
end

-- The best other player's gain, by fit-adjusted value (an empty slot is
-- math.huge). Like the verdict's lists (R51), a tier-2 wearer is passed over
-- when a tier-1 player has a real upgrade. { player, gain } or nil.
local function bestOther(rollerGuid, item, players, data)
  local others, tier1Real = {}, false
  for _, p in ipairs(players) do
    if p.guid ~= rollerGuid then
      local g = ns.Rank.PlayerGain(p, item, data)
      if g then
        others[#others + 1] = { player = p, gain = g }
        if g.tier == 1 and g.real then tier1Real = true end
      end
    end
  end
  local best
  for _, o in ipairs(others) do
    if not (tier1Real and o.gain.tier == 2) and (not best or o.gain.value > best.gain.value) then
      best = o
    end
  end
  return best
end

-- True when some spec of the roller's class (any, declared or not) gains a
-- real upgrade from the item. An unmeasurable spec means unsure: it counts as
-- a gain, so no greed mark rests on it.
local function classGains(roller, item, data)
  local D = ns.Defaults
  for specId, spec in pairs(data.Specs) do
    if spec.class == roller.class then
      local r = ns.Rank.GainRange(roller, item, specId, nil, data)
      if r.value == nil or r.value >= D.realUpgradePct - D.tolerance then return true end
    end
  end
  return false
end

-- Whether the verdict lists anyone (`others`: anyone but the roller) or the
-- roller (`roller`) with a real upgrade, by spec or build.
local function listed(rollerGuid, verdict)
  local others, roller = false, false
  for _, list in ipairs({ verdict.bySpec or {}, verdict.byBuild or {} }) do
    for _, e in ipairs(list) do
      if e.player.guid == rollerGuid then roller = true else others = true end
    end
  end
  return others, roller
end

-- nil | { kind = "bigger"|"greed", guess = bool, best = { guid, name, gainPct } | nil,
--   value, poorFit }. value and poorFit ("bigger" only; final review 4): the roller's
-- fit-adjusted gain the rule judged, and whether a poor stat fit put it below the
-- raw gain the roller's Gains row shows, so the page can word the mark to match.
-- "bigger": the roller's gain is under rollerMaxPct, the best other's reaches
-- bigUpgradePct, and their gap exceeds the verdict's close-call margin (the
-- comparison consensusClose makes). "greed": no spec of the roller's class
-- gains realUpgradePct and nobody else has a real upgrade. No mark when the
-- item has an effect we can't score, when anyone it suits went unchecked, when
-- the roller isn't in `players` or can't use the item, or when the verdict
-- lists the roller (a real upgrade by spec or, R48, by build alone: the posted
-- line names him, so the page must not contradict it). Tolerance favours the
-- roller on the roller's gain and the gap, as Reputation's rule 1 does.
function LootMarks.For(rollerGuid, players, verdict, data)
  local D = ns.Defaults
  if verdict.unscored or #verdict.unchecked > 0 then return nil end
  local othersListed, rollerListed = listed(rollerGuid, verdict)
  if rollerListed then return nil end
  local roller
  for _, p in ipairs(players) do
    if p.guid == rollerGuid then roller = p break end
  end
  if not roller then return nil end
  local item = verdict.item
  local mine = ns.Rank.PlayerGain(roller, item, data)
  if not mine then return nil end

  local best = bestOther(rollerGuid, item, players, data)
  if best then
    local bv = best.gain.value
    -- R51: an item that is tier 1 for the roller and tier 2 for the best
    -- other is not marked.
    local armorOk = not (mine.tier == 1 and best.gain.tier == 2)
    if armorOk and mine.value < D.rollerMaxPct - D.tolerance
        and bv >= D.bigUpgradePct - D.tolerance
        and bv - mine.value > verdict.margin + D.tolerance then
      -- poorFit: the fit-adjusted value the rule judged is below what the roller's
      -- Gains row shows (R33: min(gainPct, 0), or 0 for an empty slot)
      local poorFit = (mine.emptySlot and mine.value ~= math.huge)
        or (mine.gainPct ~= nil and mine.value < mine.gainPct)
      return {
        kind = "bigger", guess = mine.guess or best.gain.guess, value = mine.value, poorFit = poorFit and true or false,
        best = { guid = best.player.guid, name = best.player.name, gainPct = best.gain.gainPct },
      }
    end
  end

  if not othersListed and not classGains(roller, item, data) then
    return { kind = "greed", guess = false, best = nil }
  end
  return nil
end
