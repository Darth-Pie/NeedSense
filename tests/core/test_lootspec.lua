local lu = require("luaunit")
local F = require("fixtures")

TestLootSpec = {}

local L = function() return NS.LootSpec end

local function has(list, v)
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end

function TestLootSpec:test_most_points_wins()
  local id, unclear, c = L().Default("SHAMAN", { 0, 31, 20 }, nil, F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT" })
end

function TestLootSpec:test_feral_needs_role()
  local id, unclear, c = L().Default("DRUID", { 0, 31, 20 }, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS", "DRUID_FERAL_TANK" })
end

function TestLootSpec:test_feral_with_tank_role()
  local id, unclear, c = L().Default("DRUID", { 0, 31, 20 }, "TANK", F.data)
  lu.assertEquals(id, "DRUID_FERAL_TANK")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_TANK" })
end

function TestLootSpec:test_feral_with_healer_role_is_unclear()
  local id, unclear, c = L().Default("DRUID", { 0, 31, 20 }, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS", "DRUID_FERAL_TANK" })
end

function TestLootSpec:test_talents_vs_role_conflict()
  local id, unclear, c = L().Default("SHAMAN", { 0, 31, 20 }, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertTrue(has(c, "SHAMAN_RESTORATION"))
  lu.assertTrue(has(c, "SHAMAN_ENHANCEMENT"))
  lu.assertEquals(#c, 2)
end

function TestLootSpec:test_tie_is_unclear()
  local id, unclear, c = L().Default("SHAMAN", { 0, 25, 25 }, "DPS", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_nil_points_uses_role()
  local id, unclear, c = L().Default("SHAMAN", nil, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_RESTORATION" })
  id, unclear, c = L().Default("SHAMAN", nil, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
  id, unclear, c = L().Default("SHAMAN", nil, "TANK", F.data)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_all_zero_points_like_nil()
  local id, unclear, c = L().Default("SHAMAN", { 0, 0, 0 }, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_top_tree_without_spec_like_nil()
  local id, unclear, c = L().Default("SHAMAN", { 31, 0, 0 }, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_alias_case_insensitive()
  lu.assertEquals(L().FromAlias("SHAMAN", " ENH ", F.data), "SHAMAN_ENHANCEMENT")
  lu.assertNil(L().FromAlias("SHAMAN", nil, F.data))
  lu.assertNil(L().FromAlias("SHAMAN", "  ", F.data))
end

function TestLootSpec:test_alias_other_class_rejected()
  lu.assertNil(L().FromAlias("MAGE", "enh", F.data))
end

function TestLootSpec:test_parse_chat()
  lu.assertEquals(L().ParseChat("!ns resto"), "resto")
  lu.assertEquals(L().ParseChat("  !NS Resto  "), "resto")
  lu.assertNil(L().ParseChat("!nsresto"))
  lu.assertNil(L().ParseChat("hi !ns resto"))
  lu.assertNil(L().ParseChat("!ns resto now"))
  lu.assertNil(L().ParseChat(nil))
  lu.assertNil(L().ParseChat(42))
end

-- ChatRequest(message) -> kind, word: what a group-chat line starting with the word !ns asks for.
function TestLootSpec:test_chat_request()
  local function req(m) return { L().ChatRequest(m) } end
  lu.assertEquals(req("!ns"), { "help" })
  lu.assertEquals(req("  !ns  "), { "help" })
  lu.assertEquals(req("!ns help"), { "help" })
  lu.assertEquals(req("!NS Help"), { "help" })
  lu.assertEquals(req("!ns ?"), { "help" })
  lu.assertEquals(req("!ns feral bear"), { "help" })
  lu.assertEquals(req("!ns auto"), { "auto" })
  lu.assertEquals(req(" !NS AUTO "), { "auto" })
  lu.assertEquals(req("!ns Resto"), { "spec", "resto" })
  lu.assertEquals(req("!ns bogus"), { "spec", "bogus" })
  lu.assertEquals(req("!nsfoo"), {})
  lu.assertEquals(req("hello !ns"), {})
  lu.assertEquals(req(nil), {})
  lu.assertEquals(req(42), {})
end

-- ClassWords(class, data): each spec's first alias, specs in tree order, ties by spec name.
function TestLootSpec:test_class_words()
  lu.assertEquals(L().ClassWords("PRIEST", F.data), { "disc", "holy", "shadow" })
  lu.assertEquals(L().ClassWords("DRUID", F.data), { "bear", "cat" })
  lu.assertEquals(L().ClassWords("SHAMAN", F.data), { "enh", "resto" })
  lu.assertEquals(L().ClassWords("NOBODY", F.data), {})
end

function TestLootSpec:test_fromspecid_unique()
  local id, unclear, c = L().FromSpecID("SHAMAN", 263, nil, F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT" })
  -- a unique match wins even over a conflicting assigned role
  id, unclear, c = L().FromSpecID("SHAMAN", 263, "HEALER", F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
end

function TestLootSpec:test_fromspecid_feral_shared_by_role()
  local id, unclear, c = L().FromSpecID("DRUID", 1484, "TANK", F.data)
  lu.assertEquals(id, "DRUID_FERAL_TANK")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_TANK" })
  id, unclear, c = L().FromSpecID("DRUID", 1484, "DPS", F.data)
  lu.assertEquals(id, "DRUID_FERAL_DPS")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS" })
end

function TestLootSpec:test_fromspecid_feral_shared_no_role_unclear()
  local id, unclear, c = L().FromSpecID("DRUID", 1484, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS", "DRUID_FERAL_TANK" })
  -- a role neither match has is just as unclear
  id, unclear, c = L().FromSpecID("DRUID", 1484, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS", "DRUID_FERAL_TANK" })
end

function TestLootSpec:test_fromspecid_zero_unclear_by_role()
  local id, unclear, c = L().FromSpecID("SHAMAN", 0, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_RESTORATION" })
  id, unclear, c = L().FromSpecID("SHAMAN", nil, "DPS", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT" })
end

function TestLootSpec:test_fromspecid_unknown_all_class_specs()
  local id, unclear, c = L().FromSpecID("SHAMAN", 9999, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
  -- no class spec has the assigned role: all class specs
  id, unclear, c = L().FromSpecID("SHAMAN", 9999, "TANK", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_fromspecid_tolerates_missing_spec_ids_field()
  local data = F.clone(F.data)
  for _, s in pairs(data.Specs) do s.specIds = nil end
  local id, unclear, c = L().FromSpecID("SHAMAN", 263, "DPS", data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT" })
end

-- P41: what the client says a spec ID means (GetSpecializationInfoByID's name
-- and role), mapped to a spec of the class.
function TestLootSpec:test_fromspecinfo_role_alone_resolves_one_spec()
  local id, unclear, c = L().FromSpecInfo("SHAMAN", "Unknownspec", "HEALER", nil, F.data)
  lu.assertEquals(id, "SHAMAN_RESTORATION")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "SHAMAN_RESTORATION" })
  id, unclear, c = L().FromSpecInfo("SHAMAN", nil, "HEALER", nil, F.data)
  lu.assertEquals(id, "SHAMAN_RESTORATION")
  lu.assertFalse(unclear)
  id, unclear, c = L().FromSpecInfo("SHAMAN", "", "DPS", nil, F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
end

function TestLootSpec:test_fromspecinfo_name_match()
  local id, unclear, c = L().FromSpecInfo("SHAMAN", "Enhancement", nil, nil, F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT" })
  -- case-insensitive; a unique name wins over a conflicting role
  id, unclear = L().FromSpecInfo("SHAMAN", "enhancement", "HEALER", "HEALER", F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
end

function TestLootSpec:test_fromspecinfo_feral_settled_by_api_role()
  local id, unclear, c = L().FromSpecInfo("DRUID", "Feral", "TANK", nil, F.data)
  lu.assertEquals(id, "DRUID_FERAL_TANK")
  lu.assertFalse(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_TANK" })
  id = L().FromSpecInfo("DRUID", "Feral", "DPS", nil, F.data)
  lu.assertEquals(id, "DRUID_FERAL_DPS")
end

function TestLootSpec:test_fromspecinfo_feral_settled_by_assigned_role()
  -- the API's role fits neither (or both): the assigned role decides
  local id, unclear = L().FromSpecInfo("DRUID", "Feral", "HEALER", "TANK", F.data)
  lu.assertEquals(id, "DRUID_FERAL_TANK")
  lu.assertFalse(unclear)
  id, unclear = L().FromSpecInfo("DRUID", "Feral", nil, "DPS", F.data)
  lu.assertEquals(id, "DRUID_FERAL_DPS")
  lu.assertFalse(unclear)
end

function TestLootSpec:test_fromspecinfo_feral_no_role_unclear()
  local id, unclear, c = L().FromSpecInfo("DRUID", "Feral", nil, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_DPS", "DRUID_FERAL_TANK" })
  -- "Feral (Cat)" is an exact name
  id, unclear = L().FromSpecInfo("DRUID", "Feral (Cat)", nil, nil, F.data)
  lu.assertEquals(id, "DRUID_FERAL_DPS")
  lu.assertFalse(unclear)
end

function TestLootSpec:test_fromspecinfo_wrong_class_name_is_no_match()
  -- "Frost" is a mage spec: no shaman spec has that name; DPS role → Enh
  local id, unclear, c = L().FromSpecInfo("SHAMAN", "Frost", "DPS", nil, F.data)
  lu.assertEquals(id, "SHAMAN_ENHANCEMENT")
  lu.assertFalse(unclear)
  id, unclear, c = L().FromSpecInfo("SHAMAN", "Frost", nil, nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_fromspecinfo_unknown_name_no_role_all_class_specs()
  local id, unclear, c = L().FromSpecInfo("SHAMAN", "Mystery", nil, "HEALER", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
  -- a role no class spec has: every class spec
  id, unclear, c = L().FromSpecInfo("SHAMAN", "Mystery", "TANK", nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "SHAMAN_ENHANCEMENT", "SHAMAN_RESTORATION" })
end

function TestLootSpec:test_fromspecinfo_several_by_role_unclear()
  -- priests have two healer specs in the fixture: role alone can't pick one
  local id, unclear, c = L().FromSpecInfo("PRIEST", nil, "HEALER", nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "PRIEST_DISCIPLINE", "PRIEST_HOLY" })
end

-- Forever's IDs are one per class: GetSpecializationInfoByID(1487) names
-- "Priest" with role DAMAGER, as every class ID does (probe pass 2,
-- 2026-12-01). A name that is the class's own carries no spec, and its role
-- is not the player's: the answer is the class's specs by assigned role,
-- like an ID nobody knows (FromSpecID's fallback).
function TestLootSpec:test_fromspecinfo_class_name_is_no_spec_information()
  local id, unclear, c = L().FromSpecInfo("PRIEST", "Priest", "DPS", nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "PRIEST_DISCIPLINE", "PRIEST_HOLY", "PRIEST_SHADOW" })
  -- case-insensitive; the tank and healer specs stay candidates
  id, unclear, c = L().FromSpecInfo("WARRIOR", "warrior", "DPS", nil, F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "WARRIOR_FURY", "WARRIOR_PROTECTION" })
end

function TestLootSpec:test_fromspecinfo_class_name_uses_assigned_role_only()
  -- the client's DAMAGER is ignored; the group's assigned role narrows
  local id, unclear, c = L().FromSpecInfo("DRUID", "Druid", "DPS", "TANK", F.data)
  lu.assertNil(id)
  lu.assertTrue(unclear)
  lu.assertEquals(c, { "DRUID_FERAL_TANK" })
  lu.assertEquals({ L().FromSpecInfo("DRUID", "Druid", "DPS", "TANK", F.data) },
    { L().FromSpecID("DRUID", 9999, "TANK", F.data) })
end
