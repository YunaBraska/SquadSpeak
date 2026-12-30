#include "arcade.hpp"
#include <QVarLengthArray>
#include <numbers>
#include <algorithm>
#include <cmath>

namespace {
// A tie leaves the pickup unclaimed, regardless of iteration order.
struct Claim {
    double distance = 1e9;
    int seat = -1;
    void consider(int player, double d) {
        if (d < distance - 1e-6) { distance = d; seat = player; }
        else if (std::abs(d - distance) <= 1e-6) seat = -1;
    }
};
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
constexpr double neonHalfFov = .68;
constexpr int neonProtectionTicks = 20;
constexpr double neonTargetRadius = .35;
constexpr double neonMinAngle = .038;

int insertionRadius(int width) { return width/6; }

double fromBulkhead(QPointF offset,int width) {
    return std::max(std::abs(offset.x()),std::abs(offset.y())) - insertionRadius(width);
}

int neonLives(const Arcade& a) {
    const int reserves = std::clamp(a.duration / 60, 2, 4);
    // A small squad cannot cover the objective and a second route after a loss.
    if (a.mode != "classic") return a.capacity <= 2 * a.teams ? reserves : 2;
    return reserves + 2;
}

int neonGoal(const Arcade& a) {
    if (a.mode == "classic" && a.capacity == 2) return 4 * neonLives(a);
    // In classic play more rival squads also mean more targets for focused fire.
    return a.mode == "classic" ? std::min(64, 6 * a.capacity) : 8 + 4 * ((a.capacity - 1) / a.teams);
}
double precise(double value) {
    return std::round(value * 100) / 100;
}
} // namespace

QPointF Arcade::Trail::nearby(QPointF p) const {
    // Both positions are on the board, apart from a short steering probe.
    // The closest copy is always at most one wrap away.
    if (p.x() > width * .5) p.rx() -= width;
    else if (p.x() < -width * .5) p.rx() += width;
    if (p.y() > height * .5) p.ry() -= height;
    else if (p.y() < -height * .5) p.ry() += height;
    return p;
}
QPointF Arcade::Trail::wrap(QPointF p) const {
    p = Arcade::position(p);
    // A movement or pickup can cross each boundary at most once.
    if (p.x() < 0) p.rx() += width;
    else if (p.x() >= width) p.rx() -= width;
    if (p.y() < 0) p.ry() += height;
    else if (p.y() >= height) p.ry() -= height;
    return p;
}
QPointF Arcade::Trail::spawn(Arcade& a) const {
    // Test the same clearance for every lobby size, including a duel.
    const auto clear = [&](QPointF p) {
        const auto close = [&](QPointF other, int radius) {
            const auto delta = nearby(other - p);
            return QPointF::dotProduct(delta, delta) < radius * radius;
        };
        if (holder < 0 && !token.isNull() && close(token, 55)) return false;
        for (const auto& f : fruit) if (close(f.p, 55)) return false;
        for (const auto& s : snakes) if (close(s.body.first(), 54)) return false;
        return true;
    };
    // Preserve the established draw count in smaller matches so moving a
    // blocked pickup doesn't also move the relay baton and all later spawns.
    const int w = width - 64, h = height - 74;
    int x, y;
    const int attempts = a.capacity <= 4 ? 1 : 8;
    for (int attempt = 0; attempt < attempts; ++attempt) {
        x = a.roll(w);
        y = a.roll(h);
        const QPointF point{32. + x, 37. + y};
        if (clear(point)) return point;
    }
    // Search from the rejected point instead of favouring one corner.
    // Every supported size has >4 grid points per blocker. A blocker covers at most four.
    for (int row = 0; row < h / 55; ++row)
        for (int col = 0; col < w / 55; ++col) {
            const QPointF p{32. + (x + col * 55) % w, 37. + (y + (row + col) * 55) % h};
            if (clear(p)) return p;
        }
    Q_UNREACHABLE();
}

void Arcade::Trail::setup(Arcade& a) {
    arena={};
    width=widthFor(a.capacity);
    height=heightFor(a.capacity);
    snakes.resize(a.capacity);
    for (int i = 0; i < snakes.size(); ++i) {
        auto& snake = snakes[i];
        const int lines = (a.capacity+3)/4;
        const int rank = i/4;
        const int y = a.capacity<=2 ? 65 : (2*rank+1)*height/(2*lines) - 10;
        QPointF p{100. + i%4*(width-28)/4 + a.roll(30), double(y + a.roll(20))};
        if(a.capacity>2 && i%2) p.ry() += height/(5*lines);
        for (int k = 0; k <= 5; ++k) snake.body.append(p - QPointF(k * 14, 0));
    }
    for (int i = 0; i < pickups(a.capacity); ++i) fruit.append({spawn(a), i % 5});
    gold = spawn(a);
    if (a.mode == "baton") token = spawn(a);
    if (a.mode == "territory") marks = QString(width/30 * (height/30), '0');
}

bool Arcade::Trail::shed(int seat) {
    auto& q = snakes[seat];
    if (q.cooldown || q.body.size() < 7) return false;
    const int count = std::min(6, int(q.body.size()) - 4);
    for (int i = 0; i < count; ++i)
        debris.append({q.body[q.body.size() - 1 - i], seat, 90});
    while (debris.size() > 24) debris.removeFirst();
    q.body.resize(q.body.size() - count);
    arena={};
    q.cooldown = 60;
    return true;
}

bool Arcade::Trail::act(Arcade& a, int s, const QJsonObject& in) {
    if (a.mode == "shed" && in.size() == 1 && in.value("op") == "shed") return shed(s);
    auto& p = snakes[s];
    double angle = in.value("angle").toDouble(10);
    if (in.size() != 2 || in.value("op") != "steer" || !std::isfinite(angle) || std::abs(angle) > 7) return false;
    p.aim = angle;
    return true;
}

