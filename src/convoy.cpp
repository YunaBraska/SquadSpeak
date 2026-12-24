#include "arcade.hpp"
#include <algorithm>
#include <cmath>
#include <limits>

namespace {
int distance(int a,int b) { return std::max(std::abs(a%9-b%9),std::abs(a/9-b/9)); }

bool within(int a,int b) { return std::abs(a%9-b%9)+std::abs(a/9-b/9)<=1; }

template<class F> void cross(int p, F visit) {
    for (int dy=-1; dy<=1; ++dy)
        for (int dx=-1; dx<=1; ++dx) {
            if (dx && dy) continue;
            const int x=p%9+dx, y=p/9+dy;
            if (x>=0 && x<9 && y>=0 && y<9) visit(y*9+x);
        }
}

QJsonArray row(const Convoy::Order& o) { return {o.seat,o.kind,o.target,o.cell}; }
}

bool Convoy::Ship::covers(int p) const {
    return p>=cell && (p-cell)%step==0 && (p-cell)/step<length();
}

bool Convoy::Fleet::sea(int p) const { return p>=0 && p<81 && (water[p/9] & (1<<(p%9))); }

bool Convoy::Fleet::fits(Ship ship, int except) const {
    if (ship.step==1 && ship.cell%9+ship.length()>9) return false;
    for (int i=0;i<ship.length();++i) {
        const int p=ship.cell+i*ship.step;
        if (!sea(p)) return false;
        for (int j=0;j<ships.size();++j)
            if (j!=except && ships[j].covers(p)) return false;
    }
    return true;
}

bool Convoy::Fleet::afloat(Ship ship) const {
    for (int i=0;i<ship.length();++i)
        if (marks[ship.cell+i*ship.step]!='2') return true;
    return false;
}

bool Convoy::Fleet::has(int kind) const {
    if (kind==Fire) return hp>0;
    return ammo(kind)>0;
}

int Convoy::Fleet::ammo(int kind) const {
    int total=0;
    for (const auto& ship:ships)
        if (ship.module==kind && afloat(ship)) total+=ship.uses;
    return total;
}

void Convoy::Fleet::spend(int kind) {
    for (auto& ship:ships)
        if (ship.module==kind && ship.uses>0 && afloat(ship)) { --ship.uses; return; }
}

void Convoy::setup(Arcade& a) {
    fleets.resize(a.capacity);
    seconds=a.humans>1 ? 60 : 0;
    for (int s=0; s<a.capacity; ++s) {
        auto& f=fleets[s];
        // Matched shores. Adjacent crews always share a navigable channel,
        // even at a seam between two different headlands.
        if (s%2==0) {
            const int north=1+a.roll(7), south=(north+3+a.roll(3))%9;
            const int reef=1+a.roll(7), shelf=2+a.roll(2);
            for (int x=0;x<9;++x) {
                const int baseTop=a.roll(2), baseBottom=a.roll(2);
                const int top=std::clamp(shelf-std::abs(x-north)+a.roll(3)-1,baseTop,3);
                const int bottom=std::clamp(5-shelf-std::abs(x-south)+a.roll(3)-1,baseBottom,3);
                for (int y=top;y<9-bottom;++y)
                    if (x!=reef || y!=(top+8-bottom)/2) f.water[y]|=1<<x;
            }
        } else {
            for (int p=0;p<81;++p)
                if (fleets[s-1].sea(80-p)) f.water[p/9]|=1<<(p%9);
        }
        // Alternate starting specialists within a team. Any captain may swap before sailing.
        const int fleet=s/2%3;
        for (int kind : {Fire, fleet==1 ? Decoy : Sonar, fleet==0 ? Escort : fleet==1 ? Escort : Decoy}) {
            QVector<Ship> sites;
            for (int p=0;p<81;++p) for (int step:{1,9}) {
                Ship candidate{kind,p,step};
                if (f.fits(candidate,-1)) sites.append(candidate);
            }
            f.ships.append(sites[a.roll(int(sites.size()))]);
            f.ships.last().module=int(f.ships.size()); // One module per hull.
        }
    }
}

