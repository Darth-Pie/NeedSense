# Updating the stat weights

NeedSense does not work out stat weights itself. They come from the Pawn Forever add-on, and this page
explains how to bring in a newer version. You need Python 3.11 or newer; the tool uses only the standard
library.

Where each command runs:

- From the `tools/` folder: every `python -m needsense_data ...` command and the Python tests
  (`python -m pytest -q`).
- From the repository root: `git diff Data/Specs.lua` and the Lua suites (`lua5.1 tests/run.lua`, and the same
  with `game` or `realdata` added).

## Where the weights come from

- Pawn Forever (https://github.com/turlockmike/pawn-forever) is written by turlockmike and released under
  the MIT licence. Its generated file `Pawn_Forever/Weights.lua` lists, for each class and spec, a set of
  stat weights for levelling and a set for max level.
- A copy of that file is kept in `statdata/pawn-forever/Weights.lua`, unedited, at one pinned upstream commit.
  `statdata/pawn-forever/source.toml` records which commit (`sha`), the add-on version and the commit date.
  `statdata/pawn-forever/LICENSE` is upstream's MIT notice.
- The generator turns that copy, plus `statdata/specs.toml`, into the files in `Data/`. Below level 60 the
  addon uses upstream's levelling weights; at 60 (or when a player's level is unknown) it uses the max weights.
- The stat map (`tools/needsense_data/pawn_forever.py`, `map_stats`) renames upstream's stats to NeedSense's
  and drops the ones NeedSense does not model. Hit and crit rating become spell hit and spell crit for the
  specs marked `spell_ratings = true` in `specs.toml`. Forever items word hit and crit one way, on caster
  gear too ("Improves your chance to hit by 1%"), and the addon reads that line as `HIT` and `CRIT`. So the
  generator also gives those specs `HIT` and `CRIT` at the spell value (`tools/needsense_data/weights.py`,
  step 5), and a `SPELL_HIT` cap also caps `HIT`. Weapon damage stays split the way upstream splits it,
  for every spec alike: `MeleeDps` becomes `WEAPON_DPS` (the DPS of a melee weapon) and `RangedDps` becomes
  `RANGED_DPS` (the DPS of anything in the ranged slot: bows, guns, crossbows, thrown weapons and wands). The
  addon reads a weapon's "(N damage per second)" line into the matching one of the two, by the item's slot. So
  a hunter's bow is judged by his ranged weight, a warrior's bow by a ranged weight he does not have, and a
  caster's wand by the wand weight upstream gives casters (since 1.4.2, below level 60 only: at 60 a wand
  counts by its stats).
- Do not edit `Weights.lua` or `source.toml` by hand. Change them only with the pull command below.
- The addon shows the version and date in `/ns help` and on the About page. They come from the last line of
  `Data/Specs.lua` (`ns.Data.WeightsOrigin`).

## Finding out whether upstream changed

    cd tools
    python -m needsense_data check-pawn-forever --root ..

It asks GitHub for the newest commit that touched `Weights.lua` and writes nothing to disk.

- `UP TO DATE <sha>`, exit code 0: nothing to do.
- `NEW <sha> <date> <message>` and a compare link, exit code 3: upstream has a newer commit.
- Exit code 2: the check could not read GitHub (network, rate limit, odd reply).

A GitHub Actions job (`.github/workflows/pawn-forever-check.yml`) runs this check every Monday at 06:00 UTC
and on demand from the Actions tab. When it finds a change it opens an issue labelled `pawn-forever-update`
(or adds a comment to the one already open). It fails on a fetch error so that a broken check is not mistaken
for "no change". It only reports; it never edits the repository.

## Pulling the new weights

    cd tools
    python -m needsense_data pull-pawn-forever --root ..

This downloads `Weights.lua` and the `.toc` file from the newest upstream commit that touched `Weights.lua`.
To pin a particular commit instead, add `--sha <commit>` (a full sha or any unambiguous prefix).

The command checks everything in memory before it writes a single file. If the new file does not parse, or the
resulting dataset fails validation (for example a spec in `specs.toml` that upstream no longer has), it prints
an error, exits with code 2 and changes nothing. Otherwise it overwrites `Weights.lua` and `source.toml` and
rebuilds `Data/`.

Afterwards:

