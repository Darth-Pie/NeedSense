**When gear drops for a group roll, NeedSense works out who the item is the biggest upgrade for and says so in group chat.**
An addon for **World of Warcraft: Forever**.

![AI-generated animation: a white die tumbles, lands showing three, and a lavender badge with an up arrow pops up beside it.](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/needsense-die.gif)

*The NeedSense die. AI-generated with Meshy, finished in Blender.*

Need or Greed? Most loot friction in a group comes from not knowing who an item really helps.
NeedSense compares the drop with what each player is wearing, for the spec they roll for, using
Pawn Forever's stat weights. Then it posts a short, neutral suggestion in party, raid or instance
chat: who the item suits best, that it is a close call, or that it is no clear upgrade for anyone.
It only suggests. It never rolls and never hands out loot: the group still decides.

> **A work in progress.** NeedSense is new, and it will take weeks or months of real groups to iron
> out its rough edges. If a drop looks graded wrong, or anything misbehaves, please tell us: see
> *Reporting a problem* below.

> **It posts in group chat under your name, and this is on by default.** To stop it, right-click
> the minimap button and untick "Post advice in group chat", or type `/ns announce off`.
> NeedSense tells you this once, in your own chat, the first time you log in with it.

## Features

- **Roll advice in group chat** for Bind-on-Pickup and Bind-on-Equip gear: who the item helps most,
  and by how much.
- **Only you need it.** Anyone in the group, with or without the addon, can type `!ns <spec>` in
  group chat to say which spec they roll for. When several players run NeedSense, one copy posts
  and the others stay quiet.
- **Master loot** too: advice when the master looter opens the loot or links an item in chat.
- **Loot page:** every gear roll of the run, by boss: who won it, with what roll, and how much each
  player would have gained. Post a short recap to the group, or copy it as text.
- **Group page:** each member's class, the spec they roll for and their inspect state. Change a
  spec from the dropdown.
- **Test any item:** `/ns test <item>` shows what NeedSense would say, to you alone, and names any
  effect it does not score.
- **A private Need-roll record:** NeedSense notes, on your PC only, Need rolls that went clearly
  against how the loot should have gone, and tells you, and only you, when one of those players is
  in your group again. It is never posted, whispered or shared.
- **Leveling and max level:** Pawn Forever's weights are built in, so there is nothing else to
  install. Leveling weights are used below level 60, max-level weights at 60.
- **Matches your UI:** with ElvUI or EllesmereUI, the windows take that UI's look, accent color and
  font, and follow along when you change them. You can also keep NeedSense's own look.

## What it looks like

![Group chat: NeedSense's advice on a dropped item](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-roll-advice.png)

*When gear drops, NeedSense posts who it helps most, and by how much.*

![The Group page: four players with their class, spec and inspect state](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-group-page.png)

*The Group page: each member's class, the spec they roll for and their inspect state.*

![The Loot page: a run's gear rolls by boss](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-loot-page.png)

*The Loot page: every gear roll of the run, who won it, and how much each player would have
gained.*

![/ns test output in chat](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-test-not-scored.png)

*`/ns test` shows what NeedSense would say about any item, only to you, and names any effect it
does not score.*

![The minimap button's right-click menu](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-minimap-menu.png)

*Right-click the minimap button for the menu: open a page, test an item, and turn each notice on
or off.*

![The Reputation page](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-reputation-page.png)

*The Reputation page: your private record of players, with your own notes and the Need rolls
NeedSense noted. Noted rolls are deleted after 90 days, and nothing here is ever sent.*

Player names in the screenshots are blurred.

## Commands

- `/ns` (or `/needsense`), or a click on the minimap button: open the window.
- `/ns test <item>`: work out an item for your group, shown to you alone.
- `/ns set <name> <spec>`: set the spec a group member rolls for.
- `/ns announce on` / `/ns announce off`: turn posting in group chat on or off.
- `/ns loot`: open the Loot page.
- `/ns rep`: open the private Need-roll record. `/ns rep off` turns it off, and `/ns rep clear`
  deletes everything in it.
- `/ns report`: make a link for reporting a problem.
- `/ns help`: list every command.
- In group chat, for anyone: `!ns <spec>` to say which spec you roll for, `!ns` to be whispered
  what NeedSense has you down as, `!ns auto` to clear it.

## Good to know

- **Specs can be a guess.** The Forever client reports one spec per class, so for a player who has
  not declared a spec, NeedSense uses the spec of their class that suits the item best, shown with a
  `?`. Advice for hybrids, tanks and healers can be wrong until the player types `!ns <spec>`.
- **Some effects can't be scored:** most Use and Equip effects, set bonuses and chance-on-hit
  effects. NeedSense still suggests from the stats it can read and says the item has an effect it
  did not score.
- **Master loot support is new** and has not been tried in game yet.
- It is written for the **English** game client; other languages are untested.

## Your privacy

- **What leaves your PC:** the chat lines described above, and hidden addon messages to other
  NeedSense users in your group. Nothing is sent outside the game.
- **The private Need-roll record is on by default.** It stays on your PC, noted rolls are deleted
  after 90 days, and `/ns rep off` turns it off.
- **What it saves:** one table, `NeedSenseDB`, in your saved variables, holding among other things
  your settings, the loot recap of your current group, nameless copies of your last 5 runs for 7
  days, and the private Need-roll record.
- [Full details](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md#what-it-saves)

## Reporting a problem

Every roll on the Loot page has a **Report** link, and **Report a problem** at the top right of the
window (or `/ns report`) covers everything else. Either one builds a link to a GitHub issue form,
filled in with the data needed to check it, which you copy into your browser. It needs a free
GitHub account, and NeedSense adds no player names to it. You can also open an issue directly at
[github.com/Darth-Pie/NeedSense/issues](https://github.com/Darth-Pie/NeedSense/issues).

## Learn more

- [Source code and releases on GitHub](https://github.com/Darth-Pie/NeedSense)
- [The full guide](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md): what it posts,
  every command, its limits, the private Need-roll record and what it saves.
- [Why NeedSense](https://github.com/Darth-Pie/NeedSense/blob/main/docs/why-needsense.md): what it is
  for, and why a group, raid or guild leader might want it.
- [How it decides](https://github.com/Darth-Pie/NeedSense/blob/main/docs/technical.md): the math,
  how it was tested and what it cannot do.

## Credits and license

Stat weights come from the [Pawn Forever](https://github.com/turlockmike/pawn-forever) add-on by
turlockmike (MIT), built in. The animated die is AI-generated (Meshy) and finished in Blender; the
screenshots are from the game. NeedSense is released under the
[MIT license](https://github.com/Darth-Pie/NeedSense/blob/main/LICENSE).
