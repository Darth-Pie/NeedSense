local _, ns = ...

-- Chat line formatting. Pure Lua: reads only ns (Defaults read at call time).
local Format = {}
ns.Format = Format

local PREFIX = "[NeedSense]"

local function round(g)
  return math.floor((g or 0) + 0.5)
end

-- nameOf (optional, see Verdict): gives the text that stands for a player,
-- from the entry's player table or from a name string in a suffix list. It
-- fails closed: when it gives nothing, the text is SOMEONE, never the name.
local SOMEONE = "a player"

local function hooked(nameOf, x)
  return nameOf(x) or SOMEONE
end

local function who(e, data, nameOf)
  local name
  if nameOf then name = hooked(nameOf, e.player) else name = e.player.name end
  local class = data.Classes[e.player.class]
  local cname = class and class.name or tostring(e.player.class)
  if e.buildStat then
    local stat = data.Stats[e.buildStat]
    local sname = stat and stat.name or e.buildStat
    return name .. " (" .. cname .. ", " .. sname:lower() .. " build)"
  end
  local spec = data.Specs[e.specId]
  local short = spec and spec.short or tostring(e.specId)
  -- P46: a spec NeedSense had to guess (role-unclear player) is marked "?"
  local mark = e.player.roleUnclear and "?" or ""
  return name .. " (" .. cname .. "-" .. short .. mark .. ")"
end

-- A list of names as one string, each through nameOf when given.
local function nameList(names, nameOf)
  if not nameOf then return table.concat(names, ", ") end
  local out = {}
  for i, n in ipairs(names) do out[i] = hooked(nameOf, n) end
  return table.concat(out, ", ")
end

local ELLIPSIS = "\226\128\166" -- an ellipsis

-- The longest prefix of `s` of at most n bytes that ends on a UTF-8
-- character boundary (the next byte is not a continuation byte).
local function prefixBytes(s, n)
  while n > 0 do
    local b = s:byte(n + 1)
    if not b or b < 128 or b >= 192 then break end
    n = n - 1
  end
  return s:sub(1, n)
end

