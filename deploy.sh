#!/usr/bin/env bash
# Copies the addon into the local Forever and Retail AddOns folders (Syncthing carries it on).
set -euo pipefail
cd "$(dirname "$0")"
wow="${WOW:-/Applications/World of Warcraft}"
[ -d "$wow" ] || wow="$HOME/.local/share/Steam/steamapps/compatdata/2239014486/pfx/drive_c/Program Files (x86)/World of Warcraft"
[ -d Libs ] || { echo "Libs/ missing: copy it from a packaged release" >&2; exit 1; }
version=$(git describe --tags --always --dirty 2>/dev/null || echo dev)
for flavor in _forever_ _retail_; do
    addons="$wow/$flavor/Interface/AddOns"
    [ -d "$addons" ] || continue
    rm -rf "$addons/AddonPresets"
    mkdir "$addons/AddonPresets"
    cp -R AddonPresets.lua Libs Media "$addons/AddonPresets/"
    sed "s/@project-version@/$version/" AddonPresets.toc > "$addons/AddonPresets/AddonPresets.toc"
    echo "AddonPresets $version -> $addons"
done
