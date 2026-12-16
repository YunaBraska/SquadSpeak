#include "forest_defense.hpp"

#include <QJsonArray>
#include <QJsonDocument>
#include <QSet>
#include <algorithm>
#include <cmath>

namespace {
constexpr int towerLimit = 24;
constexpr int eventLimit = 24;
constexpr int crystalLives = 12;
constexpr int bossDamage = 3;
constexpr int mapSize(int seats) { return 13 + 2 * seats; }
int rotation(int teams, int path) {
    // Solo and co-op defend opposite approaches. Rivals share a gate per pair of routes.
    return teams == 1 ? path * 2 : teams == 2 ? (path / 2) * 2 : path / 2;
}
int rotateCell(int cell, int turns, int size) {
    int x = cell % size, y = cell / size;
    while (turns-- > 0) {
        const int nextX = size - 1 - y;
        y = x;
        x = nextX;
    }
    return y * size + x;
}
constexpr int flying = 3;
constexpr int boss = 4;
constexpr int costs[] = {12, 14, 16, 12};
constexpr int ranges[] = {34, 30, 39, 48}; // tenths of a cell
constexpr int damage[] = {3, 6, 4, 9};
constexpr int cooldown[] = {8, 11, 10, 6};
const QStringList kinds{"frost", "fire", "bolt", "wind"};
bool canHit(int kind, int type) {
    if (kind == 1) return type != flying;
    if (kind == 3) return type == flying;
    return true;
}
QJsonArray array(const QVector<int>& values) {
    QJsonArray result;
    for (int value : values) result.append(value);
    return result;
}
bool number(const QJsonValue& value, int lo, int hi) {
    const int n = value.toInt(lo - 1);
    return value.isDouble() && n >= lo && n <= hi && value.toDouble() == n;
}
int squareDistance(int ax, int ay, int bx, int by) {
    const int dx = ax - bx, dy = ay - by;
    return dx * dx + dy * dy;
}
} // namespace

int ForestDefense::roll(int limit) {
    // Mix every draw so adjacent seeds also produce unrelated layouts.
    random_ += 0x9e3779b9u;
    quint32 value = random_;
    value = (value ^ (value >> 16)) * 0x21f0aaadu;
    value = (value ^ (value >> 15)) * 0x735a2d97u;
    value ^= value >> 15;
    return limit > 0 ? int((quint64(value) * quint32(limit)) >> 32) : 0;
}

int ForestDefense::allocateId() {
    for (;;) {
        if (nextId_ > 1000000000) nextId_ = 1;
        const int id = nextId_++;
        bool used = false;
        for (const auto& tower : towers_)
            if (tower.id == id) used = true;
        for (const auto& mob : mobs_)
            if (mob.id == id) used = true;
        if (!used) return id;
    }
}

