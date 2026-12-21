# SquadSpeak

A place to hang out with friends and coworkers. Build a room together, talk,
send messages, sketch on the whiteboard and start one of 15 games without
leaving the call.

One desktop app hosts and joins rooms. No separate server or chat account is
required. Play on the same local network without internet, or invite people
online when they can reach the host. For an always-on room, the same
executable can run headless.

**[Product site](https://yunabraska.github.io/SquadSpeak/)** | **[User documentation](https://yunabraska.github.io/SquadSpeak/documentation.html)** | **[Install](https://yunabraska.github.io/SquadSpeak/install.html)**

[Open release work](docs/roadmap.md#release-work-with-explicit-exit-conditions) · [Office and game ideas](docs/roadmap.md#office-and-game-ideas)

![Robin and Mira in their garden with a Spark Grove game invitation](docs/Page/assets/screenshots/garden-invitation.png)

## Try it

Download the desktop packages from [Releases](https://github.com/YunaBraska/SquadSpeak/releases).
Versions through 2026.12.20 predate the walkable Office and Arcade shown here.
The release notes distinguish automated package checks from device tests that
still need real hardware. See the [user documentation](https://yunabraska.github.io/SquadSpeak/documentation.html) for feature status and setup.

- **macOS:** Native Apple Silicon and Intel builds target macOS 14.4 or newer. Apple Silicon does not need Rosetta. Snapshot packages use an ad-hoc signature. Stable publication requires Developer ID signing, notarization and signed architecture-specific update feeds.
- **Linux:** The current package targets Ubuntu 26.04. Under Wayland, screen sharing currently captures the whole screen; individual windows follow later. Global push-to-talk depends on desktop support; voice activation and the app's own push-to-talk control remain available.
- **Windows:** Native x86_64 archive for Windows 10 version 1903 or newer, with runtime libraries included. Screen audio requires Windows 11 or Server 2022; Windows 10 retains screen video. CI currently runs on Server 2022; Windows 10 runtime verification and publisher signing are pending.
- **Android, iPhone and iPad:** Mobile packages are still in development. Apple mobile builds target iOS and iPadOS 18 or newer.

See the [installation options](https://yunabraska.github.io/SquadSpeak/install.html) for Homebrew and other package managers.
Snapshots are previews and do not replace stable installations.

<details>
<summary>Install the Windows archive</summary>

1. Extract the ZIP into a folder you want to keep.
2. Run `bin/vc_redist.x64.exe` once to install Microsoft's C++ runtime. Windows may ask for administrator permission. If a newer runtime is already installed, keep it.
3. Run `bin/squadspeak.exe`. Keep the extracted folders together; you can create a shortcut to the executable.
4. Open the SquadSpeak icon in the system tray to show your channels.

For a short test with two copies on one PC, download the
[Windows device-test package](https://github.com/YunaBraska/SquadSpeak/releases/latest/download/squadspeak-windows-device-test.zip) instead. Extract it and open
`device-test/Start.cmd`. It includes the same app, two separate test profiles and
German instructions. No developer tools are needed.

</details>

<details>
<summary>Install the Ubuntu 26.04 archive</summary>

Install the runtime libraries once:

```sh
sudo apt update
sudo apt install --no-install-recommends \
  ca-certificates libssl3t64 libopus0 libsamplerate0 libpulse0 libsecret-1-0 \
  fonts-noto-core fonts-noto-cjk libx11-6 libxi6 libxtst6 libx11-xcb1 \
  libxcb-cursor0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-render-util0 \
  libxcb-shape0 libxcb-xinerama0 libxcb-xinput0 libxcb-xkb1 libxcb-util1 \
  libxkbcommon0 libxkbcommon-x11-0 libxrender1 libxrandr2 libxext6 libsm6 libice6 \
  libgl1 libegl1 libopengl0 libvulkan1 libfontconfig1 libfreetype6 libharfbuzz0b \
  libdbus-1-3 dbus libglib2.0-0t64 libgtk-3-0t64 \
  libpipewire-0.3-0t64 libwayland-client0 libwayland-egl1 libwayland-cursor0 \
  libva2 libva-drm2 libva-x11-2 libvdpau1 libgbm1 libdrm2 xdg-desktop-portal
```

Extract the archive for your architecture and run `bin/squadspeak` from the
extracted folder. Keep the entire extracted directory together. Qt 6.12.1 and
FFmpeg 9.0.2 are included. Wayland screen sharing uses the desktop compositor
ScreenCast portal. A desktop
Secret Service, such as GNOME Keyring, stores the device identity. For servers
without one, use the protected identity-file option documented below.

</details>

## Join a conversation

1. Open SquadSpeak on both computers.
2. Press **+**, choose a discovered channel and select **Add**. If discovery does not find it, enter its DNS name or IP address, optionally followed by a port. The default port is `48763`. For Internet hosting, forward both TCP and UDP on that port; voice and screen sharing fall back to TCP when UDP is unavailable.
3. The desktop host approves your device. Enter the channel password if one is set.
4. Double-click the channel to join voice. Select it to read and send messages.

You can read several chats while speaking in one channel. The footer shows your
voice channel. Click it to open its information and controls. Other channels
keep their **...** menu. Your own channel remains available while the app runs.

Approvals belong to the saved cryptographic identity. Changing Wi-Fi or IP address does not create a new identity. Keep the app's identity when moving or backing up a profile; deleting it requires a new approval.

## Connect to TeamSpeak 3 or Mumble

In **+**, enter the server address and select **Add**. SquadSpeak detects the
protocol. Without an explicit port, it checks SquadSpeak on `48763`, Mumble on
`64738`, then TS3 on `9987`. For another port, enter `example.org:12345`, `192.168.1.20:12345`
or `[2001:db8::20]:12345`. Each protocol uses the port you entered.
Enter a password only if the server asks. **Save password** remembers it
securely for the next connection. Channels stay in their server's
hierarchy, with the provider's icon on the host. Double-click to join. Use the same
microphone, push-to-talk and volume settings. Click a member to open **Message**.

SquadSpeak generates and keeps a separate TS3 identity. To use your existing one,
export it from TeamSpeak's **Identities** window, then open **Settings > Profile >
TeamSpeak > Import identity...** in SquadSpeak. Select the `.ini` file, check the
identity ID and confirm **Import**. An active TeamSpeak connection closes. Rejoin
to use the imported identity and its existing server permissions. The identity is
stored encrypted. Your nickname and SquadSpeak identity stay unchanged.
Mumble uses the existing
SquadSpeak certificate identity. Remote control uses the
controlled computer's identity and connection. Server permissions still apply.
The current integration supports Opus voice and text, without requiring the
TeamSpeak client. It does not manage server
permissions, transfer files or send whispers. TS3 chats have no offline delivery
or server-side history. Mumble supports Opus voice, nested channels, channel and
private text, server passwords and channel access tokens. Mumble images, whispers,
linked-channel voice, positional audio and server administration are not supported.
It also has no server-side chat history or offline private delivery. See
[the support limits](docs/roadmap.md#teamspeak-interoperability).

## Make yourself heard

Open **Settings > Input** to select a microphone, see its spectrum and adjust voice activation, echo cancellation, gain, noise reduction and frequency cuts. Each audio device keeps its own profile. Your conversation continues while you adjust settings. Mute and push-to-talk still apply.

New microphone profiles automatically reduce sustained bass rumble and keep signal peaks below the output limit. Gain and low cut each have an **Auto** switch; moving a slider makes that setting manual. Already distorted microphone recordings cannot always be repaired.

![Input settings with automatic levels and individual audio filters](docs/Page/assets/screenshots/audio-controls.png)

The screenshot shows the real settings interface with microphone capture stopped. Echo cancellation is on by default and can be switched off per microphone. Where supported and permitted, it uses the selected speaker device's digital mix, including other apps. Hover over **Echo** to see whether it uses **Speaker audio** or **App audio only**. This reference stays on your computer and is never saved or shared.

Two copies on one computer can feed sound from one copy's speakers back into the other's microphone. The speaker reference is intended to cover both copies; without system-audio access, cancellation only knows each copy's own playback. Keep receiving speakers muted for capture tests, or use headphones for listening. Automatic handling of several open microphones and speakers in the same room is not yet verified.

Screen sharing starts with audio off. Its channel menu shows **App audio** or **Computer audio** before you enable sound. Computer audio may include other applications.

Received voices are levelled locally. **Settings > Output** has separate controls for voices, music and app sounds. The channel menu also lets you lower that channel's music. Microphone and speaker badges on portraits show when either direction is unavailable or muted.

Choose your language in **Settings > Profile**. The interface offers 55 languages, including English, with one written standard per language. Language changes apply immediately.

**Allow remote control** on your personal device gives the other device access to your session, including private messages, profile, games, room actions and push-to-talk. Your shortcut operates the target microphone. Audio from the controlling microphone stays on that device. Only grant this to a device you trust.

## Chat and hosting

- Markdown, tables, links and images live with their channel. History loads in pages as you scroll.
- The host keeps history across restarts and chooses whether new messages expire after 24 hours, 7 days or 30 days. Supporter adds 90, 180 and 360 days; readers do not need a pass.
- In the member list, select the shield beside a person to manage access, building, radio, game creation, moderation and room settings. [Room and server permissions](docs/development.md#remote-room-administration) also apply to headless hosting and [invitations](docs/Page/help/index.md#invite-someone).
- The system bot announces joins and departures and can play radio. Each listener controls music volume independently.
- Hosting and personal participation are separate. A headless server has no microphone, speaker output or personal member.

For a quiet server:

```sh
squadspeak --headless --channel-name "Evening lounge" --port 48763
```

See [server configuration and commands](docs/development.md#headless-server) for passwords, block lists, configuration files and administration.

## Feedback and support

Found a bug or a translation that reads strangely? [Open an issue](https://github.com/YunaBraska/SquadSpeak/issues) with your app version, operating system and steps to reproduce it. Avoid including passwords or private device keys. For security vulnerabilities, use [private reporting](https://github.com/YunaBraska/SquadSpeak/security/advisories/new).

If you would like to support development, [buy Yuna a coffee](https://buymeacoffee.com/YunaBraska).
Voice, chat, radio, remote control and screen sharing are free. Yuna Supporter uses GitHub sign-in and adds more own channels, avatars and longer chat history. The one-time 12 USD tier is being prepared and is not available for purchase yet. It will cover one year across participating apps, with no device limit and up to seven days between online checks.

On macOS, use `make build`, `make test`, `make run`, `make check` (full local checks) or `make package` (local package only).
[Build and test](docs/development.md) · [Later features](docs/roadmap.md#explicitly-after-the-first-release)

## License

Copyright (c) 2026 YunaBraska. SquadSpeak's project code is available under
[GPL-3.0-only](LICENSE). Third-party components and media retain their own
licenses; see the [dependency notices](docs/third-party/README.txt) and
[audio fixture sources](tests/audio/README.md).
