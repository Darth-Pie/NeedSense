local _, ns = ...

-- Inspect queue and gear/spec cache, keyed by GUID.
--
-- Get(guid) -> { at=, specID=number|nil, items={ [EQUIP]=Item }, complete=bool } | nil
--   The LIVE cache entry, SHARED and read-only: callers must copy it (the Players
--   task deep-copies). `at` is GetTime() when the gear was read; `specID` is nil
--   when unknown (a spec ID of 0 is stored as nil). `complete` is true only once
--   every equipped slot has been read. A slot with an item ID but no link yet is
--   unread, never empty (P19): the read stays incomplete and the member is read
--   again after inspectRetrySec.
--   While a re-read's items are still being read, or if it ends incomplete, Get
--   keeps returning the previous complete entry (P21); the new entry replaces it
--   only once complete. With no previous complete entry, a first read is visible
--   at once with complete = false and its `items` fill in as ItemReader answers.
-- Current(guid) -> bool: true only when the entry Get returns is complete, its
--   gear is not known to have changed (UNIT_INVENTORY_CHANGED or the player's
--   equipment event not yet read back), no change seen in combat is held for
--   the member's roster unit (while a change is held, a member whose unit
--   cannot be found or read counts as changed, and so does every member while
--   a held unit is no roster member's unit or the roster waits on a rebuild),
--   no re-read of it is running, and it is no older than inspectStaleSec. In
--   each other case Get may still return a complete entry (P21): good enough
--   for advice, not for a lasting record (final review C1, final fixes 2 and
--   3; Players.Build's gearStale). Reads existing state only.
-- Pending(guid) -> bool: true while the GUID is queued, its NotifyInspect is in
--   flight, or its item reads are running.
-- OnUpdate(fn): fn() runs whenever a cache entry is added, replaced, completed or
--   dropped (each under pcall; errors go to geterrorhandler()).
-- Refresh(): reads the player's own gear directly if needed, queues every other
--   roster member whose entry is missing, incomplete, stale (gear changed) or
--   older than inspectStaleSec, then runs the queue. Called on roster change,
--   load-in and when combat ends (P22).
--
-- Queue (P18, P20): GUIDs in order, each with a not-before time. One NotifyInspect
-- at a time, at least inspectGapSec apart, never in combat. The unit token is
-- looked up in the current roster when used; a GUID that has left is dropped.
-- A member who can't be inspected now waits inspectRetrySec without blocking the
-- others. A request with no matching INSPECT_READY within inspectRetrySec is
-- abandoned and the member retried after inspectRetrySec. INSPECT_READY for any
-- other GUID (other addons inspect too, client notes #4) is ignored.
-- While the game's Inspect window is open (InspectFrame:IsShown(), existence-checked)
-- the queue calls neither NotifyInspect nor ClearInspectPlayer and looks again
-- after inspectRetrySec.
-- ns.Defaults.inspectGapSec / inspectStaleSec / inspectRetrySec are read at call time.
local Inspect = {}
ns.Inspect = Inspect

-- Inventory slot -> EQUIP. Slots 4 (shirt) and 19 (tabard) are ignored.
local SLOTS = {
  { 1, "HEAD" }, { 2, "NECK" }, { 3, "SHOULDER" }, { 15, "BACK" }, { 5, "CHEST" },
  { 9, "WRIST" }, { 10, "HANDS" }, { 6, "WAIST" }, { 7, "LEGS" }, { 8, "FEET" },
  { 11, "FINGER1" }, { 12, "FINGER2" }, { 13, "TRINKET1" }, { 14, "TRINKET2" },
  { 16, "MAINHAND" }, { 17, "OFFHAND" }, { 18, "RANGED" },
}

local cache = {}      -- guid -> entry (what Get returns)
local reads = {}      -- guid -> entry whose item reads are still in flight
local stale = {}      -- guid -> true: gear changed since the entry was read
local queue = {}      -- { { guid=, notBefore= }, ... } in queue order
local queued = {}     -- guid -> its queue record
local inflight = nil  -- { guid=, dirty=bool }: the NotifyInspect awaiting INSPECT_READY
local lastNotify = nil -- GetTime() of the last NotifyInspect
local nextWake = nil  -- due time of the earliest pending pump timer
local selfRetry = false -- a timed re-read of the player's own gear is pending
local equipmentEvent = false -- PLAYER_EQUIPMENT_CHANGED registered
local listeners = {}  -- OnUpdate callbacks

local function report(err) geterrorhandler()(err) end

local function notify()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then report(err) end
  end
end

local function retrySec() return ns.Defaults.inspectRetrySec end

local function selfGuid() return UnitGUID("player") end

-- The game's own Inspect window is open (existence-checked): the queue must not
-- switch or blank what the user is looking at.
local function inspectWindowOpen()
  local f = InspectFrame
  return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() and true or false
end

local function clearInspect()
  if inspectWindowOpen() then return end -- the user's inspect, not ours to clear
  if ClearInspectPlayer then ClearInspectPlayer() end
end

local function specOrNil(id)
  if type(id) == "number" and id ~= 0 then return id end
end

local function playerSpec()
  if not GetSpecialization or not GetSpecializationInfo then return nil end
  local index = GetSpecialization()
  if not index or index == 0 then return nil end
  return specOrNil((GetSpecializationInfo(index)))
end

-- The synchronous part of a read: `unit`'s slot links, whether any slot has an
-- item ID but no link yet (unread, P19), and when (GetTime()).
local function snapshot(unit, specID)
  local links, unread = {}, false
  for _, s in ipairs(SLOTS) do
    local link = GetInventoryItemLink(unit, s[1])
    if link then
      links[#links + 1] = { equip = s[2], link = link }
    elseif GetInventoryItemID and GetInventoryItemID(unit, s[1]) then
      unread = true
    end
  end
  return { at = GetTime(), specID = specID, links = links, unread = unread }
end

-- Reads a snapshot's links through ItemReader into a fresh entry for `guid`.
-- The entry is cached at once only when there is no previous complete entry;
-- otherwise it replaces that one once complete (P21). onIncomplete() runs once
-- if a slot is unread, an item read fails, or (emptyFails, P23) no slot holds
-- anything at all; a GUID that was stale then stays stale. A newer read for the
-- guid supersedes.
local function readItems(guid, snap, emptyFails, onIncomplete)
  local entry = { at = snap.at, specID = snap.specID, items = {}, complete = false }
  local previous = cache[guid]
  local shownAtOnce = not (previous and previous.complete)
  if shownAtOnce then cache[guid] = entry end
  local wasStale = stale[guid]
  stale[guid] = nil
  reads[guid] = entry

  local links = snap.links
  local left = #links + 1 -- +1: callbacks may run synchronously
  local failed = snap.unread or (emptyFails and #links == 0)
  local function oneDone()
    left = left - 1
    if left > 0 or reads[guid] ~= entry then return end
    reads[guid] = nil
    if failed then
      -- any previous complete entry stays (P21); if its gear was outdated it
      -- still is, so it stays stale until a read completes (the self retry
      -- relies on this)
      if wasStale then stale[guid] = true end
      onIncomplete()
    else
      entry.complete = true
      cache[guid] = entry
      notify()
    end
  end
  for _, l in ipairs(links) do
    ns.ItemReader.Read(l.link, function(item)
      if reads[guid] ~= entry then return end
      if item then entry.items[l.equip] = item else failed = true end
      oneDone()
    end)
  end
  if shownAtOnce then notify() end
  oneDone()
end

local function needsRead(guid)
  if reads[guid] then return false end
  local e = cache[guid]
  return not e or not e.complete or stale[guid] == true
    or GetTime() - e.at > ns.Defaults.inspectStaleSec
end

local function enqueue(guid, delay)
  if queued[guid] or (inflight and inflight.guid == guid) then return end
  local rec = { guid = guid, notBefore = GetTime() + delay }
  queued[guid] = rec
  queue[#queue + 1] = rec
end

local pump, wake

-- Runs the pump; on an error the queue tries again after inspectRetrySec.
local function safePump()
  local ok, err = pcall(pump)
  if not ok then
    report(err)
    local okWake, errWake = pcall(function() wake(retrySec()) end)
    if not okWake then report(errWake) end
  end
end

-- Schedules a pump in `delay` s unless one is already due by then.
wake = function(delay)
  local due = GetTime() + delay
  if nextWake and nextWake <= due then return end
  nextWake = due
  C_Timer.After(delay, function()
    if nextWake == due then nextWake = nil end
    safePump()
  end)
end

local function readSelf()
  local guid = selfGuid()
  if not guid then return end
  readItems(guid, snapshot("player", playerSpec()), false, function()
    if selfRetry then return end
    selfRetry = true
    C_Timer.After(retrySec(), function()
      selfRetry = false
      local ok, err = pcall(function()
        if needsRead(guid) then readSelf() end
      end)
      if not ok then report(err) end
    end)
  end)
end

-- After a matching INSPECT_READY: the inspected member's snapshot, or nil when
-- there is nothing to read (left the group, or the roster is out of date).
-- Synchronous, so it runs before ClearInspectPlayer.
local function snapshotInspected(guid)
  local m = ns.Roster.Members()[guid]
  if not m then return nil end -- left the group: dropped
  local unit = m.unit
  local now = UnitGUID(unit)
  if not ns.Addon.Readable(now) or now ~= guid then -- roster out of date, or secret in combat: later
    enqueue(guid, retrySec())
    return nil
  end
  return snapshot(unit, specOrNil(GetInspectSpecialization(unit)))
end

-- Runs after ClearInspectPlayer: item reads may fail synchronously and pump.
local function readInspected(req, snap)
  local guid = req.guid
  readItems(guid, snap, true, function()
    enqueue(guid, retrySec())
    safePump()
  end)
  if req.dirty then -- gear changed while we waited: read again
    stale[guid] = true
    enqueue(guid, 0)
  end
end

-- true when NotifyInspect was sent for rec; false when the member must wait.
local function tryInspect(rec, unit)
  local now = UnitGUID(unit)
  if not ns.Addon.Readable(now) or now ~= rec.guid or not CanInspect(unit)
    or not CheckInteractDistance(unit, 1) then
    rec.notBefore = GetTime() + retrySec()
    return false
  end
  local req = { guid = rec.guid }
  lastNotify = GetTime()
  NotifyInspect(unit)
  -- the timeout is armed before inflight is set: a throw leaves neither
  C_Timer.After(retrySec(), function()
    if inflight ~= req then return end
    -- no answer (P18): give up on this request, retry the member later
    inflight = nil
    local ok, err = pcall(function()
      clearInspect()
      enqueue(req.guid, retrySec())
    end)
    if not ok then report(err) end
    safePump()
  end)
  inflight = req
  return true
end

pump = function()
  if inflight or InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED resumes
  if inspectWindowOpen() then -- the user is inspecting: look again later
    if #queue > 0 then wake(retrySec()) end
    return
  end
  local now = GetTime()
  local gap = ns.Defaults.inspectGapSec
  if lastNotify and now < lastNotify + gap then
    wake(lastNotify + gap - now)
    return
  end
  local members, me = ns.Roster.Members(), selfGuid()
  local soonest
  local i = 1
  while i <= #queue do
    local rec = queue[i]
    local m = members[rec.guid]
    if not m or rec.guid == me or m.unit == "player" then
      table.remove(queue, i) -- left the group (or self): dropped silently
      queued[rec.guid] = nil
    else
      if rec.notBefore <= now then
        local ok, started = pcall(tryInspect, rec, m.unit)
        if not ok then
          report(started)
          rec.notBefore = now + retrySec()
        elseif started then
          table.remove(queue, i)
          queued[rec.guid] = nil
          return
        end
      end
      if not soonest or rec.notBefore < soonest then soonest = rec.notBefore end
      i = i + 1
    end
  end
  if soonest then wake(soonest - now) end
end

function Inspect.Get(guid) return cache[guid] end

-- Units whose gear changed while their GUID was secret (in combat, run 4):
-- handled once combat ends.
local changedInCombat = {}

-- true when `unit` is the unit of a member of the current roster.
local function rosterUnit(unit, members)
  for _, m in pairs(members) do
    if ns.Addon.Readable(m.unit) and m.unit == unit then return true end
  end
  return false
end

-- True while a change held for combat's end may be this member's. Every
-- member counts as changed while the roster waits on a rebuild (it is an older
-- roster then) or while a held unit is no current member's unit (the client
-- named the member by another token): the change could be anyone's (final
-- fix 3). Otherwise: the member's roster unit is held, or its unit cannot be
-- found or read.
local function changeHeld(guid)
  if next(changedInCombat) == nil then return false end
  if ns.Roster.Waiting() then return true end
  local members = ns.Roster.Members()
  for unit in pairs(changedInCombat) do
    if not rosterUnit(unit, members) then return true end
  end
  local m = members[guid]
  local unit = m and m.unit
  if not ns.Addon.Readable(unit) then return true end
  return changedInCombat[unit] == true
end

function Inspect.Current(guid)
  local e = cache[guid]
  if not e or e.complete ~= true or stale[guid] then return false end
  if reads[guid] then return false end -- a re-read is running: readItems has cleared `stale` meanwhile
  if changeHeld(guid) then return false end -- seen in combat, flagged only when combat ends (final fix 2)
  return GetTime() - e.at <= ns.Defaults.inspectStaleSec
end

function Inspect.Pending(guid)
  return queued[guid] ~= nil or (inflight ~= nil and inflight.guid == guid) or reads[guid] ~= nil
end

function Inspect.OnUpdate(fn) listeners[#listeners + 1] = fn end

-- Drops what is known about GUIDs that left the roster (never the player's own),
-- so a member who rejoins is inspected afresh.
local function dropLeavers(members, me)
  local dropped = false
  for _, t in ipairs({ cache, stale, reads }) do
    local gone = {}
    for guid in pairs(t) do
      if not members[guid] and guid ~= me then gone[#gone + 1] = guid end
    end
    for _, guid in ipairs(gone) do t[guid] = nil end
    if t == cache and #gone > 0 then dropped = true end
  end
  if dropped then notify() end
end

function Inspect.Refresh()
  local members, me = ns.Roster.Members(), selfGuid()
  if inflight and not members[inflight.guid] then -- the inspected member left
    inflight = nil
    clearInspect()
  end
  dropLeavers(members, me)
  local guids = {}
  for guid in pairs(members) do guids[#guids + 1] = guid end
  table.sort(guids) -- a stable queue order
  for _, guid in ipairs(guids) do
    if guid == me or members[guid].unit == "player" then
      -- always: a spec swap fires no equipment event
      if not reads[guid] then readSelf() end
    elseif needsRead(guid) then
      enqueue(guid, 0)
    end
  end
  safePump()
end

ns.Roster.OnChange(Inspect.Refresh)
ns.Addon.On("PLAYER_ENTERING_WORLD", Inspect.Refresh)
-- After combat: resume the queue, and re-queue entries that aged meanwhile (P22).
ns.Addon.On("PLAYER_REGEN_ENABLED", Inspect.Refresh)

ns.Addon.On("INSPECT_READY", function(guid)
  local req = inflight
  if not req or req.guid ~= guid then return end -- not ours (client notes #4)
  inflight = nil
  -- read everything synchronous, clear, and only then let anything pump:
  -- a pump before the clear could start the next inspect and have it cleared
  local ok, snap = pcall(snapshotInspected, guid)
  if not ok then
    report(snap)
    snap = nil
    enqueue(guid, retrySec())
  end
  local okClear, errClear = pcall(clearInspect)
  if not okClear then report(errClear) end
  if snap then
    local okRead, errRead = pcall(readInspected, req, snap)
    if not okRead then
      report(errRead)
      enqueue(guid, retrySec())
    end
  end
  safePump()
end)

local function invalidate(guid)
  stale[guid] = true
  if inflight and inflight.guid == guid then inflight.dirty = true end
  enqueue(guid, 0)
  safePump()
end

local function onInventoryChanged(unit)
  local guid = UnitGUID(unit)
  if not guid then return end
  if not ns.Addon.Readable(guid) then
    if ns.Addon.Readable(unit) then changedInCombat[unit] = true end
    return
  end
  if guid == selfGuid() then
    -- PLAYER_EQUIPMENT_CHANGED covers the player when the client has it
    if not equipmentEvent then
      stale[guid] = true
      readSelf()
    end
  elseif ns.Roster.Members()[guid] then
    invalidate(guid)
  end
end

ns.Addon.On("UNIT_INVENTORY_CHANGED", onInventoryChanged)
ns.Addon.On("PLAYER_REGEN_ENABLED", function()
  local units = changedInCombat
  changedInCombat = {}
  for unit in pairs(units) do onInventoryChanged(unit) end
end)

-- false when the client rejects the event (P47): UNIT_INVENTORY_CHANGED covers the player
equipmentEvent = ns.Addon.On("PLAYER_EQUIPMENT_CHANGED", function()
  local guid = selfGuid()
  if not guid then return end
  stale[guid] = true
  readSelf()
end)