void ForestDefense::start(quint32 seed, int seats, int teams, int humans) {
    *this = ForestDefense{};
    if (seats < 1 || seats > 8 || teams < 1 || teams > 4 || teams > seats || humans < 1 || humans > seats) return;
    width_ = mapSize(seats);
    seats_ = seats;
    teams_ = teams;
    humans_ = humans;
    random_ = seed;
    finished_ = false;
    gold_.fill(28, seats);
    scores_.fill(0, seats);
    ready_.fill(0, seats);
    skill_.fill(0, seats);
    lives_.fill(crystalLives, teams);
    spawned_.fill(0, teams);
    roads_.fill(0, width_ * width_);

    // Each entry is the distance of one horizontal step from the gate's axis.
    // Lifting a run by one cell adds exactly two steps when neither end cancels
    // an existing turn. Grow both branches together so their travel times match.
    const int center = width_ / 2;
    QVector<QVector<int>> depths(2, QVector<int>(center));
    // With no adjacent gate, spread the branches farther into the empty flanks.
    if (teams <= 2 && center >= 9)
        for (auto& arm : depths) std::fill(arm.begin() + 1, arm.end() - 2, 1);
    const int rises = center / 3 + roll(3);
    const int split = 2 + roll(center - 7);
    for (int layer = 0; layer < rises; ++layer) {
        struct Run { int start, end; };
        QVector<Run> choices[2];
        for (int branch = 0; branch < 2; ++branch) {
            const auto& d = depths[branch];
            // Start with two separated bends on larger boards, leaving room for a tower.
            const bool pockets = center >= 9;
            const int first = pockets && layer == 1 ? split + 2 : 0;
            const int limit = pockets && layer == 0 ? split : center - 2;
            for (int x = first; x + 2 <= limit; ++x) {
                if (x && d[x] < d[x - 1]) continue;
                // Avoid folding the road back alongside itself with no buildable cell between.
                if (x > 1 && d[x - 2] > d[x - 1] && d[x] == d[x - 1]) continue;
                for (int end = x + 1; end <= limit; ++end) {
                    // Neighboring gates share only the center. Opposite gates can use the full flank.
                    if (d[end - 1] + 1 >= (teams > 2 ? center - end : center - 1)) break;
                    if (end - x < 2 || d[end - 1] < d[end]) continue;
                    if (d[end + 1] > d[end] && d[end] == d[end - 1]) continue;
                    choices[branch].append({x, end});
                }
            }
        }
        if (choices[0].isEmpty() || choices[1].isEmpty()) break;
        for (int branch = 0; branch < 2; ++branch) {
            const auto run = choices[branch][roll(int(choices[branch].size()))];
            for (int i = run.start; i < run.end; ++i) ++depths[branch][i];
        }
    }
    QVector<QVector<int>> arms;
    for (int branch = 0; branch < 2; ++branch) {
        int y = center;
        QVector<int> arm{y * width_};
        for (int x = 0; x < center; ++x) {
            const int target = center + (branch ? 1 : -1) * depths[branch][x];
            while (y != target) {
                y += y < target ? 1 : -1;
                arm.append(y * width_ + x);
            }
            arm.append(y * width_ + x + 1);
        }
        arms.append(arm);
    }
    for (int path = 0; path < teams * 2; ++path) {
        QVector<int> route;
        for (int cell : arms[path % 2]) {
            const int rotated = rotateCell(cell, rotation(teams, path), width_);
            route.append(rotated);
            roads_[rotated] = 1;
        }
        paths_.append(route);
    }
}

bool ForestDefense::road(int cell) const {
    return cell < 0 || cell >= (width_ * width_) || roads_[cell] != 0;
}

bool ForestDefense::build(int seat, int cell, int kind) {
    if (kind < 0 || kind >= kinds.size() || road(cell) || towers_.size() >= towerLimit || gold_[seat] < costs[kind] ||
        !lives_[seat % teams_])
        return false;
    int teamTowers = 0;
    for (const auto& tower : towers_) {
        if (tower.cell == cell) return false;
        if (tower.owner % teams_ == seat % teams_) ++teamTowers;
    }
    if (teamTowers >= towerLimit / teams_) return false;
    gold_[seat] -= costs[kind];
    Tower tower;
    tower.id = allocateId();
    tower.owner = seat;
    tower.cell = cell;
    tower.kind = kind;
    towers_.append(tower);
    return true;
}

