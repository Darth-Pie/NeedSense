# NeedSense In-Game Advisor Implementation Plan (Plan 2 of 4)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the tested Plan 1 engine into a working in-game addon. When a Bind-on-Pickup group roll opens, NeedSense inspects the group, judges the item, and posts its advice to party or raid chat. It also adds `!ns` loot-spec declarations, `/ns` commands, and the hub window's Group page in the ForeverSettings style.

**Architecture:**
- **`Core/` and `Data/` stay pure.** They get one more rule (R53) and a spec-ID lookup.
- **`Game/` (new) is the only code that talks to the WoW API.** It covers events, saved data, the roster, inspect, item reading, players, the announcer, rolls and commands.
- **`UI/` (new) draws the hub window.** It uses a copy of ForeverSettings' skin.
- **`NeedSense.toc` is the single source of load order.** The test runner reads it.
- **Testing:** every `Game/` and `UI/` module is tested offline against a fake WoW API (`tests/wow/fake.lua`). The final task is an owner-run in-game check.

**Tech Stack:** Lua 5.1 (WoW: Forever, interface 16001), LuaUnit 3.4, and Python ≥ 3.11 for the data generator. There are no addon libraries.

**Spec:** `docs/superpowers/specs/2026-11-30-needsense-design.md` (§5.2, §5.3, §5.6, §5.9, §5.10, §11 rulings), plus the Phase 0 findings in `docs/forever-client-notes.md`. Builds on Plan 1: `docs/superpowers/plans/2026-11-30-needsense-foundation.md`.

## Global Constraints

- **Lua 5.1 only:** no `goto`, `//`, `utf8`, or integer-division or bitwise operators.
- **`Core/` and `Data/` never call the WoW API.** Only `Game/` and `UI/` may.
- **API guards in `Game/`/`UI/`:** any WoW API not confirmed in `docs/forever-client-notes.md` must be existence-checked or `pcall`ed. Confirmed APIs are:
  - `START_LOOT_ROLL`, `GetLootRollItemInfo`, `GetLootRollItemLink`
  - `C_Item.GetItemInfo`, `C_TooltipInfo.GetHyperlink`
  - `C_ChatInfo.SendChatMessage`, `SendChatMessage`, `C_ChatInfo.SendAddonMessage`
  - `C_PartyInfo.GetLootMethod`
  - `GetInspectSpecialization`, `NotifyInspect`, `INSPECT_READY`, `CanInspect`, `CheckInteractDistance`
  - `UnitGUID`, `UnitName`, `UnitFullName`
- **No external libraries** (R54: no Ace3). Use plain frames, the same approach ForeverSettings ships on Forever.
- **TOC:**
  - `## Interface: 16001`
  - `## SavedVariables: NeedSenseDB`
  - The repo root is the addon folder.
- **Chat lines:** every line NeedSense posts comes from `ns.Format`. It starts with `[NeedSense]` and is ≤ 255 bytes.
- **Who posts:** only the elected announcer posts to group chat (design §5.6). `/ns test` prints locally and never posts.
- **Player identity:**
  - Players are keyed by **GUID**, never by name.
  - Display names are two-part: `first .. " " .. last` from `UnitName`. Never join the parts with `-`.
- **Thresholds and switches** come from `ns.Defaults`, read at call time. Saved settings are overlaid onto `ns.Defaults` at load time.
- **English text patterns.** Tooltip and chat text patterns are English for now, collected in one table per file. Localization is Plan 4.
- **Event handler errors** go to `geterrorhandler()` via `pcall`. They must never stop other handlers.

## Review Focus

1. **Item info not cached when the roll opens.** When `C_Item.GetItemInfo` returns nil, NeedSense must wait for `GET_ITEM_INFO_RECEIVED` and post once the item is fully read, inside the roll window. It must never post a half-read item. *Test: Task 10.*
2. **Several roll windows open in the same frame** (a boss drops 2–4 items). Each BoP item gets exactly one announcement, in roll-ID order, judged one per frame. *Test: Task 10.*
3. **The roster changes between roll open and evaluation.** NeedSense judges the snapshot taken when the roll opened, and a vanished unit raises no error. *Test: Task 10.*
4. **A `!ns` from someone outside the group, from a whisper, or with an alias their class doesn't have** is ignored with no post. *Test: Task 11.*
5. **Leaving the group** resets declarations, the election and the intro flag, so the next group starts fresh. *Test: Task 6.*

---

## File Structure

```
NeedSense.toc                 load order: Data/, Core/, Game/, UI/ (single source of truth)
Core/Reputation.lua           + R53 (Task 1)
Core/LootSpec.lua             + FromSpecID (Task 2)
Core/Defaults.lua             + announce = true (Task 3)
statdata/specs.toml           + spec_ids (Task 2; values filled in Task 14)
tools/needsense_data/{model,load,emit}.py   + spec_ids support (Task 2)
Game/Addon.lua                event bus, ADDON_LOADED, SavedVariables, settings overlay (Task 3)
Game/TooltipParse.lua         pure: tooltip lines -> stats/flags (Task 4)
Game/ItemReader.lua           item link -> Core Item, async cache (Task 5)
Game/Roster.lua               group members, leader, group session + declarations (Task 6)
Game/Inspect.lua              inspect queue and gear/spec cache (Task 7)
Game/Players.lua              roster + cache + declarations -> Core Player (Task 8)
Game/Announce.lua             channel, send, election, seen-line guard, intro (Task 9)
Game/Rolls.lua                START_LOOT_ROLL -> judge -> announce; shared judge for /ns test (Task 10)
Game/Commands.lua             /ns ..., !ns chat declarations (Task 11)
UI/Skin.lua                   copy of ForeverSettings Skin.lua + skin.menu (Task 12)
Media/fill4.tga fill8.tga ring4.tga ring8.tga   copied from ForeverSettings (Task 12)
tools/make-corners.js         copied from ForeverSettings (Task 12)
UI/Hub.lua UI/GroupPage.lua   hub window, Group + About pages (Task 13)
tests/run.lua                 reads the TOC; new "game" mode (Task 3)
tests/wow/fake.lua            fake WoW API for game/UI tests (Task 3, grown per task)
tests/game/test_*.lua         game and UI tests
tests/realdata/test_r53.lua   R53 on real data (Task 1)
docs/forever-client-notes.md  + "Plan 2 in-game checks" (Task 14)
```

---

### Task 1: R53, so weapon rolls are only judged where weapon damage is measured

R53 is the ruling recorded in design §11. Plan 2 must land it before rolls are wired in.

