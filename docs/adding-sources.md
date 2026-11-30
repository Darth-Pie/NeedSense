# Adding Icy Veins and Wowhead sources by hand

NeedSense's stat weights are an average of several published stat-priority guides. Three sites are already in: Warcraft Tavern, Method and RankedBoost. This page explains how to add Icy Veins and Wowhead yourself, from a normal web browser.

## Why these two are not automated

- **Icy Veins** blocks automated readers. Every attempt to fetch its pages returned "403 Forbidden", and we don't try to get around a block.
- **Wowhead** only draws its guide text in a real browser. A plain fetch gets the page title and date but not the stat list.

So a person has to read the page and type the order in. It takes a couple of minutes per spec.

## Where to look

Every link below is a guess at the address from the site's usual pattern, except where marked. If one 404s, search the site for that spec's "stat priority" page for Forever and use the real address.

- Verified means the page loaded and had the right title. All Icy Veins links are unverified because the site refused our reader.
- Wowhead guides come in `dps`, `tank` or `healer` flavours; the spec's role is already in the link.

| Spec | Icy Veins (Forever) | Wowhead (Forever) |
|---|---|---|
| WARRIOR_ARMS | <https://www.icy-veins.com/wow-forever/arms-warrior-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warrior/arms/stat-priority-pve-dps> (verified) |
| WARRIOR_FURY | <https://www.icy-veins.com/wow-forever/fury-warrior-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warrior/fury/stat-priority-pve-dps> (unverified) |
| WARRIOR_PROTECTION | <https://www.icy-veins.com/wow-forever/protection-warrior-tank-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warrior/protection/stat-priority-pve-tank> (unverified) |
| PALADIN_HOLY | <https://www.icy-veins.com/wow-forever/holy-paladin-healer-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/paladin/holy/stat-priority-pve-healer> (unverified) |
| PALADIN_PROTECTION | <https://www.icy-veins.com/wow-forever/protection-paladin-tank-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/paladin/protection/stat-priority-pve-tank> (unverified) |
| PALADIN_RETRIBUTION | <https://www.icy-veins.com/wow-forever/retribution-paladin-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/paladin/retribution/stat-priority-pve-dps> (verified) |
| HUNTER_BEAST_MASTERY | <https://www.icy-veins.com/wow-forever/beast-mastery-hunter-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/hunter/beast-mastery/stat-priority-pve-dps> (unverified) |
| HUNTER_MARKSMANSHIP | <https://www.icy-veins.com/wow-forever/marksmanship-hunter-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/hunter/marksmanship/stat-priority-pve-dps> (unverified) |
| HUNTER_SURVIVAL | <https://www.icy-veins.com/wow-forever/survival-hunter-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/hunter/survival/stat-priority-pve-dps> (unverified) |
| ROGUE_ASSASSINATION | <https://www.icy-veins.com/wow-forever/assassination-rogue-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/rogue/assassination/stat-priority-pve-dps> (unverified) |
| ROGUE_COMBAT | <https://www.icy-veins.com/wow-forever/combat-rogue-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/rogue/combat/stat-priority-pve-dps> (unverified) |
| ROGUE_SUBTLETY | <https://www.icy-veins.com/wow-forever/subtlety-rogue-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/rogue/subtlety/stat-priority-pve-dps> (unverified) |
| PRIEST_DISCIPLINE | <https://www.icy-veins.com/wow-forever/discipline-priest-healer-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/priest/discipline/stat-priority-pve-healer> (unverified) |
| PRIEST_HOLY | <https://www.icy-veins.com/wow-forever/holy-priest-healer-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/priest/holy/stat-priority-pve-healer> (unverified) |
| PRIEST_SHADOW | <https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/priest/shadow/stat-priority-pve-dps> (unverified) |
| SHAMAN_ELEMENTAL | <https://www.icy-veins.com/wow-forever/elemental-shaman-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/shaman/elemental/stat-priority-pve-dps> (unverified) |
| SHAMAN_ENHANCEMENT | <https://www.icy-veins.com/wow-forever/enhancement-shaman-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/shaman/enhancement/stat-priority-pve-dps> (unverified) |
| SHAMAN_RESTORATION | <https://www.icy-veins.com/wow-forever/restoration-shaman-healer-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/shaman/restoration/stat-priority-pve-healer> (unverified) |
| MAGE_ARCANE | <https://www.icy-veins.com/wow-forever/arcane-mage-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/mage/arcane/stat-priority-pve-dps> (verified) |
| MAGE_FIRE | <https://www.icy-veins.com/wow-forever/fire-mage-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/mage/fire/stat-priority-pve-dps> (unverified) |
| MAGE_FROST | <https://www.icy-veins.com/wow-forever/frost-mage-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/mage/frost/stat-priority-pve-dps> (unverified) |
| WARLOCK_AFFLICTION | <https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warlock/affliction/stat-priority-pve-dps> (unverified) |
| WARLOCK_DEMONOLOGY | <https://www.icy-veins.com/wow-forever/demonology-warlock-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warlock/demonology/stat-priority-pve-dps> (unverified) |
| WARLOCK_DESTRUCTION | <https://www.icy-veins.com/wow-forever/destruction-warlock-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/warlock/destruction/stat-priority-pve-dps> (unverified) |
| DRUID_BALANCE | <https://www.icy-veins.com/wow-forever/balance-druid-ranged-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/druid/balance/stat-priority-pve-dps> (unverified) |
| DRUID_FERAL_TANK | <https://www.icy-veins.com/wow-forever/feral-druid-tank-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-tank> (unverified) |
| DRUID_FERAL_DPS | <https://www.icy-veins.com/wow-forever/feral-druid-melee-dps-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/druid/feral/stat-priority-pve-dps> (unverified) |
| DRUID_RESTORATION | <https://www.icy-veins.com/wow-forever/restoration-druid-healer-pve-stat-priority> (unverified) | <https://www.wowhead.com/forever/guide/classes/druid/restoration/stat-priority-pve-healer> (unverified) |

