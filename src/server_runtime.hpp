#pragma once

#include "license.hpp"
#include "local_channel.hpp"
#include "radio_player.hpp"

#include <QLockFile>
#include <memory>

// Own the locks for the complete server lifetime. A default client keeps its
// personal settings path even when reusing an existing legacy server profile.
class ServerProfile final {
public:
    explicit ServerProfile(const QString& requested);
    bool acquire();
    [[nodiscard]] QString diagnostic() const;
    [[nodiscard]] const QString& clientPath() const { return clientPath_; }
    [[nodiscard]] const QString& serverPath() const { return serverPath_; }
    std::optional<TlsIdentity> loadIdentity(const QString& path);

private:
    bool default_;
    QString clientPath_, serverPath_;
    QLockFile lock_;
    std::unique_ptr<QLockFile> legacyLock_, identityLock_;
    const char* error_ = nullptr;
};

// Both entrypoints construct the same channel host, radio and entitlement.
// LocalChannel::initialize selects whether the host has a local client.
struct ServerRuntime final {
    ServerRuntime(VoiceSession& session, ServerProfile& profile, const QString& identityPath, bool hostOnly);

    License license;
    LocalChannel channel;
    RadioPlayer radio;

private:
    // Load and lock the identity before any server state is constructed.
    ServerRuntime(VoiceSession& session, const QString& path, const QString& identityPath,
                  std::optional<TlsIdentity> identity, bool hostOnly);
};
