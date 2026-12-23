---
layout: default
title: Download SquadSpeak
description: Get SquadSpeak for macOS, Windows or Linux.
cask: squadspeak
macos: "14.4"
chocolatey: squadspeak
scoop: squadspeak
snap: squadspeak
choco_dependency: vcredist140
extras: true
archives:
  arm: squadspeak-macos-arm64.zip
  intel: squadspeak-macos-x86_64.zip
  windows: squadspeak-windows-x86_64.zip
  note: Extract the ZIP. Run bin/vc_redist.x64.exe if included, then bin/squadspeak.exe.
linux_dependencies: |-
  sudo apt update
  sudo apt install --no-install-recommends build-essential libegl1 \
    libfontconfig1 libgl1 libopengl0 libpulse0 libxkbcommon-x11-0 \
    libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 \
    libx11-xcb1 libxcb-xinerama0 libxcb-randr0 libxi6 libsm6 \
    libxrandr2 libgtk-3-0t64 libwayland-cursor0 libwayland-egl1 \
    libopus0 libsamplerate0 \
    libsecret-1-0 libva2 libva-drm2 libva-x11-2 libxtst6 \
    libpipewire-0.3-0t64 libxcb-xinput0 libxcb-util1
pending:
  - { channel: apple-store, platform: "macOS, iPhone, iPad", status: In preparation }
  - { channel: fdroid, platform: "Android", status: Not listed }
  - { channel: flathub, platform: "Linux", status: Not listed }
  - { channel: google-play, platform: "Android", status: Verification pending }
---

{% include downloads.html %}
