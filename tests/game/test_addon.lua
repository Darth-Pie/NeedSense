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
  lu.assertEquals(self.ns.Addon.Version(), "1.2.3")
end

function TestAddon:test_version_falls_back_to_global()
  WOW.metadata.NeedSense = { Version = "4.5" }
  C_AddOns = nil
  lu.assertEquals(self.ns.Addon.Version(), "4.5")
end

function TestAddon:test_version_dev_without_api()
  C_AddOns = nil
  GetAddOnMetadata = nil
  lu.assertEquals(self.ns.Addon.Version(), "dev")
end
