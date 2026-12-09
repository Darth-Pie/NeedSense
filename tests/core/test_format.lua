local lu = require("luaunit")
local F = require("fixtures")
local ns = NS

TestFormat = {}

local function ent(name, class, spec, gain, extra)
  local e = { player = { name = name, class = class }, specId = spec, gainPct = gain,
    emptySlot = false, tier = 1 }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

local function verdict(over)
  local v = { item = F.item({ name = "Gutgore Ripper", link = "[Gutgore Ripper]" }),
    bySpec = {}, byBuild = {}, outcome = "clear", margin = 5, unchecked = {}, unscored = false }
  for k, x in pairs(over or {}) do v[k] = x end
  return v
end

local A = function() return ent("Kaelith", "ROGUE", "ROGUE_COMBAT", 21.6, { replacedName = "Thrash Blade" }) end
local B = function() return ent("Grok", "SHAMAN", "SHAMAN_ENHANCEMENT", 19.4) end
local C = function() return ent("Mira", "MAGE", "MAGE_FROST", 18.5) end

function TestFormat:setUp() self.announceNone = ns.Defaults.announceNone end
function TestFormat:tearDown() ns.Defaults.announceNone = self.announceNone end

local function checkLines(lines)
  lu.assertTrue(#lines >= 1 and #lines <= 3)
  for _, l in ipairs(lines) do
    lu.assertTrue(#l <= 255, "too long: " .. #l)
    lu.assertEquals(l:sub(1, 11), "[NeedSense]")
  end
end

function TestFormat:test_clear_line_exact()
  local v = verdict({ bySpec = { A() } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) +22% over Thrash Blade" })
end

function TestFormat:test_clear_empty_slot()
  local e = A(); e.emptySlot = true
  lu.assertEquals(ns.Format.Verdict(verdict({ bySpec = { e } }), F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) fills an empty slot" })
end

-- Run 4 (Vileblood Scimitar): the worn item is worth nothing to the spec
-- (zeroCurrent). The line names it instead of calling the slot empty.
function TestFormat:test_clear_worthless_current()
  local e = A(); e.emptySlot = true; e.zeroCurrent = true; e.replacedName = "Gnarled Staff"
  lu.assertEquals(ns.Format.Verdict(verdict({ bySpec = { e } }), F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) over Gnarled Staff (no useful stats)" })
  e.replacedName = nil
  lu.assertEquals(ns.Format.Verdict(verdict({ bySpec = { e } }), F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) over an item with no useful stats" })
  local v = verdict({ outcome = "close", bySpec = { e, B() } })
  lu.assertEquals(ns.Format.Verdict(v, F.data)[1],
    "[NeedSense] [Gutgore Ripper] — close call: 1. Kaelith (Rogue-Combat) over an item with no useful stats")
end

function TestFormat:test_close_three_lines_with_unchecked_suffix()
  local v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = { "Zed", "Yan" } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — close call: 1. Kaelith (Rogue-Combat) +22%",
    "[NeedSense] 2. Grok (Shaman-Enh) +19%",
    "[NeedSense] 3. Mira (Mage-Frost) +19% (couldn't check: Zed, Yan)",
  })
end

function TestFormat:test_unscored_suffix_after_unchecked()
  local v = verdict({ bySpec = { A() }, unchecked = { "Zed" }, unscored = true })
  lu.assertEquals(ns.Format.Verdict(v, F.data)[1],
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) +22% over Thrash Blade (couldn't check: Zed) (has an effect not scored)")
end

function TestFormat:test_split_two_lines()
  local bb = ent("Mira", "MAGE", "MAGE_FROST", 14.5, { buildStat = "SPELL_DAMAGE" })
  local v = verdict({ outcome = "split", bySpec = { A(), B(), C() }, byBuild = { bb } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — by spec: Kaelith (Rogue-Combat) +22% | Grok (Shaman-Enh) +19%",
    "[NeedSense] by build: Mira (Mage, spell damage build) +15%",
  })
end

function TestFormat:test_none_respects_setting()
  local v = verdict({ outcome = "none" })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper]: no clear upgrade for anyone — greed away" })
  ns.Defaults.announceNone = false
  lu.assertEquals(ns.Format.Verdict(v, F.data), {})
end

-- P42, amended 2026-12-09 (owner): a "no clear upgrade" on an item with an effect NeedSense can't score is
-- posted, but only the stats were weighed, so it says so and does not say "greed away".
function TestFormat:test_none_with_unscored_effect_says_by_its_stats()
  local v = verdict({ outcome = "none", unscored = true })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper]: no clear upgrade by its stats (has an effect not scored)" })
  v.poorFit = { "Mage" }
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper]: no clear upgrade by its stats (has an effect not scored) (poor stat fit: Mage)" })
end

local function names10()
  local t = {}
  for i = 1, 10 do t[i] = "Playernamewithlongtail" .. i end
  return t
end

function TestFormat:test_overlong_300_byte_link_falls_back_to_name()
  local link = "|cffa335ee|Hitem:1234:::::::|h[" .. string.rep("X", 270) .. "]|h|r"
  lu.assertTrue(#link >= 300)
  local v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = names10() })
  v.item.link = link
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  local all = table.concat(lines, "\n")
  lu.assertTrue(all:find(link, 1, true) ~= nil or all:find("[Gutgore Ripper]", 1, true) ~= nil)
  lu.assertNil(all:find(link:sub(1, 40), 1, true) and not all:find(link, 1, true) and 1)
  lu.assertStrContains(all, "[Gutgore Ripper]")
  lu.assertStrContains(all, "(couldn't check: 10 players)")
end

function TestFormat:test_overlong_180_byte_link_kept()
  local link = "|cffa335ee|Hitem:1234:::::::|h[" .. string.rep("X", 124) .. "]|h|r"
  local v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = names10() })
  v.item.link = link
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  lu.assertStrContains(lines[1], link)
  lu.assertStrContains(table.concat(lines, "\n"), "(couldn't check: 10 players)")
