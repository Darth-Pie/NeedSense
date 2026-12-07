# NeedSense

NeedSense is an addon for World of Warcraft: Forever. When a Bind-on-Pickup item comes up for a
group roll, it works out who the item is the biggest upgrade for, by loot spec and by gear build,
and posts a short, neutral recommendation in party or raid chat ("close call" when the gap between
two players is too small to call). It only advises: it never rolls and never distributes loot.

**It posts in group chat under your name, and this is on by default.** To stop it, right-click the
minimap button and untick "Post advice in group chat", or type `/ns announce off`
(`/ns announce on` turns it back on). NeedSense tells you this once, in your own chat, the first
time you log in with it.

## What it posts

- For a Bind-on-Pickup group roll: one to three lines saying who the item suits best, that it is
  a close call, or that it is no clear upgrade for anyone. It says nothing when the players it
  could not inspect outnumber those it could, or when the verdict would rest on an effect it
  cannot score, and it does not say "no clear upgrade" while any player is uninspected.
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
NeedSense users in the group; it still judges rolls and keeps your own recap.

## Using it

- `/ns` (or `/needsense`), or a click on the minimap button, opens the window. Its Group page shows
  each member's class, spec and inspect state; its Loot page is the loot recap.
- Right-click the minimap button for a menu: the Group and Loot pages, "Test an item…", which spec
  you roll for, switches for posting advice and for the two loot notices, hide the button, and
  About. Drag the button to move it; `/ns minimap` hides or shows it.
- `/ns test <item>` judges an item and prints the result to you only, followed by any tooltip
  lines NeedSense couldn't score (`NeedSense: not scored: …`).
- `/ns set <name> <spec>` sets the spec a group member is rolling for.
- `/ns announce on` and `/ns announce off` turn posting in group chat on and off; `/ns announce`
  says which it is.
- `/ns loot` opens the loot recap, and `/ns help` lists the commands.
- `/ns rep` opens the Reputation page (the players NeedSense remembers); `/ns rep on` and
  `/ns rep off` turn the tracking on and off, and `/ns rep clear` deletes everything it remembers.
  See "What it remembers about players" below.
- Group members, with or without the addon, can type `!ns <spec>` in group chat to say which spec
  they are rolling for, `!ns` to be whispered what NeedSense has them down as, or `!ns auto` to
  clear it.

**Loot recap.** While you are in a group, NeedSense keeps a private record of every group roll, per
dungeon run, Bind-on-Equip items included (it still only posts advice for Bind-on-Pickup). It
prints a line in your own chat when a boss's loot is finished and when you leave the instance, each
ending in a `[Loot recap]` link. `/ns loot` or that link opens the Loot page: one section per boss,
each roll with what NeedSense said, who won with what choice and roll, and how much each player
gained. A Need roll on an item that was much better for someone else gets an orange mark; marks
stay on your screen and are never posted, copied or shared. On the page, **Post** sends the summary
to the group, **Copy** gives plain text for pasting, and **Clear** deletes the record. Players
running NeedSense share what they saw over hidden addon messages, so someone who joins late or was
out of range gets the rolls they missed (without gains or marks).

## Limits

- A spec name followed by `?` (`Shaman-Enh?`) is a guess: NeedSense couldn't tell that player's
  spec, because Forever's spec IDs aren't recorded in its data yet and the client didn't say what
  the ID means, so it judged them under the spec of their class that suits the item best. Advice
  for hybrids, tanks and healers can be wrong until spec IDs are recorded. A player can settle it
  with `!ns <spec>`.
- Some item effects can't be scored (most Use and Equip effects, set bonuses, chance-on-hit
  effects). When a verdict would rest on such an effect, NeedSense posts nothing about that item
  instead of calling it no upgrade.
- It is written for the English game client; other languages are untested.
- The only record of players that lasts beyond a group is the private Need-roll record described
  next.

## What it remembers about players

**On by default.** NeedSense keeps a private record of Need rolls that it judges unfair, and warns
you, and only you, when one of those players is in your group again.

- **What is recorded.** A Need roll is recorded only when it was unfair under every spec of that
  player's class: for example the item was a much bigger upgrade for someone else, or no upgrade for
  anyone. NeedSense cannot see other players' talents on this client, so it gives each player the
  benefit of the doubt and judges as if they might be any spec of their class. Declared specs
  (`!ns <spec>`) play no part. Your own Need rolls are marked on the Loot page but never recorded.
  For each recorded roll it keeps the player's name, class and character ID, the item, the date, the
  instance, whether they won it, and the numbers that made it unfair. When the item was a bigger
  upgrade for someone else, it also keeps that other player's name and class. A roll that was won
  counts more than one that was lost.
- **For how long.** 90 days. Older rolls are deleted. At most 500 players and 20 rolls per player are
  kept; the oldest go first. A note you write yourself does not expire.
- **Who sees it.** Only you. It is kept in your account's saved variables on your PC. It is never
  posted to group chat, never whispered, and never shared with other NeedSense users or sent
  anywhere else. Warnings are one line in your own chat when a player with enough recorded rolls
  (or a note from you) joins your group, once per group, for example
  `Thorn's past rolls: Needed Gutgore Ripper over an upgrade of at least +22% (Nov 12) and 1 other. /ns rep`.
  The Group page's Rep column and the Reputation page show the same record.
