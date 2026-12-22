#include "tray_menu.hpp"
#include "local_channel.hpp"
#include "radio_player.hpp"
#include "voice_session.hpp"
#include <QAction>
#include <QCoreApplication>
#include <QMenu>
#include <QStyleOptionMenuItem>
#include <memory>
#include <algorithm>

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
                         const std::function<void(const QString&)>& joinRequested,
                         const std::function<void(const QString&)>& stationsRequested) {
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

    auto* radioMenu = new TrayMenu(translate("Radio"), &menu);
    radioMenu->setObjectName("trayRadio");
    menu.addMenu(radioMenu);
    auto* stationSeparator = radioMenu->addSeparator();
    auto* stopRadio = radioMenu->addAction(QCoreApplication::translate("Channels", "Stop"));
    stopRadio->setObjectName("trayRadioStop");
    auto* browseStations = radioMenu->addAction(QCoreApplication::translate("Channels", "Browse stations"));
    browseStations->setObjectName("trayRadioBrowse");
    const auto currentRadio = [&channel, &radio]() -> RadioPlayer* {
        return !channel.remoteMode() && channel.joined() ? radio.forChannel(channel.joinedHostId()) : nullptr;
    };
    struct TrayRadioStart { QString host; QString station; };
    const auto pendingStart = std::make_shared<TrayRadioStart>();
    const auto updateRadio = [radioMenu, stationSeparator, stopRadio, browseStations, currentRadio,
                              &channel, stationsRequested, pendingStart] {
        auto* player = currentRadio();
        const auto hostId = player ? channel.joinedHostId() : QString{};
        const auto selected = player ? player->selectedId() : QString{};
        const auto state = player ? player->state() : QString{};
        radioMenu->setTitle(QCoreApplication::translate("Channels", "Radio"));
        radioMenu->menuAction()->setVisible(player != nullptr);
        radioMenu->menuAction()->setData(hostId);
        if (!player) radioMenu->hide();
        stopRadio->setText(QCoreApplication::translate("Channels", "Stop"));
        stopRadio->setEnabled(player && player->active());
        browseStations->setText(QCoreApplication::translate("Channels", "Browse stations"));
        browseStations->setEnabled(player && bool(stationsRequested));
        auto stations = player ? player->stationShortcuts() : QVariantList{};
        // A catalog station may be playing without having been saved manually.
        if (!selected.isEmpty() && std::none_of(stations.cbegin(), stations.cend(), [&selected](const QVariant& value) {
            return value.toMap().value("id").toString() == selected;
        })) {
            const auto firstOther = std::find_if(stations.begin(), stations.end(), [](const QVariant& row) {
                return !row.toMap().value("favorite").toBool();
            });
            stations.insert(firstOther, QVariantMap{{"id", selected}, {"name", player->stationName()}});
        }
        qsizetype index = 0;
        for (const auto& value : stations) {
            const auto station = value.toMap();
            const auto actions = radioMenu->actions();
            QAction* action = index < actions.indexOf(stationSeparator) ? actions[index] : nullptr;
            if (!action) {
                action = new QAction(radioMenu);
                action->setCheckable(true);
                radioMenu->insertAction(stationSeparator, action);
                QObject::connect(action, &QAction::triggered, radioMenu,
                    [action, &channel, currentRadio, stationsRequested, pendingStart] {
                        auto* player = currentRadio();
                        const auto hostId = action->property("hostId").toString();
                        if (!player || channel.joinedHostId() != hostId) return;
                        const auto id = action->data().toString();
                        const bool alreadySelected = player->active() && player->selectedId() == id;
                        action->setChecked(alreadySelected && player->state() == "playing");
                        if (alreadySelected) return;
                        *pendingStart = {hostId, id};
                        if (!player->play(id)) {
                            *pendingStart = {};
                            if (stationsRequested) stationsRequested(hostId);
                        }
                    });
            }
            const auto id = station.value("id").toString();
            action->setText(station.value("name").toString().replace('&', "&&"));
            action->setData(id);
            action->setProperty("hostId", hostId);
            action->setChecked(state == "playing" && selected == id);
            ++index;
        }
        const auto actions = radioMenu->actions();
        for (auto position = index; position < actions.indexOf(stationSeparator); ++position) {
            radioMenu->removeAction(actions[position]);
            actions[position]->deleteLater();
        }
        stationSeparator->setVisible(index > 0);
        // Only a failed start from this menu opens the browser. Background
        // retries after a successful start continue without taking focus.
        if (pendingStart->host.isEmpty()) return;
        if (!player || hostId != pendingStart->host || selected != pendingStart->station
            || !player->active() || state == "playing") *pendingStart = {};
        else if (state == "reconnecting" || state == "unavailable") {
            *pendingStart = {};
            if (stationsRequested) stationsRequested(hostId);
        }
    };
    // One subscription follows the current channel. The menu owns its lifetime.
    const auto radioChanged = std::make_shared<QMetaObject::Connection>();
    const auto bindRadio = [radioMenu, radioChanged, currentRadio, updateRadio] {
        QObject::disconnect(*radioChanged);
        if (auto* player = currentRadio())
            *radioChanged = QObject::connect(player, &RadioPlayer::changed, radioMenu, updateRadio);
        updateRadio();
    };
    QObject::connect(&channel, &LocalChannel::stateChanged, radioMenu, bindRadio);
    QObject::connect(&channel, &LocalChannel::ownedChannelsChanged, radioMenu, bindRadio);
    QObject::connect(&channel, &LocalChannel::remoteChanged, radioMenu, bindRadio);
    QObject::connect(&session, &VoiceSession::preferencesChanged, radioMenu, updateRadio);
    QObject::connect(stopRadio, &QAction::triggered, radioMenu,
        [radioMenu, &channel, currentRadio, stationsRequested] {
            auto* player = currentRadio();
            const auto hostId = radioMenu->menuAction()->data().toString();
            if (player && channel.joinedHostId() == hostId && !player->stop() && stationsRequested)
                stationsRequested(hostId);
        });
    QObject::connect(browseStations, &QAction::triggered, radioMenu,
        [radioMenu, &channel, currentRadio, stationsRequested] {
            const auto hostId = radioMenu->menuAction()->data().toString();
            if (currentRadio() && channel.joinedHostId() == hostId && stationsRequested) stationsRequested(hostId);
        });
    bindRadio();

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

    const auto update = [mute, deafen, leave, &session, &channel, translate] {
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
    QObject::connect(&menu, &QMenu::aboutToShow, &menu, update);
    QObject::connect(&session, &VoiceSession::preferencesChanged, &menu, update);
    QObject::connect(&channel, &LocalChannel::stateChanged, &menu, update);
    QObject::connect(&channel, &LocalChannel::remoteChanged, &menu, update);
    update();
}