end

function TestFormat:test_overlong_split_drops_second_spec_entry()
  local link = "[" .. string.rep("X", 185) .. "]"
  local bb = ent("Mira", "MAGE", "MAGE_FROST", 14.5)
  local v = verdict({ outcome = "split", bySpec = { A(), B() }, byBuild = { bb } })
  v.item.link = link
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  lu.assertEquals(lines[1], "[NeedSense] " .. link .. " — by spec: Kaelith (Rogue-Combat) +22%")
end

function TestFormat:test_intro_and_lootspec_exact()
  lu.assertEquals(ns.Format.Intro(),
    "[NeedSense] Loot advice on. Rolling for a different spec than you're playing? Type !ns <spec> (e.g. !ns enh)")
  lu.assertEquals(ns.Format.LootSpecSet("Grok", "SHAMAN_ENHANCEMENT", F.data),
    "[NeedSense] Grok is rolling for Enhancement this run.")
end

-- HelpReply / AutoReply: the whisper answering !ns and !ns auto (spec 2026-12-02).
-- One line: run 3 showed this client delivers a multi-line whisper out of order.
local HOW = " Type !ns <word> in group chat to set it, or !ns auto to clear it."

function TestFormat:test_help_reply_declared()
  lu.assertEquals(ns.Format.HelpReply({ specId = "SHAMAN_ENHANCEMENT", source = "declared", guessed = false },
    "SHAMAN", F.data), {
    "[NeedSense] You're down as Enhancement (from your !ns). Spec words for Shaman: enh, resto." .. HOW,
  })
end

function TestFormat:test_help_reply_sources()
  local function line(source)
    return ns.Format.HelpReply({ specId = "DRUID_FERAL_DPS", source = source, guessed = false }, "DRUID", F.data)[1]
  end
  lu.assertEquals(line("user"),
    "[NeedSense] You're down as Feral (Cat) (set on the NeedSense window). Spec words for Druid: bear, cat." .. HOW)
  lu.assertEquals(line("talents"),
    "[NeedSense] You're down as Feral (Cat) (from your talents). Spec words for Druid: bear, cat." .. HOW)
end

function TestFormat:test_help_reply_guessed()
  local lines = ns.Format.HelpReply({ specId = "SHAMAN_ENHANCEMENT", source = "talents", guessed = true },
    "SHAMAN", F.data)
  lu.assertEquals(lines, { "[NeedSense] No spec set, so NeedSense guesses yours from your class (marked ?)."
    .. " Spec words for Shaman: enh, resto." .. HOW })
  -- no spec at all (an empty guess) reads the same
  lu.assertEquals(ns.Format.HelpReply({ guessed = true }, "SHAMAN", F.data), lines)
end

function TestFormat:test_help_reply_druid_words_tree_then_name()
  -- both ferals are tree 2: Feral (Bear) sorts before Feral (Cat)
  lu.assertStrContains(ns.Format.HelpReply({ guessed = true }, "DRUID", F.data)[1], " Spec words for Druid: bear, cat. ")
end

function TestFormat:test_auto_reply()
  local guessed = { "[NeedSense] Cleared. NeedSense guesses your spec from your class now (marked ?)." }
  lu.assertEquals(ns.Format.AutoReply({ guessed = true }, F.data), guessed)
  lu.assertEquals(ns.Format.AutoReply({ specId = "SHAMAN_ENHANCEMENT", guessed = true }, F.data), guessed)
  lu.assertEquals(ns.Format.AutoReply({ specId = "SHAMAN_ENHANCEMENT", source = "talents", guessed = false }, F.data),
    { "[NeedSense] Cleared. You're down as Enhancement (from your talents) now." })
end

local DAY = 86400
local function dateFn(t) return t == 1000 * DAY and "Nov 12" or "other" end

