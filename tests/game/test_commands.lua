local lu = require("luaunit")

TestCommands = {}

local SELF, GROM, THRALL, GROM2 = "G-self", "G-grom", "G-thrall", "G-grom2"

local function member(unit, guid, first, class, last)
  return { unit = unit, guid = guid, first = first, last = last, classToken = class, level = 60,
    leader = unit == "player" }
end

-- The local chat line ns.Print makes of `text` (already without a leading "NeedSense: ").
local function iconned(ns, text, key)
  return "|T" .. ns.ICONS[key or "die"] .. ":14|t |cff9a9cffNeedSense|r " .. text
end

-- A group line ("[NeedSense] ...") as ns.Print shows it: the tag is not said twice (final review 8).
local TAG = "[NeedSense] "
local function untagged(line)
  lu.assertEquals(line:sub(1, #TAG), TAG, "the posted line carries the tag")
  return line:sub(#TAG + 1)
end

local function chat(text, event, guid, sender)
  WOW.fire(event or "CHAT_MSG_PARTY", text, sender or "Peer-Realm", "", "", "", "", 0, 0, "", 0, 1, guid)
end

function TestCommands:setUp()
  self.ns = WOW.boot()
  self.posted, self.postResult = nil, nil
  local specs = self.ns.Data.Specs
  specs.SHAMAN_ENHANCEMENT.specIds = { 9001 }
  WOW.group = { raid = false, members = {
    member("player", SELF, "Self", "WARRIOR"),
    member("party1", GROM, "Grom", "SHAMAN", "Hellscream"),
    member("party2", THRALL, "Thrall", "SHAMAN"),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  self.ns.Announce.Post = function(lines, key)
    self.posted = self.posted or {}
    self.posted[#self.posted + 1] = { lines = lines, key = key }
    return self.postResult ~= false
  end
end

function TestCommands:test_help()
  WOW.slash("/ns help")
  lu.assertTrue(#WOW.printed > 1)
  lu.assertStrContains(WOW.printed[1], "NeedSense")
  local n = #WOW.printed
  WOW.slash("/ns bogus")
  lu.assertTrue(#WOW.printed > n)
  n = #WOW.printed
  WOW.slash("/needsense") -- the alias with no arguments opens the hub (Task 13)
  lu.assertEquals(#WOW.printed, n)
  lu.assertTrue(_G.NeedSenseHub:IsShown())
end

-- /ns announce: the posting switch without the minimap button (UI review C2). The store is
-- NeedSenseDB.settings.announce and the live ns.Defaults.announce; Settings.Set writes both.
function TestCommands:test_announce_off_and_on_write_the_setting()
  local ns = self.ns
  lu.assertEquals(ns.Defaults.announce, true)
  local n = #WOW.addonSent
  WOW.slash("/ns announce off")
  lu.assertEquals(NeedSenseDB.settings.announce, false)
  lu.assertEquals(ns.Defaults.announce, false)
  lu.assertEquals(#WOW.addonSent, n + 1) -- the election is told: BYE
  lu.assertStrContains(WOW.addonSent[n + 1].msg, "BYE ")
  lu.assertStrContains(WOW.printed[#WOW.printed], "Posting advice in group chat is off")
  WOW.slash("/ns ANNOUNCE  On ")
  lu.assertEquals(NeedSenseDB.settings.announce, true)
  lu.assertEquals(ns.Defaults.announce, true)
  lu.assertEquals(#WOW.addonSent, n + 2)
  lu.assertStrContains(WOW.addonSent[n + 2].msg, "HELLO ")
  lu.assertStrContains(WOW.printed[#WOW.printed], "Posting advice in group chat is on")
end

function TestCommands:test_announce_alone_says_the_state_and_writes_nothing()
  local function saved() -- the stored value, nil when nothing was ever written
    if type(NeedSenseDB) ~= "table" or type(NeedSenseDB.settings) ~= "table" then return nil end
    return NeedSenseDB.settings.announce
  end
  local sent = #WOW.addonSent
  WOW.slash("/ns announce")
  lu.assertStrContains(WOW.printed[#WOW.printed], "Posting advice in group chat is on")
  lu.assertStrContains(WOW.printed[#WOW.printed], "/ns announce off")
  lu.assertNil(saved())
  local n = #WOW.printed
  WOW.slash("/ns announce maybe")
  lu.assertEquals(#WOW.printed, n + 1)
  lu.assertStrContains(WOW.printed[n + 1], "Usage: /ns announce on")
  lu.assertNil(saved())
  lu.assertEquals(self.ns.Defaults.announce, true)
  lu.assertEquals(#WOW.addonSent, sent)
end

function TestCommands:test_announce_off_survives_a_reload()
  WOW.slash("/ns announce off")
  local saved = NeedSenseDB -- what the client writes to disk
  local ns2 = WOW.boot(function() NeedSenseDB = saved end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(ns2.Defaults.announce, false)
  WOW.group = { raid = false, members = {
    member("player", SELF, "Self", "WARRIOR"),
    member("party1", GROM, "Grom", "SHAMAN", "Hellscream"),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(10)
  lu.assertEquals(#WOW.sent, 0) -- no intro line
  lu.assertEquals(#WOW.addonSent, 0) -- and no HELLO: a silent copy stays out of the election
  WOW.slash("/ns announce")
  lu.assertStrContains(WOW.printed[#WOW.printed], "Posting advice in group chat is off")
  lu.assertStrContains(WOW.printed[#WOW.printed], "/ns announce on")
end

function TestCommands:test_help_lines_have_icons()
  WOW.slash("/ns help")
  local want = { "/ns - ", "/ns test ", "/ns set ", "/ns announce ", "/ns minimap ", "/ns loot ", "/ns report ",
    "/ns help " }
  for _, start in ipairs(want) do
    local found
    for _, line in ipairs(WOW.printed) do
      if line:find("NeedSense|r   " .. start, 1, true) then
        found = line
        lu.assertStrContains(line, "|T")
      end
    end
    lu.assertNotNil(found, "no help line for " .. start)
  end
  local loot
  for _, line in ipairs(WOW.printed) do
    if line:find("/ns loot - open the loot recap", 1, true) then loot = line end
  end
  lu.assertNotNil(loot)
  -- the !ns lines are plain group-chat text, printed unchanged
  local bang = 0
  for _, line in ipairs(WOW.printed) do
    if line:find("!ns", 1, true) then
      bang = bang + 1
      lu.assertNil(line:find("|T", 1, true))
    end
  end
  lu.assertEquals(bang, 2)
end

function TestCommands:test_help_ends_with_weights_origin()
  self.ns.Data.WeightsOrigin = { name = "Pawn Forever", version = "1.4.0", date = "2026-12-01" }
  WOW.slash("/ns help")
  lu.assertEquals(WOW.printed[#WOW.printed], iconned(self.ns, "Stat weights: Pawn Forever 1.4.0 (1 Dec 2026)", "info"))
  self.ns.Data.WeightsOrigin = nil
  WOW.printed = {}
  WOW.slash("/ns help")
  lu.assertStrContains(WOW.printed[#WOW.printed], "!ns auto") -- the last help line; no origin line
  lu.assertNil(WOW.printed[#WOW.printed]:find("Stat weights", 1, true))
end

-- /ns rep (reputation tracker design 6.4). The store is NeedSenseDB.reputation, the setting
-- NeedSenseDB.settings.reputation; the clear popup is the NeedSense frame NeedSenseConfirmClear.
local REP_GUID = "Player-1-0000C"

local function loadStore(self)
  WOW.fire("ADDON_LOADED", "NeedSense")
  local db = self.ns.RepTracker.Store()
  lu.assertTrue(self.ns.RepStore.Record(db, REP_GUID, "Kaelith", "MAGE", { type = "BIGGER_UPGRADE",
    itemName = "Test Blade", time = WOW.epoch, instance = "Testhold", won = true, rollerGain = 1, best = 25,
    specSource = "every" }, WOW.epoch))
  return db
end

local function popup() return _G.NeedSenseConfirmClear end

local function lastPrinted() return WOW.printed[#WOW.printed] end

function TestCommands:test_rep_on_and_off_write_the_setting_and_print_the_state()
  WOW.slash("/ns rep off")
  lu.assertEquals(NeedSenseDB.settings.reputation, false)
  lu.assertEquals(self.ns.Defaults.reputation, false)
  lu.assertStrContains(lastPrinted(), "/ns rep on")
  WOW.slash("/ns rep on")
  lu.assertEquals(NeedSenseDB.settings.reputation, true)
  lu.assertEquals(self.ns.Defaults.reputation, true)
  lu.assertStrContains(lastPrinted(), "/ns rep off")
  WOW.slash("/ns REP Off")
  lu.assertEquals(self.ns.Defaults.reputation, false)
end

function TestCommands:test_rep_unknown_word_prints_usage_and_writes_nothing()
  loadStore(self)
  WOW.printed = {}
  WOW.slash("/ns rep maybe")
  lu.assertEquals(WOW.printed, { iconned(self.ns,
    "Usage: /ns rep, /ns rep on, /ns rep off, or /ns rep clear", "loot") })
  lu.assertNil(NeedSenseDB.settings and NeedSenseDB.settings.reputation)
  lu.assertEquals(self.ns.Defaults.reputation, true)
  lu.assertTrue(popup() == nil or not popup():IsShown(), "no popup")
  lu.assertNotNil(self.ns.RepTracker.Store().players[REP_GUID])
end

function TestCommands:test_rep_alone_opens_the_reputation_page()
  local shown = {}
  self.ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  WOW.printed = {}
  WOW.slash("/ns rep")
  lu.assertEquals(shown, { "reputation" })
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_rep_clear_asks_first_cancel_keeps_confirm_empties()
  local db = loadStore(self)
  local refreshed = 0
  self.ns.Hub.Refresh = function() refreshed = refreshed + 1 end
  WOW.slash("/ns rep clear")
  lu.assertNotNil(popup())
  lu.assertTrue(popup():IsShown())
  lu.assertEquals(popup().confirm:GetText(), "Delete everything")
  lu.assertEquals(popup().cancel:GetText(), "Cancel")
  lu.assertNotNil(db.players[REP_GUID], "asking deletes nothing")
  popup().cancel:Click()
  lu.assertFalse(popup():IsShown())
  lu.assertNotNil(db.players[REP_GUID], "Cancel leaves the store unchanged")
  lu.assertEquals(db.players[REP_GUID].offenses[1].itemName, "Test Blade")
  lu.assertEquals(refreshed, 0)
  WOW.slash("/ns rep clear")
  lu.assertTrue(popup():IsShown())
  popup().confirm:Click()
  lu.assertFalse(popup():IsShown())
  lu.assertEquals(NeedSenseDB.reputation, { version = 1, players = {} })
  lu.assertIs(NeedSenseDB.reputation, db, "the store keeps its identity")
  lu.assertEquals(refreshed, 1)
  lu.assertEquals(#WOW.errors, 0)
end

function TestCommands:test_rep_clear_works_with_the_tracker_off()
  local db = loadStore(self)
  WOW.slash("/ns rep off")
  WOW.slash("/ns rep clear")
  popup().confirm:Click()
  lu.assertEquals(db.players, {})
end

function TestCommands:test_help_lists_rep()
  WOW.printed = {}
  WOW.slash("/ns help")
  local found
  for _, line in ipairs(WOW.printed) do
    if line:find("  /ns rep - the players NeedSense remembers (on, off, clear)", 1, true) then found = true end
  end
  lu.assertTrue(found)
end

function TestCommands:test_help_lists_report()
  WOW.printed = {}
  WOW.slash("/ns help")
  local at, helpAt
  for i, line in ipairs(WOW.printed) do
    if line:find("  /ns report - report a problem or a wrong grading", 1, true) then at = i end
    if line:find("  /ns help - show this list", 1, true) then helpAt = i end
  end
  lu.assertNotNil(at)
  lu.assertEquals(helpAt, at + 1) -- just before /ns help
end

-- /ns report opens the report box for any problem (report-link design 4), through the real box.
function TestCommands:test_slash_report_opens_the_problem_box()
  WOW.printed = {}
  lu.assertTrue(WOW.slash("/ns Report"))
  local box = _G.NeedSenseReport
  lu.assertNotNil(box)
  lu.assertTrue(box:IsShown())
  lu.assertEquals(box.title:GetText(), "Report a problem")
  lu.assertEquals(#WOW.printed, 0) -- no help text
  lu.assertNil(type(NeedSenseDB) == "table" and NeedSenseDB.reportDay or nil) -- opening counts nothing
  lu.assertEquals(WOW.errors, {})
end

function TestCommands:test_no_args_toggles_hub()
  local toggled = 0
  self.ns.Hub = { Toggle = function() toggled = toggled + 1 end }
  WOW.slash("/ns")
  lu.assertEquals(toggled, 1)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_slash_loot_shows_the_loot_page()
  local shown = {}
  self.ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  WOW.slash("/ns loot")
  lu.assertEquals(shown, { "Loot" })
  lu.assertEquals(#WOW.printed, 0) -- no help text
end

function TestCommands:test_slash_test_prints_never_posts()
  local seen
  self.ns.Players.Snapshot = function() return { "P" } end
  self.ns.Rolls.Judge = function(link, players, cb)
    seen = { link = link, players = players }
    cb({ "[NeedSense] a", "[NeedSense] b" }, "v")
  end
  WOW.slash("/ns test |cff0070dd|Hitem:1:::|h[Thing]|h|r")
  lu.assertEquals(seen.link, "|cff0070dd|Hitem:1:::|h[Thing]|h|r")
  lu.assertEquals(seen.players, { "P" })
  lu.assertEquals(WOW.printed, -- final review 8: the verdict's "[NeedSense] " is not said twice
    { iconned(self.ns, "a", "test"), iconned(self.ns, "b", "test") })
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.sent, 0)
end

function TestCommands:test_slash_test_usage_and_reasons()
  WOW.slash("/ns test")
  lu.assertEquals(WOW.printed, { iconned(self.ns, "Usage: /ns test <shift-click an item>", "test") })
  self.ns.Rolls.Judge = function(_, _, cb) cb(nil, "notgear") end
  WOW.slash("/ns test |Hitem:1:::|h[T]|h")
  lu.assertEquals(WOW.printed[2], iconned(self.ns, "that isn't equippable gear", "test"))
  self.ns.Rolls.Judge = function(_, _, cb) cb(nil, "uncached") end
  WOW.slash("/ns test |Hitem:1:::|h[T]|h")
  lu.assertEquals(WOW.printed[3], iconned(self.ns, "couldn't read that item", "test"))
end

function TestCommands:test_slash_test_engine_error_is_contained()
  self.ns.Rolls.Judge = function() error("boom") end
  WOW.slash("/ns test |Hitem:1:::|h[T]|h")
  lu.assertEquals(WOW.printed, { iconned(self.ns, "couldn't judge that item", "test") })
  lu.assertEquals(#WOW.errors, 1)
  lu.assertStrContains(WOW.errors[1], "boom")
end

function TestCommands:test_slash_test_works_solo()
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  local n
  self.ns.Rolls.Judge = function(_, players, cb) n = #players cb({}, "v") end
  self.ns.Players.Snapshot = function() return { "me" } end
  WOW.slash("/ns test |Hitem:1:::|h[T]|h")
  lu.assertEquals(n, 1)
end

function TestCommands:test_slash_set_by_first_name()
  WOW.slash("/ns set grom ENH")
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
  lu.assertEquals(select(2, self.ns.Roster.Declaration(GROM)), "user")
  lu.assertEquals(#self.posted, 1)
  lu.assertNil(self.posted[1].key)
  lu.assertEquals(self.posted[1].lines,
    { self.ns.Format.LootSpecSet("Grom Hellscream", "SHAMAN_ENHANCEMENT", self.ns.Data) })
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_slash_set_full_name()
  WOW.slash("/ns set Grom Hellscream enh")
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
end

function TestCommands:test_slash_set_prints_when_not_posted()
  self.postResult = false
  WOW.slash("/ns set thrall enh")
  lu.assertEquals(WOW.printed,
    { iconned(self.ns, untagged(self.ns.Format.LootSpecSet("Thrall", "SHAMAN_ENHANCEMENT", self.ns.Data)), "group") })
end

function TestCommands:test_slash_set_unchanged_is_silent()
  WOW.slash("/ns set thrall enh")
  WOW.printed = {}
  self.posted = nil
  WOW.slash("/ns set thrall enh")
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_slash_set_ambiguous_first_name_fails()
  WOW.group.members[#WOW.group.members + 1] = member("party3", GROM2, "Grom", "SHAMAN", "Other")
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.slash("/ns set grom enh")
  lu.assertEquals(WOW.printed, { iconned(self.ns, "no group member named grom", "group") })
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  WOW.slash("/ns set Grom Other enh")
  lu.assertEquals(self.ns.Roster.Declaration(GROM2), "SHAMAN_ENHANCEMENT")
end

function TestCommands:test_slash_set_unknown_member_and_usage()
  WOW.slash("/ns set nobody enh")
  lu.assertEquals(WOW.printed[1], iconned(self.ns, "no group member named nobody", "group"))
  WOW.slash("/ns set grom")
  lu.assertEquals(WOW.printed[2], iconned(self.ns, "Usage: /ns set <name> <spec>", "group"))
  WOW.slash("/ns set")
  lu.assertEquals(WOW.printed[3], iconned(self.ns, "Usage: /ns set <name> <spec>", "group"))
end

function TestCommands:test_slash_set_wrong_class_alias()
  WOW.slash("/ns set grom arms")
  lu.assertEquals(WOW.printed, { iconned(self.ns, "arms isn't a Shaman spec", "group") })
  lu.assertNil(self.posted)
end

function TestCommands:test_bang_ns_declares_and_announces()
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
  lu.assertEquals(select(2, self.ns.Roster.Declaration(GROM)), "declared")
  lu.assertEquals(#self.posted, 1)
  lu.assertNil(self.posted[1].key)
  lu.assertEquals(#WOW.printed, 0)
  chat("!ns enh", "CHAT_MSG_PARTY", GROM) -- unchanged: silent
  lu.assertEquals(#self.posted, 1)
end

function TestCommands:test_bang_ns_all_group_events_and_own()
  for _, e in ipairs({ "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }) do
    self.ns.Roster.Declare(THRALL, nil, nil)
    chat("!ns enh", e, THRALL)
    lu.assertEquals(self.ns.Roster.Declaration(THRALL), "SHAMAN_ENHANCEMENT", e)
  end
  chat("!ns arms", "CHAT_MSG_PARTY", SELF)
  lu.assertEquals(self.ns.Roster.Declaration(SELF), "WARRIOR_ARMS")
end

function TestCommands:test_bang_ns_from_non_member_ignored()
  chat("!ns enh", "CHAT_MSG_PARTY", "G-stranger")
  chat("!ns enh", "CHAT_MSG_PARTY", nil)
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_bang_ns_wrong_class_alias_ignored()
  chat("!ns arms", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_bang_ns_whisper_ignored()
  chat("!ns enh", "CHAT_MSG_WHISPER", GROM)
  chat("!ns enh", "CHAT_MSG_SAY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  lu.assertNil(self.posted)
end

function TestCommands:test_bang_ns_other_text_ignored()
  chat("hello !ns enh", "CHAT_MSG_PARTY", GROM)
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.posted)
end

-- Run 2: party chat during a boss fight arrives locked (secret text, name, GUID).
function TestCommands:test_bang_ns_locked_text_or_sender_skipped()
  WOW.secrets["!ns enh"] = true
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  WOW.secrets = { [GROM] = true }
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  lu.assertNil(self.posted)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.errors, 0)
end

function TestCommands:test_unknown_chat_event_does_not_break_load()
  WOW.boot(function() WOW.unknownEvents.CHAT_MSG_RAID_LEADER = true end)
  lu.assertNotNil(SlashCmdList["NEEDSENSE"])
end

-- P39: one declare path for /ns set, !ns and the Group page's dropdown.

function TestCommands:test_set_loot_spec_user_prints_when_not_posted()
  local C = self.ns.Commands
  self.postResult = false
  lu.assertTrue(C.SetLootSpec(GROM, "SHAMAN_ENHANCEMENT", "user"))
  lu.assertEquals({ self.ns.Roster.Declaration(GROM) }, { "SHAMAN_ENHANCEMENT", "user" })
  local line = self.ns.Format.LootSpecSet("Grom Hellscream", "SHAMAN_ENHANCEMENT", self.ns.Data)
  lu.assertEquals(self.posted, { { lines = { line }, key = nil } })
  lu.assertEquals(WOW.printed, { iconned(self.ns, untagged(line), "group") })
  -- the same spec again: silent
  lu.assertFalse(C.SetLootSpec(GROM, "SHAMAN_ENHANCEMENT", "user"))
  lu.assertEquals(#self.posted, 1)
  lu.assertEquals(#WOW.printed, 1)
end

function TestCommands:test_set_loot_spec_declared_never_prints()
  self.postResult = false
  lu.assertTrue(self.ns.Commands.SetLootSpec(THRALL, "SHAMAN_ENHANCEMENT", "declared"))
  lu.assertEquals(#self.posted, 1)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_set_loot_spec_posted_does_not_print()
  lu.assertTrue(self.ns.Commands.SetLootSpec(GROM, "SHAMAN_ENHANCEMENT", "user"))
  lu.assertEquals(#self.posted, 1)
  lu.assertEquals(#WOW.printed, 0)
end

function TestCommands:test_set_loot_spec_ignores_non_members()
  lu.assertFalse(self.ns.Commands.SetLootSpec("G-nobody", "SHAMAN_ENHANCEMENT", "user"))
  lu.assertNil(self.ns.Roster.Declaration("G-nobody"))
  lu.assertNil(self.posted)
end

function TestCommands:test_slash_set_and_bang_ns_use_set_loot_spec()
  local calls = {}
  self.ns.Commands.SetLootSpec = function(guid, specId, source)
    calls[#calls + 1] = { guid, specId, source }
  end
  WOW.slash("/ns set grom enh")
  chat("!ns enh", "CHAT_MSG_PARTY", THRALL)
  lu.assertEquals(calls, { { GROM, "SHAMAN_ENHANCEMENT", "user" }, { THRALL, "SHAMAN_ENHANCEMENT", "declared" } })
  lu.assertNil(self.ns.Roster.Declaration(GROM))
end

-- P48: one public confirmation per player per Defaults.announceSeenSec.
function TestCommands:test_alternating_bang_ns_posts_once_per_window()
  self.ns.Defaults.introLine = false -- the joining intro would go through Post too
  for i = 1, 6 do
    chat(i % 2 == 1 and "!ns enh" or "!ns resto", "CHAT_MSG_PARTY", GROM)
    WOW.advance(1)
  end
  lu.assertEquals(#self.posted, 1)
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_RESTORATION") -- the last one stands
  lu.assertEquals(#WOW.printed, 0)
  -- another player has their own window
  chat("!ns enh", "CHAT_MSG_PARTY", THRALL)
  lu.assertEquals(#self.posted, 2)
  -- once the window has passed, the next change posts again
  WOW.advance(self.ns.Defaults.announceSeenSec)
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#self.posted, 3)
end

function TestCommands:test_user_change_in_window_prints_locally()
  local C = self.ns.Commands
  lu.assertTrue(C.SetLootSpec(GROM, "SHAMAN_ENHANCEMENT", "declared"))
  lu.assertEquals(#self.posted, 1)
  lu.assertTrue(C.SetLootSpec(GROM, "SHAMAN_RESTORATION", "user"))
  lu.assertEquals(#self.posted, 1) -- not posted again within the window
  lu.assertEquals({ self.ns.Roster.Declaration(GROM) }, { "SHAMAN_RESTORATION", "user" })
  lu.assertEquals(WOW.printed,
    { iconned(self.ns, untagged(self.ns.Format.LootSpecSet("Grom Hellscream", "SHAMAN_RESTORATION", self.ns.Data)), "group") })
end

function TestCommands:test_unsent_post_does_not_start_the_window()
  self.postResult = false -- not the announcer: nothing went out
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  self.postResult = true
  chat("!ns resto", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#self.posted, 2)
end

-- D4: /ns test shows the tooltip lines NeedSense couldn't score.
function TestCommands:test_slash_test_prints_unread_lines_after_verdict()
  self.ns.Rolls.Judge = function(_, _, cb)
    cb({ "[NeedSense] a" }, { item = { unreadLines = { "Equip: Something odd 5%.", "Use: Boom." } } })
  end
  WOW.slash("/ns test |Hitem:1:::|h[T]|h")
  lu.assertEquals(WOW.printed, { iconned(self.ns, "a", "test"),
    iconned(self.ns, "not scored: Equip: Something odd 5%.", "test"),
    iconned(self.ns, "not scored: Use: Boom.", "test") })
  lu.assertNil(self.posted)
end

function TestCommands:test_slash_test_end_to_end_unread_line()
  local link = "|cffa335ee|Hitem:4242::::::::60:::::|h[Odd Ring]|h|r"
  WOW.items[link] = { name = "Odd Ring", quality = 4, minLevel = 60, equipLoc = "INVTYPE_FINGER",
    classID = 4, subclassID = 0, bindType = 1,
    lines = { "Odd Ring", "+5 Stamina", "Equip: Reduces the chance to be dodged or parried by 1%." } }
  WOW.slash("/ns test " .. link)
  lu.assertTrue(#WOW.printed >= 2)
  lu.assertEquals(WOW.printed[#WOW.printed],
    iconned(self.ns, "not scored: Equip: Reduces the chance to be dodged or parried by 1%.", "test"))
  lu.assertEquals(#WOW.sent, 0)
end

-- !ns / !ns help / !ns auto: the announcer whispers the member (event arg 2) what
-- NeedSense has them down as (spec 2026-12-02-ns-help-reply).

local function whispers()
  local out = {}
  for _, s in ipairs(WOW.sent) do
    lu.assertEquals(s.chatType, "WHISPER")
    lu.assertEquals(s.target, "Peer-Realm")
    out[#out + 1] = s.msg
  end
  return out
end

-- One whisper line: run 3 showed a multi-line whisper arriving out of order.
local TAIL = " Spec words for Shaman: ele, enh, resto. Type !ns <word> in group chat to set it, or !ns auto to clear it."
local GUESSED = "[NeedSense] No spec set, so NeedSense guesses yours from your class (marked ?)." .. TAIL

function TestCommands:test_bang_ns_help_whispers_guess()
  lu.assertTrue(self.ns.Announce.IsAnnouncer())
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(whispers(), { GUESSED })
  lu.assertNil(self.posted) -- a whisper, never a group line
  lu.assertEquals(#WOW.printed, 0)
  lu.assertEquals(#WOW.errors, 0)
end

function TestCommands:test_bang_ns_help_whispers_declared_spec()
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  chat("!NS Help", "CHAT_MSG_RAID", GROM)
  lu.assertEquals(whispers(), { "[NeedSense] You're down as Enhancement (from your !ns)." .. TAIL })
end

function TestCommands:test_bang_ns_bad_word_gets_help()
  chat("!ns bogus", "CHAT_MSG_PARTY", GROM)
  chat("!ns arms", "CHAT_MSG_PARTY", THRALL) -- a warrior word from a shaman
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  lu.assertNil(self.ns.Roster.Declaration(THRALL))
  lu.assertEquals(whispers(), { GUESSED, GUESSED })
end

function TestCommands:test_bang_ns_valid_word_declares_without_whisper()
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
  lu.assertEquals(#WOW.sent, 0)
end

function TestCommands:test_bang_ns_auto_clears_and_whispers()
  local refreshed = 0
  self.ns.Hub.Refresh = function() refreshed = refreshed + 1 end
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "user")
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  lu.assertEquals(refreshed, 1)
  lu.assertEquals(whispers(), { "[NeedSense] Cleared. NeedSense guesses your spec from your class now (marked ?)." })
  -- then !ns says it is a guess again
  WOW.advance(10)
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(WOW.sent[2].msg, GUESSED)
end

function TestCommands:test_bang_ns_whisper_rate_limited_per_member()
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  chat("!ns help", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#WOW.sent, 1)
  chat("!ns", "CHAT_MSG_PARTY", THRALL) -- another member has their own window
  lu.assertEquals(#WOW.sent, 2)
  WOW.advance(9)
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#WOW.sent, 2)
  WOW.advance(1)
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#WOW.sent, 3)
end

function TestCommands:test_bang_ns_not_announcer_no_whisper_but_auto_clears()
  self.ns.Announce.IsAnnouncer = function() return false end
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM))
  chat("!ns", "CHAT_MSG_PARTY", THRALL)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.printed, 0)
end

-- Review finding 2: a client with announcing off is left out of the others'
-- election (P31) but may count itself as announcer; it must not whisper too.
function TestCommands:test_bang_ns_no_whisper_when_announce_off()
  self.ns.Defaults.announce = false
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  chat("!ns auto", "CHAT_MSG_PARTY", THRALL)
  lu.assertEquals(#WOW.sent, 0)
end

function TestCommands:test_bang_ns_own_request_prints_locally_when_announcer()
  chat("!ns", "CHAT_MSG_PARTY", SELF)
  lu.assertEquals(#WOW.sent, 0)
  local p = self.ns.Players.Build(SELF)
  local info = p and { specId = p.lootSpec, source = p.lootSpecSource, guessed = p.roleUnclear or not p.lootSpec }
    or { guessed = true }
  local want = {}
  for i, line in ipairs(self.ns.Format.HelpReply(info, "WARRIOR", self.ns.Data)) do want[i] = iconned(self.ns, untagged(line)) end
  lu.assertEquals(#want, 1)
  lu.assertStrContains(want[1], "Spec words for Warrior:")
  lu.assertEquals(WOW.printed, want)
end

-- Review finding 3: when another NeedSense is the announcer it whispers the
-- player, so the player's own client stays quiet (no answer twice).
function TestCommands:test_bang_ns_own_request_silent_when_not_announcer()
  self.ns.Announce.IsAnnouncer = function() return false end
  chat("!ns", "CHAT_MSG_PARTY", SELF)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.printed, 0)
end

-- Review finding 1: help and auto have separate windows, so the confirmation
-- of an !ns auto typed right after reading the help still arrives.
function TestCommands:test_bang_ns_auto_right_after_help_still_confirms()
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#WOW.sent, 2)
  lu.assertStrContains(WOW.sent[2].msg, "Cleared.")
end

-- Review finding 4: a declaration right after !ns auto is announced again.
function TestCommands:test_bang_ns_redeclare_after_auto_posts()
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  chat("!ns enh", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(self.ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
  lu.assertEquals(#self.posted, 2)
end

-- Review finding 5: when the talents settle the spec, the auto reply says so.
function TestCommands:test_bang_ns_auto_reply_names_settled_spec()
  self.ns.Players.Build = function(guid)
    return { guid = guid, lootSpec = "SHAMAN_ENHANCEMENT", lootSpecSource = "talents", roleUnclear = false }
  end
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(whispers(), { "[NeedSense] Cleared. You're down as Enhancement (from your talents) now." })
end

-- The whisper goes to the sender's name as the event gives it, space included.
function TestCommands:test_bang_ns_whisper_targets_event_sender_name()
  chat("!ns", "CHAT_MSG_PARTY", GROM, "Grom Hellscream")
  lu.assertEquals(#WOW.sent, 1)
  lu.assertEquals(WOW.sent[1].target, "Grom Hellscream")
end

function TestCommands:test_bang_ns_help_from_stranger_or_classless_member_is_silent()
  chat("!ns", "CHAT_MSG_PARTY", "G-stranger")
  chat("!ns auto", "CHAT_MSG_PARTY", nil)
  WOW.group.members[#WOW.group.members + 1] = member("party3", GROM2, "Grom", nil, "Other")
  WOW.fire("GROUP_ROSTER_UPDATE")
  chat("!ns", "CHAT_MSG_PARTY", GROM2)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.printed, 0)
  lu.assertEquals(#WOW.errors, 0)
end

function TestCommands:test_bang_ns_locked_sender_name_no_whisper()
  WOW.secrets["Peer-Realm"] = true
  self.ns.Roster.Declare(GROM, "SHAMAN_ENHANCEMENT", "declared")
  chat("!ns auto", "CHAT_MSG_PARTY", GROM)
  lu.assertNil(self.ns.Roster.Declaration(GROM)) -- the GUID is readable: the clear still happens
  chat("!ns", "CHAT_MSG_PARTY", THRALL)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.errors, 0)
end

function TestCommands:test_whisper_send_error_is_contained()
  C_ChatInfo.SendChatMessage = function() error("throttled") end
  SendChatMessage = C_ChatInfo.SendChatMessage
  chat("!ns", "CHAT_MSG_PARTY", GROM)
  lu.assertEquals(#WOW.errors, 1) -- reported, never raised out of the handler
  lu.assertStrContains(tostring(WOW.errors[1]), "throttled")
end
