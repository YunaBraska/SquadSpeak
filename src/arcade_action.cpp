#include "arcade.hpp"
#include <numbers>
#include <algorithm>
#include <cmath>

namespace {
constexpr int W = 900, H = 510;
QPointF nearby(QPointF p) {
    return {std::remainder(p.x(), W), std::remainder(p.y(), H)};
}
QPointF wrap(QPointF p) {
    return {std::fmod(p.x() + W, W), std::fmod(p.y() + H, H)};
}
QPointF unit(double angle) {
    return {std::cos(angle), std::sin(angle)};
}
double length(QPointF p) {
    return std::hypot(p.x(), p.y());
}
double direction(QPointF p) {
    return std::atan2(p.y(), p.x());
}
double delta(double angle) {
    return std::remainder(angle, 2 * std::numbers::pi);
}
double precise(double value) {
    return std::round(value * 100) / 100;
}
QPointF spawn(Arcade& a) {
    return {double(32 + a.roll(W - 64)), double(37 + a.roll(H - 74))};
}
} // namespace

void Arcade::Trail::setup(Arcade& a) {
    snakes.resize(a.capacity);
    for (int i = 0; i < snakes.size(); ++i) {
        auto& snake = snakes[i];
        QPointF p(100 + i % 4 * 218 + a.roll(30), 65 + i / 4 * 120 + a.roll(20));
        for (int k = 0; k <= 5; ++k) snake.body.append(p - QPointF(k * 14, 0));
    }
    for (int i = 0; i < 8 + 2 * a.capacity; ++i) fruit.append({spawn(a), i % 5});
    gold = spawn(a);
}

bool Arcade::Trail::act(Arcade&, int s, const QJsonObject& in) {
    auto& p = snakes[s];
    double angle = in.value("angle").toDouble(10);
    if (in.value("op") != "steer" || std::abs(angle) > 7) return false;
    p.aim = angle;
    return true;
}

bool Arcade::Trail::tick(Arcade& a) {
    if (a.clock % 300 == 0) gold = spawn(a);
    for (int i = 0; i < snakes.size(); ++i) {
        auto& q = snakes[i];
        for (auto counter : {&q.safe, &q.shield, &q.magnet})
            if (*counter) --*counter;
        auto& head = q.body[0];
        if (i >= a.humans) {
            double best = 1e6;
            for (const auto& f : fruit) {
                QPointF d = nearby(f.p - head);
                double score = length(d) + (f.kind == 2 ? -18 : 0) + std::abs(delta(direction(d) - q.angle)) * 29;
                if (score < best) {
                    best = score;
                    q.aim = direction(d);
                }
            }
            if (!q.safe && !q.shield) {
                QPointF probe = head + unit(q.aim) * 30;
                for (const auto& other : snakes)
                    for (int j = 0; j < other.body.size(); j += 2) {
                        if (&other == &q && j <= 6) continue;
                        if (length(nearby(probe - other.body[j])) < 17) {
                            q.aim += 1.35;
                            break;
                        }
                    }
            }
        }
        q.angle += std::clamp(delta(q.aim - q.angle), -.85, .85);
        const double pace =
            (.43 + .58 * std::min(1., a.clock / 250.) + .16 * a.clock / (a.duration * 10));
        head = wrap(head + unit(q.angle) * (i >= a.humans ? 8.2 : 11.9) * pace);
        for (int j = 1; j < q.body.size(); ++j) {
            auto d = nearby(q.body[j - 1] - q.body[j]);
            if (length(d) > 14) q.body[j] = wrap(q.body[j - 1] - d * (14 / length(d)));
        }
        for (auto& f : fruit) {
            auto d = nearby(q.body.first() - f.p);
            if (q.magnet && length(d) < 120) f.p = wrap(f.p + d * .42);
            if (length(d) > 22) continue;
            if (f.kind == 3) q.shield = 80;
            if (f.kind == 4) q.magnet = 60;
            q.chain = a.clock - q.last <= 21 ? q.chain + 1 : 1;
            q.last = a.clock;
            int gain = (f.kind == 2 ? 5 : f.kind == 1 ? 2 : 1) + (q.chain % 3 == 0 ? 2 : 0);
            if (a.clock % 300 >= 200 && length(f.p - gold) < 95) gain *= 2;
            a.scores[i] += gain;
            q.body.append(q.body.last());
            q.longest = std::max(q.longest, int(q.body.size()) - 1);
            f.p = spawn(a);
            f.kind = std::min(4, a.roll(10) / 2);
        }
        if (q.safe) continue;
        bool hit = false;
        for (const auto& other : snakes)
            for (int k = &other == &q ? 7 : 1; k < other.body.size(); ++k)
                if (length(nearby(q.body.first() - other.body[k])) < 14) {
                    hit = true;
                    break;
                }
        if (hit) {
            ++q.collisions;
            q.safe = 16;
            if (q.shield) q.shield = 0;
            else {
                q.body.resize(std::max(4, int(q.body.size() * 3 / 4)));
                q.chain = 0;
            }
        }
    }
    if (a.clock >= a.duration * 10) {
        a.finished = true;
        a.winner = a.high();
    }
    return true;
}
QJsonObject Arcade::Trail::view(const Arcade& a, int) const {
    QJsonArray rows, items;
    for (const auto& s : snakes) {
        QJsonArray body;
        // A sparse polyline bounds transport size without limiting growth or collision checks.
        int stride = std::max(1, (int(s.body.size()) + 149) / 150);
        for (int j = 0; j < s.body.size(); j += stride)
            body.append(std::min(899, int(s.body[j].x())) + 1000 * int(s.body[j].y()));
        rows.append(
            QJsonArray{body, s.body.size() - 1, s.longest, s.collisions, s.shield, s.magnet, s.safe});
    }
    for (auto f : fruit) items.append(QJsonArray{int(f.p.x()), int(f.p.y()), f.kind});
    return {{"snakes", rows},
            {"fruit", items},
            {"gold", a.clock % 300 >= 200 ? QJsonArray{int(gold.x()), int(gold.y())} : QJsonArray{}},
            {"seconds", a.duration - a.clock / 10}};
}

