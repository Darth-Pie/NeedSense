local lu = require("luaunit")
local F = require("fixtures")

TestEligibility = {}

local E = function() return NS.Eligibility end
local function P(class, level) return F.player({ class = class, level = level or 60 }) end

function TestEligibility:test_hunter_cloth_helm_is_tier2()
  local p, it = P("HUNTER", 60), F.item({ slot = "HEAD", armorType = "CLOTH" })
  lu.assertEquals(E().PrimaryArmor("HUNTER", 60, F.data), "MAIL")
  lu.assertTrue(E().CanUse(p, it, F.data))
  lu.assertEquals(E().Tier(p, it, F.data), 2)
end

function TestEligibility:test_hunter_mail_before_40_unusable()
  local it = F.item({ armorType = "MAIL" })
  lu.assertFalse(E().CanUse(P("HUNTER", 39), it, F.data))
  lu.assertTrue(E().CanUse(P("HUNTER", 40), it, F.data))
end

function TestEligibility:test_primary_armor_boundary()
  lu.assertEquals(E().PrimaryArmor("HUNTER", 40, F.data), "MAIL")
  lu.assertEquals(E().PrimaryArmor("HUNTER", 39, F.data), "LEATHER")
  lu.assertEquals(E().PrimaryArmor("MAGE", 60, F.data), "CLOTH")
  lu.assertNil(E().PrimaryArmor("NOPE", 60, F.data))
  lu.assertNil(E().PrimaryArmor("HUNTER", 0, F.data))
end

function TestEligibility:test_mage_cannot_use_mail()
  local it = F.item({ armorType = "MAIL" })
  lu.assertFalse(E().CanUse(P("MAGE"), it, F.data))
  lu.assertEquals(E().Tier(P("MAGE"), it, F.data), 2)
end

function TestEligibility:test_class_restricted_item()
  local it = F.item({ classes = { WARRIOR = true } })
  lu.assertFalse(E().CanUse(P("MAGE"), it, F.data))
  lu.assertTrue(E().CanUse(P("MAGE"), F.item({ classes = { MAGE = true } }), F.data))
end

-- R59: a piece of a class set that names no class on its tooltip carries
-- item.setClass (the reader sets it from ns.Data.SetClass). It is tier 1 for
-- that class only. A priority, not a lock: the other classes can still use it.
function TestEligibility:test_set_piece_is_tier1_for_its_class_only()
  local vest = F.item({ slot = "CHEST", armorType = "LEATHER", setClass = "DRUID" })
  lu.assertEquals(E().Tier(P("DRUID"), vest, F.data), 1)
  lu.assertEquals(E().Tier(P("ROGUE"), vest, F.data), 2)
  lu.assertTrue(E().CanUse(P("ROGUE"), vest, F.data))
  -- the armor rule still applies to the set's own class
  local cloth = F.item({ slot = "CHEST", armorType = "CLOTH", setClass = "DRUID" })
  lu.assertEquals(E().Tier(P("DRUID"), cloth, F.data), 2)
  -- a set piece that is not armor
  local ring = F.item({ slot = "FINGER", setClass = "DRUID" })
  lu.assertEquals(E().Tier(P("DRUID"), ring, F.data), 1)
  lu.assertEquals(E().Tier(P("MAGE"), ring, F.data), 2)
  -- no set class: the armor type alone decides
  lu.assertEquals(E().Tier(P("ROGUE"), F.item({ slot = "CHEST", armorType = "LEATHER" }), F.data), 1)
end

function TestEligibility:test_cloak_and_ring_always_tier1()
  local cloak = F.item({ slot = "BACK" })
  local ring = F.item({ slot = "FINGER" })
  lu.assertEquals(E().Tier(P("HUNTER"), cloak, F.data), 1)
  lu.assertEquals(E().Tier(P("MAGE"), ring, F.data), 1)
  lu.assertTrue(E().CanUse(P("MAGE"), cloak, F.data))
end

function TestEligibility:test_shield_needs_shield_class()
  local sh = F.item({ slot = "SHIELD" })
  lu.assertTrue(E().CanUse(P("SHAMAN"), sh, F.data))
  lu.assertFalse(E().CanUse(P("HUNTER"), sh, F.data))
end

function TestEligibility:test_weapon_type_and_unknown_class()
  local axe = F.item({ slot = "WEAPON_1H", weaponType = "AXE_1H" })
  lu.assertTrue(E().CanUse(P("HUNTER"), axe, F.data))
  lu.assertFalse(E().CanUse(P("MAGE"), axe, F.data))
  lu.assertFalse(E().CanUse(P("NOPE"), F.item({}), F.data))
end

-- C2 / R46: an off-hand-only weapon (INVTYPE_WEAPONOFFHAND) needs dual
-- wield, whatever the weapon type; one-handers and held items do not.
function TestEligibility:test_offhand_weapon_needs_dual_wield()
  local ohSword = F.item({ slot = "WEAPON_OH", weaponType = "SWORD_1H" })
  local ohDagger = F.item({ slot = "WEAPON_OH", weaponType = "DAGGER" })
  lu.assertFalse(E().CanUse(P("PALADIN"), ohSword, F.data))
  lu.assertTrue(E().CanUse(P("WARRIOR"), ohSword, F.data))
  lu.assertFalse(E().CanUse(P("MAGE"), ohDagger, F.data))
  lu.assertTrue(E().CanUse(P("ROGUE"), ohDagger, F.data))
  -- with no weapon type too
  lu.assertFalse(E().CanUse(P("MAGE"), F.item({ slot = "WEAPON_OH" }), F.data))
  lu.assertTrue(E().CanUse(P("ROGUE"), F.item({ slot = "WEAPON_OH" }), F.data))
  -- the same weapons as one-handers, and a held-in-off-hand item, are fine
  lu.assertTrue(E().CanUse(P("PALADIN"), F.item({ slot = "WEAPON_1H", weaponType = "SWORD_1H" }), F.data))
  lu.assertTrue(E().CanUse(P("MAGE"), F.item({ slot = "WEAPON_1H", weaponType = "DAGGER" }), F.data))
  lu.assertTrue(E().CanUse(P("MAGE"), F.item({ slot = "HOLDABLE" }), F.data))
end
