-- Minimal WoW API stub so probe/NeedSenseProbe/Probe.lua can load under plain Lua 5.1.
-- Probe code reaches every other API (C_ChatInfo, C_Item, ...) via pcall/existence checks.
stub = { unknownEvents = {}, frames = {} }

function CreateFrame()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(name)
    if stub.unknownEvents[name] then
      error("Attempt to register unknown event \"" .. tostring(name) .. "\"", 2)
    end
    self.events[name] = true
  end
  function f:SetScript(kind, fn) self.scripts[kind] = fn end
  function f:UnregisterAllEvents() self.events = {} end
  stub.frames[#stub.frames + 1] = f
  return f
end

SlashCmdList = {}
-- print is left as the real one (LuaUnit reports through it); tests mute it themselves.
time = os.time
function GetBuildInfo() return "x", "1", "d", 120100 end
