local lu = require("luaunit")

-- The recap notices and the [Loot recap] link (Game/LootNotice.lua, design 6.5).
-- Every test drives the client's events through the real LootLog and reads what
-- print() produced. Names and GUIDs are invented.
TestLootNotice = {}

local SELF, ZED, KAE = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003"
local PEOPLE = {
  [SELF] = { first = "Leaf", class = "DRUID" },
  [ZED] = { first = "Zed", last = "Ironfoot", class = "WARRIOR" },
  [KAE] = { first = "Kaelith", class = "MAGE" },
}

local function join(guids)
  local members = {}
  for i, g in ipairs(guids) do
    local p = PEOPLE[g]
    members[i] = { unit = i == 1 and "player" or ("party" .. (i - 1)), guid = g, first = p.first,
      last = p.last, classToken = p.class, level = 60 }
  end
  WOW.group = { raid = false, members = members }
  WOW.fire("GROUP_ROSTER_UPDATE")
end

local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end
local PANTS, CLOAK, RING = apiLink(6540, "Willow Pants"), apiLink(70011, "Thornweave Cloak"),
  apiLink(70012, "Band of Dim Embers")

local function open(rollID, handle, link)
  WOW.rolls[rollID] = { link = link, name = "item", quality = 3, bop = false }
  WOW.fire("START_LOOT_ROLL", rollID, 60000, handle)
end
local function drop(encounterID, handle) WOW.fire("LOOT_HISTORY_UPDATE_DROP", encounterID, handle) end
local function complete(handle) WOW.fire("LOOT_ROLLS_COMPLETE", handle) end
local function chat(handle, body, guid)
  WOW.fire("CHAT_MSG_LOOT", "|HlootHistory:" .. handle .. "|h[Loot]|h: " .. body, "", "", "", "", "", 0, 0, "",
    0, 7, guid)
end

-- a boss roll: opened, tied to the encounter, completed
local function bossRoll(rollID, handle, link, enc)
  open(rollID, handle, link)
  drop(enc, handle)
  complete(handle)
end

