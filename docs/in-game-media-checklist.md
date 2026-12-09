# In-game screenshots for publishing

The screenshots the addon sites need can only be taken in the game. This list says how to set up each
one, what to crop, and what caption to give it. The charts in [technical.md](technical.md) and the
animated icon are made outside the game and are not on this list.

Where they go: 4 to 6 screenshots for the CurseForge gallery, WoWInterface (at least one) and the Wago
gallery ([publishing-media.md](publishing-media.md)). Pick from the nine below. Suggested set, in this
order: 1, 2, 6, 8, 3, 4. WoWInterface makes its list thumbnail from the first image, so the Group page
goes first there.

## Made so far (2026-12-09)

Eleven shots are done, in `docs/media/` at 1200 × 900: each is cropped to its NeedSense window or chat
lines and centred on the icon's gradient. Names were blurred in PhotoCraft (mosaic, then blur), not
with an AI tool; text seen through the window from behind was removed by a script
([CREDITS.md](media/CREDITS.md)). The raw shots and the scripts are kept outside the repository, in
`art/raw-shots/` and `art/screenshots/`.

The suggested set (1, 2, 6, 8, 3, 4) is complete: Group page, roll advice, Loot page, Reputation
page, `/ns test`, minimap menu. Spares: set a spec, recap, About page, Report box, pardon.

| File | Shot | Caption |
|------|------|---------|
| `screenshot-group-page.png` | 1, four players, three specs set with `!ns` | "The Group page: each member's class, talents and the spec they roll for. Change a spec from the dropdown." |
| `screenshot-roll-advice.png` | 2 | "When gear drops, NeedSense posts who it helps most, and by how much." |
| `screenshot-loot-page.png` | 6, retaken with the dash, without an orange line | "The Loot page: every gear roll of the run, who won it, and how much each player would have gained." |
| `screenshot-report-box.png` | 7 | "Report a problem: NeedSense makes a link to a filled-in report form. Nothing is sent from the game." |
| `screenshot-set-spec.png` | new: `!ns` in group chat | "Anyone in the group can type !ns and a spec in group chat to say what they roll for; NeedSense confirms it in chat." |
| `screenshot-loot-recap.png` | new: the recap in chat | "Click Post on the Loot page to share a short recap in group chat: what each boss dropped and who won it." |
| `screenshot-reputation-page.png` | 8 | "The Reputation page: your private record of players, with your own notes and any Need rolls NeedSense judged unfair, kept for 90 days. Nothing here is ever sent." |
| `screenshot-reputation-pardon.png` | 8, pardoning | "Pardon a player to forget everything NeedSense recorded about them." |
| `screenshot-test-not-scored.png` | 3 | "/ns test shows what NeedSense would say about any item, only to you, and names any effect it does not score." |
| `screenshot-minimap-menu.png` | 4, the menu instead of the tooltip | "Right-click the minimap button for the menu: open a page, test an item, and turn each notice on or off." |
| `screenshot-about-page.png` | 5 | "The About page: the version, where the stat weights come from, and how to report a problem." |

## Still needed (updated 2026-12-09)

Nothing is needed for the suggested set. Done on 2026-12-09: shot 1 (with four players and three
specs set, rather than a full party with one), shot 2, the shot 6 retake (it shows the dash) and shot
7.

Nice to have:

- [ ] **Shot 6 with an orange line in view.** The retake has none.
- [ ] **Shot 9, a close-call line.**
- [ ] **Shot 4 with the tooltip.** Optional: the menu shot already covers the minimap button.
- [ ] **Shot 1 in a full party with a spec set**, if one comes up: five rows look fuller.

Before taking more: turn nameplates off (the window is see-through, and they show faintly behind it).
Put the raw shots in `F:/WebDev/NeedSense/art/raw-shots/`, not in the addon's `Media/` folder (it
ships in the zip). They will be blurred and framed like the others.

## Before every shot

- [ ] **Hide or blur every player name**: party members, raid frames, nameplates, chat, the Loot and
      Reputation pages, the minimap tooltip, guild names, whispers. Blur your own name too unless you
      want it shown. Names also appear inside lines of text (the orange lines, the chat lines,
      `/ns test` results), so check every line, not just the name columns.
- [ ] Turn off what is not part of the shot: other addons' frames, the quest tracker, chat tabs that
      show whispers or guild chat.
- [ ] Use a clean UI scale so text is sharp. Take the screenshot with Print Screen; screenshots are
      saved in the game's `Screenshots` folder. Prefer PNG or TGA over JPG, which smears small text:
      try `/console screenshotFormat png`, or `tga` if PNG is not accepted (not yet tried on Forever).
- [ ] Size: crop to 4:3 and scale to 1200 × 900. If the part you want is smaller than about 800 px
      wide on screen, raise the UI scale for that shot rather than scaling the image up more than 1.5×.
