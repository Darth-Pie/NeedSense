# NeedSense changelog

## 0.3.1

- Thin lines are now the same thickness everywhere in the window. At many UI scales some were drawn
  one pixel thick and others two.

## 0.3.0

NeedSense matches your UI.

- With ElvUI or EllesmereUI, NeedSense's windows take that UI's look, accent color and font, and
  follow along when you change them.
- Without either one, NeedSense has a new dark green look.
- New in the minimap button's menu: "Match ElvUI or EllesmereUI". Untick it to keep NeedSense's own
  look. It takes effect after a `/reload`.
- The windows, buttons, text boxes, scroll bars and menus are now the game's own, so they behave as
  they do elsewhere.
- Clicking the `[Loot recap]` link no longer changes how the game handles other chat links.
- Newer stat weights, from Pawn Forever 1.4.2, so some drops are judged differently than before.

## 0.2.0

First packaged build, and a work in progress: please use the **Report** link (below) on any roll
that looks graded wrong.

- Loot advice for group rolls on gear, Bind-on-Pickup and Bind-on-Equip alike: who the item suits
  best, "close call" when two players are too close to call, or no clear upgrade (never posted for
  a Bind-on-Equip item; "no clear upgrade by its stats" for an item with an effect NeedSense cannot
  score). It is posted in party, raid or instance chat
  under your name. When several group members run NeedSense, one copy posts. The copies' hidden
  messages are accepted only from the group member they name, so one player cannot speak for
  another's copy or write rolls into your loot recap. A typed line that starts with `[NeedSense]`
  counts only from a member whose copy has said hello, so it cannot silence advice.
- A notice in your own chat, the first time you log in, that NeedSense posts in group chat and how
  to stop it. `/ns announce off` and `/ns announce on` turn posting off and on, and so does the
  minimap button's menu.
- Loot recap: a private record of every group roll in a dungeon run, on a page where you can read
  it, post a summary to the group, or copy it as text.
- A minimap button with a right-click menu, and a window with Group, Loot and About pages.
- `/ns test <item>` works out an item for your group and shows the result to you alone. `/ns set <name> <spec>`, or `!ns <spec>` typed in
  group chat by any member, sets the spec a player is rolling for.
- Stat weights from Pawn Forever (MIT) are built in; see THIRD-PARTY-NOTICES.txt.
- A **Report** link on every roll on the Loot page, and a **Report a problem** link at the top of
  the window (or `/ns report`), to tell the maintainer that a roll was graded wrong or that
  something does not work. The addon builds a GitHub issue link, pre-filled with a short summary
  and one line of data, which you copy into your browser; it needs a free GitHub account and
  carries no player names. The Loot page also keeps the newest 5 past
  runs for 7 days, nameless ("Player N"), so a roll can be reported after you leave the group;
  **Clear** deletes them. A count of the links you make (20 a day per character) stays on your PC.
  The About page shows the issues page.
- A private 90-day record of Need rolls that went clearly against the loot under every spec of the
  roller's class (a much bigger upgrade for someone else, no upgrade for anyone, or Needs for two
  specs in one run), on by default. NeedSense tells only you, in your own chat, when such a player
  is in your group; nothing from the record is ever posted in group chat or sent to other players.
  A "Track Need rolls" switch in the minimap menu and `/ns rep on` / `/ns rep off` turn it on and
  off, and `/ns rep clear` deletes it. The Reputation page lists the players, pardons one roll or a
  whole player, adds a note of your own and clears everything, and the Group page has a Rep column.
  The Loot page shows an orange line on each Need roll the record would note, your own included;
  the record keeps only other players' rolls, and only while tracking is on. The first login with
  this version prints a one-time notice about it.
- Master loot (not yet tried in game). NeedSense still posts its advice: when the master looter
  opens a boss's loot (their own copy posts), and when the master looter links an item in group
  chat (one copy in the group posts). It covers every gear item at or above the loot threshold; a
  Bind-on-Equip item gets a line only when someone gains from it. The Loot page lists each award
  under **Other** with who received it and each player's gain. An award to a player who gains
  little or nothing from the item, while another group member gains a lot more, is recorded under
  the master looter: marked "master loot" on the Reputation page and in the line you see when they
  join, and "ML" in the Group page's Rep column. The player who received the item is never
  recorded, and an award the master looter gives to themselves never is.
