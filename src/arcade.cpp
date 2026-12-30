#include "arcade.hpp"
#include <QJsonDocument>
#include <algorithm>
#include <cmath>

// Menu order, local board and negotiated rules share one registration.
// Only incompatibility with a released state or action changes a title's revision.
const QList<Arcade::Title>& Arcade::titles() {
    static const QList<Title> all{
        {"cloud","Cloud"}, {"forest","Forest"}, {"islands","Island"}, {"loot","Loot"},
        {"trail","Trail",1,{90,150,240},{"loops","territory","shed","baton","bounty","symbiosis"}},
        {"neon","Neon",1,{120,180,240},{"core","escort","control","rescue"}},
        {"elements","Elements"}, {"relic","Relic"},
        {"word","Party",1,{60,90,120},{"hints"}}, {"draw","Party",1,{30,45,60},{"relay","flip"}},
        {"storm","Storm"}, {"echo","Echo",1,{},{"radio"}}, {"frontier","Frontier",2}, {"funken","Funken",2}, {"convoy","Convoy"}, {"evac","Neon",4,{600,1200,1800}}
    };
    return all;
}

const QMap<QString, QString>& Arcade::protocols() {
    static const auto ids = [] {
        QMap<QString, QString> result;
        for (const auto& title : titles())
            result.insert(title.id, "arcade." + title.id + "." + QString::number(title.revision));
        return result;
    }();
    return ids;
}

QJsonArray Arcade::durations(const QString& game) {
    for(const auto& title : titles()) if(title.id==game) return title.seconds;
    return {};
}

int Arcade::roundSeconds() const {
    // The host chooses the budget once. A larger playfield or a multi-step
    // objective needs more time. Party clocks apply to a single turn.
    const auto times = durations(game);
    if (times.isEmpty()) return 0;
    const bool complex = (!mode.isEmpty() && mode != "classic") || capacity > 8;
    return times[complex ? 2 : 1].toInt();
}

QStringList Arcade::modes(const QString& game) {
    for(const auto& title : titles()) if(title.id==game) return QStringList{"classic"} + title.variants;
    return {};
}

const QStringList& Arcade::specialistRoles() {
    static const QStringList roles{"medic","hacker","scout","guard","saboteur","supplier"};
    return roles;
}

int Arcade::high() const {
    const auto best = std::max_element(scores.begin(), scores.end());
    return std::count(scores.begin(), scores.end(), *best) == 1 ? int(best - scores.begin()) : -1;
}

int Arcade::teamCount(const QString& game, int n, int previous, bool solo) {
    if (game == "echo" || game == "evac") return 1;
    if (game == "funken") return n;
    if (game == "forest") return std::min(n,previous);
    if (game == "neon") return solo ? n : squads(n);
    if (game == "word" || game == "draw") return groups(n);
    if (game == "relic") return std::max(2,n / 2);
    if (game == "elements" || game == "cloud" || game == "storm" || game == "frontier" || game == "convoy") return 2;
    return n;
}

bool Arcade::supported(const QString& game, int capacity, int teams, const QString& mode) {
    if (capacity < 1 || capacity > maxSeats || teams < 1 || teams > capacity) return false;
    if (game == "forest") return capacity <= 12 && teams <= 4;
    if (game == "evac") return capacity >= 2 && teams == 1;
    if (game == "echo") return capacity <= 4 && teams == 1;
    if (game == "funken") return capacity <= 8 && teams == capacity;
    if (game == "storm" || game == "frontier" || game == "convoy") return capacity <= 12 && teams == 2 && capacity % 2 == 0;
    if (capacity < 2) return false;
    if (game == "elements") return (capacity == 2 || capacity == 4 || capacity == 8) && teams == 2;
    if (game == "cloud") return teams == 2 && capacity % 2 == 0;
    if (game == "neon") return teams == capacity || teams == squads(capacity);
    if (game == "draw" || game == "word") return teams == groups(capacity);
    if (game == "relic") return capacity <= 8 && capacity % 2 == 0 && teams == std::max(2, capacity / 2);
    if (game == "trail") return teams == (mode == "baton" ? groups(capacity) : capacity);
    if (teams != capacity) return false;
    if (game == "loot") return capacity <= 10;
    if (game == "islands") return capacity <= 8;
    return false;
}

