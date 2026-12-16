#include "local_channel.hpp"
#include <QJsonDocument>
#include <QSslSocket>
#include <QUuid>
#include <algorithm>
#include <utility>


namespace {
// An array is a replacement. An object in an array position is a sparse
// index-to-value update. Only drawing strokes may grow by appending points.
QJsonValue changedValue(const QJsonValue& before, const QJsonValue& after, bool ink = false) {
    if (!before.isArray() || !after.isArray()) return after;
    const auto a = before.toArray(), b = after.toArray();
    if (ink && b.size() > a.size() && std::equal(a.begin(), a.end(), b.begin())) {
        QJsonArray more;
        for (auto i = a.size(); i < b.size(); ++i) more.append(b.at(i));
        return QJsonObject{{"+", more}};
    }
    if (a.size() != b.size() || a.size() < 3) return after;
    QJsonObject edits;
    for (qsizetype i = 0; i < b.size(); ++i)
        if (a.at(i) != b.at(i)) edits.insert(QString::number(i), changedValue(a.at(i), b.at(i)));
    return edits.size() * 2 > b.size() ? after : QJsonValue(edits);
}

QJsonValue mergedValue(const QJsonValue& before, const QJsonValue& edit, bool ink = false, int depth = 0) {
    if (!before.isArray() || !edit.isObject()) return edit;
    auto values = before.toArray();
    const auto edits = edit.toObject();
    if (ink && edits.size() == 1 && edits.value("+").isArray()) {
        const auto more = edits.value("+").toArray();
        if (values.size() + more.size() > 380) return QJsonValue::Undefined;
        for (auto value : more) values.append(value);
        return values;
    }
    if (depth >= 4 || edits.size() > values.size()) return QJsonValue::Undefined;
    for (auto it = edits.begin(); it != edits.end(); ++it) {
        const auto key = it.key();
        const auto value = it.value();
        bool ok = false;
        const int i = key.toInt(&ok);
        if (!ok || i < 0 || i >= values.size() || key != QString::number(i)) return QJsonValue::Undefined;
        const auto next = mergedValue(values.at(i), value, false, depth + 1);
        if (next.isUndefined()) return next;
        values.replace(i, next);
    }
    return values;
}
}

// Compare only the participant's redacted view. Full snapshots delimit the
// ordered TLS stream at launch, game end and connection changes.
QJsonObject LocalChannel::gameDelta(const QJsonObject& before, const QJsonObject& after) {
    QJsonObject delta;
    for (auto it = after.begin(); it != after.end(); ++it) {
        const auto key = it.key();
        const auto value = it.value();
        const auto old = before.value(key);
        if (old == value) continue;
        if (key == "data") {
            const auto prior = old.toObject(), next = value.toObject();
            QJsonObject fields;
            for (auto f = next.begin(); f != next.end(); ++f)
                if (prior.value(f.key()) != f.value())
                    fields.insert(f.key(), changedValue(prior.value(f.key()), f.value(), f.key() == "strokes"));
            for (auto it = prior.begin(); it != prior.end(); ++it)
                if (!next.contains(it.key())) fields.insert(it.key(), QJsonValue::Null);
            delta.insert(key, fields);
        } else delta.insert(key, changedValue(old, value));
    }
    return delta;
}

QJsonObject LocalChannel::mergeGameDelta(const QJsonObject& before, const QJsonObject& delta) {
    if (!before.value("arcade").toBool() || before.value("phase") == "waiting" || delta.isEmpty()) return {};
    auto result = before;
    for (auto it = delta.begin(); it != delta.end(); ++it) {
        const auto key = it.key();
        const auto value = it.value();
        if (!before.contains(key) || key == "id" || key == "game" || key == "arcade" || key == "owner" ||
            key == "hostId" || key == "connected" || key == "error") return {};
        if (key == "data") {
            if (!value.isObject()) return {};
            auto data = result.value(key).toObject();
            const auto fields = value.toObject();
            for (auto f = fields.begin(); f != fields.end(); ++f) {
                const auto field = f.key();
                const auto item = f.value();
                const auto next = mergedValue(data.value(field), item, field == "strokes");
                if (next.isUndefined()) return {};
                if (next.isNull()) data.remove(field);
                else data.insert(field, next);
            }
            result.insert(key, data);
        } else {
            const auto next = mergedValue(before.value(key), value);
            if (next.isUndefined()) return {};
            result.insert(key, next);
        }
    }
    return result;
}

