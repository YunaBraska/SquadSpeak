#include "local_channel.hpp"
#include <QJsonDocument>
#include <QUuid>
#include <QVarLengthArray>
#include <algorithm>
#include <utility>


namespace {
// Array edits and fixed-width tile rows both use an index as the key.
enum class Layout { Array, Strokes, Tiles, Growing };
Layout layoutFor(const QString& key, const QJsonObject& game) {
    if (key == "board" && game["game"] == "funken") return Layout::Growing;
    if (key == "strokes") return Layout::Strokes;
    if (key == "map" || key == "marks") return Layout::Tiles;
    return Layout::Array;
}

bool fixedField(const QString& key) {
    return key == "id" || key == "game" || key == "arcade" || key == "owner" ||
           key == "hostId" || key == "connected" || key == "error";
}

constexpr int maxEditDepth = 4;
QJsonValue changedValue(const QJsonValue& before, const QJsonValue& after, Layout layout = Layout::Array, int depth = 0) {
    if (depth >= maxEditDepth) return after;
    if (layout == Layout::Tiles && before.isString() && after.isString()) {
        const auto a=before.toString(), b=after.toString();
        if (a.size()!=b.size()) return after;
        qsizetype start=0, end=b.size();
        while (start<end && a[start]==b[start]) ++start;
        while (end>start && a[end-1]==b[end-1]) --end;
        if (end>start && end-start+8<b.size()) return QJsonObject{{QString::number(start), b.mid(start,end-start)}};
        return after;
    }
    if (!before.isArray() || !after.isArray()) return after;
    const auto a = before.toArray(), b = after.toArray();
    if (layout == Layout::Strokes && b.size() > a.size() && std::equal(a.begin(), a.end(), b.begin())) {
        QJsonArray more;
        for (auto i = a.size(); i < b.size(); ++i) more.append(b.at(i));
        return QJsonObject{{"+", more}};
    }
    const bool added = layout == Layout::Growing && b.size() == a.size() + 1;
    if ((!added && a.size() != b.size()) || a.size() < 3) return after;
    // Moving formations often change every row. Decide whether to send
    // them whole before allocating and recursively building sparse edits.
    QVarLengthArray<qsizetype, 32> changed;
    for (qsizetype i = 0; i < a.size(); ++i) {
        if (a.at(i) == b.at(i)) continue;
        changed.append(i);
        if (layout != Layout::Tiles && (changed.size() + added) * 2 > b.size()) return after;
    }
    QJsonObject edits;
    if (added) edits.insert("+", b.last());
    for (const auto i : changed)
        edits.insert(QString::number(i), changedValue(a.at(i), b.at(i), layout == Layout::Tiles ? layout : Layout::Array, depth + 1));
    // A broad edit can cost more in JSON indices than just sending the rows.
    // Avoid serializing either alternative for the usual handful of changes.
    if (edits.size() >= 32 && QJsonDocument(edits).toJson(QJsonDocument::Compact).size() >=
                              QJsonDocument(b).toJson(QJsonDocument::Compact).size()) return after;
    return edits;
}

QJsonValue mergedValue(const QJsonValue& before, const QJsonValue& edit, Layout layout = Layout::Array, int depth = 0) {
    if (layout == Layout::Tiles && before.isString() && edit.isObject()) {
        auto row=before.toString();
        const auto part=edit.toObject();
        if (part.size()!=1) return QJsonValue::Undefined;
        const auto key=part.constBegin().key(), text=part.constBegin().value().toString();
        const int offset=key.toInt();
        if (offset<0 || QString::number(offset)!=key || text.isEmpty() || offset>row.size()-text.size())
            return QJsonValue::Undefined;
        return row.replace(offset,text.size(),text);
    }
    if (!before.isArray() || !edit.isObject()) return edit;
    auto values = before.toArray();
    auto edits = edit.toObject();
    if (layout == Layout::Growing && edits.contains("+")) {
        const auto tile = edits.take("+");
        if (!tile.isArray() || values.size() >= Arcade::Funken::width * Arcade::Funken::width || edits.contains(QString::number(values.size()))) return QJsonValue::Undefined;
        values.append(tile);
    }
    if (layout == Layout::Strokes && edits.size() == 1 && edits.value("+").isArray()) {
        const auto more = edits.value("+").toArray();
        if (values.size() + more.size() > Arcade::Party::strokeLimit) return QJsonValue::Undefined;
        for (auto value : more) values.append(value);
        return values;
    }
    if (depth >= maxEditDepth || edits.size() > values.size()) return QJsonValue::Undefined;
    for (auto it = edits.begin(); it != edits.end(); ++it) {
        const auto key = it.key();
        const auto value = it.value();
        bool ok = false;
        const int i = key.toInt(&ok);
        if (!ok || i < 0 || i >= values.size() || key != QString::number(i)) return QJsonValue::Undefined;
        const auto next = mergedValue(values.at(i), value, layout == Layout::Tiles ? layout : Layout::Array, depth + 1);
        if (next.isUndefined()) return next;
        values.replace(i, next);
    }
    return values;
}
}

