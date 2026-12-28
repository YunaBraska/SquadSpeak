#include "frontier.hpp"
#include "building_cost.hpp"
#include "arcade.hpp"
#include <QVarLengthArray>
#include <algorithm>
#include <array>
#include <cmath>
#include <limits>

namespace {
struct Cost { int gold,wood,ticks; };
struct Building { Cost price, study; int hp, limit, requiresSite=-1; };
struct Fighter { Cost price; int hp, site, requiresSite, upgrade, power, cooldown; double speed, range; };
using F=Frontier;
// Building order determines the bit of its village-wide technology, never the trainee.
constexpr Building buildings[]={
    {{0,0,0},    {30,22,36},620,1},  // castle
    {{50,50,60}, {35,30,40},260,1},  // barracks
    {{40,40,70}, {35,30,40},225,1},  // stable
    {{12,32,50}, {32,24,32},170,2},  // mill
    {{35,45,64}, {40,35,40},215,3},  // tower
    {{45,45,48}, {32,35,38},180,1},  // sawmill
    {{42,32,64}, {52,35,44},240,1},  // forge
    {{54,38,76}, {48,30,40},185,1},  // sanctum
    {{50,58,80}, {50,48,45},235,1,F::Forge},
    {{85,85,90},   {},390,2}, // forward keep
    {{8,18,28},    {},270,10} // passable gate for allies
};
constexpr Fighter fighters[]={
    {{28,0,36},0,F::Castle,-1,F::Castle,0,0,0,0},
    {{42,0,44},92,F::Barracks,-1,F::Barracks,14,5,.31,1.38},
    {{56,8,54},76,F::Stable,-1,F::Stable,17,5,.40,1.38},
    {{35,4,48},57,F::Barracks,F::Sawmill,F::Sawmill,11,6,.31,3.8},
    {{36,16,64},58,F::Sanctum,-1,F::Sanctum,16,8,.28,3.4},
    {{30,18,60},55,F::Sanctum,-1,F::Sanctum,9,7,.31,3.1},
    {{48,42,80},105,F::Workshop,-1,F::Workshop,38,13,.19,4.8}
};
// Field doctrines share the draft. Each modifies a different combat decision.
constexpr int guardArmour=3, cavalryBonus=9, bowReach=1, blastRadius=2, healInterval=2, siegeBonus=18;
constexpr int specialistBonus[]={0,guardArmour,cavalryBonus,bowReach,blastRadius,healInterval,siegeBonus};
constexpr Cost repair{0,12,15};
constexpr int trainingSlots=3, woodBonus=2, mineLoads=160, treeLoads=90;
constexpr bool studied(int tech,int kind) {return (tech & (1<<kind))!=0;}
// A blockade leaves a small fallback income. The HUD projects exactly
// the same delivery as the host. Statue tribute is paid separately.
int yieldPerLoad(const F::Town& town,int resource,bool blocked,int sawmill) {
    const auto& route=town.haul[resource];
    if(route.resource<0 || blocked) return 2;
    const bool efficient=route.outpost || (resource==1 && route.hub==sawmill);
    return (studied(town.tech,F::Castle)?10:7)+(efficient?woodBonus:0);
}
bool recruitsFighters(int site) {
    return std::any_of(std::begin(fighters)+1,std::end(fighters),[site](auto f){return f.site==site;});
}
constexpr int maxJobSeconds=[] {
    int ticks=repair.ticks;
    for(const auto& b:buildings) ticks=std::max({ticks,b.price.ticks,b.study.ticks});
    for(const auto& f:fighters) ticks=std::max(ticks,f.price.ticks);
    return (ticks+4)/5;
}();
constexpr int cycle=25, workerOffset=7, capturePoints=40*100, repairAmount=105;
// Space behind the starting line belongs to the economy. Extra room here
// must not lengthen the opening race for the centre.
constexpr int rearMargin=9;
constexpr int mapSize(int seats) { return 2*rearMargin+std::max({21,11+3*seats,5*seats-9}); }
constexpr double statueRadius=2.2;
int rearStep(int cell,int width) {
    const int x=cell%width-width/2, y=cell/width-width/2;
    return std::abs(x)>=std::abs(y)?(x>0?1:-1):(y>0?width:-width);
}
constexpr int siteCount=std::size(buildings), unitCount=std::size(fighters);
constexpr int maxSites=[] { int total=0; for(auto b:buildings) total+=b.limit; return total; }();
constexpr int keepCapacity=20;
constexpr int maxPopulation=9+6*buildings[F::Mill].limit+keepCapacity*buildings[F::Keep].limit;
double distance(QPointF a,QPointF b) { return std::hypot(a.x()-b.x(),a.y()-b.y()); }
QJsonArray price(Cost cost) { return {cost.gold,cost.wood,cost.ticks}; }
}

QJsonObject Frontier::rules() {
    QJsonArray sites,train,hp,troopHp;
    for(const auto& b:buildings) {
        sites.append(QJsonObject{{"cost",price(b.price)},{"refund",QJsonArray{buildingRefund(b.price.gold),buildingRefund(b.price.wood)}},{"research",price(b.study)},{"max",b.limit},{"need",b.requiresSite}});
        hp.append(b.hp);
    }
    for(const auto& f:fighters) {
        train.append(QJsonObject{{"cost",price(f.price)},{"site",f.site},{"need",f.requiresSite},{"upgrade",f.upgrade},{"bonus",specialistBonus[train.size()]}});
        troopHp.append(f.hp);
    }
    return {{"keepCapacity",keepCapacity},{"trainingSlots",trainingSlots},{"woodBonus",woodBonus},{"build",sites},{"train",train},{"repair",price(repair)},{"capture",capturePoints},
            {"hp",hp},{"troopHp",troopHp},{"cycle",cycle},{"workerOffset",workerOffset},{"radius",statueRadius}};
}

void Frontier::setup(Arcade& a) {
    // The draft must not consume map, AI or combat rolls. Everyone gets the
    // same pairs in the same order, regardless of research order or joining time.
    QRandomGenerator draft(BotProfile::mix(a.botSeed ^ 0xc13fa9a9u));
    Arcade::shuffle(disciplines,draft);
    landscape=draft.bounded(3);
    width=height=mapSize(a.capacity);
    ground.fill('G',width*height);
    const int mid=width/2, flank=mid-rearMargin, pairs=a.capacity/2;
    monument=ground.size()/2;
    // Rotate the valley or the diagonal watershed as a whole. Every opposing
    // pair has identical roads, obstacles and resources under a half turn.
    const bool diagonal=a.roll(2), rotate=a.roll(2);
    const auto offset=[&](int x,int y){return rotate ? x*width-y : y*width+x;};
    const auto pair=[&](int delta,QChar tile){
        ground[monument+delta]=ground[monument-delta]=tile;
    };
    for(int cell=0;cell<monument;++cell) {
        const bool wooded=(cell%width && ground[cell-1]=='F') || (cell>=width && ground[cell-width]=='F');
        const int r=a.roll(100);
        pair(cell-monument,r<4?'M':r<(wooded?43:16)?'F':'G');
    }

    // One winding channel and two flanking crossings. A wide enough bed
    // keeps adjacent rows connected, including at a diagonal turn.
    const int crossing=8+a.roll(mid-10);
    int bend=0;
    for(int y=4;y<=mid;++y) {
        bend=std::clamp(bend+a.roll(3)-1,-2,2);
        if(y>=mid-2) bend=0;
        const int x=(diagonal?-y:0)+bend;
        for(int dx=-1;dx<=1;++dx)
            if(std::abs(x+dx)<=mid) pair(offset(x+dx,y),y==crossing?'B':'W');
    }
    // Four dry approaches to a clear island. The flanks bypass the island.
    const int bridge=a.roll(3)-1;
    for(int y=0;y<=5;++y) for(int x=-5;x<=5;++x) {
        const bool bank=std::max(std::abs(x),y)>=4;
        const bool deck=y>=4 ? x==bridge : y==(x>0?1:-1)*bridge;
        pair(offset(x,y),!bank?'G':deck?'B':'W');
    }

    // The dry centre, home clearings and bridge landings are shared by all
    // layouts. Higher banks leave passes. Wide deltas leave islands and fords.
    if(landscape) for(int y=8;y<mid-2;++y) {
        const int axis=diagonal?-y:0;
        if(std::abs(y-crossing)<=1 || (y+crossing)%7<2) continue;
        for(int bank:{-1,1}) {
            const int reach=landscape==1 ? 5 : 6;
            for(int d=3;d<=reach;++d) {
                const int x=axis+bank*d;
                if(std::abs(x)>=mid-1 || (landscape==1 && d==3)) continue;
                const int delta=offset(x,y);
                if(ground[monument+delta]=='B') continue;
                if(landscape==1) pair(delta,d==4?'R':'F');
                else pair(delta,d>=5 && (y+crossing)%7==4?'M':'W');
            }
        }
    }
    QVector<int> bases;
    for(int i=0;i<pairs;++i) {
        int x=-flank, y=pairs>4 ? (2*i+1-pairs)*flank/(pairs-1) : (2*i+1-pairs)*(pairs==4?5:6);
        if(diagonal) {
            // Distribute allies along an arc instead of a straight front.
            if(pairs>4) {
                // A symmetric fan. Keep the nine-cell starting clearings separate.
                const int rank=std::min(i,pairs-1-i);
                if(rank==2) {x=-17; y=-7; if(pairs==5) x=y=-12;}
                else y=flank-10-11*rank;
            } else if(pairs==1) x=y=-8;
            else if(pairs==2) y=-2;
            else if(pairs==3) {
                if(i==1) x=y=-9;
                else y=6;
            } else if(i==0 || i==3) y=8;
            else { x=-15; y=-4; }
            if(i>=pairs/2) std::swap(x,y);
        } else if(pairs>=3 && std::abs(y)<10) x+=2;
        const int home=offset(x,y);
        bases.append(monument+home);
        bases.append(monument-home);
        for(int dy=-4;dy<=4;++dy) for(int dx=-4;dx<=4;++dx) {
            const int d=home+dy*width+dx;
            if(ground[monument+d]!='W' && ground[monument+d]!='B') pair(d,'G');
        }
        const int mine=a.roll(3)-1,wood=a.roll(3)-1;
        pair(home+mine-3*width,'M');
        // A second seam is reachable without an outpost if the first is raided.
        pair(home+(mine>0?-2:2)-3*width,'M');
        for(int j=-1;j<=1;++j) pair(home+wood+j+3*width,'F');
        const int lake=home+offset(-2-a.roll(2),diagonal || y<0?-4:4);
        for(int j=-1;j<=1;++j) pair(lake+offset(j,0),'W');
        pair(lake+offset(0,diagonal || y<0?-1:1),'W');
    }
    // Reserve a mirrored fallback clearing at the edge of each castle's sight.
    // The scout still has to get there and a keep still costs full price.
    for(int i=0;i<bases.size();i+=2) {
        const int home=bases[i], back=rearStep(home,width);
        const int across=std::abs(back)==1?width:1;
        const int refuge=home-monument+6*back;
        for(int r=-1;r<=1;++r) for(int j=-1;j<=1;++j)
            pair(refuge+back*r+across*j,'G');
        pair(refuge+2*back+across,'M');
        pair(refuge+2*back-across,'F');
    }
    // Keep an exit on the far bank even when the channel bends into a landing.
    for (int i=6; i<=7; ++i) {
        pair(offset(bridge,i),'G');
        pair(offset(i,bridge),'G');
    }
    for (int s=0;s<a.capacity;++s) {
        const int base=bases[s];
        auto& t=towns.emplaceBack(base);
        const auto bot=a.profile(s);
        t.raid=(bot.style==BotProfile::Bold ? 185 : bot.style==BotProfile::Cautious ? 245 : 210)+a.roll(55);
        const int sign=s%2?-1:1;
        sites.append({s,Castle,base,buildings[Castle].hp});
        spawn(s,Soldier,base+sign);
        spawn(s,Knight,base+sign*(1-width));
    }
    // A coastal scout can see across a channel. Do not leave a buildable
    // islet that could later become a capital unreachable by land armies.
    auto& approach=towns.front().approach;
    approach=routesTo(towns.front().home);
    deposits.fill(0,ground.size());
    for(int i=0;i<ground.size();++i) {
        if(approach[i]<0 && !barrier(i)) ground[i]='W';
        deposits[i]=ground[i]=='M'?mineLoads:ground[i]=='F'?treeLoads:0;
    }
    for(int s=0;s<towns.size();++s) assignHaul(s);
    for (auto& mask:fog) mask.fill('?',ground.size());
    sight();
}

