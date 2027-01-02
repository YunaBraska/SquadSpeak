#!/bin/sh
# Build the same native bundle locally and on a disposable macOS runner.
set -eu
update_seed=${UPDATE_PRIVATE_KEY:-${MACOS_UPDATE_PRIVATE_KEY:-}}
unset UPDATE_PRIVATE_KEY MACOS_UPDATE_PRIVATE_KEY

test "$#" -ge 2 && test "$#" -le 3 || {
    printf 'Usage: sh tests/macos-ci.sh QT_PREFIX|auto BUILD_DIRECTORY [tools|prepare|build|test|test-core|test-ui|package|all]\n' >&2; exit 2;
}
phase=${3:-all}
SQUADSPEAK_VERSION=${SQUADSPEAK_VERSION:-${VERSION:-}}
if test -n "$SQUADSPEAK_VERSION"; then export SQUADSPEAK_VERSION; else unset SQUADSPEAK_VERSION; fi
update_public=${UPDATE_PUBLIC_KEY:-${MACOS_UPDATE_PUBLIC_KEY:-}}
case "$phase" in tools|prepare|build|test|test-core|test-ui|package|all) ;; *) printf 'Unknown phase: %s\n' "$phase" >&2; exit 2 ;; esac
qt_prefix=$1
mkdir -p "$2"
build_root=$(cd "$2" && pwd)
source_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
qt_version=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["qt_version"])' < "$source_root/cmake/source_archives.json")
if test "$qt_prefix" = auto; then qt_prefix="$build_root/toolchain/Qt/$qt_version/macos"; fi
host_tools="$build_root/toolchain/host"
export PATH="$host_tools/bin:$PATH"
if test "$phase" = tools || test "$phase" = prepare; then
    for tool in cmake ninja pkg-config; do
        if ! command -v "$tool" >/dev/null; then
            prefix=$(brew --prefix 2>/dev/null || true)
            test -n "$prefix" && test -x "$prefix/bin/$tool" || {
                printf 'Missing macOS build tool: %s\n' "$tool" >&2; exit 1;
            }
            mkdir -p "$host_tools/bin"
            ln -s "$prefix/bin/$tool" "$host_tools/bin/$tool"
        fi
    done
    # Keep build tools out of the runner's shared Homebrew prefix. In particular,
    # Intel runners can rebuild LLVM and relink Python when installing ccache.
    if ! command -v meson >/dev/null; then
        python=python3
        if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))'; then
            prefix=$(brew --prefix 2>/dev/null || true)
            python="$prefix/bin/python3"
            test -n "$prefix" && test -x "$python" && "$python" -c 'import sys; sys.exit(sys.version_info < (3, 10))' || {
                printf 'Meson requires Python 3.10 or later.\n' >&2; exit 1;
            }
        fi
        "$python" -m venv "$host_tools"
        "$host_tools/bin/python3" -m pip install --only-binary=:all: --disable-pip-version-check meson
    fi
    meson --version
    if ! protoc --version >/dev/null 2>&1; then
        mkdir -p "$host_tools/bin"
        archive="$host_tools/protoc.zip"
        curl --fail --location --connect-timeout 20 --max-time 120 --retry 2 --retry-connrefused --output "$archive" \
            https://github.com/protocolbuffers/protobuf/releases/download/v33.0/protoc-33.0-osx-universal_binary.zip
        printf '%s  %s\n' 88c0a52f048827d6892cd3403e3ae4181208ab261f93428c86d1736f536a60ec "$archive" | shasum -a 256 --check
        unzip -oq "$archive" bin/protoc -d "$host_tools"
        chmod 755 "$host_tools/bin/protoc"
        rm "$archive"
    fi
    hash -r
    protoc --version
    if test "$(uname -m)" = x86_64 && ! nasm -v 2>/dev/null | grep -Eq '^NASM version [2-9]\.'; then
        # Homebrew verifies the bottle. Keep the executable local to this build.
        brew fetch --retry --force-bottle nasm
        bottle=$(brew --cache --force-bottle nasm)
        member=$(tar -tf "$bottle" | grep -E '^nasm/[^/]+/bin/nasm$')
        mkdir -p "$host_tools"
        tar -xf "$bottle" -C "$host_tools" --strip-components=2 "$member"
        "$host_tools/bin/nasm" -v
    fi
    if test "$phase" = tools; then exit 0; fi
    if command -v ccache >/dev/null 2>&1; then ccache --zero-stats; fi
    if test ! -x "$qt_prefix/bin/qmake"; then
        python3 -m venv "$build_root/toolchain/aqt"
        "$build_root/toolchain/aqt/bin/pip" install --disable-pip-version-check \
            'git+https://github.com/miurahr/aqtinstall.git@4c759852b1108cc801d8e24979136b895b5155d4'
        "$build_root/toolchain/aqt/bin/aqt" install-qt mac desktop "$qt_version" clang_64 --base https://master.qt.io \
            --outputdir "$build_root/toolchain/Qt" --modules qtmultimedia qtimageformats
    fi
    test "$("$qt_prefix/bin/qmake" -query QT_VERSION)" = "$qt_version"
    exit 0
