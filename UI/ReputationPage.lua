local _, ns = ...

-- The hub's Reputation page (reputation tracker design 6.5 to 6.7): the private 90-day record of Needs NeedSense judged
-- unfair, to read, pardon, add to and clear. Laid out like the Loot page (UI/LootPage.lua). The page key is "reputation":
-- /ns rep opens it with ns.Hub.Show("reputation"). Nothing here is ever sent anywhere.
--
-- Model(now) -> { rows = { { guid, name, class, points|nil, noteText|nil, lastSeen = "<Mon d>",
--     offenses = { { index, text }, ... } }, ... }, emptyText|nil }
--   Fade first: RepStore.Fade(db, now) runs before every read (writer 6), so the window never shows an offense past
--   fadeDays and the store loses it too. now defaults to time(). Without the store (before ADDON_LOADED): no rows.
--   Rows: highest active points first ("your note" rows by their points too; a player with only a note has none), then by
--   name. points is nil for a player with a note and no active offense. offenses: newest first, each with `index`, its
--   position in the store (what RepStore.Pardon takes; never the display position), and
--   text = "<itemName>: " .. Format.MarkText(offense) .. " . <Mon d> . <instance> . won|lost" (no "<itemName>: " when
--   the offense has no item name). A master looter's offense (asLooter, master-loot design 6.7) ends ". master loot"
--   in place of won|lost, and its mark text starts "As master looter: ".
-- Lines(entry) -> { text, ... }: the note's text (when there is a note), then each active offense's evidence text, newest
--   first. The Model's offense texts and the Group page's hover list come from the same formatting.
-- Pardon(guid, index) -> bool: deletes that one offense, no confirmation. A player left with no offense and no note goes
--   too (RepStore.Pardon).
-- PardonPlayer(guid): a popup (a NeedSense frame, ruling 9) asks first; "Pardon player" deletes the player whole,
--   "Cancel" and Escape change nothing.
-- Add(note) -> bool: RepStore.AddNote for the target when it is a group member or a player (never the user), else a
--   dropdown of Roster.Members() asks whom the note is for and the note is stored when one is picked (returns false then).
--   A target the client will not let NeedSense read (secret values, in combat) writes nothing and opens no dropdown: a
--   local line says to add the note after the fight. True only when a note was written now.
-- Clear goes through RepTracker.ConfirmClear.
-- All four writers work with the tracker off (ruling 5): the setting only stops recording, the roster refresh and warnings.
-- Build(parent) / Render(page): the hub page contract. Rows are pooled.
local ReputationPage = {}
ns.ReputationPage = ReputationPage

local L = {
  dot = " \194\183 ",
  unknown = "Unknown",
  won = "won",
  lost = "lost",
  empty = "No one recorded. NeedSense records a Need only when it was unfair under every spec of that player's class.",
  points = "%.1f points",
  seen = "seen %s",
  note = "Your note: \"%s\"",
  pardon = "Pardon",
  pardonAll = "Pardon all",
  add = "Add note",
  clear = "Clear",
  popupText = "Forget everything NeedSense recorded about %s? This cannot be undone.",
  popupThis = "this player",
  popupConfirm = "Pardon player",
  popupCancel = "Cancel",
  noNote = "Type a note first.",
  noMembers = "Target a player, or join a group, to add a note.",
  secretTarget = "Can't read your target during combat. Add the note after the fight.",
  masterLoot = "master loot",
}

local function now()
  if type(time) == "function" then return time() end
end

local function dateText(t)
  if type(date) ~= "function" or type(t) ~= "number" then return "?" end
  return date("%b ", t) .. tonumber(date("%d", t))
end

local function classText(token)
  if type(token) ~= "string" or token == "" then return nil end
  return token:sub(1, 1):upper() .. token:sub(2):lower()
end

local function refreshHub()
  if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
end

-- Model ---------------------------------------------------------------------------------------------------------------

-- "<item>: " in front, the way the Loot page names a line's subject (final review M2); none without an item name.
local function offenseText(o)
  local instance = type(o.instance) == "string" and o.instance ~= "" and o.instance or L.unknown
  local item = type(o.itemName) == "string" and o.itemName ~= "" and (o.itemName .. ": ") or ""
  local outcome = o.won and L.won or L.lost
  if o.asLooter then outcome = L.masterLoot end -- the master looter gave it away: no won or lost
  return item .. ns.Format.MarkText(o) .. L.dot .. dateText(o.time) .. L.dot .. instance .. L.dot .. outcome
