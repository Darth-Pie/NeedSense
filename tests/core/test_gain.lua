local lu = require("luaunit")
local F = require("fixtures")

TestGain = {}

local profile = { weights = { SPELL_DAMAGE = 1 }, caps = {} }
local function it(slot, v, name, extra)
  local o = { slot = slot, name = name or (slot .. v), stats = { SPELL_DAMAGE = v } }
  for k, x in pairs(extra or {}) do o[k] = x end
  return F.item(o)
end
local function compute(player, item) return NS.Gain.Compute(player, item, profile, F.data) end

function TestGain:test_percent_over_same_slot()
  local p = F.player({ equipped = { CHEST = it("CHEST", 50, "Old") } })
  local r = compute(p, it("CHEST", 61))
  lu.assertAlmostEquals(r.gainPct, 22, 1e-9)
  lu.assertEquals(r.emptySlot, false)
  lu.assertEquals(r.replacedName, "Old")
end

function TestGain:test_negative_gain()
  local p = F.player({ equipped = { CHEST = it("CHEST", 50) } })
  lu.assertAlmostEquals(compute(p, it("CHEST", 40)).gainPct, -20, 1e-9)
end

function TestGain:test_ring_compares_weaker()
  local p = F.player({ equipped = { FINGER1 = it("FINGER", 40, "A"), FINGER2 = it("FINGER", 30, "B") } })
  local r = compute(p, it("FINGER", 36))
  lu.assertAlmostEquals(r.gainPct, 20, 1e-9)
  lu.assertEquals(r.replacedName, "B")
end

function TestGain:test_trinket_one_empty_is_empty_slot()
  local p = F.player({ equipped = { TRINKET1 = it("TRINKET", 40) } })
  local r = compute(p, it("TRINKET", 36))
  lu.assertEquals(r.emptySlot, true)
  lu.assertNil(r.gainPct)
  lu.assertNil(r.replacedName)
end

function TestGain:test_empty_slot()
  local r = compute(F.player({ equipped = {} }), it("HEAD", 10))
  lu.assertEquals(r.emptySlot, true)
  lu.assertNil(r.gainPct)
end

function TestGain:test_missing_slots_treated_empty()
  local p = F.player({ equipped = { CHEST = it("CHEST", 50) } })
  for _, s in ipairs({ "HEAD", "NECK", "BACK", "WEAPON_1H", "WEAPON_OH", "WEAPON_2H", "RANGED", "SHIELD", "FINGER" }) do
    local r = compute(p, it(s, 10))
    lu.assertEquals(r.emptySlot, true)
  end
end

function TestGain:test_zero_value_current_is_empty_slot()
  local p = F.player({ equipped = { HEAD = F.item({ slot = "HEAD", stats = { STA = 5 } }) } })
  lu.assertEquals(compute(p, it("HEAD", 10)).emptySlot, true)
end

function TestGain:test_two_hander_vs_pair()
  local p = F.player({ equipped = { MAINHAND = it("WEAPON_1H", 30, "MH"), OFFHAND = it("WEAPON_OH", 20, "OH") } })
  local r = compute(p, it("WEAPON_2H", 60))
  lu.assertAlmostEquals(r.gainPct, 20, 1e-9)
  lu.assertEquals(r.replacedName, "MH + OH")
end

function TestGain:test_two_hander_vs_mainhand_only()
  local p = F.player({ equipped = { MAINHAND = it("WEAPON_1H", 30, "MH") } })
  local r = compute(p, it("WEAPON_2H", 60))
  lu.assertAlmostEquals(r.gainPct, 100, 1e-9)
  lu.assertEquals(r.replacedName, "MH")
end

function TestGain:test_offhand_vs_two_hander_incomparable()
  local p = F.player({ equipped = { MAINHAND = it("WEAPON_2H", 60) } })
  for _, s in ipairs({ "WEAPON_OH", "SHIELD", "HOLDABLE" }) do
    local r = compute(p, it(s, 10))
    lu.assertEquals(r.incomparable, "TWO_HANDER")
    lu.assertNil(r.gainPct)
    lu.assertEquals(r.emptySlot, false)
  end
end

function TestGain:test_offhand_vs_offhand()
  local p = F.player({ equipped = { MAINHAND = it("WEAPON_1H", 30), OFFHAND = it("SHIELD", 20, "Sh") } })
  local r = compute(p, it("HOLDABLE", 25))
  lu.assertAlmostEquals(r.gainPct, 25, 1e-9)
  lu.assertEquals(r.replacedName, "Sh")
end

function TestGain:test_one_hand_dual_wield_picks_weaker()
  local p = F.player({ class = "ROGUE", equipped = { MAINHAND = it("WEAPON_1H", 40, "MH"), OFFHAND = it("WEAPON_1H", 25, "OH") } })
  local r = compute(p, it("WEAPON_1H", 30))
  lu.assertAlmostEquals(r.gainPct, 20, 1e-9)
  lu.assertEquals(r.replacedName, "OH")
