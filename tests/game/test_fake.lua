-- The fake WoW API itself (tests/wow/fake.lua): later tasks rely on these behaviours.
local lu = require("luaunit")
GAME_TEST_FILE_ARGS = select("#", ...) -- run.lua passes game test files nothing

TestFake = {}

function TestFake:setUp()
  WOW.reset()
end

function TestFake:test_fire_calls_registered_frames_in_creation_order()
  local calls = {}
  local a = CreateFrame("Frame")
  local b = CreateFrame("Frame")
  local c = CreateFrame("Frame")
  for name, f in pairs({ a = a, b = b, c = c }) do
    f:SetScript("OnEvent", function(self, event, x) calls[#calls + 1] = { name, self == f, event, x } end)
  end
  b:RegisterEvent("E")
  a:RegisterEvent("E")
  WOW.fire("E", 7)
  lu.assertEquals(calls, { { "a", true, "E", 7 }, { "b", true, "E", 7 } })
  a:UnregisterEvent("E")
  calls = {}
  WOW.fire("E", 8)
  lu.assertEquals(calls, { { "b", true, "E", 8 } })
end

function TestFake:test_frame_basics()
  local f = CreateFrame("Frame", "NeedSenseTestFrame")
  lu.assertIs(NeedSenseTestFrame, f)
  lu.assertEquals(f:GetName(), "NeedSenseTestFrame")
  lu.assertTrue(f:IsShown())
  local shown = 0
  f:SetScript("OnShow", function() shown = shown + 1 end)
  f:Hide()
  lu.assertFalse(f:IsShown())
  f:Show()
  f:Show()
  lu.assertEquals(shown, 1)
  lu.assertIsFunction(f:GetScript("OnShow"))
  f:SetSize(10, 20)
  f:SetPoint("CENTER")
  lu.assertNil(f:SetMovable(true)) -- any capitalised method is a no-op
  lu.assertNil(f.notAMethod)
  local fs = f:CreateFontString(nil, "OVERLAY")
  fs:SetText("hi")
  lu.assertEquals(fs:GetText(), "hi")
  lu.assertNil(fs:SetFontObject(GameFontHighlight))
  local tex = f:CreateTexture(nil, "BACKGROUND")
  lu.assertNil(tex:SetColorTexture(1, 1, 1))
  WOW.reset()
  lu.assertNil(NeedSenseTestFrame)
end

function TestFake:test_is_visible_follows_parents()
  local outer = CreateFrame("Frame")
  local inner = CreateFrame("Frame", nil, outer)
  local fs = inner:CreateFontString(nil, "OVERLAY")
  lu.assertTrue(inner:IsVisible())
  lu.assertTrue(fs:IsVisible())
  outer:Hide()
  lu.assertTrue(inner:IsShown())
  lu.assertFalse(inner:IsVisible())
  lu.assertFalse(fs:IsVisible())
  outer:Show()
  inner:Hide()
  lu.assertFalse(inner:IsVisible())
  lu.assertTrue(outer:IsVisible())
end

function TestFake:test_event_registry_model()
  lu.assertNil(EventRegistry) -- reset: a client without one
  local got = {}
  local reg = WOW.useEventRegistry()
  lu.assertIs(EventRegistry, reg)
  local owner = reg:RegisterCallback("SetItemRef", function(...) got[#got + 1] = { ... } end)
  lu.assertEquals(type(owner), "number")
  reg:RegisterCallback("SetItemRef", function(...) got[#got + 1] = { ... } end, "mine")
  reg:TriggerEvent("SetItemRef", "addon:x", "[x]")
  reg:TriggerEvent("Other", 1)
  lu.assertEquals(got, { { owner, "addon:x", "[x]" }, { "mine", "addon:x", "[x]" } })
  WOW.reset()
  lu.assertNil(EventRegistry)
end

function TestFake:test_set_item_ref_fires_the_registry_for_addon_links()
  lu.assertErrorMsgContains("Unknown link type", WOW.clickLink, "addon:Other:x") -- no registry
  local got = {}
  WOW.useEventRegistry():RegisterCallback("SetItemRef", function(_, ...) got[#got + 1] = { ... } end)
  WOW.itemRefCalls = {}
  lu.assertEquals({ WOW.clickLink("addon:Other:x") }, {})
  lu.assertEquals(got, { { "addon:Other:x", "[link]", "LeftButton" } })
  lu.assertEquals(WOW.itemRefCalls, { { "addon:Other:x", "[link]", "LeftButton" } })
  lu.assertEquals({ WOW.clickLink("item:1::") }, { "shown", "item:1::" }) -- other links as before
  lu.assertEquals(#got, 1)
  lu.assertErrorMsgContains("Unknown link type", WOW.clickLink, "bogus:1")
end

function TestFake:test_addon_fields_on_widgets_do_not_break_the_fake()
  local f = CreateFrame("Frame", "NeedSenseRowFrame")
  local hits = 0
  f:SetScript("OnEvent", function() hits = hits + 1 end)
  f:RegisterEvent("E")
  f.name = f:CreateFontString()
  f.events = "mine"
  f.scripts = false
  f.shown = false
  f.kind, f.parent = 1, 2
  lu.assertEquals(f:GetName(), "NeedSenseRowFrame")
  lu.assertTrue(f:IsShown())
  WOW.fire("E")
  lu.assertEquals(hits, 1)
  f:Hide()
  lu.assertFalse(f:IsShown())
  local fs = f:CreateFontString()
  fs.text, fs.shown = "x", false
  fs:SetText("real")
  lu.assertEquals(fs:GetText(), "real")
  lu.assertTrue(fs:IsShown())
  local tex = f:CreateTexture()
  tex.shown = false
  lu.assertTrue(tex:IsShown())
  lu.assertEquals(WOW.state(fs).text, "real")
end

function TestFake:test_unknown_event_registration_raises()
  WOW.unknownEvents.NOPE = true
  local f = CreateFrame("Frame")
  lu.assertErrorMsgContains("NOPE", f.RegisterEvent, f, "NOPE")
  lu.assertFalse(f:IsEventRegistered("NOPE"))
end

function TestFake:test_timers_run_when_due_in_order()
  local ran = {}
  C_Timer.After(2, function() ran[#ran + 1] = "b@" .. GetTime() end)
  C_Timer.After(1, function()
    ran[#ran + 1] = "a@" .. GetTime()
    C_Timer.After(0.5, function() ran[#ran + 1] = "c@" .. GetTime() end)
  end)
  WOW.advance(0.9)
  lu.assertEquals(ran, {})
  WOW.advance(1.1)
  lu.assertEquals(ran, { "a@1", "c@1.5", "b@2" })
  lu.assertEquals(GetTime(), 2)
end

function TestFake:test_zero_delay_timer_runs_on_advance_zero()
  local ran = false
  C_Timer.After(0, function() ran = true end)
  lu.assertFalse(ran)
  WOW.advance(0)
  lu.assertTrue(ran)
end

function TestFake:test_chat_capture()
  C_ChatInfo.SendChatMessage("one", "PARTY")
  SendChatMessage("two", "RAID")
  lu.assertEquals(WOW.sent, { { msg = "one", chatType = "PARTY" }, { msg = "two", chatType = "RAID" } })
  lu.assertEquals(C_ChatInfo.SendAddonMessage("NeedSense", "HELLO", "PARTY"), 0)
  lu.assertEquals(WOW.addonSent, { { prefix = "NeedSense", msg = "HELLO", chatType = "PARTY" } })
  print("a", 1, nil)
  lu.assertEquals(WOW.printed, { "a 1 nil" })
end

function TestFake:test_loot_roll_apis()
  lu.assertNil(GetLootRollItemInfo(1))
  lu.assertNil(GetLootRollItemLink(1))
  WOW.rolls[1] = { link = "|Hitem:5:0|h[Lash]|h", name = "Lash", quality = 3, bop = true }
  WOW.rolls[2] = { name = "Bag", quality = 2 }
  local _, name, count, quality, bop = GetLootRollItemInfo(1)
  lu.assertEquals({ name, count, quality, bop }, { "Lash", 1, 3, true })
  lu.assertEquals(GetLootRollItemLink(1), "|Hitem:5:0|h[Lash]|h")
  lu.assertFalse(select(5, GetLootRollItemInfo(2)))
  lu.assertNil(GetLootRollItemLink(2))
  WOW.reset()
  lu.assertEquals(WOW.rolls, {})
end

function TestFake:test_addon_prefix_and_group_categories()
  lu.assertTrue(C_ChatInfo.RegisterAddonMessagePrefix("NeedSense"))
  lu.assertEquals(WOW.addonPrefixes, { "NeedSense" })
  lu.assertFalse(IsInGroup())
  lu.assertFalse(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
  WOW.group = { raid = false, members = {} }
  lu.assertTrue(IsInGroup())
  lu.assertTrue(IsInGroup(LE_PARTY_CATEGORY_HOME))
  lu.assertFalse(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
  WOW.group.instance = true
  lu.assertTrue(IsInGroup())
  lu.assertFalse(IsInGroup(LE_PARTY_CATEGORY_HOME))
  lu.assertTrue(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
end

function TestFake:test_unit_is_connected()
  lu.assertTrue(UnitIsConnected("player"))
  lu.assertFalse(UnitIsConnected("party1"))
  WOW.group = { raid = false, members = {
    { unit = "party1", guid = "G-1" }, { unit = "party2", guid = "G-2", connected = false } } }
  lu.assertTrue(UnitIsConnected("party1"))
  lu.assertFalse(UnitIsConnected("party2"))
end

function TestFake:test_slash_dispatch()
  local got = {}
  SLASH_NEEDSENSETEST1 = "/nstest"
  SLASH_NEEDSENSETEST2 = "/needsensetest"
  SlashCmdList.NEEDSENSETEST = function(msg) got[#got + 1] = msg end
  lu.assertTrue(WOW.slash("/NSTest set Frost Mage"))
  lu.assertTrue(WOW.slash("/needsensetest"))
  lu.assertTrue(WOW.slash("  /nstest  two  spaces "))
  lu.assertFalse(WOW.slash("/nope x"))
  lu.assertEquals(got, { "set Frost Mage", "", " two  spaces " })
  WOW.reset()
  lu.assertNil(SLASH_NEEDSENSETEST1)
  lu.assertNil(SlashCmdList.NEEDSENSETEST)
end

function TestFake:test_error_handler_records()
  geterrorhandler()("bad")
  lu.assertEquals(WOW.errors, { "bad" })
end

function TestFake:test_reset_clears_state()
  local f = CreateFrame("Frame")
  local hit = false
  f:SetScript("OnEvent", function() hit = true end)
  f:RegisterEvent("E")
  C_Timer.After(1, function() hit = true end)
  WOW.advance(0.5)
  SendChatMessage("x", "SAY")
  C_ChatInfo.SendAddonMessage("p", "m", "PARTY")
  print("x")
  geterrorhandler()("e")
  NeedSenseDB = {}
  WOW.reset()
  lu.assertEquals(GetTime(), 0)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.addonSent, {})
  lu.assertEquals(WOW.printed, {})
  lu.assertEquals(WOW.errors, {})
  lu.assertEquals(WOW.frames, {})
  lu.assertNil(NeedSenseDB)
  WOW.fire("E")
  WOW.advance(5)
  lu.assertFalse(hit)
end

function TestFake:test_boot_needs_toc_files()
  local saved = WOW.tocFiles
  WOW.tocFiles = {}
  local ok, err = pcall(WOW.boot)
  WOW.tocFiles = saved
  lu.assertFalse(ok)
  lu.assertStrContains(tostring(err), "WOW.tocFiles not set")
end

function TestFake:test_game_test_files_get_no_namespace()
  lu.assertEquals(GAME_TEST_FILE_ARGS, 0)
end

function TestFake:test_boot_loads_toc_into_fresh_namespace()
  local ns = WOW.boot()
  lu.assertIs(NS, ns)
  lu.assertIsTable(ns.Data.Specs)
  lu.assertIsTable(ns.Defaults)
  lu.assertIsTable(ns.Addon)
  local again = WOW.boot()
  lu.assertNotIs(again, ns)
  lu.assertNotIs(again.Data, ns.Data)
end

function TestFake:test_boot_prepare_runs_after_reset_before_load()
  local seen
  local ns = WOW.boot(function()
    WOW.unknownEvents.NEEDSENSE_MADE_UP_EVENT = true -- no module registers it
    seen = NS -- the namespace is not set yet
  end)
  lu.assertIs(WOW.unknownEvents.NEEDSENSE_MADE_UP_EVENT, true)
  lu.assertNotIs(seen, ns)
end

-- Report box (Task 5): date() with no time reads the fake clock, as the client reads its own; never the machine's.
function TestFake:test_date_without_a_time_follows_the_fake_clock()
  lu.assertEquals(date("%Y-%m-%d"), "2026-12-02")
  lu.assertEquals(date("%Y-%m-%d", WOW.epoch - 1), "2026-12-01") -- an explicit time still wins
  WOW.advance(86400)
  lu.assertEquals(date("%Y-%m-%d"), "2026-12-03")
  WOW.epoch = 0
  WOW.now = 0
  lu.assertEquals(date("%Y-%m-%d"), "1970-01-01")
end

-- Report box context (Task 5): the Forever client's build (client notes #1) and an English locale.
function TestFake:test_build_info_and_locale()
  local version, build, built, interface = GetBuildInfo()
  lu.assertEquals({ version, build, built, interface }, { "1.60.1", "71139", "Nov 24 2026", 16001 })
  lu.assertEquals(GetLocale(), "enUS")
end

-- Master loot: the loot method, the threshold, the loot window's slots and the
-- receive-loot strings, each set by the test and reset to its default.
function TestFake:test_master_loot_api_defaults_and_reset()
  lu.assertEquals(WOW.lootMethod, { method = "group" })
  lu.assertEquals({ C_PartyInfo.GetLootMethod() }, { "group" })
  WOW.lootMethod = { method = "master", party = 0, raid = 3 }
  lu.assertEquals({ C_PartyInfo.GetLootMethod() }, { "master", 0, 3 })
  lu.assertEquals(GetLootThreshold(), 2)
  WOW.lootThreshold = 4
  lu.assertEquals(GetLootThreshold(), 4)
  lu.assertEquals(GetNumLootItems(), 0)
  WOW.lootSlots = { "|Hitem:1|h[A]|h", false, "|Hitem:2|h[B]|h" }
  lu.assertEquals(GetNumLootItems(), 3)
  lu.assertEquals(GetLootSlotLink(1), "|Hitem:1|h[A]|h")
  lu.assertNil(GetLootSlotLink(2))
  lu.assertEquals(GetLootSlotLink(3), "|Hitem:2|h[B]|h")
  lu.assertEquals(LOOT_ITEM, "%s receives loot: %s.")
  lu.assertEquals(LOOT_ITEM_SELF, "You receive loot: %s.")
  C_PartyInfo, GetLootThreshold, GetNumLootItems, LOOT_ITEM = nil, nil, nil, nil
  WOW.reset()
  lu.assertEquals(WOW.lootMethod, { method = "group" })
  lu.assertEquals(WOW.lootThreshold, 2)
  lu.assertEquals(WOW.lootSlots, {})
  lu.assertEquals({ C_PartyInfo.GetLootMethod() }, { "group" })
  lu.assertEquals(GetLootThreshold(), 2)
  lu.assertEquals(GetNumLootItems(), 0)
  lu.assertEquals(LOOT_ITEM, "%s receives loot: %s.")
end

-- Report box (Task 5): an edit box's letter limit is recorded, and read back.
function TestFake:test_edit_box_max_letters_is_recorded()
  local box = CreateFrame("EditBox")
  lu.assertEquals(box:GetMaxLetters(), 0) -- the client's "no limit"
  box:SetMaxLetters(200)
  lu.assertEquals(WOW.state(box).maxLetters, 200)
  lu.assertEquals(box:GetMaxLetters(), 200)
end
