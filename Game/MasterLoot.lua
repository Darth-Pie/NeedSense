local _, ns = ...

-- Master loot (master-loot design 6.1, 6.2, 6.4): what the group's loot method
-- is, who the master looter is, and which items count.
--
-- State() -> { master = bool, looter = guid|nil, threshold = number|nil }, read
--   fresh on every call (never cached across events, so a group that switches
--   method mid-run is handled award by award).
--   master: C_PartyInfo.GetLootMethod()'s first return (called under pcall; a
--   missing function or an error reads as not master) equals
--   Enum.LootMethod.Masterlooter when that enum exists, else the number 2; or
--   it is the string "master".
--   looter: from the same call, as Classic documents its returns: in a raid
--   (IsInRaid()) the third is the raid index (unit "raid" .. n); in a party the
--   second is 0 for the player ("player"), else the party index ("party" .. n).
--   The GUID is that of the Roster.Members() member whose unit is that unit, or
--   else, when the unit's own GUID is readable and a roster member's, that GUID
--   (the roster lists the player once, as "player", though in a raid the player
--   is a raid unit too). nil when neither resolves (the roster only holds
--   readable GUIDs).
--   threshold: GetLootThreshold() when it is a function returning a number
--   (under pcall), else nil.
-- Counts(item, state) -> bool: an item counts under master loot when the state
--   is master, the item is gear (Rolls.IsGear on its slot), Bind-on-Pickup or
--   not (design 4.1.7), and its quality is a number at or above a numeric
--   threshold. A nil threshold counts nothing: an award could not be told from
--   an ordinary pickup below it.
-- LootWindowOpen() -> bool: true between this client's LOOT_OPENED and
--   LOOT_CLOSED (design 6.4: a self receive line then is the player's own loot).
-- Present(players) -> a new list of `players` without each one whose roster
--   member's unit answers UnitIsConnected(unit) == false (design 4.1.6); every
--   player is kept when UnitIsConnected is missing, and so is one the roster
--   does not hold.
--
-- Not seen on this client yet: the shape of C_PartyInfo.GetLootMethod's
-- returns under master loot, and whether GetLootThreshold exists. With either
-- unreadable, master loot is not detected, or the looter or threshold is nil
-- (docs/in-game-checklist-master-loot.md confirms each).
local MasterLoot = {}
ns.MasterLoot = MasterLoot

local function isMaster(method)
  if method == "master" then return true end
  local enum = type(Enum) == "table" and type(Enum.LootMethod) == "table" and Enum.LootMethod.Masterlooter or nil
  if enum ~= nil then return method == enum end
  return method == 2
end

local function lootMethod()
  local api = type(C_PartyInfo) == "table" and C_PartyInfo.GetLootMethod
  if type(api) ~= "function" then return nil end
  local ok, method, party, raid = pcall(api)
  if not ok then return nil end
  return method, party, raid
end

local function guidOfUnit(unit)
  if not unit then return nil end
  local members = ns.Roster.Members()
  for guid, m in pairs(members) do
    if m.unit == unit then return guid end
  end
  local guid = UnitGUID(unit)
  if ns.Addon.Readable(guid) and members[guid] then return guid end
  return nil
end

local function looterUnit(party, raid)
  if IsInRaid() then
    return type(raid) == "number" and raid > 0 and ("raid" .. raid) or nil
  end
  if party == 0 then return "player" end
  return type(party) == "number" and party > 0 and ("party" .. party) or nil
end

local function threshold()
  if type(GetLootThreshold) ~= "function" then return nil end
  local ok, q = pcall(GetLootThreshold)
  if ok and type(q) == "number" then return q end
  return nil
end

function MasterLoot.State()
  local method, party, raid = lootMethod()
  local master = isMaster(method)
  return {
    master = master,
    looter = master and guidOfUnit(looterUnit(party, raid)) or nil,
    threshold = threshold(),
  }
end

function MasterLoot.Counts(item, state)
  if not (state and state.master) or type(item) ~= "table" then return false end
  if not ns.Rolls.IsGear(item.slot) then return false end
  return type(state.threshold) == "number" and type(item.quality) == "number" and item.quality >= state.threshold
end

local windowOpen = false
ns.Addon.On("LOOT_OPENED", function() windowOpen = true end)
ns.Addon.On("LOOT_CLOSED", function() windowOpen = false end)

function MasterLoot.LootWindowOpen() return windowOpen end

function MasterLoot.Present(players)
  local out = {}
  local members = ns.Roster.Members()
  for _, p in ipairs(players or {}) do
    local m = members[p.guid]
    local offline = m ~= nil and type(UnitIsConnected) == "function" and UnitIsConnected(m.unit) == false
    if not offline then out[#out + 1] = p end
  end
  return out
end