bool ForestDefense::act(int seat, const QJsonObject& input) {
    if (finished_ || seat < 0 || seat >= seats_ || !lives_[seat % teams_] ||
        QJsonDocument(input).toJson(QJsonDocument::Compact).size() > 160)
        return false;
    const auto op = input.value("op").toString();
    if (op == "ready" && input.size() == 1 && !fighting_ && !ready_[seat]) {
        ready_[seat] = 1;
        return true;
    }
    if (op == "ice" && input.size() == 1 && fighting_ && skill_[seat] == 0) {
        const int team = seat % teams_;
        skill_[seat] = 110;
        for (auto& mob : mobs_)
            if (mob.path / 2 == team) mob.slow = 30;
        const int gate = paths_[2 * team].first();
        if (events_.size() < eventLimit) events_.append({gate, gate, 6});
        return true;
    }
    if (!fighting_ && ready_[seat]) return false;
    if (op == "build" && input.size() == 3 && number(input.value("cell"), 0, (width_ * width_) - 1) &&
        input.value("kind").isString())
        return build(seat, input.value("cell").toInt(), int(kinds.indexOf(input.value("kind").toString())));
    if ((op != "upgrade" && op != "sell") || input.size() != 2 || !number(input.value("id"), 1, 1000000000))
        return false;
    const int id = input.value("id").toInt();
    for (qsizetype i = 0; i < towers_.size(); ++i) {
        auto& tower = towers_[i];
        if (tower.id != id || tower.owner != seat) continue;
        if (op == "upgrade" && tower.level < 3 && gold_[seat] >= 9) {
            gold_[seat] -= 9;
            ++tower.level;
            tower.hp = std::min(16, tower.hp + 4);
            return true;
        }
        if (op == "sell") {
            gold_[seat] = std::min(9999, gold_[seat] + (costs[tower.kind] + 9 * (tower.level - 1)) / 2);
            towers_.removeAt(i);
            return true;
        }
        return false;
    }
    return false;
}

int ForestDefense::mobCell(const Mob& mob, int ahead) const {
    const auto& route = paths_[mob.path];
    const int step = mob.progress / 10 + ahead;
    return route[mob.outward ? route.size() - 1 - step : step];
}

int ForestDefense::perGate(int wave) const {
    // Survivors can now visit every living team. Share the opening load across gates.
    return std::min(10, (6 + wave + teams_ - 1) / teams_ + (teams_ > 1 ? (wave - 1) / 4 : 0));
}

int ForestDefense::enemyType(int wave, int index) const {
    const int count = perGate(wave);
    if (wave % 3 == 0 && index == count - 1) return boss;
    if (wave == 1) return 0;
    // The preview and every gate use the same seeded formation, independent of player actions.
    const quint32 pattern = (random_ ^ (quint32(wave) * 0x9e3779b9u)) >> 16;
    const int interval = wave == 2 ? 4 : 2 + int(pattern % 4);
    if (index % interval == 0) return flying;
    return wave == 2 ? 0 : int((pattern + index) % 3);
}

void ForestDefense::automate(int seat) {
    if (!lives_[seat % teams_]) return;
    const int team = seat % teams_;
    int owned = 0, teamTowers = 0, wind = 0;
    for (const auto& tower : towers_) {
        if (tower.owner % teams_ != team) continue;
        ++teamTowers;
        if (tower.owner == seat) ++owned;
        if (tower.kind == 3) ++wind;
    }
    const int kind = teamTowers >= 2 && wave_ > 0 && !wind ? 3 : (teamTowers + 2) % 3;
    if (owned < 4 && gold_[seat] >= costs[kind] && teamTowers < towerLimit / teams_) {
        int best = -1, bestScore = -100000;
        for (int cell = 0; cell < (width_ * width_); ++cell) {
            if (road(cell)) continue;
            bool occupied = false;
            for (const auto& tower : towers_)
                if (tower.cell == cell) occupied = true;
            if (occupied) continue;
            int value = 0;
            for (int i = 2 * team; i < 2 * team + 2; ++i) {
                for (int r : paths_[i]) {
                    if (squareDistance(cell % width_, cell / width_, r % width_, r / width_) <= 9) ++value;
                }
            }
            const int anchor = paths_[2 * team][paths_[2 * team].size() * 2 / 3];
            value = value * 10 - squareDistance(cell % width_, cell / width_, anchor % width_, anchor / width_);
            if (value > bestScore) {
                bestScore = value;
                best = cell;
            }
        }
        if (best >= 0) {
            const bool placed = build(seat, best, kind);
            Q_UNUSED(placed);
            return;
        }
    }
    for (const auto& tower : towers_) {
        if (tower.owner != seat || tower.level >= 3 || gold_[seat] < 9) continue;
        const bool upgraded = act(seat, {{"op", "upgrade"}, {"id", tower.id}});
        Q_UNUSED(upgraded);
        return;
    }
}

