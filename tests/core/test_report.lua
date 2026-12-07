local lu = require("luaunit")
local F = require("fixtures")

TestReport = {}

local R = function() return NS.Report end

-- Items for the gear and totals tests: only `link` and `stats` matter here.
local function gear(link, stats)
  return F.item({ link = link, stats = stats or {} })
end

local SHOULDER = "|cff1eff00|Hitem:15210:1900:0:0:0:0:-87:0:60|h[Raider's Shoulders]|h|r"
local PANTS = "|Hitem:6540::::::::60:::::|h[Willow Pants]|h"

-- Three players: gear on two, one empty slot, a negative suffix in the gear, a
-- guessed spec, a gain of 12.5. Every number is at the data line's precision
-- (one decimal), so the round trip is exact.
local function sampleReport()
  local a = R().GearCode({ SHOULDER = gear(SHOULDER), FEET = gear(PANTS) })
  local ta = R().Totals({ SHOULDER = gear(SHOULDER, { STA = 5, SPELL_DAMAGE = 12.5 }),
                          FEET = gear(PANTS, { STA = 2, SPI = -3 }) })
  return {
    addon = "0.9.1", weights = "2026-12-01", build = "62258",
    item = "item:15210:1900:0:0:0:0:-87:1234:60", slot = "SHOULDER",
    stats = { STA = 7, SPELL_DAMAGE = 12.5, MP5 = -2.5 },
    unread = 1, token = "k7x2q",
    players = {
      { n = 1, class = "MAGE", specId = "MAGE_FROST", source = "talents", gain = 12.5, buildGain = 14.1,
        canUse = true, emptySlot = false, choice = "need", roll = 87, won = true,
        inspected = true, stale = false, gear = a, totals = ta },
      { n = 2, class = "WARLOCK", specId = "WARLOCK_AFFLICTION", source = "user", gain = -3.2,
        canUse = true, emptySlot = false, choice = "greed", roll = 12, won = false,
        inspected = true, stale = true, gear = R().GearCode({ HEAD = gear(PANTS) }) },
      { n = 3, class = "PRIEST", canUse = true, emptySlot = true, inspected = false, stale = false,
        gear = R().GearCode({}) },
    },
  }
end

function TestReport:test_repo_is_the_remote_spelling()
  lu.assertEquals(R().REPO, "https://github.com/Darth-Pie/NeedSense")
end

function TestReport:test_report_defaults()
  local d = NS.Defaults
  lu.assertEquals({ d.reportPastRuns, d.reportPastDays, d.reportDailyCap, d.reportUrlMax, d.reportReasonMax,
    d.reportTopPlayers }, { 5, 7, 20, 7500, 200, 10 })
end

function TestReport:test_encode_keeps_unreserved_and_escapes_the_rest()
  lu.assertEquals(R().Encode("Az09-._~"), "Az09-._~")
  lu.assertEquals(R().Encode("a b&c#d%e+f'g"), "a%20b%26c%23d%25e%2Bf%27g")
  lu.assertEquals(R().Encode("\195\169"), "%C3%A9") -- e acute, UTF-8 bytes
end

function TestReport:test_check_is_stable_and_sensitive()
  lu.assertEquals(R().Check("NSR1"), R().Check("NSR1"))
  lu.assertNotEquals(R().Check("NSR1 a=1"), R().Check("NSR1 a=2"))
  lu.assertStrMatches(R().Check("anything"), "[0-9a-z]+")
  lu.assertStrMatches(R().Check(string.rep("\255", 5000)), "[0-9a-z]+") -- no overflow on long high bytes
end

function TestReport:test_check_is_the_documented_hash()
  -- base 131, modulo 2147483647, base 36: "a" is 97 and "ab" is 97 * 131 + 98 = 12805 = "9vp" in base 36.
  lu.assertEquals(R().Check("a"), "2p")
  lu.assertEquals(R().Check("ab"), "9vp")
  lu.assertEquals(R().Check(""), "0")
end

function TestReport:test_item_code_keeps_id_enchant_suffix()
  lu.assertEquals(R().ItemCode(SHOULDER), "15210.e1900.s-87")
  lu.assertEquals(R().ItemCode(PANTS), "6540")
  lu.assertEquals(R().ItemCode("|Hitem:15210:0:0:0:0:0:-87:1234:60|h[Raider's Shoulders]|h"), "15210.s-87.u1234")
  lu.assertEquals(R().ItemCode("|Hitem:6540:0:0:0:0:0:0:999:60|h[Willow Pants]|h"), "6540") -- unique kept only with a suffix
  lu.assertEquals(R().ItemCode("|Hitem:6540|h[Willow Pants]|h"), "6540")
  lu.assertNil(R().ItemCode("not a link"))
  lu.assertNil(R().ItemCode("|Hitem:|h[x]|h"))
