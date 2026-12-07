local addonName, ns = ...

-- The loot log (design 6.3, 6.5, 6.6): every group roll NeedSense sees, per
-- instance run, saved as
--   NeedSenseDB.loot = { runs = { run, ... }, members = { guid, ... }, past = { copy, ... } }
--   run    = { instance, startedAt, bosses = { [encounterID] = name },
--              finished = { [encounterID] = true }, rolls = { record, ... } }
--            (runs oldest first, rolls in opening order)
--   record = { handle, itemLink, bop, encounterID, openedAt, choices = { [guid] =
--              { name, class, choice = "need"|"greed"|"pass"|nil, roll } },
--              winner = guid|nil, done, gains, said, marks, shared }
--   A master-loot award (master-loot design 6.4) is a record too, with
--   master = true, looter = the master looter's GUID (nil when it could not be
--   resolved), winner = the recipient, choices = { [recipient] = { name, class } },
--   done from the start and no encounterID; a mark on it is the looter's and
--   carries asLooter = true. The recipient is never marked.
-- startedAt and openedAt are time() (wall clock, they outlive a reload).
-- gains: LootMarks.Gains' rows for the roll's snapshot. marks: [guid] = { type,
-- rollerGain, best, why } (ruling 7), copied from the offense the every-spec
-- judge found on that player's Need, set only when the roll settles (see
-- "Judging and settling" below); display only (design 4), never posted or
-- shared. Marks saved without `type` (the shape before the reputation tracker)
-- are dropped at load (ruling 10). said: NeedSense's
-- advice for the roll as plain text (the verdict's lines joined with " / ",
-- no "[NeedSense] " prefix, no marks), for the Loot page's "NeedSense said";
-- nil when the verdict had nothing to say.
--
-- The key. A record is keyed by lootHandle, kept as a NUMBER: START_LOOT_ROLL
-- and LOOT_HISTORY_UPDATE_DROP give numbers, LootChat.Parse a string ("100").
-- Every reader and writer goes through keyOf. Handle 0 ("Everyone passed on:")
-- keys nothing: that line finds the newest run's open record by item id.
-- An award's key is negative: NeedSenseDB.loot.nextAward holds the last one
-- used (nil or anything but a negative integer reads as 0), and the next is one
-- below it, skipping a key the runs or `forgotten` hold.
-- Items are compared by item id (chat links are colour-wrapped and differ from
-- the roll API's), never by link string.
--
-- Inputs that write the log (design 6.3's list):
--   START_LOOT_ROLL, LOOT_HISTORY_UPDATE_DROP, CHAT_MSG_LOOT: the first creates
--     the record, the rest fill it; each fills only what is still missing (a
--     repeated event keeps the earlier data, Review Focus 2). A "won" line that
--     sets the winner also marks the record done (final review 2: out of loot
--     range LOOT_ROLLS_COMPLETE never comes). Under master loot
--     (MasterLoot.State().master, read per event) only START_LOOT_ROLL creates:
--     a history drop or a roll line fills a record that exists and creates none
--     (master-loot design 6.5).
--   CHAT_MSG_LOOT's receive line ("X receives loot: <item>.", design 6.4), taken
--     before any handle lookup. Under master loot, in a group, once the item is
--     read and MasterLoot.Counts it, the line creates one award record (above)
--     with gains, said, saidNameless, read and gearAt from
--     MasterLoot.Present(Players.Snapshot()). When the looter is known and is not
--     the recipient, EverySpec.JudgeAward judges it for MasterLoot.Near of those
--     players (final review I5): a bad award marks the looter
--     and calls RepTracker.Recorded under the looter, won = true, asLooter =
--     true. Not an award: the line a roll's winner line announced (same item and
--     player within mlReceivedSec, used up on arrival whatever the method; every
--     won line parsed counts, before the load check, whether or not this client
--     holds the roll's record: final review I2), a line for the same item and
--     player less than mlRepeatSec after the last one taken (an award's or a
--     roll's: the same line printed again, final review I3), and
--     the player's own line while their loot window is open unless they are the
--     master looter. A failure judging or recording is reported and the record
--     stays. MasterLoot.NoteAdvised(itemID) hears of each award.
--   LootLog.Judged (the judge callback), LOOT_ROLLS_COMPLETE, ENCOUNTER_END
--     (guarded, P47): update a record or run that exists, never create one.
--   The settle (winner line or settle timer, below): sets marks on a record
--     that exists, and calls RepTracker.Recorded, the reputation recorder.
--   LootLog.Merge (Game/LootShare.lua, Task 11): adds shared records whose key
--     isn't present (the handle anywhere, or for a boss roll encounterID + item
--     ID + winner in the target run), stored done; settle() skips shared records.
--   Clear, GROUP_LEFT, a roster rebuild with IsInGroup() false, and the load
--     check: remove every run. The load check, after ADDON_LOADED, waits until
--     it is conclusive: it keeps the runs once a saved member other than the
--     player is in the roster; it clears them in a group whose every unit has a
--     GUID and none is a saved member, or when IsInGroup() is still false
--     LOAD_GRACE_SEC after the first PLAYER_ENTERING_WORLD. Until it decides,
--     nothing is cleared, members is not rewritten and the writers do nothing.
--   recapMaxRuns / recapMaxRolls: trim the oldest.
--
-- The nameless copy (report-link design 2): `past` holds a copy of each run that
-- left the log for any reason but Clear (GROUP_LEFT, a rebuild out of a group,
-- the load check clearing, the recapMaxRuns trim), so a roll can be reported
-- after the group breaks up. A copy is Report.NamelessRun(run) (allow-listed
-- fields, players as numbers; the run gets a token first if it has none) plus
-- copiedAt = time(), and nothing else; newest last. A run with no rolls is not
-- copied, and a copy that fails is reported while the runs still go. Exactly
-- once: GROUP_LEFT and the rebuild for one leave both clear, and the second
-- finds no runs. Pruned at load and on each add: the newest reportPastRuns,
-- and of those the ones copied less than reportPastDays days ago; an entry
-- that isn't a copy is dropped. Clear empties it and copies nothing; the load
-- check keeping the runs never touches it.
--
-- Review Focus 1: a record is created only while in a group and never for a
-- handle removed by Clear, leaving or a cap; every other writer looks its
-- record up by handle in the current runs and does nothing when it's absent.
-- So a judge callback, chat line, LOOT_ROLLS_COMPLETE or settle timer that
-- runs after the log was emptied writes nothing, to the log or to reputation.
--
-- Judging and settling (reputation tracker design 6.2). Memory only, never
-- saved: pending[k][guid] (an offense waiting for the roll to settle, with the
-- roller's name and class from the snapshot), fed[k][guid] (that Need was
-- judged), settled[k] ("won" from a winner line, "lost" from the timer), and
-- rule 2's state per run (EverySpec.NewRun, weak-keyed by the run table, so a
-- new run, or the same run after a /reload, starts fresh). A /reload before a
-- roll settles loses its pending offenses (ruling 3).
--   Judge: once a player's Need choice and judged[k] both exist, on a record
--     that isn't shared, the Need is judged once: EverySpec.EvaluateRoll on the
--     run's state, the snapshot, ns.Data, { time = now, instance = run name },
--     and judged[k].cache, so the every-spec readings are made once per roll.
--     An offense goes to pending. Judged judges the Need choices already there
--     before it frees judged[k] on a done record.
--   Settle: a winner line sets settled[k] (if not set yet). markDone starts a
--     recapSettleSec timer: if the record is still present, not removed, and
--     has no winner then, settled[k] = "lost". Once a pending offense and
--     settled[k] both exist, whichever came first, it is recorded once: won =
--     (winner == the roller), record.marks[guid] set from it, then
--     RepTracker.Recorded (the reputation recorder, an input LootLog calls: it
--     alone decides whether NeedSenseDB.reputation is written; the mark is set
--     either way). A winner line after that changes nothing recorded (ruling 4).
--   Never judged: shared records, records without judged[k] (no snapshot), and
--     verdicts that are not tables.
--   forget (Clear, leaving, caps) and clearRuns drop pending, fed and settled.
--
-- Runs (design 6.5). A new record goes to the newest run when the place is the
-- same (GetInstanceInfo()'s name inside an instance, else GetRealZoneText()),
-- else to a new run. An encounter is "finished" once every record tied to it is
-- done, no record of the run is still open without an encounter, and nothing
-- was created, tied or completed in the run for recapSettleSec. A drop for a
-- finished encounter that ties a new record means the dungeon was reset: the
-- record moves to a new run of the same name.
--
-- Runs() -> the saved runs (read-only for callers; {} before ADDON_LOADED).
-- Place() -> the name a roll opening now would file its run under.
-- Ready() -> true once the load check has decided (the writers and Merge act).
-- Clear(): removes every run and every past copy. Clears() -> how many times
--   Clear() ran since load (LootShare drops a request that a Clear has overtaken).
-- Past() -> the nameless copies, newest last (read-only for callers; {} when none).
-- OnChange(fn): fn() after every write to the runs, each under pcall.
-- Judged(handle, verdict, players): see below. Merge(runName, records) -> n added.
local LootLog = {}
ns.LootLog = LootLog

local L = {
  unknownPlace = "Unknown",
}

local GLOBALS = {
  "LOOT_ROLL_NEED", "LOOT_ROLL_NEED_SELF", "LOOT_ROLL_GREED", "LOOT_ROLL_GREED_SELF",
  "LOOT_ROLL_PASSED", "LOOT_ROLL_PASSED_SELF", "LOOT_ROLL_ROLLED_NEED", "LOOT_ROLL_ROLLED_GREED",
  "LOOT_ROLL_WON", "LOOT_ROLL_YOU_WON", "LOOT_ROLL_ALL_PASSED",
  "LOOT_ITEM", "LOOT_ITEM_SELF", -- the receive lines (master-loot design 6.4)
}

-- what a parsed line's kind sets as the choice
local CHOICE = { need = "need", greed = "greed", pass = "pass", rollNeed = "need", rollGreed = "greed" }

local LOAD_GRACE_SEC = 10 -- after the first PLAYER_ENTERING_WORLD: still no group means solo

local loaded = false   -- ADDON_LOADED seen: NeedSenseDB.loot is ours
local checked = false  -- the load check decided (see loadDecision); the writers wait for it
local graceArmed = false -- the solo grace timer is running or ran
local listeners = {}
local judged = {}      -- [handle] = { verdict, players, cache }: memory only, never saved
local forgotten = {}   -- [handle] = true: removed by Clear, leaving or a cap
local bossNames = {}   -- [encounterID] = name, from ENCOUNTER_END
local settleStamp = setmetatable({}, { __mode = "k" }) -- [run] = latest settle timer
-- Judging and settling (see the header): memory only, never saved.
local pending = {}     -- [handle] = { [guid] = { offense, name, class } }
local fed = {}         -- [handle] = { [guid] = true }: that Need was judged
local settled = {}     -- [handle] = "won" | "lost"
local runState = setmetatable({}, { __mode = "k" }) -- [run] = EverySpec.NewRun()
local received = {}    -- ["itemID:guid"] = time() a roll's winner line named that player: memory only
local patterns

local function report(err) geterrorhandler()(err) end

local function store()
  if not loaded or type(NeedSenseDB) ~= "table" then return nil end
  local loot = NeedSenseDB.loot
  if type(loot) ~= "table" or type(loot.runs) ~= "table" then return nil end
  return loot
end

local function ready() return checked and store() ~= nil end

local function keyOf(handle)
  local n = tonumber(handle)
  if n and n ~= 0 then return n end
end

local function itemIdOf(link)
  if not ns.Addon.Readable(link) then return nil end
  return tonumber(link:match("item:(%d+)"))
end

local function now()
  if type(time) == "function" then return time() end
end

local function text(v)
  if ns.Addon.Readable(v) and v ~= "" then return v end
end

local function placeName()
  local inside = true
  if type(IsInInstance) == "function" then inside = IsInInstance() and true or false end
  if inside and type(GetInstanceInfo) == "function" then
    local name = text((GetInstanceInfo()))
    if name then return name end
  end
  if type(GetRealZoneText) == "function" then
    local zone = text(GetRealZoneText())
    if zone then return zone end
  end
  return L.unknownPlace
end

local function changed()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then report(err) end
  end
end

local function chatPatterns()
  if not patterns then
    local strings = {}
    for _, name in ipairs(GLOBALS) do strings[name] = _G[name] end
    patterns = ns.LootChat.Patterns(strings)
  end
  return patterns
end

-- record, run for a key, newest first; nil when the current runs lack it.
local function find(k)
  local runs = store().runs
  for i = #runs, 1, -1 do
    local rolls = runs[i].rolls
    for j = #rolls, 1, -1 do
      if keyOf(rolls[j].handle) == k then return rolls[j], runs[i] end
    end
  end
end

local function present(run)
  local loot = store()
  if not loot then return false end
  for _, r in ipairs(loot.runs) do
    if r == run then return true end
  end
  return false
end

local function cap(key)
  local n = math.floor(tonumber(ns.Defaults[key]) or 1)
  if n < 1 then n = 1 end
  return n
end

local function forget(record)
  local k = keyOf(record.handle)
  if k then
    forgotten[k] = true
    judged[k] = nil
    pending[k], fed[k], settled[k] = nil, nil, nil
  end
end

-- The nameless copy (see the header) ------------------------------------------------

local DAY_SEC = 86400

-- Keeps the newest reportPastRuns copies, and of those the ones copied less than
-- reportPastDays days ago; drops entries that aren't copies.
local function prunePast(loot)
  local copies = {}
  for _, c in ipairs(loot.past) do
    if type(c) == "table" and type(c.copiedAt) == "number" then copies[#copies + 1] = c end
  end
  local keep = math.floor(tonumber(ns.Defaults.reportPastRuns) or 0)
  local maxAge = (tonumber(ns.Defaults.reportPastDays) or 0) * DAY_SEC
  local t = now()
  local kept = {}
  for i = math.max(1, #copies - keep + 1), #copies do
    if not t or t - copies[i].copiedAt < maxAge then kept[#kept + 1] = copies[i] end
  end
  loot.past = kept
end

-- Appends a nameless copy of each run of `list` (oldest first) that has rolls,
-- then prunes. A copy that fails is reported and skipped.
local function copyRuns(loot, list)
  if type(loot.past) ~= "table" then loot.past = {} end
  local added = false
  for _, run in ipairs(list) do
    if #run.rolls > 0 then
      LootLog.Token(run) -- a run saved before tokens existed gets one now
      local ok, c = pcall(ns.Report.NamelessRun, run)
      if ok then
        c.copiedAt = now()
        loot.past[#loot.past + 1] = c
        added = true
      else
        report(c)
      end
    end
  end
  if added then prunePast(loot) end
end

local function trimRuns()
  local loot = store()
  local runs, removed = loot.runs, {}
  while #runs > cap("recapMaxRuns") do
    local run = table.remove(runs, 1)
    for _, r in ipairs(run.rolls) do forget(r) end
    removed[#removed + 1] = run
  end
  copyRuns(loot, removed)
end

local function trimRolls(run)
  while #run.rolls > cap("recapMaxRolls") do forget(table.remove(run.rolls, 1)) end
end

-- A run's token: 8 characters [0-9a-z] that name the run in a report.
local TOKEN_CHARS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function newToken()
  local out = {}
  for i = 1, 8 do
    local at = math.random(#TOKEN_CHARS)
    out[i] = TOKEN_CHARS:sub(at, at)
  end
  return table.concat(out)
end

-- The run's token; a run saved before tokens existed gets one the first time
-- it is asked for, and keeps it.
function LootLog.Token(run)
  if type(run.token) ~= "string" or not run.token:match("^[0-9a-z]+$") then run.token = newToken() end
  return run.token
end

local function newRun(name)
  local run = { instance = name, startedAt = now(), bosses = {}, finished = {}, rolls = {}, token = newToken() }
  local runs = store().runs
  runs[#runs + 1] = run
  trimRuns()
  return run
end

-- Marks each encounter of `run` whose records are all done, unless a record
-- not yet tied to an encounter is still open (it may be that boss's).
-- Shared records (Task 11) are stored done, so they never hold an encounter
-- back, and an encounter known only from them finishes too: its boss dropping
-- again is then seen as a reset. LootNotice prints nothing for such an encounter.
local function settle(run)
  local allDone = {}
  for _, r in ipairs(run.rolls) do
    local enc = r.encounterID
    if r.shared and enc == nil then -- done; says nothing about any boss
    elseif enc == nil then
      if not r.done then return end
    elseif enc ~= 0 then
      if allDone[enc] == nil then allDone[enc] = true end
      if not r.done then allDone[enc] = false end
    end
  end
  local any = false
  for enc, done in pairs(allDone) do
    if done and not run.finished[enc] then
      run.finished[enc] = true
      any = true
    end
  end
  if any then changed() end
end

-- Something was created, tied or completed in `run`: check it again once it has
-- been quiet for recapSettleSec. Only the latest timer per run counts, and it
-- does nothing once the run is gone (cleared, trimmed).
local function bump(run)
  local stamp = (settleStamp[run] or 0) + 1
  settleStamp[run] = stamp
  local sec = tonumber(ns.Defaults.recapSettleSec) or 0
  if sec < 0 then sec = 0 end
  C_Timer.After(sec, function()
    if settleStamp[run] ~= stamp or not checked or not present(run) then return end
    settle(run)
  end)
end

local function create(k)
  local name = placeName()
  local runs = store().runs
  local run = runs[#runs]
  if not run or run.instance ~= name then run = newRun(name) end
  local record = { handle = k, openedAt = now(), choices = {}, done = false, shared = false }
  run.rolls[#run.rolls + 1] = record
  trimRolls(run)
  bump(run)
  return record, run
end

-- record, run, created: the record for `k`, created when the current runs lack
-- it, the player is in a group and the handle wasn't removed.
local function obtain(k)
  local record, run = find(k)
  if record then return record, run, false end
  if forgotten[k] or not IsInGroup() then return nil end
  record, run = create(k)
  return record, run, true
end

-- Ties a record to its encounter (once). A finished encounter dropping again
-- is a reset: the record moves to a new run of the same name.
local function tie(record, run, enc)
  if enc ~= 0 and run.finished[enc] then
    for i, r in ipairs(run.rolls) do
      if r == record then
        table.remove(run.rolls, i)
        break
      end
    end
    local runs = store().runs
    local dest = runs[#runs]
    if dest == run or dest == nil or dest.instance ~= run.instance or dest.finished[enc] then
      dest = newRun(run.instance)
    end
    dest.rolls[#dest.rolls + 1] = record
    trimRolls(dest)
    run = dest
  end
  record.encounterID = enc
  if enc ~= 0 and bossNames[enc] and run.bosses[enc] == nil then run.bosses[enc] = bossNames[enc] end
  bump(run)
end

local function choiceEntry(record, guid, name, class)
  local c = record.choices[guid]
  if not c then
    c = {}
    record.choices[guid] = c
  end
  if c.name == nil then c.name = name end
  if c.class == nil then c.class = class end
  return c
end

-- guid, name, class of the player a parsed line is about: the player for the
-- self forms, else arg 12's GUID, else the roster member with the line's name.
local function actorOf(p, guid)
  local members = ns.Roster.Members()
  local g
  if p.self then
    g = UnitGUID("player")
  elseif text(guid) then
    g = guid
  elseif text(p.name) then
    for mg, m in pairs(members) do
      if m.name == p.name then
        g = mg
        break
      end
    end
  end
  if not text(g) then return nil end
  local m = members[g]
  local name = (m and m.name) or (not p.self and text(p.name)) or nil
  return g, name, m and m.class
end

local function snapshotOf(players, guid)
  for _, p in ipairs(players) do
    if p.guid == guid then return p end
  end
end

-- Judges `guid`'s Need on the record keyed `k` once, when the snapshot exists
-- (see "Judging and settling"); an offense waits in pending.
local function judgeNeed(record, run, k, guid)
  local j = judged[k]
  if not j or record.shared then return end
  fed[k] = fed[k] or {}
  if fed[k][guid] then return end
  fed[k][guid] = true
  local state = runState[run]
  if not state then
    state = ns.EverySpec.NewRun()
    runState[run] = state
  end
  local offense = ns.EverySpec.EvaluateRoll(state, j.verdict.item, j.players, guid, ns.Data,
    { time = now(), instance = run.instance }, j.cache)
  if offense then
    local p = snapshotOf(j.players, guid)
    pending[k] = pending[k] or {}
    pending[k][guid] = { offense = offense, name = p and p.name, class = p and p.class }
  end
end

local function copyBest(best)
  if type(best) ~= "table" then return nil end
  local c = {}
  for field, v in pairs(best) do c[field] = v end
  return c
end

-- Records each pending offense of the record keyed `k` once the roll has
-- settled: won when the winner is the roller; the mark is set, then the
-- recorder decides whether to store it. true when something was settled.
local function settleNeeds(record, k)
  local list = pending[k]
  if not list or not settled[k] then return false end
  pending[k] = nil
  for guid, p in pairs(list) do
    local o = p.offense
    o.won = record.winner == guid
    record.marks = record.marks or {}
    record.marks[guid] = { type = o.type, rollerGain = o.rollerGain, best = copyBest(o.best), why = o.why }
    local ok, err = pcall(ns.RepTracker.Recorded, guid, p.name, p.class, o)
    if not ok then report(err) end
  end
  return true
end

-- A Need choice: judge it, and record it at once if the roll has settled.
local function needChosen(record, run, k, guid)
  judgeNeed(record, run, k, guid)
  settleNeeds(record, k)
end

-- The roll is done: unless a winner line settles it first, the roll settles as
-- lost recapSettleSec later, if its record is still present and has no winner.
local function armSettle(k)
  local sec = tonumber(ns.Defaults.recapSettleSec) or 0
  if sec < 0 then sec = 0 end
  C_Timer.After(sec, function()
    if forgotten[k] or settled[k] or not ready() then return end
    local record = find(k)
    if not record or record.winner ~= nil then return end
    settled[k] = "lost"
    if settleNeeds(record, k) then changed() end
  end)
end

local function markDone(record, run)
  record.done = true
  local k = keyOf(record.handle)
  if k then
    judged[k] = nil -- no choice can follow
    armSettle(k)
  end
  bump(run)
end

-- "Everyone passed on: <item>" (handle 0): the newest run's open record for
-- that item, preferring one whose every choice so far is a pass.
local function allPassed(item)
  local id = itemIdOf(item)
  local runs = store().runs
  local run = runs[#runs]
  if not id or not run then return end
  local pick
  for _, r in ipairs(run.rolls) do
    if not r.done and itemIdOf(r.itemLink) == id then
      pick = pick or r
      local allPass = next(r.choices) ~= nil
      for _, c in pairs(r.choices) do
        if c.choice ~= "pass" then
          allPass = false
          break
        end
      end
      if allPass then
        pick = r
        break
      end
    end
  end
  if not pick then return end
  markDone(pick, run)
  changed()
end

-- Removes every run; with `copy`, each goes to the nameless copy first. true
-- when there were runs to remove.
local function clearRuns(copy)
  judged, pending, fed, settled = {}, {}, {}, {}
  local loot = store()
  if not loot or #loot.runs == 0 then return false end
  local runs = loot.runs
  if copy then copyRuns(loot, runs) end
  for i = #runs, 1, -1 do
    for _, r in ipairs(runs[i].rolls) do forget(r) end
    runs[i] = nil
  end
  return true
end

local function memberList()
  local list = {}
  for guid in pairs(ns.Roster.Members()) do list[#list + 1] = guid end
  table.sort(list)
  return list
end

-- Public -------------------------------------------------------------------------

function LootLog.Runs()
  local loot = store()
  return loot and loot.runs or {}
end

function LootLog.Place() return placeName() end

-- true once the saved data is loaded and the load check has decided: until then
-- every writer, Merge included, does nothing.
function LootLog.Ready() return ready() end

function LootLog.OnChange(fn) listeners[#listeners + 1] = fn end

local clears = 0 -- Clear() calls since load

function LootLog.Clear()
  clears = clears + 1
  local any = clearRuns(false)
  local loot = store()
  if loot and type(loot.past) == "table" and #loot.past > 0 then
    loot.past = {}
    any = true
  end
  if any then changed() end
end

function LootLog.Past()
  local loot = store()
  return loot and type(loot.past) == "table" and loot.past or {}
end

function LootLog.Clears() return clears end

-- The judge callback (design 6.2): verdict is Rank.Evaluate's table for the
-- snapshot `players` taken when the roll opened, or a reason string ("notgear",
-- "uncached"), which writes nothing. Sets gains once and judges the Need of
-- every player whose choice is already Need (recorded at once if the roll has
-- settled; see "Judging and settling"); the verdict and snapshot stay in memory
-- by handle until the roll is done, so a later Need choice is judged then.
-- Also sets `said` once (the first verdict wins, like gains): NeedSense's advice
-- as plain text, Format.Verdict's lines joined with " / ", each without its
-- leading "[NeedSense] ", no marks; left unset when there is nothing to say.
-- `saidNameless` is the same lines with each player's name replaced by a token
-- (Report.Tokenize); `said` is never searched for names. The report link's
-- captures (saidNameless, read, gearAt, each set once) come after the Needs are
-- judged and are each guarded on their own: one that throws is reported and
-- left unset, and the marks, the other captures and changed() still happen.
local function saidOf(verdict, nameOf)
  local parts = {}
  for _, line in ipairs(ns.Format.Verdict(verdict, ns.Data, nameOf)) do
    parts[#parts + 1] = (tostring(line):gsub("^%[NeedSense%] ", ""))
  end
  if #parts == 0 then return nil end
  return table.concat(parts, " / ")
end

-- The item as the reader saw it: what a report needs to say how much of it was understood.
local function readOf(item)
  local stats = {}
  for k, v in pairs(item.stats or {}) do stats[k] = v end
  return { slot = item.slot, stats = stats, unread = #(item.unreadLines or {}),
    unscored = item.unscoredEffect == true }
end

-- Appends each snapshot player's gear to run.gear[guid] when it differs from that
-- player's last entry, and returns { [guid] = index of the entry this roll saw }.
local function keepGear(run, players)
  run.gear = run.gear or {}
  local at = {}
  for _, p in ipairs(players) do
    if type(p) == "table" and type(p.guid) == "string" then
      local entry = { code = ns.Report.GearCode(p.equipped), totals = ns.Report.Totals(p.equipped),
        inspected = p.inspected == true, stale = p.gearStale == true, level = p.level }
      local list = run.gear[p.guid]
      if not list then
        list = {}
        run.gear[p.guid] = list
      end
      local last = list[#list]
      if not last or last.code ~= entry.code or last.totals ~= entry.totals
        or last.inspected ~= entry.inspected or last.stale ~= entry.stale or last.level ~= entry.level then
        list[#list + 1] = entry
      end
      at[p.guid] = #list
    end
  end
  return at
end

-- record[key] = fn(...) unless it is set already. A throw is reported and leaves it unset: the report captures are
-- extra, so one that fails never keeps the roll's marks, another capture or changed() from happening.
local function capture(record, key, fn, ...)
  if record[key] ~= nil then return end
  local ok, value = pcall(fn, ...)
  if ok then record[key] = value else report(value) end
end

local function saidNamelessOf(verdict, players)
  return saidOf(verdict, ns.Report.Tokenize(players))
end

function LootLog.Judged(handle, verdict, players)
  if not ready() then return end
  local k = keyOf(handle)
  local record, run
  if k then record, run = find(k) end
  if not record or record.shared then return end
  if type(verdict) ~= "table" or type(verdict.item) ~= "table" then return end
  if not judged[k] then judged[k] = { verdict = verdict, players = players or {}, cache = {} } end
  local j = judged[k]
  if record.gains == nil then record.gains = ns.LootMarks.Gains(j.verdict.item, j.players, ns.Data) end
  if record.said == nil then record.said = saidOf(j.verdict) end
  for guid, c in pairs(record.choices) do
    if c.choice == "need" then needChosen(record, run, k, guid) end
  end
  -- the report link's captures (final review F5: after the marks, each guarded on its own)
  capture(record, "saidNameless", saidNamelessOf, j.verdict, j.players)
  capture(record, "read", readOf, j.verdict.item)
  capture(record, "gearAt", keepGear, run, j.players)
  if record.done then judged[k] = nil end
  changed()
end

-- Master-loot awards (master-loot design 6.4; see the header) --------------------------------------

-- true when the receive line of item `id` for `guid` is the one a roll's winner line announced less than
-- mlReceivedSec ago; that entry is used up, and older ones go.
local function rollsOwnLine(id, guid)
  local t = now()
  if not t then return false end
  local window = tonumber(ns.Defaults.mlReceivedSec) or 0
  for key, at in pairs(received) do
    if t - at > window then received[key] = nil end
  end
  if not id or not guid then return false end
  local key = id .. ":" .. guid
  local at = received[key]
  received[key] = nil
  return at ~= nil
end

local taken = {} -- ["itemID:guid"] = time() of the last receive line taken (an award's or a roll's): memory only

-- true when the last receive line taken for `key` came less than mlRepeatSec ago: the same line printed again
-- (final review I3). take(key) notes one taken now, and drops the notes older than the window.
local function repeated(key)
  local at, t = taken[key], now()
  return at ~= nil and t ~= nil and t - at < (tonumber(ns.Defaults.mlRepeatSec) or 0)
end

local function take(key)
  local t = now()
  if not t then return end
  local window = tonumber(ns.Defaults.mlRepeatSec) or 0
  for k, at in pairs(taken) do
    if t - at >= window then taken[k] = nil end
  end
  taken[key] = t
end

-- A parsed won line (`p`, arg 12 `guid`): its receive line is the roll's, not an award, whether or not this client
-- holds a record of the roll (final review I2: no roll window, a /reload or Clear since, or master loot by now).
local function noteWon(p, guid)
  local g = actorOf(p, guid)
  local id = itemIdOf(text(p.item))
  local t = now()
  if g and id and t then received[id .. ":" .. g] = t end
end

-- The next award key: one below loot.nextAward (read as 0 unless a negative integer), skipping a key the
-- runs or forgotten hold; saved back as the last key used.
local function awardKey(loot)
  local n = tonumber(loot.nextAward)
  if not n or n ~= math.floor(n) or n > 0 or n < -2 ^ 31 then n = 0 end
  repeat n = n - 1 until not find(n) and not forgotten[n]
  loot.nextAward = n
  return n
end

-- Judges the award `record` (its winner the recipient): a bad award marks the master looter (asLooter) and
-- goes to the reputation recorder under the looter, won = true. The recipient is never marked or recorded.
local function judgeAward(record, run, item, players, looter)
  local offense = ns.EverySpec.JudgeAward(item, players, record.winner, ns.Data,
    { time = now(), instance = run.instance }, {})
  if not offense then return end
  offense.won, offense.asLooter = true, true
  record.marks = record.marks or {}
  record.marks[looter] = { type = offense.type, rollerGain = offense.rollerGain, best = copyBest(offense.best),
    why = offense.why, asLooter = true }
  local p = snapshotOf(players, looter) or ns.Roster.Members()[looter]
  local ok, err = pcall(ns.RepTracker.Recorded, looter, p and p.name, p and p.class, offense)
  if not ok then report(err) end
end

-- The read item of an award line: a done record of the award when it counts (see the header).
local function recordAward(state, link, guid, name, class, item)
  if not ready() or not IsInGroup() or not ns.MasterLoot.Counts(item, state) then return end
  local record, run = create(awardKey(store()))
  record.master, record.looter = true, state.looter
  record.itemLink, record.bop = link, item.bop == true
  record.winner, record.done = guid, true
  choiceEntry(record, guid, name, class)
  local players = ns.MasterLoot.Present(ns.Players.Snapshot())
  local ok, verdict = pcall(ns.Rank.Evaluate, item, players, ns.Data)
  if not ok then report(verdict) end
  capture(record, "gains", ns.LootMarks.Gains, item, players, ns.Data)
  if ok then
    capture(record, "said", saidOf, verdict)
    capture(record, "saidNameless", saidNamelessOf, verdict, players)
  end
  if state.looter and state.looter ~= guid then
    local judgedOk, err = pcall(judgeAward, record, run, item, ns.MasterLoot.Near(players), state.looter)
    if not judgedOk then report(err) end
  end
  capture(record, "read", readOf, item)
  capture(record, "gearAt", keepGear, run, players)
  local noted, err = pcall(ns.MasterLoot.NoteAdvised, itemIdOf(link))
  if not noted then report(err) end
  changed()
end

-- A receive line (`p` parsed, `guid` its arg 12): the loot method is read now, on the line's arrival.
local function onReceive(p, guid)
  if not IsInGroup() then return end
  local g, name, class = actorOf(p, guid)
  local link = text(p.item)
  if not g or not link then return end
  local id = itemIdOf(link)
  local key = id and (id .. ":" .. g)
  if key and repeated(key) then return end
  if rollsOwnLine(id, g) then
    if key then take(key) end
    return
  end
  local state = ns.MasterLoot.State()
  if not state.master then return end
  if p.self and ns.MasterLoot.LootWindowOpen() and state.looter ~= g then return end -- the player's own looting
  if key then take(key) end
  ns.ItemReader.Read(link, function(item)
    if item then recordAward(state, link, g, name, class, item) end
  end)
end

local function copyChoices(choices)
  local out = {}
  if type(choices) ~= "table" then return out end
  for guid, c in pairs(choices) do
    if type(guid) == "string" and type(c) == "table" then
      local name = text(c.name) and ns.LootChat.Clean(c.name, ns.LootChat.NAME_BYTES) or nil
      out[guid] = { name = name, class = c.class, choice = CHOICE[c.choice], roll = tonumber(c.roll) }
    end
  end
  return out
end

-- The merge key's fallback (design 6.7): a record of `run` with the same
-- encounterID, item ID and winner GUID is the same roll seen under another
-- handle. Boss rolls only (encounterID > 0): two trash rolls of one item won by
-- one player are two rolls, matched by handle alone. Needs an item ID and a
-- winner: two rolls of one item that everyone passed are two rolls too.
local function sameRoll(run, enc, itemId, winner)
  if not run or not itemId or not winner or not enc or enc <= 0 then return false end
  for _, r in ipairs(run.rolls) do
    if r.encounterID == enc and r.winner == winner and itemIdOf(r.itemLink) == itemId then return true end
  end
  return false
end

-- Puts `record` after the last roll opened no later than it (final review 11): walking
-- back from the end, it passes every roll whose openedAt is a later number. The rolls
-- already there keep their order; a tie goes after them.
local function insertByTime(rolls, record)
  local pos = #rolls + 1
  while pos > 1 do
    local at = tonumber(rolls[pos - 1].openedAt)
    if not at or at <= record.openedAt then break end
    pos = pos - 1
  end
  table.insert(rolls, pos, record)
end

-- Shared records (design 6.7, Task 11): adds each record whose handle the log
-- doesn't hold (or removed) and is positive (a negative one is an award's key,
-- never shared: master-loot design 6.4), and that the fallback key doesn't match in the
-- target run, to the newest run named runName (a new run when none is), placed
-- among its rolls by openedAt (insertByTime; none given: now, so the end), as
-- shared = true and done = true (no event will complete it here), without
-- gains or marks. Only in a group. Boss and chooser names are stored through
-- LootChat.Clean (no "|", no control characters, capped; final review 5).
function LootLog.Merge(runName, records)
  if not ready() or not IsInGroup() or not text(runName) or type(records) ~= "table" then return 0 end
  local runs = store().runs
  local run
  for i = #runs, 1, -1 do
    if runs[i].instance == runName then
      run = runs[i]
      break
    end
  end
  local added = 0
  for _, r in ipairs(records) do
    local k = type(r) == "table" and keyOf(r.handle)
    local enc = k and tonumber(r.encounterID)
    local link, winner = k and text(r.itemLink), k and text(r.winner)
    if k and k > 0 and not forgotten[k] and not find(k) and not sameRoll(run, enc, itemIdOf(link), winner) then
      run = run or newRun(runName)
      local at = tonumber(r.openedAt) or now()
      insertByTime(run.rolls, {
        handle = k, itemLink = link, bop = r.bop, encounterID = enc,
        openedAt = at, choices = copyChoices(r.choices),
        winner = winner, done = true, shared = true,
      })
      local boss = text(r.bossName) and text(ns.LootChat.Clean(r.bossName, ns.LootChat.BOSS_BYTES))
      if enc and enc ~= 0 and boss and run.bosses[enc] == nil then run.bosses[enc] = boss end
      added = added + 1
    end
  end
  if added > 0 then
    trimRolls(run)
    bump(run)
    changed()
  end
  return added
end

-- Item links. A shared record whose item the client hadn't loaded holds "item:<id>"
-- (LootShare); asking the client for it loads it, and GET_ITEM_INFO_RECEIVED then
-- swaps in the real link (saved, so the page shows the name).
local function bareId(link)
  return type(link) == "string" and ns.Addon.Readable(link) and tonumber(link:match("^item:(%d+)$")) or nil
end

-- The client's link for item `id`, or nil while it isn't loaded (asking starts the load).
local function clientLink(id)
  local get = type(C_Item) == "table" and C_Item.GetItemInfo or nil
  if type(get) ~= "function" then get = GetItemInfo end
  if type(get) ~= "function" then return nil end
  local ok, _, link = pcall(get, id)
  if ok and type(link) == "string" and link ~= "" and ns.Addon.Readable(link) then return link end
end

ns.Addon.On("GET_ITEM_INFO_RECEIVED", function(itemID)
  local id = tonumber(itemID)
  if not id or not ready() then return end
  local link, any = nil, false
  for _, run in ipairs(store().runs) do
    for _, r in ipairs(run.rolls) do
      if bareId(r.itemLink) == id then
        link = link or clientLink(id)
        if not link then return end
        r.itemLink = link
        any = true
      end
    end
  end
  if any then changed() end
end)

-- Events ------------------------------------------------------------------------------

-- Ruling 10: a saved mark without `type` (the shape before the reputation
-- tracker) is dropped; marks left empty go too.
local function dropOldMarks(r)
  if r.marks == nil then return end
  if type(r.marks) == "table" then
    for guid, m in pairs(r.marks) do
      if type(m) ~= "table" or type(m.type) ~= "string" then r.marks[guid] = nil end
    end
    if next(r.marks) ~= nil then return end
  end
  r.marks = nil
end

ns.Addon.On("ADDON_LOADED", function(name)
  if name ~= addonName then return end
  if type(NeedSenseDB) ~= "table" then NeedSenseDB = {} end
  local loot = NeedSenseDB.loot
  if type(loot) ~= "table" then
    loot = {}
    NeedSenseDB.loot = loot
  end
  if type(loot.runs) ~= "table" then loot.runs = {} end
  if type(loot.members) ~= "table" then loot.members = {} end
  for i = #loot.runs, 1, -1 do
    local run = loot.runs[i]
    if type(run) ~= "table" or type(run.rolls) ~= "table" then
      table.remove(loot.runs, i)
    else
      if type(run.bosses) ~= "table" then run.bosses = {} end
      if type(run.finished) ~= "table" then run.finished = {} end
      for j = #run.rolls, 1, -1 do
        local r = run.rolls[j]
        if type(r) ~= "table" or not keyOf(r.handle) then
          table.remove(run.rolls, j)
        else
          if type(r.choices) ~= "table" then r.choices = {} end
          dropOldMarks(r)
          local id = bareId(r.itemLink)
          if id then clientLink(id) end -- starts loading it: GET_ITEM_INFO_RECEIVED upgrades it
        end
      end
    end
  end
  if type(loot.past) ~= "table" then loot.past = {} end
  prunePast(loot)
  loaded, checked, graceArmed = true, false, false
end)

-- The load check (design 6.6). Right after login the client may not know the
-- group yet (IsInGroup() false, or party units without a GUID, which Roster
-- skips), so the check stays undecided, clearing nothing and saving nothing,
-- until it is conclusive. true: keep (a saved member other than the player is
-- in the roster); false: clear (in a group whose roster is complete, every unit
-- with a GUID, and none of them a saved member; or nothing saved to keep);
-- nil: undecided. Still out of a group LOAD_GRACE_SEC after the first
-- PLAYER_ENTERING_WORLD means solo: clear.
local function loadDecision(loot)
  if #loot.runs == 0 then return false end
  local me, roster = UnitGUID("player"), ns.Roster.Members()
  for _, guid in ipairs(loot.members) do
    if guid ~= me and roster[guid] then return true end
  end
  if not IsInGroup() then return nil end
  local count = 0
  for _ in pairs(roster) do count = count + 1 end
  if count >= GetNumGroupMembers() then return false end
  return nil
end

local function finishCheck(keep)
  checked = true
  local loot = store()
  if keep then
    local newest = loot.runs[#loot.runs]
    if newest then bump(newest) end -- a finish pending at the reload
  elseif clearRuns(true) then
    changed()
  end
end

-- Every rebuild: the load check until it decides; afterwards a rebuild out of a
-- group removes every run. members follows the roster once the check has
-- decided ({} out of a group).
ns.Roster.OnChange(function()
  local loot = store()
  if not loot then return end
  local inGroup = IsInGroup() and true or false
  if not checked then
    local keep = loadDecision(loot)
    if keep == nil then return end
    finishCheck(keep)
  elseif not inGroup and clearRuns(true) then
    changed()
  end
  loot.members = inGroup and memberList() or {}
end)

ns.Addon.On("PLAYER_ENTERING_WORLD", function()
  if not loaded or checked or graceArmed then return end
  graceArmed = true
  C_Timer.After(LOAD_GRACE_SEC, function()
    local loot = store()
    if checked or not loot or IsInGroup() then return end
    finishCheck(false)
    loot.members = {}
  end)
end)

-- GROUP_LEFT may not exist on Forever (P47); a rebuild out of a group covers it.
ns.Addon.On("GROUP_LEFT", function()
  if ready() and clearRuns(true) then changed() end
end)

ns.Addon.On("START_LOOT_ROLL", function(rollID, _, lootHandle)
  if not ready() then return end
  local k = keyOf(lootHandle)
  if not k then return end
  local record, _, created = obtain(k)
  if not record then return end
  local wrote = created
  if record.itemLink == nil then
    record.itemLink = text(GetLootRollItemLink(rollID))
    wrote = wrote or record.itemLink ~= nil
  end
  if record.bop == nil then
    local bop = select(5, GetLootRollItemInfo(rollID))
    if bop ~= nil then
      record.bop = bop and true or false
      wrote = true
    end
  end
  if wrote then changed() end
end)

ns.Addon.On("LOOT_HISTORY_UPDATE_DROP", function(encounterID, lootHandle)
  if not ready() then return end
  local k = keyOf(lootHandle)
  if not k then return end
  local record, run, created
  if ns.MasterLoot.State().master then record, run = find(k) else record, run, created = obtain(k) end
  if not record then return end
  local enc = tonumber(encounterID)
  local tied = record.encounterID == nil and enc ~= nil
  if tied then tie(record, run, enc) end
  if created or tied then changed() end
end)

ns.Addon.On("CHAT_MSG_LOOT", function(line, _, _, _, _, _, _, _, _, _, _, guid)
  if not ns.Addon.Readable(line) then return end
  local p = ns.LootChat.Parse(line, chatPatterns())
  if not p then return end
  if p.kind == "won" then noteWon(p, guid) end -- before the load check and any record
  if not ready() then return end
  if p.kind == "receive" then return onReceive(p, guid) end -- before any handle: one on it is ignored
  if p.kind == "allPassed" then return allPassed(p.item) end
  local k = keyOf(p.handle)
  if not k then return end
  local record, run
  if ns.MasterLoot.State().master then record, run = find(k) else record, run = obtain(k) end
  if not record then return end
  if record.itemLink == nil then record.itemLink = text(p.item) end
  local g, name, class = actorOf(p, guid)
  if g then
    local c = choiceEntry(record, g, name, class)
    if p.kind == "won" then
      if record.winner == nil then
        record.winner = g
        -- a winner ends the roll: out of loot range LOOT_ROLLS_COMPLETE never comes (final review 2)
        if not record.done then markDone(record, run) end
      end
      if not settled[k] then settled[k] = "won" end -- the winner is known: the roll has settled
      settleNeeds(record, k)
    else
      local choice = CHOICE[p.kind]
      if p.kind == "need" or p.kind == "greed" or p.kind == "pass" or c.choice == nil then c.choice = choice end
      if p.roll and c.roll == nil then c.roll = p.roll end
      if c.choice == "need" then needChosen(record, run, k, g) end
    end
  end
  changed()
end)

ns.Addon.On("LOOT_ROLLS_COMPLETE", function(lootHandle)
  if not ready() then return end
  local k = keyOf(lootHandle)
  if not k then return end
  local record, run = find(k)
  if not record or record.done then return end
  markDone(record, run)
  changed()
end)

-- ENCOUNTER_END (P47: the client may reject it): the boss name for drops tied
-- to that encounter later, and for the runs already holding its rolls.
ns.Addon.On("ENCOUNTER_END", function(encounterID, encounterName)
  local enc = tonumber(encounterID)
  local name = text(encounterName)
  if not enc or enc == 0 or not name then return end
  bossNames[enc] = name
  if not ready() then return end
  local any = false
  for _, run in ipairs(store().runs) do
    if run.bosses[enc] == nil then
      for _, r in ipairs(run.rolls) do
        if r.encounterID == enc then
          run.bosses[enc] = name
          any = true
          break
        end
      end
    end
  end
  if any then changed() end
end)
