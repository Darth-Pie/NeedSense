# In-game check: the reputation tracker

Master-loot awards recorded under the master looter have their own list:
[in-game-checklist-master-loot.md](in-game-checklist-master-loot.md).

For the branch that adds the reputation tracker (version `0.2.0-dev`). None of these steps has been run in game yet.
Do the minimap list (`in-game-checklist-minimap.md`) first, and ideally the loot recap list
(`in-game-checklist-loot-recap.md`): this one uses the menu, the Loot page and the Group page. Mark each step, and take a
screenshot where it says 📸. Send the screenshots, any chat lines it asks for, and anything that looked wrong. Checks 45
and 46 in `forever-client-notes.md` are the two client facts this list tests; write their Findings there too.

The tracker keeps a private 90-day record of Need rolls it judges unfair under every spec of the roller's class,
warns only you when such a player is in your group, and never posts any of it anywhere. Every step below that watches
chat is also checking that: **if anything from the record ever appears in party, raid, instance or whisper chat, stop
and send a screenshot.**

Suggested order: steps 0 to 2 alone (ten minutes, no group); steps 3, 4, 6 and 7 with a friend who has a character you can
group with; step 5 and 8 to 11 in one dungeon run with any group (step 9 also needs a roll that ends in a recorded offense);
step 12 in a raid if you can get into one.

The names below (Zed, Kaelith, Thorn) are made up. You'll see your own group's names. Player GUIDs are the players'
own: do not post them publicly.

## 0. Before you start
- [ ] The repository is linked into `<Forever>\_forever_\Interface\AddOns\NeedSense` (README, "Installing").
- [ ] **Quit the game completely and start it again.** This change adds new files and TOC lines, and `/reload` does not
      pick those up.
- [ ] Keep BugSack on, or type `/console scriptErrors 1` once, so any Lua error shows its full text.
- [ ] You need a dungeon group with Group Loot for steps 5 and 9, and a friend to group with for steps 3, 4, 6 and 7.

## 1. The one-time notice (design check 6)
Do this on a saved-variables file that has already shown the posting notice (any earlier login of this addon): the new
notice has its own flag, so existing users see it too.
- [ ] On the first login with this version, one line prints in your own chat: `NeedSense keeps a private 90-day record of
      Need rolls it judges unfair, and warns only you when one of those players groups with you. /ns rep off stops it;
      /ns rep clear deletes it.` 📸 It is not printed in group chat.
- [ ] `/reload`, then log out and in again: the line does not print a second time.
- [ ] If this account had never seen the posting notice (`Post advice in group chat`), that one prints first and this one
      after it, once each.

## 2. Nothing breaks without a group, and the commands answer
- [ ] `/ns rep`: the window opens on a **Reputation** page, after **Loot** in the page list. With nothing recorded it
      reads `No one recorded. NeedSense records a Need only when it was unfair under every spec of that player's class.` 📸
- [ ] `/ns help` has a line `/ns rep - the players NeedSense remembers (on, off, clear)`.
- [ ] Right-click the minimap button: the menu has a check **Track Need rolls**, after **Leaving-instance notice**, and it is
      ticked. 📸 the menu. Untick it and tick it again: no error, and the setting follows (next item).
- [ ] `/ns rep off` prints `Tracking Need rolls is off. To turn it on: /ns rep on`, and the menu's check is unticked.
      `/ns rep on` prints `Tracking Need rolls is on. To stop it: /ns rep off`, and the check is ticked again.
- [ ] `/ns rep nonsense` prints `Usage: /ns rep, /ns rep on, /ns rep off, or /ns rep clear`.
- [ ] The setting survives a `/reload`: turn it off, `/reload`, and the menu's check is still unticked. Turn it back on.

## 3. GUID stability across logouts (design check 1; client notes 45)
The store keys 90 days of records by character GUID. If a GUID changed at logout, one player's records would split.
- [ ] Group with a friend. Write down their GUID: target them and `/run print(UnitGUID("target"))`. They log out and back in
      (a full relog) and rejoin your group. Print it again: the same GUID. Send both lines.
