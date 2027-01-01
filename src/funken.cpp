#include "arcade.hpp"
#include <algorithm>
#include <array>
#include <limits>

namespace {
using Game = Arcade::Funken;
using Tile = Game::Tile;
constexpr int N = Game::width, cells = N * N;
constexpr int dx[] = {0, 1, 0, -1}, dy[] = {-1, 0, 1, 0};
int indexOf(int x, int y) { return x < 0 || y < 0 || x >= N || y >= N ? -1 : y * N + x; }
int adjacent(int cell, int d) { return indexOf(cell % N + dx[d], cell / N + dy[d]); }
int rotated(int mask, int r) { return ((mask << r) | (mask >> (4-r))) & 15; }
bool path(int terrain) { return terrain == 5 || terrain == 6; }
int moveLimit(int n) { constexpr int limits[] = {48,48,72,72,95,96,119,120}; return limits[n-1]; }

QVector<QPair<int,int>> hand(quint32 seed, int move) {
    std::array<int,9> types{0,1,2,3,4,5,6,7,8};
    QRandomGenerator rng(BotProfile::mix(seed ^ (quint32(move) * 0x85ebca6bu) ^ 0xb71e93d5u));
    for (int i=8;i>0;--i) std::swap(types[i],types[rng.bounded(i+1)]);
    QVector<QPair<int,int>> result;
    for (int i=0;i<3;++i) {
        const int shape[] = {1,10,3,11,15};
        const int terrain=types[i], mask=path(terrain) ? shape[rng.bounded(5)] : 0;
        result.append({terrain,mask});
    }
    return result;
}
// A road also carries a village, a river also carries farmland. Their votes
// never mix. Only the original choice (0, 1 or 2) travels with a new tile.
int feature(int terrain,int layer) { return !layer ? terrain : terrain==5 ? 4 : 3; }
// A castle accepts either route as a terminus. Every other edge is land,
// road or water. Never point two different routes into the same empty cell.
struct Site {
    int cell, contacts=0, land=0, required=0, route=0, noRoad=0, noRiver=0;
    bool fits(int type,int mask) const {
        return contacts && !(mask&land) && (mask&required)==required &&
               (!required || type==route) && !(mask&(type==5?noRoad:noRiver));
    }
    int rotations(int type,int mask) const {
        if(!mask || mask==15) return fits(type,mask)?15:0;
        int result=0;
        for(int r=0;r<4;++r) if(fits(type,rotated(mask,r))) result|=1<<r;
        return result;
    }
};
struct District {
    int size=1, open=0;
    std::array<int,8> votes{};
    int owners() const {
        int mask=0,best=0;
        for(int s=0;s<8;++s) if(votes[s] && votes[s]>=best) {
            if(votes[s]>best) {best=votes[s];mask=0;}
            mask|=1<<s;
        }
        return mask;
    }
    bool closed() const { return !open; }
    int points(int terrain) const {
        return terrain==Game::castle ? 0 : size*(closed() && !path(terrain) ? 2 : 1);
    }
};

// Replay only the placements. A turn touches at most four neighbours with
// two features each. Re-score each affected root exactly once, including
// another player's district enclosed by the new tile.
struct Map {
    std::array<int,cells> at;
    std::array<int,256> parent{};
    std::array<District,256> districts;
    std::array<int,8> free,score{},pending{};
    int total(int seat,bool final) const { return score[seat]+(final ? pending[seat] : 0); }
    int complete=0;
    bool valid=true;
    int root(int i) const {
        while(i!=parent[i]) i=parent[i];
        return i;
    }
    int activeGuard(const Tile& t,int i) const {
        return t.guard && !districts[root(2*i+int(t.guard==2))].closed() ? t.guard : 0;
    }
    Site site(const QVector<Tile>& board,int cell) const {
        Site spot{cell};
        if(cell<0 || at[cell]!=-1) return spot;
        for(int d=0;d<4;++d) {
            const int n=adjacent(cell,d),bit=1<<d;
            if(n<0) {spot.land|=bit; continue;}
            if(at[n]<0) {
                for(int e=0;e<4;++e) {
                    const int far=adjacent(n,e);
                    if(far<0 || at[far]<0) continue;
                    const auto& t=board[at[far]];
                    if(!(t.mask&(1<<((e+2)%4)))) continue;
                    if(t.terrain==5)spot.noRiver|=bit;
                    if(t.terrain==6)spot.noRoad|=bit;
                }
                continue;
            }
            spot.contacts|=bit;
            const auto& t=board[at[n]];
            if(t.terrain==Game::castle) continue;
            if(t.mask&(1<<((d+2)%4))) {
                if(spot.route && spot.route!=t.terrain) return Site{cell};
                spot.required|=bit;spot.route=t.terrain;
            } else spot.land|=bit;
        }
        return spot;
    }
    QVector<Site> frontier(const QVector<Tile>& board) const {
        QVector<Site> sites;
        std::array<bool,cells> seen{};
        for(const auto& t:board) for(int d=0;d<4;++d) {
            const int n=adjacent(indexOf(t.x,t.y),d);
            if(n<0 || at[n]>=0 || seen[n])continue;
            seen[n]=true;
            sites.append(site(board,n));
        }
        return sites;
    }
    explicit Map(const QVector<Tile>& board) {
        at.fill(-1);free.fill(5);
        for(int i=0;i<board.size();++i) if(!add(board,i,board[i],board[i].guard)) {valid=false;break;}
    }
    struct Options { int allowed=0, guard=0, connections=0; };
    bool add(const QVector<Tile>& board,int i,const Tile& t,int choice,Options* out=nullptr) {
        const int cell=indexOf(t.x,t.y),start=i*2;
        if(i>=128 || cell<0 || at[cell]!=-1 || choice< -1 || choice>2) return false;
        if(t.terrain==Game::castle) {
            if(t.mask!=15 || choice) return false;
            parent[start]=start;
            districts[start].votes[t.seat]=1;
            districts[start].open=1;
            at[cell]=i;
            return true;
        }
        if(path(t.terrain)!=(t.mask!=0) || !site(board,cell).fits(t.terrain,t.mask)) return false;
        const int layers=1+int(path(t.terrain));
        std::array<int,10> touched{};
        int count=0,connections=0;
        auto account=[&](int k,int type,int sign) {
            const auto& region=districts[k];
            const int owners=region.owners(),points=region.points(type);
            for(int s=0;s<8;++s) if(owners&(1<<s)) (region.closed()?score:pending)[s]+=sign*points;
        };
        for(int l=0;l<layers;++l) {
            parent[start+l]=start+l;
            touched[count++]=start+l;
        }
        for(int d=0;d<4;++d) {
            const int n=adjacent(cell,d);
            if(n<0) continue;
            const bool exit=t.mask&(1<<d);
            if(at[n]<0) {
                if(!path(t.terrain) || exit) ++districts[start].open;
                if(layers==2) ++districts[start+1].open;
                continue;
            }
            const int j=at[n];
            const auto& other=board[j];
            if(other.terrain==Game::castle) {
                if(exit) connections|=1<<d;
                continue;
            }
            for(int side=0;side<=int(path(other.terrain));++side) {
                const int type=feature(other.terrain,side);
                if(path(type) && !exit) continue;
                const int prev=root(2*j+side);
                auto& from=districts[prev];
                if(prev<start && std::find(touched.begin(),touched.begin()+count,prev)==touched.begin()+count) {
                    if(from.closed()) continue;
                    account(prev,type,-1);
                    touched[count++]=prev;
                }
                --from.open;
                const int dest=start+int(layers==2 && !path(type));
                if(feature(t.terrain,dest-start)!=type || (exit && !path(type))) continue;
                connections|=1<<d;
                if(prev==dest) continue;
                auto& into=districts[dest];
                into.size+=from.size;into.open+=from.open;
                for(int s=0;s<8;++s) into.votes[s]+=from.votes[s];
                parent[prev]=dest;
            }
        }
        int allowed=0;
        for(int l=0;l<layers;++l)
            if(free[t.seat] && !districts[start+l].owners()) allowed|=1<<l;
        if(choice<0) choice=(allowed&1)?1:(allowed&2)?2:0;
        if(choice && !(allowed&choice)) return false;
        if(out) *out={allowed,choice,connections};
        if(choice) {
            ++districts[start+choice-1].votes[t.seat];
            --free[t.seat];
        }
        for(int k=0;k<count;++k) {
            const int key=touched[k];
            if(parent[key]!=key)continue;
            const auto& region=districts[key];
            account(key,feature(key>=start?t.terrain:board[key/2].terrain,key%2),1);
            if(region.closed()) {
                ++complete;
                for(int s=0;s<8;++s) free[s]+=region.votes[s];
            }
        }
        at[cell]=i;
        return true;
    }
    // Selection and placement use the same connected component. A gap is an
    // unoccupied neighbour that still counts towards closing this feature.
    QJsonObject describe(const QVector<Tile>& board,int i,int layer,int seats) const {
        const int type=feature(board[i].terrain,layer),id=root(2*i+layer);
        const auto& district=districts[id];
        const int owners=district.owners();
        QJsonArray leaders,votes,members,gaps;
        for(int s=0;s<seats;++s) {
            votes.append(district.votes[s]);
            if(owners&(1<<s)) leaders.append(s);
        }
        for(int j=0;j<board.size();++j) {
            const auto& tile=board[j];
            if(root(2*j)!=id && !(path(tile.terrain) && root(2*j+1)==id)) continue;
            const int cell=indexOf(tile.x,tile.y);
            int mask=0;
            if(type!=Game::castle && !district.closed()) for(int d=0;d<4;++d) {
                const int next=adjacent(cell,d);
                if(next>=0 && at[next]<0 && (!path(type) || (tile.mask&(1<<d)))) mask|=1<<d;
            }
            members.append(cell);
            gaps.append(mask);
        }
        return {{"terrain",type},{"owners",owners},{"leaders",leaders},{"votes",votes},
                {"cells",members},{"gaps",gaps},{"closed",district.closed()},
                {"open",district.closed() || type==Game::castle?0:district.open},
                {"field",district.points(type)/district.size},{"region",district.points(type)}};
    }
    // When guards run low, cap a route or surround land instead of extending
    // an already long district indefinitely. A tip never spends a guard.
    struct Extension { int type=-1,mask=0,cell=-1; };
    Extension extension(const QVector<Tile>& board,int seat,const QVector<Site>& sites) const {
        Extension best;
        if(free[seat]>2) return best;
        int fewest=std::numeric_limits<int>::max();
        for(const auto& spot:sites) for(int d=0;d<4;++d) {
            if(!(spot.contacts&(1<<d))) continue;
            const int j=at[adjacent(spot.cell,d)];
            const auto& tile=board[j];
            if(tile.terrain==Game::castle) continue;
            for(int l=0;l<=int(path(tile.terrain));++l) {
                const auto& region=districts[root(2*j+l)];
                const int type=feature(tile.terrain,l);
                if(!region.votes[seat] || region.closed() || region.open>=fewest ||
                   (path(type) && !(spot.required&(1<<d))))continue;
                const int kind=spot.route?spot.route:(type==0?1:0);
                if(!spot.fits(kind,spot.required))continue;
                best={kind,spot.required,spot.cell};
                fewest=region.open;
            }
        }
        return best;
    }
};
QVector<Tile> readBoard(const QJsonArray& rows, int seats) {
    if (seats<1 || seats>8 || rows.size()<seats || rows.size()>128) return {};
    QVector<Tile> board;
    board.reserve(rows.size()+1);
    std::array<bool,cells> seen{};
    for (auto v:rows) {
        const auto r=v.toArray();
        if (r.size()!=6) return {};
        const int x=r[0].toInt(-1),y=r[1].toInt(-1),t=r[2].toInt(-1),m=r[3].toInt(-1),s=r[4].toInt(-1);
        const int cell=indexOf(x,y);
        if (cell<0 || seen[cell] || t<0 || t>Game::castle || m<0 || m>15 || s<0 || s>=seats) return {};
        const int guard=r[5].toInt(-1);
        if(guard<0 || guard>2) return {};
        seen[cell]=true; board.append({x,y,t,m,s,guard});
    }
    return board;
}

}

