# In-game check: master loot

For the branch that adds master-loot support (version `0.2.0-dev`). None of these steps has been run in game yet.
Do the reputation list (`in-game-checklist-reputation.md`) first if you can: this one uses the Loot page, the Reputation
page and the Group page. Mark each step, and take a screenshot where it says 📸. Send the screenshots, the `/dump` output
and chat lines it asks for, and anything that looked wrong.

Under master loot NeedSense still says who gains from each item, but no one rolls, so no roller is judged. When the
master looter gives an item away while another member gains a lot more from it, the record goes under the **master
looter**, marked "master loot", never under the player who received it. Like the rest of the record, it is private:
**if anything from the record ever appears in party, raid, instance or whisper chat, stop and send a screenshot.**

What you need: a 5-man group whose leader can set **Master Looter**, ideally with a second NeedSense user in it (steps 4,
5 and 6 are about what the other clients see), then a raid if you can get into one. Suggested order: steps 0 to 2 at the
start of a dungeon run; steps 3 to 8 and 11 through the run; step 9 in one boss kill with the probe on; steps 10 and 12
when the chance comes; step 13 whenever an award has happened.

The names below (Zed, Kaelith) are made up. You'll see your own group's names. Player GUIDs are the players' own: do not
post them publicly.

## 0. Before you start
- [ ] The repository is linked into `<Forever>\_forever_\Interface\AddOns\NeedSense` (README, "Installing").
- [ ] **Quit the game completely and start it again.** This change adds a new file and a TOC line, and `/reload` does not
      pick those up.
- [ ] Keep BugSack on, or type `/console scriptErrors 1` once, so any Lua error shows its full text.
- [ ] Posting in group chat is on (`/ns announce on`), so the advice in steps 3 and 4 can show.

## 1. Reading the loot method (design 6.1)
- [ ] Under **Group Loot**, in a party: `/dump C_PartyInfo.GetLootMethod()`. Send every value it prints.
- [ ] The leader sets **Master Looter** with you as the looter: run it again. Then with someone else as the looter: run it
      again. NeedSense expects the first value to be the master-loot method (`2`, or the client's
      `Enum.LootMethod.Masterlooter`), the second `0` when you are the looter and the looter's party number otherwise.
- [ ] In a raid under master loot, as the looter and as someone else: run it again. NeedSense expects the third value to be
      the looter's raid number. Send all the output: a different shape here means master loot is not detected, or the
      looter is not known.

## 2. The threshold and the receive lines (design 6.2, 6.4)
- [ ] `/dump GetLootThreshold()` under master loot. Send the value (`2` is Uncommon, `3` Rare). Change the threshold
      from the group menu and run it again: the value follows.
- [ ] `/dump LOOT_ITEM` and `/dump LOOT_ITEM_SELF`. NeedSense expects `%s receives loot: %s.` and `You receive loot: %s.`
      Send both.

## 3. Advice when the master looter opens the loot (design 6.3)
On the master looter's own client (you, as the looter):
- [ ] Open a boss's loot. One set of advice lines goes to group chat at once for each gear item at or above the
      threshold, naming who gains, such as `[NeedSense] [Robe of Embers] → Zed (<spec>) +100% over <their item>`.
      📸 chat.
- [ ] A Bind-on-Equip item gets advice only when someone gains from it: no "no clear upgrade" line for it. A
      Bind-on-Pickup item nobody gains from still gets its `no clear upgrade for anyone` line, as in a roll.
- [ ] Items below the threshold, and anything that is not gear (patterns, quest items), get no line.
- [ ] Close the loot window and open it again within 10 minutes: nothing new is posted.
- [ ] With posting off (`/ns announce off`), opening the loot posts nothing. Turn it back on.

## 4. Advice when the master looter links an item (design 6.3)
On a member's client (not the looter), with the looter **not** running NeedSense, or before the looter opens the loot:
- [ ] The master looter links an item in raid or party chat (`who wants [item]?`). One set of advice lines follows,
      posted by one NeedSense client in the group (the elected one), not by every client. 📸 chat.
- [ ] Someone who is not the master looter links an item: no advice follows.
- [ ] A line with five item links from the looter: advice for the first four only.
- [ ] The looter links the same item again within 10 minutes: nothing new.
- [ ] With the looter running NeedSense too: after the looter's own advice (step 3), the looter links that item: no second
      set from anyone, even a minute later.