// Compare only the participant's redacted view. Full snapshots delimit the
// ordered TLS stream at launch, game end and connection changes.
// No patch means the receiver needs a fresh baseline. An empty patch means nothing changed.
std::optional<QJsonObject> LocalChannel::gameDelta(const QJsonObject& before, const QJsonObject& after) {
    if (!before["arcade"].toBool() || before["phase"] == "waiting" || before.size() != after.size())
        return std::nullopt;
    QJsonObject delta;
    for (auto it = after.begin(); it != after.end(); ++it) {
        const auto key = it.key();
        const auto value = it.value();
        const auto old = before.value(key);
        if (old == value) continue;
        if (old.isUndefined() || fixedField(key) || (old.isArray() && value.isObject())) return std::nullopt;
        // A score change otherwise repeats names, IDs and team data for every scoring seat.
        // Any other roster change, including bot takeover, uses the regular player rows.
        if (key == "players") {
            const auto prior = old.toArray(), next = value.toArray();
            if (prior.size() == next.size() && !next.isEmpty()) {
                QJsonArray scores;
                for (qsizetype i = 0; i < next.size(); ++i) {
                    const auto score = next.at(i).toObject().value("score");
                    if (!score.isDouble()) break;
                    if (prior.at(i) != next.at(i)) {
                        auto player = prior.at(i).toObject();
                        player.insert("score", score);
                        if (player != next.at(i).toObject()) break;
                    }
                    scores.append(score);
                }
                if (scores.size() == next.size()) {
                    delta.insert(key, scores);
                    continue;
                }
            }
        }
        if (key == "data") {
            const auto prior = old.toObject(), next = value.toObject();
            QJsonObject fields;
            for (auto f = next.begin(); f != next.end(); ++f) {
                const auto previous = prior.value(f.key());
                if (previous == f.value()) continue;
                // Null and indexed objects are patch operations, not literal field values.
                if (f.value().isNull() || (previous.isArray() && f.value().isObject())) return std::nullopt;
                fields.insert(f.key(), changedValue(previous, f.value(), layoutFor(f.key(), before)));
            }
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
        if (!before.contains(key) || fixedField(key)) return {};
        if (key == "players" && value.isArray() && value.toArray().at(0).isDouble()) {
            const auto scores = value.toArray();
            auto players = before.value(key).toArray();
            if (scores.size() != players.size()) return {};
            for (qsizetype i = 0; i < players.size(); ++i) {
                if (scores.at(i).toInt(-1) < 0) return {};
                auto player = players.at(i).toObject();
                player.insert("score", scores.at(i));
                players.replace(i, player);
            }
            result.insert(key, players);
        } else if (key == "data") {
            if (!value.isObject()) return {};
            auto data = result.value(key).toObject();
            const auto fields = value.toObject();
            for (auto f = fields.begin(); f != fields.end(); ++f) {
                const auto field = f.key();
                const auto item = f.value();
                const auto next = mergedValue(data.value(field), item, layoutFor(field, before));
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

QVariantList LocalChannel::pausedGames() const {
    QVariantList result;
    for (auto it = hostGames_.cbegin(); it != hostGames_.cend(); ++it) {
        if (it->awaitingReconnect())
            result.append(QVariantMap{{"id", it.key()}, {"game", it->titleId()}, {"name", it->creatorName()}});
    }
    return result;
}

// Local host administration only. A stale button cannot stop a resumed game.
bool LocalChannel::stopPausedGame(const QString& id) {
    auto game = hostGames_.find(id);
    if (!hosting_ || game == hostGames_.end() || !game->awaitingReconnect()) return false;
    hostGames_.erase(game);
    computerDue_.remove(id);
    refreshComputerTimer();
    emit pausedGamesChanged();
    return true;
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

QJsonObject LocalChannel::funkenGame() const {
    // The text sidebar may be displaying another host during the match.
    QJsonObject game;
    if (remoteMode()) {
        game = QJsonObject::fromVariantMap(remoteView_.value("currentGame").toMap());
    } else if (const auto client = clients_.value(joinedHostId_)) {
        for (const auto& entry : client->games) {
            if (entry.toObject()["id"] != client->gameId) continue;
            game = entry.toObject();
            break;
        }
    }
    return game["game"]=="funken" ? game : QJsonObject{};
}

QVariantMap LocalChannel::funkenMap() const {
    const auto game=funkenGame();
    return Arcade::Funken::map(game["data"].toObject(),game["capacity"].toInt()).toVariantMap();
}

QVariantMap LocalChannel::funkenPreview(int x, int y, int kind, int rotation, int guard) const {
    const auto game=funkenGame();
    if (game["phase"]!="playing") return {};
    return Arcade::Funken::preview(game["data"].toObject(),game["capacity"].toInt(),x,y,kind,rotation,guard).toVariantMap();
}

QVariantMap LocalChannel::funkenInspect(int x, int y) const {
    const auto game=funkenGame();
    if (game["phase"]!="playing" && game["phase"]!="finished") return {};
    return Arcade::Funken::inspect(game["data"].toObject(),game["capacity"].toInt(),x,y).toVariantMap();
}

QVariantMap LocalChannel::arcadeRules() const {
    static const QVariantMap rules = [] {
        QVariantMap all;
        int order=0;
        for (const auto& title : Arcade::titles()) {
            const auto& game=title.id;
            QVariantList sizes;
            QVariantMap formats;
            for (int n = Arcade::minLobbySeats; n <= Arcade::maxSeats; ++n) {
                if (!Arcade::supported(game, n, Arcade::teamCount(game,n))) continue;
                sizes.append(n);
                if (!Arcade::selectableTeams(game)) continue;
                QVariantList choices;
                for (int teams = 1; teams <= n; ++teams)
                    if (Arcade::supported(game,n,teams)) choices.append(teams);
                if (choices.size() > 1) formats.insert(QString::number(n),choices);
            }
            const auto& seconds = title.seconds;
            QVariantMap entry{{"board",title.board},{"order",order++},{"sizes",sizes}, {"capacity",4}, {"teams",Arcade::teamCount(game,4)},
                              {"seconds", seconds.isEmpty() ? 0 : seconds[1].toInt()}};
            if (!formats.isEmpty()) entry.insert("formats", formats);
            entry.insert("modes", Arcade::modes(game));
            if (game == "draw") {
                entry.insert("strokeBatch",Arcade::Party::strokeBatch);
                entry.insert("strokeLimit",Arcade::Party::strokeLimit);
                entry.insert("relayLimit",Arcade::Party::relayLimit);
            }
            if (game == "storm") {
                entry.insert("laneLimit",Arcade::Storm::laneLimit);
                entry.insert("terrainStride",Arcade::Storm::terrainStride);
                entry.insert("terrainAttack",Arcade::Storm::terrainAttack);
            }
            if (title.board == "Neon") entry.insert("shotRange", Arcade::Neon::shotRange);
            if (game == "evac") entry.insert("roles", Arcade::specialistRoles());
            if (game == "funken") entry.insert("width", Arcade::Funken::width);
            if (game == "islands") entry.insert("routeLimit", Arcade::Islands::routeLimit);
            if (game == "frontier") entry.insert("costs", Frontier::rules().toVariantMap());
            if (game == "forest") entry.insert("costs", ForestDefense::towerCosts().toVariantMap());
            all.insert(game,entry);
        }
        return all;
    }();
    return rules;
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
    return c && c->management.value("games",true).toBool() && canJoinGame();
}

bool LocalChannel::canJoinGame() const {
    if (!pendingDoor_.isEmpty()) return false;
    const auto* c = chatClient();
    if (!c || !chatReady() || !c->accepted || !c->voice || c->id != joinedHostId_ || c->external() || !c->privatePeer.isEmpty()
        || !c->capabilities.contains("channel-games")) return false;
    const auto active = currentGame();
    return pendingGameRequest_.isEmpty() && (active.isEmpty() || active.value("phase") == "finished" || active.value("phase") == "cancelled");
}

bool LocalChannel::gameAction(const QString& action, const QVariantMap& selection, const QString& host, const QString& identity) {
    if (!pendingDoor_.isEmpty()) return false;
    const auto validActions = {QStringLiteral("launch"),  QStringLiteral("resize"),   QStringLiteral("team"), QStringLiteral("role"),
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
    if (action == "start" && !c->management.value("games",true).toBool()) return false;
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
    const auto op = command.value("input").toObject().value("op").toString();
    if (action == "play" && c->gameId == command["id"].toString() && (op == "steer" || op == "walk")) {
        c->pendingMotion = {};
        if (deferMotion(c->socket)) {
            c->pendingMotion = command;
            return true;
        }
    } else if (!c->pendingMotion.isEmpty()) {
        const auto prior = std::exchange(c->pendingMotion, {});
        if (prior["id"] == c->gameId && !sendChatCommand(*c, prior)) return false;
    }
    if (action == "play" && c->gameId == command["id"].toString()) {
        for (const auto& entry : std::as_const(c->games)) {
            const auto view = entry.toObject();
            if (view["id"] != command["id"] || !view["arcade"].toBool() || view["phase"] != "playing" ||
                view["game"] == "neon" || view["game"] == "evac" || view["game"] == "trail" || view["game"] == "elements") continue;
            if (view["round"] != command["round"]) return false;
            // Until the host replies a repeated tap addresses the same visible
            // lane. Reserve slots for outstanding orders on this harbour only.
            if (view["game"] == "islands" && op == "route") {
                const auto input = command["input"].toObject();
                const int from = input["from"].toInt(-1);
                const auto ports = view["data"].toObject()["ports"].toArray();
                if (from < 0 || from >= ports.size()) return false;
                const auto routes = ports.at(from).toArray().at(4).toArray();
                auto count = routes.size();
                for (const auto& pending : std::as_const(c->plays)) {
                    const auto order = pending["input"].toObject();
                    if (order["from"] != input["from"]) continue;
                    if (order["to"] == input["to"]) return true;
                    count += routes.contains(order["to"]) ? -1 : 1;
                }
                if (count >= Arcade::Islands::routeLimit && !routes.contains(input["to"])) return false;
            }
            // Keep the command awaiting its receipt immutable. Never cross an undo,
            // page flip or any other operation when combining unsent input.
            if (c->plays.size() > 1) {
                auto& last = c->plays.last();
                const auto input = command["input"].toObject();
                auto prior = last["input"].toObject();
                if (view["game"] == "frontier" && input["op"] == prior["op"] &&
                    (input["op"] == "assign" || (input["op"] == "move" && input["id"] == prior["id"] &&
                     input["kind"] == prior["kind"]))) {
                    last = command;
                    return true;
                }
                if (view["game"] == "draw" && prior["op"] == "ink" && input["op"] == "ink") {
                    auto points = prior["points"].toArray();
                    const auto more = input["points"].toArray();
                    if (!points.isEmpty() && !more.isEmpty() && points.size() + more.size() <= Arcade::Party::strokeBatch) {
                        for (const auto point : more) points.append(point);
                        prior.insert("points", points);
                        last.insert("input", prior);
                        return true;
                    }
                }
                if (view["game"] == "draw" && input["op"] == "clear") {
                    while (c->plays.size() > 1 && c->plays.last()["input"].toObject()["op"] == "ink")
                        c->plays.removeLast();
                    if (c->plays.last()["input"].toObject()["op"] == "clear") return true;
                }
            }
            if (c->plays.size() >= 32) return false;
            c->plays.append(command);
            if (c->plays.size() > 1 || sendChatCommand(*c, command)) return true;
            c->plays.clear();
            return false;
        }
    }
    if (sendChatCommand(*c, command)) return true;
    if (pendingGameHost_ == c->id) { pendingGameHost_.clear(); pendingGameRequest_.clear(); }
    return false;
}

bool LocalChannel::occupiedGame(const QString& identity) const {
    const auto* root = service_ ? service_ : this;
    const auto occupied = [&](const LocalChannel& channel) {
        return std::any_of(channel.hostGames_.cbegin(), channel.hostGames_.cend(),
                           [&](const auto& game) { return game.contains(identity); });
    };
    return occupied(*root) || std::any_of(root->owned_.cbegin(), root->owned_.cend(),
                                         [&](const auto& channel) { return occupied(*channel); });
}

bool LocalChannel::hostGameAction(RoomSocket* socket, const QJsonObject& command) {
    auto peer = peers_.find(socket);
    if (peer == peers_.end() || !peer->joined || peer->controller || peer->observer || !peer->capabilities.contains("channel-games")) return false;
    const auto now = controlClock_.elapsed();
    if (now - peer->gameWindow >= 10000) {
        peer->gameWindow = now;
        peer->gameRequests = peer->arcadeInputs = 0;
    }
    if (command.value("action") == "play") {
        if (++peer->arcadeInputs > 240) {
            if (peer->arcadeInputs > 241) return false;
            writeChat(socket, {{"kind","game"}, {"now", std::max(history_->time(), clock_())},
                                   {"state", QJsonObject{}}, {"error", tr("That game action is no longer available.")}});
            return true;
        }
    } else if (++peer->gameRequests > 60) {
        socket->abort();
        return true;
    }
    QString id = command.value("id").toString();
    const auto round = command.value("round").toInt(-1);
    const auto action = command.value("action").toString();
    const auto request = command.value("request").toString();
    ChannelGame::Result result;
    const bool entering = action == "start" || action == "join";
    if (QJsonDocument(command).toJson(QJsonDocument::Compact).size() <= 512
        && command.value("id").isString() && (id.isEmpty() || !QUuid(id).isNull())
        && round >= 0 && command.value("round").toDouble(-1) == round
        && command.value("action").isString() && action.size() <= 16
        && (!command.contains("request") || command.value("request").isString())
        && (request.isEmpty() || !QUuid(request).isNull())
        && !(entering && occupiedGame(peer->id))) {
        auto selection = command;
        for (const auto* key : {"id", "round", "kind", "action", "request"}) selection.remove(key);
        if (action == "start") {
            ChannelGame game;
            result.accepted = roomPermission(peer->id,"games") && id.isEmpty() && round == 0 && (selection.isEmpty() ||
                peer->capabilities.contains(Arcade::protocols().value(selection.value("game").toString()))) &&
                       game.start(peer->id, peer->name, now, clock_(), selection);
            if (result.accepted) { id = game.view(peer->id).value("id").toString(); hostGames_.insert(id, game); result.changed = true; }
        } else if (auto game = hostGames_.find(id);
                   game != hostGames_.end() && peer->capabilities.contains(game->protocol())) {
            if (action == "play") {
                if (selection.size() != 1 || !selection.value("input").isObject()) return false;
                selection = selection.value("input").toObject();
            }
            const bool wasPlaying = game->playing();
            result = game->act(id, round, peer->id, peer->name, action, selection, now);
            // Reconnection and disconnection already refresh the room roster.
            // A voluntary leave can transfer a seat to a bot without ending play.
            if (result.changed && (wasPlaying != game->playing() || (wasPlaying && action == "leave")))
                broadcastRoster();
        }
    }
    // Continuous controls are sampled together at the next simulation tick.
    // Avoid sending a full board to every peer on every mouse move.
    if (result.changed && action == "play" && hostGames_.contains(id) && hostGames_[id].streaming()) return true;
    if (result.changed) {
        if (action == "leave" && hostGames_.contains(id) && !hostGames_[id].contains(peer->id))
            peer->gameInvitations.insert(id); // Send the departing client one removal, no further frames.
        publishGame(id, socket, request);
        refreshComputerTimer();
    } else {
        QJsonObject state;
        const auto game = hostGames_.constFind(id);
        if (game != hostGames_.cend() && peer->capabilities.contains(game->protocol()) && action != "play") {
            if (game->contains(peer->id) || game->waiting())
                state = game->view(peer->id);
            if (peer->lastGameView.value("id") == id) peer->lastGameView = state;
        }
        if (!result.accepted && result.error.isEmpty()) result.error = tr("That game action is no longer available.");
        writeChat(socket, {{"kind", "game"}, {"now", std::max(history_->time(), clock_())},
            {"state", state}, {"request", request}, {"error", result.error}});
    }
    return true;
}

void LocalChannel::sendGames(RoomSocket* socket) {
    const auto peer = peers_.constFind(socket);
    if (!history_ || peer == peers_.cend() || !peer->joined || peer->controller || peer->observer || !peer->capabilities.contains("channel-games")) return;
    const auto identity = peer->id;
    const auto capabilities = peer->capabilities;
    if (!occupiedGame(identity)) {
        for (const auto& id : hostGames_.keys()) {
            auto game = hostGames_.find(id);
            if (game == hostGames_.end() || !capabilities.contains(game->protocol())) continue;
            const bool parked = game->awaitingReconnect();
            if (parked && computerDue_.value(id) <= controlClock_.elapsed()) {
                stopPausedGame(id);
                continue;
            }
            if (!game->resume(identity)) continue;
            if (parked) computerDue_.remove(id);
            peers_[socket].lastGameView = {}; // Rejoin starts a fresh, redacted delta baseline.
            publishGame(id);
            refreshComputerTimer();
            if (parked) emit pausedGamesChanged();
            return;
        }
    }
    const auto games = hostGames_;
    for (auto game = games.cbegin(); game != games.cend(); ++game) {
        if (!peers_.contains(socket)) return;
        if (!capabilities.contains(game->protocol())) continue;
        if (!game->contains(identity)) {
            if (!game->waiting()) continue;
            peers_[socket].gameInvitations.insert(game.key());
        }
        writeChat(socket, {{"kind", "game"}, {"now", std::max(history_->time(), clock_())}, {"state", game->view(identity)}});
    }
}

void LocalChannel::publishGame(const QString& id, RoomSocket* actor, const QString& receipt, RoomSocket* only) {
    const auto game = hostGames_.constFind(id);
    if (!history_ || game == hostGames_.cend()) return;
    const auto snapshot = *game;
    for (auto* socket : only ? QList<RoomSocket*>{only} : peers_.keys()) {
        auto peerPosition = peers_.find(socket);
        if (peerPosition == peers_.end()) continue;
        auto& peer = *peerPosition;
        if (!peer.joined || peer.controller || !peer.capabilities.contains("channel-games") ||
            !peer.capabilities.contains(snapshot.protocol())) continue;
        if (peer.pendingGame == id) peer.pendingGame.clear();
        const bool participant = snapshot.contains(peer.id);
        // Keep the last delivered view as the delta base. A stalled socket
        // catches up directly from it, even when several ticks were skipped.
        if (!actor && participant && snapshot.streaming() && peer.lastGameView.value("id") == id &&
            peer.lastGameView.value("phase") == "playing" && deferMotion(socket)) {
            peer.pendingGame = id;
            continue;
        }
        const bool invitation = !peer.observer && snapshot.waiting();
        const bool removed = peer.gameInvitations.remove(id);
        if (!participant && !invitation && !removed) continue;
        const auto state = participant || invitation ? snapshot.view(peer.id) : QJsonObject{};
        if (invitation && !participant) peer.gameInvitations.insert(id);
        QJsonObject payload{{"kind", "game"}, {"now", std::max(history_->time(), clock_())}};
        if (socket == actor && !receipt.isEmpty()) payload.insert("request", receipt);
        if (invitation && !participant && !removed) payload.insert("invitation", true);
        // Do not carry adaptive Opus prediction across a change of audience.
        if (peer.relay && (peer.lastGameView.value("teamVoice").toBool() != state["teamVoice"].toBool()) &&
            (participant || peer.lastGameView.value("id") == id)) peer.relay.reset();
        const bool track = participant && snapshot.arcade() && snapshot.active() && !invitation;
        const auto& before = peer.lastGameView;
        if (track) {
            const auto delta = gameDelta(before, state);
            if (delta && delta->isEmpty() && !payload.contains("request")) continue;
            if (delta && !delta->isEmpty()) {
                payload.insert("id", id);
                payload.insert("delta", *delta);
            }
        }
        if (!payload.contains("delta")) payload.insert("state", state);
        if (!participant && !invitation) payload.insert("removed", id);
        // Only advance after the socket has accepted the complete frame.
        if (!writeChat(socket, payload)) continue;
        auto sent = peers_.find(socket);
        if (sent == peers_.end()) continue;
        if (track) sent->lastGameView = state;
        else if (sent->lastGameView.value("id") == id) sent->lastGameView = {};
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
        // The last disconnected seat uses the existing scheduler for one expiry, no simulation.
        if (game->awaitingReconnect()) {
            if (!computerDue_.contains(game.key())) computerDue_.insert(game.key(), now + 60000);
        } else if (!game->computerPending()) computerDue_.remove(game.key());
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
        if (game == hostGames_.end()) continue;
        if (game->awaitingReconnect()) {
            hostGames_.erase(game);
            emit pausedGamesChanged();
            continue;
        }
        if (!game->computerPending()) continue;
        const bool wasPlaying = game->playing();
        const auto result = game->advanceComputer(now);
        // Keep the cadence independent of publication cost. Do not replay a backlog after sleep.
        if (result.accepted && game->computerPending()) {
            const int interval = game->interval();
            const auto deadline = action.value() + interval;
            computerDue_.insert(action.key(), deadline > now ? deadline : now + interval);
        }
        if (result.changed || (!result.accepted && game->end("cancelled"))) {
            if (wasPlaying != game->playing()) broadcastRoster();
            publishGame(action.key());
        }
    }
    refreshComputerTimer();
}

void LocalChannel::endGames(const QString& identity, const QString& reason) {
    for (const auto& id : hostGames_.keys()) {
        auto game = hostGames_.find(id);
        if (game != hostGames_.end() && game->contains(identity) && game->end(reason, identity)) {
            if (reason == "left" && !game->contains(identity))
                for (auto& peer : peers_)
                    if (peer.id == identity && peer.joined && !peer.controller) peer.gameInvitations.insert(id);
            const bool parked = game->awaitingReconnect();
            if (parked) computerDue_.remove(id);
            else publishGame(id);
            refreshComputerTimer();
            if (parked) emit pausedGamesChanged();
            return; // A participant can occupy only one game.
        }
    }
}

bool LocalChannel::applyGame(Client& c, const QJsonObject& state, const QString& removed, bool invitation) {
    if (!removed.isEmpty()) {
        if (!state.isEmpty() || QUuid(removed).isNull()) return false;
        if (removed == c.gameId) {
            if (!std::any_of(c.games.cbegin(),c.games.cend(),[&](const auto& v) {
                    const auto view=v.toObject();
                    return view["id"]==removed && view["arcade"].toBool();
                })) return false;
            c.gameId.clear();
            c.pendingMotion = {};
            c.plays.clear();
        }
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
    if (id == c.gameId && (terminal || !personal)) c.pendingMotion = {};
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
        const auto previous = c.games[i].toObject();
        const auto oldPhase = previous["phase"].toString();
        if ((oldPhase == "finished" || oldPhase == "cancelled") && !terminal &&
            !(oldPhase == "cancelled" && previous["reason"] == "disconnected" && personal &&
              previous["arcade"].toBool() && previous["game"] == state["game"] && c.voice)) return false;
        if (personal && !c.plays.isEmpty() && c.plays.first()["id"] == id) {
            const auto was = previous["data"].toObject(), now = state["data"].toObject();
            if (phase != "playing" || was["phase"] != now["phase"] || was["stage"] != now["stage"] ||
                was["round"] != now["round"] || was["turn"] != now["turn"] || was["wave"] != now["wave"]) {
                c.plays.clear();
            } else if (state["round"].toInt() > c.plays.first()["round"].toInt()) {
                c.plays.removeFirst();
                if (!c.plays.isEmpty()) {
                    c.plays.first().insert("round", state["round"]);
                    if (!sendChatCommand(c,c.plays.first())) c.plays.clear();
                }
            }
        }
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
