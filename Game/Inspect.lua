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

local function report(err) geterrorhandler()(err) end

local function retrySec() return ns.Defaults.inspectRetrySec end

local function selfGuid() return UnitGUID("player") end

local function clearInspect()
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

-- Reads `unit`'s equipped slots into a fresh entry for `guid`, then each link
-- through ItemReader. The entry is cached at once only when there is no previous
-- complete entry; otherwise it replaces that one once complete (P21).
-- onIncomplete() runs once if a slot stays unread (item ID without link) or an
-- item read fails. A newer read for the guid supersedes.
local function readGear(guid, unit, specID, onIncomplete)
  local entry = { at = GetTime(), specID = specID, items = {}, complete = false }
  local links, unread = {}, false
  for _, s in ipairs(SLOTS) do
    local link = GetInventoryItemLink(unit, s[1])
    if link then
      links[#links + 1] = { equip = s[2], link = link }
    elseif GetInventoryItemID and GetInventoryItemID(unit, s[1]) then
      unread = true
    end
  end
  local previous = cache[guid]
  local keepPrevious = previous ~= nil and previous.complete
  if not keepPrevious then cache[guid] = entry end
  local wasStale = stale[guid]
  stale[guid] = nil
  reads[guid] = entry

  local left, failed = #links + 1, unread -- +1: callbacks may run synchronously
  local function oneDone()
    left = left - 1
    if left > 0 or reads[guid] ~= entry then return end
    reads[guid] = nil
    if failed then
      -- the previous entry stays; it is still outdated if it was before
      if keepPrevious and cache[guid] == previous and wasStale then stale[guid] = true end
      onIncomplete()
    else
      entry.complete = true
      cache[guid] = entry
    end
  end
  for _, l in ipairs(links) do
    ns.ItemReader.Read(l.link, function(item)
      if reads[guid] ~= entry then return end
      if item then entry.items[l.equip] = item else failed = true end
      oneDone()
    end)
  end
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
  readGear(guid, "player", playerSpec(), function()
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

-- Reads the inspected member after a matching INSPECT_READY.
local function readInspected(req)
  local guid = req.guid
  local m = ns.Roster.Members()[guid]
  if not m then return end -- left the group: dropped
  local unit = m.unit
  if UnitGUID(unit) ~= guid then -- roster not rebuilt yet: try again later
    enqueue(guid, retrySec())
    return
  end
  readGear(guid, unit, specOrNil(GetInspectSpecialization(unit)), function()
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
  if UnitGUID(unit) ~= rec.guid or not CanInspect(unit) or not CheckInteractDistance(unit, 1) then
    rec.notBefore = GetTime() + retrySec()
    return false
  end
  local req = { guid = rec.guid }
  lastNotify = GetTime()
  NotifyInspect(unit)
  inflight = req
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
  return true
end

pump = function()
  if inflight or InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED resumes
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

function Inspect.Refresh()
  local members, me = ns.Roster.Members(), selfGuid()
  if inflight and not members[inflight.guid] then -- the inspected member left
    inflight = nil
    clearInspect()
  end
  local guids = {}
  for guid in pairs(members) do guids[#guids + 1] = guid end
  table.sort(guids) -- a stable queue order
  for _, guid in ipairs(guids) do
    if guid == me or members[guid].unit == "player" then
      if not selfRetry and needsRead(guid) then readSelf() end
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
  local ok, err = pcall(readInspected, req)
  if not ok then
    report(err)
    enqueue(guid, retrySec())
  end
  clearInspect()
  safePump()
end)

local function invalidate(guid)
  stale[guid] = true
  if inflight and inflight.guid == guid then inflight.dirty = true end
  enqueue(guid, 0)
  safePump()
end

pcall(ns.Addon.On, "UNIT_INVENTORY_CHANGED", function(unit)
  local guid = UnitGUID(unit)
  if not guid then return end
  if guid == selfGuid() then
    -- PLAYER_EQUIPMENT_CHANGED covers the player when the client has it
    if not equipmentEvent then
      stale[guid] = true
      readSelf()
    end
  elseif ns.Roster.Members()[guid] then
    invalidate(guid)
  end
end)

equipmentEvent = pcall(ns.Addon.On, "PLAYER_EQUIPMENT_CHANGED", function()
  local guid = selfGuid()
  if not guid then return end
  stale[guid] = true
  readSelf()
end)