Icy Veins and Wowhead also have Classic Era pages. Only use those as a stand-in (`standin = true`) if a spec has fewer than two Forever sources. That should not come up now.

## The template

Open `statdata/sources/<SPEC_ID>.toml` (for example `WARRIOR_ARMS.toml`) and paste a new block at the bottom. Leave a blank line between blocks.

```toml
[[source]]
name = "Icy Veins"
url = "https://www.icy-veins.com/wow-forever/arms-warrior-melee-dps-pve-stat-priority"
read_on = "2026-12-01"
kind = "rank"
order = [["HIT"], ["STR", "AP"], ["CRIT"], ["AGI"]]
caps = { HIT = 8 }
standin = false
note = "Page line: 'Hit > Strength = Attack Power > Crit > Agility'. Hit cap 8% as stated."
```

- `name`: the site name, spelled the same way each time (`Icy Veins` or `Wowhead`).
- `url`: the exact page you read.
- `read_on`: today's date, `YYYY-MM-DD`.
- `order`: best stat first. Each inner list is one step of the ladder.
- `caps`: stats the page says to get "to the cap", with the number it gives. Leave `{}` if none.
- `standin`: `false` for Forever pages, `true` for Classic Era stand-ins.
- `note`: what the page actually said, plus anything you had to decide.

Stat names must come from `statdata/stats.toml` (for example `STR`, `AGI`, `STA`, `INT`, `SPI`, `AP`, `SPELL_DAMAGE`, `HEALING`, `HIT`, `SPELL_HIT`, `CRIT`, `SPELL_CRIT`, `HASTE`, `MP5`, `ARMOR`, `ARMOR_BONUS`, `DEFENSE`). If the build says a name is unknown, look there.

## Transcription rules

