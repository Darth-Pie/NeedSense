# NeedSense

NeedSense is an addon for World of Warcraft: Forever that helps a group share its loot cleanly and
fairly. When a piece of gear comes up for a group roll, it works out who the item is the
biggest upgrade for, by loot spec and by gear build, and posts a short, neutral suggestion in party,
raid or instance chat ("close call" when the gap between two players is too small to call). It only
suggests: it never rolls and never hands out loot. The group still decides.

> **A work in progress.** NeedSense is new, and it will take weeks or months of real groups to iron
> out its rough edges. If a drop looks graded wrong, or anything misbehaves, please tell us: every
> roll on the Loot page has a **Report** link, and **Report a problem** at the top of the NeedSense
> window (or `/ns report`) covers everything else. See [Reporting a problem](#reporting-a-problem).

**It posts in group chat under your name, and this is on by default.** To stop it, right-click the
minimap button and untick "Post advice in group chat", or type `/ns announce off`
(`/ns announce on` turns it back on). NeedSense tells you this once, in your own chat, the first
time you log in with it.

## What it posts

- For a group roll on gear, Bind-on-Pickup or Bind-on-Equip: one to three lines saying who the
  item suits best, that it is a close call, or that it is no clear upgrade for anyone. A
  Bind-on-Equip item that is no clear upgrade gets no line at all. It says nothing when the players it
  could not inspect make up more than half the group, and it does not say "no clear upgrade" while
  any player is uninspected. On an item with an effect it cannot score, it says "no clear upgrade by
  its stats" instead of "greed away" (see Limits).
- Under master loot, where nobody rolls, the same lines for each gear item at or above the group's
  loot threshold (a Bind-on-Equip item only when someone gains from it): when the master looter
  opens the loot, posted by the master looter's own copy of NeedSense, and when the master looter
  links an item in group chat, posted by one copy in the group. An item is not advised again for 10
  minutes, or after it has been given out; a line linking more than four items gets advice for the
  first four.
- When you join a group: one line saying that loot advice is on and how to declare a spec. It is
  not repeated after a `/reload`; it may be after you log out and back in.
- When a spec is set for a group member, by their own `!ns <spec>` or by you (`/ns set`, the
  dropdown on the Group page, or "You roll for" in the minimap menu): one line saying so.
- When you press **Post** on the Loot page: a short `[NeedSense recap]` summary, at most once a
  minute.

It posts only in party, raid or instance chat, and it whispers a group member only in answer to
their own `!ns`. When several group members run NeedSense, one copy posts and the others stay
quiet.

With posting off, none of these lines are sent except the recap you send yourself with **Post**.
NeedSense then also stops answering `!ns` whispers and stops sharing the loot recap with other
NeedSense users in the group; it still works out each roll and keeps your own recap.

## Using it

- `/ns` (or `/needsense`), or a click on the minimap button, opens the window. Its Group page shows
  each member's class, spec and inspect state; its Loot page is the loot recap.
- Right-click the minimap button for a menu: the Group and Loot pages, "Test an item…", which spec
  you roll for, switches for posting advice and for the two loot notices, hide the button, and
  About. Drag the button to move it; `/ns minimap` hides or shows it.
- `/ns test <item>` works out an item for your group and prints the result to you only, followed by
  any tooltip lines NeedSense couldn't score (`NeedSense: not scored: …`).
- `/ns set <name> <spec>` sets the spec a group member is rolling for.
- `/ns announce on` and `/ns announce off` turn posting in group chat on and off; `/ns announce`
  says which it is.
- `/ns loot` opens the loot recap, and `/ns help` lists the commands.
- `/ns rep` opens the private Need-roll record (the page is labelled "Reputation" in the addon);
  `/ns rep on` and `/ns rep off` turn it on and off, and `/ns rep clear` deletes everything in it.
  See [The private Need-roll record](#the-private-need-roll-record) below.
- `/ns report` makes a link for reporting a problem; see [Reporting a problem](#reporting-a-problem).
- Group members, with or without the addon, can type `!ns <spec>` in group chat to say which spec
  they are rolling for, `!ns` to be whispered what NeedSense has them down as, or `!ns auto` to
  clear it.

**Loot recap.** While you are in a group, NeedSense keeps a private record of every group roll, per
dungeon run, Bind-on-Equip items included. It
prints a line in your own chat when a boss's loot is finished and when you leave the instance, each
ending in a `[Loot recap]` link. `/ns loot` or that link opens the Loot page: one section per boss,
each roll with NeedSense's advice (posted or not), who won with what choice and roll, and how much each player
gained. A Need roll that the private record would note gets an orange line saying why, your own
Need rolls included (for example "Needed when it was no upgrade for anyone"). These lines stay on
your screen and are never posted, copied or shared. Under master loot nobody rolls: each item the
master looter gives out is listed under **Other**, with who received it ("master loot", or "master
loot, to themselves") and how much each player gained, and an award the private record would note
gets its orange line under the master looter's name, not the receiver's. On the page, **Post**
sends the summary to the group, **Copy** gives plain text for pasting, and **Clear** deletes the
record. Players running NeedSense share what they saw over hidden addon messages, so someone who
joins late or was out of range gets the rolls they missed (without gains or the orange lines).

## Limits

- A spec name followed by `?` (`Shaman-Enh?`) is a guess: this client reports one spec ID per
  class, so NeedSense can't tell an undeclared player's spec and reads them under the spec of their
  class that suits the item best. Advice for hybrids, tanks and healers can be wrong until the
  player settles it with `!ns <spec>`.
- Some item effects can't be scored (most Use and Equip effects, set bonuses, chance-on-hit
  effects). On such an item NeedSense still suggests from the stats it can read and adds "(has an
  effect not scored)" to the line. When the answer would be "no clear upgrade", the line says "no
  clear upgrade by its stats" and leaves out "greed away". It posts nothing when the item has no
  stat it can read.
- Master loot support is new and has not been tried in game yet. Under master loot, NeedSense sees
  an award through the game's "receives loot" line in loot chat, which may reach only the group
  members near the corpse: if you were out of range, the award may be missing from your Loot page.
  Items below the group's loot threshold are not listed or checked.
- Under master loot, NeedSense cannot yet tell an award from a member's own pickup that the game
  reports the same way (a lockbox opened from their bags, if the game reports it to the group), so
  such a pickup could be noted against the master looter.
- It is written for the English game client; other languages are untested.
- The only record of players that lasts beyond a group is the private Need-roll record described
  next.

How NeedSense decides, how it was tested and what it cannot do are explained in
[docs/technical.md](docs/technical.md).

## The private Need-roll record

**On by default, and private.** NeedSense keeps a short record, on your PC only, of Need rolls that
went clearly against how the loot should have gone (and, under master loot, of awards that did),
and tells you, and only you, when one of those
players is in your group again. It is there to help you run clean, fair loot with people you have
grouped with before. In the addon this is the Reputation page.

- **Which Need rolls it notes.** NeedSense cannot see other players' talents on this client, so it
  gives every player the benefit of the doubt: a Need roll is noted only when it holds under every
  spec of that player's class, whichever one they play. Declared specs (`!ns <spec>`) play no
  part. It notes at most one thing per roll, of three kinds:
  - the item was a much bigger upgrade for someone else, including armor lighter than the roller's
    class wears (a warrior Needing leather that a rogue gained a lot from) and items whose stats
    suit the roller's class poorly;
  - the item was no upgrade for anyone, so everyone could have chosen Greed;
  - the same player Needed for two different specs in one run, with no single spec explaining both.

  Your own Need rolls get the orange line on the Loot page but are never recorded. For each noted
  roll it keeps the player's name, class and character ID, the item, the date, the instance,
  whether they won it, and the numbers behind it. When the item was a bigger upgrade for someone
  else, it also keeps that other player's name and class. A roll that was won counts more than one
  that was lost.
- **Under master loot.** Nobody rolls, so nobody is noted for receiving an item. When the master
  looter gives an item to a player while it was a much bigger upgrade for another group member (the
  same test as for a Need roll, under every spec), or to a player who cannot use it while another
  member gains a lot from it, the award is noted under the **master looter** and marked "master
  loot". The player who received it is not noted. Only members your client can see at that moment
  count (online, and near enough to be in sight), the receiver and the one who gains more included.
  An award the master looter gives to themselves is never noted, and when you are the master looter
  your own awards get the orange line on the Loot page but are never recorded. A noted award counts
  like a won roll.
- **For how long.** 90 days. Older rolls are deleted. At most 500 players and 20 rolls per player are
  kept; the oldest go first. A note you write yourself does not expire.
- **Who sees it.** Only you. It is kept in your account's saved variables on your PC. It is never
  posted to group chat, never whispered, and never shared with other NeedSense users or sent
  anywhere else. When a player with enough noted rolls (or a note from you) joins your group, you
  see one line in your own chat, once per group, for example
  `<name>'s past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 1 other. /ns rep`.
  For a master looter the line reads, for example,
  `<name>'s past loot: as master looter, gave Robe of Embers away over an upgrade of at least +100% (Dec 7). /ns rep`,
  and the Rep column counts it with "ML" (`1 ML`). The Group page's Rep column and the Reputation
  page show the same record.
- **How to stop it.** `/ns rep off`, or untick "Track Need rolls" in the minimap button's menu. It
  then records nothing, refreshes nothing and shows no lines when players join. The Loot page's
  orange lines still show: they are what would have been recorded. What is already recorded is
  kept until it is 90 days old (a note you wrote never expires) or you delete it. `/ns rep on` turns
  it back on. NeedSense tells you about all this once, in your own chat, the first time you log in
  with it.
- **How to delete it.** Open the Reputation page (`/ns rep`). **Pardon** beside a roll deletes that
  one roll; **Pardon all** beside a player deletes the player (after a confirmation); **Clear**, or
  `/ns rep clear`, deletes every player (after a confirmation). The page also lets you add a short
  note of your own to a group member or your target; a player with a note always shows a line when
  they join. Deleting rolls here leaves the Loot page's orange lines for the current group alone.

## Reporting a problem

NeedSense is a work in progress, so a roll may be graded wrong or something may not work. Reports
are how it gets better, and they take a minute:

- **A roll that looks graded wrong.** Each roll on the Loot page has a **Report** link, on the
  current run and on the past runs below it. Click it, type a few words about what looks wrong,
  press **Make link**, copy the link (Ctrl+C) and paste it into your browser. It opens a GitHub
  issue form already filled in with a short summary of the roll and the data needed to check it.
- **Anything else.** Click **Report a problem** at the top right of the NeedSense window (or type
  `/ns report`): it opens the same box for a general problem, and the link it makes carries your
  NeedSense settings and the versions in use. The About page shows the issues page
  too: `https://github.com/Darth-Pie/NeedSense/issues`.

Opening the form needs a free GitHub account. NeedSense adds no player names to the link (players
appear as "Player 1", "Player 2" and so on), and please don't type any in the reason. Nothing is
sent from the game: the addon only builds the link, and you choose whether to open it and to
submit the form. Look it over on GitHub first; you can edit or delete any field.

**Past runs.** After you leave a group, the Loot page keeps a nameless copy of the run under "Past
runs", so a roll can still be reported from there. It is described under
[What it saves](#what-it-saves).

## What it saves

NeedSense saves one table, `NeedSenseDB`, in your account's saved variables: your settings, the
minimap button's place, whether the first-login notices were shown, the loot recap of the group you
are in, the past runs below, how many report links you made today, and the Need-roll record above.
The recap, and the other players' names in it, is deleted when you leave the group or press
**Clear**. The Need-roll record outlives the group, for 90 days or until you delete it. Nothing is
sent outside the game: the chat lines above and the hidden messages between NeedSense users in your
group are all that leaves your PC, and neither carries anything from the Need-roll record.

- **Past runs.** When you leave a group, a copy of its recap is kept with the players as "Player N"
  and no names or GUIDs. NeedSense keeps the newest 5 runs and drops each one after 7 days.
  **Clear** on the Loot page deletes them along with the current recap. They are never posted,
  shared or sent. A master-looted run's awards are kept the same way, listed as master loot with the
  receiver as "Player N"; who the master looter was is not kept.
- **Report count.** To stop an endless run of links, NeedSense counts the report links you make
  each day: per character, at most 20 a day. The count is `NeedSenseDB.reportDay`, stays on your PC
  and is never part of a link.

## Credits

Stat weights come from the [Pawn Forever](https://github.com/turlockmike/pawn-forever) add-on by
turlockmike (MIT), built in, so there is nothing to install: leveling weights below level 60,
max-level weights at 60. `/ns help` and the About page show which version. The license text is in
[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).

## Installing

From a release zip: extract it into Forever's AddOns folder, so that
`<Forever>\_forever_\Interface\AddOns\NeedSense\NeedSense.toc` exists, then start the game. Nothing
else is needed.

From source (development): the repository root is the addon folder. Link it into Forever's AddOns
folder as `NeedSense` instead of copying it. On Windows, in cmd:

    mklink /J "<Forever>\_forever_\Interface\AddOns\NeedSense" "<repo>"

or in PowerShell:

    New-Item -ItemType Junction -Path "<Forever>\_forever_\Interface\AddOns\NeedSense" -Target "<repo>"

On Linux or macOS use a symlink: `ln -s "<repo>" "<Forever>/_forever_/Interface/AddOns/NeedSense"`.

Then, in game, type `/reload` and then `/ns` to open the window.

## Development

- How it decides and how it was tested: [docs/technical.md](docs/technical.md)
- Updating the stat weights (Pawn Forever): [docs/updating-weights.md](docs/updating-weights.md)
- What the Forever client really does (probe findings): [docs/forever-client-notes.md](docs/forever-client-notes.md)
- In-game checklists: [docs/in-game-checklist-minimap.md](docs/in-game-checklist-minimap.md),
  [docs/in-game-checklist-loot-recap.md](docs/in-game-checklist-loot-recap.md) and
  [docs/in-game-checklist-reputation.md](docs/in-game-checklist-reputation.md). None has been
  run in full yet.

The decision engine is `Core/`, the game side is `Game/` and `UI/`, the stat weights are generated
into `Data/`, and `probe/` is a separate test addon.

The tests need only Lua 5.1 or LuaJIT (on Debian/Ubuntu `apt-get install lua5.1` or
`apt-get install luajit`), in four modes. `NeedSense.toc` is the single source of load order; the
runner reads it. Use `luajit` in place of `lua5.1` if that is what you have.

    lua5.1 tests/run.lua            # the Core engine on hand-written fixtures (tests/core)
    lua5.1 tests/run.lua game       # Game/ and UI/ on a fake WoW API, tests/wow/fake.lua (tests/game)
    lua5.1 tests/run.lua probe      # the probe addon on a WoW API stub (tests/probe)
    lua5.1 tests/run.lua realdata   # the Core engine on the generated Data/ (tests/realdata)

To run part of a suite, put LuaUnit arguments after the mode (in core mode, with no mode, they come
first). A class or `Class.test_name` runs only that. `-p` keeps tests whose `Class.test_name`
matches a Lua pattern (case-sensitive), and `-x` drops them. A name that does not exist fails the run.

    lua5.1 tests/run.lua TestRank                 # core, one class
    lua5.1 tests/run.lua game TestInspect         # game, one class
    lua5.1 tests/run.lua game -p Loot             # game, tests whose name contains "Loot"

Corner pictures: `node tools/make-corners.js Media` regenerates the four `Media/*.tga` rounded-corner files the skin (`UI/Skin.lua`) uses; no test runs it.

**Packaging.** The release zip is built by the [BigWigs packager](https://github.com/BigWigsMods/packager)
from `.pkgmeta`. It holds `NeedSense.toc`, the Lua files the TOC lists, the pictures in `Media/`,
`LICENSE`, `THIRD-PARTY-NOTICES.txt` and `CHANGELOG.md`; `docs/`, `probe/`, `statdata/`, `tests/`,
`tools/` and this README stay out. `CHANGELOG.md` is written by hand and needs an entry for each
version: it goes into the zip and onto the store pages. `.pkgmeta` names it so that the packager
does not write one from the commit history. The packager packages committed files only.
`tests/game/test_package.lua` checks all of this against the checkout. The `package check`
workflow, started by hand from the Actions tab, builds the real zip without uploading anything and
fails if it holds anything else or lacks any of it.

### Maintainer tools (Python)

Only the maintainer needs these: they rebuild `Data/` from `statdata/` and update the stat weights.
Nothing here is needed to play, install, test or change the addon's Lua, and the release zip does
not contain them. They need Python 3.11+ (standard library, plus pytest for their own tests).

    pip install -r tools/requirements-dev.txt
    cd tools && python -m pytest -q

Data generator (rebuilds `Data/` from `statdata/`; `--check` only compares):

    cd tools && python -m needsense_data build --root ..
    cd tools && python -m needsense_data build --root .. --check

Stat weights come from a pinned copy of Pawn Forever's `Weights.lua`. Check
whether upstream has a newer one (exit 3 means yes), then pull it and rebuild
`Data/`; see [docs/updating-weights.md](docs/updating-weights.md) before pulling:

    cd tools && python -m needsense_data check-pawn-forever --root ..
    cd tools && python -m needsense_data pull-pawn-forever --root ..

A weekly GitHub Actions job runs the check and opens an issue when upstream
changes.

## License

MIT, see [LICENSE](LICENSE). Third-party notices: [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt)
for Pawn Forever, and [tests/lib/LICENSE.txt](tests/lib/LICENSE.txt) for LuaUnit (tests only).