bool Convoy::allIn(const Arcade& a) const {
    for (int i=0;i<a.capacity;++i)
        if (fleets[i].hp && !a.bot(i) && !(locked & (1<<i))) return false;
    return true;
}

bool Convoy::pending(const Arcade& a) const { return delay || seconds || allIn(a); }

bool Convoy::contactActive(const Arcade& a,int seat) const {
    const auto ally=[&](int i){return a.sides[i]==a.sides[seat];};
    return std::any_of(scans.cbegin(),scans.cend(),[&](Echo e){return ally(e.seat);}) ||
           std::any_of(orders.cbegin(),orders.cend(),[&](Order o){return o.kind==Sonar && ally(o.seat);});
}

bool Convoy::allowed(const Arcade& a, Order o) const {
    if (o.kind<Fire || o.kind>Decoy || o.target<0 || o.target>=a.capacity ||
        !fleets[o.seat].has(o.kind) || (a.sides[o.seat]==a.sides[o.target])!=(o.kind>=Escort)) return false;
    const auto& f=fleets[o.target];
    if (!f.hp || !f.sea(o.cell)) return false;
    const auto duplicate=[&](const Order& b){return b.target==o.target && b.kind==o.kind && b.cell==o.cell;};
    if (std::any_of(orders.begin(),orders.end(),duplicate)) return false;
    if (o.kind>=Escort) {
        if (std::any_of(buoys.begin(),buoys.end(),duplicate)) return false;
        if (o.kind==Escort) return true;
        return f.open(o.cell) && std::none_of(f.ships.begin(),f.ships.end(),[&](Ship ship){return ship.covers(o.cell);});
    }
    if (o.kind==Fire) return f.open(o.cell);
    // One active contact per team, regardless of how many players picked sonar.
    if (contactActive(a,o.seat)) return false;
    bool fresh=false;
    cross(o.cell,[&](int p){fresh|=f.open(p);});
    return fresh;
}

bool Convoy::act(Arcade& a, int seat, const QJsonObject& in) {
    auto& f=fleets[seat];
    if (delay || !f.hp || (locked & (1<<seat))) return false;
    const auto op=in["op"].toString();
    if (!wave) {
        if (op=="place" && in.size()==4 && in["vertical"].isBool()) {
            const int slot=in["slot"].toInt(-1), cell=in["cell"].toInt(-1);
            if (slot<0 || slot>=3 || cell<0 || cell>=81) return false;
            Ship ship=f.ships[slot];
            ship.cell=cell;
            ship.step=in["vertical"].toBool()?9:1;
            if (!f.fits(ship,slot)) return false;
            f.ships[slot]=ship;
            return true;
        }
        if (op=="module" && in.size()==3) {
            const int slot=in["slot"].toInt(-1), kind=in["kind"].toInt(-1);
            if (slot<0 || slot>=f.ships.size() || kind<Sonar || kind>Decoy) return false;
            f.ships[slot].module=kind;
            return true;
        }
        if (op!="ready" || in.size()!=1) return false;
    } else {
        if (op!="order" || in.size()!=5 || in["wave"]!=wave) return false;
        const Order order{seat,in["kind"].toInt(-1),in["target"].toInt(-1),in["cell"].toInt(-1)};
        if (!allowed(a,order)) return false;
        orders.append(order);
    }
    locked|=1<<seat;
    if (allIn(a)) resolve(a);
    return true;
}

