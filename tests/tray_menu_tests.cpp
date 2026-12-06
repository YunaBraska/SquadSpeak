#include "local_channel.hpp"
#include "radio_player.hpp"
#include "tray_menu.hpp"
#include "voice_session.hpp"
#include <QAction>
#include <QFile>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMenu>
#include <QImage>
#include <QPainter>
#include <QTemporaryDir>
#include <QtTest>

class TrayMenuTests final : public QObject {
    Q_OBJECT
private slots:
    void recentHostsSwitchThroughSavedConnectionsAndSurviveRestart() {
        QTemporaryDir directory;
        qint64 now = QDateTime::currentMSecsSinceEpoch();
        const auto identity = TlsIdentity::create();
        VoiceSession firstSession(directory.filePath("first-session"));
        VoiceSession secondSession(directory.filePath("second-session"));
        LocalChannel first(firstSession, directory.filePath("first"), TlsIdentity::create());
        LocalChannel second(secondSession, directory.filePath("second"), TlsIdentity::create());
        QVERIFY(firstSession.setUserName("First host"));
        QVERIFY(secondSession.setUserName("Second host"));
        QVERIFY(first.listen(QHostAddress::LocalHost, 0));
        QVERIFY(second.listen(QHostAddress::LocalHost, 0));
        QVERIFY(first.decide(identity.id(), true));
        QVERIFY(second.decide(identity.id(), true));
        VoiceSession session(directory.filePath("session"));
        RadioPlayer radio(directory.filePath("radio"));
        const auto file = directory.filePath("client");
        {
            LocalChannel channel(session, file, identity, [&now] { return now; });
            TrayMenu menu;
            addTrayQuickActions(menu, session, channel, radio);
            auto* recent = menu.findChild<QMenu*>("trayRecent");
            QVERIFY(recent);
            QVERIFY(!recent->menuAction()->isEnabled());
            QVERIFY(channel.join(first.ownId(), "127.0.0.1", first.port()));
            QTRY_VERIFY(channel.joined());
            QTRY_COMPARE(recent->actions().size(), 1);
            now += 1000;
            QVERIFY(channel.join(second.ownId(), "127.0.0.1", second.port()));
            QTRY_VERIFY(channel.joined() && channel.joinedHostId() == second.ownId());
            QTRY_COMPARE(recent->actions().size(), 2);
            QCOMPARE(recent->actions().first()->data().toString(), second.ownId());
            QVERIFY(recent->actions().first()->isChecked());
            QVERIFY(!recent->actions().first()->isEnabled());
            QVERIFY(recent->actions().last()->text().contains("First host"));
            now += 1000;
            menu.popup(QPoint(40, 40));
            menu.setActiveAction(recent->menuAction());
            QTest::keyClick(&menu, Qt::Key_Right);
            QTRY_VERIFY(recent->isVisible());
            if (const auto output = qEnvironmentVariable("SQUADSPEAK_TRAY_SCREENSHOTS"); !output.isEmpty()) {
                QVERIFY(menu.grab().save(output + "/tray-menu.png"));
                QVERIFY(recent->grab().save(output + "/tray-recent.png"));
            }
            QTest::mouseClick(recent, Qt::LeftButton, Qt::NoModifier,
                             recent->actionGeometry(recent->actions().last()).center());
            QTRY_VERIFY(channel.joined() && channel.joinedHostId() == first.ownId());
            QTRY_COMPARE(recent->actions().first()->data().toString(), first.ownId());
            QVERIFY(channel.leave());
            QTRY_VERIFY(!channel.joined());
        }
        LocalChannel restored(session, file, identity, [&now] { return now; });
        TrayMenu menu;
        addTrayQuickActions(menu, session, restored, radio);
        auto* recent = menu.findChild<QMenu*>("trayRecent");
        QVERIFY(recent);
        QCOMPARE(recent->actions().size(), 2);
        QCOMPARE(recent->actions().first()->data().toString(), first.ownId());
        QVERIFY(recent->actions().first()->isEnabled());
        QVERIFY(restored.removeChannel(first.ownId()));
        QTRY_COMPARE(recent->actions().size(), 1);
        QCOMPARE(recent->actions().first()->data().toString(), second.ownId());
    }

