local _, ns = ...

-- The Report link (pure: no game API; reads ns.Defaults and ns.Data at call
-- time). The addon builds a GitHub issue link a player copies into a browser,
-- with a data line the maintainer decodes, and never a player's name or GUID.
-- Names used by later tasks: REPO, Encode, Check, ItemCode, GearCode, Totals,
-- ParseTotals, DataLine, Decode; then (second part of this file) TOKEN_OPEN,
-- TOKEN_CLOSE, Tokenize, NamelessRun, ForRoll, ForProblem, Url, Fit.
--
-- REPO: the repository URL (one constant; the About page reads it).
--
-- Encode(s): percent-encodes the UTF-8 bytes of s. A-Z a-z 0-9 - . _ ~ stay;
--   every other byte becomes %XX (upper-case hex; a space is %20).
--
-- Check(s): the check value. h = 0; for each byte b: h = (h * 131 + b) % 2147483647
--   (arithmetic only, intermediate products stay below 2^53); written in base 36
--   with digits 0-9 a-z ("0" for h = 0).
--
-- ItemCode(link): the part of an item link that decides its stats:
--   <id>, then .e<enchant> and .s<suffix> when non-zero, then .u<unique> when the
--   suffix and the unique field are both non-zero (a random-suffix item's stats
--   scale by a factor carried in that field). Gems and later fields are dropped.
--   nil for a link without a numeric `item:` id.
--
-- GearCode(equipped): `equipped` is the Player snapshot's table, EQUIP slot ->
--   Item (the Item's `link` is read; an item without a link counts as empty).
--   One ItemCode per slot in this fixed order, joined by "_", an empty slot as
--   the empty string (so 17 slots always give 16 underscores):
--     HEAD NECK SHOULDER BACK CHEST WRIST HANDS WAIST LEGS FEET FINGER1 FINGER2
--     TRINKET1 TRINKET2 MAINHAND OFFHAND RANGED
--   (Game/Inspect.lua's slot list, in its order.)
--
-- Totals(equipped): stat sums over every equipped item's `stats`, each rounded
--   half up to one decimal (math.floor(x * 10 + 0.5) / 10). Text form (unreserved
--   characters only): KEY~amount pairs joined by "_", keys sorted, an amount
--   written with its ".0" dropped ("12.3", "5", "-3"); "" for no stats.
--   Keys hold only letters, digits and underscores. ParseTotals(s) reads the text
--   back to { [key] = number } (nil for text that is not in this form).
--
-- DataLine(r) / Decode(line). The line is
--   NSR1!addon!weights!build!item!slot!stats!unread!token!players!check
-- "!" separates the line's fields; check is Check() of everything before the
-- last "!" (so of "NSR1" through the players field). Field values:
--   addon, weights, build, item, slot, token: strings (item is the roll's ItemCode,
--     id[.eN][.sN][.uN]).
--   stats: the Totals text of r.stats (keys of letters, digits, underscores).
--   unread: number.
--   players: the players joined by ";"; each player's fields joined by ",":
--     n (number), class (string), level (number, the player's level), specId, source
--     (strings), gain, buildGain (numbers),
--     canUse, emptySlot (booleans), choice (string), roll (number), won,
--     inspected, stale (booleans), gear, totals (strings: GearCode and Totals text).
-- Every string value is Encode()d, so "!", ";" and "," never occur inside a
-- field; ordinary values (class names, codes, numbers) are already unreserved
-- and cost nothing. The three separators are the only reserved characters in a
-- line, which stays near its raw length once the whole line is encoded again
-- for a URL (each of them then costs 3 characters).
-- Numbers: rounded half up to ONE decimal and written without a trailing ".0";
--   a report must hold values at that precision to survive a round trip.
-- Booleans: "1" true, "0" false. A nil field is empty; an empty string reads
--   back as nil, so a string field holds a non-empty string or nil.
-- Decode returns the table (numbers as Lua numbers, booleans as booleans, absent
-- fields nil, an empty stats field as {}), or nil plus "format" (not an NSR1
-- line of this shape) or "check" (the check value does not match the text).
local Report = {}
ns.Report = Report

Report.REPO = "https://github.com/Darth-Pie/NeedSense"

local SLOTS = {
  "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET",
  "FINGER1", "FINGER2", "TRINKET1", "TRINKET2", "MAINHAND", "OFFHAND", "RANGED",
}

local HASH_BASE, HASH_MOD = 131, 2147483647

function Report.Encode(s)
  return (tostring(s):gsub("[^A-Za-z0-9%-%._~]", function(c)
    return string.format("%%%02X", c:byte())
  end))
end

local function unencode(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function Report.Check(s)
  local h = 0
  for i = 1, #s do
    h = (h * HASH_BASE + s:byte(i)) % HASH_MOD
  end
  if h == 0 then return "0" end
  local digits, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
  while h > 0 do
    local d = h % 36
    out = digits:sub(d + 1, d + 1) .. out
    h = (h - d) / 36
  end
  return out
end

-- Splits s at every plain `sep`, keeping empty parts ("" gives { "" }).
local function split(s, sep)
  local parts, from = {}, 1
  while true do
    local at = s:find(sep, from, true)
    if not at then
      parts[#parts + 1] = s:sub(from)
      return parts
    end
    parts[#parts + 1] = s:sub(from, at - 1)
    from = at + #sep
  end
end

function Report.ItemCode(link)
  if type(link) ~= "string" then return nil end
  local body = link:match("item:([^|]*)")
  if not body then return nil end
  local f = split(body, ":")
  local id = f[1] and f[1]:match("^%d+$")
  if not id then return nil end
  local enchant, suffix, unique = tonumber(f[2]) or 0, tonumber(f[7]) or 0, tonumber(f[8]) or 0
  local code = id
  if enchant ~= 0 then code = code .. ".e" .. f[2] end
  if suffix ~= 0 then code = code .. ".s" .. f[7] end
  if suffix ~= 0 and unique ~= 0 then code = code .. ".u" .. f[8] end
  return code
end

function Report.GearCode(equipped)
  local codes = {}
  for i, slot in ipairs(SLOTS) do
    local item = equipped and equipped[slot]
    codes[i] = item and Report.ItemCode(item.link) or ""
  end
  return table.concat(codes, "_")
end

-- A number at the data line's precision: one decimal, half up, no ".0".
local function round1(x)
  return math.floor(x * 10 + 0.5) / 10
end

local function numText(x)
  return (string.format("%.1f", round1(x)):gsub("%.0$", ""))
end

local function mapText(map)
  local keys = {}
  for k in pairs(map or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for i, k in ipairs(keys) do parts[i] = k .. "~" .. numText(map[k]) end
  return table.concat(parts, "_")
end

function Report.Totals(equipped)
  local sums = {}
  for _, slot in ipairs(SLOTS) do
    local item = equipped and equipped[slot]
    for k, v in pairs(item and item.stats or {}) do sums[k] = (sums[k] or 0) + v end
  end
  return mapText(sums)
end

function Report.ParseTotals(s)
  local out = {}
  local rest = s
  while rest ~= "" do
    local key, amount, tail = rest:match("^([%w_]+)~(%-?%d+%.?%d*)(.*)$")
    if not key then return nil end
    out[key] = tonumber(amount)
    if tail == "" then break end
    if tail:sub(1, 1) ~= "_" then return nil end
    rest = tail:sub(2)
    if rest == "" then return nil end
  end
  return out
end

-- Field codecs: encode to text, decode back (nil for an empty field).
local function str(v) return v == nil and "" or Report.Encode(v) end
local function num(v) return v == nil and "" or numText(v) end
local function bool(v) if v == nil then return "" end return v and "1" or "0" end
local function unstr(f) if f == "" then return nil end return unencode(f) end
local function unnum(f) return tonumber(f) end
local function unbool(f) if f == "1" then return true elseif f == "0" then return false end return nil end

local PLAYER = {
  { "n", num, unnum }, { "class", str, unstr }, { "level", num, unnum },
  { "specId", str, unstr }, { "source", str, unstr },
  { "gain", num, unnum }, { "buildGain", num, unnum }, { "canUse", bool, unbool },
  { "emptySlot", bool, unbool }, { "choice", str, unstr }, { "roll", num, unnum },
  { "won", bool, unbool }, { "inspected", bool, unbool }, { "stale", bool, unbool },
  { "gear", str, unstr }, { "totals", str, unstr },
}

local TOP = { "addon", "weights", "build", "item", "slot" } -- string fields before stats

function Report.DataLine(r)
  local players = {}
  for i, p in ipairs(r.players or {}) do
    local fields = {}
    for j, def in ipairs(PLAYER) do fields[j] = def[2](p[def[1]]) end
    players[i] = table.concat(fields, ",")
  end
  local fields = { "NSR1" }
  for _, k in ipairs(TOP) do fields[#fields + 1] = str(r[k]) end
  fields[#fields + 1] = mapText(r.stats)
  fields[#fields + 1] = num(r.unread)
  fields[#fields + 1] = str(r.token)
  fields[#fields + 1] = table.concat(players, ";")
  local body = table.concat(fields, "!")
  return body .. "!" .. Report.Check(body)
end

function Report.Decode(line)
  if type(line) ~= "string" then return nil, "format" end
  local body, check = line:match("^(NSR1!.*)!([^!]*)$")
  if not body then return nil, "format" end
  if Report.Check(body) ~= check then return nil, "check" end
  local f = split(body, "!")
  if #f ~= 10 then return nil, "format" end
  local r = {}
  for i, k in ipairs(TOP) do r[k] = unstr(f[i + 1]) end
  r.stats = Report.ParseTotals(f[7])
  if not r.stats then return nil, "format" end
  r.unread = unnum(f[8])
  r.token = unstr(f[9])
  r.players = {}
  if f[10] ~= "" then
    for i, text in ipairs(split(f[10], ";")) do
      local pf = split(text, ",")
      if #pf ~= #PLAYER then return nil, "format" end
      local p = {}
      for j, def in ipairs(PLAYER) do p[def[1]] = def[3](pf[j]) end
      r.players[i] = p
    end
  end
  return r
end

-- ===== Nameless runs, reports, the length budget and the URL =====
--
-- TOKEN_OPEN .. guid .. TOKEN_CLOSE stands for a player in a record's
-- saidNameless (the advice text built by Format.Verdict with Tokenize's hook).
--
-- Tokenize(players) -> nameOf, the hook for Format.Verdict(v, data, nameOf):
--   a player table gives its GUID's token; a name string that is exactly the
--   name of one player in `players` (the roll's snapshot) gives that player's
--   token; any other string (no such player, or two players share the name)
--   gives "a player". Finished text is never searched for names.
--
-- NamelessRun(run) -> past. Reads only what is listed here, so a name or GUID
-- in any other field of the run or its records (choices' names, gains' names,
-- said, marks, members) cannot reach it:
--   past = { instance, startedAt, token, gear = { entry, ... }, rolls = { roll,
--   ... } }, the run's rolls index for index (open, shared and all-passed ones
--   included), each roll = { item (the record's itemLink), bop (the record's
--   bop, a boolean, or nil), read = { slot, stats, unread, unscored } or nil,
--   said, shared, done, rolling (= not done), players, master (true for a
--   master-loot award, else absent; the record's looter is never read) }.
--   Players are numbered
--   per run by first appearance across its rolls; in a roll: the gains rows in
--   order, then players found only in choices (by GUID), then the winner if
--   not listed yet. Each player is { n,
--   class, specId, source, gain, buildGain, canUse, emptySlot (from the gains
--   row), choice, roll (from choices), won, gearAt }; a player only in choices
--   has class, choice and roll; one only the winner has won. source is the
--   row's, or "guess" for a row saved before it existed whose spec was guessed.
--   gearAt is the index in past.gear of the gear the roll saw (from
--   run.gear[guid][record.gearAt[guid]]), nil when none was kept. An entry is
--   { gear, totals, inspected, stale, level } (the run's code, totals,
--   inspected, stale and level; level is nil for an entry saved before levels
--   were kept), and past.gear holds each distinct entry once, however many
--   rolls or players point at it (spec 1's storage rule, applied to the copy).
--   ForRoll and Fit read a player with its entry's fields (gear, totals,
--   inspected, stale, level) in place of gearAt; a copy saved before entries
--   were kept once has those fields on each player and no past.gear, and reads
--   the same way.
--   said is saidNameless with each item link written as its bracketed name
--   ("[Name]", no "|" escape code of any kind left) and each token made
--   "Player N" (a GUID with no number yet gets the next one); if a lone
--   separator byte is left (a token cut short), the text ends at it with
--   "..."; nil without saidNameless. Every later cut (the Loot page's, Fit's
--   length budget) is made on this text.
--
-- ForRoll(past, i, context, reason) -> { title, fields = { reason, details,
--   version } } for roll i (nil when there is none). context = { addon,
--   weights, build, locale, settings = { announce, reputation, minimap } }.
--   title: "Graded wrong: <item name> (<item id>)". details, one item per line:
--   "NeedSense said: ..." (or "no advice recorded"); one line per player, best
--   gain first (an empty slot counts as best, no gain as last), e.g.
--   "Player 3: Warrior, Arms (guessed), +3.1%, can use, Need 87, won", with
--   "gear not current" / "not inspected"; "+N players not included" and
--   "gear not included for N players" when Fit trimmed; the item as read
--   ("Item as read: CHEST; SPELL_DAMAGE 12, STA 9; 2 lines not scored");
--   "Master loot (no roll)" for a master-loot award; "no snapshot" for a shared
--   record; for any other roll, "still rolling" when open, else "no winner
--   (everyone passed)" when no one won; "gear not recorded" for an unshared
--   record without gear (saved before this change); then the data line (item:
--   ItemCode of the link; addon, weights, build from context; slot, stats,
--   unread from read; the run's token; the players listed, best gain first).
-- ForProblem(context, reason) -> { title = "Problem report", fields }: details
--   "Settings: posting on|off, reputation tracking on|off, minimap button
--   shown|hidden".
-- Url(template, title, fields) -> REPO .. "/issues/new?template=" .. template ..
--   "&title=" .. title, then reason, details and version, each Encode()d.
--   Never `labels=` (GitHub answers 404 to users who may not label).
-- Fit(past, i, context, reason) -> url, left (nil when there is no roll i):
--   ForRoll's URL for the graded-wrong form, trimmed to at most
--   Defaults.reportUrlMax characters by measuring the real URL after each
--   step. The kept players are the winner and the top
--   Defaults.reportTopPlayers by gain; the safe ones are the winner and the
--   top gainer. One player at a time, lowest gain first, it
--   leaves out: (1) the gear (and totals) of players who cannot use the item,
--   not the safe ones; (2) the gear of players outside the kept ones; (3)
--   those players' lines; (4) the gear of kept players, not the safe ones;
--   (5) the lines of kept players, not the safe ones. left counts the players
--   left out. Steps 4 and 5 are only reached when the text outside the players
--   (reason, said, item) is very long.
--   Precondition: reason is already cut to Defaults.reportReasonMax characters
--   (the report box cuts it). Fit never shortens the reason, said or item, so
--   the budget holds only for a reason within that limit; past it, the URL can
--   stay over reportUrlMax once every step is taken.
local GRADED = "graded-wrong.yml"
local SOMEONE = "a player"
local SEP = string.char(31)

Report.TOKEN_OPEN = SEP .. "P"
Report.TOKEN_CLOSE = SEP

local TOKEN = SEP .. "P([^" .. SEP .. "]*)" .. SEP

local function tokenOf(guid)
  return Report.TOKEN_OPEN .. tostring(guid) .. Report.TOKEN_CLOSE
end

function Report.Tokenize(players)
  local byName = {} -- name -> GUID, or false when two players share the name
  for _, p in ipairs(players or {}) do
    if type(p) == "table" and type(p.name) == "string" and p.guid ~= nil then
      local seen = byName[p.name]
      if seen == nil then
        byName[p.name] = p.guid
      elseif seen ~= p.guid then
        byName[p.name] = false
      end
    end
  end
  return function(x)
    if type(x) == "table" then
      if x.guid ~= nil then return tokenOf(x.guid) end
      return SOMEONE
    end
    local guid = byName[x]
    if guid then return tokenOf(guid) end
    return SOMEONE
  end
end

-- Value filters: only these types are carried, anything else reads as nil.
local function text(v)
  if type(v) == "string" and v ~= "" then return v end
end

local function finite(v)
  if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then return v end
end

local function flag(v)
  if type(v) == "boolean" then return v end
end

local function namelessRead(read)
  if type(read) ~= "table" then return nil end
  local stats = {}
  if type(read.stats) == "table" then
    for k, v in pairs(read.stats) do
      if type(k) == "string" and k:match("^[%w_]+$") and finite(v) then stats[k] = v end
    end
  end
  return { slot = text(read.slot), stats = stats, unread = finite(read.unread), unscored = flag(read.unscored) }
end

-- s with each link written as its bracketed name ("|cff..|Hitem:..|h[Name]|h|r" -> "[Name]", a named colour
-- "|cnIQ4:" too) and any "|" left over removed, so no escape code of any kind remains.
local function plainLinks(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|r", "")
  return (s:gsub("|", ""))
end

local function namelessSaid(s, numberOf)
  if type(s) ~= "string" then return nil end
  local out = plainLinks(s):gsub(TOKEN, function(guid) return "Player " .. numberOf(guid) end)
  local stray = out:find(SEP, 1, true)
  if stray then out = out:sub(1, stray - 1) .. "..." end
  return out
end

-- The fields a gear entry gives the player it is resolved for (see playersOf).
local GEAR_FIELDS = { "gear", "totals", "inspected", "stale", "level" }

-- gearIndex(g) -> the index in `list` of the nameless entry for run.gear's entry g, adding it when no entry with
-- the same content is there yet (so a player whose gear changes and changes back keeps two entries, not three).
local function gearIndexer(list)
  local byKey = {}
  return function(g)
    local e = { gear = text(g.code), totals = text(g.totals), inspected = flag(g.inspected), stale = flag(g.stale),
      level = finite(g.level) }
    local parts = {}
    for i, k in ipairs(GEAR_FIELDS) do
      local v = e[k]
      parts[i] = type(v) == "string" and Report.Encode(v) or tostring(v)
    end
    local key = table.concat(parts, "!")
    if not byKey[key] then
      list[#list + 1] = e
      byKey[key] = #list
    end
    return byKey[key]
  end
end

local function namelessPlayers(run, record, numberOf, gearIndex)
  local choices = type(record.choices) == "table" and record.choices or {}
  local gear = type(run.gear) == "table" and run.gear or {}
  local gearAt = type(record.gearAt) == "table" and record.gearAt or {}
  local players, listed = {}, {}
  local function add(guid, row)
    listed[guid] = true
    local c = type(choices[guid]) == "table" and choices[guid] or {}
    local sets = gear[guid]
    local g = type(sets) == "table" and sets[gearAt[guid]] or nil
    local p = { n = numberOf(guid), choice = text(c.choice), roll = finite(c.roll), won = record.winner == guid }
    if row then
      p.class = text(row.class)
      p.specId = row.specId ~= nil and tostring(row.specId) or nil
      p.source = text(row.source) or (row.guess == true and "guess" or nil)
      p.gain, p.buildGain = finite(row.gainPct), finite(row.buildGainPct)
      p.canUse, p.emptySlot = flag(row.canUse), flag(row.emptySlot)
    else
      p.class = text(c.class)
    end
    if type(g) == "table" then p.gearAt = gearIndex(g) end
    players[#players + 1] = p
  end
  for _, row in ipairs(type(record.gains) == "table" and record.gains or {}) do
    if type(row) == "table" and row.guid ~= nil and not listed[row.guid] then add(row.guid, row) end
  end
  local rest = {}
  for guid, c in pairs(choices) do
    if type(c) == "table" and not listed[guid] then rest[#rest + 1] = guid end
  end
  table.sort(rest, function(a, b) return tostring(a) < tostring(b) end)
  for _, guid in ipairs(rest) do add(guid, nil) end
  if record.winner ~= nil and not listed[record.winner] then add(record.winner, nil) end
  return players
end

function Report.NamelessRun(run)
  local numbers, count = {}, 0
  local function numberOf(guid)
    if numbers[guid] == nil then
      count = count + 1
      numbers[guid] = count
    end
    return numbers[guid]
  end
  local rolls, gear = {}, {}
  local gearIndex = gearIndexer(gear)
  for i, record in ipairs(type(run.rolls) == "table" and run.rolls or {}) do
    if type(record) ~= "table" then record = {} end
    local players = namelessPlayers(run, record, numberOf, gearIndex) -- numbers first, then the said tokens
    local said = namelessSaid(record.saidNameless, numberOf)
    rolls[i] = {
      item = text(record.itemLink), bop = flag(record.bop), read = namelessRead(record.read), said = said,
      shared = record.shared == true, done = record.done == true, rolling = record.done ~= true,
      players = players, master = record.master == true or nil,
    }
  end
  return { instance = text(run.instance), startedAt = finite(run.startedAt), token = text(run.token), gear = gear,
    rolls = rolls }
end

-- A roll's players as a report reads them: each gear pointer replaced by its entry's fields. A copy saved before
-- entries were kept once carries those fields on each player already, and its players pass through unchanged.
local function playersOf(past, roll)
  local gear = type(past.gear) == "table" and past.gear or {}
  local out = {}
  for i, p in ipairs(type(roll.players) == "table" and roll.players or {}) do
    local e = type(p) == "table" and p.gearAt ~= nil and gear[p.gearAt] or nil
    if type(e) == "table" then
      local q = {}
      for k, v in pairs(p) do q[k] = v end
      q.gearAt = nil
      for _, k in ipairs(GEAR_FIELDS) do q[k] = e[k] end
      out[i] = q
    else
      out[i] = p
    end
  end
  return out
end

local function versionText(context)
  return "NeedSense " .. tostring(context.addon or "unknown") .. "; weights " .. tostring(context.weights or "unknown")
    .. "; client " .. tostring(context.build or "unknown") .. "; " .. tostring(context.locale or "unknown")
end

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

-- A name from ns.Data (read at call time), or the key itself.
local function dataName(kind, key)
  local t = ns.Data and ns.Data[kind]
  local entry = t and t[key]
  return type(entry) == "table" and entry.name or key
end

local function signedPct(x)
  return (x >= 0 and "+" or "") .. numText(x) .. "%"
end

local function playerLine(p)
  local head = "Player " .. p.n .. ": " .. (p.class and dataName("Classes", p.class) or "class unknown")
  if p.specId then
    head = head .. ", " .. dataName("Specs", p.specId)
    if p.source == "guess" then head = head .. " (guessed)" end
  end
  local parts = { head }
  if p.emptySlot then
    parts[#parts + 1] = "fills an empty slot"
  elseif p.gain then
    parts[#parts + 1] = signedPct(p.gain)
  end
  if p.canUse == true then
    parts[#parts + 1] = "can use"
  elseif p.canUse == false then
    parts[#parts + 1] = "cannot use"
  end
  if p.choice then
    parts[#parts + 1] = p.choice:sub(1, 1):upper() .. p.choice:sub(2) .. (p.roll and " " .. numText(p.roll) or "")
  end
  if p.won then parts[#parts + 1] = "won" end
  if p.stale then parts[#parts + 1] = "gear not current" end
  if p.inspected == false then parts[#parts + 1] = "not inspected" end
  return table.concat(parts, ", ")
end

local function readText(read)
  if not read then return "Item as read: not recorded" end
  local keys, stats = {}, {}
  for k in pairs(read.stats or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for i, k in ipairs(keys) do stats[i] = k .. " " .. numText(read.stats[k]) end
  local parts = { read.slot or "slot unknown", #stats > 0 and table.concat(stats, ", ") or "no stats" }
  if read.unread and read.unread > 0 then parts[#parts + 1] = plural(read.unread, "line") .. " not scored" end
  if read.unscored then parts[#parts + 1] = "has an effect not scored" end
  return "Item as read: " .. table.concat(parts, "; ")
end

-- Best gain first: an empty slot first, no gain last, ties by number.
local function bestFirst(players)
  local function rank(p)
    if p.emptySlot then return math.huge end
    return p.gain or -math.huge
  end
  local list = {}
  for i, p in ipairs(players or {}) do list[i] = p end
  table.sort(list, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra > rb end
    return (a.n or 0) < (b.n or 0)
  end)
  return list
end

local function hasGear(p)
  return p.gear ~= nil or p.totals ~= nil
end

-- The report for one roll, whose players (playersOf) are `players`, leaving out
-- what `plan` says: plan.noGear[p] (that player's gear and totals) and
-- plan.noLine[p] (the whole player).
local function compose(past, roll, players, context, reason, plan)
  local lines = { "NeedSense said: " .. (roll.said or "no advice recorded") }
  local listed, left, gearLeft, won, gearRecorded = {}, 0, 0, false, false
  for _, p in ipairs(bestFirst(players)) do
    won = won or p.won == true
    gearRecorded = gearRecorded or hasGear(p)
    if plan.noLine[p] then
      left = left + 1
    else
      local shown = p
      if plan.noGear[p] and hasGear(p) then
        shown = {}
        for k, v in pairs(p) do shown[k] = v end
        shown.gear, shown.totals = nil, nil
        gearLeft = gearLeft + 1
      end
      lines[#lines + 1] = playerLine(shown)
      listed[#listed + 1] = shown
    end
  end
  if left > 0 then lines[#lines + 1] = "+" .. plural(left, "player") .. " not included" end
  if gearLeft > 0 then lines[#lines + 1] = "gear not included for " .. plural(gearLeft, "player") end
  lines[#lines + 1] = readText(roll.read)
  if roll.master then lines[#lines + 1] = "Master loot (no roll)" end
  if roll.shared then lines[#lines + 1] = "no snapshot (shared by another NeedSense user)" end
  if roll.master then
    -- master-loot design 6.8: no one rolled or passed
  elseif roll.rolling then
    lines[#lines + 1] = "still rolling"
  elseif not won then
    lines[#lines + 1] = "no winner (everyone passed)"
  end
  if not roll.shared and not gearRecorded then lines[#lines + 1] = "gear not recorded" end
  local read = roll.read or {}
  lines[#lines + 1] = Report.DataLine({
    addon = context.addon, weights = context.weights, build = context.build, item = Report.ItemCode(roll.item),
    slot = read.slot, stats = read.stats, unread = read.unread, token = past.token, players = listed,
  })
  local link = type(roll.item) == "string" and roll.item or ""
  local name = link:match("|h%[(.*)%]|h") or link:match("^%[(.*)%]$")
  return {
    title = "Graded wrong: " .. (name or "unknown item") .. " (" .. (link:match("item:(%d+)") or "no item id") .. ")",
    fields = { reason = reason or "", details = table.concat(lines, "\n"), version = versionText(context) },
  }
end

function Report.ForRoll(past, i, context, reason)
  local roll = past and past.rolls and past.rolls[i]
  if not roll then return nil end
  return compose(past, roll, playersOf(past, roll), context or {}, reason, { noGear = {}, noLine = {} })
end

function Report.ForProblem(context, reason)
  context = context or {}
  local s = context.settings or {}
  return {
    title = "Problem report",
    fields = {
      reason = reason or "",
      details = "Settings: posting " .. (s.announce and "on" or "off")
        .. ", reputation tracking " .. (s.reputation and "on" or "off")
        .. ", minimap button " .. (s.minimap and "shown" or "hidden"),
      version = versionText(context),
    },
  }
end

function Report.Url(template, title, fields)
  fields = fields or {}
  return Report.REPO .. "/issues/new?template=" .. Report.Encode(template)
    .. "&title=" .. Report.Encode(title or "")
    .. "&reason=" .. Report.Encode(fields.reason or "")
    .. "&details=" .. Report.Encode(fields.details or "")
    .. "&version=" .. Report.Encode(fields.version or "")
end

function Report.Fit(past, i, context, reason)
  local roll = past and past.rolls and past.rolls[i]
  if not roll then return nil end
  context = context or {}
  local D = ns.Defaults
  local plan, players = { noGear = {}, noLine = {} }, playersOf(past, roll)
  local function url()
    local r = compose(past, roll, players, context, reason, plan)
    return Report.Url(GRADED, r.title, r.fields)
  end
  local u = url()
  local order = bestFirst(players)
  if #u <= D.reportUrlMax or #order == 0 then return u, 0 end

  local kept, safe = {}, { [order[1]] = true }
  for k = 1, math.min(D.reportTopPlayers, #order) do kept[order[k]] = true end
  for _, p in ipairs(order) do
    if p.won then kept[p], safe[p] = true, true end
  end
  local steps = {}
  local function each(kind, test)
    for k = #order, 1, -1 do
      local p = order[k]
      if test(p) then steps[#steps + 1] = { kind, p } end
    end
  end
  each("noGear", function(p) return p.canUse == false and hasGear(p) and not safe[p] end)
  each("noGear", function(p) return not kept[p] and hasGear(p) end)
  each("noLine", function(p) return not kept[p] end)
  each("noGear", function(p) return kept[p] and not safe[p] and hasGear(p) end)
  each("noLine", function(p) return kept[p] and not safe[p] end)

  local left = 0
  for _, s in ipairs(steps) do
    local kind, p = s[1], s[2]
    if not plan[kind][p] then
      plan[kind][p] = true
      if kind == "noLine" then left = left + 1 end
      u = url()
      if #u <= D.reportUrlMax then return u, left end
    end
  end
  return u, left
end