local function offense(over)
  local o = { type = "BIGGER_UPGRADE", itemName = "Gutgore Ripper", time = 1000 * DAY, won = true,
    rollerGain = 2, best = { name = "Kaelith", class = "ROGUE", specId = "ROGUE_COMBAT", gainPct = 21.6,
      emptySlot = false }, specSource = "every" }
  for k, v in pairs(over or {}) do o[k] = v end
  return o
end

local function entry(offenses, note)
  return { name = "Grok", class = "SHAMAN", lastSeen = 1000 * DAY, note = note, points = 2, offenses = offenses }
end

function TestFormat:test_warning_bigger_upgrade_with_others()
  local e = entry({ offense(), offense({ type = "TWO_SPECS", time = 990 * DAY }) })
  lu.assertEquals(ns.Format.Warning("Grok", e, 1010 * DAY, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 1 other. /ns rep")
  e.offenses[3] = offense({ type = "TWO_SPECS", time = 980 * DAY })
  lu.assertEquals(ns.Format.Warning("Grok", e, 1010 * DAY, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 2 others. /ns rep")
end

function TestFormat:test_warning_variants()
  local now = 1010 * DAY
  lu.assertEquals(ns.Format.Warning("Grok", entry({ offense({ type = "TWO_SPECS", best = false }) }), now, dateFn),
    "Grok's past rolls: Needed for two specs in one run (Nov 12). /ns rep")
  lu.assertEquals(ns.Format.Warning("Grok", entry({ offense({ best = { emptySlot = true } }) }), now, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over someone's empty slot (Nov 12). /ns rep")
  lu.assertEquals(ns.Format.Warning("Grok",
    entry({ offense({ best = { emptySlot = true, zeroCurrent = true } }) }), now, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over someone's item with no useful stats (Nov 12). /ns rep")
  lu.assertEquals(ns.Format.Warning("Grok", entry({ offense({ type = "NEED_ON_GREED", best = false }) }), now, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper when it was no upgrade for anyone (Nov 12). /ns rep")
end

function TestFormat:test_warning_note_form()
  local e = entry({ offense() }, "ninja'd twice")
  lu.assertEquals(ns.Format.Warning("Grok", e, 1010 * DAY, dateFn),
    "Grok: your note: \"ninja'd twice\". /ns rep")
  e.offenses = {}
  lu.assertEquals(ns.Format.Warning("Grok", e, 1010 * DAY, dateFn),
    "Grok: your note: \"ninja'd twice\". /ns rep")
end

function TestFormat:test_warning_counts_only_active_offenses()
  -- RepStore.Entry hands over active offenses only: N counts what is in the list
  local e = entry({ offense(), offense({ type = "TWO_SPECS" }), offense({ type = "TWO_SPECS" }) })
  lu.assertEquals(ns.Format.Warning("Grok", e, 1010 * DAY, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 2 others. /ns rep")
  lu.assertNil(ns.Format.Warning("Grok", entry({}), 1010 * DAY, dateFn))
  lu.assertNil(ns.Format.Warning("Grok", nil, 1010 * DAY, dateFn))
end

function TestFormat:test_no_public_form_left()
  local s = ns.Format.Warning("Grok", entry({ offense() }), 1010 * DAY, dateFn)
  lu.assertNotEquals(s:sub(1, 11), "[NeedSense]")
  lu.assertNil(s:find("spec from", 1, true))
  lu.assertNil(s:find("?", 1, true))
end

function TestFormat:test_mark_text_forms()
  local best = { name = "Kaelith", gainPct = 21.6 }
  local M = ns.Format.MarkText
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", rollerGain = 1.6, best = best }),
    "Needed at most +2% while Kaelith gained at least +22%")
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", best = best }),
    "Needed while Kaelith gained at least +22%")
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", rollerGain = 1.6, best = best, why = "armor" }),
    "Needed lighter armor while Kaelith, who wears it, gained at least +22%")
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", rollerGain = 1.6, best = best, why = "fit" }),
    "Needed a poor fit for their class while Kaelith gained at least +22%")
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", best = { name = "Kaelith", emptySlot = true } }),
    "Needed over Kaelith's empty slot")
  lu.assertEquals(M({ type = "BIGGER_UPGRADE", best = { name = "Kaelith", emptySlot = true, zeroCurrent = true } }),
    "Needed over Kaelith's item with no useful stats")
  lu.assertEquals(M({ type = "NEED_ON_GREED" }), "Needed when it was no upgrade for anyone")
  lu.assertEquals(M({ type = "TWO_SPECS" }), "Needed for two specs in one run")
end

-- ===== Master loot: the master looter's mark and warning (master-loot design 6.7) =====

-- Every master-looter form, in MarkText's order of checks.
local function looterMarks()
  local best = { name = "Kaelith", gainPct = 21.6 }
  return {
    { { type = "BIGGER_UPGRADE", asLooter = true, best = { name = "Kaelith", emptySlot = true, zeroCurrent = true } },
      "As master looter: gave it away over Kaelith's item with no useful stats" },
    { { type = "BIGGER_UPGRADE", asLooter = true, best = { name = "Kaelith", emptySlot = true } },
      "As master looter: gave it away over Kaelith's empty slot" },
    { { type = "BIGGER_UPGRADE", asLooter = true, rollerGain = 0, best = best, why = "unusable" },
      "As master looter: gave it to a player who can't use it while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", asLooter = true, rollerGain = 1.6, best = best, why = "armor" },
      "As master looter: gave lighter armor away while Kaelith, who wears it, gained at least +22%" },
    { { type = "BIGGER_UPGRADE", asLooter = true, rollerGain = 1.6, best = best, why = "fit" },
      "As master looter: gave a poor fit for the receiver's class while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", asLooter = true, rollerGain = 1.6, best = best },
      "As master looter: gave it to a player gaining at most +2% while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", asLooter = true, best = best },
      "As master looter: gave it away while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", asLooter = true },
      "As master looter: gave it away while someone gained at least +0%" },
  }
end

function TestFormat:test_mark_text_as_master_looter()
  for _, case in ipairs(looterMarks()) do
    lu.assertEquals(ns.Format.MarkText(case[1]), case[2])
  end
end

local function looterWarnings()
  local now = 1010 * DAY
  local W = function(o) return ns.Format.Warning("Grok", entry(o), now, dateFn) end
  return {
    { W({ offense({ asLooter = true, why = "unusable", rollerGain = 0 }) }),
      "Grok's past loot: as master looter, gave Gutgore Ripper away over an upgrade of at least +22% (Nov 12)"
        .. ". /ns rep" },
    { W({ offense({ asLooter = true, best = { emptySlot = true, zeroCurrent = true } }) }),
      "Grok's past loot: as master looter, gave Gutgore Ripper away over someone's item with no useful stats"
        .. " (Nov 12). /ns rep" },
    { W({ offense({ asLooter = true, best = { emptySlot = true } }) }),
      "Grok's past loot: as master looter, gave Gutgore Ripper away over someone's empty slot (Nov 12). /ns rep" },
    { W({ offense({ asLooter = true }), offense({ type = "TWO_SPECS", time = 990 * DAY }) }),
      "Grok's past loot: as master looter, gave Gutgore Ripper away over an upgrade of at least +22% (Nov 12)"
        .. " and 1 other. /ns rep" },
  }
end

function TestFormat:test_warning_as_master_looter()
  for _, case in ipairs(looterWarnings()) do
    lu.assertEquals(case[1], case[2])
  end
end

function TestFormat:test_master_looter_texts_avoid_loaded_words()
  local texts = {}
  for _, case in ipairs(looterMarks()) do texts[#texts + 1] = ns.Format.MarkText(case[1]) end
  for _, case in ipairs(looterWarnings()) do texts[#texts + 1] = case[1] end
  lu.assertEquals(#texts, 12)
  for _, s in ipairs(texts) do
    lu.assertEquals(type(s), "string")
    for _, word in ipairs({ "ninja", "blacklist", "unfair", "caught", "flagged" }) do
      lu.assertNil(s:lower():find(word, 1, true), word .. " in: " .. s)
    end
  end
end

-- A Need's mark and warning keep their wording beside the master-looter forms.
function TestFormat:test_need_texts_unchanged()
  lu.assertEquals(ns.Format.MarkText({ type = "BIGGER_UPGRADE", rollerGain = 1.6,
    best = { name = "Kaelith", gainPct = 21.6 } }), "Needed at most +2% while Kaelith gained at least +22%")
  lu.assertEquals(ns.Format.Warning("Grok", entry({ offense() }), 1010 * DAY, dateFn),
    "Grok's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12). /ns rep")
end

-- ===== Task 18: poor stat fit note (design 5.4) =====

function TestFormat:test_poor_fit_suffix_exact_and_last()
  local v = verdict({ bySpec = { A() }, unchecked = { "Zed" }, unscored = true, poorFit = { "Mage", "Lock" } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) +22% over Thrash Blade (couldn't check: Zed) (has an effect not scored) (poor stat fit: Mage, Lock)" })
  -- on the last line of a close call, and on the "none" line
  v = verdict({ outcome = "close", bySpec = { A(), B() }, poorFit = { "Mage" } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — close call: 1. Kaelith (Rogue-Combat) +22%",
    "[NeedSense] 2. Grok (Shaman-Enh) +19% (poor stat fit: Mage)",
  })
  v = verdict({ outcome = "none", poorFit = { "Mage" } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper]: no clear upgrade for anyone — greed away (poor stat fit: Mage)" })
  -- an empty or missing list adds nothing
  lu.assertEquals(ns.Format.Verdict(verdict({ bySpec = { A() }, poorFit = {} }), F.data), {
    "[NeedSense] [Gutgore Ripper] — Kaelith (Rogue-Combat) +22% over Thrash Blade" })
end

function TestFormat:test_poor_fit_suffix_dropped_first()
  -- With the note the last line is too long; without it everything fits:
  -- the note goes, the three entries and the named unchecked list stay.
  local v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = { "Zed", "Yan" }, poorFit = names10() })
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  lu.assertEquals(lines, {
    "[NeedSense] [Gutgore Ripper] — close call: 1. Kaelith (Rogue-Combat) +22%",
    "[NeedSense] 2. Grok (Shaman-Enh) +19%",
    "[NeedSense] 3. Mira (Mage-Frost) +19% (couldn't check: Zed, Yan)",
  })
  -- the other steps still follow when dropping the note is not enough
  local link = "|cffa335ee|Hitem:1234:::::::|h[" .. string.rep("X", 270) .. "]|h|r"
  v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = names10(), poorFit = { "Mage" } })
  v.item.link = link
  lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  local all = table.concat(lines, "\n")
  lu.assertStrContains(all, "(couldn't check: 10 players)")
  lu.assertNil(all:find("poor stat fit", 1, true))
end

function TestFormat:test_end_to_end_poor_fit_ring()
  -- Rank -> Format for the owner's example (see test_rank).
  local band = F.item({ slot = "FINGER", stats = { STA = 12, INT = 5, ARMOR_BONUS = 60 }, name = "Band", link = "[Band]" })
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { INT = 1.0 / 0.3 }, name = "Twig Ring" }),
    FINGER2 = F.item({ slot = "FINGER", stats = { INT = 40 } }) } })
  local tank = F.player({ guid = "t", name = "Tank", class = "WARRIOR", lootSpec = "WARRIOR_PROTECTION", equipped = {
    FINGER1 = F.item({ slot = "FINGER", stats = { STA = 12.5 }, name = "Iron Loop" }),
    FINGER2 = F.item({ slot = "FINGER", stats = { STA = 40 } }) } })
  local v = ns.Rank.Evaluate(band, { mage, tank }, F.data)
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Band] — Tank (Warrior-Prot) +20% over Iron Loop (poor stat fit: Mage)" })
end