**Files:**
- Modify: `Core/Reputation.lua`
- Test: `tests/core/test_reputation.lua`, `tests/realdata/test_r53.lua` (new)

**Interfaces:**
- Consumes: `Rank.GainRange`, `Evidence.Supports`, and `data.Specs[id].weights` / `.sourceWeights`.
- Produces: a local helper, `measuresWeaponDps(specId, data) -> bool`. It's true if the consensus or any source gives `WEAPON_DPS` a weight > 0.
- Changes behaviour when an item has `stats.WEAPON_DPS > 0`:
  - **Rule 1 (`EvaluateBiggerUpgrade`):** returns nil if the roller's loot spec doesn't measure weapon DPS.
  - **Rule 3 (`EvaluateNeedOnGreed`):** returns nil if ANY of the roller's supported specs doesn't measure it.
  - **`FitSpecs`:** a spec of the player's class that can use the item and doesn't measure weapon DPS is included in the set. Inclusive is the safe direction.

- [ ] **Step 1: Write the failing tests**

  **Fixture tests** (`tests/core/test_reputation.lua`):
  - `test_r53_rule1_unmeasured_dps_never_offends`: a Fury-like fixture spec with no `WEAPON_DPS` weight rolls on a weapon. Another player's spec measures DPS and gains +40%. Expect `EvaluateBiggerUpgrade` to return nil.
  - `test_r53_rule3_unmeasured_dps_never_offends`: the same spec, alone, rolls on an off-hand that only it can use. Expect `EvaluateNeedOnGreed` to return nil.
  - `test_r53_fitspecs_includes_unmeasured_spec`: expect `FitSpecs` to contain the unmeasured spec for a weapon it can use.
  - `test_r53_non_weapon_unchanged`: the same specs with a ring (no `WEAPON_DPS`) behave exactly as before.

  **Real-data tests** (`tests/realdata/test_r53.lua`, using `NS.Data`):
  - `test_fury_offhand_sword_alone`: `EvaluateRoll` returns nil.
  - `test_hunter_better_bow_alone`: nil.
  - `test_hunter_bow_with_combat_rogue`: the hunter rolls and the result is nil.

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua && lua5.1 tests/run.lua realdata`
  Expected: FAIL on the new tests.

- [ ] **Step 3: Implement R53 in `Core/Reputation.lua`**

  Add the guard right after each rule's existing early-return guards. Use the same tolerance convention, and don't duplicate the `GainRange` loop.

- [ ] **Step 4: Run all suites**

  Run: `lua5.1 tests/run.lua && lua5.1 tests/run.lua realdata && lua5.1 tests/run.lua probe`
  Expected: all OK.

- [ ] **Step 5: Mark R53 as implemented in design §11 and commit**

  In design §11, change "R53 (residual, not yet implemented …)" to "R53 (implemented in Plan 2 Task 1)".

  `git commit -m "fix(core): weapon rolls by specs whose guides don't weigh weapon DPS are never judged (R53)"`

---

### Task 2: Spec IDs, from Forever's specialization ID to a NeedSense spec

**Files:**
- Modify:
  - `tools/needsense_data/model.py` (`Spec.spec_ids: list[int]`)
  - `tools/needsense_data/load.py` (optional `spec_ids`: a list of positive ints, default `[]`, with no ID used twice within a class)
  - `tools/needsense_data/emit.py` (`specIds = { 1484 }`, sorted)
  - `tools/tests/fixtures/statdata/specs.toml`
  - the golden `tools/tests/fixtures/expected/Specs.lua`
  - `statdata/specs.toml`: add `spec_ids = []` to every spec, with a comment `# filled from probe pass 2 (Plan 2 Task 14)`
  - `Core/LootSpec.lua`
- Test: `tools/tests/test_load.py`, `tools/tests/test_emit.py`, `tests/core/test_lootspec.lua`

**Interfaces:**
- Produces: `ns.LootSpec.FromSpecID(class, specID, assignedRole, data) -> specId|nil, roleUnclear:boolean, candidates:{specId...}`.
  - **Matches** are the specs of `class` whose `specIds` contain `specID`.
  - **One match:** returns that spec, `false`, `{spec}`.
  - **Two matches** (e.g. bear and cat sharing Feral):
    - if exactly one match has role `assignedRole`, return it, `false`, `{it}`;
    - otherwise return nil, `true`, with both matches as candidates.
  - **No match, `specID` 0, or nil:**
    - return nil, `true`, with candidates = the class specs whose role is `assignedRole`;
    - if no spec has that role, or `assignedRole` is nil, use all class specs.
  - **Candidates** are sorted by spec id.

- [ ] **Step 1: Write the failing tests**

  Python tests:
  - the loader accepts `spec_ids = [1484]`;
  - it rejects `[-1]`, `["x"]`, and the same ID used twice within a class (the error must say `"spec id 1484 used twice"`);
  - the golden `Specs.lua` shows `specIds`.

  Lua tests:
  - `test_fromspecid_unique`
  - `test_fromspecid_feral_shared_by_role`
  - `test_fromspecid_feral_shared_no_role_unclear`
  - `test_fromspecid_zero_unclear_by_role`
  - `test_fromspecid_unknown_all_class_specs`

  Add the `specIds` the Lua tests need to `tests/fixtures.lua`.

- [ ] **Step 2: Run them to verify they fail**

  Run: `cd tools && python -m pytest -q; cd .. && lua5.1 tests/run.lua`
  Expected: FAIL.

- [ ] **Step 3: Implement the loader, emitter and `FromSpecID`, then regenerate `Data/`**

  Run: `cd tools && python -m needsense_data build --root ..`

- [ ] **Step 4: Run all suites**

  Run all four suites, plus `cd tools && python -m needsense_data build --root .. --check`.
  Expected: all green.

- [ ] **Step 5: Commit**

  `git commit -m "feat: map Forever specialization IDs to NeedSense specs"`

---

### Task 3: Addon skeleton, TOC-driven test runner and the fake WoW API

**Files:**
- Create:
  - `NeedSense.toc`
  - `Game/Addon.lua`
  - `tests/wow/fake.lua`
  - `tests/game/test_addon.lua`
  - `tests/game/test_toc.lua`
- Modify:
  - `tests/run.lua`: read the TOC; add `game` mode
  - `Core/Defaults.lua`: add `announce = true`
  - `.github/workflows/test.yml`: run `lua5.1 tests/run.lua game`
  - `README.md`: list game mode; install via junction of the repo root
  - design §5.10: replace the Ace3 bullet with R54, and add R54 to §11