void Frontier::sight(int sides) {
    // Terrain uses ASCII tile codes. Lower-case tiles retain explored ground.
    // Work on contiguous rows and detach each mask only once per update.
    QChar* masks[2]={};
    const QChar* terrain=ground.constData();
    for(int side=0;side<2;++side) {
        if(!(sides & (1<<side))) continue;
        knownTerrain[side]={};
        auto* mask=masks[side]=fog[side].data();
        for(int i=0;i<ground.size();++i) {
            const auto code=mask[i].unicode();
            if(code>=u'A' && code<=u'Z') mask[i]=QChar(char16_t(code+u'a'-u'A'));
        }
    }
    const auto reveal=[&](int owner,int cell,int r){
        auto* mask=masks[owner%2];
        if(!mask) return;
        const int cx=cell%width, cy=cell/width;
        for(int y=std::max(0,cy-r);y<=std::min(cy+r,height-1);++y) {
            const int dy=y-cy, span=int(std::sqrt(r*r-dy*dy));
            const int start=y*width+std::max(0,cx-span);
            const int end=y*width+std::min(cx+span,width-1);
            std::copy_n(terrain+start,end-start+1,mask+start);
        }
    };
    for(const auto& b:sites) reveal(b.owner,b.cell,b.kind==Castle||b.kind==Keep||b.kind==Tower?6:3);
    for(const auto& u:troops) {
        const int radius=u.kind==Knight || u.kind==Catapult || u.kind==Archer ? 5 :
                         u.kind==Mage || u.kind==Healer ? 4 : 3;
        reveal(u.owner,cellAt(u.pos),radius);
    }
}

// One reverse search per destination, shared by everyone in the group.
// Normal orders use bridges. A deliberate crossing can use surveyed water,
// never ridges. Keep amphibious paths out of the cached dry castle approach.
QVector<int> Frontier::routesTo(int goal,int navalSide) const {
    const auto passable=[&](int at) {
        return !barrier(at) || (navalSide>=0 && ground[at]=='W' && fog[navalSide][at]!='?');
    };
    QVector<int> next(ground.size(),-1), cost(ground.size(),std::numeric_limits<int>::max());
    // A step costs at most one diagonal plus the water surcharge. Only
    // that many future distances can be pending at once (Dial's algorithm).
    constexpr int straight=10, diagonalCost=14, water=5, window=diagonalCost+water+1;
    std::array<QVarLengthArray<int,64>,window> pending;
    cost[goal]=0;
    next[goal]=goal;
    pending[0].append(goal);
    int d=0, last=0;
    while(d<=last) {
        auto& current=pending[d%window];
        if(current.isEmpty()) { ++d; continue; }
        const int cell=current.back();
        current.pop_back();
        if(d!=cost[cell]) continue;
        for(int dy=-1;dy<=1;++dy) for(int dx=-1;dx<=1;++dx) {
            const int x=cell%width+dx, n=cell+dy*width+dx;
            if(x<0 || x>=width || n<0 || n>=ground.size() || !passable(n)) continue;
            const bool diagonal=dx && dy;
            const int value=d+(diagonal?diagonalCost:straight)+(ground[n]=='W'?water:0);
            if(value>cost[n]) continue;
            if(diagonal && (!passable(cell+dx) || !passable(cell+dy*width))) continue;
            // Equal routes keep the first predecessor by distance, then index.
            if(value==cost[n]) {
                if(d==cost[next[n]] && cell<next[n]) next[n]=cell;
                continue;
            }
            cost[n]=value;
            next[n]=cell;
            pending[value%window].append(n);
            last=std::max(last,value);
        }
    }
    return next;
}

bool Frontier::direct(Troop& u,int goal,const QVector<int>& next) const {
    int cell=cellAt(u.pos);
    if(next[cell]<0) return false;
    u.route.clear();
    u.guarding=false;
    // A changed order can arrive between cell centres. Rejoin the grid before turning.
    if(point(cell)!=u.pos && cell!=goal) u.route.append(cell);
    while(cell!=goal) {
        const int from=cell;
        cell=next[cell];
        if(cell!=goal && next[cell]-cell!=cell-from) u.route.append(cell);
    }
    u.route.append(goal);
    std::reverse(u.route.begin(),u.route.end());
    return true;
}

// Stop on separate tiles so every unit and its training site remain tappable.
int Frontier::openCell(int cell,int id,bool fromRight) const {
    for(int r=0;r<=3;++r) for(int y=-r;y<=r;++y) for(int offset=-r;offset<=r;++offset) {
        const int x=fromRight ? -offset : offset;
        // Fill the two inner rings of the clearing before spilling outside the circle.
        const int ring=cell==monument ? std::abs(x)+std::abs(y) : std::max(std::abs(x),std::abs(y));
        if(ring!=r) continue;
        const int col=cell%width+x, candidate=cell+y*width+x;
        if(col<0 || col>=width || candidate<0 || candidate>=ground.size()) continue;
        // The tall statue also occupies the view of the tile immediately behind it.
        if(candidate==monument || candidate==monument-width) continue;
        // A short final step may not cut across a shore or the corner of a lake.
        bool clear=true;
        for(int dy=std::min(0,y);dy<=std::max(0,y) && clear;++dy)
            for(int dx=std::min(0,x);dx<=std::max(0,x);++dx)
                if(barrier(cell+dy*width+dx)) {clear=false;break;}
        if(!clear) continue;
        if(std::any_of(sites.cbegin(),sites.cend(),[&](const Site& b){return b.cell==candidate;})) continue;
        if(std::none_of(troops.cbegin(),troops.cend(),[&](const Troop& u){
            // A passing ally has already reserved a different destination.
            return u.id!=id && (u.route.isEmpty()?cellAt(u.pos):u.target())==candidate;
        })) return candidate;
    }
    return cell;
}

void Frontier::spawn(int s,int kind,int cell) {
    troops.append({++serial,s,kind,fighters[kind].hp,point(openCell(cell)),0,{}});
}

int Frontier::limit(int s) const {
    const int mills=int(std::count_if(sites.cbegin(),sites.cend(),[&](const Site& b){
        return b.owner==s && b.kind==Mill && b.job!=Construct;
    }));
    const auto keeps=std::count_if(sites.cbegin(),sites.cend(),[&](const Site& b){
        return b.owner==s && b.kind==Keep && b.job!=Construct;
    });
    return 9+(studied(towns[s].tech,Mill)?6:4)*mills+keepCapacity*int(keeps);
}

bool Frontier::ready(int s,int kind) const {
    return kind<0 || std::any_of(sites.cbegin(),sites.cend(),[&](const Site& b){
        return b.owner==s && b.kind==kind && b.job!=Construct;
    });
}

bool Frontier::nearTrees(int cell) const {
    for(int y=-1;y<=1;++y) for(int x=-1;x<=1;++x) {
        const int n=cell+y*width+x;
        if(cell%width+x>=0 && cell%width+x<width && n>=0 && n<ground.size() && ground[n]=='F') return true;
    }
    return false;
}

int Frontier::woodDepot(int s) const {
    for(const auto& b:sites)
        if(b.owner==s && b.kind==Sawmill && b.job!=Construct && nearTrees(b.cell)) return b.cell;
    return -1;
}