end

function TestGain:test_one_hand_dual_wield_empty_offhand_is_empty()
  local p = F.player({ class = "ROGUE", equipped = { MAINHAND = it("WEAPON_1H", 40) } })
  lu.assertEquals(compute(p, it("WEAPON_1H", 30)).emptySlot, true)
end

function TestGain:test_one_hand_non_dual_wield_uses_mainhand()
  local p = F.player({ class = "MAGE", equipped = { MAINHAND = it("WEAPON_1H", 40, "MH"), OFFHAND = it("HOLDABLE", 5) } })
  local r = compute(p, it("WEAPON_1H", 50))
  lu.assertAlmostEquals(r.gainPct, 25, 1e-9)
  lu.assertEquals(r.replacedName, "MH")
end

function TestGain:test_one_hand_vs_equipped_two_hander()
  local p = F.player({ class = "ROGUE", equipped = { MAINHAND = it("WEAPON_2H", 50, "Big") } })
  local r = compute(p, it("WEAPON_1H", 30))
  lu.assertAlmostEquals(r.gainPct, -40, 1e-9)
  lu.assertEquals(r.replacedName, "Big")
end

function TestGain:test_mainhand_weapon_replaces_mainhand()
  local p = F.player({ equipped = { MAINHAND = it("WEAPON_2H", 50, "Big") } })
  lu.assertAlmostEquals(compute(p, it("WEAPON_MH", 40)).gainPct, -20, 1e-9)
end

function TestGain:test_dual_wield_ignores_shield_in_offhand()
  local p = F.player({ class = "ROGUE", equipped = { MAINHAND = it("WEAPON_1H", 40, "MH"), OFFHAND = it("SHIELD", 5) } })
  local r = compute(p, it("WEAPON_1H", 50))
  lu.assertEquals(r.replacedName, "MH")
  lu.assertAlmostEquals(r.gainPct, 25, 1e-9)
end

function TestGain:test_caps_use_gear_excluding_replaced()
  local prof = { weights = { SPELL_HIT = 10 }, caps = { SPELL_HIT = 10 } }
  local p = F.player({ equipped = {
    HEAD = F.item({ slot = "HEAD", stats = { SPELL_HIT = 6 } }),
    CHEST = F.item({ slot = "CHEST", stats = { SPELL_HIT = 4 } }) } })
  -- rest of gear (without CHEST) = 6 -> room 4; old chest 4 -> 40; new 5 -> 40
  local r = NS.Gain.Compute(p, F.item({ slot = "CHEST", stats = { SPELL_HIT = 5 } }), prof, F.data)
  lu.assertAlmostEquals(r.gainPct, 0, 1e-9)
end

function TestGain:test_unknown_class_not_dual_wield()
  local p = F.player({ class = "NOPE", equipped = { MAINHAND = it("WEAPON_1H", 40), OFFHAND = it("WEAPON_1H", 25) } })
  lu.assertAlmostEquals(compute(p, it("WEAPON_1H", 50)).gainPct, 25, 1e-9)
end

function TestGain:test_unknown_slot_incomparable()
  local p = F.player({ equipped = { CHEST = it("CHEST", 50) } })
  local r = compute(p, it("TABARD", 10))
  lu.assertNil(r.gainPct)
  lu.assertEquals(r.emptySlot, false)
  lu.assertNil(r.replacedName)
  lu.assertEquals(r.incomparable, "UNKNOWN_SLOT")
end

function TestGain:test_zero_value_current_with_valuable_new_is_empty_zerocurrent()
  local p = F.player({ equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 }, name = "Junk" }) } })
  local r = compute(p, it("CHEST", 61))
  lu.assertEquals(r.emptySlot, true)
  lu.assertEquals(r.zeroCurrent, true)
  lu.assertNil(r.gainPct)
  lu.assertEquals(r.replacedName, "Junk") -- run 4: named, so the line isn't "fills an empty slot"
end

function TestGain:test_zero_value_both_is_zero_gain()
  local p = F.player({ equipped = { CHEST = F.item({ slot = "CHEST", stats = { AGI = 50 }, name = "Junk" }) } })
  local r = compute(p, F.item({ slot = "CHEST", stats = { AGI = 70 } }))
  lu.assertEquals(r.emptySlot, false)
  lu.assertEquals(r.gainPct, 0)
  lu.assertNil(r.zeroCurrent)
  -- R49: the worn item is worth nothing here
  lu.assertEquals(r.worthlessCurrent, true)
  -- a worn item worth something is not
  local q = F.player({ equipped = { CHEST = it("CHEST", 50) } })
  lu.assertNil(compute(q, it("CHEST", 50)).worthlessCurrent)
end

function TestGain:test_literally_empty_slot_not_zerocurrent()
  local r = compute(F.player({ equipped = {} }), it("CHEST", 61))
  lu.assertEquals(r.emptySlot, true)
  lu.assertNil(r.zeroCurrent)
end
