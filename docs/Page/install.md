---
layout: default
title: Download SquadSpeak
description: Get SquadSpeak for macOS, Windows or Linux.
---

<header class="page-heading">
  <h1>Download SquadSpeak</h1>
  <div class="actions">
    <a class="button" href="{{ site.repository }}/releases/latest">{% include distribution-icon.html channel="github" %} GitHub</a>
    <a id="opendmg" class="button secondary" href="{{ site.opendmg_url }}">{% include distribution-icon.html channel="opendmg" %} OpenDMG</a>
    <a id="microsoft-store" class="button secondary" href="{{ site.microsoft_store_url }}">{% include distribution-icon.html channel="microsoft-store" %} Microsoft Store</a>
    <a id="snap-store" class="button secondary" href="https://snapcraft.io/squadspeak">Snap Store</a>
  </div>
</header>

<section class="install-step" id="homebrew">
  <h2>{% include distribution-icon.html channel="homebrew" %} Homebrew <small>macOS 14.4+</small></h2>
  <pre><code>brew install --cask yunabraska/tap/squadspeak</code></pre>
  <details>
    <summary>Homebrew not working? Fix an old tap or formula</summary>
    <p>Use <code>--cask</code> on Mac. The formula is for Linux. Check your tap:</p>
    <pre><code>brew tap-info yunabraska/tap</code></pre>
    <p><strong>From</strong> points to an old folder? Switch to the <a href="https://github.com/YunaBraska/homebrew-tap">public tap</a> below. Already using it? Run only <code>brew update</code>.</p>
    <pre><code>brew tap --custom-remote yunabraska/tap https://github.com/YunaBraska/homebrew-tap.git
brew update</code></pre>
    <p>Untrusted tap? If you trust this app, allow just its cask:</p>
    <pre><code>brew trust --cask yunabraska/tap/squadspeak</code></pre>
    <p>Retry the install command above.</p>
  </details>
  <p>Mac ZIP: <a href="{{ site.repository }}/releases/latest/download/squadspeak-macos-arm64.zip">Apple silicon</a> · <a href="{{ site.repository }}/releases/latest/download/squadspeak-macos-x86_64.zip">Intel</a></p>
</section>

<section class="install-step">
  <h2>Windows</h2>
  <details>
    <summary>Windows x64 ZIP</summary>
    <p>Extract the <a href="{{ site.repository }}/releases/latest/download/squadspeak-windows-x86_64.zip">ZIP</a>. Run <code>bin/vc_redist.x64.exe</code> if included, then <code>bin/squadspeak.exe</code>.</p>
  </details>
  <details id="chocolatey">
    <summary>{% include distribution-icon.html channel="chocolatey" %} Chocolatey · Administrator PowerShell</summary>
    <pre><code>choco install vcredist140
choco install squadspeak</code></pre>
    <a href="https://community.chocolatey.org/packages/squadspeak">View package</a>
  </details>
  <details id="scoop">
    <summary>Scoop · PowerShell</summary>
    <p>Add missing buckets once:</p>
    <pre><code>scoop bucket add extras
scoop bucket add nanonative https://github.com/YunaBraska/scoop-bucket</code></pre>
    <pre><code>scoop install nanonative/squadspeak</code></pre>
  </details>
</section>

<section class="install-step">
  <h2>Linux</h2>
  <pre><code>sudo snap install squadspeak</code></pre>
  <details>
    <summary>{% include distribution-icon.html channel="homebrew" %} Homebrew · Ubuntu 26.04</summary>
    <pre><code>sudo apt update
sudo apt install --no-install-recommends build-essential libegl1 \
  libfontconfig1 libgl1 libopengl0 libpulse0 libxkbcommon-x11-0 \
  libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 \
  libx11-xcb1 libxcb-xinerama0 libxcb-randr0 libxi6 libsm6 \
  libxrandr2 libgtk-3-0t64 libwayland-cursor0 libwayland-egl1 \
  libopus0 libsamplerate0 \
  libsecret-1-0 libva2 libva-drm2 libva-x11-2 libxtst6 \
  libpipewire-0.3-0t64 libxcb-xinput0 libxcb-util1</code></pre>
    <pre><code>brew install --formula yunabraska/tap/squadspeak</code></pre>
  </details>
</section>
