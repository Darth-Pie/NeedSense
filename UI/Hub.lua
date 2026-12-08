local _, ns = ...

-- The hub window (design section 5.9): one flat window, "NeedSense" in the accent colour with the version beside it, a
-- page list at the left (the current page is a filled bar with an accent edge) and the page area. It drags by the header
-- and closes with Escape (skin.window). Laid out like ForeverSettings' hub: the page list is 150 wide with a one-pixel
-- rule at its right, and the page area starts 16 px after the rule. The header carries a "Report a problem" link just
-- left of the X (owner request 2026-12-07), on every page; it opens the box /ns report opens (ReportBox.OpenProblem).
--
-- Show(pageName): builds the window on first use, switches to the named page ("Group"/"Loot"/"Reputation"/"About", any case; an unknown or
--   missing name keeps the current page, Group at first), shows the window and draws the page.
-- Toggle(): hides the window when shown, else Show().
-- Refresh(): redraws the current page, only while the window is shown. Roster.OnChange and Inspect.OnUpdate call it, and
--   so does a loot-spec change (Commands.SetLootSpec, the Group page's "Auto").
-- Hiding the window closes an open dropdown menu.
-- For tests and later pages the window frame (global NeedSenseHub) carries .nav (the page list items, in order),
-- .pages[key] (each page's frame) and .reportLink (the header link).
local Hub = {}
ns.Hub = Hub

local L = {
  title = "NeedSense",
  group = "Group",
  loot = "Loot",
  reputation = "Reputation",
  about = "About",
  aboutVersion = "Version %s",
  aboutBody = "NeedSense gives advice on who a Bind-on-Pickup drop suits best, and says so in group chat, under your "
    .. "name, when the roll opens. It only advises: it never distributes loot. To stop the chat lines, right-click "
    .. "the minimap button or type /ns announce off.",
  aboutLinks = "Source and documentation: " .. ns.Report.REPO .. "\n"
    .. "README.md: installing and using NeedSense\n"
    .. "docs/updating-weights.md: updating the stat weights",
  aboutWip = "NeedSense is a work in progress. Found a problem? Use Report a problem at the top, or /ns report",
  reportProblem = "Report a problem",
  aboutRejected = "Not available on this client: %s", -- events the client refused (P47)
}

local FRAME_NAME, WIDTH, HEIGHT = "NeedSenseHub", 720, 440
local HEADER_H = 36                                  -- skin.window's header, divider included
local PAGE_H = HEIGHT - HEADER_H - 2                 -- the window's page frame: under the header, inside the border
local NAV_WIDTH, NAV_ITEM_H, NAV_STEP, NAV_TOP = 150, 28, 30, 10
local PAD, TOP, TITLE_H, BOTTOM = 16, 8, 26, 12
local AREA_X = NAV_WIDTH + 1 + PAD                   -- 167: where the page area starts inside the page frame
local AREA_W = WIDTH - 2 - AREA_X - PAD              -- 535
local AREA_H = PAGE_H - TOP - BOTTOM                 -- 382
local LINK_W, LINK_H, LINK_GAP = 110, 24, 12         -- the header's Report a problem link, and its room before the X

local frame
local current = "group"

-- The About page: the version, what NeedSense does, where to read more (plain text: the client can't open links), the
-- work-in-progress line pointing at the header's Report a problem link and /ns report, with the issues page
-- (Report.REPO .. "/issues") under it in a read-only box the player can copy from, and the events this client refused to
-- register (ns.Addon.Rejected, P47), when there are any.
local About = {}

-- The issues link in a one-line box: focusing it selects the link for Ctrl+C, typing puts it back, Escape lets go.
local function issuesBox(page)
  local skin = ns.skin
  local url = ns.Report.REPO .. "/issues"
  local box = CreateFrame("EditBox", nil, page)
  box:SetSize(360, 22)
  box.frame = skin.box(box, skin.RADIUS.control, "fill", "control")
  box:SetAutoFocus(false)
  box:SetTextInsets(6, 6, 0, 0)
  if GameFontHighlightSmall then box:SetFontObject(GameFontHighlightSmall) end
  box:SetText(url)
  box:SetScript("OnTextChanged", function(self, user)
    if user then
      self:SetText(url)
      self:HighlightText()
    end
  end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

function About.Build(parent)
  local skin = ns.skin
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints(parent)
  page.version = skin.text(page, "normal", "bright", AREA_W)
  page.version:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
  page.weights = skin.text(page, "small", "dim", AREA_W)
  page.weights:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -24)
  page.body = skin.text(page, "normal", "text", AREA_W)
  page.body:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -46)
  page.body:SetText(L.aboutBody)
  page.links = skin.text(page, "small", "dim", AREA_W)
  page.links:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -110)
  page.links:SetText(L.aboutLinks)
  page.wip = skin.text(page, "normal", "text", AREA_W)
  page.wip:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -160)
  page.wip:SetText(L.aboutWip)
  page.issues = issuesBox(page)
  page.issues:SetPoint("TOPLEFT", page.wip, "BOTTOMLEFT", 0, -8) -- under the line, however many lines it wraps to
  page.rejected = skin.text(page, "small", "dim", AREA_W)
  page.rejected:SetPoint("TOPLEFT", page.issues, "BOTTOMLEFT", 0, -12)
  page.rejected:Hide()
  return page
