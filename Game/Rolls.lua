local _, ns = ...

-- Group rolls: from START_LOOT_ROLL to a judged verdict in group chat.
--
-- Judge(link, players, callback): reads the item, runs Core on `players` and
--   calls callback(lines, verdict) (lines from Format.Verdict; may be empty when
--   there is nothing to say), or callback(nil, reason) with ItemReader's reason
--   ("badlink", "uncached") or "notgear" for an item that isn't equippable gear
--   (P35: its slot is nil, empty or an untranslated "INVTYPE_..." string:
--   recipes, quest items, mounts, tabards). No posting, no group state: /ns test
--   uses it too. Synchronous when the item is cached. Errors raised by Core or
--   Format are not caught here: the caller (or ItemReader, after an async read)
--   hands them to geterrorhandler().
--
-- On START_LOOT_ROLL(rollID, rollTimeMs, lootHandle), synchronously: a rollID
-- already seen is ignored (P36) until that roll's time is up (then its mark is
-- dropped), as is a roll with no item link. Every other roll, Bind-on-Pickup or
-- not (GetLootRollItemInfo's 5th return, kept as roll.bop), has the group
-- snapshotted at once (Players.Snapshot, Review Focus 3) and is queued with the
-- loot handle. Every roll is judged and its verdict goes to LootLog.Judged for
-- the loot recap. Its advice is posted to the group under the rules below,
-- Bind-on-Pickup or not, except that a Bind-on-Equip roll's "none" verdict is
-- never posted (owner decision 2026-12-07). Every rule stays in Core.
--
-- Queue (Review Focus 2, P34): one roll judged per frame (C_Timer.After(0)) in
-- rollID order. A roll whose item is still loading doesn't hold up later rolls:
-- it posts when its read completes, if that's within the roll's own time
-- (rollTimeMs from opening, P36). Non-empty lines go to Announce.Post with the
-- link as key and the roll's deadline (P49), unless the verdict lacks ground
-- (P42/P43): unscored on an item with no scored stat; "none" with anyone
-- unchecked; more unchecked than checked players. An item that never reads posts nothing (Review Focus 1). An
-- error judging one roll goes to geterrorhandler() and the queue goes on.
local Rolls = {}
ns.Rolls = Rolls

local queue = {}    -- { { rollID=, link=, players=, deadline=, bop=, handle= }, ... } sorted by rollID
local seen = {}     -- [rollID] = deadline: already taken (judged once) until its time is up
local frameArmed = false

local function report(err) geterrorhandler()(err) end

local function isGear(slot)
  return type(slot) == "string" and slot ~= "" and slot:sub(1, 8) ~= "INVTYPE_"
end

function Rolls.Judge(link, players, callback)
  ns.ItemReader.Read(link, function(item, reason)
    if not item then return callback(nil, reason) end
    if not isGear(item.slot) then return callback(nil, "notgear") end
    local verdict = ns.Rank.Evaluate(item, players, ns.Data)
    callback(ns.Format.Verdict(verdict, ns.Data), verdict)
  end)
end

-- P42/P43: whether a verdict has the ground to be said in group chat. Not when
-- it hinges on an effect NeedSense can't score on an item with no scored stat at
-- all, not "none" while anyone went unchecked, and not at all when the unchecked
-- outnumber the checked (snapshot size - unchecked). An unscored "none" on an item
-- with scored stats is posted (P42 amended 2026-12-09, owner): Format words it as
-- a reading of the stats alone, with no "greed away".
local function worthPosting(verdict, nPlayers)
  local unchecked = #verdict.unchecked
  local none = verdict.outcome == "none"
  if verdict.unscored and next(verdict.item.stats or {}) == nil then return false end
  if none and unchecked > 0 then return false end
  return unchecked <= nPlayers - unchecked
end
Rolls.IsGear = isGear -- Game/MasterLoot.lua reads both (master-loot design 6.2, 6.3)
Rolls.WorthPosting = worthPosting

local function judge(roll)
  Rolls.Judge(roll.link, roll.players, function(lines, verdict)
    -- the loot recap keeps a verdict for every roll (a failure here must not
    -- keep a Bind-on-Pickup verdict from being posted)
    if type(verdict) == "table" and ns.LootLog then
      local ok, err = pcall(ns.LootLog.Judged, roll.handle, verdict, roll.players)
      if not ok then report(err) end
    end
    if not lines or #lines == 0 then return end
    -- Owner decision 2026-12-07: every drop's advice goes to the group, except a Bind-on-Equip
    -- roll's "no clear upgrade" (trash greens nobody gains from stay quiet).
    if not roll.bop and verdict.outcome == "none" then return end
    if not worthPosting(verdict, #roll.players) then return end
    if GetTime() > roll.deadline then return end -- the roll is over
    ns.Announce.Post(lines, roll.link, roll.deadline) -- a backup can't post after the roll (P49)
  end)
end

local armFrame

local function step()
  frameArmed = false
  local roll = table.remove(queue, 1)
  if not roll then return end
  if #queue > 0 then armFrame() end -- before judging: an error can't stall the queue
  local ok, err = pcall(judge, roll)
  if not ok then report(err) end
end

armFrame = function()
  if frameArmed then return end
  frameArmed = true
  C_Timer.After(0, step)
end

local function enqueue(roll)
  local i = #queue + 1
  while i > 1 and queue[i - 1].rollID > roll.rollID do i = i - 1 end
  table.insert(queue, i, roll)
  armFrame()
end

-- Drops the seen marks of rolls whose time is up, so the table can't grow for a
-- whole session and a reused rollID is a new roll.
local function expireSeen(now)
  for id, deadline in pairs(seen) do
    if now > deadline then seen[id] = nil end
  end
end

ns.Addon.On("START_LOOT_ROLL", function(rollID, rollTimeMs, lootHandle)
  if rollID == nil then return end
  local now = GetTime()
  expireSeen(now)
  if seen[rollID] then return end
  local ms = tonumber(rollTimeMs)
  local deadline = ms and now + ms / 1000 or math.huge -- no time given: no limit
  seen[rollID] = deadline
  local bindOnPickUp = select(5, GetLootRollItemInfo(rollID)) and true or false
  local link = GetLootRollItemLink(rollID)
  if not link then return end
  local players = ns.Players.Snapshot()
  enqueue({ rollID = rollID, link = link, players = players, deadline = deadline,
    bop = bindOnPickUp, handle = lootHandle })
end)
