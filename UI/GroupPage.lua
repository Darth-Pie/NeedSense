local _, ns = ...

-- The hub's Group page (design section 5.9): one row per group member with class, talents now, loot spec (a dropdown) and
-- inspect status.
--
-- Model() -> { rows = { { guid=, name=, class=ClassName|"?", classToken=TOKEN|nil, classIcon={path,l,r,t,b}|nil,
--   talents=SpecShort|"?",
--   lootSpec=SpecShort|"Auto", lootSource="talents"|"declared"|"user", inspect="ok"|"…"|"?" }, ... } }
--   Pure data from Roster, Players, Inspect and ns.Data (no frames). Rows: the player first, then by name, then GUID.
--   Rep column (reputation tracker design 6.7): every row also has rep (text), repWarn (bool, the warning colour) and
--   repLines (the evidence texts of ReputationPage.Lines, for the hover tooltip), from RepStore.Entry whether or not the
--   tracker is on. Warns (RepStore.ShouldWarn): "! n" (n active offenses) or "! note"; else "n" in dim text; else "ok"
--   (also with no store yet). The user's own row is "" with no lines. " ML" follows the count when an active offense
--   is one as master looter (master-loot design 6.7): "! 2 ML", or "1 ML" in dim text. The mark is an exclamation mark
--   because the game font lacks even the right arrow, so a warning sign (U+26A0) might show as a box.
--   Cells show each spec's `short` name (P38). lootSpec is "Auto" only when no loot spec is known (from talents or a
--   declaration). A member whose class isn't known yet gets class "?", talents "?", lootSpec "Auto", lootSource "talents"
--   and no classToken or classIcon (so no dropdown). classIcon: the icon the client gives the class's spec ID (full
--   texture, 0 1 0 1), else the stock class sheet's coordinates, else nil. inspect (P7): "ok" for a complete cache entry, "…" while Inspect.Pending or for
--   an incomplete entry, "?" otherwise.
-- MenuItems(classToken) -> { {label=, value=}, ... }: "Auto (talents)" then the class's specs (full names, talent-tree
--   order), for skin.menu.
-- Build(parent) -> page frame filling `parent`; Render(page) draws the model into it. Rows are pooled: a render reuses
--   the rows it has, builds only the ones it lacks and hides the rest, so refreshing never leaks frames.
-- Pick(guid, value) is that pick, shared with the minimap menu: value is a spec ID or GroupPage.AUTO (the menu value of
--   "Auto (talents)"). AUTO clears the declaration; a spec ID declares it.
-- Picking a spec in a row's dropdown calls ns.Commands.SetLootSpec(guid, spec, "user") (declares, posts LootSpecSet,
-- redraws); "Auto (talents)" calls ns.Roster.Clear(guid), posts nothing, and redraws the hub.
local GroupPage = {}
ns.GroupPage = GroupPage

local L = {
  columns = { "Player", "Class", "Talents now", "Loot spec", "Inspect", "Rep" },
  warn = "!",                            -- not U+26A0: the game font may lack it, as it lacks the right arrow
  repNote = "note",
  repOk = "ok",
  unknown = "?",
  auto = "Auto",
  autoItem = "Auto (talents)",
  inspectDone = "ok",
  inspectBusy = "\226\128\166",          -- "…"
  inspectNone = "?",
  ml = "ML",
}

local AUTO = {} -- the menu value of "Auto (talents)"

local function specShort(id)
  local spec = id and ns.Data.Specs[id]
  return spec and spec.short or nil
end

local function inspectState(guid)
  local entry = ns.Inspect.Get(guid)
  if entry and entry.complete then return L.inspectDone end
  if entry or ns.Inspect.Pending(guid) then return L.inspectBusy end
  return L.inspectNone
end

