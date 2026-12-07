local lu = require("luaunit")
local F = require("fixtures")

-- The report box (UI/ReportBox.lua): the box a Loot page row's Report link opens, the one /ns report opens, and the
-- daily cap.
--
-- The cap's store is NeedSenseDB.reportDay[UnitGUID("player")] = { day, count }. What reaches it: a link made from
-- the roll box; a link made from the problem box; a Make link refused at the cap (counts nothing); the date changing
-- (a new day starts at 0); a save without reportDay (or with a broken one); a second character on the same account
-- (its own count); a /reload (the count persists). Typing in the reason box, opening the box, closing it (Escape,
-- Close) and a Make link that builds no URL write nothing. Each test drives the real box (its buttons and scripts
-- through the fake API) and asserts on the saved table, with the other inputs set to disagree.
--
-- Names and GUIDs are invented and chosen so they never occur in item names or fixed strings.
TestReportBox = {}

local SELF, ZED, KAE, GRO = "Player-1-0000AA01", "Player-1-0000AA02", "Player-1-0000AA03", "Player-1-0000AA04"
local ALT = "Player-1-0000AA09" -- a second character on the same account
local TODAY, TOMORROW, YESTERDAY = "2026-12-02", "2026-12-03", "2026-12-01"
local DAY = 86400
local CAP_TEXT = "You've made a lot of reports today; thank you. Please pick the ones that matter most."
local NOTE = "Copy (Ctrl+C), then paste it into your browser. Needs a free GitHub account. NeedSense adds no player "
  .. "names; please don't type any."
local GRADED_URL = "https://github.com/Darth-Pie/NeedSense/issues/new?template=graded-wrong.yml&title="
local PROBLEM_URL = "https://github.com/Darth-Pie/NeedSense/issues/new?template=bug.yml&title=Problem%20report&reason="
local TOKEN_OPEN, TOKEN_CLOSE = string.char(31) .. "P", string.char(31) -- Core/Report.lua's (checked below)

-- Every name and GUID the fixtures carry.
local NAMES = { "Leafwhisper", "Zedrik", "Quel'Thalas", "Kaelith", "Grokmar", SELF, ZED, KAE, GRO }

local function link(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local RIPPER, CLOAK, RING, HELM = link(70001, "Gutgore Ripper"), link(70011, "Thornweave Cloak"),
  link(70012, "Band of Dim Embers"), link(70013, "Helm of the Deep")
local SANDALS = link(70014, "Sandals of the Old Road")

local function member(unit, guid, first, class)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, leader = unit == "player" }
end

-- The group, with `player` as this character.
local function groupOf(player)
  return { raid = false, members = {
    member("player", player, "Leafwhisper", "DRUID"),
    member("party1", ZED, "Zedrik", "WARRIOR"),
    member("party2", KAE, "Kaelith", "MAGE"),
  } }
end

local function row(guid, name, class, pct, extra)
  local r = { guid = guid, name = name, class = class, gainPct = pct, canUse = true, guess = false, emptySlot = false,
    specId = "WARRIOR_ARMS", source = "talents" }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

local function choice(name, class, what, roll) return { name = name, class = class, choice = what, roll = roll } end

local function tok(guid) return TOKEN_OPEN .. guid .. TOKEN_CLOSE end

local function gearSet(id)
  return { code = id .. "_" .. (id + 1) .. ".e1887", totals = "STA~12_STR~20", inspected = true, stale = false }
end

-- Maraudon, with a name or a GUID in every field a record carries: a judged roll Zedrik wins (Celebras), a shared
-- record (Celebras), a roll still open (Landslide) and an all-passed roll (Landslide).
local function namedRun()
  return {
    instance = "Maraudon", startedAt = WOW.epoch, token = "k3x9q", bosses = { [425] = "Celebras the Cursed",
      [426] = "Landslide" }, finished = {},
    gear = { [ZED] = { gearSet(1000) }, [KAE] = { gearSet(2000) }, [SELF] = { gearSet(3000) } },
    rolls = {
      { handle = 100, itemLink = RIPPER, bop = true, encounterID = 425, openedAt = WOW.epoch, done = true, winner = ZED,
        choices = { [ZED] = choice("Zedrik-Quel'Thalas", "WARRIOR", "need", 46),
          [KAE] = choice("Kaelith", "MAGE", "greed", 12), [SELF] = choice("Leafwhisper", "DRUID", "pass") },
        said = "Kaelith is the best fit (+22%) / then Zedrik (+2%)",
        saidNameless = tok(KAE) .. " is the best fit (+22%) / then " .. tok(ZED) .. " (+2%)",
        gains = { row(ZED, "Zedrik", "WARRIOR", 2), row(KAE, "Kaelith", "MAGE", 22), row(GRO, "Grokmar", "SHAMAN", 19),
          row(SELF, "Leafwhisper", "DRUID", nil) },
        gearAt = { [ZED] = 1, [KAE] = 1, [SELF] = 1 },
        read = { slot = "MAINHAND", stats = { STR = 5, STA = 3 }, unread = 1 },
        marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 2, best = { guid = KAE, name = "Kaelith", gainPct = 22 } } } },
      { handle = 201, itemLink = CLOAK, encounterID = 425, done = true, shared = true, winner = GRO,
        choices = { [GRO] = choice("Grokmar", "SHAMAN", "need", 40), [KAE] = choice("Kaelith", "MAGE", "pass") } },
      { handle = 102, itemLink = RING, bop = true, encounterID = 426, openedAt = WOW.epoch, done = false,
        choices = { [KAE] = choice("Kaelith", "MAGE", "need") }, gains = { row(KAE, "Kaelith", "MAGE", 7) },
        gearAt = { [KAE] = 1 }, saidNameless = tok(KAE) .. " is the best fit (+7%)",
        said = "Kaelith is the best fit (+7%)" },
      { handle = 103, itemLink = HELM, bop = true, encounterID = 426, openedAt = WOW.epoch, done = true,
        choices = { [ZED] = choice("Zedrik-Quel'Thalas", "WARRIOR", "pass") }, gains = { row(ZED, "Zedrik", "WARRIOR", 3) },
        gearAt = { [ZED] = 1 } },
    },
  }
