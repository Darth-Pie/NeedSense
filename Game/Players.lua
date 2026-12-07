local _, ns = ...

-- Builds the Core `Player` tables from the roster, the inspect cache and the
-- session's loot-spec declarations.
--
-- Build(guid) -> Player | nil. nil for a GUID not in the roster and for a member
--   whose class isn't known yet. The Player's `equipped` SHARES the cached Items
--   (read-only for callers); use Snapshot() for tables you keep.
-- TalentGuess(guid) -> talentSpec, roleUnclear, candidateSpecs: the spec guess from talents alone, as Build gives
--   a member with no declaration, whether or not one is declared (the minimap's Auto row shows it). nil where Build
--   gives nil.
-- Snapshot() -> { Player... } every buildable roster member, sorted by name (nil as "")
--   then GUID, with everything (each Item and its `stats` included) deep-copied: later
--   changes to the roster, cache or declarations don't show through, nor do edits
--   to the snapshot reach them.
--
-- Player = { guid, name, class, level, inspected, gearStale, lootSpec, lootSpecSource =
--   "talents"|"user"|"declared", talentSpec, roleUnclear, candidateSpecs, equipped }.
--   inspected is true only for a complete cache entry; an incomplete entry still
--   supplies `equipped`. gearStale (always set here, true or false) is true
--   unless Inspect.Current says the cached gear is current: the advice reads
--   `inspected` and ignores it; the every-spec judge reads a gearStale user as
--   not inspected (final review C1). A Player without the field (core
--   fixtures) counts as current. talentSpec comes from LootSpec.FromSpecID (the
--   assigned role, when the client has UnitGroupRolesAssigned, breaks shared IDs).
--   When the spec-ID table has no entry for a non-zero ID, the client is asked
--   (GetSpecializationInfoByID, guarded and pcall'd; an answer for another class
--   is ignored) and LootSpec.FromSpecInfo maps its name and role (P41); the table
--   always wins when it has an entry. A declaration overrides lootSpec only.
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

-- P41: what the client says `specID` means, as (name, role) — role mapped to
-- "TANK"|"HEALER"|"DPS" — or nil when the API is missing, raises, gives no
-- name, or answers for another class than `class`.
local function specInfo(specID, class)
  if type(GetSpecializationInfoByID) ~= "function" then return nil end
  local ok, _, name, _, _, role, classFile = pcall(GetSpecializationInfoByID, specID)
  if not ok or type(name) ~= "string" then return nil end
  if type(classFile) == "string" and classFile ~= class then return nil end
  return name, ROLES[role]
end

-- The talent spec from the spec-ID table; when it has no entry for a non-zero
-- ID, from what the client says the ID means (P41).
local function talentSpecOf(class, specID, role)
  local talentSpec, roleUnclear, candidates = ns.LootSpec.FromSpecID(class, specID, role, ns.Data)
  if talentSpec or type(specID) ~= "number" or specID == 0 then
    return talentSpec, roleUnclear, candidates
  end
  for _, s in pairs(ns.Data.Specs) do
    for _, v in ipairs(s.class == class and s.specIds or {}) do
      if v == specID then return talentSpec, roleUnclear, candidates end -- the table knows it
    end
  end
  local name, apiRole = specInfo(specID, class)
  if not name then return talentSpec, roleUnclear, candidates end
  return ns.LootSpec.FromSpecInfo(class, name, apiRole, role, ns.Data)
end

function Players.TalentGuess(guid)
  local m = ns.Roster.Members()[guid]
  if not m or not m.class then return nil end
  local entry = ns.Inspect.Get(guid)
  return talentSpecOf(m.class, entry and entry.specID, assignedRole(m.unit))
end

function Players.Build(guid)
  local m = ns.Roster.Members()[guid]
  if not m or not m.class then return nil end
  local entry = ns.Inspect.Get(guid)
  local talentSpec, roleUnclear, candidates = Players.TalentGuess(guid)
  local p = {
    guid = guid, name = m.name, class = m.class, level = m.level,
    inspected = entry ~= nil and entry.complete == true,
    gearStale = not ns.Inspect.Current(guid),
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
    local an, bn = a.name or "", b.name or "" -- nil-safe: a nil name sorts as ""
    if an ~= bn then return an < bn end
    return a.guid < b.guid
  end)
  return list
end
