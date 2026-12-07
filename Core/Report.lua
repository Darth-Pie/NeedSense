local _, ns = ...

-- The Report link's primitives (pure: no game API; reads nothing but this file).
-- The addon builds a data line a player pastes into a GitHub issue form; the
-- maintainer decodes it. Names used by later tasks: REPO, Encode, Check,
-- ItemCode, GearCode, Totals, ParseTotals, DataLine, Decode.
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
--   addon, weights, build, item, slot, token: strings.
--   stats: the Totals text of r.stats (keys of letters, digits, underscores).
--   unread: number.
--   players: the players joined by ";"; each player's fields joined by ",":
--     n (number), class, specId, source (strings), gain, buildGain (numbers),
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
  { "n", num, unnum }, { "class", str, unstr }, { "specId", str, unstr }, { "source", str, unstr },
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
