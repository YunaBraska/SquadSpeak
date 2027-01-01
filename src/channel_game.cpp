#include "channel_game.hpp"
#include "display_name.hpp"
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSet>
#include <QUuid>
#include <algorithm>
#include <limits>
#include <utility>

namespace {
constexpr int steeringWindow = 16;
constexpr int campWidth = 7;
constexpr int pairedCampInset = 3;

// The first seven slots are the protected rank in the camp's own orientation.
// Use the same coordinates for the initial layout and a replacement's setup.
int campCell(int width, int seat, int slot) {
    const int rank = slot / campWidth, column = slot % campWidth;
    if (width == 7) return seat == 0 ? (5 - rank) * width + column : slot;
    const bool paired = width == 23;
    const int inset = paired ? pairedCampInset : (width - campWidth) / 2;
    int x = inset + column, y = width - 1 - rank;
    if (paired && seat % 2 == 0) x = width - 1 - x;
    for (int turns = paired ? seat / 2 : seat; turns; --turns) {
        const int previous = x;
        x = width - 1 - y;
        y = previous;
    }
    return y * width + x;
}

bool playerId(const QString& id) {
    return id.size() == 64 && std::all_of(id.begin(), id.end(), [](QChar c) {
        return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
    });
}
bool playerName(const QJsonValue& value) {
    if (!value.isString() || value.toString() != value.toString().trimmed()) return false;
    const auto points = value.toString().toUcs4();
    return !points.isEmpty() && points.size() <= 64 && std::none_of(points.begin(), points.end(), [](char32_t point) {
        const auto category = QChar::category(point);
        return category == QChar::Other_Control || category == QChar::Other_Format
            || category == QChar::Separator_Line || category == QChar::Separator_Paragraph;
    });
}
bool integer(const QJsonValue& value, qint64 low, qint64 high) {
    const auto number = value.toInteger(std::numeric_limits<qint64>::min());
    return value.isDouble() && number >= low && number <= high && value.toDouble() == double(number);
}
bool element(const QString& kind) { return kind == "fire" || kind == "water" || kind == "ice"; }
bool movable(const QString& kind) { return kind == "neutral" || element(kind); }
bool chooses(const QString& own, const QString& other) { return own == "neutral" || (element(own) && own == other); }
bool beats(const QString& attack, const QString& defence) {
    return (attack == "water" && defence == "fire") || (attack == "fire" && defence == "ice")
        || (attack == "ice" && defence == "water");
}
bool adjacent(int from, int to, int w = 7) {
    return std::abs(from / w - to / w) + std::abs(from % w - to % w) == 1;
}
bool hasFields(const QJsonObject& object, const QStringList& expected) {
    return std::all_of(expected.begin(), expected.end(), [&](const QString& key) { return object.contains(key); });
}
bool fields(const QJsonObject& object, QStringList expected) {
    expected.sort();
    return object.keys() == expected;
}
}

bool ChannelGame::active() const {
    return phase_ == "waiting" || phase_ == "preparing" || phase_ == "playing" || phase_ == "duel";
}

bool ChannelGame::teamVoice() const {
    // The original human seats stay fixed even if bots take over during a disconnect.
    if (!arcade_ || waiting() || !active() || arcade_->teams == arcade_->capacity) return false;
    unsigned occupied = 0;
    for (int i = 0; i < arcade_->capacity; ++i) {
        if (arcade_->computerSeats.value(i,true)) continue;
        const auto side = 1u << arcade_->sides[i];
        if (occupied & side) return true;
        occupied |= side;
    }
    return false;
}

int ChannelGame::teamOf(const QString& id) const {
    if (arcade_)
        for (int i = 0; i < players_.size(); ++i)
            if (players_[i].id == id && !arcade_->computerSeats.value(i,true)) return arcade_->sides[i];
    return -1;
}

bool ChannelGame::contains(const QString& id) const {
    return std::any_of(players_.cbegin(), players_.cend(), [&](const Player& player) { return player.id == id; });
}

bool ChannelGame::start(const QString& owner, const QString& name, qint64 now, qint64 created,
                        const QJsonObject& config) {
    if (active() || !playerId(owner) || !playerName(name) || now < 0 || created < 0 || created > 9007199254740991LL) return false;
    arcade_.reset();
    width_ = 7;
    if (!config.isEmpty()) {
        const QString game = config.value("game").toString();
        int n = config.value("capacity").toInt(), teams = config.value("teams").toInt();
        const auto options = Arcade::durations(game);
        const auto seconds = config.value("duration");
        const auto lang = config.value("language").toString("en");
        const auto mode = config.value("mode").toString("classic");
        if ((config.contains("mode") && !config["mode"].isString()) || !Arcade::modes(game).contains(mode)) return false;
        if ((!seconds.isUndefined() && !options.contains(seconds)) ||
            (!config.value("language").isUndefined() && !config.value("language").isString()) || !Arcade::supportsLanguage(lang))
            return false;
        for (auto k : config.keys())
            if (k != "game" && k != "capacity" && k != "teams" && k != "duration" && k != "language" && k != "rematchOf" && k != "mode") return false;
        const auto rematch = config.value("rematchOf").toString();
        if (config.contains("rematchOf") && (QUuid(rematch).isNull() || rematch.size() != 36)) return false;
        auto& a = arcade_.emplace();
        a.game = game;
        // Choose a fresh arena objective once the final teams are known.
        a.mode = game == "neon" && !config.contains("mode") ? QString{} : mode;
        if (!a.arrangeSeats(n, teams)) {
            arcade_.reset();
            return false;
        }
        a.rematchOf = rematch;
        a.duration = seconds.toInt();
        a.language = lang;
    }
    random_ = seed_ ? QRandomGenerator(*seed_) : QRandomGenerator::securelySeeded();
    id_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
    phase_ = "waiting"; reason_.clear(); winner_.clear(); round_ = 1; turn_ = -1;
    duelFrom_ = -1; duelTo_ = -1; lastBattle_ = {}; board_ = {};
    created_ = created;
    creator_ = owner;
    players_ = {{owner, name}};
    if (arcade_ && arcade_->game=="evac") {
        players_[0].role=Arcade::specialistRoles().first();
        players_[0].roleRound=round_;
    }
    if (!arcade_) {
        board_.resize(42);
        for (int i = 0; i < campWidth * 2; ++i) board_[campCell(width_, 0, i)] = {0, "neutral", false};
    }
    return true;
}