local function noticesOf() -- the printed lines that mention the recap
  local out = {}
  for _, line in ipairs(WOW.printed) do
    if line:find("NeedSense", 1, true) and (line:find("Loot recap", 1, true) or line:find("/ns loot", 1, true)) then
      out[#out + 1] = line
    end
  end
  return out
end

local function lineWith(self, text)
  return "|T" .. self.ns.ICONS.loot .. ":14|t |cff9a9cffNeedSense|r " .. text
end

function TestLootNotice:setUp()
  self.ns = WOW.boot()
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
  WOW.printed = {}
  self.settle = self.ns.Defaults.recapSettleSec
end

-- Boss loot finished ---------------------------------------------------------------

function TestLootNotice:test_boss_notice_after_all_rolls_done_and_settled()
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  open(1, 100, PANTS)
  drop(425, 100)
  open(2, 101, CLOAK)
  drop(425, 101)
  chat(100, "You won: " .. chatLink(6540, "Willow Pants"), SELF)
  complete(100)
  WOW.advance(self.settle + 1)
  lu.assertEquals(noticesOf(), {}, "the second roll is still open")
  chat(101, "Zed Ironfoot won: " .. chatLink(70011, "Thornweave Cloak"), ZED) -- a winner ends it (final review 2)
  WOW.advance(self.settle - 0.5)
  lu.assertEquals(noticesOf(), {}, "not quiet for recapSettleSec yet")
  WOW.advance(1)
  lu.assertEquals(noticesOf(),
    { lineWith(self, "Celebras the Cursed: 2 items, 1 to you. " .. self.ns.LootNotice.Link()) })
  lu.assertEquals(WOW.errors, {})
end

function TestLootNotice:test_boss_notice_waits_for_late_roll()
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.advance(self.settle - 1)
  bossRoll(2, 101, CLOAK, 425) -- a third roll opens inside the settle time
  WOW.advance(self.settle - 1)
  lu.assertEquals(noticesOf(), {})
  bossRoll(3, 102, RING, 425)
  WOW.advance(self.settle + 1)
  local lines = noticesOf()
  lu.assertEquals(#lines, 1)
  lu.assertStrContains(lines[1], "Celebras the Cursed: 3 items, 0 to you. ")
end

function TestLootNotice:test_boss_notice_once_per_encounter()
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.advance(self.settle + 1)
  lu.assertEquals(#noticesOf(), 1)
  drop(425, 100) -- the drop event fires again on every choice
  chat(100, "Zed Ironfoot has selected Greed for: " .. chatLink(6540, "Willow Pants"), ZED)
  WOW.advance(self.settle + 5)
  WOW.fire("GROUP_ROSTER_UPDATE")
  lu.assertEquals(#noticesOf(), 1)
  -- another boss of the same run gets its own line
  WOW.fire("ENCOUNTER_END", 427, "Landslide", 1, 5, 1)
  bossRoll(2, 101, CLOAK, 427)
  WOW.advance(self.settle + 1)
  local lines = noticesOf()
  lu.assertEquals(#lines, 2)
  lu.assertStrContains(lines[2], "Landslide: 1 item, 0 to you. ")
end

function TestLootNotice:test_boss_notice_not_repeated_after_reload()
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.advance(self.settle + 1)
  lu.assertEquals(#noticesOf(), 1)
  local saved = NeedSenseDB
  self.ns = WOW.boot(function() end)
  NeedSenseDB = saved
  WOW.printed = {}
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
  WOW.advance(self.settle + 5)
  lu.assertEquals(noticesOf(), {}, "an encounter finished before the reload is not announced again")
  -- a later change to the log (another boss) must not bring the old one back
  bossRoll(2, 101, CLOAK, 427)
  WOW.advance(self.settle + 1)
  local lines = noticesOf()
  lu.assertEquals(#lines, 1)
  lu.assertStrContains(lines[1], "Boss 427: 1 item, 0 to you. ")
end

function TestLootNotice:test_trash_never_notices()
  open(1, 100, PANTS)
  drop(0, 100)
  complete(100)
  WOW.advance(self.settle + 5)
  lu.assertEquals(noticesOf(), {})
end

function TestLootNotice:test_boss_notice_off()
  self.ns.Settings.Set("recapBossNotice", false)
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.advance(self.settle + 5)
  lu.assertEquals(noticesOf(), {})
  lu.assertEquals(NeedSenseDB.loot.runs[1].finished, { [425] = true }, "the log still finishes it")
end

function TestLootNotice:test_boss_name_falls_back_to_boss_n()
  bossRoll(1, 100, PANTS, 425) -- ENCOUNTER_END never seen
  WOW.advance(self.settle + 1)
  local lines = noticesOf()
  lu.assertEquals(#lines, 1)
  lu.assertStrContains(lines[1], "Boss 425: 1 item, 0 to you. ")
end

-- Leaving the instance -------------------------------------------------------------

local function threeRolls()
  open(1, 100, PANTS)
  open(2, 101, CLOAK)
  open(3, 102, RING)
  chat(100, "You won: " .. chatLink(6540, "Willow Pants"), SELF)
  chat(101, "Zed Ironfoot won: " .. chatLink(70011, "Thornweave Cloak"), ZED)
  chat(102, "Kaelith won: " .. chatLink(70012, "Band of Dim Embers"), KAE)
end

function TestLootNotice:test_leave_instance_notice()
  WOW.fire("PLAYER_ENTERING_WORLD") -- inside
  threeRolls()
  NeedSenseDB.loot.runs[1].rolls[2].marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 2, best = { name = "Kaelith", gainPct = 30 } } }
  WOW.printed = {}
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), { lineWith(self,
    "Left Maraudon: 3 items, 1 to you, 1 Need roll marked. " .. self.ns.LootNotice.Link()) })
  WOW.fire("PLAYER_ENTERING_WORLD") -- still outside: nothing more
  lu.assertEquals(#noticesOf(), 1)
end

function TestLootNotice:test_leave_notice_leaves_out_marked_at_zero_and_pluralises()
  WOW.fire("PLAYER_ENTERING_WORLD")
  threeRolls()
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.printed = {}
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), { lineWith(self, "Left Maraudon: 3 items, 1 to you. " .. self.ns.LootNotice.Link()) })
end

function TestLootNotice:test_leave_notice_plural_marks()
  WOW.fire("PLAYER_ENTERING_WORLD")
  threeRolls()
  NeedSenseDB.loot.runs[1].rolls[2].marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 2, best = { name = "Kaelith", gainPct = 30 } },
    [KAE] = { type = "NEED_ON_GREED" } }
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.printed = {}
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertStrContains(noticesOf()[1], "2 Need rolls marked. ")
end

function TestLootNotice:test_leave_notice_needs_rolls_and_setting()
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), {}, "no run, no rolls")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("PLAYER_ENTERING_WORLD")
  threeRolls()
  self.ns.Settings.Set("recapLeaveNotice", false)
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), {})
end

