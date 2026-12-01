local _, ns = ...

-- Builds the Core `Player` tables from the roster, the inspect cache and the
-- session's loot-spec declarations.
--
-- Build(guid) -> Player | nil. nil for a GUID not in the roster and for a member
--   whose class isn't known yet. The Player's `equipped` SHARES the cached Items
--   (read-only for callers); use Snapshot() for tables you keep.
-- Snapshot() -> { Player... } every buildable roster member, sorted by name then
--   GUID, with everything (each Item and its `stats` included) deep-copied: later
--   changes to the roster, cache or declarations don't show through, nor do edits
--   to the snapshot reach them.
--
-- Player = { guid, name, class, level, inspected, lootSpec, lootSpecSource =
--   "talents"|"user"|"declared", talentSpec, roleUnclear, candidateSpecs, equipped }.
--   inspected is true only for a complete cache entry; an incomplete entry still
--   supplies `equipped`. talentSpec always comes from LootSpec.FromSpecID (the
--   assigned role, when the client has UnitGroupRolesAssigned, breaks shared IDs);
--   a declaration overrides lootSpec only.
local Players = {}
ns.Players = Players

local ROLES = { TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS" }

local function assignedRole(unit)
  if type(UnitGroupRolesAssigned) ~= "function" or not unit then return nil end
  return ROLES[UnitGroupRolesAssigned(unit)]
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[copy(k)] = copy(v) end
  return c
end

function Players.Build(guid)
  local m = ns.Roster.Members()[guid]
  if not m or not m.class then return nil end
  local entry = ns.Inspect.Get(guid)
  local talentSpec, roleUnclear, candidates =
    ns.LootSpec.FromSpecID(m.class, entry and entry.specID, assignedRole(m.unit), ns.Data)
  local p = {
    guid = guid, name = m.name, class = m.class, level = m.level,
    inspected = entry ~= nil and entry.complete == true,
    equipped = entry and entry.items or {},
    talentSpec = talentSpec,
  }
  local declared, source = ns.Roster.Declaration(guid)
  if declared then
    p.lootSpec, p.lootSpecSource = declared, source
    p.roleUnclear, p.candidateSpecs = false, { declared }
  else
    p.lootSpec, p.lootSpecSource = talentSpec, "talents"
    p.roleUnclear, p.candidateSpecs = roleUnclear, candidates
  end
  return p
end

function Players.Snapshot()
  local list = {}
  for guid in pairs(ns.Roster.Members()) do
    local p = Players.Build(guid)
    if p then list[#list + 1] = copy(p) end
  end
  table.sort(list, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.guid < b.guid
  end)
  return list
end
