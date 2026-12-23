---
layout: default
title: Release availability
description: SquadSpeak desktop release availability and the planned installation channels.
planned_channels: [apple-store, fdroid, flathub, google-play, winget]
---

<header class="page-heading">
  <p class="eyebrow">Release availability</p>
  <h1>Install SquadSpeak on macOS, Windows or Linux.</h1>
  <p>Stores may offer an earlier version. For the latest desktop release, download SquadSpeak from GitHub.</p>
  <p class="actions"><a class="button" href="{{ site.repository }}/releases/latest">Download the latest desktop release</a></p>
  <p>Looking for the Office and Arcade? Releases through {{ site.last_classic_release }} predate these features. Check the release notes before installing.</p>
</header>

<section id="microsoft-store" class="install-step">
  <h2>{% include distribution-icon.html channel="microsoft-store" %} Microsoft Store for Windows</h2>
  <p><a class="button" href="{{ site.microsoft_store_url }}">Get Squad Speak from the Microsoft Store</a></p>
</section>

<section id="scoop" class="install-step">
  <h2>Scoop for Windows</h2>
  <p>In PowerShell with <a href="https://scoop.sh/">Scoop</a> installed, add the <a href="https://github.com/YunaBraska/scoop-bucket">NanoNative bucket</a> once:</p>
  <pre><code>scoop bucket add extras
scoop bucket add nanonative https://github.com/YunaBraska/scoop-bucket
scoop install nanonative/squadspeak</code></pre>
  <p>Already added the bucket? Run <code>scoop update</code> instead of adding it again. To update SquadSpeak, run <code>scoop update squadspeak</code>.</p>
</section>

<section id="chocolatey" class="install-step">
  <h2>{% include distribution-icon.html channel="chocolatey" %} Chocolatey for Windows</h2>
  <p>Open PowerShell as an administrator. On a new PC, install the Microsoft Visual C++ runtime first. SquadSpeak packages through 2026.12.22 need it.</p>
  <pre><code>choco install vcredist140
choco install squadspeak</code></pre>
  <p><a class="button" href="https://community.chocolatey.org/packages/squadspeak">View SquadSpeak on Chocolatey</a></p>
</section>

<section class="install-step">
  <h2>{% include distribution-icon.html channel="github" %} GitHub download</h2>
  <p>On macOS 14.4 or later, download SquadSpeak for <a href="{{ site.repository }}/releases/latest/download/squadspeak-macos-arm64.zip">Apple silicon</a> or <a href="{{ site.repository }}/releases/latest/download/squadspeak-macos-x86_64.zip">Intel</a>. Open the ZIP and drag <code>squadspeak.app</code> to Applications.</p>
  <p>On Windows, extract the entire <a href="{{ site.repository }}/releases/latest/download/squadspeak-windows-x86_64.zip">Windows x64 ZIP</a>. If it includes <code>bin/vc_redist.x64.exe</code>, run it once. Then open <code>bin/squadspeak.exe</code>.</p>
  <p>On Linux, choose the archive for your processor and check the Ubuntu prerequisites below.</p>
  <p><a class="button" href="https://github.com/YunaBraska/SquadSpeak/releases">View releases</a></p>
</section>

<section id="homebrew" class="install-step">
  <h2>{% include distribution-icon.html channel="homebrew" %} Homebrew</h2>
  <h3>macOS</h3>
  <pre><code>brew install --cask yunabraska/tap/squadspeak</code></pre>
  <h3>Linux</h3>
  <p>For a single command, use <a href="#snap-store">Snap</a>. With <a href="https://docs.brew.sh/Homebrew-on-Linux">Homebrew on Ubuntu 26.04</a>, install the desktop and audio libraries first.</p>
  <details>
    <summary>First install: Ubuntu 26.04 prerequisites</summary>
    <pre><code>sudo apt update
sudo apt install --no-install-recommends build-essential libegl1 \
  libfontconfig1 libgl1 libopengl0 libpulse0 libxkbcommon-x11-0 \
  libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 \
  libx11-xcb1 libxcb-xinerama0 libxcb-randr0 libxi6 libsm6 \
  libxrandr2 libgtk-3-0t64 libwayland-cursor0 libwayland-egl1 \
  libopus0 libsamplerate0 \
  libsecret-1-0 libva2 libva-drm2 libva-x11-2 libxtst6 \
  libpipewire-0.3-0t64 libxcb-xinput0 libxcb-util1</code></pre>
  </details>
  <pre><code>brew install --formula yunabraska/tap/squadspeak</code></pre>
  <p>Can’t find the app? <a href="https://github.com/YunaBraska/homebrew-tap#homebrew-cannot-find-the-app">Check which package list Homebrew uses</a>.</p>
</section>

<section id="snap-store" class="install-step">
  <h2>Snap Store for Linux</h2>
  <p>On a Linux system with Snap installed, run:</p>
  <pre><code>sudo snap install squadspeak</code></pre>
  <p><a class="button" href="https://snapcraft.io/squadspeak">View SquadSpeak in the Snap Store</a></p>
</section>

<section id="opendmg" class="install-step">
  <h2>{% include distribution-icon.html channel="opendmg" %} OpenDMG for macOS</h2>
  <p>Use OpenDMG on macOS 14.4 or later to install SquadSpeak from its official GitHub release.</p>
  <p><a class="button" href="{{ site.opendmg_url }}">View SquadSpeak on OpenDMG</a></p>
</section>

{% include distribution-plans.html %}
