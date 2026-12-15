#!/bin/sh
set -eu

version=$1
archive=$2
output=$3
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

tar -tzf "$archive" | awk '$0 !~ /^\.\/(bin\/|lib\/|share\/|$)/ || $0 ~ /(^|\/)\.\.(\/|$)/ { bad=1 } END { exit bad || !NR }'
mkdir -- "$output"
mkdir -p -- "$output/package" "$output/snap/gui"
tar -xzf "$archive" --no-same-owner -C "$output/package"
test -x "$output/package/bin/squadspeak"
printf '%s\n' "$version" > "$output/package/version"
install -m 644 "$root/snap/snapcraft.yaml" "$output/snap/snapcraft.yaml"
install -m 644 "$output/package/share/icons/hicolor/256x256/apps/app.squadspeak.png" "$output/snap/gui/icon.png"
# Keep the app's desktop entry and point the icon at its read-only installed location.
# shellcheck disable=SC2016
sed 's|^Icon=.*|Icon=${SNAP}/meta/gui/icon.png|' \
    "$output/package/share/applications/app.squadspeak.desktop" > "$output/snap/gui/squadspeak.desktop"
