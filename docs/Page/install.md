---
layout: default
title: Release availability
description: SquadSpeak desktop release availability and the planned installation channels.
planned_channels: [apple-store, chocolatey, fdroid, flathub, google-play, microsoft-store, opendmg, winget]
---

<header class="page-heading">
  <p class="eyebrow">Release availability</p>
  <h1>Install SquadSpeak on macOS, Windows or Linux.</h1>
  <p>Install with Homebrew on macOS or Linux, or download a package for macOS, Linux or Windows.</p>
</header>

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

{% include distribution-plans.html %}
