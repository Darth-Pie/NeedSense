# Forever client notes (Phase 0)

Findings from the live Forever client, one section per design section 8 row. Filled from the owner's first probe session (2026-11-30): about an hour in game, a level-48 druid, one Maraudon pug run with four group rolls (two green BoE, two blue BoP; one Need by another player). The raw SavedVariables file stays on the owner's PC: it holds other players' names and GUIDs.

**Go/no-go: GO.** #3 shows group loot is the dungeon loot method (the pug's leader set Group Loot, threshold Uncommon, and every green and blue drop opened a roll window).

**Still open after this session:** #11 is not answerable from the client; the probe needs a second pass for item-stat keys (#5), spec IDs (#4, #12), `C_LootHistory` (#8), an out-of-range inspect (#4) and level-60 stat swaps (#10). The probe is ready for pass 2: see "Pass 2 checklist" below.

## How to run the probe

The probe addon (`NeedSenseProbe`) is kept out of the public repository; these steps record how it
was run.

1. Link the probe into the client's AddOns folder (Windows). In cmd:

   ```
   mklink /J "<Forever>\Interface\AddOns\NeedSenseProbe" "<repo>\probe\NeedSenseProbe"
   ```

   In PowerShell (`mklink` is a cmd built-in and does not exist there):

   ```
   New-Item -ItemType Junction -Path "<Forever>\Interface\AddOns\NeedSenseProbe" -Target "<repo>\probe\NeedSenseProbe"
   ```

2. In game, run `/dump GetBuildInfo()` and record all four return values under #1. The committed TOC already lists `16001` (see #1); if the client calls the probe out of date, put the 4th value first in `## Interface:`. Then `/reload`.
3. Pass 1 checklist (done 2026-11-30):
   1. `/nsprobe api`.
   2. Group up and run a dungeon with `/nsprobe autopost on`. Roll on at least one BoP item.
   3. `/nsprobe inspect` on a level-40+ player, once in range and once out of range.
   4. `/nsprobe item <link>` on items carrying spell damage and weapon DPS.
   5. `/nsprobe stats` before and after equipping a known Agility item and a known Intellect item.
   6. `/nsprobe guid` on two players.
   7. `/reload` to flush the saved variables.