ChannelGame::Result ChannelGame::act(const QString& id, int round, const QString& sender,
        const QString& name, const QString& action, const QJsonObject& selection, qint64 now) {
    if (!active() || id != id_ || now < 0) return {};
    auto player = std::find_if(players_.begin(), players_.end(), [&](const Player& p) { return p.id == sender; });
    if (arcade_) {
        if (phase_ == "waiting" && action != "leave") {
            // Joining claims a free seat in this lobby, never a particular seat
            // from the invitation. Edits and launch must match the current layout.
            const bool staleRole = arcade_->game=="evac" && action=="role" && player!=players_.end() &&
                round>0 && round<round_ && round>=player->roleRound;
            if (round != round_ && !(action == "join" && round > 0 && round < round_) && !staleRole) return {};
            return lobby(sender, name, action, selection);
        }
        if (action == "join" || action == "computer" || player == players_.end()) return {};
        if (action == "play" && phase_ == "playing" &&
            (round == player->serial ||
             (streaming() && round > 0 && round < player->serial && player->serial - round <= steeringWindow)) &&
            arcade_->game != "elements") {
            if (!arcade_->act(int(player - players_.begin()), selection)) {
                // A code can be retried on this turn. Never reveal which symbol failed.
                if (arcade_->game == "echo" && arcade_->mode == "radio" && selection["op"] == "solve")
                    return {false, false, QStringLiteral("×  %1  ↻").arg(QCoreApplication::translate("ArcadeInfo", "Radio code"))};
                return {};
            }
            ++player->serial;
            finishArcade();
            return {true, true};
        }
        if (action != "leave" && arcade_->game != "elements") return {};
    }
    if (action == "computer") {
        if (sender != players_.front().id || phase_ != "waiting" || players_.size() != 1
            || round != round_ || !selection.isEmpty()) return {};
        players_.push_back({"computer", "Computer"});
        for (int i = 0; i < campWidth * 2; ++i) board_[campCell(width_, 1, i)] = {1, "neutral", false};
        phase_ = "preparing";
        return {true, true};
    }
    if (action == "join") {
        if (!selection.isEmpty()) return {};
        if (player != players_.end()) return {true, false};
        if (players_.size() == 2 || phase_ != "waiting" || !playerId(sender) || !playerName(name)) return {};
        players_.push_back({sender, name});
        for (int i = 0; i < campWidth * 2; ++i) board_[campCell(width_, 1, i)] = {1, "neutral", false};
        phase_ = "preparing";
        return {true, true};
    }
    if (player == players_.end()) return {};
    const auto who = int(player - players_.begin());
    if (action == "leave") return selection.isEmpty() ? Result{true, end("left", sender)} : Result{};
    if (action == "setup") {
        if ((phase_ != "waiting" && phase_ != "preparing") || !fields(selection, {"core", "trap"}) ||
            !integer(selection.value("core"), 0, board_.size() - 1) ||
            !integer(selection.value("trap"), 0, board_.size() - 1))
            return {};
        const auto core = selection.value("core").toInt(), trap = selection.value("trap").toInt();
        if (core == trap || board_[core].owner != who || board_[trap].owner != who) return {};
        if (player->core == core && player->trap == trap) return {true, false};
        if (player->core >= 0) return {};
        board_[core].kind = "core";
        board_[trap].kind = "trap";
        player->core = core; player->trap = trap;
        if (players_.size() >= 2 &&
            std::all_of(players_.begin(), players_.end(), [](const Player& p) { return p.core >= 0; })) {
            phase_ = "playing";
            turn_ = int(random_.bounded(int(players_.size())));
        }
        return {true, true};
    }
    if (round != round_) return {};
    int from = -1, to = -1;
    if (action == "move") {
        if (phase_ != "playing" || turn_ != who || !fields(selection, {"from", "to"}) ||
            !integer(selection.value("from"), 0, board_.size() - 1) ||
            !integer(selection.value("to"), 0, board_.size() - 1))
            return {};
        from = selection.value("from").toInt(); to = selection.value("to").toInt();
        if (!canMove(who, from, to)) return {};
        ++player->moves;
        if (board_[to].owner < 0) {
            board_[to] = board_[from]; board_[from] = {};
            advanceElementsTurn(who);
            if (round_ == std::numeric_limits<int>::max()) end("cancelled");
            else ++round_;
            return {true, true};
        }
        board_[from].revealed = true; board_[to].revealed = true;
    } else if (action == "choose") {
        if (phase_ != "duel" || !fields(selection, {"choice"}) || !selection.value("choice").isString()
            || !element(selection.value("choice").toString())) return {};
        from = duelFrom_; to = duelTo_;
        const bool attackChooses = chooses(board_[from].kind, board_[to].kind);
        const bool defenceChooses = chooses(board_[to].kind, board_[from].kind);
        if (board_[from].owner != who && board_[to].owner != who) return {};
        if (!(board_[from].owner == who ? attackChooses : defenceChooses)) return {};
        const auto choice = selection.value("choice").toString();
        if (!player->choice.isEmpty()) return {player->choice == choice, false};
        player->choice = choice;
        if ((attackChooses && players_[board_[from].owner].choice.isEmpty())
            || (defenceChooses && players_[board_[to].owner].choice.isEmpty())) return {true, true};
        if (attackChooses) board_[from].kind = players_[board_[from].owner].choice;
        if (defenceChooses) board_[to].kind = players_[board_[to].owner].choice;
        for (auto& p : players_) p.choice.clear();
    } else return {};

    const auto attacker = board_[from].owner, defender = board_[to].owner;
    const auto attack = board_[from].kind, defence = board_[to].kind;
    QString effect, battleWinner;
    if (movable(defence) && (attack == "neutral" || defence == "neutral" || attack == defence)) {
        effect = attack == "neutral" || defence == "neutral" ? "choose" : "tie";
        phase_ = "duel"; duelFrom_ = from; duelTo_ = to;
    } else {
        const bool attackerWins = defence == "core" || (defence != "trap" && beats(attack, defence));
        ++players_[attackerWins ? attacker : defender].defeated;
        battleWinner = players_[attackerWins ? attacker : defender].id;
        const auto survivor = attackerWins ? attack : defence;
        effect = defence == "core" ? "capture" : defence == "trap" ? "trap"
            : survivor == "water" ? "extinguish" : survivor == "fire" ? "melt" : "freeze";
        if (attackerWins) board_[to] = board_[from];
        board_[from] = {};
        phase_ = "playing"; duelFrom_ = -1; duelTo_ = -1;
        const int loser = attackerWins ? defender : attacker;
        if (defence == "core" || std::none_of(board_.cbegin(), board_.cend(), [&](const Piece& p) {
                return p.owner == loser && movable(p.kind);
            }))
            eliminate(loser, attackerWins ? attacker : defender);
        if (phase_ == "playing") advanceElementsTurn(attacker);
    }
    lastBattle_ = {{"number", round_}, {"from", from}, {"to", to}, {"attacker", players_[attacker].id},
        {"defender", players_[defender].id}, {"attack", attack}, {"defence", defence}, {"winner", battleWinner}, {"effect", effect}};
    if (action == "choose" || (effect != "tie" && effect != "choose")) {
        if (round_ == std::numeric_limits<int>::max()) end("cancelled");
        else ++round_;
    }
    return {true, true};
}

