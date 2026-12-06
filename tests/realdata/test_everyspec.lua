local lu = require("luaunit")
local H = require("realdata.helpers")
local Oracle = require("core.everyspec_oracle")

-- Design 6.1 on the generated data: every spec has no sources and medium
-- agreement, so every rule-1 reading takes the fallback path with the margin
-- closeMarginPts x 1.5 (ruling 2). The judge must give the oracle's answer
-- there as on the fixtures.
TestRealEverySpec = {}

-- 120 seeded groups of 2 to 4 players, every user tried as roller. As in the
-- core test, the generator (not the floors) is what gets tuned, and rule 1
-- mixed across the other players' specs is counted on its own. Possible must
-- be sound (true wherever some assignment gives an offense); its equality
-- with the oracle is a guard on these generated shapes only, as in the core
-- test (split lists over-approximate: test_possible_overapproximates_split_lists).
function TestRealEverySpec:test_judge_equals_oracle_on_generated_groups()
  local data = H.data()
  local O = Oracle(NS, data)
  local groups = O.groups(20261207, 120, data, { minPlayers = 2, maxPlayers = 4 })
  local res = O.compare(groups, function(item, players, guid, ctx)
    return NS.EverySpec.Judge(item, players, guid, data, ctx)
  end, H.CTX, function(item, players, guid)
    return NS.EverySpec.Possible(item, players, guid, data)
  end)
  lu.assertEquals(res.mismatches, {})
  lu.assertEquals(res.possibleUnsound, {}, ("Possible is sound: true wherever some assignment gives rule 1 or 3"
    .. " (%d true, %d false cases)"):format(res.possibleTrue, res.possibleFalse))
  lu.assertEquals(res.possibleDiffers, {}, ("Possible equals the oracle on the generated groups (%d true, %d false"
    .. " cases); split-list groups are a known over-approximation, see test_possible_overapproximates_split_lists")
    :format(res.possibleTrue, res.possibleFalse))
  lu.assertTrue(res.rule1 >= 10, res.rule1 .. " rule-1 offenses")
  lu.assertTrue(res.rule3 >= 10, res.rule3 .. " rule-3 offenses")
  lu.assertTrue(res.mixed >= 10, res.mixed .. " mixed cases")
  lu.assertTrue(res.rule1MixedOthers >= 10, res.rule1MixedOthers .. " rule-1 cases mixed across the other players")
  lu.assertTrue(res.possibleTrue >= 10, res.possibleTrue .. " cases with an offense under some assignment")
  lu.assertTrue(res.possibleFalse >= 10, res.possibleFalse .. " cases with an offense under no assignment")
end