// Replan only when a depot changes hands or a deposit runs dry. The client
// interpolates the trip between two cells, not individual networked workers.
bool Frontier::assignHaul(int s,int divert) {
    auto& t=towns[s];
    const int wood=woodDepot(s);
    for(int k=0;k<2;++k) {
        if(divert>=0 && k!=divert) continue;
        auto& route=t.haul[k];
        Town::Route next{t.home,-1};
        int best=100;
        for(const auto& b:sites) {
            if(b.owner!=s || b.job==Construct || (b.kind!=Castle && b.kind!=Keep && !(k && b.cell==wood))) continue;
            for(int y=-4;y<=4;++y) for(int x=-4;x<=4;++x) {
                const int at=b.cell+x+y*width, squared=x*x+y*y;
                if(at<0 || at>=ground.size() || b.cell%width+x<0 || b.cell%width+x>=width ||
                   squared>16 || ground[at]!=(k?'F':'M')) continue;
                if(divert>=0 && at==route.resource) continue;
                // Preserve an explicit diversion when only the other supply changes.
                const bool incumbent=at==route.resource && b.cell==route.hub;
                const int cost=(incumbent?0:squared)+(b.cell==wood?0:b.kind==Keep?10:20);
                if(cost>=best) continue;
                bool dry=true;
                for(int r=std::min(0,y);r<=std::max(0,y) && dry;++r)
                    for(int c=std::min(0,x);c<=std::max(0,x);++c)
                        if(barrier(b.cell+r*width+c)) {dry=false;break;}
                if(dry && (divert<0 || !blockaded(s,{b.cell,at}))) {next={b.cell,at,b.kind==Keep};best=cost;}
            }
        }
        if(divert>=0 && next.resource<0) return false;
        route=next;
    }
    return true;
}

bool Frontier::blockaded(int s,const Town::Route& route) const {
    if(route.resource<0) return false;
    const auto start=point(route.hub), line=point(route.resource)-start;
    const double length=QPointF::dotProduct(line,line);
    for(const auto& u:troops) {
        if(u.owner%2==s%2 || u.hp<=0) continue;
        const auto v=u.pos-start;
        if(std::abs(v.x())>5.25 || std::abs(v.y())>5.25 || !fog[s%2].at(cellAt(u.pos)).isUpper()) continue;
        const double t=std::clamp(QPointF::dotProduct(v,line)/length,0.,1.);
        const auto offset=v-line*t;
        if(QPointF::dotProduct(offset,offset)<1.25*1.25) return true;
    }
    return false;
}

bool Frontier::canSettle(int s,int cell) const {
    if(!studied(towns[s].tech,Castle) || fog[s%2].at(cell)!='G' || distance(point(cell),point(monument))<=3.5) return false;
    for(const auto& town:towns) if(distance(point(cell),point(town.home))<=5) return false;
    for(const auto& b:sites) if(b.kind==Keep && distance(point(cell),point(b.cell))<=5 &&
        (b.owner%2==s%2 || fog[s%2].at(b.cell).isUpper())) return false;
    return std::any_of(troops.cbegin(),troops.cend(),[&](const Troop& u){
        return u.owner==s && distance(u.pos,point(cell))<=3;
    });
}

int Frontier::population(int s) const {
    int count=towns[s].workers;
    for(const auto& u:troops) count+=u.owner==s;
    for(const auto& b:sites) if(b.owner==s) count+=int(b.recruits.size());
    return count;
}

int Frontier::offerIndex(const Town& t) const {
    const int next=2*std::popcount(unsigned(t.specialists));
    return next<int(disciplines.size()) && std::popcount(unsigned(t.tech))>next ? next : -1;
}

bool Frontier::act(Arcade& a,int s,const QJsonObject& in) {
    auto& t=towns[s];
    if(!t.alive) return false;
    const auto op=in["op"].toString();
    if(op=="assign" && in.size()==2) {
        const int miners=in["miners"].toInt(-1);
        if(miners<0 || miners>t.workers || miners==t.miners) return false;
        t.miners=miners;
        return true;
    }
    const int cell=in["cell"].toInt(-1), kind=in["kind"].toInt(-1);
    if(op=="specialize" && in.size()==2) {
        const int i=offerIndex(t);
        if(i<0 || (kind!=disciplines[i] && kind!=disciplines[i+1])) return false;
        t.specialists|=1<<kind;
        return true;
    }
    const auto navigate=[&](int at) {
        return at>=0 && at<ground.size() && (!barrier(at) ||
            (op=="move" && ground[at]=='W' && studied(t.tech,Sawmill) && fog[s%2][at]!='?'));
    };
    if(!navigate(cell)) return false;
    if(op=="divert" && in.size()==2) {
        for(int k=0;k<2;++k) if(t.haul[k].resource==cell) return assignHaul(s,k);
        return false;
    }
    if(op=="escort" && in.size()==2) {
        if(t.haul[0].resource!=cell && t.haul[1].resource!=cell) return false;
        Troop* escort=nullptr;
        double best=0;
        for(auto& u:troops) {
            if(u.owner!=s || u.kind==Catapult || u.kind==Healer) continue;
            const auto d=distance(u.pos,point(cell));
            if(u.guarding && (u.target()==cell || (u.route.isEmpty() && d<1.5))) return false;
            if(!u.guarding && (!escort || d<best)) {escort=&u;best=d;}
        }
        if(!escort || !direct(*escort,cell,routesTo(cell))) return false;
        escort->guarding=true;
        return true;
    }
    const bool flank=in.contains("via"), hold=in.contains("guard");
    if(op=="move" && in.size()==4+flank+hold) {
        if(hold && (flank || !in["guard"].toBool())) return false;
        const int via=in["via"].toInt(-1);
        if(flank && (!navigate(via) || via==cell)) return false;
        const int id=in["id"].toInt(-1);
        if(id<0 || kind<0 || kind>=unitCount || (id && kind)) return false;
        bool found=false;
        QVector<int> local, landing;
        const bool naval=ground[cell]=='W' || (flank && ground[via]=='W');
        auto town=std::find_if(towns.begin(),towns.end(),[cell](const Town& v){return v.home==cell;});
        auto& next=(naval || town==towns.end())?local:town->approach;
        // Route the second leg only once for the entire formation.
        QVector<int> approach;
        Troop second{};
        if(flank) {
            if(next.isEmpty()) next=routesTo(cell,naval?s%2:-1);
            second.pos=point(via);
            if(!direct(second,cell,next)) return false;
            approach=routesTo(via,naval?s%2:-1);
        }
        // An automatic raid leaves one allied sentry. A direct player order
        // or a recall to defend the castle always moves the whole selection.
        int guard = -1;
        if(a.bot(s) && !id && !kind && town!=towns.end() && cell!=t.home) {
            for(const auto& u:std::as_const(troops)) {
                if(u.owner%2!=s%2 || (u.target()!=monument && distance(u.pos,point(monument))>statueRadius)) continue;
                if(u.owner!=s && (u.target()<0 || u.target()==monument)) { guard=-1; break; }
                if(u.owner==s && (u.target()<0 || u.target()==monument)) guard=u.id;
            }
        }
        // Fan out from a common route. Never slide a rank across water or a ridge.
        const auto advance=point(cell)-point(t.home);
        const int file=std::abs(advance.x())>std::abs(advance.y())?width:1;
        int rank=0;
        for(auto& u:troops) if(u.owner==s && u.id!=guard && (!id || id==u.id) && (!kind || kind==u.kind)) {
            const bool landingOrder=!naval && ground[cellAt(u.pos)]=='W';
            if(landingOrder && landing.isEmpty()) landing=routesTo(flank?via:cell,s%2);
            if(flank) {
                if(direct(u,via,landingOrder?landing:approach)) {
                    u.route=second.route+u.route;
                    found=true;
                }
                continue;
            }
            int post=cell;
            if(hold && !naval && !id && cell!=monument && rank++>0 && rank<=5) {
                const int offset=rank%2?-(rank/2):rank/2;
                for(int j=offset;j;j+=j<0?1:-1) {
                    const int at=cell+j*file;
                    if(at<0 || at>=ground.size() || (file==1 && at/width!=cell/width) || barrier(at)) {
                        post=cell;
                        break;
                    }
                    if(j==offset) post=at;
                }
            }
            if(u.target()==post) {u.guarding=hold;found=true;continue;}
            if(!landingOrder && next.isEmpty()) next=routesTo(cell,naval?s%2:-1);
            if(direct(u,cell,landingOrder?landing:next)) {
                if(post!=cell) u.route.prepend(post);
                u.guarding=hold;
                found=true;
            }
        }
        return found;
    }
    const auto pay=[&](Cost c) {
        if(t.gold<c.gold || t.wood<c.wood) return false;
        t.gold-=c.gold;
        t.wood-=c.wood;
        return true;
    };
    const bool line=kind==Wall && in.contains("to");
    if(op=="build" && in.size()==3+line) {
        if(kind<Barracks || kind>=siteCount || !ready(s,buildings[kind].requiresSite)) return false;
        const int end=line?in["to"].toInt(-1):cell;
        if(end<0 || end>=ground.size() || (cell%width!=end%width && cell/width!=end/width)) return false;
        const int step=cell/width==end/width?1:width;
        const int length=1+std::abs(end-cell)/step;
        const auto& spec=buildings[kind];
        const int count=int(std::count_if(sites.cbegin(),sites.cend(),[&](const Site& b){
            return b.owner==s && b.kind==kind;
        }));
        if(count+length>spec.limit) return false;
        // Validate the entire stroke before spending or placing any part of it.
        for(int at=std::min(cell,end);at<=std::max(cell,end);at+=step) {
            if(ground[at]!='G' || distance(point(at),point(monument))<=statueRadius ||
               std::any_of(sites.cbegin(),sites.cend(),[&](const Site& b){return b.cell==at;})) return false;
            if(kind==Keep ? !canSettle(s,at) :
                std::none_of(sites.cbegin(),sites.cend(),[&](const Site& hub){
                    return hub.owner==s && (hub.kind==Castle || hub.kind==Keep) &&
                           hub.job!=Construct && distance(point(at),point(hub.cell))<=5;
                })) return false;
        }
        if(!pay({length*spec.price.gold,length*spec.price.wood,0})) return false;
        const int time=studied(t.tech,Castle)?spec.price.ticks*4/5:spec.price.ticks;
        for(int at=std::min(cell,end);at<=std::max(cell,end);at+=step)
            sites.append({s,kind,at,spec.hp/2,Construct,a.clock+time});
        sight(1<<(s%2));
        return true;
    }
    if(in.size()!=((op=="train" || op=="rally")?3:2)) return false;
    for(auto& b:sites) if(b.cell==cell && b.owner==s && b.job!=Construct) {
        if(op=="rally") {
            const int to=in["to"].toInt(-2);
            if(!recruitsFighters(b.kind) || to==b.rally || to<-1 || to>=ground.size() ||
               (to>=0 && (fog[s%2][to]=='?' || barrier(to)))) return false;
            b.rally=to;
            return true;
        }
        if(op=="cancel") {
            if(b.recruits.size()<2) return false;
            const auto refund=fighters[b.recruits.takeLast()].price;
            t.gold=std::min(9999,t.gold+refund.gold);
            t.wood=std::min(9999,t.wood+refund.wood);
            return true;
        }
        if(op=="train") {
            if((b.job!=Idle && b.job!=Train) || kind<Worker || kind>=unitCount || fighters[kind].site!=b.kind ||
               b.recruits.size()>=trainingSlots || !ready(s,fighters[kind].requiresSite) ||
               (kind==Worker && t.workers+b.recruits.size()>=8) || population(s)>=limit(s) ||
               !pay(fighters[kind].price)) return false;
            if(b.recruits.isEmpty()) {
                b.job=Train;
                b.due=a.clock+fighters[kind].price.ticks;
            }
            b.recruits.append(kind);
            return true;
        }
        if(b.job!=Idle) return false;
        if(op=="sell") {
            if(b.kind==Castle || (b.kind==Mill && population(s)>limit(s)-(studied(t.tech,Mill)?6:4)) ||
               (b.kind==Keep && population(s)>limit(s)-keepCapacity)) return false;
            const auto price=buildings[b.kind].price;
            t.gold=std::min(9999,t.gold+buildingRefund(price.gold));
            t.wood=std::min(9999,t.wood+buildingRefund(price.wood));
            const bool depot=b.kind==Keep || b.kind==Sawmill;
            sites.removeAt(&b-sites.data());
            if(depot) assignHaul(s);
            sight(1<<(s%2));
            return true;
        }
        Task job;
        Cost cost;
        if(op=="research" && b.kind<Keep && !studied(t.tech,b.kind) &&
                std::none_of(sites.cbegin(),sites.cend(),[&](const Site& other){
                    return other.owner==s && other.job==Research && other.kind==b.kind;
                })) {
            job=Research;
            cost=buildings[b.kind].study;
        } else if(op=="repair" && b.hp<buildings[b.kind].hp) {
            job=Repair;
            cost=repair;
        } else return false;
        if(!pay(cost)) return false;
        b.job=job;
        b.due=a.clock+cost.ticks;
        return true;
    }
    return false;
}

