#pragma once

#include "audio_model.hpp"
#include "chat_content.hpp"
#include "local_channel.hpp"
#include "voice_session.hpp"
#include <QCoreApplication>
#include <QEvent>
#include <QRandomGenerator>
#include <QTimer>
#include <QUuid>

// One desktop/mobile policy for cues and optional local speech. Headless hosts
// never instantiate this owner. Protocol events remain independent of playback.
class AppFeedback final : public QObject {
    Q_OBJECT
public:
    AppFeedback(AudioModel& audio, VoiceSession& session, LocalChannel& channel, QObject* parent = nullptr)
        : QObject(parent), audio_(audio), session_(session), channel_(channel) {
        connect(&channel, &LocalChannel::channelEvent, this, [this](const QString& kind, const QString& text) {
            if (quitting_) return;
            if (session_.eventSounds()) audio_.playEvent(kind, text);
            if (kind == "request" || kind == "accepted" || kind == "rejected" || kind == "kick" || kind == "ban")
                emit notificationRequested(QUuid::createUuid().toString(QUuid::WithoutBraces), "SquadSpeak", text);
        });
        connect(&channel, &LocalChannel::chatNotification, this, [this](const QString& host, const QVariantMap& message) {
            if (quitting_) return;
            const bool announcement = message.value("event").toMap().value("kind") == "announcement";
            const auto body = ChatContent{}.plainText(message);
            if (session_.eventSounds() && channel_.joined() && channel_.joinedHostId() == host)
                audio_.playEvent(announcement ? "announcement" : "message", announcement ? body : QString{});
            QString name;
            for (const auto& entry : channel_.savedChannels())
                if (entry.toMap().value("id").toString() == host) { name = entry.toMap().value("name").toString(); break; }
            const auto author = message.value("name").toString();
            emit notificationRequested(host + '/' + message.value("sequence").toString(), name.isEmpty() ? author : name + " - " + author,
                body.isEmpty() ? QCoreApplication::translate("Tray", "New image") : body);
        });
        connect(&channel, &LocalChannel::gameInvitation, this, [this](const QString& host, const QVariantMap& game) {
            if (quitting_) return;
            const auto players = game.value("players").toList();
            emit notificationRequested(host + "/game/" + game.value("id").toString(), game.value("arcade").toBool()
                ? QStringLiteral("SquadSpeak · ") + QCoreApplication::translate("ArcadeInfo", "Arcade")
                : QCoreApplication::translate("GameCard", "Elements"),
                QCoreApplication::translate("GameCard", "Invited by %1").arg(players.value(0).toMap().value("name").toString()));
        });
        connect(&session, &VoiceSession::preferencesChanged, this, [this] {
            if (!session_.eventSounds()) audio_.cancelNotifications();
        });
        connect(&audio, &AudioModel::notificationsFinished, this, &AppFeedback::finishShutdown);
        deadline_.setSingleShot(true);
        deadline_.setInterval(6000);
        connect(&deadline_, &QTimer::timeout, this, &AppFeedback::finishShutdown);
    }

    bool start() {
        if (quitting_ || !session_.eventSounds()) return false;
        const QStringList greetings{tr("Hey, you're back."), tr("Ready when you are."), tr("Let's talk.")};
        return audio_.playEvent("start", greetings.at(QRandomGenerator::global()->bounded(int(greetings.size()))));
    }

public slots:
    void shutdown() {
        if (quitting_) return;
        audio_.cancelNotifications();
        quitting_ = true;
        channel_.leave();
        audio_.setVoiceState(false, squad::MicrophoneMode::Off);
        audio_.stop();
        const QStringList goodbyes{tr("Catch you later."), tr("Over and out."), tr("See you next time.")};
        if (session_.eventSounds() && audio_.playEvent("quit", goodbyes.at(QRandomGenerator::global()->bounded(int(goodbyes.size()))))) deadline_.start();
        else finishShutdown();
    }

signals:
    void notificationRequested(const QString& identifier, const QString& title, const QString& body);
    void quitRequested();
    void shutdownReady();

protected:
    bool eventFilter(QObject*, QEvent* event) override {
        if (event->type() != QEvent::Quit || ready_) return false;
        if (!quitting_) emit quitRequested();
        event->ignore();
        return true;
    }

private:
    void finishShutdown() {
        if (!quitting_ || ready_) return;
        ready_ = true;
        deadline_.stop();
        audio_.cancelNotifications();
        emit shutdownReady();
    }
    AudioModel& audio_;
    VoiceSession& session_;
    LocalChannel& channel_;
    QTimer deadline_;
    bool quitting_ = false;
    bool ready_ = false;
};
