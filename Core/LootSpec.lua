local _, ns = ...

local LootSpec = {}
ns.LootSpec = LootSpec

-- Sorted ids of the class's specs matching `pred(spec)` (nil pred = all).
local function classSpecs(class, data, pred)
  local out = {}
  for id, s in pairs(data.Specs) do
    if s.class == class and (not pred or pred(s)) then out[#out + 1] = id end
  end
  table.sort(out)
  return out
end

-- Dedupe and sort a list of spec ids.
local function normalize(list)
  local seen, out = {}, {}
  for _, id in ipairs(list) do
    if not seen[id] then seen[id] = true; out[#out + 1] = id end
  end
  table.sort(out)
  return out
end

local function append(dst, src)
  for _, id in ipairs(src) do dst[#dst + 1] = id end
end

local function byRole(class, role, data)
  return classSpecs(class, data, function(s) return s.role == role end)
end

local function treeSpecs(class, tree, data)
  return classSpecs(class, data, function(s) return s.tree == tree end)
end

-- Role-based fallback when talents give no usable signal.
local function roleFallback(class, role, data)
  local c = role and byRole(class, role, data) or {}
  if #c == 0 then c = classSpecs(class, data) end
  return nil, true, normalize(c)
end

-- Returns specId|nil, roleUnclear, candidates. See design 5.3.
function LootSpec.Default(class, treePoints, assignedRole, data)
  local best, bestTrees = 0, {}
  if treePoints then
    for t = 1, 3 do
      local p = treePoints[t] or 0
      if p > best then best, bestTrees = p, { t }
      elseif p == best and p > 0 then bestTrees[#bestTrees + 1] = t end
    end
  end
  if best <= 0 then return roleFallback(class, assignedRole, data) end

  if #bestTrees > 1 then
    local c = {}
    for _, t in ipairs(bestTrees) do append(c, treeSpecs(class, t, data)) end
    c = normalize(c)
    if #c == 0 then return roleFallback(class, assignedRole, data) end
    return nil, true, c
  end

  local tree = treeSpecs(class, bestTrees[1], data)
  if #tree == 0 then return roleFallback(class, assignedRole, data) end

  if #tree == 1 then
    local only = tree[1]
    if assignedRole == nil or data.Specs[only].role == assignedRole then
      return only, false, { only }
    end
  else
    if assignedRole ~= nil then
      local match = {}
      for _, id in ipairs(tree) do
        if data.Specs[id].role == assignedRole then match[#match + 1] = id end
      end
      if #match == 1 then return match[1], false, { match[1] } end
    end
    if assignedRole == nil then return nil, true, normalize(tree) end
  end

  -- Talents disagree with the assigned role (or role is ambiguous in tree).
  local c = {}
  append(c, tree)
  append(c, byRole(class, assignedRole, data))
  return nil, true, normalize(c)
end

local function hasSpecID(spec, specID)
  for _, v in ipairs(spec.specIds or {}) do
    if v == specID then return true end
  end
  return false
end

-- Maps Forever's specialization ID to a spec of `class`. Returns
-- specId|nil, roleUnclear, candidates (sorted). A shared ID (bear and cat
-- both report Feral) is settled by assignedRole when exactly one match has it.
function LootSpec.FromSpecID(class, specID, assignedRole, data)
  local matches = {}
  if specID and specID ~= 0 then
    matches = classSpecs(class, data, function(s) return hasSpecID(s, specID) end)
  end
  if #matches == 1 then return matches[1], false, { matches[1] } end
  if #matches > 1 then
    local byAssigned = {}
    for _, id in ipairs(matches) do
      if assignedRole ~= nil and data.Specs[id].role == assignedRole then
        byAssigned[#byAssigned + 1] = id
      end
    end
    if #byAssigned == 1 then return byAssigned[1], false, { byAssigned[1] } end
    return nil, true, matches
  end
  return roleFallback(class, assignedRole, data)
end

-- P41: maps what the client says a specialization ID means
-- (GetSpecializationInfoByID's name and role) to a spec of `class`. apiRole and
-- assignedRole are "TANK", "HEALER", "DPS" or nil. Returns specId|nil,
-- roleUnclear, candidates (sorted by spec id).
--   Name matches: class specs whose name equals apiName (case-insensitive) or
--   starts with apiName .. " (" ("Feral" matches "Feral (Cat)" and "Feral (Bear)").
--   One name match: that spec. Several: those with apiRole, else those with
--   assignedRole; exactly one resolves, otherwise unclear among the name matches.
--   No name match (nil or empty name included): the class specs with apiRole;
--   one resolves, several are unclear, none (or no apiRole) means every class spec.
--   A name that is the class's own (its name or token, case-insensitive) carries
--   no spec, and its role isn't the player's: Forever has one ID per class, named
--   after the class, role DAMAGER for every class (probe pass 2). Then apiRole is
--   ignored and the answer is FromSpecID's for an unknown ID (role fallback).
local function namesClass(class, apiName, data)
  local want = apiName:lower()
  local c = data.Classes and data.Classes[class]
  return want == class:lower() or (c ~= nil and type(c.name) == "string" and c.name:lower() == want)
end

function LootSpec.FromSpecInfo(class, apiName, apiRole, assignedRole, data)
  local named = {}
  if type(apiName) == "string" and apiName ~= "" then
    if namesClass(class, apiName, data) then return roleFallback(class, assignedRole, data) end
    local want = apiName:lower()
    named = classSpecs(class, data, function(s)
      local n = type(s.name) == "string" and s.name:lower() or ""
      return n == want or n:sub(1, #want + 2) == want .. " ("
    end)
  end
  if #named == 1 then return named[1], false, { named[1] } end
  if #named > 1 then
    for _, role in ipairs({ apiRole or false, assignedRole or false }) do
      if role then
        local keep = {}
        for _, id in ipairs(named) do
          if data.Specs[id].role == role then keep[#keep + 1] = id end
        end
        if #keep == 1 then return keep[1], false, { keep[1] } end
      end
    end
    return nil, true, named
  end
  local c = apiRole and byRole(class, apiRole, data) or {}
  if #c == 1 then return c[1], false, { c[1] } end
  if #c == 0 then c = classSpecs(class, data) end
  return nil, true, c
end

function LootSpec.FromAlias(class, text, data)
  if type(text) ~= "string" then return nil end
  text = text:lower():match("^%s*(.-)%s*$")
  if text == "" then return nil end
  for id, s in pairs(data.Specs) do
    if s.class == class and s.aliases then
      for _, a in ipairs(s.aliases) do
        if a == text then return id end
      end
    end
  end
  return nil
end

function LootSpec.ParseChat(message)
  if type(message) ~= "string" then return nil end
  return message:lower():match("^%s*!ns%s+(%S+)%s*$")
end

-- ChatRequest(message) -> kind, word. nil unless the line starts with the word !ns.
-- "help" for !ns, !ns help, !ns ? and anything of two or more words; "auto" for
-- !ns auto; otherwise "spec" and the word, lowercased (not checked against a class).
function LootSpec.ChatRequest(message)
  if type(message) ~= "string" then return nil end
  local rest = message:lower():match("^%s*!ns(.*)$")
  if not rest or (rest ~= "" and not rest:match("^%s")) then return nil end
  local word = rest:match("^%s*(%S+)%s*$")
  if not word then return "help" end -- nothing after !ns, or two or more words
  if word == "help" or word == "?" then return "help" end
  if word == "auto" then return "auto" end
  return "spec", word
end

-- ClassWords(class, data) -> { word, ... }: each spec's first alias, specs in
-- talent-tree order, ties by spec name.
function LootSpec.ClassWords(class, data)
  local specs = {}
  for _, s in pairs(data.Specs) do
    if s.class == class and s.aliases and s.aliases[1] then specs[#specs + 1] = s end
  end
  table.sort(specs, function(a, b)
    if (a.tree or 0) ~= (b.tree or 0) then return (a.tree or 0) < (b.tree or 0) end
    return a.name < b.name
  end)
  local words = {}
  for i, s in ipairs(specs) do words[i] = s.aliases[1] end
  return words
end
