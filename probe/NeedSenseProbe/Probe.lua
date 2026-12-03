-- NeedSense Probe: disposable Phase 0 diagnostic. Lua 5.1, one file, no abstractions.
-- Everything it sees goes into NeedSenseProbeDB.log = { {t=, kind=, data=}, ... }.
-- Kinds: event, api_result, register_failed, probe_error, info, post, note.

local ADDON = ...

-- SavedVariables load after this file runs, so the table is created lazily and
-- topped up again on our ADDON_LOADED.
local lazyTable -- the table we created ourselves, if any
local function db()
  if type(NeedSenseProbeDB) ~= "table" then
    NeedSenseProbeDB = {}
    lazyTable = NeedSenseProbeDB
  end
  if type(NeedSenseProbeDB.log) ~= "table" then NeedSenseProbeDB.log = {} end
  if NeedSenseProbeDB.autoPost == nil then NeedSenseProbeDB.autoPost = false end
  return NeedSenseProbeDB
end

-- Entries logged before our ADDON_LOADED are also kept in `pending`: in a real
-- client WoW replaces the NeedSenseProbeDB global with the saved table just
-- before ADDON_LOADED, which would drop what a lazily created table holds.
local loaded = false
local pending = {}

local function log(kind, data)
  local entry = { t = time(), kind = kind, data = data or {} }
  local d = db()
  d.log[#d.log + 1] = entry
  if not loaded then
    pending[#pending + 1] = entry
  end
end

local function say(msg) print("|cff33ccffNSProbe|r " .. tostring(msg)) end

-- A copy of `v` that SavedVariables can store: tables are copied up to
-- MAX_DEPTH levels deep (deeper ones become "<depth limit>"), a table that
-- contains itself becomes "<cycle>", keys that are not strings or numbers
-- and values that are functions, userdata or threads become strings.
local MAX_DEPTH = 3
local function serialize(v, depth, seen)
  local tv = type(v)
  if tv == "number" or tv == "string" or tv == "boolean" or tv == "nil" then return v end
  if tv ~= "table" then return tostring(v) end
  if seen[v] then return "<cycle>" end
  if depth > MAX_DEPTH then return "<depth limit>" end
  seen[v] = true
  local out = {}
  for k, x in pairs(v) do
    local tk = type(k)
    if tk ~= "string" and tk ~= "number" then k = tostring(k) end
    out[k] = serialize(x, depth + 1, seen)
  end
  seen[v] = nil
  return out
end

-- Pack all return values (keeps trailing nils via n); tables are serialized
-- (keys and values, depth-limited and cycle-safe), other non-primitives
-- become strings.
local function pack(...)
  local out = { n = select("#", ...) }
  for i = 1, out.n do
    out[i] = serialize((select(i, ...)), 1, {})
  end
  return out
end

-- Safe call: pcall, log {ok, n, result, err}, return ok and the raw results.
local function try(label, fn, ...)
  if type(fn) ~= "function" then
    log("api_result", { api = label, ok = false, err = "not a function: " .. type(fn) })
    return false
  end
  return (function(ok, ...)
    if ok then
      log("api_result", { api = label, ok = true, result = pack(...) })
    else
      log("api_result", { api = label, ok = false, err = tostring((...)) })
    end
    return ok, ...
  end)(pcall(fn, ...))
end

-- Resolve "C_Item.GetItemInfo" style names without erroring on missing tables.
local function resolve(path)
  local cur = _G
  for part in path:gmatch("[^%.]+") do
    if type(cur) ~= "table" then return nil end
    cur = cur[part]
  end
  return cur
end

local function tryPath(path, ...)
  local fn = resolve(path)
  if fn == nil then
    log("api_result", { api = path, ok = false, err = "missing" })
    return false
  end
  return try(path, fn, ...)
end

local EVENTS = {
  "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CONFIRM_LOOT_ROLL", "LOOT_ROLLS_COMPLETE",
  "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER", "LOOT_HISTORY_ROLL_CHANGED",
  "LOOT_HISTORY_ROLL_COMPLETE", "LOOT_HISTORY_FULL_UPDATE",
  "CHAT_MSG_LOOT", "CHAT_MSG_SYSTEM", "CHAT_MSG_ADDON",
  -- pass 2 (notes #6): party chat, so the log shows whether our posts arrived
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "INSPECT_READY", "GROUP_ROSTER_UPDATE", "PARTY_LOOT_METHOD_CHANGED",
  "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "ACTIVE_TALENT_GROUP_CHANGED",
  -- run 5: did a roll right after a boss start while chat was locked (Corpse Chopper)?
  "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
}

local API_NAMES = {
  "GetLootRollItemInfo", "GetLootRollItemLink", "C_Item.GetItemStats", "GetItemStats",
  "C_Item.GetDetailedItemLevelInfo", "C_Item.GetItemInfo", "C_TooltipInfo.GetHyperlink",
  "C_ChatInfo.SendChatMessage", "SendChatMessage", "C_ChatInfo.SendAddonMessage",
  "GetInventoryItemLink", "GetNumTalentTabs", "GetTalentTabInfo", "GetActiveTalentGroup",
  "GetNumTalentGroups", "GetInspectSpecialization", "UnitGroupRolesAssigned",
  "C_PartyInfo.GetLootMethod", "GetLootMethod", "CanInspect", "CheckInteractDistance",
  "UnitFullName", "NotifyInspect", "UnitGUID", "UnitStat", "UnitAttackPower",
  "UnitRangedAttackPower", "GetCritChance", "GetRangedCritChance", "GetSpellCritChance",
  "UnitPowerMax",
  -- pass 2 (notes #8, #12)
  "C_LootHistory.GetSortedInfoForDrop", "GetSpecialization", "GetSpecializationInfo",
  "GetSpecializationInfoByID",
  -- run 5: chat lock state at roll time
  "InCombatLockdown", "C_ChatInfo.InChatMessagingLockdown",
}

local function itemDump(link)
  log("note", { what = "item dump", link = link })
  tryPath("C_Item.GetItemStats", link)
  tryPath("GetItemStats", link)
  tryPath("C_Item.GetDetailedItemLevelInfo", link)
  tryPath("C_Item.GetItemInfo", link)
  local ok, info = tryPath("C_TooltipInfo.GetHyperlink", link)
  -- the generic result above is only a table address; log the lines explicitly
  if ok and type(info) == "table" and type(info.lines) == "table" then
    local lines = {}
    for i, l in ipairs(info.lines) do
      lines[i] = { left = tostring(l.leftText), right = tostring(l.rightText) }
    end
    log("api_result", { api = "C_TooltipInfo.GetHyperlink lines", ok = true, lines = lines })
  end
end

local function post(why)
  local msg = "NeedSense probe test post"
  log("post", { why = why, msg = msg })
  tryPath("C_ChatInfo.SendChatMessage", msg, "PARTY")
  tryPath("SendChatMessage", msg, "PARTY")
  tryPath("C_ChatInfo.SendAddonMessage", "NSPROBE", "ping", "PARTY")
end

local function inspectDump(unit)
  for slot = 1, 19 do
    tryPath("GetInventoryItemLink", unit, slot)
  end
  local ok, tabs = tryPath("GetNumTalentTabs", true)
  local nTabs = (ok and type(tabs) == "number") and tabs or 3
  for i = 1, nTabs do
    tryPath("GetTalentTabInfo", i, true)
    tryPath("GetTalentTabInfo", i, true, false, 2)
  end
  tryPath("GetActiveTalentGroup", true)
  tryPath("GetNumTalentGroups", true)
  tryPath("GetInspectSpecialization", unit)
end

local handlers = {}

handlers.ADDON_LOADED = function(name)
  if name ~= ADDON then return end
  local d = db()
  if d ~= lazyTable then
    for _, e in ipairs(pending) do d.log[#d.log + 1] = e end
  end
  loaded = true
  pending = {}
end

handlers.START_LOOT_ROLL = function(rollID)
  -- run 5: whether combat or a chat lock was on when the roll started
  tryPath("InCombatLockdown")
  tryPath("C_ChatInfo.InChatMessagingLockdown")
  tryPath("GetLootRollItemInfo", rollID)
  local ok, link = tryPath("GetLootRollItemLink", rollID)
  if ok and type(link) == "string" then itemDump(link) end
  if db().autoPost then post("autopost on START_LOOT_ROLL") end
end

-- Pass 2 (notes #4): other addons start inspects too, so INSPECT_READY's
-- GUID must be the target's before the dump says anything about the target.
handlers.INSPECT_READY = function(guid)
  local ok, target = tryPath("UnitGUID", "target")
  if not ok or target == nil or target ~= guid then
    log("note", { what = "inspect skipped: not the target", guid = tostring(guid), target = tostring(target) })
    return
  end
  inspectDump("target")
end

-- Pass 2 (notes #8): is the loot history API a cleaner source of choices
-- and winners than CHAT_MSG_LOOT?
handlers.LOOT_HISTORY_UPDATE_DROP = function(encounterID, lootHandle)
  tryPath("C_LootHistory.GetSortedInfoForDrop", encounterID, lootHandle)
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
  if event ~= "ADDON_LOADED" or (...) == ADDON then
    log("event", { event = event, args = pack(...) })
  end
  local h = handlers[event]
  if h then
    local ok, err = pcall(h, ...)
    if not ok then log("probe_error", { event = event, err = tostring(err) }) end
  end
end)

local function register(event)
  local ok, err = pcall(frame.RegisterEvent, frame, event)
  if not ok then log("register_failed", { event = event, err = tostring(err) }) end
end

register("ADDON_LOADED")
for _, e in ipairs(EVENTS) do register(e) end

local commands = {}

function commands.api()
  for _, n in ipairs(API_NAMES) do
    local v = resolve(n)
    log("info", { api = n, exists = v ~= nil, type = type(v) })
  end
  try("GetBuildInfo", GetBuildInfo)
  log("info", { WOW_PROJECT_ID = WOW_PROJECT_ID })
end

function commands.inspect()
  tryPath("CanInspect", "target")
  tryPath("CheckInteractDistance", "target", 1)
  tryPath("NotifyInspect", "target")
end

function commands.item(rest) itemDump(rest) end

function commands.post() post("manual /nsprobe post") end

function commands.autopost(rest)
  db().autoPost = (rest == "on")
  say("autoPost = " .. tostring(db().autoPost))
end

function commands.guid()
  tryPath("UnitGUID", "target")
  tryPath("UnitName", "target")
  tryPath("UnitFullName", "target")
end

function commands.stats()
  for i = 1, 5 do tryPath("UnitStat", "player", i) end
  tryPath("UnitAttackPower", "player")
  tryPath("UnitRangedAttackPower", "player")
  tryPath("GetCritChance")
  tryPath("GetRangedCritChance")
  for school = 2, 7 do tryPath("GetSpellCritChance", school) end
  tryPath("UnitPowerMax", "player", 0)
end

-- Pass 2 (notes #4, #12): the player's own spec, then every spec ID in
-- SPEC_SCAN_FROM..SPEC_SCAN_TO that GetSpecializationInfoByID knows (only
-- non-nil results are logged).
local SPEC_SCAN_FROM, SPEC_SCAN_TO = 1400, 1600

function commands.specs()
  local ok, index = tryPath("GetSpecialization")
  if ok and index ~= nil then tryPath("GetSpecializationInfo", index) end
  local fn = resolve("GetSpecializationInfoByID")
  if type(fn) ~= "function" then
    log("api_result", { api = "GetSpecializationInfoByID", ok = false, err = "missing" })
    return
  end
  local found = 0
  for id = SPEC_SCAN_FROM, SPEC_SCAN_TO do
    local r = pack(pcall(fn, id))
    if r[1] and r[2] ~= nil then
      found = found + 1
      local result = { n = r.n - 1 }
      for i = 2, r.n do result[i - 1] = r[i] end
      log("api_result", { api = "GetSpecializationInfoByID", id = id, ok = true, result = result })
    elseif not r[1] then
      log("api_result", { api = "GetSpecializationInfoByID", id = id, ok = false, err = tostring(r[2]) })
    end
  end
  log("info", { what = "spec scan", from = SPEC_SCAN_FROM, to = SPEC_SCAN_TO, found = found })
end

function commands.clear() db().log = {} end

SlashCmdList["NEEDSENSEPROBE"] = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  local fn = commands[cmd]
  if not fn then
    say("commands: api inspect item <link> post autopost on|off guid stats specs clear")
    return
  end
  local ok, err = pcall(fn, rest)
  if not ok then log("probe_error", { cmd = cmd, err = tostring(err) }) end
  say(cmd .. " done, log entries: " .. #db().log)
end
SLASH_NEEDSENSEPROBE1 = "/nsprobe"
