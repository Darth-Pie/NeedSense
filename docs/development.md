# Developing NeedSense

Installing from source, the tests, packaging and the maintainer's data tools. Releasing is in
[RELEASING.md](../RELEASING.md).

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

Then start the game (restart it if it is running: a `/reload` does not pick up a new addon folder)
and type `/ns` to open the window.

## Development

- How it decides and how it was tested: [technical.md](technical.md)
- Updating the stat weights (Pawn Forever): [updating-weights.md](updating-weights.md)
- What the Forever client really does (probe findings): [forever-client-notes.md](forever-client-notes.md)

The decision engine is `Core/`, the game side is `Game/` and `UI/`, and the stat weights are
generated into `Data/`.

The tests need only Lua 5.1 or LuaJIT (on Debian/Ubuntu `apt-get install lua5.1` or
`apt-get install luajit`), in three modes. `NeedSense.toc` is the single source of load order; the
runner reads it. Use `luajit` in place of `lua5.1` if that is what you have.

    lua5.1 tests/run.lua            # the Core engine on hand-written fixtures (tests/core)
    lua5.1 tests/run.lua game       # Game/ and UI/ on a fake WoW API, tests/wow/fake.lua (tests/game)
    lua5.1 tests/run.lua realdata   # the Core engine on the generated Data/ (tests/realdata)

To run part of a suite, put LuaUnit arguments after the mode (in core mode, with no mode, they come
first). A class or `Class.test_name` runs only that. `-p` keeps tests whose `Class.test_name`
matches a Lua pattern (case-sensitive), and `-x` drops them. A name that does not exist fails the run.

    lua5.1 tests/run.lua TestRank                 # core, one class
    lua5.1 tests/run.lua game TestInspect         # game, one class
    lua5.1 tests/run.lua game -p Loot             # game, tests whose name contains "Loot"

The look: `UI/Theme.lua` is the only file that gives text a font or paints a native part. It picks EllesmereUI, ElvUI or NeedSense's own look once, a frame after login. The fake client has stand-ins for both UIs (`WOW.installEllesmere`, `WOW.installElvUI`).

Drop-down mark: `node tools/make-dropdown.js Media` regenerates `Media/dropdown.tga`, the triangle on the Group page's loot-spec button; no test runs it.

**Packaging.** The release zip is built by the [BigWigs packager](https://github.com/BigWigsMods/packager)
from `.pkgmeta`. It holds `NeedSense.toc`, the Lua files the TOC lists, the pictures in `Media/`,
`LICENSE`, `THIRD-PARTY-NOTICES.txt` and `CHANGELOG.md`; `docs/`, `statdata/`, `tests/`, `tools/`,
the README and `RELEASING.md` stay out. `CHANGELOG.md` is written by hand and needs an entry for
each version: it goes into the zip and onto the store pages. `.pkgmeta` names it so that the
packager does not write one from the commit history. The packager packages committed files only.
`tests/game/test_package.lua` checks all of this against the checkout. The `Release` workflow
builds the real zip and fails, before anything is uploaded, if the zip holds anything else or lacks
any of it. Started by hand from the Actions tab it is a dry run that uploads nothing; how to
release is in [RELEASING.md](../RELEASING.md).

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
`Data/`; see [updating-weights.md](updating-weights.md) before pulling:

    cd tools && python -m needsense_data check-pawn-forever --root ..
    cd tools && python -m needsense_data pull-pawn-forever --root ..

A weekly GitHub Actions job runs the check and opens an issue when upstream
changes.
