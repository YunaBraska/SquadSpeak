#include "echo_expedition.hpp"
#include "arcade.hpp"

#include <QJsonArray>
#include <QRandomGenerator>
#include <algorithm>
#include <cmath>

namespace {
enum AidKind { PowerGrid, Caravan, ClinicTeam };
enum SiteKind { Archive, Depot, Camp, Distress };
enum Role { Guard, Scout, Medic, Technician };
enum Room { Garden, Clinic, Antenna };
enum Gear { Pack, Medkit, Visor, Gloves };
enum Visitor { Dog, Drone, Guide, Fox, Archivist, Mechanic, VisitorCount };
enum Mission { Evacuate, Cure, Water, Rebuild };
enum Puzzle { Cables, Signal, Crossing, Memory, Lamps, Balance, PuzzleCount };

// Forecast both routes from the current sector. A visitor with one sector left
// will have left the party by the time we arrive.
QJsonArray contacts(quint32 seed, int current, const QJsonArray& support) {
    QRandomGenerator random(seed ^ 0x9be2e78du);
    QVector<int> usual, rare;
    for (int kind = 0; kind < VisitorCount; ++kind)
        if (kind != current && support[kind].toInt() <= 1) (kind < Fox ? usual : rare).append(kind);
    // At most the current visitor and one other companion are excluded.
    const int first = usual.takeAt(random.bounded(int(usual.size())));
    const auto& others = usual.isEmpty() || random.bounded(2) ? rare : usual;
    const int second = others[random.bounded(int(others.size()))];
    return random.bounded(2) ? QJsonArray{first, second} : QJsonArray{second, first};
}

// One local puzzle, one four-value submission regardless of the number of taps.
QJsonArray panel(quint32 seed) {
    QRandomGenerator random(seed ^ 0x741af653u);
    const int kind = random.bounded(int(PuzzleCount));
    if (kind == Lamps) {
        // Each switch toggles its lamp and its two neighbors. Scramble with two or three presses.
        constexpr int masks[]{3, 5, 6, 9, 10, 12, 7, 11, 13, 14};
        const int mask = masks[random.bounded(int(std::size(masks)))];
        return {Lamps, mask & 1, (mask >> 1) & 1, (mask >> 2) & 1, mask >> 3};
    }
    if (kind == Balance) {
        // Either balance two pairs or use a single counterweight against three smaller weights.
        const int low = 1 + random.bounded(3), gap = 1 + random.bounded(2);
        const int high = low + 2 * gap + 1 + random.bounded(2);
        int weights[]{low, low + gap, high - gap, high};
        if (random.bounded(3) == 0) weights[3] = weights[0] + weights[1] + weights[2];
        Arcade::shuffle(weights, random);
        return {Balance, weights[0], weights[1], weights[2], weights[3]};
    }
    if (kind == Cables) {
        // Four connected elbows, with either horizontal or vertical terminals.
        constexpr int options[][4]{{2,1,0,3}, {1,2,3,0}, {1,3,0,2}, {0,2,1,3}};
        const auto& route = options[random.bounded(4)];
        return {Cables, route[0], route[1], route[2], route[3]};
    }
    QJsonArray pattern{kind};
    int row = random.bounded(4);
    for (int col = 0; col < 4; ++col) {
        pattern.append(row);
        if (kind == Signal || kind == Memory)
            row = (row + 1 + random.bounded(3)) % 4;
        else
            row = std::clamp(row + random.bounded(3) - 1, 0, 3);
    }
    return pattern;
}
int score(int clues, int rescues, int relays, int repairs, bool mission) {
    return 3 * clues + 2 * std::min(rescues, 2) + std::min(relays, 3) + 2 * repairs + 2 * int(mission);
}

QJsonArray numbers(const QVector<int>& values) {
    QJsonArray out;
    for (int value : values) out.append(value);
    return out;
}
bool integer(const QJsonValue& value, int lo, int hi) {
    const int n = value.toInt(lo - 1);
    return value.isDouble() && n >= lo && n <= hi && value.toDouble() == n;
}
// Each system has three distinct recordings. One transmission is interference.
int corroborated(int a, int b, int c) {
    a /= 3;
    b /= 3;
    c /= 3;
    if (a == b) return a == c ? -1 : a;
    return a == c || b == c ? c : -1;
}
} // namespace

