local _, ns = ...

local Build = {}
ns.Build = Build

local function copy(t)
  local c = {}
  for k, v in pairs(t or {}) do c[k] = v end
  return c
end

-- Design 5.4 By build: the one rule for which equipped items count as
-- evidence of how the player plays (build detection and off-spec evidence,
-- ns.Evidence): blue or better (buildMinQuality) with a required level
-- within buildLevelWindow of the player's. Missing fields count as 0.
function Build.Qualifies(player, item)
  local D = ns.Defaults
  return (item.quality or 0) >= D.buildMinQuality
    and (item.reqLevel or 0) >= (player.level or 0) - D.buildLevelWindow
end

-- R47: never a build, however many items carry it. Stamina is on nearly
-- every item (R39); base armor and weapon DPS (melee and ranged) come with
-- the item type, not from its stat budget (R34).
local NEVER_BUILD = { STA = true, ARMOR = true, WEAPON_DPS = true, RANGED_DPS = true }

-- Pawn Forever bands: the weight and score tables a player of `level` reads.
-- Below Defaults.maxLevel a spec that has a leveling band reads it; at the
-- cap, with no level, a level of 0 or below (unknown: the client can report
-- 0), or with no leveling band, the spec's own tables.
function Build.Weights(spec, level)
  if level ~= nil and level > 0 and level < ns.Defaults.maxLevel and spec.levelingWeights ~= nil then
    return spec.levelingWeights, spec.levelingScores or spec.scores
  end
  return spec.weights, spec.scores
end

-- Detects a stat the player's gear stacks although the spec scores it
-- (nearly) not at all. Returns { stat = STAT, share = number } or nil.
function Build.Detect(player, specId, data)
  local D = ns.Defaults
  local spec = data.Specs[specId]
  if not spec then return nil end
  local _, bandScores = Build.Weights(spec, player.level)
  local scores = bandScores or {}

  local qualifying = 0
  local counts, totals = {}, {}
  for _, item in pairs(player.equipped or {}) do
    if Build.Qualifies(player, item) then
      qualifying = qualifying + 1
      for stat, amount in pairs(item.stats or {}) do
        local score = scores[stat]
        if not NEVER_BUILD[stat] and (score == nil or score < D.buildLowScore) then
          counts[stat] = (counts[stat] or 0) + 1
          totals[stat] = (totals[stat] or 0) + amount
        end
      end
    end
  end
  if qualifying == 0 then return nil end

  local bestStat
  for stat, count in pairs(counts) do
    if count >= D.buildMinItems then
      if not bestStat
        or count > counts[bestStat]
        or (count == counts[bestStat] and totals[stat] > totals[bestStat])
        or (count == counts[bestStat] and totals[stat] == totals[bestStat] and stat < bestStat) then
        bestStat = stat
      end
    end
  end
  if not bestStat then return nil end
  return { stat = bestStat, share = counts[bestStat] / qualifying }
end

-- Profile from any weight table (the consensus or one source's), boosted for
-- the detected build stat: weight = max(scores[stat] or 0, share) x budget,
-- where `scores` are that table's own per-budget scores. Never mutates input.
function Build.ProfileFrom(weights, caps, scores, build, data)
  local profile = { weights = copy(weights), caps = copy(caps) }
  if not build then return profile end
  local stat = data.Stats and data.Stats[build.stat]
  if not stat then return profile end
  local score = (scores or {})[build.stat] or 0
  profile.weights[build.stat] = math.max(score, build.share) * stat.budget
  profile.buildStat = build.stat
  return profile
end

-- Spec (consensus) profile for a player of `level`, boosted for the detected
-- build stat.
function Build.Profile(specId, build, data, level)
  local spec = data.Specs[specId]
  local weights, scores = Build.Weights(spec, level)
  return Build.ProfileFrom(weights, spec.caps, scores, build, data)
end