bool Arcade::arrangeSeats(int seats, int groupCount) {
    if (game == "trail" && mode == "baton" && groupCount == seats) groupCount = groups(seats);
    if (!supported(game, seats, groupCount, mode)) return false;
    if (game == "neon" && (capacity == 0 || seats > 2)) neonSolo = groupCount == seats;
    capacity = seats;
    teams = groupCount;
    sides.resize(capacity);
    for (int i = 0; i < capacity; ++i) sides[i] = i % teams;
    return true;
}

void Arcade::launch(int people, quint32 seed) {
    QVector<bool> computers(capacity,false);
    for (int i=std::max(0,people);i<capacity;++i) computers[i]=true;
    launch(computers,seed);
}

void Arcade::launch(const QVector<bool>& computers, quint32 seed) {
    if (!duration) duration = roundSeconds();
    substitutes.clear();
    computerSeats = computers;
    humans = int(computers.count(false));
    botSeed = seed;
    random = QRandomGenerator(seed);
    scores.fill(0, capacity);
    if (game == "forest") board.emplace<ForestDefense>().start(seed, capacity, teams, computers);
    if (game == "frontier") board.emplace<Frontier>().setup(*this);
    if (game == "storm") board.emplace<Storm>().setup(*this);
    if (game == "echo") board.emplace<EchoExpedition>().setup(*this);
    if (game == "convoy") board.emplace<Convoy>().setup(*this);
    if (game == "funken") board.emplace<Funken>().deal(*this);
    if (game == "cloud") board.emplace<Cloud>().plan(*this);
    if (game == "islands") board.emplace<Islands>().setup(*this);
    if (game == "loot") board.emplace<Loot>().deal(*this);
    if (game == "trail") board.emplace<Trail>().setup(*this);
    if (game == "neon" || game == "evac") board.emplace<Neon>().setup(*this);
    if (game == "relic") board.emplace<Relic>().setup(*this);
    if (game == "draw" || game == "word") board.emplace<Party>().deal(*this);
}

bool Arcade::act(int seat, const QJsonObject& input) {
    if (seat < 0 || bot(seat) || finished || !input.value("op").isString() ||
        QJsonDocument(input).toJson(QJsonDocument::Compact).size() > 192)
        return false;
    return std::visit(
        [&](auto& b) {
            using T = std::decay_t<decltype(b)>;
            if constexpr (std::is_same_v<T, std::monostate>) return false;
            else if constexpr (std::is_same_v<T, ForestDefense>)
                return b.act(seat, input);
            else {
                const bool accepted = b.act(*this, seat, input);
                // A player order is published immediately, between combat ticks.
                // Rejected input must leave even the transient view unchanged.
                if constexpr (std::is_same_v<T, Frontier>)
                    if (accepted) b.shots.clear();
                return accepted;
            }
        },
        board);
}

void Arcade::fillVacancies() {
    if (auto* cloud = std::get_if<Cloud>(&board)) cloud->fillBots(*this);
    if (auto* loot = std::get_if<Loot>(&board)) loot->fillBots(*this);
    if (auto* echo = std::get_if<EchoExpedition>(&board)) echo->handover(*this);
}