void EchoExpedition::setup(Arcade& a) {
    *this = EchoExpedition{};
    answers_ = {0, 1, 2, 3};
    Arcade::shuffle(answers_, a.random);
    answers_.removeLast();
    const int source = answers_[0] * 3, first = a.roll(3);
    evidence_ = {source + first, source + (first + 1 + a.roll(2)) % 3, answers_[1] * 3 + a.roll(3)};
    Arcade::shuffle(evidence_, a.random);
    Arcade::shuffle(answers_, a.random);
    seed_ = a.random.generate();
    mission_ = (seed_ >> 12) % 4;
    if (a.mode == "radio") {
        // Private sequence, independent of the public scenery seed.
        broadcast_ = {Memory, a.roll(4)};
        while (broadcast_.size() < 5) broadcast_.append((broadcast_.last().toInt() + 1 + a.roll(3)) % 4);
    }
    crew_.resize(a.capacity);
    for (int i = 0; i < a.capacity; ++i) gear_.append(i);
    sector();
}

void EchoExpedition::dock(const Arcade& a) {
    if (saved_ == 3 && missionSeat_ >= 0) {
        stage_ = "puzzle";
        turn_ = a.nextHuman(turn_);
    } else if (stage_ == "field") {
        stage_ = "bunker";
        advance(a);
    }
}

int EchoExpedition::route(int choice) const {
    // The low two bits select the landscape. Neither exit repeats this sector.
    return int((seed_ + 1 + (seed_ >> 5) % 2 + choice) % 4);
}

void EchoExpedition::sector(bool onFoot) {
    QRandomGenerator map(seed_);
    QVector<QPoint> positions{{2, 9}, {9, 2}, {10, 10}, {2, 2}};
    Arcade::shuffle(positions, map);
    sites_.clear();
    for (int& steps : support_) steps = std::max(0, steps - 1);
    const int required = total() == 3 ? 0 : std::max(0, total() - int(onFoot) - int(assisted(Guide)));
    const int spare = 1 + map.bounded(3);
    for (int i = 0; i < 4; ++i) {
        const auto p = positions[i];
        Site site;
        site.x = p.x();
        site.y = p.y();
        site.harm = i == Archive ? 2 + map.bounded(2) : i == Camp ? 0 : 1 + map.bounded(2);
        if (i == Depot && escort_ < 0) ++site.harm;
        site.ambush = i != Camp && map.bounded(2) == 0;
        site.relay = i != Archive && (required == 2 || (required == 1 && i != spare));
        sites_.append(site);
    }
    if (sector_ == 1) visitor_ = map.bounded(3);
    meeting_ = 1 + map.bounded(3);
    used_.fill(0, 4);
    lastSite_ = lastRole_ = lastLost_ = -1;
    lastDamage_ = 0;
    stage_ = "field";
    announce();
}

// Each network has one spare relay. A destroyed relay contributes no power.
int EchoExpedition::need() const {
    const int missing = int(
        std::count_if(sites_.cbegin(), sites_.cend(), [](const Site& p) { return p.relay && (!p.used || p.lost); }));
    return std::max(0, missing - 1);
}

void EchoExpedition::announce() {
    QVector<int> open;
    int mask = 0;
    for (int i = 0; i < sites_.size(); ++i) {
        if (sites_[i].used)
            mask |= 1 << i;
        else if (i != Archive || (need() == 0 && total() < 3))
            open.append(i);
    }
    if (open.isEmpty()) {
        target_ = -1;
        strength_ = 0;
        return;
    }
    QRandomGenerator wave(seed_ ^ (0x9e3779b9u * quint32(mask + 1)));
    target_ = sector_ == 1 && !sites_[Archive].used ? Archive : open[wave.bounded(int(open.size()))];
    // Coastal rain makes waves consistently strong. The antenna still works there.
    strength_ = (seed_ % 4 == 2 ? 3 : 2 + wave.bounded(2)) - int(rooms_.contains(Antenna));
}

int EchoExpedition::total() const {
    return saved_ + copies_ +
           int(std::count_if(items_.cbegin(), items_.cend(), [](const Cargo& item) { return item.kind == 0; }));
}

bool EchoExpedition::available(int site, int role) const {
    if (stage_ != "field" || !food_ || sites_[site].used || used_[role]) return false;
    if (site == Archive && (need() || total() >= 3)) return false;
    return items_.size() < 3 || site == Camp || site == Distress || (site == Archive && (role == Technician || assisted(Archivist)));
}

bool EchoExpedition::assisted(int kind) const {
    // 3 marks an acceptance in this sector. The benefit starts at the next crossing.
    return support_[kind] == 1 || support_[kind] == 2;
}