    void recentHostsGroupProvidersAndDeferSwitchForConfirmation() {
        QTemporaryDir directory;
        const auto identity = TlsIdentity::create();
        const auto file = directory.filePath("channel");
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        VoiceSession session(directory.filePath("session"));
        RadioPlayer radio(directory.filePath("radio"));
        // Persisted connections are the public ingress on restart. No live
        // third-party server is required to exercise grouping and routing.
        { LocalChannel initial(session, file, identity); QVERIFY(initial.configureHost({})); }
        QFile input(file);
        QVERIFY(input.open(QIODevice::ReadOnly));
        auto state = QJsonDocument::fromJson(input.readAll()).object();
        input.close();
        QJsonObject channels;
        QStringList expected;
        for (int host = 0; host < 10; ++host) {
            const auto device = QString::number(host + 20, 16).rightJustified(64, '0');
            for (int child = 0; child < 2; ++child) {
                const auto id = QString::number(host * 2 + child + 100, 16).rightJustified(64, '0');
                channels.insert(id, QJsonObject{{"name", child ? "Latest" : "Earlier"},
                    {"ownerName", host == 0 ? "Friends & family" : QString("Host %1").arg(host)},
                    {"deviceId", device}, {"protocol", host % 2 ? "mumble" : "teamspeak"},
                    {"providerChannel", QString::number(child + 1)}, {"address", "localhost"},
                    {"port", 40000 + host}, {"autoJoin", false}, {"lastJoined", now - host * 1000 + child}});
                if (host < 8 && child == 1) expected.append(id);
            }
        }
        state.insert("channels", channels);
        QVERIFY(input.open(QIODevice::WriteOnly));
        input.write(QJsonDocument(state).toJson()); input.close();
        LocalChannel channel(session, file, identity);
        TrayMenu menu;
        QString requested;
        addTrayQuickActions(menu, session, channel, radio, {}, [&requested](const QString& id) { requested = id; });
        auto* recent = menu.findChild<QMenu*>("trayRecent");
        QVERIFY(recent);
        QCOMPARE(recent->actions().size(), 8);
        QStringList actual;
        for (auto* action : recent->actions()) {
            actual.append(action->data().toString());
            QVERIFY(!action->icon().isNull());
        }
        QCOMPARE(actual, expected);
        QVERIFY(recent->actions().first()->text().contains("Friends && family"));
        recent->actions().first()->trigger();
        QCOMPARE(requested, expected.first());
        QVERIFY(!recent->actions().first()->isChecked());
        QVERIFY(!channel.joined()); // The UI can still cancel a game departure.
        QVERIFY(channel.removeChannel(expected.first()));
        QVERIFY(!recent->actions().first()->text().contains("Friends"));
    }

    void destructiveLeaveRendersRedInLightAndDarkMenus() {
        QTemporaryDir directory;
        VoiceSession session(directory.filePath("session"));
        LocalChannel channel(session, directory.filePath("channel"), TlsIdentity::create());
        RadioPlayer radio(directory.filePath("radio"));
        QVERIFY(channel.listen(QHostAddress::LocalHost, 0));
        QVERIFY(channel.joinSaved(channel.ownId()));
        QTRY_VERIFY(channel.joined());
        TrayMenu menu;
        addTrayQuickActions(menu, session, channel, radio);
        auto* leave = menu.findChild<QAction*>("trayLeaveVoice");
        QVERIFY(leave);
        for (const bool dark : {false, true}) {
            QPalette palette;
            palette.setColor(QPalette::Window, dark ? QColor("#202124") : QColor("#ffffff"));
            palette.setColor(QPalette::Base, palette.color(QPalette::Window));
            palette.setColor(QPalette::Text, dark ? QColor("#ffffff") : QColor("#202124"));
            palette.setColor(QPalette::WindowText, palette.color(QPalette::Text));
            palette.setColor(QPalette::ButtonText, palette.color(QPalette::Text));
            palette.setColor(QPalette::Button, palette.color(QPalette::Window));
            menu.setPalette(palette);
            menu.ensurePolished();
            menu.adjustSize();
            for (const bool selected : {false, true}) {
                menu.setActiveAction(selected ? leave : nullptr);
                QImage image(menu.size(), QImage::Format_ARGB32_Premultiplied);
                image.fill(Qt::transparent);
                menu.render(&image);
                int red = 0;
                const auto rect = menu.actionGeometry(leave);
                QVERIFY(!rect.isEmpty());
                for (int y = rect.top(); y <= rect.bottom(); ++y)
                    for (int x = rect.left(); x <= rect.right(); ++x) {
                        const auto pixel = image.pixelColor(x, y);
                        if (pixel.red() > pixel.green() + 40 && pixel.red() > pixel.blue() + 20) ++red;
                    }
                QVERIFY2(red > 10, qPrintable(QString("Leave must render red, got %1 red pixels").arg(red)));
                if (const auto output = qEnvironmentVariable("SQUADSPEAK_TRAY_SCREENSHOTS"); !output.isEmpty())
                    QVERIFY(image.save(output + (dark ? "/tray-dark" : "/tray-light") + (selected ? "-selected.png" : ".png")));
            }
        }
    }

