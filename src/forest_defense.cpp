#include "forest_defense.hpp"
#include "building_cost.hpp"
#include "bot_profile.hpp"

#include <QJsonArray>
#include <QJsonDocument>
#include <QSet>
#include <algorithm>
#include <climits>
#include <cmath>

namespace {
// Each group of six cards belongs to a single tower type.
enum Bonus { Power, Haste, Reach, Stun, Poison, Vitality, bonusCount };
constexpr int deckSize = 4 * bonusCount;
constexpr int towersPerSeat = 4;
constexpr int iceRecharge = 110;
constexpr int upgradePrices[] = {9, 15, 32};
constexpr int maxLevel = int(std::size(upgradePrices)) + 1;
QJsonArray prices() {
    QJsonArray result;
    for (int price : upgradePrices) result.append(price);
    return result;
}
int invested(int level) {
    int value = 0;
    for (int i = 1; i < level; ++i) value += upgradePrices[i - 1];
    return value;
}
int maxHealth(int level, int vitality) { return 16 + (level == maxLevel ? 4 : 0) + 2 * vitality; }
int waveLimit(int seats, int teams) {
    return teams == 1 ? 10 + std::min(6, seats - 1) : 10;
}
constexpr int eventLimit = 24;
constexpr int crystalLives = 12;
constexpr int bossDamage = 3;
constexpr int mapSize(int seats) { return 21 + 2 * seats; }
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
constexpr int paceStep = 12;
constexpr int maxAcceleration = 3;
constexpr int pace(int type, int wave) {
    constexpr int speeds[] = {4, 6, 3, 5, 3};
    return speeds[type] + std::min(maxAcceleration, wave / paceStep);
}
constexpr int costs[] = {12, 14, 16, 12};
constexpr int ranges[] = {34, 30, 39, 48}; // tenths of a cell
constexpr int reachBonus = 5, maxRangePerCell = 15, rangePerLevel = 2;
int effectiveRange(int width, int kind, int level, int reach) {
    return std::min(width * maxRangePerCell, ranges[kind] + (level - 1) * rangePerLevel + reachBonus * reach);
}
constexpr int damage[] = {3, 6, 4, 9};
constexpr int siegeDamage(int kind) { return kind == 3 ? 2 : damage[kind]; }
constexpr int rallyPower = 2, chargePower = 3;
constexpr int damagePerLevel = 2, hastePercent = 15;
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
    const auto value = BotProfile::mix(random_);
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

QJsonObject ForestDefense::towerCosts() {
    QJsonObject result;
    QJsonObject refunds, baseRange, baseDamage, siege, baseInterval;
    for (int i=0; i<kinds.size(); ++i) {
        result.insert(kinds[i], costs[i]);
        baseRange.insert(kinds[i], ranges[i]);
        baseDamage.insert(kinds[i], damage[i]);
        siege.insert(kinds[i], siegeDamage(i));
        baseInterval.insert(kinds[i], cooldown[i]+1);
        QJsonArray levels;
        for(int level=1;level<=maxLevel;++level) levels.append(buildingRefund(costs[i]+invested(level)));
        refunds.insert(kinds[i],levels);
    }
    result.insert("refund",refunds);
    result.insert("range",baseRange);
    result.insert("damage",baseDamage);
    result.insert("siege",siege);
    result.insert("charge",chargePower);
    result.insert("iceRecharge",iceRecharge);
    result.insert("rally",rallyPower);
    result.insert("interval",baseInterval);
    result.insert("rangePerLevel",rangePerLevel);
    result.insert("damagePerLevel",damagePerLevel);
    result.insert("hastePercent",hastePercent);
    result.insert("reachBonus",reachBonus);
    result.insert("maxRangePerCell",maxRangePerCell);
    // The local HUD can predict overtakes from the same rules without
    // transmitting speeds or arrival times in the simulation snapshots.
    QJsonArray speeds;
    for (int type=0; type<=boss; ++type) speeds.append(pace(type,0));
    result.insert("pace",speeds);
    result.insert("paceStep",paceStep);
    result.insert("maxAcceleration",maxAcceleration);
    return result;
}

void ForestDefense::start(quint32 seed, int seats, int teams, int humans) {
    QVector<bool> automated;
    if (seats >= 1 && seats <= 12 && humans >= 1 && humans <= seats) {
        automated.fill(false,seats);
        for(int i=humans;i<seats;++i) automated[i]=true;
    }
    start(seed,seats,teams,automated);
}

void ForestDefense::start(quint32 seed, int seats, int teams, const QVector<bool>& automated) {
    *this = ForestDefense{};
    if (seats < 1 || seats > 12 || teams < 1 || teams > 4 || teams > seats || automated.size()!=seats || !automated.contains(false)) return;
    width_ = mapSize(seats);
    seats_ = seats;
    teams_ = teams;
    automated_ = automated;
    random_ = botSeed_ = seed;
    finished_ = false;
    gold_.fill(28, seats);
    scores_.fill(0, seats);
    ready_.fill(0, seats);
    skill_.fill(0, seats);
    charged_.fill(-1,teams);
    lives_.fill(crystalLives, teams);
    spawned_.fill(0, teams);
    roads_.fill(0, width_ * width_);
    boosts_.fill(QVector<int>(deckSize), teams);

    // Route the approaches around the outer ground before entering the central
    // wedge. Build equally long arms, then rotate both for the other teams.
    // This gives every team the same travel times and building pockets.
    const int center = width_ / 2;
    // A bend, a loop, or a second crossing further inland. Opposite gates
    // have whole half-maps available; adjacent gates need separate wedges.
    // Leave the final three cells straight for building near the star.
    const bool wideMap = teams <= 2;
    const int layout = roll(3);
    const int entry = center < 14 ? 4 + roll(center - 9) : 5 + roll(std::max(3, center / 2 - 4));
    const int departure = 1 + roll(entry - 4);
    const int turn = std::min(entry - 2, departure + 2 + roll(entry - departure - 3));
    const int outerStart = wideMap ? 2 * center / 3 : center / 2;
    const int outerEnd = wideMap ? center : center - (layout ? turn : entry - 1);
    const int outer = outerStart + roll(outerEnd - outerStart);
    const int bend = 3 + roll(std::min(outer - 4, center - entry - 3));
    const int inlet = 1 + roll(bend - 1);
    const int shoulder = layout == 2 ? 1 : 1 + roll(2);
    // Scale the inland bends with the map. A three-cell span between legs
    // offers a useful tower position on three sides without filling the star.
    const bool roomy = center >= 16 && !wideMap;
    const int innerStart = wideMap || roomy ? std::max(entry + 1, center / 2) : entry + 1;
    const int innerEnd = center - (roomy ? 7 : 4);
    const int inner = innerStart + roll(innerEnd - innerStart);
    const int minSpan = wideMap ? 2 : roomy ? 3 : 1;
    const int tipEnd = center - (roomy ? 4 : 2);
    const int tip = inner + minSpan + roll(tipEnd - inner - minSpan);
    const int height = wideMap ? center / 2 + 1 + roll(center / 4)
                      : roomy ? std::min(center - tip - 1, 4 + roll(3))
                              : 2 + roll(std::min(4, center - tip - 2));
    const int inlandHeight = layout == 2 && !wideMap && !roomy ? std::min(shoulder + 2, center - tip - 1) : height;
    QVector<QVector<int>> arms;
    for (int branch = 0; branch < 2; ++branch) {
        const int sign = branch ? -1 : 1;
        int x = 0, y = 0;
        QVector<int> arm{center * width_};
        auto walk = [&](int toX, int toY) {
            while (x != toX || y != toY) {
                if (x != toX) x += toX > x ? 1 : -1;
                else y += toY > y ? 1 : -1;
                arm.append((center + sign * y) * width_ + x);
            }
        };
        walk(departure, 0);
        if (layout == 0) {
            walk(departure, outer);
            walk(entry - 1, outer);
            walk(entry - 1, bend);
        } else {
            // Loop around a buildable pocket and cross the outbound leg.
            walk(departure, inlet);
            walk(turn, inlet);
            walk(turn, outer);
            walk(departure, outer);
            walk(departure, bend);
        }
        walk(entry, bend);
        walk(entry, shoulder);
        // A step on the way up or down shifts exposure to a different tower
        // pocket while preserving horizontal and vertical travel distances.
        // Opponents receive these same two approaches, rotated to their gate.
        const bool earlyStep = wideMap && branch == (inlet + tip) % 2;
        const bool lateStep = wideMap && !earlyStep;
        const int knee = (shoulder + inlandHeight) / 2;
        if (layout == 2) {
            if (earlyStep) {
                walk(tip - 1, shoulder);
                walk(tip - 1, knee);
                walk(tip, knee);
            } else walk(tip, shoulder);
            walk(tip, inlandHeight);
            if (lateStep) {
                walk(inner + 1, inlandHeight);
                walk(inner + 1, knee);
                walk(inner, knee);
            } else walk(inner, inlandHeight);
            walk(inner, 0);
        } else {
            walk(inner, shoulder);
            if (earlyStep) {
                walk(inner, knee);
                walk(inner + 1, knee);
                walk(inner + 1, inlandHeight);
            } else walk(inner, inlandHeight);
            if (lateStep) {
                walk(tip - 1, inlandHeight);
                walk(tip - 1, knee);
                walk(tip, knee);
            } else walk(tip, inlandHeight);
            walk(tip, 0);
        }
        walk(center, 0);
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
        pathView_.append(array(route));
    }
    offerCards();
}

void ForestDefense::offerCards() {
    offers_.clear();
    for (int team = 0; team < teams_; ++team) {
        QVector<int> people;
        for (int i = team; i < seats_; i += teams_)
            if (!automated_[i]) people.append(i);
        const int picker = !people.isEmpty() && lives_[team] ? people[wave_ % people.size()] : -1;
        // One option supports an existing tower. The other can open a different build.
        QVector<int> types;
        for (const auto& t : towers_)
            if (t.owner % teams_ == team && !types.contains(t.kind)) types.append(t.kind);
        const int kind = types.isEmpty() ? roll(3) : types[roll(int(types.size()))];
        const int a = kind * bonusCount + roll(bonusCount);
        const int b = (a + 1 + roll(deckSize - 1)) % deckSize;
        offers_.append({picker, a, b, -1});
    }
}

bool ForestDefense::road(int cell) const {
    return cell < 0 || cell >= (width_ * width_) || roads_[cell] != 0;
}

bool ForestDefense::buildable(int seat, int cell) const {
    if (road(cell)) return false;
    if (teams_ == 1) return true;
    int closest = -1, distance = INT_MAX;
    for (int team=0; team<teams_; ++team) {
        const int gate=paths_[2*team].first();
        const int d=squareDistance(cell%width_,cell/width_,gate%width_,gate/width_);
        if (d<distance) { distance=d; closest=team; }
        else if (d==distance) closest=-1;
    }
    // The exact boundary is shared. Fallen teams release their entire territory.
    return closest<0 || closest==seat%teams_ || !lives_[closest];
}

bool ForestDefense::build(int seat, int cell, int kind) {
    if (fighting_ || kind < 0 || kind >= kinds.size() || !buildable(seat,cell) || gold_[seat] < costs[kind] ||
        !lives_[seat % teams_])
        return false;
    int owned = 0;
    for (const auto& tower : towers_) {
        if (tower.cell == cell) return false;
        if (tower.owner == seat) ++owned;
    }
    if (owned >= towersPerSeat) return false;
    gold_[seat] -= costs[kind];
    Tower tower;
    tower.id = allocateId();
    tower.owner = seat;
    tower.cell = cell;
    tower.kind = kind;
    tower.hp = towerHealth(tower);
    towers_.append(tower);
    return true;
}

bool ForestDefense::act(int seat, const QJsonObject& input) {
    publicBoard_ = {};
    if (finished_ || seat < 0 || seat >= seats_ || !lives_[seat % teams_] ||
        QJsonDocument(input).toJson(QJsonDocument::Compact).size() > 160)
        return false;
    const auto op = input.value("op").toString();
    if (op == "ready" && input.size() == 1 && !fighting_) {
        ready_[seat] = 1;
        return true;
    }
    if (op == "ice" && input.size() == 1 && fighting_ && skill_[seat] == 0) {
        const int team = seat % teams_;
        skill_[seat] = iceRecharge;
        for (auto& mob : mobs_)
            if (mob.path / 2 == team) mob.slow = 30;
        const int gate = paths_[2 * team].first();
        if (events_.size() < eventLimit) events_.append({gate, gate, 6});
        return true;
    }
    if (op == "card" && !fighting_ && input.size() == 3 && number(input["wave"], wave_ + 1, wave_ + 1) &&
        number(input["card"], 0, deckSize - 1)) {
        auto& offer = offers_[seat % teams_];
        const int card = input["card"].toInt();
        if (ready_[seat] || offer[0] != seat || offer[3]>=0 || (card != offer[1] && card != offer[2])) return false;
        offer[3] = card;
        // A team chooses one card. Automated builders still need their own
        // preparation turn, and human allies may build until the wave starts.
        for (int i=seat%teams_; i<seats_; i+=teams_)
            if (!automated_[i]) ready_[i]=1;
        return true;
    }
    if (op == "build" && input.size() == 3 && number(input.value("cell"), 0, (width_ * width_) - 1) &&
        input.value("kind").isString())
        return build(seat, input.value("cell").toInt(), int(kinds.indexOf(input.value("kind").toString())));
    if ((op != "upgrade" && op != "sell") || input.size() != 2 || !number(input.value("id"), 1, 1000000000))
        return false;
    const int id = input.value("id").toInt();
    for (qsizetype i = 0; i < towers_.size(); ++i) {
        auto& tower = towers_[i];
        if (tower.id != id || tower.owner != seat) continue;
        if (op == "upgrade" && tower.level < maxLevel && gold_[seat] >= upgradePrices[tower.level - 1]) {
            gold_[seat] -= upgradePrices[tower.level - 1];
            ++tower.level;
            tower.hp = std::min(towerHealth(tower), tower.hp + 4);
            return true;
        }
        if (op == "sell") {
            gold_[seat] = std::min(9999, gold_[seat] + buildingRefund(costs[tower.kind] + invested(tower.level)));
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
    const int party = (seats_ - 1) / teams_;
    // A missed opening must leave a decision before the first boss. Both gates count.
    if (seats_ == 2 && teams_ == 2 && wave <= 2) return wave + 1;
    const int extra = std::min(party, std::max(0, wave - 3));
    return std::min(waveLimit(seats_, teams_), (6 + wave + teams_ - 1) / teams_ +
                    (teams_ > 1 ? (wave - 1) / 4 : 0) + extra);
}

int ForestDefense::enemyType(int wave, int index) const {
    const int count = perGate(wave);
    // Co-op changes approaches every pair. Rival gates alternate with each spawn.
    const int fromEnd = count - 1 - index;
    if (wave % 3 == 0) {
        if (fromEnd == 0) return boss;
        if (teams_ == 1 && wave >= 9 && fromEnd % 2 == 0 && fromEnd / 2 <= (seats_ - 1) / 3) return boss;
        // Three spawn intervals apart puts the pair on opposite paths.
        if (teams_ > 1 && seats_ >= 2 * teams_ && wave >= 6 && fromEnd == 3) return boss;
    }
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
    int owned = 0, teamTowers = 0, airDefense = 0;
    int elements[4]{};
    int coverage[2]{};
    for (const auto& tower : towers_) {
        if (tower.owner % teams_ != team) continue;
        ++teamTowers;
        if (tower.owner == seat) ++owned;
        ++elements[tower.kind];
        if (canHit(tower.kind, flying)) ++airDefense;
        const int range = towerRange(tower);
        for (int i = 0; i < 2; ++i)
            for (int r : paths_[2 * team + i])
                if (100 * squareDistance(tower.cell % width_, tower.cell / width_, r % width_, r / width_) <= range * range)
                    coverage[i] += tower.level;
    }
    const auto bot = BotProfile::forSeat(botSeed_,seat);
    const int opening = bot.style == BotProfile::Cautious ? 0 : bot.style == BotProfile::Bold ? 1 : 2;
    const int incoming = fighting_ ? wave_ : wave_ + 1;
    int formation[5]{};
    const int waveSize=perGate(incoming);
    for(int index=0;index<waveSize;++index) ++formation[enemyType(incoming,index)];
    const bool needsWind = formation[flying]>0 && teamTowers > 0 &&
                           (!airDefense || (teamTowers >= 2 && elements[3] * waveSize < teamTowers * formation[flying]));
    const bool needsBolt = formation[2]>0 && teamTowers>0 && elements[2]*waveSize < teamTowers*formation[2];
    const bool needsFrost = formation[1]+formation[boss]>0 && teamTowers>0 &&
                            elements[0]*waveSize < teamTowers*(formation[1]+formation[boss]);
    const int kind = needsWind ? 3 : needsBolt ? 2 : needsFrost ? 0 : (teamTowers + opening) % 3;
    if (!fighting_ && owned < towersPerSeat && gold_[seat] >= costs[kind]) {
        const int flank = coverage[0] == coverage[1] ? teamTowers % 2 : int(coverage[1] < coverage[0]);
        const auto& route = paths_[2 * team + flank];
        const int range = effectiveRange(width_, kind, 1, boosts_[team][kind*bonusCount+Reach]);
        // Add a row span per road tile. The prefix sum gives the exact number of
        // tiles in range without walking both paths for every potential tower.
        const int radius = std::min(width_ - 1, range / 10);
        QVector<int> spans(radius + 1);
        for (int dy = 0, dx = radius; dy <= radius; ++dy) {
            while (100 * (dx*dx + dy*dy) > range*range) --dx;
            spans[dy] = dx;
        }
        QVector<int> weights(width_ * width_);
        for (int lane = 0; lane < 2; ++lane) {
            const int weight = lane == flank && coverage[0] != coverage[1] ? 2 : 1;
            for (int r : paths_[2 * team + lane]) {
                const int x = r % width_, y = r / width_;
                for (int row = std::max(0, y - radius); row <= std::min(width_ - 1, y + radius); ++row) {
                    const int dx = spans[std::abs(y - row)];
                    weights[row * width_ + std::max(0, x - dx)] += weight;
                    if (x + dx + 1 < width_) weights[row * width_ + x + dx + 1] -= weight;
                }
            }
        }
        const auto anchor = bot.style == BotProfile::Bold ? route[route.size()/2]
                          : teamTowers < 2 || bot.style == BotProfile::Cautious ? route.last() : route[route.size()*2/3];
        int best = -1, bestScore = -100000, covered = 0;
        for (int cell = 0; cell < (width_ * width_); ++cell) {
            if (cell % width_ == 0) covered = 0;
            covered += weights[cell];
            if (!buildable(seat,cell)) continue;
            bool occupied = false;
            for (const auto& tower : towers_)
                if (tower.cell == cell) occupied = true;
            if (occupied) continue;
            const int value = covered * ((teamTowers < 2 ? 1 : 5) + bot.skill)
                  - squareDistance(cell % width_, cell / width_, anchor % width_, anchor / width_);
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
    const Tower* candidate = nullptr;
    for (const auto& tower : towers_) {
        if (tower.owner != seat || tower.level >= maxLevel || gold_[seat] < upgradePrices[tower.level - 1]) continue;
        if (!candidate || (tower.kind==kind && candidate->kind!=kind)) candidate=&tower;
    }
    if (candidate) {
        const bool upgraded = act(seat, {{"op", "upgrade"}, {"id", candidate->id}});
        Q_UNUSED(upgraded);
    }
}

void ForestDefense::beginWave() {
    for (int team = 0; team < teams_; ++team) {
        if (!lives_[team]) continue;
        const auto& offer = offers_[team];
        auto weight = [&](int card) {
            int value = 0;
            for (const auto& t : towers_)
                if (t.owner % teams_ == team && t.kind == card / bonusCount) value += t.level;
            if (!value) return 0;
            const int kind = card / bonusCount, effect = card % bonusCount;
            const auto* bonus = boosts_[team].constData() + kind * bonusCount;
            const bool unlock = !bonus[effect] &&
                ((effect == Reach && (kind == 0 || kind == 3)) ||
                 (effect == Haste && (kind == 2 || bonus[Poison])) ||
                 (effect == Poison && bonus[Haste]));
            return value * 2 + int(unlock);
        };
        // The extra risk requires an explicit pick. An absent player never spends team health.
        const bool rare = (wave_ + 1) % 3 == 0;
        const int card = offer[3] >= 0 ? offer[3] : !rare && weight(offer[2]) > weight(offer[1]) ? offer[2] : offer[1];
        charged_[team] = rare && offer[3] == offer[2] ? card / bonusCount : -1;
        ++boosts_[team][card];
        if (card % bonusCount == Vitality)
            for (auto& t : towers_)
                if (t.owner % teams_ == team && t.kind == card / bonusCount) t.hp += 2;
    }
    offers_.clear();
    wave_ = std::min(wave_ + 1, 1000000);
    startLives_ = lives_;
    waveTick_ = 0;
    waveCount_ = 0;
    for (int life : lives_) if (life > 0) waveCount_ += perGate(wave_);
    fighting_ = true;
    spawned_.fill(0);
    storm_ = wave_ % 4 == 0 ? 1 : 0;
    for (auto& tower : towers_) {
        tower.hp = std::min(towerHealth(tower), tower.hp + 2);
        if (charged_[tower.owner % teams_] == tower.kind) tower.hp = std::max(1,tower.hp-4);
        if (storm_) {
            tower.hp -= 4;
            if (events_.size() < eventLimit) events_.append({tower.cell, tower.cell, 4});
        }
    }
    towers_.erase(std::remove_if(towers_.begin(), towers_.end(), [](const Tower& tower) { return tower.hp <= 0; }),
                  towers_.end());
    for (int seat = 0; seat < seats_; ++seat) {
        if (lives_[seat % teams_]) gold_[seat] = std::min(9999, gold_[seat] + (seats_ > 2 * teams_ ? 5 : 8));
    }
}

int ForestDefense::towerRange(const Tower& tower) const {
    const int reach = boosts_[tower.owner % teams_][tower.kind * bonusCount + Reach];
    return effectiveRange(width_, tower.kind, tower.level, reach);
}

int ForestDefense::towerHealth(const Tower& tower) const {
    const int vitality = boosts_[tower.owner % teams_][tower.kind * bonusCount + Vitality];
    return maxHealth(tower.level, vitality);
}

void ForestDefense::resolveCombat() {
    auto reward = [&](int owner, int amount) {
        for (int i = owner % teams_; i < seats_; i += teams_) gold_[i] = std::min(9999, gold_[i] + amount);
    };
    auto hitMob = [&](int index, int amount, int towerOwner) {
        auto& mob = mobs_[index];
        mob.hp -= amount;
        if (mob.hp <= 0) {
            // Credit every teammate, without multiplying the entire bounty by party size.
            const int members = (seats_ + teams_ - 1 - towerOwner % teams_) / teams_;
            reward(towerOwner, 1 + (wave_ < 5 ? 3 : 1) / members);
            scores_[towerOwner] = std::min(1000000000, scores_[towerOwner] + 3);
        }
    };
    auto emitArea = [&](int cell, int kind) {
        if (events_.size() < eventLimit) events_.append({cell,cell,kind});
    };
    const auto near = [&](int first, int second, int radius) {
        return squareDistance(first%width_,first/width_,second%width_,second/width_) <= radius*radius;
    };
    for (auto& cloud : mist_) {
        if (cloud.remaining % 5 == 0) {
            emitArea(cloud.cell,9);
            for (int i=0; i<mobs_.size(); ++i) {
                const auto& m=mobs_[i];
                if (m.hp>0 && near(cloud.cell,mobCell(m),2)) hitMob(i,cloud.strength,cloud.owner);
            }
        }
        --cloud.remaining;
    }
    mist_.removeIf([](const Mist& cloud){return cloud.remaining<=0;});
    for (int i = 0; i < mobs_.size(); ++i) {
        auto& m = mobs_[i];
        if (m.hp<=0) continue;
        // Armoured escorts restore one hurt neighbour. Freeze or stun buys time against bosses.
        if (wave_>=3 && m.type==2 && !m.stun && waveTick_%25==0) {
            for (auto& other:mobs_) {
                if (&other==&m || other.hp<=0 || other.hp==other.maxHp || !near(mobCell(m),mobCell(other),3)) continue;
                other.hp=std::min(other.maxHp,other.hp+2);
                emitArea(mobCell(other),11);
                break;
            }
        }
        if (m.type == boss && !m.stun && (!m.slow || waveTick_%2==0)) {
            ++m.pulse;
            if (m.pulse == 20) emitArea(mobCell(m),12);
            if (m.pulse == 30) {
                m.pulse = 0;
                emitArea(mobCell(m),13);
                for(auto& t:towers_) if(near(t.cell,mobCell(m),2)) t.hp-=2;
            }
        }
        if (m.immunity > 0) --m.immunity;
        if (m.poison > 0) {
            if (waveTick_ % 10 == 0) hitMob(i, m.venom, m.poisonOwner);
            --m.poison;
        }
    }
    for (auto& tower : towers_) {
        if (tower.hp <= 0) continue;
        const auto* bonus = boosts_[tower.owner % teams_].constData() + tower.kind * bonusCount;
        // Carry fractional recovery into the next shot, never more than once per tick.
        if (tower.cooldown > 0) {
            tower.cooldown -= 100 + hastePercent * bonus[Haste];
            if (tower.cooldown > 0) continue;
        }
        const int x = (tower.cell % width_) * 10, y = (tower.cell / width_) * 10;
        const int range = towerRange(tower);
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
        if (mobIndex < 0 && towerIndex < 0) {
            tower.cooldown = 0;
            continue;
        }
        int targetCell = 0;
        if (mobIndex >= 0) {
            auto& mob = mobs_[mobIndex];
            targetCell = mobCell(mob);
            const int rally = bonus[Vitality] && bonus[Power] && tower.hp*2<=towerHealth(tower) ? rallyPower : 0;
            const int charge = charged_[tower.owner % teams_]==tower.kind ? chargePower : 0;
            const int power = strikePower(damage[tower.kind] + damagePerLevel * (tower.level - 1) + bonus[Power] + rally + charge,
                                          botSeed_, tick_, tower.cell);
            tower.shots=(tower.shots+1)%3;
            const bool evolved = tower.level==maxLevel;
            auto strike = [&](int index, int amount) {
                auto& target = mobs_[index];
                // Lightning pierces the escort's shell; damage over time already bypasses it.
                if (wave_>=3 && target.type==2 && tower.kind!=2) amount=std::max(1,amount-2);
                hitMob(index, amount, tower.owner);
                if (bonus[Stun] && !target.immunity) {
                    target.stun = bonus[Stun] * (target.type == boss ? 1 : 2);
                    target.immunity = target.stun + 12;
                }
                if (bonus[Poison] && (!target.poison || bonus[Poison] >= target.venom)) {
                    target.poison = 30;
                    target.venom = bonus[Poison];
                    target.poisonOwner = tower.owner;
                }
            };
            strike(mobIndex, power);
            if (tower.kind == 0) mob.slow = std::max(mob.slow, 12);
            if (!tower.shots && bonus[Poison] && bonus[Haste]) {
                // One active field per tower cell. Repeated casts refresh rather than multiply damage.
                mist_.removeIf([&](const Mist& cloud){return cloud.cell==targetCell;});
                if (mist_.size()<16) {
                    mist_.append({targetCell,tower.owner,std::min(3,bonus[Poison]),15+5*std::min(5,bonus[Poison])});
                    emitArea(targetCell,9);
                }
            }
            if ((bonus[Reach] || evolved) && (tower.kind==0 || tower.kind==3) && !tower.shots) {
                const bool frost = tower.kind==0;
                emitArea(targetCell,frost?8:10);
                for (auto& neighbour : mobs_) {
                    if (neighbour.hp<=0 || !near(targetCell,mobCell(neighbour),2) || !canHit(tower.kind,neighbour.type)) continue;
                    if (frost) neighbour.slow = std::max(neighbour.slow, std::min(28,10+bonus[Reach]*3));
                    else if (!neighbour.immunity) {
                        neighbour.stun=5;
                        neighbour.immunity=17;
                    }
                }
            }
            if (tower.kind == 1 || tower.kind == 2) {
                QSet<int> struck{mobIndex};
                int origin = targetCell;
                const int jumps = evolved || (tower.kind==2 && bonus[Haste]) ? 3 : 2;
                for (int jump = 0; jump < jumps; ++jump) {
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
                    strike(next, std::max(1, power * 3 / 5));
                    struck.insert(next);
                    if (events_.size() < eventLimit) events_.append({origin, cell, tower.kind});
                    if (tower.kind == 2) origin = cell;
                }
            }
        } else {
            auto& other = towers_[towerIndex];
            targetCell = other.cell;
            other.hp -= siegeDamage(tower.kind) + damagePerLevel * (tower.level - 1) + bonus[Power];
            if (other.hp <= 0) {
                reward(tower.owner, costs[other.kind] + invested(other.level));
                scores_[tower.owner] = std::min(1000000000, scores_[tower.owner] + 7);
            }
        }
        tower.cooldown = std::max(1, tower.cooldown + 100 * (cooldown[tower.kind] - tower.level + 2));
        if (events_.size() < eventLimit) events_.append({tower.cell, targetCell, tower.kind == 3 ? 7 : tower.kind});
    }
    towers_.erase(std::remove_if(towers_.begin(), towers_.end(), [](const Tower& tower) { return tower.hp <= 0; }),
                  towers_.end());
    for (auto& mob : mobs_) {
        if (mob.hp <= 0) continue;
        if (mob.stun > 0) {
            --mob.stun;
            continue;
        }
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
        const int speed = mob.outward ? 8 : pace(mob.type, wave_);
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
                const int loss = std::min(lives_[target], mob.type == boss ? bossDamage : 1);
                lives_[target] -= loss;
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

void ForestDefense::control(int seat, bool automated) {
    publicBoard_ = {};
    if (seat < 0 || seat >= seats_ || finished_) return;
    automated_[seat] = automated;
    if (fighting_) return;
    if (!automated && offers_[seat % teams_][3] < 0) ready_[seat] = 0;
    auto& offer = offers_[seat % teams_];
    if (offer[3] < 0 && lives_[seat % teams_] > 0 && (offer[0] == -1 || automated_[offer[0]])) {
        offer[0] = -1;
        for (int i = seat % teams_; i < seats_; i += teams_)
            if (!automated_[i] && !ready_[i]) { offer[0] = i; break; }
    }
}

bool ForestDefense::pending() const {
    if (finished_) return false;
    if (fighting_) return true;
    for (int seat = 0; seat < seats_; ++seat)
        if (automated_[seat] && !ready_[seat]) return true;
    for (int seat = 0; seat < seats_; ++seat)
        if (!automated_[seat] && lives_[seat % teams_] && !ready_[seat]) return false;
    return true;
}

void ForestDefense::tick() {
    publicBoard_ = {};
    if (finished_) return;
    if (!fighting_) {
        bool changed = false;
        for (int seat = 0; seat < seats_; ++seat) {
            if (!automated_[seat]) continue;
            if (!ready_[seat]) {
                // Spend the available preparation budget here. During combat
                // bots, like people, can only upgrade existing towers.
                int before;
                do {
                    before=gold_[seat];
                    automate(seat);
                } while (gold_[seat]<before);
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
            const int late = std::clamp(wave_ - 7, 0, 200);
            const double extra = teams_ == 1 ? 1.65 * std::max(0, seats_ - 2) : 0;
            const double pressure = 1.0 + .18 * ((seats_ - 1) / teams_) + .13 * (teams_ - 1) + extra;
            const double health = 6 + 2 * wave_ + late * late * pressure / 2.5;
            const int hp = std::min(9999, int(std::ceil(health * healthScale[type])));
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
    if (wave_ % 6 == 0 && !storm_ && waveTick_ % 50 == 10) {
        for (auto& m : mobs_) m.slow=std::max(m.slow,10);
        if (events_.size()<eventLimit) events_.append({width_*width_/2,width_*width_/2,6});
    }
    const bool routine = waveTick_%40==0;
    for (int seat = 0; seat < seats_; ++seat) {
        if (!automated_[seat]) continue;
        if (routine) automate(seat);
        if (skill_[seat] || (!routine && wave_%3!=0)) continue;
        int incoming = 0;
        bool charging = false;
        for (const auto& mob : mobs_) {
            // Earlier defenders may already have frozen this group on this tick.
            if (mob.path/2 != seat%teams_ || mob.slow || mob.stun) continue;
            ++incoming;
            if (mob.type==boss && mob.pulse>=20) charging=true;
        }
        if (!charging && !routine) continue;
        const auto bot = BotProfile::forSeat(botSeed_,seat);
        if (charging || incoming >= 5 - bot.skill - bot.support / 2) {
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
        mist_.clear();
        charged_.fill(-1);
        if (wave_%5==0)
            for(int i=0;i<seats_;++i)
                if(lives_[i%teams_]>0 && lives_[i%teams_]==startLives_[i%teams_]) gold_[i]=std::min(9999,gold_[i]+5);
        storm_ = 0;
        offerCards();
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
    if (publicBoard_.isEmpty()) publicBoard_ = boardView();
    auto result = publicBoard_;
    QJsonArray offers;
    for (int team=0; team<offers_.size(); ++team)
        offers.append(seat>=0 && team==seat%teams_ ? array(offers_[team]) : QJsonArray{});
    result.insert("offers", offers);
    result.insert("risk", seat>=0 && !offers_.isEmpty() && (wave_+1)%3==0 ? offers_[seat%teams_][2] : -1);
    return result;
}

QJsonObject ForestDefense::boardView() const {
    QJsonArray towers, mobs, events, boosts;
    for (const auto& row : boosts_) boosts.append(array(row));
    for (const auto& tower : towers_)
        towers.append(QJsonObject{{"id", tower.id},
                                  {"owner", tower.owner},
                                  {"cell", tower.cell},
                                  {"kind", kinds[tower.kind]},
                                  {"level", tower.level},
                                  {"range", towerRange(tower)},
                                  {"maxHp", towerHealth(tower)},
                                  {"hp", tower.hp}});
    for (const auto& mob : mobs_) {
        QJsonObject unit{{"id", mob.id},
                                {"path", mob.path},
                                {"cell", mobCell(mob)},
                                {"next", mobCell(mob, 1)},
                                {"part", mob.progress % 10},
                                {"hp", mob.hp},
                                {"maxHp", mob.maxHp},
                                {"slow", mob.slow},
                                {"type", mob.type}};
        if (mob.poison || mob.stun) unit["fx"] = (mob.poison ? 1 : 0) | (mob.stun ? 2 : 0);
        if (mob.type==boss && mob.pulse>=20) unit["warn"]=mob.pulse-19;
        if (mob.type==2 && wave_>=3 && waveTick_%25>=20 && !mob.stun) unit["warn"]=waveTick_%25-19;
        mobs.append(unit);
    }
    for (const auto& event : events_) {
        QJsonObject effect{{"from", event.from}, {"to", event.to}, {"kind", event.kind}};
        if (event.kind == 3) effect.insert("team", event.team);
        // A regular hit already means one life. Only bosses need the extra value.
        if (event.crystalDamage > 1) effect.insert("damage", event.crystalDamage);
        events.append(effect);
    }
    int total = waveCount_, remaining = int(mobs_.size());
    QVector<int> formation;
    if (!fighting_ && !finished_) {
        const int active = int(std::count_if(lives_.begin(), lives_.end(), [](int life) { return life > 0; }));
        const int count = perGate(wave_ + 1);
        total = remaining = active * count;
        formation.fill(0,boss+1);
        for (int index = 0; index < count; ++index)
            formation[enemyType(wave_ + 1, index)] += active;
    } else if (fighting_) {
        const int count = perGate(wave_);
        for (int t = 0; t < teams_; ++t)
            if (lives_[t] > 0) remaining += std::max(0, count - spawned_[t]);
    }
    return {{"width", width_},        {"height", width_},
            {"seats", seats_},        {"teams", teams_},
            {"wave", wave_},          {"tick", tick_},
            {"storm", storm_}, {"charged",array(charged_)},
            {"winner", winner_},      {"phase", finished_ ? "finished" : fighting_ ? "fight" : "build"},
            {"gold", array(gold_)},   {"scores", array(scores_)},
            {"lives", array(lives_)}, {"ready", array(ready_)},
            {"formation",array(formation)}, {"limit", teams_ ? towersPerSeat : 0},
            {"boosts", boosts},
            {"upgrades", prices()},
            {"paths", pathView_},     {"towers", towers},
            {"mobs", mobs},           {"events", events},
            {"skill", array(skill_)}, {"remaining", remaining}, {"total", total}};
}

bool ForestDefense::valid(const QJsonObject& state, int seats) {
    if (seats < 1 || seats > 12) return false;
    const int width_ = mapSize(seats), cells = width_ * width_;
    if (QJsonDocument(state).toJson(QJsonDocument::Compact).size() > maxStateBytes ||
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
        !checkList("charged", teams, -1, 3) || !number(state["risk"], -1, deckSize-1) ||
        !checkList("lives", teams, 0, crystalLives) || !checkList("ready", seats, 0, 1) ||
        !checkList("skill", seats, 0, iceRecharge) || !number(state["total"], 0, teams * waveLimit(seats, teams)) ||
        !checkList("formation",phase=="build"?boss+1:0,0,state["total"].toInt()) ||
        !number(state["remaining"], 0, state["total"].toInt()))
        return false;
    if(phase=="build") {
        int count=0;
        for(auto n:state["formation"].toArray()) count+=n.toInt();
        if(count!=state["total"].toInt()) return false;
    }
    const int wave = state["wave"].toInt();
    const auto offers = state["offers"].toArray(), boosts = state["boosts"].toArray();
    if (!state["offers"].isArray() || offers.size() != (phase == "build" ? teams : 0) ||
        boosts.size() != teams || state["limit"] != towersPerSeat ||
        state["upgrades"] != prices()) return false;
    for (int team = 0; team < teams; ++team) {
        const auto row = boosts[team].toArray();
        if (row.size() != deckSize) return false;
        int total = 0;
        for (const auto& count : row) {
            if (!number(count, 0, wave)) return false;
            total += count.toInt();
        }
        const bool alive = state["lives"].toArray()[team].toInt() > 0;
        if (total > wave || (alive && total != wave)) return false;
        if (phase != "build") continue;
        if (!offers[team].isArray()) return false;
        const auto offer = offers[team].toArray();
        if (offer.isEmpty()) continue;
        if (offer.size() != 4 || !number(offer[0], -1, seats - 1) ||
            (offer[0] != -1 && (!alive || offer[0].toInt() % teams != team)) ||
            !number(offer[1], 0, deckSize - 1) || !number(offer[2], 0, deckSize - 1) ||
            offer[1] == offer[2] || (offer[3] != -1 && (offer[0] == -1 || (offer[3] != offer[1] && offer[3] != offer[2]))))
            return false;
    }
    if (!state.value("paths").isArray() || !state.value("towers").isArray() ||
        !state.value("mobs").isArray() || !state.value("events").isArray())
        return false;
    const auto paths = state.value("paths").toArray();
    if (paths.size() != teams * 2) return false;
    const int center = (width_ / 2) * width_ + width_ / 2;
    const int west = (width_ / 2) * width_;
    QVector<int> used(cells, -1);
    const auto length = paths.first().toArray().size();
    if (length < 3 || length > 3 * width_) return false;
    for (int i = 0; i < paths.size(); ++i) {
        const auto route = paths[i].toArray();
        const auto base = paths[i % 2].toArray();
        const int team = i / 2;
        if (route.size() != length || route.first() != rotateCell(west, rotation(teams, i), width_) ||
            route.last() != center) return false;
        int previous = -1;
        QSet<int> edges;
        for (int j = 0; j < length; ++j) {
            if (!number(route[j], 0, cells - 1)) return false;
            const int n = route[j].toInt();
            // Revisiting a crossing is legal. Retracing an edge or passing the star early is not.
            const int edge = std::min(n, previous) * cells + std::max(n, previous);
            if (edges.contains(edge) || (n == center && j + 1 < length) ||
                (n != center && used[n] >= 0 && used[n] != team) ||
                (i >= 2 && n != rotateCell(base[j].toInt(), rotation(teams, i), width_)) ||
                (previous >= 0 && std::abs(n % width_ - previous % width_) + std::abs(n / width_ - previous / width_) != 1))
                return false;
            edges.insert(edge);
            used[n] = team;
            previous = n;
        }
    }
    const auto towers = state.value("towers").toArray(), mobs = state.value("mobs").toArray();
    const auto events = state.value("events").toArray();
    if (towers.size() > seats * towersPerSeat || mobs.size() > teams * waveLimit(seats, teams) || events.size() > eventLimit) return false;
    QSet<int> occupied, ids;
    QVector<int> towerCounts(seats);
    for (const auto& value : towers) {
        if (!value.isObject()) return false;
        const auto t = value.toObject();
        if (!number(t.value("id"), 1, 1000000000) || !number(t.value("owner"), 0, seats - 1) ||
            !number(t.value("cell"), 0, cells - 1) || !number(t.value("level"), 1, maxLevel) ||
            !kinds.contains(t.value("kind").toString()))
            return false;
        const int team = t["owner"].toInt() % teams;
        const int kind = int(kinds.indexOf(t["kind"].toString()));
        const auto row = boosts[team].toArray();
        const int level = t["level"].toInt();
        const int maxHp = maxHealth(level, row[kind * bonusCount + Vitality].toInt());
        const int range = effectiveRange(width_, kind, level, row[kind * bonusCount + Reach].toInt());
        if (++towerCounts[t["owner"].toInt()] > towersPerSeat || t["range"] != range ||
            t["maxHp"] != maxHp || !number(t["hp"], 1, maxHp)) return false;
        const int cell = t.value("cell").toInt(), id = t.value("id").toInt();
        if (used[cell] >= 0 || occupied.contains(cell) || ids.contains(id)) return false;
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
            (m.contains("fx") && !number(m["fx"], 1, 3)) || !number(m.value("slow"), 0, 30) || !number(m.value("type"), 0, 4))
            return false;
        if (m.contains("warn") && ((m["type"]!=boss && m["type"]!=2) ||
            !number(m["warn"],1,m["type"]==boss?10:5))) return false;
        const int id = m.value("id").toInt();
        if (ids.contains(id) || used[m.value("cell").toInt()] < 0 || used[m.value("next").toInt()] < 0)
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
            !number(e.value("kind"), 0, 13) ||
            (e["kind"] == 3 && (e["to"] != center || !number(e["team"], 0, teams - 1))) ||
            (e.contains("damage") && (e["kind"] != 3 || !number(e["damage"], 2, bossDamage))))
            return false;
    }
    return true;
}