void Arcade::Neon::setup(Arcade& a) {
    const int n = 25 + 2 * (a.capacity / 2), mid = n / 2;
    theme = a.roll(4);
    for (int y = 0; y < n; ++y) {
        QString row(n, '.');
        for (int x = 0; x < n; ++x)
            if (!x || !y || x == n - 1 || y == n - 1) row[x] = '1';
        map.append(row);
    }
    // Even-grid islands of cover leave the intervening corridors connected.
    for (int y = 2; y < n - 2; y += 2)
        for (int x = 2; x < n - 2; x += 2) {
            if (y == mid || x == mid || a.roll(4) == 0) continue;
            auto tile = QChar('1' + a.roll(3));
            map[y][x] = map[n - 1 - y][n - 1 - x] = tile;
            if (a.roll(3) == 0 && x + 1 != mid) map[y][x + 1] = map[n - 1 - y][n - 2 - x] = tile;
        }
    for (int i = 0; i < a.capacity; ++i) {
        const auto angle = 2 * std::numbers::pi * i / a.capacity;
        QPointF p = QPointF(mid, mid) + unit(angle) * (mid - 3);
        const int x = int(p.x()) | 1, y = int(p.y()) | 1;
        map[y][x] = '.';
        Pilot pilot;
        pilot.p = {x + .5, y + .5};
        pilot.angle = direction(QPointF(n * .5, n * .5) - pilot.p);
        pilot.reload = i >= a.humans ? 30 + a.roll(12) : 0;
        pilots.append(pilot);
    }
    radar.fill(QVector<QJsonArray>(a.capacity), a.capacity);
    QSet<int> occupied;
    for (int i = 0; i < 10 + a.capacity; ++i) {
        int x = mid, y = mid;
        while (occupied.contains(x + n * y)) {
            x = 1 + a.roll(mid) * 2;
            y = 1 + a.roll(mid) * 2;
        }
        occupied.insert(x + n * y);
        gems.append({{x + .5, y + .5}, i % 2 == 0 ? 0 : i % 4 == 1 ? 1 : 2});
    }
}

bool Arcade::Neon::clear(QPointF from, QPointF to) const {
    const int count = std::max(1, int(std::ceil(length(to - from) * 8)));
    for (int i = 1; i <= count; ++i) {
        const auto p = from + (to - from) * (double(i) / count);
        if (p.x() < 1 || p.y() < 1 || p.x() >= map.size() - 1 || p.y() >= map.size() - 1 ||
            map[int(p.y())][int(p.x())] != '.')
            return false;
    }
    return true;
}