int EchoExpedition::lostSite(int site, int role) const {
    return target_ != site && role != Scout && !assisted(Drone) ? target_ : -1;
}

int EchoExpedition::healthChange(int site, int role) const {
    const auto& p = sites_[site];
    const int wave = target_ == site && role != Scout ? strength_ : 0;
    const auto gear = gear_[turn_];
    const int cover = (role == Guard ? 3 : 0) + (lastSite_ == Distress ? 2 : 0) +
                      (gear == Visor && site == Archive ? 1 : 0) + (gear == Gloves && p.relay && need() ? 2 : 0) +
                      (assisted(Dog) && lastSite_ < 0 ? 2 : 0) + (illuminated_ && site == Archive ? 1 : 0);
    const int harm = p.relay && assisted(Mechanic)
                         ? 0
                         : std::max(0, (p.ambush && role == Scout ? 0 : p.harm) + wave - cover);
    const int heal = site == Camp ? (role == Medic ? 4 : 1) : site == Distress && gear == Medkit ? 2 : 0;
    return std::clamp(hp_ + heal - harm, 0, 8) - hp_;
}

EchoExpedition::Move EchoExpedition::suggested(const Arcade& a) const {
    Move best;
    if (stage_ != "field") return best;
    int rank = -1;
    const auto bot = a.profile(turn_);
    const bool computer = a.bot(turn_);
    const bool needClue = !sites_[Archive].used && total() < 3;
    const bool carryingCrate = std::any_of(items_.cbegin(), items_.cend(), [](const Cargo& item) { return item.kind != 0; });
    const int objective = missionSeat_ >= 0 ? -1 : mission_ == Evacuate ? Distress :
                          mission_ == Cure ? Camp : mission_ == Water && !carryingCrate ? Depot : -1;
    for (int i : {Archive, Distress, Camp, Depot}) {
        const bool relay = need() && sites_[i].relay;
        for (int role : {Guard, Scout, Medic, Technician}) {
            const bool task = i == objective && (i != Camp || role == Medic);
            if (!needClue && !task && (food_ < 2 || (i != Distress && !(i == Camp && hp_ <= 4)))) continue;
            if (!available(i, role)) continue;
            const int delta = healthChange(i, role);
            if (hp_ + delta <= 0) continue;
            const int lost = lostSite(i, role);
            if (lost == Archive || (lost >= 0 && need() && sites_[lost].relay && !relay)) continue;
            // Only people can invite a companion. Don't spend their encounter
            // on a detour, either by visiting it or by letting the wave take it.
            if (computer && !task && !relay && i != Archive && food_ >= 2 &&
                !support_[visitor_] && !sites_[meeting_].used &&
                (i == meeting_ || lost == meeting_ || food_ == 2)) continue;
            // Keep enough food and a free role to reach the next objective.
            if (computer && i != Archive && needClue) {
                const bool refuel = (i == Depot && gear_[turn_] == Pack) || (i == Camp && assisted(Fox));
                const int remaining = food_ - 1 + (refuel ? 2 : 0);
                if (remaining < need() - int(relay) + 1) continue;
                if (need() == int(relay)) {
                    const bool full = items_.size() + int(i == Depot) >= 3 && !assisted(Archivist);
                    bool canRead = false;
                    for (int r : {Guard, Scout, Medic, Technician})
                        if (r != role && !used_[r] && (!full || r == Technician)) canRead = true;
                    if (!canRead) continue;
                }
            }
            int value = i == Archive ? 100 : relay ? 55 : i == Distress ? 18 : 0;
            value += delta * 8 + (i == Distress ? 8 : 0) + (i == Depot && food_ <= 3 ? 10 : 0);
            if (computer) {
                // A safe mission visit matters more than optional salvage. Keep the
                // archive and its power supply reachable before pursuing it.
                if (task) value += 80;
                if (objective >= 0 && !task && (lost == objective || i == objective ||
                    (objective == Camp && role == Medic))) value -= 40;
                const int specialty = bot.style == BotProfile::Cautious ? Medic :
                                      bot.style == BotProfile::Bold ? Guard : Scout;
                if (role == specialty) value += 5;
                // Saving a threatened party matters more when the group
                // needs cover, but never abandon the required relay.
                if (lost == Distress) value -= bot.support * 3;
                if (i == Distress && role == Medic && hp_ <= 4 && !aid_[ClinicTeam])
                    value += bot.support * 2;
                if (role == Technician && i == Archive && !assisted(Archivist)) value += 3*bot.skill;
                if (delta < 0) value += (bot.skill + (bot.style==BotProfile::Cautious ? 4 : 0))*delta;
            }
            if (lost >= 0) value -= 8;
            if (role == Scout && lost < 0 && target_ != i) --value;
            if (value > rank) {
                rank = value;
                best = {i, role};
            }
        }
    }
    return best;
}

