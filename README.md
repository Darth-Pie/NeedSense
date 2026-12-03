# NeedSense

NeedSense is a World of Warcraft: Forever addon (Lua 5.1), in development.
The goal: when a Bind-on-Pickup item comes up for a group roll, it works out who the item is
the biggest upgrade for, by loot spec and by gear build, and posts a short,
neutral recommendation in party or raid chat ("close call" when the gap
between two players is too small to call). It also remembers players who rolled Need on items that were far
better for someone else, and warns you privately when you group with them
again. Its stat weights come from the Pawn Forever add-on (built in, nothing to
install): leveling weights below level 60, max-level weights at 60. A Python
generator builds them into `Data/`. The repository root is the
shipped addon folder.

**Status:** Plans 1 and 2 are done: the offline decision engine (`Core/`), the stat-data generator and data, the in-game probe (`probe/`), and the in-game advisor (roll detection, chat posting, the hub window). The in-game checks in [docs/forever-client-notes.md](docs/forever-client-notes.md) are still to be run. Reputation tracking is Plan 3, so it is not live yet.

- Design: [docs/superpowers/specs/2026-11-30-needsense-design.md](docs/superpowers/specs/2026-11-30-needsense-design.md)
- Updating the stat weights (Pawn Forever): [docs/updating-weights.md](docs/updating-weights.md)
- What the Forever client really does (probe findings): [docs/forever-client-notes.md](docs/forever-client-notes.md)

## Install (development)

The repository root is the addon folder. Link it into Forever's AddOns folder
as `NeedSense` instead of copying it. On Windows, in cmd:

    mklink /J "<Forever>\_forever_\Interface\AddOns\NeedSense" "<repo>"

or in PowerShell:

    New-Item -ItemType Junction -Path "<Forever>\_forever_\Interface\AddOns\NeedSense" -Target "<repo>"

On Linux or macOS use a symlink: `ln -s "<repo>" "<Forever>/_forever_/Interface/AddOns/NeedSense"`.

Then, in game, type `/reload` and then `/ns` to open the hub.

### What works now

NeedSense posts its advice in party or raid chat when a Bind-on-Pickup item comes up for a group roll. Players can say which spec they are rolling for with `!ns <spec>`. `/ns` or the minimap button opens the hub, and its Group page shows each member's class icon, class, spec and inspect state. Drag the minimap button to move it; `/ns minimap` hides or shows it. Right-click the button for a menu: the Group and Loot pages, "Test an item…", which spec you roll for, switches for posting advice and for the two loot notices, hide the button, and About. `/ns test <item>` judges an item and prints the result to you only, followed by any tooltip lines NeedSense couldn't score (`NeedSense: not scored: …`). `/ns set <name> <spec>` declares a player's spec. Reputation is not live yet.

**Loot recap.** While you are in a group, NeedSense keeps a private record of every group roll, per dungeon run, Bind-on-Equip items included (it still only posts advice for Bind-on-Pickup). It prints a line in your own chat when a boss's loot is finished and when you leave the instance, each ending in a `[Loot recap]` link. `/ns loot` or that link opens the Loot page: one section per boss, each roll with what NeedSense said, who won with what choice and roll, and how much each player gained. A Need roll on an item that was much better for someone else gets an orange mark; marks stay on your screen and are never posted, copied or shared. On the page, **Post** sends a short `[NeedSense recap]` summary to the group (at most once a minute), **Copy** gives plain text for pasting, and **Clear** deletes the record. The record is also deleted when you leave the group. Players running NeedSense share what they saw over hidden addon messages, so someone who joins late or was out of range gets the rolls they missed (without gains or marks). The loot record, and the other players' names in it, stay on your PC and nothing else leaves the group.

The in-game checklists for this are [docs/in-game-checklist-loot-recap.md](docs/in-game-checklist-loot-recap.md) and [docs/in-game-checklist-minimap.md](docs/in-game-checklist-minimap.md); none has been run yet.

A spec name followed by `?` (`Shaman-Enh?`) is a guess: NeedSense couldn't tell that player's spec, because Forever's spec IDs aren't recorded in its data yet and the client didn't say what the ID means, so it judged them under the spec of their class that suits the item best. Advice for hybrids, tanks and healers can be wrong until spec IDs are recorded.

## Development

Lua tests (Lua 5.1 or LuaJIT; on Debian/Ubuntu `apt-get install lua5.1`), in
four modes. `NeedSense.toc` is the single source of load order; the runner reads it.

    lua5.1 tests/run.lua            # the Core engine on hand-written fixtures (tests/core)
    lua5.1 tests/run.lua game       # Game/ and UI/ on a fake WoW API, tests/wow/fake.lua (tests/game)
    lua5.1 tests/run.lua probe      # the probe addon on a WoW API stub (tests/probe)
    lua5.1 tests/run.lua realdata   # the Core engine on the generated Data/ (tests/realdata)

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

## License

MIT
