# NeedSense

**When gear comes up for a group roll, NeedSense says in group chat who the item helps most.**
An addon for **World of Warcraft: Forever**.

![AI-generated animation: a white die tumbles, lands showing three, and a lavender badge with an up arrow pops up beside it.](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/needsense-die.gif)

*The NeedSense die. AI-generated with Meshy, finished in Blender.*

Need or Greed? Most loot friction comes from not knowing who an item really helps. NeedSense works
out who the item is the biggest upgrade for, by loot spec and by gear build, using Pawn Forever's
stat weights, and posts a short, neutral suggestion in party, raid or instance chat ("close call"
when two players are too close to call). It only suggests: it never rolls and never hands out
loot. The group still decides.

> **A work in progress.** NeedSense is new, and it will take weeks or months of real groups to iron
> out its rough edges. If a drop looks graded wrong, or anything misbehaves, please tell us: see
> *Reporting a problem* below.

**It posts in group chat under your name, and this is on by default.** To stop it, right-click the
minimap button and untick "Post advice in group chat", or type `/ns announce off`
(`/ns announce on` turns it back on). NeedSense tells you this once, in your own chat, the first
time you log in with it.

## Get it

- **CurseForge:** [curseforge.com/wow/addons/needsense](https://www.curseforge.com/wow/addons/needsense)
- **Wago:** [addons.wago.io/addons/needsense](https://addons.wago.io/addons/needsense)
- **GitHub:** the zip on the [Releases page](https://github.com/Darth-Pie/NeedSense/releases).
- **Install by hand:** extract the zip into Forever's AddOns folder, so that
  `<Forever>\_forever_\Interface\AddOns\NeedSense\NeedSense.toc` exists, then start the game (restart
  it if it is running: a `/reload` does not pick up a new addon). Nothing else is needed.

## What it looks like

![Group chat: NeedSense's advice on a dropped item](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-roll-advice.png)

*When gear drops, NeedSense posts who it helps most, and by how much.*

![The Group page: four players with their class, spec and inspect state](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-group-page.png)

*The Group page: each member's class, the spec they roll for and their inspect state. Change a spec
from the dropdown.*

![The Loot page: a run's gear rolls by boss](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-loot-page.png)

*The Loot page: every gear roll of the run, who won it, and how much each player would have
gained.*

![/ns test output in chat](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-test-not-scored.png)

*/ns test shows what NeedSense would say about any item, only to you, and names any effect it does
not score.*

![The minimap button's right-click menu](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-minimap-menu.png)

*Right-click the minimap button for the menu: open a page, test an item, and turn each notice on
or off.*

![The Reputation page](https://raw.githubusercontent.com/Darth-Pie/NeedSense/main/docs/media/screenshot-reputation-page.png)

*The Reputation page: your private record of players, with your own notes and the Need rolls
NeedSense noted. Noted rolls are deleted after 90 days, and nothing here is ever sent.*

## Using it

- `/ns` (or `/needsense`), or a click on the minimap button, opens the window: the **Group** page
  (each member's class, spec and inspect state), the **Loot** page (every group roll of the run),
  the **Reputation** page (`/ns rep`) and **About**.
- Right-click the minimap button for a menu: the pages, "Test an item…", which spec you roll for,
  and switches for posting advice and for the notices.
- With **ElvUI** or **EllesmereUI**, the windows take that UI's look, accent color and font, and
  follow along when you change them. To keep NeedSense's own look, untick "Match ElvUI or
  EllesmereUI" in the same menu and type `/reload`.
- `/ns test <item>` works out an item for your group and shows the result to you alone.
- Anyone in the group, with or without the addon, can type `!ns <spec>` in group chat to say which
  spec they roll for, or `!ns auto` to clear it. You can also set it with `/ns set <name> <spec>` or
  the Group page's dropdown.
- `/ns help` lists every command.

Every command and rule is in the [full guide](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md).

## Your privacy

- **What leaves your PC.** The chat lines described under
  [What it posts](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md#what-it-posts),
  and hidden addon messages to other NeedSense users in your group. Nothing is sent outside the
  game.
- **The private Need-roll record, on by default.** NeedSense keeps a short record, on your PC only,
  of Need rolls that went clearly against how the loot should have gone (and, under master loot, of
  awards that did, noted under the master looter), and tells you, and only you, when one of those
  players is in your group again. It is never posted, whispered or shared. Noted rolls are deleted
  after 90 days; a note you write yourself does not expire. `/ns rep off` turns it off, and the
  Reputation page (`/ns rep`) deletes any of it.
  [How it works](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md#the-private-need-roll-record).
- **What it saves.** One table, `NeedSenseDB`, in your account's saved variables: your settings, the
  minimap button's place, whether the first-login notices were shown, the loot recap of the group
  you are in (deleted when you leave), nameless copies of your last 5 runs for 7 days, how many
  report links you made today, and the Need-roll record.
  [Details](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md#what-it-saves).

## Reporting a problem

Every roll on the Loot page has a **Report** link, and **Report a problem** at the top right of the
NeedSense window (or `/ns report`) covers everything else. Either one builds a link to a GitHub
issue form, filled in with a short summary and the data needed to check it, which you copy into
your browser. It needs a free GitHub account. NeedSense adds no player names to it (please don't
type any), and nothing is sent from the game. You can also open an issue directly at
[github.com/Darth-Pie/NeedSense/issues](https://github.com/Darth-Pie/NeedSense/issues).
[More](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md#reporting-a-problem).

## Learn more

- [Why NeedSense](https://github.com/Darth-Pie/NeedSense/blob/main/docs/why-needsense.md): what it
  is for, and why a group, raid or guild leader might want it.
- [The full guide](https://github.com/Darth-Pie/NeedSense/blob/main/docs/guide.md): what it posts,
  every command, its limits, the private Need-roll record and what it saves.
- [How it decides](https://github.com/Darth-Pie/NeedSense/blob/main/docs/technical.md): the math,
  how it was tested and what it cannot do.
- [Development](https://github.com/Darth-Pie/NeedSense/blob/main/docs/development.md): installing
  from source, the tests and packaging.

## Credits

Stat weights come from the [Pawn Forever](https://github.com/turlockmike/pawn-forever) add-on by
turlockmike (MIT), built in, so there is nothing to install: leveling weights below level 60,
max-level weights at 60. `/ns help` and the About page show which version. The license text is in
[THIRD-PARTY-NOTICES.txt](https://github.com/Darth-Pie/NeedSense/blob/main/THIRD-PARTY-NOTICES.txt).

The animated die is AI-generated (Meshy), finished in Blender. The screenshots are from the game,
with player names blurred. Where every image came from:
[docs/media/CREDITS.md](https://github.com/Darth-Pie/NeedSense/blob/main/docs/media/CREDITS.md).

## License

MIT, see [LICENSE](https://github.com/Darth-Pie/NeedSense/blob/main/LICENSE). Third-party notices:
[THIRD-PARTY-NOTICES.txt](https://github.com/Darth-Pie/NeedSense/blob/main/THIRD-PARTY-NOTICES.txt)
for Pawn Forever, and
[tests/lib/LICENSE.txt](https://github.com/Darth-Pie/NeedSense/blob/main/tests/lib/LICENSE.txt) for
LuaUnit (tests only).
