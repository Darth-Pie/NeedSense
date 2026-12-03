local lu = require("luaunit")

TestSettings = {}

local SELF, LOW = "Player-1-0000B", "Player-1-0000A"

local function party()
  WOW.group = {
    raid = false,
    members = {
      { unit = "player", guid = SELF, first = "Self", classToken = "WARRIOR", level = 60, leader = true },
      { unit = "party1", guid = LOW, first = "Zed", classToken = "WARRIOR", level = 60, leader = false },
    },
  }
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function sentOf(kind)
  local out = {}
  for _, m in ipairs(WOW.addonSent) do
    if m.msg:sub(1, #kind + 1) == kind .. " " then out[#out + 1] = m end
  end
  return out
end

function TestSettings:setUp()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  self.S = self.ns.Settings
end

function TestSettings:test_set_writes_saved_and_live()
  lu.assertEquals(self.ns.Defaults.recapBossNotice, true) -- the file default disagrees with what we save
  lu.assertNil(NeedSenseDB.settings.recapBossNotice)
  lu.assertIs(self.S.Set("recapBossNotice", false), true)
  lu.assertEquals(NeedSenseDB.settings.recapBossNotice, false)
  lu.assertEquals(self.ns.Defaults.recapBossNotice, false)
  lu.assertEquals(self.S.Get("recapBossNotice"), false)
  lu.assertIs(self.S.Set("recapSettleSec", 5), true)
  lu.assertEquals(NeedSenseDB.settings.recapSettleSec, 5)
  lu.assertEquals(self.ns.Defaults.recapSettleSec, 5)
end

-- OnChange listeners hear every Set that wrote, after the live value changed, each under pcall.
function TestSettings:test_on_change_after_each_write_under_pcall()
  local heard = {}
  self.S.OnChange(function() error("listener failed") end)
  self.S.OnChange(function(key, value) heard[#heard + 1] = { key, value, self.ns.Defaults[key] } end)
  lu.assertIs(self.S.Set("recapBossNotice", false), true)
  lu.assertIs(self.S.Set("recapBossNotice", "no"), false) -- refused: nothing written, nothing heard
  lu.assertEquals(heard, { { "recapBossNotice", false, false } })
  lu.assertEquals(#WOW.errors, 1)
end

function TestSettings:test_set_creates_missing_saved_table()
  NeedSenseDB.settings = nil
  lu.assertIs(self.S.Set("recapLeaveNotice", false), true)
  lu.assertEquals(NeedSenseDB.settings, { recapLeaveNotice = false })
  NeedSenseDB = nil
  lu.assertIs(self.S.Set("recapLeaveNotice", true), true)
  lu.assertEquals(NeedSenseDB.settings, { recapLeaveNotice = true })
end

function TestSettings:test_set_refuses_unknown_key_and_wrong_type()
  local d = self.ns.Defaults
  lu.assertIs(self.S.Set("noSuchKey", true), false)
  lu.assertIs(self.S.Set("recapBossNotice", "no"), false)
  lu.assertIs(self.S.Set("recapSettleSec", true), false)
  lu.assertIs(self.S.Set("agreementMultiplier", 3), false)
  lu.assertIs(self.S.Set(nil, true), false)
  lu.assertNil(d.noSuchKey)
  lu.assertEquals(d.recapBossNotice, true)
  lu.assertEquals(d.recapSettleSec, 3)
  lu.assertEquals(NeedSenseDB.settings, {}) -- nothing written
  lu.assertNil(self.S.Get("noSuchKey"))
end

function TestSettings:test_set_survives_reload()
  lu.assertIs(self.S.Set("recapBossNotice", false), true)
  lu.assertIs(self.S.Set("recapMaxRuns", 4), true)
  local saved = NeedSenseDB
  local ns2 = WOW.boot() -- a new session: the file's defaults are back
  lu.assertEquals(ns2.Defaults.recapBossNotice, true)
  lu.assertEquals(ns2.Defaults.recapMaxRuns, 10)
  NeedSenseDB = saved
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertEquals(ns2.Defaults.recapBossNotice, false)
  lu.assertEquals(ns2.Defaults.recapMaxRuns, 4)
  lu.assertEquals(ns2.Settings.Get("recapBossNotice"), false)
end

function TestSettings:test_announce_off_sends_bye_then_nothing()
  party()
  WOW.addonSent = {}
  local flagAtSend = {}
  local real = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    flagAtSend[#flagAtSend + 1] = self.ns.Defaults.announce
    return real(prefix, msg, chatType)
  end
  lu.assertIs(self.S.Set("announce", false), true)
  lu.assertEquals(#WOW.addonSent, 1)
  lu.assertEquals(WOW.addonSent[1], { prefix = "NeedSense", msg = "BYE test " .. SELF, chatType = "PARTY" })
  lu.assertEquals(flagAtSend, { true }) -- sent while announcing was still on
  lu.assertEquals(self.ns.Defaults.announce, false)
  lu.assertEquals(NeedSenseDB.settings.announce, false)
  -- announcing is off now: a post sends nothing, and no more comms go out
  lu.assertFalse(self.ns.Announce.Post({ "[NeedSense] roll" }, nil))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(#WOW.addonSent, 1)
end

function TestSettings:test_announce_on_sends_hello()
  party()
  self.S.Set("announce", false)
  WOW.addonSent = {}
  lu.assertIs(self.S.Set("announce", true), true)
  lu.assertEquals(self.ns.Defaults.announce, true)
  lu.assertEquals(NeedSenseDB.settings.announce, true)
  lu.assertEquals(WOW.addonSent, { { prefix = "NeedSense", msg = "HELLO test " .. SELF, chatType = "PARTY" } })
end

function TestSettings:test_announce_unchanged_sends_nothing()
  party()
  WOW.addonSent = {}
  lu.assertIs(self.S.Set("announce", true), true) -- already on
  lu.assertEquals(WOW.addonSent, {})
  self.S.Set("announce", false)
  WOW.addonSent = {}
  lu.assertIs(self.S.Set("announce", false), true) -- already off: no second BYE
  lu.assertEquals(WOW.addonSent, {})
end

function TestSettings:test_announce_toggled_outside_a_group_sends_nothing()
  lu.assertIs(self.S.Set("announce", false), true)
  lu.assertIs(self.S.Set("announce", true), true)
  lu.assertEquals(WOW.addonSent, {})
  lu.assertEquals(NeedSenseDB.settings.announce, true)
end

function TestSettings:test_other_keys_send_nothing()
  party()
  WOW.addonSent = {}
  self.S.Set("recapBossNotice", false)
  lu.assertEquals(WOW.addonSent, {})
  lu.assertEquals(#sentOf("BYE"), 0)
end
