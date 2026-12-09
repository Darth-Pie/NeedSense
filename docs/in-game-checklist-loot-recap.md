# In-game check: loot recap, notices, Loot page, sharing and class icons

For `main` at commit 1de7fc2 or later (version `0.2.0-dev`); step 7's order check needs the later commit that adds
roll ages to the share messages, on both clients. None of these steps has been run in game yet. Do the minimap list
(`in-game-checklist-minimap.md`) first: this one uses its menu. Mark each step, and take a screenshot where it says 📸.
Send the screenshots, any chat lines it asks for, and anything that looked wrong. The numbered checks 31 to 39 in
`forever-client-notes.md` are the same facts in short form; this list is the order to do them in.

Suggested order: step R first, in the next dungeon run (it checks the fixes from the 2026-12-03 run); steps 0 and 1
alone (five minutes); steps 2 to 6, 8 and 9 in one dungeon run with any group; step 7 when a friend with NeedSense can
join you.

## R. Fixes from the 2026-12-03 run (branch `fix/in-game-run-2026-12-03`), check these first
The run found four faults: every recap said `everyone passed` and every notice `0 to you`; a plate belt nobody could
wear got no advice; and a level-50 Bear was named only as a `poor stat fit` for a Strength/Dodge two-hand mace.
- [ ] The repository has the branch checked out (`git -C <repo> branch --show-current` prints
      `fix/in-game-run-2026-12-03`). It adds no files, so `/reload` is enough; no restart needed.
- [ ] Out of combat, type each and send what prints (📸 all three):
      `/dump LOOT_ROLL_ALL_PASSED`, `/dump LOOT_ROLL_NEED`, `/dump LOOT_ROLL_ROLLED_NEED`. Each should begin
      `|HlootHistory:%d|h[Loot]|h: ` like `LOOT_ROLL_WON` did. NeedSense reads either form; this only confirms it.
- [ ] **Winners are recorded.** After the first boss's rolls end, `/ns loot`: each row shows its winner with their
      choice and roll (for example `Zed Need 46 +2%`), and the others' choices in the dim line. `Everyone passed` shows
      only on an item everybody passed. 📸
- [ ] **The notices count your items.** Win a roll, then the boss notice (and the `Left <dungeon>` line) says
      `1 to you` or more, not `0 to you`. 📸
- [ ] **Post names the winners.** Press **Post**: each `[NeedSense recap]` line reads `[Item] — <winner>`, and
      `everyone passed` appears only where everybody passed. 📸
- [ ] **Greed away for an item nobody can use.** An item no one in the group can equip (plate with no warrior or
      paladin, a wand with no caster), even one with an `Equip:` effect, gets
      `[NeedSense] [Item]: no clear upgrade for anyone — greed away` in group chat. 📸 An item someone CAN use that is no
      upgrade and has an unusual `Equip:` effect gets
      `[NeedSense] [Item]: no clear upgrade by its stats (has an effect not scored)`, with no "greed away" (owner
      decision 2026-12-09). 📸
- [ ] **Leveling specs judge fit by their level-60 weights.** A player under 60 whose spec wants an item's stats is
      named for it, not left in `(poor stat fit: …)` (the 2026-12-03 case: a Bear and a Strength/Dodge/Crit
      two-hand mace). 📸 any `poor stat fit` line, with the item's tooltip, so it can be checked. Also 📸 the
      opposite: a leveling player named for an item whose stats look wrong for them.

NeedSense's own chat lines start with a small die icon and a purple `NeedSense`. Below, they are written without the
icon, as `NeedSense <text>`.

The names below (Zed, Kaelith) are made up. You'll see your own group's names.

## 0. Before you start
- [ ] The repository is linked into `<Forever>\_forever_\Interface\AddOns\NeedSense` (README, "Installing").
- [ ] **Quit the game completely and start it again.** This change adds new files and TOC lines, and `/reload` does not
      pick those up.
- [ ] Keep BugSack on, or type `/console scriptErrors 1` once, so any Lua error shows its full text.
- [ ] You need a dungeon group with Group Loot. Steps 7 and 8 need a second person who also runs NeedSense; step 9 is
      for a raid, if you can get into one.

## 1. Nothing breaks without a group
- [ ] `/ns loot`: the window opens on a **Loot** page between Group and About. It reads
      `No group rolls yet. They appear here while you are in a group, and are cleared when you leave it.` 📸
