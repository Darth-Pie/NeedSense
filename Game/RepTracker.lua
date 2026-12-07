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
--     dropped). LootLog sets the Loot page's mark whatever this decides. After a write it calls
--     ns.Hub.Refresh(), so a shown Reputation page redraws.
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
  local ok = ns.RepStore.Record(db, guid, name, class, offense, t)
  -- a shown Reputation page redraws: the cap may have dropped an offense and moved every stored index
  if ok and ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
  return ok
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
  popup:Raise() -- the Clear button opens it over the hub, at the same strata
end

-- Warnings (design 6.4). On every roster rebuild, with the tracker on: RepStore.Fade, then
-- RepStore.Refresh with the roster's names (the only writes; the tracker off stops both, ruling 5), then one
-- local ns.Print per member whose entry RepStore.ShouldWarn, once per member per group. `warned` is by GUID,
-- lives in memory only and is emptied when Roster.Session().id changes (joining or leaving a group); a
-- /reload warns again. The player is never warned. A member with no name (the roster's, else the store's) is
-- skipped and not marked, so a later rebuild that has the name warns. Nothing here sends anything anywhere.
local warned = {}
local warnedSession

local function dateText(t)
  return date("%b ", t) .. tonumber(date("%d", t)) -- "Dec 2": no leading zero
end

local function onRosterChange()
  local session = ns.Roster.Session().id
  if session ~= warnedSession then
    warned, warnedSession = {}, session
  end
  if not ns.Defaults.reputation then return end
  local db, t = store(), now()
  if not db or not t or type(date) ~= "function" then return end
  local members = ns.Roster.Members()
  ns.RepStore.Fade(db, t)
  ns.RepStore.Refresh(db, members, t)
  local own = UnitGUID("player")
  local guids = {}
  for guid in pairs(members) do guids[#guids + 1] = guid end
  table.sort(guids)
  for _, guid in ipairs(guids) do
    if guid ~= own and not warned[guid] then
      local entry = ns.RepStore.Entry(db, guid, t)
      if entry and ns.RepStore.ShouldWarn(entry) then
        local name = members[guid].name
        if type(name) ~= "string" or name == "" then name = entry.name end
        if type(name) == "string" and name ~= "" then
          local text = ns.Format.Warning(name, entry, t, dateText)
          if text then
            ns.Print(text, "group")
            warned[guid] = true
          end
        end
      end
    end
  end
end

ns.Roster.OnChange(onRosterChange)

ns.Addon.On("PLAYER_LOGIN", function() RepTracker.Notice() end)

ns.Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  NeedSenseDB.reputation = ns.RepStore.Init(NeedSenseDB.reputation)
  local t = now()
  if t then ns.RepStore.Fade(NeedSenseDB.reputation, t) end
  loaded = true
end)
