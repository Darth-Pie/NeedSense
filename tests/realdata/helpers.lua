-- Builders for the real-data suite (`lua5.1 tests/run.lua realdata`). These
-- tests run Core against the generated Data/ (NS.Data), never F.data: they
-- pin decided outcomes on the numbers the addon actually ships. When a data
-- change moves one of them, the change needs a look (and maybe a ruling),
-- not a quick edit of the expectation.
local H = {}

H.CTX = { time = 1000, instance = "Dungeon" }

function H.data()
  return { Stats = NS.Data.Stats, Classes = NS.Data.Classes, Specs = NS.Data.Specs }
end

local function merge(t, o)
  for k, v in pairs(o or {}) do t[k] = v end
  return t
end

-- A dropped item.
function H.item(o)
  return merge({ name = "Item", link = "[Item]", slot = "HEAD", stats = {}, quality = 3, reqLevel = 58,
    bop = true, unscoredEffect = false }, o)
end

-- An equipped item: blue and level 58 by default (qualifies as evidence).
function H.eq(slot, stats, o)
  return merge({ name = slot, slot = slot, stats = stats, quality = 3, reqLevel = 58 }, o)
end

local n = 0
function H.player(o)
  n = n + 1
  return merge({ guid = "Player-" .. n, name = "P" .. n, class = "MAGE", level = 60, inspected = true,
    lootSpec = "MAGE_FROST", lootSpecSource = "talents", roleUnclear = false, candidateSpecs = {},
    equipped = {} }, o)
end

-- Rank, then the three rules for `roller`: rule 1, rule 3, the verdict.
function H.judge(roller, players, item)
  local d = H.data()
  local v = NS.Rank.Evaluate(item, players, d)
  return NS.Reputation.EvaluateBiggerUpgrade(roller, true, v, d, H.CTX),
    NS.Reputation.EvaluateNeedOnGreed(roller, true, players, v, d, H.CTX), v
end

-- Sorted spec ids of a set, for readable assertions.
function H.keys(set)
  local t = {}
  for k in pairs(set) do t[#t + 1] = k end
  table.sort(t)
  return t
end

return H