-- I1 / R48: a split whose by-spec side is empty says so in words, and is
-- posted whatever announceNone says (a build reading is a real upgrade).
function TestFormat:test_split_with_empty_by_spec_side()
  local bb = ent("Mira", "MAGE", "MAGE_FROST", 14.5, { buildStat = "SPELL_DAMAGE" })
  local v = verdict({ outcome = "split", bySpec = {}, byBuild = { bb } })
  local want = {
    "[NeedSense] [Gutgore Ripper] — by spec: no clear upgrade",
    "[NeedSense] by build: Mira (Mage, spell damage build) +15%",
  }
  lu.assertEquals(ns.Format.Verdict(v, F.data), want)
  ns.Defaults.announceNone = false
  lu.assertEquals(ns.Format.Verdict(v, F.data), want)
  -- the suffixes go on the last line, as for any split
  v = verdict({ outcome = "split", bySpec = {}, byBuild = { bb }, unchecked = { "Zed" }, unscored = true,
    poorFit = { "Lock" } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — by spec: no clear upgrade",
    "[NeedSense] by build: Mira (Mage, spell damage build) +15% (couldn't check: Zed) (has an effect not scored) (poor stat fit: Lock)",
  })
end

function TestFormat:test_end_to_end_build_only_upgrade()
  -- Rank -> Format for test_rank's build-only upgrade.
  local item = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100, SPI = 50 },
    name = "Robe", link = "[Robe]" })
  local s = 150 / 1.18 - 100 / 1.02
  local mage = F.player({ guid = "m", name = "Mage", equipped = {
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / 1.02, SPI = s } }) } })
  for _, slot in ipairs({ "HEAD", "NECK", "BACK" }) do mage.equipped[slot] = F.item({ slot = slot, stats = { SPI = 10 } }) end
  lu.assertEquals(ns.Format.Verdict(ns.Rank.Evaluate(item, { mage }, F.data), F.data), {
    "[NeedSense] [Robe] — by spec: no clear upgrade",
    "[NeedSense] by build: Mage (Mage, spirit build) +18%",
  })