void EchoExpedition::advance(const Arcade& a) {
    // People handle departures and the first visit. Rotate the first bot so short outings
    // don't always leave the same player without a turn.
    const int bots = a.capacity - a.humans;
    const int human = a.nextHuman(turn_);
    if (!bots || human > turn_ || stage_ != "field" || lastSite_ < 0) {
        turn_ = human;
        return;
    }
    const int first = (sector_ - 1) % bots;
    const int next = turn_ < a.humans ? first : (turn_ - a.humans + 1) % bots;
    if (turn_ >= a.humans && next == first) {
        turn_ = a.nextHuman(-1);
        return;
    }
    turn_ = a.humans + next;
    if (suggested(a).site < 0) turn_ = a.nextHuman(-1);
}

void EchoExpedition::finish(Arcade& a, bool success) {
    for (int i = 0; i < crew_.size(); ++i) {
        const auto& c = crew_[i];
        a.scores[i] = score(c.clues, c.rescues, c.relays, c.repairs, i == missionSeat_);
    }
    stage_ = "finished";
    a.finished = true;
    a.winner = success ? 0 : -1;
}

bool EchoExpedition::act(Arcade& a, int seat, const QJsonObject& in) {
    if (a.finished || seat < 0 || seat >= a.capacity) return false;
    const auto op = in.value("op").toString();
    if (op == "build" || op == "equip") {
        if (stage_ != "bunker" || seat >= a.humans || in.size() != 3 || in["sector"] != sector_ ||
            !integer(in["kind"], 0, op == "build" ? 2 : 3))
            return false;
        const int kind = in["kind"].toInt();
        if (op == "equip") {
            if (gear_[seat] == kind) return false;
            gear_[seat] = kind;
        } else {
            if (seat != turn_ || rooms_.size() >= 2 || rooms_.size() >= saved_ + supplies_ || rooms_.contains(kind))
                return false;
            if (mission_ == Rebuild && rooms_.isEmpty()) missionSeat_ = seat;
            rooms_.append(kind);
            ++crew_[seat].repairs;
            dock(a);
        }
        return true;
    }
    if (seat != turn_) return false;
    if (op == "solve" && stage_ == "puzzle" && seat < a.humans && in.size() == 2) {
        const auto pattern = broadcast_.isEmpty() ? panel(seed_) : broadcast_, tiles = in["tiles"].toArray();
        if (tiles.size() != 4) return false;
        int balance = 0;
        for (int i = 0; i < 4; ++i) {
            if (!integer(tiles[i], 0, pattern[0] == Balance ? 1 : 3)) return false;
            const int v = tiles[i].toInt();
            if (pattern[0] == Balance) {
                balance += (v ? 1 : -1) * pattern[i + 1].toInt();
            } else if (pattern[0] == Crossing) {
                if (v % 2 != pattern[i + 1].toInt() % 2 || (i && std::abs(v - tiles[i - 1].toInt()) > 1)) return false;
            } else if (v != pattern[i + 1])
                return false;
        }
        if (balance != 0) return false;
        ++crew_[seat].repairs;
        turn_ = a.nextHuman(turn_);
        stage_ = "final";
        return true;
    }
    if (op == "final" && stage_ == "final" && seat < a.humans && in.size() == 2 && integer(in.value("choice"), 0, 2)) {
        result_ = in.value("choice").toInt();
        finish(a, answers_[result_] == corroborated(evidence_[0], evidence_[1], evidence_[2]));
        return true;
    }
    if (op == "home" && stage_ == "field" && in.size() == 1) {
        int food = 1, health = 1;
        for (const auto& item : items_) {
            if (item.kind == 0)
                ++saved_;
            else {
                if (mission_ == Water && !supplies_) missionSeat_ = item.owner;
                supplies_ = std::min(9999, supplies_ + 1);
                if (item.kind == 1)
                    food += 3;
                else
                    health += 3;
            }
        }
        saved_ += copies_;
        copies_ = 0;
        items_.clear();
        food_ = std::min(10, food_ + food);
        hp_ = std::min(8, hp_ + health);
        dock(a);
        return true;
    }
    if (op == "next" && (stage_ == "field" || stage_ == "bunker")) {
        const bool onFoot = stage_ == "field";
        if (sector_ >= 1000000) return false;
        const int choice = onFoot ? 0 : in["route"].toInt(-1);
        if (onFoot) {
            if (in.size() != 1 || food_ <= 1 || total() >= 3) return false;
            --food_;
        } else {
            if (in.size() != 2 || !integer(in.value("route"), 0, 1)) return false;
            if (choice == 0)
                food_ = std::min(10, food_ + 2);
            else
                hp_ = std::min(8, hp_ + 2);
        }
        const int landscape = route(choice);
        visitor_ = contacts(seed_, visitor_, numbers(support_))[choice].toInt();
        const auto& sos = sites_[Distress];
        escort_ = sos.lost ? -1 : int(sos.used);
        if (escort_ > 0) hp_ = std::min(8, hp_ + 1);
        illuminated_ = aid_[PowerGrid] > 0;
        if (aid_[Caravan]) food_ = std::min(10, food_ + 1);
        if (aid_[ClinicTeam]) hp_ = std::min(8, hp_ + 1);
        for (auto& remaining : aid_) if (remaining > 0) --remaining;
        if (rooms_.contains(Garden)) food_ = std::min(10, food_ + 1);
        if (rooms_.contains(Clinic)) hp_ = std::min(8, hp_ + 1);
        ++sector_;
        seed_ = (a.random.generate() & ~3u) | quint32(landscape);
        sector(onFoot);
        advance(a);
        return true;
    }
    if (op == "drop" && stage_ == "field" && in.size() == 2 && integer(in.value("index"), 0, 2)) {
        const int index = in.value("index").toInt();
        if (index >= items_.size()) return false;
        const auto cargo = items_.takeAt(index);
        if (cargo.kind == 0) --crew_[cargo.owner].clues;
        advance(a);
        return true;
    }
    const bool help = in.contains("help");
    if (op != "visit" || stage_ != "field" || in.size() != (help ? 5 : 3) || !integer(in.value("site"), 0, 3) ||
        !integer(in.value("role"), 0, 3))
        return false;
    const int site = in.value("site").toInt(), role = in.value("role").toInt();
    if (!available(site, role)) return false;
    if (help && (seat >= a.humans || in["sector"] != sector_ || site != meeting_ || in["help"] != visitor_ ||
                 support_[visitor_] != 0 || food_ < 2))
        return false;
    lastDamage_ = -healthChange(site, role);
    const int lost = lostSite(site, role);
    const bool powered = sites_[site].relay && need() > 0;
    if (lost >= 0) {
        sites_[lost].used = true;
        sites_[lost].lost = true;
    }
    sites_[site].used = true;
    used_[role] = 1;
    food_ -= help ? 2 : 1;
    hp_ -= lastDamage_;
    lastSite_ = site;
    lastRole_ = role;
    lastLost_ = lost;
    if (hp_) {
        if (help) support_[visitor_] = 3;
        auto& contribution = crew_[seat];
        if (powered) ++contribution.relays;
        // A role deployed at its specialty sustains the next two crossings.
        if (powered && role == Technician) aid_[PowerGrid] = 2;
        if (site == Depot && role == Scout) aid_[Caravan] = 2;
        if (site == Distress && role == Medic) aid_[ClinicTeam] = 2;
        if (missionSeat_ < 0 &&
            ((mission_ == Cure && site == Camp && role == Medic) || (mission_ == Evacuate && site == Distress)))
            missionSeat_ = seat;
        if (site == Archive) {
            ++contribution.clues;
            if (role == Technician || assisted(Archivist))
                ++copies_;
            else
                items_.append(Cargo{0, seat});
        } else if (site == Depot) {
            items_.append(Cargo{seed_ % 4 < 2 ? 1 : 2, seat});
            if (gear_[seat] == Pack) food_ = std::min(10, food_ + 2);
        } else if (site == Camp && assisted(Fox)) {
            food_ = std::min(10, food_ + 2);
        } else if (site == Distress) {
            ++rescued_;
            ++contribution.rescues;
        }
    }
    announce();
    if (!hp_)
        finish(a, false);
    else
        advance(a);
    return true;
}

