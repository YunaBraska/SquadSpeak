---
layout: default
title: Host or join a voice chat
description: Host your own voice chat, share your screen or join friends on TeamSpeak 3 and Mumble. A command-line host can keep a channel online.
---

<section class="hero">
  <div class="hero-copy">
    <p class="eyebrow">Voice chat and screen sharing</p>
    <h1>Talk and share your screen in a channel you host.</h1>
    <p class="lead">Join a nearby SquadSpeak channel or host one for your group. You can also join TeamSpeak 3 and Mumble servers. To keep your own channel online without an open app window, run the server from the command line.</p>
    <p class="actions"><a class="button" href="documentation.html">Explore SquadSpeak</a><a class="button secondary" href="install.html">Release availability</a></p>
  </div>
  <figure class="hero-art">
    <a href="{{ '/assets/screenshots/workspace-light.png' | relative_url }}"><img src="{{ '/assets/screenshots/workspace-light.png' | relative_url }}" width="1120" height="760" fetchpriority="high" alt="Example Campfire chat beside expanded SquadSpeak and TeamSpeak channel trees and a collapsed Mumble host. Mira's active speaker portrait appears in the voice strip."></a>
    <figcaption>An example Campfire conversation stays open while Mira's received voice activity appears in the footer. SquadSpeak and TeamSpeak channels are expanded, with the saved Mumble host alongside. Extra hosted channels are a Supporter feature. Select any screenshot to see it full size.</figcaption>
  </figure>
</section>

<section class="section">
  <h2>Start a channel without creating an account.</h2>
  <p class="section-intro">Use a local-network host name or an address you control. Each running app can host a channel. No general chat account is required.</p>
  <div class="feature-grid">
    <article class="feature"><h3>Your space, your host</h3><p>Discover nearby channels or enter a server address. Channel owners decide who can join their SquadSpeak host.</p></article>
    <article class="feature"><h3>More than voice</h3><p>Share Markdown, images and your screen. Keep private conversations alongside channels, grouped by host.</p></article>
    <article class="feature"><h3>Familiar servers</h3><p>Join TeamSpeak 3 and Mumble channels in the same interface. Provider symbols keep external connections recognisable.</p></article>
  </div>
</section>

<section class="section">
  <h2>Keep the chat beside your game.</h2>
  <p class="section-intro">Use a small window beside your game, or give chat more room. Collapse host groups, find a channel and keep your voice connection visible in the footer.</p>
  <div class="screenshot-grid workspace-gallery">
    <figure><a href="{{ '/assets/screenshots/workspace-compact.png' | relative_url }}"><img src="{{ '/assets/screenshots/workspace-compact.png' | relative_url }}" width="390" height="760" loading="lazy" alt="Example Campfire conversation with Mira's active speaker portrait and the current voice channel in the footer."></a><figcaption>An example chat and its active speaker stay visible in a compact window.</figcaption></figure>
    <figure><a href="{{ '/assets/screenshots/workspace-dark.png' | relative_url }}"><img src="{{ '/assets/screenshots/workspace-dark.png' | relative_url }}" width="1120" height="760" loading="lazy" alt="Wide dark example Campfire conversation with Mira's active speaker portrait, expanded SquadSpeak and Mumble trees, and a collapsed TeamSpeak host."></a><figcaption>The example chat and speaker view in dark appearance, with SquadSpeak and Mumble channels expanded.</figcaption></figure>
  </div>
</section>

<section class="section audio-showcase">
  <div>
    <h2>Adjust your microphone and listening levels.</h2>
    <p class="section-intro">Start with automatic settings. Adjust echo, gain, noise reduction and frequency filters when you need to. Switch each filter off to compare.</p>
    <p class="section-intro">Personal listening levels help with quiet friends. Music, voices and app sounds have separate volume controls.</p>
  </div>
  <figure><a href="{{ '/assets/screenshots/audio-controls.png' | relative_url }}"><img src="{{ '/assets/screenshots/audio-controls.png' | relative_url }}" width="720" height="760" loading="lazy" alt="Microphone settings with voice activation, automatic threshold and separate switches and sliders for echo, gain, denoise, highpass and lowpass filters."></a><figcaption>Current input controls, shown with microphone preview stopped.</figcaption></figure>
</section>

<section class="section">
  <h2>Get SquadSpeak for your desktop.</h2>
  <div class="install-options">
    <article class="install-option"><h3>{% include distribution-icon.html channel="opendmg" %} OpenDMG</h3><p>Install the Mac app from its published GitHub release.</p><a href="{{ site.opendmg_url }}">View SquadSpeak on OpenDMG</a></article>
    <article class="install-option"><h3>{% include distribution-icon.html channel="microsoft-store" %} Microsoft Store</h3><p>Install Squad Speak on Windows.</p><a href="{{ site.microsoft_store_url }}">Get Squad Speak for Windows</a></article>
    <article class="install-option"><h3>Scoop</h3><p>Install Squad Speak on Windows from the NanoNative bucket.</p><a href="install.html#scoop">Install with Scoop</a></article>
    <article class="install-option"><h3>{% include distribution-icon.html channel="github" %} GitHub download</h3><p>Choose a published desktop package and check its release notes.</p><a href="https://github.com/YunaBraska/SquadSpeak/releases">Browse stable releases</a></article>
    <article class="install-option"><h3>{% include distribution-icon.html channel="homebrew" %} Homebrew</h3><p>Install on macOS or Linux with the YunaBraska tap.</p><a href="install.html#homebrew">Install with Homebrew</a></article>
    <article class="install-option"><h3>Snap Store</h3><p>Install SquadSpeak on Linux with Snap.</p><a href="install.html#snap-store">Install with Snap</a></article>
  </div>
  <p><a href="install.html#planned-distribution">Planned distribution</a></p>
</section>