**Interfaces:**
- **`NeedSense.toc`** lists `Data/*.lua`, then `Core/*.lua` in the existing `CORE_FILES` order, then the `Game/` files, then the `UI/` files.
  - Each later task appends its own file to the TOC.
  - Paths use `\` as WoW expects. The runner converts them.
- **`tests/run.lua`:**
  - `tocFiles()` returns the TOC's file lines with `\` converted to `/`.
  - Default and `realdata` modes load only the `Data/` and `Core/` entries.
  - `game` mode first loads `tests/wow/fake.lua`, then every TOC entry, then runs `tests/game/test_*.lua`.
  - `probe` mode is unchanged.
- **`tests/wow/fake.lua`** defines the global table `WOW` and the WoW globals the addon uses. Each later task grows it.
  - **Frames:** `CreateFrame(kind, name, parent)` returns a frame with `RegisterEvent`, `UnregisterEvent`, `SetScript`, `GetScript`, `Show`, `Hide`, `IsShown`, `SetPoint`, `SetSize`, `CreateFontString`, `CreateTexture`. Any other method whose name starts with a capital letter is a no-op (the same idea as ForeverSettings' `tests/harness.lua`).
  - **Events:** `WOW.fire(event, ...)` calls the `OnEvent` scripts of every frame that registered `event`, in creation order.
  - **Timers:** `C_Timer.After(sec, fn)` queues `fn`. `WOW.advance(sec)` runs every timer that is due. `GetTime()` returns the fake clock.
  - **Chat capture:**
    - `C_ChatInfo.SendChatMessage(msg, chatType)` and `SendChatMessage` append `{msg=, chatType=}` to `WOW.sent`.
    - `C_ChatInfo.SendAddonMessage(prefix, msg, chatType)` appends `{prefix=, msg=, chatType=}` to `WOW.addonSent` and returns 0.
    - `print(...)` appends to `WOW.printed`.
  - **Slash commands:** `SlashCmdList` is a table, and `WOW.slash(text)` dispatches it the way the client does.
  - **Reset:** `WOW.reset()` clears all of this state for the next test.
- **`Game/Addon.lua`** creates `ns.Addon` with these functions:
  - `ns.Addon.On(event, fn)` registers `fn(...)`. Handlers run in registration order, each in its own `pcall`. Errors go to `geterrorhandler()`, and the handler sees the event args without the event name.
  - `ns.Addon.Version()` returns the TOC version string via `C_AddOns.GetAddOnMetadata` or `GetAddOnMetadata` (guarded). It returns `"dev"` if neither exists.
- **On `ADDON_LOADED` for `"NeedSense"`:**
  - set `NeedSenseDB = NeedSenseDB or {}`;
  - set `NeedSenseDB.settings = NeedSenseDB.settings or {}`;
  - for every key in `NeedSenseDB.settings` that already exists in `ns.Defaults` with the same Lua type, copy the value onto `ns.Defaults`;
  - ignore unknown keys and keys whose type is wrong.
- **R54:** Plan 2 uses no Ace3. It uses plain frames and its own event bus, the same pattern as ForeverSettings, which ships on Forever. *Why:* Ace3 was never verified on Forever's Midnight-era API, and it adds packaging externals. *Cost:* slash, comms and config are written by hand.

- [ ] **Step 1: Write the failing tests**

  ```lua
  -- tests/game/test_toc.lua
  function TestToc:test_toc_lists_every_lua_file_once()
    -- every Data/, Core/, Game/ and UI/ .lua file on disk appears exactly once in NeedSense.toc
  end
  function TestToc:test_toc_header()
    -- the "## Interface: 16001" and "## SavedVariables: NeedSenseDB" lines are present
  end
  ```

  ```lua
  -- tests/game/test_addon.lua
  function TestAddon:test_settings_overlay_known_keys_only()
    -- NeedSenseDB.settings = { announce=false, introLine="x", bogus=1 }
    -- after firing ADDON_LOADED "NeedSense":
    --   ns.Defaults.announce == false; introLine unchanged; ns.Defaults.bogus == nil
  end
  function TestAddon:test_handler_error_does_not_stop_others()
    -- two handlers on one event, the first errors: the second still runs
  end
  function TestAddon:test_other_addon_loaded_ignored()
  end
  ```

  For the error test, the fake's `geterrorhandler()` returns a function that records the error.

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement the TOC, `tests/run.lua` modes, `tests/wow/fake.lua` and `Game/Addon.lua`**

  `Game/Addon.lua` creates one hidden frame that registers events on demand.

- [ ] **Step 4: Run all suites**

  Run: `lua5.1 tests/run.lua && lua5.1 tests/run.lua game && lua5.1 tests/run.lua realdata && lua5.1 tests/run.lua probe && (cd tools && python -m pytest -q)`
  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): addon skeleton, TOC-driven test runner, fake WoW API (R54)"`

---

### Task 4: Tooltip parser (pure)

**Files:**
- Create: `Game/TooltipParse.lua`, `tests/game/test_tooltipparse.lua`
- Modify: `NeedSense.toc`

**Interfaces:**
- Produces: `ns.TooltipParse.Parse(lines, isArmorSlot) -> { stats={[STAT]=number}, unscoredEffect=bool, classes={[CLASS]=true}|nil, unknown={string...} }`.
  - `lines` is an array of left-side text strings.
  - `isArmorSlot` is true for head, shoulder, chest, wrist, hands, waist, legs, feet and shield.
