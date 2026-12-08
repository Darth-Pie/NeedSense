local _, ns = ...

-- The hub's Loot page (loot recap design 6.7 to 6.9): who got what, who needed it, and what each item would have done
-- for each player, from the loot log (Game/LootLog.lua). The page key is "loot": the recap notices and /ns loot open it
-- with ns.Hub.Show("Loot").
--
-- Model(fold) -> { title, summary,
--   sections = { { key, kind = "boss"|"other"|"trash", name, folded, rolls = { roll, ... } }, ... }, olderRuns = n,
--   older = { { key, title, summary, sections }, ... }, past = { { key, title, count, rolls }, ... } }
--   The newest run. title is "<instance> (<Mon d>)", summary "<n> rolls . <k> to you . cleared when you leave the group".
--   Sections: one per boss, the one with the newest roll first, then "Other" (rolls not tied to an encounter yet), then
--   "Trash" (folded). older: the earlier runs of this group, newest first (the page folds them). With no current run
--   there is no title and sections is empty; older and past are still filled.
--   past (report-link design 3): LootLog.Past()'s nameless copies, read fresh on each call, newest first; title as
--   above, count its rolls, rolls in the copy's order, or nil while the copy is folded. fold is the page's fold state
--   ([key] = true/false, nil for the default): a copy's rolls are made only when the Past runs heading and its own
--   are both unfolded (each folds by default; without fold, as for Post and Copy, none are), by PastRows(copy), once
--   per copy: a copy never changes after it is written, and a copy that replaces it is another table (final review
--   F2: rebuilding every past roll on each redraw cost 18 ms a call at 5 x 50 rolls x 40 players). A past roll is
--   drawn like a current one with "Player N" for every name and no marks (a copy has none, and no boss either, so its
--   rolls are not split into sections).
--   roll = { item = link, itemName, said, winner = { name, choice, roll, gainText, master } | nil, result, done,
--   marks = { { name, text } }, others, report }. master (master-loot design 6.6): "self" for a master-loot award
--   the looter gave to themselves, "award" for any other (a past copy keeps only that it was one, so its awards are
--   all "award"), nil for a roll. The row reads "<name> . master loot . <gain>" ("master loot, to themselves" for
--   "self"), CopyText "<name> (master loot, <gain>)"; PostLines are the same as for a roll. A bad award's mark is the
--   master looter's, under their name, as any mark. report = { record } for a current-run roll (the Report link
--   gives the record to ReportBox.OpenRecord, which finds it in LootLog.Runs() and reports Report.NamelessRun(its
--   run)'s roll at its index, on the click and again on each Make link: NamelessRun keeps a run's rolls index for
--   index), or { past = the copy, index } for a past one (reported while the copy is still in LootLog.Past()). A
--   roll or copy that has left the log by the click opens nothing.
--   said: "NeedSense: <the advice's first line, shortened>", never worded as if it was said in chat (the log keeps the
--   advice even when it was not posted), for a BoE item as for a BoP one (owner decision 2026-12-07); nil without
--   advice.
--   gainText: "+22%", "empty slot", "can't use" or "?" (went unchecked, or no snapshot: a merged record).
--   marks (display only, design 4: never posted, copied or shared): the text is Format.MarkText of the mark the loot log
--   recorded when the offense settled ({ type, rollerGain, best, why }), e.g. "Needed at most +2% while Kaelith gained at
--   least +22%" or "Needed when it was no upgrade for anyone". The Gains rows are not read, so a mark never contradicts
--   the offense it records; a pardon in the reputation store does not remove it. others: every other player's gain and
--   choice, best first ("Kaelith +22% (Need)"), wrapped on the page.
-- PostLines() -> { line, ... }: "[NeedSense recap] <boss>: [item] — <winner>, ..." per section of the newest run, oldest
--   boss first, Trash last; each under 255 bytes (what doesn't fit becomes "+N more"), at most 6 lines: past that the
--   oldest sections are left out and the first line says how many entries ("+N earlier"). No marks, no gains. Boss
--   and winner names go through LootChat.Clean (no "|" escape code or control character from stored text reaches chat;
--   only the item links carry "|"; final review 5). The
--   prefix is not "[NeedSense]" on purpose: other clients treat that one as a peer's line (Announce's seen-line guard).
-- Post() -> bool: sends PostLines() on Announce.Channel() (the user asked, so there is no election and announcing may be
--   off), at most once per Defaults.recapPostCooldownSec.
-- CopyText() -> string: the newest run as plain text (no link codes, no marks).
-- Post and Copy read only the newest run: never the older runs, never Past runs.
-- Build(parent) / Render(page): the hub page contract. Rows are pooled, each with its "Report" text button at the row's
--   top right (it opens ns.ReportBox.OpenRoll for the roll the row draws; the winner text narrows to make room). After
--   the older runs, a folded "Past runs (<n>)" heading holds the past runs, each folded. With no current run the list
--   starts below the empty text, so Past runs stay reachable after the group breaks up.
local LootPage = {}
ns.LootPage = LootPage