void Arcade::Funken::deal(Arcade& a) {
    board.clear(); moves=turn=0; limit=moveLimit(a.capacity);
    // Smaller tables meet sooner. The seeded rotation and shuffle distribute the
    // few lattice differences between seats over matches.
    const QVector<QVector<QPoint>> sites{
        {{0,0}}, {{0,-1},{0,1}}, {{0,-2},{2,1},{-2,1}},
        {{0,-2},{2,0},{0,2},{-2,0}},
        {{0,-4},{4,-1},{2,3},{-2,3},{-4,-1}},
        {{0,-4},{3,-2},{3,2},{0,4},{-3,2},{-3,-2}},
        {{0,-4},{3,-3},{4,1},{2,3},{-2,3},{-4,1},{-3,-3}},
        {{0,-4},{3,-3},{4,0},{3,3},{0,4},{-3,3},{-4,0},{-3,-3}}
    };
    auto positions=sites[a.capacity-1];
    const int rotation=a.roll(4), mirror=a.roll(2);
    for (int i=positions.size()-1;i>0;--i) std::swap(positions[i],positions[a.roll(i+1)]);
    for (int s=0;s<a.capacity;++s) {
        int x=positions[s].x()*(mirror?-1:1),y=positions[s].y();
        for (int r=0;r<rotation;++r) { const int old=x; x=-y; y=old; }
        board.append({center+x,center+y,castle,15,s});
    }
    offer=hand(a.botSeed,moves);
}
bool Arcade::Funken::act(Arcade& a, int seat, const QJsonObject& in) {
    if (a.finished || seat!=turn || in.size()!=5+int(in.contains("guard")) || in["op"]!="place") return false;
    auto integer=[&](const char* key,int hi) {
        const auto v=in.value(key); return v.isDouble() && v.toInt(-1)>=0 && v.toInt(-1)<=hi;
    };
    if (!integer("x",N-1) || !integer("y",N-1) || !integer("kind",2) || !integer("rotation",3)) return false;
    const int x=in["x"].toInt(),y=in["y"].toInt(),kind=in["kind"].toInt(),rotation=in["rotation"].toInt();
    if (in.contains("guard") && !integer("guard",2)) return false;
    const auto [terrain,mask]=offer[kind];
    Map result(board);
    Map::Options options;
    Tile tile{x,y,terrain,rotated(mask,rotation),seat};
    if(!result.add(board,board.size(),tile,in["guard"].toInt(-1),&options)) return false;
    tile.guard=options.guard;
    board.append(tile);
    ++moves; turn=moves%a.capacity;
    for(int s=0;s<a.capacity;++s) a.scores[s]=result.total(s,moves==limit);
    if (moves>=limit) { a.finished=true; a.winner=a.high(); }
    else {
        offer=hand(a.botSeed,moves);
        const auto sites=result.frontier(board);
        const auto tip=result.extension(board,turn,sites);
        if(tip.type>=0) {
            for(auto& card:offer) if(card.first==tip.type) {std::swap(card,offer.first());break;}
            offer[0]={tip.type,tip.mask};
        }
        // Keep a playable first card even if every exposed edge is a route.
        for(int k=0;k<offer.size();++k) {
            if(std::any_of(sites.begin(),sites.end(),[&](const Site& spot){
                return spot.rotations(offer[k].first,offer[k].second)!=0;
            })) {std::swap(offer[0],offer[k]);return true;}
        }
        const auto& gap=sites.first();
        const int kind=gap.route?gap.route:0;
        for(auto& card:offer) if(card.first==kind) {std::swap(card,offer.first());break;}
        offer[0]={kind,gap.required};
    }
    return true;
}
bool Arcade::Funken::tick(Arcade& a) {
    if (a.finished || !a.bot(turn)) return false;
    const Map before(board);
    const auto profile=a.profile(turn);
    const bool finalMove=moves+a.capacity>=limit;
    int best=std::numeric_limits<int>::min(), bestCell=-1,bestKind=0,bestRotation=0,bestGuard=0;
    for (const auto& spot:before.frontier(board)) {
        const int cell=spot.cell;
        for (int kind=0;kind<offer.size();++kind) {
            const auto [terrain,mask]=offer[kind];
            const int rotations=!mask || mask==15?1:mask==10 || mask==5?2:4;
            for (int r=0;r<rotations;++r) {
                const Tile tile{cell%N,cell/N,terrain,rotated(mask,r),turn};
                if(!spot.fits(terrain,tile.mask)) continue;
                // Evaluate the empty placement once. Claiming a vacant district
                // cannot affect another seat's score.
                auto after=before;
                Map::Options options;
                if(!after.add(board,board.size(),tile,0,&options)) continue;
                // All guard choices share the same position and opposing scores.
                int rival=0;
                for(int s=0;s<a.capacity;++s) if(s!=turn)
                    rival=std::max(rival,after.total(s,true)-(finalMove?0:before.total(s,true)));
                int position=-rival*4;
                // Prefer growing a region already backed by our guards.
                // A route has two independent regions, so evaluate both.
                for(int layer=0;layer<=int(path(terrain));++layer) {
                    const auto& region=after.districts[after.root(2*board.size()+layer)];
                    if(region.votes[turn] && region.size>1) {
                        const bool leading=region.owners()&(1<<turn);
                        position+=(leading?78:20)+std::min(region.size-1,5)*4
                               -std::max(0,region.open-5)*2;
                    }
                }
                // Neighbouring terrain makes a compact plan easier to continue.
                for(int d=0;d<4;++d) if(options.connections&(1<<d)) position+=5;
                // Break ties towards home instead of filling the first scanned row.
                const int distance=std::abs(tile.x-board[turn].x)+std::abs(tile.y-board[turn].y);
                position-=distance;
                if(profile.style==BotProfile::Bold && terrain>=7) position+=6;
                const quint32 noise=BotProfile::mix(a.botSeed ^ quint32(moves*7919+cell*41+kind*7+r));
                position+=int(noise % quint32(2+4*(2-profile.skill)));
                for(int guard=0;guard<=2;++guard) {
                    if(guard && !(options.allowed&guard)) continue;
                    int extra=0, stock=after.free[turn];
                    if(guard) {
                        const auto& district=after.districts[board.size()*2+guard-1];
                        extra=district.points(feature(terrain,guard-1));
                        if(!district.closed()) --stock;
                    }
                    const int gain=extra+after.total(turn,true)-before.total(turn,true);
                    int score=gain*12+position;
                    score+=(stock-before.free[turn])*(profile.style==BotProfile::Cautious?13:7);
                    if(!stock && before.free[turn] && !finalMove)
                        score-=profile.style==BotProfile::Bold?35:55;
                    // On this seat's last turn there is no future use for spare guards.
                    if(finalMove) score=gain-rival;
                    if(score>best) {
                        best=score;bestCell=cell;bestKind=kind;bestRotation=r;bestGuard=guard;
                    }
                }
            }
        }
    }
    if (bestCell<0) return false;
    // The bot goes through the same validation, scoring and turn transition.
    return act(a,turn,{{"op","place"},{"x",bestCell%N},{"y",bestCell/N},
                       {"kind",bestKind},{"rotation",bestRotation},{"guard",bestGuard}});
}
QJsonObject Arcade::Funken::view(const Arcade&, int) const {
    QJsonArray rows, cards;
    for(const auto& t:board) rows.append(QJsonArray{t.x,t.y,t.terrain,t.mask,t.seat,t.guard});
    for (auto [terrain,mask]:offer) cards.append(QJsonArray{terrain,mask});
    return {{"board",rows},{"offer",cards},{"moves",moves},{"limit",limit},{"turn",turn}};
}
QJsonObject Arcade::Funken::preview(const QJsonObject& data,int seats,int x,int y,int kind,int rotation,int guard) {
    if (seats<1 || seats>8) return {};
    const auto rows=data["board"].toArray(), cards=data["offer"].toArray();
    const int turn=data["turn"].toInt(-1);
    if (rows.size()<seats || rows.size()>128 || cards.size()!=3 || data["moves"].toInt()>=data["limit"].toInt()) return {};
    auto board=readBoard(rows,seats);
    if (board.isEmpty()) return {};
    QVector<QPair<int,int>> offer;
    for (auto v:cards) {
        const auto r=v.toArray(); if (r.size()!=2) return {};
        int t=r[0].toInt(-1),m=r[1].toInt(-1);
        if (t<0 || t>=castle || m<0 || m>15 || (path(t) ? m==0 : m!=0)) return {};
        offer.append({t,m});
    }
    if(turn<0 || turn>=seats || kind<0 || kind>=3 || rotation<0 || rotation>3) return {};
    Map after(board);
    if(!after.valid) return {};
    const auto before=after.score, reserve=after.free;
    // District ids may change on a merge. The occupied tile stays the same.
    QVector<int> occupied;
    for(int j=0;j<board.size();++j)
        if(after.activeGuard(board[j],j)) occupied.append(j);
    const auto [terrain,mask]=offer[kind];
    const Tile tile{x,y,terrain,rotated(mask,rotation),turn};
    Map::Options options;
    if(!after.add(board,board.size(),tile,guard,&options)) return {};
    const int i=board.size();
    board.append(tile);
    auto result=after.describe(board,i,options.guard==2 ? 1 : 0,seats);
    // A guard only changes the unoccupied feature it is placed on.
    // The last placement also settles all still open districts, exactly once.
    const bool final=data["moves"].toInt()+1==data["limit"].toInt();
    const int claimed=options.guard && (final || result["closed"].toBool()) ? result["region"].toInt() : 0;
    const int base=after.total(turn,final)-before[turn]-claimed;
    QJsonArray choices,deferred;
    for(int g=0;g<=2;++g) {
        if(g && !(options.allowed&g)) {
            choices.append(QJsonValue::Null);
            deferred.append(QJsonValue::Null);
            continue;
        }
        const auto& region=after.districts[2*i+(g==2)];
        const int extra=g ? region.points(feature(terrain,g-1)) : 0;
        const bool due=final || region.closed();
        choices.append(base+(due ? extra : 0));
        deferred.append(due ? 0 : extra);
    }
    result["choices"]=choices;
    result["deferred"]=deferred;
    result["points"]=choices.at(options.guard);
    result["returned"]=after.free[turn]-reserve[turn]+int(options.guard!=0);
    // A closure can pay a neighbour or return a minority guard without scoring.
    // Preview only public consequences, locally, from the same placement.
    QJsonObject others;
    for(int s=0;s<seats;++s) {
        if(s==turn) continue;
        const int points=after.total(s,final)-before[s], returned=after.free[s]-reserve[s];
        if(points || returned) others.insert(QString::number(s),QJsonObject{{"points",points},{"returned",returned}});
    }
    result["others"]=others;
    QJsonArray returning;
    for(int j:occupied)
        if(!after.activeGuard(board[j],j)) returning.append(j);
    result["returning"]=returning;
    result["allowed"]=options.allowed;
    result["guard"]=options.guard;
    return result;
}
QJsonObject Arcade::Funken::map(const QJsonObject& data,int seats) {
    const auto board=readBoard(data["board"].toArray(),seats);
    const Map state(board);
    if(board.isEmpty() || !state.valid) return {};
    QJsonArray rows,stock,pending;
    for(int s=0;s<seats;++s) {
        stock.append(state.free[s]);
        pending.append(state.pending[s]);
    }
    for(int i=0;i<board.size();++i) {
        const auto& t=board[i];
        const auto& primary=state.districts[state.root(2*i)];
        const bool pair=path(t.terrain);
        const auto& secondary=state.districts[state.root(2*i+int(pair))];
        const int guard=state.activeGuard(t,i);
        rows.append(QJsonArray{t.x,t.y,t.terrain,t.mask,t.seat,primary.owners(),guard,
                               pair?secondary.owners():0,primary.closed(),pair && secondary.closed(),
                               state.root(2*i),pair?state.root(2*i+1):-1});
    }
    const int seat=data["turn"].toInt(-1);
    QJsonArray hint, options;
    const auto cards=data["offer"].toArray();
    if(seat>=0 && seat<seats && cards.size()==3 && data["moves"].toInt()<data["limit"].toInt()) {
        const auto sites=state.frontier(board);
        const auto tip=state.extension(board,seat,sites);
        if(tip.type>=0 && cards[0].toArray()==QJsonArray{tip.type,tip.mask}) hint={tip.cell%N,tip.cell/N,0};
        for(const auto& spot:sites) {
            int bits=0;
            for(int k=0;k<3;++k) {
                const auto card=cards[k].toArray();
                const int mask=card.at(1).toInt(-1);
                if(mask<0 || mask>15) return {};
                bits|=spot.rotations(card.at(0).toInt(),mask)<<(k*4);
            }
            if(bits) options.append(QJsonArray{spot.cell,bits});
        }
    }
    return {{"tiles",rows},{"free",stock},{"pending",pending},{"completed",state.complete},{"tip",hint},{"sites",options}};
}
QJsonObject Arcade::Funken::inspect(const QJsonObject& data,int seats,int x,int y) {
    const auto board=readBoard(data["board"].toArray(),seats);
    const int pos=indexOf(x,y);
    if(board.isEmpty() || pos<0) return {};
    const Map state(board);
    const int i=state.at[pos];
    if(!state.valid || i<0) return {};
    auto result=state.describe(board,i,0,seats);
    if(path(board[i].terrain)) result["other"]=state.describe(board,i,1,seats);
    return result;
}
bool Arcade::Funken::valid(const QJsonObject& state) {
    const auto data=state["data"].toObject();
    const auto players=state["players"].toArray();
    const int seats=state["capacity"].toInt();
    const bool finished=state["phase"]=="finished" && state["reason"]=="";
    if (seats<1 || seats>8 || players.size()!=seats) return false;
    const auto rows=data["board"].toArray(), cards=data["offer"].toArray();
    auto integer=[](QJsonValue v,int lo,int hi) {return v.isDouble() && v.toInt(lo-1)>=lo && v.toInt(lo-1)<=hi;};
    if (!integer(data["moves"],0,moveLimit(seats)) || data["limit"]!=moveLimit(seats) ||
        !integer(data["turn"],0,seats-1) || cards.size()!=3 ||
        rows.size()!=seats+data["moves"].toInt() || data["turn"].toInt()!=data["moves"].toInt()%seats ||
        finished != (data["moves"].toInt()==moveLimit(seats))) return false;
    const auto board=readBoard(rows,seats);
    if(board.isEmpty()) return false;
    for(int i=0;i<board.size();++i) {
        const auto& t=board[i];
        if((t.terrain==castle)!=(i<seats) || t.seat!=i%seats) return false;
    }
    const Map result(board);
    if(!result.valid) return false;
    QSet<int> types;
    for(auto v:cards) {
        const auto r=v.toArray();
        if(r.size()!=2 || !integer(r[0],0,8) || !integer(r[1],0,15)) return false;
        const int t=r[0].toInt(),m=r[1].toInt();
        if(types.contains(t) || (path(t)?!m:m!=0)) return false;
        types.insert(t);
    }
    int highest=-1;
    QString winner;
    for(int s=0;s<seats;++s) {
        const auto player=players[s].toObject();
        const int score=result.total(s,finished);
        if(player["score"]!=score) return false;
        if(score>highest) { highest=score; winner=player["id"].toString(); }
        else if(score==highest) winner.clear();
    }
    if(state["winner"]!=(finished ? winner : QString{})) return false;
    return true;
}