- [ ] `/ns help`: every line has a small icon, and there is a `/ns loot` line.
- [ ] `/ns test` on any item: the verdict prints with the NeedSense icon in front, as a picture (not `|T…|t` text).

## 2. Loot notices
Run a dungeon. Keep notes of the lines NeedSense prints to your own chat.
- [ ] After a boss's loot is rolled and a few seconds pass, one line prints:
      `NeedSense <boss>: <n> items, <k> to you. [Loot recap]`. It prints once per boss, not once per item. 📸
      The boss name is the real one (not `Boss 123`). If it says `Boss <number>`, write that number down.
- [ ] Trash drops (no boss) print no notice.
- [ ] Click `[Loot recap]` in the line: the NeedSense window opens on the Loot page. No red error, and no empty
      tooltip appears. 📸 (If clicking does nothing, the line should end `(/ns loot)` instead: note which you saw.)
- [ ] Click an ordinary item link in chat afterwards: its tooltip still opens.
- [ ] Right-click a player's name in chat and use its menu entries (Whisper, Invite, Target and so on), once out of
      combat and once in combat. Note any "Interface action failed" message or blocked-action error that names
      NeedSense, with the entry you used and whether you were in combat. 📸
- [ ] Walk out of the dungeon: `Left <dungeon>: <n> items, <k> to you, <m> Need rolls marked. [Loot recap]` prints
      (the `<m>` part is missing when nobody was marked). The dungeon name is the real one. 📸
- [ ] If the group goes on to a second dungeon (or back into the same one) and leaves it before any roll there: no
      `Left …` line prints, and in particular none that names the first dungeon.
- [ ] In the minimap menu, untick `Boss loot notice`, kill another boss: no boss line. Untick `Leaving-instance
      notice`, leave: no `Left …` line. Tick both back on.

## 3. The Loot page
Open it from the minimap menu (**Loot recap**), `/ns loot`, or the link.
- [ ] The header shows the dungeon, then `<n> rolls · <k> to you · cleared when you leave the group`, with **Post**,
      **Copy** and **Clear** buttons. 📸
- [ ] One section per boss, newest first, with the boss's real name, then a folded **Trash** section. Click a section
      heading: it folds and unfolds.
