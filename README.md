# Addon Presets

Your addon presets side by side, for World of Warcraft Retail and WoW Forever.

Presets are columns, addons are rows, and a tick means "on in this preset". Hit **Switch** on a
column and that preset's addons turn on, the rest turn off, and the UI reloads. Keep a full UI
suite in one preset and the plain Blizzard look in another, and flip between them in one click.

![Every installed addon, with the rows that differ between presets marked in gold](screenshots/all.png)

![Only differences: the four addons that are not the same in every preset](screenshots/differences.png)

- Presets belong to your account. Each character remembers which one it is on.
- The arrows beside a preset's count move it left or right.
- Rows that differ between presets get a gold edge. **Only differences** hides the rest.
- Addon families fold into one row (`EllesmereUI*`, `BigWigs*`). Its box shows all, some or none
  of them on.
- A red tick warns when an addon needs a dependency that is off in that preset, or not installed.
- Addons you install later join the preset you are in.
- Open it from the minimap button, the addon compartment or `/addonpresets`. It also sits in
  Options → AddOns. `/addonpresets <preset name>` switches straight away.

## Run it from source

- `Libs/` is not in git. For a release, the [BigWigs packager](https://github.com/BigWigsMods/packager)
  fetches the libraries listed in `.pkgmeta`. For a local copy, take `Libs/` from a release zip.
- `./deploy.sh` copies the addon into the local `_retail_` and `_forever_` AddOns folders.
- `luajit tests/offline.lua AddonPresets.lua` runs the offline check (Lua 5.1, no game needed).
- The icon: edit `Media/Icon.svg`, then
  `rsvg-convert -w 128 -h 128 Media/Icon.svg | magick - -compress None Media/Icon.tga`.
- Releases: push a tag (`git tag v0.2.0 && git push --tags`). A GitHub Action runs the packager,
  which makes a GitHub release. It uploads to CurseForge too once the TOC has
  `## X-Curse-Project-ID` and the repo has a `CF_API_TOKEN` secret.

MIT license.
