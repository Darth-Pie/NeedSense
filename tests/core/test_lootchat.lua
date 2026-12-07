local lu = require("luaunit")

-- Line shapes (OBSERVED in the Forever client's probe SavedVariables, 2026-12-03;
-- names here are invented). Every CHAT_MSG_LOOT roll line is
--   |HlootHistory:<handle>|h[Loot]|h: <the global string, filled in>
-- i.e. the history link and ": " come BEFORE the global string's own text, and
-- the item link inside it is the client's colour-wrapped form
--   |cnIQ2:|Hitem:6540::::::::50:1484::1:1:12731:1:28:5256:::::|h[Willow Pants]|h|r
-- placed exactly where the global string has its %s:
--   "|HlootHistory:100|h[Loot]|h: Zed Ironfoot has selected Greed for: <item>"
--   "|HlootHistory:100|h[Loot]|h: You have selected Greed for: <item>"
--   "|HlootHistory:100|h[Loot]|h: Greed Roll - 60 for <item> by Zed Ironfoot"  (item mid-line)
--   "|HlootHistory:100|h[Loot]|h: Zed Ironfoot won: <item>"
--   "|HlootHistory:100|h[Loot]|h: You won: <item>"
--   "|HlootHistory:100|h[Loot]|h: Zed Ironfoot passed on: <item>"
--   "|HlootHistory:100|h[Loot]|h: You passed on: <item>"
--   "|HlootHistory:0|h[Loot]|h: Everyone passed on: <item>"   (handle is 0)
--   "|HlootHistory:100|h[Loot]|h: <item>"   (the drop announcement; no global string)
--   "You receive loot: <item>"               (no history link at all)
-- ASSUMED, not observed in the probe file: the Need variants ("has selected
-- Need for:", "Need Roll - N for ... by ...") use the classic wording, and the
-- probe did not record the LOOT_ROLL_* global strings themselves, so the
-- fixtures below use the classic English globals.

TestLootChat = {}

local LC = function() return NS.LootChat end

local STRINGS = {
  LOOT_ROLL_NEED = "%s has selected Need for: %s",
  LOOT_ROLL_NEED_SELF = "You have selected Need for: %s",
  LOOT_ROLL_GREED = "%s has selected Greed for: %s",
  LOOT_ROLL_GREED_SELF = "You have selected Greed for: %s",
  LOOT_ROLL_PASSED = "%s passed on: %s",
  LOOT_ROLL_PASSED_SELF = "You passed on: %s",
  LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s",
  LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s",
  LOOT_ROLL_WON = "%s won: %s",
  LOOT_ROLL_YOU_WON = "You won: %s",
  LOOT_ROLL_ALL_PASSED = "Everyone passed on: %s",
}

local ITEM = "|cnIQ2:|Hitem:6540::::::::50:1484::1:1:12731:1:28:5256:::::|h[Willow Pants]|h|r"
local PREFIX = "|HlootHistory:100|h[Loot]|h: "

local function pats(overrides)
  local s = {}
  for k, v in pairs(STRINGS) do s[k] = v end
  for k, v in pairs(overrides or {}) do
    if v == false then s[k] = nil else s[k] = v end
  end
  return LC().Patterns(s)
end

local function parse(text, p) return LC().Parse(text, p or pats()) end

-- OBSERVED (/dump in the Forever client, 2026-12-03): the client's own globals carry the history link,
--   LOOT_ROLL_WON   = "|HlootHistory:%d|h[Loot]|h: %s won: %s"
--   LOOT_ROLL_GREED = "|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s"
-- so the handle is the first argument and the name and item follow. The line is the same as above.
local CLIENT_WON = "|HlootHistory:%d|h[Loot]|h: %s won: %s"
local CLIENT_GREED = "|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s"

function TestLootChat:test_client_globals_with_history_link_won()
  local p = pats({ LOOT_ROLL_WON = CLIENT_WON })
  local r = parse(PREFIX .. "Zed Ironfoot won: " .. ITEM, p)
  lu.assertEquals(r, { kind = "won", self = false, name = "Zed Ironfoot", item = ITEM, handle = "100" })
end

function TestLootChat:test_client_globals_with_history_link_greed()
  local p = pats({ LOOT_ROLL_GREED = CLIENT_GREED })
  local r = parse(PREFIX .. "Zed Ironfoot has selected Greed for: " .. ITEM, p)
  lu.assertEquals(r, { kind = "greed", self = false, name = "Zed Ironfoot", item = ITEM, handle = "100" })
end

-- The same shape for the rest of the family (assumed from the two above): the history link's %d is not a role.
function TestLootChat:test_client_globals_with_history_link_roll_and_all_passed()
  local p = pats({
    LOOT_ROLL_ROLLED_GREED = "|HlootHistory:%d|h[Loot]|h: Greed Roll - %d for %s by %s",
    LOOT_ROLL_ALL_PASSED = "|HlootHistory:%d|h[Loot]|h: Everyone passed on: %s",
    LOOT_ROLL_YOU_WON = "|HlootHistory:%d|h[Loot]|h: You won: %s",
  })
  lu.assertEquals(parse(PREFIX .. "Greed Roll - 60 for " .. ITEM .. " by Zed Ironfoot", p),
    { kind = "rollGreed", self = false, roll = 60, item = ITEM, name = "Zed Ironfoot", handle = "100" })
  lu.assertEquals(parse("|HlootHistory:0|h[Loot]|h: Everyone passed on: " .. ITEM, p),
    { kind = "allPassed", self = false, item = ITEM, handle = "0" })
  lu.assertEquals(parse(PREFIX .. "You won: " .. ITEM, p),
    { kind = "won", self = true, item = ITEM, handle = "100" })
end

-- A translation that numbers its arguments counts the history link's handle as argument 1.
function TestLootChat:test_client_globals_with_history_link_numbered()
  local p = pats({ LOOT_ROLL_WON = "|HlootHistory:%1$d|h[Loot]|h: %3$s was won by %2$s" })
  lu.assertEquals(parse(PREFIX .. ITEM .. " was won by Zed Ironfoot", p),
    { kind = "won", self = false, name = "Zed Ironfoot", item = ITEM, handle = "100" })
end

function TestLootChat:test_need_selection()
  local r = parse(PREFIX .. "Zed Ironfoot has selected Need for: " .. ITEM)
  lu.assertEquals(r, { kind = "need", self = false, name = "Zed Ironfoot", item = ITEM, handle = "100" })
end

function TestLootChat:test_need_selection_self()
  local r = parse(PREFIX .. "You have selected Need for: " .. ITEM)
  lu.assertEquals(r, { kind = "need", self = true, item = ITEM, handle = "100" })
end

function TestLootChat:test_greed_selection()
  local r = parse(PREFIX .. "Kaelith has selected Greed for: " .. ITEM)
  lu.assertEquals(r, { kind = "greed", self = false, name = "Kaelith", item = ITEM, handle = "100" })
end

function TestLootChat:test_greed_selection_self()
  local r = parse(PREFIX .. "You have selected Greed for: " .. ITEM)
  lu.assertEquals(r, { kind = "greed", self = true, item = ITEM, handle = "100" })
end

function TestLootChat:test_pass()
  local r = parse(PREFIX .. "Kaelith passed on: " .. ITEM)
  lu.assertEquals(r, { kind = "pass", self = false, name = "Kaelith", item = ITEM, handle = "100" })
end

function TestLootChat:test_pass_self()
  local r = parse(PREFIX .. "You passed on: " .. ITEM)
  lu.assertEquals(r, { kind = "pass", self = true, item = ITEM, handle = "100" })
end

function TestLootChat:test_need_roll()
  local r = parse(PREFIX .. "Need Roll - 46 for " .. ITEM .. " by Zed Ironfoot")
  lu.assertEquals(r, { kind = "rollNeed", self = false, name = "Zed Ironfoot", roll = 46, item = ITEM, handle = "100" })
end

function TestLootChat:test_greed_roll()
  local r = parse(PREFIX .. "Greed Roll - 7 for " .. ITEM .. " by Kaelith")
  lu.assertEquals(r, { kind = "rollGreed", self = false, name = "Kaelith", roll = 7, item = ITEM, handle = "100" })
end

function TestLootChat:test_won()
  local r = parse(PREFIX .. "Kaelith won: " .. ITEM)
  lu.assertEquals(r, { kind = "won", self = false, name = "Kaelith", item = ITEM, handle = "100" })
end

function TestLootChat:test_you_won()
  local r = parse(PREFIX .. "You won: " .. ITEM)
  lu.assertEquals(r, { kind = "won", self = true, item = ITEM, handle = "100" })
end

function TestLootChat:test_all_passed_has_handle_zero()
  local r = parse("|HlootHistory:0|h[Loot]|h: Everyone passed on: " .. ITEM)
  lu.assertEquals(r, { kind = "allPassed", self = false, item = ITEM, handle = "0" })
end

function TestLootChat:test_two_part_names()
  local r = parse(PREFIX .. "Zed Ironfoot has selected Greed for: " .. ITEM)
  lu.assertEquals(r.name, "Zed Ironfoot")
  r = parse(PREFIX .. "Greed Roll - 12 for " .. ITEM .. " by Zed Ironfoot")
  lu.assertEquals(r.name, "Zed Ironfoot")
  lu.assertEquals(r.roll, 12)
  r = parse(PREFIX .. "Zed Ironfoot won: " .. ITEM)
  lu.assertEquals(r.name, "Zed Ironfoot")
end

function TestLootChat:test_handle_extracted()
  lu.assertEquals(parse("|HlootHistory:34763265|h[Loot]|h: Kaelith won: " .. ITEM).handle, "34763265")
  -- anywhere in the line, and still parsed
  local r = parse("Kaelith won: " .. ITEM .. " |HlootHistory:77|h[Loot]|h")
  lu.assertEquals(r.kind, "won")
  lu.assertEquals(r.handle, "77")
  -- a roll line without a history link parses with no handle
  r = parse("Kaelith won: " .. ITEM)
  lu.assertEquals(r.kind, "won")
  lu.assertNil(r.handle)
end

function TestLootChat:test_unrelated_loot_line_is_nil()
  lu.assertNil(parse("Zed receives loot: " .. ITEM .. "."))
  lu.assertNil(parse("You receive loot: " .. ITEM))
  lu.assertNil(parse(PREFIX .. ITEM))   -- the drop announcement
  lu.assertNil(parse(""))
  lu.assertNil(parse(nil))
end

function TestLootChat:test_magic_characters_in_globals_are_literal()
  -- "-", "(", ".", "[", "+", "%%" in a global must match themselves, not act as patterns.
  local p = pats({
    LOOT_ROLL_NEED = "(%s) has [chosen] Need... (100%%) - for: %s",
    LOOT_ROLL_ROLLED_GREED = "Greed+Roll - %d. for %s by %s?",
  })
  local r = parse(PREFIX .. "(Kaelith) has [chosen] Need... (100%) - for: " .. ITEM, p)
  lu.assertEquals(r, { kind = "need", self = false, name = "Kaelith", item = ITEM, handle = "100" })
  r = parse(PREFIX .. "Greed+Roll - 9. for " .. ITEM .. " by Kaelith?", p)
  lu.assertEquals(r.kind, "rollGreed")
  lu.assertEquals(r.roll, 9)
  lu.assertEquals(r.name, "Kaelith")
  -- the metacharacters do not match arbitrary text
  lu.assertNil(parse(PREFIX .. "Greed=Roll = 9, for " .. ITEM .. " by Kaelith!", p))
  lu.assertNil(parse(PREFIX .. "Kaelith has selected Need for: " .. ITEM, p))
end

function TestLootChat:test_missing_global_disables_only_its_pattern()
  local p = pats({ LOOT_ROLL_GREED = false, LOOT_ROLL_WON = 42 })
  lu.assertNil(parse(PREFIX .. "Kaelith has selected Greed for: " .. ITEM, p))   -- missing
  lu.assertNil(parse(PREFIX .. "Kaelith won: " .. ITEM, p))                       -- non-string
  lu.assertEquals(parse(PREFIX .. "Kaelith has selected Need for: " .. ITEM, p).kind, "need")
  lu.assertEquals(parse(PREFIX .. "You won: " .. ITEM, p).kind, "won")
  lu.assertEquals(parse(PREFIX .. "Greed Roll - 3 for " .. ITEM .. " by Kaelith", p).kind, "rollGreed")
end

function TestLootChat:test_empty_strings_table_parses_nothing()
  local p = LC().Patterns({})
  lu.assertNil(LC().Parse(PREFIX .. "Kaelith won: " .. ITEM, p))
  lu.assertNil(LC().Parse(PREFIX .. "Kaelith won: " .. ITEM, LC().Patterns(nil)))
end

function TestLootChat:test_positional_placeholders_follow_argument_order()
  -- A localised string may reorder its arguments with %n$s; roles follow the
  -- argument number, not the text position.
  local p = pats({ LOOT_ROLL_WON = "%2$s was won by %1$s" })
  local r = parse(PREFIX .. ITEM .. " was won by Kaelith", p)
  lu.assertEquals(r, { kind = "won", self = false, name = "Kaelith", item = ITEM, handle = "100" })
end

-- Final review 5: text from another client (a boss or chooser name) loses every "|"
-- (no escape code of any kind survives) and control character, and is cut to a byte cap
-- without splitting a UTF-8 character.
function TestLootChat:test_clean_drops_escape_bars_and_control_characters()
  local Clean = LC().Clean
  lu.assertEquals(Clean("Ka|cffff0000el|r|Hitem:1|h[x]|h\nith\0\t", 48), "Kacffff0000elrHitem:1h[x]hith")
  lu.assertEquals(Clean("Zed", 48), "Zed")
  lu.assertEquals(Clean(("x"):rep(50), 48), ("x"):rep(48))
  local e = string.char(195, 169) -- a two-byte character
  lu.assertEquals(Clean(("a"):rep(47) .. e .. "b", 48), ("a"):rep(47)) -- never half a character
  lu.assertEquals(Clean(("a"):rep(46) .. e .. "b", 48), ("a"):rep(46) .. e)
  lu.assertEquals(Clean(("|"):rep(60) .. "Zed", 48), "Zed") -- the cap counts what is kept
  lu.assertNil(Clean(nil, 48))
  lu.assertNil(Clean(12, 48))
end

-- Master loot (master-loot design 6.4): the client's LOOT_ITEM and LOOT_ITEM_SELF lines ("receives loot") are read
-- as kind "receive" once Patterns is given those globals. The classic English text; the Forever client's own text is
-- an in-game checklist item.
local RECEIVE = { LOOT_ITEM = "%s receives loot: %s.", LOOT_ITEM_SELF = "You receive loot: %s." }

function TestLootChat:test_receive_lines()
  local p = pats(RECEIVE)
  lu.assertEquals(parse("Zed receives loot: " .. ITEM .. ".", p),
    { kind = "receive", self = false, name = "Zed", item = ITEM })
  lu.assertEquals(parse("You receive loot: " .. ITEM .. ".", p), { kind = "receive", self = true, item = ITEM })
end

function TestLootChat:test_receive_line_with_history_link()
  local r = parse("|HlootHistory:12|h[Loot]|h: Zed receives loot: " .. ITEM .. ".", pats(RECEIVE))
  lu.assertEquals(r, { kind = "receive", self = false, name = "Zed", item = ITEM, handle = "12" })
end

function TestLootChat:test_receive_globals_with_history_prefix()
  local p = pats({ LOOT_ITEM = "|HlootHistory:%d|h[Loot]|h: %s receives loot: %s.",
    LOOT_ITEM_SELF = "|HlootHistory:%d|h[Loot]|h: You receive loot: %s." })
  lu.assertEquals(parse("Zed receives loot: " .. ITEM .. ".", p),
    { kind = "receive", self = false, name = "Zed", item = ITEM })
  lu.assertEquals(parse(PREFIX .. "Zed receives loot: " .. ITEM .. ".", p),
    { kind = "receive", self = false, name = "Zed", item = ITEM, handle = "100" })
  lu.assertEquals(parse("You receive loot: " .. ITEM .. ".", p), { kind = "receive", self = true, item = ITEM })
  lu.assertEquals(parse(PREFIX .. "You receive loot: " .. ITEM .. ".", p),
    { kind = "receive", self = true, item = ITEM, handle = "100" })
end

function TestLootChat:test_receive_kind_comes_after_roll_kinds()
  local p = pats(RECEIVE)
  lu.assertEquals(parse(PREFIX .. "Zed Ironfoot won: " .. ITEM, p).kind, "won")
  lu.assertEquals(parse(PREFIX .. "You won: " .. ITEM, p).kind, "won")
  lu.assertEquals(parse(PREFIX .. "Zed Ironfoot has selected Need for: " .. ITEM, p).kind, "need")
  lu.assertEquals(parse(PREFIX .. "Need Roll - 46 for " .. ITEM .. " by Zed Ironfoot", p).kind, "rollNeed")
  lu.assertEquals(parse("|HlootHistory:0|h[Loot]|h: Everyone passed on: " .. ITEM, p).kind, "allPassed")
  lu.assertEquals(parse(PREFIX .. "Kaelith passed on: " .. ITEM, p).kind, "pass")
  lu.assertNil(parse(PREFIX .. ITEM, p)) -- the drop announcement is still no line of ours
end
