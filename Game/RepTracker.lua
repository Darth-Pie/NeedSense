local addonName, ns = ...

-- The reputation tracker's game side (reputation tracker design 6.2, 6.3): the load of
-- NeedSenseDB.reputation and the gate every recorded offense goes through. The store's
-- writers are Core/RepStore.lua's; this file calls them.
--
-- Inputs that write NeedSenseDB.reputation from here:
--   ADDON_LOADED: NeedSenseDB.reputation = RepStore.Init(saved), then RepStore.Fade
--     (Init does not fade).
--   Recorded(guid, name, class, offense) -> bool: Game/LootLog.lua calls it when a
--     judged Need's roll settles (design 6.2), with name and class from the roll's
--     snapshot. It stores through RepStore.Record only when all hold at that moment:
--     the tracker is on (ns.Defaults.reputation), guid is not the user's own
--     (UnitGUID("player")), and offense.time > clearedAt (ruling 6: clearedAt starts
--     at 0 and lives in memory; strict, so a Need in the same second as a clear is
--     dropped). LootLog sets the Loot page's mark whatever this decides.
-- Store() -> the store, or nil before ADDON_LOADED: for readers.
-- Nothing here sends anything anywhere.
local RepTracker = {}
ns.RepTracker = RepTracker

local loaded = false
local clearedAt = 0 -- time() of the last clear (ruling 6); memory only

local function now()
  if type(time) == "function" then return time() end
end

local function store()
  if not loaded or type(NeedSenseDB) ~= "table" then return nil end
  local db = NeedSenseDB.reputation
  if type(db) ~= "table" or type(db.players) ~= "table" then return nil end
  return db
end

function RepTracker.Store() return store() end

function RepTracker.Recorded(guid, name, class, offense)
  if not ns.Defaults.reputation or type(offense) ~= "table" then return false end
  if guid == UnitGUID("player") then return false end
  if type(offense.time) ~= "number" or not (offense.time > clearedAt) then return false end
  local db, t = store(), now()
  if not db or not t then return false end
  return ns.RepStore.Record(db, guid, name, class, offense, t)
end

ns.Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  NeedSenseDB.reputation = ns.RepStore.Init(NeedSenseDB.reputation)
  local t = now()
  if t then ns.RepStore.Fade(NeedSenseDB.reputation, t) end
  loaded = true
end)
