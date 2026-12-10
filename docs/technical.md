# NeedSense: how it decides, how it was tested, what it cannot do

NeedSense is an addon for World of Warcraft: Forever. When a group-loot roll opens (or, under
master loot, when the master looter opens or links the loot), it works out whose gear the item is
the biggest upgrade for and suggests that in group chat. The group still decides: NeedSense never
rolls, passes or hands out loot for anyone.

This document is for players who want to know how far to trust a suggestion, for raid and guild
leaders deciding whether to use it, and for fellow addon developers. It covers version 0.2.0.
Behaviour is described from the code, and the thresholds come from its
settings (`Core/Defaults.lua`). Every number in section 5 comes from the simulator runs named there.

## 1. What it does

When a Need or Greed window opens (under master loot, see [Loot methods](#loot-methods)), NeedSense:

1. reads the item from its tooltip;
2. compares it with what each group member wears, which it learns by inspecting them;
3. works out, for each player who can use the item, how much it would raise the value of their
   gear, as a percentage;
4. suggests the player for whom it is the biggest upgrade, calls it a close call, or says it is no
   clear upgrade for anyone.

For gear, Bind-on-Pickup or Bind-on-Equip, it posts one to three short lines in party, raid or
instance chat, except where section 3 says it stays quiet (a Bind-on-Equip item that is no clear
upgrade for anyone, for one). Every roll, posted or not, shows in its own window. That window has four pages: Group (the
members and the spec NeedSense reads each one as), Loot (this group's rolls, the advice and who
won), "Reputation" (the addon's name for the private record of past Needs, section 4) and About.

NeedSense is a helper for clean, fair distribution. It reads stats; it does not know who has waited
longest, who is gearing a second spec, or what the group agreed, so it suggests and does not decide.

### Loot methods

Under group loot, NeedSense's advice and its record of past Needs start from the roll window
opening, and it follows the roll through the loot history and the roll lines in loot chat. It also
reads, afresh at each event, the group's loot method (`C_PartyInfo.GetLootMethod`), who the master
looter is, and the loot threshold (`GetLootThreshold`). Under master loot nobody rolls:

- **Advice.** When the master looter opens a boss's loot, their own copy of NeedSense posts advice
  for each gear item at or above the threshold. When the master looter links items in group chat,
  one copy in the group posts advice for the first four. The same rules as for a roll decide
  whether a line is posted (section 3); a Bind-on-Equip item gets a line only when someone gains
  from it, and an item is not advised again for 10 minutes or after it has been given out.
- **Awards.** NeedSense sees an award through the game's "receives loot" line in loot chat, for gear
  at or above the threshold. The Loot page lists it under "Other" with the receiver and each
  player's gain. These are not awards: a receive line that a group roll's "won" line announced, the
  same line again within 2 seconds, and your own pickup while your loot window is open (unless you
  are the master looter).
- **The record.** An award that goes clearly against the loot is recorded under the master looter
  (section 4).

The one-line greeting it posts when you join a group, and the hidden hello to other NeedSense
users, go out under any loot method.

In the Forever dungeons where this was checked, five-player groups used group loot with an Uncommon
threshold, so every green and blue drop opened a roll. Raids have not been observed, and master loot
has not been tried in game yet: the maintainer's in-game checklist for master loot checks what the
client returns for the loot method, the threshold and who is in sight.

## 2. How a drop is read

### The item

NeedSense reads the item's tooltip, in the English client only. It cannot value most Use: and
Equip: effects, chance-on-hit effects, set bonuses, and a few stat lines such as "Reduces chance to
be Dodged or Parried". Advice on such an item rests on the stats it can read, and its last line
carries the note "(has an effect not scored)" (before any poor-stat-fit note, and unless the line
had to be shortened). When the answer would be "no clear upgrade", the line reads "no clear upgrade
by its stats (has an effect not scored)", without "greed away" (see section 3).
`/ns test <item link>` shows you alone what NeedSense would say, and which lines it did not score.

### The gear

NeedSense inspects group members one at a time, at least 2 seconds apart, never in combat, and only
within inspect range. Gear older than 10 minutes counts as out of date, and a member who cannot be
inspected is tried again after 10 seconds. A player whose gear it lacks is named as "couldn't
check", never guessed at.

### Value and gain

Each spec has a weight for each stat. An item's value for a spec is the sum of its stats times
their weights, and a stat with a cap counts only up to the cap. The weights come from Pawn Forever
1.4.2 (dated 2026-12-09) and cover 28 specs in 9 classes. Below level 60 a spec uses its leveling
weights; at 60, or when the level is unknown, its level-60 weights.

The gain is:

    gain % = (value of the new item - value of the item it replaces) / value of the item it replaces x 100

| The drop | What it is compared with |
|---|---|
| Ring or trinket | the lower-valued of the two worn; if either is empty, it fills an empty slot |
| Two-handed weapon | main hand and off hand together |
| One-handed weapon | the main hand; for a class that dual wields and is not holding a two-hander, the lower-valued of main hand and off-hand weapon |
| Off-hand weapon, shield or held item | the off hand; it cannot be compared while a two-hander is worn |
| Anything else | the same slot |

An empty slot reads as "fills an empty slot". A worn item worth nothing to the spec, replaced by one
worth something, reads as "<player> over <item> (no useful stats)" in a clear call and "over an item
with no useful stats" in a close call or split. Gains have no ceiling: a weak worn
item can produce figures such as "+1466%", which a review saw in testing. NeedSense does not look at
an item's required level when working out a gain.

### Real upgrades, stat fit and armor

A player is listed only for a real upgrade: a gain of at least 5%, or an empty slot, together with
a stat fit of at least 0.5.

Stat fit is the share of the item's stat budget spent on stats the spec values, meaning stats it
scores at 0.25 or more per budget point. Weapon damage and base armor are left out because they
come with the item type, and stamina counts only for a spec that values it. The fit is read with
the spec's level-60 weights, even when the gain uses leveling weights.

An item in the heaviest armor type a class can wear at its level is first tier for that player.
Lighter armor is second tier, and so is a class-set piece for any other class. Warriors and
paladins wear plate from level 40, hunters and shamans mail from 40. A second-tier entry is dropped
whenever someone has a first-tier real upgrade, so the wearers of an armor type come first.

### Which spec

The Forever client has one spec ID per class, named after the class, and reports every class as a
damage dealer. It cannot tell NeedSense a player's spec. Unless the player has declared one,
NeedSense tries the specs of their assigned group role, or every spec of their class when no role
is set or none of their specs has that role, and uses the one that suits the item best. Such a guess is marked with "?" after the spec
in the line.

A player declares a spec with `!ns <spec>` in group chat (`!ns enh`, for example) and clears it
with `!ns auto`. `!ns` alone gets a whisper with the spec NeedSense has them down as. A NeedSense
user can also set a member's spec with `/ns set <name> <spec>` or on the Group page.

### Builds

Some players gear for a stat their spec normally ignores. When at least 4 of a player's worn items
(blue or better, required level within 10 of theirs) carry the same stat that their spec scores
under 0.25, NeedSense also reads the item "by build", valuing that stat. If the by-spec and by-build
leaders differ, the outcome is a split and both are shown.

### The outcome

| Outcome | When | What the line says |
|---|---|---|
| none | no real upgrade for anyone | "no clear upgrade for anyone — greed away"; "no clear upgrade by its stats" on an item with an effect it cannot score |
| clear | one leader, ahead by more than the margin | the player, the gain and the item it replaces |
| close | the top two both fill an empty slot, or are within the margin | "close call", with up to three players |
| split | the by-spec and by-build leaders differ | "by spec:" and "by build:" |

The margin is 5 points times an agreement multiplier: 1, 1.5 or 2 for high, medium or low
agreement between weight sources. In the shipped data every spec is "medium", so the margin is 7.5
points for everyone: 23% against 15% is a clear call, 22% against 15% a close call.

## 3. What it shows and posts

### Advice lines

Every advice line starts with `[NeedSense]`. A clear call has this shape:

    [NeedSense] [item] — <player> (<Class>-<Spec>) +N% over [worn item]

NeedSense posts only when all of these hold:

- the item is gear (something a player can equip), Bind on Pickup or Bind on Equip;
- for a Bind-on-Equip item, the verdict is not "no clear upgrade";
- the roll is still open;
- the players it could not check (among those who can use the item) are no more than half the
  group;
- the verdict is not "no clear upgrade" while anyone is unchecked;
- for an item with an effect it cannot score, the item has at least one stat it can read (base
  armor and weapon damage count).

A post is at most 3 lines of 255 bytes. A longer one is shortened in steps, from dropping the
poor-stat-fit note and trailing entries to, last of all, cutting the text.

The lines name the suggested players. They can also name players NeedSense could not check, and
players it left out only because of a poor stat fit ("(poor stat fit: ...)"). That last note is the
first thing dropped when a line is too long.

### Who posts

When several group members run NeedSense, one copy posts. That is the group leader's copy if the
leader runs NeedSense, otherwise the copy with the lowest player ID. The others are backups. Each
waits 2 seconds times its rank and posts only if no other NeedSense user's line for that roll was
seen in the last 30 seconds.

The hidden messages between copies (the hello, the goodbye and the shared recap) carry the
sender's player ID in their text, so each copy checks it against the sender name the game gives:
a message counts only when the group roster lists that ID under that name. One member cannot speak
for another's copy, so they cannot make a player who doesn't run NeedSense the poster, silence the
real poster's place in the election, or write rolls into your recap. A hello that arrives before
the roster lists its sender counts once the roster lists that ID under the same name.

Anyone can type a line that starts with `[NeedSense]`, so a line in group chat counts only from a
member whose copy has said hello. A line from anyone else does not hold back advice, mark the
greeting as given, or make its sender a NeedSense user. A hello can be lost, though, so such a line
from a group member makes the copies ask the group for one fresh hello, at most once every 30
seconds: a real copy answers it, and a typist cannot.

### Other lines

- **Greeting.** Once per group session, 3 seconds after joining: "Loot advice on. Rolling for a
  different spec than you're playing? Type !ns <spec> (e.g. !ns enh)". It is not repeated after a
  `/reload`, but it may be after logging out and back in.
- **Spec set.** When a member's spec is set, one line says so, at most once per player in 30
  seconds.
- **`!ns` whisper.** At most one per member in 10 seconds, sent only by the posting copy and never
  with posting off.
- **Recap.** The Post button on the Loot page sends a short `[NeedSense recap]` summary of who won
  what: at most 6 lines, at most once a minute, with no gains and no marks.

### Posting is on by default

The first time NeedSense loads, it prints to you alone: "NeedSense posts loot advice in group chat
(party and raid) under your name. To stop it: right-click the minimap button, or type /ns announce
off." With posting off, only a recap you post yourself is sent. NeedSense then also stops answering
`!ns` and sharing the recap, but still works out each roll for your own window.

### Sharing between copies

NeedSense users in one group share the loot recap through hidden addon messages: the rolls, each
player's choice, the winners and the names. They never share gains, marks or advice. Only copies
with posting on take part.

## 4. The record of past Needs

NeedSense keeps a record of some Need rolls, and under master loot of some awards. It is private
and stays on your PC: nothing in it is posted, whispered or shared with other NeedSense users. The
addon's page for it is labelled "Reputation".

### When a Need is recorded

A Need is recorded only after the roll has settled, and only when one of three rules holds under
every spec: every player who could use the item, the roller included, is tried as each spec of
their class, and the rule must hold in every combination. Declared specs play no part. The code
computes this exactly, and a test checks it against a brute-force listing of every combination.

- **Someone else had a much bigger upgrade** (the code calls it `BIGGER_UPGRADE`). The item was
  less than a 5% upgrade for the roller and at least 15% for someone else, and the gap was wider
  than the close-call margin. A roller in a lighter armor type counts as 0% against a player for
  whom that armor type is their own.
- **No one's upgrade** (`NEED_ON_GREED`). The item was a real upgrade for no one in the group,
  under any spec, the roller included.
- **Two specs in one run** (`TWO_SPECS`). The player Needed items in one run that no single spec
  of their class explains together. This counts once per player per run.

The rules are tried in the order listed, and one roll counts once.

Needs in a lighter armor type, and Needs on items that are an upgrade by the numbers but whose stats
suit no spec of the roller's class, count like the others when someone else had the bigger
upgrade; this is by design. The entry notes which of the two applied ("armor" or "fit").

A Need is never recorded:

- when the item carries an effect NeedSense cannot score;
- when anyone who could use the item was not inspected, or their gear was out of date;
- when the item is a weapon whose damage some spec of the roller's class does not weigh (a caster
  or healer Needing a melee weapon, for example);
- when it is your own Need;
- when tracking is off.

### Master-loot awards

Under master loot nobody rolls, so the record looks at awards instead. An award is tested as a Need
by the receiver would be under the first rule above (someone else had a much bigger upgrade), under
every spec; a receiver who cannot use the item counts as gaining nothing. When the rule holds, the
entry goes under the **master looter**, as a won Need (1 point), marked "master loot"; the receiver
is never recorded. Only the group members your client can see at that moment (`UnitIsVisible`)
count, the receiver and the one who gains more included; a client without that function records no
award. An award the master looter gives to themselves is never recorded, and neither is one whose
master looter NeedSense cannot name.

### Points and the private reminder

A recorded Need on a roll the player won is worth 1 point; one they lost is worth 0.5. Entries fade
after 90 days. When a group member's active points reach 2.0, or you have written a note about
them, NeedSense prints one line in your own chat frame when they are in your group, once per group.
Two won Needs or four lost ones within 90 days reach 2.0.

The record holds at most 500 players and 20 entries per player, dropping the oldest first. A note
is up to 120 bytes and never fades.

Tracking is on by default. At first login a one-time line says what is kept and how to stop it.
`/ns rep` opens the page, `/ns rep off` and `/ns rep on` stop and restart tracking, and
`/ns rep clear` asks before deleting everything. On the page, "Pardon" removes one entry and
"Pardon all" removes a player and their note after asking (the addon's button names). A Need that
the rules above would record shows a mark on the Loot page, your own Needs included and with
tracking off too. The mark is for display only; it is never posted or shared.

## 5. How it was tested

### The simulator

The loot simulator loads the addon's own Lua code unchanged and runs it over generated dungeon
groups and random drops. Nothing in it re-implements one of the addon's rules. The main run (seed 1,
2026-12-06) covered 11 dungeons for levels 50 to 60, with 2,000 runs each. In total it simulated
22,000 runs, 110,000 characters, 261,981 rolls and 232,840 Needs. It used the Pawn Forever 1.4.0
weights; it has not been run again on 1.4.2, which judges weapons and wands differently at level 60.

The dungeons were Alcaz Prison, Dire Maul, Maraudon, Stratholme, Sunken Temple, Uldaman,
Zul'Farrak, Blackmaw Hold, Blackrock Depths, The Shaper's Terrace and Scholomance. Blackrock Spire
is missing from the item data. Every one of the 28 specs was played at least 300 times in every
dungeon. Over the whole run each damage-dealing spec was played 3,300 times, each healing spec
4,400 times and each tank spec about 7,300 times.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/dungeons-dark.png">
  <img src="media/dungeons.png" width="800" alt="Bar chart: group rolls in each of the 11 simulated dungeons, split into items NeedSense could score fully and items with a line it cannot score; that share runs from 51% in Alcaz Prison to 14% in The Shaper's Terrace.">
</picture>

<details><summary>Data for this chart</summary>

| Dungeon | Rolls | On items with an unscored line | Share |
|---|---:|---:|---:|
| Alcaz Prison | 12,507 | 6,424 | 51.4% |
| Scholomance | 19,273 | 8,165 | 42.4% |
| Dire Maul | 34,642 | 12,092 | 34.9% |
| Stratholme | 36,311 | 12,161 | 33.5% |
| Zul'Farrak | 27,790 | 8,619 | 31.0% |
| Uldaman | 21,010 | 5,766 | 27.4% |
| Blackrock Depths | 49,851 | 13,476 | 27.0% |
| Sunken Temple | 12,481 | 3,081 | 24.7% |
| Maraudon | 15,268 | 3,621 | 23.7% |
| Blackmaw Hold | 18,664 | 4,374 | 23.4% |
| The Shaper's Terrace | 14,184 | 1,930 | 13.6% |

</details>

**Gear.** The simulator used 16 real characters, levels 50 to 60, read by hand; no names are
stored. Where a simulated character's level and spec matched one of them, one in five wore that
character's gear: 2,425 of the 110,000. The rest wore generated sets of quest rewards, dungeon
drops and auction-house items, tuned so that their total value matches the real gear (median ratio
0.98 at level 60).

**The simulated players.** Each player sees items through their own stat weights: the addon's
weights with random noise added (spread 0.25). They pressed Need in these ways:

| Kind of Need (simulator label) | What the player did | Needs, seed 1 |
|---|---|---|
| Real upgrade (`fair`) | Needed an empty slot or a 5%-plus upgrade in their own eyes, in their own armor type, with a stat fit of 0.5 or more | 102,233 |
| Lighter armor (`offarmor`) | the same, in a lighter armor type or another class's set piece | 28,631 |
| Poor fit (`poorfit`) | the same, with a stat fit under 0.5 | 45,140 |
| Small upgrade (`marginal`) | a 35% chance on a gain between 0 and 5% | 6,364 |
| Careless (`careless`) | on 8% of drops, a random player who could use the item | 18,677 |
| Off spec (`offspec`) | a 25% chance on an off-spec upgrade, when nobody had Needed | 31,795 |

Real-upgrade and small-upgrade Needs were made only on items whose required level was at most 2
above the player's; careless and off-spec Needs were not held to that (12,365 of them were on items
further above). NeedSense itself does not check required level (section 2).

### Agreement with Pawn

Every usable drop was scored twice on the same gear: with the addon's weights for the player's spec
and with Pawn's own values for that spec. They agree on "a 5% upgrade or not" in 99.13% of 798,620
comparisons. 2,456 were upgrades only for NeedSense, 4,462 only for Pawn, and 7,124 (0.89%) an
upgrade for one and a downgrade for the other. The median difference is 0.00 points; nine in ten
are within 3.1. Warlock Destruction disagrees most, at 4.32%.

The addon's weights are built from Pawn's, so this measures what the addon adds on top: class
floors, hit caps and build detection. Both sides use the addon's reading of the tooltip and
neither applies the stat-fit rule, so lines the addon does not read cannot show up here.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/pawn-by-spec-dark.png">
  <img src="media/pawn-by-spec.png" width="800" alt="Bar chart: for each of the 28 specs, the share of drops where NeedSense and Pawn disagree on whether the item is a 5% upgrade. Warlock Destruction is highest at 4.3%; across all specs it is 0.87%; nine specs never disagree.">
</picture>

<details><summary>Data for this chart</summary>

| Spec | Comparisons | NeedSense only | Pawn only | Disagree |
|---|---:|---:|---:|---:|
| Warlock Destruction | 14,690 | 207 | 428 | 4.32% |
| Druid Feral (bear) | 46,226 | 470 | 1,144 | 3.49% |
| Hunter Marksmanship | 27,795 | 323 | 640 | 3.46% |
| Hunter Beast Mastery | 28,116 | 351 | 571 | 3.28% |
| Shaman Enhancement | 28,222 | 250 | 369 | 2.19% |
| Warlock Demonology | 14,596 | 80 | 182 | 1.80% |
| Druid Balance | 21,004 | 142 | 179 | 1.53% |
| Paladin Protection | 71,605 | 309 | 556 | 1.21% |
| Paladin Retribution | 31,353 | 123 | 150 | 0.87% |
| Shaman Elemental | 27,052 | 54 | 57 | 0.41% |
| Mage Fire | 14,516 | 26 | 29 | 0.38% |
| Warlock Affliction | 14,743 | 19 | 17 | 0.24% |
| Priest Shadow | 14,714 | 13 | 20 | 0.22% |
| Mage Frost | 14,465 | 5 | 18 | 0.16% |
| Warrior Fury | 36,224 | 29 | 28 | 0.16% |
| Warrior Arms | 36,516 | 19 | 35 | 0.15% |
| Mage Arcane | 14,606 | 6 | 13 | 0.13% |
| Shaman Restoration | 36,544 | 23 | 23 | 0.13% |
| Warrior Protection | 80,899 | 7 | 3 | 0.01% |
| Paladin Holy | 42,535 | 0 | 0 | 0.00% |
| Druid Feral (cat) | 20,908 | 0 | 0 | 0.00% |
| Druid Restoration | 27,886 | 0 | 0 | 0.00% |
| Rogue Subtlety | 21,733 | 0 | 0 | 0.00% |
| Priest Discipline | 19,808 | 0 | 0 | 0.00% |
| Rogue Combat | 22,006 | 0 | 0 | 0.00% |
| Hunter Survival | 28,533 | 0 | 0 | 0.00% |
| Priest Holy | 19,555 | 0 | 0 | 0.00% |
| Rogue Assassination | 21,770 | 0 | 0 | 0.00% |

</details>

### Lines it cannot score

Of the 765 different items that dropped, 238 carried at least one line NeedSense does not score: 528
lines, 216 of them different. Across the simulator's whole item file of 3,812 items there are 861
different unscored lines, appearing 5,991 times; 5,216 of those are set bonuses.

70,847 Needs, 30% of all Needs, were on items with such a line. A third of those (23,491) were on
trinkets. The record of past Needs never counts a Need on such an item. By dungeon, the share of
rolls on these items ranged from 14% (The Shaper's Terrace) to 51% (Alcaz Prison).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/unscored-kinds-dark.png">
  <img src="media/unscored-kinds.png" width="800" alt="Two bar charts of the tooltip lines NeedSense cannot score, by kind. Different lines: set bonuses 366, Equip effects 244, chance on hit 128, Use effects 123. Times they appear in the item data: set bonuses 5,216, Equip effects 511, chance on hit 135, Use effects 129.">
</picture>

<details><summary>Data for this chart</summary>

| Kind | Different lines | Times they appear |
|---|---:|---:|
| Set bonuses | 366 | 5,216 |
| Equip: effects | 244 | 511 |
| Chance on hit | 128 | 135 |
| Use: effects | 123 | 129 |

</details>

### The record under every spec, two seeds

The record's every-spec rules were run with two seeds, 1 and 2, on 2026-12-07. Both runs also
listed every spec assignment by brute force (up to 768 per Need, 44.5 million in seed 1) and found
no difference from the addon's exact method. The marks' self-check (698,520 checks in seed 1,
696,828 in seed 2) found no mismatch.

| Kind of Need | Seed 1: Needs | Recorded | Share | Seed 2: Needs | Recorded | Share |
|---|---|---|---|---|---|---|
| Real upgrade | 102,233 | 554 | 0.54% | 102,000 | 564 | 0.55% |
| Lighter armor | 28,631 | 3,392 | 11.85% | 28,190 | 3,324 | 11.79% |
| Poor fit | 45,140 | 5,603 | 12.41% | 44,889 | 5,430 | 12.10% |
| Small upgrade | 6,364 | 850 | 13.36% | 6,381 | 778 | 12.19% |
| Careless | 18,677 | 3,301 | 17.67% | 18,485 | 3,292 | 17.81% |
| Off spec | 31,795 | 488 | 1.53% | 32,331 | 495 | 1.53% |
| All | 232,840 | 14,188 | 6.09% | 232,276 | 13,883 | 5.98% |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/recorded-by-kind-dark.png">
  <img src="media/recorded-by-kind.png" width="800" alt="Grouped bar chart of the table above: the share of each kind of simulated Need that the private record notes, for seeds 1 and 2. Real upgrades 0.54% and 0.55%, off spec 1.53%, lighter armor about 11.8%, poor fit about 12.3%, small upgrades about 12.8%, careless about 17.7%, all Needs about 6%.">
</picture>

How often would a player reach the private reminder at 2.0 points? The chance below is for a
player who always Needs in one way, when one NeedSense user sees that many of their Needs and none
has faded.

| Habit, Needs seen by one user | Seed 1 | Seed 2 |
|---|---|---|
| Real upgrades, 40 Needs | 0.77% | 0.86% |
| Poor fit, 20 Needs | 55.81% | 54.78% |
| Lighter armor, 20 Needs | 44.27% | 44.13% |
| Careless, 10 Needs | 41.87% | 42.08% |
| Careless, 20 Needs | 81.06% | 81.30% |

So a player who Needs only on real upgrades rarely reaches the reminder. One who Needs lighter
armor or poorly fitting items often does, by design. Points are kept per user: each
NeedSense user has their own record, and these chances are for what one user sees.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/reminder-by-habit-dark.png">
  <img src="media/reminder-by-habit.png" width="800" alt="Grouped bar chart of the table above: the chance that a player with one Need habit reaches the private reminder at 2.0 points, as seen by one NeedSense user, for seeds 1 and 2. Real upgrades over 40 Needs: under 1%. Poor fit over 20 Needs: about 55%. Lighter armor over 20 Needs: about 44%. Careless over 10 Needs: about 42%; over 20 Needs: about 81%.">
</picture>

### Limits of the testing

- A simulated player's own weights are the addon's plus noise, so a wrong weight is wrong on both
  sides and the Pawn comparison cannot reveal it. Nothing checks the weights against the game.
- How often real players Need carelessly (8% of drops) or on small upgrades (35%) is assumed, not
  measured. The simulation shows how the rules behave on modelled play, not how real groups roll.
- Items and drop tables came from a public item database; Blackrock Spire is missing.
- Only five-player dungeons for levels 50 to 60 were simulated.
- Simulated upgrades are large: of 798,668 gains, only 4.3% fell between 5% and 15%. If real
  upgrades are mostly small, the 5% and 15% lines matter more than they did here.
- A table order was fixed in the simulator so that a seed repeats; an independent check found this
  changes no verdict.

## 6. Test suites

The addon has three test suites. They need only LuaJIT (or Lua 5.1), and all of them passed on
2026-12-09:

| Suite | What it covers | Tests |
|---|---|---|
| core | the decision engine on hand-written fixtures | 488 |
| game | the game and window code on a fake WoW API | 820 |
| realdata | the decision engine on the shipped weights | 35 |

A GitHub workflow runs all three on every branch push and pull request, and the release workflow
runs them again before it builds a release. The in-game side is less covered.
`docs/forever-client-notes.md` lists 44 numbered in-game checks; 20 have a written finding and 24
are still blank. The maintainer's in-game checklists (minimap, loot recap and record) each say that
none of their steps has been run in game yet.

## 7. Reporting a problem

Each roll on the Loot page has a Report link, and the window's Report a problem link (top right,
beside the X) or `/ns report` opens the same box for any other problem. You type a few words, press
Make link and paste the link into a browser, where it opens a filled-in issue form at
`https://github.com/Darth-Pie/NeedSense` (a GitHub account is needed). Nothing is sent from the
game: the addon only builds the link, and you choose whether to open and submit it.

The link carries no player names: players appear as "Player 1", "Player 2" and so on. Its data line
holds the versions in use, the item as NeedSense read it and how many of its lines it could not read, a run
token of 8 characters, and for each player their class, level, spec, gains, choice, roll, result
and gear as item codes. A check value at the end detects accidental edits. It is not a signature;
anyone can compute it.

A roll's link is trimmed to at most 7,500 characters, keeping the winner and the top 10 players,
and the reason to 200 characters. Each character can make at most 20 links a day. The count stays on your
PC and is never part of a link. After you leave a group, the Loot page keeps a nameless copy of the
run, so a roll can still be reported: the newest 5 runs, each for 7 days.

The maintainer reads reports with a private triage tool. It replays each data line through the
addon's own code to see whether the numbers match, and ranks reports so the serious ones are read
first. It never closes, labels, hides or answers an issue. Every signal it ranks on can be forged:
the format and the check value are public, anyone can run the addon's code on an invented group,
the reason and run token are free text, and one person can hold several accounts. Only distinct
GitHub accounts cost anything to fake.

## 8. Privacy

NeedSense saves one table, `NeedSenseDB`, in your account's saved variables. It holds your
settings, the minimap button's position, whether the first-login notices were shown, the loot recap
of your current group, the nameless past runs, today's count of report links, and the record of
past Needs.

What leaves your PC:

- the chat lines in section 3, if posting is on;
- hidden addon messages between NeedSense users in your group: the hello that decides who posts,
  and the shared recap (rolls, choices, winners, names);
- a report link, only if you open it yourself.

The record of past Needs never leaves your PC, and neither do the reminders: they are printed only
in your own chat frame. The recap, with the other players' names in it, is deleted when you leave
the group or press Clear. Past runs keep no names.

## 9. Known limits and open questions

- **English client only.** Other languages are untested.
- **The spec is often a guess.** Advice for hybrids, tanks and healers can be wrong until a player
  declares a spec with `!ns <spec>`.
- **Unscored effects.** In the simulation, 30% of Needs were on items with such an effect.
- **Healers and the combined healing-and-damage line.** "Increases healing done by up to N and
  damage done by up to M" is read as M spell damage plus N - M healing. At level 60, four healer
  specs weigh spell damage at 0.3 of healing (Holy paladins 0.77), although a comment in the
  tooltip reader assumes healers weigh the two the same. For healers this line is valued below its
  healing figure.
- **Required level is not checked,** so an item a player cannot equip yet can be listed.
- **No ceiling on gains** over very weak worn items.
- **Players are named in public** advice lines, including players NeedSense could not check or left
  out for poor stat fit.
- **A member can still misbehave under their own name.** A modified copy that says hello and then
  stays silent can be elected (as leader, or with the lowest player ID). The backups cover roll
  advice, but not the greeting, the spec lines or `!ns` replies. And a member whose copy has said
  hello can post a line that starts with `[NeedSense]` and holds an item link: every copy takes
  that item as advised and stays quiet about it for 30 seconds.
- **Large groups of NeedSense users.** With 16 or more copies in one group, a backup's wait (2
  seconds times its rank) reaches the 30-second window, so a verdict can be posted again about 30
  seconds later.
