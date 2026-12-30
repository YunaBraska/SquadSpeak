# Release readiness

See the [voice and room specification](specs/voice-chat.md) for product decisions.

This roadmap describes the development branch. Check the [release notes](https://github.com/YunaBraska/SquadSpeak/releases)
for the contents of a download. For example, [2026.12.28](https://github.com/YunaBraska/SquadSpeak/releases/tag/2026.12.28)
ships 15 games. Blackout is in development. `Done` means
the named contract has implementation and automated evidence on the tested
configuration, not certification of every platform or physical setup.

## Platform parity qualification

The shared application owns voice, chat, approval/moderation, radio, games,
remote control, persistence and notification event selection. Native capabilities
must be qualified separately from the shared UI tests.

| Capability | Available implementation | Remaining evidence or platform constraint |
| --- | --- | --- |
| Opt-in system notifications | Apple UserNotifications, Windows toasts, Linux D-Bus and Android channels | Shared permission/event contracts, Linux D-Bus tests and Android API 36 native delivery/disabled-channel checks pass. Windows native CI remains pending. Actual banners still depend on desktop presentation and Focus/DND settings |
| Screen sending | macOS, Windows, Linux and Android Qt capture | Android service declaration added, native capture execution still needs verification. iOS Qt capture is unsupported and its sending action is hidden. Receiving remains shared |
| Read-aloud | Apple native PCM, Windows system-voice adapter under verification | No bundled voices. Linux and Android remain unavailable without an installed engine that meets selected-output, gain and cancellation requirements |
| Translation | Supported Apple runtime only, experimental | Hidden on unsupported devices. No cross-platform translation provider is implemented |
| Global PTT | Desktop native hooks | Linux depends on the display session. Mobile uses touch PTT or voice activation |
| Background delivery and hosting | Desktop while running | Local mobile notifications require no server for already received events. Suspension/termination prevents a guarantee of new-event delivery without background transport or push infrastructure |
| Updates | Signed direct macOS update path | Store/package-manager delivery and portable Windows/Linux self-update are distinct distribution paths, not a shared native updater |

This review does not certify every physical device or mark mobile release-ready.

## Completed contracts

| Contract | Status | Production owner and public evidence |
| --- | --- | --- |
| Device identity, pinned TLS, encrypted bounded storage | Done | `TlsIdentity`, `ChatHistory`, `LocalChannel`; channel and headless contracts |
| Local discovery and bounded Add scan | Done | `LocalChannel`; real multi-process discovery checks and channel contracts |
| Requests, preapproval, passwords, kick/ban/unban | Done | `LocalChannel`; channel, headless and UI contracts |
| Saved channels, auto-join, one personal voice channel | Done | `LocalChannel`, `VoiceSession`, `Channels.qml`; channel/session/UI contracts |
| [Office rooms and host limits](specs/voice-chat.md#office-rooms) | Done | Each room is one native channel. `LocalChannel` applies the host limit including the lobby. Rooms share the service port and radio budget. |
| [Room, team and whisper chat](specs/voice-chat.md#room-audiences) | Done | Channel and UI tests cover audience-specific delivery, disabled sending to a missing target and separate drafts. |
| [Portable desktop settings](specs/voice-chat.md#portable-settings) | Done | Profile transfer tests cover room bookmarks without automatic joining, identity transfer or new access grants. |
| [Arcade games and seat counts](specs/channel-games.md#arcade-in-a-voice-channel) | Implemented | [Shared lobby, teams and reconnect](specs/channel-games.md#shared-experience). Game and UI tests exercise the common flow. Device qualification is tracked below. |
| 24h/7d/30d expiry, replay, pagination, host image storage | Done | `ChatHistory`, image worker and `ChatPanel`; content/channel/UI contracts. |
| Long Supporter retention | Done | 90/180/360 days in Channel Info and headless; encrypted transactional SQLite history without an aggregate message cap, bounded paging and cleanup, legacy reader projection, 30-day fallback for new receipts after entitlement expiry. Storage, TLS, CLI, UI and packaged SQL-driver checks pass in the native matrix |
| Input/output selection and per-device profiles | Done | `AudioModel`, `AudioProfiles`; audio and controls contracts |
| Spectrum, manual/automatic input cuts and gain, clipping warning | Done | `AudioProcessor`, `SpectrumView`; independent per-microphone Auto flags, conservative rumble reduction and peak protection. 20 recorded voices across 80 clean/rumble cases, persistence and UI contracts. Raw ADC damage remains visible; offline reconstruction is evaluated separately |
| Remote control without local participation | Done | `LocalChannel`, `VoiceSession`; multi-client channel and UI contracts |
| Receiver loudness normalization and music attenuation | Done | `VoiceMixer`, output profiles; mixer/audio/UI contracts |
| Negotiated UDP audio and video with TLS fallback | Done | `MediaTransport`, `RoomSocket`, `LocalChannel`; authenticated ICE/DTLS-SRTP voice and an unordered WebRTC DataChannel for screen frames. Real TLS/UDP impairment, fallback/recovery, maximum-frame, malformed-frame, 64-client and lifetime checks. Quality remains independent per receiver; physical network/load acceptance is below |
| Radio catalog, CRUD, reconnect and shared chat-only bot | Done | `RadioPlayer`; radio/channel/headless/UI contracts. Station availability is external and can change |
| Language selection and app-authored translations | Done | All 55 agreed languages are selectable: English plus 54 catalogs, with complete source coverage. Session/source/UI contracts and localized desktop/headless startup pass; CLI/JSON tokens stay stable. Technical checks do not imply native-speaker certification |
| Headless configuration and bot administration | Done | `headless.cpp`; subprocess contracts, bounded history and persisted password commands; no personal user or local audio |
| Additive protocol extensions and audio-state badges | Done | SS-165/166; authenticated future-message, malformed-message and portrait contracts |
| Bundled avatars and variable-frame playback | Done | Every member portrait has more than 30 distinct drawn frames, with five physical state rows, three clips per state, shared quiet timing, separate status overlays and static grayscale offline portraits. System remains separately animated. QML render checks cover every member and System at 48 px, with catalog/scroll/state/crop and scaled-render contracts. Tone-responsive expressions are not provided; they were a feasibility request, not a claim of emotion recognition |
| Desktop builds, packages and automated contracts | Done | Reproducible workflows, installed-package probes and native contracts cover macOS ARM/Intel, Windows and Linux ARM/x64, including Windows application capture with a signed virtual audio endpoint and GUI/headless startup from extracted packages. CI retains the tested revision, reports and packages together. Publication requires every platform job to pass for the release revision. |

## Release work with explicit exit conditions

| Gate | Status | Exit condition and current gap |
| --- | --- | --- |
| App Store content safety | Open | U178 excludes central moderation and blanket word censorship. Native channel bans and private blocks exist. Resolve O-31 with App Review, including reporting and external-provider safeguards, before claiming Store readiness. The [review draft](app-review.md) names current limits and submission prerequisites. Direct distribution remains separate |
| Markdown image rendering | Done | Escaped, formatted and entity-bearing image descriptions render one image per Markdown occurrence. Intentional repeats and code examples remain intact. The existing Qt parser validates each correction. Content tests and compact QML send/display tests cover the path without another Markdown dependency |
| Network and sustained-load acceptance | In progress | Local ten-minute mono/stereo soaks passed with 64 clients and eight speakers. After the sender scheduling correction, all four real-time mono/stereo and delayed-callback variants pass with both 64 and 128 clients and four speakers. With per-destination queue accounting, 128 local clients and eight simultaneous stereo speakers passed the per-listener 95% delivery check at 45 and 180 seconds (9,092,867 of 9,144,000 packets in the latter). A local 180-second stereo run with 64 clients and 16 speakers met the same delivery target (8,923,382 of 9,072,000 packets), with a maximum playback callback gap of 112 ms. Delivery alone does not establish smooth playback. Earlier long runs with 16 and 64 simultaneous speakers missed real-time targets. Repeat those loads before claiming sustained capacity. Hosted macOS excludes the three scale tests. The Linux matrix covers admission beyond 64 and real-time audio with 64 clients and four speakers. See [test modes](development.md#build-and-test). Shared-uplink and cross-device qualification remains. There is no hard 64-person admission cap |
| Real audio/video quality | In progress | Physical Shure USB reconnection and bidirectional Mac window sharing pass. Linux X11/Wayland and Windows Server 2022 native capture/isolation fixtures pass. Windows 10 execution, Bluetooth, playback-reference clock drift/double-talk, measured A/V synchronization and sustained 4K/30 remain unverified. The 9,000-frame 4K codec run decodes every frame and adapts quality, but averages about 22 fps, with sampled RSS 233 to 248 MiB. U134 allows explicitly labelled computer audio where app-only capture is unavailable. Strong breath overlapping a word onset remains deferred |
| Office and game sessions | In progress | The iPhone simulator covers compact launches and full lobbies for all 16 games, eight moving office residents, and drawer, draft and host switching in two games. Local tests cover delayed door admission, reconnect and team audio routing. Verify physical keyboards, touch and hearing through a complete reconnect and results. Test the [Android local hotspot](specs/voice-chat.md#local-network-on-android) with a second device. |
| Compact UI and event feedback | In progress | Public UI contracts cover keyboard/wheel input, compact/RTL layouts, text scaling, contrast, reduced motion, private blocks and host management. Mac microphone access, notification delivery and Focus suppression have device evidence. Visible notification banners remain unverified because active screen capture suppresses them. Simulator layouts do not establish physical mobile usability |
| Resource and security review | In progress | Complete sustained device/video CPU, RSS and handle measurements. Input limits, authenticated transport, encrypted atomic history, decoder process isolation and bounded media queues have tests. Isolation is not an OS sandbox in direct desktop builds. Private history visibility and cleanup use the committed database, including restart and storage-failure cases. The source package must contain matching dependency sources and licenses. No universal leak-free claim |
| Supporter sponsorship | In progress | GitHub sign-in, exact-tier eligibility, contributor exemption, encrypted shared cache, seven-day offline limit and desktop/headless integration have local HTTPS tests. Installed Mac sign-in, refresh and restart persistence pass. The tier and checkout link remain unpublished until a real buyer completes payment and activation. No buyer is available. See [O-21](specs/voice-chat.md). Free desktop distribution is independent |
| Direct desktop distribution | In progress | Desktop releases are available on GitHub. The [Homebrew tap](https://github.com/YunaBraska/homebrew-tap) carries the macOS cask and Linux formula. Snapshots are replaceable previews. Stable workflows require Developer ID signing, notarization, signed update metadata, matching sources and package checks. Windows publisher signing remains pending |
| Mobile and Store delivery | In progress | iPhone/iPad Simulator and Android emulator builds exercise shared UI/core paths. Apple simulators cover portrait/landscape, cross-device chat, identity persistence and microphone lifecycle. They do not establish physical audio quality. Native background hosting, screen capture, consistent 44-point touch targets and physical permissions/input/output need implementation or device proof. Android decoder isolation/minimum version remain undecided. The iOS 26 Chinese-glyph failure also reproduces outside Qt. Mac App Store packaging and the [listing](app-store/metadata.md) are prepared, but signed sandbox behavior and App Review safety approval remain gates. Store builds are free-only |

Bluetooth audio devices are distinct from Bluetooth-only app networking, which is not implemented. See O-06/O-11 for platform scope. A feature cannot move to the completed table until its stated exit evidence exists; marking more rows `Done` is not a substitute for finishing them.

### Office and game ideas

Use the [per-game acceptance checks](specs/channel-games.md#office-and-game-quality)
for each title and the office. The [transport checks](specs/voice-chat.md)
exercise inbound and outbound TLS handshakes and negotiated voice fallback
during a blocked window thread, including the first microphone frame.

The [room and game panel](specs/voice-chat.md#office-rooms) shares one composer.
The 320, 390, 844 and 1280 pixel layouts cover resizes, dismissal, settings
and leaving. A furniture checkmark follows confirmation from the room.

- Reliktjagd uses free side space for moves and handoffs. Wolkenwacht previews
  cover and swarms. Inselreiche shows route slots and removal points.
  Neon Tag lets players enlarge the radar.
- Nebelkonvoi shows both contributors to an assisted hit to the crew.
  Schatzschlaf distinguishes chest selection from confirmation and marks the
  affected player. Still open for first-time playtesting with sound off:
  can a new player predict the target and explain the effect?
- Tangletrail bots consider escape routes. In four seeded eight-seat runs,
  collisions fell from 81 to 61 and points from 1,977 to 1,886.
- With 12 seats including 11 bots, the macOS software renderer at 1120 × 760
  averaged 55 frames/s for Dämmerwald (76 s, peak frame gap 100 ms) and 53
  for Grenzlande (80 s, peak gap 84 ms). These short runs cover active play.
  Sustained load on physical phones remains open.

Other game ideas awaiting a product decision include four in a row,
Reversi, dots and boxes, memory pairs and a reaction duel. Tangletrail
already covers the trail mechanic. See [Board Game Arena](https://en.boardgamearena.com/gamepanel?game=connectfour)
and [AirConsole](https://www.airconsole.com/games/games-for-groups) for reference.

### A shared place to work and play

**Proposed order after game and host qualification.** The following items
are a backlog, not shipped capabilities. Keep private LAN use independent of
an account service. Provide the same actions from accessible room controls
and furniture, using the same permissions, retention and storage.

1. **Everyday work.** Test simultaneous joins behind a shared public address
   without dropping admission controls. Search across rooms a person can
   still read. Add replies, threads, mentions and notifications, pins and
   personal activity. Verify backup and restore, key storage, silent-host
   CPU and resource use under mixed load. Define room-scoped file access,
   expiry and size limits before offering general file exchange.
2. **Life in the office.** Start with notices, inbox and service status.
   Then presence, optional coffee breaks, meetings and game nights.
   Local automations should start with opt-in, read-only events.
   A GitHub connector can run where the user's credentials already live.
   Scope output to an approved room, keep secrets out of room state and
   logs, suppress duplicates and support immediate revocation. No arbitrary
   remote commands, plugin store or general-purpose workflow engine.
3. **Managed organisations.** Link devices to people. Define room roles,
   central suspension, an audit log, SSO and directory lifecycle. Prove
   monitoring, restore and recovery objectives before choosing an HA design.
   Test a host outage during a live session and avoid two writable owners.

| Office object | Existing action or proposed use |
| --- | --- |
| Mailbox | Personal mentions, whispers and assignments. Only the recipient sees previews. |
| Noticeboard | Room pins and decisions. |
| Wall calendar | Scheduled meetings, absences and game nights. |
| Filing cabinet | Room documents and shared links. |
| Status screen | GitHub, CI and service health with private details filtered. |
| Reception bell | Guest requests and invitations using room admission. |
| Coffee machine | Invite available colleagues to an optional break. |
| Focus light | Available, busy and focused. No automatic microphone changes. |
| Ballot box | Open the planned host poll described in U170. |
| Kanban board | Tasks and assignees. |
| Team board | Shared goals and achievements. |
| Arcade cabinet | Start existing games and later schedule tournaments. |
| Community garden | Unlock decorations together with no access or play advantage. |

**Identity proposal for discussion.** In an opt-in managed host, use one
host-local member ID for room grants. Bind several independently verified
device keys to it. Removing a lost phone revokes its sessions only. Suspending
the member denies every linked device, including reconnects, and disconnects
active sessions. Keep device-level consent for remote control. Existing
personal spaces retain device-based admission.

For SSO, let the host verify a sign-in and link a unique
[issuer and subject](https://openid.net/specs/openid-connect-core-1_0.html#ClaimStability)
to that member. Use a single registered relying party per organisation
to avoid treating pairwise subjects from different clients as identical.
Use the [system browser and PKCE](https://www.rfc-editor.org/rfc/rfc8252)
for a native flow, with no embedded client secret. Require a verified device
binding and explicit approval to link existing accounts. Never merge histories
or transfer permissions by email or display name. Define deprovisioning,
offline grace and emergency recovery before enabling SSO. A successful
sign-in alone cannot report a later termination.

## TeamSpeak interoperability

U173 capture quality and keyboard suppression remain under investigation.
Automatic activation uses 240 ms pre-roll, as approved to preserve word beginnings,
and learns its threshold from the same processed signal used for admission.
One bounded capture pacer releases frames before protocol selection, preserving
speech through the smaller transport and playback queues without changing PCM.
The capture buffer and decoded queue also retain short, simultaneous callback
stalls. Unchanged discovery heartbeats no longer rebuild the channel UI.
PTT has no activation pre-roll. The extended corpus covers 498 activation cases
with twenty voices, brief speech, two keyboards, breathing controls and mono/stereo.
The longer pre-roll can admit more brief noise and adds up to 180 ms onset delay
compared with the previous setting. Native conversation acceptance remains separate.
Strong manual suppression can still attenuate brief speech details. Passing
transport checks alone does not establish capture quality. The TS bridge
boundary retains encoded packets unchanged, with fullband decoding and the
expected level in both Opus channel modes. Silent WOT comparisons now use the
same clean male/female recording through the installed A/B copies and original
client, with level-matched listening clips. Replaying the recorded packet and
playback timing preserves all 813 received frames exactly after correcting loss
concealment across drained speech pauses. Mono/stereo regressions also preserve
decoded samples through repeated 160 ms jitter. These checks do not establish
subjective equivalence or reproduce every microphone condition. Strong breathing
overlapping a word onset remains explicitly deferred. Receive-side loss
concealment stays bounded without rejecting the next valid packet after a long gap. The
missing-UID private-message case resolves the known roster identity and preserves
the conversation and reply target. The installed macOS app and native TeamSpeak
3 client exchange channel and private messages in both directions. Normal app
quit produces an immediate disconnect in TeamSpeak. Native TS clients use stable UID-derived portraits and a separate TeamSpeak client icon. SquadSpeak clients exchange selected avatar IDs through TS metadata, including live profile updates in participants and cached messages. Both installed Mac copies show matching portraits.

Direct TS3 is integrated through the pinned ReSpeak Rust library. The macOS
public-entrypoint test connected two separate identities to the owner's servers,
verified private text, decoded Opus audio at the receiver, blocked released
PTT and observed no sender loopback. Channel text and password handling pass the
local contracts. Live channel text, private messages and recovery after a test-only
UDP interruption pass, including preserved mute state and private history.
The installed macOS UI connects through the address field and renders TS3
channels. Incremental channel discovery preserves saved auto-join targets. Both
installed copies can change WOT channels themselves, and restart auto-join is
verified. The macOS package passes its dependency check.
The TS3 bridge and protocol contracts also pass on Windows and Linux. Live-server
voice and reconnect checks above were performed on macOS. Native Windows/Linux
device observations follow the desktop packages; mobile TS3 remains unqualified.

Profile settings can import a TS3 `.ini` identity export. The public ID is shown
before confirmation. Import preserves the private key and security-level counter,
uses the existing encrypted store and closes an active TS3 connection only after
successful persistence. Cancelled or invalid imports preserve the current identity.

Not supported: TS3 file transfer, whisper lists, permission administration,
Speex/CELT channels, server avatars, pokes and server
management. The current library rejects servers requiring an identity security
level above 20. Only one TS3 server can be connected at a time. TS3 history is a
bounded in-session cache, without server history or offline delivery. SquadSpeak
images, radio hosting, screen sharing and receiver-specific quality negotiation
do not become TS3 protocol features.

## Deferred features

| Work | Status | Scope owner |
| --- | --- | --- |
| Enrolled main-speaker isolation | Planned | U124, O-03; select a usable licensed real-time model before offering local enrollment/download |
| Individual-window sharing on Wayland | Planned | U135; first release shares the whole screen with optional computer audio. Window selection needs a portal-backed implementation and GNOME/KDE window-capture evidence |
| User-supplied avatars | Planned | U121; format, transfer, storage and import contract remain deferred |
| Voice changer and optional speech clarity processing | Planned | U126, SS-167/168, O-24; local, simple controls, audible bypass; no guaranteed studio-quality or voice-identity conversion |
| Host-created chat polls | Planned | U170, SS-182, O-29; chat "+", single/multiple choice, editable options, aggregate results and closing. Reuse chat infrastructure. Resolve the remaining lifecycle rules before implementation |

## Provider scope

Mumble is integrated under U179 and SS-188/189 through the shared host/channel/chat
interface, nested channels, Opus voice, PTT and private text. The client contracts
run against the official Mumble server in Linux CI. File transfer,
whisper targets, positional audio, linked-channel voice and server administration
remain outside the client scope. Trillian remains a navigation reference.

XMPP voice is the next provider investigation. An isolated QXmpp 1.17.0 prototype
accepted encrypted one-to-one calls from Dino through Prosody with audio in both directions,
including repeated calls and rejection of invalid credentials, untrusted certificates
and offers without DTLS. It is not integrated or shipped. Account UX, outgoing call initiation, call permissions,
NAT traversal and reuse of the app's capture/playback path still need implementation
and independent-client tests. IRC remains deferred because it provides text chat.

## Qualification order

New media admission pauses during shared audio backlog or slow screen encoding. Large
member lists use bounded, acknowledged transfers without interrupting chat. On-demand channel search filters host, channel, address and private
contacts without changing voice participation or drafts. Unchanged native/TS
presence and roster payloads are suppressed per connection. Reconnect sends the current state again. Native TS text
interoperability and normal shutdown are checked. Audio settings preserve live
conversation, with exclusive Voice activation/PTT controls and a combined
threshold meter. Unread marks follow the foreground chat position, and opening
a chat does not imply voice participation.

1. Compare capture stages and codecs (U173). Finish automated sustained load, shared-uplink impairment and measured A/V timing/resource checks. Physical hearing, device and Apple notification observations use the [short prepared handoff](development.md#device-checks-with-limited-human-time), retaining scoped prior results under U138. Do not wait for user availability to run technical tests. Measure conversation output, not only packet delivery.
2. Check each direct desktop release before mobile and Store delivery. Track sponsorship, signing accounts and device access separately.

Keep one owner and execution path per capability. Do not split `LocalChannel` merely to reduce lines; an extraction must remove existing responsibilities. Translation catalogs and meaningful negative tests are data/evidence, not implementation bloat.