- **How to stop it.** `/ns rep off`, or untick "Track Need rolls" in the minimap button's menu. It
  then records nothing, refreshes nothing and warns about no one. Loot page marks still show: they
  are what would have been recorded. What is already recorded is kept until it is 90 days old (a note you wrote never expires) or you delete it.
  `/ns rep on` turns it back on. NeedSense tells you about all this once, in your own chat, the
  first time you log in with this version.
- **How to delete it.** Open the Reputation page (`/ns rep`). **Pardon** beside a roll deletes that
  one roll; **Pardon all** beside a player deletes the player (after a confirmation); **Clear**, or
  `/ns rep clear`, deletes every player (after a confirmation). The page also lets you add a short
  note of your own to a group member or your target; a noted player always warns. Pardoning leaves
  the Loot page's marks for the current group alone.

## Reporting a problem

NeedSense is a work in progress, so a roll may be graded wrong or something may not work. Two ways
to tell the maintainer:

- **A roll that looks wrong.** Each roll on the Loot page has a **Report** link, on the current
  run and on the past runs below it. Click it, type a few words about what looks wrong, press
  **Make link**, copy the link (Ctrl+C) and paste it into your browser. It opens a GitHub issue
  form already filled in with a short summary of the roll and the data the maintainer needs.
- **Anything else.** `/ns report` opens the same box for a general problem; the link it makes
  carries your NeedSense settings and the versions in use. The About page shows the issues page
  too: `https://github.com/Darth-Pie/NeedSense/issues`.

Opening the form needs a free GitHub account. NeedSense adds no player names to the link (players
appear as "Player 1", "Player 2" and so on), and please don't type any in the reason. Nothing is
sent from the game: the addon only builds the link, and you choose whether to open it and to
submit the form. Look it over on GitHub first; you can edit or delete any field.

**Past runs.** After you leave a group, the Loot page keeps a nameless copy of the run under "Past
runs", so a roll can still be reported from there. It is described under "What it saves".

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
  shared or sent.
- **Report count.** To stop an endless run of links, NeedSense counts the report links you make
  each day: per character, at most 20 a day. The count is `NeedSenseDB.reportDay`, stays on your PC
  and is never part of a link.

## Credits

Stat weights come from the [Pawn Forever](https://github.com/turlockmike/pawn-forever) add-on by
turlockmike (MIT), built in, so there is nothing to install: leveling weights below level 60,
max-level weights at 60. `/ns help` and the About page show which version. The license text is in
[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).

## Install

From a release zip: extract it into Forever's AddOns folder, so that
`<Forever>\_forever_\Interface\AddOns\NeedSense\NeedSense.toc` exists, then start the game.

From source (development): the repository root is the addon folder. Link it into Forever's AddOns
folder as `NeedSense` instead of copying it. On Windows, in cmd:

    mklink /J "<Forever>\_forever_\Interface\AddOns\NeedSense" "<repo>"

or in PowerShell:

    New-Item -ItemType Junction -Path "<Forever>\_forever_\Interface\AddOns\NeedSense" -Target "<repo>"

On Linux or macOS use a symlink: `ln -s "<repo>" "<Forever>/_forever_/Interface/AddOns/NeedSense"`.

Then, in game, type `/reload` and then `/ns` to open the window.

## Development

- Updating the stat weights (Pawn Forever): [docs/updating-weights.md](docs/updating-weights.md)
- What the Forever client really does (probe findings): [docs/forever-client-notes.md](docs/forever-client-notes.md)
- In-game checklists: [docs/in-game-checklist-minimap.md](docs/in-game-checklist-minimap.md),
  [docs/in-game-checklist-loot-recap.md](docs/in-game-checklist-loot-recap.md) and
  [docs/in-game-checklist-reputation.md](docs/in-game-checklist-reputation.md). None has been
  run in full yet.

A Python generator builds the stat weights into `Data/`. The decision engine is `Core/`, the game
side is `Game/` and `UI/`, and `probe/` is a separate test addon.

Lua tests (Lua 5.1 or LuaJIT; on Debian/Ubuntu `apt-get install lua5.1`), in
four modes. `NeedSense.toc` is the single source of load order; the runner reads it.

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

Python tests (Python 3.11+, stdlib only plus pytest):

    pip install -r tools/requirements-dev.txt
    cd tools && python -m pytest -q

Corner pictures: `node tools/make-corners.js Media` regenerates the four `Media/*.tga` rounded-corner files the skin (`UI/Skin.lua`) uses; no test runs it.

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

**Packaging.** The release zip is built by the [BigWigs packager](https://github.com/BigWigsMods/packager)
from `.pkgmeta`. It holds `NeedSense.toc`, the Lua files the TOC lists, the pictures in `Media/`,
`LICENSE`, `THIRD-PARTY-NOTICES.txt` and `CHANGELOG.md`; `docs/`, `probe/`, `statdata/`, `tests/`,
`tools/` and this README stay out. `CHANGELOG.md` is written by hand and needs an entry for each
version: it goes into the zip and onto the store pages. `.pkgmeta` names it so that the packager
does not write one from the commit history. The packager packages committed files only.
`tests/game/test_package.lua` checks all of this against the checkout. The `package check`
workflow, started by hand from the Actions tab, builds the real zip without uploading anything and
fails if it holds anything else or lacks any of it.

## License

MIT, see [LICENSE](LICENSE). Third-party notices: [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt)
for Pawn Forever, and [tests/lib/LICENSE.txt](tests/lib/LICENSE.txt) for LuaUnit (tests only).