end

-- ===== I3 / R50: final fit check =====
-- After the R14 steps (poor-fit note, trailing entries, collapsed unchecked
-- list, bare item name) a line can still be too long. Then: drop " over
-- {replacedName}" from the clear line, then the remaining suffixes, then
-- cut the plain-text tail (never the item reference) and end it with "…".

local ELLIPSIS = "\226\128\166"

local function players(n)
  local t = {}
  for i = 1, n do t[i] = "Player" .. i .. " Surname" end
  return t
end

function TestFormat:test_r50_297_byte_clear_line_drops_over()
  -- The reviewer's 297-byte case (fp/p6_len.lua).
  local long = string.rep("X", 48)
  local e = ent("Abcdefghijkl Mnopqrstuvwx", "WARRIOR", "WARRIOR_FURY", 123.4,
    { replacedName = long .. "A + " .. long .. "B", buildStat = "SPELL_DAMAGE" })
  local v = verdict({ bySpec = { e }, unchecked = players(30), unscored = true, poorFit = { "Someone Else" } })
  v.item = F.item({ name = long .. "C", link = "|cffa335ee|Hitem:12345::::::::60:1491::::::|h[" .. long .. "C]|h|r" })
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
  lu.assertEquals(lines, {
    "[NeedSense] [" .. long .. "C] — Abcdefghijkl Mnopqrstuvwx (Warrior, spell damage build) +123%"
      .. " (couldn't check: 30 players) (has an effect not scored)" })
