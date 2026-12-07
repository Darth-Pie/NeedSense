local lu = require("luaunit")

TestInspect = {}

local SELF = "Player-1-SELF"
local HELM = "|cffa335ee|Hitem:12640:0:0:0|h[Lionheart Helm]|h|r"
local SWORD = "|cffa335ee|Hitem:19019:0:0:0|h[Thunderfury]|h|r"
local RING = "|cffa335ee|Hitem:18821:0:0:0|h[Quick Strike Ring]|h|r"

local function item(name, equipLoc, cached)
  return {
    name = name, quality = 4, minLevel = 60, equipLoc = equipLoc,
    classID = 4, subclassID = 3, bindType = 1, lines = { name }, cached = cached,
  }
end

local function member(unit, guid, first)
  return { unit = unit, guid = guid, first = first, classToken = "WARRIOR", level = 60 }
end

-- The player plus party1 = G-a, party2 = G-b (or the units given).
local function party(units)
  local members = { member("player", SELF, "Self") }
  for _, u in ipairs(units or { { "party1", "G-a" }, { "party2", "G-b" } }) do
    members[#members + 1] = member(u[1], u[2], u[2])
  end
  return { raid = false, members = members }
end

local function guids()
  local out = {}
  for i, r in ipairs(WOW.inspects) do out[i] = r.guid end
  return out
end

local function inspect() return NS.Inspect end

function TestInspect:setUp()
  self.ns = WOW.boot(function()
    WOW.items[HELM] = item("Lionheart Helm", "INVTYPE_HEAD")
    WOW.items[SWORD] = item("Thunderfury", "INVTYPE_WEAPON")
    WOW.items[RING] = item("Quick Strike Ring", "INVTYPE_FINGER")
    WOW.inspectable["G-a"] = { spec = 1484, slots = { [1] = HELM, [16] = SWORD } }
    WOW.inspectable["G-b"] = { spec = 1491, slots = { [11] = RING } }
  end)
  self.realMembers = self.ns.Roster.Members
end

-- A test that replaces Roster.Members gets the real one back even when one of its assertions fails (final fix 3).
function TestInspect:tearDown()
  if self.realMembers then self.ns.Roster.Members = self.realMembers end
end

local function stubMembers(self, t) self.ns.Roster.Members = function() return t end end
local function realMembers(self) self.ns.Roster.Members = self.realMembers end

local function startGroup(units)
  WOW.group = party(units)
  WOW.fire("GROUP_ROSTER_UPDATE")
end

function TestInspect:test_inspects_one_at_a_time_with_gap()
  startGroup()
  lu.assertEquals(guids(), { "G-a" })
  lu.assertEquals(WOW.inspects[1].unit, "party1")
  WOW.advance(1)
  lu.assertEquals(guids(), { "G-a" }) -- waiting for G-a's answer
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(WOW.inspectsCleared, 1)
  local e = inspect().Get("G-a")
  lu.assertEquals(e.specID, 1484)
  lu.assertEquals(e.at, 1)
  lu.assertEquals(e.items.HEAD.name, "Lionheart Helm")
  lu.assertEquals(e.items.MAINHAND.name, "Thunderfury")
  lu.assertNil(e.items.CHEST) -- empty slot
  lu.assertIs(e.complete, true)
  WOW.advance(0.9)
  lu.assertEquals(guids(), { "G-a" }) -- gap: 2 s after the last NotifyInspect
  WOW.advance(0.1)
  lu.assertEquals(guids(), { "G-a", "G-b" })
  lu.assertEquals(WOW.inspects[2].at, 2)
  WOW.fire("INSPECT_READY", "G-b")
  lu.assertEquals(inspect().Get("G-b").items.FINGER1.name, "Quick Strike Ring")
  WOW.advance(60)
  lu.assertEquals(#WOW.inspects, 2) -- nothing left to do
end

function TestInspect:test_ignores_other_addons_inspect_ready()
  startGroup()
  WOW.fire("INSPECT_READY", "G-b") -- someone else's inspect
  WOW.fire("INSPECT_READY", "G-zzz")
  lu.assertNil(inspect().Get("G-b"))
  lu.assertNil(inspect().Get("G-a"))
  lu.assertEquals(WOW.inspectsCleared, 0)
  WOW.advance(5)
  lu.assertEquals(guids(), { "G-a" }) -- still waiting for G-a
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_skips_in_combat_resumes_after()
  WOW.inCombat = true
  startGroup()
  WOW.advance(30)
  lu.assertEquals(#WOW.inspects, 0)
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertEquals(guids(), { "G-a" })
end

function TestInspect:test_out_of_range_retries()
  WOW.inspectable["G-a"].inRange = false
  WOW.inspectable["G-b"].canInspect = false
  startGroup()
  lu.assertEquals(#WOW.inspects, 0)
  WOW.inspectable["G-a"].inRange = true
  WOW.advance(9.9)
  lu.assertEquals(#WOW.inspects, 0)
  WOW.advance(0.1)
  lu.assertEquals(guids(), { "G-a" })
end

function TestInspect:test_uninspectable_member_does_not_block_queue()
  WOW.inspectable["G-a"].inRange = false
  startGroup()
  lu.assertEquals(guids(), { "G-b" })
  WOW.fire("INSPECT_READY", "G-b")
  WOW.inspectable["G-a"].inRange = true
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-b", "G-a" })
end

function TestInspect:test_complete_only_after_items_read()
  WOW.items[HELM].cached = false
  startGroup()
  WOW.fire("INSPECT_READY", "G-a")
  local e = inspect().Get("G-a")
  lu.assertIs(e.complete, false)
  lu.assertNil(e.items.HEAD)
  lu.assertEquals(e.items.MAINHAND.name, "Thunderfury")
  WOW.cacheItem(HELM)
  lu.assertIs(e.complete, true)
  lu.assertEquals(e.items.HEAD.name, "Lionheart Helm")
  lu.assertIs(inspect().Get("G-a"), e)
end

function TestInspect:test_self_read_without_notifyinspect()
  WOW.inspectable[SELF] = { spec = 1490, slots = { [1] = HELM } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  local e = inspect().Get(SELF)
  lu.assertEquals(e.specID, 1490)
  lu.assertEquals(e.items.HEAD.name, "Lionheart Helm")
  lu.assertIs(e.complete, true)
  lu.assertEquals(#WOW.inspects, 0)
  startGroup() -- in a group too: self is never NotifyInspect'ed
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(2)
  WOW.fire("INSPECT_READY", "G-b")
  WOW.advance(60)
  lu.assertEquals(guids(), { "G-a", "G-b" })
end

function TestInspect:test_self_read_without_spec_apis()
  WOW.inspectable[SELF] = { spec = 1490, slots = { [1] = HELM } }
  GetSpecialization = nil
  GetSpecializationInfo = nil
  WOW.fire("PLAYER_ENTERING_WORLD")
  local e = inspect().Get(SELF)
  lu.assertNil(e.specID)
  lu.assertIs(e.complete, true)
end

function TestInspect:test_player_equipment_changed_rereads_self()
  WOW.inspectable[SELF] = { slots = { [1] = HELM } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertNil(inspect().Get(SELF).specID)
  WOW.inspectable[SELF].slots = { [16] = SWORD }
  WOW.advance(5)
  WOW.fire("PLAYER_EQUIPMENT_CHANGED", 16, false)
  local e = inspect().Get(SELF)
  lu.assertNil(e.items.HEAD)
  lu.assertEquals(e.items.MAINHAND.name, "Thunderfury")
  lu.assertEquals(e.at, 5)
  lu.assertEquals(#WOW.inspects, 0)
end

function TestInspect:test_stale_reinspected()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(300)
  inspect().Refresh()
  lu.assertEquals(#WOW.inspects, 1) -- fresh enough
  WOW.advance(300.5)
  inspect().Refresh()
  lu.assertEquals(guids(), { "G-a", "G-a" })
end

function TestInspect:test_inventory_changed_marks_stale()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(5)
  WOW.fire("UNIT_INVENTORY_CHANGED", "target") -- no such unit: ignored
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  lu.assertEquals(guids(), { "G-a", "G-a" })
  WOW.inspectable["G-a"].slots = { [16] = SWORD }
  WOW.fire("INSPECT_READY", "G-a")
  local e = inspect().Get("G-a")
  lu.assertNil(e.items.HEAD)
  lu.assertIs(e.complete, true)
  inspect().Refresh()
  WOW.advance(60)
  lu.assertEquals(#WOW.inspects, 2) -- fresh again
end

function TestInspect:test_unanswered_inspect_times_out_and_queue_moves_on()
  startGroup()
  WOW.advance(9.9)
  lu.assertEquals(WOW.inspectsCleared, 0)
  WOW.advance(0.1)
  lu.assertEquals(WOW.inspectsCleared, 1)
  lu.assertEquals(guids(), { "G-a", "G-b" })
  WOW.advance(1)
  WOW.fire("INSPECT_READY", "G-a") -- late answer: G-b is the requested one now
  lu.assertNil(inspect().Get("G-a"))
  lu.assertEquals(WOW.inspectsCleared, 1)
  WOW.fire("INSPECT_READY", "G-b")
  lu.assertIs(inspect().Get("G-b").complete, true)
  WOW.advance(7.9) -- t = 18.9: G-a retries at 20 (timed out at 10)
  lu.assertEquals(#WOW.inspects, 2)
  WOW.advance(1.1)
  lu.assertEquals(guids(), { "G-a", "G-b", "G-a" })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_nil_link_with_item_id_is_unread_not_empty()
  WOW.inspectable["G-a"].slots = { [16] = SWORD } -- head: id known, link not loaded
  WOW.inspectable["G-a"].ids = { [1] = 12640 }
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  local e = inspect().Get("G-a")
  lu.assertIs(e.complete, false)
  lu.assertNil(e.items.HEAD)
  lu.assertEquals(e.items.MAINHAND.name, "Thunderfury")
  inspect().Refresh() -- already queued for its retry: not twice
  WOW.advance(9.9)
  lu.assertEquals(#WOW.inspects, 1)
  WOW.advance(0.1)
  lu.assertEquals(guids(), { "G-a", "G-a" })
  WOW.inspectable["G-a"].slots[1] = HELM
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_self_unread_slot_rereads_after_retry()
  WOW.inspectable[SELF] = { slots = {}, ids = { [1] = 12640 } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertIs(inspect().Get(SELF).complete, false)
  WOW.inspectable[SELF].slots[1] = HELM
  WOW.advance(9.9)
  lu.assertIs(inspect().Get(SELF).complete, false)
  WOW.advance(0.1)
  lu.assertIs(inspect().Get(SELF).complete, true)
  lu.assertEquals(#WOW.inspects, 0)
end

function TestInspect:test_failed_item_read_retried()
  WOW.items[HELM].cached = false
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  inspect().Refresh() -- item reads in flight: not re-queued
  WOW.advance(6) -- ItemReader gives up after 3 tries, 2 s apart
  lu.assertIs(inspect().Get("G-a").complete, false)
  lu.assertEquals(#WOW.inspects, 1)
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-a", "G-a" })
  WOW.items[HELM].cached = true
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_reads_in_flight_not_requeued()
  WOW.items[HELM].cached = false
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  inspect().Refresh()
  inspect().Refresh()
  WOW.advance(3)
  lu.assertEquals(#WOW.inspects, 1)
  WOW.cacheItem(HELM)
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_never_queued_twice()
  WOW.inspectable["G-a"].inRange = false
  startGroup({ { "party1", "G-a" } })
  inspect().Refresh()
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.inspectable["G-a"].inRange = true
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-a" })
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-a" })
end

function TestInspect:test_spec_zero_stored_as_nil()
  WOW.inspectable["G-a"].spec = nil -- GetInspectSpecialization -> 0
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertNil(inspect().Get("G-a").specID)
  lu.assertIs(inspect().Get("G-a").complete, true)
end

function TestInspect:test_leaver_in_flight_and_queued_dropped()
  WOW.inspectable["G-c"] = { slots = { [1] = HELM } }
  startGroup({ { "party1", "G-a" }, { "party2", "G-b" }, { "party3", "G-c" } })
  lu.assertEquals(guids(), { "G-a" })
  -- G-a (in flight) and G-b (queued) leave; G-c moves up to party1
  WOW.group = party({ { "party1", "G-c" } })
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(WOW.inspectsCleared, 1)
  WOW.fire("INSPECT_READY", "G-a") -- late answer from a leaver
  lu.assertNil(inspect().Get("G-a"))
  WOW.advance(2)
  lu.assertEquals(guids(), { "G-a", "G-c" })
  lu.assertEquals(WOW.inspects[2].unit, "party1") -- unit resolved at use
  WOW.fire("INSPECT_READY", "G-c")
  lu.assertIs(inspect().Get("G-c").complete, true)
  WOW.advance(60)
  lu.assertEquals(#WOW.inspects, 2)
end

function TestInspect:test_ready_reads_unit_from_current_roster()
  WOW.inspectable["G-c"] = { slots = { [1] = HELM } }
  startGroup({ { "party1", "G-a" }, { "party2", "G-c" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(2)
  lu.assertEquals(WOW.inspects[2].unit, "party2")
  -- G-a leaves before G-c's answer: G-c is party1 now
  WOW.group = party({ { "party1", "G-c" } })
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("INSPECT_READY", "G-c")
  lu.assertEquals(inspect().Get("G-c").items.HEAD.name, "Lionheart Helm")
end

function TestInspect:test_ready_with_outdated_unit_token_reads_nothing()
  WOW.inspectable["G-d"] = { slots = { [16] = SWORD } }
  startGroup({ { "party1", "G-a" } })
  -- the group changes but GROUP_ROSTER_UPDATE has not arrived: party1 is G-d now
  WOW.group = party({ { "party1", "G-d" }, { "party2", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertNil(inspect().Get("G-a")) -- never G-d's gear under G-a's GUID
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(2)
  lu.assertEquals(guids(), { "G-a", "G-d" }) -- G-a waits inspectRetrySec
  WOW.fire("INSPECT_READY", "G-d")
  WOW.advance(8)
  lu.assertEquals(WOW.inspects[#WOW.inspects].guid, "G-a")
  lu.assertEquals(WOW.inspects[#WOW.inspects].unit, "party2")
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(inspect().Get("G-a").items.HEAD.name, "Lionheart Helm")
end

function TestInspect:test_queued_member_with_outdated_unit_token_waits()
  startGroup()
  -- party2 is someone else now; GROUP_ROSTER_UPDATE has not arrived
  WOW.group = party({ { "party1", "G-a" }, { "party2", "G-x" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(2)
  lu.assertEquals(guids(), { "G-a" }) -- G-x not inspected in G-b's name
end

function TestInspect:test_inventory_changed_during_inspect_reinspects()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1") -- while G-a's inspect is in flight
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
  WOW.advance(2)
  lu.assertEquals(guids(), { "G-a", "G-a" })
end

function TestInspect:test_error_in_one_member_does_not_stop_queue()
  local realCanInspect = CanInspect
  CanInspect = function(unit)
    if unit == "party1" then error("boom") end
    return realCanInspect(unit)
  end
  startGroup()
  lu.assertEquals(#WOW.errors, 1)
  lu.assertEquals(guids(), { "G-b" })
  CanInspect = realCanInspect
  WOW.fire("INSPECT_READY", "G-b")
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-b", "G-a" })
end

function TestInspect:test_error_in_timer_does_not_kill_queue()
  startGroup()
  WOW.fire("INSPECT_READY", "G-a") -- G-a done; G-b waits for the gap timer
  local realLockdown = InCombatLockdown
  InCombatLockdown = function() error("boom") end
  WOW.advance(2) -- the pump timer itself fails
  lu.assertEquals(#WOW.errors, 1)
  lu.assertEquals(#WOW.inspects, 1)
  InCombatLockdown = realLockdown
  WOW.advance(10) -- the pump tries again after inspectRetrySec
  lu.assertEquals(guids(), { "G-a", "G-b" })
end

function TestInspect:test_defaults_read_at_call_time()
  self.ns.Defaults.inspectGapSec = 5
  self.ns.Defaults.inspectRetrySec = 3
  startGroup()
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(4.9)
  lu.assertEquals(#WOW.inspects, 1)
  WOW.advance(0.1)
  lu.assertEquals(guids(), { "G-a", "G-b" })
  WOW.advance(3) -- G-b unanswered: times out after 3 s
  lu.assertEquals(WOW.inspectsCleared, 2)
end

function TestInspect:test_works_without_optional_apis()
  self.ns = WOW.boot(function()
    WOW.unknownEvents.UNIT_INVENTORY_CHANGED = true
    WOW.unknownEvents.PLAYER_EQUIPMENT_CHANGED = true
    WOW.items[HELM] = item("Lionheart Helm", "INVTYPE_HEAD")
    WOW.inspectable["G-a"] = { slots = { [1] = HELM }, ids = { [2] = 1 } }
  end)
  ClearInspectPlayer = nil
  GetInventoryItemID = nil
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true) -- no item-ID API: unknowable, empty
  lu.assertEquals(#WOW.errors, 0)
end

local AXE = "|cffa335ee|Hitem:17104:0:0:0|h[Spinal Reaper]|h|r"

-- G-a inspected and complete (HEAD + MAINHAND); then G-a swaps to AXE (uncached)
-- and is re-inspected after an inventory change. Returns the first entry.
local function rereadWithUncachedAxe()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  local old = inspect().Get("G-a")
  lu.assertIs(old.complete, true)
  WOW.items[AXE] = item("Spinal Reaper", "INVTYPE_2HWEAPON", false)
  WOW.inspectable["G-a"].slots = { [16] = AXE }
  WOW.advance(5)
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.fire("INSPECT_READY", "G-a")
  return old
end

function TestInspect:test_reread_keeps_previous_complete_entry_until_new_one_completes()
  local old = rereadWithUncachedAxe()
  lu.assertIs(inspect().Get("G-a"), old) -- AXE not read yet
  lu.assertEquals(old.items.HEAD.name, "Lionheart Helm")
  WOW.cacheItem(AXE)
  local e = inspect().Get("G-a")
  lu.assertNotIs(e, old)
  lu.assertIs(e.complete, true)
  lu.assertEquals(e.at, 5)
  lu.assertNil(e.items.HEAD)
  lu.assertEquals(e.items.MAINHAND.name, "Spinal Reaper")
end

function TestInspect:test_failed_reread_keeps_previous_entry()
  local old = rereadWithUncachedAxe()
  WOW.advance(6) -- ItemReader gives up on AXE
  lu.assertIs(inspect().Get("G-a"), old)
  lu.assertIs(old.complete, true)
  WOW.advance(10) -- retried as usual
  lu.assertEquals(guids(), { "G-a", "G-a", "G-a" })
  -- this time the axe's link isn't loaded (P19 unread slot): still the old entry
  WOW.inspectable["G-a"].slots = {}
  WOW.inspectable["G-a"].ids = { [16] = 17104 }
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a"), old)
  WOW.advance(10)
  lu.assertEquals(#WOW.inspects, 4)
  WOW.inspectable["G-a"].slots = { [16] = AXE }
  WOW.items[AXE].cached = true
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(inspect().Get("G-a").items.MAINHAND.name, "Spinal Reaper")
end

function TestInspect:test_failed_reread_after_gear_change_stays_stale()
  rereadWithUncachedAxe()
  WOW.advance(6) -- the re-read fails; the old (outdated) entry stays
  WOW.group = party({}) -- G-a leaves: the queued retry is dropped
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(20)
  WOW.items[AXE].cached = true
  startGroup({ { "party1", "G-a" } }) -- rejoins: the old gear is known outdated
  lu.assertEquals(guids(), { "G-a", "G-a", "G-a" })
end

function TestInspect:test_clear_happens_before_next_notify_when_read_fails_synchronously()
  WOW.inspectable["G-a"].slots = { [16] = SWORD }
  WOW.inspectable["G-a"].ids = { [1] = 12640 } -- unread head: the read fails at once
  local log = {}
  local realNotify, realClear = NotifyInspect, ClearInspectPlayer
  NotifyInspect = function(unit) log[#log + 1] = "notify " .. UnitGUID(unit); realNotify(unit) end
  ClearInspectPlayer = function() log[#log + 1] = "clear"; realClear() end
  startGroup()
  WOW.advance(3) -- the answer comes after the gap
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(log, { "notify G-a", "clear", "notify G-b" })
end

function TestInspect:test_clear_error_does_not_stop_the_pump()
  startGroup()
  ClearInspectPlayer = function() error("boom") end
  WOW.advance(3)
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(#WOW.errors, 1)
  lu.assertIs(inspect().Get("G-a").complete, true)
  lu.assertEquals(guids(), { "G-a", "G-b" })
end

function TestInspect:test_timer_failure_leaves_nothing_in_flight()
  local realAfter = C_Timer.After
  C_Timer.After = function() error("no timers") end
  startGroup()
  lu.assertTrue(#WOW.errors > 0)
  C_Timer.After = realAfter
  WOW.fire("GROUP_ROSTER_UPDATE") -- the queue is not stuck behind a phantom request
  WOW.advance(10)
  lu.assertEquals(guids(), { "G-a", "G-b", "G-a" })
end

function TestInspect:test_inspect_with_no_items_at_all_is_not_complete()
  WOW.inspectable["G-a"].slots = {} -- looks naked: a cleared or failed inspect
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, false)
  WOW.advance(10) -- retried
  lu.assertEquals(guids(), { "G-a", "G-a" })
  WOW.inspectable["G-a"].slots = { [1] = HELM }
  WOW.fire("INSPECT_READY", "G-a")
  local old = inspect().Get("G-a")
  lu.assertIs(old.complete, true)
  -- a later empty answer keeps the previous complete entry (P21)
  WOW.advance(5)
  WOW.inspectable["G-a"].slots = {}
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a"), old)
  WOW.advance(10)
  lu.assertEquals(#WOW.inspects, 4)
end

function TestInspect:test_naked_self_is_complete()
  WOW.inspectable[SELF] = { slots = {} }
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertIs(inspect().Get(SELF).complete, true)
end

-- The player wears HELM; then equips SWORD whose link isn't loaded yet (P19),
-- announced by `fire()`. After inspectRetrySec the sword must be read.
local function selfEquipsUnreadSword(fire)
  WOW.inspectable[SELF] = { slots = { [1] = HELM } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  local old = inspect().Get(SELF)
  lu.assertIs(old.complete, true)
  WOW.advance(5)
  WOW.inspectable[SELF].ids = { [16] = 19019 }
  fire()
  lu.assertIs(inspect().Get(SELF), old) -- read failed: the old entry is kept
  WOW.inspectable[SELF].slots[16] = SWORD -- the link loads
  WOW.advance(11)
  local e = inspect().Get(SELF)
  lu.assertIs(e.complete, true)
  lu.assertEquals(e.items.MAINHAND.name, "Thunderfury")
  lu.assertEquals(e.items.HEAD.name, "Lionheart Helm")
end

function TestInspect:test_self_failed_reread_after_gear_change_is_retried()
  selfEquipsUnreadSword(function() WOW.fire("PLAYER_EQUIPMENT_CHANGED", 16, false) end)
end

function TestInspect:test_self_failed_reread_after_inventory_change_is_retried()
  self.ns = WOW.boot(function()
    WOW.unknownEvents.PLAYER_EQUIPMENT_CHANGED = true
    WOW.items[HELM] = item("Lionheart Helm", "INVTYPE_HEAD")
    WOW.items[SWORD] = item("Thunderfury", "INVTYPE_WEAPON")
  end)
  selfEquipsUnreadSword(function() WOW.fire("UNIT_INVENTORY_CHANGED", "player") end)
end

function TestInspect:test_refresh_always_rereads_self_spec()
  WOW.inspectable[SELF] = { spec = 1490, slots = { [1] = HELM } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(inspect().Get(SELF).specID, 1490)
  WOW.inspectable[SELF].spec = 1491 -- a spec swap fires no equipment event
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(inspect().Get(SELF).specID, 1491)
  lu.assertEquals(#WOW.inspects, 0)
end

function TestInspect:test_leaver_entry_dropped_and_rejoiner_inspected_afresh()
  WOW.inspectable[SELF] = { slots = { [1] = HELM } }
  WOW.items[AXE] = item("Spinal Reaper", "INVTYPE_2HWEAPON", false)
  WOW.inspectable["G-b"].slots = { [16] = AXE } -- G-b's read stays in flight
  startGroup()
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(2)
  WOW.fire("INSPECT_READY", "G-b")
  lu.assertIs(inspect().Get("G-a").complete, true)
  lu.assertNotNil(inspect().Get("G-b"))
  WOW.group = nil -- both leave (we leave the group)
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertNil(inspect().Get("G-a"))
  lu.assertNil(inspect().Get("G-b"))
  lu.assertIs(inspect().Get(SELF).complete, true) -- own entry never dropped
  WOW.cacheItem(AXE) -- the leaver's late item read changes nothing
  lu.assertNil(inspect().Get("G-b"))
  WOW.advance(30)
  startGroup({ { "party1", "G-a" } }) -- G-a rejoins well within inspectStaleSec
  lu.assertEquals(guids(), { "G-a", "G-b", "G-a" })
end

function TestInspect:test_stale_entries_requeued_when_combat_ends()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.inCombat = true
  WOW.advance(601)
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertEquals(guids(), { "G-a", "G-a" })
end

-- Run 4, check 29: in combat UnitGUID("party1") is secret, and comparing it
-- raised ("attempt to compare local 'guid' (a secret string value"). The
-- change is not read then; it is handled for that unit once combat ends.
function TestInspect:test_inventory_change_with_secret_guid_waits_for_combat_end()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(5)
  local realGuid = UnitGUID
  UnitGUID = function(unit)
    if unit == "party1" then return "SECRET-GUID" end
    return realGuid(unit)
  end
  WOW.secrets["SECRET-GUID"] = true
  WOW.inCombat = true
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  lu.assertEquals(#WOW.errors, 0)
  UnitGUID = realGuid
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertEquals(guids(), { "G-a", "G-a" }) -- G-a was fresh: only the change re-inspects it
end

function TestInspect:test_get_unknown_guid_is_nil()
  lu.assertNil(inspect().Get("G-nobody"))
end

-- P7: OnUpdate and Pending, for the Group page.

function TestInspect:test_pending_while_queued_in_flight_or_reading()
  WOW.items[HELM].cached = false
  lu.assertFalse(inspect().Pending("G-a"))
  startGroup()
  lu.assertTrue(inspect().Pending("G-a")) -- in flight
  lu.assertTrue(inspect().Pending("G-b")) -- queued
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(inspect().Pending("G-a")) -- its items are being read
  WOW.cacheItem(HELM)
  lu.assertFalse(inspect().Pending("G-a"))
  lu.assertIs(inspect().Get("G-a").complete, true)
  lu.assertFalse(inspect().Pending("G-nobody"))
end

function TestInspect:test_self_pending_while_its_items_are_read()
  WOW.items[HELM].cached = false
  WOW.inspectable[SELF] = { slots = { [1] = HELM } }
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertTrue(inspect().Pending(SELF))
  WOW.cacheItem(HELM)
  lu.assertFalse(inspect().Pending(SELF))
end

function TestInspect:test_onupdate_on_add_complete_replace_and_drop()
  local calls = 0
  inspect().OnUpdate(function() calls = calls + 1 end)
  WOW.items[HELM].cached = false
  startGroup({ { "party1", "G-a" } })
  local afterSelf = calls -- the player's own (naked) read: added, then completed at once
  lu.assertTrue(afterSelf >= 1)
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(calls, afterSelf + 1) -- G-a's first entry is visible, incomplete
  WOW.cacheItem(HELM)
  lu.assertEquals(calls, afterSelf + 2) -- completed
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.advance(10)
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(calls, afterSelf + 3) -- a complete re-read replaces it
end

function TestInspect:test_onupdate_when_a_leaver_is_dropped()
  WOW.items[AXE] = item("Spinal Reaper", "INVTYPE_2HWEAPON", false)
  WOW.inspectable[SELF] = { slots = { [16] = AXE } } -- own read stays in flight: no self re-reads below
  startGroup({ { "party1", "G-a" }, { "party2", "G-b" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(inspect().Get("G-a").complete, true)
  local calls = 0
  inspect().OnUpdate(function() calls = calls + 1 end)
  startGroup({ { "party2", "G-b" } }) -- G-a leaves; G-b (never read) stays
  lu.assertNil(inspect().Get("G-a"))
  lu.assertEquals(calls, 1)
  startGroup({ { "party2", "G-b" } }) -- nothing cached is dropped: no call
  lu.assertEquals(calls, 1)
end

function TestInspect:test_onupdate_errors_isolated()
  local calls = 0
  inspect().OnUpdate(function() error("boom") end)
  inspect().OnUpdate(function() calls = calls + 1 end)
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(calls >= 2)
  lu.assertEquals(#WOW.errors, calls)
  lu.assertStrContains(tostring(WOW.errors[1]), "boom")
  lu.assertIs(inspect().Get("G-a").complete, true)
end

-- C2: the game's own Inspect window is open: the queue leaves it alone.
local function openInspectWindow()
  local f = CreateFrame("Frame", "InspectFrame")
  f:Show()
  return f
end

function TestInspect:test_waits_while_inspect_window_open()
  local window = openInspectWindow()
  startGroup()
  lu.assertEquals(#WOW.inspects, 0)
  local retry = self.ns.Defaults.inspectRetrySec
  WOW.advance(retry * 3)
  lu.assertEquals(#WOW.inspects, 0) -- still open: still waiting
  window:Hide()
  WOW.advance(retry)
  lu.assertEquals(guids(), { "G-a" })
  lu.assertEquals(#WOW.errors, 0)
end

function TestInspect:test_no_clear_while_inspect_window_open()
  startGroup()
  lu.assertEquals(guids(), { "G-a" })
  local window = openInspectWindow() -- the user inspects someone meanwhile
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertEquals(WOW.inspectsCleared, 0)
  lu.assertIs(inspect().Get("G-a").complete, true) -- our answer is still read
  WOW.advance(self.ns.Defaults.inspectRetrySec * 2)
  lu.assertEquals(guids(), { "G-a" }) -- G-b waits for the window
  window:Hide()
  WOW.advance(self.ns.Defaults.inspectRetrySec)
  lu.assertEquals(guids(), { "G-a", "G-b" })
  -- an unanswered request times out without clearing while the window is open
  openInspectWindow()
  local cleared = WOW.inspectsCleared
  WOW.advance(self.ns.Defaults.inspectRetrySec)
  lu.assertEquals(WOW.inspectsCleared, cleared)
end

function TestInspect:test_inspect_frame_without_isshown_is_ignored()
  InspectFrame = {} -- existence-checked: not a frame we can ask
  startGroup()
  lu.assertEquals(guids(), { "G-a" })
  InspectFrame = nil
end

-- Current(guid): the entry Get returns is complete, its gear not known to have changed, no re-read of it running,
-- and no older than inspectStaleSec (final review C1). Each false case keeps Get's complete entry, so a caller that
-- read only `complete` would take it as known gear.
function TestInspect:test_current_only_for_a_complete_unchanged_fresh_entry()
  local I = inspect()
  startGroup({ { "party1", "G-a" } })
  lu.assertFalse(I.Current("G-a"), "no entry yet")
  lu.assertFalse(I.Current("G-nobody"))
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(I.Get("G-a").complete, true)
  lu.assertTrue(I.Current("G-a"))
  -- the gear changed and cannot be read again: Get keeps the old complete entry
  WOW.inspectable["G-a"].inRange = false
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  lu.assertIs(I.Get("G-a").complete, true, "control: Get still gives the old entry")
  lu.assertFalse(I.Current("G-a"), "changed")
  WOW.advance(self.ns.Defaults.inspectRetrySec * 3)
  lu.assertFalse(I.Current("G-a"), "still changed while it cannot be read")
  -- read again: current
  WOW.inspectable["G-a"].inRange = nil
  WOW.advance(self.ns.Defaults.inspectRetrySec)
  lu.assertEquals(WOW.inspects[#WOW.inspects].guid, "G-a")
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(I.Current("G-a"))
end

function TestInspect:test_current_false_while_a_reread_is_running()
  local I = inspect()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(I.Current("G-a"), "control")
  -- G-a swaps the helm for one the client has not cached: the re-read waits on the item
  local helm2 = "|cffa335ee|Hitem:12641:0:0:0|h[Second Helm]|h|r"
  WOW.items[helm2] = item("Second Helm", "INVTYPE_HEAD", false)
  WOW.inspectable["G-a"].slots[1] = helm2
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.advance(self.ns.Defaults.inspectGapSec)
  lu.assertEquals(WOW.inspects[#WOW.inspects].guid, "G-a")
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(I.Pending("G-a"), "control: the item read is running")
  lu.assertEquals(I.Get("G-a").items.HEAD.name, "Lionheart Helm", "control: Get keeps the old entry")
  lu.assertFalse(I.Current("G-a"), "the gear is being read again")
  WOW.cacheItem(helm2)
  lu.assertEquals(I.Get("G-a").items.HEAD.name, "Second Helm")
  lu.assertTrue(I.Current("G-a"))
end

function TestInspect:test_current_false_past_the_stale_limit()
  local I = inspect()
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  local stale = self.ns.Defaults.inspectStaleSec
  WOW.advance(stale - 1)
  lu.assertTrue(I.Current("G-a"), "within the limit")
  WOW.advance(2)
  lu.assertIs(I.Get("G-a").complete, true, "control: Get still gives it")
  lu.assertFalse(I.Current("G-a"), "older than inspectStaleSec")
end

-- Final fix 2: a gear change the client reported in combat while the member's GUID was secret waits for combat to end
-- (changedInCombat). Meanwhile Current is false for that member, and only for that member when the roster gives a
-- readable unit for it; while a change waits and a member's unit cannot be found or read, false for that member.
function TestInspect:test_current_false_while_a_combat_change_is_pending()
  local I = inspect()
  startGroup()
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(self.ns.Defaults.inspectGapSec)
  WOW.fire("INSPECT_READY", "G-b")
  lu.assertTrue(I.Current("G-a"), "control")
  lu.assertTrue(I.Current("G-b"), "control")
  WOW.inCombat = true
  WOW.secrets = { ["G-a"] = true }
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.secrets = {}
  lu.assertEquals(#WOW.errors, 0)
  lu.assertIs(I.Get("G-a").complete, true, "control: Get still gives the old entry")
  lu.assertFalse(I.Current("G-a"), "a change waits for G-a")
  lu.assertTrue(I.Current("G-b"), "G-b's unit is known and has no change")
  WOW.secrets = { party2 = true }
  lu.assertFalse(I.Current("G-b"), "G-b's unit cannot be read")
  WOW.secrets = {}
  -- a roster that still lists party1's member, so the held unit is a roster unit, but not G-b
  stubMembers(self, { ["G-a"] = self.realMembers()["G-a"] })
  lu.assertFalse(I.Current("G-b"), "G-b's unit cannot be found")
  realMembers(self)
  -- combat ends: the held change flags G-a as before and re-queues it
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertFalse(I.Current("G-a"), "flagged")
  lu.assertTrue(I.Current("G-b"))
  stubMembers(self, {})
  lu.assertTrue(I.Current("G-b"), "no change waits: an unknown unit no longer matters")
  realMembers(self)
  WOW.advance(self.ns.Defaults.inspectGapSec)
  lu.assertEquals(WOW.inspects[#WOW.inspects].guid, "G-a")
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertTrue(I.Current("G-a"), "read again")
end

-- Final fix 3, ruling 1: a held unit that is no current roster member's unit could be anyone's. Here the client names
-- G-a party1 while the roster, in a raid, lists it as raid1: every member counts as changed until combat ends, when the
-- held change is read by its real GUID as before.
function TestInspect:test_current_false_for_everyone_while_a_held_unit_is_no_roster_unit()
  local I = inspect()
  WOW.group = party({ { "raid1", "G-a" }, { "raid2", "G-b" } })
  WOW.group.raid = true
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(self.ns.Roster.Members()["G-a"].unit, "raid1", "control: the roster lists raid units")
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(self.ns.Defaults.inspectGapSec)
  WOW.fire("INSPECT_READY", "G-b")
  for _, g in ipairs({ SELF, "G-a", "G-b" }) do lu.assertTrue(I.Current(g), "control: " .. g) end
  local realGuid = UnitGUID
  UnitGUID = function(unit)
    if unit == "party1" then return "G-a" end -- the client's other token for G-a
    return realGuid(unit)
  end
  WOW.inCombat = true
  WOW.secrets = { ["G-a"] = true }
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.secrets = {}
  for _, g in ipairs({ SELF, "G-a", "G-b" }) do lu.assertFalse(I.Current(g), g) end
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  UnitGUID = realGuid
  lu.assertFalse(I.Current("G-a"), "flagged by its real GUID")
  lu.assertTrue(I.Current("G-b"))
  lu.assertTrue(I.Current(SELF))
  lu.assertEquals(#WOW.errors, 0)
end

-- Final fix 3, ruling 2: while the roster waits on a rebuild (a secret value met in combat) it is an older roster, so a
-- held unit may no longer be the member it lists: every member counts as changed until combat ends. The held unit here
-- is a roster unit, so only the wait makes the difference (without it G-b stays current, as the test above it shows).
function TestInspect:test_current_false_for_everyone_while_the_roster_waits()
  local I = inspect()
  startGroup()
  WOW.fire("INSPECT_READY", "G-a")
  WOW.advance(self.ns.Defaults.inspectGapSec)
  WOW.fire("INSPECT_READY", "G-b")
  WOW.inCombat = true
  WOW.secrets = { ["G-a"] = true }
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  lu.assertTrue(I.Current("G-b"), "control: before the wait, G-b is current")
  local before = self.ns.Roster.Members()
  WOW.fire("GROUP_ROSTER_UPDATE") -- the rebuild meets G-a's secret GUID
  WOW.secrets = {}
  lu.assertIs(self.ns.Roster.Members(), before, "control: the rebuild waits and keeps the roster it had")
  for _, g in ipairs({ SELF, "G-a", "G-b" }) do lu.assertFalse(I.Current(g), g) end
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
  lu.assertNotIs(self.ns.Roster.Members(), before, "control: rebuilt after combat")
  lu.assertFalse(I.Current("G-a"), "flagged by its real GUID")
  lu.assertTrue(I.Current("G-b"))
  lu.assertTrue(I.Current(SELF))
  lu.assertEquals(#WOW.errors, 0)
end

function TestInspect:test_current_false_for_an_incomplete_first_read()
  local I = inspect()
  WOW.items[HELM].cached = false
  startGroup({ { "party1", "G-a" } })
  WOW.fire("INSPECT_READY", "G-a")
  lu.assertIs(I.Get("G-a").complete, false, "control: a first read shows at once, incomplete")
  lu.assertFalse(I.Current("G-a"))
end
