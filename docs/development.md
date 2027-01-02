# Development

[Product requirements](specs/voice-chat.md), [feature status](roadmap.md), [avatar production](specs/avatars.md) and [App Review preparation](app-review.md) are the project references. The README is for people using the app.

## Translations

Each language has one Qt Linguist catalog in `ui/i18n/squadspeak_<code>.ts` and
Apple permission text in `<code>.lproj/InfoPlist.strings`. Catalogs drive the
language menu and bundled resources. Do not add a parallel language registry.
The required language set is fixed in the specification and session contract.

Correct the translation rather than its English source key. Keep `%1`, `%2`
and `%n` placeholders, literal configuration values such as `true`/`false`,
URLs and keyboard names intact. A low cut removes bass; a high cut removes
treble. Microphone gain means amplification, and PTT keys are keyboard controls,
not license or encryption keys. Check mute/unmute action polarity explicitly.

Run `translation_sources` and `session_contract` after rebuilding. The former
compares catalogs with Qt's source extraction; the latter checks the promised
languages, complete compiled translations, placeholders and persistence.
`channel_controls` also checks language switching and compact/RTL layouts.
Technical checks cannot certify natural wording; report corrections through
the repository issue tracker with the language, screen and suggested wording.

Desktop command-line help and startup diagnostics use the saved profile language.
Help does not start services or acquire a profile lock. Invalid saved fields name
their stable JSON key; unreadable JSON or an invalid language uses English at
startup because no usable language preference is available. Profile files are
never repaired or overwritten after a failed load.
An unavailable device identity keeps its diagnostic visible. Retry loads the
same credential-store entry without replacing identities or approvals.

Keep the profile path and the `SquadSpeak` device-identity keychain namespace
stable across versions. Profile slots are separate entries in that namespace,
not separate vaults. Keep secrets out of preference JSON. Use flat, optional
preference keys with defaults. Read a renamed field's legacy key only when the
canonical key is absent. Changing one setting must preserve unknown fields
from a compatible newer version. Invalid loads and failed saves must leave
the original profile intact.

## Chat persistence

Default profile paths come from `QStandardPaths::AppConfigLocation` on each OS;
`--settings-file` overrides `SQUADSPEAK_SETTINGS_FILE`, which overrides the default profile.
Desktop and headless use the same server runtime, profile lock and device identity. With no override, both use the `audio.ini` prefix. An existing standalone `server` store is used in place when it is the only one. When both stores exist, select one explicitly with `--settings-file`. They are never merged. Desktop audio preferences stay in their own file. Both modes also accept `--identity-file` for installations using a dedicated identity file.
The macOS A/B test bundles keep their isolated profile in `LSEnvironment`, so
Finder and permission-triggered restarts retain it without command-line arguments.
Host history uses
`<profile>.channel.json.chat.sqlite` and encrypted image blobs beside it in
`<profile>.channel.json.chat.images`. Test fixtures may use a different profile suffix.

Message text, names, avatars and receipts are authenticated ciphertext. SQLite
indexes contain sequence numbers, UTC creation/expiry times, image hashes and
keyed lookup tokens; the entire database file is not opaque ciphertext. Database
transactions finish before delivery is acknowledged. Pages remain bounded to
40 messages/40 KiB; the desktop keeps at most 160 messages/512 KiB in memory.
Expired content is hidden immediately and reclaimed in bounded maintenance
batches. The old encrypted JSON file migrates atomically and is removed only
after commit. Older binaries cannot read the new storage format.

Free hosts select 24h/7d/30d; Supporter adds 90d/180d/360d through Channel Info,
`--message-ttl`, `SQUADSPEAK_MESSAGE_TTL`, `messageTtl` or the JSON `configure`
command. Readers need no pass. An inactive pass limits new messages to 30 days
without shortening old receipts. Times use UTC epoch milliseconds; only the
chat timestamp display follows the user's system timezone.

Private conversations use the same history store and paging under
`<profile>.channel.json.private/<conversation>.sqlite`. Their physical host and
sorted peer identities determine the conversation ID. Signed CMS envelopes
bind content to that host, conversation, sender and request. OpenSSL uses
RSA-OAEP/SHA-256 and AES-256-GCM. Only the two peer identities receive content
keys. The relay retains routing and expiry metadata. This is not a forward
secrecy protocol. Losing a peer identity loses its ability to read old content.

Private attachments use the existing image decoder before encryption and again
for validation at the recipient. Remote control reads the target's validated
cache. No private key is exported. The independent host-wide TTL is configured
through the Messages menu, `--private-message-ttl`,
`SQUADSPEAK_PRIVATE_MESSAGE_TTL`, `privateMessageTtl` or `privateLifetimeDays`.
Headless relays private messages without becoming a participant.
Conversation visibility comes from committed history, not from a second permission-file
write. Maintenance revisits persisted private histories in bounded passes after restart,
including histories no longer in the open-database cache.
App-owned histories fail immediately on a database lock so storage contention cannot
pause the UI/network event loop. The existing error and message-retry paths retain
the draft. Independent background writers keep their bounded lock wait.

## Mumble client tests

Mumble uses the same Rust static bridge, Opus encoder, playback mixer and external
channel UI as TeamSpeak. The UDP cipher is the corrected upstream Mumble source
under `src/teamspeak_bridge/mumble-crypt/`. Its existing regression tests run as
`mumble_crypt`. Do not enable the `mumble-protocol` crate's older cipher.

Run the real-server suite locally with either `mumble-server` installed or Docker
running. It binds only to loopback, creates disposable credentials and removes
its server and data afterwards. Audio is synthetic and never reaches a device.

```sh
cmake --build build/native-audio --target mumble_tests mumble_crypt_tests
python3 tests/mumble_server.py build/native-audio/mumble_tests
```

Linux CI installs the real server and enables `SQUADSPEAK_MUMBLE_E2E` for CTest.
The suite verifies authentication, saved identity and access tokens, nested
channels, independent-peer channel/private messaging, PTT, mute, encrypted UDP
and TLS voice transport, variable Opus duration and graceful disconnect. The UDP
comparison crosses a complete encryption nonce-byte cycle and checks every
captured Opus packet without transcoding. Mumble 1.5 uses protobuf voice framing,
while older servers retain their negotiated legacy framing.
The server's test-only connection and message burst allowances permit rapid
isolated setup. They do not alter production client limits or permissions.

## TeamSpeak build and tests

The C++ app links a pinned Rust static library for TeamSpeak and Mumble. Install
stable Rust using rustup and install the host's
Protobuf compiler (`brew install protobuf`, `apt install protobuf-compiler` or
`choco install protoc`). `protoc` is needed only at build time, including mobile
cross-compilation. CMake uses the existing Opus dependency.
For cross-compilation, first install the matching Rust target with `rustup target add`
(`aarch64-apple-ios-sim`, `aarch64-apple-ios`, `aarch64-linux-android` or
`x86_64-linux-android`). Keep the selected C++ and Rust architectures identical.
Python source packaging requires Python 3.11 or newer.

`teamspeak_contract` covers the public C++ boundary without external servers.
`teamspeak_bridge` tests the real Rust ABI and bounded queues. Live verification
is deliberately opt-in and reuses two identities. `identity_import` tests the real
INI parser, encrypted storage, confirmation, cancellation, replacement, failed
saves and restart using synthetic keys. The profile UI test exercises the same
import entrypoints. Personal identity exports must never become test fixtures.

Live verification:

```sh
cmake --build build/native-release-sdk --target teamspeak_live
build/native-release-sdk/teamspeak_live SERVER --state-dir build/ts3-test --channel CHANNEL_ID
```

Use a server you control and an empty channel. The test sends private/channel text
and a short synthetic tone, never opens the microphone or speaker, and stops if
unexpected listeners appear. `--observer NAME` permits one explicitly consenting
listener and suppresses the channel text. Test identities stay in `--state-dir`
for reuse. Do not run this against arbitrary public servers or use a personal
identity export. Ordinary CI never connects to a public TS3 server.
Add `--reconnect` to interrupt only the test clients' UDP traffic and verify
automatic recovery, preserved mute state and message delivery after reconnect.
Add `--text-only` when testing a channel without speaking permission. Recovery
waits for both authenticated connections and their complete participant lists.

Cargo.lock pins registry sources and the ReSpeak revision. The dependency source
archive includes their exact source tarballs and checksums. Refresh bundled notices
after a Cargo dependency change. Desktop packaging copies the standard library
notices from the compiler automatically:

```sh
python3 cmake/build_sources.py --rust-notices --output docs/third-party/RUST-NOTICES.txt
```

## Build and test

The app uses C++20, Qt 6.12.1 with Multimedia, Quick, Sql (QSQLITE) and LinguistTools, OpenSSL 3, Opus and libsamplerate. Paired RNNoise source/model pins use its smaller local model. Extraction-time timestamps make dependency upgrades rebuild matching objects. Other pinned sources supply QtKeychain and WebRTC Audio Processing 2.1 with static Abseil 20240722.0. Pinned libdatachannel and its bundled dependencies supply encrypted UDP media. CMake, Ninja and Meson are build tools; Meson uses the audio library's upstream source lists. Radio requires Qt Multimedia's FFmpeg backend; the Darwin backend alone cannot provide `QAudioBufferOutput`. The video codec libraries must match the selected Qt multimedia kit.