- [ ] Each row: the item link in its quality colour, `NeedSense: <first line of its verdict>` (a green or blue item
      you couldn't win still gets one, and so does a Bind-on-Equip item), the winner with their choice,
      roll and gain (for example `Zed Need 46 +2%`), and the other players' gains in dim text. 📸
- [ ] Hover an item link: the item tooltip shows, and goes away when you move off.
- [ ] Rows do not overlap and nothing is cut off at the right edge. A row with many players wraps onto more lines and
      the next row moves down with it. 📸 (Look at the longest one.)
- [ ] The Need choice shown is right. NeedSense reads the roll lines through the client's own `LOOT_ROLL_*` strings
      (step R checks their form): compare a few Need rows with what you saw in the roll window or in chat. If a Need
      roller shows as `Greed` or as nobody, copy that player's roll lines out of chat word for word.
- [ ] Someone who chose Need on an item they can't use (for example plate on a mage) appears in the dim line as
      `<name> can't use (Need)`, whether or not they won. If you see it, 📸.
- [ ] A roll still open shows `Rolling` or `still rolling`; a roll everyone passed shows `Everyone passed`. Once the
      winner's line is in chat, the row shows the winner, never `Rolling`: if a row stays on `Rolling` after the item
      was won, 📸 it and copy that roll's chat lines.
- [ ] Scroll the page with the mouse wheel and the scroll bar: smooth, nothing flickers.

## 4. Marks
Marks are the orange lines for a Need roll on an item that was far better for someone else.
- [ ] If someone Needed an item that helped another player much more, their row has an orange line such as
      `Zed: Needed at +2% while Kaelith gained +22%`, or `Needed when it was no upgrade for anyone`. When the item's
      stats suit the roller's spec badly, the mark adds `(stats a poor fit)`, for example
      `Zed: Needed at +30% (stats a poor fit) while Kaelith gained +22%`. A mark with a higher number for the roller
      and no `(stats a poor fit)` is wrong. A player the item's announcement named (in a `by build:` line too) never
      gets a mark for that item: 📸 if one does, copy that announcement. Marks are for
      your eyes only: check none of them appears in group chat, in **Post**, in **Copy**, or in any whisper.
- [ ] If no such roll happens, write "no marked roll in this run" in your notes. That is a result too.

## 5. Post, Copy and Clear
- [ ] **Post** (in a group): lines go to party or raid chat, each starting `[NeedSense recap]`, one per boss plus one
      `Trash:` line, at most 6, each with item links and winners (`[Item] — Zed`). No gains, no marks. 📸 Chat shows
      them in order. After more than five bosses, the first line reads `[NeedSense recap] +N earlier` and the lines
      after it are the newest bosses and Trash.
- [ ] Press **Post** again at once: it is greyed out for a minute and nothing more is posted.
- [ ] Post with `Post advice in group chat` unticked in the menu: it still posts.
- [ ] Out of a group, or with nothing recorded, **Post** says so in your own chat instead of posting.
- [ ] **Copy**: a small window opens with the text already selected and `Ctrl+C to copy`. Press Ctrl+C, close it
      (**Close** or Escape), paste into a chat box or a text file: plain item names, no link codes and no marks. 📸
- [ ] **Clear**: the rows disappear at once, without asking.

## 6. Leaving, relogging and reloading
- [ ] Reload mid-run (`/reload`) while in the group: the Loot page still has every roll.
- [ ] **Quit and log in again** (a full relog, not `/reload`) while still in the same group: the Loot page still has
      the rolls. It needs a group you were in before, with the same people. NeedSense waits up to 10 seconds after the
      world loads for the group list before it decides; look at the page about 15 seconds after the world loads. 📸
      This is the one that depends on how slow your login is; if the rolls are gone, say how long the login took and
      whether the group list was complete.
- [ ] After that relog, a new roll is added to the same list.
- [ ] Leave the group while outside the dungeon: the Loot page is empty. Join another group: still empty.
- [ ] If you can: log out in a group, have the group disband while you are away, log in alone: the Loot page is
      empty.

## 7. Sharing with another NeedSense user
Two people, both running NeedSense with `Post advice in group chat` on, in one dungeon group. Call them A and B.
- [ ] A and B run a boss together. Compare the Loot page on both: the same rolls, in the same order. 📸 each
- [ ] B steps out of range (or out of the instance) while A's group rolls on an item, then comes back. B's Loot page
      still lists the roll with its winner, not `Rolling` (the choices and winner come from the loot lines B received),
      and its gains show `?`.
- [ ] Handles: both type this as one line, and compare the numbers:
      `/run local R=NeedSenseDB.loot.runs local r=R[#R] if r then local h={} for i,x in ipairs(r.rolls) do h[#h+1]=tostring(x.handle) end print(table.concat(h,", ")) end`
      The same roll should have the same number on both clients, and no number should repeat on one client. Send both
      lines.
- [ ] The main case: B joins mid-run. B is invited while **outside** the dungeon, then walks or teleports in. Within
      about half a minute of zoning in, B's Loot page fills in with the rolls it missed. They carry no gains (`?`) and
      no marks. 📸 Players who were in the group earlier but have left show by their name, not as `?`.
- [ ] Also try: B logs in again while inside the instance; B gets the missed rolls the same way.
- [ ] The rolls B received sit in time order among B's own: a boss killed before B joined shows below the bosses B
      saw (sections are newest first), not at the top. 📸 B's page next to A's: the sections come in the same order.
      If A runs a NeedSense older than this one, A's rolls land at the top of B's list instead; that is expected.
- [ ] Count check (the share messages are paced to fit the client's limit on hidden messages: 4 at once, then 1 a
      second): once the newcomer's page has stopped filling in (wait about one second per missed roll, plus half a
      minute), both type this as one line and send both numbers. With no roll still open, the newcomer's count should equal the other's; fewer means some share
      messages were dropped. (A share message the client refuses 10 times in a row, one try a second, is given up
      with the rest of its roll, so a short count can also mean the client kept refusing: say how many are missing.)
      `/run local R=NeedSenseDB.loot.runs local r=R[#R] print(r and #r.rolls or 0)`
- [ ] A raid-size roll (many players): the newcomer gets all of its choices, none missing. (The share messages are
      split to fit 255 bytes; this checks that Forever keeps them whole.) Note if the choices are cut short.
- [ ] A newcomer who is still loading (log in and straight away join): the rolls arrive anyway, perhaps a few seconds
      later than usual (the request waits until NeedSense has decided whether to keep its saved rolls). If they don't,
      say how many seconds after the world loaded you waited.
- [ ] If a missed roll's item had never been seen by B's client, it may show as `item:<number>` for a moment; within
      a few seconds (or after a `/reload`) it becomes the item's name. One that stays `item:<number>`, 📸.
