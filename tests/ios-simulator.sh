#!/bin/sh
# Own one explicitly configured simulator for the duration of this run.
set -eu
build=${1:?Usage: sh tests/ios-simulator.sh BUILD_DIRECTORY [--smoke-test | ctest arguments]}
shift
device=$(sed -n 's/^SQUADSPEAK_IOS_SIMULATOR_DEVICE_ID:STRING=//p' "$build/CMakeCache.txt")
if ! printf '%s\n' "$device" | grep -Eq '^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$'; then
    echo 'Configure a dedicated simulator UDID with SQUADSPEAK_IOS_SIMULATOR_DEVICE_ID.' >&2
    exit 2
fi
# A failed boot (including an already booted device) grants no ownership.
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || exit 1' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
xcrun simctl bootstatus "$device"
if [ "${1:-}" = --smoke-test ]; then
    app="$build/squadspeak.app"
    id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
    xcrun simctl install "$device" "$app"
    xcrun simctl launch --console-pty "$device" "$id" --smoke-test
else
    ctest --test-dir "$build" --output-on-failure --no-tests=error "$@"
fi