bool Frontier::underSiege(int s) const {
    // All cells within five tiles are visible to the castle.
    return std::any_of(troops.cbegin(), troops.cend(), [&](const Troop& u) {
        return u.owner%2 != s%2 && distance(u.pos, point(towns[s].home)) <= 5;
    });
}

bool Frontier::command(Arcade& a,int s) {
    auto& t=towns[s];
    const auto count=[&](int kind){
        return std::count_if(sites.cbegin(),sites.cend(),[&](const Site& b){return b.owner==s && b.kind==kind;});
    };
    const auto bot=a.profile(s);
    const int pop=population(s), cap=limit(s);
    const int side=s%2;
    const auto home=point(t.home);
    int inbound=0, attackers=0, raidingArchers=0, engines=0, archers=0, wounded=0;
    constexpr int defenceRadius=7;
    // On wide maps shared sight reaches entire neighbouring settlements.
    // Only the approach just outside the castle can call off a counterattack.
    const double warningRadius=std::min(distance(home,point(monument)),defenceRadius+4.);
    int army=0, garrison=0;
    int intercept=-1;
    bool artillery=false;
    double closest=defenceRadius+1;
    for(const auto& u:troops) {
        if(u.owner==s) {
            ++army;
            if(u.kind!=Healer && u.kind!=Catapult && distance(u.pos,home)<=defenceRadius) ++garrison;
            engines+=u.kind==Catapult;
            archers+=u.kind==Archer;
            wounded+=2*u.hp<fighters[u.kind].hp;
        } else if(u.owner%2!=side && fog[side][cellAt(u.pos)].isUpper()) {
            const auto range=distance(home,u.pos);
            // Seeing an army dug in behind its own walls is not an invasion.
            inbound+=range<=warningRadius;
            if(range<=defenceRadius) {
                ++attackers;
                raidingArchers+=u.kind==Archer;
                // Break a siege first. Otherwise intercept the nearest raider.
                const bool engine=u.kind==Catapult;
                if((engine && !artillery) || (engine==artillery && range<closest)) {
                    artillery=engine;
                    closest=range;
                    intercept=cellAt(u.pos);
                }
            }
        }
    }
    // An idle garrison can sortie without a click. Never redirect a player's
    // marching troops or chase skirmishers outside the castle's line of sight.
    if(!a.bot(s)) {
        if(intercept<0 || distance(home,point(intercept))>6) return false;
        QVector<int> approach;
        bool sent=false;
        for(auto& u:troops) {
            if(u.owner!=s || u.guarding || !u.route.isEmpty() || (u.kind!=Knight && u.kind!=Soldier) ||
               distance(home,u.pos)>2.5 || distance(u.pos,point(intercept))<1.38) continue;
            if(approach.isEmpty()) approach=routesTo(intercept);
            sent|=direct(u,intercept,approach);
        }
        return sent;
    }
    int outlying=-1, strongpoint=-1;
    double targetDistance=0;
    for(const auto& b:sites) if(b.owner%2!=side && fog[side][b.cell].isUpper()) {
        if(b.kind==Tower || b.kind==Wall) {
            t.siegeUntil=a.clock+300;
            const auto d=distance(home,point(b.cell));
            if(strongpoint<0 || d<targetDistance) {strongpoint=b.cell;targetDistance=d;}
        }
        if(b.kind==Mill || b.kind==Sawmill || b.kind==Keep) outlying=b.cell;
    }
    // Read board pressure, not input frequency or another village's private economy.
    // A single scout does not trigger a permanent switch to rush defence.
    // Repeated waves maintain readiness. A brief sighting decays quickly.
    if(attackers || inbound>=2) {
        const int remaining=std::max(0,t.alertUntil-a.clock);
        t.alertUntil=a.clock+std::min(450,std::max(75,remaining)+8*std::min(inbound,5));
    }
    const bool alarm=t.alertUntil>a.clock, siege=t.siegeUntil>a.clock;
    const bool sustained=t.alertUntil-a.clock>=120 || inbound>=3;
    const bool bold=bot.style==BotProfile::Bold, fortify=bot.style==BotProfile::Cautious;

    const bool defending=attackers>0;
    bool changed=false;
    const auto march=[&](int target,int kind=0) {
        QJsonObject order{{"op","move"},{"cell",target},{"kind",kind},{"id",0}};
        if(defending && (sustained || fortify)) order.insert("guard",true);
        return act(a,s,order);
    };
    // Change only a blocked delivery. If no safe alternative remains,
    // a distant outpost can call for one guard without recalling the army.
    for(const auto& route:t.haul) if(blockaded(s,route)) {
        const int at=route.resource;
        if(act(a,s,{{"op","divert"},{"cell",at}})) changed=true;
        else if(!defending && army>2) changed|=act(a,s,{{"op","escort"},{"cell",at}});
    }
    if(defending) {
        // A lone scout should not pull the whole army out of position.
        // Against a column, one shared march brings ranged allies into
        // firing distance. Normal combat stops each unit at its own reach.
        if(attackers>=2 || artillery) changed|=march(intercept);
        else {
            changed|=march(intercept,Knight);
            changed|=march(intercept,Soldier);
        }
        t.raid=a.clock+55;
    } else if(wounded>=3 && wounded*2>=army && a.clock>=t.regroupUntil) {
        changed|=march(t.home);
        t.regroupUntil=a.clock+180;
        t.raid=a.clock+90;
    }
    if(t.nextOrder>a.clock && !defending && !sustained) return changed;
    // Establish a working village before spreading out. Patience controls
    // strategic commitments, not whether the barracks stays empty.
    const int cadence=pop<9 ? 18+bot.patience-3*bot.skill : 27+bot.patience*4-3*bot.skill;
    t.nextOrder=a.clock+(alarm?12:cadence);
    if(const int i=offerIndex(t);i>=0) {
        const auto rank=[&](int kind){
            if(kind==Catapult && siege) return 5;
            if(kind==Mage && inbound>=3) return 5;
            if(kind==Healer && wounded>=2) return 4;
            // The mounted discipline counters siege engines and bowmen.
            // Infantry armour counters arrows, not enemy cavalry.
            if(kind==Knight && (artillery || (raidingArchers && ready(s,Stable)))) return 5;
            if(kind==Soldier && raidingArchers) return 4;
            if(kind==Archer && fortify) return 3;
            if(kind==Knight && bold) return 3;
            return ready(s,fighters[kind].site)?2:1;
        };
        const int choice=disciplines[i+(rank(disciplines[i+1])>rank(disciplines[i]))];
        changed|=act(a,s,{{"op","specialize"},{"kind",choice}});
    }
    const auto previousMiners=t.miners;
    if (t.wood<24) t.miners=std::max(1,t.workers/3);
    else if(t.gold<50 || t.wood>t.gold+75) t.miners=t.workers-1;
    else t.miners=t.workers/2;
    changed|=previousMiners!=t.miners;
    // A village under attack needs defenders now. Marching units and
    // paid recruits reserve population but cannot protect the castle yet.
    if(defending) {
        for(const auto& b:std::as_const(sites))
            if(b.owner==s && b.kind==Castle && b.job==Idle &&
               b.hp<=buildings[Castle].hp-repairAmount &&
               act(a,s,{{"op","repair"},{"cell",b.cell}})) return true;
    }
    const bool shortHanded=alarm ? garrison<std::max(5,attackers+2) : army<3+bot.skill;
    if(cap>pop && shortHanded) {
        if(artillery || raidingArchers) {
            for(const auto& b:std::as_const(sites))
                if(b.owner==s && b.kind==Stable && b.recruits.isEmpty() &&
                   act(a,s,{{"op","train"},{"cell",b.cell},{"kind",Knight}})) return true;
        }
        const int response=raidingArchers || !ready(s,Sawmill) ? Soldier : Archer;
        for(const auto& b:std::as_const(sites))
            if(b.owner==s && b.kind==Barracks && b.recruits.size()<(sustained?2:1) &&
               act(a,s,{{"op","train"},{"cell",b.cell},{"kind",response}})) return true;
    }
    if(!studied(t.tech,Castle) && (count(Barracks) || count(Tower)) &&
       act(a,s,{{"op","research"},{"cell",t.home}})) return true;
    // A second round of reinforcements needs income. Preserve enough
    // population for the first defence before committing another worker.
    if(t.workers<6 && (alarm?garrison>=3:army>=2) && pop+1<cap && studied(t.tech,Castle) &&
       act(a,s,{{"op","train"},{"cell",t.home},{"kind",Worker}})) return true;
    // Scout the rear clearing while the first garrison covers the village.
    // The survey uses the same visible land, range and building order as a human.
    const auto price=buildings[Keep].price;
    if(!alarm && !count(Keep) && studied(t.tech,Castle) && army>=3 &&
       (bot.curiosity>=2 || bot.skill>=1) && t.gold>=price.gold && t.wood>=price.wood) {
        const int site=t.home+6*rearStep(t.home,width);
        if(site>=0 && site<ground.size() && fog[side][site]=='G' && distance(home,point(site))==6) {
            if(act(a,s,{{"op","build"},{"cell",site},{"kind",Keep}})) return true;
            if(!std::any_of(troops.cbegin(),troops.cend(),[&](const Troop& u){
                return u.owner==s && (u.target()==site || distance(u.pos,point(site))<=3);
            })) for(const auto& scout:std::as_const(troops)) {
                if(scout.owner==s && (scout.kind==Soldier || scout.kind==Knight) &&
                   !scout.guarding && scout.target()<0 && distance(home,scout.pos)<5 &&
                   act(a,s,{{"op","move"},{"cell",site},{"kind",0},{"id",scout.id}})) return true;
            }
        }
    }
    if(!defending && studied(t.tech,Castle) && pop>=12 && t.gold>=120 && t.wood>=110 &&
       count(Keep)<buildings[Keep].limit && (pop+3>=cap || t.haul[0].resource<0 || bot.curiosity>=3)) {
        for(const auto& scout:std::as_const(troops)) if(scout.owner==s && distance(scout.pos,home)>4) {
            const int pos=cellAt(scout.pos);
            for(int j=-2;j<=2;++j) for(int i=-2;i<=2;++i) {
                const int cell=pos+i+j*width;
                if(pos%width+i<0 || pos%width+i>=width || cell<0 || cell>=ground.size() ||
                   ground[cell]!='G' || !canSettle(s,cell)) continue;
                if(act(a,s,{{"op","build"},{"cell",cell},{"kind",Keep}})) return true;
            }
        }
    }
    // A cautious settlement fortifies a three-cell approach in one order.
    // The same limits, placement checks and costs apply to every player.
    if((fortify || alarm) && !count(Wall) && garrison>=4 && t.wood>=90 && t.gold>=54) {
        const auto axis=point(defending?intercept:monument)-home;
        const bool horizontal=std::abs(axis.x())>=std::abs(axis.y());
        const int across=horizontal?width:1;
        const int along=horizontal?(axis.x()>0?1:-1):(axis.y()>0?width:-width);
        for(int depth:{3,2,4}) {
            const int mid=t.home+depth*along;
            if(mid-across<0 || mid+across>=ground.size() || distance(home,point(mid))>4) continue;
            if(act(a,s,{{"op","build"},{"kind",Wall},{"cell",mid-across},{"to",mid+across}})) return true;
        }
    }
    if(sustained && garrison>=4) {
        if(attackers>=3 && cap>pop) {
            for(const auto& b:std::as_const(sites))
                if(b.owner==s && b.kind==Sanctum && b.job==Idle &&
                   act(a,s,{{"op","train"},{"cell",b.cell},{"kind",Mage}})) return true;
        }
        for(const auto& b:std::as_const(sites))
            if(b.owner==s && b.job==Idle && (b.kind==Forge || b.kind==Sawmill || b.kind==Tower) &&
               !studied(t.tech,b.kind) && act(a,s,{{"op","research"},{"cell",b.cell}})) return true;
    }
    int plan=-1;
    if((defending || fortify) && !count(Tower)) plan=Tower;
    else if(alarm && cap<=pop && count(Mill)<buildings[Mill].limit) plan=Mill;
    else if(sustained && count(Barracks) && !count(Sanctum)) plan=Sanctum;
    else if(attackers>=3 && count(Barracks) && count(Tower)<2) plan=Tower;
    else if(!alarm && !bold && !count(Sawmill) && bot.curiosity>=2) plan=Sawmill;
    else if(!count(Barracks)) plan=Barracks;
    else if(cap-pop<=2 && count(Mill)<buildings[Mill].limit) plan=Mill;
    else if((alarm || !bold) && !count(Sawmill)) plan=Sawmill;
    else if(alarm && !count(Forge)) plan=Forge;
    else if(!count(Stable) && (!siege || bold)) plan=Stable;
    else if(!count(Sawmill)) plan=Sawmill;
    else if(!count(Tower) && pop>=9) plan=Tower;
    else if(!count(Forge)) plan=Forge;
    else if(!count(Workshop) && ready(s,Forge)) plan=Workshop;
    else if(!count(Sanctum)) plan=Sanctum;
    else if(!count(Stable)) plan=Stable;
    else if(fortify && count(Tower)<2) plan=Tower;
    if(plan>=0 && t.gold>=buildings[plan].price.gold && t.wood>=buildings[plan].price.wood) {
        // Score all legal local cells, preferring forward lookout towers.
        int best=-1,score=-1;
        const auto forward=point(monument)-point(t.home);
        for(int y=-4;y<=4;++y) for(int x=-4;x<=4;++x) {
            const int cell=t.home+y*width+x;
            const int r=x*x+y*y;
            // A promoted keep can sit directly on a map edge.
            if(r<4 || r>22 || t.home%width+x<0 || t.home%width+x>=width ||
               cell<0 || cell>=ground.size() || ground[cell]!='G' ||
               std::any_of(sites.cbegin(),sites.cend(),[&](const Site& b){return b.cell==cell;})) continue;
            const int bias=plan==Tower ? qRound(6*QPointF::dotProduct(forward,{double(x),double(y)})/std::hypot(forward.x(),forward.y())) : -r;
            const int value=50+a.roll(30-9*bot.skill)+bias+(plan==Sawmill && nearTrees(cell)?18:0);
            if(value>score) {score=value;best=cell;}
        }
        if(best>=0 && act(a,s,{{"op","build"},{"cell",best},{"kind",plan}})) return true;
    }
    // One production decision per turn. Rotate the first candidate so one cheap
    // trainee cannot permanently starve research, healers or siege engines.
    for(const auto& b:std::as_const(sites)) if(b.owner==s && b.job==Idle &&
       b.hp*4<buildings[b.kind].hp*(fortify?3:2) && t.wood>=45 &&
       act(a,s,{{"op","repair"},{"cell",b.cell}})) return true;
    if(a.clock>=t.raid && !defending && (inbound<2 || garrison>=inbound+8)) {
        // Large armies would trade reinforcements on six separate fronts.
        // Leave the opening alone, then divide the line in two. Assign
        // one lane in each half until a castle falls, then focus together.
        const int pairs=a.capacity/2;
        const bool combine=pairs>=4 && a.clock>=10*60*5;
        const bool breached=combine && lastDefeat>0;
        int flank=s/2;
        if(combine && !breached) {
            const int split=pairs/2;
            const int start=flank%2==0 ? 0 : split;
            const int end=flank%2==0 ? split : pairs;
            flank=start+int(a.botSeed%(end-start));
        }
        // Opposing villages are mirrored. Sweep adjacent villages from one
        // edge. If the front holds for six minutes, try the other approach.
        constexpr int siegeTicks=6*60*5;
        const int stalled=(a.clock-lastDefeat)/siegeTicks;
        const bool reverse=side==int((a.botSeed+stalled)&1);
        int target=-1;
        for(int k=0;k<pairs;++k) {
            const int lane=breached ? (reverse ? pairs-1-k : k) : (flank+k)%pairs;
            const int i=lane*2+1-side;
            if(towns[i].alive) {target=towns[i].home;break;}
        }
        const int muster=(bold?10:12)+(siege && !engines?3:0);
        if(target>=0 && army>=muster) {
            if(outlying>=0 && !engines && bold) target=outlying;
            if(march(target)) {
                if(!combine && engines && strongpoint>=0) changed|=march(strongpoint,Catapult);
                // Split off bow crews for a crossing away from the exposed
                // centre. Never infer a landing from unseen terrain or units.
                if(archers && studied(t.tech,Sawmill) && (siege || !fortify)) {
                    const auto end=point(outlying<0?target:outlying);
                    const auto axis=end-home;
                    const double length2=QPointF::dotProduct(axis,axis);
                    int launch=-1;
                    double best=0;
                    for(int at=0;at<ground.size();++at) {
                        if(fog[side][at]!='W' && fog[side][at]!='w') continue;
                        const auto water=point(at);
                        const double along=QPointF::dotProduct(water-home,axis);
                        if(along<.3*length2 || along>.7*length2) continue;
                        const double flank=distance(water,point(monument));
                        if(flank<4 || (strongpoint>=0 && distance(water,point(strongpoint))<4)) continue;
                        const double score=distance(home,water)+distance(water,end);
                        if(launch<0 || score<best) {launch=at;best=score;}
                    }
                    if(launch>=0) changed|=act(a,s,{{"op","move"},{"id",0},{"kind",Archer},
                        {"cell",outlying<0?target:outlying},{"via",launch}});
                }
                // Split mobile troops off only when a visible flank leads
                // past a known fortification. The rest keep their objective.
                if(strongpoint>=0 && outlying>=0 && !fortify) {
                    const auto axis=point(strongpoint)-home;
                    const int across=std::abs(axis.x())>=std::abs(axis.y())?width:1;
                    for(const int sign:{1,-1}) {
                        const int via=strongpoint+4*sign*across;
                        if(via<0 || via>=ground.size() || distance(point(strongpoint),point(via))>4 ||
                           fog[side][via]=='?' || barrier(via)) continue;
                        if(act(a,s,{{"op","move"},{"id",0},{"kind",Knight},{"cell",outlying},{"via",via}})) break;
                    }
                }
                t.raid=a.clock+110+8*bot.patience-12*bot.skill+a.roll(40);
                return true;
            }
        } else if(target>=0 && army>=5 && !alarm && ready(s,Stable)) {
            // Probe the approach before committing the formation.
            changed|=march(target,Knight);
            t.raid=a.clock+105;
        }
    }
    QVarLengthArray<int,maxSites> available;
    for(int i=0;i<sites.size();++i)
        if(sites[i].owner==s && sites[i].job==Idle) available.append(i);
    const int start=available.empty()?0:a.roll(int(available.size()));
    for(int i=0;i<available.size();++i) {
        const auto& b=sites[available[(start+i)%available.size()]];
        if(b.kind<Keep && !studied(t.tech,b.kind) && pop>=8 && !defending && t.gold>=60 &&
           act(a,s,{{"op","research"},{"cell",b.cell}})) return true;
        if(b.kind==Castle ? t.workers>=6 || defending : cap<=pop) continue;
        int choice=-1;
        switch(b.kind) {
            case Castle: choice=Worker;break;
            case Barracks: choice=ready(s,Sawmill) && !raidingArchers && (defending || archers<2 || a.roll(3)) ? Archer : Soldier;break;
            case Stable: if(!defending || army<5) choice=Knight;break;
            case Sanctum: choice=attackers>=3 ? Mage : wounded || a.roll(3)==0 ? Healer : Mage;break;
            case Workshop: if(!defending && engines<(siege?4:2)) choice=Catapult;break;
            default:continue;
        }
        if(choice>=0 && act(a,s,{{"op","train"},{"cell",b.cell},{"kind",choice}})) return true;
    }
    return changed;
}