void EchoExpedition::handover(const Arcade& a) {
    // Shared objectives and final decisions always belong to a person.
    if (turn_ < a.humans && a.bot(turn_)) turn_ = a.nextHuman(turn_);
}

bool EchoExpedition::pending(const Arcade& a) const { return !a.finished && turn_ >= a.humans; }

bool EchoExpedition::tick(Arcade& a) {
    if (!pending(a)) return false;
    const auto move = suggested(a);
    return act(a, turn_, {{"op", "visit"}, {"site", move.site}, {"role", move.role}});
}

QJsonObject EchoExpedition::view(const Arcade& a, int seat) const {
    QJsonArray sites, clues, moves, items;
    for (const auto& item : items_) items.append(item.kind);
    for (int i = 0; i < sites_.size(); ++i) {
        const auto& p = sites_[i];
        QJsonArray delta;
        if (stage_ == "field" && !p.used && food_ && (i != Archive || (!need() && total() < 3)))
            for (int r = 0; r < 4; ++r) delta.append(available(i, r) ? QJsonValue(healthChange(i, r)) : QJsonValue());
        moves.append(delta);
        sites.append(QJsonObject{{"x", p.x}, {"y", p.y}, {"relay", p.relay}, {"used", p.used}, {"lost", p.lost}});
    }
    for (int i = 0; i < total(); ++i) clues.append(evidence_[i]);
    const auto move = suggested(a);
    QJsonObject data{
        {"mission", mission_},
        {"missionSeat", missionSeat_},
        {"escort", escort_},
        {"aid", numbers(aid_)},
        {"lit", illuminated_},
        {"stage", stage_},
        {"seed", double(seed_)},
        {"sector", sector_},
        {"turn", turn_},
        {"routes", stage_ == "bunker" ? QJsonArray{route(0), route(1)} : QJsonArray{}},
        {"role", move.role},
        {"focus", move.site},
        {"need", need()},
        {"rescued", rescued_},
        {"hp", hp_},
        {"food", food_},
        {"saved", saved_},
        {"copies", copies_},
        {"supplies", supplies_},
        {"rooms", numbers(rooms_)},
        {"gear", numbers(gear_)},
        {"encounter", QJsonObject{{"kind", visitor_}, {"site", meeting_}}},
        {"support", numbers(support_)},
        {"items", items},
        {"used", numbers(used_)},
        {"sites", sites},
        {"moves", moves},
        {"target", target_},
        {"strength", strength_},
        {"clues", clues},
        {"choices", stage_ == "final" || result_ >= 0 ? numbers(answers_) : QJsonArray{}},
        {"result", result_},
        {"success", stage_ == "finished" && result_ >= 0 &&
                        answers_[result_] == corroborated(evidence_[0], evidence_[1], evidence_[2])},
        {"last", QJsonObject{{"site", lastSite_}, {"role", lastRole_}, {"damage", lastDamage_}, {"lost", lastLost_}}}};
    if (stage_ == "bunker") data.insert("contacts", contacts(seed_, visitor_, data["support"].toArray()));
    if (stage_ == "puzzle") {
        if (broadcast_.isEmpty()) data.insert("panel", panel(seed_));
        else {
            auto visible = broadcast_;
            QVector<int> helpers;
            for (int i = 0; i < a.humans; ++i) if (i != turn_ && !a.bot(i)) helpers.append(i);
            if (!helpers.isEmpty())
                for (int i = 0; i < 4; ++i)
                    if (helpers[i % helpers.size()] != seat) visible[i+1] = -1;
            data.insert("panel", visible);
        }
    }
    if (stage_ == "finished") {
        QJsonArray results;
        for (const auto& c : crew_) results.append(QJsonArray{c.clues, c.rescues, c.relays, c.repairs});
        data.insert("results", results);
    }
    return data;
}

