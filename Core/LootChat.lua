local _, ns = ...

-- Parses the CHAT_MSG_LOOT lines of a group-loot roll (design 6.3), and the
-- "receives loot" lines a master-loot award prints (kind "receive", from
-- LOOT_ITEM and LOOT_ITEM_SELF; master-loot design 6.4). Pure: the patterns are
-- built once from the client's global strings, and Parse is a function of one
-- line and those patterns.
--
-- Every roll line the client sends is "|HlootHistory:<handle>|h[Loot]|h: <the
-- global string, filled in>". The link is removed (its handle is kept) and the
-- rest is matched against the patterns, in order, anchored at both ends.

local LootChat = {}
ns.LootChat = LootChat

-- name of the global -> kind, self, and the role of each argument in the
-- classic English argument order (a string reordering its arguments says so
-- with %n$s, and the role follows the number). Order matters: the first
-- pattern that matches wins, so the self forms and "Everyone passed on: %s"
-- come before the "%s passed on: %s" and "%s won: %s" they would also fit.
local SPECS = {
  { global = "LOOT_ROLL_ALL_PASSED", kind = "allPassed", self = false, roles = { "item" } },
  { global = "LOOT_ROLL_NEED_SELF", kind = "need", self = true, roles = { "item" } },
  { global = "LOOT_ROLL_GREED_SELF", kind = "greed", self = true, roles = { "item" } },
  { global = "LOOT_ROLL_PASSED_SELF", kind = "pass", self = true, roles = { "item" } },
  { global = "LOOT_ROLL_YOU_WON", kind = "won", self = true, roles = { "item" } },
  { global = "LOOT_ROLL_NEED", kind = "need", self = false, roles = { "name", "item" } },
  { global = "LOOT_ROLL_GREED", kind = "greed", self = false, roles = { "name", "item" } },
  { global = "LOOT_ROLL_PASSED", kind = "pass", self = false, roles = { "name", "item" } },
  { global = "LOOT_ROLL_ROLLED_NEED", kind = "rollNeed", self = false, roles = { "roll", "item", "name" } },
  { global = "LOOT_ROLL_ROLLED_GREED", kind = "rollGreed", self = false, roles = { "roll", "item", "name" } },
  { global = "LOOT_ROLL_WON", kind = "won", self = false, roles = { "name", "item" } },
  -- master loot (master-loot design 6.4): who received an item, after every roll form
  { global = "LOOT_ITEM_SELF", kind = "receive", self = true, roles = { "item" } },
  { global = "LOOT_ITEM", kind = "receive", self = false, roles = { "name", "item" } },
}

local MAGIC = "[%^%$%(%)%%%.%[%]%*%+%-%?]"

local function escape(s)
  return (s:gsub(MAGIC, "%%%0"))
end

-- Turns one global string into { regex, order } or nil. `order[i]` is the role
-- of the i-th capture in the line. Text between placeholders is literal; %s
-- becomes (.-) (name, or an item with text after it) or (.+) (the last
-- placeholder), %d becomes (%d+).
-- The Forever client's globals begin with the history link itself (/dump, 2026-12-03):
--   LOOT_ROLL_WON = "|HlootHistory:%d|h[Loot]|h: %s won: %s"
-- Parse removes that link from the line before matching, so it is removed from the format too; its %d (the
-- handle) is argument 1, so a numbered placeholder after it (%3$s) counts from the one after it.
local LINK_FORMAT = "^|HlootHistory:%%%d*%$?d|h%[.-%]|h"

local function compile(format, roles)
  if type(format) ~= "string" or format == "" then return nil end
  local offset = 0
  local linkEnd = select(2, format:find(LINK_FORMAT))
  if linkEnd then
    format = format:sub(linkEnd + 1):gsub("^[:%s]+", "")
    offset = 1
  end
  local parts, order, argCount = {}, {}, 0
  local pos = 1
  while true do
    local s, e, num, conv = format:find("%%(%d*)%$?([sd%%])", pos)
    if not s then break end
    if s > pos then parts[#parts + 1] = escape(format:sub(pos, s - 1)) end
    if conv == "%" then
      parts[#parts + 1] = "%%"
    else
      argCount = argCount + 1
      local arg = tonumber(num) and (tonumber(num) - offset) or argCount
      order[#order + 1] = roles[arg]
      parts[#parts + 1] = conv == "d" and "(%d+)" or "(.-)"
    end
    pos = e + 1
  end
  if pos <= #format then parts[#parts + 1] = escape(format:sub(pos)) end
  if #order == 0 then return nil end
  -- the last placeholder, when it ends the pattern, takes the rest of the line
  if parts[#parts] == "(.-)" then parts[#parts] = "(.+)" end
  return { regex = "^" .. table.concat(parts) .. "$", order = order }
end

-- strings: the client's globals by name (a table, normally _G's LOOT_ROLL_*
-- values). A missing or non-string entry disables only its own pattern.
function LootChat.Patterns(strings)
  local out = {}
  if type(strings) ~= "table" then return out end
  for _, spec in ipairs(SPECS) do
    local c = compile(strings[spec.global], spec.roles)
    if c then
      out[#out + 1] = { kind = spec.kind, self = spec.self, regex = c.regex, order = c.order }
    end
  end
  return out
end

-- Text another client sent (a boss or chooser name; final review 5), made safe to
-- show and to post: every "|" (so no escape code of any kind) and every control
-- character removed, then cut to maxBytes without splitting a UTF-8 character.
-- nil for a non-string. The caps the callers use: NAME_BYTES for a player's name,
-- BOSS_BYTES for a boss name.
LootChat.NAME_BYTES, LootChat.BOSS_BYTES = 48, 60

function LootChat.Clean(s, maxBytes)
  if type(s) ~= "string" then return nil end
  s = s:gsub("[|%c]", "")
  if #s > maxBytes then
    local cut = maxBytes
    while cut > 0 do
      local b = s:byte(cut + 1)
      if not b or b < 128 or b >= 192 then break end -- not a continuation byte: a boundary
      cut = cut - 1
    end
    s = s:sub(1, cut)
  end
  return s
end

local HISTORY = "|HlootHistory:([^|]*)|h%[.-%]|h"

-- nil when the line is not a roll line; else
-- { kind, self, name, roll, item, handle }.
function LootChat.Parse(text, patterns)
  if type(text) ~= "string" or type(patterns) ~= "table" then return nil end
  local handle = text:match(HISTORY)
  local body = text:gsub(HISTORY, "")
  body = body:gsub("^[:%s]+", ""):gsub("%s+$", "")
  for _, p in ipairs(patterns) do
    local caps = { body:match(p.regex) }
    if caps[1] ~= nil then
      local r = { kind = p.kind, self = p.self, handle = handle }
      for i, role in ipairs(p.order) do
        if role == "roll" then r.roll = tonumber(caps[i]) else r[role] = caps[i] end
      end
      return r
    end
  end
  return nil
end