## 5. An award on the Loot page (design 6.4, 6.6)
- [ ] The master looter gives an item to a player. On every NeedSense client in the group, the Loot page lists it under
      **Other** as `<name> · master loot · +N%` (the receiver's gain), with the other players' gains below. 📸 the row.
- [ ] Do this once with your client in loot range and once out of it (far from the corpse, or in another room). Note
      whether the row appears out of range: the "receives loot:" line may only reach clients in range.
- [ ] The row's **Report** link: **Make link**, and the details say `Master loot (no roll)` and hold no player name.
- [ ] Nothing about the award goes to chat on its own, and **Post** lists it as `[item] → <name>`, as for a roll.

## 6. A bad award, recorded under the master looter (design 4.2, 6.6 to 6.8)
Watch this from a client that is not the master looter's (a master looter's own awards are marked on their Loot page but
never recorded on their own client).
- [ ] The master looter gives an item to a player with no upgrade from it while another member gains 15% or more. The
      Loot page row has an orange line under the **master looter's** name: `As master looter: gave it to a player gaining
      at most +N% while <name> gained at least +N%`. 📸
- [ ] `/ns rep`: the master looter is listed with `<item>: As master looter: ...`, then the date, the instance and
      `master loot` (not `won` or `lost`). The receiver is not listed for it, and an entry the receiver already had is
      unchanged. 📸
- [ ] A second bad award: an item to a player who can't use it (plate to a cloth wearer) while someone else gains. The
      mark reads `As master looter: gave it to a player who can't use it while ...`.
- [ ] After the second award (2.0 points), the Group page's Rep column shows `⚠ 2 ML` for the master looter in the
      warning colour; with one award it shows `1 ML` in dim text. 📸 zoomed on the column.
- [ ] `/reload` inside the group: one line prints in your own chat, for example `Zed's past loot: as master looter, gave
      Robe of Embers away over an upgrade of at least +100% (Dec 7) and 1 other. /ns rep`. Nothing appears in group chat.
- [ ] A fair award (an item to the player who gains most, or with no big gain for anyone) adds nothing.

## 7. Switching loot method mid-run (design 6.5)
- [ ] Under master loot, award an item; switch to **Group Loot** and roll for one; switch back and award another. The
      Loot page has the roll under its boss and both awards under **Other**: nothing missing, nothing listed twice.
- [ ] A Need roll judged under group loot is recorded under the roller, as before; the awards under the master looter.
- [ ] Leaving the instance: the notice counts the awards as items, and does not count a master looter's mark as a "Need
      roll marked".

## 8. Items below the threshold
- [ ] Under master loot, note how items below the threshold are looted (a roll window, or free pickup by whoever loots).
      None of them appears as an award on the Loot page, and no one's own pickup appears as one either.

## 9. The loot history under master loot (design 6.5; needs the probe)
With the probe on (`/nsprobe autopost off`) through one master-loot boss kill:
- [ ] Note whether the probe logs `LOOT_HISTORY_UPDATE_DROP` for the master-looted drops, and whether the
      "receives loot:" line carries a `|HlootHistory:` link. Send the probe's log.
- [ ] Note whether one award prints its "receives loot:" line once or twice (plain, and again with a `|HlootHistory:`
      link), and what the probe logs as the line's 12th value (NeedSense expects the receiver's GUID). NeedSense takes
      the same item to the same player again within 2 seconds as one line printed twice.
- [ ] The Loot page shows no `Rolling` row for an awarded item, and no empty roll row.

## 10. An award to the master looter themselves
- [ ] The master looter gives a Bind-on-Pickup item to themselves. The Loot page reads `<name> · master loot, to
      themselves · +N%`, and nothing is added on the Reputation page, whatever the gains.
- [ ] Whether the master looter can then trade that item to another raid member (the game's trade window). Note the
      result: it decides whether a self-award could be passed on later.

## 11. A member offline at the award
- [ ] A member who would gain 15% or more goes offline (or disconnects) before an award of that item to someone with no
      upgrade. Nothing is recorded for the master looter: the offline member is not counted.
- [ ] The same with that member online but outside the instance (or far off, out of sight). Nothing is recorded: an
      award is judged only among the members your client can see. Run `/dump UnitIsVisible("party1")` (or the raid
      unit) with that member near you and again far off, and send both values: without that function, or if it reads
      `false` for a member standing beside you, no award is ever recorded.

## 12. A container opened under master loot
- [ ] Under master loot, a member who is not the looter opens a container from their bags (a lockbox) holding gear at or
      above the threshold. Note whether the other clients see a "receives loot:" line for it. On that member's own
      client no award is listed for it.
- [ ] On another member's client: whether the Loot page lists that item as an award, and whether the master looter
      gets a mark or a `/ns rep` line for it. If either, send a screenshot: NeedSense cannot yet tell such a pickup
      from an award, and the master looter would be recorded for an item they never handed out.

## 13. The item an award reads
Awards read the item from the chat line, rolls from the roll window.
- [ ] Hover the item on an award's row of the Loot page: its stats and item level match the item's tooltip in the loot
      window (or from a group-loot roll window for the same item). The gains on the row agree with the advice posted for
      it. 📸 both tooltips. A difference means the chat link reads differently from the roll window's.
- [ ] No Lua error in BugSack from any step.
