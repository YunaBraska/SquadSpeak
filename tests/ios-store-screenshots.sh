#!/bin/sh
# Run on an isolated Apple silicon runner. No account, release keys or devices.
set -eu
stage="$PWD/build/ios-store"
version=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["qt_version"])' < cmake/source_archives.json)
tools="$stage/toolchain"
qt="$tools/Qt/$version"
sh tests/macos-ci.sh auto "$stage" tools
export PATH="$tools/host/bin:$PATH"
if test ! -x "$qt/ios_simulator_arm64/bin/qt-cmake"; then
    python3 -m venv "$tools/aqt"
    "$tools/aqt/bin/pip" install --disable-pip-version-check \
        'git+https://github.com/miurahr/aqtinstall.git@4c759852b1108cc801d8e24979136b895b5155d4'
    "$tools/aqt/bin/aqt" install-qt mac ios "$version" ios_simulator_arm64 --autodesktop \
        --base https://master.qt.io --outputdir "$tools/Qt" -m qtmultimedia qtimageformats
fi
rustup target add aarch64-apple-ios-sim
IOS_ARCH=arm64 sh cmake/build-mobile-dependencies.sh ios-simulator "$stage/deps" "$stage/native" 18.0
build="$stage/app"
"$qt/ios_simulator_arm64/bin/qt-cmake" -S . -B "$build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON -DSQUADSPEAK_STORE_BUILD=ON \
    -DCMAKE_OSX_SYSROOT=iphonesimulator -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DQT_HOST_PATH="$qt/macos" -DCMAKE_PREFIX_PATH="$qt/ios_simulator_arm64" \
    -DSQUADSPEAK_MOBILE_DEPS_ROOT="$stage/deps"
cmake --build "$build" --parallel 3 --target controls_tests

# Apple accepts medium iPhone images but they cannot fill the required large slot.
# https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/
runtime=$(xcrun simctl list runtimes available -j | jq -er '
    [.runtimes[] | select(.name | startswith("iOS "))] | max_by(.version | split(".") | map(tonumber)) | .identifier')
capture() (
    family=$1
    type=$(xcrun simctl list devicetypes -j | jq -er --arg pattern "$2" \
        '[.devicetypes[] | select(.name | test($pattern))] | last.identifier')
    id=$(xcrun simctl create "SquadSpeak-$family" "$type" "$runtime")
    printf '%s\n' "$id" | grep -Eq '^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$'
    trap 'xcrun simctl shutdown "$id" || true
          xcrun simctl delete "$id"' EXIT
    out="$stage/screenshots/$family"
    mkdir -p "$out"
    xcrun simctl bootstatus "$id" -b
    xcrun simctl install "$id" "$build/controls_tests.app"
    SIMCTL_CHILD_SQUAD_TEST_ARTIFACTS="$out" xcrun simctl launch --console-pty \
        "$id" app.squadspeak.controls-tests -input "$PWD/tests/tst_channel_controls.qml" \
        DirectChannelControls::test_roomAndChatFollowStoreRadioPolicy > "$stage/$family.log" 2>&1 || {
            cat "$stage/$family.log"
            exit 1
        }
    cat "$stage/$family.log"
    grep -Eq 'Totals: [1-9][0-9]* passed, 0 failed' "$stage/$family.log"
    for image in room chat profile; do
        test -s "$out/$image.png"
        size=$(sips -g pixelWidth -g pixelHeight -g hasAlpha "$out/$image.png" |
            awk '/pixelWidth:/ {w=$2} /pixelHeight:/ {h=$2} /hasAlpha:/ {a=$2} END {print w "x" h ":" a}')
        printf '%s %s: %s\n' "$family" "$image" "$size"
        test "$size" = "$3:no" || exit 1
    done
)
capture iPhone '^iPhone (16|17) Pro Max$' 1320x2868
capture iPad '^iPad Pro 13-inch' 2064x2752