fi
qt_prefix=$(cd "$qt_prefix" && pwd)
architecture=$(uname -m)
case "$architecture" in
    arm64) openssl_target=darwin64-arm64-cc ;;
    x86_64) openssl_target=darwin64-x86_64-cc ;;
    *) printf 'Unsupported macOS architecture: %s\n' "$architecture" >&2; exit 2 ;;
esac
export MACOSX_DEPLOYMENT_TARGET=14.4
mkdir -p "$build_root/dependencies" "$build_root/artifacts"

fetch() {
    name=$1 url=$2 digest=$3
    archive="$build_root/dependencies/$name"
    if test ! -f "$archive"; then
        curl --fail --location --connect-timeout 20 --max-time 180 --retry 3 --output "$archive.part" "$url"
        mv "$archive.part" "$archive"
    fi
    printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
    directory=${name%.tar.*}
    if test ! -d "$build_root/dependencies/$directory"; then
        tar -xf "$archive" -C "$build_root/dependencies"
    fi
}
prefix="$build_root/dependencies/prefix"
if test "$phase" = build || test "$phase" = all; then
stamp="$prefix/.build-inputs"
script_digest=$(shasum -a 256 "$0")
compiler=$(xcrun --sdk macosx clang --version)
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
inputs=$(printf '%s\n' "$script_digest" "$compiler" "$sdk_version" "$architecture" "$MACOSX_DEPLOYMENT_TARGET" | shasum -a 256)
inputs=${inputs%% *}
if test -f "$stamp"; then
    test "$(cat "$stamp")" = "$inputs" || { printf 'Dependency cache inputs do not match.\n' >&2; exit 1; }
    for file in include/openssl/ssl.h include/opus/opus.h include/samplerate.h \
        lib/libssl.dylib lib/libcrypto.dylib lib/libopus.dylib lib/libsamplerate.dylib; do
        test -s "$prefix/$file" || { printf 'Incomplete dependency cache: %s\n' "$file" >&2; exit 1; }
    done
    printf 'Reusing validated native dependencies.\n'
else
fetch openssl-3.5.10.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
fetch opus-1.6.1.tar.gz https://distfiles.macports.org/libopus/opus-1.6.1.tar.gz 6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
fetch libsamplerate-0.2.2.tar.xz https://github.com/libsndfile/libsamplerate/releases/download/0.2.2/libsamplerate-0.2.2.tar.xz 3258da280511d24b49d6b08615bbe824d0cacc9842b0e4caf11c52cf2b043893
fetch FFmpeg-n9.0.2.tar.gz https://github.com/FFmpeg/FFmpeg/archive/refs/tags/n9.0.2.tar.gz 6e374ed621e48faa40639307dff48ba6fe574a509977956d2cce9669b7cc27e9

(
    cd "$build_root/dependencies/openssl-3.5.10"
    ./Configure "$openssl_target" shared no-tests --prefix="$prefix" --libdir=lib \
        "-O3" "-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
    make -j 3
    make install_sw
)
for dependency in opus-1.6.1 libsamplerate-0.2.2; do
    cmake -S "$build_root/dependencies/$dependency" -B "$build_root/dependencies/$dependency-build" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$architecture" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED_LIBS=ON -DBUILD_TESTING=OFF -DLIBSAMPLERATE_EXAMPLES=OFF -DOPUS_BUILD_PROGRAMS=OFF
    cmake --build "$build_root/dependencies/$dependency-build" --parallel 3
    cmake --install "$build_root/dependencies/$dependency-build"
done

printf '%s\n' "$inputs" > "$stamp"
fi
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
set --
if test -n "${SQUADSPEAK_VERSION:-}"; then set -- "-DSQUADSPEAK_VERSION=$SQUADSPEAK_VERSION"; fi
if command -v ccache >/dev/null 2>&1; then
    set -- "$@" -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache
