local _, ns = ...

-- Sharing the loot recap with other NeedSense users (design 6.7, Task 11), over the
-- hidden addon messages Game/Announce.lua sends and receives (prefix "NeedSense").
-- Only clients with announcing on take part: Announce.SendComm sends nothing with
-- it off (P31), and an announce-off client neither asks nor answers, so it keeps
-- only what it saw itself.
--
--   LOOTREQ <version> <guid> <reqId> <run> <count>
--     Sent at most once per group session and instance name. Scheduled by any
--     roster rebuild (joining, a load, and every PLAYER_ENTERING_WORLD, so a
--     joiner invited outside asks when it zones in) or by announcing switched on
--     (Settings.OnChange), when we are inside an instance (IsInInstance, guarded:
--     missing means no request) with announcing on; sent Defaults.introDelaySec
--     later if we are still in that session, inside, at that place, announcing.
--     Otherwise the place is freed for the next trigger. reqId: 6 random hex
--     digits. run: LootLog.Place(), escaped (below). count: the rolls of our
--     newest run of that name (0 when none); a master-loot award is not a roll
--     and is never counted, sent or merged (master-loot design 6.4).
--   LOOT <version> <guid> <reqId> <seq>/<total> <fields>
--     fields = handle;itemID;encounterID;bossName;winnerGuid;choices;age, choices =
--     guid:L:roll:name joined by ",", L = N (Need), G (Greed) or P (Pass), roll
--     empty when none, name the chooser's name without its realm (left out with
--     its ":" when unknown), so a requester whose group no longer holds them
--     still shows it; a choice with no Need/Greed/Pass yet is left out; an empty
--     field is a missing value. age (added after version 1 shipped without it) is
--     the roll's age in whole seconds when the message is built, so the requester
--     can place it in time without the two clocks agreeing; the receiver takes
--     openedAt = time() - age, and ignores an age that is missing, not a whole
--     number or over a day (the roll is then taken as opened on arrival).
--     seq/total numbers the messages that carry ONE
--     roll: 1/1 for a roll that fits one message. Each message stays within 255
--     bytes: a roll whose choices don't fit is split (1/3, 2/3, 3/3), every part
--     repeating the first five fields and ending with the age. A boss name over 60
--     bytes escaped is sent empty. Never gains, marks or advice (design 4).
--
-- Escaping (run, boss and chooser names): "%", ";", ",", "|", control characters,
-- in a chooser's name also ":", and in the LOOTREQ run name also " " are written
-- as "%" and two upper-case hex digits; the receiver turns every "%XX" back. A
-- later version may add fields at the end only: extra tokens after count, extra
-- fields after choices and extra ":"-parts after the name are ignored, and an
-- older sender's choice without a name (guid:L:roll) still parses.
--
-- Who answers: every announce-on client whose newest run has the requested name
-- and more than count rolls. It ranks itself by GUID among Announce.Users() minus
-- the requester (1 = first) and waits Defaults.announceBackupSec x rank; then it
-- answers, unless a LOOT with that reqId was seen meanwhile or the group session
-- changed. It sends its newest run's done records (winner decided or everyone
-- passed; an open one would never complete on the receiver), own and shared,
-- through one client-wide queue: BURST messages at once after a quiet spell, then
-- one a second, across every answer; a send the client refuses is retried next tick.
--
-- Announce's sender check comes first: a LOOTREQ or LOOT reaches these handlers only from
-- the character the roster lists for the GUID it names, so a member can't answer as
-- another, or as a GUID nobody in the group holds (review 03, issue 8).
-- Receiving: only the client that sent reqId merges (pending requests of this
-- group session, dropped by leaving the group, by a LootLog.Clear() since the
-- request went out, or by announcing switched off, which also drops their buffered
-- parts); everyone else only notes the reqId as seen. With announcing off (the live
-- flag) an answer is ignored. Each roll is
-- merged as soon as all its parts have arrived (in any order; a repeated part is
-- ignored), so a lost message costs only its own roll: LootLog.Merge(run, { record })
-- adds it unless the log holds it (shared, done, no gains or marks). Parts of
-- incomplete rolls wait per reqId, sender and handle, at most MAX_OPEN_ROLLS at a
-- time (parts of a further roll are dropped until one completes); they go with the
-- request (a Clear) or the session.
-- Received boss and chooser names lose every "|" and control character and are cut to
-- LootChat.BOSS_BYTES / NAME_BYTES (LootChat.Clean; final review 5), so a peer's text
-- carries no escape code into our UI or our Post lines.
-- A choice's name is the one sent (else our roster's), its class our roster's
-- (none for a player no longer in the group). itemLink: GetItemInfo(itemID)'s
-- second return (C_Item's, else the global, existence-checked) when the client
-- has the item cached, else the plain string "item:<id>".
local LootShare = {}
ns.LootShare = LootShare

local BURST = 4              -- LOOT sends at once after a quiet spell, then 1 a second (design 6.7: at most 4
                             -- per second; the client's per-prefix throttle is about 10 then 1/s, shared with HELLO/HERE)
local MAX_COMM = 255         -- bytes in one addon message
local SEQ_RESERVE = 9        -- bytes kept for "<seq>/<total>" ("9999/9999")
local MAX_BOSS_BYTES = 60    -- an escaped boss name longer than this is sent empty
local MAX_PARTS = 20         -- a roll announcing more messages is ignored (40 choices take ~6)
local MAX_OPEN_ROLLS = 20    -- incomplete rolls held at once
local MAX_SEEN = 200         -- reqIds remembered per session
local MAX_AGE_SEC = 86400    -- a received roll age over a day is ignored
local MAX_SENT_AGE = 99999   -- a sent roll age is capped here: five digits
local AGE_RESERVE = 6        -- bytes kept in each LOOT message for ";" and the age
local MAX_TRIES = 10         -- refused sends in a row before a LOOT message is given up
local LETTER = { need = "N", greed = "G", pass = "P" }
local CHOICE = { N = "need", G = "greed", P = "pass" }

local sessionId              -- the roster session the tables below belong to
local requested = {}         -- [instance name] = a waiting token | "sent": our LOOTREQ this session
local pending = {}           -- [reqId] = { run, clears }: our own requests this session
local seen, seenCount = {}, 0 -- [reqId] = true: a LOOT for it was seen
local parts, openRolls = {}, 0 -- [reqId .. " " .. sender .. " " .. handle] =
                             --   { reqId, total, got, bodies = { [seq] = fields } }

local function sync()
  local id = ns.Roster.Session().id
  if id ~= sessionId then
    sessionId = id
    requested, pending, seen, seenCount, parts, openRolls = {}, {}, {}, 0, {}, 0
  end
end

local function hex(c) return string.format("%%%02X", c:byte()) end
local function escape(s) return (s:gsub("[%%;,|%c]", hex)) end
local function escapeRun(s) return (s:gsub("[%%;,|%c ]", hex)) end
local function escapeName(s) return (s:gsub("[%%;,|:%c]", hex)) end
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

-- The rolls of `run` a request counts and an answer may carry: never a master-loot award (master-loot design 6.4).
local function rollCount(run)
  local n = 0
  for _, r in ipairs(run.rolls) do
    if not r.master then n = n + 1 end
  end
  return n
end

local function sendRequest(run)
  local own = newestRunNamed(run)
  local reqId = string.format("%06x", math.random(0, 0xFFFFFF))
  local tail = reqId .. " " .. escapeRun(run) .. " " .. (own and rollCount(own) or 0)
  if ns.Announce.SendComm("LOOTREQ", tail) then
    pending[reqId] = { run = run, clears = ns.LootLog.Clears() }
    return true
  end
  return false
end

-- Schedules this session's request for the instance we are in, unless one is already
-- waiting or went out for it. When the delay ends we must still be in the same
-- session, inside, at the same place, with announcing on; otherwise the place is
-- freed so the next zone-in (or the setting turned on) schedules it again. While the
-- loot log's load check is undecided (right after a login) it waits a second at a
-- time: the log would drop the answers, and the count would not be known.
local function maybeRequest()
  sync()
  if not ns.Defaults.announce or not ns.Announce.Channel() or not inInstance() then return end
  local place = ns.LootLog.Place()
  if requested[place] then return end
  local waiting = {}
  requested[place] = waiting
  local function due()
    sync()
    if requested[place] ~= waiting then return end -- a new session, or announcing went off meanwhile
    local still = ns.Defaults.announce and inInstance() and ns.LootLog.Place() == place
    if still and not ns.LootLog.Ready() then
      C_Timer.After(1, due)
      return
    end
    local sent = still and sendRequest(place)
    requested[place] = sent and "sent" or nil
  end
  C_Timer.After(ns.Defaults.introDelaySec, due)
end

-- Every rebuild: joining, a load, and every PLAYER_ENTERING_WORLD (a zone-in) rebuild the roster.
ns.Roster.OnChange(maybeRequest)

-- Announcing on asks now; off drops our requests and what they buffered (design 6.7: an
-- announce-off client keeps only what it saw itself).
ns.Settings.OnChange(function(key, value)
  if key ~= "announce" then return end
  sync()
  if value then
    maybeRequest()
  else
    pending, parts, openRolls, requested = {}, {}, 0, {}
  end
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
    -- the name without its realm: the roster joins them with a space, chat lines with "-"
    local name = type(c.name) == "string" and ns.Addon.Readable(c.name) and c.name:match("^[^%s%-]+")
    if name then out[i] = out[i] .. ":" .. escapeName(name) end
  end
  return out
end

-- The 7th field, ";" and the roll's age in whole seconds at sending: a relative time,
-- since two players' clocks needn't agree. Capped at MAX_SENT_AGE so it fits the
-- AGE_RESERVE bytes kept for it (a receiver ignores anything over a day anyway);
-- just ";" when the record holds no opening time.
local function ageField(openedAt)
  if not openedAt or type(time) ~= "function" then return ";" end
  return ";" .. math.min(MAX_SENT_AGE, math.max(0, math.floor(time() - openedAt)))
end

-- The bodies (fields) of the messages answering for `run`, one list per done roll,
-- `room` bytes each at most once ageField is added at sending. Each list carries the
-- roll's openedAt.
local function bodiesFor(run, room)
  local perRoll = {}
  room = room - AGE_RESERVE
  for _, r in ipairs(run.rolls) do
    local bodies = { openedAt = tonumber(r.openedAt) }
    if r.done and not r.master then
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
    if #bodies > 0 then perRoll[#perRoll + 1] = bodies end
  end
  return perRoll
end

-- The one client-wide LOOT queue (final review 6). A token bucket holding at most BURST
-- sends, refilled at one per second: a burst after a quiet spell, then one a second,
-- however many answers are queued. A send the client refuses stays at the head and is
-- tried on the next tick, up to MAX_TRIES in a row; then it is given up, with the rest
-- of its roll's parts (the requester can't merge a roll with a part missing), and the
-- next roll goes. Entries of an older group session are dropped; announcing off drops
-- the whole queue.
local queue = {}             -- { { text, openedAt, roll, session, tries }, ... } in sending order
local tokens, tokensAt = BURST, nil
local ticking = false

local function tick()
  ticking = false
  local now = GetTime()
  if tokensAt then tokens = math.min(BURST, tokens + (now - tokensAt)) end
  tokensAt = now
  if not ns.Defaults.announce then
    queue = {}
    return
  end
  local current = ns.Roster.Session().id
  while queue[1] do
    local head = queue[1]
    if head.session ~= current then
      table.remove(queue, 1)
    elseif tokens < 1 then
      break
    elseif ns.Announce.SendComm("LOOT", head.text .. ageField(head.openedAt)) then
      table.remove(queue, 1)
      tokens = tokens - 1
    else
      head.tries = (head.tries or 0) + 1
      if head.tries < MAX_TRIES then break end
      -- given up: this part and the rest of its roll's parts, which come right after it
      while queue[1] and queue[1].roll == head.roll do table.remove(queue, 1) end
    end
  end
  if queue[1] then
    ticking = true
    C_Timer.After(1, tick)
  end
end

local function enqueue(entries, id)
  for _, e in ipairs(entries) do
    queue[#queue + 1] = { text = e.text, openedAt = e.openedAt, roll = e.roll, session = id }
  end
  if not ticking then tick() end
end

local function answer(reqId, name, id)
  local runs = ns.LootLog.Runs()
  local run = runs[#runs]
  local head = ns.Announce.CommHead("LOOT")
  if not run or run.instance ~= name or not head then return end
  local room = MAX_COMM - #head - #reqId - SEQ_RESERVE - 3 -- three spaces
  local entries = {}
  for _, bodies in ipairs(bodiesFor(run, room)) do
    for i, body in ipairs(bodies) do
      entries[#entries + 1] = { -- roll: the parts' own list, a key no other roll shares
        text = reqId .. " " .. i .. "/" .. #bodies .. " " .. body, openedAt = bodies.openedAt, roll = bodies,
      }
    end
  end
  enqueue(entries, id)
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
  if not run or run.instance ~= name or rollCount(run) <= tonumber(count) then return end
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

-- The record one roll's parts describe (bodies[1..n], split by ";" already): the
-- first part's head fields, every part's choices.
local function recordOf(handle, bodies)
  local members = ns.Roster.Members()
  local C = ns.LootChat
  local f = bodies[1]
  local itemId = tonumber(f[2])
  local boss = f[4] and C.Clean(unescape(f[4]), C.BOSS_BYTES) or ""
  local rec = {
    handle = handle, itemLink = itemId and linkFor(itemId) or nil, encounterID = tonumber(f[3]),
    bossName = boss ~= "" and boss or nil, winner = f[5] ~= "" and f[5] or nil, choices = {},
  }
  -- the 7th field, the roll's age when sent: a whole number of seconds up to a day, or
  -- ignored (an older sender sends none), and Merge then takes the roll as opened now
  local age = f[7] and f[7]:match("^%d+$") and tonumber(f[7])
  if age and age <= MAX_AGE_SEC and type(time) == "function" then rec.openedAt = time() - age end
  for _, part in ipairs(bodies) do
    for _, entry in ipairs(split(part[6] or "", ",")) do
      local guid, letter, roll, name = entry:match("^([^:]+):(%a?):(%d*):?([^:]*)")
      if guid and not rec.choices[guid] then
        local m = members[guid]
        name = C.Clean(unescape(name or ""), C.NAME_BYTES)
        if name == "" then name = m and m.name end
        rec.choices[guid] = { name = name, class = m and m.class, choice = CHOICE[letter], roll = tonumber(roll) }
      end
    end
  end
  return rec
end

-- Drops the incomplete rolls waiting for `reqId`.
local function dropParts(reqId)
  for key, buffer in pairs(parts) do
    if buffer.reqId == reqId then
      parts[key] = nil
      openRolls = openRolls - 1
    end
  end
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
  if not ns.Defaults.announce then return end -- an announce-off client keeps only what it saw itself
  if req.clears ~= ns.LootLog.Clears() then -- the user cleared the recap since asking
    pending[reqId] = nil
    dropParts(reqId)
    return
  end
  seq, total = tonumber(seq), tonumber(total)
  if seq < 1 or seq > total or total > MAX_PARTS then return end
  local f = split(fields, ";")
  local handle = tonumber(f[1])
  if not handle then return end
  if total == 1 then
    ns.LootLog.Merge(req.run, { recordOf(handle, { f }) })
    return
  end
  local key = reqId .. " " .. guid .. " " .. handle
  local buffer = parts[key]
  if not buffer then
    if openRolls >= MAX_OPEN_ROLLS then return end
    buffer = { reqId = reqId, total = total, got = 0, bodies = {} }
    parts[key] = buffer
    openRolls = openRolls + 1
  end
  if buffer.total ~= total or buffer.bodies[seq] then return end
  buffer.bodies[seq] = f
  buffer.got = buffer.got + 1
  if buffer.got < total then return end
  parts[key] = nil
  openRolls = openRolls - 1
  ns.LootLog.Merge(req.run, { recordOf(handle, buffer.bodies) })
end

ns.Announce.OnComm("LOOTREQ", onRequest)
ns.Announce.OnComm("LOOT", onLoot)