bool Arcade::Neon::act(Arcade& a, int s, const QJsonObject& in) {
    auto& me = pilots[s];
    if (!me.lives || a.finished) return false;
    const auto op = in.value("op").toString();
    if (op == "walk") {
        const double angle = in.value("angle").toDouble(10), x = in.value("x").toDouble(5),
                     y = in.value("y").toDouble(5);
        if (std::abs(x) > 1 || std::abs(y) > 1 || std::abs(angle) > 7) return false;
        me.angle = angle;
        me.move = QPointF(x, y);
        me.moveUntil = a.clock + 4;
        return true;
    }
    if (op == "repair" && !me.heal) {
        int who = s;
        for (int j = 0; j < a.capacity; ++j)
            if (a.sides[j] == a.sides[s] && pilots[j].lives && pilots[j].hp < 3 && length(me.p - pilots[j].p) < 4 &&
                clear(me.p, pilots[j].p))
                if (pilots[j].hp < pilots[who].hp) who = j;
        if (pilots[who].hp >= 3) return false;
        ++pilots[who].hp;
        me.heal = 80;
        ++me.saves;
        return true;
    }
    if (op != "pulse" || me.reload || !me.energy) return false;
    double angle = in.value("angle").toDouble(10);
    if (std::abs(angle) > 7) return false;
    me.angle = angle;
    --me.energy;
    ++me.shots;
    me.reload = s >= a.humans ? 26 + a.roll(15) : 5;
    int victim = -1;
    double distance = 25;
    for (int j = 0; j < a.capacity; ++j) {
        auto& v = pilots[j];
        const auto diff = v.p - me.p;
        if (!v.lives || v.invul || a.sides[j] == a.sides[s] || length(diff) >= distance) continue;
        if (std::abs(delta(direction(diff) - me.angle)) > std::max(.038, std::atan2(.35, length(diff))) ||
            !clear(me.p, v.p))
            continue;
        victim = j;
        distance = length(diff);
    }
    if (victim < 0) return true;
    auto& v = pilots[victim];
    v.hp = std::max(0, v.hp - (me.boost ? 2 : 1));
    v.flash = 4;
    ++me.hits;
    ++a.scores[s];
    if (!v.hp) {
        --v.lives;
        ++a.scores[s];
        if (v.lives) {
            v.hp = 3;
            v.energy = 8;
            v.invul = 20;
            v.boost = 0;
            v.p = QPointF(1.5 + 2 * a.roll((map.size() - 1) / 2), 1.5 + 2 * a.roll((map.size() - 1) / 2));
        } else
            for (int i = 0; i < a.capacity; ++i)
                if (a.sides[i] == a.sides[s]) radar[i][victim] = {precise(v.p.x()), precise(v.p.y()), a.clock, true};
    }
    return true;
}