end

-- An older run saved before the Report link existed: no token, no gear, no read, no saidNameless.
local function oldRun()
  return {
    instance = "Zul'Farrak", startedAt = WOW.epoch - DAY, bosses = { [7] = "Gahz'rilla" }, finished = {},
    rolls = { { handle = 50, itemLink = SANDALS, bop = true, encounterID = 7, done = true, winner = ZED,
      said = "Zedrik is the best fit (+9%)",
      choices = { [ZED] = choice("Zedrik-Quel'Thalas", "WARRIOR", "need", 90) },
      gains = { row(ZED, "Zedrik", "WARRIOR", 9) } } },
  }
end

function TestReportBox:setUp()
  self.ns = WOW.boot(function() WOW.group = groupOf(SELF) end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  NeedSenseDB.loot.runs = { oldRun(), namedRun() }
  WOW.printed = {}
end

-- Helpers ---------------------------------------------------------------------------------------------------------

local function box() return _G.NeedSenseReport end
local function page() return NeedSenseHub.pages.loot end

local function shownRows()
  local out = {}
  for _, r in ipairs(page().rows) do
    if r:IsShown() then out[#out + 1] = r end
  end
  return out
end

-- Opens the Loot page and unfolds every heading on it.
local function openAll(ns)
  ns.Hub.Show("Loot")
  local clicked = true
  while clicked do
    clicked = false
    for _, h in ipairs(page().heads) do
      if h:IsShown() and h.label:GetText():sub(1, 2) == "+ " then
        h:Click()
        clicked = true
        break
      end
    end
  end
end

-- The shown rows drawing `item` (current, older and past runs alike).
local function rowsOf(item)
  local out = {}
  for _, r in ipairs(shownRows()) do
    if r.item:GetText() == item then out[#out + 1] = r end
  end
  return out
end

-- Clicks the Report link of the (first) row drawing `item`.
local function reportRow(ns, item)
  openAll(ns)
  local r = rowsOf(item)[1]
  lu.assertNotNil(r, "no row for " .. item)
  r.report:Click()
end

-- What the client does when the player types: the text changes, then OnTextChanged(self, true).
local function typeReason(text)
  box().reason:SetText(text)
  box().reason:GetScript("OnTextChanged")(box().reason, true)
end

local function makeLink()
  box().make:Click()
  return box().url:GetText()
end

local function unencode(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

-- A query field of `url`, decoded.
local function field(url, name)
  local v = url:match("[?&]" .. name .. "=([^&]*)")
  return v and unencode(v)
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

-- Boots again on the same saved variables, as a /reload (or a log-in on another character) does.
local function reboot(player, at)
  local saved = NeedSenseDB
  local ns = WOW.boot(function()
    NeedSenseDB = saved
    WOW.group = groupOf(player)
    WOW.now = at or 0
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  return ns
end

-- The box -------------------------------------------------------------------------------------------------------------

function TestReportBox:test_make_link_fills_the_url_box_selected()
  -- the other inputs disagree: another character near the cap today, this one's count from yesterday
  NeedSenseDB.reportDay = { [ALT] = { day = TODAY, count = 19 }, [SELF] = { day = YESTERDAY, count = 7 } }
  reportRow(self.ns, RIPPER)
  local f = box()
  lu.assertTrue(f:IsShown())
  lu.assertEquals(f.title:GetText(), "Report this grading")
  lu.assertEquals(f.note:GetText(), NOTE)
  lu.assertEquals(f.reason:GetMaxLetters(), self.ns.Defaults.reportReasonMax)
  lu.assertEquals(f.reason:GetText(), "")
  lu.assertEquals(f.url:GetText(), "") -- nothing until Make link
  lu.assertFalse(f.message:IsShown())
  lu.assertTrue(WOW.state(f.reason).focused, "ready to type")
  typeReason("should be a big upgrade for warriors & mages #1, 100%")
  local url = makeLink()
  lu.assertEquals(url:sub(1, #GRADED_URL), GRADED_URL)
  lu.assertEquals(field(url, "title"), "Graded wrong: Gutgore Ripper (70001)")
  lu.assertEquals(field(url, "reason"), "should be a big upgrade for warriors & mages #1, 100%")
  lu.assertStrContains(field(url, "details"), "NeedSense said: Player 2 is the best fit (+22%)")
  lu.assertTrue(#url <= self.ns.Defaults.reportUrlMax)
  lu.assertTrue(WOW.state(f.url).highlighted)
  lu.assertTrue(WOW.state(f.url).focused)
  lu.assertFalse(f.message:IsShown())
  -- the link box is read-only: typing into it puts the link back, selected
  WOW.state(f.url).highlighted = false
  f.url:SetText("changed")
  f.url:GetScript("OnTextChanged")(f.url, true)
  lu.assertEquals(f.url:GetText(), url)
  lu.assertTrue(WOW.state(f.url).highlighted)
  -- the store: this character's first link today; the other character's count untouched
  lu.assertEquals(NeedSenseDB.reportDay, { [ALT] = { day = TODAY, count = 19 }, [SELF] = { day = TODAY, count = 1 } })
  lu.assertEquals(WOW.errors, {})
end

-- Core/Report.lua's Fit takes about 30 ms on a raid roll: it runs when Make link is pressed, never while typing.
function TestReportBox:test_the_link_is_built_only_on_make_link()
  local R = self.ns.Report
  lu.assertEquals({ R.TOKEN_OPEN, R.TOKEN_CLOSE }, { TOKEN_OPEN, TOKEN_CLOSE }) -- the fixtures' tokens are Report's
  local fit, calls = R.Fit, 0
  R.Fit = function(...)
    calls = calls + 1
    return fit(...)
  end
  reportRow(self.ns, RIPPER)
  for i = 1, 5 do typeReason(("x"):rep(i)) end
  lu.assertEquals(calls, 0)
  lu.assertEquals(box().url:GetText(), "")
  makeLink()
  lu.assertEquals(calls, 1)
end

-- A reason edited after Make link: the link shown no longer says what the box says, so it goes until made again.
function TestReportBox:test_editing_the_reason_clears_the_old_link()
  reportRow(self.ns, RIPPER)
  typeReason("first")
  lu.assertEquals(field(makeLink(), "reason"), "first")
  typeReason("first, and more")
  lu.assertEquals(box().url:GetText(), "")
  lu.assertEquals(field(makeLink(), "reason"), "first, and more")
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 2 })
end

-- Report.Fit expects at most reportReasonMax characters: the box sets that limit, and holds to it itself (counting
-- characters, not bytes) if a client lets more through.
function TestReportBox:test_reason_is_cut_to_the_limit()
  local e = string.char(195, 169) -- a two-byte character
  reportRow(self.ns, RIPPER)
  lu.assertEquals(WOW.state(box().reason).maxLetters, 200)
  typeReason(e:rep(250))
  lu.assertEquals(field(makeLink(), "reason"), e:rep(200))
  typeReason(("a"):rep(199) .. e .. "bc")
  lu.assertEquals(field(makeLink(), "reason"), ("a"):rep(199) .. e)
end

function TestReportBox:test_link_has_no_names_from_the_page()
  local R = self.ns.Report
  self.ns.Hub.Show("Loot")
  openAll(self.ns)
  -- control: the page itself shows the names
  lu.assertStrContains(rowsOf(RIPPER)[1].winner:GetText(), "Zedrik")
  lu.assertStrContains(rowsOf(CLOAK)[1].winner:GetText(), "Grokmar")
  for _, item in ipairs({ RIPPER, CLOAK, RING, HELM, SANDALS }) do
    rowsOf(item)[1].report:Click()
    typeReason("looks wrong")
    local url = makeLink()
    lu.assertNotEquals(url, "", item)
    for _, name in ipairs(NAMES) do
      for _, form in ipairs({ name, R.Encode(name), R.Encode(R.Encode(name)) }) do
        lu.assertNil(url:find(form, 1, true), item .. " carries " .. form)
      end
    end
    lu.assertStrContains(url, "Player%20", false, item) -- the players are there, numbered
  end
end

-- Escape closes the box from either edit box (each takes the key while it has focus), and with nothing focused through
-- UISpecialFrames; Close closes it too. Reopened on another roll it starts fresh.
function TestReportBox:test_escape_closes_the_box()
  reportRow(self.ns, RIPPER)
  local listed = false
  for _, name in ipairs(UISpecialFrames) do
    if name == "NeedSenseReport" then listed = true end
  end
  lu.assertTrue(listed)
  box().reason:GetScript("OnEscapePressed")(box().reason)
  lu.assertFalse(box():IsShown())
  reportRow(self.ns, RIPPER)
  typeReason("x")
  makeLink()
  box().url:GetScript("OnEscapePressed")(box().url)
  lu.assertFalse(box():IsShown())
  reportRow(self.ns, HELM)
  lu.assertTrue(box():IsShown())
  lu.assertEquals(box().reason:GetText(), "")
  lu.assertEquals(box().url:GetText(), "")
  lu.assertEquals(field(makeLink(), "title"), "Graded wrong: Helm of the Deep (70013)")
  box().close:Click()
  lu.assertFalse(box():IsShown())
  lu.assertEquals(WOW.errors, {})
end

-- Review Focus 5: a shared record, a roll still open, an all-passed roll and a record saved before this change each
-- have a Report link that makes a URL, and the details say what is missing.
function TestReportBox:test_shared_open_passed_and_old_rows_still_report()
  local cases = {
    { CLOAK, "no snapshot (shared by another NeedSense user)" },
    { RING, "still rolling" },
    { HELM, "no winner (everyone passed)" },
    { SANDALS, "gear not recorded" },
  }
  for _, case in ipairs(cases) do
    reportRow(self.ns, case[1])
    local url = makeLink()
    lu.assertEquals(url:sub(1, #GRADED_URL), GRADED_URL, case[1])
    lu.assertStrContains(field(url, "details"), case[2])
  end
  lu.assertEquals(NeedSenseDB.reportDay[SELF].count, 4)
  lu.assertEquals(WOW.errors, {})
end

-- A 40-player roll: the box uses Report.Fit, so the link stays within the budget.
function TestReportBox:test_a_raid_roll_link_fits_the_budget()
  local R = self.ns.Report
  local gains, choices, gear, gearAt = {}, {}, {}, {}
  for i = 1, 40 do
    local guid = ("Player-1-0000B%03d"):format(i)
    gains[i] = row(guid, "Raider" .. i, "WARRIOR", 40 - i)
    choices[guid] = choice("Raider" .. i, "WARRIOR", i % 3 == 0 and "need" or "greed", i)
    local codes = {}
    for s = 1, 17 do codes[s] = (10000 + i * 20 + s) .. ".e1887.s" .. (500 + s) .. ".u" .. (90000 + s) end
    gear[guid] = { { code = table.concat(codes, "_"), totals = "AGI~12_ARMOR~1234_STA~30_STR~25", inspected = true } }
    gearAt[guid] = 1
  end
  local raid = { instance = "Molten Core", startedAt = WOW.epoch, token = "r41d", bosses = { [663] = "Lucifron" },
    finished = {}, gear = gear, rolls = { { handle = 900, itemLink = RIPPER, bop = true, encounterID = 663,
      done = true, winner = gains[5].guid, choices = choices, gains = gains, gearAt = gearAt,
      read = { slot = "MAINHAND", stats = { STR = 5 }, unread = 0 } } } }
  local r = R.ForRoll(R.NamelessRun(raid), 1, {}, "")
  lu.assertTrue(#R.Url("graded-wrong.yml", r.title, r.fields) > self.ns.Defaults.reportUrlMax, "precondition: too long")
  NeedSenseDB.loot.runs = { raid }
  reportRow(self.ns, RIPPER)
  local url = makeLink()
  lu.assertNotEquals(url, "")
  lu.assertTrue(#url <= self.ns.Defaults.reportUrlMax, "length " .. #url)
  lu.assertStrContains(field(url, "details"), "not included")
end

-- The problem box (/ns report): the form for bugs, and the context the box builds.
function TestReportBox:test_problem_link_carries_version_and_settings()
  self.ns.Data.WeightsOrigin = { name = "Pawn Forever", version = "1.4.0", date = "2026-12-01" }
  self.ns.ReportBox.OpenProblem()
  lu.assertTrue(box():IsShown())
  lu.assertEquals(box().title:GetText(), "Report a problem")
  typeReason("the minimap button vanished")
  local url = makeLink()
  lu.assertEquals(url:sub(1, #PROBLEM_URL), PROBLEM_URL)
  lu.assertEquals(field(url, "reason"), "the minimap button vanished")
  lu.assertEquals(field(url, "version"), "NeedSense test; weights Pawn Forever 1.4.0 (1 Dec 2026); client 1.60.1.71139; enUS")
  lu.assertEquals(field(url, "details"), "Settings: posting on, reputation tracking on, minimap button shown")
  -- the settings as /ns announce, /ns rep and /ns minimap write them
  WOW.slash("/ns announce off")
  WOW.slash("/ns rep off")
  WOW.slash("/ns minimap")
  lu.assertEquals(field(makeLink(), "details"), "Settings: posting off, reputation tracking off, minimap button hidden")
  -- a client without GetBuildInfo or GetLocale, and weights without a readable date
  GetBuildInfo, GetLocale = nil, nil
  self.ns.Data.WeightsOrigin = nil
  lu.assertEquals(field(makeLink(), "version"), "NeedSense test; weights unknown; client unknown; unknown")
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 3 })
  lu.assertEquals(WOW.errors, {})
end

-- One step past: the box keeps the roll it was opened on when the group breaks up with it open, and the same roll
-- reported again from Past runs gives the same link (current rows report Report.NamelessRun(run)'s matching roll).
function TestReportBox:test_box_keeps_its_roll_when_the_group_breaks_up()
  self.ns = WOW.boot(function()
    WOW.group = groupOf(SELF)
    NeedSenseDB = { loot = { runs = { oldRun(), namedRun() }, members = { ZED, KAE } } }
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#NeedSenseDB.loot.runs, 2, "control: the load check kept the runs")
  reportRow(self.ns, RIPPER)
  typeReason("same text")
  local before = makeLink()
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(#NeedSenseDB.loot.past, 2, "control: both runs were copied")
  lu.assertTrue(box():IsShown())
  lu.assertEquals(makeLink(), before) -- the same link, so not counted again
  -- the page now draws only Past runs; the same roll there makes the same link
  openAll(self.ns)
  local rows = rowsOf(RIPPER)
  lu.assertEquals(#rows, 1)
  lu.assertEquals(rows[1].winner:GetText():sub(1, 8), "Player 1")
  rows[1].report:Click()
  typeReason("same text")
  lu.assertEquals(makeLink(), before)
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 2 })
  lu.assertEquals(WOW.errors, {})
end

-- A log whose load check kept the saved runs (a saved member is in the group), so its writers act: the roster, the
-- client's loot lines and GROUP_LEFT reach the runs.
local function keptLog()
  local ns = WOW.boot(function()
    WOW.group = groupOf(SELF)
    NeedSenseDB = { loot = { runs = { oldRun(), namedRun() }, members = { ZED, KAE } } }
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#NeedSenseDB.loot.runs, 2, "control: the load check kept the runs")
  return ns
end

-- One of the client's loot lines for a roll (handle): the history link, ": ", the text; the GUID is arg 12.
local function lootLine(handle, body, guid)
  WOW.fire("CHAT_MSG_LOOT", "|HlootHistory:" .. handle .. "|h[Loot]|h: " .. body, "", "", "", "", "", 0, 0, "", 0, 7,
    guid)
end

-- The client's "won" line for a roll (handle) of `item`.
local function wonLine(handle, name, item, guid) lootLine(handle, name .. " won: " .. item, guid) end

local function dataLine(url) return field(url, "details"):match("(NSR1![^\n]*)") end

-- Final review F3: a run saved before tokens existed gets its token when its roll is reported, the one its copy
-- carries later (LootLog.Token keeps it), so a report made before the group leaves and one made after name one run.
function TestReportBox:test_a_run_saved_without_a_token_reports_the_token_its_copy_gets()
  self.ns = keptLog()
  lu.assertNil(NeedSenseDB.loot.runs[1].token, "control: Zul'Farrak was saved without a token")
  reportRow(self.ns, SANDALS)
  local token = self.ns.Report.Decode(dataLine(makeLink())).token
  lu.assertNotNil(token)
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(NeedSenseDB.loot.past[1].instance, "Zul'Farrak")
  lu.assertEquals(NeedSenseDB.loot.past[1].token, token)
  -- the same roll reported from Past runs
  openAll(self.ns)
  rowsOf(SANDALS)[1].report:Click()
  lu.assertEquals(self.ns.Report.Decode(dataLine(makeLink())).token, token)
  lu.assertEquals(WOW.errors, {})
end

-- Final review F4: the box keeps the roll's record and reads it again on Make link, so a roll that finishes while
-- the box is open is reported with its winner.
function TestReportBox:test_a_roll_that_finishes_with_the_box_open_reports_its_winner()
  self.ns = keptLog()
  reportRow(self.ns, RING) -- still rolling
  wonLine(102, "Kaelith", RING, KAE)
  local record = NeedSenseDB.loot.runs[2].rolls[3]
  lu.assertEquals({ record.itemLink, record.winner, record.done }, { RING, KAE, true }, "control: the log has it")
  local url = makeLink()
  lu.assertNotStrContains(field(url, "details"), "still rolling")
  local won = {}
  for _, p in ipairs(self.ns.Report.Decode(dataLine(url)).players) do
    if p.won then won[#won + 1] = p.n end
  end
  lu.assertEquals(#won, 1, "the winner is in the line")
  lu.assertStrContains(field(url, "details"), "Player " .. won[1] .. ": Mage")
  lu.assertEquals(WOW.errors, {})
end

-- The run leaves the log with the box open (the group leaves and the run is copied): Make link still makes the link,
-- from the last state of the roll the box saw, the one the copy holds too.
function TestReportBox:test_a_box_left_open_when_the_group_leaves_still_makes_a_link()
  self.ns = keptLog()
  reportRow(self.ns, RIPPER)
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(NeedSenseDB.loot.runs, {})
  lu.assertEquals(#NeedSenseDB.loot.past, 2, "control: both runs were copied")
  typeReason("same text")
  local url = makeLink()
  lu.assertEquals(url:sub(1, #GRADED_URL), GRADED_URL)
  openAll(self.ns)
  rowsOf(RIPPER)[1].report:Click()
  typeReason("same text")
  lu.assertEquals(makeLink(), url)
  -- a roll that finished after the box opened, the link made, then the group left: still the finished roll's link
  self.ns = keptLog()
  reportRow(self.ns, RING)
  typeReason("same text")
  wonLine(102, "Kaelith", RING, KAE)
  local finished = makeLink()
  lu.assertNotStrContains(field(finished, "details"), "still rolling")
  WOW.fire("GROUP_LEFT")
  lu.assertEquals(makeLink(), finished)
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 1 }, "the same link counts once")
  lu.assertEquals(WOW.errors, {})
end

-- Final review F7: from the judge to the decoded line. A roll judged through the real LootLog.Judged in a group with
-- names and GUIDs, and a roller who left known by his chat name with its realm, is reported from its Loot page row
-- with Make link: the URL carries none of them, and its data line decodes, the check holding, to the winner by number
-- with his level, gear and totals.
local ROBE = link(70021, "Robe of Embers")

-- A chest with an enchant, worth 100 / (1 + gain / 100) spell damage: the robe is `gain` percent better.
local function oldChest(id, gain)
  return F.item({ slot = "CHEST", stats = { SPELL_DAMAGE = 100 / (1 + gain / 100), STA = 7 }, name = "Old chest",
    link = "|cff0070dd|Hitem:" .. id .. ":1891:::::::60:::::|h[Old chest]|h|r" })
end

function TestReportBox:test_a_judged_roll_reaches_the_decoded_line_by_number_only()
  local group = groupOf(SELF)
  group.members[2].classToken, group.members[2].level = "WARLOCK", 57
  group.members[3].level = 54
  local ns = WOW.boot(function() WOW.group = group end)
  local R = ns.Report
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.rolls[1] = { link = ROBE, name = "item", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", 1, 60000, 100)
  ns.Data = F.data
  local zed = F.player({ guid = ZED, name = "Zedrik", class = "WARLOCK", lootSpec = "WARLOCK_AFFLICTION", level = 57,
    equipped = { CHEST = oldChest(9002, 9) } })
  local kae = F.player({ guid = KAE, name = "Kaelith", level = 54, equipped = { CHEST = oldChest(9001, 22) } })
  local robe = F.item({ slot = "CHEST", armorType = "CLOTH", stats = { SPELL_DAMAGE = 100 }, name = "Robe",
    link = ROBE })
  ns.LootLog.Judged(100, ns.Rank.Evaluate(robe, { kae, zed }, F.data), { kae, zed })
  lootLine(100, "Zedrik has selected Need for: " .. ROBE, ZED)
  lootLine(100, "Grokmar-Quel'Thalas has selected Greed for: " .. ROBE, GRO) -- not in the group
  wonLine(100, "Zedrik", ROBE, ZED)
  local record = NeedSenseDB.loot.runs[1].rolls[1]
  lu.assertEquals({ record.winner, record.choices[GRO].name }, { ZED, "Grokmar-Quel'Thalas" },
    "control: the log holds the winner and the realm")
  lu.assertStrContains(record.said, "Kaelith", false, "control: the advice names a player")

  openAll(ns)
  local row = rowsOf(ROBE)[1]
  lu.assertStrContains(row.winner:GetText(), "Zedrik", false, "control: the page shows the names")
  row.report:Click()
  typeReason("looks wrong")
  local url = makeLink()
  lu.assertEquals(url:sub(1, #GRADED_URL), GRADED_URL)
  for _, name in ipairs(NAMES) do
    for _, form in ipairs({ name, R.Encode(name), R.Encode(R.Encode(name)) }) do
      lu.assertNil(url:find(form, 1, true), "the URL carries " .. form)
    end
  end

  local data = dataLine(url)
  lu.assertEquals(data:match("!(%w+)$"), R.Check(data:match("^(.*)!")), "the check value holds")
  local line, err = R.Decode(data)
  lu.assertNotNil(line, err)
  local won = {}
  for _, p in ipairs(line.players) do
    if p.won then won[#won + 1] = p end
  end
  lu.assertEquals(#won, 1, "the winner is in the line")
  local w = won[1]
  lu.assertEquals({ w.class, w.level, w.gear, w.totals },
    { "WARLOCK", 57, R.GearCode(zed.equipped), R.Totals(zed.equipped) })
  lu.assertStrContains(w.gear, "9002.e1891")
  lu.assertStrContains(w.totals, "SPELL_DAMAGE~91.7")
  local readable = field(url, "details"):match("(Player " .. w.n .. ": [^\n]*)")
  lu.assertNotNil(readable, "the winner's readable line")
  lu.assertStrContains(readable, "Warlock")
  lu.assertStrContains(readable, ", won")
  lu.assertEquals(WOW.errors, {})
end

-- Alt+Z hides the whole interface: the client runs the open box's OnHide with UIParent's, and shows the box again when
-- the interface comes back. The box still makes the link for the roll it was opened on.
function TestReportBox:test_box_keeps_its_roll_through_a_hidden_interface()
  reportRow(self.ns, RIPPER)
  typeReason("same text")
  local before = makeLink()
  local f = box()
  f:GetScript("OnHide")(f) -- the fake hides no children with a parent, so run what the client runs
  lu.assertTrue(f:IsShown(), "control: only the script ran")
  lu.assertEquals(makeLink(), before)
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 1 }) -- the same link counts once
  lu.assertEquals(WOW.errors, {})
end

-- Make link pressed again with nothing changed (a double click, say) keeps the link shown and counts nothing, also
-- past midnight. A new reason is a new link and counts; so is a link that says something new because a setting
-- changed with the box open.
function TestReportBox:test_make_link_again_with_nothing_changed_counts_nothing()
  NeedSenseDB.reportDay = { [ALT] = { day = TODAY, count = 19 }, [SELF] = { day = TODAY, count = 4 } }
  reportRow(self.ns, RIPPER)
  typeReason("looks wrong")
  local url = makeLink()
  lu.assertNotEquals(url, "")
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 5 })
  WOW.state(box().url).highlighted = false
  lu.assertEquals(makeLink(), url)
  lu.assertEquals(makeLink(), url)
  lu.assertTrue(WOW.state(box().url).highlighted, "shown selected again")
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 5 })
  typeReason("looks wrong to me")
  local other = makeLink()
  lu.assertNotEquals(other, url)
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 6 })
  -- the problem box
  self.ns.ReportBox.OpenProblem()
  typeReason("a problem")
  local problem = makeLink()
  lu.assertEquals(makeLink(), problem)
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 7 })
  WOW.slash("/ns announce off")
  local changed = makeLink()
  lu.assertNotEquals(changed, problem)
  lu.assertStrContains(field(changed, "details"), "posting off")
  lu.assertEquals(NeedSenseDB.reportDay, { [ALT] = { day = TODAY, count = 19 }, [SELF] = { day = TODAY, count = 8 } })
  -- past midnight, the link already shown is still the same link
  WOW.advance(DAY)
  lu.assertEquals(makeLink(), changed)
  lu.assertEquals(NeedSenseDB.reportDay, { [ALT] = { day = TODAY, count = 19 }, [SELF] = { day = TODAY, count = 8 } })
  lu.assertEquals(WOW.errors, {})
end

-- A refused press right after the 20th link (a double click on it, say) leaves that link in place: it was counted.
function TestReportBox:test_a_refused_press_keeps_the_twentieth_link()
  NeedSenseDB.reportDay = { [ALT] = { day = TODAY, count = 3 }, [SELF] = { day = TODAY, count = 19 } }
  reportRow(self.ns, RIPPER)
  typeReason("the twentieth")
  local url = makeLink()
  lu.assertNotEquals(url, "")
  lu.assertFalse(box().message:IsShown())
  lu.assertEquals(makeLink(), url)
  lu.assertEquals(makeLink(), url)
  lu.assertTrue(box().message:IsShown(), "the cap is said")
  lu.assertEquals(NeedSenseDB.reportDay, { [ALT] = { day = TODAY, count = 3 }, [SELF] = { day = TODAY, count = 20 } })
  -- a new reason: the old link goes (it no longer says what the box says), and the new one is refused
  typeReason("a twenty-first")
  lu.assertEquals(box().url:GetText(), "")
  lu.assertEquals(makeLink(), "")
  lu.assertEquals(NeedSenseDB.reportDay, { [ALT] = { day = TODAY, count = 3 }, [SELF] = { day = TODAY, count = 20 } })
  lu.assertEquals(WOW.errors, {})
end

-- The daily cap -------------------------------------------------------------------------------------------------------

function TestReportBox:test_daily_cap_stops_at_twenty()
  local cap = self.ns.Defaults.reportDailyCap
  lu.assertEquals(cap, 20)
  reportRow(self.ns, RIPPER)
  for i = 1, cap - 5 do -- each with its own reason: the same link again is not counted again
    typeReason("reason " .. i)
    lu.assertNotEquals(makeLink(), "", "roll link " .. i)
  end
  self.ns.ReportBox.OpenProblem() -- the problem box counts toward the same 20
  for i = cap - 4, cap do
    typeReason("reason " .. i)
    lu.assertNotEquals(makeLink(), "", "problem link " .. i)
  end
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TODAY, count = 20 } })
  -- the 21st, from either box: the cap text, no link, nothing counted
  for _, open in ipairs({ function() reportRow(self.ns, HELM) end, function() self.ns.ReportBox.OpenProblem() end }) do
    open()
    lu.assertTrue(box().message:IsShown(), "said when the box opens")
    lu.assertEquals(box().message:GetText(), CAP_TEXT)
    typeReason("one more")
    lu.assertEquals(makeLink(), "")
    lu.assertEquals(makeLink(), "")
    lu.assertTrue(box().message:IsShown())
  end
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TODAY, count = 20 } })
  -- the next day: links again, counted from 0
  WOW.advance(DAY)
  lu.assertNotEquals(makeLink(), "")
  lu.assertFalse(box().message:IsShown())
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TOMORROW, count = 1 } })
  -- a second character on the same account has its own 20; the first one's count is untouched
  self.ns = reboot(ALT, DAY)
  self.ns.ReportBox.OpenProblem()
  lu.assertFalse(box().message:IsShown())
  for i = 1, cap do
    typeReason("reason " .. i)
    lu.assertNotEquals(makeLink(), "", "second character, link " .. i)
  end
  typeReason("one more")
  lu.assertEquals(makeLink(), "")
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TOMORROW, count = 1 }, [ALT] = { day = TOMORROW, count = 20 } })
end

