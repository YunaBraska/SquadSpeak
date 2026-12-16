#include "arcade.hpp"
#include <QJsonDocument>
#include <algorithm>
#include <cmath>

const QMap<QString, QString>& Arcade::protocols() {
    static const auto ids = [] {
        QMap<QString, QString> result;
        for (const auto& title : QStringList{"cloud", "forest", "islands", "loot", "trail", "neon",
                                             "elements", "relic", "word", "draw", "storm", "echo"})
            result.insert(title, "arcade." + title + ".1");
        return result;
    }();
    return ids;
}

QJsonArray Arcade::durations(const QString& game) {
    static const QMap<QString, QJsonArray> presets{
        {"trail", {90, 150, 240}}, {"neon", {120, 180, 240}},
        {"word", {60, 90, 120}}, {"draw", {30, 45, 60}}
    };
    return presets.value(game);
}

int Arcade::high() const {
    const auto best = std::max_element(scores.begin(), scores.end());
    return std::count(scores.begin(), scores.end(), *best) == 1 ? int(best - scores.begin()) : -1;
}

bool Arcade::supported(const QString& game, int capacity, int teams) {
    if (capacity < 1 || capacity > 16 || teams < 1 || teams > capacity) return false;
    if (game == "forest") return capacity <= 8 && teams <= 4;
    if (game == "echo") return capacity <= 4 && teams == 1;
    if (game == "storm") return capacity <= 8 && teams == 2 && capacity % 2 == 0;
    if (capacity < 2) return false;
    if (game == "elements") return (capacity == 2 || capacity == 4 || capacity == 8) && teams == 2;
    if (game == "cloud") return teams == 2 && capacity % 2 == 0;
    if (game == "neon") return teams == capacity || teams == std::max(2, (capacity + 3) / 4);
    if (game == "draw" || game == "word") return teams == groups(capacity);
    if (game == "relic") return capacity <= 8 && capacity % 2 == 0 && teams == std::max(2, capacity / 2);
    if (teams != capacity) return false;
    if (game == "loot") return capacity <= 6;
    if (game == "islands") return capacity <= 4;
    return game == "trail";
}

bool Arcade::arrangeSeats(int seats, int groupCount) {
    if (!supported(game, seats, groupCount)) return false;
    capacity = seats;
    teams = groupCount;
    sides.resize(capacity);
    for (int i = 0; i < capacity; ++i) sides[i] = i % teams;
    return true;
}

void Arcade::launch(int people, quint32 seed) {
    humans = people;
    random = QRandomGenerator(seed);
    scores.fill(0, capacity);
    if (game == "forest") board.emplace<ForestDefense>().start(seed, capacity, teams, humans);
    if (game == "storm") board.emplace<Storm>().setup(*this);
    if (game == "echo") board.emplace<EchoExpedition>().setup(*this);
    if (game == "cloud") board.emplace<Cloud>().plan(*this);
    if (game == "islands") board.emplace<Islands>().setup(*this);
    if (game == "loot") board.emplace<Loot>().deal(*this);
    if (game == "trail") board.emplace<Trail>().setup(*this);
    if (game == "neon") board.emplace<Neon>().setup(*this);
    if (game == "relic") board.emplace<Relic>().setup(*this);
    if (game == "draw" || game == "word") board.emplace<Party>().deal(*this);
}

bool Arcade::act(int seat, const QJsonObject& input) {
    if (seat < 0 || seat >= humans || finished || !input.value("op").isString() ||
        QJsonDocument(input).toJson(QJsonDocument::Compact).size() > 192)
        return false;
    return std::visit(
        [&](auto& b) {
            using T = std::decay_t<decltype(b)>;
            if constexpr (std::is_same_v<T, std::monostate>) return false;
            else if constexpr (std::is_same_v<T, ForestDefense>)
                return b.act(seat, input);
            else
                return b.act(*this, seat, input);
        },
        board);
}

