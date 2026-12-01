-- Fake WoW API for the game and UI tests (`lua5.1 tests/run.lua game`).
-- Each task grows it with the APIs its code calls (ruling P8).
--
-- Typical test:
--   function TestX:setUp() self.ns = WOW.boot() end   -- fresh state + fresh ns
--   ... WOW.fire("ADDON_LOADED", "NeedSense"); WOW.advance(1); assert on WOW.sent
--
-- WOW (the test's handle on the fake)
--   WOW.reset()            Clears everything below, re-creates every fake global
--                          (so a test may nil or replace one freely), sets
--                          NeedSenseDB = nil and the clock to 0.
--   WOW.boot() -> ns       WOW.reset(), then loads every WOW.tocFiles entry into a
--                          fresh namespace with ("NeedSense", ns), sets the global
--                          NS = ns and returns ns. Does NOT fire ADDON_LOADED.
--   WOW.tocFiles           TOC entries ("Core/Value.lua", ...), set by tests/run.lua.
--   WOW.fire(event, ...)   Calls OnEvent(frame, event, ...) on every frame that has
--                          `event` registered, in frame-creation order. Errors raised
--                          by a script propagate to the test (the fake hides nothing).
--   WOW.advance(sec)       Moves the clock forward by sec, running each due
--                          C_Timer.After callback in due order (ties: queue order)
--                          with GetTime() equal to its due time. Timers queued by a
--                          callback run too if due. WOW.advance(0) runs After(0, fn).
--   WOW.now                The fake clock (seconds), what GetTime() returns.
--   WOW.slash(text) -> bool  Dispatches "/cmd rest" as the client does: finds the
--                          SLASH_<NAME><n> global equal to "/cmd" (case-insensitive)
--                          and calls SlashCmdList[NAME](rest). false if none matches.
--   WOW.frames             Every frame created since the last reset, in order.
--   WOW.sent               { {msg=, chatType=, target=}, ... } from SendChatMessage
--                          and C_ChatInfo.SendChatMessage.
--   WOW.addonSent          { {prefix=, msg=, chatType=, target=}, ... } from
--                          C_ChatInfo.SendAddonMessage.
--   WOW.printed            Strings print() produced (args tostring'd, joined by " ").
--   WOW.errors             Errors passed to the function geterrorhandler() returns.
--   WOW.metadata           [addon][field] -> value for C_AddOns.GetAddOnMetadata and
--                          GetAddOnMetadata. Reset to { NeedSense = { Version = "test" } }.
--   WOW.realPrint          The real print, for debugging a test.
--   (LuaUnit keeps the real print on its own; tests/run.lua's header explains,
--   and documents RUNNER.tocFiles / RUNNER.listDir for test files.)
--
-- Globals defined (re-created by every reset)
--   CreateFrame(kind, name, parent) -> frame. A named frame is also set as the
--     global `name` (cleared on reset). Frames start shown. Methods:
--     RegisterEvent, UnregisterEvent, IsEventRegistered, UnregisterAllEvents,
--     SetScript, GetScript, Show / Hide (run OnShow / OnHide on a real change),
--     IsShown, SetPoint, SetSize, GetName, GetParent, CreateFontString,
--     CreateTexture. Font strings have SetText / GetText, Show / Hide / IsShown,
--     SetPoint. Textures have Show / Hide / IsShown, SetPoint, SetSize. On a frame,
--     font string or texture any other method whose name starts with a capital
--     letter is a no-op returning nothing; lowercase unknown keys are nil.
--   C_Timer.After(sec, fn), GetTime()
--   C_ChatInfo.SendChatMessage(msg, chatType, language, target),
--   SendChatMessage(msg, chatType, language, target),
--   C_ChatInfo.SendAddonMessage(prefix, msg, chatType, target) -> 0
--   print(...)              captured into WOW.printed
--   geterrorhandler()       -> function(err) that appends err to WOW.errors
--   SlashCmdList            {} (SLASH_* globals are cleared on reset)
--   C_AddOns.GetAddOnMetadata(addon, field), GetAddOnMetadata(addon, field)
--   NeedSenseDB             nil after reset; tests set it before ADDON_LOADED.

WOW = {}
WOW.realPrint = print
WOW.tocFiles = WOW.tocFiles or {}

local namedFrames = {}
local timers = {}
local timerSeq = 0

-- Any capitalised method nobody defined is a no-op; lowercase keys stay nil.
local NOOP_META = {
  __index = function(_, k)
    if type(k) == "string" and k:match("^%u") then return function() end end
  end,
}

local function addVisibility(obj)
  obj.shown = true
  function obj:Show() self.shown = true end
  function obj:Hide() self.shown = false end
  function obj:IsShown() return self.shown end
  function obj:SetPoint(...) self._point = { ... } end
end

local function makeFontString(parent, name, layer)
  local fs = { kind = "FontString", name = name, layer = layer, parent = parent }
  addVisibility(fs)
  function fs:SetText(text) self._text = text end
  function fs:GetText() return self._text end
  return setmetatable(fs, NOOP_META)
end

local function makeTexture(parent, name, layer)
  local tex = { kind = "Texture", name = name, layer = layer, parent = parent }
  addVisibility(tex)
  function tex:SetSize(w, h) self._width, self._height = w, h end
  return setmetatable(tex, NOOP_META)
end

local function makeFrame(kind, name, parent)
  local f = { kind = kind, name = name, parent = parent, events = {}, scripts = {}, shown = true }
  function f:RegisterEvent(event) self.events[event] = true end
  function f:UnregisterEvent(event) self.events[event] = nil end
  function f:IsEventRegistered(event) return self.events[event] == true end
  function f:UnregisterAllEvents() self.events = {} end
  function f:SetScript(kind_, fn) self.scripts[kind_] = fn end
  function f:GetScript(kind_) return self.scripts[kind_] end
  function f:Show()
    local was = self.shown
    self.shown = true
    if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function f:Hide()
    local was = self.shown
    self.shown = false
    if was and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function f:IsShown() return self.shown end
  function f:SetPoint(...) self._point = { ... } end
  function f:SetSize(w, h) self._width, self._height = w, h end
  function f:GetName() return self.name end
  function f:GetParent() return self.parent end
  function f:CreateFontString(fsName, layer) return makeFontString(self, fsName, layer) end
  function f:CreateTexture(texName, layer) return makeTexture(self, texName, layer) end
  setmetatable(f, NOOP_META)
  WOW.frames[#WOW.frames + 1] = f
  if name then
    _G[name] = f
    namedFrames[#namedFrames + 1] = name
  end
  return f
end

local function defineGlobals()
  CreateFrame = makeFrame

  C_Timer = {
    After = function(sec, fn)
      timerSeq = timerSeq + 1
      timers[#timers + 1] = { due = WOW.now + sec, seq = timerSeq, fn = fn }
    end,
  }
  GetTime = function() return WOW.now end

  local function sendChat(msg, chatType, _, target)
    WOW.sent[#WOW.sent + 1] = { msg = msg, chatType = chatType, target = target }
  end
  SendChatMessage = sendChat
  C_ChatInfo = {
    SendChatMessage = sendChat,
    SendAddonMessage = function(prefix, msg, chatType, target)
      WOW.addonSent[#WOW.addonSent + 1] = { prefix = prefix, msg = msg, chatType = chatType, target = target }
      return 0
    end,
  }

  print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    WOW.printed[#WOW.printed + 1] = table.concat(parts, " ")
  end

  local function recordError(err) WOW.errors[#WOW.errors + 1] = err end
  geterrorhandler = function() return recordError end

  SlashCmdList = {}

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
  WOW.sent = {}
  WOW.addonSent = {}
  WOW.printed = {}
  WOW.errors = {}
  WOW.metadata = { NeedSense = { Version = "test" } }
  NeedSenseDB = nil
  defineGlobals()
end

function WOW.boot()
  WOW.reset()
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
    local onEvent = f.scripts.OnEvent
    if f.events[event] and onEvent then onEvent(f, event, ...) end
  end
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

function WOW.slash(text)
  local cmd, rest = text:match("^(%S+)%s*(.-)%s*$")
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
