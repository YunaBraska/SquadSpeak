#include "tray_menu.hpp"
#include "local_channel.hpp"
#include "radio_player.hpp"
#include "voice_session.hpp"
#include <QAction>
#include <QCoreApplication>
#include <QMenu>
#include <QStyleOptionMenuItem>

void TrayMenu::initStyleOption(QStyleOptionMenuItem* option, const QAction* action) const {
    QMenu::initStyleOption(option, action);
    if (!action->property("destructive").toBool()) return;
    const bool dark = option->palette.color(QPalette::Window).lightnessF() < 0.5;
    QColor danger(dark ? "#f295ad" : "#aa3554");
    if (!action->isEnabled()) danger.setAlphaF(0.45);
    for (const auto role : {QPalette::Text, QPalette::WindowText, QPalette::ButtonText, QPalette::HighlightedText})
        option->palette.setColor(role, danger);
    // Keep a visible selection without putting red text on the system's blue.
    option->palette.setColor(QPalette::Highlight, dark ? QColor("#44303a") : QColor("#fae7ec"));
}

void addTrayQuickActions(TrayMenu& menu, VoiceSession& session, LocalChannel& channel, RadioPlayer& radio,
                         const std::function<void()>& leaveRequested,
                         const std::function<void(const QString&)>& joinRequested) {
    const auto translate = [](const char* text) { return QCoreApplication::translate("Channels", text); };
    auto* mute = menu.addAction(translate("Mute microphone"));
    mute->setObjectName("trayMuteInput");
    mute->setCheckable(true);

    auto* deafen = menu.addAction(translate("Mute speakers"));
    deafen->setObjectName("trayMuteOutput");
    deafen->setCheckable(true);

    auto* leave = menu.addAction(translate("Leave"));
    leave->setObjectName("trayLeaveVoice");
    leave->setProperty("destructive", true);

    auto* radioAction = menu.addAction(translate("Radio"));
    radioAction->setObjectName("trayRadio");
    radioAction->setCheckable(true);

    auto* recent = menu.addMenu(QCoreApplication::translate("Channels", "Recent"));
    recent->setObjectName("trayRecent");
    const QMap<QString, QIcon> providerIcons{
        {"", QIcon(":/qt/qml/SquadSpeak/ui/icons/app.png")},
        {"teamspeak", QIcon(":/qt/qml/SquadSpeak/ui/icons/teamspeak.png")},
        {"mumble", QIcon(":/qt/qml/SquadSpeak/ui/icons/mumble.png")}};
    const auto updateRecent = [recent, &channel, joinRequested, providerIcons] {
        recent->setTitle(QCoreApplication::translate("Channels", "Recent"));
        const bool remote = channel.remoteMode();
        const auto view = channel.remoteView();
        const auto entries = remote ? view.value("channels").toList() : channel.savedChannels();
        const auto active = remote ? view.value("joinedHostId").toString() : channel.joinedHostId();
        const bool allowed = channel.ready() && (!remote || channel.remoteAllowed());
        QSet<QString> hosts;
        qsizetype index = 0;
        for (const auto& value : entries) {
            const auto entry = value.toMap();
            if (entry.value("private").toBool() || entry.value("lastJoined").toLongLong() <= 0) continue;
            const auto id = entry.value("id").toString();
            const auto device = entry.value("deviceId", id).toString();
            if (hosts.contains(device)) continue;
            hosts.insert(device);
            auto actions = recent->actions();
            QAction* action = index < actions.size() ? actions[index] : nullptr;
            if (!action) {
                action = recent->addAction(QString{});
                action->setCheckable(true);
                QObject::connect(action, &QAction::triggered, recent, [&channel, joinRequested, action] {
                    const auto id = action->data().toString();
                    // A checked item describes the connection, not a pending
                    // click whose game/password confirmation may be canceled.
                    action->setChecked(id == (channel.remoteMode()
                        ? channel.remoteView().value("joinedHostId").toString() : channel.joinedHostId()));
                    if (joinRequested) { joinRequested(id); return; }
                    if (channel.remoteMode()) channel.remoteAction("join", {{"hostId", id}});
                    else channel.joinSaved(id);
                });
            }
            QString owner = entry.value("ownerName").toString();
            if (owner.isEmpty()) {
                const auto address = entry.value("address").toString();
                owner = (address.contains(':') ? '[' + address + ']' : address)
                    + ':' + entry.value("port").toString();
            }
            const auto name = entry.value("name").toString();
            auto label = owner == name ? name : owner + " · " + name;
            action->setText(label.replace('&', "&&"));
            action->setData(id);
            action->setChecked(id == active);
            action->setEnabled(allowed && id != active);
            const auto provider = entry.value("protocol").toString();
            const auto icon = providerIcons.value(provider, providerIcons.value(""));
            if (action->icon().cacheKey() != icon.cacheKey()) action->setIcon(icon);
            if (++index == 8) break;
        }
        const auto actions = recent->actions();
        for (auto position = index; position < actions.size(); ++position) {
            recent->removeAction(actions[position]);
            actions[position]->deleteLater();
        }
        recent->menuAction()->setEnabled(allowed && index > 0);
    };
    QObject::connect(&channel, &LocalChannel::hostsChanged, recent, updateRecent);
    QObject::connect(&channel, &LocalChannel::stateChanged, recent, updateRecent);
    QObject::connect(&channel, &LocalChannel::remoteChanged, recent, updateRecent);
    QObject::connect(&session, &VoiceSession::preferencesChanged, recent, updateRecent);
    updateRecent();

    const auto update = [mute, deafen, leave, radioAction, &session, &channel, &radio, translate] {
        const bool remote = channel.remoteMode();
        const auto remoteView = channel.remoteView();
        const bool muted = remote ? remoteView.value("muted").toBool() : session.muted();
        const bool deafened = remote ? remoteView.value("deafened").toBool() : session.deafened();
        const bool joined = remote ? remoteView.value("joined").toBool() : channel.joined();
        mute->setText(translate(muted ? "Unmute microphone" : "Mute microphone"));
        mute->setChecked(muted);
        mute->setVisible(joined);
        mute->setEnabled(!remote || channel.remoteAllowed());
        deafen->setText(translate(deafened ? "Enable speakers" : "Mute speakers"));
        deafen->setChecked(deafened);
        deafen->setVisible(joined);
        deafen->setEnabled(!remote || channel.remoteAllowed());
        leave->setText(translate("Leave"));
        leave->setVisible(joined);
        leave->setEnabled(!remote || channel.remoteAllowed());
        radioAction->setText(translate("Radio"));
        radioAction->setChecked(radio.active());
        radioAction->setEnabled(!remote && (radio.active() || !radio.selectedId().isEmpty()));
    };
    QObject::connect(mute, &QAction::triggered, &menu, [&session, &channel, update](bool checked) {
        const bool accepted = channel.remoteMode()
            ? channel.remoteAction("mute", {{"value", checked}})
            : session.setMuted(checked);
        if (!accepted) update();
    });
    QObject::connect(deafen, &QAction::triggered, &menu, [&session, &channel, update](bool checked) {
        const bool accepted = channel.remoteMode()
            ? channel.remoteAction("deafen", {{"value", checked}})
            : session.setDeafened(checked);
        if (!accepted) update();
    });
    QObject::connect(leave, &QAction::triggered, &menu, [&channel, update, leaveRequested] {
        if (leaveRequested) { leaveRequested(); return; }
        const bool accepted = channel.remoteMode() ? channel.remoteAction("leave") : channel.leave();
        if (!accepted) update();
    });
    QObject::connect(radioAction, &QAction::triggered, &menu, [&channel, &radio, update](bool checked) {
        if (channel.remoteMode()) { update(); return; }
        const bool accepted = checked ? radio.play(radio.selectedId()) : radio.stop();
        if (!accepted) update();
    });
    QObject::connect(&menu, &QMenu::aboutToShow, &menu, update);
    QObject::connect(&session, &VoiceSession::preferencesChanged, &menu, update);
    QObject::connect(&channel, &LocalChannel::stateChanged, &menu, update);
    QObject::connect(&channel, &LocalChannel::remoteChanged, &menu, update);
    QObject::connect(&radio, &RadioPlayer::changed, &menu, update);
    update();
}
