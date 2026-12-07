local _, ns = ...

-- The reputation store (design 6.3): NeedSenseDB.reputation =
--   { version = 1, players = { [guid] = { name, class, lastSeen, note|nil,
--                                          offenses = { offense, ... } } } }
-- Pure data logic. The functions below are the only writers, and the list is
-- the spec's: Init (load), Record, Refresh, Pardon, AddNote, Clear, Fade, plus
-- the caps that Record, AddNote and Init apply. Entry and ShouldWarn read.
-- Offenses are stored in the order they were recorded; "oldest" always means
-- the smallest `time`, never the position. Nothing here is ever sent anywhere.

local RepStore = {}
ns.RepStore = RepStore

local DAY_SECONDS = 86400
local NOTE_BYTES = 120

local function isNum(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isGuid(v) return type(v) == "string" and v ~= "" end

-- A copy holding data only (numbers, strings, booleans, nested tables).
local function copyData(v)
  if type(v) == "table" then
    local t = {}
    for k, x in pairs(v) do
      local tk = type(k)
      local tx = type(x)
      if (tk == "string" or tk == "number") and tx ~= "function" and tx ~= "userdata" and tx ~= "thread" then
        t[k] = copyData(x)
      end
    end
    return t
  end
  return v
end

local function count(players)
  local n = 0
  for _ in pairs(players) do n = n + 1 end
  return n
end

-- Oldest offenses beyond repMaxOffenses go, by `time` (the first of equals).
local function capOffenses(player)
  local list = player.offenses
  local max = ns.Defaults.repMaxOffenses
  while #list > max do
    local at = 1
    for i = 2, #list do
      if list[i].time < list[at].time then at = i end
    end
    table.remove(list, at)
  end
end

-- Players beyond repMaxPlayers go, oldest lastSeen first (ties by guid, so the
-- result never depends on iteration order). `keep` is never evicted.
local function capPlayers(db, keep)
  local players = db.players
  local max = ns.Defaults.repMaxPlayers
  local n = count(players)
  while n > max do
    local victim, vSeen
    for guid, p in pairs(players) do
      if guid ~= keep then
        if not victim or p.lastSeen < vSeen or (p.lastSeen == vSeen and guid < victim) then
          victim, vSeen = guid, p.lastSeen
        end
      end
    end
    if not victim then return end
    players[victim] = nil
    n = n - 1
  end
end

local function cleanName(name)
  if type(name) ~= "string" then return nil end
  return ns.LootChat.Clean(name, ns.LootChat.NAME_BYTES)
end

-- The offense types the texts can word; "item" marks the ones whose texts name the item (rules 1 and 3).
local TYPES = { BIGGER_UPGRADE = "item", NEED_ON_GREED = "item", TWO_SPECS = true }

-- Keeps the offenses with a numeric time and points, one of the three types and, for rules 1 and 3, a string
-- itemName (final review M4: Format.Warning words the newest one on every roster rebuild); nil otherwise.
local function readOffense(o)
  if type(o) ~= "table" or not isNum(o.time) or not isNum(o.points) then return nil end
  local need = TYPES[o.type]
  if not need or (need == "item" and type(o.itemName) ~= "string") then return nil end
  return copyData(o)
end

local function readPlayer(p)
  if type(p) ~= "table" or not isNum(p.lastSeen) then return nil end
  local out = { name = cleanName(p.name) or "", lastSeen = p.lastSeen, offenses = {} }
  if type(p.class) == "string" then out.class = p.class end
  if type(p.note) == "string" then
    local note = ns.LootChat.Clean(p.note, NOTE_BYTES)
    if note and note ~= "" then out.note = note end
  end
  if type(p.offenses) == "table" then
    for _, o in ipairs(p.offenses) do
      local kept = readOffense(o)
      if kept then out.offenses[#out.offenses + 1] = kept end
    end
  end
  if #out.offenses == 0 and not out.note then return nil end
  capOffenses(out)
  return out
end

-- The saved value from the previous session (anything, even nothing) ->
-- a valid store. Keeps well-formed players, drops malformed ones and fields.
function RepStore.Init(saved)
  local db = { version = 1, players = {} }
  if type(saved) == "table" and type(saved.players) == "table" then
    for guid, p in pairs(saved.players) do
      if isGuid(guid) then
        local kept = readPlayer(p)
        if kept then db.players[guid] = kept end
      end
    end
    capPlayers(db, nil)
  end
  return db
end

local function touch(player, name, class, now)
  local clean = cleanName(name)
  if clean and clean ~= "" then player.name = clean end
  if type(class) == "string" and class ~= "" then player.class = class end
  player.lastSeen = now
end

local function ensure(db, guid)
  local p = db.players[guid]
  if not p then
    p = { name = "", lastSeen = 0, offenses = {} }
    db.players[guid] = p
  end
  return p
end

-- Appends a copy of `offense` with its points (winWeight if won, else
-- lossWeight); creates the player; sets name, class and lastSeen; caps.
function RepStore.Record(db, guid, name, class, offense, now)
  if type(db) ~= "table" or not isGuid(guid) or type(offense) ~= "table" or not isNum(now) then
    return false
  end
  local D = ns.Defaults
  local copy = copyData(offense)
  if not isNum(copy.time) then copy.time = now end
  copy.points = (copy.won == true) and D.winWeight or D.lossWeight
  local p = ensure(db, guid)
  p.offenses[#p.offenses + 1] = copy
  touch(p, name, class, now)
  capOffenses(p)
  capPlayers(db, guid)
  return true
end

-- Name, class and lastSeen for the GUIDs already stored. Never creates a
-- player. `members` maps guid -> { guid, name, class } (Roster.Members()).
function RepStore.Refresh(db, members, now)
  if type(db) ~= "table" or type(members) ~= "table" or not isNum(now) then return end
  for key, m in pairs(members) do
    if type(m) == "table" then
      local guid = isGuid(m.guid) and m.guid or key
      local p = isGuid(guid) and db.players[guid] or nil
      if p then touch(p, m.name, m.class, now) end
    end
  end
end

-- Deletes the offense at stored position `index`, or the whole player when
-- index is nil. A player left with no offense and no note goes too.
function RepStore.Pardon(db, guid, index)
  if type(db) ~= "table" or not isGuid(guid) then return false end
  local p = db.players[guid]
  if not p then return false end
  if index == nil then
    db.players[guid] = nil
    return true
  end
  if type(index) ~= "number" or index < 1 or index > #p.offenses or index % 1 ~= 0 then
    return false
  end
  table.remove(p.offenses, index)
  if #p.offenses == 0 and not p.note then db.players[guid] = nil end
  return true
end

-- Creates or updates a player with a note (cleaned, 1 to 120 bytes); caps.
function RepStore.AddNote(db, guid, name, class, note, now)
  if type(db) ~= "table" or not isGuid(guid) or not isNum(now) then return false end
  local clean = ns.LootChat.Clean(note, NOTE_BYTES)
  if clean then clean = clean:match("^%s*(.-)%s*$") end
  if not clean or clean == "" then return false end
  local p = ensure(db, guid)
  p.note = clean
  touch(p, name, class, now)
  capPlayers(db, guid)
  return true
end

-- Deletes every player. The players table keeps its identity.
function RepStore.Clear(db)
  if type(db) ~= "table" then return end
  db.version = 1
  if type(db.players) ~= "table" then
    db.players = {}
    return
  end
  for guid in pairs(db.players) do db.players[guid] = nil end
end

-- Deletes offenses with now - time >= fadeDays; deletes players left with no
-- offense and no note. A note never fades.
function RepStore.Fade(db, now)
  if type(db) ~= "table" or not isNum(now) then return end
  local window = ns.Defaults.fadeDays * DAY_SECONDS
  for guid, p in pairs(db.players) do
    local kept = {}
    for _, o in ipairs(p.offenses) do
      if now - o.time < window then kept[#kept + 1] = o end
    end
    p.offenses = kept
    if #kept == 0 and not p.note then db.players[guid] = nil end
  end
end

-- A copy for warnings and the window, or nil. offenses: active only, newest
-- first, each with `index` = its stored position (what Pardon takes).
function RepStore.Entry(db, guid, now)
  if type(db) ~= "table" or not isGuid(guid) or not isNum(now) then return nil end
  local p = db.players[guid]
  if not p then return nil end
  local window = ns.Defaults.fadeDays * DAY_SECONDS
  local active, points = {}, 0
  for i, o in ipairs(p.offenses) do
    if now - o.time < window then
      local c = copyData(o)
      c.index = i
      active[#active + 1] = c
      points = points + o.points
    end
  end
  table.sort(active, function(a, b)
    if a.time ~= b.time then return a.time > b.time end
    return a.index > b.index
  end)
  return { name = p.name, class = p.class, lastSeen = p.lastSeen, note = p.note,
    points = points, offenses = active }
end

-- A hand-added note always warns; otherwise active points reach warnPoints.
function RepStore.ShouldWarn(entry)
  if type(entry) ~= "table" then return false end
  if type(entry.note) == "string" and entry.note ~= "" then return true end
  local D = ns.Defaults
  return (entry.points or 0) >= D.warnPoints - D.tolerance
end