bool Arcade::Trail::tick(Arcade& a) {
    arena={};
    const bool loops = a.mode == "loops", territory = a.mode == "territory",
               shedding = a.mode == "shed", baton = a.mode == "baton",
               bounty = a.mode == "bounty", sym = a.mode == "symbiosis";
    if (a.clock % 300 == 0) gold = spawn(a);
    for (auto* traceset : {&debris, &traces}) {
        for (auto& t : *traceset) --t.ttl;
        traceset->removeIf([](const Trace& t) { return t.ttl <= 0; });
    }
    for (auto& q : snakes) {
        if (q.cooldown) --q.cooldown;
        if (q.bond && !--q.bond) { q.partner = -1; q.cooldown = 80; }
    }
    if (sym) {
        for (int i = 0; i < snakes.size(); ++i) {
            auto& q = snakes[i];
            if (q.partner >= 0 || q.cooldown) continue;
            for (int j = i + 1; j < snakes.size(); ++j) {
                auto& other = snakes[j];
                if (other.partner >= 0 || other.cooldown || length(nearby(q.body.first() - other.body.first())) > 52) continue;
                q.partner = j; other.partner = i; q.bond = other.bond = 50;
                break;
            }
        }
    }
    if (bounty && a.clock % 8 == 0) {
        const int leader = a.high();
        if (leader >= 0 && a.scores[leader] > 0) {
            traces.append({snakes[leader].body.first(), leader, 75});
            while (traces.size() > 12) traces.removeFirst();
        }
    }
    // Index the same body points used by collision resolution. The 15-pixel
    // cells wrap with the board, so a probe only needs its nine neighbours.
    struct Obstacle { QPointF p; int seat, part, next; };
    const int cols=width/15, rows=height/15;
    QVector<int> cells;
    QVector<Obstacle> obstacles;
    if ((a.humans<snakes.size() || !a.substitutes.isEmpty()) && !loops && !sym) {
        cells.fill(-1,cols*rows);
        for (int seat=0;seat<snakes.size();++seat) {
            const auto& body=snakes[seat].body;
            for (int part=0;part<body.size();++part) {
                const auto p=body[part];
                const int cell=(int(p.y())/15)*cols+int(p.x())/15;
                obstacles.append({p,seat,part,cells[cell]});
                cells[cell]=obstacles.size()-1;
            }
        }
    }
    auto blockedAt = [&](QPointF p,int seat) {
        if (cells.isEmpty()) return false;
        const int x=int(std::floor(p.x()/15)), y=int(std::floor(p.y()/15));
        for (int dy=-1;dy<=1;++dy) for (int dx=-1;dx<=1;++dx) {
            const int cell=((y+dy+rows)%rows)*cols+(x+dx+cols)%cols;
            for (int j=cells[cell];j>=0;j=obstacles[j].next) {
                const auto& o=obstacles[j];
                if (o.seat==seat && o.part<7) continue;
                const auto d=nearby(p-o.p);
                if (QPointF::dotProduct(d,d)<14*14) return true;
            }
        }
        if (shedding) for (const auto& t:debris)
            if (t.owner!=seat && length(nearby(p-t.p))<16) return true;
        return false;
    };
    auto exitsFrom = [&](QPointF p,double heading,int seat) {
        int exits=0;
        for (const double turn : {0.,-.85,.85}) {
            const auto step=unit(heading+turn)*17;
            if (!blockedAt(p+step,seat) && !blockedAt(p+step*2,seat)) ++exits;
        }
        return exits;
    };
    // Predict from the last completed move. A player's turn command is private
    // until the head actually changes direction, even on the host.
    QVector<QPointF> projectedHeads;
    const double pace=11.9*(.43+.58*std::min(1.,a.clock/250.)+.16*a.clock/(a.duration*10));
    if (!cells.isEmpty()) for (const auto& snake:snakes) {
        const auto stride=unit(snake.angle)*pace;
        for (int step=1;step<=4;++step)
            projectedHeads.append(snake.body.first()+stride*step);
    }
    const int territoryColumns=width/30;
    auto territoryCell = [&](QPointF p) {
        return int(p.y())/30*territoryColumns+int(p.x())/30;
    };
    const bool fruitScores=!territory && !baton;
    const bool doublePoints=fruitScores && a.clock%300>=200;
    // Choose a runner for each squad from the same positions, before anyone
    // turns. The others can collect shields and take over as play moves.
    const auto batonPos=holder<0 ? token : snakes[holder].body.first();
    const auto carrierDirection=holder>=0 ? unit(snakes[holder].angle) : QPointF{};
    QVarLengthArray<Claim,4> runners(baton ? a.teams : 0);
    if (baton) for (int i=0;i<snakes.size();++i) if (a.bot(i) && i!=holder) {
        const auto d=nearby(batonPos-snakes[i].body.first());
        runners[a.sides[i]].consider(i,QPointF::dotProduct(d,d));
    }
    // Decide all bot headings before applying joint steering.
    for (int i = 0; i < snakes.size(); ++i) {
        auto& q = snakes[i];
        if (!a.bot(i)) continue;
        const auto bot = a.profile(i);
        const auto head = q.body.first();
        double best = 1e6;
        const bool runner=baton && runners[a.sides[i]].seat==i;
        const bool pursuing=runner && holder>=0 && a.sides[i]!=a.sides[holder] &&
                            a.clock-takenAt>=handoffTicks+bot.patience;
        if (pursuing) {
            // At equal speeds |offset + heading * s| = s. Check the nearest
            // copies across the wrap. Only the last heading is visible, so
            // turning can break the pursuit.
            const auto offset=batonPos-head;
            auto target=nearby(offset);
            double closest=width+height;
            for (int x : {-width,0,width}) for (int y : {-height,0,height}) {
                const auto d=offset+QPointF(x,y);
                const double approach=-2*QPointF::dotProduct(d,carrierDirection);
                if (approach<=0) continue;
                const double travel=QPointF::dotProduct(d,d)/approach;
                if (travel>=closest) continue;
                closest=travel;
                target=d+carrierDirection*(travel*(.88+.06*bot.skill));
            }
            q.aim=direction(target);
        } else for (const auto& f : fruit) {
            QPointF d = nearby(f.p - head);
            const bool preferred = bot.style == BotProfile::Cautious ? f.kind == 3 && !q.shield
                                 : bot.style == BotProfile::Bold && fruitScores ? f.kind == 2 : f.kind == 4 && !q.magnet;
            const auto travel=length(d);
            double score=travel-(preferred ? 42 : fruitScores && f.kind==2 ? 18 : 0);
            const bool chain=fruitScores && q.chain%3==2 && travel<pace*(22+q.last-a.clock);
            // Turning and blocked exits can only worsen a pickup's score.
            if (!chain && !doublePoints && score>=best) continue;
            const double target=direction(d);
            score+=std::abs(delta(target-q.angle))*(25-8*bot.skill);
            // Steer for the next chain bonus or a visible double-value
            // pickup only if it can be reached before the window closes.
            if(chain) score-=bot.style==BotProfile::Bold?36:20;
            if(doublePoints && travel<pace*(300-a.clock%300) && length(nearby(f.p-gold))<95)
                score-=f.kind==2?115:70;
            // Prefer a pickup with a way out. Bold bots accept a tighter exit,
            // while cautious bots give more weight to an open approach.
            if (score>=best) continue;
            if (!q.safe && !q.shield && !cells.isEmpty()) {
                const int exits=exitsFrom(f.p,target,i);
                score+=(3-exits)*(bot.style==BotProfile::Cautious ? 24 : bot.style==BotProfile::Bold ? 11 : 17);
            }
            if (score < best) { best = score; q.aim = target; }
        }
        auto seek = [&](QPointF p, double priority) {
            const auto d = nearby(p - head);
            const double score = length(d) - priority;
            if (score < best) { best = score; q.aim = direction(d); }
        };
        if (runner && !pursuing) seek(batonPos,220);
        if (bounty) for (const auto& t : traces) if (t.owner != i) seek(t.p, 95);
        if (sym && q.partner < 0 && !q.cooldown)
            for (int j = 0; j < snakes.size(); ++j)
                if (j != i && snakes[j].partner < 0 && !snakes[j].cooldown) seek(snakes[j].body.first(), 80);
        if (loops && q.body.size() >= 18 && best < 110) q.aim += 1.15;
        if (shedding && !q.cooldown && q.body.size() >= 11) {
            for (int j = 0; j < snakes.size(); ++j)
                if (j != i && length(nearby(snakes[j].body.first() - head)) < 45) { shed(i); break; }
        }
        if (!q.shield && !cells.isEmpty()) {
            // A pair can close by at most eight strides within the four probes.
            // Filter once per snake, including opponents across a wrap seam.
            const double reach=8*pace+19;
            QVarLengthArray<int,16> nearbyHeads;
            for(int j=0;j<snakes.size();++j) {
                if(j==i) continue;
                const auto offset=nearby(snakes[j].body.first()-head);
                if(QPointF::dotProduct(offset,offset)<=reach*reach) nearbyHeads.append(j);
            }
            const double desired=q.aim;
            const double direct=std::clamp(delta(desired-q.angle),-.85,.85);
            double bestSteer=-1e9, heading=q.angle+direct;
            bool first=true;
            for (const double turn : {direct,0.,-.43,.43,-.85,.85}) {
                if (!first && turn==direct) continue;
                first=false;
                const double candidate=q.angle+turn;
                const auto stride=unit(candidate)*pace;
                QPointF probe=head;
                int clear=0, previousCell=-1, captures=0;
                for (int step=0;step<4;++step) {
                    probe+=stride;
                    bool collision=blockedAt(probe,i);
                    // Other heads become the first body links on the next step.
                    if(!collision) for(int other:nearbyHeads) {
                        const auto offset=nearby(probe-projectedHeads[other*4+step]);
                        if(QPointF::dotProduct(offset,offset)<19*19) {collision=true;break;}
                    }
                    if (collision) break;
                    ++clear;
                    // Reuse the safe-path probes. Count each crossed cell once,
                    // including a move across the seam. Bold bots favour steals.
                    if (territory) {
                        const int cell=territoryCell(wrap(probe));
                        if (cell!=previousCell) {
                            const auto owner=marks.at(cell);
                            if (owner!=QChar('A'+i))
                                captures+=owner!='0' && bot.style==BotProfile::Bold ? 2 : 1;
                            previousCell=cell;
                        }
                    }
                }
                const int exits=clear==4 ? exitsFrom(probe,candidate,i) : 0;
                const double value=clear*100+exits*9+captures*(7+2*bot.skill)-
                    std::abs(delta(candidate-desired))*(bot.style==BotProfile::Bold ? 13 : 8)-
                    std::abs(turn)*2;
                if (value>bestSteer) { bestSteer=value; heading=candidate; }
                // At the closest allowed heading, turning further costs more
                // in aim error than it can save in steering effort. Only a
                // territory capture could beat a clear route with all exits.
                if (turn==direct && !territory && exits==3) break;
            }
            q.aim=heading;
        }
    }
    // Advance every head before resolving shared cells, pickups or collisions.
    for (int i = 0; i < snakes.size(); ++i) {
        auto& q = snakes[i];
        for (auto counter : {&q.safe, &q.shield, &q.magnet}) if (*counter) --*counter;
        double aim = q.aim;
        if (sym && q.partner >= 0) {
            const double other = snakes[q.partner].aim;
            aim = std::atan2(std::sin(aim) + std::sin(other), std::cos(aim) + std::cos(other));
        }
        q.angle += std::clamp(delta(aim - q.angle), -.85, .85);
        q.body[0] = wrap(q.body[0] + unit(q.angle) * pace);
        for (int j = 1; j < q.body.size(); ++j) {
            const auto d = nearby(q.body[j - 1] - q.body[j]);
            if (QPointF::dotProduct(d,d) > 14*14) q.body[j] = wrap(q.body[j - 1] - d * (14 / length(d)));
        }
    }
    if (territory) {
        std::array<Claim,(widthFor(16)/30)*(heightFor(16)/30)> cells;
        for (int i = 0; i < snakes.size(); ++i) {
            const auto head = snakes[i].body.first();
            const int cell=territoryCell(head);
            const int x=cell%territoryColumns, y=cell/territoryColumns;
            const double d = length(head - QPointF(x * 30 + 15, y * 30 + 15));
            cells[cell].consider(i,d);
        }
        for (int cell = 0; cell < marks.size(); ++cell)
            if (cells[cell].distance < 1e9) marks[cell] = cells[cell].seat < 0 ? QChar('0') : QChar('A' + cells[cell].seat);
    }
    if (baton) {
        // Credit a completed second before resolving a simultaneous handoff.
        const int held = a.clock - takenAt;
        if (holder >= 0 && held % 10 == 0) ++a.scores[holder];
        const auto target = holder < 0 ? token : snakes[holder].body.first();
        const int previous = holder;
        Claim claim{holder < 0 ? 22. : 24.};
        if (holder < 0 || held >= handoffTicks) for (int i = 0; i < snakes.size(); ++i) {
            if (i == holder) continue;
            const double d = length(nearby(snakes[i].body.first() - target));
            claim.consider(i,d);
        }
        if (claim.seat >= 0) {
            if (previous >= 0 && a.sides[previous] == a.sides[claim.seat]) a.scores[previous] += 3;
            holder = claim.seat;
            takenAt = a.clock;
        }
    }
    // A fruit goes to the nearest head, independent of seat order.
    for (auto& f : fruit) {
        constexpr double pickupRadius=22;
        Claim claim{pickupRadius}, magnet{120};
        for (int i = 0; i < snakes.size(); ++i) {
            if (snakes[i].magnet) magnet.consider(i, length(nearby(snakes[i].body.first() - f.p)));
        }
        if (magnet.seat >= 0) f.p = wrap(f.p + nearby(snakes[magnet.seat].body.first() - f.p) * .42);
        for (int i = 0; i < snakes.size(); ++i) {
            const auto d=nearby(snakes[i].body.first()-f.p);
            if (QPointF::dotProduct(d,d)<=pickupRadius*pickupRadius)
                claim.consider(i,length(d));
        }
        if (claim.seat < 0) continue;
        auto& q = snakes[claim.seat];
        if (f.kind == 3) q.shield = 80;
        if (f.kind == 4) q.magnet = 60;
        q.chain = a.clock - q.last <= 21 ? q.chain + 1 : 1;
        q.last = a.clock;
        if (fruitScores) {
            int gain = (f.kind == 2 ? 5 : f.kind == 1 ? 2 : 1) + (q.chain % 3 == 0 ? 2 : 0);
            if (doublePoints && length(nearby(f.p - gold)) < 95) gain *= 2;
            a.scores[claim.seat] += gain;
            if (sym && q.partner >= 0) a.scores[q.partner] += gain;
        }
        q.body.append(q.body.last());
        q.longest = std::max(q.longest, int(q.body.size()) - 1);
        f.p = spawn(a);
        f.kind = std::min(4, a.roll(10) / 2);
    }
    if (bounty) for (auto& t : traces) {
        if (!t.ttl) continue;
        Claim claim{19};
        for (int i = 0; i < snakes.size(); ++i) {
            if (t.owner == i) continue;
            const double d = length(nearby(snakes[i].body.first() - t.p));
            claim.consider(i,d);
        }
        if (claim.seat >= 0) { a.scores[claim.seat] += 3; t.ttl = 0; }
    }
    if (loops) {
        QVector<int> ends(snakes.size(), -1), caught(snakes.size(), 0);
        for (int i = 0; i < snakes.size(); ++i) {
            const auto& body = snakes[i].body;
            for (int j = 12; j < body.size(); ++j)
                if (length(nearby(body.first() - body[j])) <= 18) { ends[i] = j; break; }
        }
        for (auto& f : fruit) {
            Claim claim;
            for (int i = 0; i < snakes.size(); ++i) {
                if (ends[i] < 0) continue;
                const auto& body = snakes[i].body;
                const auto head = body.first(), p = nearby(f.p - head);
                bool inside = false;
                for (int k = 0, prev = ends[i]; k <= ends[i]; prev = k++) {
                    const auto u = nearby(body[k] - head), v = nearby(body[prev] - head);
                    if ((u.y() > p.y()) != (v.y() > p.y()) &&
                        p.x() < (v.x() - u.x()) * (p.y() - u.y()) / (v.y() - u.y()) + u.x()) inside = !inside;
                }
                if (inside) claim.consider(i,length(p));
            }
            if (claim.seat >= 0) {
                ++caught[claim.seat];
                a.scores[claim.seat] += f.kind == 2 ? 5 : f.kind == 1 ? 2 : 1;
                f.p = spawn(a);
            }
        }
        for (int i = 0; i < snakes.size(); ++i) if (ends[i] >= 0) {
            snakes[i].body.resize(ends[i]);
            if (caught[i]) { snakes[i].safe = 8; snakes[i].chain = 0; }
        }
    }
    bool hitSeat[16]{};
    for (int i = 0; i < snakes.size(); ++i) {
        auto& q = snakes[i];
        if (q.safe) continue;
        auto& hit = hitSeat[i];
        for (int other = 0; !hit && other < snakes.size(); ++other) {
            if (sym && q.partner == other) continue;
            const auto& body = snakes[other].body;
            for (int k = other == i ? (loops ? 12 : 7) : 1; k < body.size(); ++k)
                if (const auto d = nearby(q.body.first() - body[k]); QPointF::dotProduct(d,d) < 14*14) {
                    hit = true;
                    q.collisionSource = other + 1;
                    break;
                }
        }
        if (!hit && shedding) for (const auto& t : debris)
            if (t.owner != i && length(nearby(q.body.first() - t.p)) < 16) {
                hit = true;
                q.collisionSource = 17 + t.owner;
                break;
            }
    }
    // Shorten bodies only after testing every collision against the same positions.
    for (int i = 0; i < snakes.size(); ++i) if (hitSeat[i]) {
        auto& q = snakes[i];
        ++q.collisions; q.safe = 16;
        if (q.shield) q.shield = 0;
        else {
            // Short tails keep the existing penalty. Beyond the starting length
            // an unshielded hit sheds half the excess, opening the lane again.
            const auto links = int(q.body.size());
            const int retained = std::min(links * 3 / 4, 6 + (links - 6) / 2);
            q.body.resize(std::max(4, retained));
            q.chain = 0;
        }
    }
    // The projected bonus area may have emptied before it becomes visible.
    // Keep an occupied area in place. Otherwise centre it on the nearest
    // remaining pickup once, after this tick's collections have resolved.
    if (fruitScores && a.clock % 300 == 200) {
        double closest = width + height;
        QPointF target;
        for (const auto& f : fruit) {
            // A magnet can leave a fractional position, but both clients
            // receive whole coordinates. Check the visible marker too.
            const QPointF shown(int(f.p.x()), int(f.p.y()));
            const double d = std::max(length(nearby(f.p - gold)), length(nearby(shown - gold)));
            if (d < closest) {
                closest = d;
                target = shown;
            }
        }
        if (closest >= 95) gold = target;
    }
    if (bounty) traces.removeIf([](const Trace& t) { return t.ttl <= 0; });
    if (territory) {
        a.scores.fill(0, a.capacity);
        for (QChar ch : marks) if (ch >= 'A' && ch <= 'P') ++a.scores[ch.unicode() - 'A'];
    }
    if (a.clock >= a.duration * 10) {
        a.finished = true;
        if (baton && a.teams < a.capacity) {
            QVector<int> totals(a.teams);
            for (int i = 0; i < a.capacity; ++i) totals[a.sides[i]] += a.scores[i];
            const int best = *std::max_element(totals.cbegin(),totals.cend());
            a.winner = totals.count(best) == 1 ? a.sides.indexOf(totals.indexOf(best)) : -1;
        } else a.winner = a.high();
    }
    return true;
}
QJsonObject Arcade::Trail::view(const Arcade& a, int) const {
    if (!arena.isEmpty()) return arena;
    QJsonArray rows, items, stats;
    for (const auto& s : snakes) {
        // Each displayed link spans at most 14 pixels per sampled segment.
        // Store toroidal offsets as two printable characters. Each row stands alone.
        const int stride = (int(s.body.size()) + 149) / 150;
        const int bias = 48 + 14 * stride;
        auto previous = s.body.first();
        const int head = int(previous.x()) + width * int(previous.y());
        QString path;
        path.reserve(2*((s.body.size()-1)/stride));
        for (int j = stride; j < s.body.size(); j += stride) {
            const auto next = s.body[j];
            path += QChar(bias + int(std::remainder(int(next.x()) - int(previous.x()), width)));
            path += QChar(bias + int(std::remainder(int(next.y()) - int(previous.y()), height)));
            previous = next;
        }
        rows.append(QJsonArray{head, path});
        // Timers stay on the host. A ring or opacity change only needs its active flag.
        stats.append(QJsonArray{s.body.size() - 1, s.longest, s.collisions,
                                int(s.shield > 0), int(s.magnet > 0), int(s.safe > 0), s.collisionSource});
    }
    for (auto f : fruit) items.append(QJsonArray{int(f.p.x()), int(f.p.y()), f.kind});
    QJsonObject result{{"w",width},{"h",height},{"snakes", rows}, {"stats", stats}, {"fruit", items},
            {"gold", a.clock % 300 >= 200 ? QJsonArray{int(gold.x()), int(gold.y())} : QJsonArray{}},
            {"seconds", a.duration - a.clock / 10}};
    if (a.mode == "territory") {
        // The shared delta format can then replace only rows touched by a snake.
        QJsonArray grid;
        for (int row = 0; row < height/30; ++row) grid.append(marks.mid(row * (width/30),width/30));
        result.insert("marks",grid);
    }
    if (a.mode == "shed" || a.mode == "bounty") {
        QJsonArray points;
        for (const auto& t : a.mode == "shed" ? debris : traces)
            points.append(QJsonArray{int(t.p.x()),int(t.p.y()),t.owner,std::min(t.ttl,22)});
        result.insert(a.mode == "shed" ? "debris" : "traces", points);
    }
    if (a.mode == "baton") {
        result.insert("token", QJsonArray{int(token.x()),int(token.y()),holder});
        // Five half-second steps. A new or returning client sees the same lock.
        const int remaining = holder < 0 ? 0 : std::max(0, handoffTicks - (a.clock - takenAt));
        result.insert("grip", (remaining + 4) / 5);
    }
    if (a.mode == "shed" || a.mode == "symbiosis") {
        QJsonArray abilities;
        for (const auto& q : snakes)
            abilities.append(QJsonArray{(q.cooldown + 9) / 10,q.partner,(q.bond + 9) / 10});
        result.insert("abilities", abilities);
    }
    arena=result;
    return result;
}