QVariantList LocalChannel::games() const {
    const auto* c = chatClient();
    auto result = c ? c->games.toVariantList() : QVariantList{};
    if (c && detachedGame_.value("hostId") == c->id) result.append(detachedGame_);
    return result;
}

QString LocalChannel::gameId() const {
    const auto* c = chatClient();
    if (!c) return {};
    if (!c->gameId.isEmpty()) return c->gameId;
    return detachedGame_.value("hostId") == c->id ? detachedGame_.value("id").toString() : QString{};
}

QVariantMap LocalChannel::gameView(const QString& host, const QString& id, const QString& identity) const {
    const auto viewer = identity.isEmpty() ? remoteMode() ? remoteView_.value("ownId").toString() : ownId() : identity;
    if (viewer != ownId()) {
        if (viewer.isEmpty() || viewer != remoteView_.value("ownId").toString()) return {};
        const auto game = remoteView_.value("currentGame").toMap();
        if (game.value("hostId") == host && game.value("id") == id) return game;
        if (remoteView_.value("chatHostId") != host) return {};
        for (const auto& value : remoteView_.value("games").toList()) {
            auto state = value.toMap();
            if (state.value("id") != id) continue;
            state.insert("hostId", host); state.insert("connected", remoteView_.value("joined").toBool() && remoteView_.value("joinedHostId") == host);
            state.insert("error", remoteView_.value("chatError")); return state;
        }
        return {};
    }
    if (detachedGame_.value("hostId") == host && detachedGame_.value("id") == id) return detachedGame_;
    const auto client = clients_.value(host);
    if (!client) return {};
    for (const auto& value : client->games) if (value.toObject().value("id") == id) {
        auto state = value.toObject().toVariantMap();
        state.insert("hostId", host); state.insert("connected", client->accepted && client->voice);
        state.insert("error", client->chatError); return state;
    }
    return {};
}

QVariantMap LocalChannel::currentGame() const {
    QVariantMap latest = detachedGame_;
    for (const auto& client : clients_) for (const auto& value : client->games) {
        const auto state = value.toObject();
        const auto players = state.value("players").toArray();
        if (!std::any_of(players.cbegin(), players.cend(), [&](const QJsonValue& p) { return p.toObject().value("id") == ownId(); })) continue;
        const auto phase = state.value("phase").toString();
        auto view = state.toVariantMap();
        view.insert("hostId", client->id); view.insert("connected", client->accepted && client->voice); view.insert("error", client->chatError);
        if (phase != "finished" && phase != "cancelled") return view;
        if (latest.isEmpty() || state.value("created").toInteger() > latest.value("created").toLongLong()) latest = view;
    }
    return latest;
}

QStringList LocalChannel::arcadeGames() const {
    const auto* client = chatClient();
    QStringList games;
    if (client && client->capabilities.contains("channel-games"))
        for (auto [id, protocol] : Arcade::protocols().asKeyValueRange())
            if (client->capabilities.contains(protocol)) games.append(id);
    return games;
}

bool LocalChannel::canStartArcade() const {
    return canStartGame() && !arcadeGames().isEmpty();
}

bool LocalChannel::canStartGame() const {
    const auto* c = chatClient();
    if (!c || !chatReady() || !c->accepted || !c->voice || c->id != joinedHostId_ || c->external() || !c->privatePeer.isEmpty()
        || !c->capabilities.contains("channel-games")) return false;
    const auto active = currentGame();
    return pendingGameRequest_.isEmpty() && (active.isEmpty() || active.value("phase") == "finished" || active.value("phase") == "cancelled");
}