- [ ] After B joins late, the group resets the dungeon and kills a boss B only knows from A's share: the new kill's
      loot goes into a new section list (a new run), not under the old boss section. B gets no boss notice for the
      bosses it only got from A.
- [ ] B unticks `Post advice in group chat` and then joins late: B gets nothing from A and keeps only what it saw
      itself. That is meant, not a failure. Then B ticks it again while inside: B asks again, and within about half a
      minute gets the missed rolls.
- [ ] The announcer turns `Post advice in group chat` off: the other user posts the next BoP verdict at once, with no
      2-second wait (check 39).
- [ ] A recap posted by one NeedSense user (the `[NeedSense recap]` line) does not make another copy go quiet on that
      item: the next advice on a re-roll of it still posts.

## 8. Class icons
- [ ] Open the Group page in a group: each row shows a small class icon before the class name. 📸 Icons are the
      class's, not blank squares and not the whole class sheet.
- [ ] The class name is not cut off (a long one such as `Warlock`, `Paladin`).
- [ ] The loot-spec button's menu still opens and closes as before (the small drop-down triangle shows at the button's right edge).
- [ ] Type `/run print(GetSpecializationInfoByID and GetSpecializationInfoByID(1484))` and
      `/run print(CLASS_ICON_TCOORDS and "sheet" or "no sheet")`; send both lines. They tell which way the icon is
      found.

## 9. Item information
- [ ] `/run print(GetItemInfo(9447))` and `/run print(C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(9447))`:
      at least one prints the item's name and link. If an item ID is refused, send what printed.

## 10. Report link (branch `report-link`; it adds files, so quit the game and start it again)
The GitHub issue forms are under `.github/ISSUE_TEMPLATE/` and take effect once pushed; the `grading` and `bug` labels
must exist on GitHub first. Use a throwaway line of text as the reason, and don't submit the form unless you mean it.
- [ ] **A roll.** On the Loot page click **Report** on a roll. The box "Report this grading" opens with an empty reason
      and no link. Type a few words, press **Make link**: the link shows selected. Ctrl+C, then paste it into a
      browser. The GitHub form opens filled in: the title `Graded wrong: <item> (<id>)`, your reason, the details
      (a summary with "Player N" names and a line starting `NSR1`) and the versions, with the `grading` label. 📸
- [ ] The details hold no real player name, yours included, and no GUID.
- [ ] **Past runs.** Leave the group, open the Loot page: "Past runs (n)" shows the run, its rows read "Player N", and
      **Report** works there too (same steps as above).
- [ ] **`/ns report`** opens "Report a problem". Make link and paste: the `bug` form opens with the settings in the
      details, the label `bug` and the versions. `/ns help` shows the line for it.
- [ ] **About page.** It shows the work-in-progress line, then the issues box. Click it: the link is selected, and
      typing puts the link back.
- [ ] **Report box behaviour.**
  - The URL box shows the link selected, and Ctrl+C copies all of it.
  - Escape closes the box with and without focus.
  - Alt+Z with the box open, then Alt+Z again, and Make link still works.
  - Pressing Make link again with nothing changed shows the same link and does not count it.
- [ ] **Layout and fonts.**
  - In the report box, the title and the reason label do not crowd each other, the note wraps inside the frame above
    Close, and the box height (214) is enough at the client's real font sizes.
  - The cap text ("You've made a lot of reports today; thank you...", small, in the warning colour) fits beside Make
    link without running under the button. It shows only after 20 links in a day, so if you can't see it, say so
    and it will be checked another way.
  - On the Loot page, the Report link sits at each row's top right, readable and clickable, not over the winner text;
    a long winner line ("Name · Need 99 · +22%") is cut before the link, not under it; the hover colour shows.
  - "Past runs (n)" sits below the empty text without overlapping it, each run unfolds to "Player N" rows, and the
    list scrolls when long.
  - On the About page, the rejected-events line does not collide with the issues box.

## Send
Step R's three `/dump` lines and screenshots, screenshots from steps 1, 2, 3, 5, 6, 7 and 8, the two lines from step 7's handle check and step 8's last bullet, every
red Lua error, any "Interface action failed" or blocked-action message from step 2's name menu, and any chat line
from step 3 that disagrees with a Need row. Say which notice mechanism worked (the
clickable `[Loot recap]` or the `(/ns loot)` fallback).