void ForestDefense::beginWave() {
    wave_ = std::min(wave_ + 1, 1000000);
    waveTick_ = 0;
    waveCount_ = 0;
    for (int life : lives_) if (life > 0) waveCount_ += perGate(wave_);
    fighting_ = true;
    spawned_.fill(0);
    storm_ = wave_ % 4 == 0 ? 1 : 0;
    for (auto& tower : towers_) {
        tower.hp = std::min(16, tower.hp + 2);
        if (storm_) {
            tower.hp -= 4;
            if (events_.size() < eventLimit) events_.append({tower.cell, tower.cell, 4});
        }
    }
    towers_.erase(std::remove_if(towers_.begin(), towers_.end(), [](const Tower& tower) { return tower.hp <= 0; }),
                  towers_.end());
    for (int seat = 0; seat < seats_; ++seat) {
        if (lives_[seat % teams_]) gold_[seat] = std::min(9999, gold_[seat] + 8);
    }
}

void ForestDefense::resolveCombat() {
    auto reward = [&](int owner, int amount) {
        for (int i = owner % teams_; i < seats_; i += teams_) gold_[i] = std::min(9999, gold_[i] + amount);
    };
    auto hitMob = [&](int index, int amount, int towerOwner) {
        auto& mob = mobs_[index];
        mob.hp -= amount;
        if (mob.hp <= 0) {
            reward(towerOwner, 4);
            scores_[towerOwner] = std::min(1000000000, scores_[towerOwner] + 3);
        }
    };
    for (auto& tower : towers_) {
        if (tower.hp <= 0) continue;
        if (tower.cooldown > 0) {
            --tower.cooldown;
            continue;
        }
        const int x = (tower.cell % width_) * 10, y = (tower.cell / width_) * 10;
        const int range = ranges[tower.kind] + (tower.level - 1) * 2;
        int best = range * range + 1, mobIndex = -1, towerIndex = -1;
        for (int i = 0; i < mobs_.size(); ++i) {
            const auto& mob = mobs_[i];
            if (mob.hp <= 0 || !canHit(tower.kind, mob.type)) continue;
            const int cell = mobCell(mob);
            const int d = squareDistance(x, y, (cell % width_) * 10, (cell / width_) * 10);
            if (d < best) {
                best = d;
                mobIndex = i;
                towerIndex = -1;
            }
        }
        for (int i = 0; i < towers_.size(); ++i) {
            const auto& other = towers_[i];
            if (other.hp <= 0 || other.owner % teams_ == tower.owner % teams_) continue;
            const int d = squareDistance(x, y, (other.cell % width_) * 10, (other.cell / width_) * 10);
            if (d < best) {
                best = d;
                towerIndex = i;
                mobIndex = -1;
            }
        }
        if (mobIndex < 0 && towerIndex < 0) continue;
        int targetCell = 0;
        if (mobIndex >= 0) {
            auto& mob = mobs_[mobIndex];
            targetCell = mobCell(mob);
            const int power = damage[tower.kind] + 2 * (tower.level - 1);
            hitMob(mobIndex, power, tower.owner);
            if (tower.kind == 0) mob.slow = std::max(mob.slow, 12);
            if (tower.kind == 1 || tower.kind == 2) {
                QSet<int> struck{mobIndex};
                int origin = targetCell;
                for (int jump = 0; jump < 2; ++jump) {
                    int next = -1, distance = tower.kind == 1 ? 5 : 8;
                    for (int i = 0; i < mobs_.size(); ++i) {
                        const auto& candidate = mobs_[i];
                        if (candidate.hp <= 0 || struck.contains(i) ||
                            !canHit(tower.kind, candidate.type)) continue;
                        const int cell = mobCell(candidate);
                        const int d = squareDistance(origin % width_, origin / width_, cell % width_, cell / width_);
                        if (d < distance) { distance = d; next = i; }
                    }
                    if (next < 0) break;
                    const int cell = mobCell(mobs_[next]);
                    hitMob(next, std::max(1, power * 3 / 5), tower.owner);
                    struck.insert(next);
                    if (events_.size() < eventLimit) events_.append({origin, cell, tower.kind});
                    if (tower.kind == 2) origin = cell;
                }
            }
        } else {
            auto& other = towers_[towerIndex];
            targetCell = other.cell;
            other.hp -= (tower.kind == 3 ? 2 : damage[tower.kind]) + 2 * (tower.level - 1);
            if (other.hp <= 0) {
                reward(tower.owner, costs[other.kind] + 9 * (other.level - 1));
                scores_[tower.owner] = std::min(1000000000, scores_[tower.owner] + 7);
            }
        }
        tower.cooldown = std::max(3, cooldown[tower.kind] - tower.level + 1);
        if (events_.size() < eventLimit) events_.append({tower.cell, targetCell, tower.kind == 3 ? 7 : tower.kind});
    }
    towers_.erase(std::remove_if(towers_.begin(), towers_.end(), [](const Tower& tower) { return tower.hp <= 0; }),
                  towers_.end());
    for (auto& mob : mobs_) {
        if (mob.hp <= 0) continue;
        const int cell = mobCell(mob);
        if (waveTick_ % 10 == 0) {
            int best = 3, index = -1;
            for (int i = 0; i < towers_.size(); ++i) {
                const auto& tower = towers_[i];
                if (tower.hp <= 0) continue;
                const int d = squareDistance(cell % width_, cell / width_, tower.cell % width_, tower.cell / width_);
                if (d < best) {
                    best = d;
                    index = i;
                }
            }
            if (index >= 0) {
                towers_[index].hp -= 2;
                if (events_.size() < eventLimit) events_.append({cell, towers_[index].cell, 5});
            }
        }
        constexpr int speeds[] = {4, 6, 3, 5, 3};
        const int speed = mob.outward ? 8 : speeds[mob.type] + std::min(3, wave_ / 12);
        mob.progress += mob.slow > 0 ? std::max(1, speed / 2) : speed;
        if (mob.slow > 0) --mob.slow;
        if (mob.progress / 10 >= paths_[mob.path].size() - 1) {
            mob.progress = 0;
            if (mob.outward) {
                mob.path ^= 1; // Turn at the outer gate and return along the other branch.
                mob.outward = false;
                continue;
            }
            const int target = mob.path / 2;
            if (lives_[target] > 0) {
                const int loss = mob.type == boss ? bossDamage : 1;
                lives_[target] = std::max(0, lives_[target] - loss);
                // Keep crystal impacts even when tower shots have filled the visual budget.
                if (events_.size() == eventLimit) {
                    const auto shot = std::find_if(events_.begin(), events_.end(), [](const Event& e) { return e.kind != 3; });
                    if (shot != events_.end()) events_.erase(shot);
                }
                if (events_.size() < eventLimit) events_.append({cell, width_ * width_ / 2, 3, loss, target});
            }
            // One clockwise circuit at most, even if the original team has fallen.
            int next = (target + 1) % teams_;
            while (next != mob.origin && !lives_[next]) next = (next + 1) % teams_;
            if (next == mob.origin) {
                mob.hp = 0;
            } else {
                mob.path = next * 2 + (mob.path % 2);
                mob.outward = true;
            }
        }
    }
    mobs_.erase(std::remove_if(mobs_.begin(), mobs_.end(), [](const Mob& mob) { return mob.hp <= 0; }), mobs_.end());
    towers_.erase(std::remove_if(towers_.begin(), towers_.end(), [&](const Tower& tower) {
        return tower.hp <= 0 || !lives_[tower.owner % teams_];
    }), towers_.end());
}

