-- Test runner. Usage: lua5.1 tests/run.lua   (run from the repo root)
-- Probe mode: `lua5.1 tests/run.lua probe` loads tests/wowstub.lua, skips
-- CORE_FILES, and runs tests/probe/test_*.lua instead of tests/core/.

package.path = "tests/lib/?.lua;tests/?.lua;" .. package.path

local lu = require("luaunit")

-- Addon files loaded, in order, before the tests. Each later task appends its
-- own file here. Final intended order:
--   Data/Stats.lua, Data/Classes.lua, Data/Specs.lua,
--   Core/Defaults.lua, Core/Value.lua, Core/Fit.lua, Core/Gain.lua,
--   Core/Eligibility.lua, Core/LootSpec.lua, Core/Build.lua, Core/Evidence.lua,
--   Core/Rank.lua, Core/Format.lua, Core/Reputation.lua
local CORE_FILES = {
  "Data/Stats.lua",
  "Data/Classes.lua",
  "Data/Specs.lua",
  "Core/Defaults.lua",
  "Core/Value.lua",
  "Core/Fit.lua",
  "Core/Gain.lua",
  "Core/Eligibility.lua",
  "Core/LootSpec.lua",
  "Core/Build.lua",
  "Core/Evidence.lua",
  "Core/Rank.lua",
  "Core/Format.lua",
  "Core/Reputation.lua",
}

local PROBE_MODE = arg and arg[1] == "probe"
local TEST_DIR = PROBE_MODE and "tests/probe" or "tests/core"

NS = {}

if PROBE_MODE then
  assert(loadfile("tests/wowstub.lua"))()
else
  for _, path in ipairs(CORE_FILES) do
    assert(loadfile(path))("NeedSense", NS)
  end
end

-- Command used to list a directory, chosen by OS (Windows path is untested
-- in CI; package.config's first char is the directory separator).
local function listCommand(dir, isWindows)
  if isWindows then
    return 'dir /b "' .. dir:gsub("/", "\\") .. '" 2>nul'
  end
  return 'ls "' .. dir .. '" 2>/dev/null'
end

local function listTests(dir)
  local isWindows = package.config:sub(1, 1) == "\\"
  local files = {}
  local p = io.popen(listCommand(dir, isWindows))
  if p then
    for name in p:lines() do
      name = name:gsub("\r$", "")
      if name:match("^test_.*%.lua$") then files[#files + 1] = name end
    end
    p:close()
  end
  table.sort(files)
  return files
end

local testFiles = listTests(TEST_DIR)
if #testFiles == 0 then
  io.stderr:write("run.lua: no test files found in " .. TEST_DIR .. "\n")
  os.exit(1)
end

for _, name in ipairs(testFiles) do
  assert(loadfile(TEST_DIR .. "/" .. name))("NeedSense", NS)
end

-- LuaUnit would treat `probe` as a test name
if PROBE_MODE then arg[1] = nil end

os.exit(lu.LuaUnit.run())
