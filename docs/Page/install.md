---
layout: default
title: Release availability
description: SquadSpeak desktop release availability and the planned installation channels.
planned_channels: [apple-store, chocolatey, fdroid, flathub, google-play]
---

<header class="page-heading">
  <p class="eyebrow">Release availability</p>
  <h1>Install SquadSpeak on macOS, Windows or Linux.</h1>
  <p>Use the Microsoft Store on Windows or Homebrew on macOS and Linux. You can also download a package directly from GitHub.</p>
</header>

<section id="microsoft-store" class="install-step">
  <h2>{% include distribution-icon.html channel="microsoft-store" %} Microsoft Store for Windows</h2>
  <p><a class="button" href="{{ site.microsoft_store_url }}">Get Squad Speak from the Microsoft Store</a></p>
  <p>Prefer the command line? Install the same app with WinGet:</p>
  <pre><code>winget install --id {{ site.microsoft_store_url | split: '/' | last }} --source msstore</code></pre>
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

<section id="opendmg" class="install-step">
  <h2>{% include distribution-icon.html channel="opendmg" %} OpenDMG for macOS</h2>
  <p>On macOS 14 or later, open OpenDMG, search for <strong>SquadSpeak</strong>, and choose Get. OpenDMG installs the published GitHub release.</p>
  <p><a class="button" href="https://opendmg.app/#get">Get OpenDMG</a></p>
</section>

{% include distribution-plans.html %}
