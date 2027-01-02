#include "local_channel.hpp"
#include "channel_wire.hpp"
#include "chat_content.hpp"
#include <utility>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QUuid>
#include <algorithm>
#include <stdexcept>

namespace {
constexpr qsizetype maxScopedText = 4096;
// Includes the recipient and sender envelopes and base64 expansion.
constexpr qsizetype maxScopedDelivery = 12 * 1024;
const QSet<QString> knownChatKinds{
    QStringLiteral("scoped"), QStringLiteral("game"), QStringLiteral("history"), QStringLiteral("send"), QStringLiteral("message"), QStringLiteral("time"),
    QStringLiteral("error"), QStringLiteral("imageStart"), QStringLiteral("imageChunk"),
    QStringLiteral("imageGet"), QStringLiteral("imageOffset"), QStringLiteral("imageData"), QStringLiteral("imageError")};

QByteArray scopeBinding(const QString& room, const QString& game, const QString& request,
                        const QString& sender, const QString& receiver) {
    return ("SquadSpeak/room/" + room + "/" + game + "/" + request + "/" + sender + "/" + receiver).toUtf8();
}
}

QVariantList LocalChannel::scopedMessages() const {
    if (remoteMode()) return remoteView_.value("scopedMessages").toList();
    const auto* c = chatClient();
    return c && c->accepted ? c->scopedMessages : QVariantList{};
}

bool LocalChannel::sendScopedChat(const QString& target, const QString& text) {
    if (remoteMode()) {
        if (target.isEmpty() || !ChatHistory::validText(text) || text.toUtf8().size()>maxScopedText) return false;
        return remoteAction("scoped",{{"hostId",remoteView_.value("chatHostId")},{"target",target},{"text",text}});
    }
    auto* c = chatClient();
    if (!c || !c->accepted || c->external() || !c->privatePeer.isEmpty() || hostOnly_ ||
        !ChatHistory::validText(text)) return false;
    const auto plain = text.toUtf8();
    if (plain.size() > maxScopedText) return false;
    QString game;
    QStringList recipients;
    if (target.startsWith("team:")) {
        const auto view = currentGame();
        game = view.value("id").toString();
        if (game.isEmpty() || target != "team:" + game || view["hostId"] != c->id || !view["teamVoice"].toBool()) return false;
        const auto players = view["players"].toList();
        int side = -1;
        for (const auto& seat : players)
            if (seat.toMap()["id"] == ownId()) side = seat.toMap()["team"].toInt();
        for (const auto& seat : players) {
            const auto player = seat.toMap();
            if (player["team"].toInt() == side && !player["computer"].toBool() && player["id"] != ownId())
                recipients.append(player["id"].toString());
        }
    } else if (validId(target) && target != ownId()) recipients.append(target);
    const auto request = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QJsonObject deliveries;
    // Each recipient gets a separately sealed copy. Share the request ID across
    // batches so the sender sees a single receipt, even with a full team.
    const auto sendBatch = [&] {
        return sendChatCommand(*c, {{"kind","scoped"},{"request",request},
                                    {"game",game},{"deliveries",deliveries}});
    };
    qsizetype bytes = 0;
    try {
        for (const auto& id : recipients) {
            const auto peer = clients_.value(conversationId(c->deviceId, ownId(), id));
            if (!peer || !peer->accepted || peer->privateCertificate.isNull() || peer->blockedByMe ||
                peer->blockedByPeer || !c->onlineIds.contains(id)) continue;
            const auto binding = scopeBinding(c->id, game, request, ownId(), id);
            const auto sealed = identity_->sealFor(plain, peer->privateCertificate, binding).toBase64();
            if (sealed.size() > maxScopedDelivery) return false;
            const auto size = id.size() + sealed.size() + 6; // quoted hex ID, colon, quoted base64 and comma
            if (bytes + size > ChatHistory::maximumPageBytes) {
                if (!sendBatch()) return false;
                deliveries = {};
                bytes = 0;
            }
            deliveries.insert(id, QString::fromLatin1(sealed));
            bytes += size;
        }
        return !deliveries.isEmpty() && sendBatch();
    } catch (const std::exception&) { return false; }
}

QVariantList LocalChannel::messages() const {
    const auto* c = chatClient();
    QVariantList result;
    if (!c || !c->accepted || (c->external() && !chatReady())) return result;
    const auto now = c->external() ? clock_() : c->chatClock.isValid() ? c->serverTime + c->chatClock.elapsed() : c->serverTime;
    const auto bot = chatBot();
    for (const auto value : c->messages) {
        auto record = value.toObject().toVariantMap();
        if (record.value("expires").toLongLong() <= now) continue;
        const auto kind = record.value("event").toMap().value("kind").toString();
        if (kind == "joined" || kind == "left") continue;
        if (record.contains("event") && record.value("sender") == bot.value("id")) record.insert("name", bot.value("name"));
        result.append(record);
    }
    return result;
}

QVariantList LocalChannel::notices() const {
    const auto* c = chatClient();
    return c ? c->notices : QVariantList{};
}

void LocalChannel::addNotice(Client& c, const QString& kind, const QString& member, const QString& name) {
    const auto now = c.chatClock.isValid() ? c.serverTime + c.chatClock.elapsed() : clock_();
    const QVariantMap notice{{"id", QUuid::createUuid().toString(QUuid::WithoutBraces)}, {"created", now},
        {"event", QVariantMap{{"kind", kind}, {"member", member}, {"name", name}}}};
    c.notices.append(notice);
    while (c.notices.size() > maximumWindowMessages) c.notices.removeFirst();
    emit chatChanged();
}

void LocalChannel::sendChatKey(RoomSocket* socket) {
    if (!history_ || !peers_.value(socket).joined || peers_.value(socket).controller) return;
    writeMessage(socket, {{"type", "chatKey"}, {"epoch", hostChatEpoch_},
        {"key", QString::fromLatin1(hostChatKey_.toBase64())}, {"lifetimeDays", peers_.value(socket).capabilities.contains("extended-retention") ? messageLifetimeDays() : std::min(messageLifetimeDays(), 30)}, {"now", std::max(history_->time(), clock_())}});
}

void LocalChannel::rotateChatKey() {
    if (!hosting_ || !history_) return;
    try {
        hostChatKey_ = TlsIdentity::newKey();
        hostChatEpoch_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
        for (auto* socket : peers_.keys()) sendChatKey(socket);
    } catch (const std::exception& error) {
        stopHost(); setStatus(tr(error.what()), false);
    }
}