local L = {
  prefix = "[NeedSense recap]",
  dash = " \226\128\148 ", -- between an item and its winner; the game font has no right arrow (U+2192)
  dot = " \194\183 ",
  unknown = "Unknown",
  trash = "Trash",
  other = "Other",
  boss = "Boss %d",
  roll = "%d roll",
  rolls = "%d rolls",
  summary = "%s \194\183 %d to you \194\183 cleared when you leave the group",
  said = "NeedSense: %s",
  passed = "Everyone passed",
  passedLower = "everyone passed",
  rolling = "Rolling",
  stillRolling = "still rolling",
  unchecked = "?",
  emptySlot = "empty slot",
  cannotUse = "can't use",
  more = "+%d more",
  earlier = "+%d earlier",
  markFor = "%s: %s",
  choice = { need = "Need", greed = "Greed", pass = "Pass" },
  post = "Post",
  copy = "Copy",
  clear = "Clear",
  empty = "No group rolls yet. They appear here while you are in a group, and are cleared when you leave it.",
  copyLabel = "Ctrl+C to copy",
  close = "Close",
  postNothing = "Nothing to post yet.",
  postNoGroup = "You are not in a group.",
  posted = "Posted %d lines to the group.",
  copyNothing = "Nothing to copy yet.",
  report = "Report",
  pastRuns = "Past runs (%d)",
  player = "Player %s",
  masterLoot = "master loot",
  masterSelf = "master loot, to themselves",
}

local MAX_LINE = 254   -- chat takes 255 bytes
local MAX_LINES = 6
local SAID_MAX = 90

local function readable(v) return type(v) == "string" and v ~= "" and ns.Addon.Readable(v) end

local function listed(count, one, many) return (count == 1 and one or many):format(count) end

-- Text ----------------------------------------------------------------------------------------------------------------

local function number(n)
  if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then return nil end
  return n
end

local function pct(n) return ("%+d%%"):format(math.floor(n + 0.5)) end

-- A Gains row as the text a player's gain shows.
local function gainText(row)
  if not row then return L.unchecked end
  local n = number(row.gainPct)
  if n then return pct(n) end
  if row.emptySlot then return L.emptySlot end
  if row.canUse == false then return L.cannotUse end
  return L.unchecked
end

-- A string cut to `max` bytes without splitting a UTF-8 character, with an ellipsis when it was cut.
local function shorten(s, max)
  if #s <= max then return s end
  local cut = max
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 128 or b >= 192 then break end
    cut = cut - 1
  end
  return s:sub(1, cut) .. "\226\128\166"
end

local function plainName(link)
  if not readable(link) then return "?" end
  return link:match("%[(.-)%]") or link
end

local function rowsByGuid(gains)
  local by = {}
  for _, r in ipairs(type(gains) == "table" and gains or {}) do
    if r.guid then by[r.guid] = r end
  end
  return by
end

-- The current roster's name first (Task 11: a shared record stores the sender's short
-- name), else the name stored with the choice, else the gains row's, else "?".
local function nameOf(record, guid, by)
  local m = ns.Roster.Members()[guid]
  if m and readable(m.name) then return m.name end
  local c = record.choices and record.choices[guid]
  if c and readable(c.name) then return c.name end
  local r = by[guid]
  if r and readable(r.name) then return r.name end
  return "?"
end

local function winnerOf(record, by)
  local guid = record.winner
  if not guid then return nil end
  local c = record.choices and record.choices[guid]
  local master
  if record.master then master = record.looter == guid and "self" or "award" end
  return {
    name = nameOf(record, guid, by),
    choice = c and c.choice or nil,
    roll = c and c.roll or nil,
    gainText = gainText(by[guid]),
    master = master,
  }
end

