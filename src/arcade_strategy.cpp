#include "arcade.hpp"
#include <algorithm>
#include <cmath>
#include <numbers>
#include <utility>

namespace {
template <typename T> QJsonArray values(const QVector<T>& v) {
    QJsonArray r;
    for (const auto x : v) r.append(x);
    return r;
}
bool baseLinked(int a, int b, int players) {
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
    ready.fill(false, a.capacity);
    if (lines.isEmpty()) {
        // Both armies keep the same seeded conditions for the whole match.
        wind = a.roll(5);
        lines.fill(QVector<int>(8, -1), a.capacity);
        kills.fill(0, a.capacity);
        lives.fill(24 + 4 * a.capacity, 2);
    }
    for (auto& line : lines) line.fill(-1);
    fillBots(a);
}

void Arcade::Cloud::begin(Arcade& a) {
    fighting = true;
    blocks = {};
    strikes = {};
    breached[0] = breached[1] = 0;
    scorers.fill(QJsonArray{},a.capacity);
    lastDuel[0] = lastDuel[1] = -1;
    units.clear();
    for (int i = 0; i < a.capacity; ++i)
        for (int j = 0; j < 8; ++j) {
            const int k = lines[i][j];
            if (k < 0) continue;
            const int offset = 65 + (j % 4) * 26 + (i / 2) * 10;
            units.append({i, j / 4, k, i % 2 ? 900 + offset : 100 - offset,
                          (k == 2 ? 13 : 8) + (wind == 2 ? 2 : 0), j % 4,
                          int(units.size()), j % 4});
        }
}

void Arcade::Cloud::fillBots(Arcade& a) {
    if (fighting || lines.size() != a.capacity) return;
    for (int s = 0; s < a.capacity; ++s) {
        if (!a.bot(s) || ready[s]) continue;
        auto& line = lines[s];
        // Three personalities favour a forward wall, a swarm, or a balanced flank.
        const auto bot = a.profile(s);
        const int style = bot.style;
        const int order[3][8] = {{0, 4, 1, 5, 2, 6, 3, 7},
                                 {0, 1, 2, 3, 4, 5, 6, 7},
                                 {1, 6, 2, 5, 0, 7, 3, 4}};
        int count = 8 - line.count(-1);
        const bool firstDeployment = count == 0;
        // A single exposed flank last wave takes priority over this wave's wind.
        const int loss = breached[s % 2];
        int focus = bot.skill && (loss == 1 || loss == 2) ? loss - 1 :
                    wind < 2 && bot.skill ? wind : a.roll(2);
        // Share coverage between allied formations. Never consult the
        // opposing team's orders, or change a disconnected player's picks.
        int allies[2]{};
        for(int j=s%2;j<a.capacity;j+=2) if(j!=s && ready[j])
            for(int k=0;k<8;++k) allies[k/4]+=lines[j][k]>=0;
        if(allies[focus] && (!allies[1-focus] || (bot.support>=2 && allies[focus]-allies[1-focus]>=4)))
            focus=1-focus;
        const int flip = focus * 4;
        for (int slot : order[style]) {
            const int j = slot ^ flip;
            if (count >= 4) break;
            if (line[j] >= 0) continue;
            const int kind = style == BotProfile::Cautious ? (j % 4 == 0 ? 2 : 1)
                           : style == BotProfile::Bold ? 0 : (j + wave + wind) % 3;
            line[j] = a.roll(16) < 3 - bot.skill + bot.curiosity ? a.roll(3) : kind;
            ++count;
        }
        // One counter at the front, based only on a public result. Never
        // rewrite a human's partial deployment during a disconnect.
        if (bot.skill && count == 4 && firstDeployment) {
            for (int road : {focus, 1-focus}) {
                const int duel = lastDuel[road];
                if (duel < 0 || duel / 9 == s % 2) continue;
                auto first = line.begin() + 4 * road;
                auto defender = std::find_if(first, first+4, [](int kind) { return kind>=0; });
                if (defender == first+4) continue;
                *defender = (duel / 3 + 2) % 3;
                break;
            }
        }
        ready[s] = count == 4;
    }
    if (!ready.contains(false)) begin(a);
}

bool Arcade::Cloud::act(Arcade& a, int s, const QJsonObject& in) {
    if (fighting || ready[s] || in.size() != 4 || in.value("op") != "place") return false;
    const int lane = in.value("lane").toInt(-1), slot = in.value("slot").toInt(-1),
              kind = in.value("kind").toInt(-2);
    if (lane < 0 || lane > 1 || slot < 0 || slot >= 4 || kind < -1 || kind > 2) return false;
    auto& line = lines[s];
    auto& prev = line[lane * 4 + slot];
    if (prev == kind || (prev < 0 && line.count(-1) <= 4)) return false;
    prev = kind;
    if (line.count(-1) != 4) return true;
    ready[s] = true;
    if (!ready.contains(false)) begin(a);
    return true;
}

bool Arcade::Cloud::tick(Arcade& a) {
    blocks = {};
    strikes = {};
    QVector<int> damage(units.size()), movement(units.size()), killer(units.size(), -1);
    auto strike = [&](int target, int amount, int attacker) {
        damage[target] += amount;
        if (killer[target] < 0 && damage[target] >= units[target].hp) {
            const auto& victor = units[attacker];
            const auto& fallen = units[target];
            killer[target] = victor.owner;
            // Last confirmed casualty per road, never the next hidden formation.
            lastDuel[fallen.lane] = (victor.owner % 2) * 9 + victor.kind * 3 + fallen.kind;
        }
    };
    for (int i = 0; i < units.size(); ++i) {
        auto& u = units[i];
        --u.delay;
        int range = u.kind == 0 ? 123 : 62, target = -1;
        for (int j = 0; j < units.size(); ++j) {
            const auto& v = units[j];
            if (u.lane == v.lane && u.owner % 2 != v.owner % 2 && std::abs(v.x - u.x) < range) {
                range = std::abs(v.x - u.x);
                target = j;
            }
        }
        int neighbours = 0;
        bool frontGiant = false;
        for (const auto& ally : units) {
            if (ally.owner != u.owner || ally.lane != u.lane || ally.id == u.id) continue;
            if (ally.kind == 0 && std::abs(ally.x - u.x) <= 95) ++neighbours;
            if (ally.kind == 2 && ally.slot < u.slot) frontGiant = true;
        }
        if (target < 0) {
            int speed = (u.kind == 1 ? 11 : u.kind == 2 ? 7 : 9);
            if (u.kind == 0 && neighbours >= 2) speed += 2;
            if (u.slot == 0 && u.kind == 2) --speed;
            if (wind == u.lane) speed += 2;
            movement[i] = (u.owner % 2 ? -1 : 1) * speed;
        } else if (u.delay <= 0) {
            auto& v = units[target];
            int hit = (u.kind == 2 ? 3 : 2) + ((u.kind + 1) % 3 == v.kind ? 3 : 0);
            if (u.kind == 0 && neighbours >= 2) hit += 2;
            if (u.kind == 1 && frontGiant) ++hit;
            if (wind == 3 && u.kind == 0) ++hit;
            if (wind == 4 && u.slot == 0 && u.kind == 2) ++hit;
            hit = strikePower(hit, a.botSeed, a.clock, u.id);
            // A giant absorbs part of the first hit aimed at a unit behind it.
            for (int g = 0; g < units.size(); ++g) {
                auto& guard = units[g];
                const int ahead = (v.owner % 2 ? -1 : 1) * (guard.x - v.x);
                if (guard.owner != v.owner || guard.lane != v.lane || guard.kind != 2 ||
                    guard.guarded || guard.slot >= v.slot || ahead <= 0 || ahead > 110) continue;
                guard.guarded = true;
                // Two public formation slots. No persistent flag or predicted block.
                blocks.append(guard.id * 64 + v.id);
                const int absorbed = (hit + 1) / 2;
                strike(g, absorbed, i);
                hit -= absorbed;
                break;
            }
            strikes.append(u.id * 64 + v.id);
            strike(target, hit, i);
            u.delay = u.kind == 0 ? 12 : u.kind == 2 ? 13 : 9;
        }
    }
    for (int i = 0; i < units.size(); ++i) {
        auto& u = units[i];
        u.hp -= damage[i];
        u.x += movement[i];
        if (killer[i] >= 0) ++kills[killer[i]];
        if (u.hp > 0 && (u.owner % 2 ? u.x <= 80 : u.x >= 920)) {
            auto& life = lives[1 - u.owner % 2];
            const int hit = std::min(life, 1 + (u.kind == 2) + (wave - 1) / 8);
            life -= hit;
            breached[1 - u.owner % 2] |= 1 << u.lane;
            // Three kinds per lane, at most four successes per seat and wave.
            if (hit) scorers[u.owner].append(3*u.lane+u.kind);
            a.scores[u.owner] += hit;
            u.hp = 0;
        }
    }
    units.removeIf([](const auto& u) { return u.hp <= 0; });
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
    for (const auto& u : units) group.append(QJsonArray{u.owner, u.lane, u.kind, u.x, u.hp, u.id});
    QJsonObject view{{"wave", wave}, {"wind", wind}, {"fighting", fighting},
            {"lives", values(lives)}, {"ready", values(ready)}, {"line", values(lines[s])},
            {"units", group}, {"kills", values(kills)}};
    if (!fighting && (lastDuel[0]>=0 || lastDuel[1]>=0))
        view.insert("duels",QJsonArray{lastDuel[0],lastDuel[1]});
    if (!fighting && breached[s%2]) view.insert("breach",breached[s%2]);
    if (!fighting && !scorers.value(s).isEmpty()) view.insert("scorers",scorers[s]);
    if (fighting && !blocks.isEmpty()) view.insert("blocks", blocks);
    if (fighting && !strikes.isEmpty()) view.insert("strikes", strikes);
    return view;
}

bool Arcade::Islands::linked(int from, int to, int capacity) const {
    if (from < 0 || to < 0 || from == to || from >= ports.size() || to >= ports.size()) return false;
    const int ring = 2 * capacity;
    // Coastal routes remain open. Crossings shift with the tide.
    if (baseLinked(from, to, capacity)) {
        const int lo = std::min(from, to), hi = std::max(from, to);
        if (hi == ring * 2 || lo / ring == hi / ring) return true;
        return (lo + hi + tide) % 4 != 0;
    }
    // A lighthouse extends its own outgoing routes beyond the reefs.
    if (ports[from].type != 3) return false;
    if (from == ring * 2) return to < ring;
    if (to == ring * 2) return true;
    return from / ring == to / ring &&
           (std::abs(from % ring - to % ring) == 2 || std::abs(from % ring - to % ring) == ring - 2);
}

void Arcade::Islands::refreshRoutes(int capacity) {
    targets.fill(QJsonArray{},ports.size());
    for (int i=0; i<ports.size(); ++i)
        for (int j=0; j<ports.size(); ++j)
            if (linked(i,j,capacity)) targets[i].append(j);
}

void Arcade::Islands::setup(Arcade& a) {
    const int n = a.capacity;
    const double rotation = a.roll(150) * .001;
    tide = a.roll(4);
    nextTide = (tide + 1 + a.roll(3)) % 4;
    QVector<int> types{0,1,2,3,4,5};
    Arcade::shuffle(types, a.random);
    const int coast = 4 + a.roll(3), inland = 4 + a.roll(3);
    for (int j = 0; j < 2; ++j)
        for (int i = 0; i < 2 * n; ++i) {
            const double t = i * std::numbers::pi / n + rotation - (j ? .65 / n : 0);
            const int owner = j == 0 && i % 2 == 0 ? i / 2 : -1;
            const int type = owner >= 0 ? 0 : types[j == 0 ? 0 : 1 + (i % n) % (types.size() - 1)];
            // Sailing distances belong to the circular sea, not the screen projection.
            const double radius = j ? 174. : 317.;
            ports.append(Port{QPointF(-radius * std::cos(t), -radius * std::sin(t)),
                              owner, owner >= 0 ? 24 : j ? inland : coast, 0, {}, type, type == 0 ? 3 : 0,
                              owner >= 0 ? 2 : 0});
            if (owner >= 0) a.scores[owner] = 1;
        }
    const int type = types.last();
    ports.append(Port{{}, -1, 10, 0, {}, type, type == 0 ? 3 : 0});
    captures.fill(0, n);
    refreshRoutes(n);
}

bool Arcade::Islands::act(Arcade& a, int seat, const QJsonObject& in) {
    const int i = in.value("from").toInt(-1), j = in.value("to").toInt(-1);
    if (in.value("op") != "route" || i < 0 || j < 0 || i >= ports.size() || j >= ports.size() ||
        ports[i].owner != seat) return false;
    auto& routes = ports[i].routes;
    if (routes.removeOne(j)) return true;
    if (!linked(i, j, a.capacity) || routes.size() >= routeLimit) return false;
    QSet<int> reached;
    QVector<int> queue{j};
    while (!queue.isEmpty()) {
        const int k = queue.takeLast();
        if (k == i) return false;
        if (!reached.contains(k) && ports[k].owner == seat) queue.append(ports[k].routes);
        reached.insert(k);
    }
    routes.append(j);
    sailing = true;
    return true;
}

bool Arcade::Islands::tick(Arcade& a) {
    if (a.clock % 150 == 0) {
        tide = nextTide;
        nextTide = (tide + 1 + a.roll(3)) % 4;
        refreshRoutes(a.capacity);
        for (int i = 0; i < ports.size(); ++i) {
            ports[i].cursor = 0;
        }
    }
    // Let the first trade routes establish before the fleet cadence peaks.
    const int pace = 29 + std::min(74, a.clock / 30);
    pulse += pace;
    if (pulse >= 1000) {
        pulse -= 1000;
        QVector<int> trade(ports.size()), incoming(ports.size());
        for (const auto& ship:std::as_const(ships))
            if (ship.time>=0 && ship.owner!=ports[ship.to].owner) ++incoming[ship.to];
        for (int i = 0; i < ports.size(); ++i) {
            const auto& p = ports[i];
            if (p.owner < 0 || p.type != 4) continue;
            for (int j = 0; j < ports.size(); ++j)
                if (ports[j].owner == p.owner && linked(i, j, a.capacity)) ++trade[j];
        }
        // Concentrate the final offensive on one reachable enemy island.
        QVector<int> focus(a.capacity, -1);
        const bool occupied = std::none_of(ports.cbegin(), ports.cend(),
                                           [](const auto& port) { return port.owner < 0; });
        if (occupied) {
            for (int s = 0; s < a.capacity; ++s) {
                int best = INT_MAX;
                for (int j = 0; j < ports.size(); ++j) {
                    if (ports[j].owner == s) continue;
                    int sources = 0;
                    for (int i = 0; i < ports.size(); ++i)
                        if (ports[i].owner == s && linked(i, j, a.capacity)) ++sources;
                    if (!sources) continue;
                    // A weak harbour under fire from several fleets is expensive
                    // to hold. Prefer a quieter flank over endless reconquests.
                    const int cost = ports[j].stock + 2 * ports[j].armor - 4 * sources
                                   + (2 + a.profile(s).skill) * incoming[j];
                    if (cost < best) { best = cost; focus[s] = j; }
                }
            }
        }
        // Rotate the order of equivalent ports on each salvo. Fixed array
        // order otherwise gives early seats first access to contested landings.
        const int ring = 2 * a.capacity;
        const int offset = 2 * (salvo++ % a.capacity);
        for (int k = 0; k < int(ports.size()); ++k) {
            const int i = k == ring * 2 ? k : (k / ring) * ring + (k + offset) % ring;
            auto& p = ports[i];
            if (p.owner < 0) continue;
            if (a.bot(p.owner) && (a.clock>90 || incoming[i])) {
                const auto bot=a.profile(p.owner);
                // React to fleets already at sea. Keep the route rules (including
                // cycle prevention) identical for human and computer captains.
                int relief=-1, need=0;
                for(int j=0;j<ports.size();++j) {
                    const auto& ally=ports[j];
                    if(j==i || ally.owner!=p.owner || !incoming[j] || !linked(i,j,a.capacity)) continue;
                    const int missing=incoming[j]+bot.support-ally.stock-ally.armor;
                    if(missing>need) {need=missing;relief=j;}
                }
                if (relief >= 0 && p.stock > 8) {
                    // A route is a toggle. Keep a working supply line until the
                    // threat passes, even if the offensive target changes.
                    if (!p.routes.contains(relief)) {
                        const int paused = p.routes.size() == routeLimit ? p.routes.takeLast() : -1;
                        if (!act(a,p.owner,{{"op","route"},{"from",i},{"to",relief}}) && paused >= 0)
                            p.routes.append(paused);
                    }
                } else if (focus[p.owner] >= 0 && linked(i, focus[p.owner], a.capacity)) {
                    p.routes = {focus[p.owner]};
                    sailing = true;
                } else {
                    int best = 10000, target = -1;
                    for (int j = 0; j < ports.size(); ++j) {
                        if (!linked(i, j, a.capacity) || ports[j].owner == p.owner || p.routes.contains(j)) continue;
                        const auto& port = ports[j];
                        const bool preferred = bot.style == BotProfile::Cautious ? port.owner < 0
                                             : bot.style == BotProfile::Bold ? port.owner >= 0 : port.type == 2;
                        const int cost = port.stock + port.armor * 2 + a.roll(8 - 3 * bot.skill)
                                       - (preferred ? 5 : 0);
                        if (cost < best) { best = cost; target = j; }
                    }
                    if (target >= 0) {
                        // A captured port turns its attack route into a supply line.
                        // Reuse a spare line before abandoning a contested front.
                        if (p.routes.size() == routeLimit) {
                            int spare = -1;
                            for (int j : p.routes) {
                                if (ports[j].owner != p.owner || incoming[j]) continue;
                                if (spare < 0 || ports[j].stock > ports[spare].stock) spare = j;
                            }
                            if (spare >= 0) p.routes.removeOne(spare);
                        }
                        if (p.routes.size() < routeLimit)
                            act(a, p.owner, {{"op","route"},{"from",i},{"to",target}});
                    }
                }
            }
            if (p.type == 0) p.armor = std::min(3, p.armor + 1);
            // Volcanoes pause during the highest tide.
            const int production = p.type == 5 ? (tide == 3 ? 0 : 3) : p.type == 2 ? 2 : 1;
            p.stock = std::min(99, p.stock + production + std::min(2, trade[i]));
            // Growth is permanent until conquest. Dispatching ships must not shrink a town.
            p.level = std::max(p.level, std::min(3, p.stock / 12));
            QVector<int> active;
            for (int j : p.routes) if (linked(i, j, a.capacity)) active.append(j);
            if (active.isEmpty()) continue;
            const int reserve = 4 + std::min(8,incoming[i]);
            const int amount = std::min(p.stock - reserve, 1 + p.stock / 9 + (p.type == 2 ? 1 : 0));
            for (int k = 0; k < amount && ships.size() < 512; ++k) {
                const int to = active[p.cursor++ % active.size()];
                const auto leg = ports[to].position - p.position;
                const int distance = qRound(std::hypot(leg.x(), leg.y()));
                // Reefs slow ships, currents help in one direction, and a whirlpool
                // near the center changes with the tide.
                int factor = 100;
                // Equivalent legs have the same reefs and current, including
                // the one crossing from the last harbour back to the first.
                const bool coastal = i / ring == to / ring;
                const bool forward = coastal ? (to - i + ring) % ring <= ring / 2 : to > i;
                if ((i % 2 + 2 * (i / ring) + int(forward) + tide) % 5 == 0) factor += 35;
                factor += forward == (tide % 2 == 0) ? -15 : 15;
                if (i == int(ports.size()) - 1 || to == int(ports.size()) - 1) factor += tide % 2 ? 30 : -25;
                const int speed = 13 + p.stock / 4 + (p.type == 1 ? 8 : 0);
                ships.append({i, to, p.owner, -k * 75, std::max(1, distance * factor / speed)});
                --p.stock;
            }
        }
        // Every ship advances by the same amount. Only departures change
        // arrival order. Keep the published order and the combat order identical.
        std::stable_sort(ships.begin(), ships.end(), [](const Ship& x, const Ship& y) {
            return x.length - x.time < y.length - y.time;
        });
    }
    for (auto& ship : ships) {
        if ((ship.time += pace) < ship.length) continue;
        auto& p = ports[ship.to];
        if (p.owner == ship.owner) p.stock = std::min(99, p.stock + 1);
        else if (p.stock > 0) --p.stock;
        else if (p.armor > 0) --p.armor;
        else {
            defendingCaptain = -1;
            if (p.owner >= 0) --a.scores[p.owner];
            p.owner = ship.owner;
            p.stock = 1;
            p.armor = p.type == 0 ? 3 : 0;
            p.level = 0;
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
    fleet = {};
    for (const auto& f : std::as_const(ships))
        if (f.time >= 0) fleet.append(QJsonArray{f.from, f.to, f.owner, 100 * f.time / f.length});
    return true;
}

QJsonObject Arcade::Islands::view(const Arcade& a, int) const {
    QJsonArray islands;
    for (int i = 0; i < ports.size(); ++i) {
        const auto& p = ports[i];
        islands.append(QJsonArray{qRound(500 + 1.30 * p.position.x()), qRound(290 + .70 * p.position.y()),
                                  p.owner, p.stock, values(p.routes), targets[i], p.type, p.armor, p.level});
    }
    return {{"ports", islands}, {"ships", fleet}, {"captures", values(captures)}, {"started", sailing},
            {"tide", tide}, {"nextTide", nextTide}, {"tideSeconds", 15 - a.clock % 150 / 10}};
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

// Use the same race for the opening and subsequent deliveries. Prefer
// cells outside both players' leap lanes, then equal approach distances.
static int duelRelic(Arcade& a, const QVector<Arcade::Relic::Piece>& units) {
    QVector<int> open;
    std::pair<int, int> best{-1, 0};
    for (int cell = 14; cell < 28; ++cell) {
        int nearest[2] = {99, 99};
        bool leap = false;
        for (int i = 0; i < units.size(); ++i) {
            const int pos = units[i].pos;
            const int steps = Arcade::Relic::distance(cell, pos, 2);
            int& d = nearest[i / 6];
            d = std::min(d, steps);
            if (steps == 2 && (pos / 7 == cell / 7 || pos % 7 == cell % 7)) leap = true;
        }
        const int gap = std::min(nearest[0], nearest[1]);
        if (!gap) continue;
        const int safety = gap == 1 ? 0 : (leap ? 1 : 2);
        const std::pair priority{safety, -std::abs(nearest[0] - nearest[1])};
        if (priority < best) continue;
        if (priority > best) open.clear();
        open.append(cell);
        best = priority;
    }
    return open[a.roll(open.size())];
}

void Arcade::Relic::setup(Arcade& a) {
    mana.fill(2, a.capacity);
    duels.fill(0, a.capacity);
    if (a.capacity == 2) {
        QVector<int> kinds{0, 0, 1, 1, 2, 2};
        Arcade::shuffle(kinds, a.random);
        for (int s = 0; s < 2; ++s) {
            int i = 0;
            for (int p : {28, 30, 32, 34, 36, 40})
                units.append({s ? 41 - p : p, kinds[i++]});
        }
        stone = duelRelic(a, units);
        return;
    }
    stone = 40;
    for (int i = 0; i < a.teams; ++i) cards.append(i);
    Arcade::shuffle(cards, a.random);
    const bool hex = a.teams == 3;
    QVector<int> kinds{0, 1, 2};
    Arcade::shuffle(kinds, a.random);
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

static int relicCost(int distance, bool changeElement, int card) {
    return (distance == 2 && card != 0 ? 1 : 0) + (changeElement ? (card == 1 ? 1 : 2) : 0);
}

// Paired teams trade their movement card once everyone has acted.
int Arcade::Relic::cost(int d, int swap, const Arcade& a) const {
    return relicCost(d, swap >= 0, cards.value(a.sides[turn], -1));
}

// Return the piece on the destination, -1 for a free cell or -2 for an illegal move.
int Arcade::Relic::target(int i, int dst, int swap, const Arcade& a) const {
    const int n = a.capacity, perSeat = n == 2 ? 6 : 3, w = n == 2 ? 7 : 9;
    if (i < 0 || i >= units.size() || i / perSeat != turn || !playable(dst, n) || swap < -1 || swap > 2) return -2;
    const auto& p = units[i];
    if (swap == p.kind) return -2;
    const int d = distance(p.pos, dst, n);
    const bool portal = d > 0 && gates.contains(p.pos) && gates.contains(dst);
    if (portal) {
        if (carrier == i || swap >= 0) return -2;
        for (const auto& other : units) if (other.pos == dst) return -2;
        return -1;
    }
    if (d < 1 || d > 2 ||
        (p.pos / w != dst / w && p.pos % w != dst % w && (n != 6 || p.pos / w + p.pos % w != dst / w + dst % w)))
        return -2;
    if (cost(d, swap, a) > mana[turn] || (carrier == i && (d > 1 || swap >= 0))) return -2;
    const int kind = swap < 0 ? p.kind : swap;
    int victim = -1;
    for (int j = 0; j < units.size(); ++j) {
        if (d == 2 && units[j].pos == (dst + p.pos) / 2) return -2;
        if (units[j].pos == dst) {
            if (a.sides[j / perSeat] == a.sides[turn])
                return carrier == i && j / perSeat != turn ? j : -2;
            if ((kind + 1) % 3 != units[j].kind) return -2;
            victim = j;
        }
    }
    return victim;
}

bool Arcade::Relic::mobile(const Arcade& a) const {
    const int w = a.capacity == 2 ? 7 : 9, count = a.capacity == 2 ? 6 : 3;
    for (int i = turn * count; i < (turn + 1) * count; ++i) {
        for (int gate : gates) if (target(i, gate, -1, a) != -2) return true;
        for (int step : {-w, 1 - w, -1, 1, w - 1, w})
            for (int k : {-1, 0, 1, 2})
                if (target(i, units[i].pos + step, k, a) != -2) return true;
    }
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
    const int perSeat = n == 2 ? 6 : 3;
    const bool pass = victim >= 0 && a.sides[victim / perSeat] == a.sides[s];
    const bool portal = gates.contains(p.pos) && gates.contains(dst);
    if (!portal) mana[s] -= cost(distance(p.pos, dst, n), swap, a);
    from = p.pos;
    to = dst;
    if (pass) carrier = victim;
    else p.pos = dst;
    if (swap >= 0) p.kind = swap;
    auto available = [&](int pos) {
        return std::none_of(units.begin(), units.end(), [&](const auto& unit) { return unit.pos == pos; });
    };
    if (victim >= 0 && !pass) {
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
    if ((carrier == i || pass) && home(dst, n) == a.sides[s]) {
        ++a.scores[carrier / perSeat];
        carrier = -1;
        if (n == 2) {
            stone = duelRelic(a, units);
        } else {
            QVector<int> open;
            int best = INT_MAX;
            for (int k = 0; k < 81; ++k) {
                const int d = distance(k, 40, n);
                if (d > best || !playable(k, n) || home(k, n) >= 0 || !available(k)) continue;
                if (d < best) open.clear();
                open.append(k);
                best = d;
            }
            stone = open[a.roll(open.size())];
        }
    }
    // A portal is a shortcut for escorts. The carrier still walks one tile.
    if (!pass && cards.value(a.sides[s], -1) == 2 && distance(from, to, n) == 1 && swap < 0)
        mana[s] = std::min(3, mana[s] + 1);
    if (cards.value(a.sides[s], -1) == 3 && victim >= 0 && !pass) mana[s] = 3;
    ++moves;
    // Count actions for the match limit, but rotate bonuses at the seat
    // boundary. Skipping a blocked seat must not split the next circuit.
    bool hasMove;
    do {
        turn = (turn + 1) % n;
        if (turn == 0) {
            ++circuits;
            if (!cards.isEmpty()) {
                std::rotate(cards.begin(), cards.begin()+1, cards.end());
                gates.clear();
                if (circuits % 2)
                    gates = n == 4 ? QVector<int>{48,32} : n == 6 ? QVector<int>{48,31,41} : QVector<int>{48,30,32,50};
            }
            if (circuits % 3 == 0)
                for (auto& v : mana) v = std::min(3, v + 1);
        }
        hasMove = mobile(a);
    } while (!hasMove && turn != s);
    QVector<int> totals(a.teams);
    for (int j = 0; j < n; ++j)
        totals[a.sides[j]] += a.scores[j];
    if (totals[a.sides[s]] >= 2 || moves >= std::max(120, n * 30) || !hasMove) {
        a.finished = true;
        const int best = *std::max_element(totals.cbegin(), totals.cend());
        a.winner = totals.count(best) == 1 ? a.sides.indexOf(totals.indexOf(best)) : -1;
    }
    return true;
}

bool Arcade::Relic::tick(Arcade& a) {
    if (!a.bot(turn)) return false;
    const int n = a.capacity, count = n == 2 ? 6 : 3, w = n == 2 ? 7 : 9;
    const int side = a.sides[turn];
    const auto homeDistance = [n](int team, int p) {
        if (n == 2) return team == 0 ? 5 - p / 7 : p / 7;
        const int x = p % 9 - 4, y = p / 9 - 4;
        if (n == 6) return team == 0 ? 4 - y : team == 1 ? 4 + x + y : 4 - x;
        if (team == 0) return 4 - y + std::max(0, std::abs(x) - 2);
        if (n == 4 || team == 2) return 4 + y + std::max(0, std::abs(x) - 2);
        return (team == 1 ? 4 + x : 4 - x) + std::max(0, std::abs(y) - 2);
    };

    // A duel carrier cannot jump or change element. If the direct route
    // is blocked, send an escort ahead instead of sidestepping forever.
    int blocked = -1;
    if (n == 2 && carrier >= 0 && carrier / count == turn) {
        const int ahead = units[carrier].pos + (side == 0 ? w : -w);
        if (target(carrier, ahead, -1, a) == -2) blocked = ahead;
    }
    const auto bot = a.profile(turn);
    const int steps[] = {-w, 1-w, -1, 1, w-1, w};
    int best = INT_MIN;
    QJsonObject choice;
    for (int i = turn * count; i < (turn + 1) * count; ++i) {
        const auto p = units[i];
        QVector<int> destinations;
        if (gates.contains(p.pos)) destinations = gates;
        for (int step : steps) {
            if (n != 6 && std::abs(step) == w - 1) continue;
            // Equal moves must be considered in the same relative order
            // from either end of the mirrored duel board.
            const int direction = n == 2 && side == 1 ? -step : step;
            destinations.append(p.pos + direction);
            destinations.append(p.pos + direction * 2);
        }
        for (const int dst : std::as_const(destinations)) {
            for (int k : {-1, 0, 1, 2}) {
                if (k == p.kind) continue;
                const int victim = target(i, dst, k, a);
                if (victim == -2) continue;
                const bool pass = victim >= 0 && a.sides[victim / count] == side;
                const bool takes = victim >= 0 && !pass;
                // An element change only pays off for a duel or a roadblock
                // against an opposing carrier. Escorts keep their mana.
                if (k >= 0 && !takes && (carrier < 0 || a.sides[carrier / count] == side)) continue;
                int nextCarrier = carrier;
                if (pass) nextCarrier = victim;
                else if (dst == stone || (takes && victim == carrier)) nextCarrier = i;
                int value = 0;
                if (nextCarrier >= 0) {
                    const int pos = nextCarrier == i ? dst : units[nextCarrier].pos;
                    const int carrierSide = a.sides[nextCarrier / count];
                    // Nearby enemies make a carrier vulnerable. This is a
                    // positional heuristic. Actual attacks still use target().
                    const int bearerKind = nextCarrier == i && k >= 0 ? k : units[nextCarrier].kind;
                    int threats = 0;
                    for (int j = 0; j < units.size(); ++j) {
                        if (j == nextCarrier || (takes && j == victim) ||
                            a.sides[j / count] == carrierSide) continue;
                        const int enemyPos = j == i && !pass ? dst : units[j].pos;
                        const int d = distance(enemyPos, pos, n);
                        const int dx = enemyPos % w - pos % w, dy = enemyPos / w - pos / w;
                        if (dx && dy && !(n == 6 && dx + dy == 0)) continue;
                        if (d != 1 && d != 2) continue;
                        // A nearby piece is dangerous only if it can pay for
                        // the leap and the winning element. All costs are public.
                        const int seat = j / count;
                        const int enemyKind = j == i && k >= 0 ? k : units[j].kind;
                        const int card = cards.value(a.sides[seat], -1);
                        const int needed = relicCost(d, (enemyKind + 1) % 3 != bearerKind, card);
                        if (needed > mana[seat]) continue;
                        threats += d == 1 ? 2 : 1;
                    }
                    const int progress = homeDistance(carrierSide, pos);
                    const int danger = (progress <= 2 ? 2 : 6) * threats;
                    value = carrierSide == side ? 100 - 12 * progress - danger
                                                : -100 + 12 * progress + danger;
                    if ((nextCarrier == i || pass) && home(dst, n) == side) value += 1000;
                    if (pass && progress < homeDistance(side, p.pos))
                        value += 6 + bot.support * 2;
                    // If carrying, do not park in the middle while an escort
                    // chases a duel behind the front. A pass can win a full turn.
                    if (nextCarrier == carrier && carrier == i && progress < homeDistance(side, p.pos))
                        value += 8 + bot.skill;
                    if (carrierSide == side && n > 2 && progress == 1) {
                        // Keep at least one entry open. An allied piece in
                        // the goal is useful only if it can receive a pass.
                        for (int step : steps) {
                            if (n != 6 && std::abs(step)==w-1) continue;
                            const int gate = pos + step;
                            if (!playable(gate,n) || home(gate,n)!=side || distance(gate,pos,n)!=1) continue;
                            bool open = true;
                            for (int j=0;j<units.size();++j) {
                                if (j==nextCarrier || (takes && j==victim)) continue;
                                if ((j==i && !pass ? dst : units[j].pos)!=gate) continue;
                                open = a.sides[j/count]==side ? j/count!=nextCarrier/count
                                      : (bearerKind+1)%3==units[j].kind;
                                break;
                            }
                            if (open) { value+=20; break; }
                        }
                    }
                    // Carriers can only walk one cell and cannot change element.
                    // Prefer a safe roadblock ahead over a chase from behind.
                    if(carrierSide!=side && !takes && distance(pos,dst,n)==1 &&
                       homeDistance(carrierSide,dst)<progress &&
                       (units[nextCarrier].kind+1)%3!=(k<0?p.kind:k))
                        value+=progress<=2?22:14;
                    // In a duel, cover the next square if a direct block is
                    // out of reach. A carrier cannot leap or change element.
                    if (n == 2 && carrierSide != side && !takes && progress > 1) {
                        const int exit = pos + (carrierSide == 0 ? w : -w);
                        if (distance(dst, exit, n) == 1 && ((k < 0 ? p.kind : k) + 1) % 3 == bearerKind)
                            value += 10;
                    }
                }
                // Escorts approach the objective while the shared carrier
                // evaluation rewards safe progress, interceptions and passes.
                const int goal = carrier >= 0 ? units[carrier].pos : stone;
                if (goal >= 0) value -= distance(dst, goal, n);
                // Threaten the pickup with a legal follow-up, not a diagonal
                // step. Keep enough mana to counter the runner's element.
                if (n == 2 && nextCarrier < 0 && distance(dst, stone, n) == 1) {
                    value += 3;
                    if (mana[turn] - cost(distance(p.pos, dst, n), k, a) >= 2) value += 2;
                }
                if (takes) value += 2;
                if (blocked >= 0 && i != carrier) {
                    if (p.pos == blocked || dst == blocked) value += 24;
                    else if (distance(dst, blocked, n) < distance(p.pos, blocked, n)) value += 14 + bot.support;
                }
                if (carrier >= 0 && a.sides[carrier / count] == side && carrier / count != turn) {
                    // Only the partner can receive a pass. Get ahead of the
                    // carrier or clear a block instead of chasing its tail.
                    const int ahead = homeDistance(side, goal) - homeDistance(side, dst);
                    if (ahead > 0 && distance(dst, goal, n) == 1) value += 14 + bot.support;
                    if (takes && ahead >= 0) value += 6;
                    if (ahead > 0) value += 4 * (homeDistance(side, p.pos) - homeDistance(side, dst));
                }
                // Keep cover near the next pickup instead of sending every
                // escort after the same rival. Captures still take priority.
                if (n > 2 && carrier >= 0 && a.sides[carrier / count] != side && !takes &&
                    bot.style != BotProfile::Bold) {
                    value -= 3 * distance(dst, 40, n);
                    // With several rivals, cover the return lane instead of
                    // converging on the same distant carrier from every side.
                    if (n > 4) {
                        const int advance = homeDistance(side, p.pos) - homeDistance(side, dst);
                        // If another team is out of reach, prepare a runner
                        // for the next pickup instead of chasing from behind.
                        if (distance(p.pos, goal, n) > 2 * homeDistance(a.sides[carrier/count], goal))
                            value += 6 * (distance(p.pos, 40, n) - distance(dst, 40, n));
                        else value += 6 * advance;
                    }
                }
                value += a.roll(8 - 3 * bot.skill) / 2;
                if (k >= 0) --value;
                if (value > best) {
                    best = value;
                    choice = {{"op","move"},{"unit",i},{"kind",k},{"to",dst}};
                }
            }
        }
    }
    // A turn is offered only to a mobile seat, regardless of controller.
    Q_ASSERT(!choice.isEmpty());
    return act(a, turn, choice);
}
QJsonObject Arcade::Relic::view(const Arcade&, int) const {
    QJsonArray rows;
    for (auto u : units)
        rows.append(QJsonArray{u.pos, u.kind});
    return {{"cards", values(cards)}, {"gates", values(gates)}, {"units", rows},  {"stone", stone}, {"carrier", carrier}, {"turn", turn},          {"mana", values(mana)},
            {"moves", moves}, {"from", from},   {"to", to},           {"duels", values(duels)}};
}

// Five simulation steps per second. Positions, energy and scoring stay integral on the host.
void Arcade::Storm::setup(Arcade& a) {
    crossing = a.roll(2);
    links = 1 + a.roll(3);
    nextLinks = 1 + a.roll(3);
    wind = a.roll(3);
    nextGold = (wind + 1 + a.roll(2)) % 3;
    terrain = {0, 1, 2};
    Arcade::shuffle(terrain, a.random);
    supply.fill(0, a.capacity);
    spent.fill(false, a.capacity);
    power.fill(600, a.capacity);
    credit.fill(0, a.capacity);
    kills.fill(0, a.capacity);
    for (int i = 0; i < a.capacity; ++i) nextBot.append(8 + 2 * (i / 2) + a.profile(i).patience + a.roll(4));
}

bool Arcade::Storm::deploy(int s, int lane, int kind) {
    if (lane < 0 || lane >= 3 || kind < 0 || kind >= 3) return false;
    const bool bonus = !spent[s] && supply[s] != 0;
    const int cost = 200 + kind * 100 - (bonus && supply[s] == 1 ? 100 : 0);
    if (power[s] < cost) return false;
    const auto onLane = [s, lane](const Unit& u) { return u.lane == lane && u.owner % 2 == s % 2; };
    if (std::count_if(units.cbegin(), units.cend(), onLane) >= laneLimit) return false;
    power[s] -= cost;
    constexpr int vitality[] = {14,13,25};
    units.append({++serial, s, lane, kind, vitality[kind] + (bonus && supply[s] == 2 ? 4 : 0)});
    if (bonus) spent[s] = true;
    return true;
}

bool Arcade::Storm::act(Arcade&, int s, const QJsonObject& in) {
    if (in.value("op") == "supply" && in.size() == 2) {
        const int kind = in.value("kind").toInt(-1);
        if (kind < 1 || kind > 2 || supply[s] || std::find(std::begin(control), std::end(control), s % 2) == std::end(control))
            return false;
        supply[s] = kind;
        return true;
    }
    return in.size() == 3 && in.value("op") == "deploy" &&
           deploy(s, in.value("lane").toInt(-1), in.value("kind").toInt(-1));
}

bool Arcade::Storm::tick(Arcade& a) {
    constexpr int stride[] = {10,15,8};
    constexpr int distance = 180;
    const auto connected = [](int from, int to, int mask) {
        return std::abs(from - to) == 1 && (mask & (1 << std::min(from, to)));
    };
    if (a.clock % 75 == 0) {
        wind = nextGold;
        nextGold = (wind + 1 + a.roll(2)) % 3;
        links = nextLinks;
        nextLinks = 1 + a.roll(3);
        supply.fill(0);
        spent.fill(false);
    }
    for (int s = 0; s < a.capacity; ++s) {
        power[s] = std::min(800, power[s] + 15);
        if (!a.bot(s) || a.clock < nextBot[s] || power[s] < 200) continue;
        const auto bot = a.profile(s);
        if (!supply[s] && std::find(std::begin(control), std::end(control), s % 2) != std::end(control))
            supply[s] = bot.style == BotProfile::Flexible ? (s + a.clock / 75) % 2 + 1 :
                        bot.style == BotProfile::Bold ? 1 : 2;
        int defending[3]{};
        const Unit* threat[3]{};
        for (const auto& u : units) {
            if (u.owner % 2 == s % 2) ++defending[u.lane];
            else if (!threat[u.lane] || threat[u.lane]->progress < u.progress) threat[u.lane] = &u;
        }
        int lane = -1, kind = 0, best = -100;
        const int preferred = a.roll(3) < bot.skill ? -1 : a.roll(3);
        const bool counter = a.roll(4) <= bot.skill;
        for (int i = 0; i < 3; ++i) {
            if (defending[i] >= laneLimit) continue;
            const int candidate = threat[i] && counter ? (threat[i]->kind + 2) % 3
                                : preferred < 0 ? terrain[i] : preferred;
            const int speed = stride[candidate] + (candidate == terrain[i] ? terrainStride : 0);
            const int arrival = (distance + speed - 1) / speed;
            // A bridge is only worth rushing if this unit can hold it before
            // the announced rotation. Experienced bots allow time to score.
            const bool changing = arrival + 2 * bot.skill > 75 - a.clock % 75;
            int value = a.roll(10 - 3*bot.skill) + (i == (changing ? nextGold : wind) ? 3 : 0);
            if (control[i] == s%2 && bot.style == BotProfile::Cautious) value += 4;
            if (control[i] == 1-s%2 && bot.style == BotProfile::Bold) value += 4;
            const int mask = bot.skill && changing ? nextLinks : links;
            for (int other = 0; other < 3; ++other)
                if (connected(i, other, mask) && control[other] == s % 2) value += 2;
            value += defending[i] * (bot.support - 8);
            if (threat[i] && !defending[i]) value += 18 + threat[i]->progress / 12;
            if (value > best) { lane = i; kind = candidate; best = value; }
        }
        if (lane < 0) continue;
        const bool urgent = threat[lane] && !defending[lane];
        const bool sent = deploy(s, lane, kind) || (kind && (urgent || !a.roll(4)) && deploy(s,lane,0));
        nextBot[s] = a.clock + (sent ? 14 + bot.patience - bot.skill + a.roll(8) : 3);
    }

    Unit* front[2][3]{};
    int limit[2][3]{{distance,distance,distance},{distance,distance,distance}};
    for (auto& unit : units) {
        const int side = unit.owner % 2;
        auto& next = limit[side][unit.lane];
        const int bonus = terrain[unit.lane] == unit.kind ? terrainStride : 0;
        unit.progress = std::min(next, unit.progress + stride[unit.kind] + bonus);
        next = std::max(0, unit.progress - 39);
        if (unit.progress == distance) front[side][unit.lane] = &unit;
        if (unit.wait > 0) --unit.wait;
    }
    int hits[2][3]{};
    std::fill(std::begin(control), std::end(control), -1);
    for (int side : {0, 1})
        for (int lane = 0; lane < 3; ++lane) {
            auto* actor = front[side][lane];
            auto* rival = front[1-side][lane];
            if (actor && rival) {
                if (actor->wait) continue;
                constexpr int damage[] = {3,4,5};
                // Resolve both strikes together. A neutral counter must survive the
                // exchange, even when a fox needs three hits to fell a giant.
                int hit = damage[actor->kind];
                const bool counter = (actor->kind + 1) % 3 == rival->kind;
                if (counter) hit = hit * 2 + 1;
                else if (actor->kind != rival->kind) --hit;
                if (terrain[lane] == actor->kind) hit += terrainAttack;
                for (int other = 0; other < 3; ++other)
                    if (connected(lane, other, links) && front[side][other] && !front[1-side][other]) ++hit;
                // Luck can amplify a counter but cannot cancel it. A fox
                // deals at least 3 × 9 and takes at most 3 × 4 on neutral ground.
                const int roll = strikePower(hit, a.botSeed, a.clock, actor->id);
                hits[side][lane] = actor->kind == rival->kind ? roll
                    : counter ? std::max(hit, roll) : std::min(hit, roll);
                actor->wait = 5;
            } else if (actor) {
                control[lane] = side;
                // Only uninterrupted control produces points. A linked enemy
                // foothold impedes supply without ever reversing earned points.
                const bool flanked=(lane>0 && connected(lane-1,lane,links) && front[1-side][lane-1]) ||
                                   (lane<2 && connected(lane,lane+1,links) && front[1-side][lane+1]);
                const int gain = lane==wind ? 2 : (flanked && a.clock%2 ? 0 : 1);
                points[side] = std::min(1200,points[side]+gain);
                credit[actor->owner] += gain;
                a.scores[actor->owner] = credit[actor->owner] / 20;
            }
        }
    for (int side : {0, 1})
        for (int lane = 0; lane < 3; ++lane)
            if (hits[side][lane] && front[1-side][lane])
                front[1-side][lane]->hp -= hits[side][lane];
    for (int side : {0, 1})
        for (int lane = 0; lane < 3; ++lane)
            if (hits[side][lane] && front[1-side][lane] && front[1-side][lane]->hp <= 0)
                ++kills[front[side][lane]->owner];
    units.removeIf([](const Unit& u) { return u.hp <= 0; });
    if (std::max(points[0], points[1]) >= 1200) {
        a.finished = true;
        a.winner = points[0] == points[1] ? -1 : points[0] > points[1] ? 0 : 1;
    }
    return true;
}

QJsonObject Arcade::Storm::view(const Arcade& a, int seat) const {
    QJsonArray rows;
    for (const auto& u : units)
        rows.append(QJsonArray{u.id, u.owner, u.lane, u.kind, u.progress, u.hp});
    QJsonObject data{{"crossing",crossing}, {"links",links}, {"nextLinks",nextLinks}, {"units",rows},
            {"wind",wind}, {"nextGold",nextGold}, {"terrain",values(terrain)},
            {"supply",supply[seat]}, {"seconds",15 - a.clock % 75 / 5},
            {"power",power[seat]}, {"kills",values(kills)},
            {"control",QJsonArray{control[0],control[1],control[2]}},
            {"points",QJsonArray{points[0]/20,points[1]/20}}};
    if (spent[seat]) data.insert("spent",true);
    return data;
}