fi
if test -n "$update_public"; then
    set -- "$@" "-DSQUADSPEAK_UPDATE_PUBLIC_KEY=$update_public"
fi
if test -n "${SQUADSPEAK_BUNDLE_ID:-}"; then
    set -- "$@" "-DSQUADSPEAK_BUNDLE_ID=$SQUADSPEAK_BUNDLE_ID"
fi
if test "${SQUADSPEAK_STORE_BUILD:-OFF}" = ON; then
    set -- "$@" -DSQUADSPEAK_STORE_BUILD=ON
fi
cmake -S "$source_root" -B "$build_root/app" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON -DCMAKE_PREFIX_PATH="$qt_prefix;$prefix" \
    -DCMAKE_OSX_ARCHITECTURES="$architecture" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DOPENSSL_ROOT_DIR="$prefix" \
    -DFETCHCONTENT_SOURCE_DIR_FFMPEG="$build_root/dependencies/FFmpeg-n9.0.2" "$@"
cmake --build "$build_root/app" --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-3}"
if command -v ccache >/dev/null 2>&1; then ccache --show-stats; fi
fi
case "$phase" in test|test-core|test-ui|all)
result=0
run_ctest() {
    if test "$phase" = test-ui; then
        mkdir -p "$build_root/app/smoke"
        set -- -R '^channel_controls$'
    elif test "$phase" = test-core; then
        set -- -E "${SQUADSPEAK_CTEST_EXCLUDE:+${SQUADSPEAK_CTEST_EXCLUDE}|}^channel_controls$"
    elif test -n "${SQUADSPEAK_CTEST_EXCLUDE:-}"; then
        set -- -E "$SQUADSPEAK_CTEST_EXCLUDE"
    fi
    # Hosted runners own their audio session. Local test runs stay device-free.
    if test "${GITHUB_ACTIONS:-}" = true; then export SQUADSPEAK_TEST_AUDIO_IO=1; fi
    export CTEST_PARALLEL_LEVEL="${CTEST_PARALLEL_LEVEL:-4}"
    QT_LOGGING_RULES='squadspeak.discovery.debug=true' ctest --parallel "$CTEST_PARALLEL_LEVEL" --test-dir "$build_root/app" --output-on-failure --no-tests=error \
        --output-junit "$build_root/artifacts/ctest.xml" --output-log "$build_root/artifacts/ctest.log" "$@"
}
run_ctest || result=$?
python3 - "$build_root/artifacts/ctest.xml" <<'PY' || echo "::warning::Could not read CTest timings"
import sys
import xml.etree.ElementTree as ET

limits = {"process_deadline": 30, "tray_menu_contract": 60}
for case in ET.parse(sys.argv[1]).iter("testcase"):
    name = case.get("name")
    if name in limits and case.get("status") == "run" and float(case.get("time")) > limits[name]:
        print(f"::warning::{name} took {case.get('time')}s (expected at most {limits[name]}s)")
PY
cp "$build_root/app/Testing/Temporary/LastTest.log" "$build_root/artifacts/test-details.log"
if test -d "$build_root/app/smoke"; then cp -R "$build_root/app/smoke" "$build_root/artifacts/"; fi
test "$result" -eq 0
if test "$phase" = test-ui; then
    exec python3 "$source_root/tests/check_contracts.py" "$build_root/artifacts/test-details.log"
fi
# Keep native memory checks in the same test phase.
# Exclude only two Apple-owned startup allocations. Codec and application
# allocations remain checked, including VideoToolbox's dropped-frame path.
/usr/bin/leaks '-exclude=-[LNProcessInstanceRegistryClient makeXPCConnection]' \
    -exclude=AVControlCenterAudioPreferredMicrophoneModePreferenceKey -atExit -- \
    "$build_root/app/video_tests" roundTripAndQualityChanges \
    > "$build_root/artifacts/video-leaks.log" 2>&1 || result=$?
cat "$build_root/artifacts/video-leaks.log"
# leaks reports its own findings, not the wrapped test's exit status.
if ! grep -Eq '^Totals: [1-9][0-9]* passed, 0 failed, 0 skipped, 0 blacklisted,' "$build_root/artifacts/video-leaks.log"; then
    printf 'The video contract did not pass under native leak instrumentation.\n' >&2
    result=1
