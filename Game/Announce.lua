local _, ns = ...

-- The announcer: picks the group chat channel, posts NeedSense's lines, and
-- makes sure one NeedSense copy in the group posts (design section 5.6).
--
-- Channel() -> "INSTANCE_CHAT"|"RAID"|"PARTY"|nil, in that order (P45: the instance
--   group first, when LE_PARTY_CATEGORY_INSTANCE exists; nil when not in a group).
-- IsAnnouncer() -> bool. The known NeedSense users are the player (always, P13)
--   plus peers heard this session (HELLO or HERE) that the roster lists now, under
--   the sender name the peer spoke from, and that are connected (P26, P28, P31). The
--   group leader announces if it is a known user; otherwise the lowest GUID string does.
-- Post(lines, key, deadline) -> bool. Needs Defaults.announce on and a group channel.
--   As the announcer: sends every line now, unless a known user's
--   "[NeedSense]" line containing key (plain find) was seen in the last
--   Defaults.announceSeenSec (no check when key is nil).
--   An item-link key matches by item identity, not the whole link (P33): a seen
--   line matches if it holds "item:<id>:" or the link's "[Name]" (the bare-name
--   form Format falls back to, R14); links carry the viewer's level and spec,
--   so two clients' links for one item differ. Any other key: plain find.
--   Otherwise, with a key (P30): a backup. After Defaults.announceBackupSec x
--   rank (the player's 1-based place by GUID among the known users minus the
--   announcer) it sends every line, unless the session changed, announce went
--   off, there's no channel, a known user's line with key was seen, or the
--   optional `deadline` (a GetTime() value: the roll's end, P49) has passed.
--   With key nil and not the announcer: nothing. true only if sent in the call.
--   Each line is sent under pcall; an error doesn't stop the other lines.
-- PostOwn(lines, key) -> bool (master-loot design 6.3): the master looter's own
--   advice as its loot window opens. Needs Defaults.announce on, a group channel
--   and lines; false when a known user's line holding key was seen (the same
--   match as Post); else sends every line now: no election, no backup.
-- IntroIfNeeded() -> bool. Posts Format.Intro() once per session (key nil)
--   when Defaults.introLine is on; marks Session().introDone only when sent.
--
-- Seen-line guard (P29; review 03, issue 8): a "[NeedSense]" line in group chat counts
-- only from a known user other than the player: chat event arg 12, the client's GUID for
-- the sender, names a peer the roster lists under the name it spoke from. Anyone can type
-- the tag, so a line from anyone else, or with no GUID, suppresses nothing, marks no
-- intro and reaches no OnSeen handler. Our own lines never suppress our own posts. A
-- known user's Format.Intro() line marks our session's intro done, so our HERE says 1.
-- A name needle under 3 bytes ("[]") is never used.
-- OnSeen(fn): fn(text) for each line the guard records, under pcall (an error goes
-- to the error handler). Game/MasterLoot.lua notes the items such a line holds.
-- Healing (P44; review 03, issues 3 and 5): a line from a roster member who isn't a known
-- user, and hasn't said BYE this session, makes no peer. It asks the group for one HELLO,
-- so a lost HELLO/HERE costs one double post, not a split election for the run: each copy
-- waits Defaults.healHelloStepSec x its place among the known users by GUID and sends
-- HELLO only if no other copy's HELLO came meanwhile; at most one per announceSeenSec in a
-- group session. A real copy answers with HERE (the sender check applies); a typist can't.
--
-- Hidden comms (P27, P28, P32), prefix "NeedSense", accepted only on PARTY,
-- RAID and INSTANCE_CHAT:
--   "HELLO <version> <guid>": I'm here, who's here? Sent on Channel() once per
--     group session (on joining, and on the first roster event after a /reload).
--   "HERE <version> <guid> <intro>": the answer to a HELLO, intro = 1 when our
--     session already had its intro line (missing reads as 0; a 1 received marks
--     our own session's intro done). Every HELLO from another GUID gets exactly
--     one HERE; a HERE is never answered, so no ping-pong. Tokens after these are
--     ignored (a newer version's longer message still counts).
--   "BYE <version> <guid>": I stopped announcing (SetAnnounce(false) sends it while
--     the flag is still on). The receiver removes that GUID from the session's peers,
--     sends nothing, and a later HELLO from it adds it back.
-- HELLO and HERE add the sender to the session's peers (at most MAX_PEERS GUIDs). With
-- Defaults.announce off nothing is sent (P31): a silent client is invisible to
-- the others' election, so it can't be elected and then stay quiet.
--
-- Sender check (review 03, issue 8). The GUID in a message is only what its text claims;
-- CHAT_MSG_ADDON's 4th argument is the sending character's name, given by the client
-- ("First Last" on Forever, the roster's form, no server suffix: probe log, client notes #9).
-- Every kind, HELLO, HERE, BYE and the OnComm kinds alike, is dropped when that name is
-- missing or unreadable, or when the roster lists the GUID under another name. A GUID the
-- roster doesn't list yet (or lists only as UNKNOWNOBJECT, "Unknown", a name not loaded):
--   HELLO, HERE: the peer is kept with the sender name; the election counts it only once
--     the roster lists the GUID under that name.
--   BYE: acts only when it comes from the name kept with that peer.
--   OnComm kinds: dropped (nothing to check them against).
-- A group-chat line never makes a peer (healing, above): only a HELLO or HERE does.
--
-- Other kinds (Task 11: LOOTREQ and LOOT, Game/LootShare.lua) ride the same channel:
-- CommHead(kind) -> "<kind> <version> <guid>", or nil without our GUID.
-- SendComm(kind, tail) -> bool: sends "<head> <tail>" (just the head when tail is
--   nil) on Channel(); nothing with Defaults.announce off (P31) or out of a group.
--   false also when the client's result says it refused the message (a throttle).
-- OnComm(kind, fn): fn(guid, tail, version) for each message of that kind from
--   another GUID on a group channel while in a group, sent by the character the
--   roster lists for that GUID (the sender check above); tail is the text after the
--   GUID ("" when none), version the sender's. One handler per kind (the last
--   wins), run under pcall. HELLO, HERE and BYE can't be taken over. The sender
--   doesn't become a peer.
-- Users() -> the known users the election counts (the player and the session's
--   peers in the roster and connected), sorted by GUID: a new list each call.
local Announce = {}
ns.Announce = Announce

local PREFIX = "NeedSense"
local LINE_PREFIX = "[NeedSense]"
local MAX_PEERS = 80 -- per session: a 40-player raid twice over (rejoins, swaps)
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
local CHAT_EVENTS = {
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
}

local peers = {}    -- [guid] = the sender name its HELLO or HERE came from, this session
local peerCount = 0
local byed = {}     -- [guid] = true: said BYE this session; a late group line asks no HELLO for it
local byedCount = 0
local seen = {}     -- { { text=, at= }, ... } known users' lines, oldest first
local sessionId = ns.Roster.Session().id -- the session peers belong to
local loadSessionId = sessionId          -- a session already running at load wasn't "joined"
local joinedSessionId                     -- the session the prefix/intro were set up for
local helloSessionId                      -- the session our HELLO went out in
local healHelloAt                          -- GetTime() of the last repair HELLO scheduled (P44)
local heardHelloAt                         -- GetTime() of the last HELLO heard from another copy

local function myGuid() return UnitGUID("player") end

-- Peers belong to one session: a new session starts with none.
local function syncSession()
  local id = ns.Roster.Session().id
  if id ~= sessionId then
    sessionId = id
    peers, peerCount = {}, 0
    byed, byedCount = {}, 0
    healHelloAt, heardHelloAt = nil, nil -- a repair HELLO's window belongs to one group
  end
end

function Announce.Channel()
  if LE_PARTY_CATEGORY_INSTANCE ~= nil and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
    return "INSTANCE_CHAT" -- P45: first, even in an instance raid or with a home group too
  end
  if IsInRaid() then return "RAID" end
  if IsInGroup() then return "PARTY" end
  return nil
end

local function registerPrefix()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  end
end

function Announce.CommHead(kind)
  local guid = myGuid()
  if not guid then return nil end
  local version = tostring(ns.Addon.Version()):gsub("%s", "")
  return kind .. " " .. version .. " " .. guid
end

-- What C_ChatInfo.SendAddonMessage returned, as sent or not (final review 6). The
-- Forever client returns 0 on success (client notes #7); a client with
-- Enum.SendAddonMessageResult names its own Success code, checked at call time.
-- false, or any other number (a throttle or refusal code): not sent. nil or true (an
-- older client returns nothing or a boolean): sent.
local function accepted(result)
  if result == false then return false end
  if type(result) ~= "number" then return true end
  local codes = type(Enum) == "table" and Enum.SendAddonMessageResult
  local success = type(codes) == "table" and type(codes.Success) == "number" and codes.Success or 0
  return result == success
end

-- Sends "<kind> <version> <guid>[ <tail>]" on the group channel; never while
-- announcing is off (P31) or outside a group. true when sent: false also when the
-- client refused it (accepted above).
local function sendComm(kind, tail)
  if not ns.Defaults.announce then return false end
  local channel = Announce.Channel()
  local text = Announce.CommHead(kind)
  if not channel or not text then return false end
  if tail then text = text .. " " .. tail end
  return accepted(C_ChatInfo.SendAddonMessage(PREFIX, text, channel))
end

Announce.SendComm = sendComm

local BUILT_IN = { HELLO = true, HERE = true, BYE = true }
local commHandlers = {} -- [kind] = fn(guid, tail, version)

function Announce.OnComm(kind, fn)
  if type(kind) ~= "string" or BUILT_IN[kind] or type(fn) ~= "function" then return end
  commHandlers[kind] = fn
end

local function isConnected(member)
  if not UnitIsConnected then return true end
  return UnitIsConnected(member.unit) and true or false
end

-- The known users in the roster, sorted by GUID, and the elected announcer.
local function election()
  syncSession()
  local me = myGuid()
  local members = ns.Roster.Members()
  local users = {}
  if me then users[1] = me end
  for guid, name in pairs(peers) do
    local m = members[guid]
    -- counted only once the roster lists the GUID under the name the peer spoke from
    if guid ~= me and m and m.name == name and isConnected(m) then users[#users + 1] = guid end
  end
  table.sort(users)
  local announcer = users[1]
  for _, guid in ipairs(users) do
    local m = members[guid]
    if m and m.leader then announcer = guid end
  end
  return users, announcer
end

function Announce.Users()
  local users = election()
  return users
end

function Announce.IsAnnouncer()
  local me = myGuid()
  if not me then return false end
  local _, announcer = election()
  return announcer == me
end

-- Drops entries older than the seen window (the list is oldest first).
local function pruneSeen(now)
  local window = ns.Defaults.announceSeenSec
  local first = 1
  while seen[first] and now - seen[first].at >= window do first = first + 1 end
  if first > 1 then
    local kept = {}
    for i = first, #seen do kept[#kept + 1] = seen[i] end
    seen = kept
  end
end

-- The plain-find needles a key stands for (P33).
local function needlesFor(key)
  local id = key:match("item:(%d+)")
  if not id then return { key } end
  local needles = { "item:" .. id .. ":" }
  local name = key:match("|h(%[.-%])|h")
  if name and #name >= 3 then needles[2] = name end -- "[]" would match any bracket pair
  return needles
end

local function wasSeen(needles)
  pruneSeen(GetTime())
  for _, entry in ipairs(seen) do
    for _, needle in ipairs(needles) do
      if entry.text:find(needle, 1, true) then return true end
    end
  end
  return false
end

local function sendLines(lines, channel)
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local sent = false
  for _, line in ipairs(lines) do
    local ok, err = pcall(send, line, channel)
    if ok then sent = true else geterrorhandler()(err) end
  end
  return sent
end

-- Whisper(lines, target) -> bool: sends each line to one player, through the same
-- send function as group lines. A send error goes to the error handler (one per
-- line) and never raises. Ignores the announce setting: a whisper answers a member
-- who asked (the !ns reply). True when at least one line went out.
function Announce.Whisper(lines, target)
  if type(lines) ~= "table" or type(target) ~= "string" or target == "" then return false end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local sent = false
  for _, line in ipairs(lines) do
    local ok, err = pcall(send, line, "WHISPER", nil, target)
    if ok then sent = true else geterrorhandler()(err) end
  end
  return sent
end

-- The player's 1-based place among the known users minus the announcer.
local function backupRank(users, announcer)
  local me, rank = myGuid(), 0
  for _, guid in ipairs(users) do
    if guid ~= announcer then
      rank = rank + 1
      if guid == me then return rank end
    end
  end
  return rank + 1
end

local function scheduleBackup(lines, needles, users, announcer, deadline)
  local id = sessionId
  local copy = {}
  for i, line in ipairs(lines) do copy[i] = line end
  local wait = ns.Defaults.announceBackupSec * backupRank(users, announcer)
  C_Timer.After(wait, function()
    if ns.Roster.Session().id ~= id or not ns.Defaults.announce then return end
    if deadline and GetTime() > deadline then return end -- the roll is over (P49)
    local channel = Announce.Channel()
    if not channel or wasSeen(needles) then return end
    sendLines(copy, channel)
  end)
end

function Announce.Post(lines, key, deadline)
  if not ns.Defaults.announce then return false end
  local channel = Announce.Channel()
  if not channel then return false end
  if type(lines) ~= "table" or #lines == 0 then return false end
  local needles = key ~= nil and needlesFor(key) or nil
  if needles and wasSeen(needles) then return false end
  local me = myGuid()
  if not me then return false end -- no election without our own GUID
  local users, announcer = election()
  if announcer == me then return sendLines(lines, channel) end
  if needles then scheduleBackup(lines, needles, users, announcer, deadline) end
  return false
end

function Announce.PostOwn(lines, key)
  if not ns.Defaults.announce then return false end
  local channel = Announce.Channel()
  if not channel then return false end
  if type(lines) ~= "table" or #lines == 0 then return false end
  if key ~= nil and wasSeen(needlesFor(key)) then return false end
  return sendLines(lines, channel)
end

local seenHandlers = {}

function Announce.OnSeen(fn)
  if type(fn) == "function" then seenHandlers[#seenHandlers + 1] = fn end
end

function Announce.IntroIfNeeded()
  if not ns.Defaults.introLine then return false end
  local session = ns.Roster.Session()
  if session.introDone then return false end
  if not Announce.Post({ ns.Format.Intro() }, nil) then return false end
  session.introDone = true
  return true
end

local function onRosterChange()
  syncSession()
  if not Announce.Channel() then return end
  if joinedSessionId ~= sessionId then
    joinedSessionId = sessionId
    registerPrefix()
    if sessionId ~= loadSessionId then
      -- joined a group: the intro waits for HERE answers to settle, and only
      -- if we're still in that same group when the timer fires
      local id = sessionId
      C_Timer.After(ns.Defaults.introDelaySec, function()
        if ns.Roster.Session().id == id then Announce.IntroIfNeeded() end
      end)
    end
  end
  if ns.Defaults.announce and helloSessionId ~= sessionId then
    helloSessionId = sessionId
    sendComm("HELLO")
  end
end

-- "HELLO <version> <guid>", "BYE <version> <guid>" or "HERE <version> <guid> [<intro>]"
-- -> kind, guid, intro. A kind with an OnComm handler -> kind, guid, false, version,
-- tail (the text after the GUID's space, "" when none).
-- Trailing tokens are ignored (M5): a newer version's longer message still counts.
local function parseComm(text)
  local kind, version, guid, rest = text:match("^(%u+) (%S+) (%S+)(.*)$")
  if not kind or (rest ~= "" and rest:sub(1, 1) ~= " ") then return nil end
  if kind == "HELLO" or kind == "BYE" then return kind, guid, false end
  if kind == "HERE" then return kind, guid, rest:match("^ (%S+)") == "1" end
  if commHandlers[kind] then return kind, guid, false, version, rest:sub(2) end
  return nil
end

-- Remembers `guid` as a NeedSense user of this session (at most MAX_PEERS), with the
-- sender name it spoke from (the latest one, for a GUID already known).
local function addPeer(guid, name)
  if peers[guid] then
    peers[guid] = name
    return true
  end
  if peerCount >= MAX_PEERS then return false end
  peers[guid] = name
  peerCount = peerCount + 1
  return true
end

-- The name the roster lists for `guid`, or nil when it lists none: not listed, or only the
-- client's stand-in for a name it hasn't loaded (UNKNOWNOBJECT, "Unknown"; Roster.lua).
local function rosterName(guid)
  local m = ns.Roster.Members()[guid]
  local name = m and m.name
  if type(name) ~= "string" or name == "" or not ns.Addon.Readable(name) then return nil end
  local unknown = type(UNKNOWNOBJECT) == "string" and UNKNOWNOBJECT or "Unknown"
  if name == unknown then return nil end
  return name
end

local function onAddonMessage(prefix, text, channel, sender)
  -- addon messages may be locked during a boss fight like group chat (run 2): skip them
  if not ns.Addon.Readable(prefix) or not ns.Addon.Readable(text) then return end
  if prefix ~= PREFIX or not GROUP_CHANNELS[channel] then return end
  local kind, guid, intro, version, tail = parseComm(text)
  if not kind or guid == myGuid() then return end
  -- the sender check (review 03, issue 8): the GUID is only what the text claims; the
  -- client's sender name must be the one the roster lists for it
  if not ns.Addon.Readable(sender) or sender == "" then return end
  local listed = rosterName(guid)
  if listed and listed ~= sender then return end
  syncSession()
  local handler = not BUILT_IN[kind] and commHandlers[kind]
  if handler then
    if not listed or not Announce.Channel() then return end -- an unlisted GUID can't be checked
    local ok, err = pcall(handler, guid, tail, version)
    if not ok then geterrorhandler()(err) end
    return
  end
  if kind == "BYE" then -- the sender stopped announcing: it can't be elected (P31)
    if not listed and peers[guid] ~= sender then return end -- only from the name its HELLO came from
    if peers[guid] then
      peers[guid] = nil
      peerCount = peerCount - 1
    end
    if not byed[guid] and byedCount < MAX_PEERS then
      byed[guid] = true
      byedCount = byedCount + 1
    end
    return
  end
  if not Announce.Channel() then return end
  if not addPeer(guid, sender) then return end
  if byed[guid] then -- it announces again: HELLO or HERE clears its BYE
    byed[guid] = nil
    byedCount = byedCount - 1
  end
  if intro then ns.Roster.Session().introDone = true end
  if kind == "HELLO" then
    heardHelloAt = GetTime() -- a repair HELLO of ours waiting now isn't needed
    sendComm("HERE", ns.Roster.Session().introDone and "1" or "0")
  end
end

-- A known NeedSense user: a peer the roster lists under the name it spoke from, as the
-- election counts it (the connection aside: a member who just posted is there).
local function knownUser(guid)
  local name = peers[guid]
  local m = ns.Roster.Members()[guid]
  return name ~= nil and m ~= nil and m.name == name
end

-- One repair HELLO for the whole group (review 03, issue 5): each copy waits
-- healHelloStepSec x its place among the known users by GUID and asks only if no copy
-- said HELLO meanwhile. At most one per announceSeenSec, counted from the line.
local function scheduleHealHello(now)
  if healHelloAt ~= nil and now - healHelloAt < ns.Defaults.announceSeenSec then return end
  healHelloAt = now
  local me, place = myGuid(), 1
  for i, guid in ipairs((election())) do
    if guid == me then place = i end
  end
  local id = sessionId
  C_Timer.After(ns.Defaults.healHelloStepSec * place, function()
    if ns.Roster.Session().id ~= id then return end
    if heardHelloAt ~= nil and heardHelloAt >= now then return end -- another copy asked
    sendComm("HELLO")
  end)
end

local function onGroupChat(text, ...)
  -- a locked line (boss fight) can't be read at all: skip it, sender included
  if not ns.Addon.Readable(text) or text:sub(1, #LINE_PREFIX) ~= LINE_PREFIX then return end
  -- the event's 12th argument, the client's GUID for the sender: a line without one, or
  -- with a locked one, can't be placed, and our own line never suppresses our posts
  local senderGuid = select(11, ...)
  if not ns.Addon.Readable(senderGuid) or senderGuid == myGuid() then return end
  syncSession()
  if knownUser(senderGuid) then
    if text == ns.Format.Intro() then ns.Roster.Session().introDone = true end
    local now = GetTime()
    pruneSeen(now)
    seen[#seen + 1] = { text = text, at = now }
    for _, fn in ipairs(seenHandlers) do
      local ok, err = pcall(fn, text)
      if not ok then geterrorhandler()(err) end
    end
    return
  end
  -- P44, review 03 issues 3 and 5: anyone can type the tag, so a member not known as a user
  -- is never counted from a line. Their HELLO or HERE may have been lost, though: ask the
  -- group for one HELLO. A real copy answers it with HERE (the sender check applies); a
  -- typist doesn't.
  if byed[senderGuid] or not ns.Roster.Members()[senderGuid] or not Announce.Channel() then return end
  scheduleHealHello(GetTime())
end

-- SetAnnounce(on): flips Defaults.announce with the election's side effects (design
-- 6.4). Off: BYE goes out first, while the flag is still on (sendComm sends nothing
-- once it is off, P31), then the flag flips. On: the flag flips, then HELLO. No change,
-- no message. Settings.Set is the caller; it saves the value.
function Announce.SetAnnounce(on)
  on = on and true or false
  if (ns.Defaults.announce and true or false) == on then return end
  if on then
    ns.Defaults.announce = true
    syncSession()
    if Announce.Channel() then helloSessionId = sessionId end -- this session's HELLO is this one
    sendComm("HELLO")
  else
    sendComm("BYE")
    ns.Defaults.announce = false
  end
end

-- FirstRunNotice() -> bool. Once per saved-variables file (NeedSenseDB.noticeSeen; this is its
-- only writer): one local line, Format.FirstRun, saying that NeedSense posts in group chat under
-- the player's name and how to stop it, or, with posting off, how to turn it on. Runs at
-- PLAYER_LOGIN, so it comes before the first roster event and before anything this copy posts.
function Announce.FirstRunNotice()
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  if NeedSenseDB.noticeSeen == true then return false end
  ns.Print(ns.Format.FirstRun(ns.Defaults.announce), "post")
  NeedSenseDB.noticeSeen = true
  return true
end

registerPrefix()
ns.Addon.On("PLAYER_LOGIN", function() Announce.FirstRunNotice() end)
ns.Roster.OnChange(onRosterChange)
ns.Addon.On("CHAT_MSG_ADDON", onAddonMessage)
for _, event in ipairs(CHAT_EVENTS) do
  ns.Addon.On(event, onGroupChat) -- a client may not know every chat event (P47: no raise)
end
