local lu = require("luaunit")

-- Every non-ASCII character the addon can print must be one the game's font is known to draw.
-- On 2026-12-08 the owner's screenshots of WoW: Forever showed the em dash, the ellipsis and the
-- middle dot drawn (docs/media/screenshot-loot-page.png, screenshot-minimap-menu.png), and the
-- right arrow (U+2192) drawn as an empty box, on the Loot page and in the group-chat line other
-- players see. The scan reads the code part of every file NeedSense.toc loads (comments are
-- skipped), raw UTF-8 and decimal escapes ("\226\128\148") alike.
TestGlyphs = {}

local DRAWN = {
  [0x00B7] = "middle dot",
  [0x2014] = "em dash",
  [0x2026] = "ellipsis",
}

-- Characters printed but not seen in game yet, each with where it shows and the in-game check that
-- will settle it; move it to DRAWN once seen, replace it if it shows as a box. None now: the Group
-- page's drop-down mark (U+25BE) became a drawn picture and its warning sign (U+26A0) a "!" on
-- 2026-12-08, before they were checked, because the font lacks even the right arrow.
local UNCHECKED = {}

-- The part of a Lua line before its comment: the first "--" outside a quoted string.
local function codePart(line)
  local i, n, quote = 1, #line, nil
  while i <= n do
    local c = line:sub(i, i)
    if quote then
      if c == "\\" then
        i = i + 1 -- the escaped character, whatever it is
      elseif c == quote then
        quote = nil
      end
    elseif c == '"' or c == "'" then
      quote = c
    elseif line:sub(i, i + 1) == "--" then
      return line:sub(1, i - 1)
    end
    i = i + 1
  end
  return line
end

-- The bytes a code part stands for: a decimal escape ("\226") becomes its byte; an escaped
-- backslash stays out of the way, so "\\226" is not read as an escape.
local function bytesOf(code)
  code = code:gsub("\\\\", "/")
  return (code:gsub("\\(%d%d?%d?)", function(d) return string.char(tonumber(d)) end))
end

-- The code points of the non-ASCII characters in s, in order; a byte that does not start a
-- well-formed UTF-8 sequence is listed as its negative value.
local function nonAscii(s)
  local out, i = {}, 1
  while i <= #s do
    local b = s:byte(i)
    if b < 128 then
      i = i + 1
    else
      local cp, n
      if b >= 240 then
        cp, n = b - 240, 4
      elseif b >= 224 then
        cp, n = b - 224, 3
      elseif b >= 192 then
        cp, n = b - 192, 2
      else
        cp, n = -b, 1
      end
      for k = 1, n - 1 do
        local c = s:byte(i + k)
        if not c or c < 128 or c >= 192 then
          cp, n = -b, 1
          break
        end
        cp = cp * 64 + (c - 128)
      end
      out[#out + 1] = cp
      i = i + n
    end
  end
  return out
end

local function charsOf(line)
  return nonAscii(bytesOf(codePart(line)))
end

local function name(cp)
  if cp < 0 then return ("byte %d (not UTF-8)"):format(-cp) end
  return ("U+%04X"):format(cp)
end

-- A line that only holds a character to match, never to print, says so in a comment with this text.
local NOT_PRINTED = "glyph check: never printed, only matched"

-- Every non-ASCII character in the shipped code: { { file, line, cp }, ... }.
local function scanShipped()
  local found = {}
  for _, file in ipairs(RUNNER.tocFiles()) do
    if file:match("%.lua$") then
      local f = assert(io.open(file, "rb"))
      local n = 0
      for line in f:lines() do
        n = n + 1
        local skip = line:find(NOT_PRINTED, 1, true)
        for _, cp in ipairs(skip and {} or charsOf((line:gsub("\r$", "")))) do
          found[#found + 1] = { file = file, line = n, cp = cp }
        end
      end
      f:close()
    end
  end
  return found
end

function TestGlyphs:test_the_scanner_reads_escapes_and_skips_comments()
  lu.assertEquals(charsOf('local a = "x \\226\\134\\146 y" -- "\226\134\146"'), { 0x2192 })
  lu.assertEquals(charsOf('-- "\226\134\146" in a comment only'), {})
  lu.assertEquals(charsOf('local s = "--" .. "\\226\\128\\148"'), { 0x2014 }) -- "--" in a string is not a comment
  lu.assertEquals(charsOf("local s = '\\'' .. \"\\194\\183\""), { 0x00B7 }) -- an escaped quote does not end the string
  lu.assertEquals(charsOf('local p = "\\\\226"'), {}) -- an escaped backslash, then digits
  lu.assertEquals(charsOf('local r = "\226\128\166"'), { 0x2026 }) -- raw UTF-8 in a string
  lu.assertEquals(charsOf('local b = "\\255"'), { -255 })
end

-- Control: the scan sees the characters the addon is known to print, so an empty finding below
-- is not a scanner that reads nothing.
function TestGlyphs:test_the_scan_finds_the_known_characters()
  local seen = {}
  for _, hit in ipairs(scanShipped()) do seen[hit.cp] = true end
  lu.assertTrue(seen[0x2014], "the em dash (Core/Format.lua)")
  lu.assertTrue(seen[0x2026], "the ellipsis (Core/Format.lua, UI/Minimap.lua)")
  lu.assertTrue(seen[0x00B7], "the middle dot (UI/LootPage.lua)")
end

function TestGlyphs:test_every_printed_character_is_drawn_by_the_game_font_or_listed_unchecked()
  local bad = {}
  for _, hit in ipairs(scanShipped()) do
    if not DRAWN[hit.cp] and not UNCHECKED[hit.cp] then
      bad[#bad + 1] = hit.file .. ":" .. hit.line .. " " .. name(hit.cp)
    end
  end
  lu.assertEquals(bad, {})
end

function TestGlyphs:test_the_right_arrow_is_not_on_either_list()
  lu.assertNil(DRAWN[0x2192])
  lu.assertNil(UNCHECKED[0x2192])
end

-- The one exemption: a line marked as matching old saved text. Exactly one line uses it.
function TestGlyphs:test_only_the_old_arrow_pattern_is_marked_not_printed()
  local marked = {}
  for _, file in ipairs(RUNNER.tocFiles()) do
    if file:match("%.lua$") then
      local f = assert(io.open(file, "rb"))
      local n = 0
      for line in f:lines() do
        n = n + 1
        if line:find(NOT_PRINTED, 1, true) then
          marked[#marked + 1] = { file = file, chars = charsOf((line:gsub("\r$", ""))) }
        end
      end
      f:close()
    end
  end
  lu.assertEquals(marked, { { file = "UI/LootPage.lua", chars = { 0x2192 } } })
end
