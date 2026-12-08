local lu = require("luaunit")
local F = require("fixtures")

TestDefaults = {}

function TestDefaults:test_values()
  lu.assertEquals(NS.Defaults.realUpgradePct, 5)
  lu.assertEquals(NS.Defaults.bigUpgradePct, 15)
  lu.assertEquals(NS.Defaults.fadeDays, 90)
  lu.assertEquals(NS.Defaults.agreementMultiplier.medium, 1.5)
  lu.assertEquals(NS.Defaults.agreementMultiplier.low, 2)
  lu.assertEquals(NS.Defaults.minSources, 2)
  lu.assertEquals(NS.Defaults.minStatFit, 0.5)
  lu.assertEquals(NS.Defaults.tolerance, 1e-6)
  lu.assertEquals(NS.Defaults.maxLevel, 60)
  lu.assertEquals(NS.Defaults.maxLineBytes, 255)
  lu.assertEquals(NS.Defaults.announceNone, true)
  lu.assertNil(NS.Defaults.warnPublic)
  lu.assertEquals(NS.Defaults.reputation, true)
  lu.assertEquals(NS.Defaults.repMaxPlayers, 500)
  lu.assertEquals(NS.Defaults.repMaxOffenses, 20)
  lu.assertEquals(NS.Defaults.announce, true)
  lu.assertEquals(NS.Defaults.announceSeenSec, 30)
  lu.assertEquals(NS.Defaults.introDelaySec, 3)
  lu.assertEquals(NS.Defaults.announceBackupSec, 2)
end

function TestDefaults:test_defaults_recap_keys()
  lu.assertEquals(NS.Defaults.recapBossNotice, true)
  lu.assertEquals(NS.Defaults.recapLeaveNotice, true)
  lu.assertEquals(NS.Defaults.recapSettleSec, 3)
  lu.assertEquals(NS.Defaults.recapPostCooldownSec, 60)
  lu.assertEquals(NS.Defaults.recapMaxRuns, 10)
  lu.assertEquals(NS.Defaults.recapMaxRolls, 200)
end

-- Master loot: links per advice line, the advice's repeat window, and how long
-- an award line may follow the advice (master-loot design).
function TestDefaults:test_defaults_master_loot_keys()
  lu.assertEquals(NS.Defaults.mlLinksPerLine, 4)
  lu.assertEquals(NS.Defaults.mlAdviceRepeatSec, 600)
  lu.assertEquals(NS.Defaults.mlReceivedSec, 60)
  lu.assertEquals(NS.Defaults.mlRepeatSec, 2) -- final review I3: the same receive line printed again
end

function TestDefaults:test_fixtures()
  lu.assertEquals(type(F.player{}.equipped), "table")
  lu.assertEquals(F.data.Specs.MAGE_FROST.class, "MAGE")
  lu.assertEquals(F.data.Specs.ROGUE_COMBAT.class, "ROGUE")
  lu.assertEquals(F.data.Classes.ROGUE.dualWield, true)
  lu.assertNil(F.data.Specs.HUNTER_MARKSMANSHIP.scores.SPELL_DAMAGE)
  lu.assertEquals(F.item().name, "Test Item")
  lu.assertEquals(F.item{ slot = "FEET" }.slot, "FEET")
  lu.assertNotIs(F.item().stats, F.item().stats)
end

function TestDefaults:test_clone_independent()
  local c = F.clone(F.data)
  c.Specs.MAGE_FROST.agreement = "medium"
  lu.assertEquals(F.data.Specs.MAGE_FROST.agreement, "high")
end
