# Releasing

A version tag tests the addon, builds and checks the zip, and uploads it. Nothing else is needed once
the one-time setup below is done.

## Each release

1. Change the addon and run the tests ([docs/development.md](docs/development.md)).
2. Set `## Version:` in `NeedSense.toc` to the new version, and put a section with exactly that
   heading at the top of `CHANGELOG.md` (for example `## 0.2.0`). That section becomes the release
   notes on GitHub; the stores show the whole `CHANGELOG.md` (WoWInterface converted to BBCode).
   - Drop a `-dev` suffix before releasing: a version without `alpha` or `beta` in it goes out as a
     full release.
   - A version with `alpha` or `beta` in it (`0.2.1-beta1`) goes out as a pre-release on GitHub and
     as that kind of file on CurseForge and Wago. WoWInterface has no such files, so it is skipped
     for these versions.
3. Commit and push to `main`.
4. Tag the commit and push the tag:

   ```
   git tag v0.2.0
   git push origin v0.2.0
   ```

The **Release** workflow (Actions tab) then:

1. runs the tests;
2. checks that the tag, without its `v`, is the TOC's version and that `CHANGELOG.md` has its entry;
3. builds the zip and checks that it holds the addon and nothing else, with the hand-written
   changelog and nothing that names an AI tool;
4. uploads the zip to Wago, WoWInterface (full releases only) and a GitHub release, and sets the
   release's notes to the version's changelog section. The GitHub release also gets `release.json`,
   which addon managers that read GitHub releases use to choose the zip;
5. uploads the zip to CurseForge.

If any of steps 1 to 3 fails, nothing is uploaded: fix the problem, then move the tag to the fixed
commit and push it again (`git tag -f v0.2.0`, `git push -f origin v0.2.0`).

CurseForge has a step of its own because the packager stops its other uploads when CurseForge
fails. Each upload step runs even when an earlier store failed. When only the CurseForge step
fails, upload the zip from the GitHub release by hand on the project's Files tab. Avoid **Re-run
jobs** on a release run: it uploads to every store again, not only the one that failed.

## Trying it without releasing

Actions tab, **Release**, **Run workflow**. It runs the tests, builds and checks the zip, uploads
nothing, and keeps the zip as a download on the run page for 7 days.

## One-time setup

Each store is skipped until both its ID line in `NeedSense.toc` and its token exist. Tokens are
repository secrets: Settings, Secrets and variables, Actions.

| Store | Line in `NeedSense.toc` | Secret |
|---|---|---|
| CurseForge | `## X-Curse-Project-ID: <id>` | `CF_API_TOKEN` |
| Wago | `## X-Wago-ID: <id>` | `WAGO_API_TOKEN` |
| WoWInterface | `## X-WoWI-ID: <id>` | `WOWI_API_TOKEN` |

- CurseForge: the project ID is in the About Project box on the project's page, and a token comes
  from the author console's API tokens page (`authors.curseforge.com/#/settings/api-tokens`, the
  address the packager's README gives). A new project needs its first file uploaded by hand on
  the Files tab, which also sends it to the moderators; later uploads wait until it is approved.
- Wago: the project ID is on the project's page, and an API key comes from the Wago developer
  account.
- WoWInterface: the ID is the number in the addon's page address, and the token comes from
  `wowinterface.com/downloads/filecpl.php?action=apitokens` (from the
  [packager's README](https://github.com/BigWigsMods/packager)).
- GitHub needs nothing: the workflow's own token makes the release.
- The workflow packages for Forever only (`-g forever`). `-u` keeps the files' Unix line endings
  (the packager's default converts them to Windows line endings).

## Store pages and the GitHub page

- The store descriptions are in `docs/store/`: `description.md` for CurseForge and Wago (Markdown)
  and `description-wowinterface.txt` for WoWInterface (BBCode). Their pictures and links use full
  GitHub addresses. Keep the two in step with each other and with the README.
- No store updates its description from GitHub. A release uploads the zip and the changelog only,
  so after changing a description here, paste it into each store page by hand.
- The one-line summary CurseForge asks for: "When gear drops for a group roll, NeedSense works out
  who the item is the biggest upgrade for and says so in group chat, so the Need or Greed choice is
  easy."
- CurseForge categories: Bags & Inventory as the main one (where RCLootCouncil, Gargul and Pawn
  are listed), then Chat & Communication and Guild.
- Screenshots (1200 × 900) and the animated die are in `docs/media/`. CurseForge asks for a
  disclaimer on AI-made images: `docs/media/CREDITS.md` says which ones are, with the words to use.
- Once a store page exists, add its link to the README's **Get it** list.
- GitHub social preview: Settings, General, Social preview, then upload
  `docs/media/social-preview.png`.

## After the first release

- Add NeedSense to WowUp by its GitHub address and check that WowUp finds the release and installs
  it for Forever.
