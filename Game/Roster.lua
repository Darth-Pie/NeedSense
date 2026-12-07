local _, ns = ...

-- The group roster and the per-group session (loot-spec declarations, intro flag).
--
-- Members() -> { [guid] = { guid=, unit=, name="First Last", class=TOKEN|nil,
--   level=number|nil, leader=bool } }. It is the roster as last rebuilt (on
--   GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, and UNIT_LEVEL / UNIT_NAME_UPDATE
--   for a group unit), not a fresh scan: callers must not mutate it. A unit
--   without a GUID yet is skipped. An empty-string surname counts as none.
-- Waiting() -> bool: true while the last rebuild met a secret value (in combat) and
--   kept the roster it had; it runs again when combat ends.
-- Session() -> { id=, declarations={ [guid]={ specId=, source= } }, introDone=bool }.
--   Exactly one current session, never nil (id 1 from load). It is replaced by a
--   fresh one (id+1) on every IsInGroup() transition, before OnChange callbacks run.
-- Declare(guid, specId, source), Declaration(guid) -> specId, source (nil if unknown).
-- Clear(guid): forgets the GUID's declaration (a no-op when it has none).
-- OnChange(fn): fn() runs after every rebuild, each under pcall.
local Roster = {}
ns.Roster = Roster

local members = {}
local listeners = {}
local session = { id = 0, declarations = {}, introDone = false }
local inGroup = false

local function newSession()
  session = { id = session.id + 1, declarations = {}, introDone = false }
end

-- nil or a string NeedSense may read: not a secret value (run 4, in combat).
local function usable(v) return v == nil or ns.Addon.Readable(v) end

-- false when the unit's GUID, name or class is secret: the rebuild waits.
local function addUnit(unit, into)
  if not UnitExists(unit) then return true end
  local guid = UnitGUID(unit)
  if not usable(guid) then return false end
  if not guid or into[guid] then return true end
  local first, last = UnitName(unit)
  local _, class = UnitClass(unit)
  if not (usable(first) and usable(last) and usable(class)) then return false end
  if last == "" then last = nil end -- an empty surname is none: no trailing space
  into[guid] = {
    guid = guid,
    unit = unit,
    name = (first and last) and (first .. " " .. last) or first,
    class = class,
    level = UnitLevel(unit),
    leader = UnitIsGroupLeader(unit) and true or false,
  }
  return true
end

local waiting = false -- a rebuild met a secret value: run it again after combat

local function rebuild()
  local found = {}
  local ok = addUnit("player", found)
  local count = GetNumGroupMembers()
  if IsInRaid() then
    for i = 1, math.min(count, 40) do ok = addUnit("raid" .. i, found) and ok end
  else
    for i = 1, math.min(count - 1, 4) do ok = addUnit("party" .. i, found) and ok end
  end
  waiting = not ok
  if waiting then return end -- keep the roster it has
  members = found
  local now = IsInGroup() and true or false
  if now ~= inGroup then
    inGroup = now
    newSession()
  end
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then geterrorhandler()(err) end
  end
end

function Roster.Members() return members end
function Roster.Waiting() return waiting end
function Roster.Session() return session end

function Roster.Declare(guid, specId, source)
  session.declarations[guid] = { specId = specId, source = source }
end

function Roster.Clear(guid)
  session.declarations[guid] = nil
end

function Roster.Declaration(guid)
  local d = session.declarations[guid]
  if d then return d.specId, d.source end
end

function Roster.OnChange(fn) listeners[#listeners + 1] = fn end

newSession() -- id 1
inGroup = IsInGroup() and true or false
rebuild() -- initial scan; no listeners yet

ns.Addon.On("GROUP_ROSTER_UPDATE", rebuild)
ns.Addon.On("PLAYER_REGEN_ENABLED", function() if waiting then rebuild() end end)
ns.Addon.On("PLAYER_ENTERING_WORLD", rebuild)
-- UNIT_LEVEL and UNIT_NAME_UPDATE fire for any unit (target, nameplates); only
-- group units matter. A name read as "Unknown" is corrected on UNIT_NAME_UPDATE.
local function onGroupUnit(unit)
  if unit == "player" or (type(unit) == "string" and (unit:match("^party%d$") or unit:match("^raid%d+$"))) then
    rebuild()
  end
end
ns.Addon.On("UNIT_LEVEL", onGroupUnit)
ns.Addon.On("UNIT_NAME_UPDATE", onGroupUnit) -- fine if the client rejects it (P47)
-- GROUP_LEFT may not exist on Forever; leaving is also seen via the events above
ns.Addon.On("GROUP_LEFT", rebuild)
