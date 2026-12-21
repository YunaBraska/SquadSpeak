#pragma once

#include "event_wait.hpp"
#include "local_channel.hpp"

// The target ID is set when the request starts, before the host accepts voice.
inline bool waitForVoiceJoin(LocalChannel& channel, const QString& hostId) {
    return waitForEvents(&channel, &LocalChannel::stateChanged, [&] {
        return channel.joined() && channel.joinedHostId() == hostId;
    });
}

inline bool joinSavedVoice(LocalChannel& channel, const QString& hostId) {
    return channel.joinSaved(hostId) && waitForVoiceJoin(channel, hostId);
}
