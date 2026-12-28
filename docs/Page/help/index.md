---
layout: default
help: true
title: SquadSpeak help
description: Open a room, invite friends, build together, start an Arcade game and set up voice and chat.
---

# SquadSpeak help

One person keeps SquadSpeak open to host the room. Everyone else joins from their own copy. On the same local network you can talk, chat and play without an internet connection.

**Using an older version?** Releases through {{ site.last_classic_release }} use the channel list. For the Office, room links and Arcade, everyone needs a [newer build]({{ '/install.html' | relative_url }}).

## Join a conversation

**With a link**, open the invitation and select **Open SquadSpeak**. If your browser does not open the app, copy the full link. Select the room name at the bottom of SquadSpeak, choose **Add a room**, paste the link and select **Join**. Wait for the host or a room administrator to approve your device.

**On the same network**, look for the host in the room list. If the room is missing, ask for a link. You can also enter the host’s DNS name, IP address or short room code. **Add** opens the room for a preview while you stay in your current voice conversation.

## Invite someone

Open **Hosts** and select the copy icon beside **+** to share the current room. **+** opens **Add a room**. You can also copy or manage the link in **Room info**. Send it to the people you want to invite. Check the join requests under the shield before admitting anyone. Links from the host or a room administrator replace the password. A host or administrator must still approve each new device. An ordinary member can share the room address, with the usual password check.

The link includes available local and public addresses. SquadSpeak tries the local network when possible. For DynDNS, open **…** beside the copy button, save a name such as `voice.example.org` once for the host, then copy the link. Include a port such as `voice.example.org:51422` if your router forwards a different port. A local-only link works on the same network or a connected VPN. People outside need a reachable address and an open port.

The invitation stays valid until revoked in **…**. Revoking it cancels waiting requests made through the link. Previously approved devices retain access. Block a device separately if necessary. Anyone with the link can decode its addresses. Copy a fresh link if all the addresses in an old one have changed.

## Build together

Select the hammer, then a tile. The three selectors show the object, floor and wall at that spot. Pick one to change it. People stay visible while you build. If the hammer is missing, ask the host for building rights.

To divide a room, choose **Wall**, pick an edge with the arrows and select a material. The door icon opens a passage through that wall. Everyone stays in the same chat and voice room. Use the door with a plus on the outer edge to connect rooms.

Leave build mode to use the furniture. Select a whiteboard and your avatar walks over to it. Everyone in the room can draw on the board. You can undo your own strokes.

## Start a game

1. Select the arcade cabinet in the garden. If your room needs one, a builder can select the hammer, a floor tile and **Interactive furniture**.
2. Pick a game. The invitation appears in the room. If you were browsing your own room without voice, choosing a game connects you with your microphone muted. Friends select **Join** to enter the lobby.
3. Choose the number of seats. To play together against two bots, choose four seats with two teams. Drag your friend to the open seat on your team, or tap your friend and then the seat.
4. Select **Start game** when everyone is there. Bots take the empty seats.

![Mira invites Robin to Spark Grove in their garden]({{ '/assets/screenshots/garden-invitation.png' | relative_url }})

At the end, the game host can select **Play again** to open a fresh lobby and invite the room back.

## Voice and audio

<a id="voice"></a>

Open **Settings > Input** to select a microphone and tune voice activation, echo cancellation, gain, noise reduction and frequency cuts. Each audio device keeps its own profile. Mute and push-to-talk still work while you adjust it.

![SquadSpeak input and audio settings]({{ '/assets/screenshots/audio-controls.png' | relative_url }})

The radio keeps playing during silent screen sharing. Shared audio takes priority while it is audible. The radio resumes after half a second of silence.

Use headphones when testing two copies on one computer. This avoids feeding one app's speakers into the other app's microphone.

## Chat and avatars

<a id="chat"></a>

Use the recipient control next to the message field to choose the whole room or whisper to one person. Check the recipient before sending. Messages support Markdown, tables, links and images. The host sets how long messages are kept.

Select the wardrobe in the garden to change your name, portrait and outfit.

![Avatar frames in SquadSpeak]({{ '/assets/help/avatar-frames.png' | relative_url }})

## Hosting

<a id="hosting"></a>

Keep the hosting app running while you are together. You can join another room from that app while your own room stays open. For an always-on room, start the same program in headless mode with a room name and port. The host decides whether it accepts devices, requires a password and keeps message history.

For Internet hosting, forward both TCP and UDP on the selected port. Voice and screen sharing can fall back to TCP when UDP is unavailable.
