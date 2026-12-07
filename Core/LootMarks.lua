local _, ns = ...

-- Per-player gains for the loot log's gains line (Game/LootLog.lua stores them
-- per roll; the Loot page shows them, guessed specs with "?"). Pure: it judges
-- the snapshot taken when a roll opened. The Loot page's marks are not made
-- here: they come from the offenses the every-spec judge finds (reputation
-- tracker design 6.2).
local LootMarks = {}
ns.LootMarks = LootMarks

-- Every player in snapshot order with what the item would do for them:
-- { guid, name, class, gainPct|nil, specId|nil, guess, buildGainPct|nil,
--   canUse, emptySlot, source }. A player who can use it but can't be judged
-- (uninspected, no usable spec) has gainPct nil and canUse true; an empty
-- slot also has gainPct nil, with emptySlot true. source is where the spec
-- came from: "guess" when NeedSense guessed it, else the Player's
-- lootSpecSource ("talents", "user", "declared"); the Report link's data.
function LootMarks.Gains(item, players, data)
  local rows = {}
  for _, p in ipairs(players) do
    local g = ns.Rank.PlayerGain(p, item, data)
    local guess = g and g.guess or false
    rows[#rows + 1] = {
      guid = p.guid, name = p.name, class = p.class,
      gainPct = g and g.gainPct or nil, specId = g and g.specId or nil,
      guess = guess, buildGainPct = g and g.buildGainPct or nil,
      canUse = ns.Eligibility.CanUse(p, item, data),
      emptySlot = g and g.emptySlot or false,
      source = guess and "guess" or p.lootSpecSource,
    }
  end
  return rows
end