- [ ] Do the same on another day (their GUID the next day, after a real logout), if you can. A changed GUID is a failure
      worth a screenshot: say how long they were offline and whether they changed realm or server.

## 4. Warnings on joining (design check 3)
You need a player on the record: either one a real roll recorded (step 5), or, to test this alone, one you add by hand in
step 7 with a note. A note always warns.
- [ ] A recorded or noted player **joins your group**: one line prints in your own chat, for example
      `Thorn's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 1 other. /ns rep` (a noted
      player: `Thorn: your note: "ninja'd the Gutgore Ripper". /ns rep`). Nothing appears in party, raid or instance
      chat. 📸 chat with the group tab and the general tab both visible.
- [ ] The line does not print again while that player stays in the group, even after another member joins or leaves, a
      boss kill, or a zone change.
- [ ] **You join their group** (they invite you, with the player already in it): the same one line prints for them as soon
      as the group list is known.
- [ ] That player leaves and rejoins your group: the line prints once more. A `/reload` inside the group prints it once
      more, too (the list of warned players is not saved).
- [ ] A player whose points are below 2.0 (one lost roll, 0.5, or one won, 1.0) and with no note prints no line.
- [ ] Your own character never gets a line, even if a roll of yours was marked.
- [ ] With `/ns rep off`: join a group with a recorded player: no line prints.

## 5. A roll that ends in a recorded offense (design check 2)
In a dungeon with Group Loot, wait for a Need roll that is unfair under every spec of the roller's class (an item that was a
clearly bigger upgrade for someone else, or no upgrade for anyone). If none happens, write "no recorded offense in this
run" in your notes: that is a result too, and step 6 can still be done with a note.
- [ ] While the roll is open: no orange mark on its row of the Loot page, and nothing new on the Reputation page. The mark
      and the record appear when the roll ends.
- [ ] When the roll ends, the Loot page row shows an orange line for that player, for example `Needed at most +2% while
      Kaelith gained at least +22%`, or `Needed when it was no upgrade for anyone`. The numbers say "at most" and "at
      least" and there is no `?` on them. 📸
- [ ] `/ns rep` lists that player with the item's name and the same text (`<item>: Needed at most +2% while ...`), then
      the date, the instance and `won` or `lost`. A roll the roller **won** counts `1.0 points`; one they **lost** counts
      `0.5`. Check it against who won on the Loot page. 📸
- [ ] The roller is not you: your own unfair Need rolls are marked on the Loot page but are never recorded, so you are not on
      the Reputation page.
- [ ] Where `LOOT_ROLLS_COMPLETE` falls (client notes 46). In loot range: the record appears when the winner line reaches
      chat, or within 3 seconds after the roll window closes if no winner line comes (then it counts `lost`, 0.5). Note
      which came first: the record, or the `won:` line. Stand **outside** loot range for another roll and see that the record
      still appears when the winner line arrives. A winner line that arrives 3 seconds or more after the roll closes
      leaves the record as lost, unchanged: that is meant. Each time, note whether the record is under the player who
      rolled Need on that row of the Loot page, not the winner or anyone else: a wrong name here would be a record against
      the wrong player.
- [ ] A roll for a second Need by the same player on a different item in the same run, under two specs, may add a
      `Needed for two specs in one run` line, at most one per player per run. Note it if you see it.
- [ ] Nothing from the record is in any chat line, **Post**, **Copy**, a whisper or a hidden message. 📸 the chat window.

## 6. Turning it off and deleting (design check 4)
- [ ] `/ns rep off`: a Need roll that would have been recorded (the Loot page still shows its orange mark) adds nothing on
      the Reputation page, and a recorded player joining the group prints no line. The Group page's Rep column still shows
      what is already stored.