bool ChannelGame::end(const QString& reason, const QString& departingIdentity) {
    if (!active()) return false;
    if (!departingIdentity.isEmpty() && (!contains(departingIdentity) || (reason != "left" && reason != "disconnected"))) return false;
    if (arcade_ && phase_ == "waiting" && !departingIdentity.isEmpty() && creator_ != departingIdentity) {
        const auto it=std::find_if(players_.begin(),players_.end(),[&](const Player& p) { return p.id == departingIdentity; });
        // The next guest inherits the vacant team, not another player's team.
        arcade_->sides.move(it-players_.begin(),players_.size()-1);
        players_.erase(it);
        ++round_; // Reject a swap issued before the remaining seats shifted.
        return true;
    }
    if (arcade_ && phase_ != "waiting" && !departingIdentity.isEmpty()) {
        auto& a = *arcade_;
        // The last hit fixes every rank. Let it resolve with the original seats
        // even if someone closes the board or loses the connection mid-animation.
        if (const auto* loot = std::get_if<Arcade::Loot>(&a.board);
            loot && loot->alive == 1) return false;
        for (int seat = 0; seat < a.capacity; ++seat) {
            auto& p = players_[seat];
            if (p.id != departingIdentity || a.bot(seat)) continue;
            if (reason == "left" && a.nextHuman(seat) == seat) break;
            // Reserve credit only if this captain already took every harbour.
            // A successful counter-landing clears it, even if the bot wins later.
            if (auto* sea = std::get_if<Arcade::Islands>(&a.board);
                sea && reason == "disconnected" && a.scores[seat] == sea->ports.size())
                sea->defendingCaptain = seat;
            a.substitutes.insert(seat, reason == "disconnected" ? p.id : QString{});
            p.id = "bot-" + QString::number(seat);
            ++p.serial;
            if (auto* forest = std::get_if<ForestDefense>(&a.board)) forest->control(seat,true);
            if (!awaitingReconnect()) a.fillVacancies();
            return true;
        }
    }
    const bool forfeit = players_.size() == 2 && !departingIdentity.isEmpty() &&
                         (!arcade_ || (phase_ != "waiting" && arcade_->game != "echo" && arcade_->game != "evac"));
    phase_ = forfeit ? "finished" : "cancelled";
    winner_ = forfeit ? players_[players_[0].id == departingIdentity ? 1 : 0].id : QString{};
    reason_ = reason.left(64); turn_ = -1; duelFrom_ = -1; duelTo_ = -1;
    for (auto& player : players_) player.choice.clear();
    return true;
}

bool ChannelGame::resume(const QString& identity) {
    if (!active() || !arcade_ || identity.isEmpty()) return false;
    auto& a = *arcade_;
    const int seat = a.substitutes.key(identity, -1);
    if (seat < 0) return false;
    const bool thaw = awaitingReconnect();
    a.substitutes.remove(seat);
    auto& p = players_[seat];
    p.id = identity;
    // Keep an entire burst of steering samples from the previous connection out of range.
    p.serial += streaming() ? steeringWindow + 1 : 1;
    // A held direction belongs to the previous controller. Only fresh input can renew it.
    if (auto* neon = std::get_if<Arcade::Neon>(&a.board)) neon->pilots[seat].moveUntil = 0;
    if (auto* forest = std::get_if<ForestDefense>(&a.board)) forest->control(seat,false);
    if (thaw) a.fillVacancies();
    return true;
}

bool ChannelGame::computerPending() const {
    if (awaitingReconnect()) return false;
    if (arcade_ && arcade_->game != "elements") return active() && arcade_->pending();
    return botTurn() >= 0;
}