// The bot only uses public damage, its own side's probes and its own ships.
Convoy::Order Convoy::automatic(Arcade& a, int s, bool spotter) const {
    const auto profile=a.profile(s);
    const auto& own=fleets[s];
    // Cover a damaged ally where a follow-up is likely, including their last section.
    if (!spotter && own.has(Escort)) {
        const bool routine = a.roll(profile.style==BotProfile::Cautious ? 3 : 7)==0;
        Order cover{s,Escort,-1,-1};
        int risk=0;
        for (int t=0;t<a.capacity;++t) {
            const auto& ally=fleets[t];
            if (a.sides[t]!=a.sides[s] || ally.hp==7 || !ally.hp) continue;
            if (!routine && ally.hp > 1) continue;
            for (auto ship:ally.ships) for (int j=0;j<ship.length();++j) {
                const int p=ship.cell+j*ship.step;
                if (!ally.open(p)) continue;
                Order shield{s,Escort,t,p};
                if (!allowed(a,shield)) continue;
                // The last deck outranks even a cluster of recent hits.
                int value=ally.hp == 1 ? 40 : 8-ally.hp;
                cross(p,[&](int q){ if (ally.marks[q]=='2' || ally.marks[q]=='3') value+=6; });
                if (value>risk) {risk=value; cover=shield;}
            }
        }
        if (risk) return cover;
    }
    if (!spotter && profile.style!=BotProfile::Bold && own.has(Decoy) && a.roll(8)==0) {
        // A lure covers a five-by-five square. Prefer the largest group of live decks.
        Order lure{s,Decoy,s,-1};
        int best=0;
        for (int p=0;p<81;++p) {
            if (!own.open(p)) continue;
            int covered=0;
            for (auto ship:own.ships) for (int j=0;j<ship.length();++j) {
                const int q=ship.cell+j*ship.step;
                if (own.open(q) && distance(p,q)<=2) ++covered;
            }
            if (covered>best && allowed(a,{s,Decoy,s,p})) {best=covered; lure.cell=p;}
        }
        if (best) return lure;
    }
    const bool scan=spotter || (own.has(Sonar) && !contactActive(a,s) && a.roll(profile.style==BotProfile::Bold ? 9 : 4)==0);
    int best=std::numeric_limits<int>::min();
    Order choice{s,Fire,-1,-1};
    for (int t=0;t<a.capacity;++t) {
        const auto& f=fleets[t];
        if (!f.hp || a.sides[t]==a.sides[s]) continue;
        const int covered=int(std::count_if(orders.begin(),orders.end(),[&](Order o){
            return o.target==t && o.kind==Fire;
        }));
        // Only one contact per team. A zero return rules out every intact
        // deck in the cross, even when old hits surround its centre.
        const auto echo=std::find_if(scans.cbegin(),scans.cend(),[&](const Echo& e){
            return e.target==t && a.sides[e.seat]==a.sides[s];
        });
        for (int p=0;p<81;++p) {
            Order cmd{s,scan ? Sonar : Fire,t,p};
            if (!allowed(a,cmd)) continue;
            const bool scanned=!scan && echo!=scans.cend() && within(p,echo->cell);
            if (scanned && !echo->count) continue;
            int value=a.roll(12-3*profile.skill)-covered*10;
            cross(p,[&](int q){
                if (f.open(q)) value+=scan ? 4 : 1;
                if (scan && f.marks[q]=='3') value+=16;
                if (!scan && f.marks[q]=='2') value+=10+profile.skill*2;
                if (!scan && f.marks[q]=='3') value+=15;
            });
            if (!scan) {
                for (auto o:orders)
                    if (o.kind==Sonar && o.target==t && within(p,o.cell)) value+=25;
                if (scanned) value+=25;
            }
            if (value>best) { best=value; choice=cmd; }
        }
    }
    return choice;
}

void Convoy::openWave(Arcade& a) {
    ++wave;
    seconds=a.humans>1 ? 35 : 0;
    scans.removeIf([&](Echo e){return wave>e.wave+1 || !fleets[e.target].hp;});
    // A captain who chose sonar keeps first refusal. Without a human
    // operator, a permanent bot can commit its scan before the team aims.
    for(int side=0;side<2;++side) {
        int spotter=-1;
        bool needsScan=false;
        for(int i=0;i<a.capacity;++i) {
            if(a.sides[i]!=side || !fleets[i].hp) continue;
            if(!a.bot(i)) {
                if(fleets[i].has(Sonar)) {needsScan=false;break;}
                needsScan=true;
            } else if(a.bot(i) && fleets[i].has(Sonar)) spotter=i;
        }
        if(!needsScan || spotter<0 || contactActive(a,spotter)) continue;
        const auto cmd=automatic(a,spotter,true);
        if(cmd.target>=0) orders.append(cmd);
    }
}