end

function TestReport:test_gear_code_runs_in_slot_order_with_empty_slots()
  local code = R().GearCode({ FEET = gear(PANTS), HEAD = gear(SHOULDER) })
  -- HEAD NECK SHOULDER BACK CHEST WRIST HANDS WAIST LEGS FEET FINGER1 FINGER2 TRINKET1 TRINKET2 MAINHAND OFFHAND RANGED
  lu.assertEquals(code, "15210.e1900.s-87" .. string.rep("_", 9) .. "6540" .. string.rep("_", 7))
  lu.assertEquals(R().GearCode({}), string.rep("_", 16))
  -- RANGED is the last slot; an item with no link reads as an empty slot.
  lu.assertEquals(R().GearCode({ RANGED = gear(PANTS), TRINKET2 = F.item({ link = nil }) }),
    string.rep("_", 16) .. "6540")
end

function TestReport:test_totals_sum_every_equipped_item_and_parse_back()
  local s = R().Totals({ HEAD = F.item({ stats = { STR = 10, STA = 5, MP5 = 2 } }),
                         FEET = F.item({ stats = { STR = 2.25, SPI = -3 } }) })
  lu.assertStrMatches(s, "[A-Za-z0-9._~-]*")
  lu.assertEquals(R().ParseTotals(s), { STR = 12.3, STA = 5, MP5 = 2, SPI = -3 }) -- 12.25 rounds half up
end

function TestReport:test_totals_keys_with_digits_and_underscores_and_empty()
  local s = R().Totals({ HEAD = F.item({ stats = { SPELL_DAMAGE = 30, MP5 = 4, FIRE_RES2 = -1.5 } }) })
  lu.assertEquals(s, "FIRE_RES2~-1.5_MP5~4_SPELL_DAMAGE~30") -- keys sorted
  lu.assertEquals(R().ParseTotals(s), { SPELL_DAMAGE = 30, MP5 = 4, FIRE_RES2 = -1.5 })
  lu.assertEquals(R().Totals({}), "")
  lu.assertEquals(R().ParseTotals(""), {})
  lu.assertNil(R().ParseTotals("garbage"))
end

function TestReport:test_data_line_round_trips_and_carries_its_check()
  local r = sampleReport()
  local line = R().DataLine(r)
  lu.assertStrMatches(line, "^NSR1.*")
  lu.assertEquals(R().Decode(line), r)
end

function TestReport:test_data_line_round_trips_text_that_holds_the_separators()
  local r = sampleReport()
  r.token = "a!b;c,d%e f~g"
  r.players[1].class = "!;,"
  local back = R().Decode(R().DataLine(r))
  lu.assertEquals(back, r)
end

function TestReport:test_data_line_costs_only_its_separators_and_escapes_when_encoded_again()
  local r = sampleReport()
  r.item = "itemx" -- no colons: nothing but the separators is reserved
  local line = R().DataLine(r)
  lu.assertEquals(R().Encode(line):len() - line:len(), 2 * select(2, line:gsub("[!;,]", "")))
end

function TestReport:test_empty_strings_read_back_as_nil()
  local r = sampleReport()
  r.players[1].totals = ""
  local back = R().Decode(R().DataLine(r))
  lu.assertNil(back.players[1].totals)
end

function TestReport:test_decode_refuses_an_edited_line()
  local line = R().DataLine(sampleReport())
  local edited = line:gsub("12%.5", "42.5", 1) -- one gain changed by hand (sampleReport has a 12.5)
  lu.assertNotEquals(edited, line)
  local r, err = R().Decode(edited)
  lu.assertNil(r)
  lu.assertEquals(err, "check")
end

function TestReport:test_decode_refuses_lines_that_are_not_data_lines()
  local r, err = R().Decode("hello")
  lu.assertNil(r)
  lu.assertEquals(err, "format")
  -- A line with a valid check over a body of the wrong shape.
  local body = "NSR1!a!b"
  r, err = R().Decode(body .. "!" .. R().Check(body))
  lu.assertNil(r)
  lu.assertEquals(err, "format")
  r, err = R().Decode(nil)
  lu.assertNil(r)
  lu.assertEquals(err, "format")
end