Voice capture runs one RNNoise analysis while both filtered channels have identical histories. On the first difference, the mixer copies the current state before processing either channel and keeps both paths independent until reset. The pinned RNNoise build uses inline history and pointers to immutable built-in model data. Before upgrading, check this assumption in `denoise.c` and `rnn.h`. Run `mixer_contract`, including `suppressionPreservesChannelHistoryWhenMonoBecomesStereo`. If the state gains owned pointers or self-references, use separate analyses from the start until a supported clone is available.

Qt 6.10 provides the public foreign-window capture constructor used to associate
Windows windows with their owning process. The package keeps Windows 10 support
(version 1903 or newer). Qt 6.11 supports
[Windows 10](https://doc.qt.io/qt-6.12/windows.html); the later 1903 floor comes
from the app's [UTF-8 process manifest](https://learn.microsoft.com/en-us/windows/apps/design/globalizing/use-utf8-code-page).
Screen audio requires Windows 11 or Server 2022 (build 20348), the minimum for Microsoft's
[process-loopback API](https://learn.microsoft.com/en-us/samples/microsoft/windows-classic-samples/applicationloopbackaudio-sample/).
Window audio includes only the selected process tree; full-screen audio excludes
SquadSpeak itself. Older systems keep screen video and ordinary voice/audio.
Native CI uses Server 2022. [GitHub's standard runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
do not include Windows 10, so those results do not certify a Windows 10 runtime.
The native audio test requires a working render endpoint, physical or virtual.
The GitHub-hosted Windows job provisions VB-CABLE with `tests/windows-audio.ps1`
before building. It verifies the pinned official archive, the catalog signature
and kernel-signing coverage of the driver and INF. It does not disable signature
enforcement or modify trusted certificate stores. This setup refuses non-hosted
machines and is never included in SquadSpeak packages. VB-CABLE is
[donationware](https://vb-audio.com/Services/licensing.htm), evaluated here as CI
equipment; it is not a dependency for app users.

Linux application audio uses libpulse and X11 window/process metadata. It monitors
individual matching output streams, including current child processes, and never
silently substitutes a whole-output monitor for a selected window. Stream changes
are reconciled through Pulse subscriptions. When the window owner is unavailable,
the UI offers an initially disabled `Computer audio` option. Enabling it explicitly
shares the output mix. Losing an already selected app never widens its scope.
The native Wayland fixture verifies monitor video and explicit computer audio
through an isolated wlr portal; the X11 two-tone fixture verifies application
isolation against both PulseAudio and PipeWire-Pulse. This does not certify
every compositor or containerized application. The current Qt Wayland picker
offers monitors only; window selection remains unavailable there.

```sh
cmake -S . -B build/local -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON
cmake --build build/local --parallel 4
ctest --test-dir build/local --parallel 2 --output-on-failure
```

Headless subprocess tests isolate shared account storage as well as server
settings. macOS uses a temporary `CFFIXED_USER_HOME`, Linux a temporary
`XDG_CONFIG_HOME`. A child-process check verifies the effective path before
starting servers. On Windows, use a separate test account without a personal
Supporter login. The suite refuses to start when that account has a saved login.
GitHub Actions runners already use disposable accounts.

During development, build and run the affected contract first. CTest entries
are suites: Qt expands their data rows inside one process, not one build per
row. For example, a history change can use:

```sh
cmake --build build/local --target chat_history_tests --parallel 4
ctest --test-dir build/local -R '^chat_history_contract$' --output-on-failure
```

Use `ctest --test-dir build/local -N` to list suites; Qt test executables accept
`-functions` and `function:data-row` to select a regression. Then run the
affected integration suites before the full release matrix. CLI subprocess,
malformed-protocol, codec-lifetime and DPI checks prove different behavior;
a passing end-to-end smoke test does not replace them. CI caches the pinned Qt
SDK on Windows and macOS, plus compiled dependency and compiler caches. Final
linking and tests run on every build. CTest has four scheduler slots. Each of
the two heavy offline audio suites reserves two slots, allowing them to overlap
without four competing encoders. They process recorded PCM with virtual audio
time and write separate reports. Intel macOS retains exclusive execution for
both because concurrent encoding increased their runtime on the hosted runner.
A cold Intel build and all tests can exceed the 135-minute build job. Hosted
Intel runs `test-core` there and runs `test-ui` on a second Intel runner using
the same binaries and CTest inventory from the build report. Both jobs must
pass. Local `test` and Apple silicon still run the complete suite in one job.
Native loopback capture, video timing and load checks run alone. Windows
reserves two slots for the native UI suite so independent non-UI contracts
can overlap it. The startup watchdog runs alone. Desktop fixtures, including
tray and UI checks, share a resource lock. On macOS, a passing startup suite over 30 seconds or
tray suite over 60 seconds produces a warning. A missing signal, a hung child
process or a failed assertion still fails the test.
Windows also caches its installed OpenSSL/Opus/libsamplerate prefix, keyed by
compiler, SDK and build-script inputs. CI checks preparation and reuse before
building the app; incompatible or incomplete prefixes fail explicitly.

`LocalChannel` retains the public API and connection ownership. Its discovery
member owns multicast membership, scan sockets and cancellation. Chat/image and
remote-control handlers live in separate implementation files and share the
same framing, validation and peer state; there is no second protocol model.

For macOS, install CMake, Ninja, pkg-config and Python. The prepare phase
installs missing tools (Meson, protoc and Intel NASM) in the build directory.
The reproducible package path builds deployment-compatible audio, TLS and FFmpeg libraries.
FFmpeg 9.0.2 includes VideoToolbox dropped-frame and failed-initialization
cleanup recorded in `cmake/Dependencies.cmake`. Build-tree tests and the installed
Qt multimedia plugin use the same patched runtime; package checks reject duplicate
or unpatched copies.
Keep dependency compiler settings in that file or its dependency modules so CI
can reuse native libraries when only application code, tests or versions change.

```sh
sh tests/macos-ci.sh /path/to/Qt/6.12.1/macos build/macos-ci prepare
sh tests/macos-ci.sh /path/to/Qt/6.12.1/macos build/macos-ci
```

For Windows x86_64, use an MSVC 2022 developer shell and the Qt 6.12.1
`win64_msvc2022_64` kit, with CMake, Ninja, Meson, Python 3.12 or newer, Perl,
the pinned NASM 3.2.0 package (upstream binary 3.02) and Git Bash available.
The CI job installs and verifies that package before configuring OpenSSL so its
optimized assembly remains enabled:

```powershell
./tests/windows-ci.ps1 -QtRoot C:/Qt/6.12.1/msvc2022_64 -BuildRoot build/windows-ci
```

The script builds pinned audio/TLS dependencies and derives import libraries
from Qt's own FFmpeg DLLs. Its packaged smoke checks remove build directories
from `PATH`; the existing headless subprocess test targets the installed app
through `SQUAD_TEST_APP`. The archive includes Microsoft's official Visual C++
Redistributable installer, whose presence and Microsoft signature are checked.
Users run it once before the app; the CI runner already has that runtime, so its
start check alone cannot prove installation on a bare Windows system.
The Windows application manifest requests a UTF-8
process codepage for Qt help and diagnostics; packaged checks cover German,
Japanese and Arabic output. Windows runs the full CTest suite, including the UI
and audio corpus, and preserves its JUnit report. The hosted job remains the required platform proof,
not the existence of this script.

The Linux runtime image and Snap packages with bundled Qt use the native libraries in `cmake/linux-runtime.txt`. Linux release builds run `snap/prepare.sh` against the new archive before the installed application tests. The separate Snap workflow installs a published release.

For Linux, `tests/linux.Dockerfile`, `tests/linux-qt.sh` and `tests/linux-ci.sh` define the same isolated dependency, virtual-audio and Secret Service environment used by CI. Run `release`, `store` or `sanitizers`; mount the checkout read-only at `/source` and a writable artifact directory at `/output`. Release and sanitizer capture tests additionally need Docker's `--device /dev/fuse --cap-add SYS_ADMIN --security-opt apparmor=unconfined` for the real desktop portal's private document mount. The default Docker AppArmor profile denies that mount even with the device and capability. Use a disposable Linux runner; Store and runtime-only package checks do not require these privileges. `tests/discovery-network.sh` additionally exercises independent network namespaces.

A local `sanitizers` run covers all contracts. Hosted Linux splits the same run between `sanitizers-core` (all CTest entries except `channel_controls`, plus capture and discovery) and `sanitizers-ui` (the complete Qt Quick room and game suite, repeated chat checks and the missing microphone case). Both jobs are required. The UI job needs no portal mount privileges.

Linux uses the official Qt 6.12.1 ARM64 or x86_64 SDK and the FFmpeg 9.0.2 runtime supplied by Qt. `tests/linux-qt.sh` installs the SDK and generates matching native FFmpeg headers from the checksum-pinned source in `cmake/source_archives.json`. The CMake SDK prefix is `<output>/sdk`. The package includes the Qt libraries, QML imports, X11/Wayland and XDG portal plugins, QSQLITE, FFmpeg and ICU. OpenSSL, Opus, libsamplerate, PulseAudio, PipeWire, fonts and other native system libraries come from Ubuntu. Screen capture on Wayland uses the compositor's ScreenCast portal.

CMake rebuilds Multimedia against the exact Qt SDK with `qt-wayland.patch`. It preserves request-path isolation, cancellation and session cleanup, avoids dynamic portal introspection and retains PipeWire capture and FFmpeg configuration. Qt 6.12.1 includes the formerly backported NTLM, HTTP/2, JIT accumulator and allocation corrections. All desktop builds apply `qt-qml-runtime.patch` and [the QML reparenting correction](https://github.com/qt/qtdeclarative/commit/7b661c13bacb528f94acbc3159c6f72ef0a11993) in `qt-qml-reparent.patch` to the exact QtDeclarative 6.12.1 source. `qt_runtime_contract` tests both collector regressions against the rebuilt Qml library. UI tests lower the JIT threshold and collect garbage frequently. Linux CI repeats Markdown/theme cases 20 times and stops on the first failure.

The Docker `runtime` stage has no Qt SDK or development packages. CI extracts the archive as a non-root user, checks the Qt/FFmpeg closure including the dynamically loaded plugins, and exercises GUI, image-worker and repeated headless entrypoints. The package uses the selected Linux SDK's SPDX records. Qt deployment copies the runtime dependencies and QML imports into the archive, and CMake replaces the deployed Multimedia and Qml libraries with their patched builds using relative runtime paths.

Linux packages use system fonts. Install `fonts-noto-core` and `fonts-noto-cjk`
alongside the runtime libraries to cover the offered scripts. The language-switch
test checks shaped glyphs for language names and settings tabs, including font
fallback; it does not certify every ligature or natural wording.

Native notification tests must use an isolated package or desktop identity. Android tests grant `POST_NOTIFICATIONS` only to `app.squadspeak.androidnotificationtests`, then check the real channel, silent payload and disabled-channel suppression. They do not change the normal app permission. Windows tests verify the shortcut target and application ID, compare the permission with WinRT and exercise delivery when enabled. If WinRT independently reports a missing notifier (0x80070490), only a verified elevated process may pass the unavailable-service case. This does not prove delivery on a standard desktop. The tests remove their own shortcut, per-user notification identity and toast history. Linux tests start a separate D-Bus session, leaving the user's notification service untouched.

Tests use isolated identities, local TLS/HTTP servers and synthetic media. They do not need a purchase account or access to a real microphone. Native permission prompts, device drivers, external radio uptime and subjective listening quality still need separate platform evidence.

On macOS, the controls test binary rejects microphone and playback requests
before opening a device. Tests requiring a real device report a skip. For a
dedicated audio run, use `SQUADSPEAK_TEST_AUDIO_IO=1 ctest --test-dir BUILD -j1 -R '^(native_audio_output|native_notification_.*|audio_controls|channel_controls)$'`.
The macOS CI runner opts in automatically. The application does not read this flag.

The desktop `channel_controls` test uses Qt's function list to distribute
offscreen journeys across up to four processes. Each keeps its data rows
together and writes reports and screenshots to `BUILD/smoke/channel-*`.
Set `CTEST_PARALLEL_LEVEL=1` to reproduce a single-process run. Native
Windows tests always share one desktop and run sequentially.

Desktop CI checks the raw Qt logs with `tests/check_contracts.py`. Unexpected
skips fail the job, including missing audio devices. Store builds report
Supporter-only scenarios separately. Both editions keep the same checks for
the free features. Live Office image and weather checks require explicit
`SQUAD_TEST_OFFICE_ONLINE=1`. The external voice journeys require an isolated
`SQUAD_SHOWCASE_MUMBLE_ENDPOINT` with `SQUAD_SHOWCASE_MUMBLE_PASSWORD` or
`SQUAD_SHOWCASE_TEAMSPEAK_ENDPOINT` with its corresponding password. Enabling
a service makes skipping its checks a failure. The separate Linux Mumble
contract uses a disposable loopback server.

### Device checks with limited human time

The maintainer runs and diagnoses automation before asking someone to test.
Use the existing suites, not another manual chat/kick/ban checklist:

| Evidence | Unattended entrypoint | Human task left |
| --- | --- | --- |
| Admission, history, moderation, remote control and compatible protocol extensions | `channel_contract`, `headless_contract`, `channel_controls` | None for these deterministic contracts |
| Capture scope, audio isolation, source loss and restart | `capture_contract` on Windows/Linux; opt-in `capture_tests` on macOS | One-time macOS consent when needed |
| Noise, speech retention, clipping, echo drift and double-talk models | `audio_contract`, `mixer_contract`, `audio_corpus` | Short listening observation on the actual microphone/headset; simulated acoustics do not certify a room |
| Discovery changes, loss, quality adaptation, media load and lifetime | `discovery-network.sh`, media/channel/video contracts and the longer runs below | None for synthetic load/impairment; do not ask someone to create 64 clients |
| Packaged startup, native backends and leaks | Native CI, runtime-only package checks, sanitizers and leak probes | Windows 10 startup on an available PC; Server 2022 is not Windows 10 |
| Chat sound routing and notifications | `desktop_notifications`, `linux_notifications` (isolated D-Bus service), `windows_notifications` (native registration and toast history), `android_notifications` (isolated installed package), channel/UI/PCM contracts and external-provider chat ingress | Windows toast history and banner presentation in a standard user session, Focus/DND behavior |

On macOS, prepare two isolated copies with `tests/prepare_two_apps.py`. Launch
each installed `.app` through Finder or `/usr/bin/open`, as the generated launcher
does. Running `Contents/MacOS/squadspeak` directly from a development process can
attribute microphone access to that parent, even when SquadSpeak's own permission
is enabled. Check the TCC attribution and real input levels before resetting any
permission. Local-network checks also need the installed LaunchServices app:
Terminal-launched processes can bypass macOS local-network privacy. Verify actual
discovery traffic even when the permission switch is on. Keep any permission
renewal limited to the approved test copies. Apple recommends Apple-issued signing
for reliable local-network identity in [TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

For a virtual-audio comparison, record the unchanged input alongside the receiving
app while every test app is active. Validate it against the source before rating
filters, codecs or playback. A clean standalone loopback or zero callback error
flags do not establish a clean shared-device path. Reject corrupted input runs.

Run native UI tests separately from manual interaction so window activation is not
stolen by another app. Join the copies to one test channel before handing over. For a Windows visit without a
maintainer present, use the standalone kit below. A captures the microphone,
B plays through headphones; both start muted and deafened. Do not reset working
OS permissions or touch the person's normal profile. The maintainer handles
builds, packet measurements and log analysis. Allow initial installation and
setup time separately from the three-minute listening/device observation.

Generate the offline German handoff with the exact source checkout and build
being supplied. The tester needs only a browser, chooses an outcome per step
and downloads one JSON file. Nothing is uploaded or recorded by the page:

```sh
python3 tests/acceptance.py --platform macos \
  --setup 'Exact OS version / computer model / microphone / headphones' \
  --build '<tested commit and package version>' \
  --runtime '<verified compiler, Qt, codec versions and build preset>' \
  --junit /path/to/ctest.xml --output build/device-check/mac.html
```

Use `--platform windows` for the short PC visit; it adds package startup and
omits Apple notifications. The tester can enter the actual Windows version,
microphone and headset in the page before evaluating checks. Editing that field
resets observations, so results cannot silently migrate to a different setup.
No headset means a blocked device-change observation, not a failed application
or a request to buy hardware. A problem needs only a short note about the step;
the maintainer investigates it before requesting another attempt.

#### Windows delivery without on-site help

1. Freeze the candidate revision and the existing release criteria. Run Windows
   CI before the visit. A green older commit does not certify local edits; the
   hosted runner is Windows Server 2022, not a Windows 10 hardware substitute.
2. The Windows job prepares `squadspeak-windows-device-test.zip` in the
   `release-windows-x86_64` workflow artifact. It contains the packaged app, its
   runtime DLLs, Microsoft's runtime installer, `device-test/Start.cmd`, two
   isolated profiles and `device-test/Check.html`. The regular release ZIP stays
   unchanged. CI runs the same launcher with `--smoke-test`, checking both
   profiles through the packaged executable without opening microphones.
3. Download and unpack the workflow artifact on the Mac before the visit. Verify
   the successful run's revision and take its inner device-test ZIP on USB or
   another normal file-transfer medium. The tester should not need GitHub
   authentication, Python, PowerShell setup, Qt or a compiler. Do not substitute
   the older private release draft for the verified candidate.
4. On Windows, extract the whole inner ZIP and double-click
   `device-test/Start.cmd`. The page explains local joining via `127.0.0.1:48764`,
   approval, headphone routing, the short hearing check and saving the result.
   This loopback setup avoids discovery variability for the listening check;
   it is not LAN discovery evidence. The tester stops at a failure and brings
   the JSON receipt plus a screenshot or the two `app.log` files. Never request
   the profile directories: they contain device identities. Both apps are
   closed through their tray menus with `Quit`; closing a window is not quitting.

To prepare the same kit locally from an already extracted Windows package:

```sh
python3 tests/acceptance.py --platform windows --setup '' \
  --build '<exact package revision>' --runtime '<verified build identity>' \
  --junit /path/to/windows-ctest.xml \
  --windows-package /path/to/extracted-package \
  --output build/device-check/windows.html
```

The generator refuses to overwrite an existing `device-test` directory. Kits
start quiet only on first use; subsequent starts restore their last audio state,
as the app normally does. The instructions require checking the switches before
another listening attempt. A blocked executable is recorded, not worked around
by disabling Windows security. Missing C++ runtime uses the bundled signed
installer. Subjective failures do not become requests for weekend debugging.

The HTML file is an offline instruction/result sheet, not an app frontend.
SquadSpeak remains native C++/Qt. The report's own tests only verify preparation
and evidence handling; they are not application acceptance. Keep the candidate
fixed while evaluating it, fix observed regressions with a reproducing test,
and rerun affected automation before handing over a replacement. Do not reopen
unrelated features or require repeated human checks after documentation changes.

Keep the downloaded receipt privately with the release evidence, then pass it
as `--previous /path/to/squadspeak-device-check.json` when preparing the next
check. Matching setup, verified runtime identity, instructions and affected
source hashes retain the original outcome, time and tested build. Documentation
changes do not require another hearing test. Build inputs, shared UI/protocol
code and unclassified runtime files conservatively invalidate all observations;
known subsystem changes invalidate their checks. Missing runtime identity
disables reuse. Review this mapping when moving responsibilities between files.
This is traceability of human observations, not binary attestation or a cached
release gate. The maintainer must match the supplied binary to the checkout and
update the runtime identity for compiler, dependency or build-option changes.

The page distinguishes pending, passed, failed and blocked checks. It preserves
partial work through the downloaded receipt; it does not persist notes in the
browser. Provided JUnit results show failed/skipped cases, including nested Qt
skips, and identify their source file hashes. They are not assumed to be a full
matrix. Never promote one headset observation to Bluetooth/room certification.
Full acoustic echo/double-talk evidence is still separate; prepare one bounded
session and keep usable evidence instead of repeating a broad manual checklist
after every unrelated change. A/V timing and sustained performance remain
automated engineering work, not subjective user checkboxes.

The existing media contracts also support longer runs without retaining all
received packets. Run them directly so a normal CTest timeout does not cut a
soak short:

```sh
SQUAD_SOAK_SECONDS=300 QTEST_FUNCTION_TIMEOUT=600000 build/local/channel_tests sixtyFourClientsHaveOneConsistentRosterAndAudioFanout
SQUAD_SOAK_SECONDS=10 SQUAD_SOAK_SPEAKERS=64 build/local/channel_tests sixtyFourClientsHaveOneConsistentRosterAndAudioFanout
SQUAD_VIDEO_SOAK_SECONDS=120 build/local/video_tests roundTripAndQualityChanges:native-rgb
```

Audio accepts 2-1800 seconds. Video accepts 0-1800, where zero keeps the normal
short test. Audio uses 64 clients and four simultaneous senders by default.
`SQUAD_SOAK_SPEAKERS` accepts 2 up to the selected client count to measure greater overlap.
`SQUAD_SOAK_CLIENTS` accepts 8-256. Eight clients provide a smaller control
for distinguishing simultaneous-speaker load from distribution to many listeners.
Use `SQUAD_SOAK_PACING=delivery` to check complete delivery independently
of real-time capacity. The source waits for every listener and at least 20 ms
between frames. Each wait, including the final drain, has a 30-second deadline.
The test requires every packet, checks the source bindings and decodes audio.

Hosted macOS runners exclude the multi-process audio fanout, admission beyond
64 clients and 64-viewer video tests. The environment defaults in
[verify.yml](../.github/workflows/verify.yml) do not run excluded tests.
The Linux matrix runs these scale tests. On macOS, run the commands above
locally when evaluating fanout.
Set `QTEST_FUNCTION_TIMEOUT` above the requested duration plus setup
and teardown; Qt Test otherwise stops each function after 300 seconds.
Video extends the first 4K phase to 30 frames per requested second,
then checks quality changes and recovery. It reports actual elapsed time,
encoded bytes, codec and processing time, so a slow encoder is not reported as
30 fps. Use external process sampling for CPU/RSS. The video fixture combines
sender and receivers in one process. Audio runs its host in a separate process
so simulated clients do not share the host's global sender. Neither fixture
measures acoustic latency.

The audio test checks delivery per listener (at least 95%) and 90% real-time playout in
uninstrumented builds with the default `SQUAD_SOAK_PACING=realtime`, both with
normal scheduling and 45 ms delays to capture
and playback callbacks. Network processing continues during those delays.
Its source follows elapsed sample time. Its simulated output matches the app's
80 ms sink and 10 ms refill cadence, with underruns counted rather than hidden.
AddressSanitizer builds send the same packet count from the same speakers, but
wait for each frame's fanout before sending the next. The same 30-second wait
limit applies. Each listener must receive at least 95% of packets and produce
non-silent output. These runs do not establish real-time capacity.
The 64-viewer test checks 1080p frame delivery and decoding, then isolates a
delayed connection at the lowest video tier on every build. This permits the
shared runner to adapt honestly when its own CPU cannot sustain 30 fps.

`ctest --test-dir build -R '^license_contract$' --output-on-failure` runs
Supporter sign-in and eligibility through a local HTTPS GitHub fixture. It drives
the production controller with a mutable synthetic payment ledger and a controlled
UTC clock. No purchase, GitHub account, keychain prompt or live provider is needed.
Cases cover multiple payments to one tier, pagination, refunds, token rotation,
rate limits, offline expiry, account changes, encrypted persistence and the real
headless command path. UI cases in `channel_controls` cover the About controls.
The fixture does not prove that GitHub exposes every future settlement/refund
exactly like its documented activity schema.

Direct builds use the public `SQUADSPEAK_GITHUB_CLIENT_ID` from CMake. Device flow
requires `read:user`, not a client secret or repository write access. The owner,
recipient database ID and one-time tier ID live in `License::distributionProduct`.
The production query reads the canonical repository's `HEAD:CONTRIBUTORS.md`.
Only a Markdown table row whose first cell is the authenticated numeric GitHub
account ID grants the maintainer exemption. Local files, forks and display names
do not grant it. Review changes to that file as access changes.

On a Mac with Screen Recording permission, run the opt-in capture test:

```sh
build/local/capture_tests.app/Contents/MacOS/capture_tests
```

It opens two independent application windows, plays distinct quiet test tones,
captures each selected window, and sends image and audio to an authenticated
local receiver. It verifies application isolation, playback restart, audio
toggling, revocation/restart and source disappearance. It does not capture the
microphone. CTest deliberately does not run this macOS hardware test on unattended runners without OS consent.
Windows and Linux run the same fixture as `capture_contract`. A working audio
render endpoint is required, including for Windows process loopback. Linux CI
provides an isolated PulseAudio null sink, Xvfb and an owned Openbox session.
A separate unprivileged PipeWire session also runs X11 repetitions and a headless
Sway desktop with the real ScreenCast portal. Its sole output contains only test
windows; automatic selection is confined to this fixture. The Wayland gate checks
initially disabled computer audio, external-audio delivery, exclusion of the
sender's own process tree, disable/restart and entitlement revocation.
These are test-only dependencies. Store builds omit this Supporter contract.
The fixture pins wlr portal 0.8.4: Ubuntu's 0.8.1 omits readable buffer flags
required by PipeWire 1.6, causing capture clients to crash. The upstream
[buffer-flags fix](https://github.com/emersion/xdg-desktop-portal-wlr/commit/459831374d4bc07517d6526da9e78b0c15a33eed)
is required on affected wlroots desktops too; updating SquadSpeak alone cannot
repair the system portal. This condition does not apply to the GNOME/KDE portals.

`screen_rendering` checks decoded pixels in the real Qt video renderer, including
the separate resizable viewer. `desktop_rendering_smoke` checks app startup and
shutdown through that renderer. Linux uses Xvfb/OpenGL, macOS Cocoa/Metal and
Windows D3D11/WARP. Basic software scene-graph tests cannot verify VideoOutput.
Screenshots are retained in each platform's CI artifacts.

For fresh UI screenshots, set `SQUAD_TEST_ARTIFACTS` to an output directory when running `controls_tests -input tests/tst_channel_controls.qml`. Add a test function name to select one scenario. The README images come from the English chat and settings scenarios.

The application icon source is `ui/icons/app-source.png`. Run `python3 ui/icons/generate.py`
with `rsvg-convert` installed to regenerate the PNG, macOS ICNS and Windows ICO.
The macOS build also compiles this same artwork with `ui/icons/AppIcon.icon/icon.json`
into `Assets.car` using Xcode's `actool`. The complete Icon Composer document is
staged at `ui/app-icon/AppIcon.icon` inside the build directory. LaunchServices
uses the native icon on macOS 26 and later. The app does not replace its Dock icon
at startup, and the legacy ICNS remains bundled for older systems.
The generator resizes the approved app artwork and renders the TeamSpeak provider SVG
to PNG, so installed apps need no SVG decoder for provider marks. The menu icon is drawn separately
in `src/main.cpp` as an outline speech bubble, filled while transmitting speech.

## Headless server

Normal startup opens the desktop app. `--headless` selects the server entrypoint, without loading personal GUI/audio profiles or joining a channel as a user.

```sh
squadspeak --headless -f /path/to/application.properties
```

Example properties:

```properties
hostName=Willow Station
channelName=Evening lounge
botName=System
port=48763
messageTtl=24h
language=en
passwordFile=/private/path/channel-password.txt
settingsFile=/private/path/server
```

Values resolve in this order: command-line arguments, `SQUADSPEAK_*` environment variables, properties, saved server values. Without `-f`, the app reads `application.properties` beside its executable/app, then `config/application.properties` there. The second file overrides the first. Relative file values resolve beside their configuration file.

Headless uses English by default. Select a catalog with `--language de`, `SQUADSPEAK_LANGUAGE=de`, or `language=de` in the preset; the same precedence applies. This selection is independent of desktop preferences. Help and diagnostics are translated; JSON field names, command names and enum values stay unchanged. Invalid or empty language codes are rejected.

Set the host group name with `--host-name`, `SQUADSPEAK_HOST_NAME`, or `hostName` in the configuration. Without a saved name or override, the server generates a name once and keeps it across restarts. This label is separate from `channelName` and never creates a personal user. Runtime `configure` accepts `hostName` on the primary channel and updates connected clients of all owned channels.

Use `--headless --help` for server options. Repeat `--ban DEVICE_ID` to block devices. Bans take precedence over links and roles.

### Remote room administration

On the computer that will manage the server, copy **ID** under **Settings → Profile**. Verify the full 64-character device ID through a trusted channel. Supply it on every managed server start.

```sh
squadspeak --headless --owner-id "$DEVICE_ID" --port 48763
```

The server verifies the client certificate on each connection. New devices need approval even when connecting directly, presenting a valid meeting link or entering the correct password. The process operator can approve requests from the local console with or without a remote owner.

Per address and 30-second window, the host accepts up to 16 new room requests.
All pending guests appear in the approval list. Only the first three attempts
can trigger a notification. Previously approved devices bypass this window.
Remote-control pairing has a separate limit of three attempts per address.
Device backoff, blocks, and the 32 pending connection limit still apply.

Open the shield beside a member. The server checks the acting device and the destination room on each command. A local owner can administer a room even without joining it. Local commands and authenticated network requests use the same permission checks.

| Scope | Controls |
| --- | --- |
| Room | The owner and administrators can grant building, radio, moderation and settings separately. Guests may start games by default. Disabling this still allows joining games. |
| Server | Only the owner can appoint administrators, change the public DNS name or delete rooms with history. Administrators can create and link rooms, manage invitations and set room permissions. Demotion disconnects the device from all rooms. It can rejoin as a member where admission still applies. |
| Personal device | **Allow remote control** includes push-to-talk and the target's personal session. A room role alone never grants control of a device. A headless server has no personal session. |

A moderator can approve, reject, remove and block guests. Room settings include the name, password, bot name, requests and retention. Only deviations from the room defaults are saved. A reconnect keeps them. Withdrawing admission clears them.

The controller receives the target's chat, including whispers and team messages, and can operate the target's profile, game and office. Room actions use the target's existing authority. Pairing another controller, appointing administrators, changing the server DNS name and deleting rooms require direct access. An earlier push-to-talk grant never expands into full control automatically.

Revoking control or losing the connection clears the controller's view. On reconnect the target checks the device grant before sending a fresh view. While connected, office movement updates only the people who changed. To verify a deployment, disconnect the controller, withdraw its grant on the target and reconnect. The controller must return to its own profile with no target messages or room controls.

### Room invitations

**Copy invitation link** includes available local and public IPv4 and IPv6 addresses and an optional host-wide DNS name. Each room has a reusable invitation with no time limit. Hosts and administrators can revoke it. Ordinary members can copy a link with the normal password check.

The local server console accepts one JSON command per line. Optionally save the host DNS name once, create a link for the primary room, and revoke it when needed. Add `channelId` to select another room.

```json
{"command":"meeting","action":"dyndns","address":"voice.example.org:51422"}
{"command":"meeting"}
{"command":"meeting","action":"revoke"}
```

Omit the DNS port to use the service port. Save an empty address to clear the host name. A headless server uses its listening interfaces and saved name. If the public IPv4 is only on a router, the console can include it with `{"command":"meeting","address":"203.0.113.1:51422"}`. The console does not query an external IP service.

A valid token in the URL fragment replaces the room password for that connection. Approval grants the usual device permission. Revocation cancels pending requests made through the link and prevents new use. It leaves established calls and existing approvals intact. Block a device to deny it further access.

Treat the link as private. Address encoding is reversible. The static landing page only hands off a link or offers installation. It never proxies a call. A private endpoint needs the same network or a VPN. For Internet access use reachable public IPv4, IPv6 or DNS and configure the firewall and any required port forwarding. An unreachable server cannot be made public by sharing a URL.

On Linux/macOS servers without a credential store, `--identity-file /private/path/identity` selects a protected identity file. Its parent must already exist and belong to the server account. Keep this file private and backed up: it identifies the host and protects its persisted data.

The server accepts one JSON command per stdin line and writes structured results to stdout. Send `{"command":"help"}` for the command list. Chat announcements use the system bot; radio administration does not create a human participant.

Read each complete reply before sending the next command. If a pipe reader
pauses, the server pauses command intake while continuing to serve channels.
Pending input is bounded to 64 KiB plus one overflow-detection byte and output
to 2 MiB. Replies resume in order when the reader drains the pipe; `quit` waits
for its reply to drain. Closing the output pipe terminates the process as an
output failure.

The CLI covers hosted channels, admission, bans, configuration, passwords, chat
history, bot announcements, radio and Supporter activation. It has no personal
voice client, microphone, playback, PTT, avatar selection, remote-control client
or screen capture.

`{"command":"history"}` reads the latest page, limited to 40 messages and 40 KiB.
Use `direction` (`older` or `newer`) and a returned message `sequence` as `cursor`
to continue. Expired messages are excluded. `{"command":"password","value":"new secret"}`
changes the channel password; an empty value removes it. Success is reported only
after persistence, and connected members remain connected. Both commands accept
`channelId` for an additional owned channel and create no participant. Avoid
putting real secrets into shell history or logs.

Desktop and headless share one GitHub sign-in per OS account, independently
of server profiles and without a device limit. Participating apps use
`QStandardPaths::GenericConfigLocation/YunaSupporter/supporter.bin`. It contains
encrypted tokens and confirmed eligibility. The encryption key is held by the
OS keychain. The retired provider's `license.bin` is not accepted as a grant.

Use `{"command":"license","action":"sign-in"}` on stdin. The response returns
`userCode` and `verificationUrl` immediately. Open that GitHub URL and enter the
code to authorize the app. `status` returns the account and entitlement,
`refresh` checks after a new contribution, `cancel` stops a pending sign-in and
`sign-out` clears the shared local session. Tokens never appear in replies.
Signing out locally does not revoke the application's GitHub authorization.
GitHub account settings can revoke that authorization separately.

With `--identity-file`, a new session is encrypted using that protected file.
The encrypted record's envelope remembers its location so desktop and other
server profiles can reuse it. Keep the original file even if another host profile
uses a different identity. Migrating an existing keychain record requires access
to its original encryption key. Checks run at startup and daily, with bounded
retry delays and at most seven days of confirmed offline access. Store builds
exclude external sign-in and Supporter extras.

## Protocol extensions

Application versions do not have to match. The base wire protocol remains version
1; peers advertise optional capability names and use their intersection. Add
optional fields without changing existing field meanings. Unknown valid message
types and encrypted chat kinds are ignored after admission. Screen receivers pin
the host certificate before accepting messages, so an unknown extension may also
precede the first quality response. Invalid envelopes and malformed known
messages still fail; extension handling never bypasses admission or size limits.

For a future file-sharing feature, negotiate its capability before sending file
metadata or bytes. A host or recipient without it keeps existing voice/chat
working, but is not expected to store or relay the new attachment. Unknown fields
alone do not make arbitrary new codecs, required fields or wire versions
compatible. Public protocol regressions cover unknown fields/types, chat kinds,
screen messages, remote control and invalid-message rejection.

Admitted voice peers negotiate `udp-audio`. Pinned libdatachannel 0.24.6 supplies
ICE, DTLS and SRTP; the existing TLS identity pins the exchanged SDP fingerprint.
The pinned build corrects numeric IPv6 candidate resolution and picohash callback
signatures in `cmake/Media.cmake`; sanitizer checks remain enabled.
Opus RTP prefers UDP on the same numbered service port as TCP. Outgoing clients
use separate ephemeral UDP sockets, even when they also host locally. This avoids
ICE-multiplexer collisions between voice and screen sessions. The client probes
only the authenticated server endpoint; no external STUN/TURN service is required.
Forward both TCP and UDP when exposing a host through a router. A blocked UDP path
retains bounded TLS audio and recovers when UDP becomes usable again. Legacy peers
continue using the original TLS frames. Chat and administration remain on TLS.

An active audio path probes every 100 ms with a 300 ms deadline. A confirmed
path without incoming or outgoing speech for one second probes every second
instead. An outstanding probe still times out after 300 ms. Resuming speech
immediately restores the active deadline. The first frame uses bounded TLS
if the last acknowledgement is stale. The handover keeps the same sequence
space. This optimisation applies to audio only. It adds no negotiation or
new wire fields.

After unmute the speaker sends the first frames on the existing ordered
connection until the roster confirms the change or one second elapses.
The host checks microphone and team permissions before relaying. The relay
keeps one sequence on the listener's negotiated path. A reliable burst can
queue up to 16 UDP packets per source instead of six. The 120 ms send deadline
and global limit stay unchanged.
If host-approved voice beats the roster update, the listener holds at most 32
packets across speakers for up to 320 ms. Playback requires the speaker to
still be present, available and unmuted in the active voice room. Stale
frames expire. Leaving or deafening clears the pending audio.

Each receiver has independent loss/RTT feedback and Opus quality. Source bindings
are acknowledged before sending datagrams; at most 65 reusable SSRC slots prevent
membership churn from accumulating SRTP stream state. Sequence fences reject old
speakers' packets after reuse. Contiguous frames are ready immediately. A bounded
20 ms reorder window waits for missing sequences and drops stale packets.
The existing Opus decoder conceals at most six missing frames. TLS fallback uses
the same sequence space. Unknown valid media kinds/fields preserve baseline audio.
The library callback mailbox and shared audio sender are bounded. One worker
drains the shared audio socket. A second serves other connections when a send
stalls beyond 5 ms, a quarter of an audio frame. Both share the existing queue
and serialize writes per connection. UDP audio
encryption and socket writes stay off the Qt owner thread. Source bindings and
Qt timers stay on that thread. Teardown drains the connection's active write
before closing native resources.
Run the transport and mixer contracts for latency, lifecycle and load checks.

Screen video negotiates `udp-screen` on its separate, admitted TLS connection.
Frames and decode acknowledgments prefer an unordered WebRTC DataChannel using
SCTP/DTLS/UDP, retaining the existing H.264 and MPEG-4 codecs on all platforms.
The standard supplies congestion control and partial reliability; the app retains
per-viewer quality control, voice priority and bounded frame assembly. This is
not RTP video and does not add browser interoperability. See
[RFC 8831](https://www.rfc-editor.org/rfc/rfc8831.html) for the transport.
Messages are at most 16 KiB, packet lifetime is 100 ms, SCTP buffers are 256 KiB,
and application buffering stops above 32 KiB. Each viewer retains at most one
2 MiB encoded frame plus 32 KiB metadata. One envelope is shared across receivers
of the same tier. Missing frames expire and require a keyframe; old fragments and
late acknowledgments cannot revive them. UDP blockage and legacy peers use the
previous bounded TLS path. Automated impairment checks precede publication.
Sustained shared-uplink and physical-device observations follow the first regular
desktop download under U139 and remain explicitly unverified until measured.
WebRTC Audio Processing is a separate dependency supplying echo cancellation.
The pinned build applies `cmake/audio-processing-echo.patch` to expose AEC3's
residual suppression sensitivity. Auto preserves upstream thresholds. Manual
strength scales their echo-to-speech and echo-to-noise ratios without mixing
uncancelled microphone audio back in. The library and consumers must use the same
patched headers. The dependency cache already includes `cmake/*.patch`.

The optional `screen-audio` capability carries Opus packets independently of video backlog.
Voice peers and capable text-only viewers use the negotiated audio transport.
Screen-only viewers establish it on demand and retain it until their chat
connection closes; legacy peers retain TLS delivery. This grants no microphone
rights. The host sends only to capable
voice members or explicit audio-enabled viewers. Preview subscriptions alone
stay silent outside that voice channel. Legacy peers retain video and basic
voice/chat. Native macOS capture uses one latest image and at most 100 ms of
pending stereo samples; it excludes this process's playback from captured audio.
The host does not relay its captured system audio back to its own device, which
already hears the original output.

## Releases

Keep branches scoped to one reviewed change and squash-merge them into `main`.
GitHub permits squash merges only and removes merged branches automatically.

The flow follows [PodLord's merge and release entrypoints](https://github.com/YunaBraska/podlord/tree/ffb730401033e5dab363b4923fa14e58abd90f87/.github/workflows)
and the [shared Swift release contract](https://github.com/YunaBraska/YunaBraska/blob/036626606065b3b64488ef0611d63713abdcf70c/SWIFT_CI_CD.md).
`verify.yml` resolves one revision and version, runs cheap preflight checks, then
calls the shared `wc_cpp_linux_build.yml`, `wc_cpp_macos_build.yml` and
`wc_cpp_windows_build.yml` workflows. They accept project commands, cache inputs
and artifact paths. Windows supplies the MSVC/Qt toolchain, Linux the container
environment. macOS also accepts optional signing and notarization credentials.
Application names and package rules stay in the calling workflow.

| Entry | Version and result |
| --- | --- |
| `build-pr.yml` | Tests the PR head. Build artifacts remain available for one day. Also supports manual branch verification. No publication. |
| `build-merge.yml` | On `main`, verify the commit and send macOS and iPhone/iPad builds to internal TestFlight. No GitHub release. |
| `release.yml` | Weekly or manual stable release. Changed product sources or `force=true` select a UTC `YYYY.M.D` release. Otherwise no release build starts. Non-default branches never publish. |
| `distribution.yml` | Deliver macOS, iPhone/iPad, Chocolatey and Snap independently. Only Distribution publishes both tested snaps to stable with `SNAPCRAFT_STORE_CREDENTIALS`. Retry one destination on main without a new release or App Review. |

The `yuna-release: true` marker lets the central weekly dispatcher invoke
`release.yml` when product sources changed. Manual dispatch uses the same path.
Homebrew and automatic update checks follow stable releases only.
Automatic distribution requires a published, stable release by
`nanonative-release-publisher[bot]`. Manual retries use `main` and a stable tag.
The Microsoft Store build runs separately from [direct package delivery](../.github/workflows/delivery.yml).
A successful direct release does not establish a successful Store build.

For update verification, run `release.yml` manually on the default branch with
`force=false` and `macos_preflight=true`. It uses the normal Developer ID,
notarization and Sparkle signing steps and retains the macOS CI artifacts for
one day. Nothing goes to the public update feed, Git tags, Chocolatey or Apple
App Store Connect. Download the matching macOS archive and appcast. In the
isolated test account, serve that directory with
`python3 -m http.server 8765 --bind 127.0.0.1`. Set the installed app's `SUFeedURL`
in the test account's preferences to the matching loopback appcast. Do not edit
the bundle. Remove the override after the test. An app with a broken installer
must be recovered manually before its next Sparkle update can be verified.

A push snapshot links the matching verified PR previews or rebuilds them. Manual snapshots always rebuild. The shared `app-version` action resolves the UTC date once. Test packages use `YYYY.M.D-SNAPSHOT` without a run suffix. The run identifies the commit. The native SDK version and matching source archives live in `cmake/source_archives.json`.

Every app push to `main` and every manual snapshot on `main` runs the shared
TestFlight workflow after verification succeeds. Only that job receives signing
secrets in a snapshot. It does not submit for App Review, create a Git tag or
GitHub release, or change Homebrew or the stable update feed. Changes limited
to the README, product site, Store listing and Pages workflow skip the app snapshot.

Stable packages reuse the same UTC date without a suffix. `cmake/Version.cmake` validates the passed version. Documentation, tests,
specs, examples, benchmarks, licenses and `.github` changes alone do not request
a stable release. Use `force` for packaging-only changes. It never replaces an
existing version.

Stable publication requires all five desktop archives, the Windows test kit,
third-party sources, signed macOS appcasts and a Homebrew cask. Checksums cover
all assets. Only a complete draft becomes public. Inspect a failed draft before
explicitly removing it and retrying.

The application never writes `YunaBraska/homebrew-tap`. After the first stable
release, add the generated `squadspeak.rb` there. Its release/asset markers let
the existing tap updater open its normal maintenance PR for later releases.

For manual branch verification, use `gh workflow run build-pr.yml --ref <branch>`.
PR updates cancel obsolete checks.
Stable releases run one at a time. Builds have read-only repository access.
Only the publication job can write tags and releases.

Native dependencies are cached by source inputs, architecture and compiler/SDK
identity. Successful dependency builds are saved before tests, so a later test
failure does not discard that work. Linux caches its container build environment.
Compiler caches reuse unchanged C++ compilation. Channel tests are discovered
from the executable's public QtTest function list and run four at a time, keeping
all data rows. Realtime load checks run first and alone. Capture checks run alone.
Fixed-port discovery and desktop tests use resource locks. No failed test is automatically retried.

Dependabot checks GitHub Actions, the Linux Docker base and the TeamSpeak Rust
bridge (Cargo) every Sunday at 00:00 UTC, with one grouped PR per ecosystem. Ubuntu stays on 26.04 and receives digest
updates. Changing the supported distribution is a separate decision. Custom
dependency pins in CMake and packaging scripts still require coordinated source
manifest updates. The central maintenance workflow handles eligible green
Dependabot PRs using the same rules as the other repositories.

The separate `squadspeak-third-party-sources.tar.gz` release asset contains the
pinned dependency archives, Qt SDK sources and Abseil build patch. Build it with
`python3 cmake/build_sources.py --cache /path/to/source-cache --output /path/to/package.tar.gz`.
The cache and output must be separate. `--check` validates the manifest against
current build pins without Git metadata or network access. Packaging requires
Git, an origin URL and HTTPS access for uncached sources; a bad cached hash is an
error rather than an implicit replacement. Files are never extracted or run.
`source_archive_contract` tests the public command with temporary repositories,
cache failures and a local HTTPS server; it requires Git and OpenSSL. Dependency
upgrades must update `cmake/source_archives.json` and retain matching Qt sources.
The macOS/Windows gate also compares the actual linked Qt version with the manifest;
`--qt-version` makes that check available directly.
Linux packages bundle the selected Qt and FFmpeg runtime. Native Ubuntu system libraries remain distribution dependencies.

The release job generates `squadspeak.rb` from both verified macOS archives with
`cmake/BuildCask.cmake`, using their exact SHA-256 hashes and the shared version.
After the first stable release, add that cask to `YunaBraska/homebrew-tap/Casks`.
The tap's existing updater then follows stable releases through its repository
and asset markers. The cask installs the app and exposes `squadspeak` for CLI use.
Drafts and prereleases are ignored by the tap updater; Linux packages are not a
Homebrew formula.

The macOS build workflow owns signing and notarization. Optional secrets are
`MACOS_SIGNING_CERTIFICATE` (base64 P12), `MACOS_SIGNING_CERTIFICATE_PASSWORD`,
`MACOS_NOTARY_KEY` (base64 P8), `MACOS_NOTARY_KEY_ID` and
`MACOS_NOTARY_ISSUER_ID`. Partial credentials fail before compilation. A
Developer ID identity signs the deployed bundle before package checks. Notary
credentials additionally submit and staple it before the final archive is tested.
An isolated runner keychain and imported credentials are removed after the job.
The final app signature embeds `scripts/macos.entitlements`, including microphone
access and QML JIT. Sign the app without `--deep` so its capabilities do not
propagate to helpers. `check_macos_bundle.py --permissions-only` verifies the
actual signature before notarization. The full package check repeats this on
the staged app and extracted archive, including ad-hoc builds. An enabled macOS
Microphone switch cannot compensate for a missing `audio-input` entitlement.
`macos_package_permissions` tests real signatures with missing, disabled and
invalid capabilities, a missing usage description, and a modified bundle. It
also exercises the production Sparkle install rule through ZIP extraction.
These checks do not prove consent or hardware capture. In an isolated macOS
user profile, launch the last public signed app through LaunchServices and
save a distinctive preference. Exercise microphone, local network and screen
sharing, including denial and recovery, then install the unchanged signed
candidate through Sparkle. Confirm the new version relaunches, the preference
and device identity survive, and previously granted features still work.
For the Store build, repeat the reviewer journey in the installed Store app.
Without those secrets, packages use ad-hoc signatures. Quit running copies before replacing their bundles. An ad-hoc code identity changes with the build, so privacy permissions can require renewed approval even when System Settings still shows an enabled entry. Reuse a consistent signing identity. Apple specifically requires an Apple-issued identity for reliable Local Network tracking. A local self-signed identity alone does not guarantee that macOS will avoid duplicate Local Network rows across builds. For the local A/B copies, `tests/prepare_two_apps.py` defaults to the existing `SquadSpeak Local Development` identity. For Local Network tests, pass an existing Apple Development identity with
`--sign-identity`. A free Personal Team in Xcode can provision this identity
through automatic signing without paid Developer Program enrollment. Reuse it
for both test copies. Creating the identity may require account authentication
and a one-time approval. Reuse its private key and keep the bundle identifiers, install paths and data profiles stable across builds. Do not provision a new certificate for each build or test copy. Never commit private keys. Developer ID signing, notarization and store accounts are separate distribution work. Store builds exclude external Supporter purchasing and activation. No signing credentials belong in this repository.

On Windows, initialize WinRT on the thread using speech, including when the
audio engine moves from the UI to its worker. A single background queue owns
synthesis and stream reads within the same 35-second deadline. Stopping a
notice detaches it from the mixer immediately. Queued work holds only a weak
reference. An in-flight result cannot reach a replacement notice. The audio
tests interrupt speech immediately and after 5 or 20 ms, then check the next
notice in memory without an output device.

Local language experiments require Xcode 26 or newer to build. The reusable
macOS workflow selects its installed toolchain through `xcode_version` (26.3 by default). Their Apple APIs
are weak-linked, so the basic app still targets macOS 14.4. The experimental path
runs only where Apple reports local speech support on macOS 26 or newer.
`local_language_contract` tests bounded processing, cancellation, Markdown and
persistence without OS downloads. `native_language_contract` checks the real
framework boundary without installing models. On macOS it uses the Cocoa event
loop to exercise foreground voice refresh while the first inventory is pending.
The Swift translation bridge reports language capabilities. SpeechOutput owns
the voice inventory and system voice lookup. Qt drains inventory jobs at
shutdown before the process releases its speech resources. To exercise
recognition through translated speech, run
`build/native-release-sdk/native_language_tests.app/Contents/MacOS/native_language_tests prepareAndTranslateInstalledModels`.
The first run offers Apple's model downloads. Later runs reuse those shared
models and need neither microphone capture nor audible playback.

Direct macOS packages use pinned Sparkle 2.11.1 for updates. Set the repository
variable `MACOS_UPDATE_PUBLIC_KEY` to its base64 Ed25519 public key and the
Actions secret `MACOS_UPDATE_PRIVATE_KEY` to the matching base64 32-byte seed.
The private key is used by stable-release preflight and macOS packaging. App binaries receive
the public key. Archive and architecture-specific feed signatures are required
before installation. An unconfigured preview starts no updater. Store builds
exclude Sparkle and headless never initializes it. Checks are automatic;
installation and restart require a click. Draft prereleases are deliberately
excluded from the stable `releases/latest` feeds. Isolated A/B test copies remove
Sparkle update configuration, so a public release cannot replace their separate
identities. The package check requires executable Sparkle helpers before
notarization and after ZIP extraction. `macos_package_permissions` exercises
that install/archive path and rejects even correctly signed, nonexecutable helpers.
A release with a broken installer needs one manual replacement of the `.app`
in the same location, without deleting application data. This recovery is not
an automatic-update pass. Verify the next update from the corrected version.

Update signing is separate from Apple's Developer ID and notarization. The
preflight fails on a mismatched pair or missing keys before native builds. Keep a private backup
of the signing seed; losing it prevents ordinary
updates to already distributed clients. See [Sparkle publishing](https://sparkle-project.org/documentation/publishing/).

## iPhone and iPad

Before Store publication, review the selected distribution terms against the project's GPL-3.0-only license and the exact bundled Qt/dependency licenses. Source availability and signing credentials alone do not establish compatibility. Qt's [open-source licensing FAQ](https://www.qt.io/faq/qt-open-source-licensing) explicitly makes this a per-Store check. No commercial Qt license, project-license exception or relicensing has been selected; any such change needs a separate decision.

Keep the channel/chat layout, themes, portraits and shared QML controls. Adapt the containing window to safe areas, touch targets, the software keyboard and iPad resizing. The mobile entrypoint opens a normal window without a tray. Double-click and hover affordances still need a complete tap/long-press review.

iPhone and iPad require iOS or iPadOS 18 or later. Qt 6.12.1 provides separate kits for devices (`ios_device`) and simulators (`ios_simulator_arm64` on Apple silicon). Install the matching macOS host tools, Qt Multimedia and Qt Image Formats. The two paths use distinct markers and reject a dependency prefix from the other SDK. A successful arm64 device build does not certify device/runtime behavior. The [Qt platform table](https://doc.qt.io/qt-6.12/supported-platforms.html) describes the supported SDK and device configurations.

The iOS app and its UI tests use the same accessibility bridge. Qt Quick can
send changes before a native window exists and as delegates are destroyed.
Only live elements with a native view can receive UIKit focus and value
updates. This bridge uses the static kit's private Qt GUI interface. When
changing Qt, rebuild the bridge with the matching kit and rerun compact game
launches, movement and firing through accessibility actions, and the office
test. Check the simulator log for invalid interfaces. These tests do not
establish how a physical device sounds with VoiceOver.

Ninja embeds the established direct-distribution identifier in each Simulator executable for keychain access. This uses the Simulator's entitlement section, not a development certificate. The signed Store adapters override it with the registered `berlin.yuna.squadspeak` identifier, so macOS, iPhone and iPad share one Store app while direct macOS installations retain their existing data namespace. `native_identity_contract` verifies creation, reload and cleanup in the real simulated keychain. Simulators share the Mac's network, so concurrent app instances need distinct host ports.

Build the target dependencies into a clean prefix. The prefix must match the SDK, architecture and deployment target. Do not point an iOS build at host macOS libraries:

```sh
IOS_ARCH=arm64 sh cmake/build-mobile-dependencies.sh ios-simulator \
  /private/tmp/squadspeak-ios-deps-arm64-v4 \
  /private/tmp/squadspeak-ios-deps-arm64-build 18.0
```

For an arm64 iPhoneOS archive, use a separate prefix:

```sh
sh cmake/build-mobile-dependencies.sh ios-device \
  /private/tmp/squadspeak-ios-device-deps-v2 \
  /private/tmp/squadspeak-ios-device-build 18.0
```

Configure and build with the matching Qt iOS kit and the macOS Qt host tools. Choose a simulator ID from `xcrun simctl list devices available` before configuring:

```sh
DEVICE_ID='replace-with-simulator-udid'
IOS_QT="$HOME/Library/Caches/squadspeak-qt/6.12.1/ios_simulator_arm64"
rustup target add aarch64-apple-ios-sim
"$IOS_QT/bin/qt-cmake" -S . -B build/ios-simulator -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON \
  -DCMAKE_OSX_SYSROOT=iphonesimulator \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DSQUADSPEAK_STORE_BUILD=ON \
  -DSQUADSPEAK_MOBILE_DEPS_ROOT=/private/tmp/squadspeak-ios-deps-arm64-v4 \
  -DQT_HOST_PATH="$HOME/Library/Caches/squadspeak-qt/6.12.1/macos" \
  -DCMAKE_PREFIX_PATH="$IOS_QT" \
  -DSQUADSPEAK_IOS_SIMULATOR_DEVICE_ID="$DEVICE_ID"
cmake --build build/ios-simulator --parallel 2
```

Run ordinary UI tests on macOS while the computer is in use. Booting an
iOS simulator can activate a Mac audio device even for a muted app. For iOS
contracts, use a dedicated, shut down device. This runner boots the configured
UDID and shuts it down on exit, including a failed or interrupted test run.

```sh
sh tests/ios-simulator.sh build/ios-simulator --smoke-test
sh tests/ios-simulator.sh build/ios-simulator \
  -R '^(chat_content_contract|channel_controls|game_controls|channel_contract|mixer_contract|media_transport_contract|video_contract)$'
```

CTest automatically installs each test app before launching it through `simctl`. It runs shared image, mixer and media-transport tests plus selected channel, video and QML interaction cases. Test bundles use the same device-family and launch metadata as the app. It does not register desktop capture or process-worker tests. Simulator tests run serially on the selected device and fail on Qt Test assertions even when `simctl` exits successfully. The app needs the Qt Multimedia and imageformats modules in the iOS kit, plus the target FFmpeg archives built by the dependency script.

The separate `ios_audio_capture` test needs microphone permission for the test
app on the selected simulator. It checks preview restart, capture with playback,
encoded output and mute/restart. It neither saves recordings nor connects to a
server. Explicitly enable the real device session for this run.

```sh
SIMCTL_CHILD_SQUADSPEAK_TEST_INPUT=present sh tests/ios-simulator.sh build/ios-simulator -R '^ios_audio_capture$'
```

The chat UI selection requests real native portrait and landscape geometry and
checks that rotation preserves the reading anchor and draft. It also opens the
software keyboard and checks the Send control. A rejected native orientation
request is a failed check, not evidence from a resized desktop window. On iPadOS
26, some window modes reject programmatic orientation changes. Use a simulator
window mode that permits rotation or perform device rotation before accepting
that case. Keep software keyboards enabled when running these checks.

`game_controls` covers the shared Chat/Game view, two-player play, the computer
opponent, cancelled and confirmed departure, and retained result profiles. Its
computer journey uses touch input in both native orientations and checks the
scrollable information panel. The test runner selects the same Basic control
style as the app and verifies painted portraits before capturing screenshots.
The game and voice connection survive switching
back to chat. Simulator results cover this interface journey, not physical audio
quality or sustained device performance.

The x86_64 Simulator codec disables x86 SIMD after color round trips exposed corruption under translation on Apple Silicon. These tests establish correctness, not native arm64 device performance. The remaining mobile work includes broader safe-area and touch review, local-network permission handling, native notification qualification and background lifecycle review. Native screen capture, microphone permissions, background hosting and physical hardware remain unsupported by this Simulator smoke path. The current Qt screen-capture backend does not support iOS, so the sending action is hidden there. Receiving shared screens remains available. Android screen sending uses the Qt MediaProjection service and native capture consent, with the required foreground-service permissions declared. Native capture execution needs its own Android device or emulator evidence.

The iOS 26 runtime used here fails the Chinese glyph assertion. A standalone CoreText probe reproduces missing glyphs with both x86_64 and arm64 binaries. Keep the language assertion enabled. A font-family alias does not fix the runtime's LastResort substitution. Verify another runtime or a physical device before claiming complete mobile font coverage.

Local discovery needs the local-network privacy declaration and, for raw multicast on iOS, the relevant entitlement. Ask for permission in the foreground and provide direct-address entry when discovery is unavailable. Follow [Apple's local-network guidance](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

An iPhone cannot be promised to run a silent hosting service indefinitely while suspended. Background audio/VoIP modes must serve their actual purpose; preventing idle display sleep while foregrounded does not grant background execution. Preserve hosted channel data and reconnect state across suspension. See [App Review Guidelines, 2.5.4](https://developer.apple.com/app-store/review/guidelines/).

## Android emulator

Use Qt 6.12.1 `android_arm64_v8a`, matching desktop host tools, NDK
30.0.16248370, SDK/build-tools 36 and a complete JDK. The verified local JDK is
Temurin 25.0.4. The installed GraalVM 21.0.2 distribution fails Gradle's Android
JDK image transform. API 28 below is a build-test baseline, not an agreed
minimum supported Android release.

```sh
export JAVA_HOME=/path/to/temurin-25/Contents/Home
export ANDROID_SDK_ROOT="$HOME/Library/Android/sdk"
export ANDROID_NDK_ROOT="$ANDROID_SDK_ROOT/ndk/30.0.16248370"
export ANDROID_SERIAL=emulator-5554
ANDROID_QT=/path/to/Qt/6.12.1/android_arm64_v8a
MOBILE_ARCH=arm64 sh cmake/build-mobile-dependencies.sh android \
  /private/tmp/squadspeak-android-deps-arm64 \
  /private/tmp/squadspeak-android-build-arm64 28
"$ANDROID_QT/bin/qt-cmake" -S . -B build/android-arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=ON \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 \
  -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON \
  -DQT_HOST_PATH=/path/to/Qt/6.12.1/macos \
  -DSQUADSPEAK_MOBILE_DEPS_ROOT=/private/tmp/squadspeak-android-deps-arm64 \
  -DSQUADSPEAK_STORE_BUILD=ON -DQT_ANDROID_DEPLOYMENT_TYPE=Debug
cmake --build build/android-arm64 --target squadspeak_make_apk --parallel 4
ctest --test-dir build/android-arm64 --output-on-failure
```

Start an AOSP API 36 arm64 AVD before CTest. Qt's `androidtestrunner` builds,
installs and removes each isolated test APK. `run_android_test.py` additionally
checks device logs for fatal errors from that test process, including errors
after QtTest returned success. Tests share one emulator resource lock.
Native C++ is optimized, while Debug deployment provides a disposable
APK signing key and `run-as` access. It is not a Store-signed release.

Production and UI-test packages share the same small Activity wrapper. On Android
15 and newer it applies system-bar, display-cutout and keyboard insets to the Qt
surface. The manifest requests `adjustResize` on older releases. Chat temporarily hides the lower
voice toolbar while the mobile software keyboard is visible and restores it
when the keyboard closes. Very short keyboard viewports keep the destination
Channel and composer visible, temporarily omitting the roster,
retention label and video preview. The Android input test sends a native MotionEvent
through the Activity and commits text through the native InputConnection before
checking delivery. QML focus alone does not prove an Android IME connection.

UI-test resources use Qt's `BIG_RESOURCES` mode in the test target's own CMake
directory. Large portrait sheets are linked as resource data rather than
recompiled as hundreds of megabytes of C++ after each QML change.

The common dependency builder retains separate target prefixes and validates
architecture on reuse. Android uses the exact FFmpeg 9.0.2 shared runtime from
its Qt kit, plus matching headers, rather than loading a second codec build.
OpenSSL uses distinct `_3` filenames and SONAMEs. The APK and native libraries
are aligned for 16 KiB pages. The current emulator runs 4 KiB pages, so this
does not establish 16 KiB runtime behavior.

The Android app and test environment set `QT_ANDROID_NO_EXIT_CALL=1`. Qt still
destroys the application and finishes its Activity, then Android terminates the
process. This avoids the additional native `exit()` racing detached HWUI workers
on API 36. The app's scoped resource owners and media-runtime cleanup finish
first. Qt's [post-routine contract](https://doc.qt.io/qt-6/qcoreapplication.html#qAddPostRoutine)
ties that cleanup to QCoreApplication destruction, not process-wide static
destruction. Keep the process crash log as well as Qt Test results.

Bounded image decoding needs its own Android decision. Native capture, background hosting and hardware audio remain outside this
emulator acceptance. Notification permission state, silent delivery and disabled-channel suppression have a separate API 36 native test. Functional assertions alone do not pass the mobile
release gate.
