local _, ns = ...

-- The /ns slash commands and the !ns group-chat declaration.
--
-- /ns                      toggles the hub window (ns.Hub.Toggle, when it exists), else help.
-- /ns help                 lists the commands. Unknown subcommands print it too.
-- /ns minimap              shows or hides the minimap button (ns.Minimap.Toggle, which saves it).
-- /ns loot                 opens the hub's Loot page (the loot recap), ns.Hub.Show("Loot"); help lists it.
-- /ns report               opens the report box for any problem, ns.ReportBox.OpenProblem() (UI/ReportBox.lua,
--                          loaded after this file, so looked up when typed); help lists it.
-- /ns announce [on|off]    turns posting in group chat on or off through ns.Settings.Set("announce", ...),
--                          the same writer as the minimap menu's row, then prints the state. With no
--                          word it only prints the state; any other word prints the usage and writes nothing.
-- /ns rep [on|off|clear]   /ns rep opens the Reputation page, ns.Hub.Show("reputation") (the hub matches
--                          the key without case; until the page exists it just shows the hub). on / off
--                          write the "reputation" setting through ns.Settings.Set and print the state.
--                          clear asks first: ns.RepTracker.ConfirmClear opens the popup and deletes only on
--                          "Delete everything". Any other word prints the usage and writes nothing.
-- Every local print goes through ns.Print (icon + NeedSense prefix), except the !ns help lines and reply()'s.
-- /ns test <item link>     judges the item for the group (or just the player) and prints
--                          the lines locally, then each tooltip line it couldn't score as
--                          "NeedSense: not scored: <line>". Never posts (P37).
-- /ns set <name> <spec>    declares what a group member is rolling for. The spec alias is
--                          the last word, the name is everything before it: the full name
--                          first, then a unique first name (case-insensitive).
-- !ns <spec>               typed in party/raid/instance chat by a group member: honoured only
--                          when the sender GUID (event arg 12) is in the roster and the
--                          alias is valid for the sender's own class. A word that isn't
--                          one of their class's gets the help whisper below.
-- !ns, !ns help, !ns ?     the sender gets a whisper: the spec NeedSense has them down as
--                          (and why), their class's spec words, and how to change it.
-- !ns auto                 clears the sender's declaration and whispers that it did.
--                          Whispers go to event arg 2, from the announcer only (never
--                          with announcing off), at most one per member and kind per
--                          Defaults.helpReplySec; the player's own request prints
--                          locally when this client is the announcer.
-- A declaration that changes nothing posts and prints nothing. A successful one posts the
-- LootSpecSet line with key nil (announcer only, P10), at most once per player per
-- Defaults.announceSeenSec (P48: the declaration is always recorded); /ns set prints it
-- locally when nothing was posted (P37).
--
-- SetLootSpec(guid, specId, source) -> bool (P39): the one declare path, used by /ns set,
--   !ns and the hub's Group page. source is "user" (this player chose it: /ns set, the
--   dropdown) or "declared" (the member's own !ns). Returns false, doing nothing, for a
--   GUID not in the roster or a spec already declared for it. Otherwise it declares,
--   posts the LootSpecSet line (key nil; skipped when a line for this GUID went out in
--   the last announceSeenSec, P48), prints it locally for a "user" change that
--   Post didn't send, redraws the hub (ns.Hub.Refresh, when it exists) and returns true.
local Commands = {}
ns.Commands = Commands

local L = {
  -- { text, icon key }: printed through ns.Print
  help = {
    { "NeedSense commands (/ns or /needsense):", "info" },
    { "  /ns - open the NeedSense window", "die" },
    { "  /ns test <item link> - see what NeedSense would say about an item (shown only to you)", "test" },
    { "  /ns set <name> <spec> - set the spec a group member is rolling for", "group" },
    { "  /ns announce on (or off) - post advice in group chat under your name, or stop posting", "post" },
    { "  /ns minimap - show or hide the minimap button", "hide" },
    { "  /ns loot - open the loot recap", "loot" },
    { "  /ns rep - the players NeedSense remembers (on, off, clear)", "loot" },
    { "  /ns report - report a problem or a wrong grading", "info" },
    { "  /ns help - show this list", "info" },
  },
  -- plain group-chat advice, printed as it is
  helpBang = {
    "Group members can type !ns <spec> in group chat to say which spec they are rolling for,",
    "!ns to be whispered what NeedSense has them down as, or !ns auto to clear it.",
  },
  usageTest = "Usage: /ns test <shift-click an item>",
  usageSet = "Usage: /ns set <name> <spec>",
  usageAnnounce = "Usage: /ns announce on, or /ns announce off",
  announceOn = "Posting advice in group chat is on. To stop it: /ns announce off",
  announceOff = "Posting advice in group chat is off. To turn it on: /ns announce on",
  usageRep = "Usage: /ns rep, /ns rep on, /ns rep off, or /ns rep clear",
  repOn = "Tracking Need rolls is on. To stop it: /ns rep off",
  repOff = "Tracking Need rolls is off. To turn it on: /ns rep on",
  judgeError = "NeedSense: couldn't judge that item",
  notGear = "NeedSense: that isn't equippable gear",
  unreadable = "NeedSense: couldn't read that item",
  noMember = "NeedSense: no group member named %s",
  notSpec = "NeedSense: %s isn't a %s spec",
  notScored = "NeedSense: not scored: %s",
}

local CHAT_EVENTS = {
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
}

local function report(err) geterrorhandler()(err) end

local function printHelp()
  for _, entry in ipairs(L.help) do ns.Print(entry[1], entry[2]) end
  for _, line in ipairs(L.helpBang) do print(line) end
  local origin = ns.Format.WeightsOrigin(ns.Data.WeightsOrigin)
  if origin then ns.Print(origin, "info") end
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- The member a typed name means: full name, else a unique first name.
local function findMember(name)
  name = name:lower()
  local full, first = {}, {}
  for _, m in pairs(ns.Roster.Members()) do
    local lower = m.name:lower()
    if lower == name then full[#full + 1] = m end
    if lower:match("^(%S+)") == name then first[#first + 1] = m end
  end
  if #full == 1 then return full[1] end
  if #full == 0 and #first == 1 then return first[1] end
  return nil
end

local postedAt = {} -- [guid] = GetTime() of the last LootSpecSet line that went out (P48)

function Commands.SetLootSpec(guid, specId, source)
  local member = ns.Roster.Members()[guid]
  if not member or ns.Roster.Declaration(guid) == specId then return false end
  ns.Roster.Declare(guid, specId, source)
  local line = ns.Format.LootSpecSet(member.name, specId, ns.Data)
  local now, last = GetTime(), postedAt[guid]
  local posted = false
  if last == nil or now - last >= ns.Defaults.announceSeenSec then
    posted = ns.Announce.Post({ line }, nil)
    if posted then postedAt[guid] = now end
  end
  if not posted and source == "user" then ns.Print(line, "group") end
  if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
  return true
end

local function classLabel(class)
  local c = ns.Data.Classes[class]
  return c and c.name or tostring(class)
end

local function cmdTest(rest)
  local link = rest:match("|c%x+|Hitem.-|h.-|h|r") or rest:match("|Hitem.-|h.-|h")
  if not link then link = trim(rest) end
  if link == "" then ns.Print(L.usageTest, "test") return end
  local ok, err = pcall(function()
    ns.Rolls.Judge(link, ns.Players.Snapshot(), function(lines, verdict)
      if not lines then
        ns.Print(verdict == "notgear" and L.notGear or L.unreadable, "test") -- verdict is the reason
        return
      end
      for _, line in ipairs(lines) do ns.Print(line, "test") end
      -- the tooltip lines NeedSense couldn't score (in-game checks 13 and 22)
      local item = type(verdict) == "table" and verdict.item
      for _, line in ipairs(item and item.unreadLines or {}) do ns.Print(L.notScored:format(line), "test") end
    end)
  end)
  if not ok then
    ns.Print(L.judgeError, "test")
    report(err)
  end
end

local function cmdSet(rest)
  local name, alias = trim(rest):match("^(.-)%s+(%S+)$")
  if not name or name == "" then ns.Print(L.usageSet, "group") return end
  local member = findMember(name)
  if not member then ns.Print(L.noMember:format(name), "group") return end
  local specId = member.class and ns.LootSpec.FromAlias(member.class, alias, ns.Data)
  if not specId then ns.Print(L.notSpec:format(alias, classLabel(member.class)), "group") return end
  Commands.SetLootSpec(member.guid, specId, "user")
end

local function cmdAnnounce(rest)
  local word = trim(rest):lower()
  if word == "on" or word == "off" then
    ns.Settings.Set("announce", word == "on")
  elseif word ~= "" then
    ns.Print(L.usageAnnounce, "post")
    return
  end
  ns.Print(ns.Settings.Get("announce") and L.announceOn or L.announceOff, "post")
end

local function cmdRep(rest)
  local word = trim(rest):lower()
  if word == "" then
    if ns.Hub and ns.Hub.Show then ns.Hub.Show("reputation") end
  elseif word == "on" or word == "off" then
    ns.Settings.Set("reputation", word == "on")
    ns.Print(ns.Settings.Get("reputation") and L.repOn or L.repOff, "loot")
  elseif word == "clear" then
    ns.RepTracker.ConfirmClear()
  else
    ns.Print(L.usageRep, "loot")
  end
end

local function onSlash(msg)
  msg = trim(msg or "")
  local cmd, rest = msg:match("^(%S+)%s*(.*)$")
  if not cmd then
    if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() else printHelp() end
    return
  end
  cmd = cmd:lower()
  if cmd == "test" then cmdTest(rest)
  elseif cmd == "set" then cmdSet(rest)
  elseif cmd == "announce" then cmdAnnounce(rest)
  elseif cmd == "minimap" and ns.Minimap then ns.Minimap.Toggle()
  elseif cmd == "loot" and ns.Hub then ns.Hub.Show("Loot")
  elseif cmd == "rep" then cmdRep(rest)
  elseif cmd == "report" and ns.ReportBox then ns.ReportBox.OpenProblem()
  else printHelp() end
end

SLASH_NEEDSENSE1 = "/ns"
SLASH_NEEDSENSE2 = "/needsense"
SlashCmdList["NEEDSENSE"] = onSlash

local repliedAt = {} -- [guid .. " " .. kind] = GetTime() of the last !ns whisper of that kind

-- The answer to a member's !ns ("help") or !ns auto ("auto"), from the announcer
-- only. The player's own request prints locally when this client is the
-- announcer (another announcer whispers it to them instead). Anyone else's is
-- whispered to the sender (event arg 2), at most once per member and kind per
-- Defaults.helpReplySec, and not at all with announcing off: such a client is
-- left out of the others' election (P31) and may wrongly count itself announcer.
local function reply(guid, sender, kind, lines)
  if not ns.Announce.IsAnnouncer() then return end
  if guid == UnitGUID("player") then
    for _, line in ipairs(lines) do ns.Print(line) end
    return
  end
  if not ns.Defaults.announce or not ns.Addon.Readable(sender) then return end
  local key, now = guid .. " " .. kind, GetTime()
  local last = repliedAt[key]
  if last ~= nil and now - last < ns.Defaults.helpReplySec then return end
  if ns.Announce.Whisper(lines, sender) then repliedAt[key] = now end
end

-- What NeedSense has the member down as, in Format.HelpReply's info shape.
local function specInfo(guid)
  local p = ns.Players.Build(guid)
  if not p then return { guessed = true } end
  return { specId = p.lootSpec, source = p.lootSpecSource, guessed = p.roleUnclear or not p.lootSpec }
end

local function onGroupChat(text, sender, ...)
  if not ns.Addon.Readable(text) then return end -- locked during a boss fight (run 2)
  local kind, word = ns.LootSpec.ChatRequest(text)
  if not kind then return end
  local guid = select(10, ...) -- event arg 12
  if not ns.Addon.Readable(guid) then return end
  local member = ns.Roster.Members()[guid]
  if not member or not member.class then return end
  if kind == "spec" then
    local specId = ns.LootSpec.FromAlias(member.class, word, ns.Data)
    if specId then
      Commands.SetLootSpec(guid, specId, "declared")
      return
    end
    kind = "help" -- not a word for their class: show them the words
  end
  if kind == "auto" then
    if ns.Roster.Declaration(guid) ~= nil then
      ns.Roster.Clear(guid)
      postedAt[guid] = nil -- a new declaration is announced again (P48 window restarts)
      if ns.Hub and ns.Hub.Refresh then ns.Hub.Refresh() end
    end
    reply(guid, sender, "auto", ns.Format.AutoReply(specInfo(guid), ns.Data))
  else
    reply(guid, sender, "help", ns.Format.HelpReply(specInfo(guid), member.class, ns.Data))
  end
end

for _, event in ipairs(CHAT_EVENTS) do
  ns.Addon.On(event, onGroupChat) -- a client may not know every chat event (P47: no raise)
end
