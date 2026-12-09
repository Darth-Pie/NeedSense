local lu = require("luaunit")

-- What the release zip holds. The BigWigs packager copies the checkout's files except dot
-- paths and the paths in .pkgmeta's ignore list (packager wiki, "Ignoring files or folders"),
-- and it adds a changelog. These tests model that on the checkout, so a new folder that is not
-- part of the addon fails here until it is ignored. The packager itself does not run here:
-- .github/workflows/release.yml builds the real zip and checks it before any upload.
TestPackage = {}

local function read(path)
  local f = assert(io.open(path, "rb"), path .. " is missing")
  local text = f:read("*a")
  f:close()
  return (text:gsub("\r\n", "\n"))
end

-- .pkgmeta as far as this project uses it: `package-as: Name`, an `ignore:` list and
-- `manual-changelog:` with `filename:` and `markup-type:` under it.
local function pkgmeta()
  local meta, section = { ignore = {} }, nil
  for line in read(".pkgmeta"):gmatch("[^\n]+") do
    local key, value = line:match("^([%w%-]+):%s*(.-)%s*$")
    if key then
      section = key
      if key == "package-as" then meta.packageAs = value end
      if key == "manual-changelog" and value ~= "" then meta.changelog = value end
    elseif line:match("^%S") then
      section = nil -- a comment at column 0 ends a list
    elseif section == "ignore" then
      local entry = line:match("^%s+%-%s+(.-)%s*$")
      if entry then meta.ignore[#meta.ignore + 1] = entry end
    elseif section == "manual-changelog" then
      local k, v = line:match("^%s+([%w%-]+):%s*(.-)%s*$")
      if k == "filename" then meta.changelog = v end
      if k == "markup-type" then meta.changelogMarkup = v end
    end
  end
  return meta
end

-- The files a commit of the checkout as it stands would hold: tracked ones, plus new ones
-- git does not ignore. The packager skips untracked files, so a new file ships only once it
-- is committed; in CI the two lists are the same.
local function checkoutFiles()
  local p = assert(io.popen("git ls-files --cached --others --exclude-standard"))
  local files = {}
  for line in p:lines() do
    line = line:gsub("\r$", "")
    if line ~= "" then files[#files + 1] = line end
  end
  p:close()
  return files
end

local function ignored(path, meta)
  for part in path:gmatch("[^/]+") do
    if part:sub(1, 1) == "." then return true end
  end
  for _, entry in ipairs(meta.ignore) do
    if path == entry or path:sub(1, #entry + 1) == entry .. "/" then return true end
  end
  return false
end

-- Every file the zip is meant to hold: the TOC and what it lists, the pictures the Lua
-- loads, the two licence files and the changelog.
local MEDIA = {
  "icon.tga", "fill4.tga", "fill8.tga", "ring4.tga", "ring8.tga", "dropdown.tga",
  "icons/copy.tga", "icons/die.tga", "icons/group.tga", "icons/hide.tga",
  "icons/info.tga", "icons/loot.tga", "icons/post.tga", "icons/test.tga",
}

local function wantedFiles()
  local wanted = {
    ["NeedSense.toc"] = true, ["LICENSE"] = true, ["THIRD-PARTY-NOTICES.txt"] = true, ["CHANGELOG.md"] = true,
  }
  for _, path in ipairs(RUNNER.tocFiles()) do wanted[path] = true end
  for _, name in ipairs(MEDIA) do wanted["Media/" .. name] = true end
  return wanted
end

local function packagedFiles()
  local meta, files = pkgmeta(), checkoutFiles()
  lu.assertTrue(#files > 0, "git ls-files listed nothing: this test needs a git checkout")
  local packaged = {}
  for _, path in ipairs(files) do
    if not ignored(path, meta) then packaged[#packaged + 1] = path end
  end
  return packaged
end

function TestPackage:test_ignore_entries_are_plain_paths()
  local meta = pkgmeta()
  lu.assertEquals(meta.packageAs, "NeedSense")
  lu.assertTrue(#meta.ignore > 0)
  for _, entry in ipairs(meta.ignore) do
    -- ignored() knows paths only: a glob, a quote or a trailing comment would be misread
    lu.assertNil(entry:find("[^%w%._/%-]"), ".pkgmeta ignore entry is not a plain path: " .. entry)
  end
end

function TestPackage:test_zip_holds_the_addon_and_nothing_else()
  local wanted, seen = wantedFiles(), {}
  for _, path in ipairs(packagedFiles()) do
    seen[path] = true
    lu.assertTrue(wanted[path] == true, path .. " would ship in the zip: add it to the .pkgmeta ignore list")
  end
  for path in pairs(wanted) do
    lu.assertTrue(seen[path] == true, path .. " must ship in the zip")
  end
end

-- Without a manual changelog the packager writes CHANGELOG.md itself, from the full text of
-- every commit since the last tag, puts it in the zip and sends it to each store page. The
-- changelog is written by hand, and has an entry for the version the TOC names.
function TestPackage:test_changelog_is_written_by_hand()
  local meta = pkgmeta()
  lu.assertEquals(meta.changelog, "CHANGELOG.md")
  lu.assertEquals(meta.changelogMarkup, "markdown")
  local text = read("CHANGELOG.md")
  lu.assertTrue(#text > 100)
  local version = read("NeedSense.toc"):match("## Version: ([^\n]+)")
  lu.assertNotNil(version)
  lu.assertNotNil(text:find("## " .. version, 1, true), "CHANGELOG.md has no entry for version " .. version)
end

-- The owner's rule: nothing that names an AI tool leaves this PC in a release.
function TestPackage:test_no_packaged_file_names_an_ai_tool()
  local marks = { "claude", "anthropic", "co%-authored%-by", "generated with" }
  local checked = 0
  for _, path in ipairs(packagedFiles()) do
    if not path:match("%.tga$") then
      local lower = read(path):lower()
      checked = checked + 1
      for _, mark in ipairs(marks) do
        lu.assertNil(lower:find(mark), path .. " holds '" .. mark:gsub("%%", "") .. "'")
      end
    end
  end
  lu.assertTrue(checked > 30)
end

-- Data/Specs.lua is generated from Pawn Forever's weights (MIT). statdata/ stays out of the
-- zip, so the copyright line and the permission text ship in THIRD-PARTY-NOTICES.txt.
function TestPackage:test_notices_carry_the_pawn_forever_licence_whole()
  local notices = read("THIRD-PARTY-NOTICES.txt")
  local licence = read("statdata/pawn-forever/LICENSE"):gsub("%s+$", "")
  lu.assertTrue(#licence > 500)
  lu.assertNotNil(notices:find(licence, 1, true),
    "THIRD-PARTY-NOTICES.txt must hold statdata/pawn-forever/LICENSE word for word")
  lu.assertStrContains(notices, "Pawn Forever")
  lu.assertStrContains(notices, "https://github.com/turlockmike/pawn-forever")
  lu.assertStrContains(notices, "Data/Specs.lua")
end

function TestPackage:test_luaunit_licence_sits_beside_the_library()
  local licence = read("tests/lib/LICENSE.txt")
  lu.assertStrContains(licence, "Copyright (c) 2005-2018, Philippe Fremy")
  lu.assertStrContains(licence, "Redistributions of source code must retain the above copyright notice")
  lu.assertEquals(#licence, 1375) -- the length of upstream's LICENSE.txt when it was copied (2026-12-06)
end