bool Frontier::tick(Arcade& a) {
    bool changed=false;
    int changedSight=0;
    shots.clear();
    // Allies share vision. Dispatch the nearest available scout once per side.
    const auto centre=point(monument);
    if(a.clock%60==1) for(int side=0;side<2;++side) {
        // Only compare strength while our side can see the contest.
        const bool reinforce=pressure[side]>0 && pressure[side]<=pressure[1-side];
        int assigned=0;
        const Troop* scout=nullptr;
        for(const auto& u:std::as_const(troops)) {
            if(u.owner%2!=side) continue;
            if((u.target()>=0 && distance(point(u.target()),centre)<=statueRadius) ||
               distance(u.pos,centre)<=statueRadius) {++assigned;continue;}
            if(u.guarding || u.target()>=0 || !a.bot(u.owner) || (u.kind!=Knight && (a.clock==1 || u.kind!=Soldier))) continue;
            const auto bot=a.profile(u.owner);
            if(bot.style==BotProfile::Bold && !bot.skill) continue;
            if(towns[u.owner].alertUntil>a.clock || underSiege(u.owner)) continue;
            if(!scout || distance(u.pos,centre)<distance(scout->pos,centre)) scout=&u;
        }
        if(scout && assigned<(reinforce?2:1))
            changed |= act(a,scout->owner,{{"op","move"},{"id",scout->id},{"kind",0},{"cell",monument}});
    }
    const int tributeSide=holder>=0 && paying(holder) ? holder : -1;
    for(int s=0;s<a.capacity;++s) {
        auto& t=towns[s];
        if(!t.alive) continue;
        // Only a delivery changes the economy. Clients animate the trips locally.
        for(int i=0;i<t.workers;++i) if((a.clock+workerOffset*i)%cycle==0) {
            const bool mining=i<t.miners;
            const auto route=t.haul[mining?0:1];
            const bool blocked=blockaded(s,route);
            const int amount=yieldPerLoad(t,mining?0:1,blocked,mining?-1:woodDepot(s));
            const int tribute=tributeSide==s%2 ? 1 : 0;
            const int gold=std::min(9999-t.gold,tribute+(mining?amount:0));
            const int wood=std::min(9999-t.wood,tribute+(mining?0:amount));
            if(!blocked && route.resource>=0 && !--deposits[route.resource]) {
                ground[route.resource]='G';
                changedSight=3;
                for(int owner=0;owner<towns.size();++owner) {
                    const auto& haul=towns[owner].haul;
                    if(haul[0].resource==route.resource || haul[1].resource==route.resource) assignHaul(owner);
                }
            }
            t.gold+=gold;
            t.wood+=wood;
            t.delivered+=gold+wood;
            changed=true;
        }
        const int decisionTicks=a.bot(s) && t.alertUntil-a.clock>=120 ? 6 : 12;
        if(a.clock%decisionTicks==s%decisionTicks) changed |= command(a,s);
    }
    const auto kill=[&](int owner,int points) {
        ++towns[owner].kills;
        a.scores[owner]+=points;
    };
    for(auto& b:sites) {
        auto& t=towns[b.owner];
        if(b.job!=Idle && (b.due-a.clock)%5==0) changed=true;
        if(b.job!=Idle && b.due<=a.clock) {
            switch(b.job) {
                case Construct:
                    b.hp+=buildings[b.kind].hp-buildings[b.kind].hp/2;
                    ++t.built;
                    if(b.kind==Keep || b.kind==Sawmill) { b.job=Idle; assignHaul(b.owner); }
                    break;
                case Train: {
                    const int kind=b.recruits.takeFirst();
                    if(kind==Worker) ++t.workers;
                    else {
                        spawn(b.owner,kind,b.cell);
                        if(b.rally>=0) direct(troops.last(),b.rally,routesTo(b.rally));
                        changedSight|=1<<(b.owner%2);
                    }
                    if(!b.recruits.isEmpty()) {
                        b.due=a.clock+fighters[b.recruits.first()].price.ticks;
                        continue;
                    }
                    break;
                }
                case Research: t.tech|=1<<b.kind;break;
                case Repair: b.hp=std::min(buildings[b.kind].hp,b.hp+repairAmount);break;
                default:break;
            }
            b.job=Idle;
            b.due=0;
        }
        if((b.kind!=Tower && b.kind!=Castle) || b.job==Construct || a.clock%5) continue;
        Troop* victim=nullptr;
        const bool improved=b.kind==Tower && studied(t.tech,Tower);
        double range=b.kind==Castle ? 3.25*3.25 : improved ? 4.75*4.75 : 3.75*3.75;
        for(auto& u:troops) if(u.hp>0 && u.owner%2!=b.owner%2) {
            const auto v=u.pos-point(b.cell);
            const double d=QPointF::dotProduct(v,v);
            if(d<range) {range=d;victim=&u;}
        }
        if(victim) {
            changed=true;
            shots.append({b.cell,cellAt(victim->pos),0});
            if((victim->hp-=strikePower(b.kind==Castle?9:improved?16:12,a.botSeed,a.clock,b.cell))<=0) kill(b.owner,1);
        }
    }
    // The army is stable until casualties are removed. A one-cell margin
    // includes units that have already moved this tick. Exact range and
    // creation order still decide contacts, including ties across buckets.
    constexpr int span=6;
    const int stride=(width+span-1)/span;
    QVarLengthArray<int,288> heads(stride*stride*2);
    std::fill(heads.begin(),heads.end(),-1);
    QVarLengthArray<int,maxPopulation*12> nextUnit(troops.size());
    for(int i=troops.size()-1;i>=0;--i) {
        const auto& u=troops[i];
        auto& head=heads[2*(int(u.pos.y())/span*stride+int(u.pos.x())/span)+u.owner%2];
        nextUnit[i]=head;
        head=i;
    }
    const auto nearby=[&](QPointF p,int team,double r,auto visit) {
        const int right=std::min(stride-1,int(p.x()+r+1)/span);
        const int bottom=std::min(stride-1,int(p.y()+r+1)/span);
        for(int y=std::max(0,int(p.y()-r-1)/span);y<=bottom;++y)
            for(int x=std::max(0,int(p.x()-r-1)/span);x<=right;++x)
                for(int i=heads[2*(y*stride+x)+team];i>=0;i=nextUnit[i]) visit(troops[i]);
    };
    // Sight is shared until the end of combat. An earlier hit can still
    // destroy a visible building before the next fighter acts.
    QVarLengthArray<Site*,maxSites*6> visibleTargets[2];
    QVarLengthArray<QPointF,buildings[Wall].limit*6> walls[2];
    for(auto& b:sites) {
        if(b.hp<=0) continue;
        const int side=b.owner%2;
        if(fog[1-side].at(b.cell).isUpper()) visibleTargets[1-side].append(&b);
        if(b.kind==Wall && b.job!=Construct) walls[side].append(point(b.cell));
    }
    // Alternate initiative. Exposed boats trade mobility for a less predictable approach.
    for(int i=0;i<troops.size();++i) {
        auto& u=troops[(a.clock&1)?i:troops.size()-1-i];
        if(u.hp<=0) continue;
        const auto& spec=fighters[u.kind];
        const int tech=towns[u.owner].tech;
        const bool advanced=studied(tech,spec.upgrade);
        const bool forged=studied(tech,Forge);
        const bool expert=studied(towns[u.owner].specialists,u.kind);
        const double reach=spec.range+(u.kind==Archer ? int(advanced)+(expert?bowReach:0) : 0);
        const bool healer=u.kind==Healer;
        const int side=u.owner%2;
        Troop* rival=nullptr;
        // A retreat order must take precedence over fighting someone behind us.
        const QPointF direction=u.route.isEmpty() ? QPointF{} : point(u.route.back())-u.pos;
        double range=reach*reach;
        const auto engage=[&](QPointF p,bool earlier=false) {
            const auto v=p-u.pos;
            const double d=QPointF::dotProduct(v,v);
            if(d>range || (d==range && !earlier) || (!u.guarding && QPointF::dotProduct(v,direction)<0)) return false;
            range=d;
            return true;
        };
        Site* target=nullptr;
        // A selected building takes precedence over a closer distraction.
        // Catapults can fire past a screen. They still need a sighted target.
        if(u.kind==Catapult) for(auto* b:visibleTargets[side]) {
            if(b->hp<=0) continue;
            if(u.target()==b->cell && distance(point(b->cell),u.pos)<reach) {target=b;break;}
            if(engage(point(b->cell))) target=b;
        }
        if(!target) nearby(u.pos,healer?side:1-side,reach,[&](Troop& v){
            if(v.hp<=0 || v.id==u.id || (healer && v.hp>=fighters[v.kind].hp)) return;
            if(!healer && !fog[side].at(cellAt(v.pos)).isUpper()) return;
            if(engage(v.pos,rival && v.id<rival->id)) rival=&v;
        });
        if(!healer && !rival && u.kind!=Catapult) for(auto* b:visibleTargets[side])
            if(b->hp>0 && engage(point(b->cell))) target=b;
        if(rival || target) {
            if(u.nextHit>a.clock) continue;
            const int where=rival?cellAt(rival->pos):target->cell;
            shots.append({cellAt(u.pos),where,u.kind});
            const int power=spec.power;
            if(healer) {
                rival->hp=std::min(fighters[rival->kind].hp,rival->hp+power+(advanced?5:0));
            } else {
                const int bonus=advanced?(u.kind==Catapult?12:u.kind==Archer?3:6):0;
                const int damage=strikePower(power+bonus+(forged?2:0),a.botSeed,a.clock,u.id);
                if(rival) {
                    const auto& defender=towns[rival->owner];
                    // A wall shields its far side from arrows. Siege arcs clear it.
                    const bool covered=u.kind==Archer && std::any_of(walls[1-side].cbegin(),walls[1-side].cend(),[&](QPointF p) {
                        const auto line=u.pos-rival->pos, offset=p-rival->pos;
                        const double projection=QPointF::dotProduct(offset,line);
                        return projection>0 && projection<range && QPointF::dotProduct(offset,offset)<=2.25 &&
                               QPointF::dotProduct(offset,offset)*range-projection*projection<.36*range;
                    });
                    const int armour=(covered?guardArmour:0)+(studied(defender.tech,Forge)?2:0)+
                        (rival->kind==Soldier && u.kind==Archer && studied(defender.specialists,Soldier)?guardArmour:0);
                    const int extra=u.kind==Soldier && rival->kind==Knight ? 6 :
                        expert && u.kind==Knight && (rival->kind==Archer || rival->kind==Catapult) ? cavalryBonus : 0;
                    if((rival->hp-=std::max(1,(u.kind==Catapult?damage/3:damage+extra)-armour))<=0) kill(u.owner,1);
                }
                if(u.kind==Mage) {
                    const double radius=expert?blastRadius:1.45;
                    const auto centre=point(where);
                    nearby(centre,1-side,radius,[&](Troop& v){
                        if(v.hp>0 && &v!=rival && distance(v.pos,centre)<=radius && (v.hp-=damage/2)<=0)
                            kill(u.owner,1);
                    });
                }
                // A field army can take a castle, but an unsupported cavalry raid
                // is no substitute for siege weapons. Both seats use the same armour.
                const int structural=u.kind==Catapult ?
                    damage+(expert && target && (target->kind==Wall || target->kind==Tower)?siegeBonus:0) : std::max(1,damage/(target && target->kind==Castle?4:2));
                if(target && (target->hp-=structural)<=0) {
                    shots.last().lostBy=target->owner;
                    kill(u.owner,target->kind==Castle?10:3);
                    if(target->kind==Castle) towns[target->owner].alive=false;
                }
            }
            u.nextHit=a.clock+spec.cooldown+1-(healer && expert?healInterval:0);
            changed=true;
        } else if(!u.route.isEmpty()) {
            const auto before=u.pos;
            const int previous=cellAt(u.pos);
            double step=ground[previous]=='W' ? .18 : .87*(spec.speed+(advanced && u.kind==Knight?.08:0));
            while(step>0 && !u.route.isEmpty()) {
                // A gate opens to allies. Even a healer cannot walk through an
                // enemy gate. Avoid recalculating the entire map on every build.
                const bool blocked=std::any_of(walls[1-side].cbegin(),walls[1-side].cend(),[&](QPointF p) {
                    const auto from=u.pos-p, to=point(u.route.back())-p;
                    const double d=QPointF::dotProduct(from,from);
                    return d<1.21 && QPointF::dotProduct(to,to)<d;
                });
                if(blocked) break;
                // Stay on the planned bridge until the whole final step is on dry ground.
                if(u.route.size()==1 && u.route.back()==monument && distance(u.pos,centre)<=statueRadius)
                    u.route.back()=openCell(monument,u.id,u.pos.x()>centre.x());
                const int cell=u.route.back();
                const auto next=point(cell);
                const double d=distance(next,u.pos);
                if(d>step) {
                    u.pos=Arcade::position(u.pos+(next-u.pos)*(step/d));
                    break;
                }
                u.pos=next;
                u.route.removeLast();
                step-=d;
                if(u.route.isEmpty()) {
                    if(ground[cell]=='W') break;
                    const int free=openCell(cell,u.id);
                    if(free!=cell) u.route.append(free);
                    break;
                }
            }
            changed|=before!=u.pos;
            if(previous!=cellAt(u.pos)) changedSight|=1<<side;
        }
    }
    for(const auto& ruin:std::as_const(sites)) if(ruin.hp<=0 && ruin.kind==Castle) {
        auto& town=towns[ruin.owner];
        // Promote a surviving completed keep only after all simultaneous hits.
        for(auto& keep:sites) if(keep.owner==ruin.owner && keep.kind==Keep && keep.hp>0 && keep.job!=Construct) {
            keep.kind=Castle;
            town.home=keep.cell;
            town.approach.clear();
            town.alive=true;
            changedSight=3;
            break;
        }
        if(!town.alive) lastDefeat=a.clock;
        // Stop sending reinforcements to ruins. Leave human orders intact.
        for(auto& u:troops) {
            if(u.owner%2==ruin.owner%2 || u.guarding || u.target()!=ruin.cell || !a.bot(u.owner)) continue;
            u.route.clear();
            towns[u.owner].raid=a.clock;
        }
    }
    const int oldClaim=claim, oldHolder=holder;
    pressure[0]=pressure[1]=0;
    for(const auto& u:std::as_const(troops)) {
        if(u.hp<=0 || !towns[u.owner].alive || distance(u.pos,centre)>statueRadius) continue;
        // Half a vote for presence, half for relative health, regardless of class.
        const int maximum=fighters[u.kind].hp;
        pressure[u.owner%2]+=50+(50*u.hp+maximum/2)/maximum;
    }
    const int lead=pressure[0]-pressure[1];
    if(!pressure[0] && !pressure[1]) {
        claim-=std::clamp(claim,-100,100);
    } else if(lead) {
        // A tie freezes both rings. Neutralisation cannot spill into a capture.
        const int step=std::clamp(std::abs(lead),25,160);
        if((lead>0 && claim<0) || (lead<0 && claim>0))
            claim-=std::clamp(claim,-2*step,2*step);
        else claim=std::clamp(claim+(lead>0?step:-step),-capturePoints,capturePoints);
    }
    if(!claim) holder=-1;
    if(claim==capturePoints) holder=0;
    if(claim==-capturePoints) holder=1;
    changed |= oldClaim!=claim || oldHolder!=holder;
    if(!changed) return false;
    if(troops.removeIf([&](const Troop& u){return u.hp<=0 || !towns[u.owner].alive;})) changedSight=3;
    int lostDepots=0;
    if(sites.removeIf([&](const Site& b){
        if(b.hp>0 && towns[b.owner].alive) return false;
        if(b.kind==Keep || b.kind==Castle || b.kind==Sawmill) lostDepots|=1<<b.owner;
        return true;
    })) {
        for(int s=0;s<towns.size();++s) if((lostDepots>>s)&1) assignHaul(s);
        changedSight=3;
    }
    int survivor[2]={-1,-1};
    for(int s=0;s<a.capacity;++s) if(towns[s].alive) survivor[s%2]=s;
    if(survivor[0]<0 || survivor[1]<0) {
        a.finished=true;
        a.winner=std::max(survivor[0],survivor[1]);
    }
    if(changedSight) sight(changedSight);
    return true;
}