function TestReportBox:test_count_survives_a_reload()
  NeedSenseDB.reportDay = { [SELF] = { day = TODAY, count = 19 } }
  self.ns.ReportBox.OpenProblem()
  lu.assertNotEquals(makeLink(), "") -- the 20th
  self.ns = reboot(SELF)
  self.ns.ReportBox.OpenProblem()
  lu.assertTrue(box().message:IsShown())
  lu.assertEquals(makeLink(), "")
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TODAY, count = 20 } })
end

-- Yesterday's count at the cap blocks nothing today, and today's count restarts at 0 (not at yesterday's).
function TestReportBox:test_yesterdays_count_does_not_block_today()
  NeedSenseDB.reportDay = { [SELF] = { day = YESTERDAY, count = 20 } }
  self.ns.ReportBox.OpenProblem()
  lu.assertFalse(box().message:IsShown())
  lu.assertNotEquals(makeLink(), "")
  lu.assertEquals(NeedSenseDB.reportDay, { [SELF] = { day = TODAY, count = 1 } })
end

function TestReportBox:test_a_save_without_or_with_a_broken_report_day()
  local cases = {
    { nil, { [SELF] = { day = TODAY, count = 1 } } },
    { "junk", { [SELF] = { day = TODAY, count = 1 } } },
    { { [SELF] = "junk" }, { [SELF] = { day = TODAY, count = 1 } } },
    { { [SELF] = { day = TODAY, count = "lots" } }, { [SELF] = { day = TODAY, count = 1 } } },
    { { [SELF] = { day = TODAY, count = 0 / 0 } }, { [SELF] = { day = TODAY, count = 1 } } },
    { { [SELF] = { day = TODAY } }, { [SELF] = { day = TODAY, count = 1 } } },
  }
  self.ns.ReportBox.OpenProblem()
  for i, case in ipairs(cases) do
    NeedSenseDB.reportDay = copy(case[1])
    typeReason("case " .. i) -- a new link each time
    lu.assertNotEquals(makeLink(), "", "case " .. i)
    lu.assertEquals(NeedSenseDB.reportDay, case[2], "case " .. i)
  end
end

-- Typing, opening, closing and a Make link that builds no URL write nothing to the store.
function TestReportBox:test_typing_opening_closing_and_failed_links_write_nothing()
  local before = { [SELF] = { day = TODAY, count = 5 }, [ALT] = { day = YESTERDAY, count = 20 } }
  NeedSenseDB.reportDay = copy(before)
  reportRow(self.ns, RIPPER)
  typeReason("abc")
  typeReason("abcd")
  box().reason:GetScript("OnEscapePressed")(box().reason)
  self.ns.ReportBox.OpenProblem()
  box().close:Click()
  -- a roll that isn't there
  self.ns.ReportBox.OpenRoll({ rolls = {} }, 1)
  lu.assertEquals(makeLink(), "")
  -- a builder that fails: reported, nothing shown, nothing counted
  local R = self.ns.Report
  local fit, forProblem = R.Fit, R.ForProblem
  R.Fit = function() error("fit failed") end
  R.ForProblem = function() error("problem failed") end
  reportRow(self.ns, RIPPER)
  lu.assertEquals(makeLink(), "")
  self.ns.ReportBox.OpenProblem()
  lu.assertEquals(makeLink(), "")
  lu.assertEquals(#WOW.errors, 2)
  lu.assertFalse(box().message:IsShown())
  R.Fit, R.ForProblem = fit, forProblem
  lu.assertEquals(NeedSenseDB.reportDay, before)
  -- control: the same box does count a link that is made
  lu.assertNotEquals(makeLink(), "")
  lu.assertEquals(NeedSenseDB.reportDay[SELF], { day = TODAY, count = 6 })
end