-- Final review 9: leaving a second instance where nothing dropped names no older run.
function TestLootNotice:test_leave_notice_only_for_the_instance_just_left()
  WOW.fire("PLAYER_ENTERING_WORLD") -- inside Maraudon
  threeRolls()
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(#noticesOf(), 1, "Maraudon's own notice")
  WOW.printed = {}
  WOW.zone.instance, WOW.zone.name = "Wailing Caverns", "Wailing Caverns"
  WOW.fire("PLAYER_ENTERING_WORLD") -- inside, no rolls here
  WOW.zone.instance, WOW.zone.name = nil, "The Barrens"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), {}, "no Left Maraudon line for leaving Wailing Caverns")
  -- back in Maraudon (the run continues there) and out again: its notice again
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  WOW.fire("PLAYER_ENTERING_WORLD")
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(#noticesOf(), 1)
  lu.assertStrContains(noticesOf()[1], "Left Maraudon: 3 items")
end

function TestLootNotice:test_leave_notice_needs_is_in_instance()
  WOW.fire("PLAYER_ENTERING_WORLD")
  threeRolls()
  IsInInstance = nil
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), {})
  lu.assertEquals(WOW.errors, {})
end

-- The link -------------------------------------------------------------------------

function TestLootNotice:test_link_click_opens_loot_page()
  local shown = {}
  self.ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  local link = self.ns.LootNotice.Link()
  lu.assertStrContains(link, "[Loot recap]")
  local data = link:match("|H(.-)|h")
  lu.assertNotNil(data)
  WOW.clickLink("item:6540::::::::60") -- another link: not ours
  lu.assertEquals(shown, {})
  WOW.clickLink(data)
  lu.assertEquals(shown, { "Loot" })
end

function TestLootNotice:test_link_click_without_hub_is_harmless()
  self.ns.Hub = nil
  WOW.clickLink(self.ns.LootNotice.Link():match("|H(.-)|h"))
  lu.assertEquals(WOW.errors, {})
end

function TestLootNotice:test_link_fallback_text()
  local ns = WOW.boot(function() SetItemRef = nil end)
  lu.assertEquals(ns.LootNotice.Link(), "(/ns loot)")
  lu.assertNil(SetItemRef, "nothing installed in its place")
end