ChannelGame::Result ChannelGame::advanceComputer(qint64 now) {
    if (now < 0 || !computerPending()) return {};
    if (arcade_ && arcade_->game != "elements") {
        const auto changed = arcade_->tick();
        finishArcade();
        return {true, changed};
    }
    const auto seat = botTurn();
    const auto bot = players_[seat].id;
    const auto profile = arcade_ ? arcade_->profile(seat) : BotProfile::forSeat(seed_.value_or(QUuid(id_).data1),seat);
    // Use the same redaction as view() without building a wire snapshot per move.
    const auto visible=[&](int cell) { return board_[cell].visibleKind(board_[cell].owner==seat); };
    QString action;
    QJsonObject selection;
    if (phase_ == "preparing") {
        const int core = random_.bounded(campWidth);
        const int trap = random_.bounded(2 * campWidth - 1);
        action = "setup";
        selection = {{"core", campCell(width_, seat, core)},
                     {"trap", campCell(width_, seat, trap < core ? trap : trap + 1)}};
    } else if (phase_ == "duel") {
        const bool attacking=board_[duelFrom_].owner==seat;
        const auto fighter=visible(attacking?duelFrom_:duelTo_);
        const auto opponent=visible(attacking?duelTo_:duelFrom_);
        const QStringList elements{"fire", "water", "ice"};
        auto choice = elements[int(random_.bounded(3))];
        if (fighter == "neutral" && element(opponent))
            for (const auto& candidate : elements) if (beats(candidate, opponent)) choice = candidate;
        action = "choose"; selection = {{"choice", choice}};
    } else {
        // One distance field for the whole army. Route around gaps between
        // camps. The core is still among the hidden pieces, so chasing a
        // revealed fighter cannot pull the whole army away from its goal.
        QVector<int> distance(board_.size(), -1);
        QVector<int> frontier;
        frontier.reserve(board_.size());
        for (int i = 0; i < board_.size(); ++i) {
            const int owner = board_[i].owner;
            if (owner >= 0 && !allied(seat, owner) && visible(i) == "hidden") {
                distance[i] = 0;
                frontier.append(i);
            }
        }
        // Once we reach a legal step, expand only far enough for the
        // personality's score variation to change the decision.
        constexpr int stepCost = 6;
        const int variation = std::max(0, 5 * (2 - profile.skill));
        int lastLayer = board_.size();
        for (int i = 0; i < frontier.size(); ++i) {
            const int cell = frontier[i];
            if (distance[cell] > lastLayer) break;
            for (int next : {cell - width_, cell + width_, cell - 1, cell + 1}) {
                if (next < 0 || next >= board_.size() || !adjacent(cell, next, width_)) continue;
                if (board_[cell].owner < 0 && board_[next].owner == seat && movable(board_[next].kind))
                    lastLayer = std::min(lastLayer, distance[cell] + variation / stepCost);
                if (distance[next] >= 0 || !playable(next)) continue;
                if (board_[next].owner >= 0 && visible(next) == "trap") continue;
                distance[next] = distance[cell] + 1;
                frontier.append(next);
            }
        }
        QVector<QJsonObject> best;
        int bestScore = std::numeric_limits<int>::min();
        for (int from = 0; from < board_.size(); ++from) {
            if (board_[from].owner!=seat) continue;
            const auto kind=visible(from);
            for (const auto to : {from - width_, from + width_, from - 1, from + 1}) {
                if (!canMove(seat, from, to)) continue;
                int score = 0;
                if (board_[to].owner < 0) score = -stepCost * (distance[to] < 0 ? 2 * width_ : distance[to]);
                else {
                    const auto defence=visible(to);
                    score += defence == "trap" ? -1000 : defence == "core" ? 1000
                        : defence == "hidden" ? 35 : kind == "neutral" && element(defence) ? 80
                        : beats(kind, defence) ? 100 : beats(defence, kind) || (element(kind) && defence == "neutral") ? -100 : 20;
                    // An adjacent opponent can capture our core next turn.
                    // Give a legal defence priority over distant bait.
                    if (adjacent(to,players_[seat].core,width_) && defence!="trap" && !beats(defence,kind))
                        score += 150;
                    else if (profile.support && defence != "trap" && !beats(defence,kind)) {
                        // Positions are public. A teammate's hidden core is not.
                        for (int cell : {to-width_,to+width_,to-1,to+1}) {
                            if (cell<0 || cell>=board_.size() || !adjacent(to,cell,width_)) continue;
                            const int partner=board_[cell].owner;
                            if (partner>=0 && partner!=seat && allied(seat,partner)) {
                                score+=5*profile.support;
                                break;
                            }
                        }
                    }
                    if (defence=="hidden")
                        score += profile.style == BotProfile::Bold ? 20 : profile.style == BotProfile::Cautious ? -25 : 0;
                }
                if (variation) score += random_.bounded(1 + variation);
                if (score > bestScore) { bestScore = score; best.clear(); }
                if (score == bestScore) best.append(QJsonObject{{"from", from}, {"to", to}});
            }
        }
        if (best.isEmpty()) return {};
        action = "move";
        selection = best[int(random_.bounded(quint32(best.size())))];
    }
    return act(id_, round_, bot, "Computer", action, selection, now);
}

QJsonObject ChannelGame::view(const QString& viewer) const {
    if (id_.isEmpty()) return {};
    QJsonArray players, board;
    QString ownChoice;
    int core = -1, trap = -1;
    bool setup = false;
    int seat = -1;
    // Live points would identify the operator of an otherwise anonymous shot.
    const bool fog = arcade_ && arcade_->game == "convoy" && phase_ == "playing";
    const int viewerTeam = fog ? teamOf(viewer) : -1;
    for (qsizetype i = 0; i < players_.size(); ++i) {
        const auto& player = players_[i];
        QJsonObject entry{{"id", player.id}, {"name", player.name}, {"ready", player.core >= 0}, {"chosen", !player.choice.isEmpty()}};
        if (phase_ == "finished" && titleId() == "elements") {
            entry.insert("moves", player.moves);
            entry.insert("defeated", player.defeated);
        }
        if (player.id == "computer") entry.insert("computer", true);
        if (arcade_) {
            if (player.id == viewer) seat = int(i);
            entry.insert("computer", player.id.startsWith("bot-"));
            // Credit the reserved seat in the results without returning control
            // of the rematch to a disconnected player.
            if (phase_ == "finished" && !winner_.isEmpty() && arcade_->substitutes.value(int(i)) == winner_) {
                entry.insert("id", winner_);
                entry.insert("computer", false);
            } else if (arcade_->substitutes.contains(int(i)))
                entry.insert("name", "#" + player.name.left(63).trimmed());
            entry.insert("team", arcade_->sides[i]);
            if (arcade_->game == "evac") entry.insert("role", player.role);
            entry.insert("score",
                         fog && arcade_->sides[i] != viewerTeam ? 0 : arcade_->game == "elements"
                             ? int(std::count_if(board_.begin(), board_.end(), [&](auto& p) { return p.owner == i; }))
                             : arcade_->scores.value(i));
        }
        players.append(entry);
        if (player.id == viewer) {
            ownChoice = player.choice; setup = player.core >= 0;
            if (setup) {
                if (board_[player.core].owner == i && board_[player.core].kind == "core") core = player.core;
                trap = player.trap;
            }
        }
    }
    for (const auto& piece : board_) {
        if (piece.owner < 0) board.append(playable(int(board.size())) ? QJsonObject{} : QJsonObject{{"void", true}});
        else board.append(QJsonObject{{"owner", players_[piece.owner].id},
            {"kind", piece.visibleKind(players_[piece.owner].id==viewer)}, {"revealed", piece.revealed}});
    }
    const QJsonObject duel = phase_ == "duel" ? QJsonObject{{"from", duelFrom_}, {"to", duelTo_}} : QJsonObject{};
    QJsonObject result{{"id", id_},
                       {"game", "elements"},
                       {"phase", phase_},
                       {"created", created_},
                       {"owner", arcade_ ? creator_ : players_.front().id},
                       {"players", players},
                       {"capacity", 2},
                       {"round", round_},
                       {"choice", ownChoice},
                       {"winner", winner_},
                       {"reason", reason_},
                       {"board", board},
                       {"turn", turn_ >= 0 ? players_[turn_].id : QString{}},
                       {"core", core},
                       {"trap", trap},
                       {"setup", setup},
                       {"duel", duel},
                       {"lastBattle", lastBattle_}};
    if (arcade_) {
        auto& a = *arcade_;
        if (!a.substitutes.isEmpty() && !contains(creator_)) {
            const int lead=a.nextHuman(-1);
            if (lead>=0) result.insert("owner",players_[lead].id);
        }
        result.insert("arcade", true);
        result.insert("game", a.game);
        result.insert("capacity", a.capacity);
        result.insert("teams", a.teams);
        if (seat >= 0 && teamVoice()) result.insert("teamVoice", true);
        result.insert("width", width_);
        result.insert("language", a.language);
        if (!a.mode.isEmpty() && a.mode != "classic") result.insert("mode", a.mode);
        const bool preview = phase_ == "waiting" || phase_ == "cancelled";
        const int seconds = preview && !a.duration ? a.roundSeconds() : a.duration;
        if (seconds) result.insert("duration", seconds);
        if (!a.rematchOf.isEmpty() && phase_ == "waiting") result.insert("rematchOf", a.rematchOf);
        result.insert("sides", QJsonArray::fromVariantList(QVariant::fromValue(a.sides).toList()));
        result.insert("data", a.view(seat));
        if (a.humans && seat >= 0 && a.game != "elements") result.insert("round", players_[seat].serial);
    }
    return result;
}