void ForestDefense::checkEnd() {
    int count = 0, team = -1;
    for (int t = 0; t < teams_; ++t)
        if (lives_[t] > 0) {
            ++count;
            team = t;
        }
    if (count == 0 || (teams_ > 1 && count == 1)) {
        finished_ = true;
        fighting_ = false;
        winner_ = count == 1 ? team : -1;
    }
}

bool ForestDefense::pending() const {
    if (finished_) return false;
    if (fighting_ || ready_.indexOf(0, humans_) >= 0) return true;
    for (int seat = 0; seat < humans_; ++seat)
        if (lives_[seat % teams_] && !ready_[seat]) return false;
    return true;
}

void ForestDefense::tick() {
    if (finished_) return;
    if (!fighting_) {
        bool changed = false;
        for (int seat = humans_; seat < seats_; ++seat) {
            if (!ready_[seat]) {
                automate(seat);
                ready_[seat] = 1;
                changed = true;
            }
        }
        // All bots have just prepared. Only the live human teams can still block the wave.
        const bool allReady = pending();
        if (changed || allReady) {
            tick_ = (tick_ + 1) % 1000000000;
            events_.clear();
        }
        if (allReady) beginWave();
        return;
    }
    tick_ = (tick_ + 1) % 1000000000;
    events_.clear();
    ++waveTick_;
    for (int& cooldownLeft : skill_) if (cooldownLeft > 0) --cooldownLeft;
    if (waveTick_ % 8 == 1) {
        const int count = perGate(wave_);
        for (int team = 0; team < teams_; ++team) {
            if (!lives_[team] || spawned_[team] >= count) continue;
            // Send pairs from each side in co-op so area damage has a fair opening.
            const int group = teams_ == 1 ? spawned_[team] / 2 : spawned_[team];
            const int path = team * 2 + (group + wave_ - 1) % 2;
            const int type = enemyType(wave_, spawned_[team]);
            constexpr double healthScale[] = {1.0, .8, 1.42, .65, 3.0};
            // Ease into mixed waves, then keep pressure on a field of fully upgraded towers.
            const int late = std::clamp(wave_ - 10, 0, 300);
            const int hp = std::min(9999, int(std::ceil((6 + wave_ * 2.0 + late * late / 6.0) * healthScale[type])));
            Mob mob;
            mob.type = type;
            mob.id = allocateId();
            mob.origin = team;
            mob.path = path;
            mob.hp = mob.maxHp = hp;
            for (int seat = 0; seat < seats_; ++seat)
                if (seat % teams_ == team)
                    mob.slow = std::max(mob.slow, skill_[seat] - 80);
            mobs_.append(mob);
            ++spawned_[team];
        }
    }
    if (waveTick_ % 40 == 0)
        for (int seat = humans_; seat < seats_; ++seat) {
            automate(seat);
            int incoming = 0;
            for (const auto& mob : mobs_)
                if (mob.path / 2 == seat % teams_) ++incoming;
            if (incoming >= 3 && !skill_[seat]) {
                const bool cast = act(seat, {{"op", "ice"}});
                Q_UNUSED(cast);
            }
        }
    resolveCombat();
    checkEnd();
    if (finished_) return;
    bool allSpawned = true;
    for (int t = 0; t < teams_; ++t)
        if (lives_[t] && spawned_[t] < perGate(wave_)) allSpawned = false;
    if (allSpawned && mobs_.isEmpty()) {
        fighting_ = false;
        ready_.fill(0);
        storm_ = 0;
    }
}

