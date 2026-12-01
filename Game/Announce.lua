local _, ns = ...

-- The announcer: picks the group chat channel, posts NeedSense's lines, and
-- makes sure only one NeedSense copy in the group posts (design §5.6).
--
-- Channel() -> "RAID"|"INSTANCE_CHAT"|"PARTY"|nil (nil when not in a group).
-- IsAnnouncer() -> bool. The known NeedSense users are the player (always, P13)
--   plus peers that said HELLO this session and are still in the roster (P26).
--   The group leader announces if known; otherwise the lowest GUID string.
-- Post(lines, key) -> bool. Sends every line to Channel(), or none: only when
--   Defaults.announce is on, the player is the announcer, a group channel
--   exists and (key ~= nil) no "[NeedSense]" group-chat line containing key
--   (plain find) was seen in the last Defaults.announceSeenSec. true if sent.
-- IntroIfNeeded() -> bool. Posts Format.Intro() once per session (key nil)
--   when Defaults.introLine is on; marks Session().introDone only when sent.
--
-- Hidden comms: prefix "NeedSense", payload "HELLO <version> <guid>", sent on
-- Channel() when a group session starts (and after a /reload in a group).
-- Each peer's first HELLO in a session gets one HELLO back.
local Announce = {}
ns.Announce = Announce

local PREFIX = "NeedSense"
local LINE_PREFIX = "[NeedSense]"
local CHAT_EVENTS = {
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
}

local peers = {}    -- [guid] = true: said HELLO this session
local replied = {}  -- [guid] = true: answered with our HELLO this session
local seen = {}     -- { { text=, at= }, ... } oldest first
local sessionId = ns.Roster.Session().id -- the session peers/replied belong to
local loadSessionId = sessionId          -- a session already running at load wasn't "joined"
local helloSessionId                      -- the session our HELLO went out in

local function myGuid() return UnitGUID("player") end

-- Peers and replies belong to one session: a new session starts them empty.
local function syncSession()
  local id = ns.Roster.Session().id
  if id ~= sessionId then
    sessionId = id
    peers, replied = {}, {}
  end
end

function Announce.Channel()
  if IsInRaid() then return "RAID" end
  if LE_PARTY_CATEGORY_INSTANCE ~= nil and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
    return "INSTANCE_CHAT"
  end
  if IsInGroup() then return "PARTY" end
  return nil
end

local function registerPrefix()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  end
end

local function sendHello()
  local channel = Announce.Channel()
  local guid = myGuid()
  if not channel or not guid then return end
  local version = tostring(ns.Addon.Version()):gsub("%s", "")
  C_ChatInfo.SendAddonMessage(PREFIX, "HELLO " .. version .. " " .. guid, channel)
end

function Announce.IsAnnouncer()
  syncSession()
  local me = myGuid()
  local members = ns.Roster.Members()
  local leader
  for guid, m in pairs(members) do
    if m.leader then leader = guid end
  end
  if leader and (leader == me or peers[leader]) then return leader == me end
  local lowest = me
  for guid in pairs(peers) do
    if members[guid] and (not lowest or guid < lowest) then lowest = guid end
  end
  return lowest ~= nil and lowest == me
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

local function remember(text)
  local now = GetTime()
  pruneSeen(now)
  seen[#seen + 1] = { text = text, at = now }
end

local function wasSeen(key)
  pruneSeen(GetTime())
  for _, entry in ipairs(seen) do
    if entry.text:find(key, 1, true) then return true end
  end
  return false
end

function Announce.Post(lines, key)
  if not ns.Defaults.announce then return false end
  local channel = Announce.Channel()
  if not channel then return false end
  if not Announce.IsAnnouncer() then return false end
  if key ~= nil and wasSeen(key) then return false end
  if type(lines) ~= "table" or #lines == 0 then return false end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  for _, line in ipairs(lines) do
    send(line, channel)
    remember(line) -- our own lines count as seen, echo or not
  end
  return true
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
  -- a leaver who rejoins says HELLO again and gets a fresh reply; leavers
  -- left in `peers` don't count (IsAnnouncer checks the roster)
  local members = ns.Roster.Members()
  for guid in pairs(replied) do
    if not members[guid] then replied[guid] = nil end
  end
  if not Announce.Channel() or helloSessionId == sessionId then return end
  helloSessionId = sessionId
  registerPrefix()
  sendHello()
  if sessionId ~= loadSessionId then
    -- joined a group: the intro waits for HELLO replies to settle, and only
    -- if we're still in that same group when the timer fires
    local id = sessionId
    C_Timer.After(ns.Defaults.introDelaySec, function()
      if ns.Roster.Session().id == id then Announce.IntroIfNeeded() end
    end)
  end
end

local function onAddonMessage(prefix, text)
  if prefix ~= PREFIX or type(text) ~= "string" then return end
  local guid = text:match("^HELLO %S+ (%S+)$")
  if not guid or guid == myGuid() then return end
  syncSession()
  if not Announce.Channel() or not ns.Roster.Members()[guid] then return end
  peers[guid] = true
  if not replied[guid] then
    replied[guid] = true
    sendHello()
  end
end

local function onGroupChat(text)
  if type(text) == "string" and text:sub(1, #LINE_PREFIX) == LINE_PREFIX then remember(text) end
end

registerPrefix()
ns.Roster.OnChange(onRosterChange)
ns.Addon.On("CHAT_MSG_ADDON", onAddonMessage)
for _, event in ipairs(CHAT_EVENTS) do
  pcall(ns.Addon.On, event, onGroupChat) -- a client may not know every chat event
end