bool ChannelGame::validView(const QJsonObject& state) {
    if (state.value("arcade").toBool()) {
        const auto list = state.value("players").toArray(), sides = state.value("sides").toArray();
        const int n = state.value("capacity").toInt(), teams = state.value("teams").toInt(),
                  w = state.value("width").toInt();
        const auto phase = state.value("phase").toString();
        if (state.contains("teamVoice") && (!state.value("teamVoice").toBool() ||
            (phase != "playing" && phase != "preparing" && phase != "duel"))) return false;
        constexpr qsizetype maxViewBytes = 48 * 1024;
        const auto bytes = [](const QJsonObject& object) {
            return QJsonDocument(object).toJson(QJsonDocument::Compact).size();
        };
        if (state["game"] == "forest") {
            // Arcade validates the forest payload against its own smaller limit.
            // Count it again only if the envelope could put us over budget.
            auto envelope = state;
            envelope.insert("data", QJsonObject{});
            if (bytes(envelope) + ForestDefense::maxStateBytes > maxViewBytes && bytes(state) > maxViewBytes)
                return false;
        } else if (bytes(state) > maxViewBytes) return false;
        if (!Arcade::valid(state) ||
            QUuid(state.value("id").toString()).isNull() || !integer(state.value("created"), 0, 9007199254740991LL) ||
            !integer(state.value("round"), 1, 2147483647) || list.isEmpty() || list.size() > n || sides.size() != n ||
            (phase != "waiting" && phase != "cancelled" && list.size() != n) ||
            (phase != "waiting" && phase != "cancelled" && phase != "finished" && phase != "playing" &&
             !(state.value("game") == "elements" && (phase == "duel" || phase == "preparing"))))
            return false;
        for (auto team : sides)
            if (!integer(team, 0, teams - 1)) return false;
        QSet<QString> ids;
        for (int i = 0; i < list.size(); ++i) {
            const auto p = list.at(i).toObject();
            const auto id = p.value("id").toString();
            if (phase=="finished" && state["game"]=="elements" &&
                (!integer(p["moves"],0,2147483647) || !integer(p["defeated"],0,2147483647))) return false;
            if (state["game"]=="evac" && (!p["role"].isString() ||
                !Arcade::specialistRoles().contains(p["role"].toString()))) return false;
            if (ids.contains(id) || !p.value("computer").isBool() || !playerName(p.value("name")) ||
                p.value("team") != sides.at(i) || !integer(p.value("score"), 0, 2147483647) ||
                (p.value("computer").toBool() ? (phase == "waiting" || id != "bot-" + QString::number(i))
                                              : !playerId(id)))
                return false;
            ids.insert(id);
        }
        auto lead = std::find_if(list.cbegin(),list.cend(),[](const auto& p) { return !p.toObject()["computer"].toBool(); });
        if (lead==list.cend() || !std::any_of(list.cbegin(),list.cend(),[&](const QJsonValue& p) {
                return !p.toObject()["computer"].toBool() && p.toObject()["id"] == state["owner"];
            })) return false;
        for (const auto* key : {"winner", "turn"})
            if (!state.value(key).isString() ||
                (!state.value(key).toString().isEmpty() && !ids.contains(state.value(key).toString())))
                return false;
        const auto board = state.value("board").toArray();
        if (!state.value("board").isArray()) return false;
        if (state.value("game") != "elements" || phase == "waiting" || (phase == "cancelled" && board.isEmpty()))
            return board.isEmpty();
        if (w != (n == 2 ? 7 : n == 4 ? 11 : 23) || board.size() != (n == 2 ? 42 : w * w)) return false;
        for (auto item : board) {
            const auto p = item.toObject();
            const auto k = p.value("kind").toString();
            if (!item.isObject() || (!p.isEmpty() && !p.value("void").toBool() &&
                                     (!ids.contains(p.value("owner").toString()) ||
                                      (!movable(k) && k != "hidden" && k != "trap" && k != "core"))))
                return false;
        }
        if (phase == "duel")
            for (auto key : {"from", "to"})
                if (!integer(state.value("duel").toObject().value(key), 0, board.size() - 1)) return false;
        return true;
    }
    if (QJsonDocument(state).toJson(QJsonDocument::Compact).size() > 16 * 1024
        || !hasFields(state, {"id", "game", "phase", "created", "owner", "players", "capacity", "round", "choice", "winner", "reason", "board", "turn", "core", "trap", "setup", "duel", "lastBattle"})
        || !state.value("id").isString() || QUuid(state.value("id").toString()).isNull() || state.value("game") != "elements"
        || !integer(state.value("created"), 0, 9007199254740991LL) || !integer(state.value("round"), 1, std::numeric_limits<int>::max())
        || !integer(state.value("capacity"), 2, 2)
        || !state.value("setup").isBool() || !integer(state.value("core"), -1, 41) || !integer(state.value("trap"), -1, 41)
        || !state.value("players").isArray() || !state.value("board").isArray()
        || !state.value("duel").isObject() || !state.value("lastBattle").isObject()) return false;
    for (const auto* key : {"phase", "owner", "choice", "winner", "reason", "turn"}) if (!state.value(key).isString()) return false;
    const auto phase = state.value("phase").toString();
    const auto reason = state.value("reason").toString();
    const bool forfeit = phase == "finished" && (reason == "left" || reason == "disconnected");
    const auto players = state.value("players").toArray();
    const bool preparation = phase == "waiting" || phase == "preparing";
    const bool terminal = phase == "finished" || phase == "cancelled";
    if ((!preparation && !terminal && phase != "playing" && phase != "duel") || players.isEmpty() || players.size() > 2
        || (phase == "waiting" && players.size() != 1) || (phase != "waiting" && phase != "cancelled" && players.size() != 2)) return false;
    QStringList ids;
    int chosen = 0, ready = 0;
    for (const auto& value : players) {
        const auto player = value.toObject();
        const auto id = player.value("id").toString();
        const bool computer = player.value("computer").toBool();
        if (!value.isObject() || !hasFields(player, {"id", "name", "ready", "chosen"})
            || (player.contains("computer") && !player.value("computer").isBool())
            || (computer ? id != "computer" || ids.size() != 1 : !playerId(id)) || ids.contains(id)
            || !playerName(player.value("name")) || !player.value("ready").isBool() || !player.value("chosen").isBool()
            || ((phase == "playing" || phase == "duel" || (phase == "finished" && !forfeit)) && !player.value("ready").toBool())) return false;
        ids.append(id);
        if (player.value("chosen").toBool()) ++chosen;
        if (player.value("ready").toBool()) ++ready;
    }
    if (state.value("owner") != ids.front() || chosen > 1 || (chosen && phase != "duel")
        || (phase == "preparing" && ready == 2)
        || (forfeit && ready < 2 && (state.value("round") != 1 || !state.value("lastBattle").toObject().isEmpty()))) return false;
    const auto winner = state.value("winner").toString(), turn = state.value("turn").toString(), choice = state.value("choice").toString();
    if ((phase == "finished" ? !ids.contains(winner) : !winner.isEmpty())
        || ((phase == "playing" || phase == "duel") ? !ids.contains(turn) : !turn.isEmpty())
        || (phase != "cancelled" && !forfeit && !reason.isEmpty()) || reason.size() > 64
        || (!choice.isEmpty() && (phase != "duel" || !element(choice) || !chosen))) return false;
    const auto board = state.value("board").toArray();
    if (board.size() != 42) return false;
    const bool initial = preparation || (forfeit && ready < 2);
    std::array<int, 2> counts{}, cores{}, traps{}, hidden{};
    for (int i = 0; i < 42; ++i) {
        if (!board[i].isObject()) return false;
        const auto piece = board[i].toObject();
        if (piece.isEmpty()) continue;
        const auto who = ids.indexOf(piece.value("owner").toString());
        const auto kind = piece.value("kind").toString();
        if (!hasFields(piece, {"owner", "kind", "revealed"}) || who < 0 || !piece.value("revealed").isBool()
            || (!movable(kind) && kind != "hidden" && kind != "core" && kind != "trap")
            || (kind == "hidden" && piece.value("revealed").toBool()) || ++counts[who] > 14) return false;
        if (kind == "core" && ++cores[who] > 1) return false;
        if (kind == "trap" && ++traps[who] > 1) return false;
        if (kind == "hidden") ++hidden[who];
        const bool home = who == 0 ? i >= 28 : i < 14;
        if (((kind == "core" || kind == "trap") && !home)
            || (initial && (!home || piece.value("revealed").toBool() || element(kind)))) return false;
    }
    for (int i = 0; i < ids.size(); ++i) {
        if (counts[i] < 1 || (initial && counts[i] != 14)) return false;
        const bool prepared = players[i].toObject().value("ready").toBool();
        if (initial && ((!prepared && (cores[i] || traps[i]))
            || (prepared && hidden[i] == 0 && (cores[i] != 1 || traps[i] != 1)))) return false;
    }
    const auto core = state.value("core").toInt(), trap = state.value("trap").toInt();
    if (!state.value("setup").toBool()) {
        if (core != -1 || trap != -1 || !choice.isEmpty()) return false;
    } else {
        if (trap < 0 || core == trap || (core < 0 && (phase != "finished" || forfeit))) return false;
        const auto own = board[trap].toObject().value("owner").toString();
        if (board[trap].toObject().value("kind") != "trap" || !ids.contains(own)
            || (core >= 0 && (board[core].toObject().value("kind") != "core" || board[core].toObject().value("owner") != own))) return false;
        const auto player = players[ids.indexOf(own)].toObject();
        if (!player.value("ready").toBool() || (!choice.isEmpty() && !player.value("chosen").toBool())) return false;
    }
    const auto duel = state.value("duel").toObject();
    if (phase == "duel") {
        if (!hasFields(duel, {"from", "to"}) || !integer(duel.value("from"), 0, 41) || !integer(duel.value("to"), 0, 41)) return false;
        const auto from = duel.value("from").toInt(), to = duel.value("to").toInt();
        const auto a = board[from].toObject(), b = board[to].toObject();
        if (!adjacent(from, to) || a.value("owner") != turn || a.value("owner") == b.value("owner")
            || !movable(a.value("kind").toString()) || !movable(b.value("kind").toString())
            || (!chooses(a.value("kind").toString(), b.value("kind").toString())
                && !chooses(b.value("kind").toString(), a.value("kind").toString()))
            || !a.value("revealed").toBool() || !b.value("revealed").toBool()) return false;
        int eligible = 0;
        for (const auto& value : players) {
            const auto p = value.toObject();
            const bool attacking = p.value("id") == a.value("owner");
            const bool required = chooses((attacking ? a : b).value("kind").toString(), (attacking ? b : a).value("kind").toString());
            if (required) ++eligible;
            else if (p.value("chosen").toBool()) return false;
        }
        if (chosen >= eligible) return false;
    } else if (!duel.isEmpty()) return false;
    const auto battle = state.value("lastBattle").toObject();
    if (battle.isEmpty()) return phase != "duel" && (phase != "finished" || forfeit);
    if (!hasFields(battle, {"number", "from", "to", "attacker", "defender", "attack", "defence", "winner", "effect"})
        || !integer(battle.value("number"), 1, state.value("round").toInt()) || !integer(battle.value("from"), 0, 41)
        || !integer(battle.value("to"), 0, 41) || !adjacent(battle.value("from").toInt(), battle.value("to").toInt())) return false;
    for (const auto* key : {"attacker", "defender", "attack", "defence", "winner", "effect"}) if (!battle.value(key).isString()) return false;
    const auto attacker = battle.value("attacker").toString(), defender = battle.value("defender").toString();
    const auto attack = battle.value("attack").toString(), defence = battle.value("defence").toString();
    if (!ids.contains(attacker) || !ids.contains(defender) || attacker == defender || !movable(attack)
        || (!movable(defence) && defence != "core" && defence != "trap") || (forfeit && defence == "core")) return false;
    const bool attackWins = defence == "core" || (defence != "trap" && beats(attack, defence));
    const bool pending = movable(defence) && (attack == "neutral" || defence == "neutral" || attack == defence);
    const auto expectedWinner = pending ? QString{} : attackWins ? attacker : defender;
    const auto surviving = attackWins ? attack : defence;
    const auto effect = pending ? (attack == "neutral" || defence == "neutral" ? QString("choose") : QString("tie"))
        : defence == "core" ? QString("capture") : defence == "trap" ? QString("trap")
        : surviving == "water" ? QString("extinguish") : surviving == "fire" ? QString("melt") : QString("freeze");
    if (phase == "finished" && !forfeit && winner != expectedWinner) {
        // A trap can win the last battle for a player who is blocked next.
        const auto target = board[battle["to"].toInt()].toObject();
        if (defence != "trap" || winner != attacker || counts[0] < 3 || counts[1] < 3
            || battle["number"].toInt() != state["round"].toInt() - 1
            || !board[battle["from"].toInt()].toObject().isEmpty()
            || target["owner"] != defender || target["kind"] != "trap" || !target["revealed"].toBool()) return false;
    }
    if (phase == "finished" && !forfeit && defence != "core") {
        const auto loser = winner == ids[0] ? 1 : 0;
        // A redacted board can prove that a claimed blockade is impossible
        // without ever exposing the private core or trap to the other player.
        int immobile = 2 - cores[loser] - traps[loser];
        for (int i = 0; i < board.size(); ++i) {
            const auto p = board[i].toObject();
            if (p["owner"] != ids[loser] || p["kind"] == "core" || p["kind"] == "trap") continue;
            for (int j : {i - 7, i + 7, i - 1, i + 1}) {
                if (j < 0 || j >= board.size() || !adjacent(i, j) || board[j].toObject()["owner"] == ids[loser]) continue;
                if (p["kind"] != "hidden" || (loser == 0 ? i < 28 : i >= 14) || --immobile < 0) return false;
                break;
            }
        }
    }
    return battle.value("winner") == expectedWinner && battle.value("effect") == effect
        && (!pending || ((phase == "duel" || phase == "cancelled" || forfeit)
            && attack == board[battle.value("from").toInt()].toObject().value("kind")
            && defence == board[battle.value("to").toInt()].toObject().value("kind")
            && attacker == board[battle.value("from").toInt()].toObject().value("owner")
            && defender == board[battle.value("to").toInt()].toObject().value("owner")
            && board[battle.value("from").toInt()].toObject().value("revealed").toBool()
            && board[battle.value("to").toInt()].toObject().value("revealed").toBool()))
        && (phase != "duel" || (pending && battle.value("from") == duel.value("from") && battle.value("to") == duel.value("to")));
}