void Arcade::Neon::setup(Arcade& a) {
    const int n = 25 + 2 * (a.capacity / 2), mid = n / 2;
    theme = a.roll(4);
    objective = {mid + .5, mid + .5};
    for (int y = 0; y < n; ++y) {
        QString row(n, '.');
        for (int x = 0; x < n; ++x)
            if (!x || !y || x == n - 1 || y == n - 1) row[x] = '1';
        map.append(row);
    }
    if (a.game == "evac") {
        deploySquad(a);
        return;
    }
    // The upper wings and lower concourse form nine rooms. Mark the two
    // gallery thresholds with a distinct wall material. All clients navigate
    // the same open cells, including stairs, using the existing map.
    const int wing = (n / 3) & ~1;
    const auto pair = [&](int x, int y, QChar tile) {
        map[y][x] = map[n-1-y][n-1-x] = tile;
    };
    for (int i = 1; i < n-1; ++i) {
        pair(wing,i,'3');
        pair(i,wing,'4');
    }
    const auto passage = [&](int low, int high, bool stairs) {
        const int width = 2 + a.roll(2);
        const int start = low + 1 + a.roll(high - low - width - 1);
        for (int j = start; j < start + width; ++j) {
            if (stairs) pair(j,wing,'.');
            else pair(wing,j,'.');
        }
    };
    for (const int low : {1,n-wing}) {
        passage(low,low+wing-1,true);
        passage(low,low+wing-1,false);
    }
    for (int offset = -1; offset <= 1; ++offset) {
        pair(mid+offset,wing,'.');
        pair(wing,mid+offset,'.');
    }
    // Step the diagonal wings into the partition. Opposite teams see the
    // same contour, while the other two wings keep their square junctions.
    pair(wing-1,wing-1,'3');
    // Freestanding banks leave a one-cell aisle along every room edge.
    // The middle cross carries the escort and the two long flanking routes.
    for (int y = 2; y < mid; y += 2) {
        if (std::abs(y-wing) < 2) continue;
        for (int left : {0,wing,n-1-wing}) {
            const int right = left==0 ? wing : left==wing ? n-1-wing : n-1;
            const int length = 2 + a.roll(3);
            int x = left + 2 + a.roll(right-left-3-length);
            if (left==wing) {
                if (y==mid-1) x=mid-3;
                else if (x<=mid && x+length>mid) x=mid+1;
            }
            const auto tile=QChar('1'+a.roll(3));
            for (int j=x; j<x+length && j<right-1 && j!=mid; ++j)
                pair(j,y,tile);
            // Short returns turn alternating banks into L-shaped cover. Stay
            // clear of the gallery landings and the central escort lane.
            if (y % 4 == 2 && y+2 < wing && y+2 < mid && x != mid)
                pair(x,y+1,tile);
        }
    }
    // Clear both landings. A ramp must never end against a bank of cover.
    for (int x=1; x<n-1; ++x) {
        if (map[wing][x]!='.') continue;
        pair(x,wing-2,'.');
        pair(x,wing+2,'.');
    }
    // Keep the central pickup accessible, but break the direct firing
    // line between the two duel pads. The two flanks stay connected.
    const bool missionDuel = a.capacity == 2 && a.mode != "classic";
    if (missionDuel) {
        // Leave the escort lane clear. Both pads have the same two-step
        // approach to it and a wall across the opening line of fire.
        map[mid-1][mid-7] = map[mid+1][mid+7] = '2';
        map[mid-1][3] = map[mid+1][n-4] = '.';
    } else if (a.capacity == 2) {
        map[mid][mid-3] = map[mid][mid+3] = '2';
    }
    // Spawn pads and their approaches are part of the symmetric arena.
    spawns.resize(a.capacity);
    for (int i = 0; i < a.capacity; ++i) {
        QPointF p;
        if (a.capacity % 2 == 0 && i >= a.capacity / 2) {
            const auto opposite = spawns[i - a.capacity / 2];
            p = QPointF(n - opposite.x(), n - opposite.y());
        } else {
            const auto angle = 2 * std::numbers::pi * i / a.capacity;
            p = QPointF(n * .5, n * .5) + unit(angle) * (mid - 3);
            p = QPointF(std::clamp(int(p.x()) | 1, 1, n - 2) + .5,
                        std::clamp(int(p.y()) | 1, 1, n - 2) + .5);
            if (missionDuel) p.ry() += 2;
        }
        spawns[i] = p;
        map[int(p.y())][int(p.x())] = '.';
        map[n - 1 - int(p.y())][n - 1 - int(p.x())] = '.';
    }
    // Spawn each squad on one contiguous arc, including custom lobby teams.
    // Equal teams have opposite approaches instead of starting between enemies.
    const int rotation = a.roll(a.capacity);
    for (int i = 0; i < a.capacity; ++i) {
        int pad = 0;
        for (int j = 0; j < a.capacity; ++j)
            if (a.sides[j] < a.sides[i] || (a.sides[j] == a.sides[i] && j < i)) ++pad;
        const auto p = spawns[(pad + rotation) % a.capacity];
        Pilot pilot;
        pilot.lives = neonLives(a);
        if (a.mode == "classic" && a.capacity > 2) pilot.invul = neonProtectionTicks;
        pilot.p = p;
        pilot.angle = spawnAngle(p);
        pilots.append(pilot);
    }
    radar.fill(QVector<Sighting>(a.capacity), a.teams);
    QSet<int> occupied{mid+n*mid};
    gems.append({{mid+.5,mid+.5},0});
    for (const auto& p : spawns) {
        occupied.insert(int(p.x())+n*int(p.y()));
        // Neither player gets a free damage boost on the way out of cover.
        if (missionDuel) occupied.insert(int(p.x()) + n*mid);
    }
    // Put an energy cell along each accessible approach before scattering the
    // remaining pickups. Near each pad, prefer a visible cell three steps away.
    for (const auto& p : spawns) {
        const int start=int(p.x())+n*int(p.y());
        QVector<int> queue{start}, distance(n*n,-1);
        distance[start]=0;
        int best=-1, score=-1000;
        const auto heading=unit(spawnAngle(p));
        for (int j=0;j<queue.size();++j) {
            const int cell=queue[j], steps=distance[cell];
            if (steps>0 && !occupied.contains(cell)) {
                const QPointF target(cell%n+.5,cell/n+.5);
                const int value=(clear(p,target)?100:0)-12*std::abs(steps-3)+
                                qRound(2*QPointF::dotProduct(target-p,heading));
                if (value>score) {best=cell;score=value;}
            }
            if (steps==5) continue;
            for (int offset:{-n,1,n,-1}) {
                const int next=cell+offset;
                if (distance[next]>=0 || map[next/n][next%n]!='.') continue;
                distance[next]=steps+1;
                queue.append(next);
            }
        }
        if (best>=0) {
            occupied.insert(best);
            gems.append({{best%n+.5,best/n+.5},0});
        }
    }
    if (a.capacity == 2 && !missionDuel) {
        // Equal access to supplies from either start. Keep repairs on the
        // flanks and the damage boost away from the protected spawn pads.
        QVector<int> cells;
        for (int y=1;y<mid;++y) for (int x=1;x<n-1;++x) {
            const int cell=x+n*y;
            if (map[y][x]=='.' && map[n-1-y][n-1-x]=='.' &&
                !occupied.contains(cell) && !occupied.contains(n*n-1-cell))
                cells.append(cell);
        }
        Arcade::shuffle(cells,a.random);
        for (int kind : {2,1,1,0}) {
            const auto candidate=std::find_if(cells.begin(),cells.end(),[&](int cell) {
                const QPointF pos(cell%n+.5,cell/n+.5);
                if (kind==1 && std::abs(cell/n-mid)<3) return false;
                if (kind==2 && (std::abs(cell/n-mid)<5 || length(pos-spawns[0])<6 || length(pos-spawns[1])<6)) return false;
                return std::none_of(gems.cbegin(),gems.cend(),[&](const Gem& g){return length(g.p-pos)<3;});
            });
            if (candidate==cells.end()) continue;
            const int x=*candidate%n, y=*candidate/n;
            gems.append({{x+.5,y+.5},kind});
            gems.append({{n-x-.5,n-y-.5},kind});
        }
        return;
    }
    int reserved=gems.size()-1;
    for (int i = 1; i < 10 + a.capacity; ++i) {
        if (i%2==0 && reserved>0) {--reserved;continue;}
        int x, y;
        do {
            x = 1 + a.roll(mid) * 2;
            y = 1 + a.roll(mid) * 2;
        } while (map[y][x]!='.' || occupied.contains(x + n * y));
        occupied.insert(x + n * y);
        gems.append({{x + .5, y + .5}, i % 2 == 0 ? 0 : i % 4 == 1 ? 1 : 2});
    }
}