end

function About.Render(page)
  page.version:SetText(L.aboutVersion:format(ns.Addon.Version()))
  page.weights:SetText(ns.Format.WeightsOrigin(ns.Data.WeightsOrigin) or "")
  local rejected = ns.Addon.Rejected()
  if #rejected > 0 then
    page.rejected:SetText(L.aboutRejected:format(table.concat(rejected, ", ")))
    page.rejected:Show()
  else
    page.rejected:SetText("")
    page.rejected:Hide()
  end
end

-- The page list, in order. Plan 4 adds Settings.
local PAGES = {
  { key = "group", text = L.group, module = function() return ns.GroupPage end },
  { key = "loot", text = L.loot, module = function() return ns.LootPage end },
  { key = "reputation", text = L.reputation, module = function() return ns.ReputationPage end },
  { key = "about", text = L.about, module = function() return About end },
}

local function pageNamed(name)
  if type(name) ~= "string" then return nil end
  name = name:lower()
  for _, page in ipairs(PAGES) do
    if page.key == name or page.text:lower() == name then return page end
  end
end

local function build()
  local skin = ns.skin
  local f = skin.window(FRAME_NAME, WIDTH, HEIGHT, L.title)
  f.versionText:SetText(ns.Addon.Version())

  local link = CreateFrame("Button", nil, f.header)
  link:SetSize(LINK_W, LINK_H)
  link:SetPoint("RIGHT", f.close, "LEFT", -LINK_GAP, 0)
  link.label = skin.text(link, "small", "accent")
  link.label:SetPoint("RIGHT", link, "RIGHT", 0, 0)
  link.label:SetJustifyH("RIGHT")
  link:SetFontString(link.label)
  link:SetText(L.reportProblem)
  link:SetScript("OnEnter", function(self) self.label:SetTextColor(skin.color("accentLight")) end)
  link:SetScript("OnLeave", function(self) self.label:SetTextColor(skin.color("accent")) end)
  link:SetScript("OnClick", function() ns.ReportBox.OpenProblem() end)
  f.reportLink = link

  local page = f.page

  f.nav = {}
  for i, entry in ipairs(PAGES) do
    local item = skin.navItem(page, entry.text, NAV_WIDTH, NAV_ITEM_H)
    item:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(NAV_TOP + (i - 1) * NAV_STEP))
    item:SetScript("OnClick", function() Hub.Show(entry.key) end)
    f.nav[i] = item
  end
  local rule = page:CreateTexture(nil, "BORDER")
  rule:SetColorTexture(skin.color("divider"))
  rule:SetWidth(1)
  rule:SetPoint("TOPLEFT", page, "TOPLEFT", NAV_WIDTH, 0)
  rule:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", NAV_WIDTH, 0)

  local area = CreateFrame("Frame", nil, page)
  area:SetPoint("TOPLEFT", page, "TOPLEFT", AREA_X, -TOP)
  area:SetSize(AREA_W, AREA_H)
  f.area = area
  f.pageTitle = skin.text(area, "large", "accent", AREA_W)
  f.pageTitle:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -2)
  local body = CreateFrame("Frame", nil, area)
  body:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -TITLE_H)
  body:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)

  f.pages = {}
  for _, entry in ipairs(PAGES) do
    local p = entry.module().Build(body)
    p:Hide()
    f.pages[entry.key] = p
  end
  -- a dropdown menu left open would outlive the window
  f:SetScript("OnHide", function() skin.menu(f, nil) end)
  return f
end

local function render()
  for i, entry in ipairs(PAGES) do
    local on = entry.key == current
    frame.nav[i]:SetSelected(on)
    if on then
      frame.pageTitle:SetText(entry.text)
      frame.pages[entry.key]:Show()
    else
      frame.pages[entry.key]:Hide()
    end
  end
  local page = pageNamed(current)
  page.module().Render(frame.pages[page.key])
end

function Hub.Show(pageName)
  if not frame then frame = build() end
  local page = pageNamed(pageName)
  if page then current = page.key end
  frame:Show()
  render()
end

function Hub.Toggle()
  if frame and frame:IsShown() then
    frame:Hide()
  else
    Hub.Show()
  end
end

function Hub.Refresh()
  if frame and frame:IsShown() then render() end
end

-- Through the table, so a replaced Hub.Refresh is the one called.
ns.Roster.OnChange(function() Hub.Refresh() end)
ns.Inspect.OnUpdate(function() Hub.Refresh() end)