-- Class icons: Forever answers GetSpecializationInfoByID for one ID per class (client notes, check 17 evidence); the
-- 4th return is the icon. Without one, the stock class sheet's coordinates (CLASS_ICON_TCOORDS) are used.
local CLASS_IDS = {
  MAGE = 1482, DRUID = 1484, HUNTER = 1485, PALADIN = 1486, PRIEST = 1487,
  ROGUE = 1488, SHAMAN = 1489, WARLOCK = 1490, WARRIOR = 1491,
}
local CLASS_SHEET = "Interface/Glues/CharacterCreate/UI-CharacterCreate-Classes"

-- { path, l, r, t, b } or nil. The client's answer first (the whole texture), then the class sheet, else nothing.
local function classIconFor(classToken)
  local id = CLASS_IDS[classToken]
  if id and type(GetSpecializationInfoByID) == "function" then
    local ok, _, _, _, icon = pcall(GetSpecializationInfoByID, id)
    if ok and ((type(icon) == "number" and icon > 0) or (type(icon) == "string" and icon ~= "")) then
      return { icon, 0, 1, 0, 1 }
    end
  end
  local coords = type(CLASS_ICON_TCOORDS) == "table" and CLASS_ICON_TCOORDS[classToken]
  if type(coords) == "table" and coords[1] and coords[2] and coords[3] and coords[4] then
    return { CLASS_SHEET, coords[1], coords[2], coords[3], coords[4] }
  end
  return nil
end

-- The Reputation page draws the same icon beside a class.
GroupPage.ClassIcon = classIconFor

local function now()
  if type(time) == "function" then return time() end
end

-- The Rep column's three fields for a member other than the user (design 6.7). It reads the store whether or not the
-- tracker is on, and does not fade: Entry leaves out what is past the window. The lines are the Reputation page's own
-- (looked up when called: the TOC loads this file first).
local function repFor(guid)
  local db, at = ns.RepTracker.Store(), now()
  local entry = db and at and ns.RepStore.Entry(db, guid, at)
  if not entry then return L.repOk, false, {} end
  local n, ml = #entry.offenses, ""
  for _, o in ipairs(entry.offenses) do
    if o.asLooter then ml = " " .. L.ml end -- an offense as master looter (master-loot design 6.7)
  end
  if ns.RepStore.ShouldWarn(entry) then
    return n > 0 and (L.warn .. " " .. n .. ml) or (L.warn .. " " .. L.repNote), true, ns.ReputationPage.Lines(entry)
  end
  if n > 0 then return n .. ml, false, ns.ReputationPage.Lines(entry) end
  return L.repOk, false, {}
end

local function rowFor(member, me)
  local row = {
    guid = member.guid, name = member.name, class = L.unknown, talents = L.unknown,
    lootSpec = L.auto, lootSource = "talents", inspect = inspectState(member.guid),
  }
  if member.guid == me then
    row.rep, row.repWarn, row.repLines = "", false, {}
  else
    row.rep, row.repWarn, row.repLines = repFor(member.guid)
  end
  local player = ns.Players.Build(member.guid)
  if player then
    local class = ns.Data.Classes[player.class]
    row.class = class and class.name or player.class
    row.classToken = player.class
    row.classIcon = classIconFor(player.class)
    row.talents = specShort(player.talentSpec) or L.unknown
    local loot = specShort(player.lootSpec)
    if loot then row.lootSpec, row.lootSource = loot, player.lootSpecSource end
  end
  return row
end

