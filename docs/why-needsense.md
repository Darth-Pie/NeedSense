# NeedSense: what it is, and why a group leader might want it

NeedSense is a free addon for World of Warcraft: Forever that helps a group share its loot cleanly
and fairly. When a piece of gear comes up for a group roll, it compares the item with what
every player is wearing, using Pawn Forever's stat weights, and posts one neutral line in group
chat saying who it is the biggest upgrade for. If two players are close, it says so. It never rolls
for anyone, and the group still decides.

> **A work in progress.** NeedSense is new. Expect rough edges for weeks or months while real groups
> use it, and please tell us when it gets something wrong: every roll on its Loot page has a
> **Report** link, and **Report a problem** at the top of its window (or `/ns report`) covers
> everything else (see [Reporting a problem](#reporting-a-problem)).

## The problem it helps with

Most loot friction is not about bad intent. It comes from not knowing:

- Several players could use the item, and nobody knows who gains the most from it. The roll window
  shows the item, not everyone's gear.
- A hybrid rolls for an off-spec, or someone Needs on armor their class wears but would never use,
  because the stats look good on the tooltip.
- The group stops to ask "who needs this?", and the answer depends on who speaks first.
- After the run, nobody remembers who took what, with which roll, or how much it helped them.

A raid or guild leader ends up settling these by hand, again and again, often with players they
have never grouped with. NeedSense puts one plain, shared number on the table at the moment the
roll opens, so the group can decide quickly and on the same facts.

## What the group sees

When gear comes up for a group roll, Bind-on-Pickup or Bind-on-Equip, NeedSense posts one to three
short lines in party, raid or instance chat, under the name of the player running it (the last
kind below, "no clear upgrade", is never posted for a Bind-on-Equip item):

    [NeedSense] <item> — <name> (Paladin-Holy) +14% over <their current item>
    [NeedSense] <item> — close call: 1. <name> (Druid-Cat) +9%
    [NeedSense] 2. <name> (Rogue-Combat) +8%
    [NeedSense] <item>: no clear upgrade for anyone — greed away

- **The biggest upgrade, with the number.** The percentage is how much better the item is than what
  that player wears in that slot, scored with their spec's stat weights.
- **"Close call" when it is close.** When the top two are too near to call, it says so and leaves it
  to the group instead of picking one.
- **Nothing, when it doesn't know.** If it could not inspect more than half the group, it stays
  quiet rather than guess. When an item has an effect it cannot score (many Use and Equip effects,
  set bonuses), it suggests from the stats it can read and says "(has an effect not scored)"; when
  the stats make it no upgrade, it says "no clear upgrade by its stats" and leaves out "greed
  away". A spec it had to guess is shown with a `?`.

Only one player in the group needs the addon. Anyone, with or without it, can type `!ns holy` (or
their spec) in group chat to be counted for the spec they are rolling for, and `!ns` to be
whispered what NeedSense has them down as. When several players run it, one copy posts and the
others stay quiet.

## Why a raid or guild leader would want it

**One neutral reference point.** The line is the same for everyone and comes from the gear, not
from a person. It takes the "who needs this?" question out of the leader's hands and turns a
possible argument into a quick look at a number.

**It respects the group's call.** NeedSense suggests; it does not decide, roll or hand out loot.
Close calls are labelled as close calls. A group with its own rules (main spec before off-spec,
priority for a tank, anything else) keeps them; NeedSense simply shows who gains the most.

**A loot recap of every run.** NeedSense keeps a private record of each group roll in the run, boss
by boss: what it suggested, who won, with which choice and roll, and how much each player gained.
One click posts a short summary to the group, or copies plain text you can paste into your guild's
own notes. It is the after-run answer to "who got what?", without anyone keeping a spreadsheet.

**A private memory for leaders who group with many players.** NeedSense can quietly note Need
rolls that went clearly against the loot: the item was a much bigger upgrade for someone else, it
was no upgrade for anyone, or one player Needed for two different specs in one run. It gives every
player the benefit of the doubt (a roll is noted only if it holds whichever spec of their class
they play), keeps notes for 90 days, and shows only you a single line when one of those players
joins your group again. Under master loot it notes, the same way, an award that went clearly
against the loot, under the master looter's name. Nothing from it is ever posted, whispered or
shared. You can add your own notes, remove any entry, or turn it off. In the addon this is the page
labelled "Reputation".

**Nothing to set up.** Install it and play. The stat weights for every class and spec are built in
(from Pawn Forever), there is nothing else to install, and the defaults suit most groups. If you
lead the run, you can tell the group once that NeedSense is posting and that `!ns <spec>` gets them
counted correctly.

**Open about how it works.** NeedSense is open source (MIT). How it decides, how it was tested
(including a loot simulator that runs its own code over thousands of generated dungeon runs) and
what it cannot do are written up in the [technical document](technical.md). Two results from
22,000 simulated dungeon runs: its stat weights agreed with Pawn's own on whether an item is an
upgrade of 5% or more in 99.13% of 798,620 comparisons, and a player who Needed only on real
upgrades reached the private reminder in under 1% of cases after 40 Needs.

## What it never does

- It never rolls, Needs or Passes for anyone, and never hands out loot.
- It never tells anyone what they must do; it says who gains the most.
- It never whispers anyone, except in answer to their own `!ns`.
- It never posts, whispers or shares anything from its private record of Need rolls.
- It never sends anything outside the game. The only things that leave your PC are its chat lines
  and the hidden messages it exchanges with other NeedSense users in your group (the loot recap).

## Raids and master loot

NeedSense has been checked in five-player dungeons with group loot; raid loot has not been
observed yet. Under master loot nobody rolls, so NeedSense posts its advice when the master looter
opens a boss's loot (if they run NeedSense) or links an item in group chat, and the Loot page lists
each item given out, with who received it and how much each player gained. If an award goes
clearly against the loot, the private record notes it under the master looter, never under the
player who received it. Master-loot support is new and has not been tried in game yet.

## Getting started

1. Install NeedSense and log in. A one-time notice in your own chat says that it posts in group
   chat and how to turn that off.
2. Join a group. NeedSense posts one line saying that loot advice is on and how to declare a spec.
3. Play. Suggestions appear as gear comes up for rolls. `/ns loot` opens the recap.

Useful commands: `/ns` opens the window, `/ns announce off` stops posting in group chat (the recap
still works for you), `/ns set <name> <spec>` sets a group member's spec, `/ns test <item>` shows
you alone how an item would come out, and `/ns help` lists the rest. The full guide is the
[README](../README.md).

## Questions

**Does everyone need to install it?** No. One player in the group is enough. Others can type
`!ns <spec>` to be counted for the right spec.

**Will it fill the chat?** No. At most three lines per roll on gear (none for a Bind-on-Equip item
nobody gains from), one line when you join a
group, one line when someone's spec is set, and a recap only when you press **Post**. Posting can
be turned off entirely.

**It has someone's spec wrong.** On this client NeedSense cannot read a player's spec, so for a
player who has not declared one it shows a guess with a `?`. The player types `!ns <spec>` (for example `!ns prot`) and it uses that.

**The suggestion looks wrong.** Please report it: on the Loot page, click **Report** on that roll,
add a few words, and open the link it makes. It carries the numbers needed to check the roll and no
player names.

**Is it a loot council or DKP tool?** No. It shows who gains the most from each drop. How the group
uses that is up to the group.

**Does it keep tabs on people?** Only privately, on your own PC, and only for Need rolls (and
master-loot awards) that went clearly against the loot under every spec of the player's class. It
is on by default; `/ns rep off` turns it off and `/ns rep clear` deletes it. Nothing from it is
ever shared.

**Does it cost anything, or need other software?** No. It is free, and needs only the game.

<!-- owner: add a truthful one-line answer to "Was AI used to make NeedSense?" here before publishing -->

## Reporting a problem

NeedSense will get things wrong while it is young, and reports are how it improves.

- **A roll that looks graded wrong:** on the Loot page, click **Report** beside the roll, type a few
  words, press **Make link**, copy it (Ctrl+C) and paste it into your browser. It opens a GitHub
  issue form already filled in with a short summary and the data needed to check the roll. Your five
  newest past runs stay on the Loot page for 7 days, so you can report after you leave the group.
- **Anything else:** click **Report a problem** at the top right of the NeedSense window (or type
  `/ns report`), or open the issues page: `https://github.com/Darth-Pie/NeedSense/issues`.

Opening the form needs a free GitHub account. The link carries no player names ("Player 1",
"Player 2" and so on), and nothing is sent from the game: you choose whether to open the link and
submit it, and you can edit any field first.
