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

**With a link**, open the invitation and select **Open SquadSpeak**. If your browser does not open the app, copy the full link and paste it into **Add a room**. Wait for the host or a room administrator to approve your device.

**On the same network**, look for the host in the room list. If the room is missing, ask for a link. You can also enter the host’s DNS name or IP address.

## Invite someone

Select the room name at the bottom, open **Room info** and choose **Copy invitation link**. Send it to the people you want to invite. Check the join requests under the shield before admitting anyone. Links from the host or a room administrator replace the password. A host or administrator must still approve each new device. An ordinary member can share the room address, with the usual password check.

The link includes available local and public addresses. SquadSpeak tries the local network when possible. For DynDNS, open **…** beside the copy button, save a name such as `voice.example.org` once for the host, then copy the link. Include a port such as `voice.example.org:51422` if your router forwards a different port. A local-only link works on the same network or a connected VPN. People outside need a reachable address and an open port.

The invitation stays valid until revoked in **…**. Revoking it cancels waiting requests made through the link. Previously approved devices retain access. Block a device separately if necessary. Anyone with the link can decode its addresses. Copy a fresh link if all the addresses in an old one have changed.

## Build together

Select the hammer, then a floor tile. Pick a bench or table to place it there. Select the object to change it. If you have no building tools, ask the host to give you building rights.

Leave build mode to use the furniture. Select a whiteboard and your avatar walks over to it. Everyone in the room can draw on the board. You can undo your own strokes.

## Start a game

1. Open the room chat. Select **+** and **Arcade**, or walk up to an arcade cabinet if your room has one.
2. Pick a game. The invitation appears in the room. Friends select **Join** to enter the lobby.
3. Choose the number of seats and select **Start game** when everyone is there. Bots take the empty seats.

![Mira invites Robin to Spark Grove in their garden]({{ '/assets/screenshots/garden-invitation.png' | relative_url }})

At the end, the game host can select **Play again** to open a fresh lobby and invite the room back.

## Voice and audio

<a id="voice"></a>

Open **Settings > Input** to select a microphone and tune voice activation, echo cancellation, gain, noise reduction and frequency cuts. Each audio device keeps its own profile. Mute and push-to-talk still work while you adjust it.

![SquadSpeak input and audio settings]({{ '/assets/screenshots/audio-controls.png' | relative_url }})

Use headphones when testing two copies on one computer. This avoids feeding one app's speakers into the other app's microphone.

## Chat and avatars

<a id="chat"></a>

Use the recipient control next to the message field to choose the whole room or whisper to one person. Check the recipient before sending. Messages support Markdown, tables, links and images. The host sets how long messages are kept.

Select your character or a wardrobe to change your name, portrait and outfit. You can also select your name under **Settings > Profile**. Without an office, you can still edit your name and portrait there.

![Avatar frames in SquadSpeak]({{ '/assets/help/avatar-frames.png' | relative_url }})

## Hosting

<a id="hosting"></a>

Keep the hosting app running while you are together. You can join another room from that app while your own room stays open. For an always-on room, start the same program in headless mode with a room name and port. The host decides whether it accepts devices, requires a password and keeps message history.

For Internet hosting, forward both TCP and UDP on the selected port. Voice and screen sharing can fall back to TCP when UDP is unavailable.
