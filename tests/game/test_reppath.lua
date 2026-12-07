local lu = require("luaunit")

-- The reputation tracker through the real snapshot source (final review C1 and I1): the fake client's gear ->
-- Inspect's cache -> Players.Snapshot -> Rolls -> ItemReader -> Rank -> LootLog.Judged -> EverySpec -> settle ->
-- RepTracker -> RepStore, on the generated Data. Every test asserts on NeedSenseDB.reputation. A case that must store
-- nothing is followed, in the same test, by a control that differs from it in the one thing the case is about, so an
-- empty store is the refusal and not a fixture that could never record. Names and GUIDs are invented.
TestRepRealPath = {}

local SELF, ZED, KAE = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003"
local ORDER = { SELF, ZED, KAE }

local function apiLink(id, name) return "|cff0070dd|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r" end
local function chatLink(id, name)
  return "|cnIQ2:|Hitem:" .. id .. "::::::::50:1484::1:1:12731:1:28:5256:::::|h[" .. name .. "]|h|r"
end

local SD = "Equip: Increases damage and healing done by magical spells and effects by up to %d."
local CLOTH = 1

-- A cloth chest with spell damage `sd`, registered with the fake client.
local function chest(id, name, sd)
  local link = apiLink(id, name)
  WOW.items[link] = { name = name, quality = 3, minLevel = 50, equipLoc = "INVTYPE_CHEST", classID = 4,
    subclassID = CLOTH, bindType = 1, lines = { name, "Binds when picked up", SD:format(sd) } }
  return link
end

local function makeLinks()
  return {
    robe = chest(71001, "Robe of Embers", 100), -- the drop
    sd40 = chest(71008, "Vest of Forty", 40),
    sd50 = chest(71003, "Vest of Fifty", 50),
    sd92 = chest(71007, "Vest of Ninety Two", 92),
    sd98 = chest(71002, "Vest of Ninety Eight", 98),
    sd100 = chest(71004, "Vest of One Hundred", 100),
    sd120 = chest(71005, "Vest of One Twenty", 120),
  }
end

local answered = 0 -- WOW.inspects answered so far (boot resets it)

local function answerNew()
  while answered < #WOW.inspects do
    answered = answered + 1
    WOW.fire("INSPECT_READY", WOW.inspects[answered].guid)
  end
end

-- Answers every inspect the queue has sent or sends, for `seconds` of fake time.
local function answerInspects(seconds)
  answerNew()
  local t = 0
  while t < seconds do
    WOW.advance(2.5)
    t = t + 2.5
    answerNew()
  end
end