double Arcade::Neon::spawnAngle(QPointF p) const {
    const auto middle = QPointF(map.size()*.5,map.size()*.5) - p;
    const auto aim = direction(middle);
    // Leave space around the reticle, including the angle rounded for clients.
    if (clear(p,p+unit(aim)*4) && clear(p,p+unit(aim-.10)*4) &&
        clear(p,p+unit(aim+.10)*4)) return aim;
    // Aim into the room when a bulkhead blocks the central landmark.
    const double horizontal=middle.x()<0 ? std::numbers::pi : 0.;
    const double vertical=middle.y()<0 ? -std::numbers::pi/2 : std::numbers::pi/2;
    const bool tall=std::abs(middle.y())>std::abs(middle.x());
    for (const auto heading : {tall ? vertical : horizontal, tall ? horizontal : vertical,
                               horizontal-std::numbers::pi, vertical+std::numbers::pi})
        if (clear(p,p+unit(heading)*3.1)) return heading;
    return aim;
}

bool Arcade::Neon::clear(QPointF from, QPointF to) const {
    // Cross each cell boundary exactly once, in the same order as the camera.
    // Sampling at fixed intervals skipped short crossings at corners.
    const int n = map.size();
    if (to.x() < 1 || to.y() < 1 || to.x() >= n - 1 || to.y() >= n - 1) return false;
    int x = int(from.x()), y = int(from.y());
    const int endX = int(to.x()), endY = int(to.y());
    const int sx = to.x() > from.x() ? 1 : -1, sy = to.y() > from.y() ? 1 : -1;
    const double dx = std::abs(to.x() - from.x()), dy = std::abs(to.y() - from.y());
    double nextX = (sx > 0 ? x + 1 - from.x() : from.x() - x) * dy;
    double nextY = (sy > 0 ? y + 1 - from.y() : from.y() - y) * dx;
    while (x != endX || y != endY) {
        // At a shared corner the ray touches both neighbours. Never favour
        // the pilot who approaches from the open side of the same wall.
        if (x != endX && y != endY && std::abs(nextX - nextY) < 1e-10 &&
            (map[y][x + sx] != '.' || map[y + sy][x] != '.')) return false;
        if (y == endY || (x != endX && nextX <= nextY)) {
            x += sx;
            nextX += dy;
        } else {
            y += sy;
            nextY += dx;
        }
        if (map[y][x] != '.') return false;
    }
    return true;
}

int Arcade::Neon::repairTarget(const Arcade& a, int s) const {
    const auto& me = pilots[s];
    if (a.finished || !me.lives || !me.hp || me.heal) return -1;
    int who = s;
    for (int j = 0; j < pilots.size(); ++j) {
        const auto& ally = pilots[j];
        if (a.sides[j] == a.sides[s] && ally.lives && ally.hp < pilots[who].hp &&
            length(me.p - ally.p) < 4 && clear(me.p, ally.p)) who = j;
    }
    return pilots[who].hp < 3 ? who : -1;
}

QVector<int> Arcade::Neon::abilityTargets(const Arcade& a, int seat) const {
    QVector<int> targets;
    const auto& me=pilots[seat];
    if (a.game!="evac" || a.finished || !me.lives || !me.hp || me.ability) return targets;
    const auto role=a.roles.value(seat);
    if (role=="medic") {
        for (int i=0;i<pilots.size();++i)
            if (i!=seat && !pilots[i].hp && length(pilots[i].p-me.p)<=6 && clear(me.p,pilots[i].p)) {
                targets.append(i); break;
            }
    } else if (role=="hacker") {
        int chosen=-1; double distance=8;
        for (int i=0;i<stations.size();++i) {
            const auto& st=stations[i];
            if (a.bot(seat) && &st==keyStation()) continue;
            const double d=length(st.p-me.p);
            if (st.armour<=0 || st.hacked || d>=distance || !clear(me.p,st.p)) continue;
            chosen=i; distance=d;
        }
        if (chosen>=0) targets.append(chosen);
    } else if (role=="scout" || role=="guard") targets.append(-1);
    else if (role=="saboteur") {
        for (int i=0;i<stations.size();++i) {
            const auto& st=stations[i];
            if (a.bot(seat) && &st==keyStation()) continue;
            if (st.armour>0 && !st.hacked && !st.disabled && length(st.p-me.p)<6) targets.append(i);
        }
    } else if (role=="supplier") {
        for (int i=0;i<pilots.size();++i) {
            const auto& ally=pilots[i];
            if (ally.hp && (ally.energy<8 || ally.heal) && length(ally.p-me.p)<4 && clear(me.p,ally.p)) targets.append(i);
        }
    }
    return targets;
}

bool Arcade::Neon::act(Arcade& a, int s, const QJsonObject& in) {
    teamViews.clear();
    auto& me = pilots[s];
    if (!me.lives || !me.hp || a.finished) return false;
    const auto op = in.value("op").toString();
    if (op == "walk") {
        const double angle = in.value("angle").toDouble(10), x = in.value("x").toDouble(5),
                     y = in.value("y").toDouble(5);
        if (std::abs(x) > 1 || std::abs(y) > 1 || std::abs(angle) > 7) return false;
        me.angle = angle;
        me.move = QPointF(x, y);
        // A stopped scout can toggle stealth without taking another step.
        if (sites) me.quiet=me.move.isNull() ? in["quiet"].toBool() : length(me.move)<=.5;
        me.moveUntil = a.clock + 4;
        return true;
    }
    if (op == "ability" && in.size()==1) {
        const auto targets=abilityTargets(a,s);
        if (targets.isEmpty()) return false;
        const auto role=a.roles.value(s);
        if (role=="medic") {
            auto& ally=pilots[targets.first()];
            ally.hp=2; ally.invul=neonProtectionTicks; ++me.saves; a.scores[s]+=3;
        } else if (role=="hacker") {
            auto& st=stations[targets.first()];
            st.disabled=0; st.hacked=100; st.charge=0; st.target=-1; st.operatorSeat=s;
        } else if (role=="scout") reveal=100;
        else if (role=="guard") barriers.append({me.p,100});
        else if (role=="saboteur") for (const int target:targets) {
            auto& st=stations[target];
            st.disabled=80; st.charge=0; st.target=-1;
        } else if (role=="supplier") for (const int target:targets) {
            pilots[target].energy=8; pilots[target].heal=0;
        }
        me.ability=150;
        return true;
    }
    if (op == "repair") {
        const int who = repairTarget(a, s);
        if (who < 0) return false;
        auto& patient = pilots[who];
        if (!patient.hp) {
            patient.invul = neonProtectionTicks;
            patient.hp = 1;
            a.scores[s] += 3;
        }
        ++patient.hp;
        me.heal = 80;
        if (who != s) ++me.saves;
        return true;
    }
    if (op != "pulse" || me.reload || !me.energy) return false;
    double angle = in.value("angle").toDouble(10);
    if (std::abs(angle) > 7) return false;
    // Committing a shot ends spawn protection even if the ray misses.
    me.invul = 0;
    me.angle = angle;
    --me.energy;
    ++me.shots;
    me.reload = 5;
    int victim = -1;
    const auto beam = unit(angle);
    double distance = shotRange;
    if (!stations.isEmpty()) {
        // The tick decrements counters before sentries observe the shot.
        me.exposed = 26;
        me.quiet = false;
        Station* target = nullptr;
        for (auto& station : stations) {
            const auto diff = station.p - me.p;
            const double range = length(diff);
            if (station.armour <= 0 || station.hacked || range >= distance ||
                (range > .45 && std::abs(delta(direction(diff)-angle)) > std::max(.045, std::atan2(.44, range))) ||
                !clear(me.p, station.p)) continue;
            target = &station;
            distance = range;
        }
        // A stray supporting shot must not finish the squad's breach.
        if (target && !(a.bot(s) && target==keyStation())) {
            --target->armour;
            target->operatorSeat=s;
            // A glancing hit must not permanently stun a charging sentry.
            if (!target->armour) {
                target->charge = 0;
                target->target = -1;
            }
            deployed = true;
            ++me.hits;
            ++a.scores[s];
        }
        return true;
    }
    for (int j = 0; j < a.capacity; ++j) {
        auto& v = pilots[j];
        const auto diff = v.p - me.p;
        if (!v.lives || v.invul || a.sides[j] == a.sides[s]) continue;
        const double range = length(diff);
        if (range >= distance) continue;
        const double halfAngle = std::max(neonMinAngle, std::atan2(neonTargetRadius, range));
        // Subtracting headings near pi can round an exact edge hit just outside.
        if (std::abs(delta(direction(diff) - me.angle)) > halfAngle + 1e-12) continue;
        // Keep the aim tolerance, but it must not bend a pulse through cover.
        if (!clear(me.p, v.p) || !clear(me.p, me.p + beam * QPointF::dotProduct(diff, beam))) continue;
        victim = j;
        distance = range;
    }
    if (victim < 0) return true;
    auto& v = pilots[victim];
    v.hp = std::max(0, v.hp - (me.boost ? 2 : 1));
    v.flash = 4;
    // Keep only a coarse bearing, before the victim can respawn elsewhere.
    v.incoming = (qRound(direction(me.p - v.p) * 4 / std::numbers::pi) + 8) % 8;
    ++me.hits;
    if (a.mode == "classic") ++a.scores[s];
    if (a.mode == "core" && holder == victim) {
        holder = -1;
        objective = v.p;
        progress = -12;
    }
    if (!v.hp) {
        --v.lives;
        // A new life starts with fresh input, including a later squad revival.
        resetControls |= 1u << victim;
        v.move = {};
        v.moveUntil = 0;
        v.reload = 0;
        v.aimTarget = -1;
        v.reaction = 0;
        // A past sighting must never outlive the pilot it belonged to.
        for (auto& row : radar) row[victim] = {};
        if (a.mode == "classic") ++a.scores[s];
        if (v.lives) {
            v.hp = 3;
            v.energy = 8;
            v.invul = neonProtectionTicks;
            v.boost = 0;
            // Avoid the last firefight and open firing lanes. A teammate
            // only blocks the pad itself, not the safe ground around it.
            int pad = victim;
            double best = -1;
            for (int k = 0; k < spawns.size(); ++k) {
                const int candidate = (victim + k) % spawns.size();
                const auto pos = spawns[candidate];
                double safety = 3. + length(pos - v.p);
                for (int j = 0; j < pilots.size() && safety > best; ++j) {
                    if (j == victim || !pilots[j].lives) continue;
                    const double d = length(pos - pilots[j].p);
                    if (a.sides[j] == a.sides[victim]) {
                        if (d < 1.5) safety = std::min(safety, d);
                        continue;
                    }
                    safety = std::min(safety, d);
                    if (d < shotRange && d < 2 * safety && clear(pos, pilots[j].p))
                        safety = d * .5;
                }
                if (safety > best) { best = safety; pad = candidate; }
            }
            v.p = spawns[pad];
            v.angle = spawnAngle(v.p);
        } else
            radar[a.sides[s]][victim] = {v.p, a.clock, true};
    }
    return true;
}

