# NeedSense changelog

## 0.2.0-dev

First packaged build.

- Loot advice for Bind-on-Pickup group rolls: who the item suits best, "close call" when two
  players are too close to call, or no clear upgrade. It is posted in party, raid or instance chat
  under your name. When several group members run NeedSense, one copy posts.
- A notice in your own chat, the first time you log in, that NeedSense posts in group chat and how
  to stop it. `/ns announce off` and `/ns announce on` turn posting off and on, and so does the
  minimap button's menu.
- Loot recap: a private record of every group roll in a dungeon run, on a page where you can read
  it, post a summary to the group, or copy it as text.
- A minimap button with a right-click menu, and a window with Group, Loot and About pages.
- `/ns test <item>` judges an item for you alone. `/ns set <name> <spec>`, or `!ns <spec>` typed in
  group chat by any member, sets the spec a player is rolling for.
- Stat weights from Pawn Forever (MIT) are built in; see THIRD-PARTY-NOTICES.txt.
- A **Report** link on every roll on the Loot page, and `/ns report`, to tell the maintainer that a
  roll was graded wrong or that something does not work. The addon builds a GitHub issue link,
  pre-filled with a short summary and one line of data, which you copy into your browser; it needs
  a free GitHub account and carries no player names. The Loot page also keeps the newest 5 past
  runs for 7 days, nameless ("Player N"), so a roll can be reported after you leave the group;
  **Clear** deletes them. A count of the links you make (20 a day per character) stays on your PC.
  The About page shows the issues page.
- A private 90-day record of Need rolls that were unfair under every spec of the roller's class,
  on by default. NeedSense warns only you, in your own chat, when such a player is in your group;
  nothing from the record is ever posted in group chat or sent to other players. A "Track Need
  rolls" switch in the minimap menu and `/ns rep on` / `/ns rep off` turn it on and off, and
  `/ns rep clear` deletes it. A Reputation page lists the players, pardons one roll or a whole
  player, adds a note of your own and clears everything, and the Group page has a Rep column.
  The Loot page's orange marks now show the Need rolls NeedSense judged unfair, your own included; the record keeps only other players' rolls, and only while tracking is on. The first login with this
  version prints a one-time notice about it.
