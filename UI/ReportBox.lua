local _, ns = ...

-- The report box (report-link design 4): the box a Loot page row's Report link opens (OpenRoll) and the one
-- /ns report opens (OpenProblem). One skinned frame, global NeedSenseReport (in UISpecialFrames, so Escape closes
-- it), with the Loot page copy popup's look: a title, a one-line reason box ("What looks wrong? (a few words)", at
-- most Defaults.reportReasonMax characters), a Make link button, a read-only box that shows the link selected, the
-- note, and Close. No link is built until Make link is pressed (Report.Fit takes about 30 ms on a raid roll).
--
-- OpenRoll(past, i): titled "Report this grading". past is a nameless run (one of LootLog.Past()'s copies), i its
--   roll. Make link shows Report.Fit(past, i, context, reason).
-- OpenRecord(record) -> bool: the same box for a record of the current runs (a Loot page row's Report link). The
--   record is found by identity in LootLog.Runs() (false, and nothing opens, when it has left the log); its run gets
--   its token first (LootLog.Token, the token the run's copy will carry), then Report.NamelessRun(run) and the
--   record's index are what Make link reports. The box keeps the record and finds it again on each Make link, so a
--   roll that finished with the box open is reported finished; once the record has left the log (the group left, a
--   trim), Make link reports the last state it found.
-- OpenProblem(): titled "Report a problem". Make link shows the bug form's link (Report.ForProblem, Report.Url).
-- Each open starts with an empty reason and no link. Typing in the reason box after a link was made clears the link,
-- which would no longer say what the box says. The reason is cut to reportReasonMax characters (UTF-8) even if the
-- client let more through, since Report.Fit's length budget counts on it.
--
-- context: the addon version (Addon.Version), the stat weights the About page shows (Format.WeightsOrigin, without its
-- "Stat weights: " label), the client build (GetBuildInfo's version and build, "1.60.1.71139"), the locale
-- (GetLocale), and the settings the minimap menu and the /ns commands change: posting (Settings "announce"),
-- reputation tracking (Settings "reputation") and the minimap button (Minimap.State().hidden).
--
-- The daily cap (report-link design 7). Store: NeedSenseDB.reportDay[UnitGUID("player")] = { day =
-- date("%Y-%m-%d"), count }. The saved variables are account-wide, so the key keeps each character's count apart.
-- Report never reads it: it stays on the PC. Its one writer is a link made, from either box: count + 1, counted from
-- 0 on another day or over an entry that isn't a readable count. With Defaults.reportDailyCap links made today the box
-- shows the cap text (when it opens, and on Make link) and makes none; a link already shown stays (it was counted). A
-- Make link that gives the link already shown (pressed again with nothing changed: the same roll, reason and context)
-- shows it selected again and counts nothing; a new reason, or a setting that changes what the link says, makes a new
-- link that counts. A refused Make link, typing, opening, closing, and a Make link that builds no URL (no such roll,
-- or an error, which goes to the error handler) write nothing.
local ReportBox = {}
ns.ReportBox = ReportBox

local L = {
  titleRoll = "Report this grading",
  titleProblem = "Report a problem",
  reason = "What looks wrong? (a few words)",
  make = "Make link",
  note = "Copy (Ctrl+C), then paste it into your browser. Needs a free GitHub account. NeedSense adds no player "
    .. "names; please don't type any.",
  cap = "You've made a lot of reports today; thank you. Please pick the ones that matter most.",
  close = "Close",
}

local FRAME_NAME = "NeedSenseReport"
local BUG_FORM = "bug.yml" -- the "Bug or problem" issue form
local WIDTH, HEIGHT, PAD = 440, 214, 14
local INNER_W = WIDTH - 2 * PAD
local MAKE_W = 90

local frame

-- `s` cut to at most `max` characters (a UTF-8 continuation byte is not a character).
local function cutChars(s, max)
  local chars = 0
  for i = 1, #s do
    local b = s:byte(i)
    if b < 128 or b >= 192 then
      chars = chars + 1
      if chars > max then return s:sub(1, i - 1) end
    end
  end
  return s
end

-- The daily cap ---------------------------------------------------------------------------------------------------

local function today() return date("%Y-%m-%d") end

local function playerKey() return UnitGUID("player") or "player" end

-- Links this character made on `day`: the saved count, 0 for another day or an entry that isn't a readable count.
local function madeOn(day)
  local saved = type(NeedSenseDB) == "table" and NeedSenseDB.reportDay
  local entry = type(saved) == "table" and saved[playerKey()]
  if type(entry) ~= "table" or entry.day ~= day then return 0 end
  local n = entry.count
  if type(n) ~= "number" or n ~= n or n < 0 or n == math.huge then return 0 end
  return n
end

local function atCap(day) return madeOn(day) >= ns.Defaults.reportDailyCap end

local function countLink(day)
  local n = madeOn(day)
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  if type(NeedSenseDB.reportDay) ~= "table" then NeedSenseDB.reportDay = {} end
  NeedSenseDB.reportDay[playerKey()] = { day = day, count = n + 1 }
end

-- The link ------------------------------------------------------------------------------------------------------------

local function weightsText()
  local text = ns.Format.WeightsOrigin(ns.Data.WeightsOrigin)
  return text and (text:match("^[^:]*: (.*)$") or text)
end

local function buildText()
  if type(GetBuildInfo) ~= "function" then return nil end
  local version, build = GetBuildInfo()
  if version == nil then return nil end
  if build == nil then return tostring(version) end
  return tostring(version) .. "." .. tostring(build)
end

local function context()
  local minimap = ns.Minimap and ns.Minimap.State and ns.Minimap.State()
  return {
    addon = ns.Addon.Version(),
    weights = weightsText(),
    build = buildText(),
    locale = type(GetLocale) == "function" and GetLocale() or nil,
    settings = {
      announce = ns.Settings.Get("announce") and true or false,
      reputation = ns.Settings.Get("reputation") and true or false,
      minimap = not (minimap and minimap.hidden),
    },
  }
end

-- The current run holding `record` (found by identity), made nameless, and the record's index in it; nil when the
-- record has left the log. The run gets its token first, the one its copy will carry (a run saved before tokens
-- existed has none until asked; final review F3).
local function currentRoll(record)
  for _, run in ipairs(ns.LootLog.Runs()) do
    for i, r in ipairs(run.rolls) do
      if r == record then
        ns.LootLog.Token(run)
        return ns.Report.NamelessRun(run), i
      end
    end
  end
end

-- The URL for the open box, or nil (no such roll). Report is read at call time. A box opened on a current record
-- reads it again (final review F4: the roll may have finished since), keeping that state as the one to fall back to
-- once the record has left the log.
local function buildLink(f, reason)
  local R = ns.Report
  if f.kind == "problem" then
    local r = R.ForProblem(context(), reason)
    return R.Url(BUG_FORM, r.title, r.fields)
  end
  if f.record then
    local past, i = currentRoll(f.record)
    if past then f.past, f.index = past, i end
  end
  return (R.Fit(f.past, f.index, context(), reason))
end

local function setLink(f, url)
  f.link = url
  f.url:SetText(url or "")
  if url then
    f.url:HighlightText()
    f.url:SetFocus()
  end
end

local function showCap(f, on)
  if on then f.message:Show() else f.message:Hide() end
end

local function makeLink(f)
  local day = today()
  if atCap(day) then
    showCap(f, true) -- a link already shown was counted when it was made: it stays
    return
  end
  showCap(f, false)
  local reason = cutChars(f.reason:GetText() or "", ns.Defaults.reportReasonMax)
  local ok, url = pcall(buildLink, f, reason)
  if not ok then geterrorhandler()(url) end
  if not ok or type(url) ~= "string" then
    setLink(f, nil)
    return
  end
  if url ~= f.link then countLink(day) end -- the link already shown, made again: counted once
  setLink(f, url)
end

-- The frame -----------------------------------------------------------------------------------------------------------

-- A one-line edit box across the frame at `y`, skinned like the Reputation page's note box; Escape closes the frame.
local function editBox(f, y)
  local skin = ns.skin
  local box = CreateFrame("EditBox", nil, f)
  box:SetSize(INNER_W, 22)
  box:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
  box.frame = skin.box(box, skin.RADIUS.control, "fill", "control")
  box:SetAutoFocus(false)
  box:SetTextInsets(6, 6, 0, 0)
  if GameFontHighlightSmall then box:SetFontObject(GameFontHighlightSmall) end
  box:SetScript("OnEscapePressed", function() f:Hide() end)
  return box
end

local function build()
  local skin = ns.skin
  local f = CreateFrame("Frame", FRAME_NAME, UIParent)
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:EnableMouse(true)
  f.box = skin.box(f, skin.RADIUS.window, "fill", "border")
  f.title = skin.text(f, "normal", "accent", INNER_W)
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -12)
  f.label = skin.text(f, "small", "dim", INNER_W)
  f.label:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -36)
  f.label:SetText(L.reason)

  f.reason = editBox(f, -52)
  f.reason:SetMaxLetters(ns.Defaults.reportReasonMax)
  f.reason:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  f.reason:SetScript("OnTextChanged", function(_, user)
    if user and f.link then setLink(f, nil) end
  end)

  f.make = skin.button(f, L.make, MAKE_W, 22)
  f.make:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -80)
  f.make:SetScript("OnClick", function() makeLink(f) end)
  f.message = skin.text(f, "small", "warning", INNER_W - MAKE_W - 8)
  f.message:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -82)
  f.message:SetText(L.cap)
  f.message:Hide()

  f.url = editBox(f, -110)
  f.url:SetScript("OnTextChanged", function(self, user) -- read-only: typing puts the link back, selected
    if user then
      self:SetText(f.link or "")
      if f.link then self:HighlightText() end
    end
  end)
  f.url:SetScript("OnEditFocusGained", function(self)
    if f.link then self:HighlightText() end
  end)
  f.note = skin.text(f, "small", "dim", INNER_W)
  f.note:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -140)
  f.note:SetText(L.note)

  f.close = skin.button(f, L.close, 80, 24)
  f.close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 12)
  f.close:SetScript("OnClick", function() f:Hide() end)
  -- The roll stays: OnHide also runs when a parent hides (Alt+Z), and the box comes back with it.
  f:SetScript("OnHide", function()
    f.reason:ClearFocus()
    f.url:ClearFocus()
  end)
  if UISpecialFrames then table.insert(UISpecialFrames, FRAME_NAME) end
  f:Hide()
  frame = f
  return f
end

local function open(kind, title, past, index, record)
  local f = frame or build()
  f.kind, f.past, f.index, f.record = kind, past, index, record
  f.title:SetText(title)
  f.reason:SetText("")
  setLink(f, nil)
  showCap(f, atCap(today()))
  f:Show()
  f.reason:SetFocus()
end

function ReportBox.OpenRoll(past, i)
  open("roll", L.titleRoll, past, i, nil)
end

function ReportBox.OpenRecord(record)
  local past, i = currentRoll(record)
  if not past then return false end
  open("roll", L.titleRoll, past, i, record)
  return true
end

function ReportBox.OpenProblem()
  open("problem", L.titleProblem, nil, nil)
end