- [ ] Do not edit a screenshot with an AI tool. CurseForge asks for a disclaimer on AI-touched
      screenshots; a plain blur or crop is not AI.

Whoever crops, scales and blurs the shots, check the result for missed names before uploading.

## The shots

### 1. The Group page in a full party (first image)

- [ ] Setup: in a party of five, wait until the group is inspected (the minimap tooltip says "5 in
      group, 5 inspected"). Type `/ns loot`, then pick **Group** in the window's page list. Have at
      least one player declared with `!ns <spec>` or `/ns set <name> <spec>` so a picked loot spec
      shows next to the guessed ones.
- [ ] Crop: the NeedSense window only, with a little of the game behind it.
- [ ] Blur: every name in the list.
- [ ] Caption: "The Group page: each member's class, talents and the spec they roll for. Change a
      spec from the dropdown."

### 2. The chat lines when a gear roll opens

- [ ] Setup: posting on (the default; `/ns announce on`). In a dungeon, wait for a gear drop
      (Bind-on-Pickup or Bind-on-Equip) that is an upgrade for someone in the group.
- [ ] Crop: the chat box, cut to the NeedSense lines and the loot roll window if it is still open.
- [ ] Blur: names inside the NeedSense lines and any other chat line in the crop.
- [ ] Caption: "When gear drops, NeedSense posts who it helps most, and by how much."

### 3. `/ns test` on an item

- [ ] Setup: in a group, type `/ns test ` and shift-click an item from your bags or a link in chat.
      The result is printed only for you.
- [ ] Crop: the chat box with the item link and the result lines.
- [ ] Blur: group members' names in the result.
- [ ] Caption: "/ns test shows what NeedSense would say about any item, only to you."

### 4. The minimap button with its tooltip

- [ ] Setup: in a group, hover the NeedSense minimap button.
- [ ] Crop: the minimap and the tooltip. This is small: raise the UI scale first, or crop it wider
      to keep 4:3.
- [ ] Blur: nothing should name a player, but check the zone text and any tracking icons you do not
      want shown.
- [ ] Caption: "The minimap button: click to open NeedSense, right-click for the menu."

### 5. The About page

- [ ] Setup: `/ns loot`, then pick **About**.
- [ ] Crop: the NeedSense window.
- [ ] Blur: nothing expected.
- [ ] Caption: "The About page: the version, where the stat weights come from, and how to report a
      problem."

### 6. The Loot page with orange lines

- [ ] Setup: after a boss whose loot had at least one Need on an item that helped someone else much
      more, type `/ns loot` (or click `[Loot recap]` in your chat). Boss sections are open by default.
      An orange line only appears for a Need roll the private record would note, for example
      "Needed when it was no upgrade for anyone". With friends, you can stage one: someone Needs an
      item that is a clear upgrade for another player.
- [ ] Crop: the NeedSense window with one boss section and its orange line in view.
- [ ] Blur: winner names, names in the "others" lists, and names inside the orange lines ("while
      <name> gained at least +22%").
- [ ] Caption: "The Loot page: what each boss dropped, who won it, how much each player gained, and an
      orange line when a Need roll took an item from someone it helped much more. These lines stay on
      your screen."

### 7. The Report box

- [ ] Setup: click **Report a problem** at the top right of the NeedSense window, just left of the X
      (or type `/ns report`). Type a short reason (for example "the item read as no upgrade") and
      press **Make link**.
- [ ] Crop: the Report box only.
- [ ] Blur: nothing expected; the link carries no player names. Check the text box anyway.
- [ ] Caption: "Report a problem: NeedSense makes a link to a filled-in report form. Nothing is sent
      from the game."

### 8. The Reputation page

- [ ] Setup: `/ns rep`. It needs at least one player in the record, from a noted Need roll or a note
      you added on the page.
- [ ] Crop: the NeedSense window with one or two players and their lines.
- [ ] Blur: every player name, and names inside the lines.
- [ ] Caption: "The Reputation page: your private record of Need rolls NeedSense judged unfair,
      kept for 90 days. Pardon any of them; nothing here is ever sent."

### 9. A close-call line

- [ ] Setup: easiest with `/ns test`. In a group where two members would gain about the same from an
      item, `/ns test` it. The first line reads "close call: 1. ..." and the next lines rank the rest.
      A real gear drop with posting on gives the same lines in group chat.
- [ ] Crop: the chat lines.
- [ ] Blur: the names in every ranked line.
- [ ] Caption: "When two players gain about the same, NeedSense says it is a close call and ranks
      them."

## After the shots

- [ ] Look at every image at full size for a missed name before uploading.
- [ ] Upload the set to CurseForge, WoWInterface and Wago, each with its caption.