end

-- A realistic Forever line: item link, two-part names, a two-hander over a
-- main-hand + off-hand pair, one unchecked player, an unscored effect.
local REAVER = "|cff0070dd|Hitem:13361::::::::60:1491:::::::|h[Skullforge Reaver]|h|r"
local function reaver(unchecked)
  local e = ent("Thoradin Ironbrand", "WARRIOR", "WARRIOR_FURY", 38.2,
    { replacedName = "Blackhand Doomsaw + Quel'Serrar Replica Blade", buildStat = "SPELL_DAMAGE" })
  if type(unchecked) == "string" then unchecked = { unchecked } end
  local v = verdict({ bySpec = { e }, unchecked = unchecked, unscored = true })
  v.item = F.item({ name = "Skullforge Reaver", link = REAVER })
  return v
end

local function reaverLine(link, unchecked)
  return "[NeedSense] " .. link .. " — Thoradin Ironbrand (Warrior, spell damage build) +38% over"
    .. " Blackhand Doomsaw + Quel'Serrar Replica Blade (couldn't check: " .. unchecked .. ") (has an effect not scored)"
end

function TestFormat:test_r50_realistic_lines_at_the_limit_are_kept()
  -- 254 and 255 bytes: returned as built, link and all.
  for _, name in ipairs({ "Mirelle Duskwhispe", "Mirelle Duskwhisper" }) do
    local lines = ns.Format.Verdict(reaver(name), F.data)
    lu.assertEquals(lines, { reaverLine(REAVER, name) })
    lu.assertEquals(#lines[1], 236 + #name)
  end
  -- 259 bytes: the R14 steps still come first (here, collapsing the
  -- unchecked list is enough); the link and " over ..." stay
  local lines = ns.Format.Verdict(reaver({ "Mirelle Duskwhisper", "Al" }), F.data)
  lu.assertEquals(#reaverLine(REAVER, "Mirelle Duskwhisper, Al"), 259)
  lu.assertEquals(lines, { reaverLine(REAVER, "2 players") })
end

function TestFormat:test_r50_suffixes_go_after_over()
  -- Dropping " over ..." is not enough: the suffixes go too.
  local e = ent("Thoradin Ironbrand", "WARRIOR", "WARRIOR_FURY", 38.2, { replacedName = string.rep("R", 60) })
  local v = verdict({ bySpec = { e }, unchecked = players(3), unscored = true })
  v.item = F.item({ name = string.rep("N", 150), link = "[" .. string.rep("N", 150) .. "]" })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [" .. string.rep("N", 150) .. "] — Thoradin Ironbrand (Warrior-Fury) +38%" })
end

function TestFormat:test_r50_cuts_the_plain_tail_last()
  -- An item name so long that even the bare entry does not fit: the tail
  -- after the item reference is cut at a character boundary (the dash is
  -- 3 bytes) and ends with an ellipsis.
  local e = ent("Kaelith", "ROGUE", "ROGUE_COMBAT", 21.6, { replacedName = "Thrash Blade" })
  local function cut(n)
    local v = verdict({ bySpec = { e }, unchecked = { "Zed" }, unscored = true })
    v.item = F.item({ name = string.rep("X", n), link = "[" .. string.rep("X", n) .. "]" })
    local lines = ns.Format.Verdict(v, F.data)
    checkLines(lines)
    return lines[1]
  end
  -- 230 X: the tail is cut inside the player name
  lu.assertEquals(cut(230), "[NeedSense] [" .. string.rep("X", 230) .. "] — Kae" .. ELLIPSIS)
  lu.assertEquals(#cut(230), 255)
  -- 236 X: byte 252 falls inside the dash, so the cut backs off to before it
  lu.assertEquals(cut(236), "[NeedSense] [" .. string.rep("X", 236) .. "] " .. ELLIPSIS)
  -- an item reference that cannot fit at all is plain text too: cut it
  local l = cut(260)
  lu.assertEquals(l, "[NeedSense] [" .. string.rep("X", 239) .. ELLIPSIS)
end

function TestFormat:test_r50_every_outcome_fits()
  -- Long names everywhere, every outcome: each line fits and is prefixed.
  local function e(i) return ent(string.rep("P", 40) .. i, "MAGE", "MAGE_FROST", 20 - i,
    { replacedName = string.rep("R", 80), buildStat = i == 3 and "SPELL_DAMAGE" or nil }) end
  local item = F.item({ name = string.rep("I", 240), link = "|cff|Hitem:1|h[" .. string.rep("I", 240) .. "]|h|r" })
  for _, outcome in ipairs({ "clear", "close", "split", "none" }) do
    local v = verdict({ outcome = outcome, bySpec = { e(1), e(2) }, byBuild = { e(3) },
      unchecked = players(12), unscored = true, poorFit = players(5) })
    v.item = item
    local lines = ns.Format.Verdict(v, F.data)
    lu.assertTrue(#lines >= 1, outcome)
    checkLines(lines)
    for _, l in ipairs(lines) do lu.assertNil(l:find("|H", 1, true), outcome) end
  end
end

-- P46: a spec NeedSense had to guess (the player is role-unclear) gets a "?".
local function guessed(e) e.player.roleUnclear = true; return e end

function TestFormat:test_guessed_spec_marked_clear_close_split()
  lu.assertEquals(ns.Format.Verdict(verdict({ bySpec = { guessed(B()) } }), F.data), {
    "[NeedSense] [Gutgore Ripper] — Grok (Shaman-Enh?) +19%" })
  local v = verdict({ outcome = "close", bySpec = { A(), guessed(B()) } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — close call: 1. Kaelith (Rogue-Combat) +22%",
    "[NeedSense] 2. Grok (Shaman-Enh?) +19%",
  })
  -- a build entry is unchanged even for a role-unclear player
  local bb = guessed(ent("Mira", "MAGE", "MAGE_FROST", 14.5, { buildStat = "SPELL_DAMAGE" }))
  v = verdict({ outcome = "split", bySpec = { guessed(A()) }, byBuild = { bb } })
  lu.assertEquals(ns.Format.Verdict(v, F.data), {
    "[NeedSense] [Gutgore Ripper] — by spec: Kaelith (Rogue-Combat?) +22%",
    "[NeedSense] by build: Mira (Mage, spell damage build) +15%",
  })
end

function TestFormat:test_guessed_spec_lines_still_fit()
  local e = guessed(ent(string.rep("P", 40), "MAGE", "MAGE_FROST", 20, { replacedName = string.rep("R", 80) }))
  local v = verdict({ bySpec = { e }, unchecked = players(12), unscored = true })
  v.item = F.item({ name = string.rep("I", 240), link = "[" .. string.rep("I", 240) .. "]" })
  local lines = ns.Format.Verdict(v, F.data)
  checkLines(lines)
end

function TestFormat:test_weights_origin_text()
  lu.assertEquals(ns.Format.WeightsOrigin({ name = "Pawn Forever", version = "1.4.0", date = "2026-12-01" }),
    "Stat weights: Pawn Forever 1.4.0 (1 Dec 2026)")
  lu.assertEquals(ns.Format.WeightsOrigin({ name = "Pawn Forever", version = "1.4.0", date = "2027-03-15" }),
    "Stat weights: Pawn Forever 1.4.0 (15 Mar 2027)")
end

function TestFormat:test_weights_origin_nil()
  lu.assertNil(ns.Format.WeightsOrigin(nil))
  lu.assertNil(ns.Format.WeightsOrigin({ name = "Pawn Forever", version = "1.4.0", date = "soon" }))
  lu.assertNil(ns.Format.WeightsOrigin({ name = "Pawn Forever", version = "1.4.0", date = "2026-13-01" }))
  lu.assertNil(ns.Format.WeightsOrigin({ name = "Pawn Forever", version = "1.4.0" }))
end

-- ===== Report link: the name hook =====
-- Two players named "Ash" and "Ashley" (one name is a prefix of the other),
-- one unchecked "Bram", one poor-fit "Ash".
local function closeCallVerdict()
  local ash = ent("Ash", "WARRIOR", "WARRIOR_FURY", 8.4)
  ash.player.guid = "g-ash"
  local ashley = ent("Ashley", "ROGUE", "ROGUE_COMBAT", 7.1)
  ashley.player.guid = "g-ashley"
  return verdict({ outcome = "close", bySpec = { ash, ashley }, unchecked = { "Bram" }, poorFit = { "Ash" } })
end

-- closeCallVerdict's lines as Format.Verdict gave them before the hook existed.
local EXPECTED_CLOSE_CALL_LINES = {
  "[NeedSense] [Gutgore Ripper] — close call: 1. Ash (Warrior-Fury) +8%",
  "[NeedSense] 2. Ashley (Rogue-Combat) +7% (couldn't check: Bram) (poor stat fit: Ash)",
}

function TestFormat:test_verdict_without_hook_is_unchanged()
  lu.assertEquals(ns.Format.Verdict(closeCallVerdict(), F.data), EXPECTED_CLOSE_CALL_LINES)
end

-- A hook that shows what it was given: a player table by its GUID, a name
-- string lower-cased (so the name itself never comes back).
local function angle(x)
  if type(x) == "table" then return "<" .. x.guid .. ">" end
  return "<" .. x:lower() .. ">"
end

function TestFormat:test_verdict_with_name_hook_has_no_names()
  local lines = ns.Format.Verdict(closeCallVerdict(), F.data, angle)
  local all = table.concat(lines, "\n")
  lu.assertNotStrContains(all, "Ashley")
  lu.assertNotStrContains(all, "Ash ")
  lu.assertStrContains(all, "<g-ash>")
  lu.assertStrContains(all, "<bram>")
  lu.assertEquals(lines, {
    "[NeedSense] [Gutgore Ripper] — close call: 1. <g-ash> (Warrior-Fury) +8%",
    "[NeedSense] 2. <g-ashley> (Rogue-Combat) +7% (couldn't check: <bram>) (poor stat fit: <ash>)",
  })
end

-- Final review F8: fail closed. A hook that gives nothing for a player (a table
-- or a name string) never lets the real name through: the line says "a player".
function TestFormat:test_name_hook_giving_nothing_says_a_player()
  local function partial(x) -- knows Ashley's table and the name "Bram" only
    if type(x) == "table" then return x.guid == "g-ashley" and "<g-ashley>" or nil end
    return x == "Bram" and "<bram>" or nil
  end
  local lines = ns.Format.Verdict(closeCallVerdict(), F.data, partial)
  lu.assertEquals(lines, {
    "[NeedSense] [Gutgore Ripper] \226\128\148 close call: 1. a player (Warrior-Fury) +8%",
    "[NeedSense] 2. <g-ashley> (Rogue-Combat) +7% (couldn't check: <bram>) (poor stat fit: a player)",
  })
  -- a hook that gives nothing for anyone
  local all = table.concat(ns.Format.Verdict(closeCallVerdict(), F.data, function() return nil end), "\n")
  for _, name in ipairs({ "Ash", "Bram" }) do lu.assertNotStrContains(all, name) end
  -- without a hook the lines are as before
  lu.assertEquals(ns.Format.Verdict(closeCallVerdict(), F.data), EXPECTED_CLOSE_CALL_LINES)
end

-- Every place a line names a player: the clear line in its three forms, the
-- split's spec and build sides, the none line's suffixes.
function TestFormat:test_name_hook_reaches_every_outcome()
  local function named(gain, extra)
    local e = ent("Ashley", "ROGUE", "ROGUE_COMBAT", gain, extra)
    e.player.guid = "g-ashley"
    return e
  end
  local build = ent("Ashley", "MAGE", "MAGE_FROST", 14.5, { buildStat = "SPELL_DAMAGE" })
  build.player.guid = "g-ashley"
  local cases = {
    verdict({ bySpec = { named(0, { emptySlot = true, zeroCurrent = true, replacedName = "Thrash Blade" }) } }),
    verdict({ bySpec = { named(0, { emptySlot = true }) } }),
    verdict({ bySpec = { named(21.6, { replacedName = "Thrash Blade" }) }, unchecked = { "Ashley" } }),
    verdict({ outcome = "split", bySpec = { named(21.6) }, byBuild = { build }, poorFit = { "Ashley" } }),
    verdict({ outcome = "none", unchecked = { "Ashley" }, poorFit = { "Ashley" } }),
  }
  for i, v in ipairs(cases) do
    local all = table.concat(ns.Format.Verdict(v, F.data, angle), "\n")
    lu.assertNotStrContains(all, "Ashley", false, "case " .. i)
    lu.assertStrContains(all, i == 5 and "<ashley>" or "<g-ashley>", false, "case " .. i)
  end
end

-- The hooked lines are the lines the names chose: tokens far longer than the
-- names do not drop entries or collapse the unchecked list, and the last
-- step's byte cut never splits a token.
function TestFormat:test_name_hook_keeps_the_lines_the_names_chose()
  local token = "<" .. string.rep("t", 100) .. ">"
  local long = function() return token end
  local v = verdict({ outcome = "close", bySpec = { A(), B(), C() }, unchecked = { "Zed", "Yan" }, poorFit = names10() })
  lu.assertEquals(ns.Format.Verdict(v, F.data, long), {
    "[NeedSense] [Gutgore Ripper] — close call: 1. " .. token .. " (Rogue-Combat) +22%",
    "[NeedSense] 2. " .. token .. " (Shaman-Enh) +19%",
    "[NeedSense] 3. " .. token .. " (Mage-Frost) +19% (couldn't check: " .. token .. ", " .. token .. ")",
  })
  -- test_r50_cuts_the_plain_tail_last's 230-X item: the named line is cut inside the name
  v = verdict({ bySpec = { A() }, unchecked = { "Zed" }, unscored = true })
  v.item = F.item({ name = string.rep("X", 230), link = "[" .. string.rep("X", 230) .. "]" })
  lu.assertEquals(ns.Format.Verdict(v, F.data, long), {
    "[NeedSense] [" .. string.rep("X", 230) .. "] — " .. token .. " (Rogue-Combat) +22%" })
end