bool LocalChannel::writeSealed(RoomSocket* socket, const QJsonObject& payload, const QString& epoch,
                               const QByteArray& key, const QByteArray& context, bool binary, bool motionZip) {
    if (binary) {
        const auto sealed = TlsIdentity::seal(ChannelWire::payload(payload, motionZip), key, context);
        return writeEncodedMessage(socket, ChannelWire::chat(epoch, sealed));
    }
    // Released clients negotiate the original text chat envelope.
    const auto sealed = TlsIdentity::seal(QJsonDocument(payload).toJson(QJsonDocument::Compact), key, context);
    return writeMessage(socket, {{"type","chat"},{"epoch",epoch},{"data",QString::fromLatin1(sealed.toBase64())}});
}

bool LocalChannel::writeChat(RoomSocket* socket, const QJsonObject& payload, const QString& conversation) {
    if (!conversation.isEmpty())
        return writeMessage(socket, {{"type", "privateChat"}, {"conversation", conversation}, {"payload", payload}});
    const auto context = "SquadSpeak/chat/v1/" + channelId().toUtf8() + '/' + hostChatEpoch_.toUtf8() + "/host";
    const auto peer=peers_.constFind(socket);
    if(peer==peers_.cend()) return false;
    const auto& capabilities=peer->capabilities;
    auto compatible = payload;
    if (compatible.value("kind") == "message" && !capabilities.contains("extended-retention")) {
        const auto record = ChatHistory::forReader(compatible.value("record").toObject(), false);
        if (record.value("expires").toInteger() <= compatible.value("now").toInteger()) return true;
        compatible.insert("record", record);
    }
    return writeSealed(socket, compatible, hostChatEpoch_, hostChatKey_, context,
                       capabilities.contains("binary-chat"), capabilities.contains("motion-zip"));
}

bool LocalChannel::sendChatCommand(const QJsonObject& payload) {
    auto* c = chatClient(); return c && sendChatCommand(*c, payload);
}

bool LocalChannel::sendChatCommand(Client& c, const QJsonObject& payload) {
    if (!c.privatePeer.isEmpty()) {
        const auto* link = privateTransport(c.deviceId);
        if (!c.accepted || !link) return false;
        auto command = payload;
        command.insert("conversation", c.id); command.insert("peer", c.privatePeer);
        return writeMessage(link->socket, {{"type", "privateChat"}, {"payload", command}});
    }
    if (!(c.accepted && c.chatKey.size() == 32)) return false;
    const auto context = "SquadSpeak/chat/v1/" + c.id.toUtf8() + '/' + c.chatEpoch.toUtf8() + '/' + ownId().toUtf8();
    return writeSealed(c.socket, payload, c.chatEpoch, c.chatKey, context, c.capabilities.contains("binary-chat"));
}

QJsonObject LocalChannel::hostHistory(const QJsonObject& query) {
    const auto cursorValue = query.value("cursor");
    const auto cursor = cursorValue.isUndefined() ? 0 : cursorValue.toInteger(-1);
    const auto directionValue = query.value("direction");
    const auto direction = directionValue.isUndefined() ? QStringLiteral("latest") : directionValue.toString();
    if (cursor < 0 || cursor > 9007199254740991LL || (!cursorValue.isUndefined()
        && (!cursorValue.isDouble() || cursorValue.toDouble(-1) != double(cursor)))
        || (direction != "latest" && direction != "older" && direction != "newer"))
        throw std::invalid_argument("History requires an integer cursor from 0 to 9007199254740991 and direction latest, older or newer.");
    if (!hosting_ || !history_) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "The local room or message is not ready."));
    history_->expire(clock_());
    return history_->page(cursor, direction, !query.contains("extended") || query.value("extended").toBool());
}

