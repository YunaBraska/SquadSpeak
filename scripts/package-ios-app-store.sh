#!/bin/sh
set -eu

test "$#" -eq 2 || { printf '%s\n' 'Expected marketing version and build number.' >&2; exit 2; }
: "${APP_STORE_BUNDLE_ID:?}" "${APP_STORE_TEAM_ID:?}"
: "${IOS_APP_STORE_DISTRIBUTION_IDENTITY:?}" "${IOS_APP_STORE_PROFILE_NAME:?}"
: "${MACOS_SIGNING_KEYCHAIN:?}" "${OTHER_CODE_SIGN_FLAGS:?}"
: "${IOS_APP_STORE_PROFILE_PATH:?}" "${IOS_APP_STORE_PROFILE_UUID:?}"

case "$1" in
    *[!0-9.]*|*..*|.*|*.) printf '%s\n' 'Invalid marketing version.' >&2; exit 2 ;;
esac
case "$2" in *[!0-9]*|'') printf '%s\n' 'Invalid build number.' >&2; exit 2 ;; esac

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
stage=$(mktemp -d "${RUNNER_TEMP:-/tmp}/squadspeak-ios-store.XXXXXX")
trap 'rm -rf "$stage"' EXIT HUP INT TERM
toolchain="$stage/toolchain"
qt_root="$toolchain/Qt"
qt_version=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["qt_version"])' < "$root/cmake/source_archives.json")
ios_minimum=18.0
ios_qt="$qt_root/$qt_version/ios_device"
host_qt="$qt_root/$qt_version/macos"
deps="$stage/dependencies/ios-device"

sh "$root/tests/macos-ci.sh" auto "$stage" tools
export PATH="$toolchain/host/bin:$PATH"
for command in python3 rustup xcrun; do
    command -v "$command" >/dev/null || { printf '%s is required.\n' "$command" >&2; exit 2; }
done
test -f "$IOS_APP_STORE_PROFILE_PATH"
test -x "$(command -v xcodebuild)"

if test ! -x "$ios_qt/bin/qt-cmake"; then
    python3 -m venv "$toolchain/aqt"
    "$toolchain/aqt/bin/pip" install --disable-pip-version-check \
        'git+https://github.com/miurahr/aqtinstall.git@4c759852b1108cc801d8e24979136b895b5155d4'
    "$toolchain/aqt/bin/aqt" install-qt mac ios "$qt_version" ios_device --autodesktop \
        --base https://master.qt.io --outputdir "$qt_root" -m qtmultimedia qtimageformats
fi
test "$("$ios_qt/bin/qmake" -query QT_VERSION)" = "$qt_version"
test -x "$host_qt/bin/qmake"

rustup target add aarch64-apple-ios
# Xcode uses the isolated signing home. Keep the toolchain that received the iOS target.
rustup_home=$(rustup show home)
sh "$root/cmake/build-mobile-dependencies.sh" ios-device "$deps" "$stage/dependency-build" "$ios_minimum"

unset MACOS_UPDATE_PUBLIC_KEY MACOS_UPDATE_PRIVATE_KEY UPDATE_PUBLIC_KEY UPDATE_PRIVATE_KEY
"$ios_qt/bin/qt-cmake" -S "$root" -B "$stage/build" -G Xcode \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="$ios_minimum" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_PREFIX_PATH="$ios_qt" -DQT_HOST_PATH="$host_qt" \
    -DSQUADSPEAK_MOBILE_DEPS_ROOT="$deps" -DSQUADSPEAK_STORE_BUILD=ON \
    -DSQUADSPEAK_BUNDLE_ID="$APP_STORE_BUNDLE_ID" \
    -DSQUADSPEAK_VERSION="$1" -DSQUADSPEAK_APPLE_BUILD_NUMBER="$2" \
    -DCMAKE_XCODE_ATTRIBUTE_RUSTUP_HOME="$rustup_home" \
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_STYLE=Manual \
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=YES \
    -DCMAKE_XCODE_ATTRIBUTE_DEVELOPMENT_TEAM="$APP_STORE_TEAM_ID" \
    -DCMAKE_XCODE_ATTRIBUTE_OTHER_CODE_SIGN_FLAGS="$OTHER_CODE_SIGN_FLAGS" \
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY="$IOS_APP_STORE_DISTRIBUTION_IDENTITY" \
    -DCMAKE_XCODE_ATTRIBUTE_PROVISIONING_PROFILE="$IOS_APP_STORE_PROFILE_UUID" \
    -DCMAKE_XCODE_ATTRIBUTE_PROVISIONING_PROFILE_SPECIFIER="$IOS_APP_STORE_PROFILE_NAME"
cmake --build "$stage/build" --config Release --target squadspeak --parallel 3

app_count=$(find "$stage/build" -type d -name squadspeak.app -print | wc -l | tr -d ' ')
test "$app_count" = 1 || { printf '%s\n' 'Expected exactly one signed iPhone and iPad app bundle.' >&2; exit 1; }
app=$(find "$stage/build" -type d -name squadspeak.app -print -quit)
plist="$app/Info.plist"
test -f "$plist"
check_bundle_value() {
    actual=$(/usr/libexec/PlistBuddy -c "Print :$1" "$plist") &&
        test "$actual" = "$2" || {
            printf 'Unexpected %s in the built iOS app bundle.\n' "$1" >&2
            exit 1
        }
}
check_bundle_value CFBundleIdentifier "$APP_STORE_BUNDLE_ID"
check_bundle_value MinimumOSVersion "$ios_minimum"
check_bundle_value CFBundleShortVersionString "$1"
check_bundle_value CFBundleVersion "$2"
test -f "$app/embedded.mobileprovision"
codesign --verify --deep --strict --verbose=2 "$app"

package_root="$stage/package"
mkdir -p "$package_root/Payload" "$root/dist/app-store"
ditto "$app" "$package_root/Payload/SquadSpeak.app"
test ! -e "$root/dist/app-store/SquadSpeak.ipa" || {
    printf '%s\n' 'Store output already exists. Remove or move it before packaging.' >&2; exit 1;
}
ipa="$stage/SquadSpeak.ipa"
(cd "$package_root" && ditto -c -k --sequesterRsrc --keepParent Payload "$ipa")
python3 "$root/tests/release_version_tests.py" --ios-ipa "$ipa" PackagedIosTests
mv "$ipa" "$root/dist/app-store/SquadSpeak.ipa"