    void leaveCanWaitForGameConfirmation() {
        QTemporaryDir directory;
        VoiceSession session(directory.filePath("session.json"));
        LocalChannel channel(session, directory.filePath("channel.json"), TlsIdentity::create());
        RadioPlayer radio(directory.filePath("radio.json"));
        TrayMenu menu;
        int requested = 0;
        addTrayQuickActions(menu, session, channel, radio, [&requested] { ++requested; });
        QVERIFY(channel.listen(QHostAddress::LocalHost, 0));
        QVERIFY(channel.joinSaved(channel.ownId()));
        QTRY_VERIFY(channel.joined());
        auto* leave = menu.findChild<QAction*>("trayLeaveVoice");
        QVERIFY(leave && leave->isVisible());
        leave->trigger();
        QCOMPARE(requested, 1);
        QVERIFY(channel.joined());
        QVERIFY(channel.leave());
        QTRY_VERIFY(!channel.joined());
    }

    void localVoiceActionsAppearOnlyWhileJoined() {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        VoiceSession session(directory.filePath("session.json"));
        LocalChannel channel(session, directory.filePath("channel.json"), TlsIdentity::create());
        RadioPlayer radio(directory.filePath("radio.json"));
        TrayMenu menu;
        addTrayQuickActions(menu, session, channel, radio);

        auto* mute = menu.findChild<QAction*>("trayMuteInput");
        auto* deafen = menu.findChild<QAction*>("trayMuteOutput");
        auto* leave = menu.findChild<QAction*>("trayLeaveVoice");
        auto* radioAction = menu.findChild<QAction*>("trayRadio");
        QVERIFY(mute);
        QVERIFY(deafen);
        QVERIFY(leave);
        QVERIFY(radioAction);
        QVERIFY(!mute->isVisible());
        QVERIFY(!deafen->isVisible());
        QVERIFY(!leave->isVisible());
        QVERIFY(!radioAction->isEnabled());

        QVERIFY(channel.listen(QHostAddress::LocalHost, 0));
        QVERIFY(channel.joinSaved(channel.ownId()));
        QTRY_VERIFY(channel.joined());
        QVERIFY(mute->isVisible());
        QVERIFY(deafen->isVisible());
        QVERIFY(leave->isVisible());
        QVERIFY(mute->isChecked());
        QVERIFY(!deafen->isChecked());

        mute->trigger();
        QVERIFY(!session.muted());
        QVERIFY(!mute->isChecked());
        deafen->trigger();
        QVERIFY(session.deafened());
        QVERIFY(deafen->isChecked());

        QVERIFY(session.setMuted(true));
        QVERIFY(mute->isChecked());
        QVERIFY(session.setDeafened(false));
        QVERIFY(!deafen->isChecked());

        leave->trigger();
        QTRY_VERIFY(!channel.joined());
        QVERIFY(!mute->isVisible());
        QVERIFY(!deafen->isVisible());
        QVERIFY(!leave->isVisible());
    }

