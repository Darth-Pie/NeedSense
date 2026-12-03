# In-game check: icon and minimap button

For commit 361b289. Mark each step, and take a screenshot where it says 📸. Send the screenshots and anything that
looked wrong.

## 0. Before you start
- [ ] The repository is linked into `<Forever>\_forever_\Interface\AddOns\NeedSense` (README, "Installing").
- [ ] **Quit the game completely and start it again.** A `/reload` does not pick up a new TOC line or a new file, and
      this change adds both (`## IconTexture`, `UI\Minimap.lua`).
- [ ] Optional, to see Lua errors: `/console scriptErrors 1` once in game.

## 1. AddOns list (character select)
- [ ] Open **AddOns**: NeedSense shows the white die with the purple arrow badge, and is not marked out of date. 📸

## 2. The button
- [ ] In the world, the button sits on the minimap's edge, lower left: the die inside the round gold ring. 📸
- [ ] Hover it: the tooltip reads
      `NeedSense 0.2.0-dev` / `Not in a group` / `Click: open or close. Drag: move.` 📸
- [ ] Click it: the NeedSense window opens. Click again: it closes. Open it once more and press **Escape**: it closes.

## 3. Moving it
- [ ] Drag it around the minimap: it follows the cursor along the edge, not across the map.
- [ ] Let go somewhere new, type `/reload`: it comes back in the same place.
- [ ] Change the UI scale (Options, Graphics or Interface, "UI Scale"), then drag again: it still stays under the
      cursor. Set the scale back afterwards.

## 4. Hiding it
- [ ] `/ns minimap`: the button disappears and chat says
      `NeedSense: minimap button hidden (/ns minimap shows it again)`.
- [ ] `/reload`: it stays hidden.
- [ ] `/ns minimap` again: it comes back, and chat says `NeedSense: minimap button shown`.
- [ ] `/ns help` lists `/ns minimap - show or hide the minimap button`.

## 5. In a group
- [ ] Join any party. Hover the button: the second line reads `N in group, M inspected`. N counts you too. 📸
- [ ] Open the window: M matches the number of `ok` marks in the Inspect column.

## 6. Other addons
- [ ] If you use a minimap addon (square minimap, button bag): note where the button ends up. 📸

## 7. Right-click menu
Added with the loot recap (commit 452de07). Steps 2 and 5 now also show a `Right-click: menu` line in the tooltip, and
in a group a `Rolling for: <spec>` line; that is expected. Do this step both alone and in a group.
- [ ] Right-click the button: a menu opens next to it. Top to bottom: `NeedSense 0.2.0-dev` with the die icon (a
      heading), `Group`, `Loot recap`, `Test an item…` with a dim `shift-click` on its right, then (only in a group)
      `You roll for` with `Auto (…)` and one row per spec of your class, then three tick rows (`Post advice in group
      chat`, `Boss loot notice`, `Leaving-instance notice`), `Hide minimap button`, `About and help`. 📸
- [ ] Look at the layout: the menu is about 220 pixels wide, no label runs under the `shift-click` hint or off the
      right edge, the rows are evenly spaced, and every icon is a small picture, not a box.
- [ ] A left-click on the button still opens and closes the window; it does not open the menu.
- [ ] Click the heading and the `You roll for` label: nothing happens and the menu stays open. Click anywhere else on
      screen, or press **Escape**: the menu closes.
- [ ] `Group`: the window opens on the Group page. `Loot recap`: it opens on the Loot page, with no red error. `About
      and help`: it opens on the About page.
- [ ] `Test an item…`: the chat box opens with `/ns test ` in it and the cursor ready. Shift-click an item from your
      bags and press Enter: a verdict prints. If the chat box doesn't open, chat should say
      `Usage: /ns test <shift-click an item>` instead; note which.
- [ ] In a group, `You roll for`: the `Auto` row shows NeedSense's guess for you, for example `Auto (Druid-Resto?)`
      (the `?` marks a guess). Click a spec row: the menu closes, and the next time you open it that row has the dot.
      Hover the button: `Rolling for:` shows that spec. Pick `Auto` again: the dot goes back to it.
- [ ] On `Boss loot notice`, click right on the tick box: the menu closes, and reopening shows the tick changed. Do the
      same on `Leaving-instance notice` but click on the row's text. Both must work: the tick box (and the dot of a
      spec row) must not swallow the click. Then click `Post advice in group chat` and reopen: it's unticked. Tick it
      again.
- [ ] `/reload`, open the menu again: the three ticks and the dot are as you left them.
- [ ] `Hide minimap button`: the button disappears and chat says `minimap button hidden (/ns minimap shows it again)`.
      Type `/ns minimap` to bring it back.
- [ ] Out of a group the `You roll for` part is missing, and the rest of the menu is unchanged.

## Send
Screenshots from steps 1, 2, 5, 6 and 7, any red Lua error, and anything that looked wrong. For step 7, say whether
`Test an item…` opened the chat box, and what the `Auto` row said.