bool ChannelGame::canMove(int seat, int from, int to) const {
    // The target's allegiance is public. Its hidden role never affects legality.
    return board_[from].owner == seat && movable(board_[from].kind) && playable(to)
        && adjacent(from, to, width_) && !allied(board_[to].owner, seat);
}

void ChannelGame::eliminate(int seat, int victor) {
    if (players_.size() > 2) {
        for (auto& piece : board_)
            if (piece.owner == seat) piece = {};
        players_[seat].core = players_[seat].trap = -1;
        for (int i = 0; i < players_.size(); ++i)
            if (players_[i].core >= 0 && !allied(i, victor)) return;
    }
    phase_ = "finished";
    winner_ = players_[victor].id;
    turn_ = -1;
}

void ChannelGame::advanceElementsTurn(int after) {
    turn_ = after;
    while (phase_ == "playing") {
        turn_ = (turn_ + 1) % players_.size();
        if (players_[turn_].core < 0) continue;
        for (int from = 0; from < board_.size(); ++from)
            for (int to : {from - width_, from + width_, from - 1, from + 1})
                if (canMove(turn_, from, to)) return;
        // A blocked seat drops out on its turn. Allies may have freed it in the meantime.
        for (int i = 0; i < players_.size(); ++i) {
            if (players_[i].core < 0 || allied(turn_, i)) continue;
            eliminate(turn_, i);
            break;
        }
    }
}