bool ForestDefense::finished() const {
    return finished_;
}
int ForestDefense::revision() const {
    return tick_;
}
int ForestDefense::winner() const {
    return winner_;
}
int ForestDefense::score(int seat) const {
    return seat >= 0 && seat < scores_.size() ? scores_[seat] : 0;
}

QJsonObject ForestDefense::view(int seat) const {
    Q_UNUSED(seat);
    QJsonArray paths, roads, towers, mobs, events;
    for (const int value : roads_) roads.append(bool(value));
    for (const auto& path : paths_) paths.append(array(path));
    for (const auto& tower : towers_)
        towers.append(QJsonObject{{"id", tower.id},
                                  {"owner", tower.owner},
                                  {"cell", tower.cell},
                                  {"kind", kinds[tower.kind]},
                                  {"level", tower.level},
                                  {"hp", tower.hp}});
    for (const auto& mob : mobs_) {
        mobs.append(QJsonObject{{"id", mob.id},
                                {"path", mob.path},
                                {"cell", mobCell(mob)},
                                {"next", mobCell(mob, 1)},
                                {"part", mob.progress % 10},
                                {"hp", mob.hp},
                                {"maxHp", mob.maxHp},
                                {"slow", mob.slow},
                                {"type", mob.type}});
    }
    for (const auto& event : events_) {
        QJsonObject effect{{"from", event.from}, {"to", event.to}, {"kind", event.kind}};
        if (event.kind == 3) effect.insert("team", event.team);
        // A regular hit already means one life. Only bosses need the extra value.
        if (event.crystalDamage > 1) effect.insert("damage", event.crystalDamage);
        events.append(effect);
    }
    int total = waveCount_, remaining = int(mobs_.size()), air = 0;
    if (!fighting_ && !finished_) {
        const int active = int(std::count_if(lives_.begin(), lives_.end(), [](int life) { return life > 0; }));
        const int count = perGate(wave_ + 1);
        total = remaining = active * count;
        for (int index = 0; index < count; ++index)
            if (enemyType(wave_ + 1, index) == flying) air += active;
    } else if (fighting_) {
        const int count = perGate(wave_);
        for (int t = 0; t < teams_; ++t)
            if (lives_[t] > 0) remaining += std::max(0, count - spawned_[t]);
    }
    return {{"width", width_},        {"height", width_},
            {"seats", seats_},        {"teams", teams_},
            {"wave", wave_},          {"tick", tick_},
            {"storm", storm_},
            {"winner", winner_},      {"phase", finished_ ? "finished" : fighting_ ? "fight" : "build"},
            {"gold", array(gold_)},   {"scores", array(scores_)},
            {"lives", array(lives_)}, {"ready", array(ready_)},
            {"air", air},             {"roads", roads},
            {"paths", paths},         {"towers", towers},
            {"mobs", mobs},           {"events", events},
            {"skill", array(skill_)}, {"remaining", remaining}, {"total", total}};
}