void Convoy::resolve(Arcade& a) {
    locked=0;
    seconds=0;
    if (!wave) {
        openWave(a);
        return;
    }
    for (int offset=0;offset<a.capacity;++offset) {
        const int i=(offset+wave)%a.capacity;
        if (!fleets[i].hp || std::any_of(orders.begin(),orders.end(),[i](Order o){return o.seat==i;})) continue;
        const auto cmd=automatic(a,i);
        if (cmd.target>=0) orders.append(cmd);
    }
    // Rotate collision priority each round. Arrival order and latency do not decide credit.
    std::sort(orders.begin(),orders.end(),[&](Order x,Order y) {
        return (x.seat+wave)%a.capacity < (y.seat+wave)%a.capacity;
    });
    volley.clear();
    for (auto cmd:orders) {
        auto& f=fleets[cmd.seat];
        if (cmd.kind==Fire) {
            // Reserve every projectile before damage. Even the last ship can return fire.
            for (const auto& ship:f.ships) if (f.afloat(ship)) {
                volley.append(Shot{cmd.seat,cmd.target,cmd.cell,ship.cell+ship.step});
                break;
            }
        } else {
            f.spend(cmd.kind);
            if (cmd.kind==Sonar) {
                scans.append({cmd.seat,cmd.target,cmd.cell,0,wave});
            } else buoys.append(cmd);
        }
    }
    orders.clear();
    for (auto& shot:volley) {
        const int from=shot.from, target=shot.target;
        int cell=shot.cell;
        auto& f=fleets[target];
        auto& source=fleets[from];
        const auto occupied=[&](int p){
            return f.open(p) && std::any_of(f.ships.cbegin(),f.ships.cend(),[&](Ship ship){return ship.covers(p);});
        };
        // One ally can use a fix. Never redirect onto another commander's reserved target.
        auto lock=std::find_if(scans.begin(),scans.end(),[&](Echo e){
            return !e.guided && e.seat!=from && e.target==target && within(cell,e.cell);
        });
        if (lock!=scans.end()) {
            if (!occupied(cell)) cross(lock->cell,[&](int q){
                if (!occupied(q) || occupied(cell)) return;
                for (const auto& v:volley) if (v.target==target && v.cell==q) return;
                cell=q;
            });
            // A miss with only reserved contacts leaves the fix for the reserved shot.
            lock->guided=occupied(cell);
        }
        auto guard=std::find_if(buoys.begin(),buoys.end(),[&](Order b){
            return b.target==target && distance(b.cell,cell)<=(b.kind==Decoy?2:1);
        });
        if (guard!=buoys.end()) {
            shot.result=guard->kind==Escort?3:4;
            shot.defender=guard->seat;
            shot.device=guard->cell;
            if (guard->kind==Decoy) shot.cell=guard->cell;
            ++fleets[guard->seat].saves;
            a.scores[guard->seat]+=2;
            buoys.erase(guard);
        } else {
            shot.cell=cell;
            f.marks[cell]='1';
            for (auto ship:f.ships) if (ship.covers(cell)) {
                f.marks[cell]='2';
                --f.hp;
                ++source.hits;
                a.scores[from]+=2;
                shot.result=1;
                if (!f.afloat(ship)) {
                    ++source.sinks;
                    ++a.scores[from];
                    shot.result=2;
                }
                if (lock!=scans.end()) {
                    shot.spotter=lock->seat;
                    ++fleets[lock->seat].assists;
                    ++a.scores[lock->seat];
                }
                break;
            }
            // A cold miss rules out its orthogonal neighbours. A warm wake
            // only says "nearby", never which direction or how many contacts.
            if (shot.result==0) {
                bool near=false;
                cross(cell,[&](int q){near|=occupied(q);});
                if (near) f.marks[cell]='3';
                else cross(cell,[&](int q){if (f.open(q)) f.marks[q]='1';});
            }
        }
        if (shot.result==1 || shot.result==2) cross(cell,[&](int q){
            if (f.marks[q]!='3') return;
            bool near=false;
            cross(q,[&](int p){near|=occupied(p);});
            if (!near) f.marks[q]='1';
        });
    }
    for (auto& e:scans) {
        const auto& f=fleets[e.target];
        e.count=0;
        cross(e.cell,[&](int p){
            if (f.open(p)) for (auto ship:f.ships) e.count+=ship.covers(p);
        });
        for (auto b:buoys)
            if (b.kind==Decoy && b.target==e.target && within(e.cell,b.cell)) ++e.count;
    }
    int alive=0;
    for (int i=0;i<a.capacity;++i) if (fleets[i].hp) alive|=1<<a.sides[i];
    if (alive!=3) {
        a.finished=true;
        if (alive) a.winner=a.sides.indexOf(alive-1);
    }
    // Reserve one local replay window, without per-shot network updates.
    // 600 ms between launches, then 1.6 seconds for the last flight and wake.
    delay=(1600+600*std::max(0,int(volley.size())-1)+999)/1000;
}

