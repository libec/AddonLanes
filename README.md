# Addon Presets

Your addon presets side by side, for World of Warcraft Retail and WoW Forever.

Presets are columns, addons are rows, and a tick means "on in this preset". Hit **Switch** on a
column and that preset's addons turn on, the rest turn off, and the UI reloads. Keep a full UI
suite in one preset and the plain Blizzard look in another, and flip between them in one click.

- Presets are shared by the whole account; each character remembers which one it is on.
- ‹ › next to a preset's count move it left or right.
- Rows that differ between presets are marked; **Only differences** hides the rest.
- Addon families fold into one row (`EllesmereUI*`, `DBM-*`), with a tri-state box.
- A red tick warns when an addon needs a dependency that is off in that preset.
- Addons you install later join the preset you are in.
- Open it from the minimap button, the addon compartment, Options → AddOns (the grid shows
  right there), or `/addonpresets`. `/addonpresets <preset name>` switches straight away.

## Development

- `./deploy.sh` copies the addon into the local `_forever_` and `_retail_` AddOns folders.
  `Libs/` is not in git: the packager fetches the libraries listed in `.pkgmeta`.
- `luajit tests/offline.lua AddonPresets.lua` runs the offline check (Lua 5.1, no game needed).
- The icon: edit `Media/Icon.svg`, then
  `rsvg-convert -w 128 -h 128 Media/Icon.svg | magick - -compress None Media/Icon.tga`.
- Releases: push a tag (`git tag v0.3 && git push --tags`). The GitHub Action runs the
  [BigWigs packager](https://github.com/BigWigsMods/packager), which uploads to CurseForge and
  makes a GitHub release.

## License

MIT