-- R50 last step: cut a too-long line's tail at a character boundary and end
-- it with an ellipsis. It runs after step 3, so the line holds no link (the item
-- reference is the bare "[name]", plain text); the prefix and the item
-- reference stay whole whenever they fit.
local function cutTail(line, maxBytes)
  if #line <= maxBytes then return line end
  return prefixBytes(line, maxBytes - #ELLIPSIS) .. ELLIPSIS
end

-- Run 4: a worn item worth nothing to the spec (Gain's zeroCurrent) is not an
-- empty slot, though it counts as one.
local NO_USE = "over an item with no useful stats"

local function gainText(e)
  if e.zeroCurrent then return NO_USE end
  if e.emptySlot then return "fills an empty slot" end
  return "+" .. round(e.gainPct) .. "%"
end

local function entryText(e, data, nameOf)
  return who(e, data, nameOf) .. " " .. gainText(e)
end

local function uncheckedSuffix(unchecked, collapsed, nameOf)
  if not unchecked or #unchecked == 0 then return "" end
  if collapsed then
    return " (couldn't check: " .. #unchecked .. " players)"
  end
  return " (couldn't check: " .. nameList(unchecked, nameOf) .. ")"
end

-- Design 5.4: players dropped from the lists only because of stat fit.
local function poorFitSuffix(names, nameOf)
  if not names or #names == 0 then return "" end
  return " (poor stat fit: " .. nameList(names, nameOf) .. ")"
end

-- Build the lines for one set of choices.
-- o = { link, nClose, nSplit, collapsed, poorFit, noOver, noSuffixes }
local function build(v, data, o, nameOf)
  local lines = {}
  local link = o.link
  if v.outcome == "none" then
    if v.unscored then
      -- P42 amended 2026-12-09: only the stats were weighed, so no "greed away"; the suffix names the effect
      lines[1] = PREFIX .. " " .. link .. ": no clear upgrade by its stats"
    else
      lines[1] = PREFIX .. " " .. link .. ": no clear upgrade for anyone \226\128\148 greed away"
    end
  elseif v.outcome == "clear" then
    local e = v.bySpec[1]
    if not e then return nil end
    local tail
    if e.zeroCurrent and e.replacedName and not o.noOver then
      tail = who(e, data, nameOf) .. " over " .. e.replacedName .. " (no useful stats)"
    elseif e.emptySlot then
      tail = who(e, data, nameOf) .. " " .. gainText(e)
    else
      tail = who(e, data, nameOf) .. " +" .. round(e.gainPct) .. "%"
      if e.replacedName and not o.noOver then tail = tail .. " over " .. e.replacedName end
    end
    -- an em dash, as on the other lines: the game font has no right arrow (U+2192) and draws a box
    lines[1] = PREFIX .. " " .. link .. " \226\128\148 " .. tail
  elseif v.outcome == "close" then
    for i = 1, math.min(o.nClose, #v.bySpec) do
      local t = entryText(v.bySpec[i], data, nameOf)
      if i == 1 then
        lines[1] = PREFIX .. " " .. link .. " \226\128\148 close call: 1. " .. t
      else
        lines[i] = PREFIX .. " " .. i .. ". " .. t
      end
    end
    if #lines == 0 then return nil end
  elseif v.outcome == "split" then
    local parts = {}
    for i = 1, math.min(o.nSplit, #v.bySpec) do
      parts[i] = entryText(v.bySpec[i], data, nameOf)
    end
    -- R48: an empty by-spec side (a build-only upgrade) says so in words.
    local spec = #parts > 0 and table.concat(parts, " | ") or "no clear upgrade"
    lines[1] = PREFIX .. " " .. link .. " \226\128\148 by spec: " .. spec
    if v.byBuild and v.byBuild[1] then
      lines[2] = PREFIX .. " by build: " .. entryText(v.byBuild[1], data, nameOf)
    end
  else
    return nil
  end
  if o.noSuffixes then return lines end
  local last = #lines
  lines[last] = lines[last] .. uncheckedSuffix(v.unchecked, o.collapsed, nameOf)
  if v.unscored then lines[last] = lines[last] .. " (has an effect not scored)" end
  if o.poorFit then lines[last] = lines[last] .. poorFitSuffix(v.poorFit, nameOf) end
  return lines
end

local function fits(lines, maxBytes)
  for _, l in ipairs(lines) do
    if #l > maxBytes then return false end
  end
  return true
end

-- Verdict(v, data, nameOf) -> lines. nameOf is optional: when given, every
-- player name in the lines is nameOf(x) instead, where x is the entry's
-- player table or a name string from v.unchecked / v.poorFit (the Report
-- link's nameless advice, Report.Tokenize); where nameOf gives nothing, the
-- text is "a player" (never the name). The fitting below is decided on
-- the lines with the real names, so the hooked lines hold the same entries
-- and suffixes as the lines posted; they are not cut at the last step (a cut
-- could split what nameOf gave, and they are never posted). Without nameOf
-- the lines are exactly the posted ones.
function Format.Verdict(v, data, nameOf)
  local D = ns.Defaults
  if v.outcome == "none" and not D.announceNone then return {} end
  local maxBytes = D.maxLineBytes
  local o = {
    link = v.item.link or ("[" .. v.item.name .. "]"),
    nClose = math.min(3, D.maxLines), nSplit = 2, collapsed = false, poorFit = true,
  }
  local function chosen(lines)
    if nameOf then return build(v, data, o, nameOf) end
    return lines
  end
  local lines = build(v, data, o)
  if not lines then return {} end
  if fits(lines, maxBytes) then return chosen(lines) end

  -- 0. drop the poor stat fit note (design 5.4: the first thing to go)
  o.poorFit = false
  lines = build(v, data, o)
  if fits(lines, maxBytes) then return chosen(lines) end
  -- 1. drop trailing entries
  while o.nClose > 1 or o.nSplit > 1 do
    if v.outcome == "close" and o.nClose > 1 then
      o.nClose = o.nClose - 1
    elseif v.outcome == "split" and o.nSplit > 1 then
      o.nSplit = o.nSplit - 1
    else
      break
    end
    lines = build(v, data, o)
    if fits(lines, maxBytes) then return chosen(lines) end
  end
  -- 2. collapse the unchecked list
  o.collapsed = true
  lines = build(v, data, o)
  if fits(lines, maxBytes) then return chosen(lines) end
  -- 3. fall back to a bare item name (never cut inside a link)
  o.link = "[" .. v.item.name .. "]"
  lines = build(v, data, o)
  if fits(lines, maxBytes) then return chosen(lines) end
  -- R50 final fit check. 4. drop " over {replacedName}" from a clear line
  o.noOver = true
  lines = build(v, data, o)
  if fits(lines, maxBytes) then return chosen(lines) end
  -- 5. drop the remaining suffixes
  o.noSuffixes = true
  lines = build(v, data, o)
  if fits(lines, maxBytes) then return chosen(lines) end
  if nameOf then return chosen(lines) end
  -- 6. cut the plain-text tail of every line still too long
  for i, l in ipairs(lines) do lines[i] = cutTail(l, maxBytes) end
  return lines
end

function Format.LootSpecSet(name, specId, data)
  return PREFIX .. " " .. name .. " is rolling for " .. data.Specs[specId].name .. " this run."
end

-- HelpReply(info, class, data) -> lines: the whisper answering a member's !ns.
-- info = { specId =, source = "declared"|"user"|"talents", guessed = bool }.
local SOURCE_TEXT = {
  declared = "from your !ns", user = "set on the NeedSense window", talents = "from your talents",
}

function Format.HelpReply(info, class, data)
  local first
  if info.guessed or not info.specId or not data.Specs[info.specId] then
    first = PREFIX .. " No spec set, so NeedSense guesses yours from your class (marked ?)."
  else
    first = PREFIX .. " You're down as " .. data.Specs[info.specId].name
      .. " (" .. (SOURCE_TEXT[info.source] or SOURCE_TEXT.talents) .. ")."
  end
  local c = data.Classes[class]
  local words = ns.LootSpec.ClassWords(class, data)
  -- one line: run 3 showed this client delivers a multi-line whisper out of order
  return {
    first .. " Spec words for " .. (c and c.name or tostring(class)) .. ": " .. table.concat(words, ", ")
      .. ". Type !ns <word> in group chat to set it, or !ns auto to clear it.",
  }
end

-- AutoReply(info, data) -> lines: the whisper answering !ns auto, after the clear.
-- info as for HelpReply: when the talents settle the spec, it names it.
function Format.AutoReply(info, data)
  if info.guessed or not info.specId or not data.Specs[info.specId] then
    return { PREFIX .. " Cleared. NeedSense guesses your spec from your class now (marked ?)." }
  end
  return { PREFIX .. " Cleared. You're down as " .. data.Specs[info.specId].name
    .. " (" .. (SOURCE_TEXT[info.source] or SOURCE_TEXT.talents) .. ") now." }
end

-- Month names are fixed here: the client's date() follows the player's locale.
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- Where the stat weights come from: "Stat weights: Pawn Forever 1.4.0 (1 Dec 2026)". origin is
-- Data.WeightsOrigin ({ name, version, date = "YYYY-MM-DD" }); nil when it is missing or its date is malformed.
function Format.WeightsOrigin(origin)
  if type(origin) ~= "table" or type(origin.date) ~= "string" then return nil end
  local y, m, d = origin.date:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
  local month = m and MONTHS[tonumber(m)]
  if not month then return nil end
  return "Stat weights: " .. tostring(origin.name) .. " " .. tostring(origin.version)
    .. " (" .. tonumber(d) .. " " .. month .. " " .. y .. ")"
end

function Format.Intro()
  return PREFIX .. " Loot advice on. Rolling for a different spec than you're playing? Type !ns <spec> (e.g. !ns enh)"
end

-- The first-login notice, printed to the player only (Announce.FirstRunNotice): that NeedSense posts
-- under their name and how to stop it, or, with posting off (announcing false), how to turn it on.
function Format.FirstRun(announcing)
  if announcing then
    return "NeedSense posts loot advice in group chat (party and raid) under your name."
      .. " To stop it: right-click the minimap button, or type /ns announce off."
  end
  return "NeedSense is not posting in group chat."
    .. " To turn posting on: right-click the minimap button, or type /ns announce on."
end

local function pct(n)
  return ("%+d%%"):format(math.floor((n or 0) + 0.5))
end

-- The private warning line (no prefix: ns.Print adds it) for the entry RepStore.Entry
-- returns, or nil when there is nothing to say. A note wins; else the newest active
-- offense (offenses[1]) is worded and the rest are counted.
function Format.Warning(name, entry, now, dateFn)
  if type(entry) ~= "table" then return nil end
  if type(entry.note) == "string" and entry.note ~= "" then
    return name .. ": your note: \"" .. entry.note .. "\". /ns rep"
  end
  local latest = entry.offenses and entry.offenses[1]
  if not latest then return nil end
  local others = #entry.offenses - 1
  local item = latest.itemName
  local best = latest.best
  local lead, middle = "'s past rolls: ", nil
  if latest.asLooter then
    -- master-loot design 6.7: the master looter of a bad award
    lead = "'s past loot: "
    if best and best.zeroCurrent then
      middle = "as master looter, gave " .. item .. " away over someone's item with no useful stats"
    elseif best and best.emptySlot then
      middle = "as master looter, gave " .. item .. " away over someone's empty slot"
    else
      middle = "as master looter, gave " .. item .. " away over an upgrade of at least " .. pct(best and best.gainPct)
    end
  elseif latest.type == "TWO_SPECS" then
    middle = "Needed for two specs in one run"
  elseif latest.type == "NEED_ON_GREED" then
    middle = "Needed " .. item .. " when it was no upgrade for anyone"
  elseif best and best.zeroCurrent then
    middle = "Needed " .. item .. " over someone's item with no useful stats"
  elseif best and best.emptySlot then
    middle = "Needed " .. item .. " over someone's empty slot"
  else
    middle = "Needed " .. item .. " over an upgrade of at least " .. pct(best and best.gainPct)
  end
  local s = name .. lead .. middle .. " (" .. dateFn(latest.time) .. ")"
  if others == 1 then
    s = s .. " and 1 other"
  elseif others > 1 then
    s = s .. " and " .. others .. " others"
  end
  return s .. ". /ns rep"
end

-- The master looter's line for a bad award (asLooter; master-loot design 6.7).
local function looterMarkText(mark)
  local best = mark.best
  local other = best and best.name or "someone"
  local lead = "As master looter: "
  if best and best.zeroCurrent then
    return lead .. "gave it away over " .. other .. "'s item with no useful stats"
  elseif best and best.emptySlot then
    return lead .. "gave it away over " .. other .. "'s empty slot"
  end
  local gained = other .. " gained at least " .. pct(best and best.gainPct)
  if mark.why == "unusable" then
    return lead .. "gave it to a player who can't use it while " .. gained
  elseif mark.why == "armor" then
    return lead .. "gave lighter armor away while " .. other .. ", who wears it, gained at least "
      .. pct(best and best.gainPct)
  elseif mark.why == "fit" then
    return lead .. "gave a poor fit for the receiver's class while " .. gained
  elseif mark.rollerGain ~= nil then
    return lead .. "gave it to a player gaining at most " .. pct(mark.rollerGain) .. " while " .. gained
  end
  return lead .. "gave it away while " .. gained
end

-- The Loot page line for a mark { type, rollerGain, best, why, asLooter }.
function Format.MarkText(mark)
  local best = mark.best
  if mark.asLooter then return looterMarkText(mark) end
  if mark.type == "TWO_SPECS" then
    return "Needed for two specs in one run"
  elseif mark.type == "NEED_ON_GREED" then
    return "Needed when it was no upgrade for anyone"
  end
  local other = best and best.name or "someone"
  if best and best.zeroCurrent then
    return "Needed over " .. other .. "'s item with no useful stats"
  elseif best and best.emptySlot then
    return "Needed over " .. other .. "'s empty slot"
  end
  local gained = other .. " gained at least " .. pct(best and best.gainPct)
  if mark.why == "armor" then
    return "Needed lighter armor while " .. other .. ", who wears it, gained at least " .. pct(best and best.gainPct)
  elseif mark.why == "fit" then
    return "Needed a poor fit for their class while " .. gained
  elseif mark.rollerGain ~= nil then
    return "Needed at most " .. pct(mark.rollerGain) .. " while " .. gained
  end
  return "Needed while " .. gained
end
