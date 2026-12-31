#pragma once

#include "event_wait.hpp"
#include "local_channel.hpp"

// A previous room can leave the process-wide sender in its five-second
// cooldown. A join refused as busy does not turn into a pending admission.
inline bool waitForMediaAdmission() {
    return waitForEvents([] { return !squad::MediaTransport::overloaded(); }, 6000);
}

// The target ID is set when the request starts, before the host accepts voice.
inline bool waitForVoiceJoin(LocalChannel& channel, const QString& hostId) {
    return waitForEvents(&channel, &LocalChannel::stateChanged, [&] {
        return channel.joined() && channel.joinedHostId() == hostId;
    });
}

inline bool joinSavedVoice(LocalChannel& channel, const QString& hostId) {
    return waitForMediaAdmission() && channel.joinSaved(hostId) && waitForVoiceJoin(channel, hostId);
}