-- "master loot" or "master loot, to themselves" for an award's winner, nil for a roll's.
local function masterText(w)
  if w.master == "self" then return L.masterSelf end
  if w.master then return L.masterLoot end
  return nil
end

-- Every other player's gain with their choice when known ("Kaelith +22% (Need)"): an empty slot first, then the biggest
-- gain, unchecked players last. A player who chose but has no Gains row (a merged record) shows "?". A player who can't
-- use the item shows only when they chose ("Grok can't use (Need)", final review 3).
local function othersOf(record, by)
  local list = {}
  local function entry(guid, rank, value, text)
    local c = record.choices and record.choices[guid]
    local what = c and c.choice and L.choice[c.choice]
    list[#list + 1] = { rank = rank, value = value, name = nameOf(record, guid, by),
      text = text .. (what and (" (" .. what .. ")") or "") }
  end
  for _, r in ipairs(type(record.gains) == "table" and record.gains or {}) do
    local chose = record.choices and record.choices[r.guid] and record.choices[r.guid].choice
    if r.guid ~= record.winner and (r.emptySlot or number(r.gainPct) or r.canUse or chose) then
      local rank, value = 2, 0
      if r.emptySlot and not number(r.gainPct) then
        rank = 0
      elseif number(r.gainPct) then
        rank, value = 1, -r.gainPct
      end
      entry(r.guid, rank, value, gainText(r))
    end
  end
  for guid, c in pairs(record.choices or {}) do
    if guid ~= record.winner and c.choice and not by[guid] then entry(guid, 2, 0, L.unchecked) end
  end
  table.sort(list, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.value ~= b.value then return a.value < b.value end
    return a.name < b.name
  end)
  local parts = {}
  for _, e in ipairs(list) do parts[#parts + 1] = e.name .. " " .. e.text end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

-- The mark words itself from the offense it recorded (Format.MarkText); the Gains rows are not read.
local function markText(mark)
  return ns.Format.MarkText(mark)
end

local function marksOf(record, by)
  local list = {}
  for guid, mark in pairs(type(record.marks) == "table" and record.marks or {}) do
    local name = nameOf(record, guid, by)
    list[#list + 1] = { name = name, text = markText(mark) }
  end
  table.sort(list, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.text < b.text
  end)
  return list
end

-- Advice saved before 2026-12-08 has a right arrow (U+2192) after the item, which the game font draws as an empty box:
-- it is shown with the em dash new advice uses. The saved text is left as it is.
local OLD_ARROW = "\226\134\146" -- glyph check: never printed, only matched
local DASH = "\226\128\148"

local function saidOf(record)
  if not readable(record.said) then return nil end
  local first = (record.said:match("^(.-) / ") or record.said):gsub(OLD_ARROW, DASH)
  return L.said:format(shorten(first, SAID_MAX))
end

local function rollOf(record)
  local by = rowsByGuid(record.gains)
  local winner = winnerOf(record, by)
  local result
  if not winner then result = record.done and L.passed or L.rolling end
  return {
    item = record.itemLink,
    itemName = plainName(record.itemLink),
    said = saidOf(record),
    winner = winner,
    result = result,
    done = record.done and true or false,
    marks = marksOf(record, by),
    others = othersOf(record, by),
  }
end

-- Model ---------------------------------------------------------------------------------------------------------------

local function runTitle(run)
  local name = readable(run.instance) and run.instance or L.unknown
  local at = tonumber(run.startedAt)
  if at and type(date) == "function" then
    local ok, text = pcall(function() return date("%b", at) .. " " .. tonumber(date("%d", at)) end)
    if ok then return name .. " (" .. text .. ")" end
  end
  return name
end

local function sectionName(run, enc)
  if enc == 0 then return L.trash, "trash" end
  if enc == nil then return L.other, "other" end
  local name = run.bosses and run.bosses[enc]
  if readable(name) then return name, "boss" end
  return L.boss:format(tonumber(enc) or 0), "boss"
end

local KIND_RANK = { boss = 0, other = 1, trash = 2 }

local function runModel(run)
  local key = tostring(run.startedAt) .. ":" .. tostring(run.instance)
  local groups, order, mine = {}, {}, 0
  local me = UnitGUID("player")
  for i, record in ipairs(run.rolls or {}) do
    local enc = record.encounterID
    local gkey = enc == nil and "other" or enc
    local g = groups[gkey]
    if not g then
      g = { enc = enc, rolls = {} }
      groups[gkey] = g
      order[#order + 1] = g
    end
    g.last = i
    local roll = rollOf(record)
    roll.report = { record = record }
    g.rolls[#g.rolls + 1] = roll
    if me and record.winner == me then mine = mine + 1 end
  end
  local sections = {}
  for _, g in ipairs(order) do
    local name, kind = sectionName(run, g.enc)
    sections[#sections + 1] = { key = key .. ":" .. tostring(g.enc or "other"), kind = kind, name = name,
      folded = kind == "trash", rolls = g.rolls, last = g.last }
  end
  table.sort(sections, function(a, b)
    if a.kind ~= b.kind then return KIND_RANK[a.kind] < KIND_RANK[b.kind] end
    return a.last > b.last
  end)
  for _, s in ipairs(sections) do s.last = nil end
  local count = #(run.rolls or {})
  return {
    key = key,
    title = runTitle(run),
    summary = L.summary:format(listed(count, L.roll, L.rolls), mine),
    sections = sections,
  }
end

-- A past roll (from a nameless copy) as a record rollOf draws: each player keyed by their number and named
-- "Player N" (a number never matches a roster GUID), with no marks.
local function pastRecord(roll)
  local choices, gains, winner = {}, {}, nil
  for _, p in ipairs(type(roll.players) == "table" and roll.players or {}) do
    if type(p) == "table" and p.n ~= nil then
      local name = L.player:format(tostring(p.n))
      choices[p.n] = { name = name, choice = p.choice, roll = p.roll }
      gains[#gains + 1] = { guid = p.n, name = name, gainPct = p.gain, canUse = p.canUse, emptySlot = p.emptySlot }
      if p.won then winner = p.n end
    end
  end
  return { itemLink = roll.item, bop = roll.bop, said = roll.said, done = roll.done, choices = choices, gains = gains,
    winner = winner, master = roll.master }
end

-- The rows of a past copy, its rolls in order (the row builder Model calls, through this table).
function LootPage.PastRows(copy)
  local rolls = {}
  for i, roll in ipairs(type(copy.rolls) == "table" and copy.rolls or {}) do
    local r = rollOf(pastRecord(type(roll) == "table" and roll or {}))
    r.report = { past = copy, index = i }
    rolls[#rolls + 1] = r
  end
  return rolls
end

local PAST_KEY = "past" -- the Past runs heading's fold key

-- [copy] = its rows. A copy never changes once written, and a copy that replaces it (or a prune or Clear that drops
-- it) is another table, so its rows are built once; weak keys let a dropped copy's rows go with it.
local pastRows = setmetatable({}, { __mode = "k" })

local function pastModel(copy, shown)
  local key = "past:" .. tostring(copy.copiedAt) .. ":" .. tostring(copy.startedAt) .. ":" .. tostring(copy.instance)
  local rolls
  if shown(key) then
    rolls = pastRows[copy]
    if not rolls then
      rolls = LootPage.PastRows(copy)
      pastRows[copy] = rolls
    end
  end
  return {
    key = key,
    title = runTitle(copy),
    count = type(copy.rolls) == "table" and #copy.rolls or 0,
    rolls = rolls,
  }
end

function LootPage.Model(fold)
  local runs = ns.LootLog.Runs()
  local run = runs[#runs]
  local model = run and runModel(run) or { sections = {} }
  model.older = {}
  for i = #runs - 1, 1, -1 do model.older[#model.older + 1] = runModel(runs[i]) end
  model.olderRuns = #model.older
  model.past = {}
  fold = fold or {}
  local function shown(key) return fold[PAST_KEY] == false and fold[key] == false end -- both fold by default
  local past = ns.LootLog.Past() -- read fresh: a prune or Clear replaces the list
  for i = #past, 1, -1 do
    if type(past[i]) == "table" then model.past[#model.past + 1] = pastModel(past[i], shown) end
  end
  return model
end

-- Post and Copy ---------------------------------------------------------------------------------------------------------

-- The newest run's sections in the order they happened: bosses oldest first, then "Other", then Trash.
local function chronological(model)
  local list = {}
  for i = #model.sections, 1, -1 do
    if model.sections[i].kind == "boss" then list[#list + 1] = model.sections[i] end
  end
  for _, kind in ipairs({ "other", "trash" }) do
    for _, s in ipairs(model.sections) do
      if s.kind == kind then list[#list + 1] = s end
    end
  end
  return list
end

-- One chat line: the head, then as many entries as fit, then "+N more" for the rest.
local function buildLine(head, entries)
  local function joined(n)
    local text = head
    if n > 0 then text = text .. " " .. table.concat(entries, ", ", 1, n) end
    if n < #entries then text = text .. (n > 0 and ", " or " ") .. L.more:format(#entries - n) end
    return text
  end
  for n = #entries, 0, -1 do
    local text = joined(n)
    if #text <= MAX_LINE then return text end
  end
  return joined(0)
end

function LootPage.PostLines()
  local C = ns.LootChat
  local sections = {}
  for _, s in ipairs(chronological(LootPage.Model())) do
    local entries = {}
    for _, r in ipairs(s.rolls) do
      if readable(r.item) and (r.winner or r.done) then
        local who = r.winner and C.Clean(r.winner.name, C.NAME_BYTES) or L.passedLower
        entries[#entries + 1] = r.item .. L.dash .. who
      end
    end
    if #entries > 0 then sections[#sections + 1] = { name = C.Clean(s.name, C.BOSS_BYTES), entries = entries } end
  end
  local lines, first = {}, 1
  if #sections > MAX_LINES then -- the oldest are left out, counted on the first line
    first = #sections - MAX_LINES + 2
    local left = 0
    for j = 1, first - 1 do left = left + #sections[j].entries end
    lines[1] = L.prefix .. " " .. L.earlier:format(left)
  end
  for i = first, #sections do
    lines[#lines + 1] = buildLine(L.prefix .. " " .. sections[i].name .. ":", sections[i].entries)
  end
  return lines
end

local function winnerCopy(w)
  local detail = { masterText(w) }
  local what = w.choice and L.choice[w.choice]
  if what then detail[#detail + 1] = what .. (w.roll and (" " .. w.roll) or "") end
  detail[#detail + 1] = w.gainText
  return w.name .. " (" .. table.concat(detail, ", ") .. ")"
end

function LootPage.CopyText()
  local model = LootPage.Model()
  if not model.title then return "" end
  local lines = { model.title }
  for _, s in ipairs(chronological(model)) do
    lines[#lines + 1] = s.name
    for _, r in ipairs(s.rolls) do
      local line = "- " .. r.itemName .. ": "
      if r.winner then
        line = line .. winnerCopy(r.winner) .. "."
      else
        line = line .. (r.done and L.passedLower or L.stillRolling) .. "."
      end
      if r.others then line = line .. " " .. r.others .. "." end
      lines[#lines + 1] = line
    end
  end
  return table.concat(lines, "\n")
end

local postedAt

local function cooling()
  return postedAt ~= nil and GetTime() - postedAt < ns.Defaults.recapPostCooldownSec
end

local function refreshHub()
  if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
end

function LootPage.Post()
  if cooling() then return false end
  local lines = LootPage.PostLines()
  if #lines == 0 then
    ns.Print(L.postNothing, "post")
    return false
  end
  local channel = ns.Announce.Channel()
  if not channel then
    ns.Print(L.postNoGroup, "post")
    return false
  end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local sent = 0
  for _, line in ipairs(lines) do
    local ok, err = pcall(send, line, channel)
    if ok then sent = sent + 1 else geterrorhandler()(err) end
  end
  if sent == 0 then return false end
  postedAt = GetTime()
  ns.Print(L.posted:format(sent), "post")
  C_Timer.After(ns.Defaults.recapPostCooldownSec, refreshHub)
  refreshHub()
  return true
end

-- The copy popup: a skinned frame with an edit box holding the text, selected, that puts the text back when typed into.
local copyFrame

local function copyPopup()
  if copyFrame then return copyFrame end
  local skin = ns.skin
  local f = CreateFrame("Frame", "NeedSenseLootCopy", UIParent)
  f:SetSize(440, 280)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:EnableMouse(true)
  f.box = skin.box(f, skin.RADIUS.window, "fill", "border")
  f.label = skin.text(f, "normal", "accent", 400)
  f.label:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
  f.label:SetText(L.copyLabel)
  local area = CreateFrame("Frame", nil, f)
  area:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -34)
  area:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 44)
  local scroll = skin.scroll(area)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  if GameFontHighlightSmall then edit:SetFontObject(GameFontHighlightSmall) end
  edit:SetWidth(390)
  scroll:SetScrollChild(edit)
  edit:SetScript("OnTextChanged", function(self, user)
    if user then
      self:SetText(f.text or "")
      self:HighlightText()
    end
  end)
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  f.edit = edit
  local close = skin.button(f, L.close, 80, 24)
  close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
  close:SetScript("OnClick", function() f:Hide() end)
  f.close = close
  if UISpecialFrames then table.insert(UISpecialFrames, "NeedSenseLootCopy") end
  f:Hide()
  copyFrame = f
  return f
end

local function openCopy()
  local text = LootPage.CopyText()
  if text == "" then
    ns.Print(L.copyNothing, "copy")
    return
  end
  local f = copyPopup()
  f.text = text
  f:Show()
  f.edit:SetText(text)
  f.edit:HighlightText()
  f.edit:SetFocus()
end

-- Rendering -----------------------------------------------------------------------------------------------------------

local CHILD_W = 500
local HEADER_H = 46   -- the title, summary and buttons above the list
local HEAD_H, LINE_H, FIRST_H, ROW_PAD = 22, 14, 16, 6
local WINNER_X = 250
local REPORT_W, REPORT_GAP = 46, 4 -- the row's Report link, and the room left before it
local INDENT = 14
local SCROLL_INSET_LEFT, SCROLL_INSET_TOP, SCROLL_INSET_BOTTOM = 12, 10, 10 -- skin.scroll's insets in its parent
local SCROLL_RIGHT_OUT = 16

local builtPage -- the page Build made (for the redraw coalescing at the end of this file)

local function setColor(fs, name) fs:SetTextColor(ns.skin.color(name)) end

local function showTooltip(self)
  local link = self.link
  if not readable(link) or not GameTooltip or not GameTooltip.SetHyperlink then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
  if ok then GameTooltip:Show() end
end

local function hideTooltip()
  if GameTooltip then GameTooltip:Hide() end
end

-- The Report link: the roll the row draws, nameless, found in the log as it is now. The page redraws at most once per
-- REDRAW_SEC, so the log can change under a drawn row (a trim, a record moved or put in mid-run, a Clear, a prune):
-- a current roll's record goes to ReportBox.OpenRecord, which finds it by identity among LootLog.Runs()' rolls and
-- reports it through Report.NamelessRun of the run holding it now (that run's token set first, LootLog.Token), and
-- again on each Make link; a past roll's copy must still be in LootLog.Past() (a copy's rolls never change). A roll
-- or copy that has left the log opens nothing; the redraw is at most REDRAW_SEC away.
local function pastKept(copy)
  for _, c in ipairs(ns.LootLog.Past()) do
    if c == copy then return true end
  end
  return false
end

local function openReport(self)
  local target = self.target
  if not target or not ns.ReportBox then return end
  if target.past then
    if pastKept(target.past) then ns.ReportBox.OpenRoll(target.past, target.index) end
    return
  end
  ns.ReportBox.OpenRecord(target.record)
end

local function newReportLink(row)
  local skin = ns.skin
  local link = CreateFrame("Button", nil, row)
  link:SetSize(REPORT_W, FIRST_H)
  link:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
  link.label = skin.text(link, "small", "accent")
  link.label:SetPoint("TOPRIGHT", link, "TOPRIGHT", 0, -2)
  link.label:SetJustifyH("RIGHT")
  link:SetFontString(link.label)
  link:SetText(L.report)
  link:SetScript("OnEnter", function(self) setColor(self.label, "accentLight") end)
  link:SetScript("OnLeave", function(self) setColor(self.label, "accent") end)
  link:SetScript("OnClick", openReport)
  return link
end

local function newRow(page)
  local skin = ns.skin
  local row = CreateFrame("Frame", nil, page.child)
  row.item = skin.text(row, "normal", "text", 230)
  row.item:SetPoint("TOPLEFT", row, "TOPLEFT", 6, 0)
  row.item:SetWordWrap(false)
  row.hit = CreateFrame("Button", nil, row)
  row.hit:SetPoint("TOPLEFT", row, "TOPLEFT", 6, 0)
  row.hit:SetSize(230, FIRST_H)
  row.hit:SetScript("OnEnter", showTooltip)
  row.hit:SetScript("OnLeave", hideTooltip)
  row.report = newReportLink(row)
  row.winner = skin.text(row, "normal", "text", CHILD_W - WINNER_X)
  row.winner:SetPoint("TOPLEFT", row, "TOPLEFT", WINNER_X, 0)
  row.winner:SetWordWrap(false)
  row.said = skin.text(row, "small", "dim", CHILD_W - 12)
  row.said:SetWordWrap(false)
  row.marks = {}
  row.others = skin.text(row, "small", "dim", CHILD_W - 12)
  row.others:SetWordWrap(true)
  page.rows[#page.rows + 1] = row
  return row
end

local function winnerLine(roll)
  local w = roll.winner
  if not w then return roll.result, "dim" end
  local parts = { w.name, masterText(w) }
  local what = w.choice and L.choice[w.choice]
  if what then parts[#parts + 1] = what .. (w.roll and (" " .. w.roll) or "") end
  parts[#parts + 1] = w.gainText
  return table.concat(parts, L.dot), "text"
end

-- Draws one roll at `y` (positive down) and returns the y below it.
local function drawRoll(page, index, roll, indent, y)
  local skin = ns.skin
  local row = page.rows[index] or newRow(page)
  row:SetPoint("TOPLEFT", page.child, "TOPLEFT", indent, -y)
  row:SetWidth(CHILD_W - indent)
  row.item:SetText(readable(roll.item) and roll.item or roll.itemName)
  row.hit.link = roll.item
  row.report.target = roll.report
  if roll.report then row.report:Show() else row.report:Hide() end
  row.winner:SetWidth(CHILD_W - indent - WINNER_X - REPORT_W - REPORT_GAP)
  local text, color = winnerLine(roll)
  row.winner:SetText(text)
  setColor(row.winner, color)
  local down = FIRST_H
  if roll.said then
    row.said:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -down)
    row.said:SetText(roll.said)
    row.said:Show()
    down = down + LINE_H
  else
    row.said:SetText("")
    row.said:Hide()
  end
  for i, mark in ipairs(roll.marks) do
    local fs = row.marks[i]
    if not fs then
      fs = skin.text(row, "small", "warning", CHILD_W - 12)
      fs:SetWordWrap(false)
      row.marks[i] = fs
    end
    fs:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -down)
    fs:SetText(L.markFor:format(mark.name, mark.text))
    fs:Show()
    down = down + LINE_H
  end
  for i = #roll.marks + 1, #row.marks do
    row.marks[i]:SetText("")
    row.marks[i]:Hide()
  end
  if roll.others then
    row.others:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -down)
    row.others:SetText(roll.others)
    row.others:Show()
    local h = row.others.GetStringHeight and row.others:GetStringHeight()
    down = down + math.max(LINE_H, tonumber(h) or LINE_H)
  else
    row.others:SetText("")
    row.others:Hide()
  end
  down = down + ROW_PAD
  row:SetHeight(down)
  row:Show()
  return y + down
end

local function newHead(page)
  local skin = ns.skin
  local head = CreateFrame("Button", nil, page.child)
  head:SetHeight(HEAD_H)
  head.label = skin.text(head, "normal", "accent", CHILD_W)
  head.label:SetPoint("LEFT", head, "LEFT", 0, 0)
  head.label:SetWordWrap(false)
  head:SetScript("OnClick", function(self)
    local current = page.fold[self.foldKey]
    if current == nil then current = self.foldDefault end
    page.fold[self.foldKey] = not current
    LootPage.Render(page)
  end)
  page.heads[#page.heads + 1] = head
  return head
end

local function folded(page, key, default)
  local v = page.fold[key]
  if v == nil then return default end
  return v
end

function LootPage.Build(parent)
  local skin = ns.skin
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints(parent)
  page.fold = {}
  page.rows, page.heads = {}, {}

  page.title = skin.text(page, "normal", "bright", 330)
  page.title:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
  page.summary = skin.text(page, "small", "dim", 360)
  page.summary:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -18)

  page.clear = skin.button(page, L.clear, 60, 20)
  page.clear:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
  page.clear:SetScript("OnClick", function() ns.LootLog.Clear() end)
  page.copy = skin.button(page, L.copy, 60, 20)
  page.copy:SetPoint("TOPRIGHT", page, "TOPRIGHT", -66, 0)
  page.copy:SetScript("OnClick", openCopy)
  page.post = skin.button(page, L.post, 60, 20)
  page.post:SetPoint("TOPRIGHT", page, "TOPRIGHT", -132, 0)
  page.post:SetScript("OnClick", function() LootPage.Post() end)

  page.empty = skin.text(page, "normal", "dim", 460)
  page.empty:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -HEADER_H)
  page.empty:SetText(L.empty)

  local box = CreateFrame("Frame", nil, page)
  box:SetPoint("TOPLEFT", page, "TOPLEFT", -SCROLL_INSET_LEFT, -(HEADER_H - SCROLL_INSET_TOP))
  box:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", SCROLL_RIGHT_OUT, -SCROLL_INSET_BOTTOM)
  local scroll = skin.scroll(box)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(CHILD_W, 1)
  scroll:SetScrollChild(child)
  page.scroll, page.child = scroll, child
  builtPage = page
  return page
end

function LootPage.Render(page)
  local model = LootPage.Model(page.fold)
  page.title:SetText(model.title or "")
  page.summary:SetText(model.summary or "")
  page.post:SetEnabled(not cooling())
  local none = model.title == nil
  if none then page.empty:Show() else page.empty:Hide() end

  local y, nRow, nHead = 0, 0, 0
  if none then -- Past runs (the only list then) start below the empty text
    local h = page.empty.GetStringHeight and tonumber(page.empty:GetStringHeight()) or 0
    y = math.max(h, 2 * LINE_H) + ROW_PAD
  end
  local function head(text, key, default, indent, color)
    nHead = nHead + 1
    local h = page.heads[nHead] or newHead(page)
    h.foldKey, h.foldDefault = key, default
    h:SetPoint("TOPLEFT", page.child, "TOPLEFT", indent, -y)
    h:SetWidth(CHILD_W - indent)
    h.label:SetText((folded(page, key, default) and "+ " or "- ") .. text)
    setColor(h.label, color)
    h:Show()
    y = y + HEAD_H
    return not folded(page, key, default)
  end
  local function sections(list, indent)
    for _, s in ipairs(list) do
      local label = s.name .. " (" .. #s.rolls .. ")"
      if head(label, s.key, s.folded, indent, "accent") then
        for _, roll in ipairs(s.rolls) do
          nRow = nRow + 1
          y = drawRoll(page, nRow, roll, indent + INDENT, y)
        end
      end
    end
  end
  if not none then sections(model.sections, 0) end
  for _, run in ipairs(model.older) do
    local label = run.title .. L.dot .. run.summary:match("^(.-)" .. L.dot)
    if head(label, run.key, true, 0, "accentDim") then sections(run.sections, INDENT) end
  end
  if #model.past > 0 and head(L.pastRuns:format(#model.past), PAST_KEY, true, 0, "accentDim") then
    for _, run in ipairs(model.past) do
      local label = run.title .. L.dot .. listed(run.count, L.roll, L.rolls)
      if head(label, run.key, true, INDENT, "accentDim") then
        for _, roll in ipairs(run.rolls or {}) do
          nRow = nRow + 1
          y = drawRoll(page, nRow, roll, 2 * INDENT, y)
        end
      end
    end
  end

  for i = nRow + 1, #page.rows do
    page.rows[i]:Hide()
    page.rows[i].report.target = nil -- a hidden row keeps no roll alive
  end
  for i = nHead + 1, #page.heads do page.heads[i]:Hide() end
  page.child:SetHeight(math.max(1, y))
end

-- Log-driven redraws (final review 12): in a raid the log changes many times a second, so at most one redraw per
-- REDRAW_SEC. A change after a quiet REDRAW_SEC draws at once; the changes within it become one redraw when it ends
-- (one deferral, drawn from the log as it is then). Only while the Loot page is on screen (IsVisible: the window and
-- the page shown): a hidden page is drawn fresh when it is shown. Without C_Timer.After every change draws at once.
local REDRAW_SEC = 1
local redrawnAt, redrawHeld = nil, false

local function onScreen() return builtPage ~= nil and builtPage:IsVisible() and true or false end

local function onLogChange()
  if redrawHeld or not onScreen() then return end
  local now = GetTime()
  local canWait = type(C_Timer) == "table" and type(C_Timer.After) == "function"
  if redrawnAt == nil or now - redrawnAt >= REDRAW_SEC or not canWait then
    redrawnAt = now
    refreshHub()
    return
  end
  redrawHeld = true
  C_Timer.After(redrawnAt + REDRAW_SEC - now, function()
    redrawHeld = false
    if not onScreen() then return end
    redrawnAt = GetTime()
    refreshHub()
  end)
end

-- Through the table, so a replaced Hub.Refresh is the one called. The hub loads after this file.
ns.LootLog.OnChange(onLogChange)
