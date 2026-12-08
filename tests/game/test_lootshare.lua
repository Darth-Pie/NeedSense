local lu = require("luaunit")
local F = require("fixtures")

-- Sharing the loot recap with other NeedSense users (Game/LootShare.lua, design 6.7):
-- LOOTREQ and LOOT over the hidden "NeedSense" addon messages. Every test drives the
-- real handlers (the client's events and CHAT_MSG_ADDON as the client delivers it)
-- and asserts on what went out (WOW.addonSent) or on the saved log, NeedSenseDB.loot.
-- A round trip boots the answering client, keeps what it sent, then boots the
-- requesting client and replays it. Names and GUIDs are invented.
TestLootShare = {}

-- GUIDs compare as strings: ZED < SELF < KAE < GROK.
local ZED, SELF, KAE, GROK = "Player-1-00000002", "Player-1-00000005", "Player-1-00000008",
  "Player-1-00000009"

local PEOPLE = {
  [SELF] = { first = "Leaf", class = "DRUID" },
  [ZED] = { first = "Zed", last = "Ironfoot", class = "WARRIOR" },
  [KAE] = { first = "Kaelith", class = "MAGE" },
  [GROK] = { first = "Grok", class = "WARLOCK" },
}

-- guids[1] is the player; the rest are party1, party2, ... (raid1.. in a raid)
local function groupOf(guids, raid)
  local members = {}
  for i, g in ipairs(guids) do
    local p = PEOPLE[g]
    local unit = i == 1 and "player" or ((raid and "raid" or "party") .. (i - (raid and 0 or 1)))
    members[i] = { unit = unit, guid = g, first = p.first, last = p.last, classToken = p.class, level = 60 }
  end
  return { raid = raid == true, members = members }
end

local function join(guids, raid)
  WOW.group = groupOf(guids, raid)
  WOW.fire("GROUP_ROSTER_UPDATE")
end

-- A fresh client as `guids[1]`, inside Maraudon, in a group with the others.
local function boot(guids, raid)
  local ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join(guids, raid)
  return ns
end

local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end
local PANTS_API, PANTS_CHAT = apiLink(6540, "Willow Pants"), chatLink(6540, "Willow Pants")
local CLOAK_API, CLOAK_CHAT = apiLink(70011, "Thornweave Cloak"), chatLink(70011, "Thornweave Cloak")
local RING_API = apiLink(70012, "Band of Dim Embers")
local DASH = "\226\128\148" -- the em dash between an item and its winner in a recap line

local function open(rollID, handle, link)
  WOW.rolls[rollID] = { link = link, name = "item", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", rollID, 60000, handle)
end
local function drop(encounterID, handle) WOW.fire("LOOT_HISTORY_UPDATE_DROP", encounterID, handle) end
local function complete(handle) WOW.fire("LOOT_ROLLS_COMPLETE", handle) end
local function chat(handle, body, guid)
  WOW.fire("CHAT_MSG_LOOT", "|HlootHistory:" .. handle .. "|h[Loot]|h: " .. body, "", "", "", "", "", 0, 0, "", 0,
    7, guid)
end

-- Another NeedSense user's addon message, as the client delivers it.
-- The sender (arg 4) is the character holding the GUID the text names, as the client gives it.
local function senderOf(text)
  return WOW.senderName(text:match("^%u+ %S+ (%S+)")) or "Some Stranger"
end
local function peerSays(kind, guid, tail, channel)
  local text = kind .. " 0.2.0 " .. guid .. (tail and (" " .. tail) or "")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", text, channel or "PARTY", senderOf(text))
end
local function hello(guid) peerSays("HELLO", guid) end
local function request(from, reqId, run, count) peerSays("LOOTREQ", from, reqId .. " " .. run .. " " .. count) end
local function loot(from, reqId, seq, total, fields)
  peerSays("LOOT", from, reqId .. " " .. seq .. "/" .. total .. " " .. fields)
end

-- Our addon messages of one kind, as text.
local function comms(kind)
  local out = {}
  for _, m in ipairs(WOW.addonSent) do
    if m.prefix == "NeedSense" and m.msg:sub(1, #kind + 1) == kind .. " " then out[#out + 1] = m.msg end
  end
  return out
end

-- The reqId, run and count of the one LOOTREQ we sent.
local function ourRequest()
  local sent = comms("LOOTREQ")
  lu.assertEquals(#sent, 1)
  local reqId, run, count = sent[1]:match("^LOOTREQ test %S+ (%x%x%x%x%x%x) (%S+) (%d+)$")
  lu.assertNotNil(reqId, sent[1])
  return reqId, run, tonumber(count)
end

local function runs() return NeedSenseDB.loot.runs end

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

-- Core fixtures for the judge callback (as tests/game/test_lootlog.lua builds them).
local function oldChest(gain)
  return F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / (1 + gain / 100) }, name = "Old chest" })
end
local function robe()
  return F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, name = "Robe",
    link = PANTS_API })
end
local function judge(ns, handle)
  ns.Data = F.data
  local players = {
    F.player({ guid = KAE, name = "Kaelith", equipped = { CHEST = oldChest(22) } }),
    F.player({ guid = ZED, name = "Zed Ironfoot", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION",
      equipped = { CHEST = oldChest(2) } }),
  }
  ns.LootLog.Judged(handle, ns.Rank.Evaluate(robe(), players, F.data), players)
end

