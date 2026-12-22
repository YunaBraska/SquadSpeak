#!/bin/sh
set -eu

version=$1
archive=$2
output=$3
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

tar -tzf "$archive" | awk '$0 !~ /^\.\/(bin\/|lib\/|share\/|plugins\/|qml\/|translations\/|$)/ || $0 ~ /(^|\/)\.\.(\/|$)/ { bad=1 } END { exit bad || !NR }'
mkdir -- "$output"
mkdir -p -- "$output/package" "$output/snap/gui"
tar -xzf "$archive" --no-same-owner -C "$output/package"
test -x "$output/package/bin/squadspeak"
printf '%s\n' "$version" > "$output/package/version"
recipe="$output/snap/snapcraft.yaml"
if test -d "$output/package/plugins" || test -f "$output/package/bin/qt.conf"; then
    # Qt resolves plugins and QML from the archive via bin/qt.conf.
    for file in bin/qt.conf lib/libQt6Core.so.6 plugins/platforms/libqxcb.so plugins/platforms/libqwayland.so qml/QtQuick/Controls/qmldir; do
        test -s "$output/package/$file" || { echo "Missing Qt runtime file: $file" >&2; exit 1; }
    done
    sed '/^      QT_PLUGIN_PATH:/d; /^      QML_IMPORT_PATH:/d' "$root/snap/snapcraft.yaml" > "$recipe"
    sed 's/^/      - /' "$root/cmake/linux-runtime.txt" >> "$recipe"
else
    # Previously published archives rely on Ubuntu's Qt and FFmpeg.
    install -m 644 "$root/snap/snapcraft.yaml" "$recipe"
    printf '      - %s\n' ca-certificates libssl3t64 libopus0 libsamplerate0 \
        libpulse0 libsecret-1-0 libavcodec62 libavformat62 \
        libavutil60 libswscale9 libswresample6 libqt6widgets6 \
        libqt6quickcontrols2-6 libqt6sql6-sqlite qml6-module-qtqml qml6-module-qtqml-models \
        qml6-module-qtqml-workerscript qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-dialogs \
        qml6-module-qtquick-layouts qml6-module-qtquick-templates qml6-module-qtquick-window qml6-module-qtmultimedia \
        qt6-image-formats-plugins qt6-translations-l10n qt6-qpa-plugins qt6-wayland \
        fonts-noto-core fonts-noto-cjk libx11-6 libxi6 \
        libxtst6 >> "$recipe"
fi
install -m 644 "$output/package/share/icons/hicolor/256x256/apps/app.squadspeak.png" "$output/snap/gui/icon.png"
# Keep the app's desktop entry and point the icon at its read-only installed location.
# shellcheck disable=SC2016
sed 's|^Icon=.*|Icon=${SNAP}/meta/gui/icon.png|' \
    "$output/package/share/applications/app.squadspeak.desktop" > "$output/snap/gui/squadspeak.desktop"
