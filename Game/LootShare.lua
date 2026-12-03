local _, ns = ...

-- Sharing the loot recap with other NeedSense users (design 6.7, Task 11), over the
-- hidden addon messages Game/Announce.lua sends and receives (prefix "NeedSense").
-- Only clients with announcing on take part: Announce.SendComm sends nothing with
-- it off (P31), and an announce-off client neither asks nor answers, so it keeps
-- only what it saw itself.
--
--   LOOTREQ <version> <guid> <reqId> <run> <count>
--     Sent once per group session, Defaults.introDelaySec after the roster event
--     that sent our HELLO (joining, or the first one after a load), when we are
--     inside an instance then (IsInInstance, guarded: missing means no request).
--     reqId: 6 random hex digits. run: LootLog.Place(), escaped (below). count:
--     the rolls of our newest run of that name (0 when none).
--   LOOT <version> <guid> <reqId> <seq>/<total> <fields>
--     fields = handle;itemID;encounterID;bossName;winnerGuid;choices, choices =
--     guid:L:roll joined by ",", L = N (Need), G (Greed) or P (Pass), roll empty
--     when none; a choice with no Need/Greed/Pass yet is left out; an empty
--     field is a missing value. seq/total numbers the answer's messages, all
--     rolls together (a split roll takes several). Each message stays within
--     255 bytes: a roll whose choices don't fit is split, every part repeating
--     the first five fields. A boss name over 60 bytes escaped is sent empty.
--     Never gains, marks or advice (design 4).
--
-- Escaping (run and boss names): "%", ";", ",", "|", control characters and, in
-- the LOOTREQ run name only, " " are written as "%" and two upper-case hex
-- digits; the receiver turns every "%XX" back. A later version may add fields at
-- the end only: extra tokens after count, extra fields after choices and extra
-- ":"-parts after a roll are ignored.
--
-- Who answers: every announce-on client whose newest run has the requested name
-- and more than count rolls. It ranks itself by GUID among Announce.Users() minus
-- the requester (1 = first) and waits Defaults.announceBackupSec x rank; then it
-- answers, unless a LOOT with that reqId was seen meanwhile or the group session
-- changed. It sends its newest run's done records (winner decided or everyone
-- passed; an open one would never complete on the receiver), own and shared, at
-- most SEND_PER_SEC messages per second.
--
-- Receiving: only the client that sent reqId merges (pending requests of this
-- group session, dropped by leaving the group or by a LootLog.Clear() since the
-- request went out); everyone else only notes the reqId as seen. Messages are collected
-- per reqId and sender, and once all `total` have arrived, LootLog.Merge(run,
-- records) adds the rolls it doesn't hold (shared, done, no gains or marks).
-- Choice names and classes come from our roster. itemLink: GetItemInfo(itemID)'s
-- second return (C_Item's, else the global, existence-checked) when the client
-- has the item cached, else the plain string "item:<id>".
local LootShare = {}
ns.LootShare = LootShare

local SEND_PER_SEC = 4
local MAX_COMM = 255         -- bytes in one addon message
local SEQ_RESERVE = 9        -- bytes kept for "<seq>/<total>" ("9999/9999")
local MAX_BOSS_BYTES = 60    -- an escaped boss name longer than this is sent empty
local MAX_PARTS = 2000       -- an answer announcing more messages is ignored
local MAX_SEEN = 200         -- reqIds remembered per session
local LETTER = { need = "N", greed = "G", pass = "P" }
local CHOICE = { N = "need", G = "greed", P = "pass" }

local sessionId              -- the roster session the tables below belong to
local requestedSession       -- the session our LOOTREQ was scheduled in
local pending = {}           -- [reqId] = { run, clears }: our own requests this session
local seen, seenCount = {}, 0 -- [reqId] = true: a LOOT for it was seen
local parts = {}             -- [reqId .. " " .. sender] = { total, got, bodies = { [seq] = fields } }

local function sync()
  local id = ns.Roster.Session().id
  if id ~= sessionId then
    sessionId = id
    pending, seen, seenCount, parts = {}, {}, 0, {}
  end
end

local function hex(c) return string.format("%%%02X", c:byte()) end
local function escape(s) return (s:gsub("[%%;,|%c]", hex)) end
local function escapeRun(s) return (s:gsub("[%%;,|%c ]", hex)) end
local function unescape(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- The fields of "a;b;;c" with empty ones kept: { "a", "b", "", "c" }.
local function split(s, sep)
  local out = {}
  for field in (s .. sep):gmatch("([^" .. sep .. "]*)" .. sep) do out[#out + 1] = field end
  return out
end

local function newestRunNamed(name)
  local runs = ns.LootLog.Runs()
  for i = #runs, 1, -1 do
    if runs[i].instance == name then return runs[i] end
  end
end

local function inInstance()
  if type(IsInInstance) ~= "function" then return false end
  return IsInInstance() and true or false
end

-- The request ----------------------------------------------------------------------------

local function sendRequest()
  local run = ns.LootLog.Place()
  local own = newestRunNamed(run)
  local reqId = string.format("%06x", math.random(0, 0xFFFFFF))
  local tail = reqId .. " " .. escapeRun(run) .. " " .. (own and #own.rolls or 0)
  if ns.Announce.SendComm("LOOTREQ", tail) then
    pending[reqId] = { run = run, clears = ns.LootLog.Clears() }
  end
end

ns.Roster.OnChange(function()
  sync()
  if requestedSession == sessionId or not ns.Defaults.announce or not ns.Announce.Channel() then return end
  local id = sessionId
  requestedSession = id
  C_Timer.After(ns.Defaults.introDelaySec, function()
    sync()
    if sessionId ~= id or not inInstance() then return end
    sendRequest()
  end)
end)

-- Answering ------------------------------------------------------------------------------

local function itemIdOf(link)
  if type(link) ~= "string" or not ns.Addon.Readable(link) then return nil end
  return link:match("item:(%d+)")
end

local function choicesOf(record)
  local guids = {}
  for guid, c in pairs(record.choices or {}) do
    if type(guid) == "string" and type(c) == "table" and LETTER[c.choice] then guids[#guids + 1] = guid end
  end
  table.sort(guids)
  local out = {}
  for i, guid in ipairs(guids) do
    local c = record.choices[guid]
    out[i] = guid .. ":" .. LETTER[c.choice] .. ":" .. (tonumber(c.roll) and tostring(c.roll) or "")
  end
  return out
end

-- The bodies (fields) of the messages answering for `run`, `room` bytes each at most.
local function bodiesFor(run, room)
  local bodies = {}
  for _, r in ipairs(run.rolls) do
    if r.done then
      local enc = tonumber(r.encounterID)
      local boss = enc and type(run.bosses) == "table" and run.bosses[enc]
      boss = type(boss) == "string" and escape(boss) or ""
      if #boss > MAX_BOSS_BYTES then boss = "" end
      local base = table.concat({ tostring(r.handle), itemIdOf(r.itemLink) or "", enc and tostring(enc) or "",
        boss, type(r.winner) == "string" and r.winner or "" }, ";") .. ";"
      if #base < room then
        local chunk = ""
        for _, entry in ipairs(choicesOf(r)) do
          local grown = chunk == "" and entry or (chunk .. "," .. entry)
          if #base + #grown > room and chunk ~= "" then
            bodies[#bodies + 1] = base .. chunk
            grown = entry
          end
          chunk = grown
        end
        bodies[#bodies + 1] = base .. chunk
      end
    end
  end
  return bodies
end

local function sendInBursts(texts, id)
  local i = 1
  local function burst()
    if ns.Roster.Session().id ~= id then return end
    for _ = 1, SEND_PER_SEC do
      if not texts[i] then return end
      ns.Announce.SendComm("LOOT", texts[i])
      i = i + 1
    end
    if texts[i] then C_Timer.After(1, burst) end
  end
  burst()
end

local function answer(reqId, name, id)
  local runs = ns.LootLog.Runs()
  local run = runs[#runs]
  local head = ns.Announce.CommHead("LOOT")
  if not run or run.instance ~= name or not head then return end
  local room = MAX_COMM - #head - #reqId - SEQ_RESERVE - 3 -- three spaces
  local bodies = bodiesFor(run, room)
  local texts = {}
  for i, body in ipairs(bodies) do texts[i] = reqId .. " " .. i .. "/" .. #bodies .. " " .. body end
  sendInBursts(texts, id)
end

-- Our 1-based place among the known users minus the requester.
local function rankWithout(requester)
  local me, rank = UnitGUID("player"), 0
  for _, guid in ipairs(ns.Announce.Users()) do
    if guid ~= requester then
      rank = rank + 1
      if guid == me then return rank end
    end
  end
  return rank + 1
end

local function onRequest(guid, tail)
  sync()
  if not ns.Defaults.announce then return end
  local reqId, name, count = tail:match("^(%x%x%x%x%x%x) (%S+) (%d+)")
  if not reqId then return end
  name = unescape(name)
  local runs = ns.LootLog.Runs()
  local run = runs[#runs]
  if not run or run.instance ~= name or #run.rolls <= tonumber(count) then return end
  local id = sessionId
  C_Timer.After(ns.Defaults.announceBackupSec * rankWithout(guid), function()
    sync()
    if sessionId ~= id or seen[reqId] or not ns.Defaults.announce then return end
    answer(reqId, name, id)
  end)
end

-- Receiving ------------------------------------------------------------------------------

local function linkFor(id)
  local get = type(C_Item) == "table" and C_Item.GetItemInfo or nil
  if type(get) ~= "function" then get = GetItemInfo end
  if type(get) == "function" then
    local ok, _, link = pcall(get, id)
    if ok and type(link) == "string" and link ~= "" and ns.Addon.Readable(link) then return link end
  end
  return "item:" .. id
end

-- The records an answer's bodies describe, in order; parts of one roll joined.
local function recordsOf(bodies)
  local members = ns.Roster.Members()
  local list, byHandle = {}, {}
  for _, body in ipairs(bodies) do
    local f = split(body, ";")
    local handle = tonumber(f[1])
    if handle then
      local rec = byHandle[handle]
      if not rec then
        local itemId = tonumber(f[2])
        local boss = f[4] and unescape(f[4]) or ""
        rec = {
          handle = handle, itemLink = itemId and linkFor(itemId) or nil, encounterID = tonumber(f[3]),
          bossName = boss ~= "" and boss or nil, winner = f[5] ~= "" and f[5] or nil, choices = {},
        }
        byHandle[handle] = rec
        list[#list + 1] = rec
      end
      for _, entry in ipairs(split(f[6] or "", ",")) do
        local guid, letter, roll = entry:match("^([^:]+):(%a?):(%d*)")
        if guid and not rec.choices[guid] then
          local m = members[guid]
          rec.choices[guid] = { name = m and m.name, class = m and m.class, choice = CHOICE[letter],
            roll = tonumber(roll) }
        end
      end
    end
  end
  return list
end

local function onLoot(guid, tail)
  sync()
  local reqId, seq, total, fields = tail:match("^(%x%x%x%x%x%x) (%d+)/(%d+) (.*)$")
  if not reqId then return end
  if not seen[reqId] and seenCount < MAX_SEEN then
    seen[reqId] = true
    seenCount = seenCount + 1
  end
  local req = pending[reqId]
  if not req then return end
  if req.clears ~= ns.LootLog.Clears() then -- the user cleared the recap since asking
    pending[reqId] = nil
    return
  end
  seq, total = tonumber(seq), tonumber(total)
  if seq < 1 or seq > total or total > MAX_PARTS then return end
  local key = reqId .. " " .. guid
  local buffer = parts[key]
  if not buffer then
    buffer = { total = total, got = 0, bodies = {} }
    parts[key] = buffer
  end
  if buffer.total ~= total or buffer.bodies[seq] then return end
  buffer.bodies[seq] = fields
  buffer.got = buffer.got + 1
  if buffer.got < total then return end
  parts[key] = nil
  ns.LootLog.Merge(req.run, recordsOf(buffer.bodies))
end

ns.Announce.OnComm("LOOTREQ", onRequest)
ns.Announce.OnComm("LOOT", onLoot)
