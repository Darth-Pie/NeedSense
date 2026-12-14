-- Fake WoW API for the game and UI tests (`lua5.1 tests/run.lua game`).
-- Each task grows it with the APIs its code calls (ruling P8).
--
-- Typical test:
--   function TestX:setUp() self.ns = WOW.boot() end   -- fresh state + fresh ns
--   ... WOW.fire("ADDON_LOADED", "NeedSense"); WOW.advance(1); assert on WOW.sent
-- Game test files receive no namespace as `...`: always use the ns WOW.boot()
-- returns (each boot builds a new one; an older one is stale).
--
-- WOW (the test's handle on the fake)
--   WOW.reset()            Clears everything below, re-creates every fake global
--                          (so a test may nil or replace one freely), sets
--                          NeedSenseDB = nil and the clock to 0.
--   WOW.boot(prepare) -> ns  WOW.reset(), then calls prepare() if given (set WOW.group,
--                          WOW.unknownEvents, ... that must hold while the TOC loads), then loads every WOW.tocFiles entry into a
--                          fresh namespace with ("NeedSense", ns), sets the global
--                          NS = ns and returns ns. Does NOT fire ADDON_LOADED.
--                          Asserts WOW.tocFiles is non-empty.
--   WOW.tocFiles           TOC entries ("Core/Value.lua", ...), set by tests/run.lua.
--   WOW.fire(event, ...)   Calls OnEvent(frame, event, ...) on every frame that has
--                          `event` registered, in frame-creation order. Errors raised
--                          by a script propagate to the test (the fake hides nothing).
--   WOW.advance(sec)       Moves the clock forward by sec, running each due
--                          C_Timer.After callback in due order (ties: queue order)
--                          with GetTime() equal to its due time. Timers queued by a
--                          callback run too if due. WOW.advance(0) runs After(0, fn).
--   WOW.senderName(guid)   The character name the client gives as a chat or addon-message
--                          sender for that GUID: "First Last" (one space; the first name
--                          alone when last is nil or ""), as the Forever client sends it
--                          (probe log 2026-12: CHAT_MSG_ADDON arg 4 "Pie Mange", no realm).
--                          Looks in WOW.group.members, then WOW.defaultPlayer; nil when
--                          neither holds the GUID.
--   WOW.now                The fake clock (seconds), what GetTime() returns.
--   WOW.slash(text) -> bool  Dispatches "/cmd rest" as the client does: skips
--                          leading whitespace, finds the SLASH_<NAME><n> global equal
--                          to "/cmd" (case-insensitive) and calls
--                          SlashCmdList[NAME](rest), rest being everything after the
--                          one space that follows the command, untrimmed. false if
--                          none matches.
--   WOW.frames             Every frame created since the last reset, in order.
--   WOW.state(widget)      The fake's private state for a frame, font string or
--                          texture (kind, name, parent, shown, point, width, height,
--                          text, textColor, events, scripts). Read it; don't write it.
--   WOW.unknownEvents      [event] = true makes RegisterEvent(event) raise, as the
--                          client does for an event it doesn't know. Reset to {}.
--   WOW.sent               { {msg=, chatType=, target=}, ... } from SendChatMessage
--                          and C_ChatInfo.SendChatMessage.
--   WOW.addonSent          { {prefix=, msg=, chatType=, target=}, ... } from
--                          C_ChatInfo.SendAddonMessage.
--   WOW.addonPrefixes      Prefixes passed to C_ChatInfo.RegisterAddonMessagePrefix, in
--                          call order (repeats kept). Reset to {}.
--   WOW.printed            Strings print() produced (args tostring'd, joined by " ").
--   WOW.errors             Errors passed to the function geterrorhandler() returns.
--   WOW.metadata           [addon][field] -> value for C_AddOns.GetAddOnMetadata and
--                          GetAddOnMetadata. Reset to { NeedSense = { Version = "test" } }.
--   WOW.items              [link] = { name=, quality=, minLevel=, equipLoc=, classID=,
--                          subclassID=, bindType=, lines = { "text", ... },
--                          cached = false (default true) } backing C_Item.GetItemInfo
--                          (positional returns as the client: 1 name, 2 link,
--                          3 quality, 5 minLevel, 9 equipLoc, 12 classID, 13 subclassID,
--                          14 bindType) and C_TooltipInfo.GetHyperlink ({ lines = {
--                          { leftText = text }, ... } }). Both return nil for an
--                          unknown link or while cached == false. Reset to {}.
--                          C_Item.GetItemInfo also takes an item ID (loot sharing,
--                          Task 11): it answers for the WOW.items link holding
--                          "item:<id>", the link as its 2nd return, as the client does.
--   WOW.rolls              [rollID] = { link=, name=, quality=, bop=bool, count=1 } backing
--                          GetLootRollItemInfo(rollID) (texture, name, count, quality,
--                          bindOnPickUp = bop == true, canNeed, canGreed, canDisenchant,
--                          as the client's first 8 returns; nil for an unknown rollID)
--                          and GetLootRollItemLink(rollID) (link; nil if unknown or
--                          unset). START_LOOT_ROLL is not faked: tests fire it with
--                          WOW.fire("START_LOOT_ROLL", rollID, rollTimeMs, lootHandle).
--                          Reset to {}.
--   WOW.cacheItem(link)    Marks WOW.items[link] cached and fires
--                          GET_ITEM_INFO_RECEIVED(itemID, true) for it.
--   WOW.group              nil (solo) or { raid = bool, instance = bool, home = bool, members = { { unit=,
--                          guid=, first=, last=, classToken=, level=, leader=bool,
--                          connected=false (default true), visible=false (default true) }, ... } }
--                          backing IsInGroup(category) (no category: true when set;
--                          LE_PARTY_CATEGORY_INSTANCE: true when instance == true;
--                          LE_PARTY_CATEGORY_HOME: true when set and instance ~= true, or
--                          when home == true: in a home group and an instance group at
--                          once, P45),
--                          IsInRaid, GetNumGroupMembers (#members),
--                          UnitExists, UnitIsConnected (an existing unit unless
--                          connected == false), UnitIsVisible (an existing unit unless
--                          visible == false), UnitIsPlayer (true for a listed unit; "target" is not listed,
--                          so tests that need a target replace the Unit functions), UnitGUID, UnitName (first, last), UnitClass (token
--                          as 1st and 2nd return), UnitLevel, UnitIsGroupLeader, and
--                          UnitGroupRolesAssigned (the member's role = "TANK"|"HEALER"|
--                          "DAMAGER"|"NONE", default "NONE"; a test may nil the global
--                          to model a client without it). Units not
--                          listed don't exist (nil / false). With no group only "player"
--                          exists: WOW.defaultPlayer (guid "Player-1-SELF", name "Self",
--                          WARRIOR, level 60); a group without a "player" member still
--                          has that default player. Reset to nil.
--   WOW.inspectable        [guid] = { canInspect = false (default true), inRange = false
--                          (default true), spec = number|nil, slots = { [slot] = link },
--                          ids = { [slot] = itemID } } backing the inspect and gear APIs
--                          for that unit's GUID (the player's own entry included):
--                          GetInventoryItemLink(unit, slot) -> slots[slot];
--                          GetInventoryItemID(unit, slot) -> ids[slot], else the id in
--                          slots[slot]'s link (ids without a link = "item known, link not
--                          loaded yet"); GetInspectSpecialization(unit) -> spec or 0;
--                          CanInspect(unit) / CheckInteractDistance(unit, n) -> true for
--                          an existing unit unless canInspect / inRange == false.
--                          GetSpecialization() -> 1 when the player's entry has a spec
--                          (else nil); GetSpecializationInfo(1) -> that spec ID, "Spec".
--                          Reset to {}.
--   WOW.specInfo           [specID] = { name=, role= "TANK"|"HEALER"|"DAMAGER", classFile=, icon= }
--                          backing GetSpecializationInfoByID(specID) (retail returns:
--                          id, name, description, icon, role, classFile, className;
--                          icon is the entry's icon, else 0 -- Group page class icons, Task 10);
--                          nil for an ID with no entry. A test may nil the global to
--                          model a client without it, or replace it to make it raise
--                          (P41). Reset to {}.
--   WOW.inspects           { {unit=, guid=, at=}, ... } one per NotifyInspect(unit) call.
--                          NotifyInspect never fires INSPECT_READY: tests fire it
--                          (WOW.fire("INSPECT_READY", guid)). Reset to {}.
--   WOW.inspectsCleared    Count of ClearInspectPlayer() calls. Reset to 0.
--   WOW.inCombat           What InCombatLockdown() returns. Reset to false.
--   WOW.zone               Where the player is (loot recap, Task 6): { name = "Desolace",
--                          continent = "Kalimdor", instance = nil, instanceType = nil } after a
--                          reset. Backs IsInInstance() (true, instanceType or "party" while
--                          instance is set; else false, "none"), GetInstanceInfo() (instance,
--                          instanceType or "party", 1 while set; else continent, "none", 0, as
--                          the client names the continent outside an instance) and
--                          GetRealZoneText() (name; the client gives the instance's zone name
--                          inside one, tests set it). A test may nil any of the three.
--   WOW.epoch              What time() returns at WOW.now = 0 (reset to 1796169600, 2 Dec
--                          2026 00:00 UTC); time() = WOW.epoch + floor(WOW.now).
--   WOW.lootMethod         { method =, party =, raid = } backing C_PartyInfo.GetLootMethod(), which returns
--                          method, party, raid as Classic documents them (master loot: party 0 for the
--                          player, else the party index; raid the raid index). Reset to { method = "group" }.
--   WOW.lootThreshold      What GetLootThreshold() returns (an item quality). Reset to 2.
--   WOW.lootSlots          { link or false, ... }: this client's open loot window, backing GetNumLootItems()
--                          (#lootSlots) and GetLootSlotLink(i) (the link; nil for false or no slot). Reset to
--                          {}. LOOT_OPENED / LOOT_CLOSED are fired by tests. A test may nil C_PartyInfo,
--                          GetLootThreshold, GetNumLootItems or GetLootSlotLink, or replace one to raise.
--   Native parts, themes and menus:
--   CreateFrame(kind, name, parent, template)  a template's named parts exist, as Blizzard_SharedXML's XML defines them:
--                          ButtonFrameTemplate, InsetFrameTemplate, UIPanelButtonTemplate, UICheckButtonTemplate,
--                          InputBoxTemplate, SearchBoxTemplate and MinimalScrollBar. They are not listed in WOW.frames.
--   WOW.labelColor(button) The color a button's label shows now: the disabled font's while disabled, else the normal one's.
--   WOW.textures           Count of textures the addon created since the last reset.
--   WOW.badFonts[path] = true   Font files the client cannot load. Reset to {}.
--   WOW.tooltipForbidden   What GameTooltip:IsForbidden() returns. Reset to false.
--   WOW.dragBar(bar, pct)  The player drags a MinimalScrollBar's thumb to pct (0 to 1). WOW.barHeld is the bar while its
--                          callbacks run; moving the bar from a callback is an error (it would fight the player's hand).
--   WOW.menu               The menu MenuUtil.CreateContextMenu opened last: { owner =, items = { { kind =, text =,
--                          checked = fn, enabled = bool, pick = fn }, ... }, open = bool }. WOW.openedMenu() gives it only
--                          while it is on screen: not closed, and its owner still visible. WOW.menuTexts() lists its texts.
--                          WOW.pick(text) picks the row with that text, and closes the menu as the client does: a
--                          button closes it unless it answers otherwise, a check box or radio only when it answers CloseAll.
--                          WOW.menuItem(text) is the row on the open menu with that text, or nil. WOW.closeMenu() is Escape
--                          or a click elsewhere.
--   WOW.run(frame, kind, ...)  Runs a frame's script of that kind and then what was hooked onto it, as the client does.
--   WOW.installEllesmere(opts)  EllesmereUI's published skinning calls. opts.off: the player turned skinning off.
--                          opts.without = { Button = true }: calls this version lacks. Returns its handle: .calls, .font,
--                          .flags, .accent, .S, .looksChanged(), .closeOptions().
--   WOW.installElvUI(opts) ElvUI's calls as openly licensed addons use them. Same opts. Its handle: .calls, .E.
--   WOW.login()            ADDON_LOADED, EllesmereUI's hand-over, PLAYER_LOGIN, then one frame.
--   WOW.realPrint          The real print, for debugging a test.
--   (LuaUnit keeps the real print on its own; tests/run.lua's header explains,
--   and documents RUNNER.tocFiles / RUNNER.listDir for test files.)
--
-- Globals defined (re-created by every reset)
--   CreateFrame(kind, name, parent) -> frame. A named frame is also set as the
--     global `name` (cleared on reset). Frames start shown. Methods:
--     RegisterEvent, UnregisterEvent, IsEventRegistered, UnregisterAllEvents,
--     SetScript, GetScript, Show / Hide (run OnShow / OnHide on a real change),
--     IsShown, IsVisible (shown and every parent shown; final review 12), SetPoint, SetSize / SetWidth / SetHeight,
--     GetWidth / GetHeight,
--     GetName, GetParent, CreateFontString, CreateTexture.
--     Task 12 (skin) additions on frames: SetFontString(fs) + SetText / GetText
--     (a button's text, mirrored to its font string), SetEnabled / IsEnabled
--     (enabled by default), Click(...) (runs the OnClick script with (self,
--     "LeftButton", false) unless the frame is disabled; like the client's
--     Button:Click; RegisterForClicks(...) records WOW.state(frame).clicks = { ... };
--     Click("RightButton") passes that button name instead, Task 12). Regions (font strings, textures) also have SetWidth /
--     SetHeight / GetWidth / GetHeight. Font strings have SetText / GetText, Show / Hide / IsShown,
--     SetPoint. Textures have Show / Hide / IsShown, SetPoint, SetSize.
--     Task 13 (hub) addition: a font string's SetTextColor(r, g, b, a) is recorded as
--     WOW.state(fs).textColor = { r, g, b, a }, and GetTextColor() returns it. On a frame,
--     font string or texture any other method whose name starts with a capital
--     letter is a no-op returning nothing; lowercase unknown keys are nil.
--     Widgets are empty tables (state lives in a weak-keyed side table), so addon
--     code may set any field on them (row.name = fs) without breaking the fake.
--   Minimap button additions: every created font string and texture is listed in
--     WOW.state(frame).regions; a texture's SetTexture(file) is recorded as
--     WOW.state(tex).texture. Group page addition (2026-12-08): a texture's
--     SetVertexColor(r, g, b, a) is recorded as WOW.state(tex).vertexColor = { r, g, b, a }.
--   Minimap                A frame named "Minimap" (not in WOW.frames), 140 by 140, centre
--                          (500, 400), effective scale WOW.minimapScale (reset to 1). A test
--                          may nil it to model a client without one.
--   GetCursorPosition()    -> WOW.cursor[1], WOW.cursor[2] (reset to 0, 0). May be nilled.
--   GameTooltip            SetOwner(owner, anchor) starts WOW.tooltip = {owner=, anchor=,
--                          lines={}}; AddLine(text) appends; Show / Hide set .shown.
--                          WOW.tooltip resets to { lines = {}, shown = false }. May be nilled.
--                          SetHyperlink(link) (Loot page, Task 9) records WOW.tooltip.hyperlink = link.
--   FontString:GetStringHeight() (Loot page fix): 12 per line, a line holding floor(width / 6) characters (0 for no text).
--   date(format, time)     UTC (the real one uses local time, which would make tests depend on the machine).
--                          With no time it formats time() (the fake clock), never the machine's (report box).
--   GetBuildInfo()          -> "1.60.1", "71139", "Nov 24 2026", 16001 (the Forever client's, client notes #1).
--   GetLocale()             -> "enUS". A test may nil either.
--   GetPhysicalScreenSize() -> WOW.screen[1], WOW.screen[2] (reset to 1024, 768, where one unit is one pixel), and
--                          PixelUtil.GetNearestPixelSize(size, scale, minPixels), the client's own sum. A frame's SetScale
--                          counts in GetEffectiveScale() of everything in it.
--   EditBox frames (Loot page copy popup, Task 9): SetText / GetText as on any frame; HighlightText()
--                          sets WOW.state(box).highlighted = true and SetFocus() sets .focused = true. Other
--                          EditBox methods (SetMultiLine, SetAutoFocus, ...) are no-ops like any capitalised method.
--                          SetMaxLetters(n) records WOW.state(box).maxLetters = n (report box); GetMaxLetters()
--                          reads it back (0, the client's "no limit", before). Nothing is cut to it.
--   UIParent               A frame (Task 12; not listed in WOW.frames). UISpecialFrames  {} (Task 12; a test may nil it
--                          to model a client without it; nothing closes frames on Escape:
--                          tests Hide() the frame listed there themselves).
--   C_Timer.After(sec, fn), GetTime()
--   GetLootRollItemInfo, GetLootRollItemLink (see WOW.rolls above)
--   NotifyInspect, ClearInspectPlayer, CanInspect, CheckInteractDistance,
--   InCombatLockdown, GetInventoryItemLink, GetInventoryItemID,
--   GetInspectSpecialization, GetSpecialization, GetSpecializationInfo
--     (see WOW.inspectable above), GetSpecializationInfoByID (see WOW.specInfo)
--   C_ChatInfo.SendChatMessage(msg, chatType, language, target),
--   SendChatMessage(msg, chatType, language, target),
--   C_ChatInfo.SendAddonMessage(prefix, msg, chatType, target) -> 0 (the Forever client's success code, client
--     notes #7). Enum is nil after a reset (final review 6: a test may set Enum.SendAddonMessageResult, or replace
--     SendAddonMessage to return a throttle code or false).
--   C_ChatInfo.RegisterAddonMessagePrefix(prefix) -> true (recorded in WOW.addonPrefixes)
--   LE_PARTY_CATEGORY_HOME = 1, LE_PARTY_CATEGORY_INSTANCE = 2 (see WOW.group)
--   (Chat events are not faked: tests fire CHAT_MSG_ADDON / CHAT_MSG_PARTY ... with
--   WOW.fire and the client's argument order. Sending never echoes an event.
--   CHAT_MSG_LOOT's order: text, playerName, languageName, channelName, playerName2,
--   specialFlags, zoneChannelID, channelIndex, channelBaseName, languageID, lineID,
--   guid (arg 12, the GUID of the player the line is about; client notes #9).
--   LOOT_HISTORY_UPDATE_DROP(encounterID, lootHandle), LOOT_ROLLS_COMPLETE(lootHandle)
--   and ENCOUNTER_END(encounterID, encounterName, difficultyID, groupSize, success)
--   are fired the same way.)
--   LOOT_ROLL_NEED, LOOT_ROLL_NEED_SELF, LOOT_ROLL_GREED, LOOT_ROLL_GREED_SELF,
--   LOOT_ROLL_PASSED, LOOT_ROLL_PASSED_SELF, LOOT_ROLL_ROLLED_NEED,
--   LOOT_ROLL_ROLLED_GREED, LOOT_ROLL_WON, LOOT_ROLL_YOU_WON, LOOT_ROLL_ALL_PASSED
--                           The client's global strings, in their classic English text
--                           ("%s has selected Need for: %s", "Need Roll - %d for %s by %s",
--                           ...; Core/LootChat's tests use the same). A test may nil one.
--   LOOT_ITEM = "%s receives loot: %s.", LOOT_ITEM_SELF = "You receive loot: %s."
--                           The receive-loot strings (master loot), classic English. A test may nil one.
--   C_PartyInfo.GetLootMethod, GetLootThreshold, GetNumLootItems, GetLootSlotLink
--                           (see WOW.lootMethod, WOW.lootThreshold, WOW.lootSlots)
--   IsInInstance, GetInstanceInfo, GetRealZoneText (see WOW.zone), time() (see WOW.epoch)
--   CLASS_ICON_TCOORDS     { CLASSTOKEN = { l, r, t, b } } for the nine classic classes (Task 10; no
--                          DEATHKNIGHT). A test may nil it or edit an entry; reset re-creates it.
--   Textures also have SetTexCoord(l, r, t, b), recorded as WOW.state(tex).texCoord = { l, r, t, b }.
--   SetItemRef(link, text, button, chatFrame)  The chat frame's link-click entry point (loot recap,
--                           Task 8). Records each call as { link, text, button, chatFrame } in
--                           WOW.itemRefCalls (reset to {}), raises "Unknown link type" unless the link's
--                           type is item, spell, quest, enchant or player (as classic's item-style
--                           fallback may), else returns "shown", link. With an EventRegistry (see
--                           WOW.useEventRegistry) an "addon:" link instead fires its "SetItemRef"
--                           callbacks with (link, text, button, chatFrame) and returns nothing, as
--                           the modern client does. WOW.clickLink(link) calls
--                           SetItemRef(link, "[link]", "LeftButton") as a click on a chat hyperlink
--                           does and returns its results. A test may nil SetItemRef (in WOW.boot's
--                           prepare) to model a client without it.
--   ChatFrame_OpenChat(text, chatFrame)  The client's "open the edit box with this text" call (minimap menu,
--                           Task 12). Records { text = text, chatFrame = chatFrame } in WOW.chatOpened (reset to
--                           {}). A test may nil it to model a client without it.
--   print(...)              captured into WOW.printed
--   geterrorhandler()       -> function(err) that appends err to WOW.errors
--   issecretvalue(v)        -> true for a string listed in WOW.secrets ([s] = true; reset to {})
--   SlashCmdList            {} (SLASH_* globals are cleared on reset)
--   C_AddOns.GetAddOnMetadata(addon, field), GetAddOnMetadata(addon, field)
--   NeedSenseDB             nil after reset; tests set it before ADDON_LOADED.

WOW = {}
WOW.realPrint = print

local namedFrames = {}
local timers = {}
local timerSeq = 0

-- Every frame, font string and texture is an empty table, as in the client:
-- the fake's own state lives in this weak-keyed side table, so addon code can
-- hang anything on a widget (row.name = ..., f.events = ...) without breaking it.
local state = setmetatable({}, { __mode = "k" })

-- Methods come from a per-kind table; any other capitalised method is a no-op
-- returning nothing; lowercase keys the addon did not set stay nil.
-- A frame has these fields only when its template made them.
local PART_NAMES = {}
for name in ("Left Middle Right Text Bg NineSlice TopTileStreaks PortraitContainer TitleContainer CloseButton Inset "
  .. "Instructions Track"):gmatch("%a+") do PART_NAMES[name] = true end

local function widgetMeta(methods)
  return {
    __index = function(_, k)
      local m = methods[k]
      if m or PART_NAMES[k] then return m end
      if type(k) == "string" and k:match("^%u") then return function() end end
    end,
  }
end

local regionMethods = {}
function regionMethods:Show() state[self].shown = true end
function regionMethods:Hide() state[self].shown = false end
function regionMethods:IsShown() return state[self].shown end
-- IsVisible: shown, and so is every parent (as the client: a shown child of a hidden frame is not visible)
function regionMethods:IsVisible()
  local w = self
  while w do
    local st = state[w]
    if not st then return true end
    if not st.shown then return false end
    w = st.parent
  end
  return true
end
-- SetPoint records the last call as `point` and every anchor as `points` (one per anchor name, a repeat replaces the
-- earlier one as the client does); ClearAllPoints empties `points` (the last `point` stays, for older tests).
function regionMethods:SetPoint(...)
  local st = state[self]
  local p = { ... }
  st.point = p
  st.points = st.points or {}
  for i, q in ipairs(st.points) do
    if q[1] == p[1] then st.points[i] = p; return end
  end
  st.points[#st.points + 1] = p
end
function regionMethods:ClearAllPoints() state[self].points = {} end
function regionMethods:SetSize(w, h) state[self].width, state[self].height = w, h end
function regionMethods:SetWidth(w) state[self].width = w end
function regionMethods:SetHeight(h) state[self].height = h end
-- GetEffectiveScale() is the region's own scale times that of every parent.
function regionMethods:SetScale(s) state[self].scale = s end
function regionMethods:GetEffectiveScale()
  local st, scale = state[self], 1
  while st do scale, st = scale * (st.scale or 1), st.parent and state[st.parent] end
  return scale
end
function regionMethods:GetWidth() return state[self].width end
function regionMethods:GetHeight() return state[self].height end
function regionMethods:GetName() return state[self].name end
function regionMethods:GetParent() return state[self].parent end
function regionMethods:GetObjectType() return state[self].kind end
function regionMethods:SetAlpha(a) state[self].alpha = a end
function regionMethods:GetAlpha() return state[self].alpha or 1 end
function regionMethods:IsForbidden() return state[self].forbidden == true end

local fontStringMethods = setmetatable({}, { __index = regionMethods })
function fontStringMethods:SetText(text) state[self].text = text end
function fontStringMethods:GetText() return state[self].text end
-- GetStringHeight: 12 per line, a line holding floor(width / 6) characters (no width: one line per text).
function fontStringMethods:GetStringHeight()
  local st = state[self]
  local text = st.text or ""
  if text == "" then return 0 end
  local per = st.width and math.max(1, math.floor(st.width / 6)) or #text
  return 12 * math.ceil(#text / per)
end
-- SetFont answers false for a file the client cannot load (WOW.badFonts).
function fontStringMethods:SetFont(path, size, flags)
  if WOW.badFonts[path] then return false end
  state[self].font = { path, size, flags }
  return true
end
function fontStringMethods:SetTextColor(r, g, b, a) state[self].textColor = { r, g, b, a } end
function fontStringMethods:GetTextColor()
  local c = state[self].textColor
  if c then return c[1], c[2], c[3], c[4] end
end

-- SetFontObject(object): the string takes the object's font, color and shadow, whatever it had of its own before.
function fontStringMethods:SetFontObject(object)
  assert(type(object) == "table" and object.members, "SetFontObject needs a font object")
  local st = state[self]
  st.fontObject, st.textColor, st.shadowColor, st.shadowOffset, st.font = object, nil, nil, nil, nil
  st.justifyH = nil
end
function fontStringMethods:SetJustifyH(side) state[self].justifyH = side end
function fontStringMethods:GetJustifyH() return state[self].justifyH or "CENTER" end
function fontStringMethods:GetFontObject() return state[self].fontObject end
function fontStringMethods:SetTextScale(scale) state[self].textScale = scale end

local textureMethods = setmetatable({}, { __index = regionMethods })
function textureMethods:SetDesaturated(on) state[self].desaturated = on end
function textureMethods:SetTexture(file) state[self].texture = file end
function textureMethods:SetTexCoord(l, r, t, b) state[self].texCoord = { l, r, t, b } end
function textureMethods:SetVertexColor(r, g, b, a) state[self].vertexColor = { r, g, b, a } end
function textureMethods:SetColorTexture(r, g, b, a) state[self].color = { r, g, b, a } end

local function makeRegion(kind, meta, parent, name, layer)
  local obj = setmetatable({}, meta)
  state[obj] = { kind = kind, name = name, layer = layer, parent = parent, shown = true }
  return obj
end

local FONTSTRING_META = widgetMeta(fontStringMethods)
local TEXTURE_META = widgetMeta(textureMethods)

local frameMethods = setmetatable({}, { __index = regionMethods })
function frameMethods:RegisterEvent(event)
  if WOW.unknownEvents[event] then
    error('Attempt to register unknown event "' .. tostring(event) .. '"', 2)
  end
  state[self].events[event] = true
end
function frameMethods:UnregisterEvent(event) state[self].events[event] = nil end
function frameMethods:IsEventRegistered(event) return state[self].events[event] == true end
function frameMethods:UnregisterAllEvents() state[self].events = {} end
function frameMethods:SetScript(kind, fn) state[self].scripts[kind] = fn end
function frameMethods:GetScript(kind) return state[self].scripts[kind] end
-- HookScript(kind, fn): fn(self, ...) runs after the frame's own script of that kind, as the client does.
function frameMethods:HookScript(kind, fn)
  local st = state[self]
  st.hooks = st.hooks or {}
  st.hooks[kind] = st.hooks[kind] or {}
  table.insert(st.hooks[kind], fn)
end
local function runScript(self, kind, ...)
  local st = state[self]
  if st.scripts[kind] then st.scripts[kind](self, ...) end
  for _, fn in ipairs(st.hooks and st.hooks[kind] or {}) do fn(self, ...) end
end
WOW.run = runScript
function frameMethods:Show()
  local st = state[self]
  local was = st.shown
  st.shown = true
  if not was then runScript(self, "OnShow") end
end
function frameMethods:Hide()
  local st = state[self]
  local was = st.shown
  st.shown = false
  if was then runScript(self, "OnHide") end
end
function frameMethods:SetFontString(fs) state[self].fontString = fs end
function frameMethods:SetText(text)
  local st = state[self]
  st.text = text
  if st.fontString then state[st.fontString].text = text end
  -- as the client: SetText on an edit box runs OnTextChanged(self, false) (false: not typed by the user)
  if st.kind == "EditBox" then runScript(self, "OnTextChanged", false) end
end
function frameMethods:GetText()
  local st = state[self]
  if st.text == nil and st.kind == "EditBox" then return "" end
  return st.text
end
function frameMethods:ClearFocus() state[self].focused = false end
-- A scroll frame: the range is how much taller its child is (WOW.state(child).height) than the frame. Changing either is told
-- to OnScrollRangeChanged through WOW.layoutScroll(scroll), as the client does on its next layout.
function frameMethods:SetScrollChild(child) state[self].scrollChild = child end
function frameMethods:GetVerticalScrollRange()
  local st = state[self]
  local child = st.scrollChild and state[st.scrollChild]
  return math.max(0, (child and child.height or 0) - (st.height or 0))
end
function frameMethods:GetVerticalScroll() return state[self].scroll or 0 end
function frameMethods:SetVerticalScroll(offset)
  local st = state[self]
  if math.abs((st.scroll or 0) - offset) < 1e-6 then return end -- nothing moved, so nobody is told
  st.scroll = offset
  runScript(self, "OnVerticalScroll", offset)
end
function WOW.layoutScroll(scroll) runScript(scroll, "OnScrollRangeChanged", 0, scroll:GetVerticalScrollRange()) end
function frameMethods:HighlightText() state[self].highlighted = true end
function frameMethods:RegisterForClicks(...) state[self].clicks = { ... } end
function frameMethods:SetFocus() state[self].focused = true end
function frameMethods:SetMaxLetters(n) state[self].maxLetters = n end
function frameMethods:GetMaxLetters() return state[self].maxLetters or 0 end
function frameMethods:SetEnabled(on) state[self].disabled = not on end
function frameMethods:IsEnabled() return not state[self].disabled end
function frameMethods:Click(mouseButton)
  local st = state[self]
  if st.disabled then return end
  runScript(self, "OnClick", mouseButton or "LeftButton", false)
end

local function addRegion(frame, region)
  local st = state[frame]
  st.regions = st.regions or {}
  st.regions[#st.regions + 1] = region
  return region
end
function frameMethods:CreateFontString(name, layer)
  return addRegion(self, makeRegion("FontString", FONTSTRING_META, self, name, layer))
end
function frameMethods:CreateTexture(name, layer)
  WOW.textures = WOW.textures + 1
  return addRegion(self, makeRegion("Texture", TEXTURE_META, self, name, layer))
end

local FRAME_META = widgetMeta(frameMethods)

-- An edit box has its text's font calls itself; a button keeps one font object for each of its states.
for _, name in ipairs({ "SetFontObject", "GetFontObject", "SetTextColor", "GetTextColor", "SetJustifyH", "GetJustifyH" }) do
  frameMethods[name] = fontStringMethods[name]
end
function frameMethods:SetNormalFontObject(o) state[self].normalFont = o end
function frameMethods:SetHighlightFontObject(o) state[self].highlightFont = o end
function frameMethods:SetDisabledFontObject(o) state[self].disabledFont = o end
function frameMethods:GetNormalTexture() return state[self].normalTexture end
function frameMethods:GetCheckedTexture() return state[self].checkedTexture end

function WOW.labelColor(button)
  local st = state[button]
  local font = st.disabled and st.disabledFont or st.normalFont
  return font and font.color
end

local function part(kind, parent)
  if kind == "Texture" then return makeRegion(kind, TEXTURE_META, parent) end
  if kind == "FontString" then return makeRegion(kind, FONTSTRING_META, parent) end
  local f = setmetatable({}, FRAME_META)
  state[f] = { kind = kind, parent = parent, events = {}, scripts = {}, shown = true }
  return f
end

local PARTS = {}
function PARTS.InsetFrameTemplate(f)
  f.Bg, f.NineSlice = part("Texture", f), part("Frame", f)
end
function PARTS.ButtonFrameTemplate(f)
  f.Bg, f.TopTileStreaks = part("Texture", f), part("Texture", f)
  f.NineSlice, f.PortraitContainer, f.TitleContainer = part("Frame", f), part("Frame", f), part("Frame", f)
  f.TitleContainer.TitleText = part("FontString", f.TitleContainer)
  f.CloseButton = part("Button", f)
  f.CloseButton:SetSize(24, 24)
  state[f.CloseButton].normalTexture = part("Texture", f.CloseButton)
  f.Inset = part("Frame", f)
  PARTS.InsetFrameTemplate(f.Inset)
end
function PARTS.UIPanelButtonTemplate(f)
  f.Left, f.Middle, f.Right = part("Texture", f), part("Texture", f), part("Texture", f)
  f.Text = part("FontString", f)
  state[f].fontString = f.Text
end
function PARTS.UICheckButtonTemplate(f)
  f.Text = part("FontString", f)
  state[f].normalTexture, state[f].checkedTexture = part("Texture", f), part("Texture", f)
end
function PARTS.InputBoxTemplate(f)
  f.Left, f.Middle, f.Right = part("Texture", f), part("Texture", f), part("Texture", f)
  state[f].scripts.OnEscapePressed = function(self) self:ClearFocus() end
end
-- The template's own OnTextChanged shows the hint and the clear button; SetScript would lose both.
function PARTS.SearchBoxTemplate(f)
  PARTS.InputBoxTemplate(f)
  f.Instructions, f.clearButton = part("FontString", f), part("Button", f)
  state[f.Instructions].text = "Search"
  state[f].scripts.OnEnterPressed = function(self) self:ClearFocus() end
  state[f].scripts.OnTextChanged = function(self)
    if self:GetText() == "" then self.Instructions:Show() else self.Instructions:Hide() end
  end
end

-- MinimalScrollBar (Blizzard_SharedXML/Shared/Scroll/ScrollBar.lua): every move, by the player or by code, tells the
-- OnScroll callbacks. It hides itself when nothing is out of sight, once SetHideIfUnscrollable(true) was called.
local Bar = {}
local function between(v) return math.max(0, math.min(1, v)) end
local function updateBar(bar)
  local st = state[bar]
  local scrollable = st.extent > 0.00001 and st.extent < 0.99999
  if st.hideIfUnscrollable then if scrollable then bar:Show() else bar:Hide() end end
end
local function moveBar(bar, pct)
  local st = state[bar]
  st.pct = between(pct)
  for _, c in ipairs(st.callbacks) do c.fn(c.owner, st.pct) end
end
function Bar:RegisterCallback(event, fn, owner)
  assert(event == "OnScroll" or event == "OnAllowScrollChanged", "no such event: " .. tostring(event))
  assert(owner ~= nil, "RegisterCallback needs an owner")
  if event == "OnScroll" then table.insert(state[self].callbacks, { fn = fn, owner = owner }) end
end
function Bar:SetHideIfUnscrollable(on) state[self].hideIfUnscrollable = on updateBar(self) end
function Bar:SetVisibleExtentPercentage(v) state[self].extent = between(v) updateBar(self) end
function Bar:SetPanExtentPercentage(v) state[self].pan = v end
function Bar:GetScrollPercentage() return state[self].pct end
function Bar:SetScrollPercentage(pct)
  assert(WOW.barHeld ~= self, "the bar was moved while the player holds it")
  moveBar(self, pct)
end
function Bar:ScrollStepInDirection(direction) moveBar(self, state[self].pct + direction * (state[self].pan or 0)) end
function WOW.dragBar(bar, pct)
  assert(bar:IsShown(), "the bar is hidden")
  WOW.barHeld = bar
  moveBar(bar, pct)
  WOW.barHeld = nil
end
function PARTS.MinimalScrollBar(f)
  for name, fn in pairs(Bar) do f[name] = fn end
  local st = state[f]
  st.pct, st.extent, st.callbacks = 0, 0, {}
  f.Track = part("Frame", f)
  f.Track.Thumb = part("Frame", f.Track)
  for _, owner in ipairs({ f.Track, f.Track.Thumb }) do
    owner.Begin, owner.Middle, owner.End = part("Texture", owner), part("Texture", owner), part("Texture", owner)
  end
end

local function makeFrame(kind, name, parent, template)
  local f = setmetatable({}, FRAME_META)
  state[f] = { kind = kind, name = name, parent = parent, events = {}, scripts = {}, shown = true }
  WOW.frames[#WOW.frames + 1] = f
  state[f].template = template
  for part in (template or ""):gmatch("[^,%s]+") do
    if PARTS[part] then PARTS[part](f) end
  end
  if name then
    _G[name] = f
    namedFrames[#namedFrames + 1] = name
  end
  return f
end

-- Read-only view of the fake's state for a widget (kind, name, parent, shown,
-- point, width, height, text, events, scripts), for tests to inspect.
function WOW.state(obj) return state[obj] end

-- Fonts: the game's own files and heights for each alphabet (Blizzard_Fonts). A font string in a color of its own keeps
-- it until it is given a font object again.
local ALPHABETS = { roman = { "Fonts\\FRIZQT__.TTF", 12 }, russian = { "Fonts\\FRIZQT___CYR.TTF", 12 },
  korean = { "Fonts\\2002.TTF", 12 }, simplifiedchinese = { "Fonts\\ARKai_T.ttf", 15 },
  traditionalchinese = { "Fonts\\blei00d.TTF", 13 } }
local Font = {}
Font.__index = Font
function Font:GetFontObjectForAlphabet(alphabet)
  local m = self.members[alphabet]
  return { GetFont = function() return m.file, m.height, m.flags end }
end
function Font:SetTextColor(r, g, b) self.color = { r, g, b } end
local function gameFont(scale)
  local members = {}
  for alphabet, m in pairs(ALPHABETS) do members[alphabet] = { file = m[1], height = m[2] * scale, flags = "" } end
  return setmetatable({ members = members, color = { 1, 1, 1 } }, Font)
end

local function closeMenu(menu) menu.open = false end
function WOW.closeMenu() closeMenu(WOW.menu) end
function WOW.openedMenu()
  local m = WOW.menu
  if m and m.open and m.owner:IsVisible() then return m end
end
function WOW.menuTexts()
  local out = {}
  for i, item in ipairs((WOW.openedMenu() or { items = {} }).items) do out[i] = item.text or "---" end
  return out
end
function WOW.menuItem(text)
  local m = WOW.openedMenu()
  for _, item in ipairs(m and m.items or {}) do
    if item.text == text then return item end
  end
end
function WOW.pick(text)
  local item = assert(WOW.menuItem(text), "no such row on an open menu: " .. tostring(text))
  assert(item.pick, "this row cannot be picked: " .. text)
  if not item.enabled then return end
  local response = item.pick()
  if response == MenuResponse.CloseAll or (response == nil and item.kind == "button") then closeMenu(WOW.menu) end
end

local function defineLooks()
  GameFontHighlight, GameFontHighlightSmall, GameFontHighlightLarge = gameFont(1), gameFont(10 / 12), gameFont(16 / 12)
  WOW.fontNames = {}
  CreateFontFamily = function(name, members)
    assert(not WOW.fontNames[name], "a second font family named " .. name)
    WOW.fontNames[name] = true
    local byAlphabet = {}
    for _, m in ipairs(members) do
      if WOW.badFonts[m.file] then error("invalid font file " .. m.file) end
      byAlphabet[m.alphabet] = { file = m.file, height = m.height, flags = m.flags }
    end
    return setmetatable({ name = name, members = byAlphabet, color = { 1, 1, 1 } }, Font)
  end
  hooksecurefunc = function(owner, name, fn)
    if type(owner) == "string" then owner, name, fn = _G, owner, name end
    local original = assert(owner[name], name)
    owner[name] = function(...)
      local results = { original(...) }
      fn(...)
      return unpack(results)
    end
  end
  -- ScrollUtil.InitScrollFrameWithScrollBar (Blizzard_SharedXML/Shared/Scroll/ScrollUtil.lua): bar and frame move each other.
  ScrollUtil = {
    InitScrollFrameWithScrollBar = function(scroll, bar)
      local function onVerticalScroll(self, offset)
        local range = self:GetVerticalScrollRange()
        moveBar(bar, range > 0 and offset / range or 0) -- the game's own echo, which the drag check does not mean
      end
      scroll:SetScript("OnVerticalScroll", onVerticalScroll)
      function scroll:SetPanExtent(v) self.panExtent = v end
      function scroll:GetPanExtent() return self.panExtent end
      scroll:SetPanExtent(30)
      scroll:SetScript("OnScrollRangeChanged", function(self, _, vertical)
        onVerticalScroll(self, self:GetVerticalScroll())
        local height = self:GetHeight() or 0
        bar:SetVisibleExtentPercentage(height > 0 and height / (vertical + height) or 0)
        local range = self:GetVerticalScrollRange()
        bar:SetPanExtentPercentage(range > 0 and between(self:GetPanExtent() / range) or 0)
      end)
      scroll:SetScript("OnMouseWheel", function(_, delta) bar:ScrollStepInDirection(-delta) end)
      bar:RegisterCallback("OnScroll", function(_, pct) scroll:SetVerticalScroll(pct * scroll:GetVerticalScrollRange()) end, scroll)
    end,
  }
  ButtonFrameTemplate_HidePortrait = function() end
  ButtonFrameTemplate_HideButtonBar = function() end
  -- Blizzard_Menu: MenuUtil.lua and Menu.lua.
  MenuResponse = { Open = 1, Refresh = 2, Close = 3, CloseAll = 4 }
  MenuUtil = {
    CreateContextMenu = function(owner, generator)
      if WOW.menu then closeMenu(WOW.menu) end
      local menu = { owner = owner, items = {}, open = true }
      local root = {}
      local function add(item)
        item.enabled = true
        table.insert(menu.items, item)
        return { SetEnabled = function(_, on) item.enabled = on end }
      end
      function root:CreateTitle(text) return add({ kind = "title", text = text }) end
      function root:CreateDivider() return add({ kind = "divider" }) end
      function root:CreateButton(text, fn, data)
        return add({ kind = "button", text = text, pick = function() return fn(data) end })
      end
      local function marked(kind)
        return function(_, text, isSelected, setSelected, data)
          return add({ kind = kind, text = text, checked = function() return isSelected(data) end,
            pick = function() return setSelected(data) end })
        end
      end
      root.CreateCheckbox, root.CreateRadio = marked("check"), marked("radio")
      generator(owner, root)
      WOW.menu = menu
      return menu
    end,
  }
end

local function defineGlobals()
  CreateFrame = makeFrame
  UIParent = makeFrame("Frame", "UIParent")
  table.remove(WOW.frames) -- UIParent is the client's, not a frame the addon created
  UISpecialFrames = {}
  defineLooks()

  Minimap = makeFrame("Frame", "Minimap", UIParent)
  table.remove(WOW.frames)
  Minimap:SetSize(140, 140)
  Minimap.GetCenter = function() return 500, 400 end
  Minimap.GetEffectiveScale = function() return WOW.minimapScale end
  GetCursorPosition = function() return WOW.cursor[1], WOW.cursor[2] end

  GameTooltip = {
    SetOwner = function(_, owner, anchor)
      WOW.tooltip.owner, WOW.tooltip.anchor, WOW.tooltip.lines = owner, anchor, {}
    end,
    AddLine = function(_, text) WOW.tooltip.lines[#WOW.tooltip.lines + 1] = text end,
    SetHyperlink = function(_, link) WOW.tooltip.hyperlink = link end,
    IsForbidden = function() return WOW.tooltipForbidden end,
    Show = function() WOW.tooltip.shown = true end,
    Hide = function() WOW.tooltip.shown = false end,
  }

  C_Timer = {
    After = function(sec, fn)
      timerSeq = timerSeq + 1
      timers[#timers + 1] = { due = WOW.now + sec, seq = timerSeq, fn = fn }
    end,
  }
  GetTime = function() return WOW.now end

  local function item(link)
    local it = WOW.items[link]
    if it and it.cached ~= false then return it end
  end
  -- an item ID (Task 11): the link and entry of the WOW.items link holding item:<id>
  local function byId(id)
    for link, it in pairs(WOW.items) do
      local n = tonumber(link:match("item:(%d+)"))
      if n == id and it.cached ~= false then return link, it end
    end
  end
  C_Item = {
    GetItemInfo = function(link)
      if type(link) == "number" then link = byId(link) end
      local it = item(link)
      if not it then return nil end
      return it.name, link, it.quality, nil, it.minLevel, nil, nil, nil, it.equipLoc,
        nil, nil, it.classID, it.subclassID, it.bindType
    end,
  }
  C_TooltipInfo = {
    GetHyperlink = function(link)
      local it = item(link)
      if not it then return nil end
      local lines = {}
      for i, text in ipairs(it.lines or {}) do lines[i] = { leftText = text } end
      return { lines = lines }
    end,
  }

  GetLootRollItemInfo = function(rollID)
    local r = WOW.rolls[rollID]
    if not r then return nil end
    return "Interface\\Icons\\INV_Misc_QuestionMark", r.name, r.count or 1, r.quality,
      r.bop == true, true, true, false
  end
  GetLootRollItemLink = function(rollID)
    local r = WOW.rolls[rollID]
    return r and r.link
  end

  local function sendChat(msg, chatType, _, target)
    WOW.sent[#WOW.sent + 1] = { msg = msg, chatType = chatType, target = target }
  end
  local function sendAddon(prefix, msg, chatType, target)
    WOW.addonSent[#WOW.addonSent + 1] = { prefix = prefix, msg = msg, chatType = chatType, target = target }
    return 0
  end
  SendChatMessage = sendChat
  SendAddonMessage = sendAddon -- the global form: counted too, so no send form escapes the counters
  C_ChatInfo = {
    SendChatMessage = sendChat,
    SendAddonMessage = sendAddon,
    RegisterAddonMessagePrefix = function(prefix)
      WOW.addonPrefixes[#WOW.addonPrefixes + 1] = prefix
      return true
    end,
  }
  LE_PARTY_CATEGORY_HOME = 1
  LE_PARTY_CATEGORY_INSTANCE = 2

  local function unitInfo(unit)
    if WOW.group then
      for _, m in ipairs(WOW.group.members) do
        if m.unit == unit then return m end
      end
    end
    if unit == "player" then return WOW.defaultPlayer end
  end
  IsInGroup = function(category)
    local g = WOW.group
    if g == nil then return false end
    if category == 2 then return g.instance == true end
    if category == 1 then return g.instance ~= true or g.home == true end
    return true
  end
  IsInRaid = function() return WOW.group ~= nil and WOW.group.raid == true end
  GetNumGroupMembers = function() return WOW.group and #WOW.group.members or 1 end
  UnitExists = function(unit) return unitInfo(unit) ~= nil end
  UnitIsConnected = function(unit) local m = unitInfo(unit); return m ~= nil and m.connected ~= false end
  UnitIsVisible = function(unit) local m = unitInfo(unit); return m ~= nil and m.visible ~= false end
  UnitGUID = function(unit) local m = unitInfo(unit); return m and m.guid end
  UnitName = function(unit) local m = unitInfo(unit); if m then return m.first, m.last end end
  UnitClass = function(unit)
    local m = unitInfo(unit)
    if m then return m.classToken and m.classToken:sub(1, 1) .. m.classToken:sub(2):lower(), m.classToken end
  end
  UnitIsPlayer = function(unit) return unitInfo(unit) ~= nil end
  UnitLevel = function(unit) local m = unitInfo(unit); return m and m.level end
  UnitIsGroupLeader = function(unit) local m = unitInfo(unit); return m and m.leader == true or false end
  UnitGroupRolesAssigned = function(unit) local m = unitInfo(unit); return m and m.role or "NONE" end

  local function gear(unit)
    local m = unitInfo(unit)
    return m and WOW.inspectable[m.guid]
  end
  NotifyInspect = function(unit)
    WOW.inspects[#WOW.inspects + 1] = { unit = unit, guid = UnitGUID(unit), at = WOW.now }
  end
  ClearInspectPlayer = function() WOW.inspectsCleared = WOW.inspectsCleared + 1 end
  CanInspect = function(unit)
    local g = gear(unit)
    return UnitExists(unit) and not (g and g.canInspect == false)
  end
  CheckInteractDistance = function(unit)
    local g = gear(unit)
    return UnitExists(unit) and not (g and g.inRange == false)
  end
  InCombatLockdown = function() return WOW.inCombat end
  GetInventoryItemLink = function(unit, slot)
    local g = gear(unit)
    return g and g.slots and g.slots[slot]
  end
  GetInventoryItemID = function(unit, slot)
    local g = gear(unit)
    if not g then return nil end
    local id = g.ids and g.ids[slot]
    if id then return id end
    local link = g.slots and g.slots[slot]
    return link and tonumber(link:match("item:(%d+)"))
  end
  GetInspectSpecialization = function(unit)
    local g = gear(unit)
    return g and g.spec or 0
  end
  GetSpecialization = function()
    local g = gear("player")
    if g and g.spec then return 1 end
  end
  GetSpecializationInfo = function(index)
    local g = gear("player")
    if index == 1 and g and g.spec then return g.spec, "Spec" end
  end

  GetSpecializationInfoByID = function(specID)
    local i = WOW.specInfo[specID]
    if not i then return nil end
    return specID, i.name, "", i.icon or 0, i.role, i.classFile, i.classFile
  end

  -- The stock class sheet's coordinates, as the client's FrameXML table gives them.
  CLASS_ICON_TCOORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 },
    MAGE = { 0.25, 0.49609375, 0, 0.25 },
    ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
    DRUID = { 0.7421875, 0.98828125, 0, 0.25 },
    HUNTER = { 0, 0.25, 0.25, 0.5 },
    SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 },
    PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 },
    WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 },
    PALADIN = { 0, 0.25, 0.5, 0.75 },
  }

  print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    WOW.printed[#WOW.printed + 1] = table.concat(parts, " ")
  end

  local function recordError(err) WOW.errors[#WOW.errors + 1] = err end
  geterrorhandler = function() return recordError end

  -- The client hides some event values from addons (party chat during a boss
  -- fight): such a value is still a string to type(), but indexing it raises.
  -- Lua can't build one, so tests list stand-in strings in WOW.secrets.
  issecretvalue = function(v) return WOW.secrets[v] == true end

  SlashCmdList = {}

  IsInInstance = function()
    if WOW.zone.instance then return true, WOW.zone.instanceType or "party" end
    return false, "none"
  end
  GetInstanceInfo = function()
    local z = WOW.zone
    if z.instance then return z.instance, z.instanceType or "party", 1 end
    return z.continent, "none", 0
  end
  GetRealZoneText = function() return WOW.zone.name end
  local KNOWN_LINK_TYPES = { item = true, spell = true, quest = true, enchant = true, player = true }
  SetItemRef = function(link, text, button, chatFrame)
    WOW.itemRefCalls[#WOW.itemRefCalls + 1] = { link, text, button, chatFrame }
    local linkType = type(link) == "string" and link:match("^(%a+):")
    if linkType == "addon" and EventRegistry then
      EventRegistry:TriggerEvent("SetItemRef", link, text, button, chatFrame)
      return
    end
    if not KNOWN_LINK_TYPES[linkType] then error("Unknown link type: " .. tostring(link)) end
    return "shown", link
  end
  WOW.clickLink = function(link) return SetItemRef(link, "[link]", "LeftButton") end
  ChatFrame_OpenChat = function(text, chatFrame)
    WOW.chatOpened[#WOW.chatOpened + 1] = { text = text, chatFrame = chatFrame }
  end
  time = function() return WOW.epoch + math.floor(WOW.now) end
  date = function(format, at) return os.date("!" .. format, at or time()) end
  GetBuildInfo = function() return "1.60.1", "71139", "Nov 24 2026", 16001 end
  GetLocale = function() return "enUS" end
  -- As in Blizzard_SharedXML/PixelUtil.lua: the screen is 768 units high at scale 1, whatever its pixels.
  GetPhysicalScreenSize = function() return WOW.screen[1], WOW.screen[2] end
  PixelUtil = {
    GetNearestPixelSize = function(size, scale, minPixels)
      if size == 0 and (not minPixels or minPixels == 0) then return 0 end
      local unit = 768 / select(2, GetPhysicalScreenSize())
      local pixels = math.floor(size * scale / unit + 0.5)
      if minPixels then pixels = math.max(pixels, minPixels) end
      return pixels * unit / scale
    end,
  }

  -- The Forever client's form: each global begins with the history link. LOOT_ROLL_WON and LOOT_ROLL_GREED
  -- are the client's own text (/dump, 2026-12-03); the rest are assumed to follow them.
  local H = "|HlootHistory:%d|h[Loot]|h: "
  LOOT_ROLL_NEED = H .. "%s has selected Need for: %s"
  LOOT_ROLL_NEED_SELF = H .. "You have selected Need for: %s"
  LOOT_ROLL_GREED = H .. "%s has selected Greed for: %s"
  LOOT_ROLL_GREED_SELF = H .. "You have selected Greed for: %s"
  LOOT_ROLL_PASSED = H .. "%s passed on: %s"
  LOOT_ROLL_PASSED_SELF = H .. "You passed on: %s"
  LOOT_ROLL_ROLLED_NEED = H .. "Need Roll - %d for %s by %s"
  LOOT_ROLL_ROLLED_GREED = H .. "Greed Roll - %d for %s by %s"
  LOOT_ROLL_WON = H .. "%s won: %s"
  LOOT_ROLL_YOU_WON = H .. "You won: %s"
  LOOT_ROLL_ALL_PASSED = H .. "Everyone passed on: %s"
  LOOT_ITEM = "%s receives loot: %s."
  LOOT_ITEM_SELF = "You receive loot: %s."

  C_PartyInfo = {
    GetLootMethod = function()
      local m = WOW.lootMethod or {}
      return m.method, m.party, m.raid
    end,
  }
  GetLootThreshold = function() return WOW.lootThreshold end
  GetNumLootItems = function() return #WOW.lootSlots end
  GetLootSlotLink = function(i) return WOW.lootSlots[i] or nil end

  local function metadata(addon, field)
    local entry = WOW.metadata[addon]
    return entry and entry[field]
  end
  C_AddOns = { GetAddOnMetadata = metadata }
  GetAddOnMetadata = metadata
end

function WOW.reset()
  for _, name in ipairs(namedFrames) do _G[name] = nil end
  namedFrames = {}
  for k in pairs(_G) do
    if type(k) == "string" and k:match("^SLASH_") then _G[k] = nil end
  end
  timers = {}
  timerSeq = 0
  WOW.now = 0
  WOW.frames = {}
  WOW.textures = 0
  WOW.badFonts = {}
  WOW.menu = nil
  WOW.tooltipForbidden = false
  WOW.sent = {}
  WOW.addonSent = {}
  WOW.addonPrefixes = {}
  WOW.printed = {}
  WOW.itemRefCalls = {}
  WOW.chatOpened = {}
  WOW.errors = {}
  WOW.secrets = {}
  WOW.items = {}
  WOW.rolls = {}
  WOW.metadata = { NeedSense = { Version = "test" } }
  WOW.unknownEvents = {}
  WOW.group = nil
  WOW.inspectable = {}
  WOW.specInfo = {}
  WOW.inspects = {}
  WOW.inspectsCleared = 0
  WOW.inCombat = false
  WOW.cursor = { 0, 0 }
  WOW.minimapScale = 1
  WOW.screen = { 1024, 768 } -- one unit is one pixel
  WOW.tooltip = { lines = {}, shown = false }
  WOW.zone = { name = "Desolace", continent = "Kalimdor" }
  WOW.epoch = 1796169600
  WOW.defaultPlayer = { unit = "player", guid = "Player-1-SELF", first = "Self", classToken = "WARRIOR", level = 60 }
  WOW.lootMethod = { method = "group" }
  WOW.lootThreshold = 2
  WOW.lootSlots = {}
  NeedSenseDB = nil
  Enum = nil
  EventRegistry = nil
  EllesmereUI, ElvUI = nil, nil
  defineGlobals()
end

-- WOW.useEventRegistry() -> EventRegistry: models the client's callback registry (the global
-- reset clears; call this in WOW.boot's prepare to model a client that has one). Only what the
-- loot recap link needs: EventRegistry:RegisterCallback(event, fn, owner) -> owner (a generated
-- number when owner is nil) and EventRegistry:TriggerEvent(event, ...), which calls each fn
-- registered for event, in order, as fn(owner, ...). WOW.registryCallbacks is
-- { [event] = { { fn = fn, owner = owner }, ... } }.
function WOW.useEventRegistry()
  local callbacks, seq = {}, 0
  WOW.registryCallbacks = callbacks
  EventRegistry = {
    RegisterCallback = function(_, event, fn, owner)
      if owner == nil then
        seq = seq + 1
        owner = seq
      end
      callbacks[event] = callbacks[event] or {}
      table.insert(callbacks[event], { fn = fn, owner = owner })
      return owner
    end,
    TriggerEvent = function(_, event, ...)
      for _, c in ipairs(callbacks[event] or {}) do c.fn(c.owner, ...) end
    end,
  }
  return EventRegistry
end

function WOW.cacheItem(link)
  WOW.items[link].cached = true
  WOW.fire("GET_ITEM_INFO_RECEIVED", tonumber(link:match("item:(%d+)")), true)
end

function WOW.boot(prepare)
  assert(WOW.tocFiles and #WOW.tocFiles > 0, "WOW.tocFiles not set (run via tests/run.lua game)")
  WOW.reset()
  if prepare then prepare() end
  local ns = {}
  for _, path in ipairs(WOW.tocFiles) do
    assert(loadfile(path))("NeedSense", ns)
  end
  NS = ns
  return ns
end

function WOW.fire(event, ...)
  local snapshot = {}
  for i, f in ipairs(WOW.frames) do snapshot[i] = f end
  for _, f in ipairs(snapshot) do
    local st = state[f]
    local onEvent = st.scripts.OnEvent
    if st.events[event] and onEvent then onEvent(f, event, ...) end
  end
end

function WOW.senderName(guid)
  local found
  for _, m in ipairs(WOW.group and WOW.group.members or {}) do
    if m.guid == guid then found = m end
  end
  if not found and WOW.defaultPlayer and WOW.defaultPlayer.guid == guid then found = WOW.defaultPlayer end
  if not found then return nil end
  if found.last and found.last ~= "" then return found.first .. " " .. found.last end
  return found.first
end

-- The earliest timer due by `limit` (ties: queue order), removed from the queue.
local function popDue(limit)
  local best
  for i, t in ipairs(timers) do
    if t.due <= limit and (not best or t.due < timers[best].due
      or (t.due == timers[best].due and t.seq < timers[best].seq)) then
      best = i
    end
  end
  if best then return table.remove(timers, best) end
end

function WOW.advance(sec)
  local target = WOW.now + sec
  local t = popDue(target)
  while t do
    WOW.now = t.due
    t.fn()
    t = popDue(target)
  end
  WOW.now = target
end

local function recorder(calls, name) return function(object, ...) table.insert(calls, { name, object, ... }) end end

function WOW.installEllesmere(opts)
  opts = opts or {}
  local host = { calls = {}, font = "Interface\\EUI\\Expressway.ttf", flags = "OUTLINE, SLUG", accent = { 0, 0.8, 0.6 } }
  local looks, onHide, pending, S = {}, {}, {}, { apiVersion = 4 }
  for _, name in ipairs({ "Shell", "Panel", "Inset", "Button", "EditBox", "Checkbox", "ScrollBar", "CloseButton" }) do
    if not (opts.without and opts.without[name]) then S[name] = recorder(host.calls, name) end
  end
  -- Its Button fades every texture the button has by then, except those it is told to keep.
  local button = S.Button
  S.Button = button and function(b)
    button(b)
    for _, region in ipairs(state[b].regions or {}) do
      if state[region].kind == "Texture" then region:SetAlpha(0) end
    end
  end
  S.GetAccentColor = function() return unpack(host.accent) end
  S.GetPanelColor = function() return 0.07, 0.07, 0.07, 1 end
  S.GetFont = function() return host.font, host.flags end
  S.OnLooksChanged = function(fn) table.insert(looks, fn) end
  host.S = S
  function host.looksChanged() for _, fn in ipairs(looks) do fn() end end
  function host.closeOptions() for _, fn in ipairs(onHide) do fn() end end
  function host.login() for _, fn in ipairs(pending) do fn(S) end end
  EllesmereUI = {
    RegisterSkin = function(name, fn)
      assert(name == "NeedSense", "register under the addon's folder name")
      if not opts.off then table.insert(pending, fn) end
    end,
    RegisterOnHide = function(_, fn) table.insert(onHide, fn) end,
    host = host,
  }
  return host
end

function WOW.installElvUI(opts)
  opts = opts or {}
  local host = { calls = {} }
  local S = {}
  for _, name in ipairs({ "HandlePortraitFrame", "HandleFrame", "HandleButton", "HandleCloseButton", "HandleEditBox",
    "HandleCheckBox", "HandleTrimScrollBar" }) do
    if not (opts.without and opts.without[name]) then
      S[name] = function(_, object, ...) table.insert(host.calls, { name, object, ... }) end
    end
  end
  host.E = {
    media = { normFont = "Interface\\ElvUI\\PTSansNarrow.ttf", rgbvaluecolor = { 0.1, 0.5, 0.8 },
      bordercolor = { 0, 0, 0 }, backdropcolor = { 0.1, 0.1, 0.1 }, backdropfadecolor = { 0.06, 0.06, 0.06, 0.8 } },
    GetModule = function(_, name) if name == "Skins" and not opts.noSkins then return S end end,
    UpdateMedia = function() end,
  }
  ElvUI = { host.E }
  return host
end

function WOW.login()
  WOW.fire("ADDON_LOADED", "NeedSense")
  if EllesmereUI then EllesmereUI.host.login() end
  WOW.fire("PLAYER_LOGIN")
  WOW.advance(0)
end

function WOW.slash(text)
  -- Like the client: leading whitespace skipped, one space after the command
  -- dropped, the rest passed as typed (trailing whitespace kept).
  local cmd, rest = text:match("^%s*(%S+)%s?(.*)$")
  if not cmd then return false end
  cmd = cmd:lower()
  for name, fn in pairs(SlashCmdList) do
    local n = 1
    while _G["SLASH_" .. name .. n] do
      if _G["SLASH_" .. name .. n]:lower() == cmd then
        fn(rest)
        return true
      end
      n = n + 1
    end
  end
  return false
end

WOW.reset()