- [ ] `/ns rep on` again: the next unfair roll is recorded.
- [ ] `/ns rep clear` opens a small **NeedSense** popup that reads `Delete every player NeedSense remembers? This cannot
      be undone.` with **Delete everything** on the left and **Cancel** on the right. 📸 Nothing is deleted yet: `/ns rep`
      still lists everyone.
- [ ] **Cancel**, the window's close button and Escape each close it without deleting.
- [ ] Open the popup with the Reputation window **open and in view**: the popup opens **in front of** the hub window, not
      behind it, and its buttons can be clicked. Do it from `/ns rep clear` and again from the page's **Clear** button.
      📸 the popup over the hub.
- [ ] The popup's layout: the text wraps inside the frame, both buttons are fully inside it, nothing is cut off.
- [ ] **Delete everything**: the popup closes, the Reputation page is empty at once (the empty-state sentence), and the
      Group page's Rep column reads `ok` for everyone.
- [ ] A Need roll that was judged before the clear but ends after it is not recorded. (Hard to stage: if it happens, note it.)

## 7. The Reputation page
Open it with `/ns rep`, or **Reputation** in the window's page list. Have at least two or three players on it (recorded
rolls, or add some with notes below).
- [ ] The look matches the Loot page: one row per player with the class icon, name, class, points (`1.5 points`) and
      `seen <date>`, highest points first; under it the evidence lines in dim text, each starting with the item's name and
      ending `· <date> · <instance> · won` or `lost`. The class icon is the class's, not a blank square. Nothing overlaps and
      nothing is cut off at the right edge. 📸
- [ ] **Scrolling with many rows.** Get the list long enough to scroll (add players by hand, step below, or use a long
      list from real rolls): the mouse wheel and the scroll bar both work, rows do not flicker or overlap, the last row is
      reachable, and a row with several offenses grows downward and pushes the next row with it. 📸 scrolled to the end.
- [ ] **The note box.** Click the box above the list: it takes focus (a caret shows, typing goes into it, not into the game).
      Escape lets go of it. Type a note, then press **Enter**: it is added, the box empties, and the player appears with
      `Your note: "..."` in the warning colour. 📸
- [ ] **Add note** with the same text does the same thing. With the box empty, `Type a note first.` prints in your own
      chat and nothing is added.
- [ ] Target a player who is in your group (or any player) and add a note: the note is stored for the target, and it is
      never added for yourself. With yourself targeted, **Add note** adds nothing and instead opens the list of group members (as with no target, next item), and that list does not include you.
- [ ] With **no target**, in a group: **Add note** opens a small list of the group's members to pick from; picking one stores the
      note for them. Outside a group with no target: `Target a player, or join a group, to add a note.` prints.
- [ ] A note longer than 120 bytes is cut at 120 bytes (the box stops taking more), and the stored note is the plain text
      you typed, no colours or links.
- [ ] A noted player joining the group prints the note's warning line (step 4) and never fades: still there after
      90 days (cannot be tested; note that it was not tested).
- [ ] **Pardon** beside one offense deletes that offense at once, with no question. A player left with no offense and no
      note disappears from the page.
- [ ] **Pardon** after the page changed under you: click **Pardon** on an offense at the moment a new one is recorded or
      another is pardoned. It must not delete a different offense than the one beside the button. (Hard to stage: note if you
      could not.)

## 8. The player-pardon popup
- [ ] **Pardon all** beside a player opens a **NeedSense** popup reading `Forget everything NeedSense recorded about
      <name>? This cannot be undone.` with **Pardon player** and **Cancel**. 📸 Nothing is deleted yet.
- [ ] It opens **in front of** the hub window, and its text wraps and its buttons sit inside the frame.
- [ ] **Cancel**, the close button and Escape change nothing. **Pardon player** removes the player (offenses and note) and the
      row disappears.
- [ ] With a long name, the name still fits in the popup text.
- [ ] Pardoning leaves the Loot page's orange marks for the current group alone (the page shows what happened that night).