function GroupPage.Model()
  local me = UnitGUID("player")
  local rows = {}
  for _, member in pairs(ns.Roster.Members()) do rows[#rows + 1] = rowFor(member, me) end
  table.sort(rows, function(a, b)
    if (a.guid == me) ~= (b.guid == me) then return a.guid == me end
    if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
    return a.guid < b.guid
  end)
  return { rows = rows }
end

function GroupPage.MenuItems(classToken)
  local specs = {}
  for id, spec in pairs(ns.Data.Specs) do
    if spec.class == classToken then specs[#specs + 1] = id end
  end
  table.sort(specs, function(a, b)
    local ta, tb = ns.Data.Specs[a].tree or 0, ns.Data.Specs[b].tree or 0
    if ta ~= tb then return ta < tb end
    return a < b
  end)
  local items = { { label = L.autoItem, value = AUTO } }
  for _, id in ipairs(specs) do items[#items + 1] = { label = ns.Data.Specs[id].name, value = id } end
  return items
end

function GroupPage.Pick(guid, value)
  if value == AUTO then
    ns.Roster.Clear(guid)
    if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
  else
    ns.Commands.SetLootSpec(guid, value, "user")
  end
end
GroupPage.AUTO = AUTO

-- Rendering -----------------------------------------------------------------------------------------------------------

-- Column x offsets and widths inside the page (the page area is 535 wide; the last column ends at 530).
local COLUMNS = {
  { x = 0, width = 120 },   -- Player
  { x = 125, width = 75 },  -- Class
  { x = 205, width = 80 },  -- Talents now
  { x = 290, width = 110 }, -- Loot spec (the dropdown button)
  { x = 405, width = 45 },  -- Inspect
  { x = 460, width = 70 },  -- Rep
}
local HEADER_H = 24   -- the column labels and the line under them
local ROW_H, BUTTON_H = 24, 20
-- The loot-spec button's drop-down mark (tools/make-corners.js): a white triangle drawn at twice the size it is shown at.
-- A picture, because the game font may lack the small down triangle (U+25BE), as it lacks the right arrow.
local DROPDOWN, DROPDOWN_SIZE, DROPDOWN_RIGHT = "Interface/AddOns/NeedSense/Media/dropdown.tga", 8, 6
local SCROLL_INSET_LEFT, SCROLL_INSET_TOP, SCROLL_INSET_BOTTOM = 12, 10, 10 -- skin.scroll's insets in its parent
local SCROLL_RIGHT_OUT = 16 -- the scroll box reaches into the hub's right padding, so its bar sits near the edge

local function setColor(fs, name) fs:SetTextColor(ns.skin.color(name)) end

-- The dropdown's label: the accent for a declared spec, kept through the button's own hover and press repaints. The
-- drop-down triangle takes the label's colour.
local function recolour(button)
  if button.declared then setColor(button.label, "accent") end
  button.arrow:SetVertexColor(button.label:GetTextColor())
end

local function cell(row, column, width)
  local fs = ns.skin.text(row, "normal", "text", width or COLUMNS[column].width)
  fs:SetPoint("LEFT", row, "LEFT", COLUMNS[column].x, 0)
  fs:SetWordWrap(false)
  return fs
end

-- The class icon sits at the class column's left edge; the class text moves right of it only while there is an icon.
local ICON, ICON_GAP = 16, 4

local function newRow(parent, index)
  local skin = ns.skin
  local row = CreateFrame("Frame", nil, parent)
  row.groupRow = true
  row:SetHeight(ROW_H)
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * ROW_H)
  row.name = cell(row, 1)
  row.class = cell(row, 2)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ICON, ICON)
  row.icon:SetPoint("LEFT", row, "LEFT", COLUMNS[2].x, 0)
  row.icon:Hide()
  row.talents = cell(row, 3)
  row.lootText = cell(row, 4)
  row.inspect = cell(row, 5)
  row.rep = cell(row, 6)
  -- hovering the cell lists the evidence lines (the text can't take the mouse itself)
  row.repHit = CreateFrame("Frame", nil, row)
  row.repHit:SetPoint("LEFT", row, "LEFT", COLUMNS[6].x, 0)
  row.repHit:SetSize(COLUMNS[6].width, ROW_H)
  row.repHit:EnableMouse(true)
  row.repHit:SetScript("OnEnter", function(self)
    local lines = row.repLines
    if not lines or #lines == 0 or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for _, line in ipairs(lines) do GameTooltip:AddLine(line) end
    GameTooltip:Show()
  end)
  row.repHit:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)
  local button = skin.button(row, "", COLUMNS[4].width, BUTTON_H)
  button:SetPoint("LEFT", row, "LEFT", COLUMNS[4].x, 0)
  button.lootButton = true
  button.arrow = button:CreateTexture(nil, "OVERLAY")
  button.arrow:SetSize(DROPDOWN_SIZE, DROPDOWN_SIZE)
  button.arrow:SetPoint("RIGHT", button, "RIGHT", -DROPDOWN_RIGHT, 0)
  button.arrow:SetTexture(DROPDOWN)
  for _, script in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
    local base = button:GetScript(script)
    button:SetScript(script, function(self, ...)
      base(self, ...)
      recolour(self)
    end)
  end
  button:SetScript("OnClick", function(self)
    local guid = self.guid -- the member clicked, even if the rows are redrawn while the menu is open
    skin.menu(self, GroupPage.MenuItems(self.classToken), function(value) GroupPage.Pick(guid, value) end)
  end)
  row.button = button
  return row
end

local function fill(row, data)
  row.guid = data.guid
  row.name:SetText(data.name)
  row.class:SetText(data.class)
  local icon, offset = data.classIcon, 0
  if icon then
    offset = ICON + ICON_GAP
    row.icon:SetTexture(icon[1])
    row.icon:SetTexCoord(icon[2], icon[3], icon[4], icon[5])
    row.icon:Show()
  else
    row.icon:Hide()
  end
  row.class:SetPoint("LEFT", row, "LEFT", COLUMNS[2].x + offset, 0)
  row.class:SetWidth(COLUMNS[2].width - offset)
  setColor(row.class, data.class == L.unknown and "dim" or "text")
  row.talents:SetText(data.talents)
  setColor(row.talents, data.talents == L.unknown and "dim" or "text")
  row.inspect:SetText(data.inspect)
  setColor(row.inspect, data.inspect == L.inspectDone and "text" or "dim")
  row.rep:SetText(data.rep)
  setColor(row.rep, data.repWarn and "warning" or "dim")
  row.repLines = data.repLines
  local button = row.button
  if data.classToken then
    button.guid, button.classToken = data.guid, data.classToken
    button.declared = data.lootSource ~= "talents"
    button:SetText(data.lootSpec)
    setColor(button.label, button.declared and "accent" or "text")
    recolour(button)
    button:Show()
    row.lootText:Hide()
  else
    button.guid, button.classToken, button.declared = nil, nil, false
    button:Hide()
    row.lootText:SetText(data.lootSpec)
    setColor(row.lootText, "dim")
    row.lootText:Show()
  end
end

function GroupPage.Build(parent)
  local skin = ns.skin
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints(parent)
  page.headers = {}
  for i, label in ipairs(L.columns) do
    local fs = skin.text(page, "small", "dim", COLUMNS[i].width)
    fs:SetPoint("TOPLEFT", page, "TOPLEFT", COLUMNS[i].x, 0)
    fs:SetText(label)
    page.headers[i] = fs
  end
  local line = skin.divider(page)
  line:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(HEADER_H - 5))
  line:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -(HEADER_H - 5))

  -- The rows scroll (a raid has 40); the box is placed so the scroll area starts right under the column labels.
  local box = CreateFrame("Frame", nil, page)
  box:SetPoint("TOPLEFT", page, "TOPLEFT", -SCROLL_INSET_LEFT, -(HEADER_H - SCROLL_INSET_TOP))
  box:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", SCROLL_RIGHT_OUT, -SCROLL_INSET_BOTTOM)
  local scroll = skin.scroll(box)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(COLUMNS[6].x + COLUMNS[6].width, ROW_H)
  scroll:SetScrollChild(child)
  page.scroll, page.child, page.rows = scroll, child, {}
  return page
end

function GroupPage.Render(page)
  local model = GroupPage.Model()
  for i, data in ipairs(model.rows) do
    local row = page.rows[i]
    if not row then
      row = newRow(page.child, i)
      page.rows[i] = row
    end
    fill(row, data)
    row:Show()
  end
  for i = #model.rows + 1, #page.rows do page.rows[i]:Hide() end
  page.child:SetHeight(math.max(1, #model.rows) * ROW_H)
end
