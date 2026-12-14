local lu = require("luaunit")

-- The Loot page (UI/LootPage.lua, design 6.7 to 6.9): its model, the Post and Copy
-- texts, the Post button's rules and the page's rows. The saved runs are written
-- straight into NeedSenseDB.loot (the shape Game/LootLog.lua documents); Clear runs
-- the real LootLog writer. Names and GUIDs are invented.
TestLootPage = {}

local SELF, ZED, KAE, GRO = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003", "Player-1-00000004"
local DASH = "\226\128\148" -- the em dash between an item and its winner
local OLD_ARROW = "\226\134\146" -- U+2192, which advice saved before 2026-12-08 holds; the game font has no glyph for it
local DOT = "\194\183"

local function member(unit, guid, first, class)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, leader = unit == "player" }
end

local function link(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local RIPPER, PANTS, CLOAK, RING = link(70001, "Gutgore Ripper"), link(6540, "Willow Pants"),
  link(70011, "Thornweave Cloak"), link(70012, "Band of Dim Embers")

local function row(guid, name, class, pct, extra)
  local r = { guid = guid, name = name, class = class, gainPct = pct, canUse = true, guess = false, emptySlot = false }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

local function choice(name, class, what, roll) return { name = name, class = class, choice = what, roll = roll } end

-- Maraudon: Celebras (rolls 1 and 2), trash (3), Landslide (4); an older Zul'Farrak run.
local function fixtureRuns()
  local newest = {
    instance = "Maraudon", startedAt = WOW.epoch, bosses = { [425] = "Celebras the Cursed", [426] = "Landslide" },
    finished = {}, rolls = {
      { handle = 100, itemLink = RIPPER, bop = true, encounterID = 425, openedAt = WOW.epoch, done = true, winner = ZED,
        choices = { [ZED] = choice("Zed", "WARRIOR", "need", 46), [KAE] = choice("Kaelith", "MAGE", "greed", 12),
          [SELF] = choice("Leaf", "DRUID", "pass") },
        said = "Kaelith is the best fit (+22%) / then Grok (+19%)",
        gains = { row(ZED, "Zed", "WARRIOR", 2), row(KAE, "Kaelith", "MAGE", 22), row(GRO, "Grok", "SHAMAN", 19),
          row(SELF, "Leaf", "DRUID", nil) },
        marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 2, best = { guid = KAE, name = "Kaelith", gainPct = 22 } } } },
      { handle = 101, itemLink = PANTS, bop = false, encounterID = 425, openedAt = WOW.epoch, done = true, winner = SELF,
        choices = { [ZED] = choice("Zed", "WARRIOR", "need", 40), [SELF] = choice("Leaf", "DRUID", "greed", 55) },
        said = "nobody gains from this",
        gains = { row(ZED, "Zed", "WARRIOR", -4), row(KAE, "Kaelith", "MAGE", nil, { emptySlot = true }),
          row(SELF, "Leaf", "DRUID", nil) },
        marks = { [ZED] = { type = "NEED_ON_GREED" } } },
      { handle = 102, itemLink = CLOAK, bop = true, encounterID = 0, openedAt = WOW.epoch, done = true, winner = KAE,
        choices = { [KAE] = choice("Kaelith", "MAGE", "greed", 30) },
        gains = { row(KAE, "Kaelith", "MAGE", 5) } },
      { handle = 103, itemLink = RING, bop = true, encounterID = 426, openedAt = WOW.epoch, done = true,
        choices = { [ZED] = choice("Zed", "WARRIOR", "pass") },
        gains = { row(KAE, "Kaelith", "MAGE", 7), row(ZED, "Zed", "WARRIOR", nil) } },
    },
  }
  local older = {
    instance = "Zul'Farrak", startedAt = WOW.epoch - 86400, bosses = { [7] = "Gahz'rilla" }, finished = {},
    rolls = { { handle = 50, itemLink = CLOAK, bop = true, encounterID = 7, done = true, winner = ZED,
      choices = { [ZED] = choice("Zed", "WARRIOR", "need", 90) } } },
  }
  return { older, newest }
end

