#include "arcade.hpp"
#include <algorithm>
#include <cmath>
#include <numbers>

namespace {
template <typename T> QJsonArray values(const QVector<T>& v) {
    QJsonArray r;
    for (const auto x : v) r.append(x);
    return r;
}
bool linked(int a, int b, int players) {
    const int ring = 2 * players;
    if (a == b) return false;
    if (a > b) std::swap(a, b);
    if (b == ring * 2) return a >= ring;
    if (a / ring == b / ring) return b - a == 1 || b - a == ring - 1;
    return a == b % ring || (a + 1) % ring == b % ring;
}
} // namespace

void Arcade::Cloud::plan(Arcade& a) {
    fighting = false;
    wind = (wind + 1 + a.roll(4)) % 5;
    ready.fill(false, a.capacity);
    if (lines.isEmpty()) {
        lines.fill(QVector<int>(8, -1), a.capacity);
        kills.fill(0, a.capacity);
        lives.fill(20 + 3 * a.capacity, 2);
    }
    for (int s = 0; s < a.capacity; ++s) {
        auto& line = lines[s];
        line.fill(-1);
        if (s < a.humans) continue;
        // Equal four-unit budgets, deliberately independent of hidden human placements.
        const int split = 1 + a.roll(3);
        for (int i = 0; i < 4; ++i) line[i < split ? i : 4 + i - split] = a.roll(3);
        ready[s] = true;
    }
}

bool Arcade::Cloud::act(Arcade& a, int s, const QJsonObject& in) {
    const auto op = in.value("op").toString();
    const int lane = in.value("lane").toInt(-1);
    if (fighting || ready[s]) return false;
    auto& line = lines[s];
    const int count = 8 - line.count(-1);
    if (op == "place") {
        int slot = in.value("slot").toInt(-1), kind = in.value("kind").toInt(-2);
        if (lane < 0 || lane > 1 || slot < 0 || slot >= 4 || kind < -1 || kind > 2) return false;
        auto& prev = line[lane * 4 + slot];
        if (prev == kind || (prev < 0 && count >= 4)) return false;
        prev = kind;
        if (line.count(-1) != 4) return true;
    } else return false;
    ready[s] = true;
    if (ready.contains(false)) return true;
    fighting = true;
    units.clear();
    for (int i = 0; i < a.capacity; ++i)
        for (int j = 0; j < 8; ++j) {
            const int k = lines[i][j];
            if (k < 0) continue;
            int offset = 65 + (j % 4) * 26 + (i / 2) * 10;
            units.append({i, j / 4, k, i % 2 ? 900 + offset : 100 - offset, (k == 2 ? 13 : 8) + (wind == 2 ? 2 : 0),
                          j % 4, int(units.size())});
        }
    return true;
}

bool Arcade::Cloud::tick(Arcade& a) {
    QVector<int> damage(units.size()), movement(units.size()), killer(units.size(), -1);
    for (int i = 0; i < units.size(); ++i) {
        auto& u = units[i];
        --u.delay;
        int d = u.kind == 0 ? 123 : 62, t = -1;
        for (int j = 0; j < units.size(); ++j) {
            auto& target = units[j];
            if (u.lane == target.lane && u.owner % 2 != target.owner % 2 && std::abs(target.x - u.x) < d) {
                d = std::abs(target.x - u.x);
                t = j;
            }
        }
        if (t < 0)
            movement[i] = (u.owner % 2 ? -1 : 1) * ((u.kind == 1   ? 14
                                                     : u.kind == 2 ? 8
                                                                   : 11) +
                                                    (wind == u.lane ? 3 : 0));
        else if (u.delay <= 0) {
            auto& v = units[t];
            damage[t] += (u.kind == 2 ? 3 : 2) + ((u.kind + 1) % 3 == v.kind ? (wind == 3 ? 4 : 3) : 0);
            if (killer[t] < 0 && damage[t] >= v.hp) killer[t] = u.owner;
            u.delay = u.kind == 0 ? 10 : u.kind == 2 ? 11 : 7;
        }
    }
    for (int i = 0; i < units.size(); ++i) {
        auto& u = units[i];
        u.hp -= damage[i];
        u.x += movement[i];
        if (killer[i] >= 0) ++kills[killer[i]];
        if (u.hp > 0 && (u.owner % 2 ? u.x <= 80 : u.x >= 920)) {
            auto& life = lives[1 - u.owner % 2];
            int hit = std::min(life, 2 + (u.kind == 2) + (wave - 1) / 5);
            life -= hit;
            a.scores[u.owner] += hit;
            u.hp = 0;
        }
    }
    units.removeIf([](auto& u) { return u.hp <= 0; });
    if (lives.contains(0)) {
        a.finished = true;
        a.winner = lives[0] == lives[1] ? -1 : lives[0] > 0 ? 0 : 1;
    } else if (units.empty()) {
        ++wave;
        plan(a);
    }
    return true;
}