end

local function noteText(note) return L.note:format(note) end

-- The evidence texts for one RepStore.Entry: the note first when there is one, then the active offenses newest first
-- (Entry's own order). The Group page's Rep column lists these on hover.
function ReputationPage.Lines(entry)
  local lines = {}
  if type(entry.note) == "string" and entry.note ~= "" then lines[1] = noteText(entry.note) end
  for _, o in ipairs(entry.offenses) do lines[#lines + 1] = offenseText(o) end
  return lines
end

function ReputationPage.Model(at)
  local db = ns.RepTracker.Store()
  at = at or now()
  if not db or not at then return { rows = {}, emptyText = L.empty } end
  ns.RepStore.Fade(db, at)
  local rows = {}
  for guid in pairs(db.players) do
    local entry = ns.RepStore.Entry(db, guid, at)
    if entry then
      local offenses = {}
      for i, o in ipairs(entry.offenses) do
        offenses[i] = { index = o.index, time = o.time, text = offenseText(o) }
      end
      rows[#rows + 1] = {
        guid = guid,
        name = entry.name ~= "" and entry.name or "?",
        class = entry.class,
        points = #offenses > 0 and entry.points or nil,
        noteText = entry.note,
        lastSeen = dateText(entry.lastSeen),
        offenses = offenses,
      }
    end
  end
  table.sort(rows, function(a, b)
    local pa, pb = a.points or 0, b.points or 0
    if pa ~= pb then return pa > pb end
    local na, nb = a.name:lower(), b.name:lower()
    if na ~= nb then return na < nb end
    return a.guid < b.guid
  end)
  return { rows = rows, emptyText = #rows == 0 and L.empty or nil }
end

-- Pardon --------------------------------------------------------------------------------------------------------------

function ReputationPage.Pardon(guid, index, time)
  local db = ns.RepTracker.Store()
  if not db then return false end
  local p = db.players[guid]
  local stored = p and type(index) == "number" and p.offenses[index]
  -- a button drawn before the store changed names a position that may now hold another offense
  local stale = time ~= nil and (not stored or stored.time ~= time)
  local ok = not stale and ns.RepStore.Pardon(db, guid, index)
  refreshHub()
  return ok and true or false
end

local POPUP_NAME = "NeedSensePardonPlayer"
local popup

local function buildPopup()
  local skin = ns.skin
  local f = skin.window(POPUP_NAME, 360, 150, "NeedSense")
  f.text = skin.text(f.page, "normal", "text", 320)
  f.text:SetPoint("TOPLEFT", f.page, "TOPLEFT", 16, -16)
  f.text:SetWordWrap(true)
  f.confirm = skin.button(f.page, L.popupConfirm, 140, 26)
  f.confirm:SetPoint("BOTTOMLEFT", f.page, "BOTTOMLEFT", 16, 16)
  f.confirm:SetScript("OnClick", function()
    f:Hide()
    local db = ns.RepTracker.Store()
    if db and f.guid then
      ns.RepStore.Pardon(db, f.guid)
      refreshHub()
    end
  end)
  f.cancel = skin.button(f.page, L.popupCancel, 100, 26)
  f.cancel:SetPoint("BOTTOMRIGHT", f.page, "BOTTOMRIGHT", -16, 16)
  f.cancel:SetScript("OnClick", function() f:Hide() end)
  return f
end

function ReputationPage.PardonPlayer(guid)
  local db = ns.RepTracker.Store()
  local p = db and db.players[guid]
  if not p then return false end
  if not popup then popup = buildPopup() end
  popup.guid = guid
  popup.text:SetText(L.popupText:format(p.name ~= "" and p.name or L.popupThis))
  popup:Show()
  popup:Raise() -- the page's button opens it over the hub, at the same strata
  return true
end

-- Add -----------------------------------------------------------------------------------------------------------------

local builtPage -- the page Build made

-- nil or a string NeedSense may read: not a secret value (Game/Roster.lua's rule).
local function usable(v) return v == nil or ns.Addon.Readable(v) end

-- The target as guid, name, class when it is a group member or a player; never the user. false instead when the
-- client hands out a secret value for the target's GUID, name or class, or for the user's own GUID it is compared
-- with (in combat; final review M3): nothing about the target may be used then. The name is joined the way
-- Game/Roster.lua joins it, so a surname is kept.
local function targetPlayer()
  if type(UnitExists) ~= "function" or not UnitExists("target") then return nil end
  local guid, own = UnitGUID("target"), UnitGUID("player")
  if not (usable(guid) and usable(own)) then return false end
  if type(guid) ~= "string" or guid == "" or guid == own then return nil end
  local m = ns.Roster.Members()[guid]
  if m then return guid, m.name, m.class end
  if type(UnitIsPlayer) == "function" and UnitIsPlayer("target") then
    local first, last = UnitName("target")
    local _, token = UnitClass("target")
    if not (usable(first) and usable(last) and usable(token)) then return false end
    if last == "" then last = nil end -- an empty surname is none: no trailing space
    return guid, (first and last) and (first .. " " .. last) or first, token
  end
end

-- Writes the note and redraws; false (and a line to the user) when nothing was written.
local function put(db, guid, name, class, note)
  local t = now()
  local ok = t and ns.RepStore.AddNote(db, guid, name, class, note, t)
  if not ok then
    ns.Print(L.noNote, "info")
    return false
  end
  refreshHub()
  return true
end

local function pickMember(db, note)
  local own = UnitGUID("player")
  local items = {}
  for guid, m in pairs(ns.Roster.Members()) do
    if guid ~= own and type(m.name) == "string" and m.name ~= "" then
      items[#items + 1] = { label = m.name, value = guid }
    end
  end
  if #items == 0 then
    ns.Print(L.noMembers, "info")
    return
  end
  table.sort(items, function(a, b)
    if a.label ~= b.label then return a.label < b.label end
    return a.value < b.value
  end)
  local owner = builtPage and builtPage.add or UIParent
  ns.skin.menu(owner, items, function(guid)
    local m = ns.Roster.Members()[guid]
    if not m then return end
    if put(db, guid, m.name, m.class, note) and builtPage then builtPage.noteBox:SetText("") end
  end)
end

function ReputationPage.Add(note)
  local db = ns.RepTracker.Store()
  if not db then return false end
  note = type(note) == "string" and note or ""
  if note:match("^%s*$") then
    ns.Print(L.noNote, "info")
    return false
  end
  local guid, name, class = targetPlayer()
  if guid == false then
    ns.Print(L.secretTarget, "info")
    return false
  end
  if guid then return put(db, guid, name, class, note) end
  pickMember(db, note)
  return false
end

-- Rendering -----------------------------------------------------------------------------------------------------------

local CHILD_W = 500
local HEADER_H = 32       -- the note box and buttons above the list
local NAME_H, LINE_H, ROW_PAD = 20, 14, 8
local ICON = 16           -- the class icon, as on the Group page
local BUTTON_W = 64       -- an offense's Pardon button
local TEXT_W = CHILD_W - 12 - BUTTON_W - 8
local SCROLL_INSET_LEFT, SCROLL_INSET_TOP, SCROLL_INSET_BOTTOM = 12, 10, 10 -- skin.scroll's insets in its parent
local SCROLL_RIGHT_OUT = 16

local function newRow(page)
  local skin = ns.skin
  local row = CreateFrame("Frame", nil, page.child)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ICON, ICON)
  row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -2)
  row.icon:Hide()
  row.name = skin.text(row, "normal", "text", 200)
  row.name:SetWordWrap(false)
  row.meta = skin.text(row, "small", "dim", 200)
  row.meta:SetPoint("TOPLEFT", row, "TOPLEFT", 210, -2)
  row.meta:SetWordWrap(false)
  row.pardonAll = skin.button(row, L.pardonAll, 84, 18)
  row.pardonAll:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -1)
  row.pardonAll:SetScript("OnClick", function() ReputationPage.PardonPlayer(row.guid) end)
  row.note = skin.text(row, "small", "warning", CHILD_W - 12)
  row.note:SetWordWrap(false)
  row.lines, row.pardons = {}, {}
  page.rows[#page.rows + 1] = row
  return row
end

local function offenseSlot(row, i)
  if row.lines[i] then return row.lines[i], row.pardons[i] end
  local skin = ns.skin
  local line = skin.text(row, "small", "dim", TEXT_W)
  line:SetWordWrap(true)
  local button = skin.button(row, L.pardon, BUTTON_W, 16)
  button:SetScript("OnClick", function(self) ReputationPage.Pardon(row.guid, self.index, self.time) end)
  row.lines[i], row.pardons[i] = line, button
  return line, button
end

-- Draws one player at `y` (positive down) and returns the y below it.
local function drawRow(page, i, r, y)
  local row = page.rows[i] or newRow(page)
  row.guid = r.guid
  row:SetPoint("TOPLEFT", page.child, "TOPLEFT", 0, -y)
  row:SetWidth(CHILD_W)
  local icon = ns.GroupPage.ClassIcon(r.class)
  if icon then
    row.icon:SetTexture(icon[1])
    row.icon:SetTexCoord(icon[2], icon[3], icon[4], icon[5])
    row.icon:Show()
  else
    row.icon:Hide()
  end
  row.name:ClearAllPoints()
  row.name:SetPoint("TOPLEFT", row, "TOPLEFT", icon and (6 + ICON + 4) or 6, 0)
  row.name:SetWidth(icon and (200 - ICON - 4) or 200)
  row.name:SetText(r.name)
  local meta = {}
  local class = classText(r.class)
  if class then meta[#meta + 1] = class end
  if r.points then meta[#meta + 1] = L.points:format(r.points) end
  meta[#meta + 1] = L.seen:format(r.lastSeen)
  row.meta:SetText(table.concat(meta, L.dot))
  local down = NAME_H
  if r.noteText then
    row.note:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -down)
    row.note:SetText(noteText(r.noteText))
    row.note:Show()
    down = down + LINE_H
  else
    row.note:SetText("")
    row.note:Hide()
  end
  for k, o in ipairs(r.offenses) do
    local line, button = offenseSlot(row, k)
    line:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -down)
    line:SetText(o.text)
    line:Show()
    button:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -(down - 1))
    button.index, button.time = o.index, o.time
    button:Show()
    local h = line.GetStringHeight and line:GetStringHeight()
    down = down + math.max(LINE_H, tonumber(h) or LINE_H) + 2
  end
  for k = #r.offenses + 1, #row.lines do
    row.lines[k]:SetText("")
    row.lines[k]:Hide()
    row.pardons[k].index, row.pardons[k].time = nil, nil
    row.pardons[k]:Hide()
  end
  down = down + ROW_PAD
  row:SetHeight(down)
  row:Show()
  return y + down
end

local function addFromBox(page)
  if ReputationPage.Add(page.noteBox:GetText()) then page.noteBox:SetText("") end
end

function ReputationPage.Build(parent)
  local skin = ns.skin
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints(parent)
  page.rows = {}

  local box = CreateFrame("EditBox", nil, page)
  box:SetSize(290, 22)
  box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
  box.frame = skin.box(box, skin.RADIUS.control, "fill", "control")
  box:SetAutoFocus(false)
  box:SetMaxBytes(120)
  box:SetTextInsets(6, 6, 0, 0)
  if GameFontHighlightSmall then box:SetFontObject(GameFontHighlightSmall) end
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    addFromBox(page)
  end)
  page.noteBox = box
  page.add = skin.button(page, L.add, 70, 22)
  page.add:SetPoint("TOPLEFT", page, "TOPLEFT", 296, 0)
  page.add:SetScript("OnClick", function() addFromBox(page) end)
  page.clear = skin.button(page, L.clear, 60, 22)
  page.clear:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
  page.clear:SetScript("OnClick", function() ns.RepTracker.ConfirmClear() end)

  page.empty = skin.text(page, "normal", "dim", 460)
  page.empty:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(HEADER_H + 6))
  page.empty:SetWordWrap(true)

  local area = CreateFrame("Frame", nil, page)
  area:SetPoint("TOPLEFT", page, "TOPLEFT", -SCROLL_INSET_LEFT, -(HEADER_H - SCROLL_INSET_TOP))
  area:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", SCROLL_RIGHT_OUT, -SCROLL_INSET_BOTTOM)
  local scroll = skin.scroll(area)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(CHILD_W, 1)
  scroll:SetScrollChild(child)
  page.scroll, page.child = scroll, child
  builtPage = page
  return page
end

function ReputationPage.Render(page)
  local model = ReputationPage.Model()
  if model.emptyText then
    page.empty:SetText(model.emptyText)
    page.empty:Show()
  else
    page.empty:SetText("")
    page.empty:Hide()
  end
  local y = 0
  for i, r in ipairs(model.rows) do y = drawRow(page, i, r, y) end
  for i = #model.rows + 1, #page.rows do page.rows[i]:Hide() end
  page.child:SetHeight(math.max(1, y))
end
