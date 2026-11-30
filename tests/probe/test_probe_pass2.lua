local lu = require("luaunit")

-- Probe pass 2 (docs/forever-client-notes.md): table results are logged as
-- tables, party chat is logged, the loot history API is called on each
-- drop update, spec IDs are scanned, and INSPECT_READY dumps only the
-- target. Each test loads a fresh probe.
TestProbePass2 = {}

local STUBS = { "C_Item", "C_LootHistory", "UnitGUID", "GetInventoryItemLink", "GetSpecialization",
  "GetSpecializationInfo", "GetSpecializationInfoByID" }

function TestProbePass2:setUp()
  self.realPrint = print
  print = function() end
  stub.unknownEvents = {}
  stub.frames = {}
  NeedSenseProbeDB = nil
  for _, name in ipairs(STUBS) do _G[name] = nil end
  assert(loadfile("probe/NeedSenseProbe/Probe.lua"))("NeedSenseProbe", {})
  self.frame = stub.frames[#stub.frames]
end

function TestProbePass2:tearDown()
  print = self.realPrint
  for _, name in ipairs(STUBS) do _G[name] = nil end
end

local function fire(self, event, ...)
  self.frame.scripts.OnEvent(self.frame, event, ...)
end

local function entries(pred)
  local out = {}
  for _, e in ipairs(NeedSenseProbeDB.log) do
    if pred(e) then out[#out + 1] = e end
  end
  return out
end

local function apiResults(api)
  return entries(function(e) return e.kind == "api_result" and e.data.api == api end)
end

function TestProbePass2:test_table_results_are_serialized()
  local stats = { ITEM_MOD_STRENGTH_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 5,
    deep = { a = { b = { c = 1 } } }, fn = print, [true] = "key" }
  stats.self = stats
  C_Item = { GetItemStats = function() return stats end }
  SlashCmdList["NEEDSENSEPROBE"]("item |cff|Hitem:1|h[x]|h|r")
  local r = apiResults("C_Item.GetItemStats")
  lu.assertEquals(#r, 1)
  lu.assertTrue(r[1].data.ok)
  local t = r[1].data.result[1]
  lu.assertEquals(type(t), "table")
  lu.assertEquals(t.ITEM_MOD_STRENGTH_SHORT, 8)
  lu.assertEquals(t.ITEM_MOD_STAMINA_SHORT, 5)
  lu.assertEquals(t.self, "<cycle>")
  lu.assertEquals(t.deep.a.b, "<depth limit>")
  lu.assertStrContains(t.fn, "function")
  lu.assertEquals(t["true"], "key")
  lu.assertNotIs(t, stats)
end

function TestProbePass2:test_party_chat_is_logged()
  lu.assertTrue(self.frame.events.CHAT_MSG_PARTY)
  lu.assertTrue(self.frame.events.CHAT_MSG_PARTY_LEADER)
  fire(self, "CHAT_MSG_PARTY", "NeedSense probe test post", "First Last")
  local e = entries(function(x) return x.kind == "event" and x.data.event == "CHAT_MSG_PARTY" end)
  lu.assertEquals(#e, 1)
  lu.assertEquals(e[1].data.args[1], "NeedSense probe test post")
end

function TestProbePass2:test_loot_history_is_read_on_each_drop_update()
  local seen
  C_LootHistory = { GetSortedInfoForDrop = function(encounterID, lootHandle)
    seen = { encounterID, lootHandle }
    return { winner = { playerName = "First Last" }, rollInfos = { { roll = 46, state = 1 } } }
  end }
  fire(self, "LOOT_HISTORY_UPDATE_DROP", 0, 29168131)
  lu.assertEquals(seen, { 0, 29168131 })
  local r = apiResults("C_LootHistory.GetSortedInfoForDrop")
  lu.assertEquals(#r, 1)
  lu.assertTrue(r[1].data.ok)
  lu.assertEquals(r[1].data.result[1].rollInfos[1].roll, 46)
  -- an error is logged, not raised
  C_LootHistory.GetSortedInfoForDrop = function() error("bad handle") end
  fire(self, "LOOT_HISTORY_UPDATE_DROP", 424, 1)
  r = apiResults("C_LootHistory.GetSortedInfoForDrop")
  lu.assertFalse(r[2].data.ok)
  lu.assertStrContains(r[2].data.err, "bad handle")
  -- a missing API is logged too
  C_LootHistory = nil
  fire(self, "LOOT_HISTORY_UPDATE_DROP", 0, 2)
  lu.assertEquals(apiResults("C_LootHistory.GetSortedInfoForDrop")[3].data.err, "missing")
  lu.assertEquals(#entries(function(e) return e.kind == "probe_error" end), 0)
end

function TestProbePass2:test_specs_command_scans_spec_ids()
  GetSpecialization = function() return 2 end
  GetSpecializationInfo = function() return 1491, "Guardian", "desc", 1, "TANK", 2 end
  GetSpecializationInfoByID = function(id)
    if id == 1500 then error("boom") end
    if id == 1484 or id == 1491 then return id, "Spec" .. id, "desc", 1, "DPS", "DRUID", "Druid" end
    return nil
  end
  SlashCmdList["NEEDSENSEPROBE"]("specs")
  lu.assertEquals(apiResults("GetSpecialization")[1].data.result[1], 2)
  lu.assertEquals(apiResults("GetSpecializationInfo")[1].data.result[1], 1491)
  local r = apiResults("GetSpecializationInfoByID")
  lu.assertEquals(#r, 3)
  lu.assertEquals(r[1].data.id, 1484)
  lu.assertEquals(r[1].data.result[1], 1484)
  lu.assertEquals(r[1].data.result[6], "DRUID")
  lu.assertEquals(r[2].data.id, 1491)
  lu.assertEquals(r[3].data.id, 1500)
  lu.assertFalse(r[3].data.ok)
  local info = entries(function(e) return e.kind == "info" and e.data.what == "spec scan" end)
  lu.assertEquals(#info, 1)
  lu.assertEquals(info[1].data.found, 2)
  lu.assertEquals(info[1].data.from, 1400)
  lu.assertEquals(info[1].data.to, 1600)
  -- no APIs at all: logged, no error
  GetSpecialization, GetSpecializationInfo, GetSpecializationInfoByID = nil, nil, nil
  SlashCmdList["NEEDSENSEPROBE"]("specs")
  lu.assertEquals(#entries(function(e) return e.kind == "probe_error" end), 0)
end

function TestProbePass2:test_inspect_ready_dumps_only_the_target()
  UnitGUID = function(unit) return unit == "target" and "Player-1" or nil end
  GetInventoryItemLink = function() return nil end
  fire(self, "INSPECT_READY", "Player-2")
  lu.assertEquals(#apiResults("GetInventoryItemLink"), 0)
  local skipped = entries(function(e) return e.kind == "note" and e.data.what == "inspect skipped: not the target" end)
  lu.assertEquals(#skipped, 1)
  lu.assertEquals(skipped[1].data.guid, "Player-2")
  lu.assertEquals(skipped[1].data.target, "Player-1")
  fire(self, "INSPECT_READY", "Player-1")
  lu.assertEquals(#apiResults("GetInventoryItemLink"), 19)
  -- no target (or no UnitGUID): skipped
  UnitGUID = function() return nil end
  fire(self, "INSPECT_READY", "Player-1")
  UnitGUID = nil
  fire(self, "INSPECT_READY", "Player-1")
  lu.assertEquals(#apiResults("GetInventoryItemLink"), 19)
end