- One `PATTERNS` table (English) holds every mapping. The **exact** line forms:

  | Tooltip line | Result |
  |---|---|
  | `+N Strength`, `Agility`, `Stamina`, `Intellect`, `Spirit` | STR, AGI, STA, INT, SPI. Also `-N …`, which is negative and clamped to 0 (R55). |
  | `N Armor` | ARMOR if `isArmorSlot`, else ARMOR_BONUS |
  | `N Block` on a shield | ignored, because shield base block is intrinsic (R55) |
  | `Equip: Improves your chance to hit by N%.` | HIT |
  | `Equip: Improves your chance to get a critical strike by N%.` | CRIT |
  | `Equip: Improves your chance to hit with spells by N%.` | SPELL_HIT |
  | `Equip: Improves your chance to get a critical strike with spells by N%.` | SPELL_CRIT |
  | `Equip: Increases damage and healing done by magical spells and effects by up to N.` | SPELL_DAMAGE |
  | `Equip: Increases healing done by spells and effects by up to N.` | HEALING |
  | `Equip: Increases damage done by Fire spells and effects by up to N.` | FIRE_SPELL_DAMAGE. Frost, Arcane, Shadow, Nature and Holy work the same way. |
  | `Equip: +N Attack Power.` | AP |
  | `Equip: +N ranged Attack Power.` | RAP |
  | `Equip: Increased Defense +N.` | DEFENSE |
  | `Equip: Increases your chance to dodge an attack by N%.` | DODGE |
  | `Equip: Increases your chance to parry an attack by N%.` | PARRY |
  | `Equip: Increases your chance to block attacks with a shield by N%.` | BLOCK |
  | `Equip: Increases the block value of your shield by N.` | BLOCK_VALUE |
  | `Equip: Restores N mana per 5 sec.` | MP5 |
  | `Equip: Restores N health per 5 sec.` | HP5 |
  | `Equip: Decreases the magical resistances of your spell targets by N.` | SPELL_PENETRATION |
  | `Equip: Increased <Weapon type> +N.` | WEAPON_SKILL |
  | `(N damage per second)` | WEAPON_DPS (decimal allowed) |

  Other lines:
  - `Classes: A, B` gives the class tokens. Map display names to `data.Classes` keys by name, case-insensitive.
  - A line starting `Use:`, `Chance on hit:` or `(N) Set:`, or any `Equip:` line that matches nothing above, sets `unscoredEffect = true` and is appended to `unknown`.
  - Name, binding, slot, damage-range, speed, durability, level and flavor lines are ignored silently.
- **R55 (item reader conventions):**
  - Negative stat amounts are clamped to 0.
  - Shield base block is intrinsic.
  - Any `Equip:` line NeedSense can't read marks the item "has an effect not scored". That keeps reputation off it (R18).

- [ ] **Step 1: Write the failing tests**

  Use the real lines from `docs/forever-client-notes.md` #5: `"+8 Strength"`, `"(33.2 damage per second)"`, `"Equip: Increased Defense +6."` and `"Equip: Increases damage and healing done by magical spells and effects by up to 8."`.

  Add one test per table row, with exact amounts. Also add:
  - `test_negative_clamped`
  - `test_ring_armor_is_bonus`
  - `test_shield_block_ignored`
  - `test_unknown_equip_marks_unscored`
  - `test_classes_line`
  - `test_set_line_marks_unscored`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/TooltipParse.lua` and add it to the TOC**

  It's pure: no WoW API. Lua patterns are anchored, and the `%` in every pattern is escaped.

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): tooltip parser for Forever item stats (R55)"`

---

### Task 5: Item reader, from item link to Core Item

**Files:**
- Create: `Game/ItemReader.lua`, `tests/game/test_itemreader.lua`
- Modify: `NeedSense.toc`, `tests/wow/fake.lua` (fake `C_Item.GetItemInfo` and `C_TooltipInfo.GetHyperlink` fed from `WOW.items[link]`)

**Interfaces:**
- Produces: `ns.ItemReader.Read(link, callback)`.
  - It calls `callback(item)` with a Core `Item`, or `callback(nil, reason)` if the item can never be read.
  - When the data is cached it's synchronous. Otherwise it waits for `GET_ITEM_INFO_RECEIVED` (matching item ID) and retries up to 3 times, with a 2 s timeout each.
  - Results are cached by link.
- **Fields come from `C_Item.GetItemInfo` returns:** 1 name, 3 quality, 5 minLevel → `reqLevel`, 9 equipLoc, 12 classID, 13 subclassID, 14 bindType.
  - `bop = (bindType == 1)`.
  - `link` is the given link.
- **Slot from `equipLoc`:**

  | `equipLoc` | Slot |
  |---|---|
  | `INVTYPE_HEAD` | HEAD |
  | `INVTYPE_NECK` | NECK |
  | `INVTYPE_SHOULDER` | SHOULDER |
  | `INVTYPE_CLOAK` | BACK |
  | `INVTYPE_CHEST`, `INVTYPE_ROBE` | CHEST |
  | `INVTYPE_WRIST` | WRIST |
  | `INVTYPE_HAND` | HANDS |
  | `INVTYPE_WAIST` | WAIST |
  | `INVTYPE_LEGS` | LEGS |
  | `INVTYPE_FEET` | FEET |
  | `INVTYPE_FINGER` | FINGER |
  | `INVTYPE_TRINKET` | TRINKET |
  | `INVTYPE_WEAPON` | WEAPON_1H |
  | `INVTYPE_WEAPONMAINHAND` | WEAPON_MH |
  | `INVTYPE_WEAPONOFFHAND` | WEAPON_OH |
  | `INVTYPE_2HWEAPON` | WEAPON_2H |
  | `INVTYPE_SHIELD` | SHIELD |
  | `INVTYPE_HOLDABLE` | HOLDABLE |
  | `INVTYPE_RANGED`, `INVTYPE_RANGEDRIGHT`, `INVTYPE_THROWN` | RANGED |
  | anything else (shirt, tabard, bag) | the slot string as-is, e.g. `"INVTYPE_TABARD"`. Core's `Gain.Compute` treats it as incomparable (`UNKNOWN_SLOT`, Plan 1 Task 9). |

- **`armorType` (`classID` 4):** subclass 1 CLOTH, 2 LEATHER, 3 MAIL, 4 PLATE. Anything else is nil, including cloaks, which are always nil.
- **`weaponType` (`classID` 2):**

  | Subclass | weaponType |
  |---|---|
  | 0 | AXE_1H |
  | 1 | AXE_2H |
  | 2 | BOW |
  | 3 | GUN |
  | 4 | MACE_1H |
  | 5 | MACE_2H |
  | 6 | POLEARM |
  | 7 | SWORD_1H |
  | 8 | SWORD_2H |
  | 10 | STAFF |
  | 13 | FIST |
  | 15 | DAGGER |
  | 16 | THROWN |
  | 18 | CROSSBOW |
  | 19 | WAND |

  Any other subclass gives nil.
- **Stats, `unscoredEffect` and `classes`** come from `TooltipParse.Parse`, fed the left texts of `C_TooltipInfo.GetHyperlink(link).lines`. `isArmorSlot` is true when `armorType` is set or the slot is SHIELD.
- **An item with no stats** (no `Equip:` line and no `+N` lines) is still a valid Item.

- [ ] **Step 1: Write the failing tests**

  - `test_reads_cached_bop_mail_helm`: check every field.
  - `test_waits_for_item_info`: the first `GetItemInfo` returns nil. Fire `GET_ITEM_INFO_RECEIVED(id, true)`, and the callback receives the item exactly once.
  - `test_gives_up_after_retries`: the callback gets `nil, "uncached"` after 3 × 2 s with no info.
  - `test_cache_hit_no_api_calls`
  - `test_weapon_and_shield_types`
  - `test_tabard_slot_unknown`
  - `test_classid_mapping_is_numeric`: no localized subtype strings are used.

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/ItemReader.lua`**

  Item ID comes from the link pattern `item:(%d+)`.

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): item reader from link to Core Item"`