QJsonObject Arcade::Cloud::view(const Arcade&, int s) const {
    QJsonArray group;
    for (auto u : units) group.append(QJsonArray{u.owner, u.lane, u.kind, u.x, u.hp, u.id});
    return {{"wave", wave},
            {"wind", wind},
            {"fighting", fighting},
            {"lives", values(lives)},
            {"ready", values(ready)},
            {"line", values(lines[s])},
            {"units", group},
            {"kills", values(kills)}};
}

void Arcade::Islands::setup(Arcade& a) {
    const int n = a.capacity;
    double rotation = a.roll(150) * .001;
    for (int j = 0; j < 2; ++j)
        for (int i = 0; i < 2 * n; ++i) {
            double t = i * std::numbers::pi / n + rotation - (j ? .65 / n : 0);
            const int owner = j == 0 && i % 2 == 0 ? i / 2 : -1;
            ports.append(Port{int(500 - (j ? 230 : 412) * std::cos(t)),
                              int(290 - (j ? 118 : 222) * std::sin(t)),
                              owner,
                              owner < 0 ? 4 + a.roll(3) : 24,
                              0,
                              {}});
            if (owner >= 0) a.scores[owner] = 1;
        }
    ports.append(Port{500, 290, -1, 10, 0, {}});
    captures.fill(0, n);
}

bool Arcade::Islands::act(Arcade& a, int seat, const QJsonObject& in) {
    const int i = in.value("from").toInt(-1), j = in.value("to").toInt(-1);
    if (in.value("op") != "route" || i < 0 || j < 0 || i >= ports.size() || j >= ports.size() ||
        ports[i].owner != seat || !linked(i, j, a.capacity))
        return false;
    auto& routes = ports[i].routes;
    if (routes.removeOne(j)) return true;
    if (routes.size() == 3) return false;
    QSet<int> reached;
    QVector<int> queue{j};
    while (!queue.isEmpty()) {
        int k = queue.takeLast();
        if (k == i) return false;
        if (!reached.contains(k) && ports[k].owner == seat) queue.append(ports[k].routes);
        reached.insert(k);
    }
    routes.append(j);
    sailing = true;
    return true;
}

bool Arcade::Islands::tick(Arcade& a) {
    const int pace = 40 + std::min(78, a.clock / 14);
    pulse += pace;
    if (pulse >= 1000) {
        pulse -= 1000;
        for (int i = 0; i < ports.size(); ++i) {
            auto& p = ports[i];
            if (p.owner < 0) continue;
            if (p.owner >= a.humans && a.clock > 90) {
                int score = 1000, target = -1;
                for (int j = 0; j < ports.size(); ++j)
                    if (linked(i, j, a.capacity)) {
                        const auto& q = ports[j];
                        if (q.owner == p.owner && q.routes.contains(i)) continue;
                        const int cost = q.stock + (q.owner == p.owner ? 60 : 0) + a.roll(5);
                        if (score > cost) {
                            target = j;
                            score = cost;
                        }
                    }
                p.routes.clear();
                if (target >= 0) p.routes.append(target);
            }
            p.stock = std::min(99, p.stock + 1);
            if (p.routes.isEmpty()) continue;
            int amount = std::min(p.stock - 4, 1 + p.stock / 9);
            for (int k = 0; k < amount && ships.size() < 512; ++k) {
                const int to = p.routes[p.cursor++ % p.routes.size()];
                int distance = int(std::hypot(ports[to].x - p.x, ports[to].y - p.y));
                ships.append({i, to, p.owner, -k * 75, distance * 100 / (13 + p.stock / 4)});
                --p.stock;
            }
        }
    }
    for (auto& ship : ships) {
        if ((ship.time += pace) < ship.length) continue;
        auto& p = ports[ship.to];
        if (p.owner == ship.owner) p.stock = std::min(99, p.stock + 1);
        else if (p.stock > 0)
            --p.stock;
        else {
            if (p.owner >= 0) --a.scores[p.owner];
            p.owner = ship.owner;
            p.stock = 1;
            p.routes.clear();
            p.cursor = 0;
            ++captures[p.owner];
            ++a.scores[p.owner];
        }
    }
    ships.removeIf([](const auto& f) { return f.time >= f.length; });
    for (int s = 0; s < a.capacity; ++s)
        if (a.scores[s] == ports.size() &&
            std::none_of(ships.begin(), ships.end(), [&](const auto& f) { return f.owner != s; })) {
            a.winner = s;
            a.finished = true;
        }
    return true;
}
QJsonObject Arcade::Islands::view(const Arcade& a, int) const {
    QJsonArray islands, fleet;
    for (int i = 0; i < ports.size(); ++i) {
        const auto& p = ports[i];
        QJsonArray goals;
        for (int j = 0; j < ports.size(); ++j)
            if (linked(i, j, a.capacity)) goals.append(j);
        islands.append(QJsonArray{p.x, p.y, p.owner, p.stock, values(p.routes), goals});
    }
    for (auto& f : ships)
        if (f.time >= 0) fleet.append(QJsonArray{f.from, f.to, f.owner, 100 * f.time / f.length});
    return {{"ports", islands}, {"ships", fleet}, {"captures", values(captures)}, {"started", sailing}};
}