    void remoteVoiceActionsUseTargetStateAndControl() {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        VoiceSession targetSession(directory.filePath("target-session.json"));
        LocalChannel target(targetSession, directory.filePath("target-channel.json"), TlsIdentity::create());
        VoiceSession controllerSession(directory.filePath("controller-session.json"));
        LocalChannel controller(controllerSession, directory.filePath("controller-channel.json"), TlsIdentity::create());
        RadioPlayer radio(directory.filePath("controller-radio.json"));

        QVERIFY(target.listen(QHostAddress::LocalHost, 0));
        QVERIFY(controller.pairAddress("127.0.0.1:" + QString::number(target.port())));
        QTRY_COMPARE(target.controlRequests().size(), 1);
        QVERIFY(target.decideControl(controller.ownId(), true));
        QTRY_VERIFY(controller.controlConnected());
        QVERIFY(target.setRemotePermission(controller.ownId(), true));
        QVERIFY(controller.setRemoteMode(true));
        QTRY_VERIFY(controller.remoteAllowed());
        QTRY_COMPARE(controller.remoteView().value("ownId").toString(), target.ownId());
        QVERIFY(!controller.remoteView().value("joined").toBool());

        TrayMenu menu;
        addTrayQuickActions(menu, controllerSession, controller, radio);
        auto* mute = menu.findChild<QAction*>("trayMuteInput");
        auto* deafen = menu.findChild<QAction*>("trayMuteOutput");
        auto* leave = menu.findChild<QAction*>("trayLeaveVoice");
        auto* radioAction = menu.findChild<QAction*>("trayRadio");
        QVERIFY(mute);
        QVERIFY(deafen);
        QVERIFY(leave);
        QVERIFY(radioAction);
        QVERIFY(!mute->isVisible());
        QVERIFY(!deafen->isVisible());
        QVERIFY(!leave->isVisible());
        QVERIFY(mute->isChecked());
        QVERIFY(!deafen->isChecked());
        QVERIFY(!radioAction->isEnabled());

        QVERIFY(controller.remoteAction("join", {{"hostId", target.ownId()}}));
        QTRY_VERIFY(target.joined());
        QTRY_VERIFY(controller.remoteView().value("joined").toBool());
        QVERIFY(mute->isVisible());
        QVERIFY(deafen->isVisible());
        QVERIFY(leave->isVisible());

        mute->trigger();
        QTRY_VERIFY(!targetSession.muted());
        QTRY_VERIFY(!mute->isChecked());
        deafen->trigger();
        QTRY_VERIFY(targetSession.deafened());
        QTRY_VERIFY(deafen->isChecked());

        leave->trigger();
        QTRY_VERIFY(!target.joined());
        QTRY_VERIFY(!controller.remoteView().value("joined").toBool());
        auto* recent = menu.findChild<QMenu*>("trayRecent");
        QVERIFY(recent);
        QTRY_COMPARE(recent->actions().size(), 1);
        QVERIFY(recent->actions().first()->isEnabled());
        recent->actions().first()->trigger();
        QTRY_VERIFY(target.joined());
        QVERIFY(!controller.joined());
        QVERIFY(target.leave());
        QTRY_VERIFY(!controller.remoteView().value("joined").toBool());
        QVERIFY(!mute->isVisible());
        QVERIFY(!deafen->isVisible());
        QVERIFY(!leave->isVisible());
    }

    void radioToggleStartsAndStopsOnlyLocalSelectedState() {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto path = directory.filePath("radio.json");
        const QString stationId = "45d3b1a6-79bb-4e73-9123-c2fbe701ad9c";
        const QJsonObject station{{"id", stationId}, {"name", "Local test stream"},
            {"url", "http://127.0.0.1:1/stream"}};
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        const auto settings = QJsonDocument(QJsonObject{{"version", 1}, {"stations", QJsonArray{station}},
            {"selected", stationId}, {"playing", false}}).toJson();
        QCOMPARE(file.write(settings), qint64(settings.size()));
        file.close();

        VoiceSession session(directory.filePath("session.json"));
        LocalChannel channel(session, directory.filePath("channel.json"), TlsIdentity::create());
        RadioPlayer radio(path);
        TrayMenu menu;
        addTrayQuickActions(menu, session, channel, radio);
        auto* radioAction = menu.findChild<QAction*>("trayRadio");
        QVERIFY(radioAction);
        QVERIFY(radioAction->isEnabled());
        QVERIFY(!radioAction->isChecked());

        radioAction->trigger();
        QVERIFY(radio.active());
        QVERIFY(radioAction->isChecked());
        radioAction->trigger();
        QVERIFY(!radio.active());
        QVERIFY(!radioAction->isChecked());
    }
};

QTEST_MAIN(TrayMenuTests)
#include "tray_menu_tests.moc"