---

### Task 6: Roster and group session

**Files:**
- Create: `Game/Roster.lua`, `tests/game/test_roster.lua`
- Modify: `NeedSense.toc`, `tests/wow/fake.lua` (a fake group: `WOW.group = { raid=bool, members={ {unit=, guid=, first=, last=, classToken=, level=, leader=bool}... } }` backing `IsInGroup`, `IsInRaid`, `GetNumGroupMembers`, `UnitGUID`, `UnitName`, `UnitClass`, `UnitLevel`, `UnitIsGroupLeader`, `UnitExists`)

**Interfaces:**
- Produces: `ns.Roster.Members() -> { [guid] = { guid=, unit=, name="First Last", class=CLASS_TOKEN, level=number, leader=bool } }`.
  - It includes the player.
  - Units are `player`, then `party1`–`party4`, or `raid1`–`raid40` in a raid.
  - `name` is `first` alone if `last` is nil.
- Produces: `ns.Roster.Session() -> { id=number, declarations={ [guid]={ specId=, source="declared"|"user" } }, introDone=bool }`.
  - The session is created on entering a group, with `id` incremented each time.
  - It is replaced by a fresh one whenever `IsInGroup()` goes from true to false (on `GROUP_ROSTER_UPDATE` or `GROUP_LEFT`).
- Produces: `ns.Roster.Declare(guid, specId, source)` and `ns.Roster.Declaration(guid) -> specId|nil, source|nil`.
- Produces: `ns.Roster.OnChange(fn)`. It calls `fn()` after every roster rebuild, and the inspect queue uses it.
- Rebuilds happen on `GROUP_ROSTER_UPDATE`, `PLAYER_ENTERING_WORLD` and `UNIT_LEVEL`.

- [ ] **Step 1: Write the failing tests**

  - `test_party_members_two_part_names`: `"Grom Ironhide"`, and never a `-` join.
  - `test_raid_units`
  - `test_leader_flag`
  - `test_declarations_reset_on_leaving_group`: this is Review Focus 5. Declare, then leave the group (`IsInGroup` false plus `GROUP_LEFT`), then join a new group. The declarations are empty, `introDone` is false, and the session id has increased.
  - `test_declaration_survives_roster_change_within_group`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Roster.lua` and add it to the TOC**

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): roster, group session and loot-spec declarations"`

---

### Task 7: Inspect queue and gear/spec cache

**Files:**
- Create: `Game/Inspect.lua`, `tests/game/test_inspect.lua`
- Modify: `NeedSense.toc`, `Core/Defaults.lua` (`inspectGapSec = 2`, `inspectStaleSec = 600`, `inspectRetrySec = 10`), `tests/wow/fake.lua` (fake `NotifyInspect`, `ClearInspectPlayer`, `CanInspect`, `CheckInteractDistance`, `InCombatLockdown`, `GetInventoryItemLink`, `GetInspectSpecialization`, `GetSpecialization`/`GetSpecializationInfo` driven by `WOW.inspectable[guid]`)

**Interfaces:**
- Consumes: `ns.Roster.Members`, `ns.Roster.OnChange`, `ns.ItemReader.Read`.
- Produces: `ns.Inspect.Get(guid) -> { at=time, specID=number|nil, items={ [EQUIP]=Item }, complete=bool } | nil`.
  - **`complete`** becomes true only once every equipped slot link has been read by `ItemReader`. This is the Plan 1 Task 19 note: "mark inspected only once item info is cached".
  - **Slot numbers to EQUIP:**

    | Slot | EQUIP |
    |---|---|
    | 1 | HEAD |
    | 2 | NECK |
    | 3 | SHOULDER |
    | 15 | BACK |
    | 5 | CHEST |
    | 9 | WRIST |
    | 10 | HANDS |
    | 6 | WAIST |
    | 7 | LEGS |
    | 8 | FEET |
    | 11 | FINGER1 |
    | 12 | FINGER2 |
    | 13 | TRINKET1 |
    | 14 | TRINKET2 |
    | 16 | MAINHAND |
    | 17 | OFFHAND |
    | 18 | RANGED |

    Slots 4 and 19 are ignored.
