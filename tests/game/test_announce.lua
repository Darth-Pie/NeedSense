local lu = require("luaunit")

TestAnnounce = {}

-- GUIDs compare as strings: LOW < MID < SELF < HIGH < OTHER.
local SELF, LOW, HIGH, OTHER = "Player-1-0000B", "Player-1-0000A", "Player-1-0000C", "Player-1-0000D"
local MID = "Player-1-0000A5"
local LINK = "|cff0070dd|Hitem:12345::::::::60:::::|h[Gutgore Ripper]|h|r" -- holds pattern magic (-, [, ])

local function member(unit, guid, first, leader)
  return { unit = unit, guid = guid, first = first, classToken = "WARRIOR", level = 60, leader = leader == true }
end

-- A party of the player plus party1..partyN; `leader` is the GUID leading it.
local function party(guids, leader, extra)
  local members = { member("player", SELF, "Self", leader == SELF) }
  for i, guid in ipairs(guids) do
    members[#members + 1] = member("party" .. i, guid, "Peer" .. i, leader == guid)
  end
  local g = { raid = false, members = members }
  for k, v in pairs(extra or {}) do g[k] = v end
  return g
end

local function join(group)
  WOW.group = group
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function leave()
  WOW.group = nil
  WOW.fire("GROUP_ROSTER_UPDATE")
end

-- Another NeedSense user's message arriving as the client delivers it:
-- kind "HELLO" (I'm here; who's here?) or "HERE" (the answer to a HELLO).
-- `tail` is appended after the GUID (a HERE's intro flag).
-- The sender (arg 4) is the character holding `guid` in WOW.group, as the client gives it,
-- unless `sender` names another character (a forged message, or one sent before our
-- roster lists its sender).
local function peerSays(kind, guid, channel, prefix, tail, sender)
  local text = kind .. " 0.2.0 " .. guid .. (tail and (" " .. tail) or "")
  sender = sender or WOW.senderName(guid) or "Some Stranger"
  WOW.fire("CHAT_MSG_ADDON", prefix or "NeedSense", text, channel or "PARTY", sender)
end
local function hello(guid, channel, prefix) peerSays("HELLO", guid, channel, prefix) end
local function here(guid, channel, intro) peerSays("HERE", guid, channel, nil, intro) end

-- A group-chat line someone posted. Arg 12 is the sender's GUID: `sender`
-- (default LOW), or no GUID at all when sender == false.
local function chat(text, event, sender)
  local guid = sender == nil and LOW or sender or nil
  WOW.fire(event or "CHAT_MSG_PARTY", text, "Peer-Realm", "", "", "", "", 0, 0, "", 0, 1, guid)
end

-- Our NeedSense addon messages of one kind ("HELLO" or "HERE").
local function comms(kind)
  local out = {}
  for _, m in ipairs(WOW.addonSent) do
    if m.prefix == "NeedSense" and m.msg:sub(1, #kind + 1) == kind .. " " then out[#out + 1] = m end
  end
  return out
end

local function sentTexts()
  local out = {}
  for i, m in ipairs(WOW.sent) do out[i] = m.msg end
  return out
end

function TestAnnounce:setUp()
  self.ns = WOW.boot()
  self.A = self.ns.Announce
end

function TestAnnounce:test_channel_party_raid_instance()
  lu.assertNil(self.A.Channel())
  join(party({ LOW }, SELF))
  lu.assertEquals(self.A.Channel(), "PARTY")
  WOW.group.raid = true
  lu.assertEquals(self.A.Channel(), "RAID")
  WOW.group.raid = false
  WOW.group.instance = true
  lu.assertEquals(self.A.Channel(), "INSTANCE_CHAT")
  -- P45: the instance group comes first, even in an instance-category raid,
  -- and even with a home raid at the same time
  WOW.group.raid = true
  lu.assertEquals(self.A.Channel(), "INSTANCE_CHAT")
  WOW.group.home = true
  lu.assertTrue(IsInGroup(LE_PARTY_CATEGORY_HOME))
  lu.assertTrue(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
  lu.assertEquals(self.A.Channel(), "INSTANCE_CHAT")
  LE_PARTY_CATEGORY_INSTANCE = nil -- a client without the constant: home group only
  lu.assertEquals(self.A.Channel(), "RAID")
  WOW.group.raid = false
  lu.assertEquals(self.A.Channel(), "PARTY")
end

function TestAnnounce:test_post_only_when_announcer()
  join(party({ LOW }, HIGH)) -- leader HIGH isn't in the group's NeedSense users
  lu.assertTrue(self.A.IsAnnouncer())
  lu.assertFalse(self.A.Post({}, nil)) -- nothing to send is not a post
  lu.assertTrue(self.A.Post({ "[NeedSense] one", "[NeedSense] two" }, LINK))
  lu.assertEquals(WOW.sent, {
    { msg = "[NeedSense] one", chatType = "PARTY" },
    { msg = "[NeedSense] two", chatType = "PARTY" },
  })
  hello(LOW) -- a lower GUID runs NeedSense: it announces, not us
  lu.assertFalse(self.A.IsAnnouncer())
  WOW.sent = {}
  lu.assertFalse(self.A.Post({ "[NeedSense] three" }, nil))
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_nothing_sent_while_solo()
  lu.assertTrue(self.A.IsAnnouncer()) -- alone, the player is the only user
  lu.assertFalse(self.A.Post({ "[NeedSense] solo" }, nil))
  hello(LOW)
  lu.assertFalse(self.A.IntroIfNeeded())
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
  lu.assertEquals(WOW.addonSent, {})
end

function TestAnnounce:test_leader_with_addon_wins()
  join(party({ LOW, HIGH }, HIGH))
  lu.assertTrue(self.A.IsAnnouncer()) -- leader HIGH not known to run it; lowest known is us
  hello(HIGH)
  lu.assertFalse(self.A.IsAnnouncer()) -- the leader runs it: the leader announces
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_player_as_leader_announces()
  join(party({ LOW }, SELF))
  hello(LOW)
  lu.assertTrue(self.A.IsAnnouncer()) -- the player is always a known user (P13)
end

function TestAnnounce:test_lowest_guid_wins_without_leader()
  join(party({ LOW, HIGH }, OTHER)) -- the leader isn't even in the roster
  hello(HIGH)
  lu.assertTrue(self.A.IsAnnouncer())
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_peer_who_left_no_longer_counts()
  join(party({ LOW, HIGH }, HIGH))
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  join(party({ HIGH }, HIGH)) -- LOW leaves; the session goes on
  lu.assertTrue(self.A.IsAnnouncer())
  -- LOW rejoins and says HELLO again: it counts again and gets a HERE
  join(party({ LOW, HIGH }, HIGH))
  local before = #comms("HERE")
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  lu.assertEquals(#comms("HERE"), before + 1)
end

function TestAnnounce:test_peers_reset_on_new_session()
  join(party({ LOW }, HIGH))
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  leave()
  join(party({ LOW }, HIGH)) -- new session: LOW hasn't said HELLO in it
  lu.assertTrue(self.A.IsAnnouncer())
end

function TestAnnounce:test_hello_sent_on_joining()
  lu.assertEquals(WOW.addonSent, {})
  join(party({ LOW }, SELF))
  lu.assertEquals(WOW.addonSent, { { prefix = "NeedSense", msg = "HELLO test " .. SELF, chatType = "PARTY" } })
  lu.assertEquals(WOW.addonPrefixes, { "NeedSense", "NeedSense" }) -- at load, and on joining
  WOW.fire("GROUP_ROSTER_UPDATE") -- same session: no second HELLO
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(#WOW.addonSent, 1)
  leave()
  lu.assertEquals(#WOW.addonSent, 1) -- nothing sent out of a group
  join(party({ LOW }, SELF, { raid = true }))
  lu.assertEquals(WOW.addonSent[2].chatType, "RAID")
end

function TestAnnounce:test_hello_answered_with_here_never_ping_pongs()
  join(party({ LOW, HIGH }, SELF))
  lu.assertEquals(#comms("HELLO"), 1)
  hello(LOW)
  lu.assertEquals(comms("HERE"), { { prefix = "NeedSense", msg = "HERE test " .. SELF .. " 0", chatType = "PARTY" } })
  hello(LOW) -- every HELLO gets exactly one HERE
  lu.assertEquals(#comms("HERE"), 2)
  here(LOW) -- a HERE is never answered
  here(HIGH)
  lu.assertEquals(#comms("HERE"), 2)
  lu.assertEquals(#comms("HELLO"), 1) -- and a HELLO is never sent as an answer
end

function TestAnnounce:test_here_adds_peer()
  join(party({ LOW, HIGH }, OTHER))
  here(HIGH)
  lu.assertTrue(self.A.IsAnnouncer())
  here(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_reloading_peer_is_answered_again()
  join(party({ LOW }, HIGH))
  hello(LOW)
  lu.assertEquals(#comms("HERE"), 1)
  lu.assertFalse(self.A.IsAnnouncer())
  hello(LOW) -- LOW reloaded: it knows nobody, says HELLO again, and learns of us
  lu.assertEquals(#comms("HERE"), 2)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_early_hello_counts_once_roster_lists_sender()
  join(party({ HIGH }, OTHER))
  peerSays("HELLO", LOW, nil, nil, nil, "Peer2") -- LOW joined, but our roster hasn't caught up yet
  lu.assertEquals(#comms("HERE"), 1) -- answered anyway: the sender is in the group
  lu.assertTrue(self.A.IsAnnouncer()) -- not counted while not in the roster
  join(party({ HIGH, LOW }, OTHER)) -- same session: the roster now lists LOW
  lu.assertFalse(self.A.IsAnnouncer())
  leave()
  join(party({ HIGH, LOW }, OTHER)) -- a new session forgets it
  lu.assertTrue(self.A.IsAnnouncer())
end

function TestAnnounce:test_addon_message_on_whisper_or_guild_ignored()
  join(party({ LOW }, OTHER))
  local before = #WOW.addonSent
  hello(LOW, "WHISPER")
  hello(LOW, "GUILD")
  here(LOW, "WHISPER")
  here(LOW, "OFFICER")
  lu.assertEquals(#WOW.addonSent, before)
  lu.assertTrue(self.A.IsAnnouncer())
  for _, channel in ipairs({ "RAID", "INSTANCE_CHAT", "PARTY" }) do
    hello(LOW, channel)
  end
  lu.assertEquals(#WOW.addonSent, before + 3)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_peers_capped_per_session()
  join(party({ LOW }, OTHER))
  for i = 1, 80 do
    hello(string.format("Player-1-9%04d", i)) -- not in the roster, all above us
  end
  lu.assertEquals(#comms("HERE"), 80)
  hello(LOW) -- the 81st GUID: ignored, though in the roster
  lu.assertEquals(#comms("HERE"), 80)
  lu.assertTrue(self.A.IsAnnouncer())
  hello("Player-1-90001") -- an already-known peer is still answered
  lu.assertEquals(#comms("HERE"), 81)
  leave()
  join(party({ LOW }, OTHER)) -- the cap is per session
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_ignored_hellos()
  join(party({ LOW }, HIGH))
  local before = #WOW.addonSent
  hello(SELF) -- our own echo
  here(SELF)
  hello(LOW, "PARTY", "OtherAddon") -- wrong prefix
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO", "PARTY", "Peer-Realm")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HI 0.2.0 " .. LOW, "PARTY", "Peer-Realm")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", nil, "PARTY", "Peer-Realm")
  lu.assertEquals(#WOW.addonSent, before)
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW never said a valid HELLO
  lu.assertEquals(WOW.errors, {})
end

function TestAnnounce:test_seen_line_suppresses_duplicate()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count
  chat("[NeedSense] " .. LINK .. " -> Grom (Shaman-Enh) +14%")
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self", "[NeedSense] second" }, LINK))
  lu.assertEquals(WOW.sent, {}) -- all or nothing
  lu.assertTrue(self.A.Post({ "[NeedSense] other item" }, "[Other Item]")) -- different key
  lu.assertTrue(self.A.Post({ "[NeedSense] intro-like" }, nil)) -- no key: no check
  WOW.sent = {}
  WOW.advance(self.ns.Defaults.announceSeenSec) -- expired
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
end

-- PostOwn (master-loot design 6.3): the master looter's own copy posts at once, with no election and no
-- backup, unless another sender's line held the item in the seen window.
function TestAnnounce:test_postown_seen_guard()
  self.ns.Defaults.introLine = false
  join(party({ LOW }))
  hello(LOW) -- LOW is the lower GUID, so LOW announces
  lu.assertFalse(self.A.IsAnnouncer())
  lu.assertTrue(self.A.PostOwn({ "[NeedSense] other" }, "[Other Item]"))
  lu.assertEquals(#WOW.sent, 1, "no election")
  WOW.sent = {}
  chat("[NeedSense] " .. LINK .. " -> Grom (Shaman-Enh) +14%")
  lu.assertFalse(self.A.PostOwn({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  lu.assertEquals(WOW.sent, {})
  WOW.advance(self.ns.Defaults.announceSeenSec) -- expired
  lu.assertTrue(self.A.PostOwn({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  lu.assertEquals(#WOW.sent, 1)
  WOW.advance(60)
  lu.assertEquals(#WOW.sent, 1, "no backup")
  lu.assertFalse(self.A.PostOwn({}, "[Empty]"))
  self.ns.Defaults.announce = false
  lu.assertFalse(self.A.PostOwn({ "[NeedSense] off" }, "[Off]"))
  self.ns.Defaults.announce = true
  leave()
  lu.assertFalse(self.A.PostOwn({ "[NeedSense] solo" }, "[Solo]"))
  lu.assertEquals(#WOW.sent, 1)
end

function TestAnnounce:test_seen_line_events_and_own_lines()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count
  for _, event in ipairs({ "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }) do
    local key = "[Item " .. event .. "]"
    chat("[NeedSense] " .. key, event)
    lu.assertFalse(self.A.Post({ "[NeedSense] x" }, key), event)
  end
  chat("Grom says [Plain Item]") -- not a NeedSense line
  lu.assertTrue(self.A.Post({ "[NeedSense] [Plain Item]" }, "[Plain Item]"))
  chat("[NeedSense] [Plain Item] -> Self", nil, SELF) -- our own echo isn't remembered
  lu.assertTrue(self.A.Post({ "[NeedSense] [Plain Item]" }, "[Plain Item]"))
  chat("[NeedSense] [No Guid]", nil, false) -- no sender GUID: it can't be placed, so it doesn't count
  lu.assertTrue(self.A.Post({ "[NeedSense] [No Guid]" }, "[No Guid]"))
  chat("[NeedSense] [Windowed]") -- LOW's
  WOW.advance(self.ns.Defaults.announceSeenSec - 1)
  lu.assertFalse(self.A.Post({ "[NeedSense] [Windowed]" }, "[Windowed]"))
  self.ns.Defaults.announceSeenSec = 1 -- read at call time
  lu.assertTrue(self.A.Post({ "[NeedSense] [Windowed]" }, "[Windowed]"))
end

function TestAnnounce:test_two_identical_drops_both_posted_by_announcer()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  chat("[NeedSense] " .. LINK .. " -> Self", nil, SELF) -- the client echoes our line
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  lu.assertEquals(#WOW.sent, 2)
end

function TestAnnounce:test_other_senders_line_still_suppresses()
  self.ns.Defaults.introLine = false
  join(party({ LOW, HIGH }, SELF))
  hello(HIGH) -- HIGH runs NeedSense: its lines count
  chat("[NeedSense] " .. LINK .. " -> Grom", nil, HIGH)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  lu.assertEquals(WOW.sent, {})
end

-- The same item as LINK seen by a player of another level and spec: the
-- client fills linkLevel and specializationID from the viewer.
local LINK_OTHER_VIEWER = "|cff0070dd|Hitem:12345::::::::42:263::::|h[Gutgore Ripper]|h|r"

function TestAnnounce:test_seen_line_matches_link_with_other_level_and_spec()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count
  chat("[NeedSense] " .. LINK_OTHER_VIEWER .. " -> Grom", nil, LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  -- the id alone matches too (a key whose name part can't be read)
  lu.assertFalse(self.A.Post({ "[NeedSense] x" }, "item:12345::::::::60:::::"))
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_seen_line_matches_bare_name_form()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count
  chat("[NeedSense] [Gutgore Ripper] -> Grom (couldn't check: 3 players)", nil, LOW) -- R14 short form
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_different_item_does_not_suppress()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count, so only the match decides
  local short = "|cff0070dd|Hitem:1234::::::::60:::::|h[Thrash Blade]|h|r"
  chat("[NeedSense] " .. LINK .. " -> Grom", nil, LOW) -- item:12345: starts with item:1234
  chat("[NeedSense] [Thrash Bladed Axe] -> Grom", nil, LOW) -- a longer name
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. short .. " -> Self" }, short))
  chat("[NeedSense] " .. short .. " -> Grom", nil, LOW) -- control: the same item does
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. short .. " -> Self" }, short))
end

function TestAnnounce:test_backup_matches_announcers_link_from_other_viewer()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  hello(LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK))
  chat("[NeedSense] " .. LINK_OTHER_VIEWER .. " -> Grom", nil, LOW)
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_post_never_sends_without_own_guid()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  local realGuid = UnitGUID
  UnitGUID = function(unit) if unit ~= "player" then return realGuid(unit) end end
  lu.assertFalse(self.A.IsAnnouncer())
  lu.assertFalse(self.A.Post({ "[NeedSense] x" }, nil))
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_others_intro_line_marks_intro_done()
  join(party({ HIGH }, SELF))
  hello(HIGH) -- HIGH runs NeedSense: its lines count
  chat("[NeedSense] something else", nil, HIGH)
  lu.assertFalse(self.ns.Roster.Session().introDone)
  chat(self.ns.Format.Intro(), nil, SELF) -- our own echo: not someone else's intro
  lu.assertFalse(self.ns.Roster.Session().introDone)
  chat(self.ns.Format.Intro(), nil, HIGH)
  lu.assertTrue(self.ns.Roster.Session().introDone)
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {})
  hello(HIGH)
  local heres = comms("HERE")
  lu.assertEquals(heres[#heres].msg, "HERE test " .. SELF .. " 1")
end

function TestAnnounce:test_offline_lower_peer_does_not_stay_announcer()
  join(party({ LOW }, HIGH))
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  WOW.group.members[2].connected = false -- LOW disconnects but stays in the group
  lu.assertTrue(self.A.IsAnnouncer())
  WOW.group.members[2].connected = true
  lu.assertFalse(self.A.IsAnnouncer())
  UnitIsConnected = nil -- a client without the API: everyone counts as connected
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_offline_leader_with_addon_does_not_stay_announcer()
  join(party({ LOW, HIGH }, HIGH))
  hello(HIGH)
  lu.assertFalse(self.A.IsAnnouncer())
  WOW.group.members[3].connected = false -- the leader HIGH goes offline
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW never said HELLO: we're the lowest known
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_backup_posts_when_announcer_stays_silent()
  self.ns.Defaults.introLine = false
  join(party({ LOW, HIGH }, OTHER))
  hello(LOW)
  hello(HIGH)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " a", "[NeedSense] b" }, LINK))
  local wait = self.ns.Defaults.announceBackupSec -- rank 1 among the non-announcers (SELF, HIGH)
  WOW.advance(wait - 0.1)
  lu.assertEquals(WOW.sent, {})
  WOW.advance(0.1)
  lu.assertEquals(sentTexts(), { "[NeedSense] " .. LINK .. " a", "[NeedSense] b" })
  lu.assertEquals(WOW.sent[1].chatType, "PARTY")
end

function TestAnnounce:test_backup_cancelled_when_announcer_line_seen()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  hello(LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK))
  WOW.advance(0.5)
  chat("[NeedSense] " .. LINK .. " -> Grom", nil, LOW)
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
  -- announce switched off while waiting: nothing either
  lu.assertFalse(self.A.Post({ "[NeedSense] [Other]" }, "[Other]"))
  self.ns.Defaults.announce = false
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_backup_rank_staggers_two_backups()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID, HIGH }, OTHER))
  hello(LOW) -- the announcer
  hello(MID) -- first backup (below us)
  hello(HIGH)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK))
  local step = self.ns.Defaults.announceBackupSec
  WOW.advance(2 * step - 0.1) -- we're rank 2: MID would post first
  lu.assertEquals(WOW.sent, {})
  WOW.advance(0.1)
  lu.assertEquals(#WOW.sent, 1)
  -- the first backup's line cancels ours
  lu.assertFalse(self.A.Post({ "[NeedSense] [Second]" }, "[Second]"))
  WOW.advance(step)
  chat("[NeedSense] [Second] -> Grom", nil, MID)
  WOW.advance(60)
  lu.assertEquals(#WOW.sent, 1)
  -- an offline MID doesn't count toward our rank
  WOW.group.members[3].connected = false
  lu.assertFalse(self.A.Post({ "[NeedSense] [Third]" }, "[Third]"))
  WOW.advance(step)
  lu.assertEquals(#WOW.sent, 2)
end

function TestAnnounce:test_backup_dropped_on_session_change()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  hello(LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK))
  leave()
  join(party({ HIGH }, OTHER))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_no_backup_for_nil_key()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  hello(LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] spec set" }, nil))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_announce_off_setting_silences()
  join(party({ LOW }, SELF))
  self.ns.Defaults.announce = false
  lu.assertFalse(self.A.Post({ "[NeedSense] one" }, nil))
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {})
  lu.assertFalse(self.ns.Roster.Session().introDone)
end

function TestAnnounce:test_announce_off_sends_no_hello_or_here()
  self.ns.Defaults.announce = false
  join(party({ LOW }, HIGH))
  hello(LOW)
  lu.assertEquals(WOW.addonSent, {})
  lu.assertFalse(self.A.IsAnnouncer()) -- peers are still recorded
  lu.assertFalse(self.A.Post({ "[NeedSense] x" }, LINK))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
  self.ns.Defaults.announce = true -- switched back on: the next roster event says HELLO
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#comms("HELLO"), 1)
end

function TestAnnounce:test_here_intro_flag_marks_intro_done()
  join(party({ HIGH }, SELF))
  here(HIGH) -- no flag reads as 0
  lu.assertFalse(self.ns.Roster.Session().introDone)
  here(HIGH, nil, "0")
  lu.assertFalse(self.ns.Roster.Session().introDone)
  here(HIGH, nil, "1") -- HIGH's group already saw the intro
  lu.assertTrue(self.ns.Roster.Session().introDone)
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {}) -- we'd be the announcer, but the intro isn't repeated
  hello(HIGH)
  lu.assertEquals(comms("HERE")[1].msg, "HERE test " .. SELF .. " 1")
end

function TestAnnounce:test_intro_once_per_session()
  join(party({ LOW }, SELF))
  WOW.advance(self.ns.Defaults.introDelaySec - 0.5)
  lu.assertEquals(WOW.sent, {}) -- waits for HELLO replies to settle
  WOW.advance(0.5)
  lu.assertEquals(sentTexts(), { self.ns.Format.Intro() })
  lu.assertTrue(self.ns.Roster.Session().introDone)
  lu.assertFalse(self.A.IntroIfNeeded())
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(60)
  lu.assertEquals(#WOW.sent, 1)
  leave()
  join(party({ LOW }, SELF)) -- a new group gets its own intro
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(#WOW.sent, 2)
end

function TestAnnounce:test_intro_only_by_announcer_and_setting()
  join(party({ LOW }, HIGH))
  hello(LOW)
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {})
  lu.assertFalse(self.ns.Roster.Session().introDone) -- not sent, not marked
  leave()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {})
end

function TestAnnounce:test_intro_timer_dropped_when_session_changes()
  join(party({ LOW }, SELF))
  leave()
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(WOW.sent, {})
  local delay = self.ns.Defaults.introDelaySec
  join(party({ LOW }, SELF))
  WOW.advance(1)
  leave()
  join(party({ HIGH }, SELF)) -- another group within the delay: only its own timer posts
  WOW.advance(delay - 1) -- the first group's timer fires now
  lu.assertEquals(WOW.sent, {})
  WOW.advance(1)
  lu.assertEquals(#WOW.sent, 1)
end

function TestAnnounce:test_reload_in_group_says_hello_without_intro()
  local ns = WOW.boot(function() WOW.group = party({ LOW }, SELF) end)
  lu.assertEquals(WOW.addonSent, {})
  WOW.fire("PLAYER_ENTERING_WORLD") -- the client's first event after a /reload
  lu.assertEquals(#WOW.addonSent, 1)
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {}) -- not a join: the group already had its intro
  lu.assertTrue(ns.Announce.Post({ "[NeedSense] still posts" }, nil))
end

function TestAnnounce:test_send_falls_back_to_global()
  join(party({ LOW }, SELF))
  C_ChatInfo.SendChatMessage = nil
  local got = {}
  SendChatMessage = function(msg, chatType) got[#got + 1] = { msg, chatType } end
  lu.assertTrue(self.A.Post({ "[NeedSense] fallback" }, nil))
  lu.assertEquals(got, { { "[NeedSense] fallback", "PARTY" } })
end

function TestAnnounce:test_send_error_does_not_strand_other_lines()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  local got = {}
  C_ChatInfo.SendChatMessage = function(msg)
    if msg == "bad" then error("boom") end
    got[#got + 1] = msg
  end
  lu.assertTrue(self.A.Post({ "one", "bad", "three" }, nil))
  lu.assertEquals(got, { "one", "three" })
  lu.assertEquals(#WOW.errors, 1)
end

function TestAnnounce:test_loads_without_optional_apis()
  local ns = WOW.boot(function()
    C_ChatInfo.RegisterAddonMessagePrefix = nil
    LE_PARTY_CATEGORY_INSTANCE = nil
    WOW.unknownEvents.CHAT_MSG_INSTANCE_CHAT = true
    WOW.unknownEvents.CHAT_MSG_INSTANCE_CHAT_LEADER = true
  end)
  join(party({ LOW }, SELF))
  lu.assertEquals(ns.Announce.Channel(), "PARTY")
  lu.assertEquals(#WOW.addonSent, 1)
  hello(LOW) -- LOW runs NeedSense: its lines count
  chat("[NeedSense] [Seen]")
  lu.assertFalse(ns.Announce.Post({ "[NeedSense] [Seen]" }, "[Seen]")) -- other chat events still work
  lu.assertEquals(WOW.errors, {})
end

-- M5: a newer version's longer HELLO / HERE still counts.
function TestAnnounce:test_trailing_tokens_tolerated()
  join(party({ LOW, HIGH }, OTHER))
  local before = #comms("HERE")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.3.0 " .. LOW .. " extra more", "PARTY", WOW.senderName(LOW))
  lu.assertEquals(#comms("HERE"), before + 1)
  lu.assertFalse(self.A.IsAnnouncer())
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HERE 0.3.0 " .. HIGH .. " 1 extra", "PARTY", WOW.senderName(HIGH))
  lu.assertEquals(#comms("HERE"), before + 1) -- never answered
  lu.assertTrue(self.ns.Roster.Session().introDone)
  lu.assertEquals(WOW.errors, {})
end

-- B5: a name needle under 3 bytes ("[]") is not used.
function TestAnnounce:test_empty_name_needle_ignored()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  hello(LOW) -- LOW runs NeedSense: its lines count, so only the match decides
  local nameless = "|cff0070dd|Hitem:777::::::::60:::::|h[]|h|r"
  chat("[NeedSense] [] whatever", nil, LOW) -- holds "[]" but not item:777:
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. nameless .. " -> Self" }, nameless))
  chat("[NeedSense] " .. nameless .. " -> Grom", nil, LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. nameless .. " -> Self" }, nameless)) -- the id still matches
end

-- Run 2: during a boss fight the client hands addons party chat as secret
-- values (text, sender name and GUID). A locked line is skipped: no error, and
-- it can't make a peer, since nothing in it can be read.
function TestAnnounce:test_locked_chat_line_is_skipped()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID }, OTHER))
  local line = "[NeedSense] " .. LINK .. " -> Grom"
  WOW.secrets[line] = true
  chat(line, nil, LOW)
  WOW.advance(5)
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW was not made a peer
  lu.assertEquals(#comms("HELLO"), 1, "nor asked for a HELLO")
  -- readable text, locked sender GUID: skipped too
  WOW.secrets[line], WOW.secrets[LOW] = nil, true
  chat(line, nil, LOW)
  WOW.advance(5)
  lu.assertTrue(self.A.IsAnnouncer())
  lu.assertEquals(#comms("HELLO"), 1)
  lu.assertEquals(#WOW.errors, 0)
end

-- Review finding 7: addon messages may be locked during a boss fight too.
function TestAnnounce:test_locked_addon_message_is_skipped()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID }, OTHER))
  local heres = #comms("HERE")
  WOW.secrets["HELLO 0.2.0 " .. LOW] = true
  hello(LOW)
  WOW.secrets = { NeedSense = true } -- a locked prefix
  hello(LOW)
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW was not made a peer
  lu.assertEquals(#comms("HERE"), heres)
  lu.assertEquals(#WOW.errors, 0)
end

function TestAnnounce:test_heal_hello_once_per_window()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID, HIGH }, OTHER))
  local step = self.ns.Defaults.healHelloStepSec -- we're the only known user: first place
  lu.assertTrue(step < 1, "the checks below wait 1 s for a HELLO")
  chat("[NeedSense] [A]", nil, HIGH)
  WOW.advance(step)
  lu.assertEquals(#comms("HELLO"), 2)
  WOW.advance(self.ns.Defaults.announceSeenSec - 1 - step)
  chat("[NeedSense] [B]", nil, MID) -- inside the window
  WOW.advance(1)
  lu.assertEquals(#comms("HELLO"), 2)
  chat("[NeedSense] [C]", nil, LOW) -- a new window
  WOW.advance(step)
  lu.assertEquals(#comms("HELLO"), 3)
end

function TestAnnounce:test_line_from_non_roster_or_self_changes_nothing()
  self.ns.Defaults.introLine = false
  join(party({ HIGH }, OTHER))
  chat("[NeedSense] [A]", nil, LOW) -- LOW isn't in the group
  chat("[NeedSense] [B]", nil, false) -- no GUID
  chat("[NeedSense] [C]", nil, SELF)
  WOW.advance(5)
  lu.assertTrue(self.A.IsAnnouncer())
  lu.assertEquals(#comms("HELLO"), 1, "none asks for a HELLO")
  join(party({ HIGH, LOW }, OTHER)) -- same session: LOW wasn't remembered
  lu.assertTrue(self.A.IsAnnouncer())
end

-- P49: a backup never posts after the roll's deadline.
function TestAnnounce:test_backup_respects_deadline()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  hello(LOW)
  local wait = self.ns.Defaults.announceBackupSec
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK }, LINK, GetTime() + wait - 0.5))
  WOW.advance(60)
  lu.assertEquals(WOW.sent, {})
  lu.assertFalse(self.A.Post({ "[NeedSense] [Late]" }, "[Late]", GetTime() + wait + 0.5))
  WOW.advance(60)
  lu.assertEquals(sentTexts(), { "[NeedSense] [Late]" })
end

function TestAnnounce:test_bye_removes_peer()
  join(party({ LOW }, HIGH))
  hello(LOW)
  -- LOW is a known user with the lower GUID: we wait as its backup
  lu.assertFalse(self.A.Post({ "[NeedSense] one" }, LINK))
  WOW.advance(0)
  lu.assertFalse(self.A.IsAnnouncer())
  peerSays("BYE", LOW)
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW is no longer a known user
  lu.assertTrue(self.A.Post({ "[NeedSense] two" }, "[Other]")) -- posts at once, no backup delay
  lu.assertEquals(sentTexts()[#sentTexts()], "[NeedSense] two")
end

function TestAnnounce:test_bye_edge_cases()
  join(party({ LOW }, HIGH))
  local before = #WOW.addonSent
  peerSays("BYE", LOW) -- never a peer: nothing to remove, nothing sent
  peerSays("BYE", SELF) -- our own: ignored
  peerSays("BYE", LOW, "PARTY", "Other") -- foreign prefix
  peerSays("BYE", LOW, "GUILD")
  hello(LOW)
  peerSays("BYE", LOW, "GUILD") -- wrong channel: LOW stays
  lu.assertFalse(self.A.IsAnnouncer())
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "BYE test", "PARTY", "Peer-Realm") -- no GUID
  lu.assertFalse(self.A.IsAnnouncer())
  peerSays("BYE", LOW, "PARTY", nil, "extra tokens") -- a newer version's longer message
  lu.assertTrue(self.A.IsAnnouncer())
  lu.assertEquals(#WOW.addonSent, before + 1) -- only the HERE answering our one HELLO
end

function TestAnnounce:test_bye_is_never_answered()
  join(party({ LOW }, HIGH))
  hello(LOW)
  local before = #WOW.addonSent
  peerSays("BYE", LOW)
  lu.assertEquals(#WOW.addonSent, before)
end

function TestAnnounce:test_set_announce_off_sends_bye_while_on()
  join(party({ LOW }, SELF))
  WOW.addonSent = {}
  self.A.SetAnnounce(false)
  lu.assertEquals(WOW.addonSent, { { prefix = "NeedSense", msg = "BYE test " .. SELF, chatType = "PARTY" } })
  lu.assertEquals(self.ns.Defaults.announce, false)
  self.A.SetAnnounce(true)
  lu.assertEquals(#comms("HELLO"), 1) -- sent on switching back on (the join's was cleared above)
  lu.assertEquals(self.ns.Defaults.announce, true)
end

function TestAnnounce:test_late_group_line_does_not_bring_back_a_peer_that_said_bye()
  join(party({ LOW }, HIGH))
  hello(LOW)
  peerSays("BYE", LOW)
  lu.assertTrue(self.A.IsAnnouncer())
  local before = #WOW.addonSent
  chat("[NeedSense] late line", "CHAT_MSG_PARTY", LOW) -- LOW's line, processed after its BYE
  lu.assertTrue(self.A.IsAnnouncer()) -- LOW stays out of the election
  lu.assertEquals(#WOW.addonSent, before) -- and no healing HELLO went out
  hello(LOW) -- LOW announces again
  lu.assertFalse(self.A.IsAnnouncer())
  chat("[NeedSense] another", "CHAT_MSG_PARTY", LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

-- Task 11: other kinds over the same channel (LOOTREQ, LOOT) ------------------------

function TestAnnounce:test_send_comm_head_and_tail_only_when_announcing()
  join(party({ LOW }, HIGH))
  WOW.addonSent = {}
  self.A.SendComm("LOOTREQ", "abc123 Maraudon 0")
  lu.assertEquals(WOW.addonSent, {
    { prefix = "NeedSense", msg = "LOOTREQ test " .. SELF .. " abc123 Maraudon 0", chatType = "PARTY" },
  })
  lu.assertEquals(self.A.CommHead("LOOT"), "LOOT test " .. SELF)
  self.ns.Defaults.announce = false -- P31: an announce-off client sends nothing
  self.A.SendComm("LOOTREQ", "abc123 Maraudon 0")
  leave()
  self.ns.Defaults.announce = true
  self.A.SendComm("LOOTREQ", "abc123 Maraudon 0") -- no group, no channel
  lu.assertEquals(#WOW.addonSent, 1)
end

-- Final review 6: SendComm reports what the client said. 0 (client notes: the success code), nil or true: sent;
-- false, or another number (a throttle code): not sent. With Enum.SendAddonMessageResult, its Success is the code.
function TestAnnounce:test_send_comm_reports_a_refused_send()
  join(party({ LOW }, HIGH))
  local result
  local real = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(...)
    real(...)
    return result
  end
  local function sent(r)
    result = r
    return self.A.SendComm("LOOTREQ", "abc123 Maraudon 0")
  end
  lu.assertIs(sent(0), true)
  lu.assertIs(sent(nil), true)
  lu.assertIs(sent(true), true)
  lu.assertIs(sent(false), false)
  lu.assertIs(sent(3), false)
  Enum = { SendAddonMessageResult = { Success = 5 } }
  lu.assertIs(sent(5), true)
  lu.assertIs(sent(0), false)
end

function TestAnnounce:test_registered_kind_goes_to_its_handler()
  local got = {}
  self.A.OnComm("LOOTX", function(guid, tail, version) got[#got + 1] = { guid, tail, version } end)
  self.A.OnComm("BROKEN", function() error("handler failed") end)
  join(party({ LOW, HIGH }, HIGH)) -- both listed: a handler kind needs its sender in the roster
  peerSays("LOOTX", LOW, nil, nil, "a b  c;d")
  peerSays("LOOTX", HIGH) -- no tail
  peerSays("LOOTX", SELF, nil, nil, "mine") -- our own echo
  peerSays("LOOTX", LOW, "GUILD", nil, "guild")
  peerSays("LOOTX", LOW, "PARTY", "Other", "foreign prefix")
  peerSays("LOOTY", LOW, nil, nil, "unregistered")
  peerSays("BROKEN", LOW)
  lu.assertEquals(got, { { LOW, "a b  c;d", "0.2.0" }, { HIGH, "", "0.2.0" } })
  lu.assertEquals(#WOW.errors, 1) -- the failing handler reports and raises nothing
  lu.assertTrue(self.A.IsAnnouncer(), "a registered kind doesn't make its sender a peer")
  leave()
  peerSays("LOOTX", LOW, nil, nil, "out of a group")
  lu.assertEquals(#got, 2)
end

function TestAnnounce:test_registered_kind_cannot_take_over_hello()
  local got = 0
  self.A.OnComm("HELLO", function() got = got + 1 end)
  join(party({ LOW }, HIGH))
  hello(LOW)
  lu.assertEquals(got, 0)
  lu.assertFalse(self.A.IsAnnouncer()) -- HELLO still works as before
end

function TestAnnounce:test_users_sorted_known_users_in_roster()
  join(party({ HIGH, LOW, MID }, HIGH))
  lu.assertEquals(self.A.Users(), { SELF })
  hello(HIGH)
  hello(LOW)
  hello(OTHER) -- not in the roster
  lu.assertEquals(self.A.Users(), { LOW, SELF, HIGH })
end

function TestAnnounce:test_bye_then_here_brings_peer_back_and_new_session_forgets_bye()
  join(party({ LOW }, HIGH))
  hello(LOW)
  peerSays("BYE", LOW)
  here(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  peerSays("BYE", LOW)
  join(party({ LOW }, HIGH, { })) -- same members: a new session after leaving
  leave()
  join(party({ LOW }, HIGH))
  local hellos = #comms("HELLO")
  chat("[NeedSense] hi", "CHAT_MSG_PARTY", LOW) -- the BYE belonged to the old session
  WOW.advance(self.ns.Defaults.healHelloStepSec)
  lu.assertEquals(#comms("HELLO"), hellos + 1, "LOW's line asks for a HELLO again")
  here(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
end

-- The repair HELLO's window and the last HELLO heard belong to one group: a new group
-- starts both afresh.
function TestAnnounce:test_new_session_starts_the_heal_window_afresh()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, OTHER))
  chat("[NeedSense] [A]", nil, LOW) -- schedules a repair HELLO and opens its window
  WOW.advance(self.ns.Defaults.healHelloStepSec)
  leave()
  join(party({ MID }, OTHER))
  local hellos = #comms("HELLO")
  chat("[NeedSense] [B]", nil, MID) -- inside the old window, but in a new group
  WOW.advance(self.ns.Defaults.healHelloStepSec)
  lu.assertEquals(#comms("HELLO"), hellos + 1)
end

-- Sender check (review 03, issue 8). A hidden message names its sender's GUID in its text;
-- the client gives the sending character's name as arg 4 ("First Last" on Forever, as the
-- roster's names). A message counts only from the character the roster lists for that GUID.
-- party({ LOW, HIGH }) names LOW "Peer1" and HIGH "Peer2".

function TestAnnounce:test_hello_naming_another_member_is_dropped()
  join(party({ LOW, HIGH }, HIGH)) -- HIGH leads and doesn't run NeedSense
  local heres = #comms("HERE")
  peerSays("HELLO", HIGH, nil, nil, nil, WOW.senderName(LOW)) -- LOW's client claims to be HIGH
  lu.assertTrue(self.A.IsAnnouncer(), "a forged HELLO doesn't make the leader a known user")
  lu.assertEquals(#comms("HERE"), heres, "nor is it answered")
  hello(HIGH) -- control: HIGH's own HELLO counts
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_bye_naming_another_member_is_dropped()
  join(party({ LOW, HIGH }, LOW)) -- LOW leads and runs NeedSense: LOW announces
  hello(LOW)
  lu.assertFalse(self.A.IsAnnouncer())
  peerSays("BYE", LOW, nil, nil, nil, WOW.senderName(HIGH)) -- HIGH's client says LOW stopped
  lu.assertFalse(self.A.IsAnnouncer(), "we don't start posting beside LOW")
  peerSays("BYE", LOW) -- control: LOW's own BYE
  lu.assertTrue(self.A.IsAnnouncer())
end

function TestAnnounce:test_early_hello_counts_only_under_the_name_it_came_from()
  join(party({ HIGH }, OTHER))
  peerSays("HELLO", LOW, nil, nil, nil, "Some Stranger") -- names LOW before our roster lists LOW
  join(party({ HIGH, LOW }, OTHER)) -- the roster lists LOW, as Peer2
  lu.assertTrue(self.A.IsAnnouncer(), "the HELLO came from another character")
  hello(LOW) -- LOW's own
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_early_bye_counts_only_from_the_name_its_hello_came_from()
  join(party({ HIGH }, OTHER))
  peerSays("HELLO", LOW, nil, nil, nil, "Peer2") -- LOW, before our roster lists LOW
  peerSays("BYE", LOW, nil, nil, nil, "Some Stranger") -- another character says LOW stopped
  join(party({ HIGH, LOW }, OTHER))
  lu.assertFalse(self.A.IsAnnouncer(), "LOW still counts")
  peerSays("BYE", LOW) -- control: LOW's own BYE
  lu.assertTrue(self.A.IsAnnouncer())
end

-- The client shows a name it hasn't loaded as "Unknown" (UNKNOWNOBJECT) until UNIT_NAME_UPDATE.
function TestAnnounce:test_hello_while_roster_name_is_unloaded_counts_once_the_name_loads()
  local g = party({ LOW }, HIGH)
  g.members[2].first = "Unknown" -- LOW's name not loaded yet
  join(g)
  peerSays("HELLO", LOW, nil, nil, nil, "Lowe Ash")
  lu.assertEquals(#comms("HERE"), 1, "answered: the sender can't be checked yet")
  g.members[2].first, g.members[2].last = "Lowe", "Ash"
  WOW.fire("UNIT_NAME_UPDATE", "party1")
  lu.assertFalse(self.A.IsAnnouncer(), "LOW counts once the roster lists its name")
end

function TestAnnounce:test_message_without_a_readable_sender_is_dropped()
  join(party({ LOW }, HIGH))
  local heres = #comms("HERE")
  WOW.fire("CHAT_MSG_ADDON", "NeedSense", "HELLO 0.2.0 " .. LOW, "PARTY", nil) -- no sender
  WOW.secrets[WOW.senderName(LOW)] = true -- the sender's name locked (a boss fight)
  hello(LOW)
  lu.assertTrue(self.A.IsAnnouncer())
  lu.assertEquals(#comms("HERE"), heres)
  lu.assertEquals(#WOW.errors, 0)
  WOW.secrets = {}
  hello(LOW) -- control
  lu.assertFalse(self.A.IsAnnouncer())
end

-- Typed lines (review 03, issues 3 and 5). Anyone can type a line that starts with
-- "[NeedSense]". It counts as another copy's line (the seen guard, the intro, OnSeen) only
-- from a known NeedSense user. From any other member it only asks, once for the group, for
-- a HELLO: a copy whose HELLO was lost answers it; a typist never does.

function TestAnnounce:test_typed_line_from_a_non_user_does_not_silence_advice()
  self.ns.Defaults.introLine = false
  join(party({ LOW }, SELF))
  chat("[NeedSense] " .. LINK .. " -> Grom (Shaman-Enh) +14%", nil, LOW) -- LOW never said HELLO
  lu.assertTrue(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
  hello(LOW) -- control: the same line from a known user stops the post
  chat("[NeedSense] " .. LINK .. " -> Grom (Shaman-Enh) +14%", nil, LOW)
  lu.assertFalse(self.A.Post({ "[NeedSense] " .. LINK .. " -> Self" }, LINK))
end

function TestAnnounce:test_typed_intro_from_a_non_user_does_not_stop_ours()
  join(party({ HIGH }, SELF))
  chat(self.ns.Format.Intro(), nil, HIGH)
  lu.assertFalse(self.ns.Roster.Session().introDone)
  WOW.advance(self.ns.Defaults.introDelaySec)
  lu.assertEquals(sentTexts(), { self.ns.Format.Intro() })
end

function TestAnnounce:test_typed_line_from_a_non_user_reaches_no_seen_handler()
  local got = {}
  self.A.OnSeen(function(text) got[#got + 1] = text end)
  join(party({ LOW }, SELF))
  chat("[NeedSense] [A]", nil, LOW)
  lu.assertEquals(got, {})
  hello(LOW)
  chat("[NeedSense] [B]", nil, LOW) -- control
  lu.assertEquals(got, { "[NeedSense] [B]" })
end

function TestAnnounce:test_typed_line_makes_no_peer_and_asks_for_one_hello()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID }, OTHER)) -- leader OTHER isn't a user; we announce alone
  local hellos = #comms("HELLO")
  chat("[NeedSense] " .. LINK .. " -> Grom", nil, LOW)
  lu.assertTrue(self.A.IsAnnouncer(), "typing the tag doesn't make LOW a user")
  lu.assertEquals(#comms("HELLO"), hellos, "the HELLO waits for our place")
  WOW.advance(self.ns.Defaults.healHelloStepSec) -- we are the only known user: place 1
  lu.assertEquals(#comms("HELLO"), hellos + 1)
  here(LOW) -- a real copy answers, and counts from then on
  lu.assertFalse(self.A.IsAnnouncer())
end

function TestAnnounce:test_heal_hello_left_to_an_earlier_copy()
  self.ns.Defaults.introLine = false
  join(party({ LOW, MID, HIGH }, OTHER))
  hello(LOW) -- LOW is a known user with a lower GUID: we are place 2
  local hellos = #comms("HELLO")
  chat("[NeedSense] [A]", nil, MID) -- MID's HELLO was lost, or MID typed it
  WOW.advance(self.ns.Defaults.healHelloStepSec)
  hello(LOW) -- LOW, place 1, asks first
  WOW.advance(self.ns.Defaults.healHelloStepSec * 2)
  lu.assertEquals(#comms("HELLO"), hellos, "one HELLO is enough for the whole group")
  WOW.advance(self.ns.Defaults.announceSeenSec)
  chat("[NeedSense] [B]", nil, MID) -- control: nobody asks this time, so we do
  WOW.advance(self.ns.Defaults.healHelloStepSec * 2)
  lu.assertEquals(#comms("HELLO"), hellos + 1)
end

function TestAnnounce:test_registered_kind_needs_its_sender_listed_under_that_name()
  local got = {}
  self.A.OnComm("LOOTX", function(guid) got[#got + 1] = guid end)
  join(party({ LOW, HIGH }, HIGH))
  peerSays("LOOTX", HIGH, nil, nil, nil, WOW.senderName(LOW)) -- LOW's client claims to be HIGH
  peerSays("LOOTX", OTHER, nil, nil, nil, WOW.senderName(LOW)) -- a GUID the roster doesn't list
  lu.assertEquals(got, {})
  peerSays("LOOTX", HIGH) -- control
  lu.assertEquals(got, { HIGH })
end