bool Arcade::Neon::tick(Arcade& a) {
    teamViews.clear();
    for (auto& g : gems)
        if (g.wait) --g.wait;
    // Expire last tick's timers before any bot can create a new shield or hit.
    for (auto& p : pilots) {
        if (p.flash) --p.flash;
        if (!p.lives) continue;
        for (auto counter : {&p.reload, &p.invul, &p.heal, &p.boost, &p.exposed, &p.ability})
            if (*counter) --*counter;
    }
    // Support follows the first human out of insertion. A reconnecting
    // squad with only substitutes left must still be able to advance.
    bool quiet=false;
    if (sites) {
        bool waiting=false;
        for (int i=0;i<pilots.size();++i) {
            if (a.bot(i) || !pilots[i].hp) continue;
            waiting=true;
            quiet |= pilots[i].quiet;
            if (!deployed && fromBulkhead(pilots[i].p-gems.front().p,map.size())>=-1.) deployed=true;
        }
        deployed |= !waiting;
    }
    QSet<int> alive;
    QVector<int> points(a.teams);
    for (int i = 0; i < a.capacity; ++i) {
        auto& p = pilots[i];
        if (!p.lives || !p.hp) continue;
        if (a.bot(i) && !stations.isEmpty()) {
            if (!deployed) continue;
            supportSquad(a, i, quiet);
        }
        else if (a.bot(i)) {
            const auto bot = a.profile(i);
            // A ready squadmate can help even at full health. Let the usual
            // repair order resolve range, walls, cooldown and the weakest ally.
            if (!p.heal) {
                bool repair=p.hp==1 || (p.hp==2 && bot.style!=BotProfile::Bold);
                const int threshold=bot.support>=2 || bot.style==BotProfile::Cautious ? 2 : 1;
                for(int j=0;j<a.capacity && !repair;++j) {
                    const auto& ally=pilots[j];
                    if(j!=i && a.sides[j]==a.sides[i] && ally.lives && ally.hp<=threshold &&
                       ally.hp<p.hp && length(ally.p-p.p)<4) repair=true;
                }
                if(repair) act(a,i,{{"op","repair"}});
            }
            double nearest = 1e6;
            QPointF goal;
            bool visible = false;
            int target = -1;
            // Navigate by the same five seconds of team sightings as a player.
            for (int j = 0; j < a.capacity && p.energy; ++j) {
                const auto& mark = radar[a.sides[i]][j];
                if (a.sides[i] == a.sides[j] || mark.tick<0 || mark.down ||
                    a.clock - mark.tick > 50) continue;
                const bool fresh = mark.tick == a.clock - 1;
                if (fresh && pilots[j].invul) continue;
                const auto known = mark.position;
                const double range = length(known - p.p);
                if (range >= nearest && j != holder) continue;
                const bool inSight = clear(p.p, known);
                const double distance = range + (inSight ? 0 : 20);
                // Don't camp on a stale sighting. A carrier only outranks a
                // closer opponent inside our own current firing cone.
                if (!fresh && distance < .4) continue;
                const bool carrier = j == holder && a.mode == "core" && fresh && inSight && distance < shotRange &&
                    std::abs(delta(direction(known - p.p) - p.angle)) <= neonHalfFov;
                if (carrier || distance < nearest) {
                    nearest = distance;
                    goal = known;
                    visible = inSight && fresh;
                    target = j;
                    if (carrier) break;
                }
            }
            const bool closeThreat = visible && nearest <= 7;
            // Keep the sighting separate from the route. An escort can
            // watch a corridor without chasing the opponent down it.
            const auto contact=goal;
            const double range=nearest;
            bool covering=false;
            if (p.energy && a.mode != "classic" && !(a.mode == "core" && holder >= 0) &&
                (nearest > (bot.style==BotProfile::Bold ? 9 : 5) || !visible)) {
                covering=visible;
                goal = objective;
                // The first active bot goes to the marker. In escort the
                // others cover the lane ahead and behind. At a control
                // point they stay inside the capture radius.
                if (a.mode=="control" || a.mode=="escort") {
                    int slot=0;
                    for(int j=0;j<i;++j)
                        if(a.bot(j) && a.sides[j]==a.sides[i] && pilots[j].lives) ++slot;
                    if(slot) {
                        // With up to four pilots per squad the three support
                        // positions are rear guard, scout and reserve.
                        QPointF wing = objective;
                        if (a.mode == "escort")
                            wing.rx() += slot == 1 ? -4 : slot == 2 ? 4 : -7;
                        else
                            wing += slot == 3 ? QPointF(2, 0) : QPointF(0, slot == 1 ? -2 : 2);
                        if(clear(objective,wing)) goal=wing;
                    }
                }
                nearest = length(goal - p.p);
                visible = false;
            }
            // Escort only a friendly carrier. A rival's position stays hidden.
            if (p.energy && a.mode=="core" && holder>=0 && holder!=i && a.sides[holder]==a.sides[i] &&
                bot.support>=2 && (!visible || nearest>10)) {
                covering=visible;
                const auto rally=pilots[holder].p;
                goal=length(rally-p.p)>3 ? rally : p.p;
                nearest=length(goal-p.p);
                visible=false;
            }
            // A wounded pilot on repair cooldown can break for a public
            // health pickup. Don't drop a mission or turn away from a close shot.
            if (a.mode=="classic" && p.hp==1 && p.heal && p.energy &&
                (!visible || (nearest>5 && bot.style!=BotProfile::Bold))) {
                double best=visible ? 5. : 9.;
                for (const auto& g:std::as_const(gems)) {
                    if (g.wait || g.kind!=1) continue;
                    const double d=length(g.p-p.p);
                    if (d>=best || (visible && !clear(p.p,g.p))) continue;
                    nearest=best=d;
                    goal=g.p;
                    visible=false;
                }
            }
            // Top up before the last shots when a short, unobstructed detour
            // is available. Keep defending a held objective and close fights
            // ahead of resupply; all pickup positions are public.
            const bool defending = (a.mode == "core" && holder == i) ||
                ((a.mode == "control" || a.mode == "escort") && holder >= 0 &&
                 a.sides[holder] == a.sides[i] && length(objective - p.p) < 2.8);
            const bool detour = p.energy > 0 && p.energy <= 2 && !defending && !closeThreat &&
                                nearest < 1e6 && !(p.hp == 1 && p.heal);
            if (detour || (p.energy < 8 && nearest == 1e6)) {
                double best = detour ? 4. : nearest;
                for (const auto& g : std::as_const(gems)) {
                    if (g.wait || g.kind) continue;
                    const double distance = length(p.p - g.p);
                    if (distance >= best || (detour && !clear(p.p, g.p))) continue;
                    best = nearest = distance;
                    goal = g.p;
                    visible = false;
                }
            }
            if (p.energy && nearest == 1e6) {
                // Patrol public landmarks between sightings, never a hidden opponent.
                goal = a.clock % 160 < 80 ? spawns[(a.clock / 160 + i + 1) % spawns.size()]
                                         : QPointF(map.size() * .5, map.size() * .5);
                nearest = length(goal - p.p);
            }
            // A squad sighting can guide movement, but only a clear shot inside
            // the bot's own view starts its reaction.
            // Reacquire after respawning or seeing a hit. Stacked volleys from several
            // bots otherwise erase a pilot before they can move or ask for repair.
            const double bearing=(visible || covering) ? direction(contact-p.p) : 0.;
            const bool aiming = (visible || covering) && !pilots[target].flash && range < shotRange &&
                std::abs(delta(bearing - p.angle)) <= neonHalfFov;
            const double preciseRange = neonTargetRadius / std::tan(neonMinAngle);
            if (!aiming || target != p.aimTarget) {
                p.aimTarget = aiming ? target : -1;
                // One extra tick to acquire a target per two cells beyond
                // the distance where the minimum reticle angle takes over.
                const int focus = int(std::max(0., range - preciseRange) / 2);
                p.reaction = aiming ? 13 + bot.patience - 2 * bot.skill + focus : 0;
            } else if (p.reaction) --p.reaction;
            if (nearest < 1e6) {
                if (aiming && !p.reaction && !p.reload && p.energy) {
                    // Once the reticle stops shrinking, keep the same minimum
                    // angular spread. Otherwise distant shots become automatic hits.
                    const double offset = (a.roll(21) - 10) * (.09 - .02 * bot.skill);
                    const double aimRange = std::clamp(range, 1., preciseRange);
                    const double aim = bearing + std::atan2(offset, aimRange);
                    act(a, i, {{"op", "pulse"}, {"angle", aim}});
                    p.reaction = 11 + bot.patience - bot.skill + a.roll(5);
                }
                if (nearest<.4 && !visible) {
                    // Scan the approach when holding an objective.
                    if (a.clock%10==i%10) p.angle=delta(p.angle+.85);
                } else if (clear(p.p, goal)) p.angle = direction(goal - p.p);
                else if (a.clock % 5 == 1 || !clear(p.p, p.p + unit(p.angle) * .26)) {
                    const int n = map.size(), start = int(p.p.y()) * n + int(p.p.x()),
                              end = int(goal.y()) * n + int(goal.x());
                    // One queue entry per cell. Keep a full 16-player arena
                    // on the stack, with heap fallback for larger layouts.
                    QVarLengthArray<int, 41 * 41> queue;
                    QVarLengthArray<int, 41 * 41> first(n * n);
                    std::fill(first.begin(), first.end(), -1);
                    queue.append(start);
                    first[start] = start;
                    for (int j = 0; j < queue.size() && first[end] < 0; ++j) {
                        const int cell = queue[j];
                        for (int d : {-1, 1, -n, n}) {
                            const int k = cell + d;
                            if (first[k] != -1) continue;
                            if (map.at(k / n).at(k % n) != '.') { first[k] = -2; continue; }
                            first[k] = cell == start ? k : first[cell];
                            queue.append(k);
                        }
                    }
                    if (first[end] >= 0) p.angle = direction(QPointF(first[end] % n + .5, first[end] / n + .5) - p.p);
                }
            }
            if (nearest == 1e6 && !clear(p.p, p.p + unit(p.angle) * .28)) p.angle += 1.57;
            // Walk inside the .8 pickup radius. Stopping a tile away left
            // empty weapons permanently parked beside their energy cell.
            if (!visible && nearest < .4) p.move = {};
            else if (visible && aiming && p.reload && nearest > 4 && bot.style != BotProfile::Bold) {
                // Alternate sides after a shot without drawing extra map randomness.
                p.move = QPointF((i + p.shots) % 2 ? .75 : -.75, bot.style == BotProfile::Cautious ? 0. : .45);
            } else if (visible && nearest < (bot.style == BotProfile::Cautious ? 4 : 2)) p.move = QPointF(.45, 0);
            else p.move = QPointF(0, 1);
            if (covering && aiming) {
                // Strafe toward the marker while keeping the target in view.
                if (!p.move.isNull()) p.move={std::sin(p.angle-bearing),std::cos(p.angle-bearing)};
                p.angle=bearing;
            }
        } else if (a.clock > p.moveUntil)
            p.move = {};
        auto d = (unit(p.angle) * p.move.y() + unit(p.angle + std::numbers::pi / 2) * p.move.x()) *
                 (.205 / std::max(1., length(p.move)));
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
                } else
                    p.boost = 50;
                g.wait = 70;
            }
    }
    if (!stations.isEmpty()) {
        if (reveal) --reveal;
        for (auto& barrier:barriers) --barrier.time;
        barriers.removeIf([](const Barrier& barrier){ return barrier.time<=0; });
        return secureCargo(a);
    }
    if (a.mode != "classic") {
        const auto relocate = [&] {
            // Keep the seeded draw unless it would leave the marker in place.
            int next = a.roll(gems.size());
            if (gems[next].p == objective)
                next = (next + 1 + a.roll(gems.size() - 1)) % gems.size();
            objective = gems[next].p;
            holder = -1;
            progress = 0;
        };
        if (a.mode == "control" && a.clock % 180 == 0) relocate();
        int near = -1;
        double best = a.mode == "core" || a.mode == "rescue" ? 1.1 : 2.8;
        bool contested = false;
        for (int i = 0; i < a.capacity; ++i) {
            const double d = length(objective - pilots[i].p);
            if (!pilots[i].lives || d >= 2.8 || !clear(pilots[i].p, objective)) continue;
            if (near >= 0 && a.sides[i] != a.sides[near]) contested = true;
            if (d < best) { near = i; best = d; }
        }
        if (a.mode == "core") {
            if (progress < 0) ++progress;
            else if (holder < 0) holder = near;
            else if (++progress == 35) { ++a.scores[holder]; progress = 0; }
        } else if (a.mode == "rescue") {
            if (near >= 0) {
                ++a.scores[near];
                auto& rescuer = pilots[near];
                for (int j = 0; j < a.capacity; ++j)
                    if (a.sides[j] == a.sides[near] && !pilots[j].lives) {
                        auto& ally = pilots[j];
                        ally.lives = 1;
                        ally.hp = 3;
                        ally.energy = 8;
                        ally.invul = neonProtectionTicks;
                        ally.flash = 0;
                        ally.p = rescuer.p;
                        ++rescuer.saves;
                        ++a.scores[near];
                        for (auto& row : radar) row[j] = {};
                        break;
                    }
                relocate();
            }
        } else {
            if (contested || near < 0 || (holder >= 0 && a.sides[holder] != a.sides[near])) progress = 0;
            holder = contested ? -1 : near;
            if (holder >= 0) {
                if (a.mode == "escort") objective.rx() += .075;
                if (++progress == 30) { ++a.scores[holder]; progress = 0; }
                if (a.mode == "escort" && objective.x() >= map.size() - 2.) {
                    a.scores[holder] += 3;
                    objective.setX(2.5);
                    holder = -1;
                    progress = 0;
                }
            }
        }
    }
    for (int i = 0; i < a.capacity; ++i) {
        points[a.sides[i]] += a.scores[i];
        if (!pilots[i].lives) continue;
        alive.insert(a.sides[i]);
        const auto forward = unit(pilots[i].angle);
        const double edge = std::cos(neonHalfFov);
        for (int j = 0; j < a.capacity; ++j) {
            auto& mark = radar[a.sides[i]][j];
            if (mark.tick == a.clock) continue;
            const auto& target = pilots[j];
            if (a.sides[j] != a.sides[i]) {
                // Reject distant contacts and those outside the view cone
                // before tracing the ray. The heading is shared by the row.
                const auto diff = target.p - pilots[i].p;
                const double squared = QPointF::dotProduct(diff, diff);
                if (squared >= shotRange * shotRange) continue;
                if (squared == 0 ? std::abs(delta(pilots[i].angle)) > neonHalfFov
                                 : QPointF::dotProduct(forward, diff) < edge * std::sqrt(squared)) continue;
                if (!clear(pilots[i].p, target.p)) continue;
            }
            mark = {{precise(target.p.x()), precise(target.p.y())}, a.clock, !target.lives};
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
    if (alive.size() <= 1 || a.clock >= a.duration * 10 || high >= neonGoal(a)) {
        a.finished = true;
        a.winner = lead < 0 ? -1 : a.sides.indexOf(lead);
    }
    return true;
}
QJsonObject Arcade::Neon::teamView(const Arcade& a, int sideIndex) const {
    QJsonArray list, items, known, wards;
    for (int i = 0; i < pilots.size(); ++i) {
        const auto& p = pilots[i];
        const auto& mark = radar[sideIndex][i];
        const bool seen = a.sides[i] == sideIndex || (mark.tick == a.clock && !mark.down);
        if (seen && p.invul) wards.append(i);
        if (stations.isEmpty()) {
            if (mark.tick>=0 && (mark.down || a.clock-mark.tick<50))
                known.append(QJsonArray{precise(mark.position.x()),precise(mark.position.y()),a.clock-mark.tick,mark.down});
            else known.append(QJsonArray{});
        }
        list.append(QJsonArray{seen ? precise(p.p.x()) : -1., seen ? precise(p.p.y()) : -1.,
                               seen ? precise(p.angle) : 0., seen ? p.hp : 0, p.lives, seen ? p.energy : 0,
                               seen ? p.reload : 0, seen ? p.heal : 0, seen ? p.boost : 0, seen ? p.flash : 0, p.hits,
                               p.shots, p.cells, p.saves});
    }
    for (const auto& g : gems)
        if (!g.wait) items.append(QJsonArray{g.p.x(), g.p.y(), g.kind});
    if (terrain.isEmpty()) terrain=QJsonArray::fromStringList(map);
    QJsonObject data{{"pilots", list},
            {"goal", neonGoal(a)},
            {"gems", items},
            {"map", terrain},
            {"theme", theme},
            {"seconds", a.duration - a.clock / 10}};
    if (!known.isEmpty()) data.insert("radar",known);
    if (!stations.isEmpty()) {
        QJsonArray targets, effects;
        for (int i=0;i<sites;++i) {
            const auto& st=stations[i];
            effects.append(QJsonArray{st.disabled,st.hacked});
            targets.append(QJsonArray{st.p.x(), st.p.y(), st.armour, st.charge});
        }
        data.insert("reveal", reveal);
        QJsonArray shields;
        for (const auto& barrier:barriers)
            shields.append(QJsonArray{precise(barrier.p.x()),precise(barrier.p.y()),barrier.time});
        data.insert("shields",shields);
        if (noise) data.insert("noise",noise);
        data.insert("effects",effects);
        data.insert("stations", targets);
        if (keyStation()) data.insert("keySite",0);
        data.insert("goal", sites);
        const auto person=carrier>=0 ? pilots[carrier].p : survivor;
        const bool marker=(contractKind==0 || contractKind==2 || contractKind==5) && !(contractKind==5 && contractPhase==3);
        data.insert("contract",QJsonArray{sector,sectorCount,contractPhase,contractProgress,
                    contractPhase==2 ? 200 : 0,carrier,contractKind,
                    marker ? precise(person.x()) : -1.,marker ? precise(person.y()) : -1.});
        data.insert("side",QJsonArray{side.x(),side.y(),sideAvailable,10});
        QJsonArray supplies;
        for (const auto& gem:gems) supplies.append(QJsonArray{gem.p.x(),gem.p.y(),gem.wait});
        data.insert("supply",supplies);
        data.insert("cargo", cargo);
        data.insert("returned", progress);
    } else if (const int lives = neonLives(a); lives > 2) data.insert("maxLives", lives);
    if (!wards.isEmpty()) data.insert("wards", wards);
    if (a.mode != "classic") {
        const bool held = a.mode == "core" && holder >= 0;
        data.insert("objective", QJsonArray{held ? -1. : precise(objective.x()), held ? -1. : precise(objective.y()),
                                           holder, progress});
    }
    return data;
}

QJsonObject Arcade::Neon::view(const Arcade& a, int s) const {
    const int squad=a.sides[s];
    QJsonObject data;
    if (a.teams==a.capacity) data=teamView(a,squad);
    else {
        if (teamViews.isEmpty()) teamViews.resize(a.teams);
        if (teamViews[squad].isEmpty()) teamViews[squad]=teamView(a,squad);
        data=teamViews[squad];
    }
    // Bearings, cooldowns and rescue orders are private to the recipient.
    if (!stations.isEmpty()) {
        QJsonArray drones;
        int urgent = 0;
        for (int i=0;i<stations.size();++i) {
            const auto& st=stations[i];
            if (st.armour<=0) continue;
            if (i>=sites)
                drones.append(QJsonArray{precise(st.p.x()),precise(st.p.y()),st.armour,
                                          st.target==s ? st.charge : 0,st.disabled,st.hacked});
            else if (st.target==s && st.charge>urgent) {
                data.insert("alarm",i);
                urgent=st.charge;
            }
        }
        if (!drones.isEmpty()) data.insert("drones",drones);
        data.insert("ability", QJsonArray{pilots[s].ability,150,!abilityTargets(a,s).isEmpty()});
        const int goal = destination(a, s);
        if (contractPhase==3 && goal == sites && atExit(pilots[s].p)) data.insert("atExit",true);
        const auto target = destinationPoint(goal);
        const int rescue = goal > sites ? goal-sites-1 : -1;
        data.insert("objective", QJsonArray{target.x(),target.y(),rescue,0});
        data.insert("heading", qRound(100*routeHeading(pilots[s].p, goal)));
    }
    if (const int who = repairTarget(a, s); who >= 0) data.insert("repair", who);
    if (pilots[s].flash) data.insert("incoming",pilots[s].incoming);
    return data;
}

// Blackout uses the same collision grid, steering, aim and repair actions as
// Neon Tag. Only the mission and the hostile security system live on the host.
// One reverse flood per objective, also used to reach a fallen crewmate.
// No per-frame path searches and no route grids in network snapshots.
QVector<int> Arcade::Neon::routeTo(QPointF target) const {
    const int n = map.size(), start = int(target.y())*n + int(target.x());
    QVector<int> next(n*n, -1), queue{start};
    next[start] = start;
    for (int i = 0; i < queue.size(); ++i) {
        const int here = queue[i];
        for (int j : {here-1,here+1,here-n,here+n}) {
            if (next[j] >= 0 || map.at(j/n).at(j%n) != '.') continue;
            next[j] = here;
            queue.append(j);
        }
    }
    return next;
}

void Arcade::Neon::deploySquad(Arcade& a) {
    const int n = map.size(), mid = n/2;
    sectorCount=a.duration/120;
    contractKind=0;
    contractKindsSeen=0;
    // Recessed airlocks shelter the insertion bay. Offset the doors so the
    // team can split up without exposing the whole bay to a single sentry.
    const int radius=insertionRadius(n), wing=mid/2;
    for (int side : {-1,1}) {
        const int bulkhead=mid+side*radius, gate=side*(1+a.roll(radius-3));
        for (int i=-radius; i<=radius; ++i) {
            if (i!=gate && i!=gate+side) map[bulkhead][mid+i]='2';
            if (i!=-gate && i!=-gate-side) map[mid+i][bulkhead]='3';
        }
        // The chamfered corners shelter insertion without narrowing its doors.
        for (int corner : {-1,1})
            map[mid+side*(radius-1)][mid+corner*(radius-1)]='2';
        // Cargo decks have a short exposed ramp and a longer service route
        // down either side. Keep the outside circuit and ramp landings clear.
        const int deck=side<0 ? wing : n-1-wing;
        const int ramp=mid-3+a.roll(5);
        for (int x=3; x<n-3; ++x)
            if (x<ramp || x>=ramp+3) map[deck][x]='4';
        // A dogleg in the cold vaults, a crosshead at the end of each
        // repair press. Vary each island, keeping two clear aisles between.
        for (int x=4; x<n-5; x+=5) {
            const bool reverse=a.roll(2);
            if (side<0) {
                for (int y=2; y<=wing-3; ++y) {
                    const int start=x+int((y<wing/2)!=reverse);
                    map[y][start]=map[y][start+1]='1';
                }
                if (theme%2 && reverse) map[2][x-1]='1';
            } else {
                const int head=reverse ? n-3 : n-wing+2;
                for (int y=n-wing+2; y<=n-3; ++y) map[y][x]='1';
                map[head][x-1]=map[head][x+1]='1';
            }
        }
        // A stepped west gallery and a recessed east gallery. The returns
        // join the wall so there is no misleading diagonal slit at a corner.
        const int hatch=mid-2+a.roll(4);
        for (int y=wing+2; y<n-wing-2; ++y) {
            if (y==hatch || y==hatch+1) continue;
            if (side<0) {
                const int step=mid+(theme%3-1)*2;
                if (y<=step) map[y][4]='3';
                if (y>=step) map[y][3]='3';
            } else {
                const int distance=std::abs(y-mid), recess=1+theme%3;
                if (distance<=recess) map[y][n-4]='3';
                if (distance>=recess) map[y][n-5]='3';
            }
        }
    }
    // On larger decks the side halls have room for a diamond planter and
    // a forked substation. Leave an aisle between each island and both walls.
    if (mid-radius>=10) {
        const int west=(mid-radius+4)/2, east=n-1-west;
        const int y=mid+(theme%2 ? 2 : -2);
        for (int i=-1; i<=1; ++i) {
            map[y+i][west]=map[y][west+i]='3';
            map[n-1-y+i][east+1]='3';
        }
        for (int i : {-1,1})
            map[n-1-y+i][east]=map[n-1-y+i][east-1]='3';
    }
    const QPointF hub = objective;
    radar.fill(QVector<Sighting>(a.capacity), 1);
    const auto home = routeTo(objective);
    QVector<int> choices;
    for (int i = 0; i < home.size(); ++i)
        if (home[i] >= 0 && length(QPointF(i%n+.5,i/n+.5)-objective) >= n*.30) choices.append(i);
    Arcade::shuffle(choices, a.random);
    // Spread cores across the accessible wings. The seed resolves equal distances.
    sites = 3 + a.capacity/2;
    const int count = sites;
    QVector<double> separation(choices.size(), n*n*2.);
    for (int i = 0; i <= count; ++i) {
        const int k = int(std::max_element(separation.cbegin(), separation.cend())-separation.cbegin());
        const int cell = choices[k];
        const QPointF location(cell%n+.5,cell/n+.5);
        routes.append(routeTo(location));
        if (i == count) {
            objective = location;
            break;
        }
        stations.append({location, 3+a.capacity/8});
        for (int j = 0; j < choices.size(); ++j) {
            const int dx = cell%n-choices[j]%n, dy = cell/n-choices[j]/n;
            separation[j] = std::min(separation[j], double(dx*dx+dy*dy));
        }
    }
    extraction=objective;
    survivor=stations.front().p;
    double bestSurvivor=-1;
    for (const int cell:choices) {
        const QPointF point(cell%n+.5,cell/n+.5);
        double nearest=n*n;
        for (const auto& st:stations) nearest=std::min(nearest,length(point-st.p));
        if (nearest<2 || nearest>6) continue;
        const double score=length(point-extraction);
        if (score>bestSurvivor) {bestSurvivor=score; survivor=point;}
    }
    // Cores reward long trips into the corners. A hold needs a junction
    // instead, with room for cover and at least three open approaches.
    defence=stations.front().p;
    for (const int cell:choices) {
        const int x=cell%n, y=cell/n;
        if (std::min({x,y,n-1-x,n-1-y})<4) continue;
        const QPointF point(x+.5,y+.5);
        if (length(point-survivor)<n*.5 || length(point-extraction)<5) continue;
        int approaches=0;
        for (const int step:{-1,1,-n,n})
            if (home[cell+step]>=0 && home[cell+2*step]>=0) ++approaches;
        if (approaches>=3) { defence=point; break; }
    }
    // Shared refill crates respawn after use. The hub crate is reachable from
    // every wing; the others reduce detours without trapping an empty squad.
    gems.append({hub,0});
    for (const int cell:choices) {
        const QPointF point(cell%n+.5,cell/n+.5);
        bool spaced=length(point-hub)>5;
        for (const auto& gem:gems) spaced &= length(point-gem.p)>7;
        for (const auto& st:stations) spaced &= length(point-st.p)>1.5;
        if (!spaced) continue;
        gems.append({point,0});
        if (gems.size()==3) break;
    }
    supplyRoutes.append(home);
    for (int i=1;i<gems.size();++i) supplyRoutes.append(routeTo(gems[i].p));
    side=choices.isEmpty() ? hub : QPointF(choices.front()%n+.5,choices.front()/n+.5);
    for (const int cell:choices) {
        const QPointF point(cell%n+.5,cell/n+.5);
        bool spaced=length(point-survivor)>2 && length(point-extraction)>2;
        for (const auto& gem:gems) spaced &= length(point-gem.p)>2;
        for (const auto& st:stations) spaced &= length(point-st.p)>2;
        if (spaced) { side=point; break; }
    }
    contractKind=a.roll(6);
    contractKindsSeen=1<<contractKind;
    routes.resize(routes.size()+a.capacity);
    // Give each pair its own arc facing its first cache. Two cells of
    // clearance behind the bulkheads leave room for a full first step.
    const int arcs = std::max(4, (a.capacity+1)/2);
    const double halfStep = std::numbers::pi/(arcs*2);
    QVector<double> berths;
    for (int i=0; i<arcs; ++i) berths.append(i*4*halfStep);
    pilots.resize(a.capacity);
    for (int i=0; i<a.capacity; i+=2) {
        const int goal = destination(a,i);
        const double aim = direction(stations[goal].p-hub);
        const auto best = std::min_element(berths.begin(),berths.end(),[aim](double u, double v) {
            return std::abs(delta(u-aim)) < std::abs(delta(v-aim));
        });
        for (int j=i; j<std::min(a.capacity,i+2); ++j) {
            auto& scout = pilots[j];
            scout.lives = 1;
            scout.p = hub + unit(*best+(j==i ? -halfStep : halfStep))*(radius-2);
            scout.angle = routeHeading(scout.p,goal);
        }
        berths.erase(best);
    }
}

double Arcade::Neon::routeHeading(QPointF from, int goal) const {
    const auto target = destinationPoint(goal);
    if (clear(from,target)) return direction(target-from);
    const int n = map.size();
    const int next = routes[goal][int(from.y())*n + int(from.x())];
    return direction(QPointF(next%n+.5,next/n+.5)-from);
}

bool Arcade::Neon::atExit(QPointF p) const {
    return length(p-extraction)<3 && clear(p,extraction);
}

QPointF Arcade::Neon::destinationPoint(int goal) const {
    if (goal == sites) return objective;
    if (goal < sites) return stations[goal].p;
    return pilots[goal-sites-1].p;
}

int Arcade::Neon::destination(const Arcade& a, int seat) const {
    const int count = sites;
    if (!pilots[seat].hp) return count+1+seat;
    // A stranded scout can be in another wing. Keep one rescue route
    // across the station, while nearby partners can always help. The
    // closest bot remains a backup even if a human misses the signal.
    const bool automatic=a.bot(seat);
    for (int j = 0; j < pilots.size(); ++j) {
        if (pilots[j].hp) continue;
        const double distance=length(pilots[seat].p-pilots[j].p);
        if (!automatic && distance<6) return count+1+j;
        bool closest=true;
        for (int k = 0; k < pilots.size(); ++k) {
            if (k==seat || !pilots[k].hp || (automatic && !a.bot(k))) continue;
            const double other=length(pilots[k].p-pilots[j].p);
            if (other<distance || (other==distance && k<seat)) { closest=false; break; }
        }
        if (closest) return count+1+j;
    }
    if (contractPhase>0) return count;
    if (!automatic && keyStation()) return 0;
    if (contractKind==3) return std::min(cargo,count-1);
    for (int j = 0; j < count; ++j) {
        const int k = (seat/2+j)%count;
        if (stations[k].armour>=0 && (!automatic || &stations[k]!=keyStation())) return k;
    }
    return keyStation() ? 0 : count;
}

void Arcade::Neon::supportSquad(Arcade& a, int seat, bool quiet) {
    auto& p = pilots[seat];
    const int goal = destination(a, seat);
    const bool home = goal == sites;
    const QPointF target = destinationPoint(goal);
    const auto profile = a.profile(seat);
    p.move = {};
    if (!p.ability) {
        const auto role=a.roles.value(seat);
        bool useful=role=="medic" || role=="hacker" || role=="saboteur";
        if (role=="supplier") for (const auto& ally:pilots)
            useful |= ally.hp && (ally.energy<=4 || (ally.heal && ally.hp<3)) && length(ally.p-p.p)<4 && clear(p.p,ally.p);
        if (role=="guard") {
            const bool protectedArea=std::any_of(barriers.cbegin(),barriers.cend(),[&](const Barrier& b) { return length(b.p-p.p)<3; });
            if (!protectedArea) for (const auto& st:stations) {
                if (st.armour>0 && !st.hacked && !st.disabled && length(st.p-p.p)<10 && clear(st.p,p.p)) {
                    useful=true; break;
                }
            }
        }
        if (role=="scout" && !reveal) for (const auto& st:stations)
            if (st.armour>0 && !st.hacked && length(st.p-p.p)<9) { useful=true; break; }
        if (useful) act(a,seat,{{"op","ability"}});
    }
    if (!p.heal && repairTarget(a, seat) >= 0) {
        const bool assisting = goal > sites;
        act(a, seat, {{"op","repair"}});
        if (assisting) return;
    }
    // A scouting teammate sets the pace. Hold outside proximity detection
    // and cover their retreat, but never block a rescue or abandon a lock.
    if (quiet && goal<=sites && !contractPhase) {
        bool engaged=false, close=false;
        for (const auto& st:stations) {
            if (st.armour<=0 || st.hacked || st.disabled || length(st.p-p.p)>=8 || !clear(p.p,st.p)) continue;
            engaged |= st.charge>0 && (st.target==seat || st.charge>=12);
            close |= length(st.p-p.p)<3.5;
        }
        if (!engaged) {
            p.angle=routeHeading(p.p,goal);
            if (!close) p.move.setY(.49);
            return;
        }
    }
    int threat=-1;
    for (int i=0;i<stations.size();++i) {
        const auto& st=stations[i];
        if (st.armour<=0 || st.hacked || length(st.p-p.p)>=8 || !clear(p.p,st.p)) continue;
        if (&st==keyStation()) continue;
        if (threat<0 || st.charge>stations[threat].charge) threat=i;
    }
    if (p.aimTarget!=threat) {
        p.aimTarget=threat;
        p.reaction=4+profile.patience;
    }
    if (threat>=0 && p.energy) {
        p.angle=direction(stations[threat].p-p.p);
        if (p.reaction) --p.reaction;
        else if (!p.reload && p.energy) {
            act(a,seat,{{"op","pulse"},{"angle",p.angle}});
            p.reaction=profile.patience;
        }
        return;
    }
    // A repair reaches around a corner farther than the patient can see.
    // Reach their tile before the shield drops to cover a returning hunter.
    if (p.energy && goal<=sites && stations.size()>sites && (p.heal || p.ability)) {
        for (const auto& ally:pilots) {
            if (&ally==&p || !ally.hp || !ally.invul || length(ally.p-p.p)>=6 || !clear(p.p,ally.p)) continue;
            p.angle=direction(ally.p-p.p);
            if (length(ally.p-p.p)>.25) p.move.setY(1.);
            return;
        }
    }
    // Spend the last rounds on an immediate threat before leaving a
    // wounded teammate. Otherwise a medic can loop between a rescue
    // and an ammo run while the same interceptor downs the patient.
    if (p.energy<=2 && goal<=sites) {
        int best=0;
        for (int i=1;i<gems.size();++i)
            if (length(gems[i].p-p.p)<length(gems[best].p-p.p)) best=i;
        const auto supply=gems[best].p;
        if (length(supply-p.p)<.65) return;
        const int n=map.size(), cell=int(p.p.y())*n+int(p.p.x());
        const int next=supplyRoutes[best][cell];
        const QPointF waypoint(next%n+.5,next/n+.5);
        p.angle=direction((clear(p.p,supply) ? supply : waypoint)-p.p);
        p.move.setY(1.);
        return;
    }
    if (sideAvailable && goal<=sites && length(side-p.p)<4 && clear(p.p,side)) {
        p.angle=direction(side-p.p);
        p.move.setY(1.);
        return;
    }
    // Stop short of the key's firing lane while covering the approach.
    // A fallen pilot still takes priority over this guard position.
    if (goal==0 && keyStation() && length(target-p.p)<9) return;
    if (home && contractPhase!=2 && length(target-p.p) < (contractPhase==1 || contractPhase==4 ? .8 : 2.4) && clear(p.p,target)) return;
    p.angle = routeHeading(p.p, goal);
    // Cover the most urgent threat in range. Reuse the same acquisition
    // delay as the arena pilots, instead of sniping from outside detection.
    if ((goal > sites && length(target-p.p) < 1) ||
        (home && contractPhase==2 && length(target-p.p)<2.4 && clear(p.p,target))) return;
    p.move.setY(profile.style == BotProfile::Cautious ? .84 : 1.);
}

// Use the same blind-entry rules for hunters and the hold. During a hold
// prefer a new approach with a short walk to the relay, even around a bend.
QPointF Arcade::Neon::reinforcement(QPointF source, const QVector<int>& route, bool flank) const {
    const int n=map.size();
    double best=1e6;
    QPointF spawn;
    for (int cell=0;cell<route.size();++cell) {
        if (route[cell]<0) continue;
        const QPointF point(cell%n+.5,cell/n+.5);
        double priority;
        if (flank) {
            if (std::abs(point.x()-source.x())+std::abs(point.y()-source.y())>=10) continue;
            int steps=0, next=cell;
            while (steps<10 && route[next]!=next) { next=route[next]; ++steps; }
            if (steps==10) continue;
            priority=std::abs(steps-6);
            if ((contractProgress || stations[0].armour>0) && QPointF::dotProduct(point-source,stations[0].p-source)>0)
                priority+=5;
        } else priority=std::abs(length(point-source)-8.);
        if (priority>=best) continue;
        if (std::any_of(pilots.cbegin(),pilots.cend(),[&](const Pilot& p) {
            return p.hp && (length(point-p.p)<5 || clear(point,p.p));
        })) continue;
        if (std::any_of(stations.cbegin(),stations.cend(),[&](const Station& other) {
            return other.armour>=0 && length(point-other.p)<3;
        })) continue;
        spawn=point;
        best=priority;
    }
    return spawn;
}

// A volley is one audible event regardless of squad size. Dispatch at
// most three waves per sector. Losing contact never grants wall vision.
void Arcade::Neon::alertSecurity(const Arcade& a, QPointF source, int intensity) {
    if (!intensity) {
        if (noise && ++quietTicks>25) noise=std::max(0,noise-2);
        return;
    }
    quietTicks=0;
    const int previous=noise;
    noise=std::min(100,noise+intensity);
    const int wave=noise/32;
    if (wave==previous/32 && (stations.size()==sites ||
        std::none_of(stations.cbegin()+sites,stations.cend(),[](const Station& st){ return st.armour>0; }))) return;
    const int n=map.size();
    const int incident=int(source.y())*n+int(source.x());
    if (searchRoute.isEmpty() || searchRoute[incident]!=incident)
        searchRoute=routeTo(source);
    // Finish the current cell before changing course, even at a corner.
    for (int i=sites;i<stations.size();++i) stations[i].sweep=0;
    if (wave==previous/32) return;

    // Prefer a blind corner about eight cells away. Never materialise on
    // top of a player, in a sealed room or in an open line of sight.
    const int limit=sites+wave*waveSize(a.capacity);
    while (stations.size()<limit) {
        const auto spawn=reinforcement(source,searchRoute,false);
        if (spawn.isNull()) break;
        stations.append({spawn,2});
    }
}

bool Arcade::Neon::secureCargo(Arcade& a) {
    int intensity=0;
    QPointF source;
    for (const auto& p:pilots) if (p.exposed==25) {
        source=p.p; intensity=12;
        break;
    }
    for (int stationIndex=0;stationIndex<stations.size();++stationIndex) {
        auto& st=stations[stationIndex];
        const bool drone=stationIndex>=sites;
        if (st.armour < 0 || (drone && !st.armour)) continue;
        // A quiet scout can cut power before the lock completes. A hacked
        // or disabled machine also gives a partner a safe way to close in.
        if (!drone && st.armour && !contractPhase && !st.hacked) {
            for (int i=0;i<pilots.size();++i) {
                const auto& p=pilots[i];
                if (!p.hp || !p.quiet || p.exposed || a.bot(i) ||
                    length(p.p-st.p)>1.45 || !clear(p.p,st.p)) continue;
                st.armour=0; st.charge=0; st.target=-1; st.operatorSeat=i;
                break;
            }
        }
        const bool ordered=contractPhase!=0 || contractKind!=3 || stationIndex==cargo;
        if (!drone && contractPhase==0 && contractKind==4 && (!st.armour || st.hacked)) {
            st.armour=-1; st.disabled=0; st.hacked=0; ++cargo;
            if (st.operatorSeat>=0) a.scores[st.operatorSeat]+=5;
            continue;
        }
        if (contractPhase==2 && !st.armour) { st.armour=-1; st.disabled=0; st.hacked=0; continue; }
        if (!st.armour) { st.disabled=0; st.hacked=0; }
        if (st.disabled) { --st.disabled; continue; }
        if (st.hacked) {
            // Unlike a fixed core a drone cannot be collected. Burn out
            // its drive after the hack so a medic can safely leave a casualty.
            if (!--st.hacked && drone) { st.armour=-1; continue; }
            for (int i=0;!drone && ordered && contractPhase!=2 && i<pilots.size();++i) if (pilots[i].hp && length(st.p-pilots[i].p)<.95 && clear(st.p,pilots[i].p)) {
                st.armour=-1; st.hacked=0; ++cargo; ++pilots[i].cells; a.scores[i]+=5; break;
            }
            if (st.armour<0) continue;
            if (a.clock%10==0) for (auto& other:stations) {
                if (&other==&st || other.armour<=0 || other.hacked || length(st.p-other.p)>10 || !clear(st.p,other.p)) continue;
                if (&other==keyStation()) continue;
                other.operatorSeat=st.operatorSeat;
                --other.armour; other.charge=0; other.target=-1; break;
            }
            continue;
        }
        int target = -1;
        double range = st.armour ? 8. : .95;
        for (int i = 0; i < pilots.size(); ++i) {
            const auto& p = pilots[i];
            const double distance = length(st.p-p.p);
            if (!p.hp || distance >= range || (p.invul && st.armour) ||
                (st.armour && distance >= 3. && !p.exposed && length(p.move) <= .5) || !clear(st.p,p.p)) continue;
            target = i;
            range = distance;
        }
        if (target < 0) {
            st.charge=0;
            st.target=-1;
            // Alternating mobile sentries intercept along the existing route
            // to the hub. Fixed sentries keep guarding the deeper objectives.
            // Never chase a quiet scout in sight or enter the insertion bay.
            const bool assault=!drone && contractPhase==2;
            if (drone || assault || (deployed && st.armour && !contractPhase && stationIndex%2==0)) {
                const int n=map.size();
                if (!drone && !assault && (fromBulkhead(st.p-gems.front().p,n)<=1. ||
                    std::any_of(pilots.cbegin(),pilots.cend(),[&](const Pilot& pilot) {
                        return pilot.hp && length(st.p-pilot.p)<8 && clear(st.p,pilot.p);
                    }))) continue;
                const int cell=int(st.p.y())*n+int(st.p.x());
                if (st.waypoint<0 && drone) {
                    const int back=searchRoute[cell];
                    if (back==cell) {
                        if (st.sweep<0) continue;
                        st.sweep=sector==1 ? 2 : 3;
                    }
                    st.waypoint=back;
                    if (st.sweep>0) {
                        // Walk the flow field backwards. Stagger the first
                        // direction so hunters can split up at junctions.
                        int exits[4], count=0;
                        for (const int next : {cell+1,cell+n,cell-1,cell-n})
                            if (searchRoute[next]==cell) exits[count++]=next;
                        if (count) st.waypoint=exits[(stationIndex-sites)%count];
                        --st.sweep;
                        if (!count || !st.sweep) st.sweep=-1;
                    }
                } else if (st.waypoint<0) {
                    const auto& route=assault ? routes[sites] : supplyRoutes.front();
                    st.waypoint=route[cell];
                }
                if (st.waypoint<0) continue;
                const QPointF next(st.waypoint%n+.5,st.waypoint/n+.5);
                const auto diff=next-st.p;
                const auto remaining=length(diff);
                const double speed=drone || assault ? .18 : .125;
                if (remaining<=speed) { st.p=next; st.waypoint=-1; }
                else st.p+=diff*(speed/remaining);
                if (!drone && !assault && cell!=int(st.p.y())*n+int(st.p.x())) routes[stationIndex]=routeTo(st.p);
            }
            continue;
        }
        if (target != st.target) { st.charge = 0; st.target = target; }
        auto& p = pilots[target];
        if (!st.armour) {
            if (!ordered) continue;
            st.armour = -1;
            ++cargo;
            ++p.cells;
            a.scores[target] += 5;
        } else if (++st.charge >= 20) {
            st.charge = 0;
            source=p.p; intensity=18;
            if (std::any_of(barriers.cbegin(),barriers.cend(),[&](const Barrier& barrier) {
                return length(p.p-barrier.p)<3;
            })) continue;
            --p.hp;
            p.flash = 5;
            p.incoming = (qRound(direction(st.p-p.p)*4/std::numbers::pi)+8)%8;
            p.invul = 10;
            if (!p.hp) {
                p.move = {};
                resetControls |= 1u << target;
                routes[sites+1+target] = routeTo(p.p);
            }
        }
    }
    // Later sectors react faster. Diverting to the cache buys the whole
    // squad quieter shots, without despawning hunters already in pursuit.
    const int alertTier=3*(sector-1)/sectorCount;
    intensity+=intensity*alertTier/4;
    alertSecurity(a,source,sideAvailable ? intensity : intensity/2);
    if (sideAvailable) for (int i=0;i<pilots.size();++i) {
        if (!pilots[i].hp || length(pilots[i].p-side)>=.95 || !clear(pilots[i].p,side)) continue;
        sideAvailable=false;
        noise=std::max(0,noise-32);
        a.scores[i]+=10;
        break;
    }
    bool alive=false;
    for (const auto& p:pilots) alive |= p.hp>0;
    if (!alive || a.clock >= a.duration*10) {
        a.finished=true; a.winner=-1; return true;
    }
    const auto withdraw=[&] {
        for (int i=0;i<waveSize(a.capacity);++i)
            stations[i]=Station{stations[i].p,-1};
    };
    if (carrier>=0 && !pilots[carrier].hp) {
        survivor=pilots[carrier].p;
        carrier=-1;
        resumePhase=contractPhase;
        heldProgress=contractProgress;
        if (contractPhase==2) withdraw();
        contractPhase=1;
        contractProgress=0;
        objective=survivor;
        routes[sites]=routeTo(objective);
    }
    if (contractPhase==0 && cargo==sites) {
        contractPhase=contractKind==1 ? 2 : (contractKind==3 || contractKind==4) ? 3 : 1;
        objective=contractPhase==1 ? survivor : contractPhase==2 ? defence : extraction;
        routes[sites]=routeTo(objective);
    }
    if (contractPhase==1) {
        for (int i=0;i<pilots.size();++i) if (pilots[i].hp && length(pilots[i].p-survivor)<1.2 && clear(pilots[i].p,survivor)) {
            carrier=i;
            contractPhase=resumePhase ? resumePhase : contractKind==0 ? 3 : contractKind==5 ? 4 : 2;
            contractProgress=contractPhase==2 ? heldProgress : 0;
            resumePhase=0; heldProgress=0;
            objective=(contractPhase==2 || contractPhase==4) ? defence : extraction;
            routes[sites]=routeTo(objective);
            break;
        }
    }
    if (contractPhase==4 && carrier>=0 && length(pilots[carrier].p-defence)<1.2 && clear(pilots[carrier].p,defence)) {
        carrier=-1; contractPhase=3; objective=extraction;
        routes[sites]=routeTo(objective);
    }
    if (contractPhase==2) {
        bool present=false;
        for (const auto& p:pilots) present |= p.hp && length(p.p-defence)<2.4 && clear(p.p,defence);
        if (present) {
            // Reuse recovered slots. Watching every approach can deny a
            // wave. A disabled or hacked attacker still occupies its slot.
            if (contractProgress%40==0) {
                for (int i=0;i<waveSize(a.capacity);++i) {
                    if (stations[i].armour>=0) continue;
                    const auto entry=reinforcement(defence,routes[sites],true);
                    if (entry.isNull()) break;
                    stations[i]=Station{entry,2};
                }
            }
            if (++contractProgress>=200) {
                withdraw();
                contractPhase=3; contractProgress=0;
                objective=extraction;
                routes[sites]=routeTo(objective);
            }
        }
    }
    progress=0;
    if (contractPhase==3) for (const auto& p:pilots) if (p.hp && atExit(p.p)) ++progress;
    if (contractPhase==3 && progress==pilots.size()) {
        if (sector==sectorCount) { a.finished=true; a.winner=0; }
        else {
            const int nextSector=sector+1, total=sectorCount, previousKind=contractKind;
            const int seen=contractKindsSeen;
            const auto previous=pilots;
            Neon next;
            next.setup(a);
            next.sector=nextSector; next.sectorCount=total;
            next.resetControls=(1u << a.capacity)-1;
            QVector<int> available;
            for (int kind=0;kind<6;++kind)
                if (kind!=previousKind && (nextSector>6 || !(seen & (1<<kind)))) available.append(kind);
            next.contractKind=available[a.roll(available.size())];
            next.contractKindsSeen=seen | (1<<next.contractKind);
            for (int i=0;i<previous.size();++i) {
                auto& pilot=next.pilots[i];
                pilot.hits=previous[i].hits; pilot.shots=previous[i].shots;
                pilot.cells=previous[i].cells; pilot.saves=previous[i].saves;
                pilot.ability=previous[i].ability; pilot.heal=previous[i].heal;
                pilot.reload=previous[i].reload; pilot.energy=previous[i].energy;
            }
            *this=std::move(next);
        }
    }
    return true;
}
