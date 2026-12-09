# Media credits

Where each image in this folder came from, and whether AI made any part of it.

## In-game screenshots

`screenshot-*.png`. Taken in the game by the author. Player names were blurred in PhotoCraft (a
mosaic, then a blur), and each shot was cropped to its window and set on the icon's gradient at
1200 × 900 by a script. No AI tool touched them, so they need no AI disclaimer.

The NeedSense window is see-through, so the shots taken on 2026-12-09 also showed nameplates and a
chat banner faintly behind it. A script (ffmpeg) replaced every pixel as dark as the window's
background with a smoothed copy of that background, which leaves the window's own text and lines as
shot. In `screenshot-set-spec.png`, a strip from an earlier chat line along the top edge was covered
with the chat background.

## Charts

`dungeons`, `pawn-by-spec`, `unscored-kinds`, `recorded-by-kind` and `reminder-by-habit`, each with a
`-dark` version for dark mode.

- Drawn by a script from the NeedSense loot simulator's output: the main run (seed 1, 2026-12-06)
  and the every-spec runs (seeds 1 and 2, 2026-12-07). The script and the simulator are kept outside
  this repository.
- No image generator was used. Every number on a chart is in the table beside it in
  [technical.md](../technical.md).
- Colours: a palette checked for colour-blind readers in light and dark mode.

## Animated die and social preview: AI-generated

`needsense-die.webp`, `needsense-die.gif` (the animated die) and `social-preview.png` (the GitHub social
preview, 1280 × 640).

- **AI-generated.** The die was made with Meshy, an AI 3D generator: first a reference picture
  (Meshy text-to-image, `nano-banana-2`), then a 3D model from that picture (Meshy image-to-3D,
  `meshy-7.1`).
- Finished in Blender by script: Meshy's model repeated some faces, so its pips were filled in and
  all 21 were redrawn in the layout of a real die (opposite faces add up to 7). The arrow badge, the
  lighting and the animation (the die tumbles, lands on three, and the badge pops up) were built in
  Blender, not by an image generator.
- The social preview's text and layout are a plain web page; only the die in it is AI-generated.
- Captions and alt text for these images say "AI-generated". CurseForge asks for a disclaimer on
  AI-touched images; use the same words there.

### Alt text and captions to use

The README shows the animated die with these words. Wherever the images go, use:

- Animated die, alt text: "AI-generated animation: a white die tumbles, lands showing three, and a
  lavender badge with an up arrow pops up beside it."
- Animated die, caption: "The NeedSense die. AI-generated with Meshy, finished in Blender."
- Social preview, alt text: "NeedSense: an AI-generated white die with a lavender up-arrow badge, beside
  the words: When gear comes up for a group roll, it suggests who the item helps most."

The WebP is the smaller file (about 170 KB); use the GIF (about 910 KB) where WebP may not animate,
such as a CurseForge description. GitHub takes the social preview in the repository's settings, which
have no alt text field.
