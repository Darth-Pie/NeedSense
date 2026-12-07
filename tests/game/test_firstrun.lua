local lu = require("luaunit")

-- The first-login notice (UI review C1): before NeedSense posts anything under the player's
-- name it says so once, to the player only, with the way to stop it. The store is
-- NeedSenseDB.noticeSeen; its only writer is Announce.FirstRunNotice (PLAYER_LOGIN).
TestFirstRun = {}

local SELF, PEER = "Player-1-0000B", "Player-1-0000A"

-- A login with `saved` as what the client read from disk (nil: a fresh install).
local function login(saved)
  local ns = WOW.boot(function() NeedSenseDB = saved end)
  WOW.fire("ADDON_LOADED", "NeedSense")
  WOW.fire("PLAYER_LOGIN")
  return ns
end

local function notices()
  local out = {}
  for _, line in ipairs(WOW.printed) do
    if line:find("group chat", 1, true) and line:find("/ns announce", 1, true) then out[#out + 1] = line end
  end
  return out
end

-- The notice's own words: what ns.Print put after the icon and the coloured name.
local function words(line)
  local text = line:match("NeedSense|r (.*)$")
  lu.assertNotNil(text, line)
  return text
end

function TestFirstRun:test_first_login_prints_the_notice_to_the_player_only()
  login(nil)
  local shown = notices()
  lu.assertEquals(#shown, 1)
  lu.assertStrContains(shown[1], "under your name")
  lu.assertStrContains(shown[1], "/ns announce off")
  lu.assertStrContains(shown[1], "minimap button")
  lu.assertNil(words(shown[1]):find("|", 1, true)) -- no escape character anywhere in the text
  lu.assertEquals(NeedSenseDB.noticeSeen, true)
  lu.assertEquals(#WOW.sent, 0) -- the notice is local: nothing went to a chat channel
  -- Posting is untouched. This test fires the roster event after PLAYER_LOGIN, which is the
  -- order the client is assumed to use; the intro then goes out introDelaySec after joining.
  WOW.group = { raid = false, members = {
    { unit = "player", guid = SELF, first = "Self", classToken = "WARRIOR", level = 60, leader = true },
    { unit = "party1", guid = PEER, first = "Zed", classToken = "WARRIOR", level = 60, leader = false },
  } }
  WOW.fire("GROUP_ROSTER_UPDATE")
  WOW.advance(3)
  lu.assertEquals(#WOW.sent, 1)
  lu.assertStrContains(WOW.sent[1].msg, "Loot advice on")
  lu.assertEquals(#notices(), 1)
end

function TestFirstRun:test_the_next_login_is_silent()
  login(nil)
  local saved = NeedSenseDB -- what the client writes to disk at logout
  lu.assertEquals(saved.noticeSeen, true)
  login(saved)
  lu.assertEquals(#notices(), 0)
  lu.assertEquals(NeedSenseDB.noticeSeen, true)
end

function TestFirstRun:test_saved_data_from_an_older_version_still_gets_the_notice()
  login({ settings = { recapBossNotice = false }, minimap = { angle = 200, hidden = false } })
  lu.assertEquals(#notices(), 1)
  lu.assertEquals(NeedSenseDB.noticeSeen, true)
  lu.assertEquals(NeedSenseDB.minimap.angle, 200) -- nothing else in the saved table changes
  lu.assertEquals(NeedSenseDB.settings.recapBossNotice, false)
  lu.assertNil(NeedSenseDB.settings.announce)
end

-- The reputation notice (reputation tracker design 6.5): once per saved file, after the posting notice.
local REP_TEXT = "NeedSense keeps a private 90-day record of Need rolls it judges unfair, and warns only you when "
  .. "one of those players groups with you. /ns rep off stops it; /ns rep clear deletes it."

local function repNotices()
  local out = {}
  for i, line in ipairs(WOW.printed) do
    if line:find("private 90-day record", 1, true) then out[#out + 1] = { index = i, line = line } end
  end
  return out
end

function TestFirstRun:test_fresh_file_gets_both_notices_in_order()
  login(nil)
  local rep, posting = repNotices(), notices()
  lu.assertEquals(#rep, 1)
  lu.assertEquals(#posting, 1)
  -- ns.Print puts the "NeedSense" prefix on the line and drops a leading "NeedSense" of the text
  lu.assertEquals("NeedSense " .. words(rep[1].line), REP_TEXT)
  lu.assertEquals(#WOW.printed, 2)
  lu.assertStrContains(WOW.printed[1], "group chat")
  lu.assertEquals(rep[1].index, 2, "the reputation notice comes after the posting notice")
  lu.assertEquals(NeedSenseDB.repNoticeSeen, true)
  lu.assertEquals(#WOW.sent, 0)
  lu.assertEquals(#WOW.addonSent, 0)
end

-- Review Focus 3: a file written by the build before the tracker, with the removed warnPublic setting in it.
function TestFirstRun:test_old_file_with_warnpublic_gets_only_the_new_notice()
  login({ noticeSeen = true, settings = { warnPublic = true } })
  lu.assertEquals(#WOW.errors, 0)
  lu.assertEquals(#notices(), 0)
  lu.assertEquals(#repNotices(), 1)
  lu.assertEquals(#WOW.printed, 1)
  lu.assertEquals(NeedSenseDB.repNoticeSeen, true)
  lu.assertEquals(NeedSenseDB.noticeSeen, true)
  lu.assertEquals(NeedSenseDB.settings.warnPublic, true) -- nothing else in the saved table changes
  lu.assertNil(NeedSenseDB.settings.reputation)
end

function TestFirstRun:test_the_second_login_gets_neither_notice()
  login(nil)
  local saved = NeedSenseDB
  login(saved)
  lu.assertEquals(#repNotices(), 0)
  lu.assertEquals(#notices(), 0)
  lu.assertEquals(#WOW.printed, 0)
end

function TestFirstRun:test_with_posting_off_it_says_how_to_turn_it_on()
  login({ settings = { announce = false } })
  local shown = notices()
  lu.assertEquals(#shown, 1)
  lu.assertNil(shown[1]:find("under your name", 1, true))
  lu.assertStrContains(shown[1], "not posting")
  lu.assertNil(words(shown[1]):find("|", 1, true))
  lu.assertStrContains(shown[1], "/ns announce on")
  lu.assertEquals(NeedSenseDB.noticeSeen, true)
  lu.assertEquals(NeedSenseDB.settings.announce, false)
end