// Two players keep the 7x6 duel. Pairs use a 9x9 grid. For three teams
// the same cell numbers encode axial coordinates on a hexagon of radius four.
bool Arcade::Relic::playable(int pos, int capacity) {
    if (pos < 0 || pos >= (capacity == 2 ? 42 : 81)) return false;
    return capacity != 6 || std::abs(pos % 9 + pos / 9 - 8) <= 4;
}

int Arcade::Relic::home(int pos, int capacity) {
    if (capacity == 2) return pos >= 35 ? 0 : pos < 7 ? 1 : -1;
    const int x = pos % 9 - 4, y = pos / 9 - 4;
    if (capacity == 6) return y == 4 ? 0 : x + y == -4 ? 1 : x == 4 ? 2 : -1;
    if (std::abs(x) <= 2 && std::abs(y) == 4) return y > 0 ? 0 : capacity == 4 ? 1 : 2;
    if (capacity == 8 && std::abs(y) <= 2 && std::abs(x) == 4) return x < 0 ? 1 : 3;
    return -1;
}

int Arcade::Relic::distance(int from, int to, int capacity) {
    const int w = capacity == 2 ? 7 : 9;
    const int x = from % w - to % w, y = from / w - to / w;
    return capacity == 6 ? std::max({std::abs(x), std::abs(y), std::abs(x + y)}) : std::abs(x) + std::abs(y);
}

void Arcade::Relic::setup(Arcade& a) {
    mana.fill(2, a.capacity);
    duels.fill(0, a.capacity);
    if (a.capacity == 2) {
        QVector<int> kinds{0, 0, 1, 1, 2, 2};
        std::shuffle(kinds.begin(), kinds.end(), a.random);
        for (int s = 0; s < 2; ++s) {
            int i = 0;
            for (int p : {28, 30, 32, 34, 36, 40})
                units.append({s ? 41 - p : p, kinds[i++]});
        }
        stone = 14 + a.roll(14);
        return;
    }
    stone = 40;
    const bool hex = a.teams == 3;
    QVector<int> kinds{0, 1, 2};
    std::shuffle(kinds.begin(), kinds.end(), a.random);
    for (int s = 0; s < a.capacity; ++s) {
        for (int i = 0; i < 3; ++i) {
            int x = hex ? (i == 1 ? -2 : -3) : (i == 0 ? -2 : -1);
            int y = i == 2 ? 4 : 3;
            if (s >= a.teams) x = hex ? -x - y : -x;
            const int rotations = a.sides[s] * (a.teams == 2 ? 2 : 1);
            for (int r = 0; r < rotations; ++r) {
                const int next = hex ? -x - y : -y;
                y = x;
                x = next;
            }
            units.append({40 + x + 9 * y, kinds[i]});
        }
    }
}

