local lu = require("luaunit")

TestHub = {}

local SELF, GROM = "G-self", "G-grom"

local function member(unit, guid, first, class)
  return { unit = unit, guid = guid, first = first, classToken = class, level = 60, leader = unit == "player" }
end

function TestHub:setUp()
  self.ns = WOW.boot(function()
    WOW.metadata.NeedSense.Version = "1.2.3"
    WOW.group = { raid = false, members = {
      member("player", SELF, "Zed", "WARRIOR"),
      member("party1", GROM, "Grom", "SHAMAN"),
    } }
  end)
  -- count Group page renders
  local page = self.ns.GroupPage
  local model = page.Model
  self.renders = 0
  page.Model = function()
    self.renders = self.renders + 1
    return model()
  end
end

local function hub() return _G.NeedSenseHub end

function TestHub:test_window_geometry_and_page_list()
  local ns = self.ns
  lu.assertNil(hub()) -- built on first use
  ns.Hub.Show()
  local f = hub()
  lu.assertTrue(f:IsShown())
  lu.assertEquals(f:GetWidth(), 720)
  lu.assertEquals(f:GetHeight(), 440)
  lu.assertEquals(f.titleText:GetText(), "NeedSense")
  lu.assertEquals(f.versionText:GetText(), "1.2.3")
  lu.assertEquals(#f.nav, 4)
  lu.assertEquals(f.nav[1]:GetText(), "Group")
  lu.assertEquals(f.nav[2]:GetText(), "Loot")
  lu.assertEquals(f.nav[3]:GetText(), "Reputation")
  lu.assertEquals(f.nav[4]:GetText(), "About")
  lu.assertEquals(f.nav[1]:GetWidth(), 150)

  -- Escape closes it
  local listed = false
  for _, name in ipairs(UISpecialFrames) do
    if name == "NeedSenseHub" then listed = true end
  end
  lu.assertTrue(listed)
end

function TestHub:test_page_list_switches_pages()
  local ns = self.ns
  ns.Hub.Show()
  local f = hub()
  lu.assertTrue(f.nav[1].selected) -- Group is the first page
  lu.assertTrue(f.pages.group:IsShown())
  lu.assertFalse(f.pages.about:IsShown())
  f.nav[4]:Click()
  lu.assertTrue(f.nav[4].selected)
  lu.assertFalse(f.nav[1].selected)
  lu.assertTrue(f.pages.about:IsShown())
  lu.assertFalse(f.pages.group:IsShown())
  -- the page is remembered across a close
  ns.Hub.Toggle()
  ns.Hub.Toggle()
  lu.assertTrue(f.pages.about:IsShown())
  ns.Hub.Show("group")
  lu.assertTrue(f.pages.group:IsShown())
  ns.Hub.Show("Nope") -- an unknown page keeps the current one
  lu.assertTrue(f.pages.group:IsShown())
end

function TestHub:test_about_page()
  local ns = self.ns
  ns.Hub.Show("About")
  local about = hub().pages.about
  lu.assertStrContains(about.version:GetText(), "1.2.3")
  local body = about.body:GetText()
  -- any gear drop, not Bind-on-Pickup only: Bind-on-Equip drops are advised too (owner decision 2026-12-07)
  lu.assertStrContains(body, "gear drop")
  lu.assertNil(body:find("Bind-on-Pickup", 1, true))
  lu.assertStrContains(body, "never")
  lu.assertStrContains(body, "under your name") -- UI review C1: it says whose name the lines carry
  lu.assertStrContains(body, "/ns announce off") -- and how to stop them
  local links = about.links:GetText()
  lu.assertStrContains(links, "Source and documentation: https://github.com/Darth-Pie/NeedSense\n") -- the remote's spelling
  lu.assertStrContains(links, ns.Report.REPO)
  lu.assertStrContains(links, "README.md")
  lu.assertStrContains(links, "docs/updating-weights.md")
  lu.assertNil(links:find("adding-sources", 1, true))
  lu.assertStrContains(about.weights:GetText(), "Pawn Forever")
end

function TestHub:test_toggle_and_refresh_only_when_shown()
  local ns = self.ns
  ns.Hub.Refresh() -- never shown: nothing to draw, nothing built
  lu.assertEquals(self.renders, 0)
  lu.assertNil(hub())
  ns.Hub.Toggle()
  lu.assertTrue(hub():IsShown())
  lu.assertEquals(self.renders, 1) -- opening refreshes once
  -- Roster.OnChange (the self re-read it starts updates the inspect cache too)
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertTrue(self.renders > 1)
  local n = self.renders
  WOW.fire("INSPECT_READY", GROM) -- Inspect.OnUpdate only: Grom's first entry is added
  lu.assertTrue(self.renders > n)
  ns.Hub.Toggle()
  lu.assertFalse(hub():IsShown())
  n = self.renders
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("INSPECT_READY", GROM)
  ns.Hub.Refresh()
  lu.assertEquals(self.renders, n)
  -- the About page doesn't draw the Group page
  ns.Hub.Show("About")
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(self.renders, n)
  ns.Hub.Show("Group")
  lu.assertEquals(self.renders, n + 1)
  lu.assertEquals(#WOW.errors, 0)
end

function TestHub:test_slash_ns_opens_hub()
  WOW.slash("/ns")
  lu.assertTrue(hub():IsShown())
  lu.assertEquals(#WOW.printed, 0)
  WOW.slash("/ns")
  lu.assertFalse(hub():IsShown())
end

-- P4: /ns rep, through the real slash handler and the real Hub, shows the Reputation page.
function TestHub:test_slash_ns_rep_opens_the_reputation_page()
  WOW.slash("/ns rep")
  local f = hub()
  lu.assertTrue(f:IsShown())
  lu.assertTrue(f.nav[3].selected)
  lu.assertEquals(f.nav[3]:GetText(), "Reputation")
  lu.assertTrue(f.pages.reputation:IsShown())
  lu.assertFalse(f.pages.group:IsShown())
  lu.assertEquals(f.pageTitle:GetText(), "Reputation")
  lu.assertEquals(#WOW.errors, 0)
end

function TestHub:test_closing_the_hub_closes_an_open_menu()
  local ns = self.ns
  ns.Hub.Show("Group")
  local button
  for _, f in ipairs(WOW.frames) do
    if f.lootButton and f.guid == GROM then button = f end
  end
  button:Click()
  lu.assertNotNil(WOW.openedMenu())
  ns.Hub.Toggle()
  lu.assertNil(WOW.openedMenu())
end

function TestHub:test_bang_ns_refreshes_the_open_page()
  local ns = self.ns
  ns.Announce.Post = function() return true end
  ns.Hub.Show("Group")
  local n = self.renders
  WOW.fire("CHAT_MSG_PARTY", "!ns enh", "Grom-Realm", "", "", "", "", 0, 0, "", 0, 1, GROM)
  lu.assertEquals(ns.Roster.Declaration(GROM), "SHAMAN_ENHANCEMENT")
  lu.assertEquals(self.renders, n + 1)
end

-- The header's "Report a problem" link (owner request 2026-12-07): on every page, it opens the box /ns report opens,
-- through the real box.
function TestHub:test_header_report_link_opens_the_problem_box()
  local ns = self.ns
  ns.Hub.Show("Loot")
  local f = hub()
  local link = f.reportLink
  lu.assertNotNil(link)
  lu.assertEquals(link:GetText(), "Report a problem")
  lu.assertIs(link:GetParent(), f.header)
  lu.assertTrue(link:IsVisible())
  ns.Hub.Show("About")
  lu.assertTrue(link:IsVisible())
  link:Click()
  local box = _G.NeedSenseReport
  lu.assertNotNil(box)
  lu.assertTrue(box:IsShown())
  lu.assertEquals(box.title:GetText(), "Report a problem")
  lu.assertNil(type(NeedSenseDB) == "table" and NeedSenseDB.reportDay or nil) -- opening counts nothing
  lu.assertEquals(WOW.errors, {})
end

-- The link sits just left of the X, clear of it, and the window's one width (it has no resize) leaves it far right of
-- the title and version at the header's left.
function TestHub:test_header_report_link_sits_left_of_the_close_button()
  local ns = self.ns
  ns.Hub.Show()
  local f = hub()
  local link = f.reportLink
  local point = WOW.state(link).point
  lu.assertEquals(point[1], "RIGHT")
  lu.assertIs(point[2], f.close)
  lu.assertEquals(point[3], "LEFT")
  lu.assertEquals(point[5], 0)
  local gap = -point[4]
  lu.assertTrue(gap >= 8) -- clear of the X
  local closePoint = WOW.state(f.close).point -- the X: RIGHT of the header, 8 in
  lu.assertIs(closePoint[2], f.header)
  lu.assertEquals(closePoint[3], "RIGHT")
  -- the link's left edge in the header (the window's width less its two border pixels): "NeedSense" in the large font
  -- from 12 in, then the version in the small font, end before 250 even for a long development version
  local left = (f:GetWidth() - 2) + closePoint[4] - f.close:GetWidth() - gap - link:GetWidth()
  lu.assertTrue(left > 250)
  lu.assertTrue(link:GetWidth() >= 6 * #"Report a problem") -- the label fits (6 px a character, as the fake counts)
end

-- Report link design 8, with the header link (owner request 2026-12-07): the line points at the header's Report a
-- problem link and at /ns report, and the issues page sits in a box the player can copy from, under the line however
-- many lines it takes.
function TestHub:test_about_shows_the_work_in_progress_line_and_issues_link()
  local ns = self.ns
  ns.Hub.Show("About")
  local about = hub().pages.about
  lu.assertEquals(about.wip:GetText(), "NeedSense is a work in progress. Found a problem? Use Report a problem at "
    .. "the top, or /ns report")
  lu.assertTrue(about.wip:IsShown())
  lu.assertIs(WOW.state(about.issues).point[2], about.wip)
  lu.assertEquals(WOW.state(about.issues).point[3], "BOTTOMLEFT")
  lu.assertIs(WOW.state(about.rejected).point[2], about.issues)
  local box = about.issues
  lu.assertEquals(box:GetText(), "https://github.com/Darth-Pie/NeedSense/issues")
  lu.assertEquals(box:GetText(), ns.Report.REPO .. "/issues")
  lu.assertTrue(box:IsShown())
  -- clicking into it selects the link for Ctrl+C
  box:GetScript("OnEditFocusGained")(box)
  lu.assertTrue(WOW.state(box).highlighted)
  -- typing into it puts the link back
  WOW.state(box).highlighted = false
  box:SetText("changed")
  box:GetScript("OnTextChanged")(box, true)
  lu.assertEquals(box:GetText(), ns.Report.REPO .. "/issues")
  lu.assertTrue(WOW.state(box).highlighted)
  lu.assertIsFunction(box:GetScript("OnEscapePressed"))
  box:GetScript("OnEscapePressed")(box)
  lu.assertEquals(#WOW.errors, 0)
end

-- Pages place their lines by the height of the text, so another font needs a new drawing.
function TestHub:test_a_new_font_redraws_the_open_window_only()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local renders, render = 0, ns.LootPage.Render
  ns.LootPage.Render = function(...) renders = renders + 1 return render(...) end
  ns.Hub.Show("Loot")
  local before = renders
  host.looksChanged()
  lu.assertEquals(renders, before + 1)
  ns.Hub.Toggle()
  host.looksChanged()
  lu.assertEquals(renders, before + 1)
end

-- P47: the About page names the events this client rejected.
function TestHub:test_about_lists_rejected_events()
  local ns = self.ns
  ns.Hub.Show("About")
  local about = hub().pages.about
  lu.assertFalse(about.rejected:IsShown())
  WOW.unknownEvents.ZED_EVENT = true
  WOW.unknownEvents.ALPHA_EVENT = true
  ns.Addon.On("ZED_EVENT", function() end)
  ns.Addon.On("ALPHA_EVENT", function() end)
  ns.Hub.Refresh()
  lu.assertTrue(about.rejected:IsShown())
  lu.assertEquals(about.rejected:GetText(), "Not available on this client: ALPHA_EVENT, ZED_EVENT")
end