bool Arcade::pending() const {
    if (!humans || finished || game == "elements") return false;
    if (auto* convoy = std::get_if<Convoy>(&board)) return convoy->pending(*this);
    if (auto* funken = std::get_if<Funken>(&board)) return bot(funken->turn);
    if (auto* forest = std::get_if<ForestDefense>(&board)) return forest->pending();
    if (auto* storm = std::get_if<Storm>(&board)) return storm->serial > 0;
    if (auto* echo = std::get_if<EchoExpedition>(&board)) return echo->pending(*this);
    if (auto* c = std::get_if<Cloud>(&board)) return c->fighting;
    if (auto* i = std::get_if<Islands>(&board)) return i->sailing;
    if (auto* l = std::get_if<Loot>(&board)) return l->delay > 0;
    if (auto* r = std::get_if<Relic>(&board)) return bot(r->turn);
    if (auto* p = std::get_if<Party>(&board)) return p->phase != 0 || bot(p->author);
    return true;
}

bool Arcade::tick() {
    ++clock;
    return std::visit(
        [&](auto& b) {
            using T = std::decay_t<decltype(b)>;
            if constexpr (std::is_same_v<T, std::monostate>) return false;
            else if constexpr (std::is_same_v<T, ForestDefense>) {
                const int before = b.revision();
                b.tick();
                finished = b.finished();
                winner = b.winner();
                for (int i = 0; i < capacity; ++i) scores[i] = b.score(i);
                return b.revision() != before;
            } else
                return b.tick(*this);
        },
        board);
}

QJsonObject Arcade::view(int seat) const {
    if (computerSeats.value(seat,true)) return {};
    return std::visit(
        [&](const auto& b) -> QJsonObject {
            using T = std::decay_t<decltype(b)>;
            if constexpr (std::is_same_v<T, std::monostate>) return {};
            else if constexpr (std::is_same_v<T, ForestDefense>)
                return b.view(seat);
            else
                return b.view(*this, seat);
        },
        board);
}