// Return the opponent on the destination, -1 for a free cell or -2 for an illegal move.
int Arcade::Relic::target(int i, int dst, int swap, const Arcade& a) const {
    const int n = a.capacity, perSeat = n == 2 ? 6 : 3, w = n == 2 ? 7 : 9;
    if (i < 0 || i >= units.size() || i / perSeat != turn || !playable(dst, n) || swap < -1 || swap > 2) return -2;
    const auto& p = units[i];
    const int d = distance(p.pos, dst, n);
    if (d < 1 || d > 2 ||
        (p.pos / w != dst / w && p.pos % w != dst % w && (n != 6 || p.pos / w + p.pos % w != dst / w + dst % w)))
        return -2;
    const int cost = d - 1 + (swap >= 0 ? 2 : 0);
    if (cost > mana[turn] || (cost && carrier == i)) return -2;
    const int kind = swap < 0 ? p.kind : swap;
    int victim = -1;
    for (int j = 0; j < units.size(); ++j) {
        if (d == 2 && units[j].pos == (dst + p.pos) / 2) return -2;
        if (units[j].pos == dst) {
            if (a.sides[j / perSeat] == a.sides[turn] || (kind + 1) % 3 != units[j].kind) return -2;
            victim = j;
        }
    }
    return victim;
}

bool Arcade::Relic::mobile(const Arcade& a) const {
    const int w = a.capacity == 2 ? 7 : 9, count = a.capacity == 2 ? 6 : 3;
    for (int i = turn * count; i < (turn + 1) * count; ++i)
        for (int step : {-w, 1 - w, -1, 1, w - 1, w})
            for (int k : {-1, 0, 1, 2})
                if (target(i, units[i].pos + step, k, a) != -2) return true;
    return false;
}

bool Arcade::Relic::act(Arcade& a, int s, const QJsonObject& in) {
    if (s != turn || in.value("op") != "move") return false;
    const int i = in.value("unit").toInt(-1), dst = in.value("to").toInt(-1);
    const int swap = in.contains("kind") ? in.value("kind").toInt(-2) : -1;
    const int victim = target(i, dst, swap, a);
    if (victim == -2) return false;
    const int n = a.capacity;
    auto& p = units[i];
    mana[s] -= distance(p.pos, dst, n) - 1 + (swap >= 0 ? 2 : 0);
    from = p.pos;
    to = dst;
    p.pos = dst;
    if (swap >= 0) p.kind = swap;
    auto available = [&](int pos) {
        return std::none_of(units.begin(), units.end(), [&](const auto& unit) { return unit.pos == pos; });
    };
    if (victim >= 0) {
        if (carrier == victim) carrier = i;
        ++duels[s];
        const int side = a.sides[victim / (n == 2 ? 6 : 3)];
        if (n == 2) {
            for (int j = 0; j < 42; ++j) {
                const int k = side ? j : 41 - j;
                if (k != stone && available(k)) {
                    units[victim].pos = k;
                    break;
                }
            }
        } else {
            // A full camp must not prevent a captured piece from returning.
            int best = INT_MAX, spawn = -1;
            for (int camp = 0; camp < 81; ++camp) {
                if (!playable(camp, n) || home(camp, n) != side) continue;
                for (int k = 0; k < 81; ++k) {
                    const int d = distance(k, camp, n);
                    if (d < best && playable(k, n) && k != stone && available(k)) {
                        best = d;
                        spawn = k;
                    }
                }
            }
            units[victim].pos = spawn;
        }
    }
    if (dst == stone) {
        carrier = i;
        stone = -1;
    }
    if (carrier == i && home(dst, n) == a.sides[s]) {
        ++a.scores[s];
        carrier = -1;
        QVector<int> open;
        if (n == 2) {
            for (int j = 14; j < 28; ++j)
                if (available(j)) open.append(j);
        } else {
            int best = INT_MAX;
            for (int k = 0; k < 81; ++k) {
                const int d = distance(k, 40, n);
                if (d > best || !playable(k, n) || home(k, n) >= 0 || !available(k)) continue;
                if (d < best) open.clear();
                open.append(k);
                best = d;
            }
        }
        stone = open[a.roll(open.size())];
    }
    ++moves;
    if (moves % (3 * n) == 0)
        for (auto& v : mana)
            v = std::min(3, v + 1);
    QVector<int> totals(a.teams);
    for (int j = 0; j < n; ++j)
        totals[a.sides[j]] += a.scores[j];
    const int limit = std::max(120, n * 30);
    do {
        turn = (turn + 1) % n;
    } while (n > 2 && turn != s && !mobile(a));
    if (totals[a.sides[s]] >= 2 || moves >= limit || (turn == s && !mobile(a))) {
        a.finished = true;
        const int best = *std::max_element(totals.cbegin(), totals.cend());
        a.winner = totals.count(best) == 1 ? a.sides.indexOf(totals.indexOf(best)) : -1;
    }
    return true;
}

