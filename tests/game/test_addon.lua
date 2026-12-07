local lu = require("luaunit")

TestAddon = {}

function TestAddon:setUp()
  self.ns = WOW.boot()
end

function TestAddon:test_settings_overlay_known_keys_only()
  local ns = self.ns
  NeedSenseDB = { settings = { announce = false, introLine = "x", bogus = 1 } }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(ns.Defaults.announce, false)
  lu.assertEquals(ns.Defaults.introLine, true) -- wrong type: unchanged
  lu.assertNil(ns.Defaults.bogus)
end

function TestAddon:test_settings_overlay_numbers()
  NeedSenseDB = { settings = { realUpgradePct = 7 } }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(self.ns.Defaults.realUpgradePct, 7)
end

function TestAddon:test_settings_overlay_merges_tables_one_level()
  local d = self.ns.Defaults
  local before = d.agreementMultiplier
  NeedSenseDB = { settings = { agreementMultiplier = { high = 2, bogus = 1, low = "x" } } }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertIs(d.agreementMultiplier, before) -- merged, never replaced
  lu.assertEquals(d.agreementMultiplier, { high = 2, medium = 1.5, low = 2 })
end

function TestAddon:test_settings_overlay_table_never_recurses()
  -- a default table holding a table: the saved inner table is ignored, not merged
  local d = self.ns.Defaults
  d.nested = { inner = { a = 1 }, n = 1 }
  NeedSenseDB = { settings = { nested = { inner = { a = 2 }, n = 3 } } }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(d.nested, { inner = { a = 1 }, n = 3 })
end