fi
if test "$architecture" = x86_64; then
    # Guard pages also catch writes in uninstrumented codec assembly, which
    # AddressSanitizer cannot observe in a prebuilt dependency.
    QT_QPA_PLATFORM=offscreen DYLD_INSERT_LIBRARIES=/usr/lib/libgmalloc.dylib \
        "$build_root/app/video_tests" capturedFrameKeepsQtSurfaceConversion \
        decodedImagesKeepIndependentStorage > "$build_root/artifacts/video-guard.log" 2>&1 || result=$?
    cat "$build_root/artifacts/video-guard.log"
fi
python3 "$source_root/tests/check_contracts.py" "$build_root/artifacts/test-details.log"
test "$result" -eq 0
if test "$phase" = test-core; then
    # Preserve executable permissions and framework symlinks between Intel runners.
    tar -cf "$build_root/artifacts/intel-ui.tar" -C "$build_root" \
        app/CTestTestfile.cmake app/channel_contract_discovered.cmake app/controls_tests \
        app/squad_image_worker app/qt-qml/lib/QtQml.framework app/ffmpeg/lib \
        app/audio-processing/lib dependencies/prefix/lib
fi
;;
esac
if test "$phase" = package || test "$phase" = all; then
# File providers can re-add Finder metadata between cleanup and codesign.
# Stage signed bundles outside synced workspaces; keep only archives/reports.
stage_root=$(mktemp -d "${TMPDIR:-/tmp}/squadspeak-package.XXXXXX")
trap 'rm -rf "$stage_root"' EXIT
if ! cmake --install "$build_root/app" --prefix "$stage_root/install"; then
    # Preserve layout evidence before removing a failed deployment stage.
    for binary in "$build_root/app/squadspeak.app/Contents/MacOS/squadspeak" \
        "$build_root/app/squad_image_worker" \
        "$stage_root/install/squadspeak.app/Contents/MacOS/squadspeak" \
        "$stage_root/install/squadspeak.app/Contents/MacOS/squad_image_worker"; do
        if test -f "$binary"; then
            printf '\n%s\n' "$binary" >> "$build_root/artifacts/deployment-layout.log"
            otool -l "$binary" >> "$build_root/artifacts/deployment-layout.log" 2>&1 || true
        fi
    done
    exit 1
fi
app="$stage_root/install/squadspeak.app"
if test "${MACOS_SIGNING_IDENTITY:--}" != -; then
    keychain=${MACOS_SIGNING_KEYCHAIN:?Missing signing keychain}
    # macdeployqt signs the framework, but not Sparkle's nested executables.
    sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
    for helper in XPCServices/Installer.xpc Autoupdate Updater.app; do
        codesign --force --keychain "$keychain" --sign "$MACOS_SIGNING_IDENTITY" --options runtime --timestamp "$sparkle/$helper"
    done
    codesign --force --keychain "$keychain" --sign "$MACOS_SIGNING_IDENTITY" --options runtime --timestamp \
        --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
    # Qt invokes codesign by name but has no option for a signing keychain.
    mkdir "$stage_root/signing"
    cat > "$stage_root/signing/codesign" <<'SH'
#!/bin/sh
for arg do
    case "$arg" in
        -s|--sign) exec /usr/bin/codesign --keychain "$MACOS_SIGNING_KEYCHAIN" "$@" ;;
    esac
done
exec /usr/bin/codesign "$@"
SH
    chmod 700 "$stage_root/signing/codesign"
    MACOS_SIGNING_KEYCHAIN="$keychain" PATH="$stage_root/signing:$PATH" \
        "$qt_prefix/bin/macdeployqt" "$app" "-sign-for-notarization=$MACOS_SIGNING_IDENTITY"
    # macdeployqt can replace the patched FFmpeg ABI libraries with the Qt SDK
    # copies while scanning multimedia plugins. Restore the tested runtime and
    # sign the final bundle after that mutation.
    for library in avcodec.63 avutil.61 swscale.10 avformat.63 swresample.7; do
        source="$build_root/app/ffmpeg/lib/lib$library.dylib"
        target="$app/Contents/Frameworks/lib$library.dylib"
        test -s "$source"
        cp -f "$source" "$target"
        cmp -s "$source" "$target"
        codesign --force --keychain "$keychain" --sign "$MACOS_SIGNING_IDENTITY" --options runtime --timestamp "$target"
    done