bool Arcade::Neon::tick(Arcade& a) {
    for (auto& g : gems)
        if (g.wait) --g.wait;
    QSet<int> alive;
    QVector<int> points(a.teams);
    for (int i = 0; i < a.capacity; ++i) {
        auto& p = pilots[i];
        if (!p.lives) continue;
        for (auto counter : {&p.reload, &p.invul, &p.heal, &p.boost, &p.flash})
            if (*counter) --*counter;
        if (i >= a.humans) {
            double nearest = 1e6;
            QPointF goal;
            for (int j = 0; j < a.capacity && p.energy; ++j)
                if (a.sides[i] != a.sides[j] && pilots[j].lives) {
                    double d = length(pilots[j].p - p.p) + (clear(p.p, pilots[j].p) ? 0 : 20);
                    if (d < nearest) {
                        nearest = d;
                        goal = pilots[j].p;
                    }
                }
            for (auto& g : gems)
                if (!g.wait && !g.kind && !p.energy && length(p.p - g.p) < nearest) {
                    nearest = length(p.p - g.p);
                    goal = g.p;
                }
            if (nearest < 1e6) {
                if (nearest < 12 && !p.reload && p.energy)
                    act(a, i, {{"op", "pulse"}, {"angle", direction(goal - p.p) + (a.roll(9) - 4) * .024}});
                if (clear(p.p, goal)) p.angle = direction(goal - p.p);
                else if (a.clock % 5 == 1 || !clear(p.p, p.p + unit(p.angle) * .26)) {
                    const int n = map.size(), start = int(p.p.y()) * n + int(p.p.x()),
                              end = int(goal.y()) * n + int(goal.x());
                    QVector<int> queue{start}, first(n * n, -1);
                    first[start] = start;
                    for (int j = 0; j < queue.size() && first[end] < 0; ++j)
                        for (int d : {-1, 1, -n, n}) {
                            int k = queue[j] + d;
                            if (first[k] < 0 && map[k / n][k % n] == '.') {
                                first[k] = queue[j] == start ? k : first[queue[j]];
                                queue.append(k);
                            }
                        }
                    if (first[end] >= 0) p.angle = direction(QPointF(first[end] % n + .5, first[end] / n + .5) - p.p);
                }
            }
            p.move = nearest < 2 ? QPointF(.45, 0) : QPointF(0, 1);
        } else if (a.clock > p.moveUntil)
            p.move = {};
        auto d = (unit(p.angle) * p.move.y() + unit(p.angle + std::numbers::pi / 2) * p.move.x()) *
                 ((i < a.humans ? .245 : .12) / std::max(1., length(p.move)));
        for (auto step : {QPointF(d.x(), 0), QPointF(0, d.y())})
            if (clear(p.p, p.p + step * 1.35)) p.p += step;
        for (auto& g : gems)
            if (!g.wait && length(g.p - p.p) < .8) {
                if (!g.kind) {
                    if (p.energy == 8) continue;
                    p.energy = 8;
                    ++p.cells;
                } else if (g.kind == 1) {
                    if (p.hp >= 3) continue;
                    ++p.hp;
                    ++p.saves;
                } else
                    p.boost = 50;
                g.wait = 70;
            }
    }
    for (int i = 0; i < a.capacity; ++i) {
        points[a.sides[i]] += a.scores[i];
        if (!pilots[i].lives) continue;
        alive.insert(a.sides[i]);
        for (int j = 0; j < a.capacity; ++j) {
            auto& target = pilots[j];
            auto diff = target.p - pilots[i].p;
            if (a.sides[j] != a.sides[i] &&
                (length(diff) > 19 || std::abs(delta(direction(diff) - pilots[i].angle)) > .68 ||
                 !clear(pilots[i].p, target.p)))
                continue;
            for (int k = 0; k < a.capacity; ++k)
                if (a.sides[i] == a.sides[k])
                    radar[k][j] = {precise(target.p.x()), precise(target.p.y()), a.clock, !target.lives};
        }
    }
    int lead = -1, high = -1;
    for (int i : alive) {
        if (points[i] > high) {
            lead = i;
            high = points[i];
        } else if (points[i] == high)
            lead = -1;
    }
    if (alive.size() <= 1 || a.clock >= a.duration * 10 || high >= 8 + 4 * ((a.capacity - 1) / a.teams)) {
        a.finished = true;
        a.winner = lead < 0 ? -1 : a.sides.indexOf(lead);
    }
    return true;
}
QJsonObject Arcade::Neon::view(const Arcade& a, int s) const {
    QJsonArray list, items, known;
    for (int i = 0; i < pilots.size(); ++i) {
        const auto& p = pilots[i];
        const auto& mark = radar[s][i];
        const bool seen =
            a.sides[i] == a.sides[s] || (!mark.isEmpty() && mark[2].toInt() == a.clock && !mark[3].toBool());
        list.append(QJsonArray{seen ? precise(p.p.x()) : -1., seen ? precise(p.p.y()) : -1.,
                               seen ? precise(p.angle) : 0., seen ? p.hp : 0, p.lives, seen ? p.energy : 0,
                               seen ? p.reload : 0, seen ? p.heal : 0, seen ? p.boost : 0, seen ? p.flash : 0, p.hits,
                               p.shots, p.cells, p.saves});
    }
    for (const auto& g : gems)
        if (!g.wait) items.append(QJsonArray{g.p.x(), g.p.y(), g.kind});
    for (auto row : radar[s])
        if (!row.isEmpty() && (row[3].toBool() || a.clock - row[2].toInt() < 50)) {
            row[2] = a.clock - row[2].toInt();
            known.append(row);
        } else
            known.append(QJsonArray{});
    return {{"pilots", list},
            {"gems", items},
            {"map", QJsonArray::fromStringList(map)},
            {"theme", theme},
            {"seconds", a.duration - a.clock / 10},
            {"radar", known}};
}
