# App Store listing

This file is the review source for the Squad Speak Chat App Store Connect record. The public listing and privacy page must match it.

| Field | Value |
| --- | --- |
| Bundle ID | `berlin.yuna.squadspeak` |
| SKU | `berlin.yuna.squadspeak` |
| Primary category | Social Networking |
| Support URL | `https://github.com/YunaBraska/SquadSpeak/issues` |
| Marketing URL | `https://yunabraska.github.io/SquadSpeak/` |
| Privacy URL | `https://yunabraska.github.io/SquadSpeak/privacy.html` |

## English (U.S.)

**Name:** Squad Speak Chat

**Subtitle:** Voice and channel chat

**Keywords:** voice,chat,local network,private,channels,audio

**Description (macOS and iOS):**

Host or join a voice channel with people you choose. Keep voice, text chat and audio controls together without needing a central chat account.

## App review blockers

- Apple Store builds omit the radio catalogue, playback and station controls. Verify voice chat and shared screen audio still work. Check the privacy declaration for voice, messaging, user-operated hosts and third-party connections.

- The current public product is still under development. Do not submit it for App Review until the voice-continuity and user-generated-content safety review is complete.
- Use the [App Review explanation](../app-review.md) for host responsibility, blocking limits and the unresolved Guideline 1.2 question. The sandboxed package still needs its own microphone, network, image-helper, screen-sharing and restart checks. A successful direct-download test does not prove sandbox behavior.
- Screenshots: `docs/app-store/screenshots/mac/en-US/audio-settings.png` is 1280×800 with no alpha channel. Add up to nine further real macOS screenshots in the same accepted format.
- To refresh iPhone and iPad screenshots, run the PR workflow manually with `apple_screenshots=true`. Inspect the `apple-store-screenshots` artifact for native dimensions, legibility and personal data before attaching images in App Store Connect. This job does not sign, publish or upload to Apple.