bool Arcade::Relic::tick(Arcade& a) {
    if (turn < a.humans || a.clock % 10) return false;
    const int n = a.capacity, count = n == 2 ? 6 : 3, w = n == 2 ? 7 : 9;
    const int side = a.sides[turn];
    int best = INT_MIN;
    QJsonObject choice;
    for (int i = turn * count; i < (turn + 1) * count; ++i) {
        const auto p = units[i];
        for (int step : {-w, 1 - w, -1, 1, w - 1, w}) {
            if (n != 6 && std::abs(step) == w - 1) continue;
            for (int length : {1, 2}) {
                const int dst = p.pos + step * length;
                for (int k : {-1, 0, 1, 2}) {
                    const int victim = target(i, dst, k, a);
                    if (victim == -2) continue;
                    const bool carrying = carrier == i || (victim >= 0 && carrier == victim) || stone == dst;
                    int d = INT_MAX;
                    if (carrying) {
                        for (int j = 0; j < (n == 2 ? 42 : 81); ++j)
                            if (playable(j, n) && home(j, n) == side) d = std::min(d, distance(dst, j, n));
                    } else if (carrier >= 0 && a.sides[carrier / count] == side) {
                        // An escort should intercept rivals instead of occupying the carrier's next step.
                        for (int j = 0; j < units.size(); ++j)
                            if (a.sides[j / count] != side)
                                d = std::min(d, distance(dst, units[j].pos, n) +
                                                    distance(units[carrier].pos, units[j].pos, n));
                    } else {
                        d = distance(dst, carrier >= 0 ? units[carrier].pos : stone, n);
                    }
                    int value = -5 * d + a.roll(4) - (k >= 0 ? 5 : 0);
                    if (carrying) value += 80;
                    if (victim >= 0) value += 15;
                    if (carrying && !d) value += 200;
                    if (value > best) {
                        best = value;
                        choice = {{"op", "move"}, {"unit", i}, {"kind", k}, {"to", dst}};
                    }
                    break; // Prefer the current element whenever it can reach this cell.
                }
            }
        }
    }
    if (choice.isEmpty()) {
        a.finished = true;
        a.winner = n == 2 ? 0 : -1;
        return true;
    }
    return act(a, turn, choice);
}
QJsonObject Arcade::Relic::view(const Arcade&, int) const {
    QJsonArray rows;
    for (auto u : units)
        rows.append(QJsonArray{u.pos, u.kind});
    return {{"units", rows},  {"stone", stone}, {"carrier", carrier}, {"turn", turn},          {"mana", values(mana)},
            {"moves", moves}, {"from", from},   {"to", to},           {"duels", values(duels)}};
}

// Five simulation steps per second. Positions, energy and scoring stay integral on the host.
void Arcade::Storm::setup(Arcade& a) {
    // Swap one pair of adjacent approaches at both castles. Lane IDs always name islands.
    crossing = a.roll(2);
    links = 1 + a.roll(3); // Left to centre, centre to right, or both.
    wind = a.roll(3);
    power.fill(600, a.capacity);
    credit.fill(0, a.capacity);
    kills.fill(0, a.capacity);
    for (int i = 0; i < a.capacity; ++i) nextBot.append(4 + 3 * (i / 2) + a.roll(4));
}

bool Arcade::Storm::deploy(int s, int lane, int kind) {
    if (lane < 0 || lane >= 3 || kind < 0 || kind >= 3 || power[s] < 200 + kind * 100) return false;
    const auto onLane = [s, lane](const Unit& u) { return u.lane == lane && u.owner % 2 == s % 2; };
    if (std::count_if(units.cbegin(), units.cend(), onLane) >= 5) return false;
    power[s] -= 200 + kind * 100;
    constexpr int vitality[] = {14,13,25};
    units.append({++serial, s, lane, kind, vitality[kind]});
    return true;
}