## 9. The Group page and its Rep column
Open the Group page in a group. Do this with a mix of players: on the record with 2.0 or more points, on the record below
that, with a note, and not on the record.
- [ ] The columns read `Player`, `Class`, `Talents now`, `Loot spec`, `Inspect`, `Rep`, and the column text does not run
      into the next column. 📸
- [ ] **The warning mark.** A player with 2.0 or more active points shows `! 3` (the number of active offenses) in the
      warning colour. A player with a note and no offense shows `! note`. 📸 zoomed on the column. (The mark was the
      warning sign U+26A0 until 2026-12-08; it became `!` because the game font has no right arrow and so likely no
      warning sign either.)
- [ ] A player below the limit with at least one active offense shows the number in dim text (`1`). A player not on the
      record shows `ok`. Your own row shows nothing in the column.
- [ ] **Hover** a Rep cell that is not `ok`: a tooltip lists the evidence lines (the note first, then the offenses, newest
      first), the same texts as the Reputation page. It goes away when the mouse leaves. 📸 With `ok` or your own row: no
      tooltip.
- [ ] **Whether "Talents now" and long names still fit.** The Talents column is now 80 px wide and the Player column 120 px.
      On this client there is no talent data, so the cells may only say `?`; the check is that the header `Talents now` and
      whatever text a cell holds are not cut off or overlapping the next column. Look at the longest class name in the Class
      column (`Warlock`, `Paladin`) too. 📸
- [ ] A **long player name** (two words, such as `Thorn Ironfoot`, or the longest in your group) is not cut off and does not
      run into the Class column. Note which names are cut. 📸
- [ ] The loot-spec button's menu still opens and closes as before, and the Inspect column still moves from `?` to `ok`.
- [ ] With `/ns rep off`, the column still shows what is stored.

## 10. Marks on the Loot page
- [ ] Every orange mark on the Loot page belongs to a recorded offense (or, for you, one that would have been recorded):
      no mark on a roll that is not unfair under every spec of the roller's class. Compare a few Need rows with the
      Reputation page. Note any mark with no record and any record with no mark (except yours, and except with the tracker
      off, when marks still show but nothing is stored).
- [ ] The mark wordings are one of: `Needed at most +N% while <name> gained at least +N%`, `Needed lighter armor while <name>,
      who wears it, gained at least +N%`, `Needed a poor fit for their class while <name> gained at least +N%`, `Needed over
      <name>'s empty slot`, `Needed over <name>'s item with no useful stats`, `Needed when it was no upgrade for anyone`,
      `Needed for two specs in one run`, or the plain `Needed while <name> gained at least +N%`. Write down any other
      wording you see.
- [ ] The leaving-instance notice's `<m> Need rolls marked` counts these marks.

## 11. Warnings at load, and a long session
- [ ] `/reload` inside a group that has a recorded player in it: the line prints once (the warned list is not saved).
- [ ] Log out and in with a recorded player in your group: it prints once, after the group list is known.
- [ ] A group member whose GUID is not known yet when you join: the warning prints a moment later, once they are known, and
      not twice.
- [ ] No Lua error in BugSack from any step.

## 12. A raid roll with many users of the item (design check 5)
In a raid, if you can get into one, or write "no raid available".
- [ ] A raid roll that many players can use: when the roll ends, the game does not stall for a visible moment (no freeze
      of the frame rate, no hitch). Note the size of the raid and how long it hitched, if it did.
- [ ] The offense, if recorded, appears as usual.

## Send
The notice line from step 1, the screenshots from steps 2, 5, 6, 7, 8 and 9 (especially the popups in front of the hub, the
long-names and Talents now columns, the `!` cells and the hover tooltip), the before-and-after GUIDs from step 3, the order
in which the record and the `won:` line appeared in step 5, every red Lua error, and anything that looked wrong. Say whether
anything from the record ever reached group chat (it should never).