bool Convoy::tick(Arcade& a) {
    if (delay) {
        if (--delay) return false;
        openWave(a);
        return true;
    }
    if (allIn(a) || (seconds && --seconds==0)) {
        resolve(a);
        return true;
    }
    return seconds<=10 || seconds%5==0;
}

QJsonObject Convoy::view(const Arcade& a,int seat) const {
    const auto ally=[&](int who){return a.sides[seat]==a.sides[who];};
    QJsonArray coast,marks,ships,stats,plans,devices,echoes,ammo,shots;
    int ready=0;
    for (int i=0;i<a.capacity;++i) {
        const auto& f=fleets[i];
        QJsonArray rows,line;
        for (int mask:f.water) rows.append(mask);
        coast.append(rows);
        marks.append(f.marks);
        stats.append(ally(i) || a.finished ? QJsonArray{f.hp,f.hits,f.sinks,f.assists,f.saves}
                                            : QJsonArray{f.hp,0,0,0,0});
        if (ally(i)) {
            for (auto ship:f.ships) line.append(QJsonArray{ship.kind,ship.cell,ship.step,ship.module,ship.uses});
            if ((locked & (1<<i)) || a.bot(i)) ready|=1<<i;
        }
        ships.append(line);
    }
    for (int kind=Fire;kind<=Decoy;++kind)
        ammo.append(fleets[seat].ammo(kind));
    for (auto o:orders) if (ally(o.seat)) plans.append(row(o));
    for (auto b:buoys) if (ally(b.seat)) devices.append(row(b));
    for (auto e:scans) if (ally(e.seat)) echoes.append(QJsonArray{e.seat,e.target,e.cell,e.count,int(!e.guided)});
    // The host resolves shots in seat order. Never let the received row order
    // (before or after a known ally) reveal the seat behind an incoming shot.
    QVector<Shot> incoming;
    for (const auto& shot:volley) {
        if (!ally(shot.from)) {
            incoming.append(shot);
            continue;
        }
        QJsonArray launch{shot.from,shot.target,shot.cell,shot.result,shot.launch};
        if (shot.spotter>=0) launch.append(shot.spotter);
        shots.append(launch);
    }
    std::sort(incoming.begin(),incoming.end(),[](const auto& x,const auto& y) {
        return x.target==y.target ? x.cell<y.cell : x.target<y.target;
    });
    QJsonArray covers;
    for (const auto& shot:incoming) {
        // Use the recipient's playback order, never the host's seat order.
        if (delay && shot.defender>=0)
            covers.append(QJsonArray{int(shots.size()),shot.defender,shot.device});
        shots.append(QJsonArray{-1,shot.target,shot.cell,shot.result,-1});
    }
    QJsonObject view{{"water",coast},{"marks",marks},{"fleets",ships},{"stats",stats},{"charges",ammo},
            {"ready",ready},{"wave",wave},{"orders",plans},{"buoys",devices},{"echoes",echoes},
            {"volley",shots},{"resolving",delay>0},{"left",seconds}};
    if (!covers.isEmpty()) view.insert("covers",covers);
    return view;
}

