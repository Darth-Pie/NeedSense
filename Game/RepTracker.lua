local addonName, ns = ...

-- The reputation tracker's game side (reputation tracker design 6.2, 6.3): the load of
-- NeedSenseDB.reputation and the gate every recorded offense goes through. The store's
-- writers are Core/RepStore.lua's; this file calls them.
--
-- Inputs that write NeedSenseDB.reputation from here:
--   ADDON_LOADED: NeedSenseDB.reputation = RepStore.Init(saved), then RepStore.Fade
--     (Init does not fade).
--   Recorded(guid, name, class, offense) -> bool: Game/LootLog.lua calls it when a
--     judged Need's roll settles (design 6.2), with name and class from the roll's
--     snapshot. It stores through RepStore.Record only when all hold at that moment:
--     the tracker is on (ns.Defaults.reputation), guid is not the user's own
--     (UnitGUID("player")), and offense.time > clearedAt (ruling 6: clearedAt starts
--     at 0 and lives in memory; strict, so a Need in the same second as a clear is
--     dropped). LootLog sets the Loot page's mark whatever this decides.
-- Store() -> the store, or nil before ADDON_LOADED: for readers.
-- Nothing here sends anything anywhere.
local RepTracker = {}
ns.RepTracker = RepTracker

local loaded = false
local clearedAt = 0 -- time() of the last clear (ruling 6); memory only

local function now()
  if type(time) == "function" then return time() end
end

local function store()
  if not loaded or type(NeedSenseDB) ~= "table" then return nil end
  local db = NeedSenseDB.reputation
  if type(db) ~= "table" or type(db.players) ~= "table" then return nil end
  return db
end

function RepTracker.Store() return store() end

function RepTracker.Recorded(guid, name, class, offense)
  if not ns.Defaults.reputation or type(offense) ~= "table" then return false end
  if guid == UnitGUID("player") then return false end
  if type(offense.time) ~= "number" or not (offense.time > clearedAt) then return false end
  local db, t = store(), now()
  if not db or not t then return false end
  return ns.RepStore.Record(db, guid, name, class, offense, t)
end

-- Notice() -> bool. Once per saved-variables file (NeedSenseDB.repNoticeSeen; this is its only
-- writer): one local line saying what the tracker keeps and how to stop it. Runs at PLAYER_LOGIN,
-- after Announce.FirstRunNotice (TOC order), so a fresh file sees the posting notice first.
local NOTICE = "NeedSense keeps a private 90-day record of Need rolls it judges unfair, and warns only you when "
  .. "one of those players groups with you. /ns rep off stops it; /ns rep clear deletes it."

function RepTracker.Notice()
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  if NeedSenseDB.repNoticeSeen == true then return false end
  ns.Print(NOTICE, "info")
  NeedSenseDB.repNoticeSeen = true
  return true
end

-- ConfirmClear(): the popup for /ns rep clear (ruling 9: a NeedSense frame, no StaticPopup). Nothing is
-- deleted until "Delete everything" is pressed; Cancel, the close button and Escape leave the store
-- as it was. Confirming runs RepStore.Clear, sets clearedAt = time() (ruling 6: offenses of Needs
-- judged before this moment are dropped when their rolls end) and redraws the hub.
local POPUP_NAME = "NeedSenseConfirmClear"
local popup

local function clear()
  local db = store()
  if db then ns.RepStore.Clear(db) end
  local t = now()
  if t then clearedAt = t end
  if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
end

local function buildPopup()
  local skin = ns.skin
  local f = skin.window(POPUP_NAME, 360, 150, "NeedSense")
  local text = skin.text(f.page, "normal", "text", 320)
  text:SetPoint("TOPLEFT", f.page, "TOPLEFT", 16, -16)
  text:SetWordWrap(true)
  text:SetText("Delete every player NeedSense remembers? This cannot be undone.")
  f.confirm = skin.button(f.page, "Delete everything", 140, 26)
  f.confirm:SetPoint("BOTTOMLEFT", f.page, "BOTTOMLEFT", 16, 16)
  f.confirm:SetScript("OnClick", function()
    f:Hide()
    clear()
  end)
  f.cancel = skin.button(f.page, "Cancel", 100, 26)
  f.cancel:SetPoint("BOTTOMRIGHT", f.page, "BOTTOMRIGHT", -16, 16)
  f.cancel:SetScript("OnClick", function() f:Hide() end)
  return f
end

function RepTracker.ConfirmClear()
  if not popup then popup = buildPopup() end
  popup:Show()
end

ns.Addon.On("PLAYER_LOGIN", function() RepTracker.Notice() end)

ns.Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  NeedSenseDB.reputation = ns.RepStore.Init(NeedSenseDB.reputation)
  local t = now()
  if t then ns.RepStore.Fade(NeedSenseDB.reputation, t) end
  loaded = true
end)