- Produces: `ns.Inspect.Refresh()`. It queues every roster member whose cache is missing, incomplete, or older than `inspectStaleSec`.
- **Queue rules:**
  - Inspect only one at a time, at least `inspectGapSec` apart.
  - Never inspect while `InCombatLockdown()`; resume on `PLAYER_REGEN_ENABLED`.
  - Inspect only if `CanInspect(unit)` and `CheckInteractDistance(unit, 1)`. Otherwise retry after `inspectRetrySec`.
  - Call `NotifyInspect(unit)`, then accept `INSPECT_READY(guid)` only if `guid` is the requested GUID. Other addons trigger inspects (client notes #4).
  - On a match, read `GetInventoryItemLink(unit, slot)` and `GetInspectSpecialization(unit)`, then call `ClearInspectPlayer()`.
- **The player's own data** is read directly, without inspecting. Use `GetInventoryItemLink("player", slot)` and `GetSpecializationInfo(GetSpecialization())` (guarded).
- **Invalidation:**
  - `UNIT_INVENTORY_CHANGED(unit)` marks that member stale.
  - `PLAYER_EQUIPMENT_CHANGED` marks the player stale.
  - These events are registered under `pcall`.

- [ ] **Step 1: Write the failing tests**

  - `test_inspects_one_at_a_time_with_gap`
  - `test_ignores_other_addons_inspect_ready`: a ready event for a different GUID is ignored and leaves the queue waiting.
  - `test_skips_in_combat_resumes_after`
  - `test_out_of_range_retries`
  - `test_complete_only_after_items_read`: one link starts uncached, so `complete` stays false until `GET_ITEM_INFO_RECEIVED`.
  - `test_self_read_without_notifyinspect`
  - `test_stale_reinspected`
  - `test_inventory_changed_marks_stale`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Inspect.lua` and add it to the TOC**

  Hook `Roster.OnChange` to call `Refresh`.

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): inspect queue with GUID check, range/combat guards and gear cache"`

---

### Task 8: Players, from roster, cache and declarations to Core Player

**Files:**
- Create: `Game/Players.lua`, `tests/game/test_players.lua`
- Modify: `NeedSense.toc`

**Interfaces:**
- Consumes: `Roster.Members`, `Roster.Declaration`, `Inspect.Get`, `LootSpec.FromSpecID`, `ns.Data`, and `UnitGroupRolesAssigned(unit)` (guarded; `"NONE"` and nil both map to nil, otherwise TANK, HEALER or DAMAGER→DPS).
- Produces: `ns.Players.Build(guid) -> Player` and `ns.Players.Snapshot() -> { Player... }`. A Snapshot holds every roster member, as deep-copied tables, so later cache changes don't leak into a judged roll.
- **Rules for each Player:**
  - `guid`, `name`, `class` and `level` come from the roster.
  - `inspected` is `Inspect.Get(guid)` present AND `complete`.
  - `equipped` is the cache's items, or `{}`.
  - `talentSpec`, `roleUnclear` and `candidateSpecs` come from `FromSpecID(class, specID, role, data)`.
  - **If a declaration exists:**
    - `lootSpec` = the declared spec;
    - `lootSpecSource` = the declaration's source;
    - `roleUnclear = false`;
    - `candidateSpecs = {declared}`.
  - **Otherwise:**
    - `lootSpec` = `talentSpec`;
    - `lootSpecSource = "talents"`;
    - when `talentSpec` is nil, `lootSpecSource` is still `"talents"`, while `roleUnclear` and `candidateSpecs` come from `FromSpecID`.

- [ ] **Step 1: Write the failing tests**

  - `test_build_uses_spec_id`
  - `test_declaration_overrides_talents_but_keeps_talentSpec`: a player with Resto talents who declared Enh gets lootSpec Enh, source `"declared"`, talentSpec Resto.
  - `test_unknown_spec_id_role_unclear`
  - `test_not_inspected_until_complete`
  - `test_snapshot_is_isolated_from_later_changes`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Players.lua` and add it to the TOC**

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): build Core players from roster, inspect cache and declarations"`

---

### Task 9: Announcer, covering channel, send, election and seen-line guard

**Files:**
- Create: `Game/Announce.lua`, `tests/game/test_announce.lua`
- Modify: `NeedSense.toc`, `tests/wow/fake.lua` (fake `C_ChatInfo.RegisterAddonMessagePrefix`, and `IsInGroup(category)` with `LE_PARTY_CATEGORY_INSTANCE`)

**Interfaces:**
- Produces: `ns.Announce.Channel() -> "RAID"|"INSTANCE_CHAT"|"PARTY"|nil`. The order is:
  1. `IsInRaid()` → `"RAID"`.
  2. Otherwise `IsInGroup(LE_PARTY_CATEGORY_INSTANCE)` → `"INSTANCE_CHAT"`. Only when both exist.
  3. Otherwise `IsInGroup()` → `"PARTY"`.
  4. Otherwise nil.
- Produces: `ns.Announce.Post(lines, key)`. It does nothing unless all of the following hold:
  - `ns.Defaults.announce` is true;
  - `IsAnnouncer()` is true;
  - `Channel()` is non-nil;
  - no `[NeedSense]` line containing `key` has been seen in group chat during the last 30 s.

  Otherwise it sends each line via `C_ChatInfo.SendChatMessage` when that exists, falling back to `SendChatMessage`. `key` is the item link, or nil to skip the seen-line check.
- Produces: `ns.Announce.IsAnnouncer() -> bool`.
  - **Peers:** NeedSense users are tracked per session from `CHAT_MSG_ADDON` on prefix `"NeedSense"`, whose payload is `"HELLO <version> <guid>"`.
  - **Leader:** if the group leader is a known NeedSense user (by GUID), the announcer is the leader.
  - **Otherwise:** the user with the lowest GUID string among self plus known peers.
  - **On joining a group, and on each new session:**
    - register the prefix;
    - send `HELLO` on the group channel;
    - answer a peer's first `HELLO` with one `HELLO`, but never more than once per sender per session.
- **Seen-line guard:** `CHAT_MSG_PARTY`, `_PARTY_LEADER`, `_RAID`, `_RAID_LEADER`, `_INSTANCE_CHAT` and `_INSTANCE_CHAT_LEADER` lines starting with `[NeedSense]` are remembered for 30 s.
- Produces: `ns.Announce.IntroIfNeeded()`. When the player is the announcer, `ns.Defaults.introLine` is set, and `Session().introDone` is false, it posts `ns.Format.Intro()` and sets `introDone`. It's called after `HELLO` replies settle, 3 s after joining a group.

- [ ] **Step 1: Write the failing tests**

  - `test_channel_party_raid_instance`
  - `test_post_only_when_announcer`
  - `test_leader_with_addon_wins`
  - `test_lowest_guid_wins_without_leader`
  - `test_hello_reply_once_per_peer`
  - `test_seen_line_suppresses_duplicate`
  - `test_announce_off_setting_silences`
  - `test_intro_once_per_session`
  - `test_send_falls_back_to_global`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Announce.lua` and add it to the TOC**

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): announcer with channel choice, election and duplicate guard"`

---

### Task 10: Rolls, from START_LOOT_ROLL to a judged verdict and an announcement

**Files:**
- Create: `Game/Rolls.lua`, `tests/game/test_rolls.lua`
- Modify: `NeedSense.toc`, `tests/wow/fake.lua` (fake `GetLootRollItemInfo` and `GetLootRollItemLink` from `WOW.rolls[rollID]`)

**Interfaces:**
- Consumes: `ItemReader.Read`, `Players.Snapshot`, `Rank.Evaluate(item, players, ns.Data)`, `Format.Verdict(verdict, ns.Data)`, `Announce.Post`.
- Produces: `ns.Rolls.Judge(link, players, callback)`. It reads the item, then calls `callback(lines, verdict)`, or `callback(nil, reason)`. `/ns test` uses this same path.
- **On `START_LOOT_ROLL(rollID, rollTimeMs, lootHandle)`:**
  - Read `bindOnPickUp`, the 5th return of `GetLootRollItemInfo(rollID)`, and ignore the roll if it's false.
  - Take `Players.Snapshot()` immediately (Review Focus 3).
  - Queue `{rollID, link, snapshot}`.
- **Queue:** each queued roll is judged one per frame via `C_Timer.After(0, …)`, in `rollID` order (Review Focus 2). When the item's read completes, post `lines` with `key = link`.
- **A roll whose item never reads** (`nil, "uncached"`) posts nothing (Review Focus 1).
- **Only the BoP check happens at roll open.** Rule logic stays in Core.

- [ ] **Step 1: Write the failing tests**

  These are end-to-end tests with real `NS.Data` loaded by game mode and a fake 5-player group whose inspect cache is pre-filled.

  - `test_bop_roll_posts_one_verdict`: a mail AGI helm, with the Enhancement shaman best. The exact line comes from `Format.Verdict`, and it's posted once to PARTY.
  - `test_boe_roll_ignored`
  - `test_uncached_item_posts_after_item_info`: the post appears only after `GET_ITEM_INFO_RECEIVED` (Review Focus 1).
  - `test_four_rolls_same_frame_each_posted_once_in_order` (Review Focus 2).
  - `test_snapshot_at_roll_open`: a member leaves before the item reads. No error, and the verdict still judges them (Review Focus 3).
  - `test_not_announcer_posts_nothing`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Rolls.lua` and add it to the TOC**

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): judge BoP group rolls and announce the verdict"`

---

### Task 11: Commands, `/ns` and `!ns`

**Files:**
- Create: `Game/Commands.lua`, `tests/game/test_commands.lua`
- Modify: `NeedSense.toc`

**Interfaces:**
- Consumes: `LootSpec.ParseChat`, `LootSpec.FromAlias(class, text, data)`, `Roster.Declare`, `Roster.Members`, `Format.LootSpecSet(name, specId, data)`, `Announce.Post`, `Rolls.Judge`, and `ns.Hub.Toggle` (from Task 13; called only if it exists).
- `SLASH_NEEDSENSE1 = "/ns"` and `SLASH_NEEDSENSE2 = "/needsense"`.
- **`/ns`** (no args) calls `ns.Hub.Toggle()`, or prints help before Task 13 lands.
- **`/ns help`** prints the command list.
- **`/ns test <item link>`:**
  - It runs `Rolls.Judge(link, Players.Snapshot())` and prints each line with `print`. It never posts.
  - Without a group, the snapshot is just the player.
  - A missing link prints `"Usage: /ns test <shift-click an item>"`.
- **`/ns set <name> <spec alias>`:**
  - `<name>` matches a roster member's full name, or a unique first name, case-insensitively. The spec alias is checked with `FromAlias` for that member's class.
  - On success, call `Declare(guid, spec, "user")` and post `LootSpecSet` with `key = nil`.
  - On failure, print `"NeedSense: no group member named <name>"`, or `"NeedSense: <spec> isn't a <Class> spec"`.
- **`!ns <alias>` from group chat:**
  - Listen on the six group chat events. The sender GUID is arg 12; never trust the name alone. Ignore whispers and any other events.
  - The sender must be in `Roster.Members()`, and the alias must be valid for their class.
  - On success, call `Declare(guid, spec, "declared")` and post `LootSpecSet`. Only the announcer posts, per `Announce.Post`'s rules.
  - Anything else is ignored silently (Review Focus 4).

- [ ] **Step 1: Write the failing tests**

  - `test_slash_test_prints_never_posts`
  - `test_slash_set_by_first_name`
  - `test_slash_set_ambiguous_first_name_fails`
  - `test_slash_set_wrong_class_alias`
  - `test_bang_ns_declares_and_announces`
  - `test_bang_ns_from_non_member_ignored`
  - `test_bang_ns_wrong_class_alias_ignored`
  - `test_bang_ns_whisper_ignored`
  - `test_help`

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `Game/Commands.lua` and add it to the TOC**

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(game): /ns commands and !ns loot-spec declarations"`

---

### Task 12: Skin and Media, copied from ForeverSettings

**Files:**
- Create:
  - `UI/Skin.lua`, copied from https://github.com/Darth-Pie/ForeverSettings `Skin.lua`, adapted
  - `Media/fill4.tga`, `Media/fill8.tga`, `Media/ring4.tga`, `Media/ring8.tga`, copied byte for byte
  - `tools/make-corners.js`, copied
  - `tests/game/test_skin.lua`, `tools/tests/test_media.py`
- Modify:
  - `NeedSense.toc`
  - `.gitattributes`: add `*.tga binary`
  - `tests/wow/fake.lua`: grow the frame fake to what the skin needs
  - `tests/run.lua`: if needed

**Interfaces:**
- Produces `ns.skin`, with ForeverSettings' builders and signatures unchanged:
  - `skin.color(name)`, `skin.text(parent, size, colorName, width)`, `skin.divider(parent, width)`
  - `skin.box(frame, radius, fillName, edgeName)`, `skin.dot(parent, colorName)`
  - `skin.button(parent, text, width, height)`, `skin.navItem(parent, text, width, height)`, `skin.check(parent)`, `skin.scroll(parent)`
  - `skin.window(name, width, height, title)`

  Make these adaptations:
  - Add an attribution header: `-- Adapted from ForeverSettings/Skin.lua (MIT, (c) 2026 Darth-Pie).`
  - `MEDIA` points to `Interface/AddOns/NeedSense/Media/`.
  - `skin.window` drops the header icon, so the title sits 12 px from the left.
  - Keep Palette A exactly (design §5.9). Drop the `profile*` colours.
  - Add `skin.menu(owner, items, onPick) -> frame`. It's a popup list anchored below `owner`, with one `skin.button` per `{label=, value=}` item. Clicking an item calls `onPick(value)` and hides the menu. It closes on Escape or a click outside.
- `tools/tests/test_media.py` checks that each TGA exists, starts with an uncompressed true-colour header (byte 2 is `2` or `10`), and is 32-bit (byte 16 is `32`).

- [ ] **Step 1: Write the failing tests**

  - `test_window_builds_hidden_with_title_and_close`
  - `test_palette_matches_design`: the hex values from §5.9.
  - `test_menu_pick_calls_back_and_hides`
  - `test_media_files_valid` (pytest)

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game; cd tools && python -m pytest -q`
  Expected: FAIL.

- [ ] **Step 3: Copy and adapt**

  Get the files from a clone of the public ForeverSettings repo: `git clone --depth 1 https://github.com/Darth-Pie/ForeverSettings`. Add them to the TOC.

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(ui): ForeverSettings skin and corner media (owner's MIT code)"`

---

### Task 13: Hub window, Group page and About page

**Files:**
- Create: `UI/Hub.lua`, `UI/GroupPage.lua`, `tests/game/test_hub.lua`, `tests/game/test_grouppage.lua`
- Modify: `NeedSense.toc`

**Interfaces:**
- **Geometry and window:**
  - `ns.Hub` builds `skin.window("NeedSenseHub", 720, 440, "NeedSense")`.
  - The version text is `ns.Addon.Version()`.
  - The page list on the left is 150 wide and uses `skin.navItem`. Its pages are **Group** and **About**. Plan 3 adds Reputation and Plan 4 adds Settings.
  - The page area fills the rest.
- **Functions:** `ns.Hub.Toggle()`, `ns.Hub.Show(pageName)`, `ns.Hub.Refresh()`.
- **Refresh triggers:** `Roster.OnChange`, and any inspect-cache update, which needs a small `ns.Inspect.OnUpdate(fn)` added to Task 7's module. A refresh only happens while the window is shown.
- Produces: `ns.GroupPage.Model() -> { rows={ { guid=, name=, class=ClassName, talents=SpecName|"?", lootSpec=SpecName|"Auto", lootSource="talents"|"declared"|"user", inspect="ok"|"?"|"…" } ... } }`.
  - This is pure data from `Roster`, `Players` and `ns.Data`.
  - Rows are sorted with the player first, then by name.
  - `inspect` is `"ok"` when complete, `"…"` when queued or reading, and `"?"` otherwise.
- **Group page rendering:**
  - Columns are Player, Class, Talents now, Loot spec, Inspect. Rep is added in Plan 3.
  - Text colours are `text`, with `dim` for `"?"` and the accent for declared.
  - The loot-spec cell is a `skin.button` showing `<lootSpec> ▾`. Clicking it opens `skin.menu` with "Auto (talents)" plus that class's specs. Picking a spec calls `Roster.Declare(guid, spec, "user")` and posts `LootSpecSet`, the same as `/ns set`. "Auto" clears the declaration.
  - Give `Roster` a `Clear(guid)` function for that.
- **About page:** the version, one paragraph of what NeedSense does, and links (as text) to the README and `docs/adding-sources.md`.

- [ ] **Step 1: Write the failing tests**

  - `test_model_rows_sorted_self_first`
  - `test_model_inspect_states`
  - `test_model_declared_shows_source`
  - `test_dropdown_pick_declares_and_posts`
  - `test_auto_clears_declaration`
  - `test_toggle_and_refresh_only_when_shown`
  - `test_slash_ns_opens_hub`: this is Task 11's no-arg path, now real.

- [ ] **Step 2: Run them to verify they fail**

  Run: `lua5.1 tests/run.lua game`
  Expected: FAIL.

- [ ] **Step 3: Implement `UI/Hub.lua` and `UI/GroupPage.lua`, plus the `Roster.Clear` / `Inspect.OnUpdate` additions**

  Add the new files to the TOC.

- [ ] **Step 4: Run all suites**

  Expected: all OK.

- [ ] **Step 5: Commit**

  `git commit -m "feat(ui): hub window with Group and About pages"`

---

### Task 14: Spec-ID data and the in-game check (gated on the owner's probe pass 2)

This task needs the owner's in-game time.

**Files:**
- Modify:
  - `statdata/specs.toml`: `spec_ids` values
  - `Data/Specs.lua`: regenerated
  - `docs/forever-client-notes.md`: add a "Plan 2 in-game checks" section
  - design §11: add R54 and R55 (R53 is marked implemented in Task 1)
  - `README.md`: install via junction and the first-run steps

**Steps:**
- [ ] **Step 1: Transcribe the probe pass-2 spec IDs** (owner's results in `docs/forever-client-notes.md` #12)

  Put the `/nsprobe specs` output into each spec's `spec_ids`. If a Feral ID covers both bear and cat, give it to both. Then rebuild and check:

  `cd tools && python -m needsense_data build --root .. && python -m needsense_data build --root .. --check`

  If the pass-2 results aren't recorded yet, leave every `spec_ids = []`. The addon still works without them: players stay role-unclear, the advice judges them under each candidate spec, and reputation stays silent for them (R45). Note this in the commit.

- [ ] **Step 2: Write the "Plan 2 in-game checks" checklist**

  Add it to `docs/forever-client-notes.md`. Each line is an action and its expected result, with blank Finding and Evidence fields for the owner. The checks:
  1. The addon loads, listed in AddOns as **NeedSense**, and is not flagged out of date. `/ns` opens the hub.
  2. The Group page lists each member with two-part names. The Inspect column moves from `?` to `ok` within about 30 s of being near them, out of combat.
  3. `/ns test` with a shift-clicked item prints a verdict locally and posts nothing.
  4. In a dungeon group with Group Loot:
     - a BoP drop gets exactly one `[NeedSense]` line in party chat within about 2 s;
     - a BoE drop gets none.
  5. Two NeedSense users in one group: only one posts.
  6. A friend types `!ns <their spec>`. The group sees `… is rolling for <Spec> this run.` and the Group page shows "declared".
  7. Leaving and rejoining a group resets the declarations, and the intro line posts again.
  8. `NeedSenseDB.settings.announce = false` (via `/run NeedSenseDB.settings.announce=false` then `/reload`) silences posting.

- [ ] **Step 3: Update the docs**

  - In design §11, add:
    - **R54:** no Ace3; plain frames and our own bus.
    - **R55:** negative stats are clamped, shield block is intrinsic, and an unreadable `Equip:` line means "has an effect not scored".
  - In the README, add the install steps:
    - junction the repo root into `_forever_\Interface\AddOns\NeedSense`;
    - `/reload`;
    - `/ns`.

- [ ] **Step 4: Run all suites**

  Expected: all green.

- [ ] **Step 5: Commit**

  `git commit -m "docs: Plan 2 in-game checks; spec IDs from probe pass 2"`

- [ ] **Step 6: Owner runs the checklist in game** (deferred to the owner)

  Record the findings in the notes. Any failure becomes a follow-up task before Plan 3.

---

## After this plan

When Tasks 1–14 are done, NeedSense posts its advice in dungeon groups, takes `!ns` declarations, and shows the Group page.

Reputation stays off. **Plan 3** wires it in:
- roll observation from `CHAT_MSG_LOOT` lines keyed by `lootHandle` (client notes #8);
- `Reputation.EvaluateRoll` per Need roll, using the roll-open snapshot;
- storage in `NeedSenseDB.reputation` keyed by GUID;
- private warnings when a flagged player joins;
- the Reputation page.

Plan 3 has these entry criteria:
- the Prot block-value data gap is closed, by data or a fail-safe;
- the owner's in-game checks pass;
- the parked R49/R51 test pins are in;
- the group session is saved and declarations are shared: a `/reload` keeps the group's `!ns` declarations and intro flag, and a NeedSense user who joins later learns the earlier declarations (design §12, "Parked for Plan 3"). Otherwise a lost declaration becomes a false offense.

**Plan 4** covers settings, localization, publishing and the download-page explainer.
