-- Test runner. Usage: lua5.1 tests/run.lua [mode]   (run from the repo root)
-- Modes:
--   (none)    loads the Data/ and Core/ entries of NeedSense.toc and runs
--             tests/core/test_*.lua (the engine on hand-written fixtures).
--   realdata  loads the same files and runs tests/realdata/test_*.lua, which
--             judge with the generated Data/ (NS.Data) instead of F.data.
--   game      loads tests/wow/fake.lua (the fake WoW API), then every TOC
--             entry (via WOW.boot()), and runs tests/game/test_*.lua.
--   probe     loads tests/wowstub.lua, no addon files, and runs
--             tests/probe/test_*.lua.
-- NeedSense.toc is the single source of load order.
-- Globals this runner defines for test files:
--   RUNNER.tocFiles()             the TOC's file lines in load order, `\` -> `/`
--   RUNNER.listDir(dir, pattern)  sorted names in dir matching a Lua pattern
--                                 (Windows `dir /b` or Unix `ls`; {} if missing)
-- LuaUnit is loaded with its own environment whose `print` is the real one,
-- so it still reports when game mode's fake replaces the global `print`.

package.path = "tests/lib/?.lua;tests/?.lua;" .. package.path

-- LuaUnit reports through `print`. Game mode's fake replaces the global
-- `print` to capture addon output, so LuaUnit gets its own environment whose
-- `print` stays the real one.
do
  local env = setmetatable({ print = print }, { __index = _G, __newindex = _G })
  local chunk = assert(loadfile("tests/lib/luaunit.lua"))
  setfenv(chunk, env)
  package.loaded.luaunit = chunk("luaunit")
end
local lu = require("luaunit")

local TOC_PATH = "NeedSense.toc"

-- The TOC's file lines in load order, with WoW's `\` converted to `/`.
local function tocFiles()
  local f = assert(io.open(TOC_PATH, "r"))
  local files = {}
  for line in f:lines() do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  f:close()
  return files
end

-- Command used to list a directory, chosen by OS (Windows path is untested
-- in CI; package.config's first char is the directory separator).
local function listCommand(dir, isWindows)
  if isWindows then
    return 'dir /b "' .. dir:gsub("/", "\\") .. '" 2>nul'
  end
  return 'ls "' .. dir .. '" 2>/dev/null'
end

-- Sorted names in `dir` matching the Lua `pattern`; {} for a missing dir.
local function listDir(dir, pattern)
  local isWindows = package.config:sub(1, 1) == "\\"
  local files = {}
  local p = io.popen(listCommand(dir, isWindows))
  if p then
    for name in p:lines() do
      name = name:gsub("\r$", "")
      if name:match(pattern) then files[#files + 1] = name end
    end
    p:close()
  end
  table.sort(files)
  return files
end

RUNNER = { tocFiles = tocFiles, listDir = listDir }

local MODE = arg and arg[1]
local PROBE_MODE = MODE == "probe"
local REALDATA_MODE = MODE == "realdata"
local GAME_MODE = MODE == "game"
local TEST_DIR = PROBE_MODE and "tests/probe" or REALDATA_MODE and "tests/realdata"
  or GAME_MODE and "tests/game" or "tests/core"

NS = {}

if PROBE_MODE then
  assert(loadfile("tests/wowstub.lua"))()
elseif GAME_MODE then
  assert(loadfile("tests/wow/fake.lua"))()
  WOW.tocFiles = tocFiles()
  NS = WOW.boot()
else
  for _, path in ipairs(tocFiles()) do
    if path:match("^Data/") or path:match("^Core/") then
      assert(loadfile(path))("NeedSense", NS)
    end
  end
end

local testFiles = listDir(TEST_DIR, "^test_.*%.lua$")
if #testFiles == 0 then
  io.stderr:write("run.lua: no test files found in " .. TEST_DIR .. "\n")
  os.exit(1)
end

for _, name in ipairs(testFiles) do
  if GAME_MODE then
    -- no namespace: game tests use the fresh one WOW.boot() returns
    assert(loadfile(TEST_DIR .. "/" .. name))()
  else
    assert(loadfile(TEST_DIR .. "/" .. name))("NeedSense", NS)
  end
end

-- LuaUnit would treat the mode as a test name
if PROBE_MODE or REALDATA_MODE or GAME_MODE then arg[1] = nil end

os.exit(lu.LuaUnit.run())