fi
# Sign only the final app here. --deep would also give its microphone access to
# nested helpers. Keep the input outside Resources so macdeployqt cannot apply
# it to every library it deploys. Ad-hoc packages exercise the same capabilities.
set -- --force --sign "${MACOS_SIGNING_IDENTITY:--}" --entitlements "$source_root/scripts/macos.entitlements"
if test "${MACOS_SIGNING_IDENTITY:--}" != -; then
    set -- "$@" --keychain "$keychain" --options runtime --timestamp
fi
codesign "$@" "$app"
python3 "$source_root/tests/check_macos_bundle.py" "$app" \
    --minimum-system "$MACOSX_DEPLOYMENT_TARGET" --architecture "$architecture" --report "$build_root/artifacts/permissions.json" \
    --permissions-only
if test -n "${MACOS_NOTARY_PROFILE:-}"; then
    ditto -c -k --sequesterRsrc --keepParent "$app" "$stage_root/notarization.zip"
    report="$build_root/artifacts/notarization.json"
    xcrun notarytool submit "$stage_root/notarization.zip" --keychain-profile "$MACOS_NOTARY_PROFILE" \
        --keychain "$keychain" --wait --timeout 15m --output-format json > "$report"
    submission=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["id"])' "$report")
    xcrun notarytool log "$submission" --keychain-profile "$MACOS_NOTARY_PROFILE" \
        --keychain "$keychain" "$build_root/artifacts/notarization-log.json"
    cat "$build_root/artifacts/notarization-log.json"
    python3 - "$report" <<'PYNOTARY'
import json, sys
status = json.load(open(sys.argv[1]))["status"]
if status != "Accepted":
    raise SystemExit("Notarization was not accepted: " + str(status))
PYNOTARY
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
fi
python3 "$source_root/tests/check_macos_bundle.py" "$stage_root/install/squadspeak.app" \
    --minimum-system "$MACOSX_DEPLOYMENT_TARGET" --architecture "$architecture" --report "$build_root/artifacts/bundle.json" \
    --qml-reference "$build_root/app/qt-qml/lib/QtQml.framework/Versions/A/QtQml"
ditto -c -k --sequesterRsrc --keepParent "$stage_root/install/squadspeak.app" \
    "$build_root/artifacts/squadspeak-macos-$architecture.zip"
mkdir -p "$stage_root/unpacked"
ditto -x -k "$build_root/artifacts/squadspeak-macos-$architecture.zip" "$stage_root/unpacked"
python3 "$source_root/tests/check_macos_bundle.py" "$stage_root/unpacked/squadspeak.app" \
    --minimum-system "$MACOSX_DEPLOYMENT_TARGET" --architecture "$architecture" --report "$build_root/artifacts/archive.json" \
    --qml-reference "$build_root/app/qt-qml/lib/QtQml.framework/Versions/A/QtQml"
if test "${SIGN_UPDATES:-false}" = true; then
    printf '%s' "$update_seed" | python3 -I -c '
import base64, subprocess, sys
seed = base64.b64decode(sys.stdin.buffer.read().strip(), validate=True)
der = bytes.fromhex("302e020100300506032b657004220420") + seed
pub = subprocess.check_output([sys.argv[1], "pkey", "-inform", "DER", "-pubout", "-outform", "DER"], input=der)
if len(seed) != 32 or base64.b64encode(pub[-32:]).decode() != sys.argv[2]:
    raise SystemExit("Update private/public key mismatch")
' "$prefix/bin/openssl" "$update_public"
    sign_update() {
        printf '%s' "$update_seed" | "$build_root/app/_deps/sparkle-src/bin/sign_update" --ed-key-file - "$@"
    }
    archive="$build_root/artifacts/squadspeak-macos-$architecture.zip"
    signature=$(sign_update -p "$archive")
    sign_update --verify "$archive" "$signature"
    case "$architecture" in arm64) flag=arm ;; x86_64) flag=x86 ;; esac
    set --
    if test "${SQUADSPEAK_PREFLIGHT:-false}" = true; then set -- --preflight; fi
    python3 "$source_root/cmake/build_appcasts.py" --version "$SQUADSPEAK_VERSION" \
        --repository YunaBraska/SquadSpeak --output-dir "$build_root/artifacts" \
        --public-key "$update_public" "--$flag-archive" "$archive" "--$flag-signature" "$signature" "$@"
    feed="$build_root/artifacts/appcast-macos-$architecture.xml"
    sign_update "$feed"
    sign_update --verify "$feed"
fi
fi
