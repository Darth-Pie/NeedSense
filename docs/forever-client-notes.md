# Forever client notes (Phase 0)

Findings from the live Forever client, one section per design section 8 row. Every field below is pending the owner's in-game session; Plan 2 must not start until these are filled in.

**Go/no-go.** The owner has seen group-roll windows for BoP drops in Forever. If #3 shows group rolls are *not* the normal dungeon loot method, stop and tell the owner before Plan 2 (rethink scope before Phase 1).

## How to run the probe

1. Link the probe into the client's AddOns folder (Windows, run in cmd):

   ```
   mklink /J "<Forever>\Interface\AddOns\NeedSenseProbe" "<repo>\probe\NeedSenseProbe"
   ```

2. In game, run `/dump GetBuildInfo()` and record all four return values under #1. Put the 4th (interface number) in `probe/NeedSenseProbe/NeedSenseProbe.toc` (`## Interface:`; the committed `120100` is a placeholder). Then `/reload`.
3. Checklist:
   1. `/nsprobe api`.
   2. Group up and run a dungeon with `/nsprobe autopost on`. Roll on at least one BoP item.
   3. `/nsprobe inspect` on a level-40+ player, once in range and once out of range.
   4. `/nsprobe item <link>` on items carrying spell damage and weapon DPS.
   5. `/nsprobe stats` before and after equipping a known Agility item and a known Intellect item.
   6. `/nsprobe guid` on two players.
   7. `/reload` to flush the saved variables.
4. Output lands in `WTF\Account\<acct>\SavedVariables\NeedSenseProbe.lua` as `NeedSenseProbeDB.log`. Entry kinds: `event`, `api_result`, `register_failed` (an event name this client rejected), `probe_error`, `info`, `post`, `note`.

## #1

**Question.** Interface number for the TOC; AddOns folder path; whether Ace3 loads

**Fallback if it fails.** Pin a specific Ace3 version or patch it

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #2

**Question.** Event/API when a group-roll window opens, and whether the item's bind type (BoP) is readable

**Fallback if it fails.** Read bind type from the item tooltip

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #3

**Question.** Loot methods actually used in Forever dungeons and raids (group loot? master loot? personal?)

**Fallback if it fails.** If raids use master loot, the advisor works in 5-mans only in v1

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #4

**Question.** Inspect range, throttle, and what inspect returns: equipped items ✔, **talent points per tree**, and **the inactive dual spec**

**Fallback if it fails.** No talent data: loot spec comes from the `!ns`/UI declaration, else "spec unknown" and by-build only. No inactive-spec data: the two-spec rule uses the specs of items rolled on, not declared specs

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #5

**Question.** Item-stat API coverage vs. tooltip text for Forever stats (spell damage variants, weapon DPS). Expertise dropped: the owner reports Forever has no Expertise stat (2026-11-30).

**Fallback if it fails.** Tooltip parsing only

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #6

**Question.** Any restrictions on addons sending **party/raid chat** (Midnight-era rules: in instances, in combat, needs a key press?)

**Fallback if it fails.** Post the announcement when the user presses a key/button. **This is the biggest risk:** if addons can't post to group chat automatically at all, announcements need a one-click "post" button

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #7

**Question.** Addon messages (hidden comms) allowed in instances?

**Fallback if it fails.** Delay-and-check fallback (§5.6)

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #8

**Question.** How Need selections and winners are exposed (events/history API vs. chat messages)

**Fallback if it fails.** Chat message parsing with global strings

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #9

**Question.** Character GUID stability and how dual names appear in the API

**Fallback if it fails.** Key on name + realm/suffix, with a note

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #10

**Question.** Stat conversion rates per class (Layer 1) vs. documented Classic formulas

**Fallback if it fails.** Use Classic formulas, marked "unverified for Forever"

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #11

**Question.** Packager/CurseForge game-version flavor and TOC suffix for Forever

**Fallback if it fails.** Single TOC with Forever interface number

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

## #12

**Question.** Whether Forever has spec selection beyond talent trees

**Fallback if it fails.** Spec = tree with most points

- **Finding:** _pending — owner's in-game session_
- **Evidence:** _pending — owner's in-game session_
- **Decision for Plan 2:** _pending — owner's in-game session_

