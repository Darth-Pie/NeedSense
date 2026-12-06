# In-game check: icon, minimap button and its right-click menu

For `main` at commit 1de7fc2 or later (version `0.2.0-dev`); step 6's `Auto` row check needs the later commit that
keeps the guess while a spec is picked. None of these steps has been run in game yet. Do this list first:
it takes about fifteen minutes, most of it alone, and the loot-recap list (`in-game-checklist-loot-recap.md`) uses the
menu. Mark each step, and take a screenshot where it says 📸. Send the screenshots and anything that looked wrong.

NeedSense's own chat lines start with a small die icon and a purple `NeedSense`. Below, they are written without the
icon, as `NeedSense <text>`.

## 0. Before you start
- [ ] The repository is linked into `<Forever>\_forever_\Interface\AddOns\NeedSense` (README, "Installing").
- [ ] **Quit the game completely and start it again.** A `/reload` does not pick up new TOC lines or new files, and
      this version adds several (the icons in `Media\icons`, the loot recap files).
- [ ] Keep BugSack on, or type `/console scriptErrors 1` once, so any Lua error shows its full text.

## 1. AddOns list (character select)
- [ ] Open **AddOns**: NeedSense shows the white die with the purple arrow badge, and is not marked out of date. 📸

## 2. The button, alone
- [ ] In the world, the button sits on the minimap's edge, lower left: the die inside the round gold ring. 📸
- [ ] Hover it: the tooltip reads, line by line,
      `NeedSense 0.2.0-dev` / `Not in a group` / `Click: open or close. Drag: move.` / `Right-click: menu`. 📸
- [ ] Click it: the NeedSense window opens. Click again: it closes. Open it once more and press **Escape**: it closes.

## 3. Moving it
- [ ] Drag it around the minimap: it follows the cursor along the edge, not across the map.
- [ ] Let go somewhere new, type `/reload`: it comes back in the same place.
- [ ] Change the UI scale (Options, Graphics or Interface, "UI Scale"), then drag again: it still stays under the
      cursor. Set the scale back afterwards.

## 4. Hiding it
- [ ] `/ns minimap`: the button disappears and chat says
      `NeedSense minimap button hidden (/ns minimap shows it again)`, with an icon in front (a picture, not `|T…|t`
      text).
- [ ] `/reload`: it stays hidden.
- [ ] `/ns minimap` again: it comes back, and chat says `NeedSense minimap button shown`.
- [ ] `/ns help` lists `/ns minimap - show or hide the minimap button`, and every help line has a small icon in front.

## 5. The right-click menu, alone
- [ ] Right-click the button: a menu opens next to it. Top to bottom: `NeedSense 0.2.0-dev` with the die icon (a
      heading), `Group`, `Loot recap`, `Test an item…` with a dim `shift-click` on its right, then three tick rows
      (`Post advice in group chat`, `Boss loot notice`, `Leaving-instance notice`), `Hide minimap button`, `About and
      help`. There is no `You roll for` part while you are alone. 📸
- [ ] Look at the layout: the menu is about 220 pixels wide, no label runs under the `shift-click` hint or off the
      right edge, the rows are evenly spaced, and every icon is a small picture, not a box.
- [ ] A left-click on the button still opens and closes the window; it does not open the menu.
- [ ] Click the heading: nothing happens and the menu stays open. Click anywhere else on screen, or press **Escape**:
      the menu closes.
- [ ] `Group`: the window opens on the Group page. `Loot recap`: it opens on the Loot page, with no red error. `About
      and help`: it opens on the About page.
- [ ] `Test an item…`: the chat box opens with `/ns test ` in it and the cursor after the space. Shift-click an item
      from your bags and press Enter: a verdict prints. If the chat box doesn't open, chat should say
      `NeedSense Usage: /ns test <shift-click an item>` instead; note which. 📸
- [ ] On `Boss loot notice`, click right on the tick box: the menu closes, and reopening shows the tick changed. Do the
      same on `Leaving-instance notice` but click on the row's text. Both must work: the tick box must not swallow the
      click. Then click `Post advice in group chat` and reopen: it's unticked. Tick all three back on.
- [ ] Untick one of them, `/reload`, open the menu again: it is still unticked. Tick it back on.
- [ ] `Hide minimap button`: the button disappears and chat says
      `NeedSense minimap button hidden (/ns minimap shows it again)`. Type `/ns minimap` to bring it back.

## 6. In a group
Join any party; the steps below need nothing more than that.
- [ ] Hover the button: the second line reads `N in group, M inspected` (N counts you too), and a third line reads
      `Rolling for: <spec>`. 📸
- [ ] Open the window: M matches the number of `ok` marks in the Inspect column.
- [ ] Right-click the button: after `Test an item…` there is now a `You roll for` label, an `Auto (…)` row, and one
      row per spec of your class, each with a round marker that is filled on the chosen row. 📸
- [ ] With no spec picked, the `Auto` row shows NeedSense's guess for you, which on Forever is your class's possible
      specs ended with a `?`, for example `Auto (Balance/Cat/Bear/Resto?)` for a druid. The dot is on `Auto`. Write
      down what yours says.
- [ ] Click a spec row (click on its dot once, on its text another time): the menu closes, and the next time you open
      it that row has the dot. Hover the button: `Rolling for:` shows that spec. The `Auto` row still shows the same
      guess as before (for example `Auto (Balance/Cat/Bear/Resto?)`), not the spec you picked and not a bare `Auto`.
- [ ] Click the `You roll for` label: nothing happens and the menu stays open.
- [ ] Pick `Auto` again: the dot goes back to it, and `Rolling for:` shows the guess again.
- [ ] `/reload` while still in the group: the dot is where you left it.
- [ ] Leave the group and right-click again: the `You roll for` part is gone, and the rest of the menu is unchanged.

## 7. Other addons
- [ ] If you use a minimap addon (square minimap, button bag): note where the button ends up, and that right-click
      still opens the menu. 📸

## 8. First-login notice and `/ns announce`
- [ ] Type `/run NeedSenseDB.noticeSeen = nil`, then log out to the character list and log back in. One line appears
      in your chat, once: `NeedSense posts loot advice in group chat (party and raid) under your name. To stop it:
      right-click the minimap button, or type /ns announce off.` Scroll up through the login lines if you don't
      see it. 📸 If it is not there at all, say so: the client may drop a line printed this early.
- [ ] `/reload`: the line does not come again.
- [ ] `/ns announce off`: `NeedSense Posting advice in group chat is off. To turn it on: /ns announce on`. Right-click
      the button: `Post advice in group chat` is unticked.
- [ ] `/ns announce`: the same line again, and nothing changes. `/ns announce on`: `... is on. To stop it:
      /ns announce off`, and the menu row is ticked again.
- [ ] `/ns help` lists `/ns announce on (or off)`.
- [ ] Open the window's About page: the text above the two source lines ends with `... or type /ns announce off.`
      and does not run into the lines below it. 📸

## Send
Screenshots from steps 1, 2, 5, 6, 7 and 8, any red Lua error, and anything that looked wrong. Say whether
`Test an item…` opened the chat box, and what the `Auto` row said in step 6.
