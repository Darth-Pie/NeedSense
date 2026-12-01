local _, ns = ...

-- The /ns slash commands and the !ns group-chat declaration.
--
-- /ns                      toggles the hub window (ns.Hub.Toggle, when it exists), else help.
-- /ns help                 lists the commands. Unknown subcommands print it too.
-- /ns test <item link>     judges the item for the group (or just the player) and prints
--                          the lines locally, then each tooltip line it couldn't score as
--                          "NeedSense: not scored: <line>". Never posts (P37).
-- /ns set <name> <spec>    declares what a group member is rolling for. The spec alias is
--                          the last word, the name is everything before it: the full name
--                          first, then a unique first name (case-insensitive).
-- !ns <spec>               typed in party/raid/instance chat by a group member: honoured only
--                          when the sender GUID (event arg 12) is in the roster and the
--                          alias is valid for the sender's own class. Rejected ones are
--                          ignored silently (Review Focus 4).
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
  help = {
    "NeedSense commands:",
    "  /ns - open the NeedSense window",
    "  /ns test <item link> - see what NeedSense would say about an item (shown only to you)",
    "  /ns set <name> <spec> - set the spec a group member is rolling for",
    "  /ns help - show this list",
    "Group members can type !ns <spec> in group chat to say which spec they are rolling for.",
  },
  usageTest = "Usage: /ns test <shift-click an item>",
  usageSet = "Usage: /ns set <name> <spec>",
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
  for _, line in ipairs(L.help) do print(line) end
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
  if not posted and source == "user" then print(line) end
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
  if link == "" then print(L.usageTest) return end
  local ok, err = pcall(function()
    ns.Rolls.Judge(link, ns.Players.Snapshot(), function(lines, verdict)
      if not lines then
        print(verdict == "notgear" and L.notGear or L.unreadable) -- verdict is the reason
        return
      end
      for _, line in ipairs(lines) do print(line) end
      -- the tooltip lines NeedSense couldn't score (in-game checks 13 and 22)
      local item = type(verdict) == "table" and verdict.item
      for _, line in ipairs(item and item.unreadLines or {}) do print(L.notScored:format(line)) end
    end)
  end)
  if not ok then
    print(L.judgeError)
    report(err)
  end
end

local function cmdSet(rest)
  local name, alias = trim(rest):match("^(.-)%s+(%S+)$")
  if not name or name == "" then print(L.usageSet) return end
  local member = findMember(name)
  if not member then print(L.noMember:format(name)) return end
  local specId = member.class and ns.LootSpec.FromAlias(member.class, alias, ns.Data)
  if not specId then print(L.notSpec:format(alias, classLabel(member.class))) return end
  Commands.SetLootSpec(member.guid, specId, "user")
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
  else printHelp() end
end

SLASH_NEEDSENSE1 = "/ns"
SLASH_NEEDSENSE2 = "/needsense"
SlashCmdList["NEEDSENSE"] = onSlash

local function onGroupChat(text, ...)
  local alias = ns.LootSpec.ParseChat(text)
  if not alias then return end
  local guid = select(11, ...)
  if not guid then return end
  local member = ns.Roster.Members()[guid]
  if not member or not member.class then return end
  local specId = ns.LootSpec.FromAlias(member.class, alias, ns.Data)
  if not specId then return end
  Commands.SetLootSpec(guid, specId, "declared")
end

for _, event in ipairs(CHAT_EVENTS) do
  ns.Addon.On(event, onGroupChat) -- a client may not know every chat event (P47: no raise)
end