1. Read the diff (see "Reading the `Data/Specs.lua` diff" below).
2. Run the tests: `python -m pytest -q` from `tools/`, then the Lua suites from the repository root
   (`cd ..` first; `lua5.1 tests/run.lua`, and the same with `game` and `realdata` added). `realdata`
   runs the addon's checks against the generated data, so it is where a bad update usually shows up.
3. Commit `statdata/pawn-forever/` and `Data/` together. `build --check` (run by CI) fails if they disagree.

### Without Python: the pull workflow

`.github/workflows/pawn-forever-pull.yml` runs the same pull on GitHub. Start it from the Actions tab
(**pawn-forever-pull**, **Run workflow**) or with `gh workflow run pawn-forever-pull.yml`. Its two inputs are
the `--sha` and `--accept-units` options above.

It pulls, rebuilds `Data/`, commits both folders to a branch named `pawn-forever-<version>` and pushes it,
then runs the Python tests, `build --check` and the three Lua suites on that branch. The run's summary page
shows the pull's output and the build report. It never changes `main`. Read the branch's diff as described
below, run the Lua suites on it locally if you like, then merge it into `main` and close the
`pawn-forever-update` issue. If the run says "No change", the repository already has those weights.
Running it again for the same version replaces the branch.

## The units guard and `--accept-units`

Some stats are weighed per 1% of a rating (crit, hit, haste, expertise, dodge, parry, block). If upstream ever
changed the unit of these numbers (say, from "per rating point" to "per 1%"), every value would move by a large
factor and every item would be mis-scored without any error.

To catch that, the pull compares the weight of each of these stats in the old and new file, in both bands
(levelling and max), each band on its own. If the weight moves by a factor of 5 or more, up or down, in more
than half of the specs that weigh it in either band, the pull stops. It prints `refused: <stats> changed by 5x or more in most specs`, exits with code 4 and changes nothing.

What to do:

1. Open upstream's recent commits and read what changed. Find out whether it is a real change of units or a
   large, deliberate rebalance.
2. If the new numbers are right, run the same command again with `--accept-units`:

        python -m needsense_data pull-pawn-forever --root .. --accept-units

3. If the units changed and the addon assumes the old ones, do not accept; the addon's handling of those stats
   has to change first.

## Reading the `Data/Specs.lua` diff

`git diff Data/Specs.lua`, run from the repository root after a pull, shows the effect. For each spec the file holds the weights for both
bands, the caps, the "agreement" value, and, on the last line, `ns.Data.WeightsOrigin` (name, version, date,
sha). Things to look at:

- The `WeightsOrigin` line should show the new version, date and sha. If it does not, the pull did not run.
- Does a spec's main stat or its top few stats still make sense for that spec? A reordering at the top of a
  spec is the change that matters most to players.
- Large jumps in one stat across many specs (the units guard catches only 5x or more).
- A spec that gained or lost weights entirely (a stat appearing or disappearing).
The build also prints a report to the terminal; read it for warnings.

## Hand adjustments

Everything that is ours rather than upstream's lives in `statdata/specs.toml`, never in `Weights.lua`:

- The spec map (`upstream_spec_id` for each spec). If upstream renumbers specs, fix it here.
- Per-spec caps (`caps`), carried over from the retired guide-based data and kept by hand.
- Hand adjustments, for example the school spell damage floors under `[specs.<SPEC>.conversions]`, which give
  a caster's own school the same weight as plain spell damage.

A hand adjustment (`conversions`, in `specs.toml` or `classes.toml`) can only raise a weight, to a floor: the
generator sets the stat's weight to the larger of upstream's number and the sum of what it converts into. It
can never lower a weight or set one to zero. There is no setting that does; if upstream weighs a stat that
NeedSense should ignore, that needs a change to the generator, not to the data files.

Every hand adjustment needs a comment next to it giving the reason and the date, and who decided, like the
school damage block already in the file. A pull replaces upstream's numbers but leaves `specs.toml` alone, so
after each pull check that each adjustment is still wanted: upstream may now cover it, or may have changed the
number it builds on.

## Credit and licence

The weights are the work of Pawn Forever and its author, turlockmike
(https://github.com/turlockmike/pawn-forever), used under the MIT licence. The notice is kept in
`statdata/pawn-forever/LICENSE` and must stay with the copied file. The addon names Pawn Forever and its
version in `/ns help` and on the About page.
