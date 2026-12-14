local _, ns = ...

ns.Defaults = {
  realUpgradePct = 5, bigUpgradePct = 15, rollerMaxPct = 5, closeMarginPts = 5,
  agreementMultiplier = { high = 1, medium = 1.5, low = 2 },
  minSources = 2, -- design 5.5: fewer sources -> the agreement fallback
  minStatFit = 0.5, -- design 5.4: below this share of the stat budget, never a real upgrade
  winWeight = 1.0, lossWeight = 0.5, fadeDays = 90, warnPoints = 2.0,
  buildMinItems = 4, buildLevelWindow = 10, buildMinQuality = 3, buildLowScore = 0.25,
  classLowScore = 0.15, -- R38: a spec must score a stat this high for the class rule to count it
  tolerance = 1e-6,
  maxLevel = 60, -- Pawn Forever bands: below this level a spec reads its leveling weights
  maxLines = 3, maxLineBytes = 255,
  inspectGapSec = 2, inspectStaleSec = 600, inspectRetrySec = 10, -- Game/Inspect.lua queue
  theme = "auto", -- UI/Theme.lua: "auto" matches ElvUI or EllesmereUI, "own" keeps NeedSense's look beside them
  announce = true, announceNone = true, introLine = true,
  reputation = true, repMaxPlayers = 500, repMaxOffenses = 20, -- the reputation tracker (design 6.3, 6.6)
  announceSeenSec = 30, introDelaySec = 3, -- Game/Announce.lua: seen-line window, intro delay
  announceBackupSec = 2, -- Game/Announce.lua: backup poster's wait per rank (P30)
  healHelloStepSec = 0.5, -- Game/Announce.lua: a repair HELLO's wait per place (review 03, issue 5)
  helpReplySec = 10, -- Game/Commands.lua: at most one !ns whisper per member in this window
  recapBossNotice = true, recapLeaveNotice = true, -- the loot recap's chat notices (design 6.4)
  recapSettleSec = 3, recapPostCooldownSec = 60, recapMaxRuns = 10, recapMaxRolls = 200,
  reportPastRuns = 5, reportPastDays = 7, reportDailyCap = 20, -- the Report link (Core/Report.lua)
  reportUrlMax = 7500, reportReasonMax = 200, reportTopPlayers = 10,
  -- master loot (Game/MasterLoot.lua): item links per advice line, the advice's repeat window, and how long after
  -- an award line a recipient is matched to it, and how soon the same receive line again is the same line repeated
  mlLinksPerLine = 4, mlAdviceRepeatSec = 600, mlReceivedSec = 60, mlRepeatSec = 2,
}