QJsonObject Frontier::view(const Arcade& a,int s) const {
    const auto& t=towns[s];
    const auto& mask=fog[s%2];
    QJsonArray shown,units,homes,alive,results,guard;
    auto& map=knownTerrain[s%2];
    if(map.isEmpty()) for(int y=0;y<height;++y) map.append(mask.mid(y*width,width));
    for(const auto& village:towns) {
        homes.append(village.home);
        alive.append(village.alive);
        if(a.finished) results.append(QJsonArray{village.delivered,village.built,village.kills});
    }
    for(const auto& b:sites) if(mask.at(b.cell).isUpper()) {
        const bool own=s==b.owner;
        const bool visible=own || b.job==Construct;
        QJsonArray row{b.cell,b.owner,b.kind,b.hp,visible?b.job:Idle,visible && b.job!=Idle ? (b.due-a.clock+4)/5 : 0};
        if(own && (b.rally>=0 || !b.recruits.isEmpty())) {
            QJsonArray orders{b.rally};
            for(int kind:b.recruits) orders.append(kind);
            row.append(orders);
        }
        shown.append(row);
    }
    for(const auto& u:troops) if(mask.at(cellAt(u.pos)).isUpper()) {
        if(u.owner==s && u.guarding) guard.append(u.id);
        units.append(QJsonArray{u.id,u.owner,u.kind,qRound(u.pos.x()*10),qRound(u.pos.y()*10),u.hp,
                                u.owner==s?u.target():-1});
    }
    QJsonArray visibleShots;
    int lost=-1;
    for(const auto& shot:shots) {
        // Losing the last lookout removes sight. The owner still knows which
        // building fell, never who fired from outside the remaining vision.
        if(shot.lostBy==s && lost!=t.home) lost=shot.to;
        if(mask[shot.from].isUpper() && mask[shot.to].isUpper())
            visibleShots.append(QJsonArray{shot.from,shot.to,shot.kind});
    }
    // A settled flag already expresses full control. Only send intermediate progress.
    const int progress=std::abs(claim)==capturePoints ? 0 : claim;
    QJsonObject data{{"landscape",landscape},{"monument",QJsonArray{monument,holder,progress}},{"shots",visibleShots},
                     {"w",width},{"map",map},{"home",t.home},{"homes",homes},{"alive",alive},
                     {"sites",shown},{"units",units},{"gold",t.gold},{"wood",t.wood},{"workers",t.workers},
                     {"miners",t.miners},{"cap",limit(s)},{"pop",population(s)},{"tech",t.tech}};
    if(studied(t.tech,Sawmill)) data.insert("boats",true);
    if(lost>=0) data.insert("lost",lost);
    if(pressure[0] && pressure[1] && mask[monument].isUpper())
        data.insert("pressure",std::clamp((100*pressure[0])/(pressure[0]+pressure[1]),1,99));
    // Publish only the type of the next return trip, not a worker clock.
    int nextWorker=0, wait=cycle+1;
    for (int i=0;i<t.workers;++i) {
        const int remaining=cycle-(a.clock+workerOffset*i)%cycle;
        if (remaining<wait) { wait=remaining; nextWorker=i; }
    }
    data.insert("nextLoad",int(nextWorker>=t.miners));
    data.insert("haul",QJsonArray{t.haul[0].hub,t.haul[0].resource,t.haul[1].hub,t.haul[1].resource});
    int blocked=0;
    for(int k=0;k<2;++k) if(blockaded(s,t.haul[k])) blocked|=1<<k;
    if(blocked) data.insert("blocked",blocked);
    if(!guard.isEmpty()) data.insert("guard",guard);
    if(t.specialists) data.insert("specialists",t.specialists);
    if(const int i=offerIndex(t);i>=0 && t.alive && !a.finished)
        data.insert("offer",QJsonArray{disciplines[i],disciplines[i+1]});
    const int depot=woodDepot(s);
    if(depot>=0) data.insert("depot",depot);
    const auto reserve=[&](int k) {
        const int at=t.haul[k].resource;
        return at<0?0:int(deposits.at(at));
    };
    data.insert("supply",QJsonArray{reserve(0),reserve(1),yieldPerLoad(t,0,blocked&1,depot),
                                    yieldPerLoad(t,1,blocked&2,depot)});
    if(paying(s%2)) data.insert("statueActive",true);
    if(a.finished) data.insert("results",results);
    return data;
}