- **Master loot and raids.** Master loot has not been tried in game, and raid loot has not been
  observed. Under master loot an award is seen only through the receive line, which may reach only
  the members near the corpse; items below the threshold are not listed; and a member's own pickup
  that the game reports like an award (a lockbox opened from their bags, if it is reported to the
  group) would be taken for one.
- **The record assumes stable player IDs.** It keys players by their game ID for up to 90 days.
  That ID was stable within a session; whether it survives logging out has not been checked.
- **In-game testing is thin** (section 6).

Open questions: how real players' Need habits compare with the simulated ones, which loot method
Forever raids use, and whether player IDs survive a logout.

## 10. For developers

The decision engine is `Core/`, which the core suite loads with the data and no WoW API at all.
The game side is `Game/` (events, inspection, chat, saved data) and `UI/` (the window); the stat
weights are generated into `Data/`. `NeedSense.toc` is the single source of load order, and the
test runner reads it. Most thresholds and timers, such as the 5% and 15% lines, the margin and the
inspect gaps, are in one table, `Core/Defaults.lua`.

Run the suites from the repository root:

    luajit tests/run.lua            # core
    luajit tests/run.lua game
    luajit tests/run.lua realdata

A class name or `-p <pattern>` after the mode runs part of a suite.

The release zip is built by the BigWigs packager from `.pkgmeta`. It holds the TOC, the Lua files
it lists, `Media/`, `LICENSE`, `THIRD-PARTY-NOTICES.txt` and `CHANGELOG.md`, and leaves out `docs/`,
`statdata/`, `tests/`, `tools/`, the README and `RELEASING.md`. A test checks the list against the
checkout, and the release workflow checks the built zip's contents before it uploads anything.

Optional maintainer tooling in `tools/` (Python) rebuilds `Data/` from `statdata/` and pulls new
Pawn Forever weights; `tools/` also holds two Node scripts that redraw the addon's pictures. A weekly workflow reports when upstream changes. None of it is needed to play,
install, test or change the addon's Lua, and none of it is in the zip. The loot simulator and the
triage tool are the maintainer's local tools and are not part of the addon.