bool LocalChannel::gameAction(const QString& action, const QVariantMap& selection, const QString& host, const QString& identity) {
    const auto validActions = {QStringLiteral("launch"),  QStringLiteral("resize"),   QStringLiteral("team"),
                               QStringLiteral("play"),    QStringLiteral("start"),    QStringLiteral("join"),
                               QStringLiteral("dismiss"), QStringLiteral("computer"), QStringLiteral("choose"),
                               QStringLiteral("leave"),   QStringLiteral("setup"),    QStringLiteral("move")};
    if (std::find(validActions.begin(), validActions.end(), action) == validActions.end()
        || QJsonDocument(QJsonObject::fromVariantMap(selection)).toJson(QJsonDocument::Compact).size() > 256) return false;
    const auto actor = identity.isEmpty() ? remoteMode() ? remoteView_.value("ownId").toString() : ownId() : identity;
    if (actor != ownId()) {
        if (actor.isEmpty() || actor != remoteView_.value("ownId").toString()) return false;
        return remoteAction("game", {{"action", action}, {"selection", selection}, {"hostId", host.isEmpty() ? remoteView_.value("chatHostId") : QVariant(host)}});
    }
    if (action == "dismiss" && !detachedGame_.isEmpty() && detachedGame_.value("id") == selection.value("id")
        && detachedGame_.value("hostId") == (host.isEmpty() ? chatHostId_ : host)) {
        detachedGame_.clear(); emit chatChanged(); emit hostsChanged(); return true;
    }
    auto* c = host.isEmpty() ? chatClient() : clients_.value(host).get();
    if (!c || c->external() || !c->privatePeer.isEmpty()) return false;
    if (action == "dismiss") {
        const auto id = selection.value("id").toString();
        for (qsizetype i = 0; i < c->games.size(); ++i) {
            const auto state = c->games[i].toObject();
            if (state.value("id") != id || c->gameId != id) continue;
            const auto phase = state.value("phase").toString();
            if (phase != "finished" && phase != "cancelled") return false;
            c->games.removeAt(i); c->gameId.clear();
            emit chatChanged(); emit hostsChanged(); return true;
        }
        return false;
    }
    if (!c->accepted || !c->voice || c->id != joinedHostId_ || !c->capabilities.contains("channel-games")) return false;
    if (selection.contains("game") &&
        !c->capabilities.contains(Arcade::protocols().value(selection.value("game").toString()))) return false;
    auto command = QJsonObject::fromVariantMap(selection);
    command.insert("kind", "game"); command.insert("action", action);
    if (action == "start" || action == "join") {
        const auto active = currentGame();
        if (!pendingGameRequest_.isEmpty() || (!active.isEmpty() && active.value("phase") != "finished" && active.value("phase") != "cancelled")) return false;
        pendingGameHost_ = c->id; pendingGameRequest_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
        command.insert("request", pendingGameRequest_);
    }
    c->chatError.clear();
    if (sendChatCommand(*c, command)) return true;
    if (pendingGameHost_ == c->id) { pendingGameHost_.clear(); pendingGameRequest_.clear(); }
    return false;
}

bool LocalChannel::hostGameAction(QSslSocket* socket, const QJsonObject& command) {
    auto peer = peers_.find(socket);
    if (peer == peers_.end() || !peer->joined || peer->controller || peer->observer || !peer->capabilities.contains("channel-games")) return false;
    const auto now = controlClock_.elapsed();
    if (now - peer->gameWindow >= 10000) {
        peer->gameWindow = now;
        peer->gameRequests = peer->arcadeInputs = 0;
    }
    if (command.value("action") == "play") {
        if (++peer->arcadeInputs > 240) return true;
    } else if (++peer->gameRequests > 60) {
        socket->abort();
        return true;
    }
    QString id = command.value("id").toString();
    const auto round = command.value("round").toInt(-1);
    const auto action = command.value("action").toString();
    const auto request = command.value("request").toString();
    bool accepted = false, changed = false;
    if (QJsonDocument(command).toJson(QJsonDocument::Compact).size() <= 512
        && command.value("id").isString() && (id.isEmpty() || !QUuid(id).isNull())
        && round >= 0 && command.value("round").toDouble(-1) == round
        && command.value("action").isString() && action.size() <= 16
        && (!command.contains("request") || command.value("request").isString())
        && (request.isEmpty() || !QUuid(request).isNull())) {
        const auto* root = service_ ? service_ : this;
        const auto occupied = [&](const LocalChannel& channel) {
            return std::any_of(channel.hostGames_.cbegin(), channel.hostGames_.cend(), [&](const auto& game) { return game.contains(peer->id); });
        };
        const bool entering = action == "start" || action == "join";
        const bool elsewhere = entering && (occupied(*root) ||
            std::any_of(root->owned_.cbegin(), root->owned_.cend(), [&](const auto& channel) {
                return occupied(*channel);
            }));
        auto selection = command;
        for (const auto* key : {"id", "round", "kind", "action", "request"}) selection.remove(key);
        if (elsewhere) {
            accepted = false;
        } else if (action == "start") {
            ChannelGame game;
            accepted = id.isEmpty() && round == 0 && (selection.isEmpty() ||
                peer->capabilities.contains(Arcade::protocols().value(selection.value("game").toString()))) &&
                       game.start(peer->id, peer->name, now, clock_(), selection);
            if (accepted) { id = game.view(peer->id).value("id").toString(); hostGames_.insert(id, game); changed = true; }
        } else if (auto game = hostGames_.find(id);
                   game != hostGames_.end() && peer->capabilities.contains(game->protocol())) {
            if (action == "play") {
                if (selection.size() != 1 || !selection.value("input").isObject()) return false;
                selection = selection.value("input").toObject();
            }
            const auto result = game->act(id, round, peer->id, peer->name, action, selection, now);
            accepted = result.accepted;
            changed = result.changed;
        }
    }
    // Continuous controls are sampled together at the next simulation tick.
    // Avoid sending a full board to every peer on every mouse move.
    if (changed && action == "play" && hostGames_.contains(id) && hostGames_[id].streaming()) return true;
    if (changed) {
        publishGame(id, socket, request);
        refreshComputerTimer();
    } else {
        QJsonObject state;
        const auto game = hostGames_.constFind(id);
        if (game != hostGames_.cend() && peer->capabilities.contains(game->protocol()) && action != "play") {
            if (game->contains(peer->id) || game->view(peer->id).value("phase") == "waiting")
                state = game->view(peer->id);
            if (peer->lastGameView.value("id") == id) peer->lastGameView = state;
        }
        writeChat(socket, {{"kind", "game"}, {"now", std::max(history_->time(), clock_())},
            {"state", state}, {"request", request}, {"error", accepted ? QString{} : tr("That game action is no longer available.")}});
    }
    return true;
}