function TestAddon:test_non_table_saved_data_replaced()
  NeedSenseDB = "corrupt"
  WOW.fire("ADDON_LOADED", "NeedSense")
  -- loot: the loot log's table (Game/LootLog.lua), and reputation: the reputation store (Game/RepTracker.lua),
  -- both set up at load too
  local empty = { version = 1, players = {} }
  local loot = { runs = {}, members = {}, past = {} }
  lu.assertEquals(NeedSenseDB, { settings = {}, loot = loot, reputation = empty })
  NeedSenseDB = { settings = 5, other = 1 }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(NeedSenseDB, { settings = {}, other = 1, loot = loot, reputation = empty })
  lu.assertEquals(#WOW.errors, 0)
end

function TestAddon:test_failed_registration_records_nothing_and_can_retry()
  local ran = {}
  WOW.unknownEvents.NEEDSENSE_UNREGISTERED_EVENT = true
  -- P47: On never raises; it says false and remembers the rejected name
  lu.assertIs(self.ns.Addon.On("NEEDSENSE_UNREGISTERED_EVENT", function() ran[#ran + 1] = "first" end), false)
  lu.assertEquals(self.ns.Addon.Rejected(), { "NEEDSENSE_UNREGISTERED_EVENT" })
  WOW.unknownEvents.NEEDSENSE_UNREGISTERED_EVENT = nil
  lu.assertIs(self.ns.Addon.On("NEEDSENSE_UNREGISTERED_EVENT", function() ran[#ran + 1] = "second" end), true)
  WOW.fire("NEEDSENSE_UNREGISTERED_EVENT", "player")
  lu.assertEquals(ran, { "second" })
  lu.assertEquals(self.ns.Addon.Rejected(), {}) -- registered after all
  lu.assertIs(self.ns.Addon.On("NEEDSENSE_UNREGISTERED_EVENT", function() end), true) -- already registered
  lu.assertEquals(#WOW.errors, 0)
end

function TestAddon:test_rejected_names_sorted_without_duplicates()
  WOW.unknownEvents.ZED_EVENT = true
  WOW.unknownEvents.ALPHA_EVENT = true
  local A = self.ns.Addon
  lu.assertEquals(A.Rejected(), {})
  A.On("ZED_EVENT", function() end)
  A.On("ALPHA_EVENT", function() end)
  A.On("ZED_EVENT", function() end)
  lu.assertEquals(A.Rejected(), { "ALPHA_EVENT", "ZED_EVENT" })
  local list = A.Rejected()
  list[1] = "X" -- a copy
  lu.assertEquals(A.Rejected(), { "ALPHA_EVENT", "ZED_EVENT" })
end

function TestAddon:test_rejected_event_cannot_abort_a_file()
  -- M11: three events registered without a guard; Inspect registers INSPECT_READY
  -- after PLAYER_REGEN_ENABLED, so an abort there would stop it
  local ns = WOW.boot(function()
    WOW.unknownEvents.GET_ITEM_INFO_RECEIVED = true
    WOW.unknownEvents.UNIT_LEVEL = true
    WOW.unknownEvents.PLAYER_REGEN_ENABLED = true
  end)
  lu.assertEquals(ns.Addon.Rejected(), { "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED", "UNIT_LEVEL" })
  lu.assertNotNil(ns.Rolls) -- every file loaded
  lu.assertNotNil(ns.Hub)
  WOW.inspectable["G-a"] = { slots = {} }
  WOW.group = { raid = false, members = {
    { unit = "player", guid = "Player-1-SELF", first = "Self", classToken = "WARRIOR", level = 60 },
    { unit = "party1", guid = "G-a", first = "A", classToken = "MAGE", level = 60 },
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#WOW.inspects, 1)
  lu.assertTrue(ns.Inspect.Pending("G-a"))
  WOW.fire("INSPECT_READY", "G-a") -- still handled
  lu.assertEquals(WOW.inspectsCleared, 1)
  lu.assertEquals(#WOW.errors, 0)
end

function TestAddon:test_first_load_creates_saved_tables()
  lu.assertNil(NeedSenseDB)
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(type(NeedSenseDB), "table")
  lu.assertEquals(type(NeedSenseDB.settings), "table")
  lu.assertEquals(self.ns.Defaults.announce, true)
end

function TestAddon:test_existing_saved_data_kept()
  local db = { settings = {}, other = 1 }
  NeedSenseDB = db
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertIs(NeedSenseDB, db)
  lu.assertEquals(NeedSenseDB.other, 1)
end

function TestAddon:test_handler_error_does_not_stop_others()
  local ran = {}
  self.ns.Addon.On("PLAYER_LOGIN", function() error("boom") end)
  self.ns.Addon.On("PLAYER_LOGIN", function(...) ran[#ran + 1] = { ... } end)
  WOW.fire("PLAYER_LOGIN", "a", 2)
  lu.assertEquals(ran, { { "a", 2 } }) -- args without the event name
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(tostring(WOW.errors[1]), "boom")
end

function TestAddon:test_handlers_run_in_registration_order()
  local order = {}
  for i = 1, 3 do
    self.ns.Addon.On("GROUP_ROSTER_UPDATE", function() order[#order + 1] = i end)
  end
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(order, { 1, 2, 3 })
end

function TestAddon:test_other_addon_loaded_ignored()
  NeedSenseDB = { settings = { announce = false } }
  WOW.fire("ADDON_LOADED", "SomeOtherAddon")
  lu.assertEquals(self.ns.Defaults.announce, true)
  -- with no saved data at all, another addon's load creates none
  NeedSenseDB = nil
  WOW.fire("ADDON_LOADED", "SomeOtherAddon")
  lu.assertNil(NeedSenseDB)
end

function TestAddon:test_boot_rebuilds_defaults()
  local first = self.ns.Defaults
  NeedSenseDB = { settings = { announce = false } }
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(first.announce, false)
  local ns = WOW.boot()
  lu.assertNotIs(ns.Defaults, first)
  lu.assertEquals(ns.Defaults.announce, true)
  lu.assertIs(NS, ns)
end

function TestAddon:test_version_from_c_addons()
  WOW.metadata.NeedSense = { Version = "1.2.3" }
  GetAddOnMetadata = function() return "legacy" end
  lu.assertEquals(self.ns.Addon.Version(), "1.2.3") -- C_AddOns preferred
end

function TestAddon:test_version_falls_back_to_global()
  WOW.metadata.NeedSense = { Version = "4.5" }
  C_AddOns = nil
  lu.assertEquals(self.ns.Addon.Version(), "4.5")
end

-- Readable(v): a string NeedSense may index. The client marks some event values
-- secret (party chat in a boss fight); type() still says "string" for them.
function TestAddon:test_readable()
  local R = self.ns.Addon.Readable
  lu.assertTrue(R("!ns enh"))
  lu.assertTrue(R(""))
  lu.assertFalse(R(nil))
  lu.assertFalse(R(12))
  lu.assertFalse(R({}))
  WOW.secrets["locked"] = true
  lu.assertFalse(R("locked"))
  issecretvalue = nil -- a client without the function: plain strings still read
  lu.assertTrue(R("locked"))
end

function TestAddon:test_version_dev_without_api()
  C_AddOns = nil
  GetAddOnMetadata = nil
  lu.assertEquals(self.ns.Addon.Version(), "dev")
end

function TestAddon:test_print_prefixes_icon_and_name()
  local ns = self.ns
  WOW.printed = {}
  ns.Print("hello")
  lu.assertEquals(#WOW.printed, 1)
  lu.assertEquals(WOW.printed[1], "|T" .. ns.ICONS.die .. ":14|t |cff9a9cffNeedSense|r hello")
end

function TestAddon:test_print_strips_own_name()
  local ns = self.ns
  WOW.printed = {}
  ns.Print("NeedSense: not scored: x")
  ns.Print("NeedSense commands:")
  lu.assertEquals(WOW.printed[1], "|T" .. ns.ICONS.die .. ":14|t |cff9a9cffNeedSense|r not scored: x")
  lu.assertEquals(WOW.printed[2], "|T" .. ns.ICONS.die .. ":14|t |cff9a9cffNeedSense|r commands:")
end

-- Final review 8: a verdict line ("[NeedSense] ...", as /ns test and a self !ns reply print it) loses its tag too.
function TestAddon:test_print_strips_the_bracketed_tag()
  local ns = self.ns
  WOW.printed = {}
  ns.Print("[NeedSense] Willow Pants: Kaelith (+22%)", "test")
  ns.Print("[NeedSense recap] stays") -- another tag is text, not the name
  lu.assertEquals(WOW.printed[1], "|T" .. ns.ICONS.test .. ":14|t |cff9a9cffNeedSense|r Willow Pants: Kaelith (+22%)")
  lu.assertEquals(WOW.printed[2], "|T" .. ns.ICONS.die .. ":14|t |cff9a9cffNeedSense|r [NeedSense recap] stays")
end

function TestAddon:test_print_other_icon()
  local ns = self.ns
  WOW.printed = {}
  ns.Print("recap", "loot")
  lu.assertEquals(WOW.printed[1], "|T" .. ns.ICONS.loot .. ":14|t |cff9a9cffNeedSense|r recap")
  lu.assertNotEquals(ns.ICONS.loot, ns.ICONS.die)
end

function TestAddon:test_icons_are_forward_slash_texture_paths()
  for _, key in ipairs({ "die", "group", "test", "hide", "info", "loot", "post", "copy" }) do
    lu.assertEquals(self.ns.ICONS[key], "Interface/AddOns/NeedSense/Media/icons/" .. key .. ".tga")
  end
end