bool Arcade::pending() const {
    if (!humans || finished || game == "elements") return false;
    if (auto* forest = std::get_if<ForestDefense>(&board)) return forest->pending();
    if (auto* storm = std::get_if<Storm>(&board)) return storm->serial > 0;
    if (auto* echo = std::get_if<EchoExpedition>(&board)) return echo->pending(*this);
    if (auto* c = std::get_if<Cloud>(&board)) return c->fighting;
    if (auto* i = std::get_if<Islands>(&board)) return i->sailing;
    if (auto* l = std::get_if<Loot>(&board)) return l->delay > 0;
    if (auto* r = std::get_if<Relic>(&board)) return r->turn >= humans;
    if (auto* p = std::get_if<Party>(&board)) return p->phase != 0 || p->author >= humans;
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
    if (seat < 0 || seat >= humans) return {};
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
    if (!supported(game, n, teams) || !supportsLanguage(state.value("language").toString()) || !state.value("data").isObject()) return false;
    const auto options = durations(game);
    if (options.isEmpty() ? state.contains("duration") : !options.contains(state["duration"])) return false;
    if (state.contains("durations") && (options.isEmpty() || state["phase"] != "waiting" || state["durations"] != options))
        return false;
    const auto data = state.value("data").toObject();
    if (state.value("phase") == "waiting") return data.isEmpty();
    if (state.value("phase") == "cancelled" && data.isEmpty()) return true;
    if (game == "forest") return data.value("teams").toInt() == teams && ForestDefense::valid(data, n);
    if (game == "echo") {
        const bool ended = state["phase"] == "finished";
        return ended == (data["stage"] == "finished") && EchoExpedition::valid(data, n, state["players"].toArray()) &&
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
        if (!integer(data["crossing"],0,1) || !integer(data["links"],1,3) ||
            !integer(data["power"],0,800) || !integer(data["wind"],0,2) || !integer(data["seconds"],1,15) ||
            !list("points",2,2) || !ints(data["points"].toArray(),0,60) ||
            !list("control",3,3) || !ints(data["control"].toArray(),-1,1) || !counts("kills") ||
            !list("units",0,30)) return false;
        const auto sides = state["sides"].toArray();
        if (sides.size()!=n) return false;
        for (int i=0;i<n;++i) if (sides[i]!=i%2) return false;
        int queues[2][3]{};
        QSet<int> seen;
        for (const auto& value : data["units"].toArray()) {
            const auto u=value.toArray();
            if (u.size()!=6 || !integer(u[0],1,1000000000) || !integer(u[1],0,n-1) ||
                !integer(u[2],0,2) || !integer(u[3],0,2) || !integer(u[4],0,180) ||
                !integer(u[5],1,25) || seen.contains(u[0].toInt()) ||
                ++queues[u[1].toInt()%2][u[2].toInt()]>5) return false;
            seen.insert(u[0].toInt());
        }
        return true;
    }
    if (game == "cloud") {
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
        if (!list("ports", hi + 1, hi + 1) || !counts("captures") || !rows("ships", 0, 512, 4)) return false;
        for (auto value : data.value("ports").toArray()) {
            auto row = value.toArray();
            if (row.size() != 6 || !integer(row[0], 0, 1000) || !integer(row[1], 0, 580) ||
                !integer(row[2], -1, n - 1) || !integer(row[3], 0, 99) || !row[4].isArray() || !row[5].isArray() ||
                row[4].toArray().size() > 3 || row[5].toArray().size() > hi || !ints(row[4].toArray(), 0, hi) ||
                !ints(row[5].toArray(), 0, hi))
                return false;
        }
        return true;
    }
    if (game == "loot")
        return counts("life") && ints(data.value("life").toArray(), 0, 2) && counts("rank") && list("ready", n, n) &&
               list("boxes", 1, 18) && ints(data.value("boxes").toArray(), -1, 2) && list("offer", 0, 6) &&
               ints(data.value("offer").toArray(), 0, 4) && list("hand", 0, 256) &&
               ints(data.value("hand").toArray(), 0, 4) && data.value("effect").isString();
    if (game == "relic") {
        const int pieces = n == 2 ? 12 : 3 * n;
        const auto sides = state.value("sides").toArray();
        if (sides.size() != n) return false;
        for (int i = 0; i < n; ++i)
            if (sides[i] != i % teams) return false;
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
        if (!list("snakes", n, n) || !rows("fruit", 1, 40, 3) || !list("gold", 0, 2)) return false;
        for (auto snake : data.value("snakes").toArray()) {
            auto row = snake.toArray();
            if (row.size() != 7) return false;
            auto body = row.takeAt(0).toArray();
            if (body.isEmpty() || body.size() > 150 || !ints(body, 0, 509899) || !ints(row, 0, 1000000)) return false;
        }
        return true;
    }
    if (game == "neon") {
        const auto m = data.value("map").toArray();
        if (m.size() < 17 || m.size() > 49 || !rows("pilots", n, n, 14) || !rows("gems", 0, 48, 3) ||
            !list("radar", n, n) || !integer(data.value("theme"), 0, 3))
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
    for (auto choice : data.value("choices").toArray())
        if (!choice.isString() || choice.toString().size() > 48) return false;
    return list("strokes", 0, 380) && ints(data.value("strokes").toArray(), -130401, 130401) && counts("solved") &&
           counts("attempts") && list("choices", 0, 3) && data.value("mask").isString() &&
           data.value("mask").toString().size() <= 48 && integer(data.value("mistakes"), 0, 6);
}