bool ChannelGame::playable(int cell) const {
    if (cell < 0 || cell >= board_.size()) return false;
    if (width_ == 7) return true;
    const auto x = std::min(cell % width_, width_ - 1 - cell % width_);
    const auto y = std::min(cell / width_, width_ - 1 - cell / width_);
    if (width_ == 11) return x >= 2 || y >= 2;
    // The two outer ranks are playable only inside the eight starting camps.
    const int along = std::max(x, y);
    return std::min(x, y) >= 2 || (along >= pairedCampInset && along < pairedCampInset + campWidth);
}

bool ChannelGame::allied(int a, int b) const {
    return a >= 0 && b >= 0 && (a == b || (arcade_ && arcade_->sides[a] == arcade_->sides[b]));
}

ChannelGame::Result ChannelGame::lobby(const QString& sender, const QString& name, const QString& action,
                                       const QJsonObject& input) {
    auto& a = *arcade_;
    if (action == "join") {
        if (!input.isEmpty() || !playerId(sender) || !playerName(name) || players_.size() >= a.capacity ||
            contains(sender))
            return {};
        players_.append(Player{sender, name});
        if (a.game=="evac") {
            players_.last().role=Arcade::specialistRoles()[(players_.size()-1)%Arcade::specialistRoles().size()];
            players_.last().roleRound=round_;
        }
        return {true, true};
    }
    if (a.game == "evac" && action == "role" && fields(input,{"role"})) {
        const auto& roles=Arcade::specialistRoles();
        const auto player=std::find_if(players_.begin(),players_.end(),[&](const Player& p){return p.id==sender;});
        if (player==players_.end() || !input["role"].isString() || !roles.contains(input["role"].toString())) return {};
        player->role=input["role"].toString();
        player->roleRound=++round_;
        return {true,true};
    }
    if (creator_ != sender) return {};
    if (action == "resize" && input.size() == 1) {
        const bool party = a.game == "word" || a.game == "draw";
        if (input.contains("mode")) {
            const auto mode = input["mode"].toString();
            if (a.game == "neon" || !Arcade::modes(a.game).contains(mode)) return {};
            a.mode = mode;
            if (a.game == "trail") a.arrangeSeats(a.capacity, a.capacity);
        } else if (party && input.contains("language")) {
            const auto code = input.value("language").toString();
            if (!Arcade::supportsLanguage(code)) return {};
            a.language = code;
        } else {
            const bool resizing = input.contains("capacity");
            if (!resizing && (!input.contains("teams") || !Arcade::selectableTeams(a.game))) return {};
            const int n = resizing ? input.value("capacity").toInt() : a.capacity;
            if (n < players_.size() || n > Arcade::maxSeats) return {};
            const int teams = !resizing ? input.value("teams").toInt()
                              : Arcade::teamCount(a.game,n,a.teams,a.neonSolo);
            if (!a.arrangeSeats(n, teams)) return {};
        }
        ++round_;
        return {true, true};
    }
    if (action == "team" && a.teams > 1 && a.teams < a.capacity && fields(input, {"slot","with"}) &&
        integer(input.value("slot"), 0, players_.size()-1) && integer(input.value("with"), 0, a.capacity-1)) {
        const int from=input["slot"].toInt(), to=input["with"].toInt();
        if (from==to) return {};
        if (to < players_.size()) std::swap(players_[from],players_[to]);
        else {
            if (a.sides[from]==a.sides[to]) return {};
            a.sides.swapItemsAt(from,to);
        }
        ++round_;
        return {true,true};
    }
    if (action == "team" && a.game == "neon" && a.teams < a.capacity && fields(input, {"slot"}) &&
        integer(input.value("slot"), 0, a.capacity - 1)) {
        auto& team = a.sides[input.value("slot").toInt()];
        team = (team + 1) % a.teams;
        ++round_;
        return {true, true};
    }
    if (action != "launch" || !input.isEmpty()) return {};
    for (int i = 0; i < a.teams; ++i)
        if (!a.sides.contains(i)) return {};
    // Board coordinates alternate by team. Keep lobby participants compact
    // until launch, then put each in a real seat on the requested side.
    // Neon supports custom side sizes and uses its side array directly.
    QVector<bool> computers(a.capacity,true);
    QVector<Player> seats(a.capacity);
    for (int i=0;i<players_.size();++i) {
        int seat=i;
        if (a.game!="neon") {
            seat=a.sides[i];
            while (seat<a.capacity && !computers[seat]) seat+=a.teams;
            if (seat>=a.capacity) return {};
        }
        seats[seat]=players_[i];
        computers[seat]=false;
    }
    if (a.game!="neon")
        for (int i=0;i<a.capacity;++i) a.sides[i]=i%a.teams;
    // Compact labels show only the animal. Reserve human names before filling empty seats.
    QSet<QString> usedNouns;
    for (const auto& player : std::as_const(players_))
        usedNouns.insert(player.name.section(' ', -1).toCaseFolded());
    for (int i=0;i<a.capacity;++i) {
        if (!computers[i]) continue;
        const auto id = QStringLiteral("bot-%1").arg(i);
        QString label;
        do label = "#" + displayNameSuggestion(false, usedNouns);
        while (std::any_of(seats.cbegin(), seats.cend(), [&](const Player& p) { return p.name == label; }));
        usedNouns.insert(label.section(' ', -1).toCaseFolded());
        seats[i]=Player{id, label};
    }
    if (a.game=="evac") {
        const auto& roles=Arcade::specialistRoles();
        // Preserve human choices, even duplicates. Complete the squad before
        // assigning a second bot to a role. Stable order breaks ties.
        QVector<int> counts(roles.size());
        for (const auto& seat:seats) {
            const auto index=roles.indexOf(seat.role);
            if (index>=0) ++counts[index];
        }
        a.roles.clear();
        for (int i=0;i<a.capacity;++i) {
            if (computers[i]) {
                const auto least=std::min_element(counts.begin(),counts.end());
                seats[i].role=roles[least-counts.begin()];
                ++*least;
            }
            a.roles.append(seats[i].role);
        }
    }
    players_=std::move(seats);
    const auto seed = random_.generate();
    if (a.game == "neon" && a.mode.isEmpty()) {
        auto choices = Arcade::modes(a.game);
        // Rescue needs a teammate to revive on every side.
        for (int team=0;team<a.teams;++team)
            if (a.sides.count(team)<2) { choices.removeOne("rescue"); break; }
        a.mode = choices.at(BotProfile::mix(seed) % choices.size());
    }
    a.launch(computers, seed);
    phase_ = "playing";
    if (a.game == "elements") {
        phase_ = "preparing";
        width_ = a.capacity == 2 ? 7 : a.capacity == 4 ? 11 : 23;
        board_.resize(width_ == 7 ? 42 : width_ * width_);
        for (int seat = 0; seat < a.capacity; ++seat)
            for (int i = 0; i < 2 * campWidth; ++i)
                board_[campCell(width_, seat, i)] = {seat, "neutral", false};
    }
    return {true, true};
}

