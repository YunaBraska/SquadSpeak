#!/bin/sh
# Stage the same Qt runtime and matching FFmpeg headers used by Linux CI.
set -eu
manifest=$1
output=$2
case "$(uname -m)" in
    aarch64) host=linux_arm64; arch=linux_gcc_arm64; directory=gcc_arm64 ;;
    x86_64) host=linux; arch=linux_gcc_64; directory=gcc_64 ;;
    *) printf 'Unsupported Linux architecture.\n' >&2; exit 2 ;;
esac
set -- $(python3 - "$manifest" <<'PY'
import json, sys
manifest = json.load(open(sys.argv[1]))
ffmpeg, = (archive for archive in manifest['archives'] if archive['name'].startswith('FFmpeg-n'))
print(manifest['qt_version'], ffmpeg['name'], ffmpeg['url'], ffmpeg['sha256'])
PY
)
version=$1
archive=$2
url=$3
hash=$4
mkdir -p "$output"
output=$(cd "$output" && pwd)
kit="$output/Qt/$version/$directory"
if ! test -x "$kit/bin/qmake"; then
    "${AQT:-aqt}" install-qt "$host" desktop "$version" "$arch" \
        --base https://master.qt.io --outputdir "$output/Qt" \
        --archives icu qtbase qtdeclarative qtsvg qttools qttranslations qtwayland \
        --modules qtmultimedia qtimageformats qtshadertools
fi
test "$("$kit/bin/qmake" -query QT_VERSION)" = "$version"
# Qt ships the matching shared FFmpeg libraries but omits their public headers.
# Generate/install upstream's headers for this architecture, keeping one runtime.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if test -n "${SQUADSPEAK_SOURCE_ARCHIVES:-}"; then
    cp "$SQUADSPEAK_SOURCE_ARCHIVES/$archive" "$work/$archive"
else
    curl -fsSL --retry 3 "$url" -o "$work/$archive"
fi
printf '%s  %s\n' "$hash" "$work/$archive" | sha256sum -c -
mkdir "$work/src" "$work/build"
tar -xzf "$work/$archive" -C "$work/src" --strip-components=1
(
    cd "$work/build"
    "$work/src/configure" --prefix="$kit" --disable-all --disable-autodetect \
        --disable-programs --disable-doc --disable-debug --enable-shared --disable-static \
        --enable-avcodec --enable-avutil --enable-avformat --enable-swscale --enable-swresample
    make install-headers
)
test -f "$kit/include/libavcodec/avcodec.h"
for library in avcodec.so.63 avutil.so.61 avformat.so.63 swscale.so.10 swresample.so.7; do
    test -s "$kit/lib/lib$library"
done
ln -sfn "$kit" "$output/sdk"
printf '%s\n' "$kit"