4. Also in pass 2: confirm whether a **Shaman can dual wield** in Forever (Enhancement with two one-handers equipped, or the off-hand slot accepting an axe/mace); NeedSense's off-hand advice relies on it (R46). Pass 2 checklist. What the probe now does by itself: table results (for example `C_Item.GetItemStats`) are logged with their keys and values; `CHAT_MSG_PARTY` and `CHAT_MSG_PARTY_LEADER` are logged; every `LOOT_HISTORY_UPDATE_DROP` calls `C_LootHistory.GetSortedInfoForDrop(encounterID, lootHandle)` and logs the result; `INSPECT_READY` dumps the target only when the event's GUID is the target's (otherwise a `note` "inspect skipped: not the target").
   1. `/nsprobe api`, then `/nsprobe specs`: your own `GetSpecialization()` / `GetSpecializationInfo()`, then every spec ID from 1400 to 1600 that `GetSpecializationInfoByID` knows (#4, #12). Run it on each class you can log in with.
   2. `/nsprobe item <link>` on items carrying spell damage, spell hit or crit, healing, weapon DPS, block value, defense and bonus armor: the `C_Item.GetItemStats` keys and values (#5).
   3. Group up and run a dungeon with `/nsprobe autopost on`. Roll on at least one BoP item. Check the log for your own `CHAT_MSG_PARTY` (or `CHAT_MSG_PARTY_LEADER`) post (#6) and for the `C_LootHistory.GetSortedInfoForDrop` results (#8).
   4. Target a level-40+ player and `/nsprobe inspect` in range, then again out of range, then three times within a few seconds (out-of-range behaviour and throttle, #4).
   5. At level 60: `/nsprobe stats` before and after swapping one item that changes a single stat, for several classes (#10).
   6. `/nsprobe guid` on the same two players as pass 1, after they relog (#9).
   7. In a raid, if you join one: note the loot method (#3).
   8. `/reload` to flush the saved variables.
5. Output lands in `WTF\Account\<acct>\SavedVariables\NeedSenseProbe.lua` as `NeedSenseProbeDB.log`. Entry kinds: `event`, `api_result`, `register_failed` (an event name this client rejected), `probe_error`, `info`, `post`, `note`. Tables in results are copied three levels deep; deeper ones read `"<depth limit>"` and a table that contains itself reads `"<cycle>"`.

## #1

**Question.** Interface number for the TOC; AddOns folder path; whether Ace3 loads

**Fallback if it fails.** Pin a specific Ace3 version or patch it

- **Finding:** Interface number **16001**. AddOns folder: `<install>\_forever_\Interface\AddOns`. `WOW_PROJECT_ID` is **18**. Ace3 not tested: the probe embeds no libraries.
- **Evidence:** `GetBuildInfo()` returned `"1.60.1", "71139", "Nov 24 2026", 16001`. The probe loaded with `## Interface: 16001, 120105` and was not flagged out of date.
- **Decision for Plan 2:** TOC `## Interface: 16001`. Plan 2 uses no Ace3 (design R54: plain frames, as ForeverSettings does), so there is nothing to check for it; in-game check 1 covers loading.

## #2

**Question.** Event/API when a group-roll window opens, and whether the item's bind type (BoP) is readable

**Fallback if it fails.** Read bind type from the item tooltip

- **Finding:** `START_LOOT_ROLL(rollID, rollTimeMs, lootHandle)` fires when the window opens. Bind type is readable three ways, and all three agreed on all four items: `GetLootRollItemInfo` 5th return `bindOnPickUp` (true for BoP, false for BoE), `C_Item.GetItemInfo` 14th return `bindType` (1 BoP, 2 BoE), and tooltip line 2 ("Binds when picked up" / "Binds when equipped"). Roll timers: 60 s for green BoE, 180 s for blue BoP. A `CHAT_MSG_LOOT` line with a `|HlootHistory:<lootHandle>|h` link announces the drop just before the window opens.
- **Evidence:** four `START_LOOT_ROLL` events with args such as `(2, 180000, 29168131)`. `GetLootRollItemInfo` returned 13 values, for example `(texture, "Satyr's Lash", 1, 3, true, true, true, false, 0, 0, 4, 0, false)`.
- **Decision for Plan 2:** open on `START_LOOT_ROLL`; read BoP from `GetLootRollItemInfo`'s `bindOnPickUp`. The tooltip fallback is not needed.

## #3

**Question.** Loot methods actually used in Forever dungeons and raids (group loot? master loot? personal?)

**Fallback if it fails.** If raids use master loot, the advisor works in 5-mans only in v1

- **Finding:** 5-man dungeons use **Group Loot** with an Uncommon threshold: every green and blue drop opened a Need/Greed window. Raids were not observed.
- **Evidence:** on joining the pug, `CHAT_MSG_SYSTEM` "Looting set to Group Loot." and "Loot threshold set to Uncommon.", with `PARTY_LOOT_METHOD_CHANGED`. Four roll windows followed in Maraudon. `C_PartyInfo.GetLootMethod` exists; the global `GetLootMethod` does not.
- **Decision for Plan 2:** go. Plan 2 does not read the loot method: it advises on roll windows (`START_LOOT_ROLL`), which only group loot opens. The intro line (and the hidden HELLO) still go out under master loot; reading `C_PartyInfo.GetLootMethod` to skip them is parked for Plan 3 (design §12). Raid loot is still unknown: check it in a raid before v1 relies on raids; the master-loot fallback stands until then.
- **Update (master-loot work, merged 2026-12-07):** NeedSense now reads `C_PartyInfo.GetLootMethod`, `GetLootThreshold` and `UnitIsVisible`. The first exists (above), but its returns under master loot have not been seen, and neither have the other two. Steps 1, 2 and 11 of the maintainer's in-game checklist for master loot confirm them in game.

## #4

**Question.** Inspect range, throttle, and what inspect returns: equipped items ✔, **talent points per tree**, and **the inactive dual spec**

**Fallback if it fails.** No talent data: loot spec comes from the `!ns`/UI declaration, else "spec unknown" and by-build only. No inactive-spec data: the two-spec rule uses the specs of items rolled on, not declared specs

- **Finding:** Inspect returns **equipped items** and a **specialization ID**, but **no talent points per tree** and **no inactive spec**. The Classic talent APIs (`GetNumTalentTabs`, `GetTalentTabInfo`, `GetActiveTalentGroup`, `GetNumTalentGroups`) are all missing. `GetInspectSpecialization` works and returned 1484, 1485, 1490, 1491 or 0. A deliberate in-range inspect got `INSPECT_READY` within the same second, with 17 of 19 slots returning item links and spec 1491. Out-of-range behaviour and the throttle were not tested.
- **Evidence:** one `/nsprobe inspect` (`CanInspect` true, `CheckInteractDistance(…, 1)` true, `NotifyInspect`, then `INSPECT_READY` with the target's GUID). `INSPECT_READY` fired 61 times in an hour, mostly started by other addons (LibSpec and others) for players who were not the target. The probe dumps `"target"` on every one, so those 60 dumps (0 to 4 slots) say nothing about the inspected player. `ACTIVE_TALENT_GROUP_CHANGED(1, 0)` fired at login.
- **Decision for Plan 2:** loot spec comes from `GetInspectSpecialization`, which needs a spec-ID-to-class-and-tree table (see #12). Use the no-inactive-spec fallback: the two-spec rule uses the specs of items rolled on. On `INSPECT_READY`, check the event's GUID against the unit's GUID before reading anything, because other addons trigger inspects too. Probe pass 2: inspect out of range, and time repeated `NotifyInspect` calls.

## #5

**Question.** Item-stat API coverage vs. tooltip text for Forever stats (spell damage variants, weapon DPS). Expertise dropped: the owner reports Forever has no Expertise stat (2026-11-30).

**Fallback if it fails.** Tooltip parsing only

- **Finding:** `C_Item.GetItemStats` exists and returns a table, but the probe logged only the table's address, so **which stat keys it returns is still unknown** (probe bug). The global `GetItemStats` is missing. `C_TooltipInfo.GetHyperlink` returns every tooltip line as text, including weapon damage, speed, DPS, flat stats, Defense and spell damage. `C_Item.GetDetailedItemLevelInfo` returns the item level. Spell damage wording is the vanilla one. `/nsprobe item` was not run; the data comes from the four rolled items.
- **Evidence:** tooltip lines such as "+8 Strength", "39 - 74 Damage" / "Speed 1.70", "(33.2 damage per second)", "Equip: Increased Defense +6.", "Equip: Increases damage and healing done by magical spells and effects by up to 8.".
- **Decision for Plan 2:** tooltip parsing works as a floor. Probe pass 2: dump `C_Item.GetItemStats`' keys and values on rolled and linked items, then choose API or tooltip.

## #6

**Question.** Any restrictions on addons sending **party/raid chat** (Midnight-era rules: in instances, in combat, needs a key press?)

**Fallback if it fails.** Post the announcement when the user presses a key/button. **This is the biggest risk:** if addons can't post to group chat automatically at all, announcements need a one-click "post" button

- **Finding:** no restriction seen from the API side. Four times, inside the instance, from a `START_LOOT_ROLL` handler with no key press, both `C_ChatInfo.SendChatMessage(msg, "PARTY")` and `SendChatMessage(msg, "PARTY")` returned without error. `ADDON_ACTION_BLOCKED` and `ADDON_ACTION_FORBIDDEN` (both registered) never fired. The owner confirms the posts appeared in party chat. The log itself does not show delivery, because the probe did not register `CHAT_MSG_PARTY`.
- **Evidence:** `post` entries at each of the four `START_LOOT_ROLL`s, each followed by two `api_result` ok entries with no error; the owner saw "NeedSense probe test post" in party chat during the rolls (2026-11-30).
- **Decision for Plan 2:** post announcements automatically from the roll event; the one-click "post" button fallback is not needed for 5-mans. Raid chat was not tested. Probe pass 2 registers `CHAT_MSG_PARTY` so the log records delivery.

## #7

**Question.** Addon messages (hidden comms) allowed in instances?

**Fallback if it fails.** Delay-and-check fallback (§5.6)

- **Finding:** yes. Hidden addon messages work on `PARTY` inside an instance, without the prefix being registered.
- **Evidence:** `C_ChatInfo.SendAddonMessage("NSPROBE", "ping", "PARTY")` returned 0 (success) four times, and each came back as `CHAT_MSG_ADDON` from the sender within the same second. Other addons' traffic (LibSpec, OpenMapLoc and others) arrived on `PARTY` and `GUILD` throughout.
- **Decision for Plan 2:** use addon messages; register the prefix with `C_ChatInfo.RegisterAddonMessagePrefix` anyway. The delay-and-check fallback is not needed for v1. Only the sender's own echo was seen, because no one else ran the probe.

## #8

**Question.** How Need selections and winners are exposed (events/history API vs. chat messages)

**Fallback if it fails.** Chat message parsing with global strings

- **Finding:** every choice and result arrives as a `CHAT_MSG_LOOT` line carrying `|HlootHistory:<lootHandle>|h[Loot]|h`, where `lootHandle` is `START_LOOT_ROLL`'s third argument. `LOOT_HISTORY_UPDATE_DROP(encounterID, lootHandle)` fires on each choice and `LOOT_ROLLS_COMPLETE(lootHandle)` at the end. The retail-era `LOOT_HISTORY_ROLL_CHANGED`, `LOOT_HISTORY_ROLL_COMPLETE` and `LOOT_HISTORY_FULL_UPDATE` are unknown events in this client. `C_LootHistory` was not called, so whether it exposes the same data is untested.
- **Evidence:** lines in order for one BoP drop: "<name> has selected Need for: <item>", "<name> has selected Greed for: <item>", "You have selected Greed for: <item>", then "Need Roll - 46 for <item> by <name>", "<name> won: <item>", "<name> receives loot: <item>.". Greed-only drops list each "Greed Roll - N" before the winner. `encounterID` is 0 on trash and a number (424, 425) on bosses.
- **Decision for Plan 2:** chat parsing with global strings works now and is keyed by `lootHandle`. Probe pass 2: call `C_LootHistory.GetSortedInfoForDrop(encounterID, lootHandle)` on `LOOT_HISTORY_UPDATE_DROP` as a possibly cleaner source.
- **Reputation tracker (2026-12-06): where `LOOT_ROLLS_COMPLETE` falls is not known.** The evidence lists the chat lines in order but not this event, so it is not known whether it comes before or after the "won" line, and (assumption in `Game/LootLog.lua`) it never comes for a player who was out of loot range. The tracker does not depend on either: it records an offense when the winner line arrives (won, 1.0 points), or `recapSettleSec` (3 s) after the roll is marked done if no winner line has come (lost, 0.5 points). The game tests (`tests/game/test_reptracker.lua`) model three cases: the event before the winner line (`test_complete_before_winner_still_won`), a winner line with no event at all (`test_need_then_judged_then_winner_records_won`), and the event with no winner line (`test_no_winner_records_lost_after_settle`). The event arriving after the winner line is not modelled by a test of its own. Whether the real order is one of those is checked by check 46 below.

## #9

**Question.** Character GUID stability and how dual names appear in the API

**Fallback if it fails.** Key on name + realm/suffix, with a note

- **Finding:** characters have two-part names ("First Last"). `UnitName` and `UnitFullName` return them as two values, first and last, with the surname in the slot retail uses for the realm. Chat events give the whole name with a space. GUIDs look like `Player-<server id>-<8 hex>`; server ids from 6794 to 6933 appeared among nearby players. Each player kept one GUID through the session (one party member: same GUID on 32 inspects and 32 loot lines). Stability across logouts was not tested.
- **Evidence:** `/nsprobe guid` on two players: `UnitGUID` returned `Player-6794-…`, and `UnitName` / `UnitFullName` both returned the name split in two. `CHAT_MSG_LOOT` arg 2 is the full spaced name and arg 12 the GUID.
- **Decision for Plan 2:** key players by GUID. Display name is `first .. " " .. last`; never join the two values with `-` as for realms. Probe pass 2: the same `/nsprobe guid` targets after a relog.
- **Addon-message sender (2026-12-08, from the probe's saved log).** `CHAT_MSG_ADDON` arg 4, the sender, is the same spaced "First Last" name, with no server suffix: 41 distinct senders on `PARTY` (NeedSense, LibSpec, Questie and others), none containing `-`, though their GUIDs came from several server ids (6794 to 6933). Arg 5 repeated the sender. The party-chat GUIDs in the same log map one to one onto those names. `Game/Announce.lua`'s sender check (review 03, issue 8) compares arg 4 with the roster's name for the GUID a message names. Only `PARTY` was seen: `RAID` and `INSTANCE_CHAT` are assumed to give the same form.
- **Reputation tracker (2026-12-06): the code relies on this, and it is still an assumption.** `NeedSenseDB.reputation` keys up to 90 days of records by GUID, so a player's GUID must be the same after they log out and in again (and on another day). Only stability within one session was seen (above). If a GUID changed at logout, one player's records would split into several entries and a warning would never fire for them. Check 45 below tests it.

## #10

**Question.** Stat conversion rates per class (Layer 1) vs. documented Classic formulas

**Fallback if it fails.** Use Classic formulas, marked "unverified for Forever"

- **Finding:** one rough druid data point at level 48. A gear swap moved Agility +1 and Intellect −2 together. Melee crit +0.064% per Agility (about 15.6 Agility per 1%), attack power +1 per Agility, spell crit −0.044% for −2 Intellect (about 46 Intellect per 1%), mana −30 for −2 Intellect (15 per point). Level 60 was not measured, so the Classic level-60 figures cannot be compared yet.
- **Evidence:** two `/nsprobe stats` snapshots 14 s apart: `UnitStat` Agility 127→128 and Intellect 89→87, other stats unchanged; `GetCritChance` 20.2607→20.3248; `GetSpellCritChance` 15.2402→15.1966 (same for every school); `UnitAttackPower` 405→406; `UnitPowerMax(…, 0)` 2074→2044.
- **Decision for Plan 2:** keep the Classic formulas, marked unverified for Forever. Probe pass 2 at level 60: one stat changed per swap, several classes.

## #11

**Question.** Packager/CurseForge game-version flavor and TOC suffix for Forever

**Fallback if it fails.** Single TOC with Forever interface number

- **Finding:** not answerable from the client. The only clue is `WOW_PROJECT_ID` = 18, a new project id that the packager and CurseForge would have to know.
- **Evidence:** `/nsprobe api`.
- **Decision for Plan 2:** use the fallback (single TOC, `## Interface: 16001`) until the BigWigs packager and CurseForge list a Forever flavor.

## #12

**Question.** Whether Forever has spec selection beyond talent trees

**Fallback if it fails.** Spec = tree with most points

- **Finding:** yes. Forever has retail-style **specialization IDs** in a new range (1484, 1485, 1490 and 1491 were seen), and the Classic talent-tree APIs are gone, so the fallback ("tree with most points") cannot be computed.
- **Evidence:** `GetInspectSpecialization` results under #4. Every item link carries the viewer's spec ID (`…:48:1484:…`: level 48, spec 1484, a druid).
- **Decision for Plan 2:** spec = specialization ID. Plan 2 needs a table from Forever spec IDs to class and tree. Probe pass 2: `GetSpecializationInfoByID` over a range of IDs (`/nsprobe specs` scans 1400 to 1600) and the player's own `GetSpecialization` / `GetSpecializationInfo`.


## Plan 2 in-game checks

Do the checks in two parts, in this order: part 1 alone, then part 2 in a group. The checks keep their numbers, so earlier references to them stay valid.
Any failure becomes a follow-up task before Plan 3.

For each check, write what happened under **Finding** and what shows it under **Evidence**.

### Part 1 — solo, nothing is posted

You need: the addon linked into the AddOns folder (see [development.md](development.md)). Nothing in this part posts to chat.

**1.** **Action:** start the game with the addon linked in. Open the AddOns list, then type `/ns`. **Expected:** the addon is listed as **NeedSense** and is not flagged out of date; `/ns` opens the hub.
- **Finding:**
- **Evidence:**

**3.** **Action:** type `/ns test ` and shift-click an item. **Expected:** a verdict prints locally and nothing is posted to chat.
- **Finding:**
- **Evidence:**

**13.** **Action:** `/ns test` on an item with ordinary stats and an "Equip:" line, then on a trinket with a "Use:" effect. **Expected:** the first prints a verdict without "(has an effect not scored)" (pick an item whose Equip line is one NeedSense reads, such as "Equip: +N Attack Power." or "Equip: Improves your chance to hit by N%."). The trinket prints the note.
- **Finding:**
- **Evidence:**

**14.** **Action:** `/ns test` on a recipe or a quest item. **Expected:** it prints "NeedSense: that isn't equippable gear".
- **Finding:**
- **Evidence:**

**17.** **Action:** type these two commands, one after the other. Paste each as a single line: the chat box holds 255 characters, and both fit.

```
/run local f=function(x) return x and "ok" or "missing" end print(f(UnitIsConnected),f(UnitGroupRolesAssigned),f(GetInventoryItemID),f(C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix),f(GetSpecializationInfoByID))
```

```
/run local r,s,g,h=UnitGroupRolesAssigned,GetSpecialization,GetSpecializationInfoByID,GetSpecializationInfo local i=s and s() print(r and r("player"),i and g and h and g((h(i))))
```

**Expected:** the first line prints five results, in this order: `UnitIsConnected`, `UnitGroupRolesAssigned`, `GetInventoryItemID`, `RegisterAddonMessagePrefix`, `GetSpecializationInfoByID` ("ok" or "missing" each); record them. The addon runs without the first three, with reduced behaviour. It needs the fourth for the "only one copy posts" election. With the fifth, NeedSense asks the client what an unrecorded spec ID means instead of guessing. The second line prints your assigned role, then what the client says about your own spec ID: id, name, description, icon, role, class; record all of it. A missing function prints "missing" or nil instead of an error.
- **Finding:**
- **Evidence:**

**18.** **Action:** probe pass 2: type `/nsprobe specs`. **Expected:** record the spec IDs. They go into `statdata/specs.toml` (`spec_ids`) in a follow-up.
- **Finding:** (2026-12-01) Forever has one ID per class, not per spec. Each is named after the class, and every one reports role DAMAGER, so an ID tells the class and nothing more. `spec_ids` stays empty: one class ID on every spec of a class adds nothing, and the data loader refuses it (two specs of one role would share an ID). `LootSpec.FromSpecInfo` now treats a name that is the class's own as no spec information and ignores its role. Before that, every undeclared priest was judged as Shadow and every paladin as Ret with no `?`, and tanks and healers were left out of druid, warrior and shaman guesses. The client also has no `GetSpecialization`, `GetActiveTalentGroup`, `GetNumTalentTabs`, `GetTalentTabInfo` or `GetNumTalentGroups`, so "Talents now" can't be filled on this client. Item links carry the viewer's class ID (`…:49:1484:…` for a druid), which again gives only the class.
- **Evidence:** `GetSpecializationInfoByID` from the probe's saved log: 1482 Mage, 1484 Druid, 1485 Hunter, 1486 Paladin, 1487 Priest, 1488 Rogue, 1489 Shaman, 1490 Warlock, 1491 Warrior, each `"", <icon>, "DAMAGER", <CLASS>`; 1493 "Default" ("I'm a pet!"). No answer for 1483 or 1492. `GetInspectSpecialization` returned only these class IDs (or 0/nil).

**19.** **Action:** `/ns test` on a few items and look closely at the printed lines. **Expected:** the dash `—` and the ellipsis `…` show as those characters, not as boxes or question marks.
- **Finding:** (2026-12-08, from the owner's screenshots) The arrow `→` NeedSense used after the item in a clear winner's line showed as an empty box, on the Loot page and in the advice line in group chat. It is replaced by the em dash, the same as the other advice lines, in the advice line and in the recap that **Post** sends; the Loot page shows advice saved before the change with the dash too. The dash, the ellipsis and the middle dot `·` show on the Loot page, and the ellipsis in the minimap menu. The Group page's two other characters were replaced the same day, before anyone saw them, as the font lacks even the arrow: the loot-spec button's `▾` is now a drawn triangle (check 12) and the Rep column's `⚠` is now `!` (reputation checklist). Still to see: the dash in a clear winner's line in chat after the change (rerun this check).
- **Evidence:** docs/media/screenshot-loot-page.png (taken before the change: a box after `[Greaves of Withering Despair]` and `[Rubicund Armguards]`, a dash after "no clear upgrade for anyone"), docs/media/screenshot-minimap-menu.png (`Test an item…`).

**20.** **Action:** `/ns test` on a shield or a plate piece with more than 1,000 armor. **Expected:** a sensible verdict: the armor is read (the tooltip writes it with a comma, such as `2,089 Armor`), so the item isn't judged as if it had no armor.
- **Finding:**
- **Evidence:**

**22.** **Action:** after each `/ns test` in these checks, look for `NeedSense: not scored: …` lines under the verdict. **Expected:** copy every such line into **Evidence**, word for word: they are tooltip wordings NeedSense can't read yet, and the next fix needs them.
- **Finding:**
- **Evidence:**

### Part 2 — in a group

**Warning.** Until spec IDs are recorded (check 18) or the client answers `GetSpecializationInfoByID` (check 17), NeedSense has to guess each player's spec from their class. It shows the guess with a `?` after the spec name (`Shaman-Enh?`), and its advice for hybrids, tanks and healers can be wrong. Do part 2 with friends first.

You need: a dungeon group with Group Loot, and ideally a second NeedSense user for checks 5, 9 and 15.
The announcer is the group leader if the leader runs NeedSense, otherwise the NeedSense user whose line shows up in check 5. The simplest way to control it is to make one NeedSense user the leader.

**2.** **Action:** group up and open the Group page. **Expected:** each member is listed with a two-part name. The Inspect column moves from `?` to `ok` within about 30 seconds of being near them, out of combat.
- **Finding:**
- **Evidence:**

**4.** **Action:** in a dungeon group with Group Loot, let items drop. **Expected:** a gear drop, BoP or BoE, gets one verdict in party chat within about 2 seconds. A verdict is one `[NeedSense]` line, or a group of up to three lines for a close call or a split by spec and build. A BoE drop that is no clear upgrade for anyone gets none (owner decision 2026-12-07; before it, every BoE drop got none). NeedSense also stays silent when it couldn't check most of the group yet (just after joining, or after a fight), when it would say "no clear upgrade" while someone went unchecked, and when the item has an effect it can't score and no stat it can read. A BoP drop with an effect it can't score that is no upgrade gets "no clear upgrade by its stats (has an effect not scored)", with no "greed away" (owner decision 2026-12-09; before it, such a drop got none).
- **Finding:**
- **Evidence:**

**5.** **Action:** two NeedSense users in one group, then a BoP drop. **Expected:** only one of them posts each verdict. Note which one it is: that is the announcer.
- **Finding:**
- **Evidence:**

**6.** **Action:** a friend types `!ns <their spec>`. **Expected:** the group sees `… is rolling for <Spec> this run.` and the member's Loot spec button on the Group page shows the declared spec's short name in the accent colour.
- **Finding:**
- **Evidence:**

**7.** **Action:** leave the group and rejoin. **Expected:** the declarations are reset and the announcer posts the intro line again, about 3 seconds after joining.
- **Finding:**
- **Evidence:**

**8.** **Action:** type `/run NeedSenseDB.settings.announce=false`, then `/reload`, then let a BoP item drop. **Expected:** nothing is posted.
- **Finding:**
- **Evidence:**

**9.** **Action:** with two NeedSense users grouped, the announcer goes out of loot range, or turns the addon off, before a BoP drop. **Expected:** the other user posts the verdict about 2 seconds after the roll opens, once. A backup is never posted after the roll's time limit has run out; it can still arrive just after everyone has already rolled. Repeat with the announcer going offline: the remaining user becomes the announcer and posts at once, with no 2-second wait.
- **Finding:**
- **Evidence:**

**10.** **Action:** two copies of the same BoP item drop together. **Expected:** two verdicts are posted.
- **Finding:**
- **Evidence:**

**11.** **Action:** `/reload` while in a group, then log out and back in while in a group. **Expected:** the intro line is not posted again. This is expected by design after `/reload`; a relog may re-post, so record what happens.
- **Finding:** (run 3, 2026-12-02) After a full relog the intro line posted again. Known: the session (intro done, declarations) isn't saved across a relog; parked with saving loot specs for Plan 3.
- **Evidence:** probe/18.png (01:14 intro after relog).

**12.** **Action:** on the Group page, look at the loot-spec button and use its menu. **Expected:** the button shows the spec name and, at its right edge, a small triangle pointing down, in the name's colour (a picture since 2026-12-08, in place of the character `▾`, which the font may lack). Its menu opens under the button, an item can be clicked, and clicking elsewhere or pressing Escape closes it. Then open the About page: if this client rejected any event NeedSense asked for, it lists them as `Not available on this client: …`. Record the line, or that there is none.
- **Finding:**
- **Evidence:**

**15.** **Action:** a player who also runs NeedSense joins the group mid-run. **Expected:** no second intro line, and still only one verdict per drop.
- **Finding:**
- **Evidence:**

**16.** **Action:** after a long fight, a member swaps a piece of gear, then an item drops. **Expected:** the new item's effect shows in the next verdict (the inspect cache refreshed when combat ended).
- **Finding:** (run 6) Pass.
- **Evidence:** test-run page, run 6.

**21.** **Action:** during a boss fight, have people talk in party or raid chat, and type `!ns <spec>` once. **Expected:** no Lua errors appear (newer clients may hide chat text from addons during encounters).
- **Finding:** (run 2, 2026-12-02) Fail. During boss fights this client hands addons party chat as secret values: the text, the sender's name and the sender's GUID (arg 12). `type()` still says "string", but reading one raises. Announce's chat reader errored on it. Fixed: both chat readers (Announce and Commands) now skip a line whose text or GUID they can't read (`Addon.Readable`, using `issecretvalue` when the client has it). Retest in run 3.
- **Evidence:** `Announce.lua:287: attempt to index a secret string value`, 11:17:52, count 2. The probe log shows `secret value` for CHAT_MSG_PARTY / CHAT_MSG_PARTY_LEADER only inside encounters; loot messages read normally.

### Run 3 checks

Before the run: keep **NeedSenseProbe** on for one more run, but type `/nsprobe autopost off` (it posted on every roll) and `/nsprobe clear`. Its log shows whether CHAT_MSG_ADDON and loot messages arrive as secret values during boss fights. Keep BugSack on so any Lua error's full text is kept. After run 3 the probe can go.

**25.** **Action:** a friend types `!ns` in group chat, then `!ns help` straight after. Then you type `!ns` yourself. **Expected:** the friend gets one whisper of three `[NeedSense]` lines from the announcer: what NeedSense has them down as (or that it is guessing, marked ?), the spec words for their class, and how to change it. The second request within 10 seconds gets nothing. Nobody else sees anything in group chat. Your own `!ns` prints the same three lines only to you (when your NeedSense is the announcer). No whispers while announcing is off.
- **Finding:** (run 3, outside a dungeon) Pass, with one problem: the whisper arrives, but its three lines came in a different order each time (spec words first, then the guess; another time the "Type !ns" line first). The client doesn't keep a multi-line whisper in order. Fixed: the reply is now one line (the longest class still fits 255 bytes). Recheck in the dungeon run.
- **Evidence:** probe/17.png, 19.png (out of order), 20.png (in order).

**26.** **Action:** repeat 25 with a friend whose character name has two words (as names on this client do). **Expected:** the whisper arrives. If it doesn't, note any system message ("No player named …") word for word: the whisper target is the sender name the chat event gives.
- **Finding:** (run 3) Pass: whispers reach a two-word name ("Tricnic Alamode") using the sender name from the chat event.
- **Evidence:** probe/17.png.

**27.** **Action:** a friend who has declared with `!ns <spec>` types `!ns auto`, then `!ns bogus` a little later. **Expected:** after `!ns auto` they get "Cleared. NeedSense guesses your spec from your class now (marked ?)." and their Loot spec on the Group page goes back to Auto. `!ns bogus` gets the three-line help whisper and declares nothing.
- **Finding:** (run 3) Pass. `!ns enh` posted the "is rolling for" line, `!ns auto` whispered "Cleared. …", and `!ns pie` got the help whisper and declared nothing.
- **Evidence:** probe/19.png, 20.png.

**28.** **Action:** type `/ns test item:9447` (Electrocutioner Lagnut, which got no verdict in run 2). **Expected:** a verdict or a reason prints. Copy every line, including any `NeedSense: not scored:` lines.
- **Finding:** (run 3) "no clear upgrade for anyone — greed away (has an effect not scored)", because "Equip: Increases healing done by up to 9 and damage done by up to 3 for all magical spells and effects." wasn't read. That explains run 2's silence: NeedSense stays quiet on "no clear upgrade" when the item's value is an effect it can't score. Fixed: the line now reads as Spell Power M plus Healing Power N − M (healers weigh both the same, R36), so a healer counts N and a damage caster M. Recheck the verdict.
- **Evidence:** probe/16.png.

**30.** **Action:** in the dungeon, watch any verdict of two or three lines (a close call `1. … 2. …`, or "by spec … / by build …"). **Expected:** the lines show in order. Run 3 showed this client reordering a multi-line whisper; group-chat posts go through the same send call, so a reordered verdict needs the same one-line fix.
- **Finding:**
- **Evidence:**

### Run 4 and 5 checks

**29.** **Action:** in a dungeon, loot during combat. **Expected:** no Lua errors.
- **Finding:** (run 4, 2026-12-02) Fail: `Inspect.lua:383` compared a party member's ID, which the client hides in combat. Fixed in 76659ca (combat-safe GUID reads). (run 5, 2026-12-03) Pass.
- **Evidence:** run 4: the BugSack error; run 5: the owner's report, 2026-12-04.

**44.** **Action:** with a Frost mage in the group, type `/ns test item:271215` (Coldspire Staff). **Expected:** the Frost mage is not listed under "poor stat fit". If they already wear the staff, "no clear upgrade" is right. (The run 5 test page numbered this 31, which the loot recap checks below use.)
- **Finding:** (run 4, 2026-12-02) Fail: "poor stat fit" for the Frost mage, because Frost damage counted for a quarter of spell damage. Fixed in 76659ca: a caster's own school counts the same as spell damage. (run 5, 2026-12-03) Pass.
- **Evidence:** run 4: probe/27.png; run 5: the owner's report, 2026-12-04.

### Loot recap checks

For the loot recap, the Loot page and the minimap menu. The step-by-step versions, with what to click, are the maintainer's in-game checklists for the loot recap and the minimap. Checks 31 to 39 are the ones the design lists (section 8); each says what to send back. Keep BugSack on, and send any red Lua error with the check it happened in.

**31.** **Action:** in a dungeon, kill a boss. Right after it, wait a few seconds for the notice and open the Loot page. **Expected:** `ENCOUNTER_END` fires on this client and gives the boss name: the Loot page names the boss section after the boss, and the boss notice reads `<boss>: <n> items, <k> to you. [Loot recap]`. If the name is missing, the section is called `Boss N` (N is the encounter number): record that and the number. Send back: the notice line, a screenshot of the Loot page's boss header, and any red error.
- **Finding:** (run 6, 2026-12-04/05) Pass: notices and recap sections carry the real boss names (Morphaz, Jammal'an the Prophet, Dreamscythe, Shade of Eranikus).
- **Evidence:** probe/42.png (the posted recap).

**32.** **Action:** inside a dungeon, type `/run print(IsInInstance, GetInstanceInfo, GetRealZoneText)` and then `/run print(IsInInstance())` and `/run print((GetInstanceInfo()))`. Walk out, and type the same again. **Expected:** the first line prints three functions (not `nil`). Inside, `IsInInstance()` prints `true` and the instance name matches the dungeon you are in (for example `Maraudon`); outside it prints `false`. Walking out also prints the `Left <dungeon>: …` notice. Send back: the three printed lines, and the dungeon's real name next to the name the Loot page shows.
- **Finding:** (run 6) Pass.
- **Evidence:** test-run page, run 6 (no lines copied).

**33.** **Action:** two NeedSense users in one group, then a Group Loot drop. Each types `/run local R=NeedSenseDB.loot.runs local r=R[#R] if r then local h={} for i,x in ipairs(r.rolls) do h[#h+1]=tostring(x.handle) end print(table.concat(h,", ")) end` (paste as one line). **Expected:** both clients show the same handle numbers for the same rolls, in the same order, and a handle never repeats in one session. If they differ, the shared recap can't tell which rolls it already has; it falls back to boss + item + winner for boss drops, and a shared trash roll can then show twice, so that is worth knowing. Send back: both printed lines, side by side.
- **Finding:**
- **Evidence:**

**34.** **Action:** stand outside loot range (far from the group, in the same instance) while the others roll on a drop, then look at the Loot page. **Expected:** you get no roll window, but the Loot page still lists the roll with the winner and each player's choice, because `CHAT_MSG_LOOT` lines reach you. Its gains show as "?" (you had no item to judge). Send back: a screenshot of that row, and whether any line of the roll is missing.
- **Finding:**
- **Evidence:**

**35.** **Action:** after a boss drop, click the `[Loot recap]` link at the end of the notice in chat. Then click a normal item link in chat. **Expected:** the link opens the NeedSense window on the Loot page. No Lua error, no empty tooltip pops up, and the ordinary item link still opens its tooltip. If clicking does nothing, the notice should end with `(/ns loot)` instead: record which of the two you saw. Send back: a screenshot after the click, and any red error.
- **Finding:** (run 6) Pass.
- **Evidence:** test-run page, run 6.

**36.** **Action:** click the minimap button with the right mouse button, then **Test an item…**; then type a few words and shift-click an item from your bags. **Expected:** the chat box opens with `/ns test ` already in it, with the cursor after the space, and shift-clicking an item adds its link so Enter prints a verdict. If the chat box does not open, chat shows `NeedSense Usage: /ns test <shift-click an item>` (after the NeedSense icon) instead: record that. Send back: a screenshot of the open chat box.
- **Finding:** (run 6) Pass, as part of the minimap menu check (minimap list step 5).
- **Evidence:** probe/33.png.

**37.** **Action:** type `/ns help`, `/ns test` on any item, and open the right-click menu. **Expected:** the small NeedSense icons show as pictures (not as text like `|T…|t` or empty boxes) at the start of printed lines and beside the menu entries (die, group, loot, test, hide, info), sized to the text. Send back: a screenshot of the help lines and of the menu.
- **Finding:** (run 6) Pass.
- **Evidence:** probe/34.png.

**38.** **Action:** open the Group page in a group. **Expected:** each member has a small class icon before the class name, not a blank square or the whole class sheet, and the class name is not cut off. Note which source worked: a numeric icon from `GetSpecializationInfoByID` or the classic class sheet; to find out, type `/run print(GetSpecializationInfoByID and GetSpecializationInfoByID(1484))` and `/run print(CLASS_ICON_TCOORDS and "sheet" or "no sheet")`. Send back: a screenshot of the Group page with a few classes, and the two printed lines.
- **Finding:** (run 6) Pass. The two printed lines (which icon source worked) were not recorded.
- **Evidence:** test-run page, run 6.

**39.** **Action:** two NeedSense users, one announcing. The announcer right-clicks the minimap button and unticks "Post advice in group chat", then a BoP item drops. **Expected:** the other client posts the verdict at once on this roll, with no 2-second wait, because the first sent a BYE and the peer dropped it from the list of announcers. Turn it back on and check that the first becomes the announcer again after its next HELLO. Send back: which client posted, how soon after the roll opened, and any red error.
- **Finding:**
- **Evidence:**

### Tooltip wording checks

On 2026-12-03 every tooltip of 3,108 level 50+ items and all 368 random suffixes in Wowhead's Forever database went through the parser. It now reads the wordings that database shows (below), next to the ones seen in the client. Wowhead's text is not proof of what the client prints, so these checks confirm it.

| Wowhead's Forever database shows | Read as |
|---|---|
| `Equip: Improves your chance to get a critical strike by 1.0%.` (also `0.5%`, `1.5%`) | CRIT |
| `Equip: Improves your chance to hit by 1.0%.` | HIT |
| `Equip: Increases your chance to Dodge an attack by 2.0%.` (also `Parry`, `Block attacks with a shield`) | DODGE, PARRY, BLOCK |
| `Equip: Increases your attack speed and casting speed by 1.0%.` | HASTE |
| `Equip: Your spells pierce 10 Magical Resistance.` | SPELL_PENETRATION |
| `Equip: Increases healing done by magical spells and effects by up to 44.` | HEALING |
| `Restores +4 mana per 5 sec.`, `Restores +3 health per 5 sec.` (green, no `Equip:`) | MP5, HP5 |
| `+10 Ranged Attack Power`, `+17 Block Value`, `+200 Armor` (no `Equip:`) | RAP, BLOCK_VALUE, ARMOR_BONUS |
| `+10 Fire Resistance`, `+8 All Resistances` | read and left out |
| any other `+N …` stat line | "has an effect not scored" |

Two things that database does **not** show: a hit or crit line that says "with spells" on any item (113 items for mages, warlocks and priests only carry the plain line), and an affix that gives a percentage of healing and damage or critical damage.

Because of the first, caster and healer specs weigh the plain hit and crit lines at their spell hit and spell crit value (owner's decision, 2026-12-03). Off-spec gear evidence leaves those lines out for a caster spec, so a paladin's melee crit gear does not count as Holy gear.

The Dungeon Set 1 and 2 pieces (Feralheart, Shadowcraft, Magister's and the rest: 18 sets, 144 items) name no class on their tooltips, unlike raid and PvP set pieces. NeedSense knows them by item id (`statdata/sets.toml`) and lists the set's own class first; another class is listed only when nobody of that class has a real upgrade.

**40.** **Action:** `/ns test` on a melee item with a hit or crit line (such as Blademaster Leggings) and on a caster-only item with one (such as Robe of the Archmage or Gloves of Spell Mastery). **Expected:** a verdict with no `not scored:` line for the hit or crit, and the caster item is not a poor fit for a mage. Send back: both lines word for word. Does the number read `1%` or `1.0%`? Does the caster item say "with spells"?
- **Finding:** (run 6) Pass: no `not scored:` line. The `1%`/`1.0%` and "with spells" questions are still open: the screenshot shows the verdicts, not the tooltips. Blackstone Ring's tooltip (probe/40.png) reads `Equip: Improves your chance to hit by 1.0%.`
- **Evidence:** probe/35.png, 40.png.

**41.** **Action:** `/ns test` on an item with mana per 5 seconds (such as Burst of Knowledge or Feralheart Vest) and on one with extra armor (such as Dark Iron Plate). **Expected:** no `not scored:` line for either. Send back: the mana line and the armor line or lines, word for word.
- **Finding:** (run 6) Fail, though marked Pass on the test page: Resurgence Rod printed `not scored: Equip: Restores 11 Mana per 5 sec.` and `not scored: Equip: Restores 11 Health per 5 sec.` The client capitalises Mana and Health; TooltipParse's patterns matched only the lower-case words. Fixed: they take either case. The armor half has no evidence; recheck both.
- **Evidence:** probe/36.png.

**42.** **Action:** `/ns test` on an item with a Forever affix that gives a percentage of healing and damage, hit, critical strike or critical damage. **Expected:** if NeedSense can't read the line, the verdict ends with `(has an effect not scored)` and a `not scored:` line shows it. Send back: every affix line, word for word, with whether it was scored.
- **Finding:** (run 6) Not done as written: no affix item was tested. Marked Fail for what came up instead. Defense IS read (`Equip: Increased Defense +8.`, TooltipParse); the verdicts were Resto verdicts. The tester's own spec was unset, so the druid guess covered all four specs and the best-fitting one won (R33), shown as `Druid-Resto?`. Both numbers reproduce under Resto's leveling weights (level 54): Necromancer Leggings +141% over Leggings of Freedom and Sorrow (Defense 8 is worth 0.09 there; the linked copy's enchant isn't counted, and Shadow damage isn't Resto's school), and Solid Gold Band +747% over Blackstone Ring (whose hit and attack power are worth nothing to Resto, leaving 6 Stamina). Open questions: worn gear doesn't narrow a guessed spec, and a percentage over an item worth little to the spec gets very large (Resurgence Rod +1466%, probe/36.png).
- **Evidence:** probe/37.png, 39.png, 40.png.

**43.** The roll-line globals (2026-12-03, after a run where every recap said "everyone passed").
- **Finding:** the client's `LOOT_ROLL_*` globals begin with the history link, so the handle is their first argument: `LOOT_ROLL_WON = "|HlootHistory:%d|h[Loot]|h: %s won: %s"`, `LOOT_ROLL_GREED = "|HlootHistory:%d|h[Loot]|h: %s has selected Greed for: %s"`. LootChat built its patterns as if they were the classic `"%s won: %s"`, so no roll line matched: no choice and no winner was recorded. Fixed: LootChat removes the link from the format as it does from the line. The other nine globals are assumed to follow the same form; LootChat reads either form.
- **Evidence:** `/dump LOOT_ROLL_WON` and `/dump LOOT_ROLL_GREED` in game (screenshot, 2026-12-03).
- **Run 6 (2026-12-04):** the other globals have the same form: `LOOT_ROLL_ALL_PASSED = "|HlootHistory:%d|h[Loot]|h: Everyone passed on: %s"`, `LOOT_ROLL_NEED = "|HlootHistory:%d|h[Loot]|h: %s has selected Need for: %s"`, `LOOT_ROLL_ROLLED_NEED = "|HlootHistory:%d|h[Loot]|h: Need Roll - %d for %s by %s"` (probe/41.png). The posted recap names winners again (probe/42.png).

### Reputation tracker checks

For the private Need-roll record, the Reputation page, the warnings and the Group page's Rep column. The step-by-step version, with what to click and look for, is the maintainer's in-game checklist for the reputation tracker. These two are the client facts the tracker relies on; neither has been seen yet, so each is an assumption until a Finding is written.

**45.** **Action:** `/nsprobe guid` on a group member (or target them and `/run print(UnitGUID("target"))`), have them log out and back in, then read it again; do it once more on another day. **Expected:** the same GUID every time. Send back: the GUID before and after (the characters after `Player-`; they are the player's, so do not post them publicly).
- **Finding:**
- **Evidence:**

**46.** **Action:** let a Need roll end with a winner, once while you are in loot range and once while you stand outside it. Use `/run` to print the time of each event, or read the order from a probe log: `LOOT_ROLLS_COMPLETE`, the `won:` line and the `receives loot:` line. **Expected:** the tracker records the offense at the `won:` line whichever comes first. Out of range, `LOOT_ROLLS_COMPLETE` may never arrive; the `won:` line must still settle the roll. Send back: the order seen in each case.
- **Finding:**
- **Evidence:**