void ChannelGame::finishArcade() {
    // Movement and shots from the previous view can still be in flight.
    // Invalidate only the affected seats, including losses caused by bots.
    if (auto* arena = std::get_if<Arcade::Neon>(&arcade_->board); arena && arena->resetControls) {
        const auto reset = std::exchange(arena->resetControls, 0u);
        for (int i = 0; i < players_.size(); ++i)
            if (reset & (1u << i)) players_[i].serial += steeringWindow + 1;
    }
    if (!arcade_->finished) return;
    phase_ = "finished";
    if (arcade_->winner >= 0) {
        const int victor = (arcade_->game == "echo" || arcade_->game == "evac") ? arcade_->nextHuman(-1) : arcade_->winner;
        if (victor >= 0 && victor < players_.size()) winner_ = players_[victor].id;
        if (const auto* sea = std::get_if<Arcade::Islands>(&arcade_->board);
            sea && sea->defendingCaptain == victor && !arcade_->substitutes.value(victor).isEmpty())
            winner_ = arcade_->substitutes.value(victor);
    }
}

int ChannelGame::interval() const {
    if (!arcade_ || arcade_->game == "elements") return phase_ == "preparing" && arcade_ ? 280 : 1450;
    if (arcade_->game == "storm" || arcade_->game == "frontier") return 200;
    if (arcade_->game == "convoy" || arcade_->game == "relic") return 1000;
    if (arcade_->game == "echo" || arcade_->game == "funken") return 1250;
    return 100;
}

int ChannelGame::botTurn() const {
    if (!active() || phase_ == "waiting") return -1;
    for (int i = 0; i < players_.size(); ++i) {
        if (arcade_ && !arcade_->bot(i)) continue;
        const auto& p = players_[i];
        if (!arcade_ && p.id != "computer") continue;
        if (phase_ == "preparing" && p.core < 0) return i;
        if (phase_ == "playing" && turn_ == i) return i;
        if (phase_ != "duel" || !p.choice.isEmpty()) continue;
        const auto& from = board_[duelFrom_];
        const auto& to = board_[duelTo_];
        if ((from.owner == i && chooses(from.kind, to.kind)) || (to.owner == i && chooses(to.kind, from.kind)))
            return i;
    }
    return -1;
}
