local lu = require("luaunit")

TestProbe = {}

function TestProbe:setUp()
  self.realPrint = print
  print = function() end
end

function TestProbe:tearDown() print = self.realPrint end

-- Probe logs a failed RegisterEvent as kind "register_failed",
-- data = { event = <name>, err = <message> }, and keeps going.
function TestProbe:test_loads_and_survives_unknown_events()
  stub.unknownEvents = { LOOT_HISTORY_UPDATE_DROP = true }
  NeedSenseProbeDB = nil -- no ADDON_LOADED fired: lazy creation must work
  assert(loadfile("probe/NeedSenseProbe/Probe.lua"))("NeedSenseProbe", {})
  lu.assertNotNil(SlashCmdList["NEEDSENSEPROBE"])

  local found
  for _, e in ipairs(NeedSenseProbeDB.log) do
    if e.kind == "register_failed" and e.data.event == "LOOT_HISTORY_UPDATE_DROP" then
      found = e
    end
  end
  lu.assertNotNil(found)
  lu.assertStrContains(found.data.err, "unknown event")

  -- a known event still registered after the failure
  local registered = false
  for _, f in ipairs(stub.frames) do
    if f.events.START_LOOT_ROLL then registered = true end
  end
  lu.assertTrue(registered)
end

function TestProbe:test_slash_commands_run_without_apis()
  for _, cmd in ipairs({ "api", "stats", "guid", "inspect", "post", "autopost on", "autopost off",
                         "item |cff|Hitem:1:0|h[x]|h|r", "clear" }) do
    SlashCmdList["NEEDSENSEPROBE"](cmd)
  end
  SlashCmdList["NEEDSENSEPROBE"]("api")
  lu.assertTrue(#NeedSenseProbeDB.log > 0)
end

-- Real client: the saved table replaces the global just before ADDON_LOADED.
function TestProbe:test_preload_entries_survive_savedvariables_replacement()
  stub.unknownEvents = { LOOT_HISTORY_UPDATE_DROP = true }
  stub.frames = {}
  NeedSenseProbeDB = nil
  assert(loadfile("probe/NeedSenseProbe/Probe.lua"))("NeedSenseProbe", {})
  NeedSenseProbeDB = { log = { { t = 1, kind = "old", data = {} } }, autoPost = true }
  stub.frames[1].scripts.OnEvent(stub.frames[1], "ADDON_LOADED", "NeedSenseProbe")
  local found, old = false, false
  for _, e in ipairs(NeedSenseProbeDB.log) do
    if e.kind == "register_failed" and e.data.event == "LOOT_HISTORY_UPDATE_DROP" then found = true end
    if e.kind == "old" then old = true end
  end
  lu.assertTrue(found)
  lu.assertTrue(old)
  lu.assertTrue(NeedSenseProbeDB.autoPost)
end
