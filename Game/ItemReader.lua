local _, ns = ...

-- Turns an item link into the Core `Item` the engine judges:
--   { name, link, slot, armorType, weaponType, stats, quality, reqLevel,
--     classes, bop, unscoredEffect, unreadLines }
--   unreadLines: the tooltip lines TooltipParse couldn't score (its `unknown`
--   array), only when there are any.
-- ItemReader.Read(link, callback): callback(item) or callback(nil, reason),
-- reason "badlink" (no item id, immediate) or "uncached" (gave up). Cached data
-- calls back synchronously; otherwise it waits for GET_ITEM_INFO_RECEIVED and
-- retries up to 3 times, 2 s apart. Concurrent reads of one link share a single
-- request. Each Read callback runs exactly once. A failure is not cached.
-- The returned Item is cached by link and SHARED: callers must treat it as
-- read-only (copy it before changing anything).
local ItemReader = {}
ns.ItemReader = ItemReader

local ATTEMPTS = 3
local TIMEOUT = 2

local SLOTS = {
  INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER",
  INVTYPE_CLOAK = "BACK", INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST",
  INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS", INVTYPE_WAIST = "WAIST",
  INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER",
  INVTYPE_TRINKET = "TRINKET", INVTYPE_WEAPON = "WEAPON_1H",
  INVTYPE_WEAPONMAINHAND = "WEAPON_MH", INVTYPE_WEAPONOFFHAND = "WEAPON_OH",
  INVTYPE_2HWEAPON = "WEAPON_2H", INVTYPE_SHIELD = "SHIELD",
  INVTYPE_HOLDABLE = "HOLDABLE", INVTYPE_RANGED = "RANGED",
  INVTYPE_RANGEDRIGHT = "RANGED", INVTYPE_THROWN = "RANGED",
}

-- classID 4 (armor) subclass -> armor type. Cloaks are classID 4 subclass 1 in
-- the client, but a cloak has no armor type (build() leaves it nil).
local ARMOR_TYPES = { [1] = "CLOTH", [2] = "LEATHER", [3] = "MAIL", [4] = "PLATE" }

-- classID 2 (weapon) subclass -> weapon type.
local WEAPON_TYPES = {
  [0] = "AXE_1H", [1] = "AXE_2H", [2] = "BOW", [3] = "GUN", [4] = "MACE_1H",
  [5] = "MACE_2H", [6] = "POLEARM", [7] = "SWORD_1H", [8] = "SWORD_2H",
  [10] = "STAFF", [13] = "FIST", [15] = "DAGGER", [16] = "THROWN",
  [18] = "CROSSBOW", [19] = "WAND",
}

local CLASS_WEAPON, CLASS_ARMOR = 2, 4
local BIND_ON_PICKUP = 1

local cache = {}   -- link -> Item
local pending = {} -- link -> { id, callbacks, attempt }

-- Colour codes (|cAARRGGBB, and 12.x named ones, |cn<NAME>:) and surrounding
-- whitespace out of a tooltip line (P17).
local function normalise(text)
  text = text:gsub("|cn[^:|]*:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return (text:match("^%s*(.-)%s*$"))
end

local function tooltipLines(link)
  local data = C_TooltipInfo.GetHyperlink(link)
  if not data then return nil end
  local lines = {}
  for _, line in ipairs(data.lines or {}) do
    if type(line.leftText) == "string" then
      lines[#lines + 1] = normalise(line.leftText)
    end
  end
  return lines
end

-- The Item for a link, or nil while either API still has nothing for it.
local function build(link)
  local name, _, quality, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID, bindType =
    C_Item.GetItemInfo(link)
  if not name then return nil end
  local lines = tooltipLines(link)
  if not lines then return nil end

  local slot = SLOTS[equipLoc] or equipLoc
  local armorType = classID == CLASS_ARMOR and slot ~= "BACK" and ARMOR_TYPES[subclassID] or nil
  local weaponType = classID == CLASS_WEAPON and WEAPON_TYPES[subclassID] or nil
  local isArmorSlot = armorType ~= nil or slot == "SHIELD" or slot == "BACK"
  -- INVTYPE_RANGED, INVTYPE_RANGEDRIGHT (guns, crossbows, wands) and
  -- INVTYPE_THROWN all map to "RANGED": their DPS line is RANGED_DPS.
  local parsed = ns.TooltipParse.Parse(lines, isArmorSlot, slot == "RANGED")

  local item = {
    name = name,
    link = link,
    slot = slot,
    armorType = armorType,
    weaponType = weaponType,
    stats = parsed.stats,
    quality = quality,
    reqLevel = minLevel,
    classes = parsed.classes,
    bop = bindType == BIND_ON_PICKUP,
    unscoredEffect = parsed.unscoredEffect,
  }
  -- R59: a Dungeon Set piece names no class on its tooltip; its set's class
  -- comes from the generated table, by item id (ns.Eligibility.Tier reads it).
  local id = tonumber(link:match("item:(%d+)"))
  if id and ns.Data and ns.Data.SetClass then item.setClass = ns.Data.SetClass[id] end
  -- the lines the parser couldn't score, for /ns test (Core ignores the field)
  if #parsed.unknown > 0 then item.unreadLines = parsed.unknown end
  return item
end

-- Each callback runs in its own pcall: one bad caller can't starve the rest.
local function deliver(callbacks, item, reason)
  for _, cb in ipairs(callbacks) do
    local ok, err = pcall(cb, item, reason)
    if not ok then geterrorhandler()(err) end
  end
end

local function finish(link, p, item, reason)
  if pending[link] ~= p then return end
  pending[link] = nil
  if item then cache[link] = item end
  deliver(p.callbacks, item, reason)
end

-- One try; true when the request is over (success delivered).
local function attempt(link, p)
  local item = build(link)
  if not item then return false end
  finish(link, p, item)
  return true
end

local function arm(link, p)
  local gen = p.attempt
  C_Timer.After(TIMEOUT, function()
    if pending[link] ~= p or p.attempt ~= gen then return end
    if attempt(link, p) then return end
    if p.attempt >= ATTEMPTS then
      finish(link, p, nil, "uncached")
    else
      p.attempt = p.attempt + 1
      arm(link, p)
    end
  end)
end

function ItemReader.Read(link, callback)
  local id = type(link) == "string" and link:match("item:(%d+)")
  if not id then return callback(nil, "badlink") end
  local hit = cache[link]
  if hit then return callback(hit) end

  local p = pending[link]
  if p then
    p.callbacks[#p.callbacks + 1] = callback
    return
  end
  p = { id = tonumber(id), callbacks = { callback }, attempt = 1 }
  pending[link] = p
  if attempt(link, p) then return end
  arm(link, p)
end

ns.Addon.On("GET_ITEM_INFO_RECEIVED", function(itemID)
  local ready = {}
  for link, p in pairs(pending) do
    if p.id == itemID then ready[#ready + 1] = { link, p } end
  end
  for _, e in ipairs(ready) do attempt(e[1], e[2]) end
end)