bool Arcade::valid(const QJsonObject& state) {
    const auto game = state.value("game").toString();
    const int n = state.value("capacity").toInt(), teams = state.value("teams").toInt();
    if (!supported(game, n, teams, state["mode"].toString()) || !supportsLanguage(state.value("language").toString()) || !state.value("data").isObject()) return false;
    if (state.contains("mode") && !modes(game).contains(state["mode"].toString())) return false;
    const auto options = durations(game);
    if (options.isEmpty() ? state.contains("duration") : !options.contains(state["duration"])) return false;
    if (state.contains("durations") && (options.isEmpty() || state["phase"] != "waiting" || state["durations"] != options))
        return false;
    const auto data = state.value("data").toObject();
    if (state.value("phase") == "waiting") return data.isEmpty();
    if (state.value("phase") == "cancelled" && data.isEmpty()) return true;
    if (game == "convoy") return Convoy::valid(data,n);
    if (game == "funken") return Funken::valid(state);
    if (game == "frontier") return Frontier::valid(data,n,state["phase"]=="finished" && state["reason"]=="");
    if (game == "forest") return data.value("teams").toInt() == teams && ForestDefense::valid(data, n);
    if (game == "echo") {
        const bool ended = state["phase"] == "finished";
        return ended == (data["stage"] == "finished") && EchoExpedition::valid(data, n, state["players"].toArray(), state["mode"] == "radio") &&
               (data["success"].toBool() ? state["winner"] == state["owner"] : state["winner"] == "");
    }
    if (game == "elements") return data.isEmpty();
    auto list = [&](const char* key, int lo, int hi) {
        auto v = data.value(key);
        return v.isArray() && v.toArray().size() >= lo && v.toArray().size() <= hi;
    };
    auto integer = [](QJsonValue v, int lo, int hi) {
        return v.isDouble() && v.toInt(lo - 1) >= lo && v.toInt(lo - 1) <= hi;
    };
    if (!options.isEmpty() && !integer(data["seconds"], 0, state["duration"].toInt())) return false;
    auto ints = [&](QJsonArray row, int lo, int hi) {
        for (auto value : row)
            if (!integer(value, lo, hi)) return false;
        return true;
    };
    auto counts = [&](const char* key) { return list(key, n, n) && ints(data.value(key).toArray(), 0, 1000000000); };
    auto rows = [&](const char* key, int lo, int hi, int length) {
        if (!list(key, lo, hi)) return false;
        for (auto value : data.value(key).toArray()) {
            auto row = value.toArray();
            if (row.size() != length) return false;
            for (auto x : row)
                if (!x.isDouble() || std::abs(x.toDouble()) > 10000000) return false;
        }
        return true;
    };
    if (game == "storm") {
        if (!integer(data["nextGold"],0,2) || data["nextGold"] == data["wind"] ||
            !list("terrain",3,3) || !ints(data["terrain"].toArray(),0,2) || !integer(data["supply"],0,2) ||
            (data.contains("spent") && (!data["spent"].toBool() || !data["supply"].toInt())) ||
            !integer(data["crossing"],0,1) || !integer(data["links"],1,3) ||
            (data.contains("nextLinks") && !integer(data["nextLinks"],1,3)) ||
            !integer(data["power"],0,800) || !integer(data["wind"],0,2) || !integer(data["seconds"],1,15) ||
            !list("points",2,2) || !ints(data["points"].toArray(),0,60) ||
            !list("control",3,3) || !ints(data["control"].toArray(),-1,1) || !counts("kills") ||
            !list("units",0,6*Storm::laneLimit)) return false;
        const auto sides = state["sides"].toArray();
        if (sides.size()!=n) return false;
        for (int i=0;i<n;++i) if (sides[i]!=i%2) return false;
        int queues[2][3]{};
        QSet<int> seen;
        for (const auto& value : data["units"].toArray()) {
            const auto u=value.toArray();
            if (u.size()!=6 || !integer(u[0],1,1000000000) || !integer(u[1],0,n-1) ||
                !integer(u[2],0,2) || !integer(u[3],0,2) || !integer(u[4],0,180) ||
                !integer(u[5],1,29) || seen.contains(u[0].toInt()) ||
                ++queues[u[1].toInt()%2][u[2].toInt()]>Storm::laneLimit) return false;
            seen.insert(u[0].toInt());
        }
        return true;
    }
    if (game == "cloud") {
        if (data.contains("breach") && (data["fighting"].toBool() || !integer(data["breach"],1,3))) return false;
        if (data.contains("scorers") && (data["fighting"].toBool() ||
            !list("scorers",1,4) || !ints(data["scorers"].toArray(),0,5))) return false;
        if (data.contains("duels") && (data["fighting"].toBool() ||
            !list("duels",2,2) || !ints(data["duels"].toArray(),-1,17))) return false;
        // The two six-bit slots remain valid for a lethal contact on this tick.
        for (const auto field : {"blocks","strikes"}) {
            if (!data.contains(field)) continue;
            if (!list(field,1,n*4)) return false;
            for (const auto link : data[field].toArray())
                if (!integer(link,0,4095) || link.toInt()/64>=n*4 || link.toInt()%64>=n*4 ||
                    link.toInt()/64==link.toInt()%64) return false;
        }
        if (!list("line", 8, 8) || !ints(data.value("line").toArray(), -1, 2) || !list("ready", n, n) ||
            !rows("units", 0, n * 4, 6) || !counts("kills") || !list("lives", 2, 2))
            return false;
        for (auto value : data.value("units").toArray()) {
            auto unit = value.toArray();
            if (!integer(unit[0], 0, n - 1) || !integer(unit[1], 0, 1) || !integer(unit[2], 0, 2) ||
                !integer(unit[5], 0, n * 4 - 1))
                return false;
        }
        return true;
    }
    if (game == "islands") {
        const int hi = n * 4;
        if (!integer(data["tide"],0,3) || !integer(data["nextTide"],0,3) || data["nextTide"]==data["tide"] ||
            !integer(data["tideSeconds"],1,15) ||
            !list("ports", hi + 1, hi + 1) || !counts("captures") || !rows("ships", 0, 512, 4)) return false;
        for (auto value : data.value("ports").toArray()) {
            auto row = value.toArray();
            if (row.size() != 9 || !integer(row[6],0,5) || !integer(row[7],0,3) || !integer(row[8],0,3) ||
                !integer(row[0], 0, 1000) || !integer(row[1], 0, 580) ||
                !integer(row[2], -1, n - 1) || !integer(row[3], 0, 99) || !row[4].isArray() || !row[5].isArray() ||
                row[4].toArray().size() > Islands::routeLimit || row[5].toArray().size() > hi || !ints(row[4].toArray(), 0, hi) ||
                !ints(row[5].toArray(), 0, hi))
                return false;
        }
        return true;
    }
    if (game == "loot") {
        const auto life = data["life"].toArray();
        const int size = data["boxes"].toArray().size();
        const int last = life.contains(0) ? Loot::Whisper : Loot::Bribe;
        if (!counts("life") || !ints(life,0,2) || !counts("rank") || !list("ready",n,n) ||
            !list("boxes",10,6 + 2*n) || size%2 || !ints(data["boxes"].toArray(),-1,2) ||
            !list("offer",0,6) || (!data["offer"].toArray().isEmpty() && !list("offer",6,6)) ||
            !ints(data["offer"].toArray(),0,last) || !list("hand",0,256) || !ints(data["hand"].toArray(),0,last) ||
            !integer(data["turn"],0,n-1) || !integer(data["left"],0,2) || !integer(data["next"],1,2) ||
            !integer(data["target"],-1,size-1) || !integer(data["victim"],-1,n-1) ||
            !data["effect"].isString() || !data["busy"].isBool() || !data["used"].isBool() || !data["reverse"].isBool() ||
            !QStringList{"draft","place","open","refill"}.contains(data["stage"].toString())) return false;
        for (auto k : {"flags","seals"})
            if (data.contains(k) && (!list(k,size,size) || !ints(data[k].toArray(),0,n))) return false;
        for (auto k : {"merchant","briber","ghost"})
            if (data.contains(k) && !integer(data[k],0,n-1)) return false;
        if (data.contains("ghost") && life[data["ghost"].toInt()] != 0) return false;
        if (data.contains("tradeBlocked") && !data["tradeBlocked"].isBool()) return false;
        if (data.contains("whisper") && (!data.contains("ghost") || !integer(data["whisper"],0,size-1))) return false;
        if (data.contains("compass") && (!integer(data["compass"],-1,2) || data["compass"]==0)) return false;
        const auto lamp = data["lantern"].toArray();
        return !data.contains("lantern") || (lamp.size()==2 && integer(lamp[0],0,size-1) && integer(lamp[1],0,2));
    }
    if (game == "relic") {
        const int pieces = n == 2 ? 12 : 3 * n;
        const auto sides = state.value("sides").toArray();
        if (sides.size() != n) return false;
        for (int i = 0; i < n; ++i)
            if (sides[i] != i % teams) return false;
        const auto cards = data["cards"].toArray(), gates = data["gates"].toArray();
        if (!data["cards"].isArray() || !data["gates"].isArray() || cards.size() != (n == 2 ? 0 : teams) ||
            (!gates.isEmpty() && gates.size() != cards.size())) return false;
        for (int i = 0; i < cards.size(); ++i) if (!cards.contains(i)) return false;
        for (auto pos : gates) if (!Relic::playable(pos.toInt(-1), n)) return false;
        if (!rows("units", pieces, pieces, 2) || !counts("mana") || !counts("duels") ||
            !ints(data.value("mana").toArray(), 0, 3) || !integer(data.value("turn"), 0, n - 1) ||
            !integer(data.value("moves"), 0, std::max(120, n * 30)) ||
            !integer(data.value("carrier"), -1, pieces - 1)) return false;
        QSet<int> occupied;
        for (auto unit : data.value("units").toArray()) {
            const int pos = unit.toArray()[0].toInt(-1);
            if (!Relic::playable(pos, n) || occupied.contains(pos) || !integer(unit.toArray()[1], 0, 2)) return false;
            occupied.insert(pos);
        }
        const int stone = data.value("stone").toInt(-2);
        if (data.value("carrier").toInt() >= 0) return stone == -1;
        return Relic::playable(stone, n) && !occupied.contains(stone);
    }
    if (game == "trail") {
        const int w=Trail::widthFor(n), h=Trail::heightFor(n);
        if(data["w"]!=w || data["h"]!=h) return false;
        const int fruit = Trail::pickups(n);
        if (!list("snakes", n, n) || !rows("fruit", fruit, fruit, 3) || !list("gold", 0, 2)) return false;
        for (const auto& item : data["fruit"].toArray()) {
            const auto v = item.toArray();
            if (!integer(v[0],0,w-1) || !integer(v[1],0,h-1) || !integer(v[2],0,4)) return false;
        }
        const auto zone = data["gold"].toArray();
        if (!zone.isEmpty() && (zone.size()!=2 || !integer(zone[0],0,w-1) || !integer(zone[1],0,h-1))) return false;
        if (!rows("stats", n, n, 7)) return false;
        const auto stats = data["stats"].toArray(), snakes = data["snakes"].toArray();
        for (int i=0; i<n; ++i) {
            const auto body = snakes[i].toArray(), row = stats[i].toArray();
            if (body.size()!=2 || !integer(body[0],0,h*w-1) ||
                !body[1].isString() || !ints(row,0,1000000) ||
                !integer(row[3],0,1) || !integer(row[4],0,1) || !integer(row[5],0,1)) return false;
            // Last collision survives a dropped frame. 1..16 are moving trails,
            // 17..32 are discarded links in shedding mode.
            const int cause = row[6].toInt();
            if ((cause == 0) != (row[2].toInt() == 0) ||
                (cause > n && (state["mode"] != "shed" || cause <= 16 || cause > 16+n))) return false;
            const int length = row[0].toInt(), stride = (length+150)/150;
            const auto path = body[1].toString();
            if (path.size() != 2 * (length / stride)) return false;
            for (const auto ch : path)
                if (ch.unicode()<48 || ch.unicode()>48+28*stride) return false;
        }
        const auto mode = state["mode"].toString();
        if (mode == "territory") {
            if (!list("marks",h/30,h/30)) return false;
            for (const auto row : data["marks"].toArray()) {
                const auto line = row.toString();
                if (line.size() != w/30) return false;
                for (const auto ch : line) if (ch != '0' && (ch < 'A' || ch >= QChar('A' + n))) return false;
            }
        }
        if (mode == "shed" || mode == "bounty") {
            const auto key = mode == "shed" ? "debris" : "traces";
            if (!rows(key,0,mode == "shed" ? 24 : 12,4)) return false;
            for (auto v : data[key].toArray()) {
                const auto t = v.toArray();
                if (!integer(t[0],0,w-1) || !integer(t[1],0,h-1) || !integer(t[2],0,n-1) ||
                    !integer(t[3],1,22)) return false;
            }
        }
        if (mode == "baton") {
            const auto t = data["token"].toArray();
            if (t.size()!=3 || !integer(t[0],0,w-1) || !integer(t[1],0,h-1) || !integer(t[2],-1,n-1)) return false;
            if (data.contains("grip") && !integer(data["grip"],0,t[2].toInt()<0 ? 0 : Trail::handoffTicks/5)) return false;
        }
        if (mode == "shed" || mode == "symbiosis") {
            if (!rows("abilities",n,n,3)) return false;
            for (auto v : data["abilities"].toArray()) {
                const auto t = v.toArray();
                if (!integer(t[0],0,8) || !integer(t[1],-1,n-1) || !integer(t[2],0,5)) return false;
            }
        }
        return true;
    }
    if (game == "neon" || game == "evac") {
        const auto m = data.value("map").toArray();
        if (state.contains("mode") && state["mode"] != "classic") {
            const auto o = data["objective"].toArray();
            if (o.size() != 4 || !integer(o[2], -1, n-1) || !integer(o[3], -12, 35)) return false;
            for (int i : {0, 1})
                if (!o[i].isDouble() || o[i].toDouble() < -1 || o[i].toDouble() >= m.size()) return false;
        }
        if (game == "evac") {
            const int goal = 3 + n/2;
            if (data["goal"] != goal || !integer(data["cargo"], 0, goal) || !integer(data["returned"], 0, n) ||
                !rows("stations", goal, goal, 4) || !list("objective", 4, 4) ||
                !integer(data["heading"], -315, 315) || data.contains("radar") ||
                (data.contains("atExit") && !data["atExit"].isBool()) ||
                (data.contains("alarm") && !integer(data["alarm"], 0, goal-1))) return false;
            if (data.contains("noise") && !integer(data["noise"],1,100)) return false;
            if (data.contains("drones")) {
                if (!rows("drones",1,3*Neon::waveSize(n),6)) return false;
                for (const auto& s:data["drones"].toArray()) {
                    const auto t=s.toArray();
                    for (int i : {0,1})
                        if (t[i].toDouble(-1)<1 || t[i].toDouble()>=m.size()-1) return false;
                    if (!integer(t[2],1,2) || !integer(t[3],0,19) || !integer(t[4],0,80) ||
                        !integer(t[5],0,100) || (t[4].toInt() && t[5].toInt())) return false;
                }
            }
            const auto contract=data["contract"].toArray();
            if (contract.size()!=9 || !integer(contract[0],1,state["duration"].toInt()/120) ||
                contract[1]!=state["duration"].toInt()/120 || !integer(contract[2],0,4) ||
                !integer(contract[3],0,200) || !integer(contract[4],0,200) ||
                !integer(contract[5],-1,n-1) || !integer(contract[6],0,5)) return false;
            const int phase=contract[2].toInt(), kind=contract[6].toInt(), carrier=contract[5].toInt();
            const bool person=kind==0 || kind==2 || kind==5;
            const bool carrying=(kind==0 && phase==3) || (kind==2 && (phase==2 || phase==3)) || (kind==5 && phase==4);
            if ((phase==1 && !person) || (phase==2 && kind!=1 && kind!=2) || (phase==4 && kind!=5) ||
                (phase==2 ? contract[4]!=200 : contract[3]!=0 || contract[4]!=0) ||
                (carrying ? carrier<0 : carrier!=-1) ||
                (phase!=3 && (data.contains("atExit") || data["returned"]!=0))) return false;
            const bool marker=person && !(kind==5 && phase==3);
            for (int axis : {7,8}) {
                const auto position=contract[axis];
                if (!position.isDouble() || (!marker ? position.toDouble()!=-1 :
                    position.toDouble()<1 || position.toDouble()>=m.size()-1)) return false;
            }
            const auto side=data["side"].toArray();
            if (side.size()!=4 || !side[0].isDouble() || !side[1].isDouble() || !side[2].isBool() || side[3]!=10 ||
                side[0].toDouble()<1 || side[0].toDouble()>=m.size()-1 || side[1].toDouble()<1 || side[1].toDouble()>=m.size()-1 ||
                !rows("supply",1,3,3)) return false;
            for (const auto& value:data["supply"].toArray()) {
                const auto supply=value.toArray();
                if (!supply[0].isDouble() || !supply[1].isDouble() ||
                    supply[0].toDouble()<1 || supply[0].toDouble()>=m.size()-1 ||
                    supply[1].toDouble()<1 || supply[1].toDouble()>=m.size()-1 || !integer(supply[2],0,70)) return false;
            }
            const auto ability=data["ability"].toArray();
            if (ability.size()!=3 || !integer(ability[0],0,150) || ability[1]!=150 || !ability[2].isBool() ||
                (ability[0].toInt()>0 && ability[2].toBool()) ||
                !integer(data["reveal"],0,100) || !rows("shields",0,n,3) || !rows("effects",goal,goal,2)) return false;
            for (const auto& value:data["shields"].toArray()) {
                const auto shield=value.toArray();
                for (int axis : {0,1})
                    if (!shield[axis].isDouble() || shield[axis].toDouble()<0 || shield[axis].toDouble()>=m.size()) return false;
                if (!integer(shield[2],1,100)) return false;
            }
            for (const auto& value:data["effects"].toArray()) {
                const auto effect=value.toArray();
                if (!integer(effect[0],0,80) || !integer(effect[1],0,100) || (effect[0].toInt() && effect[1].toInt())) return false;
            }
            const auto o = data["objective"].toArray();
            if (data.contains("keySite") && (data["keySite"]!=0 || phase!=0 ||
                data["stations"].toArray().at(0).toArray().at(2).toInt()<=0 ||
                data["effects"].toArray().at(0).toArray().at(1)!=0)) return false;
            if (!integer(o[2],-1,n-1) || o[3] != 0) return false;
            for (int i : {0, 1})
                if (o[i].toDouble(-1) < 1 || o[i].toDouble() >= m.size()-1) return false;
            for (const auto& value : data["stations"].toArray()) {
                const auto station = value.toArray();
                if (!integer(station[2], -1, 5) || !integer(station[3], 0, 20)) return false;
                for (int i : {0, 1})
                    if (station[i].toDouble(-1) < 1 || station[i].toDouble() >= m.size()-1) return false;
            }
        }
        if ((data.contains("maxLives") && !integer(data.value("maxLives"), 2, 6)) ||
            (game != "evac" && data.contains("goal") && !integer(data.value("goal"), 8, 64)) ||
            (data.contains("repair") && !integer(data["repair"], 0, n-1)) ||
            (data.contains("wards") && (!list("wards", 1, n) || !ints(data["wards"].toArray(), 0, n-1))) ||
            (data.contains("incoming") && !integer(data.value("incoming"), 0, 7)) ||
            m.size() < 17 || m.size() > 49 || !rows("pilots", n, n, 14) || !rows("gems", 0, 48, 3) ||
            (game != "evac" && !list("radar", n, n)) || !integer(data.value("theme"), 0, 3))
            return false;
        for (auto row : m)
            if (row.toString().size() != m.size()) return false;
        for (auto value : data.value("radar").toArray()) {
            auto row = value.toArray();
            if (!value.isArray() || (!row.isEmpty() && (row.size() != 4 || !row[0].isDouble() || !row[1].isDouble() ||
                                                        !integer(row[2], 0, state["duration"].toInt() * 10) || !row[3].isBool())))
                return false;
        }
        return true;
    }
    const auto mode = state["mode"].toString();
    if (mode == "hints") {
        if (!data["helper"].isBool() || !list("hints",0,n)) return false;
        for (auto clue : data["hints"].toArray()) if (!clue.isString() || clue.toString().size() > 18) return false;
    }
    if (mode == "flip" && (!list("other",0,Party::strokeLimit) || !ints(data["other"].toArray(),-130401,130401))) return false;
    if (data.contains("gallery")) {
        if (mode != "relay" || state["phase"] != "finished" || !list("gallery",n,n)) return false;
        for (auto entry : data["gallery"].toArray()) {
            const auto row = entry.toArray();
            if (row.size()!=4 || !integer(row[0],0,n-1) || !row[1].isString() || row[1].toString().size()>48 ||
                !row[2].isString() || row[2].toString().size()>48 || !row[3].isArray() || row[3].toArray().size()>Party::relayLimit ||
                !ints(row[3].toArray(),-130401,130401)) return false;
        }
    }
    for (auto choice : data.value("choices").toArray())
        if (!choice.isString() || choice.toString().size() > 48) return false;
    return list("strokes", 0, Party::pointLimit(mode)) && ints(data.value("strokes").toArray(), -130401, 130401) && counts("solved") &&
           counts("attempts") && list("choices", 0, 3) && data.value("mask").isString() &&
           data.value("mask").toString().size() <= 48 && integer(data.value("mistakes"), 0, 6);
}
