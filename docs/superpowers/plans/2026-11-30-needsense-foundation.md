# NeedSense Foundation Implementation Plan (Plan 1 of 4)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build everything NeedSense needs that doesn't depend on unverified Forever client behavior:
- the repo and test harness;
- a probe addon that answers the Phase 0 questions;
- the stat-data pipeline (game math + transcribed sources → consensus → generated Lua);
- the pure-Lua scoring and reputation core, fully unit-tested offline.

**Architecture:**
- **Python generator.** Reads hand-transcribed TOML in `statdata/` and applies one fixed consensus formula. It emits `Data/*.lua`.
- **Pure-Lua core (`Core/*.lua`).** Takes plain tables (items, players, generated data) and returns verdicts, chat lines and offenses. It never touches the WoW API, so it runs under a stock Lua 5.1 interpreter with LuaUnit.
- **Probe addon (`probe/NeedSenseProbe/`).** A separate, throwaway-quality in-game logger whose findings fill `docs/forever-client-notes.md`.

**Tech Stack:** Lua 5.1 (WoW's dialect; LuaJIT is acceptable locally), LuaUnit 3.4 (vendored single file), Python ≥ 3.11 (stdlib `tomllib`, `urllib`, `hashlib`), pytest, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-11-30-needsense-design.md`

**Where this runs:** the owner's home PC (Windows assumed) or any Linux box.
- Task 2 needs the Forever game client.
- Task 7 needs web access.
- All other tasks are offline.

**Later plans (written after Task 2's findings exist, so they don't guess at client APIs):**
- **Plan 2: In-game advisor.** TOC, Ace3, roster and inspect cache, roll detection, item reading, announcements and dedupe, loot spec commands, group window, `/ns test`.
- **Plan 3: Reputation in-game.** Roll observation, storage, warnings, reputation window.
- **Plan 4: Settings, localization, publishing.** `.pkgmeta`, packager workflow, CurseForge/WoWInterface.

## Global Constraints

- Lua code is **Lua 5.1 only**: no `goto`, no `//`, no `utf8` library, no integer-division or bitwise operators.
- Files in `Core/` and `Data/` never call WoW API functions or read WoW globals. They only read and write the addon namespace `ns`.
- Every addon Lua file starts with `local _, ns = ...` and attaches its module to `ns` (e.g. `ns.Value = {}`).
- Every threshold comes from `ns.Defaults` (Task 8). There are no literal thresholds in logic.
- Every chat line produced starts with `[NeedSense]` and is ≤ 255 bytes.
- `Data/*.lua` is generated. It's never hand-edited, and CI fails if it's stale.
- Source entries are transcribed verbatim with `url` and `read_on` (YYYY-MM-DD). Stat weights have **no per-spec overrides**.
- Stat source TOML lives in `statdata/` (lowercase, distinct from `Data/`). Windows filesystems are case-insensitive, so the two names must differ by more than case.
- The Python tooling uses only the stdlib, plus pytest for tests.
- License: MIT.

## Review Focus

1. **An item carrying a stat key the data doesn't know** (a new Forever stat). The stat is ignored in scoring and nothing errors. Test lives in Task 9.
2. **A partially inspected player** (some equipment slots missing from the table). Missing slots count as empty. Players with `inspected = false` are reported as unchecked and never scored. Tests live in Tasks 9 and 12.
3. **A player whose loot spec has no entry in `ns.Data.Specs`** (data gap). That player is reported as unchecked, not scored with nil weights. Test lives in Task 12.
4. **Very long item links or player names** pushing a line past 255 bytes. Entries get dropped from the end, and the unchecked list collapses to "N players". Lines are never cut mid-link. Test lives in Task 13.
5. **`!ns` with an alias that isn't one of the sender's class specs** (e.g. `!ns enh` from a mage). It returns nil and changes nothing. Test lives in Task 11.

---

## File Structure

```
(repo root = the shipped addon folder; non-addon dirs are excluded from packages in Plan 4)
LICENSE  README.md  .gitignore  .editorconfig
.github/workflows/test.yml          CI: Lua tests, Python tests, generated-data freshness
Core/Defaults.lua                   all thresholds (Task 8)
Core/Value.lua                      item value under a weight profile, with caps (Task 9)
Core/Fit.lua                        stat fit and the one real-upgrade test (Task 18)
Core/Gain.lua                       what an item replaces; gain % (Task 9)
Core/Eligibility.lua                can-use filter; armor tiers (Task 10)
Core/LootSpec.lua                   default spec, role-unclear, alias + !ns parsing (Task 11)
Core/Build.lua                      build detection; by-build profile (Task 12)
Core/Evidence.lua                   off-spec evidence (Task 19)
Core/Rank.lua                       verdict: clear / close / split / none (Task 12)
Core/Format.lua                     all chat lines (Task 13)
Core/Reputation.lua                 offense rules, attribution, points, warnings (Task 14)
Data/Stats.lua Data/Classes.lua Data/Specs.lua   GENERATED (Tasks 5, 7)
probe/NeedSenseProbe/NeedSenseProbe.toc, Probe.lua   Phase 0 probe (Task 2)
statdata/stats.toml classes.toml specs.toml     transcribed base data (Tasks 3, 7)
statdata/sources/<SPEC_ID>.toml                 transcribed guide data (Task 7)
statdata/source-hashes.json                     page fingerprints (Task 6)
tools/needsense_data/{__init__,__main__,model,load,consensus,emit,sources_check}.py
tools/tests/test_*.py, tools/tests/fixtures/statdata/...   generator tests + tiny fixture dataset
tests/run.lua  tests/lib/luaunit.lua  tests/wowstub.lua  tests/fixtures.lua  tests/core/test_*.lua
tests/probe/test_*.lua                          probe tests on the WoW API stub (`run.lua probe`)
tests/realdata/test_*.lua                       Core on the generated Data/ (`run.lua realdata`, final fix wave)
docs/forever-client-notes.md                    Phase 0 findings (Task 2)
```

---

### Task 1: Repo foundation and test harnesses

**Files:**
- Create: `LICENSE` (MIT, copyright "NeedSense contributors"), `README.md`, `.gitignore`, `.editorconfig`
- Create: `tests/lib/luaunit.lua` (vendored), `tests/run.lua`, `tests/core/test_smoke.lua`
- Create: `tools/needsense_data/__init__.py`, `tools/tests/test_smoke.py`, `tools/requirements-dev.txt` (`pytest`)
- Create: `.github/workflows/test.yml`

**Interfaces:**
- Produces: `tests/run.lua`. It sets `package.path` to include `tests/lib/?.lua` and `tests/?.lua`, then creates one shared `ns = {}`. It loads, in this order, every file in the list `CORE_FILES` with `assert(loadfile(path))("NeedSense", ns)`. Then it loads every `tests/core/test_*.lua` with the same `ns`, and finally calls `os.exit(lu.LuaUnit.run())`. Each later task appends its file to `CORE_FILES`. The final order is:
  1. `Data/Stats.lua`, `Data/Classes.lua`, `Data/Specs.lua`;
  2. `Core/Defaults.lua`, `Value.lua`, `Fit.lua`, `Gain.lua`, `Eligibility.lua`, `LootSpec.lua`, `Build.lua`, `Evidence.lua`, `Rank.lua`, `Format.lua`, `Reputation.lua` (`Fit.lua` from Task 18, `Evidence.lua` from Task 19).

  There is no skip-missing logic (ruling R1, design §11): each task appends its own file when it lands, so a typo fails loudly.
- Produces: the test files get `ns` via a global `NS` that `run.lua` sets before loading them.

- [ ] **Step 1: Vendor LuaUnit 3.4**

  Download `https://raw.githubusercontent.com/bluebird75/luaunit/LUAUNIT_V3_4/luaunit.lua` to `tests/lib/luaunit.lua`, unmodified (it carries its own BSD license header).

- [ ] **Step 2: Write the smoke tests**

  ```lua
  -- tests/core/test_smoke.lua
  local lu = require("luaunit")
  TestSmoke = {}
  function TestSmoke:test_namespace_shared() lu.assertEquals(type(NS), "table") end
  ```

  ```python
  # tools/tests/test_smoke.py
  def test_package_imports():
      import needsense_data
      assert needsense_data.__name__ == "needsense_data"
  ```

- [ ] **Step 3: Write `tests/run.lua` and the empty package, then run both suites**

  Run: `lua5.1 tests/run.lua` (or `luajit tests/run.lua`). Expected: `OK` with 1 success.

  Run: `cd tools && python -m pytest -q`. Expected: `1 passed`.

  Interpreter setup:
  - **Windows:** install a 5.1-compatible interpreter: `scoop install luajit`, or the Lua 5.1 binaries from LuaBinaries. Python 3.11+ from python.org, then `pip install -r tools/requirements-dev.txt`.
  - **Linux:** `apt-get install lua5.1`.

- [ ] **Step 4: Write the CI workflow**

  `.github/workflows/test.yml`, on push and pull_request, `ubuntu-latest`:
  1. `sudo apt-get install -y lua5.1`
  2. `lua5.1 tests/run.lua`
  3. `actions/setup-python` 3.12
  4. `pip install -r tools/requirements-dev.txt`
  5. `cd tools && python -m pytest -q`
  6. `cd tools && python -m needsense_data build --root .. --check`. This step is guarded by `if: hashFiles('statdata/stats.toml') != ''` until Task 7 lands.

- [ ] **Step 5: Write the README**

  Contents: one paragraph on what NeedSense is; a link to the design doc; a "Development" section with the two test commands and the generator command.

  `.gitignore`: `__pycache__/`, `.pytest_cache/`, `*.pyc`, `.vscode/`, `.idea/`.

- [ ] **Step 6: Commit**

  ```bash
  git add -A && git commit -m "chore: repo foundation, Lua + Python test harnesses, CI"
  ```

---

### Task 2: Forever probe addon and client notes (Phase 0)

The probe is a disposable diagnostic, not product code. It needs to load cleanly, survive missing APIs, and record everything to saved data.

**Files:**
- Create: `probe/NeedSenseProbe/NeedSenseProbe.toc`, `probe/NeedSenseProbe/Probe.lua`
- Create: `tests/wowstub.lua`, `tests/probe/test_probe_loads.lua`. This is a separate runner invocation: `lua5.1 tests/run.lua probe`.
- Create: `docs/forever-client-notes.md`

**Interfaces:**
- Produces: the saved variable `NeedSenseProbeDB = { log = { {t=<time()>, kind=<string>, data=<table>}... }, autoPost = false }`. It also produces the notes doc, with one section per design §8 row (#1–#12), each with **Finding / Evidence (log excerpt) / Decision for Plan 2**.

- [ ] **Step 1: Get the interface number in-game**

  In the Forever client chat, run `/dump GetBuildInfo()`. Record all four return values in the notes under #1, and put the 4th (interface number) in the TOC's `## Interface:`.

- [ ] **Step 2: Write the stub-load test**

  `tests/wowstub.lua` defines globals:
  - `CreateFrame()`, returning a table with `RegisterEvent` (it errors for names in a `stub.unknownEvents` set, to mimic unknown events), `SetScript` and `UnregisterAllEvents`;
  - `SlashCmdList = {}`, `print`, `time = os.time`, `GetBuildInfo` returning `"x", "1", "d", 120100`.

  ```lua
  -- tests/probe/test_probe_loads.lua
  TestProbe = {}
  function TestProbe:test_loads_and_survives_unknown_events()
    stub.unknownEvents = { LOOT_HISTORY_UPDATE_DROP = true }
    assert(loadfile("probe/NeedSenseProbe/Probe.lua"))("NeedSenseProbe", {})
    lu.assertNotNil(SlashCmdList["NEEDSENSEPROBE"])
    -- unknown events are logged, not fatal
  end
  ```

- [ ] **Step 3: Run it to verify it fails**

  Run: `lua5.1 tests/run.lua probe`. Expected: FAIL, because `Probe.lua` is missing.

- [ ] **Step 4: Implement `Probe.lua`**

  General rules:
  - Wrap every API call in `pcall`, and log `{ok=, result=, err=}`.
  - Serialize return values with `select("#", ...)` so trailing nils are preserved.

  **Events.** Registered inside `pcall`; log any that fail to register:
  - roll lifecycle: `START_LOOT_ROLL`, `CANCEL_LOOT_ROLL`, `CONFIRM_LOOT_ROLL`, `LOOT_ROLLS_COMPLETE`;
  - loot history: `LOOT_HISTORY_UPDATE_DROP`, `LOOT_HISTORY_UPDATE_ENCOUNTER`, `LOOT_HISTORY_ROLL_CHANGED`, `LOOT_HISTORY_ROLL_COMPLETE`, `LOOT_HISTORY_FULL_UPDATE`;
  - chat: `CHAT_MSG_LOOT`, `CHAT_MSG_SYSTEM`, `CHAT_MSG_ADDON`;
  - group and inspect: `INSPECT_READY`, `GROUP_ROSTER_UPDATE`, `PARTY_LOOT_METHOD_CHANGED`;
  - restrictions and talents: `ADDON_ACTION_BLOCKED`, `ADDON_ACTION_FORBIDDEN`, `ACTIVE_TALENT_GROUP_CHANGED`.

  **On `START_LOOT_ROLL`:**
  - log the args;
  - log all returns of `GetLootRollItemInfo(rollID)` and `GetLootRollItemLink(rollID)`;
  - dump the item (below);
  - if `autoPost` is on, attempt a party message through `C_ChatInfo.SendChatMessage` and through `SendChatMessage` (whichever exist), plus `C_ChatInfo.SendAddonMessage("NSPROBE", "ping", "PARTY")`, logging the return codes and errors.

  **On `INSPECT_READY`:** log `GetInventoryItemLink(unit, slot)` for slots 1–19, and every talent API that exists:
  - `GetNumTalentTabs(true)`, `GetTalentTabInfo(i, true)`;
  - `GetTalentTabInfo(i, true, false, 2)` (inactive group);
  - `GetActiveTalentGroup(true)`, `GetNumTalentGroups(true)`;
  - `GetInspectSpecialization(unit)`.

  **Item dump:** `C_Item.GetItemStats` or `GetItemStats`, `C_Item.GetDetailedItemLevelInfo`, `C_Item.GetItemInfo` (all returns), and every left/right line text from `C_TooltipInfo.GetHyperlink(link)`.

  **Slash `/nsprobe <cmd>`:**

  | Command | What it does |
  |---|---|
  | `api` | Existence check of every API named above, plus `UnitGroupRolesAssigned`, `C_PartyInfo.GetLootMethod`, `GetLootMethod`, `CanInspect`, `CheckInteractDistance`, `UnitFullName`; logs `GetBuildInfo()` and `WOW_PROJECT_ID` |
  | `inspect` | `NotifyInspect("target")` after logging `CanInspect` and `CheckInteractDistance("target", 1)` |
  | `item <link>` | The item dump |
  | `post` | A manual party post (from a key press) |
  | `autopost on\|off` | Toggles `autoPost` |
  | `guid` | `UnitGUID`/`UnitName`/`UnitFullName` of the target |
  | `stats` | Player `UnitStat(1..5)`, `UnitAttackPower`, `UnitRangedAttackPower`, `GetCritChance`, `GetRangedCritChance`, `GetSpellCritChance(2..7)`, `UnitPowerMax("player", 0)`, for Layer 1 measurement by equipping/unequipping a known item and diffing |
  | `clear` | Clears the log |

- [ ] **Step 5: Run the stub test**

  Run: `lua5.1 tests/run.lua probe`. Expected: OK.

- [ ] **Step 6: In-game session**

  Link `probe/NeedSenseProbe` into the client's AddOns folder (Windows: `mklink /J "<Forever>\Interface\AddOns\NeedSenseProbe" "<repo>\probe\NeedSenseProbe"`), then work through:
  1. `/nsprobe api`.
  2. Group up and run a dungeon with `autopost on`. Roll on at least one BoP item.
  3. `/nsprobe inspect` on a level-40+ player, and on one in range and one out of range.
  4. `/nsprobe item` on items carrying Expertise, spell damage and weapon DPS.
  5. `/nsprobe stats` before and after equipping a known Agility item and a known Intellect item.
  6. `/nsprobe guid` on two players.
  7. `/reload` to flush the saved variables.

- [ ] **Step 7: Fill `docs/forever-client-notes.md`**

  Read `WTF\Account\<acct>\SavedVariables\NeedSenseProbe.lua` and write the Finding / Evidence / Decision for each of #1–#12. The **go/no-go** from the design applies: if #3 shows group rolls aren't the dungeon loot method, stop and tell the owner before Plan 2.

- [ ] **Step 8: Commit**

  ```bash
  git add probe tests/wowstub.lua tests/probe docs/forever-client-notes.md tests/run.lua
  git commit -m "feat(probe): Phase 0 client probe addon and findings"
  ```

---

### Task 3: Stat-data model and loader

**Files:**
- Create: `tools/needsense_data/model.py`, `tools/needsense_data/load.py`
- Create: `tools/tests/fixtures/statdata/` (`stats.toml`, `classes.toml`, `specs.toml`, `sources/HUNTER_MARKSMANSHIP.toml`, `sources/MAGE_FROST.toml`)
- Test: `tools/tests/test_load.py`

**Interfaces:**
- Produces these frozen dataclasses (`model.py`):
  - `Stat(key: str, name: str, budget: float, budget_source: str, estimate: bool)`
  - `ClassInfo(key: str, name: str, armor: dict[str, int], weapons: list[str], dual_wield: bool, shield: bool, conversions: dict[str, dict[str, float]], conversions_source: str, unverified: bool)`. Here `armor` maps type → minimum level; types are `CLOTH LEATHER MAIL PLATE`.
  - `Spec(id: str, cls: str, name: str, short: str, role: str, tree: int, aliases: list[str], conversions: dict[str, dict[str, float]] | None)`. `role` is one of `TANK HEALER DPS`.
  - `Source(name: str, url: str, read_on: str, kind: str, order: list[list[str]], weights: dict[str, float], caps: dict[str, float], standin: bool, note: str)`. `kind` is `"rank"` or `"weights"`. `order` is a list of tiers, and a tier with more than one stat means a tie.
  - `Dataset(stats: dict[str, Stat], classes: dict[str, ClassInfo], specs: dict[str, Spec], sources: dict[str, list[Source]])`
- Produces: `load_dataset(root: Path) -> Dataset`, which reads `root/statdata/`, and `DataError(Exception)`, whose message starts with the offending file's relative path.

TOML shapes:
- `stats.toml`: `[stats.AGI] name="Agility" budget=1 budget_source="<url>" estimate=false`
- `classes.toml`: `[classes.HUNTER] name="Hunter" armor={LEATHER=1, MAIL=40, CLOTH=1} weapons=[…] dual_wield=true shield=false conversions_source="<url>" unverified=true` and `[classes.HUNTER.conversions.AGI] RAP=2 AP=1 CRIT=0.0189`
- `specs.toml`: `[specs.HUNTER_MARKSMANSHIP] class="HUNTER" name="Marksmanship" short="MM" role="DPS" tree=2 aliases=["mm","marks","marksmanship"]`
- `sources/<SPEC_ID>.toml`: `[[source]] name="Icy Veins" url="…" read_on="2026-11-12" kind="rank" order=[["AGI"],["HIT"],["CRIT"],["AP"]] caps={HIT=9} standin=false note=""`

- [ ] **Step 1: Write the failing tests**

  ```python
  def test_loads_fixture(fixture_root):
      ds = load_dataset(fixture_root)
      assert ds.stats["AGI"].budget == 1
      assert ds.classes["HUNTER"].armor["MAIL"] == 40
      assert ds.specs["HUNTER_MARKSMANSHIP"].short == "MM"
      assert ds.sources["HUNTER_MARKSMANSHIP"][0].order[0] == ["AGI"]

  @pytest.mark.parametrize("mutation,needle", [
      ("unknown stat in order", "unknown stat 'FOO'"),
      ("spec without sources file", "no sources for spec"),
      ("duplicate stat in one order", "listed twice"),
      ("bad read_on date", "read_on must be YYYY-MM-DD"),
      ("kind=weights with empty weights", "weights must not be empty"),
      ("alias reused within a class", "alias 'mm' used twice"),
      ("tree outside 1..3", "tree must be 1, 2 or 3"),
      ("budget <= 0", "budget must be > 0"),
  ])
  def test_validation_errors(fixture_copy, mutation, needle): ...  # each mutates a copy of the fixture, asserts DataError containing needle
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `cd tools && python -m pytest tests/test_load.py -q`. Expected: FAIL (ImportError).

- [ ] **Step 3: Implement `model.py` and `load_dataset`**

  Use `tomllib`. Validate in this order: stats, classes, specs, sources. Raise on the first error.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `cd tools && python -m pytest tests/test_load.py -q`. Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "feat(data): stat data model and validating loader"`

---

### Task 4: Consensus formula

This implements design §5.5 and §5.7. The formula below is **fixed**, and changing it means changing it for every spec. Document it verbatim in the module docstring.

1. **Rank → score (per budget point).** In a rank source with `n` listed stats, positions run 1..n. A stat at position `p` scores `(n − p + 1) / n`. Tied stats share the mean of their positions' scores. Unlisted stats score 0.
2. **Weights source → score.** `s = weight / budget`, normalized so the max is 1.0.
3. **Combine.** For each stat, take the arithmetic mean of its score across all of the spec's sources, counting missing as 0. Every source gets equal weight, stand-ins included.
4. **Per-point weight.** `w = s × budget`. This step is why stat units (1 Agility vs. 1% crit) don't distort anything: guide rankings compare stats as they appear on items, which is budget-for-budget.
5. **Game-math floor (Layer 1).** For every conversion `P → {T: rate}`, from the spec's `conversions` if set, else the class's, set `w[P] = max(w[P], Σ rate × w[T])`, then recompute `s[P] = w[P] / budget[P]`. It's a single pass. *Rationale: a primary stat is never worth less than what it provably converts into. This applies the design's "ratio set by the math" as a floor, so it never contradicts every source's ordering at once.*
6. **Caps.** For each stat, take the median of the `caps` values stated across sources (if any). Past the cap, the weight is 0.
7. **Agreement.** Turn each source into an order (weights sources sort by score, with equal scores tied). For every pair of sources sharing ≥ 3 stats, compute Kendall tau-b over the shared stats, then take the mean over valid pairs:
   - mean ≥ 0.70 → `high`;
   - mean ≥ 0.40 → `medium`;
   - otherwise `low`.

   Fewer than 2 sources, or no valid pair, also gives `low`.

**Files:**
- Create: `tools/needsense_data/consensus.py`
- Test: `tools/tests/test_consensus.py`

**Interfaces:**
- Consumes: `Dataset`, `Source`, `Spec` and `ClassInfo` from Task 3.
- Produces:
  - `rank_scores(order: list[list[str]]) -> dict[str, float]`
  - `weight_scores(weights: dict[str, float], budget: dict[str, float]) -> dict[str, float]`
  - `combine(per_source: list[dict[str, float]]) -> dict[str, float]`
  - `kendall_tau_b(a: list[list[str]], b: list[list[str]]) -> float | None`, which returns None when fewer than 3 stats are shared
  - `agreement(sources: list[Source], budget: dict[str, float]) -> str`
  - `build_spec(ds: Dataset, spec_id: str) -> SpecResult`, where `SpecResult(scores: dict[str, float], weights: dict[str, float], caps: dict[str, float], agreement: str, source_names: list[str], standin_count: int)`

- [ ] **Step 1: Write the failing tests**

  ```python
  def test_rank_scores_linear_with_ties():
      assert rank_scores([["AGI"], ["HIT", "CRIT"], ["AP"]]) == {"AGI": 1.0, "HIT": 0.625, "CRIT": 0.625, "AP": 0.25}

  def test_weight_scores_divides_by_budget_and_normalizes():
      assert weight_scores({"AGI": 1.0, "CRIT": 14.0, "AP": 0.25}, {"AGI": 1, "CRIT": 14, "AP": 0.5}) == {"AGI": 1.0, "CRIT": 1.0, "AP": 0.5}

  def test_combine_counts_missing_as_zero():
      assert combine([{"AGI": 1.0, "HIT": 0.5}, {"AGI": 0.5}]) == {"AGI": 0.75, "HIT": 0.25}

  def test_per_point_uses_budget_and_floor_raises_primary(fixture_ds):
      r = build_spec(fixture_ds, "HUNTER_MARKSMANSHIP")
      # fixture: budget CRIT=14, conversions AGI→{RAP:2}; consensus puts RAP high enough that 2*w[RAP] > w[AGI]
      assert r.weights["CRIT"] == pytest.approx(r.scores["CRIT"] * 14)
      assert r.weights["AGI"] == pytest.approx(2 * r.weights["RAP"])

  def test_caps_take_median():
      # fixture MAGE_FROST sources state SPELL_HIT caps 16, 16, 15 -> 16
      assert build_spec(fixture_ds, "MAGE_FROST").caps == {"SPELL_HIT": 16}

  def test_kendall_identical_and_reversed():
      o = [["A"], ["B"], ["C"], ["D"]]
      assert kendall_tau_b(o, o) == 1.0
      assert kendall_tau_b(o, list(reversed(o))) == -1.0
      assert kendall_tau_b([["A"], ["B"]], [["A"], ["B"]]) is None

  def test_agreement_levels():
      assert agreement([src(order=O1)], BUDGET) == "low"            # single source
      assert agreement([src(order=O1), src(order=O1)], BUDGET) == "high"
      assert agreement([src(order=O1), src(order=O1_two_swaps)], BUDGET) == "medium"  # tau = 0.4..0.69 (build fixture so tau == 0.6)
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `cd tools && python -m pytest tests/test_consensus.py -q`. Expected: FAIL.

- [ ] **Step 3: Implement `consensus.py`**

  Write Kendall tau-b by hand (concordant/discordant pair counting with tie corrections). No numpy or scipy.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `cd tools && python -m pytest tests/test_consensus.py -q`. Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "feat(data): fixed consensus formula with budget normalization, game-math floor, agreement"`

---

### Task 5: Lua emitter and `build` command

**Files:**
- Create: `tools/needsense_data/emit.py`, `tools/needsense_data/__main__.py`
- Test: `tools/tests/test_emit.py`, `tools/tests/fixtures/expected/{Stats,Classes,Specs}.lua` (golden files)

**Interfaces:**
- Consumes: `load_dataset` and `build_spec`.
- Produces three generated Lua files, which the Lua core reads. Every file begins `-- Generated by tools/needsense_data from statdata/. Do not edit.` then `local _, ns = ...` and `ns.Data = ns.Data or {}`.
  - `ns.Data.Stats[KEY] = { name = "Agility", budget = 1 }`
  - `ns.Data.Classes[CLASS] = { name = "Hunter", armor = { LEATHER = 1, MAIL = 40, CLOTH = 1 }, weapons = { BOW = true, ... }, dualWield = true, shield = false, conversions = { AGI = { RAP = 2 } } }`
  - `ns.Data.Specs[SPEC_ID] = { class = "HUNTER", name = "Marksmanship", short = "MM", role = "DPS", tree = 2, aliases = { "mm", "marks", "marksmanship" }, scores = {...}, weights = {...}, caps = { HIT = 9 }, agreement = "medium", sources = { "Icy Veins", "Wowhead" }, standins = 0 }`

  Keys are sorted, and numbers are rounded to 4 decimals with trailing zeros stripped.
- Produces the CLI: `python -m needsense_data build --root <repo> [--out <repo>/Data] [--check]`.
  - It prints a report table (spec, agreement, sources, stand-ins), then lists any stats with `estimate = true` and classes with `unverified = true`.
  - `--check` exits 1 with `Data/ is stale; run build` if the output differs from the files on disk.

- [ ] **Step 1: Write the failing tests**

  ```python
  def test_emit_matches_golden(fixture_root, tmp_path):
      run_build(fixture_root, out=tmp_path)
      for f in ("Stats.lua", "Classes.lua", "Specs.lua"):
          assert (tmp_path / f).read_text() == (EXPECTED / f).read_text()

  def test_check_flags_stale(fixture_root, tmp_path):
      run_build(fixture_root, out=tmp_path)
      (tmp_path / "Specs.lua").write_text("-- edited")
      assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path), "--check"]) == 1

  def test_report_lists_estimates(fixture_root, tmp_path, capsys):
      main(["build", "--root", str(fixture_root), "--out", str(tmp_path)])
      assert "estimated budget: AP" in capsys.readouterr().out   # fixture marks AP estimate=true
  ```

  Create the golden files by running the emitter once and **reviewing them by hand** before committing.

- [ ] **Step 2: Run the tests to verify they fail**

  Run: `cd tools && python -m pytest tests/test_emit.py -q`. Expected: FAIL.

- [ ] **Step 3: Implement `emit.py` and `__main__.py`**

  Use `argparse`. `main(argv) -> int`.

- [ ] **Step 4: Run all Python tests**

  Run: `cd tools && python -m pytest -q`. Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "feat(data): Lua emitter and build/--check command"`

---

### Task 6: `check-sources` command

**Files:**
- Create: `tools/needsense_data/sources_check.py`
- Test: `tools/tests/test_sources_check.py`

**Interfaces:**
- Produces: `fingerprint(html: str) -> str`. It removes `<script>`/`<style>` blocks and all tags, collapses whitespace, and returns the sha256 hex of the result.
- Produces: `check(urls: list[str], known: dict[str, dict], fetch: Callable[[str], str]) -> list[tuple[str, str]]`, returning `(url, status)` pairs where status is one of `NEW CHANGED OK ERROR:<msg>`.
- Produces the CLI: `python -m needsense_data check-sources --root <repo> [--update]`. URLs come from every source file. `known` is `statdata/source-hashes.json` (`{url: {"sha256":…, "checked_on":"YYYY-MM-DD"}}`), and `--update` rewrites it. The real fetcher is `urllib.request` with a 20 s timeout and the User-Agent `NeedSense-source-check`.

- [ ] **Step 1: Write the failing tests**

  ```python
  def test_fingerprint_ignores_scripts_and_whitespace():
      assert fingerprint("<p>Agi  > Hit</p><script>x=1</script>") == fingerprint("<div>Agi > Hit</div>")

  def test_check_statuses():
      known = {"u1": {"sha256": fingerprint("a")}, "u2": {"sha256": fingerprint("b")}}
      pages = {"u1": "a", "u2": "CHANGED", "u3": "new"}
      def fetch(u):
          if u == "u4": raise OSError("timeout")
          return pages[u]
      assert check(["u1", "u2", "u3", "u4"], known, fetch) == [
          ("u1", "OK"), ("u2", "CHANGED"), ("u3", "NEW"), ("u4", "ERROR:timeout")]
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `cd tools && python -m pytest tests/test_sources_check.py -q`. Expected: FAIL.

- [ ] **Step 3: Implement `sources_check.py` and the CLI branch**

  The README notes that a "CHANGED" result is a hint to re-read the page, not proof its stat order changed: page chrome changes too.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `cd tools && python -m pytest tests/test_sources_check.py -q`. Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "feat(data): check-sources change detector"`

---

### Task 7: Transcribe the real stat data and generate `Data/`

This is a transcription task. Copy what the pages say and don't judge it. When a page is ambiguous, record it as published and put the ambiguity in `note`.

**Files:**
- Create: `statdata/stats.toml`, `statdata/classes.toml`, `statdata/specs.toml`, `statdata/sources/*.toml` (one per spec), `statdata/source-hashes.json`
- Create (generated): `Data/Stats.lua`, `Data/Classes.lua`, `Data/Specs.lua`

**Interfaces:**
- Produces the spec list. Every key must exist, and Phase 0 (#12) may add, remove or split entries:

  | Class | Specs |
  |---|---|
  | Warrior | `WARRIOR_ARMS`, `WARRIOR_FURY`, `WARRIOR_PROTECTION` |
  | Paladin | `PALADIN_HOLY`, `PALADIN_PROTECTION`, `PALADIN_RETRIBUTION` |
  | Hunter | `HUNTER_BEAST_MASTERY`, `HUNTER_MARKSMANSHIP`, `HUNTER_SURVIVAL` |
  | Rogue | `ROGUE_ASSASSINATION`, `ROGUE_COMBAT`, `ROGUE_SUBTLETY` |
  | Priest | `PRIEST_DISCIPLINE`, `PRIEST_HOLY`, `PRIEST_SHADOW` |
  | Shaman | `SHAMAN_ELEMENTAL`, `SHAMAN_ENHANCEMENT`, `SHAMAN_RESTORATION` |
  | Mage | `MAGE_ARCANE`, `MAGE_FIRE`, `MAGE_FROST` |
  | Warlock | `WARLOCK_AFFLICTION`, `WARLOCK_DEMONOLOGY`, `WARLOCK_DESTRUCTION` |
  | Druid | `DRUID_BALANCE`, `DRUID_FERAL_TANK`, `DRUID_FERAL_DPS` (both feral entries are tree 2), `DRUID_RESTORATION` |

  `short` values follow the design's examples: `Enh`, `MM`, `Affl`, `Frost`, `Combat`, `Resto`, `Holy`, `Prot`, `Ret`, `BM`, `Surv`.

- [ ] **Step 1: Fill `stats.toml`**

  Cover every stat seen in the Task 2 item dumps, plus:
  `STR AGI STA INT SPI AP RAP CRIT HIT SPELL_DAMAGE HEALING SPELL_CRIT SPELL_HIT EXPERTISE DEFENSE DODGE PARRY BLOCK BLOCK_VALUE ARMOR_BONUS MP5 HP5 WEAPON_DPS`, and school spell damage `FIRE_SPELL_DAMAGE FROST_SPELL_DAMAGE ARCANE_SPELL_DAMAGE SHADOW_SPELL_DAMAGE NATURE_SPELL_DAMAGE HOLY_SPELL_DAMAGE`.

  Budget costs:
  - From https://warcraft.wiki.gg/wiki/Stat_budget: basic stats = 1; 1% melee crit = 14; AP = 1/2.
  - Every other stat needs a citation in `budget_source`, or `estimate = true` with the reasoning in a TOML comment.

- [ ] **Step 2: Fill `classes.toml`**

  Armor minimum levels, weapon proficiencies, dual-wield and shield come from Forever class pages or the Classic class pages (cite). Conversions come from the Task 2 `/nsprobe stats` measurements where available. Otherwise use documented Classic values with `unverified = true` and the citation in `conversions_source`.

  Conversions are **level-60 values only**, because the floor is applied once, at generation time. Per-level conversions (design §5.7) are deferred. The design allows level-60 values wherever per-level ones aren't documented.

- [ ] **Step 3: Fill `specs.toml` and one `sources/<SPEC_ID>.toml` per spec**

  For each spec:
  - Transcribe the Icy Veins *Forever* stat-priority page and the Wowhead *Forever* stat-priority page, plus Forever-specific Pawn values if they exist.
  - If fewer than 2 Forever sources exist, add the same sites' Classic Era pages with `standin = true`.
  - Mark "to cap" stats in `caps` with the cap the page states.

- [ ] **Step 4: Build and review**

  Run: `cd tools && python -m needsense_data build --root ..`. Expected: exit 0, a report row for all 28 specs, no `DataError`.

  Paste the report into the commit message body. Any spec showing `low` agreement is expected to produce more "close call" results. That's by design, not something to fix by editing numbers.

- [ ] **Step 5: Record fingerprints**

  Run: `cd tools && python -m needsense_data check-sources --root .. --update`. Expected: every URL `NEW` and a populated `statdata/source-hashes.json`.

- [ ] **Step 6: Run the full suites**

  Run: `lua5.1 tests/run.lua && (cd tools && python -m pytest -q && python -m needsense_data build --root .. --check)`. Expected: all pass, and the check exits 0.

- [ ] **Step 7: Commit**

  `git commit -m "data: transcribe Forever stat sources and generate Data/"`

---

### Task 8: Defaults and test fixtures for the Lua core

**Files:**
- Create: `Core/Defaults.lua`, `tests/fixtures.lua`, `tests/core/test_defaults.lua`

**Interfaces:**
- Produces `ns.Defaults`, with values exactly from design §5.6 and §5.8:

  ```lua
  ns.Defaults = {
    realUpgradePct = 5, bigUpgradePct = 15, rollerMaxPct = 5, closeMarginPts = 5,
    agreementMultiplier = { high = 1, medium = 1.5, low = 2 },
    winWeight = 1.0, lossWeight = 0.5, fadeDays = 90, warnPoints = 2.0,
    buildMinItems = 4, buildLevelWindow = 10, buildMinQuality = 3, buildLowScore = 0.25,
    maxLines = 3, maxLineBytes = 255,
    announceNone = true, introLine = true, warnPublic = false,
  }
  ```

- Produces `tests/fixtures.lua`, which returns `F` with:
  - a small hand-written `F.data` (`Stats`, `Classes`, `Specs` tables in the Task 5 shapes, covering MAGE_FROST, WARLOCK_AFFLICTION, PRIEST_HOLY, HUNTER_MARKSMANSHIP, SHAMAN_ENHANCEMENT, SHAMAN_RESTORATION, DRUID_FERAL_TANK, DRUID_FERAL_DPS);
  - `F.item(overrides) -> Item`;
  - `F.player(overrides) -> Player`.

  The core tests use `F.data`, never the generated `Data/`, so real-data changes never break them.

**Core table shapes, used by every later task:**
- `Item = { name=string, link=string, slot=SLOT, armorType="CLOTH"|"LEATHER"|"MAIL"|"PLATE"|nil, weaponType=string|nil, stats={[STAT]=number}, quality=0..5, reqLevel=number, classes={[CLASS]=true}|nil, bop=bool, unscoredEffect=bool }`
  - `SLOT` is one of `HEAD NECK SHOULDER BACK CHEST WRIST HANDS WAIST LEGS FEET FINGER TRINKET WEAPON_1H WEAPON_MH WEAPON_OH WEAPON_2H SHIELD HOLDABLE RANGED`.
  - Cloaks (`BACK`), jewelry and weapons have `armorType = nil`.
- `Player = { guid=string, name=string, class=CLASS, level=number, inspected=bool, lootSpec=SPEC_ID|nil, lootSpecSource="talents"|"user"|"declared", talentSpec=SPEC_ID|nil, roleUnclear=bool, candidateSpecs={SPEC_ID,...}, equipped={[EQUIP]=Item} }`
  - `talentSpec` (added by Task 19) is the spec the player's talents show now, from Forever's specialization ID; nil when unknown (rules 2 and 3 then fail closed unless `lootSpecSource` is `"talents"`, R45).
  - `EQUIP` is one of `HEAD NECK SHOULDER BACK CHEST WRIST HANDS WAIST LEGS FEET FINGER1 FINGER2 TRINKET1 TRINKET2 MAINHAND OFFHAND RANGED`.
- `Profile = { weights={[STAT]=number}, caps={[STAT]=number}, buildStat=STAT|nil }`

- [ ] **Step 1: Write the failing test**

  `test_defaults.lua` asserts `ns.Defaults.bigUpgradePct == 15`, `ns.Defaults.fadeDays == 90` and `ns.Defaults.agreementMultiplier.medium == 1.5`. It also asserts that `F.player{}.equipped` is a table and `F.data.Specs.MAGE_FROST.class == "MAGE"`.

- [ ] **Step 2: Run it to verify it fails**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement `Core/Defaults.lua` and `tests/fixtures.lua`**

  Add `Core/Defaults.lua` to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): defaults and shared test fixtures"`

---

### Task 9: Item value and gain

**Files:**
- Create: `Core/Value.lua`, `Core/Gain.lua`
- Test: `tests/core/test_value.lua`, `tests/core/test_gain.lua`

**Interfaces:**
- Consumes: the `Item`, `Player` and `Profile` shapes from Task 8, plus `ns.Data.Classes[CLASS].dualWield`.
- Produces: `ns.Value.ItemValue(stats, profile, gearTotals) -> number`.
  - Value is `Σ profile.weights[k] × stats[k]`.
  - A stat with a cap `C`, where `gearTotals[k] = T` is the amount from the rest of the player's gear, only credits `max(0, min(amount, C − T))` points.
  - Stats with no weight contribute 0.
- Produces: `ns.Gain.Compute(player, item, profile, data) -> { gainPct=number|nil, emptySlot=bool, replacedName=string|nil, incomparable=string|nil }`. `gearTotals` is the sum over equipped items, excluding the replaced ones. "What it replaces" works like this:

  | Item slot | Compared against |
  |---|---|
  | armor slots, NECK, BACK | the same EQUIP slot |
  | FINGER / TRINKET | the lower-value of slot 1 and slot 2. Either one empty → `emptySlot = true` |
  | WEAPON_1H | `MAINHAND` if it holds a 2H; otherwise, for a dual-wield class, the lower-value of `MAINHAND` and a weapon in `OFFHAND`; for anyone else, `MAINHAND` |
  | WEAPON_MH | `MAINHAND` (the 2H, if one is equipped) |
  | WEAPON_OH, SHIELD, HOLDABLE | `OFFHAND`. If `MAINHAND` holds a 2H: `incomparable = "TWO_HANDER"`, `gainPct = nil` |
  | WEAPON_2H | `MAINHAND` + `OFFHAND` values combined |
  | RANGED | `RANGED` |

  If the current value is 0 or the slot is empty, `emptySlot = true`. Otherwise `gainPct = (new − cur) / cur × 100`.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function TestValue:test_sum_and_unknown_stat_ignored()
    lu.assertEquals(ns.Value.ItemValue({ SPELL_DAMAGE = 20, INT = 10, NEW_FOREVER_STAT = 7 },
      { weights = { SPELL_DAMAGE = 1.0, INT = 0.4 }, caps = {} }, {}), 24)
  end
  function TestValue:test_cap_credits_only_points_below_cap()
    -- cap 16, gear already has 14 -> only 2 of 3 hit count
    lu.assertEquals(ns.Value.ItemValue({ SPELL_HIT = 3 }, { weights = { SPELL_HIT = 10 }, caps = { SPELL_HIT = 16 } }, { SPELL_HIT = 14 }), 20)
  end
  function TestGain:test_percent_over_same_slot()   -- current CHEST worth 50, new worth 61 -> 22%
  function TestGain:test_ring_compares_weaker()      -- FINGER1=40, FINGER2=30, new 36 -> +20%, replacedName = FINGER2's
  function TestGain:test_empty_slot()                 -- equipped.HEAD nil -> emptySlot true, gainPct nil
  function TestGain:test_missing_slots_treated_empty() -- partial equipped table, no error
  function TestGain:test_two_hander_vs_pair()         -- MH 30 + OH 20 vs 2H 60 -> +20%
  function TestGain:test_offhand_vs_two_hander_incomparable()
  function TestGain:test_one_hand_dual_wield_picks_weaker() -- rogue MH 40 OH 25, new 1H 30 -> +20% over OH
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement both modules**

  Add them to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): item value with caps; gain and replaced-slot rules"`

---

### Task 10: Eligibility and armor tiers

**Files:**
- Create: `Core/Eligibility.lua`
- Test: `tests/core/test_eligibility.lua`

**Interfaces:**
- Produces: `ns.Eligibility.CanUse(player, item, data) -> bool`. It's false if:
  - `item.classes` is set and excludes the player's class;
  - `item.armorType` isn't in the class's `armor` map, or the player is below its minimum level;
  - `item.weaponType` isn't in the class's `weapons`;
  - the item is a SHIELD and the class has `shield = false`.
- Produces: `ns.Eligibility.PrimaryArmor(class, level, data) -> armorType`, the highest of `PLATE > MAIL > LEATHER > CLOTH` with minimum level ≤ `level`.
- Produces: `ns.Eligibility.Tier(player, item, data) -> 1|2`. It returns 1 when `item.armorType` is nil or equals the primary armor type, and 2 when it's lower.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function T:test_hunter_cloth_helm_is_tier2()   -- level 60 hunter: PrimaryArmor = MAIL; CLOTH HEAD -> CanUse true, Tier 2
  function T:test_hunter_mail_before_40_unusable() -- level 39 hunter, MAIL -> CanUse false
  function T:test_mage_cannot_use_mail()
  function T:test_class_restricted_item()
  function T:test_cloak_and_ring_always_tier1()
  function T:test_shield_needs_shield_class()
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement `Eligibility.lua`**

  Add it to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): usability filter and armor-type tiers"`

---

### Task 11: Loot spec resolution and `!ns` parsing

**Files:**
- Create: `Core/LootSpec.lua`
- Test: `tests/core/test_lootspec.lua`

**Interfaces:**
- Produces: `ns.LootSpec.Default(class, treePoints, assignedRole, data) -> specId|nil, roleUnclear:boolean, candidates:{specId...}`. `treePoints` is `{n1, n2, n3}` or nil, and `assignedRole` is `"TANK"|"HEALER"|"DPS"|nil`. The rules, from design §5.3:
  - **Top tree.** Take the tree with the most points. If it has exactly one spec, use it. If it has two (Feral), pick the one whose role equals `assignedRole`, or mark the player role-unclear with both as candidates.
  - **Tie for most points.** Role-unclear, with all specs of the tied trees as candidates.
  - **Talents disagree with the assigned role.** Role-unclear, with candidates = the tree spec(s) + the class specs with that role.
  - **`treePoints` nil.** Role-unclear, with candidates = the class specs with `assignedRole`, or all class specs if the role is nil.
  - When role-unclear, the returned `specId` is nil.
- Produces: `ns.LootSpec.FromAlias(class, text, data) -> specId|nil`. It's case-insensitive, matches `aliases` of that class's specs only, and trims the text.
- Produces: `ns.LootSpec.ParseChat(message) -> aliasText|nil`, which matches `^%s*!ns%s+(%S+)%s*$` case-insensitively.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function T:test_most_points_wins()        -- SHAMAN {0, 31, 20}, nil role -> SHAMAN_ENHANCEMENT, false
  function T:test_feral_needs_role()        -- DRUID {0, 31, 20}, nil -> nil, true, {DRUID_FERAL_TANK, DRUID_FERAL_DPS}
  function T:test_feral_with_tank_role()    -- DRUID {0, 31, 20}, "TANK" -> DRUID_FERAL_TANK, false
  function T:test_talents_vs_role_conflict() -- SHAMAN {0,31,20}, "HEALER" -> nil, true, includes SHAMAN_RESTORATION and SHAMAN_ENHANCEMENT
  function T:test_tie_is_unclear()
  function T:test_alias_case_insensitive()  -- FromAlias("SHAMAN", " ENH ") == "SHAMAN_ENHANCEMENT"
  function T:test_alias_other_class_rejected() -- FromAlias("MAGE", "enh") == nil   (Review Focus 5)
  function T:test_parse_chat()              -- ParseChat("!ns resto") == "resto"; ParseChat("!nsresto") == nil; ParseChat("hi !ns resto") == nil
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement `LootSpec.lua`**

  Add it to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): loot spec defaults, role-unclear handling, alias and !ns parsing"`

---

### Task 12: Build detection and ranking verdict

**Files:**
- Create: `Core/Build.lua`, `Core/Rank.lua`
- Test: `tests/core/test_build.lua`, `tests/core/test_rank.lua`

**Interfaces:**
- Consumes: `ItemValue`, `Gain.Compute`, `CanUse`, `Tier`, `ns.Defaults`, and `data.Specs[id].scores`, `.weights`, `.caps`, `.agreement`, plus `data.Stats[k].budget`.
- Produces: `ns.Build.Detect(player, specId, data) -> { stat=STAT, share=number }|nil`.
  - Qualifying items are equipped items with `quality ≥ buildMinQuality` and `reqLevel ≥ player.level − buildLevelWindow`.
  - A candidate stat is one whose `scores[stat]` is nil or below `buildLowScore`, and which appears on at least `buildMinItems` qualifying items.
  - The pick is the stat with the most such items (ties go to the larger total amount).
  - `share` = the number of items carrying it ÷ the number of qualifying items.
- Produces: `ns.Build.Profile(specId, build, data) -> Profile`. It copies the spec's weights and caps. For `build.stat`, it sets `weight = max(scores[stat] or 0, share) × budget[stat]` and `buildStat = build.stat`. With `build` nil, it returns the plain spec profile.
- Produces: `ns.Rank.Evaluate(item, players, data) -> Verdict`, where:
  - `Verdict = { item=Item, bySpec={Entry...}, byBuild={Entry...}, outcome="clear"|"close"|"split"|"none", margin=number, unchecked={name...}, unscored=bool }`
  - `Entry = { player=Player, specId=SPEC_ID, gainPct=number|nil, emptySlot=bool, replacedName=string|nil, tier=1|2, buildStat=STAT|nil }`

  The rules:
  1. A player with `inspected=false`, or whose spec has no `data.Specs` entry, goes into `unchecked` and isn't scored.
  2. Skip `not CanUse`, and skip `incomparable` gains.
  3. Score with `lootSpec`, or with every `candidateSpecs` entry when role-unclear. Keep the best gain.
  4. By-build uses `Build.Profile(spec, Build.Detect(...))`.
  5. A **real upgrade** is `emptySlot` or `gainPct ≥ realUpgradePct`.
  6. Tier-2 entries are kept only if no tier-1 entry is a real upgrade.
  7. Sort descending, with `emptySlot` first.
  8. Each list keeps only real upgrades.
  9. `margin = closeMarginPts × max(multiplier of the top two entries' specs' agreement)`.
  10. Outcome:
      - `none` if `bySpec` is empty;
      - otherwise `split` if the top player differs between `bySpec` and `byBuild`;
      - otherwise `close` if the top-two gap in `bySpec` is ≤ `margin`;
      - otherwise `clear`.
  11. `unscored = item.unscoredEffect`.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function TB:test_detects_spell_damage_hunter() -- 5 blue items req 55+ with SPELL_DAMAGE on a level-60 MM hunter -> {stat="SPELL_DAMAGE", share=5/8}
  function TB:test_greens_ignored()               -- same but quality 2 -> nil
  function TB:test_needs_four_items()             -- 3 items -> nil
  function TR:test_design_example_clear()         -- spell-damage robe; frost mage +22, affl warlock +9, holy priest +3 -> outcome "clear", bySpec[1].player.name == "Kaelith", #bySpec == 2
  function TR:test_close_call_uses_agreement()     -- gains 12 vs 9, both specs "medium" -> margin 7.5 -> "close"
  function TR:test_split_by_build()               -- mail spell-damage helm: enh shaman spec +14, hunter spec +6, hunter build +18 -> "split"
  function TR:test_tier2_only_if_no_tier1_upgrade() -- cloth helm: mage +4 (not real), hunter +30 tier2 -> hunter listed; with mage +10 -> hunter dropped
  function TR:test_none_when_all_negative()        -- every gain < 0 -> "none"
  function TR:test_uninspected_and_missing_spec_unchecked() -- Review Focus 2+3: both names in unchecked, no error
  function TR:test_role_unclear_uses_best_candidate()
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement both modules**

  Add them to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): build detection and ranking verdict"`

---

### Task 13: Chat line formatting

**Files:**
- Create: `Core/Format.lua`
- Test: `tests/core/test_format.lua`

**Interfaces:**
- Consumes: `Verdict` and `Entry` from Task 12, plus `data.Specs`, `data.Classes` and `data.Stats` for display names.
- Produces: `ns.Format.Verdict(verdict, data) -> {string...}`. These are the exact templates; `{who}` = `Name (Class-Short)`, with build entries shown as `Name (Class, <stat name lowercased> build)`, and gains rounded half-up to an integer:
  - **clear:** `[NeedSense] {link} → {who} +{g}% over {replacedName}`. An empty slot renders `fills an empty slot` in place of `+{g}% over …`.
  - **close:** `[NeedSense] {link} — close call: 1. {who} +{g}%`, then `[NeedSense] 2. {who} +{g}%`, then `[NeedSense] 3. …`.
  - **split:** `[NeedSense] {link} — by spec: {who} +{g}% | {who} +{g}%`, then `[NeedSense] by build: {who} +{g}%`.
  - **none:** `[NeedSense] {link}: no clear upgrade for anyone — greed away`. Returns `{}` when `ns.Defaults.announceNone` is false.
  - **Suffixes** on the last line: ` (couldn't check: A, B)` and ` (has an effect not scored)`.
  - **Limits:** at most `maxLines` lines, each ≤ `maxLineBytes`. Over the limit, first drop trailing entries, then collapse the unchecked list to `(couldn't check: N players)`. Never cut inside `{link}`.
- Produces: `ns.Format.LootSpecSet(name, specId, data)` → `[NeedSense] Grok is rolling for Enhancement this run.`
- Produces: `ns.Format.Intro()` → `[NeedSense] Loot advice on. Rolling for a different spec than you're playing? Type !ns <spec> (e.g. !ns enh)`
- Produces: `ns.Format.Warning(record, now, dateFn) -> string`. Its template is `[NeedSense] {name}'s past rolls: Needed {itemName} over a +{g}% upgrade ({date}, spec from {source}) and {k} other(s).`, where:
  - the latest active offense is shown;
  - `{source}` is `talents` / `you` / `their own !ns`;
  - the ` and {k} other(s)` part is omitted when `k = 0`;
  - for a TWO_SPECS offense, the middle reads `Needed for two specs in one run`.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function T:test_clear_line_exact()
    lu.assertEquals(ns.Format.Verdict(V.clear, F.data), {
      "[NeedSense] [Gutgore Ripper] → Kaelith (Rogue-Combat) +22% over Thrash Blade" })
  end
  function T:test_close_three_lines_with_unchecked_suffix()
  function T:test_split_two_lines()
  function T:test_none_respects_setting()
  function T:test_overlong_drops_entries_then_collapses_unchecked() -- Review Focus 4: 300-byte link + 10 unchecked names; every line <= 255, link intact
  function T:test_intro_and_lootspec_exact()
  function T:test_warning_exact()  -- record with 2 offenses -> "... (Nov 12, spec from talents) and 1 other(s)."
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement `Format.lua`**

  Add it to `CORE_FILES`.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): chat line formatting with length limits"`

---

### Task 14: Reputation rules

**Files:**
- Create: `Core/Reputation.lua`
- Test: `tests/core/test_reputation.lua`

**Interfaces:**
- Consumes: `Rank.Evaluate`'s `Verdict`, `Gain.Compute`, `Build`, and `ns.Defaults`.
- Produces: `Offense = { type="BIGGER_UPGRADE"|"TWO_SPECS", itemName=string, itemLink=string, time=number, instance=string, won=bool, rollerGain=number|nil, best={name=, class=, specId=, gainPct=, emptySlot=}|nil, specSource="talents"|"user"|"declared" }`
- Produces: `Record = { guid=string, lastName=string, offenses={Offense...} }`
- Produces: `ns.Reputation.IsExempt(rollerGuid, verdict) -> bool`. It's true when no *other* entry in `verdict.bySpec` or `verdict.byBuild`, of any tier, is a real upgrade.
- Produces: `ns.Reputation.EvaluateBiggerUpgrade(roller, won, verdict, data, ctx) -> Offense|nil`, where `ctx = {time=, instance=}`.
  - The roller's gain is computed directly with `Gain.Compute`, once with the spec profile and once with the build profile. It isn't read from the verdict lists, because those keep only real upgrades.
  - "Best other" is the top entry, excluding the roller, of `bySpec` (for the spec reading) and of `byBuild` (for the build reading). Rule 1 from design §5.8 must hold under **both** readings (by spec and by build). An offense is recorded only when all of these are true:
  - `verdict.unchecked` is empty;
  - the roller is inspected and not role-unclear;
  - neither the roller's spec nor the best other's spec has `low` agreement;
  - the roll isn't exempt;
  - the roller's gain is `< rollerMaxPct` (an empty slot never qualifies), **or** the roller is tier 2;
  - the best other player's gain is `≥ bigUpgradePct`, or they have an empty slot;
  - `bestGain − rollerGain > verdict.margin`.
- Produces: `ns.Reputation.AttributeSpec(player, item, data) -> specId`. *(Superseded 2026-11-30 by R40/R42: replaced by `ns.Reputation.FitSpecs(player, item, data) -> set`; rule 2 fires when the sets of a run have an empty intersection.)* It returns the loot spec if the item is a real upgrade for it, otherwise the class spec with the highest gain.
- Produces: `ns.Reputation.NewRun() -> run`, and `run:RecordNeed(player, item, verdict, data, ctx) -> Offense|nil` (rule 2).
  - A roll is ignored if it's exempt, or if the player is uninspected or role-unclear.
  - Otherwise the roll is attributed to a spec, and that spec is remembered per GUID.
  - The method returns a TWO_SPECS offense the first time a GUID has two distinct specs. It never returns a second one for the same GUID in the same run.
  - A loot spec change mid-run doesn't reset it.
- Produces: `ns.Reputation.ActivePoints(record, now) -> number`. Offenses older than `fadeDays` days score 0. Otherwise a won offense scores `winWeight` and a lost one `lossWeight`.
- Produces: `ns.Reputation.ShouldWarn(record, now) -> bool`, true when `ActivePoints ≥ warnPoints`.

- [ ] **Step 1: Write the failing tests**

  ```lua
  function T:test_needed_over_bigger_upgrade()      -- roller +2 (talents spec), mage +22, margin 5 -> offense, specSource "talents"
  function T:test_close_call_never_counts()          -- roller +2, other +6 -> nil
  function T:test_exempt_when_nobody_else_gains()    -- enh-loot-spec shaman needs healing item, no healer -> IsExempt true, nil
  function T:test_incomplete_data_records_nothing()  -- one unchecked player -> nil
  function T:test_role_unclear_roller_never_offends()
  function T:test_build_reading_protects_roller()    -- spec reading says offense, build reading gives roller +18 -> nil
  function T:test_tier2_roller_counts()              -- hunter needs cloth helm (tier2, +30), mage +20 -> offense
  function T:test_two_specs_once_per_run()           -- enh then resto non-exempt needs -> 1 offense; third need -> nil
  function T:test_two_specs_survives_lootspec_change()
  function T:test_points_weights_and_fade()          -- won 1.0 + lost 0.5 = 1.5; 91-day-old offense = 0
  function T:test_should_warn_threshold()            -- 2 won -> true; 1 won + 1 lost -> false
  ```

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement `Reputation.lua`**

  Add it to `CORE_FILES`. Time comes in via `ctx.time` and `now`. The core never calls a clock.

- [ ] **Step 4: Run the tests to verify they pass**

  Run: `lua5.1 tests/run.lua`. Expected: OK.

- [ ] **Step 5: Run all suites, then commit**

  Run: `lua5.1 tests/run.lua && (cd tools && python -m pytest -q)`. Expected: all pass.

  ```bash
  git commit -m "feat(core): reputation offense rules, two-spec tracking, points and warnings"
  ```

---

### Task 15: "Greed for everyone" offense (added 2026-11-30 at the owner's request)

This implements rule 3 of design §5.8.

**Files:**
- Modify: `Core/Reputation.lua`, `Core/Format.lua`
- Test: `tests/core/test_reputation.lua`, `tests/core/test_format.lua`

**Interfaces:**
- Consumes:
  - `Gain.Compute`, `Eligibility.CanUse`, `ns.Defaults` (`realUpgradePct`, `tolerance`).
  - The Task 14 Offense and Record shapes, and its gates for unchecked players, unscored items and role-unclear players.
- Produces: `ns.Reputation.EvaluateNeedOnGreed(roller, won, players, verdict, data, ctx) -> Offense|nil`, with `type = "NEED_ON_GREED"`, `best = nil`, and `rollerGain` = the roller's best gain over every spec of their class (evidence).

  It returns an offense only when all of these hold:
  - `#verdict.unchecked == 0`, the item isn't unscored, the roller is inspected and isn't role-unclear, and the roller can use the item.
  - **No usable player is helped by any spec.** For every player in `players` who can use the item (roller included), and every spec in `data.Specs` with that player's class, the spec-profile gain is not a real upgrade. That means it is not emptySlot and `gainPct < realUpgradePct - tolerance`. Incomparable results are skipped.
  - **No shaky spec shows a gain.** No spec with a positive gain (`gainPct > tolerance`) has low or missing agreement.
- Produces: a new `Format.Warning` middle text for `NEED_ON_GREED`: `Needed {itemName} when it was no upgrade for anyone`.

- [ ] **Step 1: Write the failing tests**
  - A plain greed item (every player's every spec below 5%) with the roller Needing → offense `NEED_ON_GREED`.
  - The owner's healer example: an Enh-loot-spec shaman Needs a healing item with no other healer present. The item is a real upgrade for their Resto spec → nil.
  - Another player's *off-spec* gains a real upgrade → nil.
  - An unchecked player, a role-unclear roller, or an unscored item → nil (three cases).
  - A spec with low agreement shows a +3% gain → nil.
  - `Format.Warning` with a NEED_ON_GREED offense renders the exact middle text.

- [ ] **Step 2: Run them to verify they fail**

  Run `lua5.1 tests/run.lua`. Expected: FAIL.

- [ ] **Step 3: Implement both changes**

- [ ] **Step 4: Run all suites**

  Run `lua5.1 tests/run.lua && (cd tools && python -m pytest -q)`. Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "feat(core): flag Need rolls on items that were greed for everyone"`

---

### Task 16: Per-source weights in the generated data (added 2026-11-30, owner decision)

Implements the data half of design §5.5 "Per-item source check". It runs after Task 7's transcription and before Task 7's final `build`.

**Files:**
- Modify: `tools/needsense_data/consensus.py`, `tools/needsense_data/emit.py`, `tools/tests/test_consensus.py`, `tools/tests/test_emit.py`, `tools/tests/fixtures/expected/Specs.lua`

**Interfaces:**
- Produces: `SpecResult.source_weights: list[tuple[str, dict[str, float]]]`, as `(source name, per-point weights)` in file order.
  - Each source's weights are computed by steps 1–2 for that source alone, then step 4 (× budget), then step 5 (the game-math floor, using the spec's conversions or else the class's).
  - No averaging is applied.
- Produces: in `Specs.lua`, `sourceWeights = { { name = "Method", weights = {...} }, ... }`, using the same number formatting and key sorting as `weights`.

- [ ] **Step 1: Write the failing tests**
  - `test_source_weights_one_per_source_in_order`
  - `test_source_weights_match_single_source_consensus`. A spec whose only source is S gets `source_weights[0][1] == weights`.
  - `test_source_weights_apply_floor`
  - The golden `Specs.lua` regenerated and hand-reviewed.
- [ ] **Step 2: Run them to verify they fail**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run all suites:** `cd tools && python -m pytest -q`, then `lua5.1 tests/run.lua`.
- [ ] **Step 5: Commit:** `feat(data): emit per-source weights for the per-item source check`

---

### Task 17: Per-item source check in Rank and Reputation (added 2026-11-30, owner decision)

Implements the Lua half of design §5.5.

**Files:**
- Modify: `Core/Build.lua`, `Core/Rank.lua`, `Core/Reputation.lua`, `tests/fixtures.lua`, `tests/core/test_build.lua`, `tests/core/test_rank.lua`, `tests/core/test_reputation.lua`

**Interfaces:**
- Consumes: `data.Specs[id].sourceWeights` from Task 16. `tests/fixtures.lua` gains `sourceWeights` for every fixture spec.
- Produces: `ns.Build.ProfileFrom(weights, caps, scores, build, data) -> Profile`. It applies the build boost to any weight table. `Build.Profile` keeps its signature and calls this.
- Produces: `Entry.gainLow` and `Entry.gainHigh`, the min and max gain across the spec's sources in that entry's reading. An emptySlot entry has both set to `math.huge`, and an incomparable source is skipped.
- Changes the outcome rule:
  - When both of the top two specs have ≥ 2 sources, `close` means NOT (`top.gainLow − second.gainHigh > closeMarginPts + tolerance`).
  - Otherwise the old consensus-gap × agreement-multiplier rule applies.
  - `verdict.margin` is `closeMarginPts` in the per-item path.
- Changes Reputation rules 1 and 3 as the design says. Agreement checks are replaced by range checks when the specs involved have ≥ 2 sources. A spec with fewer than 2 sources still blocks offenses, as before.

- [ ] **Step 1: Write the failing tests**
  - **Rank:**
    - A low-agreement spec where every source picks the same winner by a wide margin gives `clear`. Before this change it gave `close`.
    - Sources that split on this item (top's `gainLow` falls below second's `gainHigh` plus the margin) give `close`.
    - A single-source spec falls back to the old rule.
  - **Reputation:**
    - **Rule 1:** a low-agreement spec where every source agrees on the roll records an offense. If one source gives the roller ≥ 5%, nothing is recorded.
    - **Rule 3:** if one source rates the item a real upgrade for someone, nothing is recorded.
  - **Mutation checks:** every new guard must kill its own deletion. Run these in a scratch copy.
- [ ] **Step 2: Run them to verify they fail**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run all suites:** `lua5.1 tests/run.lua`, `lua5.1 tests/run.lua probe` and `cd tools && python -m pytest -q`.
- [ ] **Step 5: Commit:** `feat(core): per-item source check for close calls and reputation`

---

### Task 18: Stat fit (added 2026-11-30, owner decision B)

This task implements design §5.4 "Stat fit". It runs after Task 17.

**Files:**
- Create: `Core/Fit.lua`, `tests/core/test_fit.lua`
- Modify: `Core/Defaults.lua` (`minStatFit = 0.5`), `Core/Rank.lua`, `Core/Reputation.lua`, `Core/Format.lua`, the matching tests, and `tests/run.lua` (`Core/Fit.lua` goes after `Core/Value.lua` in `CORE_FILES`)

**Interfaces:**
- Produces `ns.Fit.StatFit(stats, profile, data) -> number|nil`. It computes `Σ profile.weights[k]×amount / Σ data.Stats[k].budget×amount` over the stats that have a budget.
  - It skips `WEAPON_DPS` and `ARMOR`, along with unknown stats.
  - It returns nil when no budgeted stats remain.
  - Caps are ignored.
- Produces `ns.Fit.IsReal(gainResult, fit) -> bool`. This is the single "real upgrade" test, returning true when both conditions hold:
  - `emptySlot`, or `gainPct >= realUpgradePct - tolerance`;
  - and `fit == nil or fit >= minStatFit - tolerance`.

  Rank and Reputation must both call this, which replaces their local `isReal`/`isRealGain` copies.
- Adds `Entry.statFit` (the fit under that entry's reading).
- Adds `Verdict.poorFit = { name... }`. These are players dropped from a list solely because of fit.
- Format adds the suffix `" (poor stat fit: A, B)"`. When a line is too long, this suffix is dropped before any other R14 step.

- [ ] **Step 1: Write the failing tests**
  - Fit values:
    - the mage's armor/stamina ring → under 0.5;
    - a caster ring with INT/SPELL_DAMAGE → over 0.5;
    - a caster staff with weapon DPS → judged on its stats only;
    - an item with no budgeted stats → nil.
  - Rank: the mage's "+50% over a weak ring" with poor fit is not in the lists, and its name is in `poorFit`.
  - Reputation:
    - **Rule 1:** a mage Needs that ring over a warrior tank's +20% with good fit → offense.
    - **Rule 3:** someone's poor-fit "gain" doesn't block.
  - Format: the suffix appears and is dropped first.
  - Mutation-check each new guard in a scratch copy.
- [ ] **Step 2: Run them to verify they fail**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run all suites**
- [ ] **Step 5: Commit:** `feat(core): stat fit — wrong-stat items are never real upgrades`

---

### Task 19: Off-spec evidence (added 2026-11-30, owner decision A)

This task implements design §5.4 "Off-spec evidence" and the rule 3 change in §5.8. It runs after Task 18, because it uses `Fit.StatFit`.

**Files:**
- Create: `Core/Evidence.lua`, `tests/core/test_evidence.lua`
- Modify: `Core/Reputation.lua`, `tests/fixtures.lua` (Player gains `talentSpec`), `tests/core/test_reputation.lua`, and `tests/run.lua` (`Core/Evidence.lua` goes after `Core/Build.lua`)

**Interfaces:**
- Player gains `talentSpec = SPEC_ID|nil`, the spec their current talents show.
- Produces `ns.Evidence.Supports(player, specId, data) -> bool`. It returns true in any of these cases:
  - `specId == player.lootSpec`;
  - `specId == player.talentSpec`;
  - at least `buildMinItems` equipped items with `quality >= buildMinQuality` and `reqLevel >= level - buildLevelWindow` have `Fit.StatFit(item.stats, specProfile, data) >= minStatFit`.
- Changes rule 3's scan: the **roller's** specs are filtered by `Evidence.Supports`. Other players still scan all class specs.

- [ ] **Step 1: Write the failing tests**
  - A Ret paladin whose talents and loot spec are Ret, with no spell-damage gear, Needs a spell-damage item nobody else wants → `NEED_ON_GREED`.
  - The same paladin with 4 or more good-fit Holy items → nil.
  - The same paladin who declared Holy with `!ns` (lootSpec Holy) → nil.
  - The owner's healer example: talents Resto, loot spec Enh, Needs a healing item with no other healer → nil.
  - Another player's unsupported off-spec still blocks.
  - Mutation-check in a scratch copy.
- [ ] **Step 2: Run them to verify they fail**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run all suites**
- [ ] **Step 5: Commit:** `feat(core): off-spec needs evidence before it excuses a roll`

---

## After this plan

When Tasks 1–19 are done:
- the generator is producing real `Data/` from transcribed sources;
- the whole decision engine is tested offline;
- `docs/forever-client-notes.md` records how the Forever client really behaves.

Plan 2 (the in-game advisor) is written from those notes. Its first gate is design §8 #6: whether addons may post to group chat automatically. That decides between auto-announce and a one-click post button.
