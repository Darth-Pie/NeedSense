local _, ns = ...

-- Parses the CHAT_MSG_LOOT lines of a group-loot roll (design 6.3). Pure: the
-- patterns are built once from the client's LOOT_ROLL_* global strings, and
-- Parse is a function of one line and those patterns.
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
}

local MAGIC = "[%^%$%(%)%%%.%[%]%*%+%-%?]"

local function escape(s)
  return (s:gsub(MAGIC, "%%%0"))
end

-- Turns one global string into { regex, order } or nil. `order[i]` is the role
-- of the i-th capture in the line. Text between placeholders is literal; %s
-- becomes (.-) (name, or an item with text after it) or (.+) (the last
-- placeholder), %d becomes (%d+).
local function compile(format, roles)
  if type(format) ~= "string" or format == "" then return nil end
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
      local arg = tonumber(num) or argCount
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
