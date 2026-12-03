local lu = require("luaunit")

TestItemReader = {}

local HELM = "|cffa335ee|Hitem:12640:0:0:0|h[Lionheart Helm]|h|r"

local function helm(extra)
  local it = {
    name = "Lionheart Helm", quality = 4, minLevel = 60, equipLoc = "INVTYPE_HEAD",
    classID = 4, subclassID = 3, bindType = 1,
    lines = {
      "Lionheart Helm", "Binds when picked up", "Head", "Mail",
      "|cffffffff100 Armor|r", "+20 Strength", "+18 Stamina",
      "Equip: Improves your chance to hit by 2%.",
    },
  }
  for k, v in pairs(extra or {}) do it[k] = v end
  return it
end

local function reader() return NS.ItemReader end

function TestItemReader:setUp()
  self.ns = WOW.boot()
  self.got = {}
  self.cb = function(item, reason) self.got[#self.got + 1] = { item = item, reason = reason } end
end

function TestItemReader:test_reads_cached_bop_mail_helm()
  WOW.items[HELM] = helm()
  reader().Read(HELM, self.cb)
  lu.assertEquals(#self.got, 1)
  local item = self.got[1].item
  lu.assertEquals(item.name, "Lionheart Helm")
  lu.assertEquals(item.link, HELM)
  lu.assertEquals(item.slot, "HEAD")
  lu.assertEquals(item.armorType, "MAIL")
  lu.assertNil(item.weaponType)
  lu.assertEquals(item.quality, 4)
  lu.assertEquals(item.reqLevel, 60)
  lu.assertEquals(item.bop, true)
  lu.assertNil(item.classes)
  lu.assertEquals(item.unscoredEffect, false)
  lu.assertEquals(item.stats.STR, 20)
  lu.assertEquals(item.stats.STA, 18)
  lu.assertEquals(item.stats.HIT, 2)
  lu.assertEquals(item.stats.ARMOR, 100)
end

function TestItemReader:test_strips_colour_codes_and_whitespace()
  WOW.items[HELM] = helm({ lines = { "  |cff1eff00+20 Strength|r  ", "|cffffffff100 Armor|r" } })
  reader().Read(HELM, self.cb)
  lu.assertEquals(self.got[1].item.stats.STR, 20)
  lu.assertEquals(self.got[1].item.stats.ARMOR, 100)
end

function TestItemReader:test_item_without_stats_is_valid()
  WOW.items[HELM] = helm({ lines = { "Lionheart Helm" }, bindType = 0 })
  reader().Read(HELM, self.cb)
  lu.assertEquals(self.got[1].item.stats, {})
  lu.assertEquals(self.got[1].item.bop, false)
end

function TestItemReader:test_waits_for_item_info()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, self.cb)
  lu.assertEquals(#self.got, 0)
  WOW.cacheItem(HELM)
  lu.assertEquals(#self.got, 1)
  lu.assertEquals(self.got[1].item.name, "Lionheart Helm")
  WOW.advance(10) -- timers after success change nothing
  WOW.fire("GET_ITEM_INFO_RECEIVED", 12640, true)
  lu.assertEquals(#self.got, 1)
end

function TestItemReader:test_ignores_other_item_ids()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, self.cb)
  WOW.items[HELM].cached = true
  WOW.fire("GET_ITEM_INFO_RECEIVED", 999, true)
  lu.assertEquals(#self.got, 0)
  WOW.advance(2) -- the retry timer finds it
  lu.assertEquals(#self.got, 1)
end

function TestItemReader:test_nil_tooltip_counts_as_uncached()
  WOW.items[HELM] = helm()
  local real = C_TooltipInfo.GetHyperlink
  local calls = 0
  C_TooltipInfo.GetHyperlink = function(l)
    calls = calls + 1
    if calls == 1 then return nil end
    return real(l)
  end
  reader().Read(HELM, self.cb)
  lu.assertEquals(#self.got, 0)
  WOW.advance(2)
  lu.assertEquals(#self.got, 1)
  lu.assertNotNil(self.got[1].item)
end

function TestItemReader:test_gives_up_after_retries()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, self.cb)
  WOW.advance(5.9)
  lu.assertEquals(#self.got, 0)
  WOW.advance(0.1)
  lu.assertEquals(#self.got, 1)
  lu.assertNil(self.got[1].item)
  lu.assertEquals(self.got[1].reason, "uncached")
  -- a late event after giving up does not call back again
  WOW.cacheItem(HELM)
  WOW.advance(10)
  lu.assertEquals(#self.got, 1)
end

function TestItemReader:test_failure_is_not_cached()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, self.cb)
  WOW.advance(6)
  lu.assertEquals(self.got[1].reason, "uncached")
  WOW.items[HELM].cached = true
  reader().Read(HELM, self.cb)
  lu.assertEquals(#self.got, 2)
  lu.assertNotNil(self.got[2].item)
end

function TestItemReader:test_concurrent_reads_share_one_request()
  WOW.items[HELM] = helm({ cached = false })
  local calls = 0
  local real = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(l) calls = calls + 1; return real(l) end
  reader().Read(HELM, self.cb)
  reader().Read(HELM, self.cb)
  reader().Read(HELM, self.cb)
  lu.assertEquals(calls, 1) -- only the first Read tried the API
  WOW.advance(2)
  lu.assertEquals(calls, 2) -- one timer chain, one retry
  WOW.cacheItem(HELM)
  lu.assertEquals(#self.got, 3)
  WOW.advance(10)
  lu.assertEquals(#self.got, 3)
end

function TestItemReader:test_concurrent_reads_all_told_on_give_up()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, self.cb)
  reader().Read(HELM, self.cb)
  WOW.advance(6)
  lu.assertEquals(#self.got, 2)
  lu.assertEquals(self.got[2].reason, "uncached")
end

function TestItemReader:test_cache_hit_no_api_calls()
  WOW.items[HELM] = helm()
  reader().Read(HELM, self.cb)
  local calls = 0
  C_Item.GetItemInfo = function() calls = calls + 1 end
  C_TooltipInfo.GetHyperlink = function() calls = calls + 1 end
  reader().Read(HELM, self.cb)
  lu.assertEquals(calls, 0)
  lu.assertEquals(#self.got, 2)
  lu.assertIs(self.got[1].item, self.got[2].item)
end

function TestItemReader:test_bad_link()
  reader().Read("not a link", self.cb)
  lu.assertEquals(#self.got, 1)
  lu.assertNil(self.got[1].item)
  lu.assertEquals(self.got[1].reason, "badlink")
  reader().Read(nil, self.cb)
  lu.assertEquals(self.got[2].reason, "badlink")
end

function TestItemReader:test_callback_error_does_not_stop_others()
  WOW.items[HELM] = helm({ cached = false })
  reader().Read(HELM, function() error("boom") end)
  reader().Read(HELM, self.cb)
  WOW.cacheItem(HELM)
  lu.assertEquals(#self.got, 1)
  lu.assertEquals(#WOW.errors, 1)
end

local function readOne(link, fields)
  WOW.items[link] = fields
  local out
  reader().Read(link, function(item) out = item end)
  return out
end

function TestItemReader:test_weapon_and_shield_types()
  local cases = {
    { 0, "AXE_1H" }, { 1, "AXE_2H" }, { 2, "BOW" }, { 3, "GUN" }, { 4, "MACE_1H" },
    { 5, "MACE_2H" }, { 6, "POLEARM" }, { 7, "SWORD_1H" }, { 8, "SWORD_2H" },
    { 10, "STAFF" }, { 13, "FIST" }, { 15, "DAGGER" }, { 16, "THROWN" },
    { 18, "CROSSBOW" }, { 19, "WAND" },
  }
  for _, c in ipairs(cases) do
    local link = "|Hitem:" .. (100 + c[1]) .. "|h[W]|h"
    local item = readOne(link, { name = "W", quality = 4, minLevel = 60,
      equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = c[1], bindType = 1, lines = {} })
    lu.assertEquals(item.weaponType, c[2])
    lu.assertEquals(item.slot, "WEAPON_1H")
    lu.assertNil(item.armorType)
  end
  local fishing = readOne("|Hitem:200|h[Pole]|h", { name = "Pole", quality = 1, minLevel = 1,
    equipLoc = "INVTYPE_2HWEAPON", classID = 2, subclassID = 20, bindType = 0, lines = {} })
  lu.assertNil(fishing.weaponType)
  lu.assertEquals(fishing.slot, "WEAPON_2H")

  local shield = readOne("|Hitem:300|h[Shield]|h", { name = "Shield", quality = 4, minLevel = 60,
    equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6, bindType = 1,
    lines = { "2000 Armor", "150 Block", "+10 Stamina" } })
  lu.assertEquals(shield.slot, "SHIELD")
  lu.assertNil(shield.armorType)
  lu.assertEquals(shield.stats.ARMOR, 2000) -- shield counts as an armor slot
  lu.assertEquals(shield.stats.STA, 10)
end

-- The DPS line of an item whose equip location is the ranged slot (bow,
-- gun and crossbow INVTYPE_RANGED / INVTYPE_RANGEDRIGHT, wand
-- INVTYPE_RANGEDRIGHT, thrown INVTYPE_THROWN) is RANGED_DPS; a melee
-- weapon's is WEAPON_DPS.
function TestItemReader:test_ranged_slot_weapon_dps_is_ranged_dps()
  local cases = {
    { "INVTYPE_RANGED", 2, "BOW", "RANGED_DPS" },
    { "INVTYPE_RANGEDRIGHT", 3, "GUN", "RANGED_DPS" },
    { "INVTYPE_RANGEDRIGHT", 18, "CROSSBOW", "RANGED_DPS" },
    { "INVTYPE_RANGEDRIGHT", 19, "WAND", "RANGED_DPS" },
    { "INVTYPE_THROWN", 16, "THROWN", "RANGED_DPS" },
    { "INVTYPE_WEAPON", 7, "SWORD_1H", "WEAPON_DPS" },
    { "INVTYPE_2HWEAPON", 10, "STAFF", "WEAPON_DPS" },
  }
  for i, c in ipairs(cases) do
    local link = "|Hitem:" .. (400 + i) .. "|h[W]|h"
    local item = readOne(link, { name = "W", quality = 4, minLevel = 60, equipLoc = c[1], classID = 2,
      subclassID = c[2], bindType = 1, lines = { "(44.5 damage per second)", "+7 Agility" } })
    lu.assertEquals(item.weaponType, c[3])
    local want = { AGI = 7 }
    want[c[4]] = 44.5
    lu.assertEquals(item.stats, want, c[3])
  end
end

function TestItemReader:test_armor_types_and_cloak()
  local names = { [1] = "CLOTH", [2] = "LEATHER", [3] = "MAIL", [4] = "PLATE" }
  for sub, want in pairs(names) do
    local item = readOne("|Hitem:" .. (400 + sub) .. "|h[A]|h", { name = "A", quality = 4,
      minLevel = 60, equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = sub, bindType = 1, lines = {} })
    lu.assertEquals(item.armorType, want)
  end
  local ring = readOne("|Hitem:450|h[Ring]|h", { name = "Ring", quality = 4, minLevel = 60,
    equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0, bindType = 1, lines = {} })
  lu.assertNil(ring.armorType)
  local cloak = readOne("|Hitem:460|h[Cloak]|h", { name = "Cloak", quality = 4, minLevel = 60,
    equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1, bindType = 1,
    lines = { "50 Armor", "+10 Stamina" } })
  lu.assertEquals(cloak.slot, "BACK")
  lu.assertNil(cloak.armorType)
  lu.assertEquals(cloak.stats.ARMOR, 50) -- BACK parses as an armor slot (P5)
end

function TestItemReader:test_slot_mapping()
  local map = {
    INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER",
    INVTYPE_CLOAK = "BACK", INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST",
    INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS", INVTYPE_WAIST = "WAIST",
    INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER",
    INVTYPE_TRINKET = "TRINKET", INVTYPE_WEAPON = "WEAPON_1H",
    INVTYPE_WEAPONMAINHAND = "WEAPON_MH", INVTYPE_WEAPONOFFHAND = "WEAPON_OH",
    INVTYPE_2HWEAPON = "WEAPON_2H", INVTYPE_SHIELD = "SHIELD", INVTYPE_HOLDABLE = "HOLDABLE",
    INVTYPE_RANGED = "RANGED", INVTYPE_RANGEDRIGHT = "RANGED", INVTYPE_THROWN = "RANGED",
  }
  local n = 500
  for loc, want in pairs(map) do
    n = n + 1
    local item = readOne("|Hitem:" .. n .. "|h[X]|h", { name = "X", quality = 4, minLevel = 1,
      equipLoc = loc, classID = 4, subclassID = 0, bindType = 1, lines = {} })
    lu.assertEquals(item.slot, want)
  end
end

function TestItemReader:test_tabard_slot_unknown()
  local item = readOne("|Hitem:600|h[Tabard]|h", { name = "Tabard", quality = 1, minLevel = 1,
    equipLoc = "INVTYPE_TABARD", classID = 4, subclassID = 0, bindType = 0, lines = {} })
  lu.assertEquals(item.slot, "INVTYPE_TABARD")
  local bag = readOne("|Hitem:601|h[Bag]|h", { name = "Bag", quality = 1, minLevel = 1,
    equipLoc = "INVTYPE_BAG", classID = 1, subclassID = 0, bindType = 0, lines = {} })
  lu.assertEquals(bag.slot, "INVTYPE_BAG")
end

function TestItemReader:test_classid_mapping_is_numeric()
  -- localized subtype strings (returns 6 and 7) are never consulted
  WOW.items["|Hitem:700|h[X]|h"] = { name = "X", quality = 4, minLevel = 1, equipLoc = "INVTYPE_CHEST",
    classID = 4, subclassID = 4, bindType = 1, lines = {} }
  local real = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(l)
    local r = { real(l) }
    r[6], r[7] = "Rüstung", "Platte"
    return unpack(r, 1, 14)
  end
  local item
  reader().Read("|Hitem:700|h[X]|h", function(i) item = i end)
  lu.assertEquals(item.armorType, "PLATE")
end

function TestItemReader:test_class_restriction_from_tooltip()
  WOW.items[HELM] = helm({ lines = { "Classes: Warrior, Paladin" } })
  reader().Read(HELM, self.cb)
  lu.assertNotNil(self.got[1].item.classes)
end

-- R59: a Dungeon Set piece names no class on its tooltip; the reader marks it
-- with the class its set is built for (ns.Data.SetClass, by item id).
function TestItemReader:test_set_piece_gets_its_set_class()
  local vest = "|cffa335ee|Hitem:22113:0:0:0|h[Feralheart Vest]|h|r"
  local item = readOne(vest, helm({ name = "Feralheart Vest", equipLoc = "INVTYPE_CHEST", subclassID = 2,
    lines = { "Feralheart Vest", "Binds when picked up", "Chest", "Leather", "185 Armor", "+16 Strength" } }))
  lu.assertEquals(item.setClass, "DRUID")
  lu.assertNil(item.classes)
  -- an enchanted or suffixed link still carries the item id first
  local linked = "|cffa335ee|Hitem:22113:1900:0:0:0:0:0:0:60|h[Feralheart Vest]|h|r"
  lu.assertEquals(readOne(linked, helm({ name = "Feralheart Vest" })).setClass, "DRUID")
  -- any other item has none
  lu.assertNil(readOne(HELM, helm()).setClass)
end

-- D3: 12.x named colour codes ("|cnIQ4:") are stripped too.
function TestItemReader:test_strips_named_colour_codes()
  WOW.items[HELM] = helm({ lines = { "|cnIQ4:Lionheart Helm|r", "|cnGREEN_FONT_COLOR:+20 Strength|r",
    "|cnWHITE_FONT_COLOR:2,089 Armor|r" } })
  reader().Read(HELM, self.cb)
  lu.assertEquals(self.got[1].item.stats.STR, 20)
  lu.assertEquals(self.got[1].item.stats.ARMOR, 2089)
  lu.assertNil(self.got[1].item.unreadLines)
end

-- D4: the tooltip lines the parser couldn't score are kept on the Item.
function TestItemReader:test_unread_lines_kept()
  WOW.items[HELM] = helm({ lines = { "Lionheart Helm", "+20 Strength",
    "|cff1eff00Equip: Reduces the chance to be dodged or parried by 1%.|r",
    "Use: Shields you for 30 sec.", "Classes: Warrior" } })
  reader().Read(HELM, self.cb)
  local item = self.got[1].item
  lu.assertEquals(item.unreadLines, {
    "Equip: Reduces the chance to be dodged or parried by 1%.", "Use: Shields you for 30 sec." })
  lu.assertTrue(item.unscoredEffect)
end

function TestItemReader:test_no_unread_lines_field_when_all_read()
  WOW.items[HELM] = helm()
  reader().Read(HELM, self.cb)
  lu.assertNil(self.got[1].item.unreadLines)
end