bool Frontier::valid(const QJsonObject& d,int n,bool finished) {
    const auto number=[](QJsonValue v,int lo,int hi) {
        return v.isDouble() && v.toInt(lo-1)>=lo && v.toInt(lo-1)<=hi;
    };
    const int width=d["w"].toInt(),height=mapSize(n),cells=height*height;
    if(width!=height || !number(d["landscape"],0,2) || d["map"].toArray().size()!=height || !number(d["home"],0,cells-1) ||
       !number(d["gold"],0,9999) || !number(d["wood"],0,9999) || !number(d["workers"],4,8) ||
       (d.contains("nextLoad") && !number(d["nextLoad"],0,1)) ||
       !number(d["miners"],0,d["workers"].toInt()) || !number(d["cap"],9,maxPopulation) || !number(d["pop"],4,maxPopulation) ||
       !number(d["tech"],0,(1<<Keep)-1) || d["homes"].toArray().size()!=n ||
       d["alive"].toArray().size()!=n || !d["sites"].isArray() || !d["units"].isArray() ||
       d["sites"].toArray().size()>n*maxSites || d["units"].toArray().size()>n*(maxPopulation-4)) return false;
    if(d.contains("supply")) {
        const auto supply=d["supply"].toArray();
        if(supply.size()!=4 || !number(supply[0],0,mineLoads) || !number(supply[1],0,treeLoads) ||
           !number(supply[2],2,10+woodBonus) || !number(supply[3],2,10+woodBonus)) return false;
    }
    if(d.contains("boats") && (!d["boats"].toBool() || !studied(d["tech"].toInt(),Sawmill))) return false;
    if(d.contains("lost") && !number(d["lost"],0,cells-1)) return false;
    const auto haul=d["haul"].toArray();
    if(haul.size()!=4 || (d.contains("blocked") && !number(d["blocked"],1,3))) return false;
    for(int k=0;k<4;++k) if(!number(haul[k],-(k%2),cells-1)) return false;
    const auto specialists=d["specialists"].toInt();
    const int chosen=std::popcount(unsigned(specialists)), studiedCount=std::popcount(unsigned(d["tech"].toInt()));
    if(d.contains("specialists") && (!number(d["specialists"],2,126) || (specialists&1) ||
       chosen>3 || 2*chosen>studiedCount+1)) return false;
    if(d.contains("offer")) {
        const auto offer=d["offer"].toArray();
        if(finished || chosen>=3 || 2*chosen>=studiedCount || offer.size()!=2 || offer[0]==offer[1]) return false;
        for(auto kind:offer) if(!number(kind,Soldier,Catapult) || studied(specialists,kind.toInt())) return false;
    }
    const auto relic=d["monument"].toArray();
    if(relic.size()!=3 || relic[0].toInt(-1)!=cells/2 || !number(relic[1],-1,1) ||
       !number(relic[2],1-capturePoints,capturePoints-1) ||
       (d.contains("pressure") && !number(d["pressure"],1,99)) ||
       (d.contains("statueActive") && (!d["statueActive"].toBool() || relic[1].toInt()<0)) || !d["shots"].isArray() ||
       d["shots"].toArray().size()>(maxPopulation+buildings[Tower].limit)*n) return false;
    for(auto item:d["shots"].toArray()) {
        const auto hit=item.toArray();
        if(hit.size()!=3 || !number(hit[0],0,cells-1) || !number(hit[1],0,cells-1) || !number(hit[2],0,unitCount-1)) return false;
    }
    for(auto row:d["map"].toArray()) {
        const auto line=row.toString();
        if(line.size()!=width) return false;
        for(QChar c:line) if(!QStringLiteral("?GMFWBRgmfwbr").contains(c)) return false;
    }
    for(auto c:d["homes"].toArray()) if(!number(c,0,cells-1)) return false;
    for(auto b:d["alive"].toArray()) if(!b.isBool()) return false;
    QSet<int> seen;
    QVector<int> siteCounts(n*siteCount), unitCounts(n);
    for(auto item:d["sites"].toArray()) {
        const auto b=item.toArray();
        if((b.size()!=6 && b.size()!=7) || !number(b[0],0,cells-1) || !number(b[1],0,n-1) || !number(b[2],0,siteCount-1) ||
           !number(b[3],1,buildings[b[2].toInt()].hp) || !number(b[4],0,Repair) || !number(b[5],0,maxJobSeconds) ||
           seen.contains(b[0].toInt())) return false;
        const int kind=b[2].toInt();
        const auto orders=b.at(6).toArray();
        if(b.size()==7) {
            if(orders.isEmpty() || orders.size()>1+trainingSlots || !number(orders[0],-1,cells-1) ||
               (orders[0]!=-1 && !recruitsFighters(kind)) || b[4]==Construct) return false;
            for(int i=1;i<orders.size();++i)
                if(!number(orders[i],Worker,unitCount-1) || fighters[orders[i].toInt()].site!=kind) return false;
        }
        if((orders.size()>1)!=(b[4]==Train)) return false;
        if(++siteCounts[b[1].toInt()*siteCount+kind]>buildings[kind].limit) return false;
        seen.insert(b[0].toInt());
    }
    if(d.contains("depot") && !number(d["depot"],0,cells-1)) return false;
    seen.clear();
    for(auto item:d["units"].toArray()) {
        const auto u=item.toArray();
        if(u.size()!=7 || !number(u[0],1,1000000000) || !number(u[1],0,n-1) || !number(u[2],1,unitCount-1) ||
           !number(u[3],0,(width-1)*10) || !number(u[4],0,(height-1)*10) || !number(u[5],1,fighters[u[2].toInt()].hp) ||
           !number(u[6],-1,cells-1) || seen.contains(u[0].toInt())) return false;
        if(++unitCounts[u[1].toInt()]>maxPopulation-4) return false;
        seen.insert(u[0].toInt());
    }
    if(d.contains("guard")) {
        const auto guard=d["guard"].toArray();
        if(guard.isEmpty() || guard.size()>maxPopulation-4) return false;
        for(auto id:guard) if(!seen.remove(id.toInt(-1))) return false;
    }
    if(!finished) return !d.contains("results");
    if(d["results"].toArray().size()!=n) return false;
    for(auto item:d["results"].toArray()) {
        if(item.toArray().size()!=3) return false;
        for(auto x:item.toArray()) if(!number(x,0,1000000000)) return false;
    }
    return true;
}