void LocalChannel::sendGames(QSslSocket* socket) {
    const auto peer = peers_.constFind(socket);
    if (!history_ || peer == peers_.cend() || !peer->joined || peer->controller || peer->observer || !peer->capabilities.contains("channel-games")) return;
    const auto games = hostGames_;
    const auto identity = peer->id;
    for (auto game = games.cbegin(); game != games.cend(); ++game) {
        if (!peers_.contains(socket)) return;
        if (!peer->capabilities.contains(game->protocol())) continue;
        const auto state = game->view(identity);
        if (!game->contains(identity) && state.value("phase") != "waiting") continue;
        if (!game->contains(identity)) peers_[socket].gameInvitations.insert(game.key());
        writeChat(socket, {{"kind", "game"}, {"now", std::max(history_->time(), clock_())}, {"state", state}});
    }
}

void LocalChannel::publishGame(const QString& id, QSslSocket* actor, const QString& receipt) {
    const auto game = hostGames_.constFind(id);
    if (!history_ || game == hostGames_.cend()) return;
    const auto snapshot = *game;
    for (auto* socket : peers_.keys()) {
        auto peerPosition = peers_.find(socket);
        if (peerPosition == peers_.end()) continue;
        auto& peer = *peerPosition;
        if (!peer.joined || peer.controller || !peer.capabilities.contains("channel-games") ||
            !peer.capabilities.contains(snapshot.protocol())) continue;
        const bool participant = snapshot.contains(peer.id);
        if (!participant && !snapshot.waiting() && !peer.gameInvitations.contains(id)) continue;
        const auto state = snapshot.view(peer.id);
        const bool invitation = !peer.observer && state.value("phase") == "waiting";
        const bool removed = peer.gameInvitations.remove(id);
        if (!participant && !invitation && !removed) continue;
        if (invitation && !participant) peer.gameInvitations.insert(id);
        QJsonObject payload{{"kind", "game"}, {"now", std::max(history_->time(), clock_())}};
        if (socket == actor && !receipt.isEmpty()) payload.insert("request", receipt);
        if (invitation && !participant && !removed) payload.insert("invitation", true);
        if (participant && snapshot.arcade() && snapshot.active() && !invitation) {
            const auto before = std::exchange(peer.lastGameView, state);
            if (before.value("id") == id && before.value("phase") != "waiting") {
                const auto delta = gameDelta(before, state);
                if (delta.isEmpty() && !payload.contains("request")) continue;
                if (!delta.isEmpty()) {
                    payload.insert("id", id);
                    payload.insert("delta", delta);
                    writeChat(socket, payload);
                    continue;
                }
            }
        } else if (peer.lastGameView.value("id") == id) peer.lastGameView = {};
        payload.insert("state", participant || invitation ? state : QJsonObject{});
        if (!participant && !invitation) payload.insert("removed", id);
        writeChat(socket, payload);
    }
    if (!snapshot.active()) {
        hostGames_.remove(id);
        computerDue_.remove(id);
    }
}