bool EchoExpedition::valid(const QJsonObject& d, int capacity, const QJsonArray& players, bool radio) {
    if (capacity < 1 || capacity > 4 || !d.value("stage").isString()) return false;
    const auto stage = d.value("stage").toString();
    if (stage != "field" && stage != "bunker" && stage != "puzzle" && stage != "final" && stage != "finished")
        return false;
    auto range = [&](const char* key, int lo, int hi) { return integer(d.value(key), lo, hi); };
    const double seed = d.value("seed").toDouble(-1);
    if (!d.value("seed").isDouble() || seed < 0 || seed > 4294967295.0 || seed != std::floor(seed) ||
        !range("sector", 1, 1000000) || !range("turn", 0, capacity - 1) || !range("role", -1, 3) ||
        !range("hp", 0, 8) || !range("food", 0, 10) || !range("saved", 0, 3) || !range("copies", 0, 3) ||
        !range("supplies", 0, 9999) || !range("target", -1, 3) || !range("need", 0, 2) || !range("focus", -1, 3) ||
        !range("rescued", 0, d["sector"].toInt()) || !range("strength", 0, 3) || !range("result", -1, 2) ||
        !d.value("success").isBool())
        return false;
    auto array = [&](const char* key, int loSize, int hiSize, int lo, int hi) {
        const auto value = d.value(key);
        if (!value.isArray()) return false;
        const auto a = value.toArray();
        if (a.size() < loSize || a.size() > hiSize) return false;
        for (auto v : a)
            if (!integer(v, lo, hi)) return false;
        return true;
    };
    const int answerCount = stage == "final" || d["result"].toInt() >= 0 ? 3 : 0;
    if (!array("aid",3,3,0,2) || !d["lit"].isBool()) return false;
    if (!range("mission", 0, 3) || !range("missionSeat", -1, capacity - 1) || !range("escort", -1, 1) ||
        (d["sector"] == 1 && d["escort"] != 0))
        return false;
    if (stage == "puzzle" && radio) {
        if (!array("panel",5,5,-1,3) || d["panel"].toArray()[0] != Memory) return false;
    } else if (stage == "puzzle" ? d["panel"] != panel(quint32(seed)) : d.contains("panel")) return false;
    if ((stage == "finished") != d.contains("results")) return false;
    if (!array("items", 0, 3, 0, 2) || !array("used", 4, 4, 0, 1) || !array("clues", 0, 3, 0, 11) ||
        !array("choices", answerCount, answerCount, 0, 3) || !array("routes", 0, 2, 0, 3) ||
        !d.value("sites").isArray() || d.value("sites").toArray().size() != 4)
        return false;
    if (!array("rooms", 0, 2, 0, 2) || !array("gear", capacity, capacity, 0, 3) ||
        !array("support", VisitorCount, VisitorCount, 0, 3))
        return false;
    const auto rooms = d["rooms"].toArray(), gear = d["gear"].toArray(), support = d["support"].toArray();
    if (rooms.size() > d["saved"].toInt() + d["supplies"].toInt() || (rooms.size() == 2 && rooms[0] == rooms[1]))
        return false;
    const bool done = d["missionSeat"].toInt() >= 0;
    const int mission = d["mission"].toInt();
    if ((mission == Evacuate && done != (d["rescued"].toInt() > 0)) ||
        (mission == Water && done != (d["supplies"].toInt() > 0)) || (mission == Rebuild && done != !rooms.isEmpty()))
        return false;
    if ((stage == "puzzle" || answerCount) && (d["saved"] != 3 || !done)) return false;
    if (stage == "bunker" && d["saved"] == 3 && done) return false;
    const auto encounter = d["encounter"].toObject();
    if (!integer(encounter["kind"], 0, d["sector"] == 1 ? int(Guide) : int(Mechanic)) ||
        !integer(encounter["site"], 1, 3))
        return false;
    const int visitor = encounter["kind"].toInt(), meeting = encounter["site"].toInt();
    for (int i = 0; i < support.size(); ++i) {
        const int left = support[i].toInt();
        if (!left) continue;
        if ((left == 3) != (i == visitor) || d["sector"].toInt() + left < 4 ||
            std::count(support.cbegin(), support.cend(), support[i]) != 1)
            return false;
    }
    const auto choices = d.value("choices").toArray();
    if (answerCount && (choices[0] == choices[1] || choices[0] == choices[2] || choices[1] == choices[2])) return false;
    const auto routes = d["routes"].toArray();
    if (stage == "bunker") {
        if (routes.size() != 2 || routes[0] == routes[1] || routes.contains(int(quint32(seed) % 4)) ||
            d["contacts"] != contacts(quint32(seed), visitor, support))
            return false;
    } else if (!routes.isEmpty() || d.contains("contacts"))
        return false;
    const auto sites = d["sites"].toArray(), moves = d["moves"].toArray();
    if (moves.size() != 4) return false;
    const auto used = d["used"].toArray();
    const int hp = d["hp"].toInt(), target = d["target"].toInt(), focus = d["focus"].toInt(), role = d["role"].toInt();
    if ((target < 0 ? d["strength"] != 0 : d["strength"].toInt() < (rooms.contains(Antenna) ? 1 : 2)) ||
        (role < 0) != (focus < 0))
        return false;
    const auto last = d.value("last").toObject();
    if (!integer(last.value("site"), -1, 3) || !integer(last.value("role"), -1, 3) ||
        !integer(last.value("damage"), -4, 6) || !integer(last.value("lost"), -1, 3))
        return false;
    int relays = 0, visited = 0;
    for (int i = 0; i < sites.size(); ++i) {
        const auto s = sites[i].toObject();
        if (!integer(s["x"], 0, 12) || !integer(s["y"], 0, 12) || !s["relay"].isBool() || !s["used"].isBool() ||
            !s["lost"].isBool() || (s["lost"].toBool() && !s["used"].toBool()) || (s["used"].toBool() && i == target))
            return false;
        const bool reached = s["used"].toBool() && !s["lost"].toBool();
        if (i == meeting && support[visitor] == 3 && (!reached || (!hp && last["site"] == i))) return false;
        if (reached) ++visited;
        if (i == Distress) {
            const bool rescuedHere = reached && (hp > 0 || last["site"] != Distress);
            const int prior = d["rescued"].toInt() - int(rescuedHere);
            if (prior < 0 || prior >= d["sector"].toInt()) return false;
        }
        if (s["relay"].toBool()) {
            if (i == Archive) return false;
            if (!reached) ++relays;
        }
        if (!moves[i].isArray()) return false;
        const auto delta = moves[i].toArray();
        const bool active = stage == "field" && d["food"] != 0 && !s["used"].toBool() &&
                            (i != Archive || (d["need"] == 0 && d["clues"].toArray().size() < 3));
        if (delta.size() != (active ? 4 : 0) || (!active && i == focus)) return false;
        for (int r = 0; r < delta.size(); ++r) {
            const bool archiveCopy = r == Technician || support[Archivist] == 1 || support[Archivist] == 2;
            const bool full = d["items"].toArray().size() == 3 && (i == Depot || (i == Archive && !archiveCopy));
            if (used[r] == 1 || full) {
                if (!delta[r].isNull() || (i == focus && r == role)) return false;
            } else {
                const int heal = i == Camp                                            ? (r == Medic ? 4 : 1)
                                 : i == Distress && gear[d["turn"].toInt()] == Medkit ? 2
                                                                                      : 0;
                const bool safe = s["relay"].toBool() && (support[Mechanic] == 1 || support[Mechanic] == 2);
                if (!integer(delta[r], safe ? 0 : -std::min(hp, 6), std::min(8 - hp, heal))) return false;
            }
        }
    }
    if (visited != std::count(used.cbegin(), used.cend(), QJsonValue(1)) || d["need"] != std::max(0, relays - 1))
        return false;
    const auto clues = d["clues"].toArray(), inventory = d["items"].toArray();
    if (clues.size() !=
        d["saved"].toInt() + d["copies"].toInt() + std::count(inventory.cbegin(), inventory.cend(), QJsonValue(0)))
        return false;
    for (int i = 0; i < clues.size(); ++i) {
        if (answerCount && !choices.contains(clues[i].toInt() / 3)) return false;
        for (int j = 0; j < i; ++j)
            if (clues[i] == clues[j]) return false;
    }
    const int solution = clues.size() < 3 ? -1 : corroborated(clues[0].toInt(), clues[1].toInt(), clues[2].toInt());
    if (clues.size() == 3 && solution < 0) return false;
    const int result = d["result"].toInt();
    const bool success = d["success"].toBool();
    if (stage != "field" && hp > 0 && (!inventory.isEmpty() || d["copies"] != 0)) return false;
    if (stage == "finished") {
        auto rows = d["results"].toArray();
        if (rows.size() != capacity || players.size() != capacity) return false;
        int found = 0, rescued = 0, repairs = 0, relaysUsed = 0;
        for (int i = 0; i < capacity; ++i) {
            const auto row = rows[i].toArray();
            if (row.size() != 4 || !integer(row[0], 0, 3) || !integer(row[1], 0, d["sector"].toInt()) ||
                !integer(row[2], 0, 2 * d["sector"].toInt()) || !integer(row[3], 0, 3))
                return false;
            if (players[i].toObject()["score"] !=
                score(row[0].toInt(), row[1].toInt(), row[2].toInt(), row[3].toInt(), d["missionSeat"] == i))
                return false;
            found += row[0].toInt();
            rescued += row[1].toInt();
            relaysUsed += row[2].toInt();
            repairs += row[3].toInt();
        }
        if (found != clues.size() || rescued != d["rescued"] || relaysUsed > 2 * d["sector"].toInt() ||
            repairs != rooms.size() + int(result >= 0))
            return false;
        if (!hp) return !answerCount && result == -1 && !success;
        return answerCount && result >= 0 && success == (choices[result].toInt() == solution);
    }
    return result == -1 && !success && hp > 0 && (stage == "final") == (answerCount > 0);
}
