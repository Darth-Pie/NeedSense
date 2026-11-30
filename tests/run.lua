-- Test runner. Usage: lua5.1 tests/run.lua   (run from the repo root)
-- Later tasks may add an optional first argument (e.g. `probe`) to select a
-- different test directory; not implemented yet.

package.path = "tests/lib/?.lua;tests/?.lua;" .. package.path

local lu = require("luaunit")

-- Addon files loaded, in order, before the tests. Each later task appends its
-- own file here. Final intended order:
--   Data/Stats.lua, Data/Classes.lua, Data/Specs.lua,
--   Core/Defaults.lua, Core/Value.lua, Core/Gain.lua, Core/Eligibility.lua,
--   Core/LootSpec.lua, Core/Build.lua, Core/Rank.lua, Core/Format.lua,
--   Core/Reputation.lua
local CORE_FILES = {
}

local TEST_DIR = "tests/core"

NS = {}

for _, path in ipairs(CORE_FILES) do
  assert(loadfile(path))("NeedSense", NS)
end

local function listTests(dir)
  local files = {}
  local p = io.popen('ls "' .. dir .. '" 2>/dev/null')
  if p then
    for name in p:lines() do
      if name:match("^test_.*%.lua$") then files[#files + 1] = name end
    end
    p:close()
  end
  table.sort(files)
  return files
end

for _, name in ipairs(listTests(TEST_DIR)) do
  assert(loadfile(TEST_DIR .. "/" .. name))("NeedSense", NS)
end

os.exit(lu.LuaUnit.run())
