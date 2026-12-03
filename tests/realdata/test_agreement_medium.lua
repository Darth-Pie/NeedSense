local lu = require("luaunit")
local H = require("realdata.helpers")

-- Pawn Forever gives no sources to compare, so every spec's agreement is
-- fixed at "medium" (Data/Specs.lua). These tests pin what that means on the
-- shipped numbers: the close-call margin is 7.5 points (5 x 1.5, it was 5 or
-- 10 by guide agreement) and a small raw gain no longer blocks rule 3 (the
-- old guard that a "low agreement" spec made any raw gain block it).
TestRealAgreementMedium = {}

local item, eq, player = H.item, H.eq, H.player

-- Every pair of real specs is a "close call" for a 7.5-point gap.
function TestRealAgreementMedium:test_close_call_margin_is_7_5()
  local ids = {}
  for id in pairs(NS.Data.Specs) do ids[#ids + 1] = id end
  table.sort(ids)
  lu.assertTrue(#ids >= 2)
  local d = H.data()
  for _, a in ipairs(ids) do
    for _, b in ipairs(ids) do
      lu.assertAlmostEquals(NS.Rank.ConsensusMargin({ { specId = a }, { specId = b } }, d), 7.5, 1e-9, a .. " / " .. b)
    end
  end
end

-- A ring worth 200 spell damage to a Frost mage; her worn ring is worth `cur`
-- (the second ring slot holds something far better, so only the first is
-- replaced). Gain = 200 / cur - 1, as a percentage.
local function sdRing() return item({ name = "Band", link = "[Band]", slot = "FINGER", stats = { SPELL_DAMAGE = 200 } }) end

local function mage(name, cur)
  return player({ name = name, talentSpec = "MAGE_FROST", equipped = {
    FINGER1 = eq("FINGER", { SPELL_DAMAGE = cur }), FINGER2 = eq("FINGER", { SPELL_DAMAGE = 900 }) } })
end

local function gainOf(p, it)
  return NS.Rank.GainRange(p, it, "MAGE_FROST", nil, H.data(), true).consensus.gainPct
end

-- The verdict's close call: two mages 6 points apart are "close" (a 7.5
-- margin; the old 5 would have called it clear), 9 points apart are "clear".
function TestRealAgreementMedium:test_close_verdict_needs_more_than_7_5_points()
  local d = H.data()
  local ring = sdRing()
  local lead = mage("Lead", 100) -- +100%
  local cases = { { cur = 103.09, gap = 6, outcome = "close" }, { cur = 104.7, gap = 9, outcome = "clear" } }
  for _, c in ipairs(cases) do
    local second = mage("Second", c.cur)
    lu.assertAlmostEquals(gainOf(lead, ring) - gainOf(second, ring), c.gap, 0.05, "gap " .. c.gap)
    local v = NS.Rank.Evaluate(ring, { lead, second }, d)
    lu.assertEquals(#v.bySpec, 2)
    lu.assertAlmostEquals(v.margin, 7.5, 1e-9)
    lu.assertEquals(v.outcome, c.outcome, "gap " .. c.gap)
  end
end

-- Rule 1 on the shipped data: the roller reads under rollerMaxPct (5) and the
-- best other at least bigUpgradePct (15), so a record needs a gap above 10,
-- which already clears the 7.5 margin. A lead of 6 points leaves the other at
-- +10.7%, so it fails the 15% threshold, not the margin; a lead of 11 records.
-- The roller stays at +4.7% (under 5%) in both cases; only the best other
-- moves, across the 15% threshold. The margin itself is never the binding
-- condition here (the test passes with every spec at "high").
function TestRealAgreementMedium:test_rule1_record_needs_a_big_upgrade_so_the_margin_never_binds()
  local d = H.data()
  local ring = sdRing()
  local roller = mage("Roller", 191) -- +4.7%
  local cases = { { cur = 180.65, gap = 6, record = false }, { cur = 172.85, gap = 11, record = true } }
  for _, c in ipairs(cases) do
    local other = mage("Other", c.cur)
    lu.assertAlmostEquals(gainOf(other, ring) - gainOf(roller, ring), c.gap, 0.05, "gap " .. c.gap)
    local v = NS.Rank.Evaluate(ring, { roller, other }, d)
    local o1 = NS.Reputation.EvaluateBiggerUpgrade(roller, true, v, d, H.CTX)
    if c.record then
      lu.assertNotNil(o1, "gap " .. c.gap)
      lu.assertEquals(o1.type, "BIGGER_UPGRADE")
      lu.assertEquals(o1.best.name, "Other")
    else
      lu.assertNil(o1, "gap " .. c.gap)
    end
  end
end

-- A roller whose spec reading gains above 0 but under realUpgradePct is not
-- blocked: with "low" agreement any raw gain blocked rule 3, with the fixed
-- "medium" it is greed for everyone and recorded.
function TestRealAgreementMedium:test_sub_real_gain_no_longer_blocks()
  local d = H.data()
  local ring = sdRing()
  local roller = mage("Roller", 194.2) -- +3.0%
  local gain = gainOf(roller, ring)
  lu.assertTrue(gain > 0 and gain < NS.Defaults.realUpgradePct, tostring(gain))
  local v = NS.Rank.Evaluate(ring, { roller }, d)
  lu.assertEquals(#v.bySpec + #v.byBuild + #v.unchecked, 0)
  local o3 = NS.Reputation.EvaluateNeedOnGreed(roller, true, { roller }, v, d, H.CTX)
  lu.assertNotNil(o3)
  lu.assertEquals(o3.type, "NEED_ON_GREED")
  lu.assertAlmostEquals(o3.rollerGain, gain, 1e-9)
  lu.assertEquals(d.Specs.MAGE_FROST.agreement, "medium")
end