bool Arcade::Storm::act(Arcade&, int s, const QJsonObject& in) {
    return in.size() == 3 && in.value("op") == "deploy" &&
           deploy(s, in.value("lane").toInt(-1), in.value("kind").toInt(-1));
}

bool Arcade::Storm::tick(Arcade& a) {
    const auto connected = [this](int from, int to) {
        return std::abs(from - to) == 1 && (links & (1 << std::min(from, to)));
    };
    if (a.clock % 75 == 0) wind = (wind + 1 + a.roll(2)) % 3;
    for (int s = 0; s < a.capacity; ++s) {
        power[s] = std::min(800, power[s] + 18);
        if (s < a.humans || a.clock < nextBot[s] || power[s] < 200) continue;
        int lane = 0, best = -100;
        for (int i = 0; i < 3; ++i) {
            int value = a.roll(8) + (i == wind ? 5 : 0);
            for (int other = 0; other < 3; ++other)
                if (connected(i, other) && control[other] == s % 2) value += 2;
            for (const auto& u : units)
                if (u.lane == i) value += u.owner % 2 == s % 2 ? -6 : 1;
            if (value > best) { lane = i; best = value; }
        }
        int kind = a.roll(3);
        for (const auto& u : units) {
            if (u.lane != lane || u.owner % 2 == s % 2) continue;
            if (a.roll(3)) kind = (u.kind + 2) % 3;
            break;
        }
        if (power[s] < 200 + kind * 100 && a.roll(4) == 0) kind = 0;
        nextBot[s] = a.clock + (deploy(s, lane, kind) ? 11 + a.roll(9) : 3);
    }

    // Deployment order is the queue order. Only the two leaders can claim the beacon.
    Unit* front[2][3]{};
    int limit[2][3]{{180,180,180},{180,180,180}};
    constexpr int stride[] = {12,18,10};
    for (auto& unit : units) {
        const int side = unit.owner % 2;
        auto& next = limit[side][unit.lane];
        unit.progress = std::min(next, unit.progress + stride[unit.kind]);
        next = std::max(0, unit.progress - 39);
        if (unit.progress == 180) front[side][unit.lane] = &unit;
        if (unit.wait > 0) --unit.wait;
    }
    for (int lane = 0; lane < 3; ++lane) {
        auto* left = front[0][lane];
        auto* right = front[1][lane];
        control[lane] = -1;
        if (left && right) {
            // Resolve both strikes even on a knockout, so simultaneous hits are symmetric.
            for (int side : {0, 1}) {
                auto& actor = *front[side][lane];
                auto& rival = *front[1-side][lane];
                if (actor.wait) continue;
                constexpr int damage[] = {3,4,5};
                const int hit = damage[actor.kind];
                rival.hp -= (actor.kind + 1) % 3 == rival.kind ? hit * 2 : hit;
                // Read the same start-of-combat front for both sides, independent of lane order.
                for (int other = 0; other < 3; ++other)
                    if (connected(lane, other) && front[side][other] && !front[1-side][other]) --rival.hp;
                actor.wait = 4;
                if (rival.hp <= 0) ++kills[actor.owner];
            }
        } else if (left || right) {
            auto& leader = *(left ? left : right);
            const int side = leader.owner % 2;
            control[lane] = side;
            // Each held bridge yields 0.75 points per second, double on the golden bridge.
            const int gain = lane == wind ? 6 : 3;
            points[side] += gain;
            credit[leader.owner] += gain;
            a.scores[leader.owner] = credit[leader.owner] / 20;
        }
    }
    units.removeIf([](const Unit& u) { return u.hp <= 0; });
    if (std::max(points[0],points[1]) >= 1200) {
        a.finished = true;
        a.winner = points[0] == points[1] ? -1 : points[0] > points[1] ? 0 : 1;
    }
    return true;
}

QJsonObject Arcade::Storm::view(const Arcade& a, int seat) const {
    QJsonArray rows;
    for (const auto& u : units)
        rows.append(QJsonArray{u.id, u.owner, u.lane, u.kind, u.progress, u.hp});
    return {{"crossing",crossing}, {"links",links}, {"units",rows},
            {"wind",wind}, {"seconds",15 - a.clock % 75 / 5},
            {"power",power[seat]}, {"kills",values(kills)},
            {"control",QJsonArray{control[0],control[1],control[2]}},
            {"points",QJsonArray{points[0]/20,points[1]/20}}};
}