bool Convoy::valid(const QJsonObject& d,int n) {
    auto number=[](QJsonValue v,int hi){const int i=v.toInt(-1);return i>=0 && i<=hi;};
    if (!number(d["wave"],10000) || !number(d["left"],60) || !d["resolving"].isBool() ||
        !number(d["ready"],(1<<n)-1) || d["charges"].toArray().size()!=4) return false;
    int remaining = 7;
    for (auto v:d["charges"].toArray()) {
        if (!number(v,remaining)) return false;
        remaining -= v.toInt();
    }
    for (auto key:{"water","fleets","marks","stats"}) if (d[key].toArray().size()!=n) return false;
    for (int i=0;i<n;++i) {
        Fleet f;
        const auto water=d["water"].toArray()[i].toArray(), line=d["fleets"].toArray()[i].toArray(),
                   stats=d["stats"].toArray()[i].toArray();
        const auto marks=d["marks"].toArray()[i].toString();
        if (water.size()!=9 || marks.size()!=81 || stats.size()!=5 || !number(stats[0],7) ||
            stats[0].toInt()!=7-marks.count('2') || !d["fleets"].toArray()[i].isArray() ||
            (!line.isEmpty() && line.size()!=3)) return false;
        for (auto v:stats) if (!number(v,1000)) return false;
        for (int y=0;y<9;++y) {
            if (!number(water[y],511)) return false;
            f.water[y]=water[y].toInt();
        }
        for (int p=0;p<81;++p)
            if (marks[p]!='0' && (!f.sea(p) || (marks[p]!='1' && marks[p]!='2' && marks[p]!='3'))) return false;
        for (auto v:line) {
            const auto r=v.toArray();
            if (r.size()!=5 || !number(r[0],3) || !number(r[1],80) || (r[2]!=1 && r[2]!=9) ||
                !number(r[3],3) || r[3]==0 || !number(r[4],r[0]==Fire ? 3 : 2)) return false;
            Ship ship{r[0].toInt(),r[1].toInt(),r[2].toInt(),r[3].toInt(),r[4].toInt()};
            if (!f.fits(ship,-1)) return false;
            f.ships.append(ship);
        }
    }
    const auto rows=[&](const char* key,int limit,std::initializer_list<int> bounds){
        if (!d[key].isArray() || d[key].toArray().size()>limit) return false;
        for (auto v:d[key].toArray()) {
            const auto r=v.toArray();
            if (r.size()!=int(bounds.size())) return false;
            int k=0;
            for (int max:bounds) if (!number(r[k++],max)) return false;
        }
        return true;
    };
    const auto visible=[&](int i){return !d["fleets"].toArray()[i].toArray().isEmpty();};
    if (!d["volley"].isArray() || d["volley"].toArray().size()>n) return false;
    for (auto v:d["volley"].toArray()) {
        const auto shot=v.toArray();
        if ((shot.size()!=5 && shot.size()!=6) || !number(shot[1],n-1) || !number(shot[2],80) || !number(shot[3],4)) return false;
        if (visible(shot[1].toInt())) {
            if (shot[0]!=-1 || shot[4]!=-1 || shot.size()!=5) return false;
        } else if (!number(shot[0],n-1) || !visible(shot[0].toInt()) || !number(shot[4],80)) return false;
        if (shot.size()==6 && ((shot[3]!=1 && shot[3]!=2) || !number(shot[5],n-1) ||
            !visible(shot[5].toInt()) || shot[5]==shot[0])) return false;
    }
    if (d.contains("covers")) {
        const auto shots=d["volley"].toArray();
        if (!d["resolving"].toBool() || !rows("covers",n,{int(shots.size())-1,n-1,80})) return false;
        int seen=0;
        for (auto v:d["covers"].toArray()) {
            const auto cover=v.toArray();
            const int index=cover[0].toInt(), cell=cover[2].toInt();
            const auto shot=shots[index].toArray();
            if ((seen & (1<<index)) || !visible(cover[1].toInt()) || shot[0]!=-1 ||
                (shot[3]!=3 && shot[3]!=4) || (shot[3]==4 && shot[2]!=cell)) return false;
            const auto water=d["water"].toArray()[shot[1].toInt()].toArray();
            if (!(water[cell/9].toInt() & (1<<(cell%9)))) return false;
            seen|=1<<index;
        }
    }
    if (!rows("orders",n,{n-1,3,n-1,80}) || !rows("buoys",4*n,{n-1,3,n-1,80}) ||
        !rows("echoes",1,{n-1,n-1,80,5,1})) return false;
    for (auto v:d["echoes"].toArray()) {
        auto echo=v.toArray();
        if (!visible(echo[0].toInt()) || visible(echo[1].toInt())) return false;
    }
    return true;
}
