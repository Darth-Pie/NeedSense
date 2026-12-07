local addonName, ns = ...

-- The loot recap's chat notices and its clickable link (design 6.5). Two
-- triggers, each one chat line (ns.Print, loot icon), nothing mid-pull:
--   Boss loot finished: LootLog finishes an encounter once all its rolls are
--     done and recapSettleSec passed quiet (LootLog owns that timer). On every
--     LootLog change this prints one line per newly finished encounter:
--     "<boss or Boss N>: <n> items, <k> to you. [Loot recap]". Trash
--     (encounterID 0) is never finished by LootLog, so it never prints. Nor
--     does an encounter none of whose remaining rolls this client saw itself
--     (all shared by another client, or trimmed by a cap: never "0 items").
--     Off with recapBossNotice.
--   Leaving the instance: on PLAYER_ENTERING_WORLD, IsInInstance was true and
--     now is false and the newest run has rolls and is the instance just left
--     (LootLog.Place() remembered at the PLAYER_ENTERING_WORLD that found us
--     inside; final review 9: leaving a second, empty instance names no older run):
--     "Left <instance>: <n> items, <k> to you, <m> Need rolls marked. [Loot recap]"
--     (the marked clause is left out at 0). Off with recapLeaveNotice, and
--     nothing without IsInInstance.
-- A master-loot award (master-loot design 6.4) has no encounter, so no boss line
-- counts it; the leave line counts it as an item, and a master looter's mark on
-- it (asLooter) is not a Need roll and is not counted as marked.
-- Encounters already finished when the addon loads are not announced again
-- (the saved finished flags outlive a reload; what was announced does not).
--
-- The link. The chat frame sends every clicked hyperlink to the global SetItemRef,
-- and the "addon" link type is the one Blizzard documents for addons. The link is
-- |Haddon:NeedSense:loot|h[Loot recap]|h. Installed once, one of two ways (final
-- review 7):
--   With EventRegistry.RegisterCallback (a client whose SetItemRef hands "addon:"
--     links to EventRegistry's "SetItemRef" callbacks): a callback opens the Loot
--     page for exactly that link, and SetItemRef is never replaced (a replaced
--     global can taint what the chat frame runs after it, such as the player-name menu).
--   Without it: a pass-through wrapper of SetItemRef swallows a click on exactly
--     that link and hands every other link to the original with its arguments and
--     returns. A post-hook is not enough there: the stock function treats an
--     unknown type as an item link and may raise or open an empty tooltip.
-- Either way the page opens with ns.Hub.Show("Loot") under pcall, and a link that
-- is not Readable (a secret value) is never compared. Without either, Link()
-- returns "(/ns loot)" instead. Unverified in game: see the checklist.
--
-- Link() -> the clickable "[Loot recap]" text, or "(/ns loot)".
local LootNotice = {}
ns.LootNotice = LootNotice

local L = {
  linkText = "Loot recap",
  fallback = "(/ns loot)",
  boss = "%s: %s, %d to you. %s",
  bossName = "Boss %d",
  left = "Left %s: %s, %d to you%s. %s",
  marked = ", %d Need %s marked",
  item = "1 item",
  items = "%d items",
  roll = "roll",
  rolls = "rolls",
}

local LINK_DATA = "addon:" .. addonName .. ":loot"
local PAGE = "Loot"

local hooked = false

-- ours(v): v is readable (never a secret value) and exactly our link's data.
local function ours(v)
  local readable = ns.Addon and ns.Addon.Readable
  if readable and not readable(v) then return false end
  return v == LINK_DATA
end

local function openPage()
  if ns.Hub and ns.Hub.Show then
    local ok, err = pcall(ns.Hub.Show, PAGE)
    if not ok then geterrorhandler()(err) end
  end
end

local function install()
  if hooked then return true end
  if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
    -- the callback gets (owner, link, text, button, chatFrame); the link is also
    -- accepted first, in case this client passes no owner
    EventRegistry:RegisterCallback("SetItemRef", function(owner, link)
      if ours(link) or ours(owner) then openPage() end
    end)
    hooked = true
    return true
  end
  if type(SetItemRef) ~= "function" then return false end
  local orig = SetItemRef
  SetItemRef = function(link, ...)
    if ours(link) then
      openPage()
      return
    end
    return orig(link, ...)
  end
  hooked = true
  return true
end

function LootNotice.Link()
  if not install() then return L.fallback end
  return "|cff9a9cff|H" .. LINK_DATA .. "|h[" .. L.linkText .. "]|h|r"
end

install()

local function itemsText(n)
  if n == 1 then return L.item end
  return L.items:format(n)
end

local function toYou(record, me)
  return me ~= nil and record.winner == me
end

-- Boss loot finished -----------------------------------------------------------------

local announced = setmetatable({}, { __mode = "k" }) -- [run] = { [encounterID] = true }

local function announcedOf(run)
  local set = announced[run]
  if not set then
    set = {}
    announced[run] = set
  end
  return set
end

-- nil when this client saw none of the encounter's rolls itself (all shared, or
-- all trimmed by a cap): nothing to announce.
local function bossLine(run, enc)
  local n, k, own, me = 0, 0, 0, UnitGUID("player")
  for _, r in ipairs(run.rolls) do
    if r.encounterID == enc then
      n = n + 1
      if not r.shared then own = own + 1 end
      if toYou(r, me) then k = k + 1 end
    end
  end
  if own == 0 then return nil end
  local name = run.bosses and run.bosses[enc]
  if not ns.Addon.Readable(name) or name == "" then name = L.bossName:format(enc) end
  return L.boss:format(name, itemsText(n), k, LootNotice.Link())