-- chests: { [guid] = link key }. Leaf (the user, a mage), Zed (a warlock) and Kaelith (a mage) in a party inside
-- Maraudon; everyone is inspected (the queue answered) unless `unreachable[guid]`, whose CanInspect is false.
local function boot(self, chests, unreachable)
  unreachable = unreachable or {}
  answered = 0
  self.ns = WOW.boot(function()
    self.links = makeLinks()
    for _, guid in ipairs(ORDER) do
      WOW.inspectable[guid] = { slots = { [5] = self.links[chests[guid]] } }
      if unreachable[guid] then WOW.inspectable[guid].canInspect = false end
    end
  end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_LOGIN")
  WOW.zone.instance, WOW.zone.name = "Maraudon", "Maraudon"
  local first = { [SELF] = "Leaf", [ZED] = "Zed", [KAE] = "Kaelith" }
  local class = { [SELF] = "MAGE", [ZED] = "WARLOCK", [KAE] = "MAGE" }
  local members = {}
  for i, guid in ipairs(ORDER) do
    members[i] = { unit = i == 1 and "player" or ("party" .. (i - 1)), guid = guid, first = first[guid],
      classToken = class[guid], level = 60 }
  end
  WOW.group = { raid = false, members = members }
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.fire("PLAYER_ENTERING_WORLD")
  answerInspects(50)
  for _, guid in ipairs(ORDER) do
    local e = self.ns.Inspect.Get(guid)
    if unreachable[guid] then
      lu.assertNil(e, "control: " .. guid .. " never inspected")
    else
      lu.assertTrue(e ~= nil and e.complete == true, "control: " .. guid .. " inspected")
    end
  end
end

-- One roll of the robe: Kaelith Needs it and wins.
local function roll(self, handle)
  local link = self.links.robe
  local cl = chatLink(71001, "Robe of Embers")
  WOW.rolls[handle] = { link = link, name = "Robe of Embers", quality = 3, bop = true }
  WOW.fire("START_LOOT_ROLL", handle, 60000, handle)
  WOW.advance(0.1) -- the Rolls queue judges on the next frame
  local H = "|HlootHistory:" .. handle .. "|h[Loot]|h: "
  WOW.fire("CHAT_MSG_LOOT", H .. "Kaelith has selected Need for: " .. cl, "", "", "", "", "", 0, 0, "", 0, 7, KAE)
  WOW.fire("CHAT_MSG_LOOT", H .. "Kaelith won: " .. cl, "", "", "", "", "", 0, 0, "", 0, 7, KAE)
  WOW.fire("LOOT_ROLLS_COMPLETE", handle)
  WOW.advance(5)
end

local function stored() return NeedSenseDB.reputation.players end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local function chestName(self, guid)
  local e = self.ns.Inspect.Get(guid)
  return e and e.items.CHEST and e.items.CHEST.name
end

-- The one offense stored against Kaelith: rule 1 over Zed, won.
local function assertKaelithRule1(gainAbove)
  lu.assertEquals(count(stored()), 1, "only Kaelith is stored")
  local p = stored()[KAE]
  lu.assertNotNil(p)
  lu.assertEquals(#p.offenses, 1)
  local o = p.offenses[1]
  lu.assertEquals(o.type, "BIGGER_UPGRADE")
  lu.assertEquals(o.points, 1.0)
  lu.assertTrue(o.won)
  lu.assertEquals(o.itemName, "Robe of Embers")
  lu.assertEquals(o.best.name, "Zed")
  lu.assertTrue(o.best.gainPct > gainAbove, "Zed's gain " .. tostring(o.best.gainPct) .. " > " .. gainAbove)
end

-- Plain rule 1, everyone's gear read and current: Kaelith gains +2%, Zed +100%, Leaf nothing.
function TestRepRealPath:test_rule1_is_recorded_through_the_real_path()
  boot(self, { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" })
  roll(self, 100)
  assertKaelithRule1(90)
  lu.assertEquals(WOW.errors, {})
end

-- C1, the reviewer's case. Zed changes chest (the client says so) and cannot be re-read: his cache entry still shows
-- the old chest, complete. On that old gear he gains +100% and Leaf +8%, so the old gear makes Kaelith's Need rule 1.
-- On his true gear nobody gains 15% or more and Leaf has a real upgrade: no rule holds.
function TestRepRealPath:test_changed_gear_that_cannot_be_reread_records_nothing()
  boot(self, { [SELF] = "sd92", [ZED] = "sd50", [KAE] = "sd98" })
  WOW.inspectable[ZED].inRange = false
  WOW.inspectable[ZED].slots[5] = self.links.sd100
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.advance(1)
  lu.assertEquals(chestName(self, ZED), "Vest of Fifty", "control: the cache still shows the old chest")
  lu.assertTrue(self.ns.Inspect.Get(ZED).complete, "control: and calls it complete")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "nothing is recorded on gear known to be out of date")
  -- the re-read completes: the true result, which is nothing either
  WOW.inspectable[ZED].inRange = true
  answerInspects(30)
  lu.assertEquals(chestName(self, ZED), "Vest of One Hundred", "control: the cache now shows the true chest")
  roll(self, 101)
  lu.assertEquals(stored(), {})
  lu.assertEquals(WOW.errors, {})
end

-- C1 where the true gear does give an offense: Zed's new chest is weaker, so on his true gear he gains +150%. Stale,
-- nothing is recorded; once he is re-read, the true offense is (its number from the true gear, not the cached +100%).
function TestRepRealPath:test_changed_gear_records_only_after_the_reread()
  boot(self, { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" })
  WOW.inspectable[ZED].inRange = false
  WOW.inspectable[ZED].slots[5] = self.links.sd40
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  WOW.advance(1)
  lu.assertEquals(chestName(self, ZED), "Vest of Fifty", "control: the cache still shows the old chest")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "stale: nothing")
  WOW.inspectable[ZED].inRange = true
  answerInspects(30)
  lu.assertEquals(chestName(self, ZED), "Vest of Forty", "control: re-read")
  roll(self, 101)
  assertKaelithRule1(120)
end

-- C1 inside the re-read: Zed's re-inspect was answered, but his new chest is not in the client's item cache yet, so
-- the read is still running and the cache still shows the old chest (the gear-changed flag is cleared when a re-read
-- starts). The reviewer's false accusation again unless a read in flight counts as out of date.
function TestRepRealPath:test_gear_being_reread_records_nothing()
  boot(self, { [SELF] = "sd92", [ZED] = "sd50", [KAE] = "sd98" })
  WOW.items[self.links.sd100].cached = false
  WOW.inspectable[ZED].slots[5] = self.links.sd100
  local asked = #WOW.inspects
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  answerInspects(2) -- less than ItemReader's 6 s before it gives up
  lu.assertTrue(#WOW.inspects > asked, "control: Zed was inspected again")
  lu.assertEquals(answered, #WOW.inspects, "control: and answered, so no inspect is in flight")
  lu.assertTrue(self.ns.Inspect.Pending(ZED), "control: his item read is still running")
  lu.assertEquals(chestName(self, ZED), "Vest of Fifty", "control: the cache still shows the old chest")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "nothing is recorded while the gear is being read again")
  -- the item arrives and the read completes: the true result, nothing
  WOW.cacheItem(self.links.sd100)
  answerInspects(30)
  lu.assertEquals(chestName(self, ZED), "Vest of One Hundred", "control: the cache now shows the true chest")
  roll(self, 101)
  lu.assertEquals(stored(), {})
  lu.assertEquals(WOW.errors, {})
end

-- An entry older than inspectStaleSec with no change seen: Zed cannot be re-read after the wait, Kaelith and Leaf are.
-- Nothing is recorded; once Zed is re-read, the offense is.
function TestRepRealPath:test_entry_older_than_the_stale_limit_records_nothing()
  boot(self, { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" })
  local zedAt = self.ns.Inspect.Get(ZED).at
  WOW.inspectable[ZED].inRange = false
  WOW.advance(self.ns.Defaults.inspectStaleSec + 1)
  WOW.fire("PLAYER_REGEN_ENABLED") -- the queue re-reads entries that aged
  answerInspects(10)
  lu.assertEquals(self.ns.Inspect.Get(ZED).at, zedAt, "control: Zed's entry is the old one")
  lu.assertTrue(WOW.now - self.ns.Inspect.Get(KAE).at < 60, "control: Kaelith was re-read")
  lu.assertTrue(WOW.now - self.ns.Inspect.Get(SELF).at < 60, "control: so was Leaf")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "an entry past the stale limit is not judged")
  WOW.inspectable[ZED].inRange = true
  answerInspects(30)
  lu.assertTrue(self.ns.Inspect.Get(ZED).at > zedAt, "control: Zed re-read")
  roll(self, 101)
  assertKaelithRule1(90)
end

-- Final fix 2: a gear change in combat. There the client can hand out the member's GUID as a secret value when
-- UNIT_INVENTORY_CHANGED fires, and Inspect then holds the change until combat ends instead of flagging it.
local function changeInCombat(guid, unit, link)
  WOW.inCombat = true
  WOW.inspectable[guid].slots[5] = link
  WOW.secrets = { [guid] = true }
  WOW.fire("UNIT_INVENTORY_CHANGED", unit)
  WOW.secrets = {}
end

local function endCombat()
  WOW.inCombat = false
  WOW.fire("PLAYER_REGEN_ENABLED")
end

-- The out-of-combat control for the two tests below, as today: the same change with Zed's GUID readable is flagged at
-- once, so the roll right after it records nothing.
function TestRepRealPath:test_gear_changed_out_of_combat_is_flagged_at_once()
  boot(self, { [SELF] = "sd92", [ZED] = "sd50", [KAE] = "sd98" })
  WOW.inspectable[ZED].inRange = false
  WOW.inspectable[ZED].slots[5] = self.links.sd100
  WOW.fire("UNIT_INVENTORY_CHANGED", "party1")
  lu.assertFalse(self.ns.Inspect.Current(ZED), "flagged at once")
  roll(self, 100)
  lu.assertEquals(stored(), {})
end

-- The re-review's case: in combat Zed changes chest while his GUID is secret. On the old chest, still cached and
-- complete, Kaelith's Need is rule 1 over Zed at +100%, a false accusation; on his true chest no rule holds. A roll in
-- that same combat records nothing; after combat Zed is read again and the true result, nothing, stands.
function TestRepRealPath:test_gear_changed_in_combat_records_nothing_in_that_combat()
  boot(self, { [SELF] = "sd92", [ZED] = "sd50", [KAE] = "sd98" })
  changeInCombat(ZED, "party1", self.links.sd100)
  WOW.advance(1)
  lu.assertEquals(chestName(self, ZED), "Vest of Fifty", "control: the cache still shows the old chest")
  lu.assertTrue(self.ns.Inspect.Get(ZED).complete, "control: and calls it complete")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "nothing is recorded in the combat the gear changed in")
  endCombat()
  answerInspects(30)
  lu.assertEquals(chestName(self, ZED), "Vest of One Hundred", "control: read again after combat")
  roll(self, 101)
  lu.assertEquals(stored(), {}, "the true result")
  lu.assertEquals(WOW.errors, {})
end

-- The same where the true gear does give an offense: Zed's new chest is weaker, +150% on it. Nothing in that combat;
-- after combat and the re-read, the true offense, its number from the new chest (not the cached +100%).
function TestRepRealPath:test_gear_changed_in_combat_records_only_after_combat_and_the_reread()
  boot(self, { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" })
  changeInCombat(ZED, "party1", self.links.sd40)
  WOW.advance(1)
  lu.assertEquals(chestName(self, ZED), "Vest of Fifty", "control: the cache still shows the old chest")
  roll(self, 100)
  lu.assertEquals(stored(), {}, "in that combat: nothing")
  endCombat()
  answerInspects(30)
  lu.assertEquals(chestName(self, ZED), "Vest of Forty", "control: read again after combat")
  roll(self, 101)
  assertKaelithRule1(120)
  lu.assertEquals(WOW.errors, {})
end

-- A user of the item not inspected yet: nothing; once he is, the offense.
function TestRepRealPath:test_user_not_inspected_yet_records_nothing()
  boot(self, { [SELF] = "sd120", [ZED] = "sd50", [KAE] = "sd98" }, { [ZED] = true })
  roll(self, 100)
  lu.assertEquals(stored(), {}, "Zed's gear is unknown")
  WOW.inspectable[ZED].canInspect = nil
  WOW.fire("PLAYER_REGEN_ENABLED")
  answerInspects(30)
  lu.assertTrue(self.ns.Inspect.Get(ZED).complete, "control: Zed inspected")
  roll(self, 101)
  assertKaelithRule1(90)
end