function TestLootNotice:test_click_swallowed_and_stock_function_not_reached()
  local shown = {}
  self.ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  local data = self.ns.LootNotice.Link():match("|H(.-)|h")
  lu.assertEquals(data, "addon:NeedSense:loot")
  WOW.clickLink(data) -- the stock function raises on an unknown type: must not be reached
  lu.assertEquals(shown, { "Loot" })
  lu.assertEquals(WOW.itemRefCalls, {})
  lu.assertEquals(WOW.errors, {})
  lu.assertErrorMsgContains("Unknown link type", WOW.clickLink, data .. "x") -- near miss: not ours
  lu.assertEquals(shown, { "Loot" })
  lu.assertEquals(#WOW.itemRefCalls, 1)
end

function TestLootNotice:test_other_links_pass_through_with_arguments_and_returns()
  local r1, r2 = SetItemRef("item:6540::::::::60", "[Willow Pants]", "RightButton", "frame")
  lu.assertEquals(WOW.itemRefCalls, { { "item:6540::::::::60", "[Willow Pants]", "RightButton", "frame" } })
  lu.assertEquals({ r1, r2 }, { "shown", "item:6540::::::::60" })
end

function TestLootNotice:test_installing_twice_does_not_stack()
  local shown = 0
  self.ns.Hub = { Show = function() shown = shown + 1 end }
  self.ns.LootNotice.Link()
  self.ns.LootNotice.Link()
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(shown, 1)
  WOW.clickLink("item:1::::::::60")
  lu.assertEquals(#WOW.itemRefCalls, 1, "one wrapper layer: the original saw the item link once")
end

function TestLootNotice:test_click_with_failing_hub_is_reported_not_raised()
  self.ns.Hub = { Show = function() error("boom") end }
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(#WOW.errors, 1)
end

-- Final review 7: a client with EventRegistry hands "addon:" links to its "SetItemRef"
-- callbacks; NeedSense registers one there and leaves the global SetItemRef alone.
local function bootWithRegistry()
  local stock
  local ns = WOW.boot(function()
    WOW.useEventRegistry()
    stock = SetItemRef
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  return ns, stock
end

function TestLootNotice:test_registry_callback_opens_page_and_keeps_set_item_ref()
  local ns, stock = bootWithRegistry()
  local shown = {}
  ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  lu.assertIs(SetItemRef, stock, "not replaced at load")
  local link = ns.LootNotice.Link()
  ns.LootNotice.Link()
  lu.assertIs(SetItemRef, stock, "not replaced by Link()")
  lu.assertEquals(#WOW.registryCallbacks.SetItemRef, 1, "one callback, however often Link() runs")
  lu.assertEquals(link:match("|H(.-)|h"), "addon:NeedSense:loot")
  lu.assertStrContains(link, "[Loot recap]")
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(shown, { "Loot" })
  WOW.clickLink("addon:NeedSense:lootx") -- near miss
  WOW.clickLink("addon:Other:loot") -- another addon's link
  lu.assertEquals(shown, { "Loot" })
  lu.assertEquals({ SetItemRef("item:6540::::::::60", "[Willow Pants]", "RightButton", "frame") },
    { "shown", "item:6540::::::::60" })
  lu.assertEquals(#WOW.itemRefCalls, 4, "the stock function saw every click")
  WOW.registryCallbacks.SetItemRef[1].fn("addon:NeedSense:loot", "[Loot recap]") -- a client passing no owner
  lu.assertEquals(shown, { "Loot", "Loot" })
  lu.assertEquals(WOW.errors, {})
end

function TestLootNotice:test_registry_callback_failing_hub_is_reported_not_raised()
  local ns = bootWithRegistry()
  ns.Hub = { Show = function() error("boom") end }
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(#WOW.errors, 1)
  ns.Hub = nil
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(#WOW.errors, 1)
end

function TestLootNotice:test_unreadable_link_is_never_compared()
  local ns = bootWithRegistry()
  local shown = {}
  ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  WOW.secrets["addon:NeedSense:loot"] = true -- a secret value: indexing or comparing it is not safe
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(shown, {})
  lu.assertEquals(WOW.errors, {})
  -- the wrapper (no registry) hands it on to the stock function untouched
  ns = WOW.boot()
  ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  WOW.secrets["addon:NeedSense:loot"] = true
  lu.assertErrorMsgContains("Unknown link type", WOW.clickLink, "addon:NeedSense:loot")
  lu.assertEquals(shown, {})
  lu.assertEquals(#WOW.itemRefCalls, 1)
end

function TestLootNotice:test_registry_without_register_callback_uses_the_wrapper()
  local stock
  local ns = WOW.boot(function()
    EventRegistry = {}
    stock = SetItemRef
  end)
  local shown = {}
  ns.Hub = { Show = function(name) shown[#shown + 1] = name end }
  lu.assertNotIs(SetItemRef, stock)
  WOW.clickLink("addon:NeedSense:loot")
  lu.assertEquals(shown, { "Loot" })
  lu.assertEquals(WOW.itemRefCalls, {})
end

function TestLootNotice:test_notice_carries_fallback_text()
  local ns = WOW.boot(function() SetItemRef = nil end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  join({ SELF, ZED, KAE })
  WOW.printed = {}
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.advance(ns.Defaults.recapSettleSec + 1)
  lu.assertEquals(noticesOf(), { "|T" .. ns.ICONS.loot .. ":14|t |cff9a9cffNeedSense|r Celebras the Cursed: 1 item, 0 to you. (/ns loot)" })
end

-- A master-loot award (master-loot design 6.4) after a boss kill has no encounter: it is not one of that boss's items.
-- The leave notice counts it as an item; a master looter's mark on it is not a Need roll marked.
function TestLootNotice:test_boss_notice_leaves_out_awards()
  local CLOAK_CHAT = chatLink(70011, "Thornweave Cloak")
  WOW.items[CLOAK_CHAT] = { name = "Thornweave Cloak", quality = 3, minLevel = 50, equipLoc = "INVTYPE_CLOAK",
    classID = 4, subclassID = 1, bindType = 1, lines = { "Thornweave Cloak", "Binds when picked up" } }
  WOW.fire("PLAYER_ENTERING_WORLD") -- inside
  WOW.fire("ENCOUNTER_END", 425, "Celebras the Cursed", 1, 5, 1)
  bossRoll(1, 100, PANTS, 425)
  WOW.lootMethod = { method = 2, party = 1 } -- Zed gives the cloak to Leaf
  WOW.fire("CHAT_MSG_LOOT", "You receive loot: " .. CLOAK_CHAT .. ".", "", "", "", "", "", 0, 0, "", 0, 7, SELF)
  WOW.advance(self.settle + 1)
  local rolls = NeedSenseDB.loot.runs[1].rolls
  lu.assertEquals(#rolls, 2)
  lu.assertIs(rolls[2].master, true, "control: the award is in the run")
  lu.assertEquals(noticesOf(),
    { lineWith(self, "Celebras the Cursed: 1 item, 0 to you. " .. self.ns.LootNotice.Link()) })
  rolls[2].marks = { [ZED] = { type = "BIGGER_UPGRADE", rollerGain = 0, asLooter = true,
    best = { name = "Kaelith", gainPct = 30 } } }
  WOW.printed = {}
  WOW.zone.instance, WOW.zone.name = nil, "Desolace"
  WOW.fire("PLAYER_ENTERING_WORLD")
  lu.assertEquals(noticesOf(), { lineWith(self, "Left Maraudon: 2 items, 1 to you. " .. self.ns.LootNotice.Link()) })
  lu.assertEquals(WOW.errors, {})
end
