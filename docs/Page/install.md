---
layout: default
title: Release availability
description: SquadSpeak desktop release availability and the planned installation channels.
planned_channels: [apple-store, fdroid, flathub, google-play, winget]
---

<header class="page-heading">
  <p class="eyebrow">Release availability</p>
  <h1>Install SquadSpeak on macOS, Windows or Linux.</h1>
  <p>One app lets you open a room or join friends. Download the package for your computer and keep its files together.</p>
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
  <p>To update Squad Speak, run <code>scoop update squadspeak</code>.</p>
</section>

<section id="chocolatey" class="install-step">
  <h2>{% include distribution-icon.html channel="chocolatey" %} Chocolatey for Windows</h2>
  <p>In an administrator PowerShell window with Chocolatey installed, run:</p>
  <pre><code>choco install squadspeak</code></pre>
  <p><a class="button" href="https://community.chocolatey.org/packages/squadspeak">View SquadSpeak on Chocolatey</a></p>
</section>

<section class="install-step">
  <h2>{% include distribution-icon.html channel="github" %} GitHub download</h2>
  <p>Choose the package for your operating system and processor.</p>
  <p><a class="button" href="https://github.com/YunaBraska/SquadSpeak/releases">View releases</a></p>
</section>

<section id="homebrew" class="install-step">
  <h2>{% include distribution-icon.html channel="homebrew" %} Homebrew</h2>
  <h3>macOS</h3>
  <pre><code>brew install --cask yunabraska/tap/squadspeak</code></pre>
  <h3>Linux</h3>
  <pre><code>brew install --formula yunabraska/tap/squadspeak</code></pre>
</section>

<section id="snap-store" class="install-step">
  <h2>Snap Store for Linux</h2>
  <p>On a Linux system with Snap installed, run:</p>
  <pre><code>sudo snap install squadspeak</code></pre>
  <p><a class="button" href="https://snapcraft.io/squadspeak">View SquadSpeak in the Snap Store</a></p>
</section>

<section id="opendmg" class="install-step">
  <h2>{% include distribution-icon.html channel="opendmg" %} OpenDMG for macOS</h2>
  <p>Use OpenDMG on macOS 14 or later to install SquadSpeak from its official GitHub release.</p>
  <p><a class="button" href="{{ site.opendmg_url }}">View SquadSpeak on OpenDMG</a></p>
</section>

{% include distribution-plans.html %}