function TestLootPage:setUp()
  self.ns = WOW.boot(function()
    WOW.group = { raid = false, members = {
      member("player", SELF, "Leaf", "DRUID"),
      member("party1", ZED, "Zed", "WARRIOR"),
      member("party2", KAE, "Kaelith", "MAGE"),
    } }
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  NeedSenseDB.loot.runs = fixtureRuns()
  WOW.printed = {}
end

local function newest() return NeedSenseDB.loot.runs[#NeedSenseDB.loot.runs] end

local function page() return NeedSenseHub.pages.loot end

local function shown(frames)
  local out = {}
  for _, f in ipairs(frames) do
    if f:IsShown() then out[#out + 1] = f end
  end
  return out
end

-- Model ---------------------------------------------------------------------------------

function TestLootPage:test_model_header_and_sections()
  local m = self.ns.LootPage.Model()
  lu.assertEquals(m.title, "Maraudon (Dec 2)")
  lu.assertEquals(m.summary, "4 rolls " .. DOT .. " 1 to you " .. DOT .. " cleared when you leave the group")
  lu.assertEquals(m.olderRuns, 1)
  local names, folded = {}, {}
  for i, s in ipairs(m.sections) do names[i], folded[i] = s.name, s.folded and true or false end
  lu.assertEquals(names, { "Landslide", "Celebras the Cursed", "Trash" }) -- newest boss first, Trash last
  lu.assertEquals(folded, { false, false, true })
end

function TestLootPage:test_model_roll_rows()
  local m = self.ns.LootPage.Model()
  local ripper, pants = m.sections[2].rolls[1], m.sections[2].rolls[2]
  lu.assertEquals(ripper.item, RIPPER)
  lu.assertEquals(ripper.said, "NeedSense: Kaelith is the best fit (+22%)") -- the first line, labelled
  lu.assertEquals(ripper.winner, { name = "Zed", choice = "need", roll = 46, gainText = "+2%" })
  lu.assertEquals(#ripper.marks, 1)
  lu.assertEquals(ripper.marks[1].text, "Needed at most +2% while Kaelith gained at least +22%")
  lu.assertEquals(ripper.marks[1].name, "Zed")
  -- every other player, with the choice when known (a fair Need has no mark); unchecked player: "?"
  lu.assertEquals(ripper.others, "Kaelith +22% (Greed), Grok +19%, Leaf ? (Pass)")
  -- BoE: its advice shows like any other roll's (owner decision 2026-12-07)
  lu.assertEquals(pants.said, "NeedSense: nobody gains from this")
  lu.assertEquals(pants.winner.gainText, "?") -- Leaf, unchecked
  lu.assertEquals(pants.marks[1].text, "Needed when it was no upgrade for anyone")
  lu.assertEquals(pants.others, "Kaelith empty slot, Zed -4% (Need)") -- an empty slot is not "?"
  -- no winner
  local ring = m.sections[1].rolls[1]
  lu.assertNil(ring.winner)
  lu.assertEquals(ring.result, "Everyone passed")
  lu.assertEquals(ring.marks, {})
  lu.assertNil(ring.said)
  lu.assertEquals(ring.others, "Kaelith +7%, Zed ? (Pass)")
  -- trash
  lu.assertEquals(m.sections[3].rolls[1].winner.gainText, "+5%")
end

-- Task 11 fix: a name comes from the current roster first, else the name stored with
-- the choice (a shared record carries the sender's), else "?".
function TestLootPage:test_names_prefer_roster_then_stored_then_unknown()
  local BRAM, GONE = "Player-1-00000007", "Player-1-00000006" -- neither is in the group now
  local rolls = newest().rolls
  rolls[1].choices[ZED].name = "Zed-Old" -- the roster says "Zed"
  rolls[3].shared, rolls[3].gains, rolls[3].winner = true, nil, BRAM
  rolls[3].choices = { [BRAM] = choice("Bram", nil, "need", 61), [GONE] = choice(nil, nil, "greed", 12) }
  local m = self.ns.LootPage.Model()
  lu.assertEquals(m.sections[2].rolls[1].winner.name, "Zed")
  local trash = m.sections[3].rolls[1]
  lu.assertEquals(trash.winner.name, "Bram")
  lu.assertEquals(trash.others, "? ? (Greed)")
  lu.assertStrContains(table.concat(self.ns.LootPage.PostLines(), "\n"), "Trash: " .. CLOAK .. " " .. DASH .. " Bram")
  lu.assertStrContains(self.ns.LootPage.CopyText(), "- Thornweave Cloak: Bram (Need 61, ?). ? ? (Greed).")
end

-- Task 8: the page words each mark from the offense the log recorded (Format.MarkText), one record per type and why.
-- The Gains row disagrees with every mark on purpose (the roller's stored row says +2%): the page never reads it.
function TestLootPage:test_mark_texts_follow_the_offense()
  local Format = self.ns.Format
  local rolls = newest().rolls
  local cases = {
    { { type = "BIGGER_UPGRADE", rollerGain = 0, best = { guid = KAE, name = "Kaelith", gainPct = 22 } },
      "Needed at most +0% while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", best = { guid = KAE, name = "Kaelith", gainPct = 22 } },
      "Needed while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", why = "armor", best = { guid = KAE, name = "Kaelith", gainPct = 22 } },
      "Needed lighter armor while Kaelith, who wears it, gained at least +22%" },
    { { type = "BIGGER_UPGRADE", why = "fit", rollerGain = 0, best = { guid = KAE, name = "Kaelith", gainPct = 22 } },
      "Needed a poor fit for their class while Kaelith gained at least +22%" },
    { { type = "BIGGER_UPGRADE", best = { guid = KAE, name = "Kaelith", emptySlot = true } },
      "Needed over Kaelith's empty slot" },
    { { type = "BIGGER_UPGRADE", best = { guid = KAE, name = "Kaelith", zeroCurrent = true } },
      "Needed over Kaelith's item with no useful stats" },
    { { type = "NEED_ON_GREED" }, "Needed when it was no upgrade for anyone" },
    { { type = "TWO_SPECS" }, "Needed for two specs in one run" },
  }
  for i, case in ipairs(cases) do
    local mark, want = case[1], case[2]
    rolls[1].marks = { [ZED] = mark }
    local marks = self.ns.LootPage.Model().sections[2].rolls[1].marks
    lu.assertEquals(#marks, 1, "case " .. i)
    lu.assertEquals(marks[1].text, Format.MarkText(mark), "case " .. i)
    lu.assertEquals(marks[1].text, want, "case " .. i)
  end
end

-- Pardoning an offense deletes it from the reputation store only: the Loot page keeps the mark (design: the page is
-- the record of that roll, not of the tracker).
function TestLootPage:test_mark_stays_after_pardon()
  local store = self.ns.RepTracker.Store()
  local mark = newest().rolls[1].marks[ZED]
  lu.assertTrue(self.ns.RepStore.Record(store, ZED, "Zed", "WARRIOR",
    { type = mark.type, itemName = "Gutgore Ripper", best = mark.best, won = true }, WOW.epoch))
  lu.assertEquals(#store.players[ZED].offenses, 1)
  lu.assertTrue(self.ns.RepStore.Pardon(store, ZED, 1))
  lu.assertNil(store.players[ZED], "pardoned out of the store")
  local marks = self.ns.LootPage.Model().sections[2].rolls[1].marks
  lu.assertEquals(#marks, 1)
  lu.assertEquals(marks[1].text, "Needed at most +2% while Kaelith gained at least +22%")
  lu.assertEquals(newest().rolls[1].marks[ZED], mark, "the log's mark is untouched")
end

-- Final review 3: a player who can't use the item but chose (a losing Need) still shows, with their choice; one who
-- can't use it and chose nothing stays out.
function TestLootPage:test_others_show_a_chooser_who_cannot_use_the_item()
  local rolls = newest().rolls
  rolls[1].gains[3] = row(GRO, "Grok", "SHAMAN", nil, { canUse = false })
  rolls[1].choices[GRO] = choice("Grok", "SHAMAN", "need", 7)
  rolls[4].gains[#rolls[4].gains + 1] = row(SELF, "Leaf", "DRUID", nil, { canUse = false }) -- no choice
  local m = self.ns.LootPage.Model()
  lu.assertEquals(m.sections[2].rolls[1].others, "Kaelith +22% (Greed), Grok can't use (Need), Leaf ? (Pass)")
  lu.assertEquals(m.sections[1].rolls[1].others, "Kaelith +7%, Zed ? (Pass)")
  lu.assertStrContains(self.ns.LootPage.CopyText(), "Grok can't use (Need)")
  for _, line in ipairs(self.ns.LootPage.PostLines()) do lu.assertNil(line:find("Grok", 1, true), "never in Post") end
end

function TestLootPage:test_model_unassigned_rolls_sit_before_trash()
  newest().rolls[4].encounterID = nil
  local names = {}
  for i, s in ipairs(self.ns.LootPage.Model().sections) do names[i] = s.name end
  lu.assertEquals(names, { "Celebras the Cursed", "Other", "Trash" })
end

function TestLootPage:test_model_without_runs()
  NeedSenseDB.loot.runs = {}
  local m = self.ns.LootPage.Model()
  lu.assertEquals(m.sections, {})
  lu.assertEquals(m.olderRuns, 0)
  lu.assertEquals(self.ns.LootPage.PostLines(), {})
  lu.assertEquals(self.ns.LootPage.CopyText(), "")
end

-- Post and Copy texts ----------------------------------------------------------------------

function TestLootPage:test_post_lines_format_and_limits()
  local P = "[NeedSense recap] "
  lu.assertEquals(self.ns.LootPage.PostLines(), {
    P .. "Celebras the Cursed: " .. RIPPER .. " " .. DASH .. " Zed, " .. PANTS .. " " .. DASH .. " Leaf",
    P .. "Landslide: " .. RING .. " " .. DASH .. " everyone passed",
    P .. "Trash: " .. CLOAK .. " " .. DASH .. " Kaelith",
  })
  for _, line in ipairs(self.ns.LootPage.PostLines()) do
    lu.assertFalse(line:find("Needed", 1, true) ~= nil, "no marks")
    lu.assertFalse(line:find("%%") ~= nil, "no gains")
    lu.assertNil(line:find("(Need)", 1, true), "no choices beyond the winner's name")
    lu.assertNil(line:find("(Pass)", 1, true))
  end
  -- entries that don't fit become "+N more"; every line is under 255 bytes
  local long = {}
  for i = 1, 12 do
    long[i] = { handle = 200 + i, itemLink = link(80000 + i, "A Very Long Item Name Number " .. i .. " Of The Deep"),
      bop = true, encounterID = 425, done = true, winner = ZED,
      choices = { [ZED] = choice("Zed", "WARRIOR", "need", i) } }
  end
  newest().rolls = long
  local lines = self.ns.LootPage.PostLines()
  lu.assertEquals(#lines, 1)
  lu.assertTrue(#lines[1] < 255, "length " .. #lines[1])
  local shownCount = select(2, lines[1]:gsub(DASH, ""))
  local more = tonumber(lines[1]:match("%+(%d+) more$"))
  lu.assertNotNil(more)
  lu.assertEquals(shownCount + more, 12)
  lu.assertTrue(shownCount >= 1)
end

-- Over six sections, the oldest bosses are the ones left out (counted on the first line): right after the last boss,
-- the newest are what the group wants to see. The rest keep their order, Trash last.
function TestLootPage:test_post_lines_cap_at_six_keeps_the_newest()
  local rolls = {}
  local bosses = {}
  for i = 1, 9 do
    bosses[500 + i] = "Boss " .. i
    rolls[i] = { handle = 300 + i, itemLink = link(81000 + i, "Item " .. i), bop = true, encounterID = 500 + i,
      done = true, winner = ZED, choices = { [ZED] = choice("Zed", "WARRIOR", "need", i) } }
  end
  rolls[10] = { handle = 310, itemLink = link(81010, "Item 10"), bop = true, encounterID = 0, done = true,
    winner = ZED, choices = { [ZED] = choice("Zed", "WARRIOR", "need", 10) } }
  newest().rolls, newest().bosses = rolls, bosses
  local lines = self.ns.LootPage.PostLines()
  local function line(name, i)
    return "[NeedSense recap] " .. name .. ": " .. link(81000 + i, "Item " .. i) .. " " .. DASH .. " Zed"
  end
  lu.assertEquals(lines, {
    "[NeedSense recap] +5 earlier",
    line("Boss 6", 6), line("Boss 7", 7), line("Boss 8", 8), line("Boss 9", 9), line("Trash", 10),
  })
  -- six sections or fewer: every one, oldest first, nothing counted
  for i = 1, 4 do table.remove(rolls, 1) end
  lines = self.ns.LootPage.PostLines()
  lu.assertEquals(#lines, 6)
  lu.assertEquals(lines[1], line("Boss 5", 5))
  lu.assertEquals(lines[6], line("Trash", 10))
end

function TestLootPage:test_recap_prefix_is_not_the_peer_prefix()
  local prefix = "[NeedSense recap]"
  lu.assertNotEquals(prefix:sub(1, #"[NeedSense]"), "[NeedSense]")
  for _, line in ipairs(self.ns.LootPage.PostLines()) do
    lu.assertNotEquals(line:sub(1, #"[NeedSense]"), "[NeedSense]")
    lu.assertEquals(line:sub(1, #prefix), prefix)
  end
end

-- What another client's Announce does with a line from a roster member not known as a user: a "[NeedSense]" line
-- asks the group for a HELLO (P44, after a short wait), a recap line must not.
local function helloAfter(ns, text)
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(60)
  WOW.addonSent = {}
  WOW.fire("CHAT_MSG_PARTY", text, "Kaelith", "", "", "", "", 0, 0, "", 0, 1, KAE)
  WOW.advance(5) -- past any repair HELLO's wait
  local hellos = 0
  for _, m in ipairs(WOW.addonSent) do
    if m.msg:find("^HELLO") then hellos = hellos + 1 end
  end
  return hellos
end

function TestLootPage:test_recap_line_does_not_make_a_peer()
  lu.assertEquals(helloAfter(self.ns, "[NeedSense] Willow Pants: Zed"), 1, "positive control: a peer line is noticed")
end

function TestLootPage:test_recap_line_from_another_player_is_ignored_by_the_seen_guard()
  local line = self.ns.LootPage.PostLines()[1]
  lu.assertEquals(helloAfter(self.ns, line), 0)
end

function TestLootPage:test_copy_text_plain_no_marks()
  local text = self.ns.LootPage.CopyText()
  lu.assertEquals(text, table.concat({
    "Maraudon (Dec 2)",
    "Celebras the Cursed",
    "- Gutgore Ripper: Zed (Need 46, +2%). Kaelith +22% (Greed), Grok +19%, Leaf ? (Pass).",
    "- Willow Pants: Leaf (Greed 55, ?). Kaelith empty slot, Zed -4% (Need).",
    "Landslide",
    "- Band of Dim Embers: everyone passed. Kaelith +7%, Zed ? (Pass).",
    "Trash",
    "- Thornweave Cloak: Kaelith (Greed 30, +5%).",
  }, "\n"))
  lu.assertNil(text:find("|c", 1, true))
  lu.assertNil(text:find("|H", 1, true))
  lu.assertNil(text:find("|T", 1, true))
  lu.assertNil(text:find("Needed", 1, true))
  lu.assertNil(text:find("NeedSense", 1, true)) -- the advice is not a fact about the roll either
end

-- The Post button -----------------------------------------------------------------------

local function recapSent()
  local out = {}
  for _, s in ipairs(WOW.sent) do
    if s.msg:find("[NeedSense recap]", 1, true) then out[#out + 1] = s end
  end
  return out
end

function TestLootPage:test_post_sends_on_channel_with_announce_off()
  self.ns.Defaults.announce = false
  lu.assertTrue(self.ns.LootPage.Post())
  local sent = recapSent()
  lu.assertEquals(#sent, 3)
  for _, s in ipairs(sent) do lu.assertEquals(s.chatType, "PARTY") end
  lu.assertEquals(WOW.addonSent, {}) -- nothing hidden: marks and gains stay on screen
  for _, s in ipairs(WOW.sent) do lu.assertNil(s.msg:find("Needed", 1, true)) end
end

-- Final review 5: stored text (a boss name, a departed winner's sent name) never brings a "|" escape code or a
-- control character into SendChatMessage; only the item links carry "|".
function TestLootPage:test_post_sends_no_escape_codes_from_stored_names()
  local BRAM = "Player-1-00000007" -- not in the group: the stored name is the one shown
  local rolls = newest().rolls
  newest().bosses[425] = "Cele|cffff0000bras|r|TInterface/x:14|t\n" .. ("b"):rep(80)
  rolls[3].winner = BRAM
  rolls[3].choices = { [BRAM] = choice("Br|Hplayer:x|h[am]|h\r" .. ("n"):rep(80), nil, "need", 61) }
  lu.assertTrue(self.ns.LootPage.Post())
  local sent = recapSent()
  lu.assertEquals(#sent, 3)
  for _, s in ipairs(sent) do
    local rest = s.msg
    for _, l in ipairs({ RIPPER, PANTS, RING, CLOAK }) do rest = rest:gsub(l:gsub("%p", "%%%0"), "") end
    lu.assertNil(rest:find("|", 1, true), s.msg)
    lu.assertNil(rest:find("%c"), s.msg)
  end
  lu.assertStrContains(sent[1].msg, "[NeedSense recap] Celecffff0000brasrTInterface/x:14t" .. ("b"):rep(26) .. ": ")
  lu.assertStrContains(sent[3].msg, CLOAK .. " " .. DASH .. " BrHplayer:xh[am]h" .. ("n"):rep(31))
end

function TestLootPage:test_post_uses_the_raid_channel_in_a_raid()
  WOW.group.raid = true
  lu.assertTrue(self.ns.LootPage.Post())
  lu.assertEquals(recapSent()[1].chatType, "RAID")
end

function TestLootPage:test_post_without_group_or_rolls_sends_nothing()
  WOW.group = nil
  lu.assertFalse(self.ns.LootPage.Post())
  lu.assertEquals(WOW.sent, {})
  WOW.group = { raid = false, members = { member("player", SELF, "Leaf", "DRUID"), member("party1", ZED, "Zed", "WARRIOR") } }
  NeedSenseDB.loot.runs = {}
  lu.assertFalse(self.ns.LootPage.Post())
  lu.assertEquals(WOW.sent, {})
end

function TestLootPage:test_post_cooldown()
  local cooldown = self.ns.Defaults.recapPostCooldownSec
  self.ns.Hub.Show("Loot")
  local button = page().post
  lu.assertTrue(button:IsEnabled())
  button:Click()
  lu.assertEquals(#recapSent(), 3)
  lu.assertFalse(button:IsEnabled(), "disabled after a press")
  lu.assertFalse(self.ns.LootPage.Post(), "and refused by the function too")
  lu.assertEquals(#recapSent(), 3)
  WOW.advance(cooldown - 1)
  lu.assertFalse(self.ns.LootPage.Post())
  WOW.advance(2)
  lu.assertTrue(button:IsEnabled(), "re-enabled when the cooldown is over")
  lu.assertTrue(self.ns.LootPage.Post())
  lu.assertEquals(#recapSent(), 6)
end

function TestLootPage:test_copy_button_opens_a_preselected_popup()
  self.ns.Hub.Show("Loot")
  page().copy:Click()
  local popup = _G.NeedSenseLootCopy
  lu.assertNotNil(popup)
  lu.assertTrue(popup:IsShown())
  lu.assertEquals(popup.edit:GetText(), self.ns.LootPage.CopyText())
  lu.assertTrue(WOW.state(popup.edit).highlighted)
  lu.assertTrue(WOW.state(popup.edit).focused)
  lu.assertEquals(popup.label:GetText(), "Ctrl+C to copy")
  -- typing into it puts the text back
  popup.edit:SetText("changed")
  popup.edit:GetScript("OnTextChanged")(popup.edit, true)
  lu.assertEquals(popup.edit:GetText(), self.ns.LootPage.CopyText())
  -- Escape closes it
  local listed = false
  for _, name in ipairs(UISpecialFrames) do
    if name == "NeedSenseLootCopy" then listed = true end
  end
  lu.assertTrue(listed)
  popup.edit:GetScript("OnEscapePressed")(popup.edit)
  lu.assertFalse(popup:IsShown())
end

-- The page ---------------------------------------------------------------------------

function TestLootPage:test_clear_button_clears_log()
  self.ns.Hub.Show("Loot")
  lu.assertEquals(#NeedSenseDB.loot.runs, 2)
  page().clear:Click()
  lu.assertEquals(NeedSenseDB.loot.runs, {}) -- the real writer ran on the saved variable
  lu.assertEquals(#shown(page().rows), 0)
  lu.assertTrue(page().empty:IsShown())
end

function TestLootPage:test_page_draws_rows_marks_and_folds()
  self.ns.Hub.Show("Loot")
  local p = page()
  lu.assertEquals(p.title:GetText(), "Maraudon (Dec 2)")
  lu.assertTrue(p.summary:GetText():find("4 rolls", 1, true) ~= nil)
  local heads = shown(p.heads)
  lu.assertEquals(#heads, 4) -- Landslide, Celebras, Trash, and the older run
  lu.assertEquals(#shown(p.rows), 3) -- Trash is folded
  local rows = shown(p.rows)
  local ripper = rows[2]
  lu.assertEquals(ripper.item:GetText(), RIPPER)
  lu.assertEquals(ripper.said:GetText(), "NeedSense: Kaelith is the best fit (+22%)")
  lu.assertEquals(ripper.winner:GetText(), "Zed " .. DOT .. " Need 46 " .. DOT .. " +2%")
  lu.assertEquals(ripper.marks[1]:GetText(), "Zed: Needed at most +2% while Kaelith gained at least +22%")
  local function rgb(fs) local c = WOW.state(fs).textColor return { c[1], c[2], c[3] } end
  lu.assertEquals(rgb(ripper.marks[1]), { 1, 0.6, 0.2 })
  lu.assertEquals(ripper.others:GetText(), "Kaelith +22% (Greed), Grok +19%, Leaf ? (Pass)")
  lu.assertEquals(rgb(ripper.others), { self.ns.Theme.Color("dim") })
  -- unfolding Trash adds its row; a second click folds it again
  heads[3]:Click()
  lu.assertEquals(#shown(p.rows), 4)
  shown(p.heads)[3]:Click()
  lu.assertEquals(#shown(p.rows), 3)
  -- the older run is folded until opened
  shown(p.heads)[4]:Click()
  lu.assertEquals(#shown(p.rows), 4)
  lu.assertEquals(#shown(p.heads), 5) -- its own boss header appears
  lu.assertEquals(WOW.errors, {})
end

-- A raid: every player's gain stays reachable (the others line wraps and the row grows), in Copy too.
function TestLootPage:test_twelve_players_all_visible_on_page_and_in_copy()
  local gains, choices = {}, {}
  for i = 1, 12 do
    local guid, name = "Player-1-0000010" .. string.char(64 + i), "Raider" .. string.char(64 + i)
    gains[i] = row(guid, name, "WARRIOR", 30 - i)
    choices[guid] = choice(name, "WARRIOR", i % 2 == 0 and "need" or "greed", i)
  end
  newest().rolls = { { handle = 400, itemLink = RIPPER, bop = true, encounterID = 425, done = true, winner = nil,
    choices = choices, gains = gains } }
  local others = self.ns.LootPage.Model().sections[1].rolls[1].others
  self.ns.Hub.Show("Loot")
  local r = shown(page().rows)[1]
  for i = 1, 12 do
    local want = "Raider" .. string.char(64 + i) .. " +" .. (30 - i) .. "% (" .. (i % 2 == 0 and "Need" or "Greed") .. ")"
    lu.assertNotNil(others:find(want, 1, true), want)
    lu.assertNotNil(r.others:GetText():find(want, 1, true), "page: " .. want)
    lu.assertNotNil(self.ns.LootPage.CopyText():find(want, 1, true), "copy: " .. want)
  end
  local h = r.others:GetStringHeight()
  lu.assertTrue(h > 14, "the line wraps over several lines")
  lu.assertTrue(r:GetHeight() >= 16 + h, "and the row is as tall as its text")
end

function TestLootPage:test_item_hover_shows_the_tooltip()
  self.ns.Hub.Show("Loot")
  local row = shown(page().rows)[2]
  row.hit:GetScript("OnEnter")(row.hit)
  lu.assertEquals(WOW.tooltip.hyperlink, RIPPER)
  lu.assertTrue(WOW.tooltip.shown)
  row.hit:GetScript("OnLeave")(row.hit)
  lu.assertFalse(WOW.tooltip.shown)
  GameTooltip = nil -- a client without it: no error
  row.hit:GetScript("OnEnter")(row.hit)
  row.hit:GetScript("OnLeave")(row.hit)
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_page_redraws_on_log_change()
  self.ns.Hub.Show("Loot")
  local calls = 0
  local refresh = self.ns.Hub.Refresh
  self.ns.Hub.Refresh = function(...)
    calls = calls + 1
    return refresh(...)
  end
  self.ns.LootLog.Clear()
  lu.assertEquals(calls, 1)
  lu.assertEquals(#shown(page().rows), 0)
end

-- Final review 12: in a raid the log changes many times a second. Log-driven redraws are coalesced: the first after a
-- quiet second draws at once, the rest within that second become one redraw when it ends, drawn from the log as it
-- is then. Nothing is drawn or scheduled while the Loot page is not on screen.
function TestLootPage:test_log_redraws_coalesced_to_one_per_second()
  self.ns.Hub.Show("Loot")
  local calls = 0
  local refresh = self.ns.Hub.Refresh
  self.ns.Hub.Refresh = function(...)
    calls = calls + 1
    return refresh(...)
  end
  local function change() -- a real log write: Clear on a non-empty log
    NeedSenseDB.loot.runs = fixtureRuns()
    self.ns.LootLog.Clear()
  end
  change()
  lu.assertEquals(calls, 1, "the first change draws at once")
  WOW.advance(0.5)
  change()
  change()
  lu.assertEquals(calls, 1, "within the second: held back")
  NeedSenseDB.loot.runs = fixtureRuns() -- the log as it will be when the held redraw runs
  WOW.advance(0.49)
  lu.assertEquals(calls, 1)
  WOW.advance(0.01)
  lu.assertEquals(calls, 2, "one redraw for both")
  lu.assertTrue(#shown(page().rows) > 0, "drawn from the log as it is now")
  WOW.advance(5)
  lu.assertEquals(calls, 2)
  change()
  lu.assertEquals(calls, 3, "after a quiet second: at once again")
  WOW.advance(2)
  NeedSenseHub:Hide()
  change()
  WOW.advance(2)
  lu.assertEquals(calls, 3, "window closed: nothing")
  self.ns.Hub.Show("Group")
  change()
  WOW.advance(2)
  lu.assertEquals(calls, 3, "another page shown: nothing")
end

function TestLootPage:test_slash_loot_opens_page()
  lu.assertTrue(WOW.slash("/ns loot"))
  lu.assertTrue(NeedSenseHub:IsShown())
  lu.assertTrue(page():IsShown())
  lu.assertFalse(NeedSenseHub.pages.group:IsShown())
  lu.assertEquals(NeedSenseHub.pageTitle:GetText(), "Loot")
end

function TestLootPage:test_hub_lists_loot_between_group_and_about()
  self.ns.Hub.Show()
  local nav = {}
  for i, item in ipairs(NeedSenseHub.nav) do nav[i] = item:GetText() end
  lu.assertEquals(nav, { "Group", "Loot", "Reputation", "About" })
end

-- Report links and Past runs (report-link design 3) --------------------------------------------------------------

-- A nameless copy of `run`, as the loot log keeps one (Report.NamelessRun, plus copiedAt).
local function pastCopy(ns, run, at)
  local c = ns.Report.NamelessRun(run)
  c.copiedAt = at or WOW.epoch
  return c
end

local function heads() return shown(page().heads) end

local function headTexts()
  local out = {}
  for i, h in ipairs(heads()) do out[i] = h.label:GetText() end
  return out
end

-- Unfolds every heading on the page.
local function unfoldAll()
  local clicked = true
  while clicked do
    clicked = false
    for _, h in ipairs(heads()) do
      if h.label:GetText():sub(1, 2) == "+ " then
        h:Click()
        clicked = true
        break
      end
    end
  end
end

local function titleOf(url)
  local v = url:match("[?&]title=([^&]*)")
  return v and (v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function TestLootPage:test_every_roll_row_has_a_report_link()
  NeedSenseDB.loot.past = { pastCopy(self.ns, fixtureRuns()[2]) }
  self.ns.Hub.Show("Loot")
  local texts = headTexts()
  lu.assertEquals(texts[#texts], "+ Past runs (1)") -- after the older runs, folded
  unfoldAll()
  local rows = shown(page().rows)
  lu.assertEquals(#rows, 9) -- the current run's 4, the older run's 1, the past run's 4
  for i, r in ipairs(rows) do
    local item = r.item:GetText()
    lu.assertTrue(r.report:IsShown(), item)
    lu.assertEquals(r.report:GetText(), "Report")
    local at = WOW.state(r.report).point
    lu.assertEquals({ at[1], at[3] }, { "TOPRIGHT", "TOPRIGHT" }) -- at the row's top right
    lu.assertIs(at[2], r)
    local x = WOW.state(r.winner).point[4]
    lu.assertTrue(x + r.winner:GetWidth() <= r:GetWidth() - r.report:GetWidth(), "the winner text leaves room, row " .. i)
    r.report:Click()
    lu.assertTrue(NeedSenseReport:IsShown())
    lu.assertEquals(NeedSenseReport.title:GetText(), "Report this grading")
    NeedSenseReport.make:Click()
    lu.assertEquals(titleOf(NeedSenseReport.url:GetText()),
      "Graded wrong: " .. item:match("%[(.-)%]") .. " (" .. item:match("item:(%d+)") .. ")", "row " .. i)
  end
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_past_runs_show_player_numbers_and_no_marks()
  local R = self.ns.Report
  local runs = fixtureRuns()
  local older, newest = runs[1], runs[2]
  newest.rolls[1].saidNameless = R.TOKEN_OPEN .. KAE .. R.TOKEN_CLOSE .. " is the best fit (+22%) / then "
    .. R.TOKEN_OPEN .. GRO .. R.TOKEN_CLOSE .. " (+19%)"
  NeedSenseDB.loot.past = { pastCopy(self.ns, older, WOW.epoch - 3600), pastCopy(self.ns, newest, WOW.epoch) }
  NeedSenseDB.loot.runs = {} -- the group broke up
  self.ns.Hub.Show("Loot")
  lu.assertTrue(page().empty:IsShown())
  lu.assertEquals(headTexts(), { "+ Past runs (2)" })
  lu.assertTrue(-WOW.state(heads()[1]).point[5] >= page().empty:GetStringHeight(), "drawn below the empty text")
  heads()[1]:Click()
  lu.assertEquals(headTexts(), { "- Past runs (2)", "+ Maraudon (Dec 2) " .. DOT .. " 4 rolls",
    "+ Zul'Farrak (Dec 1) " .. DOT .. " 1 roll" }) -- newest first, each folded
  heads()[2]:Click()
  local rows = shown(page().rows)
  lu.assertEquals(#rows, 4)
  local items, winners = {}, {}
  for i, r in ipairs(rows) do items[i], winners[i] = r.item:GetText(), r.winner:GetText() end
  lu.assertEquals(items, { RIPPER, PANTS, CLOAK, RING }) -- the run's own order
  lu.assertEquals(winners, { "Player 1 " .. DOT .. " Need 46 " .. DOT .. " +2%", "Player 4 " .. DOT .. " Greed 55 "
    .. DOT .. " ?", "Player 2 " .. DOT .. " Greed 30 " .. DOT .. " +5%", "Everyone passed" })
  lu.assertEquals(rows[1].said:GetText(), "NeedSense: Player 2 is the best fit (+22%)")
  lu.assertEquals(rows[1].others:GetText(), "Player 2 +22% (Greed), Player 3 +19%, Player 4 ? (Pass)")
  lu.assertEquals(rows[2].others:GetText(), "Player 2 empty slot, Player 1 -4% (Need)")
  for _, r in ipairs(rows) do
    for _, fs in ipairs(r.marks) do lu.assertFalse(fs:IsShown(), "no marks") end
    for _, fs in ipairs({ r.item, r.winner, r.said, r.others }) do
      local text = fs:IsShown() and fs:GetText() or ""
      for _, name in ipairs({ "Zed", "Kaelith", "Grok", "Leaf" }) do
        lu.assertNil(text:find(name, 1, true), text)
      end
    end
  end
  lu.assertEquals(WOW.errors, {})
end

-- Owner decision 2026-12-07: a BoE roll shows its advice under Past runs as under the current run, like a BoP roll,
-- as the reader sees it.
function TestLootPage:test_a_boe_roll_shows_its_advice_under_past_runs()
  local R = self.ns.Report
  local runs = fixtureRuns()
  runs[2].rolls[1].saidNameless = RIPPER .. " " .. DASH .. " " .. R.TOKEN_OPEN .. KAE
    .. R.TOKEN_CLOSE .. " (Mage-Frost) +22%"
  runs[2].rolls[2].saidNameless = "nobody gains from this"
  NeedSenseDB.loot.past = { pastCopy(self.ns, runs[2]) }
  self.ns.Hub.Show("Loot")
  unfoldAll()
  local function saids(item)
    local out = {}
    for _, r in ipairs(shown(page().rows)) do
      if r.item:GetText() == item then out[#out + 1] = r.said:IsShown() and r.said:GetText() or false end
    end
    return out
  end
  lu.assertEquals(saids(PANTS), { "NeedSense: nobody gains from this", "NeedSense: nobody gains from this" })
  lu.assertEquals(saids(RIPPER), { "NeedSense: Kaelith is the best fit (+22%)",
    "NeedSense: [Gutgore Ripper] " .. DASH .. " Player 2 (Mage-Frost) +22%" })
  lu.assertEquals(WOW.errors, {})
end

-- 2026-12-08: advice saved before then holds a right arrow (U+2192) after the item, which the game font draws as an
-- empty box. The page shows the em dash new advice uses, in the current run and under Past runs alike, and leaves
-- the saved text as it is.
function TestLootPage:test_advice_saved_with_the_old_arrow_shows_an_em_dash()
  local R = self.ns.Report
  local runs = fixtureRuns()
  local saved = "[Gutgore Ripper] " .. OLD_ARROW .. " Kaelith (Mage-Frost) +22% / then Grok (+19%)"
  runs[2].rolls[1].said = saved
  runs[2].rolls[1].saidNameless = RIPPER .. " " .. OLD_ARROW .. " " .. R.TOKEN_OPEN .. KAE
    .. R.TOKEN_CLOSE .. " (Mage-Frost) +22%"
  NeedSenseDB.loot.runs = runs
  NeedSenseDB.loot.past = { pastCopy(self.ns, runs[2]) }
  local pastSaid = NeedSenseDB.loot.past[1].rolls[1].said
  lu.assertStrContains(pastSaid, OLD_ARROW) -- control: the past copy holds the arrow too
  self.ns.Hub.Show("Loot")
  unfoldAll()
  local texts = {}
  for _, r in ipairs(shown(page().rows)) do
    if r.item:GetText() == RIPPER then texts[#texts + 1] = r.said:GetText() end
  end
  lu.assertEquals(texts, { "NeedSense: [Gutgore Ripper] " .. DASH .. " Kaelith (Mage-Frost) +22%",
    "NeedSense: [Gutgore Ripper] " .. DASH .. " Player 2 (Mage-Frost) +22%" })
  lu.assertEquals(newest().rolls[1].said, saved, "the saved advice is not rewritten")
  lu.assertEquals(NeedSenseDB.loot.past[1].rolls[1].said, pastSaid, "nor the past copy's")
  lu.assertEquals(WOW.errors, {})
end

-- Final review F2: a past copy's rows are built only when it is unfolded, once per copy (copies never change after
-- they are written); a copy that replaces it is built anew. Counted at the row builder, LootPage.PastRows.
function TestLootPage:test_past_rows_are_built_only_unfolded_and_once_per_copy()
  local runs = fixtureRuns()
  local zf, mar = pastCopy(self.ns, runs[1], WOW.epoch - 3600), pastCopy(self.ns, runs[2], WOW.epoch)
  NeedSenseDB.loot.past = { zf, mar }
  local P = self.ns.LootPage
  local built, rowsOf = {}, P.PastRows
  P.PastRows = function(c)
    built[#built + 1] = c
    return rowsOf(c)
  end
  local function click(label)
    for _, h in ipairs(heads()) do
      if h.label:GetText() == label then return h:Click() end
    end
    lu.fail("no heading " .. label)
  end
  -- every past copy folded: Model, Post, Copy and the page build no past rows
  lu.assertEquals(#P.Model().past, 2, "control: the copies are listed")
  P.PostLines()
  P.CopyText()
  self.ns.Hub.Show("Loot")
  lu.assertEquals(headTexts()[#headTexts()], "+ Past runs (2)")
  click("+ Past runs (2)")
  lu.assertEquals(#built, 0, "the copies are listed, each folded")
  -- unfolding a copy shows its rows, built once
  local before = #shown(page().rows)
  click("+ Maraudon (Dec 2) " .. DOT .. " 4 rolls")
  local items = {}
  for i, r in ipairs(shown(page().rows)) do
    if i > before then items[#items + 1] = r.item:GetText() end
  end
  lu.assertEquals(items, { RIPPER, PANTS, CLOAK, RING })
  lu.assertEquals(built, { mar })
  for _ = 1, 3 do P.Render(page()) end -- redraws, as the log's changes and the redraw timer make them
  lu.assertEquals(#P.Model(page().fold).past[1].rolls, 4)
  lu.assertEquals(built, { mar }, "redraws reuse the rows")
  -- a copy replaced by another (the same run copied again) is built anew; the folded one still is not
  local again = pastCopy(self.ns, runs[2], WOW.epoch)
  NeedSenseDB.loot.past = { zf, again }
  P.Render(page())
  lu.assertEquals(built, { mar, again })
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_copy_and_post_ignore_past_runs()
  local post, copyText = self.ns.LootPage.PostLines(), self.ns.LootPage.CopyText()
  local runs = fixtureRuns()
  NeedSenseDB.loot.past = { pastCopy(self.ns, runs[1]), pastCopy(self.ns, runs[2]) }
  lu.assertEquals(#self.ns.LootPage.Model().past, 2) -- control: the page has them
  lu.assertEquals(self.ns.LootPage.PostLines(), post)
  lu.assertEquals(self.ns.LootPage.CopyText(), copyText)
  -- with only past runs left there is nothing to post or copy
  NeedSenseDB.loot.runs = {}
  lu.assertEquals(self.ns.LootPage.PostLines(), {})
  lu.assertEquals(self.ns.LootPage.CopyText(), "")
  lu.assertFalse(self.ns.LootPage.Post())
  lu.assertEquals(WOW.sent, {})
  self.ns.Hub.Show("Loot")
  page().copy:Click()
  lu.assertStrContains(WOW.printed[#WOW.printed], "Nothing to copy yet.")
end

-- Stale rows (Task 5 review): the page redraws at most once a second, so a row can be clicked after the log changed
-- under it. A Report link finds its roll in the log by identity when clicked, so a trim (recapMaxRolls), a shared
-- record put in mid-run (Merge), a Clear or a prune inside that second never make it report another roll; a roll or
-- past run that has left the log opens nothing.

local A, B, C, D, E = link(71001, "Alpha Blade"), link(71002, "Beta Boots"), link(71003, "Gamma Gloves"),
  link(71004, "Delta Drape"), link(71005, "Epsilon Edge")

-- A fresh log in a Maraudon group, filled through the client's roll events.
local function liveGroup()
  local ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.group = { raid = false, members = {
    member("player", SELF, "Leaf", "DRUID"),
    member("party1", ZED, "Zed", "WARRIOR"),
    member("party2", KAE, "Kaelith", "MAGE"),
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  return ns
end

local function openRoll(rollID, item)
  WOW.rolls[rollID] = { link = item, name = "item", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", rollID, 60000, 100 + rollID)
end

local function drawnItems()
  local out = {}
  for i, r in ipairs(shown(page().rows)) do out[i] = r.item:GetText() end
  return out
end

-- The `n`th shown row drawing `item` (the first by default).
local function rowFor(item, n)
  local seen = 0
  for _, r in ipairs(shown(page().rows)) do
    if r.item:GetText() == item then
      seen = seen + 1
      if seen == (n or 1) then return r end
    end
  end
end

local function graded(item) return "Graded wrong: " .. item:match("%[(.-)%]") .. " (" .. item:match("item:(%d+)") .. ")" end

-- Clicks a row's Report link and makes the link: its title, or nil when no box opened.
local function reportTitle(row)
  lu.assertNotNil(row, "no such row")
  if _G.NeedSenseReport then NeedSenseReport:Hide() end
  row.report:Click()
  if not (_G.NeedSenseReport and NeedSenseReport:IsShown()) then return nil end
  NeedSenseReport.make:Click()
  return titleOf(NeedSenseReport.url:GetText())
end

function TestLootPage:test_stale_row_after_a_trim_within_the_redraw_hold()
  local ns = liveGroup()
  lu.assertTrue(ns.Settings.Set("recapMaxRolls", 3))
  openRoll(1, A)
  openRoll(2, B)
  openRoll(3, C)
  ns.Hub.Show("Loot")
  unfoldAll()
  WOW.advance(2)
  openRoll(4, D) -- after a quiet second: drawn at once (Alpha trimmed)
  openRoll(5, E) -- inside the hold: not drawn yet (Beta trimmed)
  lu.assertEquals(drawnItems(), { B, C, D }, "control: the rows are a step behind the log")
  lu.assertEquals(reportTitle(rowFor(C)), graded(C))
  lu.assertEquals(reportTitle(rowFor(D)), graded(D))
  lu.assertNil(reportTitle(rowFor(B)), "Beta has left the log")
  WOW.advance(1)
  lu.assertEquals(drawnItems(), { C, D, E })
  lu.assertEquals(reportTitle(rowFor(E)), graded(E))
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_stale_row_after_a_merge_within_the_redraw_hold()
  local ns = liveGroup()
  openRoll(1, A)
  WOW.advance(10)
  openRoll(2, B)
  openRoll(3, C)
  ns.Hub.Show("Loot")
  unfoldAll()
  WOW.advance(2)
  openRoll(4, D) -- drawn at once
  -- inside the hold: another NeedSense user's record of a roll opened between Alpha and Beta goes in before Beta
  lu.assertEquals(ns.LootLog.Merge("Maraudon", { { handle = 900, itemLink = E, openedAt = WOW.epoch + 5, winner = ZED,
    choices = {} } }), 1)
  local live = {}
  for i, r in ipairs(NeedSenseDB.loot.runs[#NeedSenseDB.loot.runs].rolls) do live[i] = r.itemLink end
  lu.assertEquals(live, { A, E, B, C, D }, "control: put in mid-run")
  lu.assertEquals(drawnItems(), { A, B, C, D }, "control: not drawn yet")
  for _, item in ipairs({ A, B, C, D }) do lu.assertEquals(reportTitle(rowFor(item)), graded(item)) end
  lu.assertEquals(WOW.errors, {})
end

-- A finished boss dropping again is a reset: its new loot moves to a new run of the same name (LootLog's tie). The
-- row drawn under the old run reports the roll from the run holding it now.
function TestLootPage:test_stale_row_after_a_reset_moves_its_roll_within_the_redraw_hold()
  local ns = liveGroup()
  openRoll(1, A)
  WOW.fire("LOOT_HISTORY_UPDATE_DROP", 425, 101)
  WOW.fire("LOOT_ROLLS_COMPLETE", 101)
  WOW.advance(ns.Defaults.recapSettleSec + 1)
  lu.assertEquals(NeedSenseDB.loot.runs[1].finished, { [425] = true }, "control: Celebras is finished")
  ns.Hub.Show("Loot")
  unfoldAll()
  WOW.advance(2)
  openRoll(2, B) -- drawn at once, under the first run
  WOW.fire("LOOT_HISTORY_UPDATE_DROP", 425, 102) -- inside the hold: Celebras again, so Beta moves to a new run
  lu.assertEquals(#NeedSenseDB.loot.runs, 2)
  lu.assertEquals(NeedSenseDB.loot.runs[2].rolls[1].itemLink, B, "control: moved")
  lu.assertEquals(drawnItems(), { A, B }, "control: not drawn yet (Beta still under the first run's Other)")
  lu.assertEquals(reportTitle(rowFor(B)), graded(B))
  lu.assertEquals(reportTitle(rowFor(A)), graded(A))
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_stale_rows_after_a_clear_within_the_redraw_hold_open_nothing()
  local ns = liveGroup()
  NeedSenseDB.loot.past = { pastCopy(ns, fixtureRuns()[1]) } -- Zul'Farrak: the Cloak
  openRoll(1, A)
  ns.Hub.Show("Loot")
  unfoldAll()
  WOW.advance(2)
  openRoll(2, B) -- drawn at once
  page().clear:Click() -- inside the hold: not drawn yet
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(NeedSenseDB.loot.past, {})
  lu.assertEquals(drawnItems(), { A, B, CLOAK }, "control: the rows are a step behind the log")
  for _, item in ipairs({ A, B, CLOAK }) do lu.assertNil(reportTitle(rowFor(item)), item) end
  WOW.advance(1)
  lu.assertEquals(drawnItems(), {})
  lu.assertEquals(WOW.errors, {})
end

-- A past run's rows report from their stored copy, whose rolls never change: a prune keeps or drops whole copies.
function TestLootPage:test_stale_past_rows_after_a_prune_within_the_redraw_hold()
  local ns = liveGroup()
  ns.Defaults.reportPastRuns = 2
  local runs = fixtureRuns()
  local zf, mar = pastCopy(ns, runs[1], WOW.epoch - 7200), pastCopy(ns, runs[2], WOW.epoch - 3600)
  NeedSenseDB.loot.past = { zf, mar }
  openRoll(1, A)
  ns.Hub.Show("Loot")
  unfoldAll()
  WOW.advance(2)
  openRoll(2, B) -- drawn at once
  WOW.fire("GROUP_LEFT") -- inside the hold: the run is copied, and the oldest copy (Zul'Farrak) is pruned
  lu.assertEquals(#NeedSenseDB.loot.past, 2)
  lu.assertIs(NeedSenseDB.loot.past[1], mar, "control: Maraudon's copy kept")
  lu.assertEquals(drawnItems(), { A, B, RIPPER, PANTS, CLOAK, RING, CLOAK }, "control: the rows are a step behind")
  for _, item in ipairs({ RIPPER, PANTS, CLOAK, RING }) do
    lu.assertEquals(reportTitle(rowFor(item)), graded(item), "kept copy: " .. item)
  end
  lu.assertNil(reportTitle(rowFor(CLOAK, 2)), "pruned copy")
  lu.assertNil(reportTitle(rowFor(A)), "copied out of the current runs")
  lu.assertEquals(WOW.errors, {})
end

-- Master loot (master-loot design 6.6, 6.7) ------------------------------------------------

local SWORD, HELM = link(70021, "Blade of Ash"), link(70022, "Helm of Ash")
local GAVE = "As master looter: gave it to a player gaining at most +2% while Zed gained at least +30%"

-- Two awards in the newest run, as LootLog writes them: Zed, the master looter, gives the blade to Kaelith (+2%)
-- while he gains +30% himself (his mark), and the helm to himself.
local function addAwards()
  local rolls = newest().rolls
  rolls[#rolls + 1] = { handle = -1, master = true, looter = ZED, itemLink = SWORD, bop = true, openedAt = WOW.epoch,
    done = true, winner = KAE, choices = { [KAE] = { name = "Kaelith", class = "MAGE" } },
    gains = { row(ZED, "Zed", "WARRIOR", 30), row(KAE, "Kaelith", "MAGE", 2), row(SELF, "Leaf", "DRUID", nil) },
    marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 2, best = { guid = ZED, name = "Zed", gainPct = 30 },
      asLooter = true } } }
  rolls[#rolls + 1] = { handle = -2, master = true, looter = ZED, itemLink = HELM, bop = true, openedAt = WOW.epoch,
    done = true, winner = ZED, choices = { [ZED] = { name = "Zed", class = "WARRIOR" } },
    gains = { row(ZED, "Zed", "WARRIOR", 12), row(KAE, "Kaelith", "MAGE", nil, { canUse = false }) } }
end

local function sectionNamed(model, name)
  for _, s in ipairs(model.sections) do
    if s.name == name then return s end
  end
end

-- The number a past copy gives the winner of `item`.
local function wonBy(copy, item)
  for _, r in ipairs(copy.rolls) do
    if r.item == item then
      for _, p in ipairs(r.players) do
        if p.won then return p.n end
      end
    end
  end
end

function TestLootPage:test_master_winner_lines()
  addAwards()
  local model = self.ns.LootPage.Model()
  local other = sectionNamed(model, "Other")
  lu.assertEquals(other.rolls[1].winner, { name = "Kaelith", gainText = "+2%", master = "award" })
  lu.assertEquals(other.rolls[2].winner, { name = "Zed", gainText = "+12%", master = "self" })
  lu.assertNil(sectionNamed(model, "Celebras the Cursed").rolls[1].winner.master, "a roll")
  self.ns.Hub.Show("Loot")
  lu.assertEquals(rowFor(SWORD).winner:GetText(), "Kaelith " .. DOT .. " master loot " .. DOT .. " +2%")
  lu.assertEquals(rowFor(HELM).winner:GetText(), "Zed " .. DOT .. " master loot, to themselves " .. DOT .. " +12%")
  lu.assertEquals(rowFor(RIPPER).winner:GetText(), "Zed " .. DOT .. " Need 46 " .. DOT .. " +2%", "a roll")
  -- a past copy keeps that it was master loot, never who gave it: both read as an award
  local copy = pastCopy(self.ns, newest())
  NeedSenseDB.loot.past = { copy }
  NeedSenseDB.loot.runs = {}
  self.ns.Hub.Refresh()
  unfoldAll()
  lu.assertEquals(rowFor(SWORD).winner:GetText(),
    "Player " .. wonBy(copy, SWORD) .. " " .. DOT .. " master loot " .. DOT .. " +2%")
  lu.assertEquals(rowFor(HELM).winner:GetText(),
    "Player " .. wonBy(copy, HELM) .. " " .. DOT .. " master loot " .. DOT .. " +12%")
  lu.assertEquals(WOW.errors, {})
end

function TestLootPage:test_master_copy_text()
  addAwards()
  local text = self.ns.LootPage.CopyText()
  lu.assertStrContains(text, "\n- Blade of Ash: Kaelith (master loot, +2%). Zed +30%, Leaf ?.\n")
  lu.assertStrContains(text, "\n- Helm of Ash: Zed (master loot, to themselves, +12%).")
  lu.assertNil(text:find("As master looter", 1, true))
end

function TestLootPage:test_master_record_post_line()
  addAwards()
  local lines = table.concat(self.ns.LootPage.PostLines(), "\n")
  lu.assertStrContains(lines, "Other: " .. SWORD .. " " .. DASH .. " Kaelith, " .. HELM .. " " .. DASH .. " Zed")
  lu.assertNil(lines:find("master", 1, true))
end

function TestLootPage:test_master_mark_under_looter()
  addAwards()
  local other = sectionNamed(self.ns.LootPage.Model(), "Other")
  lu.assertEquals(other.rolls[1].marks, { { name = "Zed", text = GAVE } })
  lu.assertEquals(other.rolls[2].marks, {})
  self.ns.Hub.Show("Loot")
  lu.assertEquals(rowFor(SWORD).marks[1]:GetText(), "Zed: " .. GAVE)
end

function TestLootPage:test_report_button_opens_master_roll()
  addAwards()
  self.ns.Hub.Show("Loot")
  lu.assertEquals(reportTitle(rowFor(SWORD)), graded(SWORD))
  local url = NeedSenseReport.url:GetText()
  local details = url:match("[?&]details=([^&]*)"):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
  lu.assertStrContains(details, "Master loot (no roll)")
  for _, name in ipairs({ "Zed", "Kaelith", "Leaf", ZED, KAE, SELF }) do
    lu.assertNil(url:find(name, 1, true), name)
    lu.assertNil(details:find(name, 1, true), name)
  end
  lu.assertEquals(WOW.errors, {})
end
