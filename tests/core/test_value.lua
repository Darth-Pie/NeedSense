local lu = require("luaunit")

TestValue = {}

function TestValue:test_sum_and_unknown_stat_ignored()
  lu.assertEquals(NS.Value.ItemValue({ SPELL_DAMAGE = 20, INT = 10, NEW_FOREVER_STAT = 7 },
    { weights = { SPELL_DAMAGE = 1.0, INT = 0.4 }, caps = {} }, {}), 24)
end

function TestValue:test_cap_credits_only_points_below_cap()
  lu.assertEquals(NS.Value.ItemValue({ SPELL_HIT = 3 },
    { weights = { SPELL_HIT = 10 }, caps = { SPELL_HIT = 16 } }, { SPELL_HIT = 14 }), 20)
end

function TestValue:test_cap_already_exceeded_credits_zero()
  lu.assertEquals(NS.Value.ItemValue({ SPELL_HIT = 3 },
    { weights = { SPELL_HIT = 10 }, caps = { SPELL_HIT = 16 } }, { SPELL_HIT = 20 }), 0)
end

function TestValue:test_cap_with_nil_gear_totals_entry()
  lu.assertEquals(NS.Value.ItemValue({ SPELL_HIT = 3 },
    { weights = { SPELL_HIT = 10 }, caps = { SPELL_HIT = 2 } }, {}), 20)
end

function TestValue:test_empty_or_nil_stats_is_zero()
  local p = { weights = { INT = 1 }, caps = {} }
  lu.assertEquals(NS.Value.ItemValue(nil, p, {}), 0)
  lu.assertEquals(NS.Value.ItemValue({}, p, {}), 0)
end