end

local function onLogChange()
  local fresh = {}
  for _, run in ipairs(ns.LootLog.Runs()) do
    local set = announcedOf(run)
    local encs = {}
    for enc in pairs(run.finished or {}) do
      if not set[enc] then encs[#encs + 1] = enc end
    end
    table.sort(encs)
    for _, enc in ipairs(encs) do
      set[enc] = true
      fresh[#fresh + 1] = { run = run, enc = enc }
    end
  end
  if not ns.Defaults.recapBossNotice then return end
  for _, f in ipairs(fresh) do
    local line = bossLine(f.run, f.enc)
    if line then ns.Print(line, "loot") end
  end
end

ns.LootLog.OnChange(onLogChange)

ns.Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  for _, run in ipairs(ns.LootLog.Runs()) do
    local set = announcedOf(run)
    for enc in pairs(run.finished or {}) do set[enc] = true end
  end
end)

-- Leaving the instance -----------------------------------------------------------------

local wasInside = false
local insideOf -- LootLog.Place() at the PLAYER_ENTERING_WORLD that found us inside

local function leaveLine(run)
  local n, k, m, me = #run.rolls, 0, 0, UnitGUID("player")
  for _, r in ipairs(run.rolls) do
    if toYou(r, me) then k = k + 1 end
    if type(r.marks) == "table" then
      for _, mark in pairs(r.marks) do
        if not (type(mark) == "table" and mark.asLooter) then m = m + 1 end -- an award's mark is no Need roll
      end
    end
  end
  local marked = ""
  if m > 0 then marked = L.marked:format(m, m == 1 and L.roll or L.rolls) end
  return L.left:format(tostring(run.instance), itemsText(n), k, marked, LootNotice.Link())
end

ns.Addon.On("PLAYER_ENTERING_WORLD", function()
  if type(IsInInstance) ~= "function" then return end
  local inside = IsInInstance() and true or false
  local left = wasInside and not inside
  local place = insideOf
  wasInside = inside
  insideOf = inside and ns.LootLog.Place() or nil
  if not left or not ns.Defaults.recapLeaveNotice then return end
  local runs = ns.LootLog.Runs()
  local run = runs[#runs]
  if run and run.instance == place and #run.rolls > 0 then ns.Print(leaveLine(run), "loot") end
end)