bool ForestDefense::valid(const QJsonObject& state, int seats) {
    if (seats < 1 || seats > 8) return false;
    const int width_ = mapSize(seats), cells = width_ * width_;
    if (QJsonDocument(state).toJson(QJsonDocument::Compact).size() > 16384 ||
        !number(state.value("width"), width_, width_) || !number(state.value("height"), width_, width_) ||
        !number(state.value("seats"), seats, seats) ||
        !number(state.value("teams"), 1, std::min(4, seats)) || !number(state.value("wave"), 0, 1000000) ||
        !number(state.value("tick"), 0, 999999999) || !number(state.value("storm"), 0, 1) ||
        !number(state.value("winner"), -1, seats - 1))
        return false;
    const auto phase = state.value("phase").toString();
    if (phase != "build" && phase != "fight" && phase != "finished") return false;
    const int teams = state.value("teams").toInt();
    const auto checkList = [&](const char* key, int count, int lo, int hi) {
        const auto value = state.value(QLatin1String(key));
        if (!value.isArray() || value.toArray().size() != count) return false;
        for (const auto& entry : value.toArray())
            if (!number(entry, lo, hi)) return false;
        return true;
    };
    if (!checkList("gold", seats, 0, 9999) || !checkList("scores", seats, 0, 1000000000) ||
        !checkList("lives", teams, 0, crystalLives) || !checkList("ready", seats, 0, 1) ||
        !checkList("skill", seats, 0, 110) || !number(state["total"], 0, teams * 10) ||
        !number(state["air"], 0, phase == "build" ? state["total"].toInt() : 0) ||
        !number(state["remaining"], 0, state["total"].toInt()))
        return false;
    if (!state.value("roads").isArray() || !state.value("paths").isArray() || !state.value("towers").isArray() ||
        !state.value("mobs").isArray() || !state.value("events").isArray())
        return false;
    const auto roads = state.value("roads").toArray(), paths = state.value("paths").toArray();
    if (roads.size() != cells || paths.size() != teams * 2) return false;
    for (const auto& road : roads)
        if (!road.isBool()) return false;
    const int center = (width_ / 2) * width_ + width_ / 2;
    const int west = (width_ / 2) * width_;
    QVector<int> used(cells, -1);
    const auto length = paths.first().toArray().size();
    if (length < 3 || length > 80) return false;
    for (int i = 0; i < paths.size(); ++i) {
        const auto route = paths[i].toArray();
        const auto base = paths[i % 2].toArray();
        const int team = i / 2;
        if (route.size() != length || route.first() != rotateCell(west, rotation(teams, i), width_) ||
            route.last() != center) return false;
        int previous = -1;
        QSet<int> visited;
        for (int j = 0; j < length; ++j) {
            if (!number(route[j], 0, cells - 1)) return false;
            const int n = route[j].toInt();
            if (visited.contains(n) || !roads[n].toBool() ||
                (n != center && used[n] >= 0 && used[n] != team) ||
                (i >= 2 && n != rotateCell(base[j].toInt(), rotation(teams, i), width_)) ||
                (previous >= 0 && std::abs(n % width_ - previous % width_) + std::abs(n / width_ - previous / width_) != 1))
                return false;
            visited.insert(n);
            used[n] = team;
            previous = n;
        }
    }
    for (int i = 0; i < cells; ++i)
        if ((used[i] >= 0) != roads[i].toBool()) return false;
    const auto towers = state.value("towers").toArray(), mobs = state.value("mobs").toArray();
    const auto events = state.value("events").toArray();
    if (towers.size() > towerLimit || mobs.size() > teams * 10 || events.size() > eventLimit) return false;
    QSet<int> occupied, ids;
    for (const auto& value : towers) {
        if (!value.isObject()) return false;
        const auto t = value.toObject();
        if (!number(t.value("id"), 1, 1000000000) || !number(t.value("owner"), 0, seats - 1) ||
            !number(t.value("cell"), 0, cells - 1) || !number(t.value("level"), 1, 3) ||
            !number(t.value("hp"), 1, 16) || !kinds.contains(t.value("kind").toString()))
            return false;
        const int cell = t.value("cell").toInt(), id = t.value("id").toInt();
        if (roads[cell].toBool() || occupied.contains(cell) || ids.contains(id)) return false;
        occupied.insert(cell);
        ids.insert(id);
    }
    for (const auto& value : mobs) {
        if (!value.isObject()) return false;
        const auto m = value.toObject();
        if (!number(m.value("id"), 1, 1000000000) ||
            !number(m.value("path"), 0, int(paths.size()) - 1) || !number(m.value("cell"), 0, cells - 1) ||
            !number(m.value("next"), 0, cells - 1) || !number(m.value("part"), 0, 9) ||
            !number(m.value("maxHp"), 1, 9999) || !number(m.value("hp"), 1, m.value("maxHp").toInt()) ||
            !number(m.value("slow"), 0, 30) || !number(m.value("type"), 0, 4))
            return false;
        const int id = m.value("id").toInt();
        if (ids.contains(id) || !roads[m.value("cell").toInt()].toBool() || !roads[m.value("next").toInt()].toBool())
            return false;
        const auto route = paths[m.value("path").toInt()].toArray();
        bool adjacent = false;
        for (qsizetype i = 1; i < route.size(); ++i)
            if ((route[i - 1] == m["cell"] && route[i] == m["next"]) ||
                (route[i] == m["cell"] && route[i - 1] == m["next"])) {
                adjacent = true;
                break;
            }
        if (!adjacent) return false;
        ids.insert(id);
    }
    for (const auto& value : events) {
        if (!value.isObject()) return false;
        const auto e = value.toObject();
        if (!number(e.value("from"), 0, cells - 1) || !number(e.value("to"), 0, cells - 1) ||
            !number(e.value("kind"), 0, 7) ||
            (e["kind"] == 3 && (e["to"] != center || !number(e["team"], 0, teams - 1))) ||
            (e.contains("damage") && (e["kind"] != 3 || e["damage"] != bossDamage)))
            return false;
    }
    return true;
}