1. **Copy the order as published.** Don't tidy it, and don't reorder it to match your own opinion.
2. **Ties go in one inner list.** "Strength = Attack Power" or ">=" becomes `["STR", "AP"]`.
3. **No stated order means one tie (R24).** If the page lists stats without ranking them ("these matter: ..."), put them all in a single inner list, as one tie tier.
4. **Caps are in percent.** Forever shows hit, crit, dodge, parry, block and haste as percentages, so write `HIT = 8`, not a rating. Defense is the exception: it is a skill number (for example `DEFENSE = 440`).
5. **Armor (R35).** When a guide says "Armor", write both `"ARMOR"` and `"ARMOR_BONUS"` in the same inner list, at that position: `["ARMOR", "ARMOR_BONUS"]`.
6. **Healer spell power (R36).** For Paladin Holy, Priest Holy and Discipline, Shaman Restoration and Druid Restoration, "Spell Power", "Healing Power", "Healing" or "+Healing" becomes `"SPELL_DAMAGE"` and `"HEALING"` in the same inner list at that position. If the guide already lists both separately, leave them as published.
7. **Caster hit and crit (R37).** For all Mage and Warlock specs, Priest Shadow, Holy and Discipline, Shaman Elemental and Restoration, Druid Balance and Restoration and Paladin Holy, "Hit" is `SPELL_HIT` and "Crit" is `SPELL_CRIT`. Hit caps go on `SPELL_HIT` too. Melee and ranged specs keep `HIT` and `CRIT`. Enhancement, Retribution and Feral are melee. If the page says "spell hit" or "spell crit" outright, that is already the right stat.
8. **Wordings the transcribers have met so far** (keep them the same, and say so in `note`):
   - Hunter guides' "Attack Power" is ranged attack power: `RAP`.
   - "Spell Piercing", "Spell Pierce" or "Spell Penetration": `SPELL_PENETRATION`.
   - "Weapon Damage": `WEAPON_DPS`.
   - "Avoidance" (tank guides; the pages don't define it): `DODGE` and `PARRY` in the same inner list, and say in `note` that the page does not define it. Don't add `BLOCK`.
   - Caster DPS guides' (Mage, Warlock, Shadow, Elemental, Balance) "Spell Power": `SPELL_DAMAGE`. Healers follow rule 6 instead.
9. **Unknown stats are left out and noted.** If a guide names something Forever doesn't have (Expertise is one) or something not in `stats.toml`, leave it out of `order` and `caps`, and say so in `note`.
10. **Note anything ambiguous.** If you made a judgement call, write what the page said and what you chose. Mention the rule you applied, for example "R37: Hit -> SPELL_HIT".

Two more small things: a stat can appear only once per source, so if a page repeats a stat, keep its first position and note it. And don't invent numbers; leave `caps` empty if the page gives none.

## After editing

Run these from the repository root:

```
cd tools
python -m needsense_data build --root ..
python -m needsense_data check-sources --root .. --update
cd ..
lua5.1 tests/run.lua
lua5.1 tests/run.lua probe
lua5.1 tests/run.lua realdata
cd tools && python -m pytest -q
```

- `build` checks your TOML and regenerates `Data/Stats.lua`, `Data/Classes.lua` and `Data/Specs.lua`. It prints a table of how well each spec's sources agree. It fails with a clear message if a stat name or tier is wrong.
- `lua5.1 tests/run.lua realdata` judges the owner's examples with the new numbers. If one of them changes outcome, stop and look: the new source may be right, but a changed verdict on a named example needs the owner's eye, not an edited test.
- `check-sources --update` fetches the pages it is allowed to read and records their fingerprints in `statdata/source-hashes.json`. Icy Veins and Wowhead pages will report errors or not change; that's expected and fine.
- Run `python -m needsense_data build --root .. --check` last. It must exit 0, because it's what CI runs. It compares the `Data/` files in your folder with what `statdata/` produces now, and does not look at commits:
  - "Data/ is stale; run build" (exit 1): `Data/` doesn't match `statdata/`. You changed a TOML file after the last `build`, or `Data/` was edited by hand (never do that). Run `build` again.
  - "error: ..." (exit 2): a TOML file is wrong. The message names the file and the field.
  - On Windows, a checkout from before `.gitattributes` (LF line endings for every file) can hold `Data/` files with CRLF line endings, which `--check` also calls stale. Delete `Data/*.lua` and run `git checkout -- Data` to get them back with LF.

Commit the source file(s), the `Data/` files and `statdata/source-hashes.json` together.

## What a new source does

Nothing special. Each source averages in with equal weight, the same as every other source for that spec. Two sources that disagree lower the spec's "agreement" rating, which only makes NeedSense more cautious about close calls. That is intended; don't edit numbers to hide a disagreement.