bool LocalChannel::hostChat(RoomSocket* socket, const QJsonObject& message, const QByteArray& sealed) {
    if (!history_ || peers_.value(socket).capabilities.contains("binary-chat") != !sealed.isEmpty()) { socket->abort(); return false; }
    try {
        // A membership change can race an already encrypted submission. Send
        // the new key through authenticated TLS; retry keeps the request ID.
        if (message.value("epoch") != hostChatEpoch_) { sendChatKey(socket); return true; }
        auto bytes = sealed;
        if (bytes.isEmpty()) bytes = QByteArray::fromBase64(message.value("data").toString().toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
        if (bytes.isEmpty()) { socket->abort(); return false; }
        const auto sender = peers_.value(socket).id;
        const auto context = "SquadSpeak/chat/v1/" + channelId().toUtf8() + '/' + hostChatEpoch_.toUtf8() + '/' + sender.toUtf8();
        QJsonParseError parse;
        const auto document = QJsonDocument::fromJson(TlsIdentity::open(bytes, hostChatKey_, context), &parse);
        if (parse.error != QJsonParseError::NoError || !document.isObject()) { socket->abort(); return false; }
        const auto payload = document.object();
        const auto kind = payload.value("kind").toString();
        if (!validMessageType(kind)) { socket->abort(); return false; }
        if (!knownChatKinds.contains(kind)) return true;
        if (kind == "scoped") {
            const auto game = payload["game"].toString(), request = payload["request"].toString();
            const auto deliveries = payload["deliveries"].toObject();
            const auto match = hostGames_.constFind(game);
            if (QUuid(request).isNull() || deliveries.isEmpty() || deliveries.size() > 16 ||
                (game.isEmpty() ? deliveries.size() != 1 :
                 match == hostGames_.cend() || !match->teamVoice() || match->teamOf(sender) < 0)) return true;
            const auto* owner = service_ ? service_ : this;
            const auto states = owner->security_.value("privateStates").toObject();
            bool sent = false;
            for (auto dest = peers_.cbegin(); dest != peers_.cend(); ++dest) {
                if (!dest->joined || dest->controller || dest->id == sender || !deliveries.contains(dest->id)) continue;
                if (!game.isEmpty() && match->teamOf(dest->id) != match->teamOf(sender)) continue;
                const auto conversation = conversationId(owner->ownId(), sender, dest->id);
                if (!states[conversation].toObject()["blocks"].toObject().isEmpty()) continue;
                const auto data = deliveries.value(dest->id).toString();
                if (data.isEmpty() || data.size() > maxScopedDelivery) continue;
                const QJsonObject receipt{{"kind","scoped"},{"sender",sender},{"to",dest->id},{"request",request},
                                          {"game",game},{"data",data},{"created",clock_()}};
                if (writeChat(dest.key(), receipt) && !sent) sent = writeChat(socket, receipt);
            }
            return true;
        }
        if (kind == "game") return hostGameAction(socket, payload);
        if (payload.value("kind") == "history") {
            const auto request = payload.value("request").toString();
            if (QUuid(request).isNull() || !payload.contains("cursor") || !payload.contains("direction")) {
                socket->abort(); return false;
            }
            QJsonObject page;
            try {
                auto request = payload;
                request.insert("extended", peers_.value(socket).capabilities.contains("extended-retention"));
                page = hostHistory(request);
            }
            catch (const std::invalid_argument&) { socket->abort(); return false; }
            page.insert("request", request);
            return writeChat(socket, page);
        }
        history_->expire(clock_());
        const auto now = history_->time();
        if (payload.value("kind") == "imageGet" || payload.value("kind") == "imageChunk") return hostImage(socket, payload, now);
        if (payload.value("kind") != "send" && payload.value("kind") != "imageStart") { socket->abort(); return false; }
        const auto issued = payload.value("issued").toInteger(-1);
        if (issued < 0 || issued > now + 30000 || now - issued >= ChatHistory::lifetime
            || payload.value("issued").toDouble(-1) != double(issued))
            return writeChat(socket, {{"kind", "error"}, {"now", now}, {"error", tr("The message is too old. Check the draft again.")}});
        for (auto it = chatWindows_.begin(); it != chatWindows_.end();)
            if (now - it->first >= 10000) it = chatWindows_.erase(it); else ++it;
        auto& window = chatWindows_[sender];
        if (!window.second) window.first = now;
        if (++window.second > 10)
            return writeChat(socket, {{"kind", "error"}, {"now", now}, {"error", tr("Too many messages. Please wait briefly.")}});
        if (payload.value("kind") == "imageStart") return hostImage(socket, payload, now);
        const auto record = history_->append(sender, peers_.value(socket).name,
            payload.value("request").toString(), payload.value("text").toString(), now, {}, peers_.value(socket).avatar, qint64(messageLifetimeDays()) * ChatHistory::lifetime);
        // Acknowledgement and broadcast follow the successful atomic save.
        publishChat(record);
        return true;
    } catch (const std::exception& error) {
        // Keep drafts on the client; disk/key errors never become successful receipts.
        try { writeChat(socket, {{"kind", "error"}, {"now", std::max(history_->time(), clock_())}, {"error", QString::fromUtf8(error.what())}}); }
        catch (const std::exception&) { socket->abort(); }
        return false;
    }
}

bool LocalChannel::clientChat(Client& c, const QJsonObject& message, const QByteArray& sealed) {
    try {
        QJsonObject payload;
        if (message.value("type") == "chatKey") return applyChat(c, message, true);
        {
            if (message.value("epoch") != c.chatEpoch) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Unexpected chat key change."));
            if (c.capabilities.contains("binary-chat") != !sealed.isEmpty())
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid chat data."));
            auto bytes = sealed;
            if (bytes.isEmpty()) bytes = QByteArray::fromBase64(message.value("data").toString().toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
            if (bytes.isEmpty()) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid chat data."));
            const auto context = "SquadSpeak/chat/v1/" + c.id.toUtf8() + '/' + c.chatEpoch.toUtf8() + "/host";
            const auto plain = TlsIdentity::open(bytes, c.chatKey, context);
            payload = sealed.isEmpty() ? QJsonDocument::fromJson(plain).object() : ChannelWire::unpack(plain,c.capabilities.contains("motion-zip"));
            const auto kind = payload.value("kind").toString();
            if (!validMessageType(kind)) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid chat response."));
            if (!knownChatKinds.contains(kind)) return true;
        }
        if (payload["kind"] == "scoped") {
            const auto sender = payload["sender"].toString(), to = payload["to"].toString();
            const auto game = payload["game"].toString(), request = payload["request"].toString();
            const bool mine = sender == ownId();
            if ((!mine && to != ownId()) || sender == to || QUuid(request).isNull()) return true;
            const auto peer = clients_.value(conversationId(c.deviceId, ownId(), mine ? to : sender));
            if (!peer || peer->blockedByMe || peer->blockedByPeer) return true;
            const auto key = "live:" + sender + ":" + request;
            for (const auto& row : std::as_const(c.scopedMessages))
                if (row.toMap()["sequence"] == key) return true;
            try {
                const auto certificate = mine ? identity_->configuration().localCertificate() : peer->privateCertificate;
                const auto text = QString::fromUtf8(identity_->openFrom(QByteArray::fromBase64(payload["data"].toString().toLatin1()),
                    certificate, scopeBinding(c.id, game, request, sender, to)));
                if (!ChatHistory::validText(text) || text.toUtf8().size() > maxScopedText) return true;
                c.scopedMessages.append(QVariantMap{{"sequence",key},{"created",payload["created"].toInteger()},
                    {"name",mine ? session_.userName() : peer->name},{"sender",sender},{"text",text},
                    {"scope",game.isEmpty() ? "whisper" : "team"},{"contact",peer->name},{"local",true}});
                if (c.scopedMessages.size() > 100) c.scopedMessages.removeFirst();
                emit chatChanged();
            } catch (const std::exception&) { /* Ignore invalid peer data without interrupting voice. */ }
            return true;
        }
        return applyChat(c, payload);
    } catch (const std::exception& error) {
        c.chatError = QString::fromUtf8(error.what());
        if (c.socket) c.socket->abort();
        emit chatChanged(); return false;
    }
}

bool LocalChannel::applyChat(Client& c, QJsonObject payload, bool keyMessage) {
    try {
        if (!keyMessage && !knownChatKinds.contains(payload.value("kind").toString()))
            return validMessageType(payload.value("kind").toString());
        const auto now = payload.value("now").toInteger(-1);
        if (now < 0 || now > 9007199254740991LL - ChatHistory::lifetime || payload.value("now").toDouble(-1) != double(now))
            throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid chat timestamp."));
        c.serverTime = std::max(now, c.chatClock.isValid() ? c.serverTime + c.chatClock.elapsed() : now);
        c.chatClock.restart();
        if (keyMessage) {
            const auto days = payload.value("lifetimeDays").toInt(1);
            if (!ChatHistory::validLifetime(qint64(days) * ChatHistory::lifetime)
                || (payload.contains("lifetimeDays") && payload.value("lifetimeDays").toDouble() != days))
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid message lifetime."));
            const auto key = QByteArray::fromBase64Encoding(payload.value("key").toString().toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
            const auto epoch = payload.value("epoch").toString();
            if (!key || key.decoded.size() != 32 || QUuid(epoch).isNull()) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid chat key."));
            const bool rotated = !c.chatEpoch.isEmpty() && c.chatEpoch != epoch;
            const bool listening = listeningAtHome();
            c.chatKey = key.decoded;
            c.chatEpoch = epoch;
            // The home station can already be live before the first roster.
            // Publish its source before chatReady observers can start playback.
            if (listening != listeningAtHome()) emit participantsChanged();
            // Receipts precede the key update on this ordered connection.
            // Only unacknowledged commands can have crossed it and been discarded.
            if (rotated && ((!c.pendingGameEntry.isEmpty() && !sendChatCommand(c, c.pendingGameEntry))
                            || (!c.plays.isEmpty() && !sendChatCommand(c, c.plays.first()))))
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Message could not be sent."));
            c.messageLifetimeDays = days;
            emit hostsChanged();
            c.chatError.clear();
            if (c.id == chatHostId_) {
                if (!c.historyRequest.isEmpty()) {
                    const auto direction = c.historyDirection;
                    c.historyRequest.clear(); requestHistory(c, direction, direction == "at" ? c.historyCursor + 1 : 0);
                } else if (c.messages.isEmpty()) requestHistory(c, "latest");
            }
            emit chatChanged();
            if (c.id == chatHostId_) {
                if (!downloadingImage_.isEmpty()) imageQueue_.prepend(downloadingImage_);
                downloadingImage_.clear(); downloadedImage_.clear(); downloadImage();
            }
            retryChat(c); return true;
        }
        const auto kind = payload.value("kind").toString();
        if (kind == "game") {
            if (payload.contains("delta")) {
                if (c.gameId.isEmpty() || payload.value("id") != c.gameId || !payload.value("delta").isObject() ||
                    payload.contains("state") || payload.contains("removed") || payload.contains("invitation"))
                    throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid game state."));
                for (auto item : std::as_const(c.games)) {
                    const auto prior = item.toObject();
                    if (prior.value("id") != c.gameId) continue;
                    const auto state = mergeGameDelta(prior, payload.value("delta").toObject());
                    if (!state.isEmpty()) payload.insert("state", state);
                    break;
                }
            }
            const auto update = payload.value("state").toObject();
            const bool frame =
                update.value("arcade").toBool() && update.value("game") != "elements" &&
                update.value("phase") == "playing" && c.gameId == update.value("id").toString() &&
                std::any_of(c.games.cbegin(), c.games.cend(), [&](const auto& g) {
                    return g.toObject().value("id") == c.gameId && g.toObject().value("phase") == "playing";
                });
            if ((update.value("arcade").toBool() && !c.capabilities.contains(Arcade::protocols().value(update.value("game").toString()))) ||
                !c.privatePeer.isEmpty() ||
                c.external() || !c.capabilities.contains("channel-games") || !payload.value("state").isObject() ||
                (payload.contains("removed") && !payload.value("removed").isString()) ||
                (payload.contains("invitation") && !payload.value("invitation").isBool()) ||
                !applyGame(c, payload.value("state").toObject(), payload.value("removed").toString(),
                           payload.value("invitation").toBool()))
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid game state."));
            c.chatError = payload.value("error").toString().left(256);
            if (!c.pendingGameEntry.isEmpty() && payload.value("request") == c.pendingGameEntry.value("request")) {
                c.pendingGameEntry = {};
                // A competing join may have filled the last seat since the invitation was drawn.
                const int capacity = update.value("capacity").toInt();
                if (!c.chatError.isEmpty() && update.value("phase") == "waiting" && capacity > 0
                    && update.value("players").toArray().size() == capacity) {
                    c.chatError = QStringLiteral("%1 %2/%2 · %3")
                                      .arg(QCoreApplication::translate("ArcadePane", "Lobby"))
                                      .arg(capacity)
                                      .arg(QCoreApplication::translate("Channels", "Full"));
                }
            }
            if (!c.chatError.isEmpty()) c.plays.clear();
            if (frame && c.chatError.isEmpty()) {
                emit gameUpdated();
                if (std::any_of(peers_.cbegin(), peers_.cend(), [](const auto& p) { return p.controller; }))
                    sendRemoteView(nullptr, true);
                return true;
            }
            emit chatChanged(); emit hostsChanged(); return true;
        }
        if (kind == "error") {
            c.historyRequest.clear();
            c.pending = {}; c.pendingImage.clear(); c.chatError = payload.value("error").toString().left(512); emit chatChanged(); return true;
        }
        if (kind == "imageOffset") {
            const auto offset = payload.value("offset").toInteger(-1);
            if (c.pending.isEmpty() || payload.value("request") != c.pending.value("request")) return true;
            if (offset < 0 || offset >= c.pendingImage.size()) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid image progress."));
            return sendChatCommand(c, {{"kind", "imageChunk"}, {"request", c.pending.value("request")}, {"offset", offset},
                {"data", QString::fromLatin1(c.pendingImage.mid(offset, 16384).toBase64())}});
        }
        if (kind == "imageData") return c.id != chatHostId_ || receiveImage(payload);
        if (kind == "imageError") {
            if (c.id != chatHostId_) return true;
            for (auto* socket : peers_.keys()) {
                const auto request = peers_.value(socket).remoteImageRequest;
                if (request.isEmpty() || request.value("hash").toString() != downloadingImage_) continue;
                peers_[socket].remoteImageRequest = {};
                writeMessage(socket, {{"type", "remoteImage"}, {"hostId", request.value("hostId")},
                    {"payload", QJsonObject{{"kind", "imageError"}, {"hash", downloadingImage_}}}});
            }
            downloadingImage_.clear(); downloadedImage_.clear(); c.chatError = payload.value("error").toString().left(512);
            emit chatChanged(); downloadImage(); return true;
        }
        if (kind == "time") { emit chatChanged(); return true; }
        if (kind == "history") {
            if (c.historyRequest.isEmpty() || payload.value("request").toString() != c.historyRequest) return true;
            auto records = payload.value("records").toArray();
            if (!payload.value("records").isArray() || records.size() > ChatHistory::maximumPageMessages
                || QJsonDocument(payload).toJson(QJsonDocument::Compact).size() > ChatHistory::maximumPageBytes
                || !payload.value("older").isBool() || !payload.value("newer").isBool()
                || payload.value("direction").toString() != (c.historyDirection == "at" ? "newer" : c.historyDirection))
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid history page."));
            if (!c.privatePeer.isEmpty()) for (qsizetype i = 0; i < records.size(); ++i) {
                auto record = records.at(i).toObject();
                if (!ChatHistory::validMessage(record)) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid message from host."));
                try { records[i] = openPrivateRecord(c, record); }
                catch (const std::exception& error) {
                    // Retain the receipt position so one invalid peer message cannot
                    // prevent paging through the rest of the conversation.
                    record.remove("sealed"); record.remove("image");
                    c.chatError = QString::fromUtf8(error.what());
                    record.insert("text", tr("Invalid chat data.")); records[i] = record;
                }
            }
            const bool targeted = c.historyDirection == "at";
            const auto direction = payload.value("direction").toString();
            const auto first = c.historyCursor;
            const auto last = c.historyCursor;
            qint64 previous = 0;
            for (const auto value : records) {
                const auto record = value.toObject();
                const auto sequence = record.value("sequence").toInteger();
                if ((c.privatePeer.isEmpty() && record.contains("sealed")) || !ChatHistory::validMessage(record) || record.value("created").toInteger() > now || sequence <= previous
                    || (direction == "older" && sequence >= first) || (direction == "newer" && sequence <= last))
                    throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid history order."));
                previous = sequence;
            }
            c.historyRequest.clear();
            c.lastChatSequence = std::max(c.lastChatSequence, previous);
            if (direction == "latest" || targeted) { c.messages = {}; c.hasNewer = false; }
            QJsonArray retained;
            for (const auto value : records) if (value.toObject().value("expires").toInteger() > c.serverTime) retained.append(value);
            if (direction == "older") {
                for (qsizetype i = retained.size(); i > 0; --i) c.messages.prepend(retained.at(i - 1));
                c.hasOlder = payload.value("older").toBool();
            } else {
                for (const auto value : retained) c.messages.append(value);
                c.hasNewer = payload.value("newer").toBool();
                if (direction == "latest" || targeted) c.hasOlder = payload.value("older").toBool();
            }
            trimHistory(c, direction == "older");
            emit chatChanged(); downloadImage(); return true;
        }
        if (kind != "message") throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Unknown chat response."));
        const auto record = c.privatePeer.isEmpty() ? payload.value("record").toObject()
            : openPrivateRecord(c, payload.value("record").toObject());
        if ((c.privatePeer.isEmpty() && record.contains("sealed")) || !ChatHistory::validMessage(record) || record.value("created").toInteger() > now)
            throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid message from host."));
        const auto sequence = record.value("sequence").toInteger();
        const bool fresh = sequence > c.lastChatSequence;
        const bool unreadBefore = c.unreadExpires > now;
        c.lastChatSequence = std::max(c.lastChatSequence, sequence);
        bool known = false;
        for (qsizetype i = 0; i < c.messages.size(); ++i) {
            auto previous = c.messages.at(i).toObject();
            if (previous.value("sequence") != record.value("sequence")) continue;
            auto content = record;
            for (const auto* key : {"name", "avatar", "avatarId"}) { previous.remove(key); content.remove(key); }
            if (previous != content) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Conflicting chat order."));
            c.messages[i] = record;
            known = true; break;
        }
        if (c.id == chatHostId_ && !c.historyRequest.isEmpty() && c.historyDirection == "older" && !known) c.hasNewer = true;
        if (c.id == chatHostId_ && !c.hasNewer && !known && record.value("expires").toInteger() > c.serverTime) {
            const auto position = std::lower_bound(c.messages.constBegin(), c.messages.constEnd(), sequence,
                [](const QJsonValue& value, qint64 order) { return value.toObject().value("sequence").toInteger() < order; });
            c.messages.insert(std::distance(c.messages.constBegin(), position), record);
            trimHistory(c, false);
        }
        if (record.value("sender") == ownId() && record.value("request") == c.pending.value("request")) {
            const auto text = c.privatePeer.isEmpty() ? c.pending.value("text").toString() : c.pendingText; c.pendingText.clear(); c.pending = {}; c.pendingImage.clear(); c.chatError.clear(); emit chatSent(text, c.id);
        }
        const auto event = record.value("event").toObject();
        if(fresh && c.privatePeer.isEmpty() && event.isEmpty() && c.voice && c.id==chatHostId_ && !c.officeRooms.isEmpty()
            && record["expires"].toInteger()>now)
            emit officeSpeech(c.id,record.toVariantMap());
        if (fresh && event.isEmpty() && record.value("sender").toString() != ownId()
            && record.value("expires").toInteger() > now) {
            if (!unreadBefore) c.firstUnread = sequence;
            c.unreadExpires = std::max(c.unreadExpires, record.value("expires").toInteger());
        }
        if (fresh && !hostOnly_ && !remoteMode() && c.accepted
            && record.value("sender") != ownId() && record.value("expires").toInteger() > c.serverTime) {
            if (event.isEmpty() || event.value("kind") == "announcement")
                emit chatNotification(c.id, record.toVariantMap());
        }
        emit chatChanged();
        const bool unreadAfter = c.unreadExpires > now;
        if (!unreadBefore && unreadAfter) emit hostsChanged();
        return true;
    } catch (const std::exception& error) {
        if (!c.privatePeer.isEmpty() && c.id == chatHostId_ && payload.value("kind") == "imageData")
            return applyChat(c, {{"kind", "imageError"}, {"now", c.serverTime}, {"error", QString::fromUtf8(error.what())}});
        c.chatError = QString::fromUtf8(error.what()); c.historyRequest.clear();
        if (c.socket) c.socket->abort();
        emit chatChanged(); return false;
    }
}

qint64 LocalChannel::firstUnread() const {
    const auto* c = chatClient();
    if (!c || !c->accepted || remoteMode() || c->external()) return 0;
    const auto now = c->serverTime + (c->chatClock.isValid() ? c->chatClock.elapsed() : 0);
    return c->unreadExpires > now ? c->firstUnread : 0;
}

// A bubble may refer to a message outside the bounded history window.
// Reuse a single forward page, without walking through intervening pages.
bool LocalChannel::loadMessage(qint64 sequence) {
    auto* c = chatClient();
    if (!c || remoteMode() || !c->voice || !c->privatePeer.isEmpty() || c->officeRooms.isEmpty()
        || sequence <= 0 || sequence > c->lastChatSequence) return false;
    return requestHistory(*c, "at", sequence);
}

bool LocalChannel::requestHistory(Client& c, const QString& direction, qint64 target) {
    if (c.external()) { emit chatChanged(); return c.accepted; }
    if (!(c.accepted && (!c.privatePeer.isEmpty() || c.chatKey.size() == 32)) || !c.historyRequest.isEmpty()) return false;
    c.historyDirection = direction;
    c.historyRequest = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const auto cursor = target ? target - 1 : c.messages.isEmpty() || direction == "latest" ? 0
        : c.messages.at(direction == "older" ? 0 : c.messages.size() - 1).toObject().value("sequence").toInteger();
    c.historyCursor = cursor;
    if (!sendChatCommand(c, {{"kind", "history"}, {"request", c.historyRequest}, {"direction", target ? QStringLiteral("newer") : direction}, {"cursor", cursor}})) {
        c.historyRequest.clear(); return false;
    }
    emit chatChanged(); return true;
}

bool LocalChannel::loadOlderMessages() {
    if (remoteMode()) return remoteAction("older");
    auto* c = chatClient(); return c && c->hasOlder && requestHistory(*c, "older");
}

void LocalChannel::retryChat(Client& c) {
    if (c.pending.isEmpty() || c.pending.value("kind") == "preparing"
        || !(c.accepted && (!c.privatePeer.isEmpty() || c.chatKey.size() == 32))) return;
    if (c.serverTime + c.chatClock.elapsed() >= c.pendingUntil) {
        c.pending = {}; c.pendingImage.clear(); c.chatError = tr("Delivery was not confirmed. Check the draft again."); emit chatChanged(); return;
    }
    sendChatCommand(c, c.pending);
}

bool LocalChannel::sendChat(const QString& text, const QByteArray& image) {
    auto* current = chatClient();
    if (!current) return false;
    auto& c = *current;
    if (c.external()) return !remoteMode() && image.isEmpty() && sendExternalChat(c, text);
    if (!remoteMode() && !c.privatePeer.isEmpty()) return sendPrivate(c, text, image);
    if (remoteMode() || !(c.accepted && c.chatKey.size() == 32) || !c.pending.isEmpty() || (!ChatHistory::validText(text) && !(text.isEmpty() && !image.isEmpty()))
        || image.size() > ChatContent::maximumSourceBytes) {
        c.chatError = tr("Chat is not ready, delivery is in progress, or the text is empty or too long (maximum 16 KiB).");
        emit chatChanged(); return false;
    }
    if (!image.isEmpty() && std::any_of(clients_.begin(), clients_.end(), [](const auto& client) { return !client->pendingImage.isEmpty(); })) {
        c.chatError = tr("An image is already being sent. Wait for its receipt before sending another."); emit chatChanged(); return false;
    }
    const auto issued = c.serverTime + c.chatClock.elapsed();
    c.pendingImage = image;
    c.pending = {{"kind", image.isEmpty() ? "send" : "imageStart"}, {"request", QUuid::createUuid().toString(QUuid::WithoutBraces)},
        {"text", text}, {"issued", issued}, {"size", image.size()}, {"hash", QString::fromLatin1(QCryptographicHash::hash(image, QCryptographicHash::Sha256).toHex())}};
    c.pendingUntil = issued + ChatHistory::lifetime;
    c.chatError.clear();
    try {
        if (!image.isEmpty()) {
            const auto reference = "attachment:" + c.pending.value("hash").toString();
            if (!text.contains(reference)) c.pending.insert("text", text + (text.isEmpty() ? "" : "\n\n") + "![Bild](" + reference + ")");
        }
        if (!ChatHistory::validText(c.pending.value("text").toString())) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Message with image reference is too long."));
        if (!sendChatCommand(c, c.pending)) { c.pending = {}; c.pendingImage.clear(); c.chatError = tr("Message could not be sent."); emit chatChanged(); return false; }
    } catch (const std::exception& error) {
        c.pending = {}; c.pendingImage.clear(); c.chatError = QString::fromUtf8(error.what()); emit chatChanged(); return false;
    }
    emit chatChanged(); return true;
}

void LocalChannel::publishChat(const QJsonObject& record) {
    for (auto* socket : peers_.keys())
        if (peers_.value(socket).joined && !peers_.value(socket).controller)
            writeChat(socket, {{"kind", "message"}, {"record", record}, {"now", history_->time()}});
}

void LocalChannel::publishMembership(const QString& kind, const QString& member, const QString& name) {
    const auto text = name + (kind == "joined" ? " joined." : kind == "kicked" ? " was kicked."
        : kind == "banned" ? " was banned from the channel." : " left.");
    publishSystem(text, {{"kind", kind}, {"member", member}, {"name", name}});
}

bool LocalChannel::sendSystemMessage(const QString& text) {
    if (!hosting() || !ChatHistory::validText(text)) return setStatus(tr("The local room or message is not ready."), false);
    return publishSystem(text, {{"kind", "announcement"}});
}

bool LocalChannel::publishSystem(const QString& text, const QJsonObject& event) {
    if (!history_) return false;
    try {
        publishChat(history_->append(musicId(), botName_, QUuid::createUuid().toString(QUuid::WithoutBraces),
            text, clock_(), {}, "system", messageLifetimeDays() * ChatHistory::lifetime, event));
        botLastActive_ = clock_();
        if (botSleeping_) { botSleeping_ = false; broadcastRoster(); }
        return true;
    } catch (const std::exception& error) {
        return setStatus(tr("Room event could not be saved: %1").arg(tr(error.what())), false);
    }
}

bool LocalChannel::hostImage(RoomSocket* socket, const QJsonObject& payload, qint64 now, ChatHistory* store, const QString& conversation) {
    if (!store) store = history_.get();
    const auto reply = [this, socket, &conversation](const QJsonObject& value) { return writeChat(socket, value, conversation); };
    const auto kind = payload.value("kind").toString();
    if (kind == "imageGet") {
        try {
            const auto hash = payload.value("hash").toString();
            const auto png = store->image(hash, now);
            const auto offset = payload.value("offset").toInteger(-1);
            if (offset < 0 || offset >= png.size() || payload.value("offset").toDouble(-1) != double(offset))
                throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid image section."));
            return reply({{"kind", "imageData"}, {"now", now}, {"hash", hash}, {"size", png.size()},
                {"offset", offset}, {"data", QString::fromLatin1(png.mid(offset, 16384).toBase64())}});
        } catch (const std::exception& error) {
            return reply({{"kind", "imageError"}, {"now", now}, {"error", QString::fromUtf8(error.what())}});
        }
    }
    auto& peer = peers_[socket];
    if (kind == "imageStart") {
        const auto size = payload.value("size").toInteger(-1);
        const auto request = payload.value("request").toString();
        if (size < 1 || size > (conversation.isEmpty() ? ChatContent::maximumSourceBytes : ChatContent::maximumImageBytes + 28) || payload.value("size").toDouble(-1) != double(size)
            || !validId(payload.value("hash").toString()) || QUuid(request).isNull()
            || QUuid(request).toString(QUuid::WithoutBraces) != request
            || (!payload.value("text").toString().isEmpty() && !ChatHistory::validText(payload.value("text").toString()))) {
            socket->abort(); return false;
        }
        if (peer.imageProcessing) return true;
        int active = 0;
        const auto* root = service_ ? service_ : this;
        const auto count = [&active](const LocalChannel& channel) {
            for (const auto& other : channel.peers_)
                if (other.imageProcessing || !other.imageRequest.isEmpty()) ++active;
        };
        count(*root); for (const auto& child : root->owned_) count(*child);
        if (active >= 4 && peer.imageRequest.isEmpty())
            return reply({{"kind", "error"}, {"now", now}, {"error", tr("Four images are currently being transferred. Please wait briefly.")}});
        peer.imageRequest = payload; peer.imageRequest.insert("conversation", conversation); peer.imageUpload.clear();
        QTimer::singleShot(120000, socket, [this, socket, request, conversation] {
            if (!peers_.contains(socket) || peers_.value(socket).imageRequest.value("request") != request) return;
            peers_[socket].imageRequest = {}; peers_[socket].imageUpload.clear();
            try { writeChat(socket, {{"kind", "error"}, {"now", history_ ? history_->time() : clock_()}, {"error", tr("Image transfer took too long.")}}, conversation); }
            catch (const std::exception&) { socket->abort(); }
        });
        return reply({{"kind", "imageOffset"}, {"now", now}, {"request", request}, {"offset", 0}});
    }
    const auto request = peer.imageRequest;
    const auto bytes = QByteArray::fromBase64Encoding(payload.value("data").toString().toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
    if (request.value("conversation").toString() != conversation || request.isEmpty() || peer.imageProcessing || payload.value("request") != request.value("request") || !bytes || bytes.decoded.isEmpty()
        || bytes.decoded.size() > 16384 || payload.value("offset").toInteger(-1) != peer.imageUpload.size()
        || peer.imageUpload.size() + bytes.decoded.size() > request.value("size").toInteger()) { socket->abort(); return false; }
    peer.imageUpload.append(bytes.decoded);
    if (peer.imageUpload.size() < request.value("size").toInteger())
        return reply({{"kind", "imageOffset"}, {"now", now}, {"request", request.value("request")}, {"offset", peer.imageUpload.size()}});
    if (QString::fromLatin1(QCryptographicHash::hash(peer.imageUpload, QCryptographicHash::Sha256).toHex()) != request.value("hash")) {
        socket->abort(); return false;
    }
    if (!conversation.isEmpty()) {
        const auto ciphertext = std::move(peer.imageUpload);
        peer.imageRequest = {}; peer.imageUpload.clear();
        const auto envelope = QByteArray::fromBase64(request.value("sealed").toString().toLatin1());
        auto* root = service_ ? service_ : this;
        const auto receipt = store->append(peer.id, peer.name, request.value("request").toString(), {}, now,
            ciphertext, peer.avatar, qint64(root->privateLifetimeDays()) * ChatHistory::lifetime, {}, envelope);
        root->publishPrivateReceipt(conversation, receipt, store->time());
        return true;
    }
    peer.imageProcessing = true;
    return ChatContent::prepare(peer.imageUpload, socket, [this, socket, request](QByteArray png, QString error) {
        if (!peers_.contains(socket)) return;
        peers_[socket].imageProcessing = false;
        if (!history_ || !peers_.value(socket).joined
            || peers_.value(socket).imageRequest.value("request") != request.value("request")) return;
        const auto sender = peers_.value(socket).id, name = peers_.value(socket).name;
        peers_[socket].imageUpload.clear(); peers_[socket].imageRequest = {};
        try {
            if (png.isEmpty()) throw std::runtime_error(error.toStdString());
            auto text = request.value("text").toString();
            const auto storedHash = QString::fromLatin1(QCryptographicHash::hash(png, QCryptographicHash::Sha256).toHex());
            text.replace("attachment:" + request.value("hash").toString(), "attachment:" + storedHash);
            publishChat(history_->append(sender, name, request.value("request").toString(), text, clock_(), png, peers_.value(socket).avatar, qint64(messageLifetimeDays()) * ChatHistory::lifetime));
        } catch (const std::exception& failure) {
            try { writeChat(socket, {{"kind", "error"}, {"now", history_->time()}, {"error", QString::fromUtf8(failure.what())}}); }
            catch (const std::exception&) { socket->abort(); }
        }
    });
}

bool LocalChannel::requestImage(const QString& hash) {
    if (!validId(hash) || (remoteMode() ? !remoteAllowed_ || !remoteView_.value("chatReady").toBool() : !chatReady())) return false;
    if (!visibleImage(hash)) return false;
    if (imageCache_.contains(hash) || downloadingImage_ == hash || imageQueue_.contains(hash)) return true;
    if (imageQueue_.size() >= 64) return false;
    imageQueue_.append(hash); downloadImage(); return true;
}

void LocalChannel::downloadImage() {
    if ((remoteMode() ? !remoteAllowed_ || !remoteView_.value("chatReady").toBool() : !chatReady()) || !downloadingImage_.isEmpty()) return;
    while (!imageQueue_.isEmpty()) {
        const auto hash = imageQueue_.takeFirst();
        if (!visibleImage(hash) || imageCache_.contains(hash)) continue;
        downloadingImage_ = hash; downloadedImage_.clear();
        sendImageRequest(hash, 0); return;
    }
}

QString LocalChannel::imageSource(const QString& hash) const {
    const auto* png = imageCache_.object(hash);
    if (!png) return {};
    return visibleImage(hash) ? "data:image/png;base64," + QString::fromLatin1(png->toBase64()) : QString{};
}

bool LocalChannel::receiveImage(const QJsonObject& payload) {
    const auto* client = remoteMode() ? nullptr : chatClient();
    const auto secret = client ? client->privateImages.value(downloadingImage_) : QJsonObject{};
    const auto wireHash = secret.isEmpty() ? downloadingImage_ : secret.value("wireHash").toString();
    if (payload.value("hash") != wireHash || downloadingImage_.isEmpty()) return true;
    const auto bytes = QByteArray::fromBase64Encoding(payload.value("data").toString().toLatin1(), QByteArray::AbortOnBase64DecodingErrors);
    const auto size = payload.value("size").toInteger(-1);
    if (!bytes || bytes.decoded.isEmpty() || bytes.decoded.size() > 16384 || size < 1 || size > ChatContent::maximumImageBytes + (secret.isEmpty() ? 0 : 28)
        || (!secret.isEmpty() && size != secret.value("wireSize").toInteger())
        || payload.value("offset").toInteger(-1) != downloadedImage_.size() || downloadedImage_.size() + bytes.decoded.size() > size)
        throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Invalid image block."));
    downloadedImage_.append(bytes.decoded);
    if (downloadedImage_.size() < size)
        return sendImageRequest(downloadingImage_, downloadedImage_.size());
    const auto hash = downloadingImage_;
    if (QString::fromLatin1(QCryptographicHash::hash(downloadedImage_, QCryptographicHash::Sha256).toHex()) != wireHash)
        throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Image verification failed."));
    if (!secret.isEmpty()) {
        downloadedImage_ = TlsIdentity::open(downloadedImage_, QByteArray::fromBase64(secret.value("key").toString().toLatin1()),
            QByteArray::fromBase64(secret.value("context").toString().toLatin1()) + "/image");
        if (QString::fromLatin1(QCryptographicHash::hash(downloadedImage_, QCryptographicHash::Sha256).toHex()) != downloadingImage_)
            throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Image verification failed."));
    }
    const auto dimensions = ChatContent::sanitizedImageSize(downloadedImage_);
    bool matches = false;
    for (const auto& record : (remoteMode() ? remoteView_.value("messages").toList() : messages())) {
        const auto attachment = record.toMap().value("image").toMap();
        if (attachment.value("hash").toString() == hash)
            matches = attachment.value("size").toLongLong() == downloadedImage_.size()
                && QSize(attachment.value("width").toInt(), attachment.value("height").toInt()) == dimensions;
    }
    if (!matches) throw std::runtime_error(QT_TRANSLATE_NOOP("LocalChannel", "Image does not match its host receipt."));
    const auto complete = [this, hash, host = chatHostId_, revision = imageRevision_](QByteArray png, const QString& error) {
        if (chatHostId_ != host || imageRevision_ != revision || downloadingImage_ != hash) return;
        if (!error.isEmpty()) {
            if (auto* c = chatClient()) applyChat(*c, {{"kind", "imageError"}, {"now", c->serverTime}, {"error", error}});
            return;
        }
        const int cost = png.size();
        imageCache_.insert(hash, new QByteArray(std::move(png)), cost);
        downloadingImage_.clear(); downloadedImage_.clear();
        ++imageRevision_; emit imagesChanged(); downloadImage();
    };
    if (!secret.isEmpty()) {
        const auto png = std::exchange(downloadedImage_, {});
        return ChatContent::prepare(png, this, [complete, png](QByteArray, const QString& error) {
            // The strict PNG structure and receipt hash were checked above.
            // Preserve those bytes after isolated decoding, including for controllers.
            complete(error.isEmpty() ? png : QByteArray{}, error);
        });
    }
    complete(std::move(downloadedImage_), {}); return true;
}

bool LocalChannel::sendImageRequest(const QString& hash, qint64 offset) {
    if (remoteMode()) return writeMessage(controller_, {{"type", "remoteImageGet"}, {"hash", hash}, {"offset", offset},
        {"hostId", remoteView_.value("chatHostId").toString()}});
    const auto* c = chatClient();
    const auto secret = c ? c->privateImages.value(hash) : QJsonObject{};
    return sendChatCommand({{"kind", "imageGet"}, {"hash", secret.isEmpty() ? hash : secret.value("wireHash").toString()}, {"offset", offset}});
}

void LocalChannel::sendRemoteImage(RoomSocket* socket) {
    if (!peers_.contains(socket)) return;
    const auto request = peers_.value(socket).remoteImageRequest;
    if (request.isEmpty()) return;
    const auto id = peers_.value(socket).id;
    if (!peers_.value(socket).joined || !control_.value("controllers").toObject().value(id).toObject().value("remote").toBool()) {
        peers_[socket].remoteImageRequest = {}; return;
    }
    const auto hash = request.value("hash").toString();
    const auto offset = request.value("offset").toInteger();
    QJsonObject payload{{"kind", "imageError"}, {"hash", hash}};
    if (!remoteMode() && chatReady() && request.value("hostId").toString() == chatHostId_ && requestImage(hash)) {
        const auto* png = imageCache_.object(hash);
        if (!png) return;
        if (offset < png->size()) payload = {{"kind", "imageData"}, {"hash", hash}, {"size", png->size()},
            {"offset", offset}, {"data", QString::fromLatin1(png->mid(offset, snapshotChunkSize).toBase64())}};
    }
    peers_[socket].remoteImageRequest = {};
    writeMessage(socket, {{"type", "remoteImage"}, {"hostId", request.value("hostId")}, {"payload", payload}});
}

bool LocalChannel::loadNewerMessages() {
    if (remoteMode()) return remoteAction("newer");
    auto* c = chatClient(); return c && c->hasNewer && requestHistory(*c, "newer");
}

bool LocalChannel::refreshChat() {
    if (remoteMode()) return remoteAction("latest");
    auto* c = chatClient(); return c && requestHistory(*c, "latest");
}

void LocalChannel::trimHistory(Client& c, bool older) {
    while (c.messages.size() > maximumWindowMessages
        || QJsonDocument(c.messages).toJson(QJsonDocument::Compact).size() > maximumWindowBytes) {
        if (older) { c.messages.removeLast(); c.hasNewer = true; }
        else { c.messages.removeFirst(); c.hasOlder = true; }
    }
    QSet<QString> images;
    for (const auto value : c.messages) images.insert(value.toObject().value("image").toObject().value("hash").toString());
    for (auto it = c.privateImages.begin(); it != c.privateImages.end();)
        if (!images.contains(it.key())) it = c.privateImages.erase(it); else ++it;
}

bool LocalChannel::chatReady() const { const auto* c = chatClient(); return c && c->accepted && (c->external() ? (external_ && external_->connected && (!c->privatePeer.isEmpty() || c->id == joinedHostId_)) : !c->privatePeer.isEmpty() ? privateTransport(c->deviceId) != nullptr : c->chatKey.size() == 32); }

bool LocalChannel::chatPending() const { const auto* c = chatClient(); return c && !c->pending.isEmpty(); }

bool LocalChannel::historyLoading() const { const auto* c = chatClient(); return c && !c->historyRequest.isEmpty(); }

bool LocalChannel::hasOlderMessages() const { const auto* c = chatClient(); return c && c->hasOlder; }

bool LocalChannel::hasNewerMessages() const { const auto* c = chatClient(); return c && c->hasNewer; }

bool LocalChannel::markChatRead(const QString& hostId, qint64 lastVisibleSequence) {
    if (remoteMode()) {
        if (lastVisibleSequence < 0 || hostId != remoteView_.value("chatHostId").toString()) return false;
        const auto entries = remoteView_.value("channels").toList() + remoteView_.value("privateChats").toList();
        for (const auto& value : entries) {
            const auto entry = value.toMap();
            if (entry.value("id").toString() == hostId)
                return !entry.value("unread").toBool() || remoteAction("markChatRead", {{"lastVisibleSequence", lastVisibleSequence}});
        }
        return false;
    }
    if (lastVisibleSequence < 0 || hostId != chatHostId_) return false;
    auto* c = chatClient();
    if (!c || !c->accepted || !chatReady() || !c->historyRequest.isEmpty() || c->hasNewer) return false;
    const auto visible = messages();
    const auto latest = visible.isEmpty() ? 0 : visible.last().toMap().value("sequence").toLongLong();
    if (lastVisibleSequence != latest) return false;
    if (!c->unreadExpires) return true;
    c->unreadExpires = 0;
    c->firstUnread = 0;
    emit chatChanged();
    emit hostsChanged();
    return true;
}

QString LocalChannel::chatError() const {
    const auto* c = chatClient();
    const auto text = c ? c->chatError : chatError_;
    return text.contains(QChar::Null) ? text : tr(text.toUtf8().constData());
}

int LocalChannel::chatLifetimeDays() const {
    const auto* c = chatClient();
    return c && c->accepted ? c->messageLifetimeDays : 0;
}

bool LocalChannel::visibleImage(const QString& hash) const {
    const auto visible = remoteMode() ? remoteView_.value("messages").toList() : messages();
    return std::any_of(visible.begin(), visible.end(), [&hash](const auto& value) {
        return value.toMap().value("image").toMap().value("hash").toString() == hash;
    });
}
