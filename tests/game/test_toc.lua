local lu = require("luaunit")

TestToc = {}

local DIRS = { "Data", "Core", "Game", "UI" }

local function readToc()
  local f = assert(io.open("NeedSense.toc", "r"))
  local text = f:read("*a")
  f:close()
  return text
end

function TestToc:test_toc_lists_every_lua_file_once()
  local counts = {}
  for _, path in ipairs(RUNNER.tocFiles()) do
    counts[path] = (counts[path] or 0) + 1
  end
  local onDisk = {}
  for _, dir in ipairs(DIRS) do
    for _, name in ipairs(RUNNER.listDir(dir, "%.lua$")) do
      onDisk[#onDisk + 1] = dir .. "/" .. name
    end
  end
  lu.assertTrue(#onDisk > 0)
  for _, path in ipairs(onDisk) do
    lu.assertEquals(counts[path], 1, path .. " must appear in NeedSense.toc exactly once")
  end
  -- and the TOC names nothing that is not on disk
  local known = {}
  for _, path in ipairs(onDisk) do known[path] = true end
  for path in pairs(counts) do
    lu.assertTrue(known[path], "NeedSense.toc lists missing file " .. path)
  end
end

function TestToc:test_toc_header()
  local lines = {}
  for line in readToc():gmatch("[^\r\n]+") do lines[line] = true end
  lu.assertTrue(lines["## Interface: 16001"])
  lu.assertTrue(lines["## SavedVariables: NeedSenseDB"])
  lu.assertTrue(lines["## IconTexture: Interface/AddOns/NeedSense/Media/icon.tga"])
  local icon = assert(io.open("Media/icon.tga", "rb"), "Media/icon.tga is missing")
  icon:close()
end

function TestToc:test_toc_order_is_data_core_game_ui()
  local rank = { Data = 1, Core = 2, Game = 3, UI = 4 }
  local last = 0
  for _, path in ipairs(RUNNER.tocFiles()) do
    local r = rank[path:match("^(%w+)/")]
    lu.assertNotNil(r, path)
    lu.assertTrue(r >= last, path .. " is out of Data/Core/Game/UI order")
    last = r
  end
end

function TestToc:test_toc_uses_backslashes()
  -- WoW expects `\`; the runner converts them for the tests
  for line in readToc():gmatch("[^\r\n]+") do
    if not line:match("^#") and line:match("%S") then
      lu.assertNil(line:find("/", 1, true), line)
    end
  end
end

local function leWord(s, at) return s:byte(at) + s:byte(at + 1) * 256 end

function TestToc:test_small_icons_exist()
  for _, name in ipairs({ "die", "group", "test", "hide", "info", "loot", "post", "copy" }) do
    local path = "Media/icons/" .. name .. ".tga"
    local f = assert(io.open(path, "rb"), path .. " is missing")
    local head = f:read(18)
    f:close()
    lu.assertEquals(#head, 18, path)
    lu.assertEquals(head:byte(3), 2, path .. " image type") -- uncompressed true colour
    lu.assertEquals(leWord(head, 13), 32, path .. " width")
    lu.assertEquals(leWord(head, 15), 32, path .. " height")
    lu.assertEquals(head:byte(17), 32, path .. " bits per pixel")
  end
end
