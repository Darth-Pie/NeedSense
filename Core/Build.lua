local _, ns = ...

local Build = {}
ns.Build = Build

local function copy(t)
  local c = {}
  for k, v in pairs(t or {}) do c[k] = v end
  return c
end

-- Detects a stat the player's gear stacks although the spec scores it
-- (nearly) not at all. Returns { stat = STAT, share = number } or nil.
function Build.Detect(player, specId, data)
  local D = ns.Defaults
  local spec = data.Specs[specId]
  if not spec then return nil end
  local scores = spec.scores or {}
  local minReq = (player.level or 0) - D.buildLevelWindow

  local qualifying = 0
  local counts, totals = {}, {}
  for _, item in pairs(player.equipped or {}) do
    if (item.quality or 0) >= D.buildMinQuality and (item.reqLevel or 0) >= minReq then
      qualifying = qualifying + 1
      for stat, amount in pairs(item.stats or {}) do
        local score = scores[stat]
        if score == nil or score < D.buildLowScore then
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

-- Spec profile, boosted for the detected build stat. Never mutates data.
function Build.Profile(specId, build, data)
  local spec = data.Specs[specId]
  local profile = { weights = copy(spec.weights), caps = copy(spec.caps) }
  if not build then return profile end
  local stat = data.Stats and data.Stats[build.stat]
  if not stat then return profile end
  local score = (spec.scores or {})[build.stat] or 0
  profile.weights[build.stat] = math.max(score, build.share) * stat.budget
  profile.buildStat = build.stat
  return profile
end