-- The answering client's log, built through the real events: two finished rolls and
-- one still open. Roll 100 (Celebras) was judged: it holds gains, a mark and `said`.
local function playThreeRolls(ns)
  open(1, 100, PANTS_API)
  drop(425, 100)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", "Kaelith has selected Greed for: " .. PANTS_CHAT, KAE)
  chat("100", "You passed on: " .. PANTS_CHAT, SELF)
  chat("100", "Need Roll - 46 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
  chat("100", "Greed Roll - 30 for " .. PANTS_CHAT .. " by Kaelith", KAE)
  judge(ns, 100)
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  complete(100)
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  open(2, 101, CLOAK_API)
  drop(0, 101)
  chat("101", "Kaelith has selected Greed for: " .. CLOAK_CHAT, KAE)
  chat("101", "Greed Roll - 30 for " .. CLOAK_CHAT .. " by Kaelith", KAE)
  chat("101", "Kaelith won: " .. CLOAK_CHAT, KAE)
  complete(101)
  open(3, 102, RING_API) -- still open
  drop(426, 102)
  local own = runs()[1].rolls
  lu.assertEquals(#own, 3)
  lu.assertNotNil(own[1].gains, "control: the judged roll holds gains")
  lu.assertNotNil(own[1].marks, "control: and a mark")
  lu.assertNotNil(own[1].said, "control: and NeedSense's advice")
end

-- Each choice carries the chooser's name, realm stripped ("Zed Ironfoot" is Zed of
-- realm Ironfoot), so a requester whose roster lacks them still shows it.
local ANSWER_1 = "100;6540;425;Celebras the Cursed;" .. ZED .. ";" .. ZED .. ":N:46:Zed," .. SELF .. ":P::Leaf,"
  .. KAE .. ":G:30:Kaelith"
local ANSWER_2 = "101;70011;0;;" .. KAE .. ";" .. KAE .. ":G:30:Kaelith"

-- The requester's party: SELF plus the three others, every one a known peer.
local function answererReady(self)
  self.ns = boot({ SELF, ZED, KAE, GROK })
  hello(ZED)
  hello(KAE)
  hello(GROK)
  playThreeRolls(self.ns)
  WOW.addonSent = {}
end

-- The request -----------------------------------------------------------------------------

function TestLootShare:test_request_sent_after_intro_delay_in_instance()
  self.ns = boot({ SELF, ZED, KAE })
  open(1, 100, PANTS_API) -- one roll of our own before the request goes out
  WOW.advance(self.ns.Defaults.introDelaySec - 0.01)
  lu.assertEquals(comms("LOOTREQ"), {})
  lu.assertEquals(#comms("HELLO"), 1, "the HELLO went out at the join")
  WOW.advance(0.01)
  local reqId, run, count = ourRequest()
  lu.assertEquals({ run, count }, { "Maraudon", 1 })
  lu.assertEquals(WOW.addonSent[#WOW.addonSent].chatType, "PARTY")
  lu.assertEquals(#reqId, 6)
  join({ SELF, ZED, KAE, GROK }) -- another roster event in the same group: no second request
  WOW.advance(10)
  lu.assertEquals(#comms("LOOTREQ"), 1)
end

function TestLootShare:test_no_request_outside_an_instance()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  join({ SELF, ZED, KAE })
  WOW.advance(10)
  lu.assertEquals(comms("LOOTREQ"), {})
  lu.assertEquals(#comms("HELLO"), 1, "control: announcing is on")
end

function TestLootShare:test_no_request_with_announce_off()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  self.ns.Defaults.announce = false
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
  WOW.advance(10)
  lu.assertEquals(WOW.addonSent, {})
  -- and an answer to someone's request is never merged: we asked nothing
  local before = copy(NeedSenseDB.loot)
  loot(ZED, "abc123", 1, 1, ANSWER_2)
  lu.assertEquals(NeedSenseDB.loot, before)
end

-- Final review 1: the main user of sharing is invited outside and zones in later. The
-- request is keyed by group session and instance name, so the zone-in (its own
-- PLAYER_ENTERING_WORLD after the join) schedules one.
function TestLootShare:test_joiner_who_zones_in_after_joining_sends_a_request()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_ENTERING_WORLD")
  join({ SELF, ZED, KAE }) -- invited in Desolace
  WOW.advance(self.ns.Defaults.introDelaySec + 1)
  lu.assertEquals(#comms("HELLO"), 1, "control: announcing is on, the HELLO went out")
  lu.assertEquals(comms("LOOTREQ"), {}, "control: outside, no request")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon" -- walks in: a loading screen
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(self.ns.Defaults.introDelaySec - 0.01)
  lu.assertEquals(comms("LOOTREQ"), {})
  WOW.advance(0.01)
  local _, run, count = ourRequest()
  lu.assertEquals({ run, count }, { "Maraudon", 0 })
  -- out to repair and back in: the same instance in the same session asks nothing more
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(30)
  lu.assertEquals(#comms("LOOTREQ"), 1)
  -- another instance with the same group: a request for it
  WOW.zone.instance, WOW.zone.name = "Zul'Farrak", "Zul'Farrak"
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(30)
  local sent = comms("LOOTREQ")
  lu.assertEquals(#sent, 2)
  lu.assertStrContains(sent[2], " Zul'Farrak 0")
end

-- Leaving the instance before the delay ends sends nothing; coming back schedules anew.
function TestLootShare:test_request_waits_for_being_inside_when_it_fires()
  self.ns = boot({ SELF, ZED, KAE })
  WOW.advance(1)
  WOW.zone.instance, WOW.zone.name = nil, "Desolace" -- out before the delay ends
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(30)
  lu.assertEquals(comms("LOOTREQ"), {})
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(30)
  lu.assertEquals(#comms("LOOTREQ"), 1)
end

-- Announcing switched on mid-session, inside an instance: the request goes out then.
function TestLootShare:test_request_when_announce_switched_on_inside()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  lu.assertIs(self.ns.Settings.Set("announce", false), true)
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
  WOW.advance(30)
  lu.assertEquals(WOW.addonSent, {}, "control: announce off sends nothing")
  lu.assertIs(self.ns.Settings.Set("announce", true), true)
  WOW.advance(self.ns.Defaults.introDelaySec)
  local _, run = ourRequest()
  lu.assertEquals(run, "Maraudon")
end

-- Who answers -------------------------------------------------------------------------------

function TestLootShare:test_candidate_answers_after_rank_delay()
  answererReady(self)
  -- known users minus the requester KAE: ZED, SELF, GROK. We are 2nd: 2 x announceBackupSec.
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(2 * self.ns.Defaults.announceBackupSec - 0.01)
  lu.assertEquals(comms("LOOT"), {})
  WOW.advance(0.01)
  -- each message ends with the roll's age in seconds (time() now minus its openedAt)
  local own = runs()[1].rolls
  local age1, age2 = time() - own[1].openedAt, time() - own[2].openedAt
  lu.assertEquals(comms("LOOT"), {
    "LOOT test " .. SELF .. " abc123 1/1 " .. ANSWER_1 .. ";" .. age1, -- seq/total numbers one roll's messages
    "LOOT test " .. SELF .. " abc123 1/1 " .. ANSWER_2 .. ";" .. age2,
  })
  lu.assertEquals(WOW.addonSent[1].chatType, "PARTY")
end

function TestLootShare:test_answer_sends_only_done_records_without_gains_or_marks()
  answererReady(self)
  request(KAE, "abc123", "Maraudon", 2) -- 3 rolls > 2: a candidate, but roll 102 is still open
  WOW.advance(10)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 2)
  lu.assertStrContains(sent[1], " 1/1 100;")
  lu.assertStrContains(sent[2], " 1/1 101;")
  -- the fields are exactly the design's list plus the roll's age: seven, none of them a gain, mark or advice
  for _, msg in ipairs(sent) do
    local fields = msg:match("^LOOT %S+ %S+ %S+ %S+ (.*)$")
    local n = select(2, fields:gsub(";", ";")) + 1
    lu.assertEquals(n, 7, msg)
    lu.assertStrMatches(fields, ".*;%d+$")
  end
end

-- The 7th field is the roll's age in whole seconds when its message goes out (a relative
-- time: two players' clocks needn't agree), so the requester can place the roll in time.
-- A message held back in the queue carries its age at sending, not at queueing.
function TestLootShare:test_answer_carries_each_roll_age()
  self.ns = boot({ SELF, ZED, KAE, GROK })
  hello(ZED)
  hello(KAE)
  hello(GROK)
  open(1, 100, PANTS_API)
  drop(425, 100)
  chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
  chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
  WOW.advance(300)
  open(2, 101, CLOAK_API)
  drop(0, 101)
  chat("101", "Kaelith has selected Greed for: " .. CLOAK_CHAT, KAE)
  chat("101", "Kaelith won: " .. CLOAK_CHAT, KAE)
  WOW.advance(40)
  WOW.addonSent = {}
  local opened = { [100] = runs()[1].rolls[1].openedAt, [101] = runs()[1].rolls[2].openedAt }
  -- the client refuses the second message for its first 8 seconds in the queue (under the 10-try cap)
  local real, sentAt, refuseUntil = C_ChatInfo.SendAddonMessage, {}, nil
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    if msg:find(" 1/1 101;", 1, true) then
      refuseUntil = refuseUntil or time() + 8
      if time() < refuseUntil then return false end
    end
    if msg:sub(1, 5) == "LOOT " then sentAt[#sentAt + 1] = time() end
    return real(prefix, msg, chatType)
  end
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(40)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 2)
  lu.assertTrue(sentAt[2] - sentAt[1] >= 8, "control: the second message waited")
  for i, handle in ipairs({ 100, 101 }) do
    local age = tonumber(sent[i]:match(" 1/1 " .. handle .. ";.*;(%d+)$"))
    lu.assertNotNil(age, sent[i])
    lu.assertEquals(age, sentAt[i] - opened[handle], sent[i])
  end
end

function TestLootShare:test_not_a_candidate()
  answererReady(self)
  request(KAE, "abc123", "Maraudon", 3) -- not more rolls than the requester has
  request(KAE, "def456", "Zul%27Farrak", 0) -- another place (and an escaped name)
  self.ns.Defaults.announce = false
  request(KAE, "aaa111", "Maraudon", 0) -- P31: announce off takes no part
  WOW.advance(10)
  self.ns.Defaults.announce = true
  WOW.zone.instance, WOW.zone.name = "Zul'Farrak", "Zul'Farrak"
  open(9, 900, RING_API) -- our newest run is Zul'Farrak now
  request(KAE, "bbb222", "Maraudon", 0)
  WOW.advance(10)
  lu.assertEquals(comms("LOOT"), {})
  request(KAE, "ccc333", "Zul%27Farrak", 0) -- control: the escaped name matches ours
  WOW.advance(10)
  lu.assertEquals(#comms("LOOT"), 0, "the Zul'Farrak roll is still open: nothing done to send")
  complete(900)
  request(KAE, "ddd444", "Zul%27Farrak", 0)
  WOW.advance(10)
  lu.assertEquals(#comms("LOOT"), 1)
end

function TestLootShare:test_answer_cancelled_when_another_started()
  answererReady(self)
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(1)
  loot(ZED, "abc123", 1, 1, ANSWER_1) -- ZED (rank 1) started answering
  request(KAE, "def456", "Maraudon", 0)
  loot(ZED, "ffffff", 1, 1, ANSWER_2) -- another request's answer cancels nothing
  WOW.advance(10)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 2)
  for _, msg in ipairs(sent) do lu.assertStrContains(msg, " def456 ") end
end

-- `n` done rolls of our own, handles 101..100+n, won by Zed.
local function wonRolls(n)
  for i = 1, n do
    open(i, 100 + i, PANTS_API)
    chat(tostring(100 + i), "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
    complete(100 + i)
  end
end

-- Final review 6: the client throttles addon messages per prefix (a burst, then about one a second), and HELLO/HERE
-- share ours. LOOT goes through one client-wide queue: a burst of 4 (design 6.7: at most 4 per second; the ruling
-- allows up to 8), then 1 per second.
function TestLootShare:test_answer_rate_limited()
  self.ns = boot({ SELF, ZED, KAE })
  wonRolls(10)
  WOW.addonSent = {}
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec) -- rank 1 (users minus KAE: SELF)
  lu.assertEquals(#comms("LOOT"), 4)
  WOW.advance(0.99)
  lu.assertEquals(#comms("LOOT"), 4)
  WOW.advance(0.01)
  lu.assertEquals(#comms("LOOT"), 5)
  WOW.advance(4)
  lu.assertEquals(#comms("LOOT"), 9)
  WOW.advance(1)
  lu.assertEquals(#comms("LOOT"), 10)
  WOW.advance(5)
  lu.assertEquals(#comms("LOOT"), 10)
  lu.assertStrContains(comms("LOOT")[10], " 1/1 110;6540;;;" .. ZED .. ";")
end

-- Two answers at once share the one queue: together they keep the same pace, the first answer's messages first.
-- After a quiet spell the burst is available again.
function TestLootShare:test_concurrent_answers_share_one_pace()
  self.ns = boot({ SELF, ZED, KAE, GROK })
  wonRolls(6)
  WOW.addonSent = {}
  request(KAE, "aaa111", "Maraudon", 0) -- users minus KAE: SELF, rank 1
  request(GROK, "bbb222", "Maraudon", 0) -- users minus GROK: SELF, rank 1
  WOW.advance(self.ns.Defaults.announceBackupSec)
  lu.assertEquals(#comms("LOOT"), 4)
  WOW.advance(1)
  lu.assertEquals(#comms("LOOT"), 5)
  WOW.advance(7)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 12)
  for i = 1, 6 do
    lu.assertStrContains(sent[i], " aaa111 1/1 " .. (100 + i) .. ";")
    lu.assertStrContains(sent[6 + i], " bbb222 1/1 " .. (100 + i) .. ";")
  end
  WOW.advance(30) -- quiet: the burst is back
  request(KAE, "ccc333", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec)
  lu.assertEquals(#comms("LOOT"), 16)
end

-- When the client refuses a send (a result that signals failure: false, or a number other than the success code),
-- the message stays at the head of the queue and goes on the next tick; nothing is lost or reordered.
function TestLootShare:test_refused_send_is_retried_in_order()
  self.ns = boot({ SELF, ZED, KAE })
  wonRolls(3)
  WOW.addonSent = {}
  local real, calls = C_ChatInfo.SendAddonMessage, 0
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    if msg:find("^LOOT ") then
      calls = calls + 1
      if calls == 2 then return 3 end -- throttled: not sent
      if calls == 4 then return false end -- refused: not sent
    end
    return real(prefix, msg, chatType)
  end
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec)
  lu.assertEquals(#comms("LOOT"), 1, "the second was refused: the burst stops there")
  WOW.advance(1)
  lu.assertEquals(#comms("LOOT"), 2, "the refused one goes first; the third is refused in turn")
  WOW.advance(1)
  lu.assertEquals(#comms("LOOT"), 3)
  local sent = comms("LOOT")
  for i = 1, 3 do lu.assertStrContains(sent[i], " 1/1 " .. (100 + i) .. ";") end
  WOW.advance(10)
  lu.assertEquals(#comms("LOOT"), 3)
end

-- The client refusing one roll's message for good (a message it will never take) doesn't stall the queue: after
-- 10 refused tries in a row, one a second, that message is dropped and the next roll goes. Then the queue is idle.
function TestLootShare:test_refused_send_given_up_after_ten_tries()
  self.ns = boot({ SELF, ZED, KAE })
  wonRolls(3)
  WOW.addonSent = {}
  local real, tries, calls = C_ChatInfo.SendAddonMessage, 0, 0
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    if msg:find("^LOOT ") then
      calls = calls + 1
      if msg:find(" 1/1 102;", 1, true) then
        tries = tries + 1
        return false
      end
    end
    return real(prefix, msg, chatType)
  end
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec)
  lu.assertEquals(tries, 1, "control: 101 went, 102 was refused")
  WOW.advance(8)
  lu.assertEquals(tries, 9)
  lu.assertEquals(#comms("LOOT"), 1, "103 still waits behind 102")
  WOW.advance(1)
  lu.assertEquals(tries, 10)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 2, "102 given up; 103 goes on the same tick")
  lu.assertStrContains(sent[1], " 1/1 101;")
  lu.assertStrContains(sent[2], " 1/1 103;")
  local before = calls
  WOW.advance(60)
  lu.assertEquals(calls, before, "nothing more is tried")
end

-- A refusal that clears before the tenth try loses nothing.
function TestLootShare:test_refused_nine_times_then_sent()
  self.ns = boot({ SELF, ZED, KAE })
  wonRolls(2)
  WOW.addonSent = {}
  local real, tries = C_ChatInfo.SendAddonMessage, 0
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    if msg:find(" 1/1 102;", 1, true) then
      tries = tries + 1
      if tries < 10 then return 3 end -- throttled
    end
    return real(prefix, msg, chatType)
  end
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec + 20)
  lu.assertEquals(tries, 10)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 2)
  lu.assertStrContains(sent[2], " 1/1 102;")
end

-- The success code comes from Enum.SendAddonMessageResult when the client has it.
function TestLootShare:test_success_code_read_from_the_client_enum()
  self.ns = boot({ SELF, ZED, KAE })
  wonRolls(2)
  WOW.addonSent = {}
  Enum = { SendAddonMessageResult = { Success = 7 } }
  local real = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
    real(prefix, msg, chatType)
    return 7
  end
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(self.ns.Defaults.announceBackupSec)
  lu.assertEquals(#comms("LOOT"), 2, "7 is this client's success: both went in the burst")
end

-- Right after a login the loot log's load check may still be undecided (the party's GUIDs not known yet): it
-- writes nothing then, so an answer arriving would be lost. The request waits for the check, then goes, with the
-- kept run's count.
function TestLootShare:test_request_waits_for_the_load_check()
  local saved = {
    instance = "Maraudon", startedAt = 1796100000, bosses = {}, finished = {},
    rolls = { { handle = 100, itemLink = PANTS_API, encounterID = 425, openedAt = 1796100010, choices = {},
      winner = ZED, done = true, shared = false } },
  }
  self.ns = WOW.boot(function()
    NeedSenseDB = { loot = { runs = { saved }, members = { SELF, ZED, KAE } } }
    WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
    local g = groupOf({ SELF, ZED, KAE })
    g.members[2].guid, g.members[3].guid = nil, nil -- not known yet
    WOW.group = g
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.advance(self.ns.Defaults.introDelaySec + 2)
  lu.assertEquals(comms("LOOTREQ"), {}, "the check is undecided: no request yet")
  join({ SELF, ZED, KAE }) -- the GUIDs arrive: a saved member is here, the runs are kept
  WOW.advance(1)
  local reqId, run, count = ourRequest()
  lu.assertEquals(run, "Maraudon")
  lu.assertEquals(count, 1)
  loot(ZED, reqId, 1, 1, ANSWER_2 .. ";30")
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 2, "the answer merged into the kept run")
  lu.assertEquals(rolls[1].handle, 100)
  lu.assertEquals(rolls[2].handle, 101)
end

-- Receiving ---------------------------------------------------------------------------------

-- SELF asks; the test then answers as ZED.
local function requesterReady(self, withOwnRoll)
  self.ns = boot({ SELF, ZED, KAE, GROK })
  WOW.items[PANTS_API] = { name = "Willow Pants", quality = 2 }
  WOW.items[CLOAK_API] = { name = "Thornweave Cloak", quality = 3 }
  if withOwnRoll then
    open(1, 100, PANTS_API)
    drop(425, 100)
    chat("100", "Zed Ironfoot has selected Need for: " .. PANTS_CHAT, ZED)
    chat("100", "Need Roll - 12 for " .. PANTS_CHAT .. " by Zed Ironfoot", ZED)
    judge(self.ns, 100) -- Zed needed at +2% while Kaelith gained +22%: a mark
    chat("100", "Zed Ironfoot won: " .. PANTS_CHAT, ZED)
    complete(100)
  end
  WOW.advance(self.ns.Defaults.introDelaySec)
  return (ourRequest())
end

function TestLootShare:test_only_requester_merges()
  local reqId = requesterReady(self)
  WOW.advance(1)
  local before = copy(NeedSenseDB.loot)
  loot(ZED, "abc123", 1, 1, ANSWER_1) -- KAE's request, ZED answering: we are a bystander
  loot(ZED, "abc123", 1, 1, ANSWER_2)
  lu.assertEquals(NeedSenseDB.loot, before)
  loot(ZED, reqId, 1, 1, ANSWER_2) -- control: our own request's answer merges
  lu.assertEquals(#runs()[1].rolls, 1)
  lu.assertEquals(runs()[1].rolls[1].handle, 101)
end

-- Sender check (review 03, issue 8): an answer counts only from the character the roster
-- lists for the GUID it names, so another member can't write rolls into our recap.
function TestLootShare:test_answer_naming_another_member_or_an_unlisted_guid_is_dropped()
  local reqId = requesterReady(self)
  WOW.advance(1)
  local before = copy(NeedSenseDB.loot)
  local function forged(claimed, sender)
    local text = "LOOT 0.2.0 " .. claimed .. " " .. reqId .. " 1/1 " .. ANSWER_2
    WOW.fire("CHAT_MSG_ADDON", "NeedSense", text, "PARTY", sender)
  end
  forged(ZED, "Grok") -- GROK's client claims to be ZED
  forged("Player-1-0000FFFF", "Grok") -- a GUID nobody in the group holds
  lu.assertEquals(NeedSenseDB.loot, before)
  loot(ZED, reqId, 1, 1, ANSWER_2) -- control: ZED's own answer merges
  lu.assertEquals(#runs()[1].rolls, 1)
end

function TestLootShare:test_merge_adds_missing_keeps_own()
  local reqId = requesterReady(self, true)
  local own = copy(runs()[1].rolls[1])
  lu.assertNotNil(own.gains, "control: our own record holds gains")
  lu.assertNotNil(own.marks, "control: and a mark")
  WOW.advance(5)
  -- roll 100 again, with data that disagrees with ours (another winner, other choices)
  loot(ZED, reqId, 1, 1, "100;6540;425;Celebras the Cursed;" .. GROK .. ";" .. GROK .. ":N:99")
  loot(ZED, reqId, 1, 1, ANSWER_1:gsub("^100;", "101;"):gsub(";6540;", ";70011;"))
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 2)
  lu.assertEquals(rolls[1], own)
  lu.assertEquals(rolls[2], {
    handle = 101, itemLink = CLOAK_API, encounterID = 425, openedAt = WOW.epoch + 8, winner = ZED,
    done = true, shared = true,
    choices = { -- the sent names; classes from our roster
      [ZED] = { name = "Zed", class = "WARRIOR", choice = "need", roll = 46 },
      [SELF] = { name = "Leaf", class = "DRUID", choice = "pass" },
      [KAE] = { name = "Kaelith", class = "MAGE", choice = "greed", roll = 30 },
    },
  })
  lu.assertEquals(runs()[1].bosses, { [425] = "Celebras the Cursed" })
end

-- The 7th field is the roll's age when sent: the requester stores openedAt = time() - age,
-- so a roll opened before our own sits before it, whatever order the answers arrive in.
function TestLootShare:test_merge_places_roll_by_its_age()
  local reqId = requesterReady(self, true)
  local ownAt = runs()[1].rolls[1].openedAt
  lu.assertEquals(ownAt, WOW.epoch, "control: our own roll opened at the start")
  WOW.advance(5)
  local age = time() - ownAt + 60 -- opened a minute before ours
  loot(ZED, reqId, 1, 1, ANSWER_2 .. ";" .. age)
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 2)
  lu.assertEquals(rolls[1].handle, 101)
  lu.assertEquals(rolls[1].openedAt, WOW.epoch - 60)
  lu.assertEquals(rolls[2].handle, 100)
end

-- An age that is missing (an older sender), not a whole number, negative or over a day
-- is ignored: the roll is stored as opened now, after everything we hold.
function TestLootShare:test_merge_ignores_bad_age()
  local reqId = requesterReady(self, true)
  WOW.advance(5)
  local now = time()
  local tails = { "", ";", ";abc", ";-5", ";1.5", ";86401", ";99999999999999999999" }
  for i, tail in ipairs(tails) do
    loot(ZED, reqId, 1, 1, (ANSWER_2:gsub("^101;", (200 + i) .. ";")) .. tail)
  end
  local rolls = runs()[1].rolls
  lu.assertEquals(#rolls, 1 + #tails)
  lu.assertEquals(rolls[1].handle, 100)
  for i = 1, #tails do
    lu.assertEquals(rolls[1 + i].handle, 200 + i, "tail " .. tails[i])
    lu.assertEquals(rolls[1 + i].openedAt, now, "tail " .. tails[i])
  end
end

-- The main user of sharing joined mid-run, often in place of someone who left: that
-- player's win shows with the name the answer carried, on the page and in the Post line.
function TestLootShare:test_departed_winner_name_shows_after_merge()
  local BRAM = "Player-1-00000007" -- not in our group
  local reqId = requesterReady(self)
  loot(ZED, reqId, 1, 1, "101;70011;425;Celebras the Cursed;" .. BRAM .. ";" .. BRAM .. ":N:61:Bram,"
    .. KAE .. ":G:30:Kaelith")
  lu.assertEquals(runs()[1].rolls[1].choices[BRAM], { name = "Bram", choice = "need", roll = 61 })
  self.ns.Hub.Show("Loot")
  local row = NeedSenseHub.pages.loot.rows[1]
  lu.assertTrue(row:IsShown())
  lu.assertStrContains(row.winner:GetText(), "Bram " .. string.char(194, 183) .. " Need 61")
  lu.assertStrContains(self.ns.LootPage.PostLines()[1], CLOAK_API .. " " .. DASH .. " Bram")
  lu.assertStrContains(self.ns.LootPage.CopyText(), "- Thornweave Cloak: Bram (Need 61, ?).")
  lu.assertEquals(WOW.errors, {})
end

-- An older sender's choice has three ':'-parts: it still parses, the name from our roster.
function TestLootShare:test_three_part_choice_still_parses()
  local reqId = requesterReady(self)
  loot(ZED, reqId, 1, 1, "101;70011;0;;" .. KAE .. ";" .. KAE .. ":G:30," .. ZED .. ":N:12:Zed:extra")
  lu.assertEquals(runs()[1].rolls[1].choices, {
    [KAE] = { name = "Kaelith", class = "MAGE", choice = "greed", roll = 30 },
    [ZED] = { name = "Zed", class = "WARRIOR", choice = "need", roll = 12 }, -- a 5th part is ignored
  })
end

function TestLootShare:test_merge_key_fallback()
  local reqId = requesterReady(self, true) -- our roll 100: Willow Pants, Celebras (425), won by Zed
  -- the same roll under another handle (the clients saw different handles): matched by
  -- encounterID + item ID + winner GUID, so not added
  loot(ZED, reqId, 1, 1, "900;6540;425;Celebras the Cursed;" .. ZED .. ";" .. ZED .. ":N:12")
  -- the same item and boss with another winner, or another boss: different rolls
  loot(ZED, reqId, 1, 1, "901;6540;425;Celebras the Cursed;" .. KAE .. ";" .. KAE .. ":N:40")
  loot(ZED, reqId, 1, 1, "902;6540;426;Landslide;" .. KAE .. ";" .. KAE .. ":N:7")
  local handles = {}
  for i, r in ipairs(runs()[1].rolls) do handles[i] = r.handle end
  lu.assertEquals(handles, { 100, 901, 902 })
end

-- Writers that run after their guard is gone (Review Focus 1's shape): an answer
-- that arrives after Clear or after leaving the group writes nothing.
function TestLootShare:test_answer_after_clear_or_leaving_merges_nothing()
  local reqId = requesterReady(self, true)
  local SPLIT_1 = "102;6540;425;Celebras the Cursed;" .. ZED .. ";" .. ZED .. ":N:46"
  local SPLIT_2 = "102;6540;425;Celebras the Cursed;" .. ZED .. ";" .. KAE .. ":G:30"
  loot(ZED, reqId, 1, 2, SPLIT_1) -- roll 102's first part arrives before Clear
  self.ns.LootLog.Clear()
  loot(ZED, reqId, 2, 2, SPLIT_2) -- its second part, after
  loot(ZED, reqId, 1, 1, ANSWER_2) -- and a whole roll, after
  lu.assertEquals(runs(), {})
  -- a new roll after Clear starts a new run, and the old answer still writes nothing
  open(5, 500, RING_API)
  loot(GROK, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(#runs()[1].rolls, 1)

  reqId = requesterReady(self)
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
  join({ SELF, ZED, KAE, GROK }) -- back in a group: a new session
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(runs(), {})
end

-- Final review 10: "an announce-off client keeps only what it saw itself". Turning
-- announcing off after asking drops the request and its buffered parts: an answer that
-- arrives later, or once it is on again, writes nothing to NeedSenseDB.
function TestLootShare:test_announce_off_after_asking_merges_nothing()
  local reqId = requesterReady(self, true)
  local SPLIT_1 = "102;6540;425;Celebras the Cursed;" .. ZED .. ";" .. ZED .. ":N:46"
  local SPLIT_2 = "102;6540;425;Celebras the Cursed;" .. ZED .. ";" .. KAE .. ":G:30"
  loot(ZED, reqId, 1, 2, SPLIT_1) -- a part arrives while announcing is on
  local before = copy(NeedSenseDB.loot)
  lu.assertIs(self.ns.Settings.Set("announce", false), true)
  loot(ZED, reqId, 2, 2, SPLIT_2)
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(NeedSenseDB.loot, before)
  lu.assertIs(self.ns.Settings.Set("announce", true), true)
  loot(ZED, reqId, 2, 2, SPLIT_2) -- the request was dropped with the setting
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(NeedSenseDB.loot, before)
end

-- The live flag alone (no Settings call) also stops a merge.
function TestLootShare:test_answer_dropped_while_announce_flag_off()
  local reqId = requesterReady(self, true)
  local before = copy(NeedSenseDB.loot)
  self.ns.Defaults.announce = false
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(NeedSenseDB.loot, before)
  self.ns.Defaults.announce = true -- control: the same answer merges with it on
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(#runs()[1].rolls, 2)
end

-- seq/total numbers one roll's messages: a split roll merges once all its parts are
-- in, and a lost message costs only its own roll.
function TestLootShare:test_split_roll_merges_when_complete_and_lost_part_costs_only_its_roll()
  local reqId = requesterReady(self)
  -- a different item per roll: the fallback key would make them one roll otherwise
  local function head(handle) return handle .. ";" .. (70000 + handle) .. ";425;Celebras the Cursed;" .. ZED .. ";" end
  loot(ZED, reqId, 1, 1, head(101) .. ZED .. ":N:46")
  loot(ZED, reqId, 1, 2, head(102) .. ZED .. ":N:46") -- roll 102's second part is lost
  loot(ZED, reqId, 1, 3, head(103) .. ZED .. ":N:46")
  loot(ZED, reqId, 3, 3, head(103) .. GROK .. ":P:") -- parts may arrive out of order
  local function handles()
    local out = {}
    for i, r in ipairs(runs()[1].rolls) do out[i] = r.handle end
    return out
  end
  lu.assertEquals(handles(), { 101 }, "roll 103 waits for its part 2")
  loot(ZED, reqId, 2, 3, head(103) .. KAE .. ":G:30")
  loot(ZED, reqId, 1, 1, head(104) .. ZED .. ":N:46")
  lu.assertEquals(handles(), { 101, 103, 104 })
  lu.assertEquals(runs()[1].rolls[2].choices, {
    [ZED] = { name = "Zed Ironfoot", class = "WARRIOR", choice = "need", roll = 46 },
    [KAE] = { name = "Kaelith", class = "MAGE", choice = "greed", roll = 30 },
    [GROK] = { name = "Grok", class = "WARLOCK", choice = "pass" },
  })
  loot(ZED, reqId, 1, 2, head(102) .. ZED .. ":N:46") -- a repeated part changes nothing
  lu.assertEquals(handles(), { 101, 103, 104 })
end

-- Incomplete rolls are held per request, sender and handle, at most MAX_OPEN_ROLLS (20)
-- at a time: parts of a 21st open roll are dropped, and a finished roll frees its place.
function TestLootShare:test_incomplete_rolls_buffer_bounded()
  local reqId = requesterReady(self)
  local function part(handle, seq)
    return handle .. ";" .. (70000 + handle) .. ";0;;" .. ZED .. ";" .. ZED .. ":G:" .. seq
  end
  for h = 1, 21 do loot(ZED, reqId, 1, 2, part(200 + h, 1)) end
  for h = 1, 21 do loot(ZED, reqId, 2, 2, part(200 + h, 2)) end
  lu.assertEquals(#runs()[1].rolls, 20)
  lu.assertEquals(runs()[1].rolls[20].handle, 220)
  loot(ZED, reqId, 1, 2, part(221, 1)) -- room again: roll 221, sent anew, completes
  loot(ZED, reqId, 2, 2, part(221, 2))
  lu.assertEquals(#runs()[1].rolls, 21)
end

function TestLootShare:test_uncached_item_stored_as_item_string()
  local reqId = requesterReady(self)
  loot(ZED, reqId, 1, 1, "300;70099;0;;" .. ZED .. ";" .. ZED .. ":G:12") -- 70099: not in the client's cache
  local rec = runs()[1].rolls[1]
  lu.assertEquals(rec.itemLink, "item:70099")
  -- the Loot page shows it as "item:70099" and raises nothing
  self.ns.Hub.Show("Loot")
  lu.assertStrContains(self.ns.LootPage.CopyText(), "- item:70099: Zed Ironfoot (Greed 12, ?).")
  lu.assertStrContains(self.ns.LootPage.PostLines()[1], "item:70099 " .. DASH .. " Zed Ironfoot")
  lu.assertEquals(WOW.errors, {})
end

-- Once the client loads the item (GET_ITEM_INFO_RECEIVED), the stored "item:<id>" becomes its real link, saved,
-- and the page shows the name. Another item loading changes nothing.
function TestLootShare:test_uncached_item_upgraded_when_loaded()
  local GLOVES = "|cff1eff00|Hitem:70099::::::::60:::::|h[Mossy Gloves]|h|r"
  local reqId = requesterReady(self)
  WOW.items[GLOVES] = { name = "Mossy Gloves", quality = 2, cached = false }
  loot(ZED, reqId, 1, 1, "300;70099;0;;" .. ZED .. ";" .. ZED .. ":G:12")
  lu.assertEquals(runs()[1].rolls[1].itemLink, "item:70099", "control: not cached yet")
  local changes = 0
  self.ns.LootLog.OnChange(function() changes = changes + 1 end)
  WOW.fire("GET_ITEM_INFO_RECEIVED", 6540, true) -- another item
  lu.assertEquals(runs()[1].rolls[1].itemLink, "item:70099")
  lu.assertEquals(changes, 0)
  WOW.cacheItem(GLOVES)
  lu.assertEquals(runs()[1].rolls[1].itemLink, GLOVES)
  lu.assertEquals(changes, 1)
  self.ns.Hub.Show("Loot")
  lu.assertStrContains(self.ns.LootPage.CopyText(), "- Mossy Gloves: Zed Ironfoot (Greed 12, ?).")
  lu.assertEquals(WOW.errors, {})
end

function TestLootShare:test_item_link_without_c_item()
  local reqId = requesterReady(self)
  C_Item = nil -- a client without C_Item and without the old global
  loot(ZED, reqId, 1, 1, ANSWER_2)
  lu.assertEquals(runs()[1].rolls[1].itemLink, "item:70011")
  lu.assertEquals(WOW.errors, {})
end

function TestLootShare:test_malformed_answers_ignored()
  local reqId = requesterReady(self)
  loot(ZED, reqId, 3, 2, ANSWER_2) -- seq past total
  loot(ZED, reqId, 0, 1, ANSWER_2)
  peerSays("LOOT", ZED, reqId .. " 1/1") -- no fields
  peerSays("LOOT", ZED, "xyz 1/1 " .. ANSWER_2) -- not a reqId
  loot(ZED, reqId, 1, 1, "abc;70011;0;;;") -- no handle
  lu.assertEquals(runs(), {})
  lu.assertEquals(WOW.errors, {})
end

-- Round trips: what one client sends, the other merges --------------------------------------

-- Boots `answererGuids` (the player first) with `build` run on its log, has it answer
-- a request for Maraudon, and returns the LOOT texts it sent.
local function answerOf(answererGuids, raid, build)
  local ns = boot(answererGuids, raid)
  build(ns)
  WOW.addonSent = {}
  local requester = answererGuids[2]
  peerSays("LOOTREQ", requester, "abc123 Maraudon 0", raid and "RAID" or "PARTY")
  WOW.advance(60)
  return comms("LOOT")
end

-- Boots `guids` (the player first) as the requester and feeds it `texts` (another
-- client's LOOT messages for "abc123") as answers to its own request.
local function replay(guids, raid, texts, upTo)
  local ns = boot(guids, raid)
  WOW.advance(ns.Defaults.introDelaySec)
  local reqId = ourRequest()
  for i = 1, upTo or #texts do
    local text = texts[i]:gsub(" abc123 ", " " .. reqId .. " ", 1)
    WOW.fire("CHAT_MSG_ADDON", "NeedSense", text, raid and "RAID" or "PARTY", senderOf(text))
  end
  return ns
end

local RAID = {}
for i = 1, 40 do
  local guid = string.format("Player-1-000001%02d", i)
  RAID[i] = guid
  PEOPLE[guid] = { first = string.format("Raider%02d", i), class = "PRIEST" }
end

-- The age is added at sending, after the split: the split keeps room for the longest
-- age sent (five digits, capped at 99999), so even a roll over a day old fits 255 bytes,
-- with the longest seq/total ("20/20") too. The boss name's length is swept over one
-- choice entry's size, so some part is filled right up to the room the split allows.
function TestLootShare:test_long_roll_split_fits_the_longest_age()
  local tightest = 0
  for pad = 0, 29 do
    local boss = "Celebras the Cursed" .. string.rep("x", pad)
    local sent = answerOf(RAID, true, function()
      open(1, 100, PANTS_API)
      drop(425, 100)
      for i = 1, 40 do
        local name = string.format("Raider%02d", i)
        chat("100", (i == 1 and "You have" or (name .. " has")) .. " selected Greed for: " .. PANTS_CHAT, RAID[i])
        chat("100", "Greed Roll - " .. i .. " for " .. PANTS_CHAT .. " by " .. name, RAID[i])
      end
      chat("100", "Raider40 won: " .. PANTS_CHAT, RAID[40])
      complete(100)
      WOW.fire("ENCOUNTER_END", 425, boss, 1, 40, 1)
      WOW.advance(200000)
    end)
    lu.assertTrue(#sent >= 2, "control: the roll was split")
    for i, msg in ipairs(sent) do
      lu.assertStrContains(msg, ";" .. boss .. ";")
      lu.assertStrMatches(msg, ".*;99999$")
      -- the length this part would have with the longest seq/total
      local worst = #msg + #"20/20" - #msg:match(" (%d+/%d+) ")
      lu.assertTrue(worst <= 255, "pad " .. pad .. " message " .. i .. " would be " .. worst .. " bytes")
      tightest = math.max(tightest, worst)
    end
  end
  lu.assertTrue(tightest >= 250, "control: some part was filled close to the limit (" .. tightest .. ")")
end

-- A part given up after 10 refused tries takes the rest of its roll with it (the requester can't merge a roll
-- with a part missing); the next roll still goes.
function TestLootShare:test_given_up_part_drops_its_roll()
  local attempts = {}
  local sent = answerOf(RAID, true, function()
    open(1, 100, PANTS_API)
    drop(425, 100)
    for i = 1, 40 do
      local name = string.format("Raider%02d", i)
      chat("100", (i == 1 and "You have" or (name .. " has")) .. " selected Greed for: " .. PANTS_CHAT, RAID[i])
    end
    chat("100", "Raider40 won: " .. PANTS_CHAT, RAID[40])
    complete(100)
    open(2, 101, CLOAK_API)
    chat("101", "Raider40 won: " .. CLOAK_CHAT, RAID[40])
    complete(101)
    local real = C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType)
      if msg:find("^LOOT ") then
        attempts[#attempts + 1] = msg
        if msg:find(" 1/%d+ 100;") then return false end
      end
      return real(prefix, msg, chatType)
    end
  end)
  local firstParts, otherParts = 0, 0
  for _, msg in ipairs(attempts) do
    if msg:find(" 1/%d+ 100;") then firstParts = firstParts + 1 end
    if msg:find(" [2-9]/%d+ 100;") then otherParts = otherParts + 1 end
  end
  lu.assertTrue(attempts[1]:find(" 1/%d+ 100;") ~= nil, "control: the roll was split into parts")
  lu.assertEquals(firstParts, 10)
  lu.assertEquals(otherParts, 0)
  lu.assertEquals(#sent, 1)
  lu.assertStrContains(sent[1], " 1/1 101;")
end

function TestLootShare:test_long_roll_splits()
  local function build()
    open(1, 100, PANTS_API)
    drop(425, 100)
    for i = 1, 40 do
      local name = string.format("Raider%02d", i)
      chat("100", (i == 1 and "You have" or (name .. " has")) .. " selected Greed for: " .. PANTS_CHAT, RAID[i])
      chat("100", "Greed Roll - " .. i .. " for " .. PANTS_CHAT .. " by " .. name, RAID[i])
    end
    chat("100", "Raider40 won: " .. PANTS_CHAT, RAID[40])
    complete(100)
    WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 40, 1)
  end
  local sent = answerOf(RAID, true, build)
  local n = #sent
  lu.assertTrue(n >= 2, "40 choices don't fit one message")
  local seen = {}
  for i, msg in ipairs(sent) do
    lu.assertTrue(#msg <= 255, "message " .. i .. " is " .. #msg .. " bytes")
    lu.assertStrContains(msg, " abc123 " .. i .. "/" .. n .. " 100;6540;425;Celebras the Cursed;" .. RAID[40] .. ";")
    lu.assertStrMatches(msg, ".*;%d+$") -- every part ends with the roll's age
    for guid, roll in msg:gmatch("(Player%-1%-%d+):G:(%d+)") do seen[guid] = tonumber(roll) end
  end
  for i = 1, 40 do lu.assertEquals(seen[RAID[i]], i) end

  -- the requester (Raider02) merges the roll only once every part has arrived
  local requester = { RAID[2], RAID[1] }
  for i = 3, 40 do requester[i] = RAID[i] end
  replay(requester, true, sent, n - 1)
  lu.assertEquals(runs(), {})
  replay(requester, true, sent)
  local rec = runs()[1].rolls[1]
  lu.assertEquals(rec.handle, 100)
  lu.assertEquals(rec.winner, RAID[40])
  local count = 0
  for guid, c in pairs(rec.choices) do
    count = count + 1
    lu.assertEquals(c, { name = PEOPLE[guid].first, class = "PRIEST", choice = "greed",
      roll = tonumber(guid:sub(-2)) })
  end
  lu.assertEquals(count, 40)
end

local ODD = "Player-1-00000003" -- a name holding every separator, to test escaping
PEOPLE[ODD] = { first = "Ka:e,l;%", last = "Some Realm", class = "ROGUE" }

function TestLootShare:test_names_with_separators_round_trip()
  local BOSS = "Celebras; the, Cursed 100% |x"
  local sent = answerOf({ ZED, SELF, KAE, ODD }, false, function()
    open(1, 100, PANTS_API)
    drop(425, 100)
    chat("100", "Kaelith has selected Greed for: " .. PANTS_CHAT, KAE)
    chat("100", "Greed Roll - 30 for " .. PANTS_CHAT .. " by Kaelith", KAE)
    chat("100", "Ka:e,l;% Some Realm passed on: " .. PANTS_CHAT, ODD)
    chat("100", "Kaelith won: " .. PANTS_CHAT, KAE)
    complete(100)
    WOW.fire("ENCOUNTER_END", 425, BOSS, 1, 5, 1)
  end)
  lu.assertEquals(#sent, 1)
  lu.assertStrMatches(sent[1], ".*;%d+$") -- the roll's age, checked in test_answer_carries_each_roll_age
  lu.assertEquals(sent[1]:gsub(";%d+$", ""),
    "LOOT test " .. ZED .. " abc123 1/1 100;6540;425;Celebras%3B the%2C Cursed 100%25 %7Cx;" .. KAE .. ";"
      .. ODD .. ":P::Ka%3Ae%2Cl%3B%25," .. KAE .. ":G:30:Kaelith")
  -- the requester's group no longer holds Kaelith or the odd name: the sent names stay
  -- (final review 5: a "|" never survives receipt, so the boss loses it)
  replay({ SELF, ZED }, false, sent)
  lu.assertEquals(runs()[1].bosses, { [425] = "Celebras; the, Cursed 100% x" })
  lu.assertEquals(runs()[1].rolls[1].choices, {
    [KAE] = { name = "Kaelith", choice = "greed", roll = 30 },
    [ODD] = { name = "Ka:e,l;%", choice = "pass" },
  })
end

-- Final review 5: a peer's boss and chooser names reach our UI and our Post lines. On
-- receipt every "|" and control character goes, chooser names are cut to 48 bytes and
-- boss names to 60, whatever the sender sent; NeedSenseDB holds only the clean text.
function TestLootShare:test_received_names_lose_escape_codes_and_are_capped()
  local BRAM = "Player-1-00000007" -- not in our group: the sent name is what shows
  local reqId = requesterReady(self)
  local longName, longBoss = ("N"):rep(70), ("B"):rep(90)
  loot(ZED, reqId, 1, 1, "101;70011;425;Evil%7Ccffff0000Boss%0A%7Cr;" .. BRAM .. ";" .. BRAM
    .. ":N:61:Br%7CTInterface%5CIcons%5Cx%3A14%7Ct%0Dam," .. KAE .. ":G:30:" .. longName)
  loot(ZED, reqId, 1, 1, "102;70012;426;" .. longBoss .. ";" .. KAE .. ";" .. KAE .. ":G:30:Kaelith")
  local run = runs()[1]
  lu.assertEquals(run.bosses, { [425] = "Evilcffff0000Bossr", [426] = ("B"):rep(60) })
  lu.assertEquals(run.rolls[1].choices[BRAM].name, "BrTInterface" .. string.char(92) .. "Icons"
    .. string.char(92) .. "x:14tam")
  lu.assertEquals(run.rolls[1].choices[KAE].name, ("N"):rep(48))
  lu.assertEquals(run.rolls[2].choices[KAE].name, "Kaelith", "control: a short clean name is kept as sent")
end

function TestLootShare:test_run_name_escaped_in_request()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Ruins; of, Ahn'Qiraj", "Ruins; of, Ahn'Qiraj"
  join({ SELF, ZED })
  WOW.advance(self.ns.Defaults.introDelaySec)
  local _, run = ourRequest()
  lu.assertEquals(run, "Ruins%3B%20of%2C%20Ahn'Qiraj")
end

-- Review Focus 3 (with Task 7's BoE gate): a "[NeedSense recap]" line another player
-- posted neither asks for a repair HELLO (P44) nor holds back advice on an item it names,
-- even from a known user.
function TestLootShare:test_recap_line_from_other_player_not_a_peer_nor_seen_guard()
  self.ns = boot({ SELF, ZED, KAE })
  local A = self.ns.Announce
  local function line(text, guid)
    WOW.fire("CHAT_MSG_PARTY", text, "Peer-Realm", "", "", "", "", 0, 0, "", 0, 1, guid)
  end
  WOW.addonSent = {}
  line("[NeedSense recap] Celebras the Cursed: " .. PANTS_API .. " " .. DASH .. " Zed Ironfoot", ZED)
  WOW.advance(5) -- past any repair HELLO's wait
  lu.assertEquals(A.Users(), { SELF }, "ZED (a lower GUID) didn't become a peer")
  lu.assertEquals(comms("HELLO"), {}, "and no healing HELLO went out")
  peerSays("HERE", KAE) -- KAE runs NeedSense: a known user
  line("[NeedSense recap] Celebras the Cursed: " .. PANTS_API .. " " .. DASH .. " Zed Ironfoot", KAE)
  lu.assertTrue(A.Post({ "[NeedSense] Willow Pants: Kaelith" }, PANTS_API), "advice on the item still posts")
  -- control: a "[NeedSense]" line from KAE holds it back
  line("[NeedSense] Willow Pants: Zed " .. PANTS_API, KAE)
  lu.assertFalse(A.Post({ "[NeedSense] Willow Pants: Kaelith" }, PANTS_API))
end

-- Master-loot awards (master-loot design 6.4) are never shared, counted or merged ------------------------------

-- Under master loot Zed (party1) gives the cloak to Kaelith, or to `name` (`guid`): an award record, through the real
-- receive line. Within Defaults.mlRepeatSec the same item to the same player is one line printed twice.
local function award(name, guid)
  WOW.items[CLOAK_CHAT] = { name = "Thornweave Cloak", quality = 3, minLevel = 50, equipLoc = "INVTYPE_CLOAK",
    classID = 4, subclassID = 1, bindType = 1, lines = { "Thornweave Cloak", "Binds when picked up" } }
  WOW.lootMethod = { method = 2, party = 1 }
  name, guid = name or "Kaelith", guid or KAE
  WOW.fire("CHAT_MSG_LOOT", name .. " receives loot: " .. CLOAK_CHAT .. ".", "", "", "", "", "", 0, 0, "", 0, 7, guid)
  WOW.lootMethod = { method = "group" }
end

-- A roll of `link` won by Zed, done.
local function zedWins(rollID, handle, link, chatText)
  open(rollID, handle, link)
  chat(tostring(handle), "Zed Ironfoot won: " .. chatText, ZED)
  complete(handle)
end

local function twoRollsThreeAwards()
  zedWins(1, 100, PANTS_API, PANTS_CHAT)
  award()
  zedWins(2, 101, RING_API, chatLink(70012, "Band of Dim Embers"))
  award("Grok", GROK)
  award("Zed Ironfoot", ZED)
  local masters = 0
  for _, r in ipairs(runs()[1].rolls) do
    if r.master then masters = masters + 1 end
  end
  lu.assertEquals({ #runs()[1].rolls, masters }, { 5, 3 }, "control: two rolls and three awards")
end

function TestLootShare:test_master_record_is_never_shared()
  self.ns = boot({ SELF, ZED, KAE, GROK })
  hello(ZED)
  hello(KAE)
  hello(GROK)
  zedWins(1, 100, PANTS_API, PANTS_CHAT)
  award()
  lu.assertIs(runs()[1].rolls[2].master, true, "control: the award is in the run")
  WOW.addonSent = {}
  request(KAE, "abc123", "Maraudon", 0)
  WOW.advance(10)
  local sent = comms("LOOT")
  lu.assertEquals(#sent, 1)
  lu.assertStrContains(sent[1], " 1/1 100;")
end

function TestLootShare:test_master_records_left_out_of_request_count()
  self.ns = boot({ SELF, ZED, KAE, GROK })
  twoRollsThreeAwards()
  WOW.advance(self.ns.Defaults.introDelaySec)
  local _, run, count = ourRequest()
  lu.assertEquals({ run, count }, { "Maraudon", 2 })
  -- a peer holding the same two rolls and three awards does not answer a request that already counts 2
  self.ns = boot({ SELF, ZED, KAE, GROK })
  hello(ZED)
  hello(KAE)
  hello(GROK)
  twoRollsThreeAwards()
  WOW.addonSent = {}
  request(KAE, "abc123", "Maraudon", 2)
  WOW.advance(10)
  lu.assertEquals(comms("LOOT"), {})
  request(KAE, "def456", "Maraudon", 1) -- control: one roll short, it answers with the two rolls
  WOW.advance(10)
  lu.assertEquals(#comms("LOOT"), 2)
end

function TestLootShare:test_merge_skips_negative_keys()
  self.ns = boot({ SELF, ZED, KAE })
  local r = { handle = -3, itemLink = CLOAK_API, winner = KAE, openedAt = time(), choices = {} }
  lu.assertEquals(self.ns.LootLog.Merge("Maraudon", { r }), 0)
  lu.assertEquals(runs(), {})
  r.handle = 3
  lu.assertEquals(self.ns.LootLog.Merge("Maraudon", { r }), 1, "control: a positive key merges")
end
