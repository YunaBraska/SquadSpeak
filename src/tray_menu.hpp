#pragma once
#include <functional>
#include <QMenu>

class LocalChannel;
class RadioPlayer;
class VoiceSession;

class TrayMenu final : public QMenu {
public:
    using QMenu::QMenu;
protected:
    void initStyleOption(QStyleOptionMenuItem* option, const QAction* action) const override;
};

// Adds voice, radio and recent-host controls using the existing saved channels.
void addTrayQuickActions(TrayMenu& menu, VoiceSession& session, LocalChannel& channel, RadioPlayer& radio,
                         const std::function<void()>& leaveRequested = {},
                         const std::function<void(const QString&)>& joinRequested = {},
                         const std::function<void(const QString&)>& stationsRequested = {});
