local _, ns = ...

-- Master loot (master-loot design 6.1, 6.2, 6.4): what the group's loot method
-- is, who the master looter is, and which items count.
--
-- State() -> { master = bool, looter = guid|nil, threshold = number|nil }, read
--   fresh on every call (never cached across events, so a group that switches
--   method mid-run is handled award by award).
--   master: C_PartyInfo.GetLootMethod()'s first return (called under pcall; a
--   missing function or an error reads as not master) equals
--   Enum.LootMethod.Masterlooter when that enum exists, else the number 2; or
--   it is the string "master".
--   looter: from the same call, as Classic documents its returns: in a raid
--   (IsInRaid()) the third is the raid index (unit "raid" .. n); in a party the
--   second is 0 for the player ("player"), else the party index ("party" .. n).
--   The GUID is the unit's own when it is readable and a roster member's (the
--   index is live, the roster may lag a change; and the roster lists the player
--   once, as "player", though in a raid the player is a raid unit too), or else
--   that of the Roster.Members() member whose unit is that unit. nil when
--   neither resolves (the roster only holds readable GUIDs), and nil while
--   Roster.Waiting(): the kept roster's units may name someone else (final
--   review I1).
--   threshold: GetLootThreshold() when it is a function returning a number
--   (under pcall), else nil.
-- Counts(item, state) -> bool: an item counts under master loot when the state
--   is master, the item is gear (Rolls.IsGear on its slot), Bind-on-Pickup or
--   not (design 4.1.7), and its quality is a number at or above a numeric
--   threshold. A nil threshold counts nothing: an award could not be told from
--   an ordinary pickup below it.
-- LootWindowOpen() -> bool: true between this client's LOOT_OPENED and
--   LOOT_CLOSED (design 6.4: a self receive line then is the player's own loot).
-- Present(players) -> a new list of `players` without each one whose roster
--   member's unit answers UnitIsConnected(unit) == false (design 4.1.6); every
--   player is kept when UnitIsConnected is missing, and so is one the roster
--   does not hold.
-- Near(players) -> a new list of the `players` whose roster member's unit
--   answers UnitIsVisible(unit) == true: those the master looter may have been
--   able to give the item to, for an award's judgement only (final review I5).
--   Fails closed: none when UnitIsVisible is missing, and not one the roster
--   does not hold.
--
-- Advice (design 6.3). Under master loot NeedSense still says who gains, by two
-- paths. Both read the item, go on only when it Counts and was not advised in the
-- last Defaults.mlAdviceRepeatSec, judge it with Rolls.Judge for Present(the
-- group's snapshot), and post non-empty lines that pass Rolls.WorthPosting; a
-- Bind-on-Equip item's advice only when someone gains (outcome not "none").
--   The looter's own copy: on LOOT_OPENED, when the state is master and the
--     looter is the player, each slot 1..GetNumLootItems() with a link, under
--     pcall, through Announce.PostOwn(lines, link). A send notes the item advised.
--   The others: a group chat line (party, raid, raid warning or instance chat,
--     leader forms too) that is readable, from a readable sender GUID (arg 12)
--     that is the master looter's, and does not start "[NeedSense": its first
--     Defaults.mlLinksPerLine item links, each with its colour wrapper when it
--     has one, through Announce.Post(lines, link, GetTime() +
--     Defaults.announceSeenSec - 1): the election decides who posts, and a
--     backup never posts once the seen-line window has passed (Review Focus 2).
--     The item is noted advised when Post sends, schedules or finds it said,
--     that is when posting is on and there is a group channel.
-- NoteAdvised(itemID): notes the item advised now. The list is emptied when
--   Roster.Session().id changes. LootLog calls it for each award; an
--   Announce.OnSeen line (a known NeedSense user's "[NeedSense]" line) under master loot
--   notes every "item:<id>:" it holds, so the looter's own advice stops the
--   others' link advice past the seen-line window (Review Focus 1).
--
-- Not seen on this client yet: the shape of C_PartyInfo.GetLootMethod's
-- returns under master loot, and whether GetLootThreshold exists. With either
-- unreadable, master loot is not detected, or the looter or threshold is nil
-- (docs/in-game-checklist-master-loot.md confirms each).
local MasterLoot = {}
ns.MasterLoot = MasterLoot

local function isMaster(method)
  if method == "master" then return true end
  local enum = type(Enum) == "table" and type(Enum.LootMethod) == "table" and Enum.LootMethod.Masterlooter or nil
  if enum ~= nil then return method == enum end
  return method == 2
end

local function lootMethod()
  local api = type(C_PartyInfo) == "table" and C_PartyInfo.GetLootMethod
  if type(api) ~= "function" then return nil end
  local ok, method, party, raid = pcall(api)
  if not ok then return nil end
  return method, party, raid
end

local function guidOfUnit(unit)
  if not unit then return nil end
  local members = ns.Roster.Members()
  local guid = UnitGUID(unit)
  if ns.Addon.Readable(guid) and members[guid] then return guid end
  for g, m in pairs(members) do
    if m.unit == unit then return g end
  end
  return nil
end

local function looterUnit(party, raid)
  if IsInRaid() then
    return type(raid) == "number" and raid > 0 and ("raid" .. raid) or nil
  end
  if party == 0 then return "player" end
  return type(party) == "number" and party > 0 and ("party" .. party) or nil
end

local function threshold()
  if type(GetLootThreshold) ~= "function" then return nil end
  local ok, q = pcall(GetLootThreshold)
  if ok and type(q) == "number" then return q end
  return nil
end

function MasterLoot.State()
  local method, party, raid = lootMethod()
  local master = isMaster(method)
  return {
    master = master,
    looter = master and not ns.Roster.Waiting() and guidOfUnit(looterUnit(party, raid)) or nil,
    threshold = threshold(),
  }
end

function MasterLoot.Counts(item, state)
  if not (state and state.master) or type(item) ~= "table" then return false end
  if not ns.Rolls.IsGear(item.slot) then return false end
  return type(state.threshold) == "number" and type(item.quality) == "number" and item.quality >= state.threshold
end

function MasterLoot.Present(players)
  local out = {}
  local members = ns.Roster.Members()
  for _, p in ipairs(players or {}) do
    local m = members[p.guid]
    local offline = m ~= nil and type(UnitIsConnected) == "function" and UnitIsConnected(m.unit) == false
    if not offline then out[#out + 1] = p end
  end
  return out
end

function MasterLoot.Near(players)
  local out = {}
  if type(UnitIsVisible) ~= "function" then return out end
  local members = ns.Roster.Members()
  for _, p in ipairs(players or {}) do
    local m = members[p.guid]
    if m and UnitIsVisible(m.unit) == true then out[#out + 1] = p end
  end
  return out
end

-- Advice --------------------------------------------------------------------------

local function report(err) geterrorhandler()(err) end

local advised = {} -- [itemID] = GetTime() of the advice
local advisedSession = ns.Roster.Session().id

local function syncAdvised()
  local id = ns.Roster.Session().id
  if id ~= advisedSession then
    advisedSession = id
    advised = {}
  end
end

function MasterLoot.NoteAdvised(itemID)
  itemID = tonumber(itemID)
  if not itemID then return end
  syncAdvised()
  advised[itemID] = GetTime()
end

local function isAdvised(itemID)
  syncAdvised()
  local at = advised[itemID]
  return at ~= nil and GetTime() - at < ns.Defaults.mlAdviceRepeatSec
end

-- Reads `link`; when it counts under `state` and was not advised lately, judges it for the members online and hands
-- lines worth saying to post(lines, link) -> bool (true: the item is advised).
local function advise(link, state, post)
  ns.ItemReader.Read(link, function(item)
    if not item or not MasterLoot.Counts(item, state) then return end
    local id = tonumber(link:match("item:(%d+)"))
    if not id or isAdvised(id) then return end
    local players = MasterLoot.Present(ns.Players.Snapshot())
    ns.Rolls.Judge(link, players, function(lines, verdict)
      if type(verdict) ~= "table" or type(lines) ~= "table" or #lines == 0 then return end
      if not ns.Rolls.WorthPosting(verdict, #players) then return end
      if not item.bop and verdict.outcome == "none" then return end -- Bind on Equip: only when someone gains
      if post(lines, link) then MasterLoot.NoteAdvised(id) end
    end)
  end)
end

local function isLooter(state, guid)
  return state.master and state.looter ~= nil and guid == state.looter
end

local windowOpen = false

ns.Addon.On("LOOT_OPENED", function()
  windowOpen = true
  local state = MasterLoot.State()
  if not isLooter(state, UnitGUID("player")) or type(GetLootSlotLink) ~= "function" then return end
  local ok, n = pcall(GetNumLootItems)
  if not ok or type(n) ~= "number" then return end
  for i = 1, n do
    local done, err = pcall(function()
      local link = GetLootSlotLink(i)
      if type(link) == "string" and ns.Addon.Readable(link) then advise(link, state, ns.Announce.PostOwn) end
    end)
    if not done then report(err) end
  end
end)
ns.Addon.On("LOOT_CLOSED", function() windowOpen = false end)

function MasterLoot.LootWindowOpen() return windowOpen end

-- The first `max` item links in `text`, each with its colour wrapper ("|c" and 8 hex digits, or "|cn...:", before
-- it and "|r" after it) when it has one.
local function linksIn(text, max)
  local out, pos = {}, 1
  while #out < max do
    local s, e = text:find("|Hitem:[^|]*|h%[.-%]|h", pos)
    if not s then break end
    local link, before = text:sub(s, e), text:sub(1, s - 1)
    local colour = before:match("(|c%x%x%x%x%x%x%x%x)$") or before:match("(|cn[^|:]*:)$")
    if colour and text:sub(e + 1, e + 2) == "|r" then
      link = colour .. link .. "|r"
      e = e + 2
    end
    out[#out + 1] = link
    pos = e + 1
  end
  return out
end

-- Post for the others' copies: the election decides who posts, and a backup's deadline ends inside the seen-line
-- window. true when posting is on and there is a channel (Post sent, scheduled, or found the item said).
local function postLinked(lines, link)
  local sent = ns.Announce.Post(lines, link, GetTime() + ns.Defaults.announceSeenSec - 1)
  return sent or (ns.Defaults.announce and ns.Announce.Channel() ~= nil) or false
end

local function onGroupChat(text, ...)
  if type(text) ~= "string" or not ns.Addon.Readable(text) then return end
  local sender = select(11, ...) -- the event's 12th argument
  if sender == nil or not ns.Addon.Readable(sender) then return end
  if text:sub(1, 10) == "[NeedSense" then return end
  local state = MasterLoot.State()
  if not isLooter(state, sender) then return end
  for _, link in ipairs(linksIn(text, ns.Defaults.mlLinksPerLine)) do
    local ok, err = pcall(advise, link, state, postLinked)
    if not ok then report(err) end
  end
end

for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }) do
  ns.Addon.On(event, onGroupChat) -- a client may not know every chat event (P47: no raise)
end

ns.Announce.OnSeen(function(text)
  if not MasterLoot.State().master then return end
  for id in text:gmatch("item:(%d+):") do MasterLoot.NoteAdvised(id) end
end)