// Reconcile once per input or batch of due games, never once per published frame.
void LocalChannel::refreshComputerTimer() {
    const auto now = controlClock_.elapsed();
    for (auto game = hostGames_.cbegin(); game != hostGames_.cend(); ++game) {
        if (!game->computerPending()) computerDue_.remove(game.key());
        else if (!computerDue_.contains(game.key())) computerDue_.insert(game.key(), now + game->interval());
    }
    if (computerDue_.isEmpty()) { computerTimer_.stop(); return; }
    const auto next = *std::min_element(computerDue_.cbegin(), computerDue_.cend());
    computerTimer_.start(int(std::max<qint64>(1, next - now)));
}

void LocalChannel::playComputers() {
    const auto now = controlClock_.elapsed();
    const auto due = computerDue_;
    for (auto action = due.cbegin(); action != due.cend(); ++action) {
        if (action.value() > now) continue;
        computerDue_.remove(action.key());
        auto game = hostGames_.find(action.key());
        if (game == hostGames_.end() || !game->computerPending()) continue;
        const auto result = game->advanceComputer(now);
        if (result.changed || (!result.accepted && game->end("cancelled"))) publishGame(action.key());
    }
    refreshComputerTimer();
}

void LocalChannel::endGames(const QString& identity, const QString& reason) {
    for (const auto& id : hostGames_.keys()) {
        auto game = hostGames_.find(id);
        if (game != hostGames_.end() && game->contains(identity) && game->end(reason, identity)) {
            publishGame(id);
            refreshComputerTimer();
            return; // A participant can occupy only one game.
        }
    }
}

bool LocalChannel::applyGame(Client& c, const QJsonObject& state, const QString& removed, bool invitation) {
    if (!removed.isEmpty()) {
        if (!state.isEmpty() || QUuid(removed).isNull() || removed == c.gameId) return false;
        for (qsizetype i = c.games.size(); i > 0; --i) if (c.games[i - 1].toObject().value("id") == removed) c.games.removeAt(i - 1);
        return true;
    }
    if (state.isEmpty()) return true;
    if (!validGameState(state)) return false;
    const auto id = state.value("id").toString(), phase = state.value("phase").toString();
    const auto players = state.value("players").toArray();
    const bool personal = std::any_of(players.cbegin(), players.cend(), [&](const auto& p) { return p.toObject().value("id") == ownId(); });
    const bool terminal = phase == "finished" || phase == "cancelled";
    if (!c.voice && !(personal && terminal && c.gameId == id)) return true;
    if (!personal && phase != "waiting") return false;
    if (!personal && c.gameId == id && phase == "waiting" && state.value("arcade").toBool()) c.gameId.clear();
    if (personal && c.gameId != id) {
        const auto previous = currentGame();
        if (!previous.isEmpty() && previous.value("id") != id && previous.value("phase") != "finished" && previous.value("phase") != "cancelled") {
            if (terminal) return true;
            return false;
        }
        detachedGame_.clear();
        for (const auto& client : clients_) {
            if (client->gameId.isEmpty() || client->gameId == id) continue;
            for (qsizetype i = client->games.size(); i > 0; --i)
                if (client->games[i - 1].toObject().value("id") == client->gameId) client->games.removeAt(i - 1);
            client->gameId.clear();
        }
        c.gameId = id;
    }
    for (qsizetype i = 0; i < c.games.size(); ++i) if (c.games[i].toObject().value("id") == id) {
        const auto oldPhase = c.games[i].toObject().value("phase").toString();
        if ((oldPhase == "finished" || oldPhase == "cancelled") && !terminal) return false;
        c.games[i] = state; return true;
    }
    c.games.append(state);
    if (invitation && !personal && c.accepted && c.voice && c.id == joinedHostId_ && !hostOnly_ && !remoteMode())
        emit gameInvitation(c.id, state.toVariantMap());
    return true;
}

bool LocalChannel::validGameState(const QJsonObject& state) {
    return ChannelGame::validView(state);
}
