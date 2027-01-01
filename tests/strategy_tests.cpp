#include "../src/channel_game.hpp"
#include <QJsonArray>
#include <QJsonDocument>
#include <QTest>
#include <cmath>
#include <numbers>

namespace {
const QString host(64, 'a'), guest(64, 'b');
struct Match {
    ChannelGame game;
    QString id;
    qint64 now = 0;
    explicit Match(quint32 seed) : game(seed) {}
    bool start(const QString& mode) {
        if (!game.start(host,"Host",now++,500,{{"game",mode},{"capacity",2},{"teams",2}})) return false;
        id = view()["id"].toString();
        return act(guest,"join") && act(host,"launch");
    }
    bool act(const QString& who, const QString& op, const QJsonObject& data = {}) {
        return game.act(id,view(who)["round"].toInt(),who,who==host?"Host":"Guest",op,data,now++).accepted;
    }
    QJsonObject view(const QString& who = {}) const { return game.view(who.isEmpty()?host:who); }
    QJsonObject data() const { return view()["data"].toObject(); }
    bool play(const QString& who, const QJsonObject& in) { return act(who,"play",in); }
    bool tick(int n) {
        while (n-- > 0) if (!game.advanceComputer(now++).accepted) return false;
        return true;
    }
    bool collectBaton(bool versusBot=false) {
        if (!game.start(host,"Host",now++,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode","baton"},{"duration",90}}))
            return false;
        id=view()["id"].toString();
        if ((!versusBot && !act(guest,"join")) || !act(host,"launch") || data()["grip"].toInt(-1)!=0) return false;
        const int width=data()["w"].toInt(), height=data()["h"].toInt();
        for (int step=0;step<200;++step) {
            const auto arena=data();
            const auto token=arena["token"].toArray();
            if (token[2].toInt()!=-1) return token[2].toInt()==0;
            const int head=arena["snakes"].toArray()[0].toArray()[0].toInt();
            const double dx=std::remainder(token[0].toInt()-head%width,double(width));
            const double dy=std::remainder(token[1].toInt()-head/width,double(height));
            if (!play(host,{{"op","steer"},{"angle",std::atan2(dy,dx)}}) || !tick(1)) return false;
        }
        return false;
    }
};

// Both mission pads are two tiles off the open lane. Walk the pilots
// there for tests that need a clear shot or a straight run at the objective.
bool enterNeonLane(Arcade& game, int first = 0) {
    for (int tick = 0; tick <= 10; ++tick) {
        for (int seat = first; seat < 2; ++seat) {
            const bool east = game.view(seat)["pilots"].toArray()[seat].toArray()[0].toDouble() > 13.5;
            if (!game.act(seat, {{"op","walk"},{"x",tick < 10 ? .2/.205 : 0.},{"y",0},
                                 {"angle",east ? std::numbers::pi : 0.}})) return false;
        }
        if (tick < 10) game.tick();
    }
    return true;
}
}

class StrategyTests final : public QObject {
    Q_OBJECT
private slots:
    void cloudWeatherStaysSeededAndFixedAcrossWaves() {
        QSet<int> conditions;
        for(int seed=1;seed<=12;++seed) {
            Arcade game, repeat;
            game.game=repeat.game="cloud";
            QVERIFY(game.arrangeSeats(2,2));
            QVERIFY(repeat.arrangeSeats(2,2));
            game.launch(2,seed);
            repeat.launch(2,seed);
            const int wind=game.view(0)["wind"].toInt();
            QCOMPARE(repeat.view(0)["wind"].toInt(),wind);
            conditions.insert(wind);
            for(int t=0;t<400 && !game.finished && game.view(0)["wave"].toInt()<3;++t) {
                if(!game.view(0)["fighting"].toBool())
                    for(int seat=0;seat<2;++seat) for(int slot=0;slot<4;++slot)
                        QVERIFY(game.act(seat,{{"op","place"},{"lane",0},{"slot",slot},{"kind",1}}));
                game.tick();
                QCOMPARE(game.view(0)["wind"].toInt(),wind);
                QCOMPARE(game.view(1)["wind"].toInt(),wind);
            }
            QVERIFY(game.view(0)["wave"].toInt()>=3);
        }
        QVERIFY(conditions.size()>1);
        Match reconnect(21);
        QVERIFY(reconnect.start("cloud"));
        const int wind=reconnect.data()["wind"].toInt();
        for(int slot=0;slot<4;++slot)
            QVERIFY(reconnect.play(host,{{"op","place"},{"lane",0},{"slot",slot},{"kind",1}}));
        QVERIFY(reconnect.game.end("disconnected",guest));
        QVERIFY(reconnect.tick(10));
        QVERIFY(reconnect.game.resume(guest));
        QCOMPARE(reconnect.view(guest)["data"].toObject()["wind"].toInt(),wind);
    }

    void cloudOppositeMarchesCanBreakBothKeepsInTheSameStep() {
        Match m(1);
        QVERIFY(m.start("cloud"));
        for (int wave=0;wave<4;++wave) {
            for (int slot=0;slot<4;++slot) {
                QVERIFY(m.play(host,{{"op","place"},{"lane",0},{"slot",slot},{"kind",2}}));
                QVERIFY(m.play(guest,{{"op","place"},{"lane",1},{"slot",slot},{"kind",2}}));
            }
            for (int step=0;step<300 && m.game.computerPending();++step) QVERIFY(m.tick(1));
            const int remaining=32-8*(wave+1);
            QCOMPARE(m.data()["lives"].toArray(),QJsonArray({remaining,remaining}));
        }
        for(const auto& who : {host,guest}) {
            const auto view=m.view(who);
            QVERIFY(ChannelGame::validView(view));
            QCOMPARE(view["phase"].toString(),QStringLiteral("finished"));
            QVERIFY(view["winner"].toString().isEmpty());
        }
    }

    void stormSimultaneousControlGoalsAreADraw() {
        // With these two outer approaches, the rotating bonus evens out at 60.
        Match m(33);
        QVERIFY(m.start("storm"));
        QVERIFY(m.play(guest,{{"op","deploy"},{"lane",2},{"kind",0}}));
        QVERIFY(m.play(host,{{"op","deploy"},{"lane",0},{"kind",0}}));
        for (int step=0;step<1200 && m.game.active();++step) QVERIFY(m.tick(1));
        for(const auto& who : {host,guest}) {
            const auto view=m.view(who);
            QVERIFY(ChannelGame::validView(view));
            QCOMPARE(view["data"].toObject()["points"].toArray(),QJsonArray({60,60}));
            QCOMPARE(view["phase"].toString(),QStringLiteral("finished"));
            QVERIFY(view["winner"].toString().isEmpty());
        }
    }

    void cloudOpponentsVaryTheirOpeningAcrossMatchesButRepeatTheSameSeed() {
        QSet<QByteArray> openings;
        for(int seed=1;seed<=24;++seed) {
            QByteArray first;
            for(int run=0;run<2;++run) {
                Match m(seed);
                QVERIFY(m.game.start(host,"Host",0,500,{{"game","cloud"},{"capacity",2},{"teams",2}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(host,"launch"));
                QVERIFY(m.data()["units"].toArray().isEmpty());
                for(int slot=0;slot<4;++slot)
                    QVERIFY(m.play(host,{{"op","place"},{"lane",0},{"slot",slot},{"kind",0}}));
                QJsonArray deployment;
                for(auto row:m.data()["units"].toArray()) {
                    auto unit=row.toArray();
                    if(unit[0].toInt()==1) deployment.append(QJsonArray{unit[1],unit[2],unit[3]});
                }
                QCOMPARE(deployment.size(),4);
                const auto pattern=QJsonDocument(deployment).toJson(QJsonDocument::Compact);
                if(run) QCOMPARE(pattern,first);
                else first=pattern;
                openings.insert(pattern);
            }
        }
        QVERIFY(openings.size()>=4);
    }

    void frontierBalancesOddHumanCountsWithOneBot() {
        for (int seats : {2, 4, 6, 8, 10, 12}) {
            Match m(32);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",seats},{"teams",2}}));
            m.id = m.view()["id"].toString();
            for (int i=1; i<seats-1; ++i)
                QVERIFY(m.act(QString::number(i,16).rightJustified(64,'0'),"join"));
            QVERIFY(m.act(host,"launch"));
            QVERIFY(ChannelGame::validView(m.view()));
            const auto players = m.view()["players"].toArray();
            QCOMPARE(players.size(), seats);
            int bots=0, firstTeam=0;
            for (const auto player : players) {
                bots += player.toObject()["computer"].toBool();
                firstTeam += player.toObject()["team"].toInt()==0;
            }
            QCOMPARE(bots,1);
            QCOMPARE(firstTeam,seats/2);
        }
    }

    void frontierDoesNotPublishWorkerAnimationFrames() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        const auto initial=m.data();
        QCOMPARE(initial["nextLoad"].toInt(-1),1); // Wood, not a local animation clock.
        for(int i=1;i<4;++i) {
            const auto update=m.game.advanceComputer(m.now++);
            QVERIFY(update.accepted);
            QVERIFY(!update.changed);
            QCOMPARE(m.data(),initial);
        }
        QVERIFY(m.game.advanceComputer(m.now++).changed);
        QVERIFY(m.data()["wood"].toInt()>initial["wood"].toInt());
    }

    void frontierEveryStartingVillageHasAVisibleRetreatBeyondItsBuildingRadius() {
        for(int seats:{2,4,6,8,10,12}) for(int seed=1;seed<=12;++seed) {
            Arcade a;
            a.game="frontier";
            QVERIFY(a.arrangeSeats(seats,2));
            a.launch(seats,seed);
            for(int i=0;i<175;++i) a.tick(); // Fund research and the forward keep.
            QVector<int> refuges;
            for(int s=0;s<seats;++s) {
                const auto d=a.view(s);
                const int w=d["w"].toInt(), home=d["home"].toInt();
                const int dx=home%w-w/2, dy=home/w-w/2;
                const int step=std::abs(dx)>=std::abs(dy)?(dx>0?1:-1):(dy>0?w:-w);
                const int refuge=home+6*step;
                refuges.append(refuge);
                QVERIFY(refuge>=0 && refuge<w*w);
                QCOMPARE(std::abs(refuge/w-home/w)+std::abs(refuge%w-home%w),6);
                QCOMPARE(d["map"].toArray()[refuge/w].toString().at(refuge%w),QChar('G'));
                QVERIFY(a.act(s,{{"op","research"},{"cell",home}}));
                QVERIFY(a.act(s,{{"op","move"},{"cell",refuge},{"id",0},{"kind",2}}));
            }
            for(int i=0;i<60;++i) a.tick();
            for(int s=0;s<seats;++s)
                QVERIFY(a.act(s,{{"op","build"},{"kind",9},{"cell",refuges[s]}}));
        }
    }

    void frontierSurvivingKeepTakesOverAfterCastleFalls_data() {
        QTest::addColumn<int>("seed");
        QTest::newRow("original village") << 96;
        QTest::newRow("northern edge") << 6;
    }

    void frontierSurvivingKeepTakesOverAfterCastleFalls() {
        QFETCH(int,seed);
        Match m(seed);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        const int enemy=m.view(guest)["data"].toObject()["home"].toInt();
        const int dx=home%w-w/2, dy=home/w-w/2;
        const int refuge=home+6*(std::abs(dx)>=std::abs(dy)?(dx>0?1:-1):(dy>0?w:-w));
        QVERIFY(m.play(host,{{"op","research"},{"cell",home}}));
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",refuge}}));
        QVERIFY(m.play(guest,{{"op","build"},{"cell",enemy+1},{"kind",6}}));
        QVERIFY(m.tick(64));
        QVERIFY(m.play(host,{{"op","build"},{"kind",9},{"cell",refuge}}));
        QVERIFY(m.play(guest,{{"op","build"},{"cell",enemy-1},{"kind",8}}));
        QVERIFY(m.tick(220));
        for(int i=0;i<3;++i)
            QVERIFY(m.play(guest,{{"op","train"},{"cell",enemy-1},{"kind",6}}));
        QVERIFY(m.tick(130));
        QCOMPARE(m.data()["home"].toInt(),home);
        QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",home}}));
        for(int i=0;i<500 && m.data()["home"]==home;++i) QVERIFY(m.tick(1));
        QVERIFY(m.game.active());
        QCOMPARE(m.data()["home"].toInt(),refuge);
        QCOMPARE(m.data()["lost"].toInt(-1),home);
        const auto attacker=m.view(guest)["data"].toObject();
        QVERIFY(!attacker.contains("lost"));
        // A human's ground order survives even when the enemy promotes a keep.
        bool holding=false;
        for(auto unit:attacker["units"].toArray()) {
            const auto row=unit.toArray();
            if(row[1].toInt()!=1 || row[2].toInt()!=Frontier::Catapult) continue;
            QVERIFY(row[6].toInt()!=refuge);
            holding|=row[6].toInt()==home;
        }
        QVERIFY(holding);
        auto invalid=m.view();
        auto data=m.data();
        data["lost"]=w*w;
        invalid["data"]=data;
        QVERIFY(!ChannelGame::validView(invalid));
        QCOMPARE(m.data()["cap"].toInt(),9);
        QVERIFY(m.play(host,{{"op","train"},{"cell",refuge},{"kind",0}}));
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(ChannelGame::validView(m.view(guest)));
        if(seed==6) {
            QVERIFY(refuge/w<4);
            QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",enemy}}));
            QVERIFY(m.game.end("disconnected",host));
            QVERIFY(m.tick(120));
            QVERIFY(m.game.active());
            QVERIFY(ChannelGame::validView(m.view(guest)));
        }
    }

    void frontierForwardKeepNeedsAScoutAndExtendsConstruction() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        const int enemy=m.view(guest)["data"].toObject()["home"].toInt();
        const auto build=[&](int k,int c){return m.play(host,{{"op","build"},{"kind",k},{"cell",c}});};
        QVERIFY(!build(9,home+1));
        QVERIFY(!build(9,enemy));
        QVERIFY(m.play(host,{{"op","research"},{"cell",home}}));
        QVERIFY(m.tick(40));
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",m.data()["monument"].toArray().first()}}));
        QVERIFY(m.tick(16));
        const auto d=m.data();
        int site=-1, next=-1;
        for(auto item:d["units"].toArray()) {
            auto u=item.toArray();
            if(u[1].toInt()!=0 || u[2].toInt()!=2) continue;
            const auto open=[&](int c){return c>=0 && c<w*w && d["map"].toArray()[c/w].toString().at(c%w)=='G' &&
                std::hypot(c%w-home%w,c/w-home/w)>5 && std::hypot(c%w-w/2,c/w-w/2)>3.5;};
            for(int c=0;c<w*w;++c) if(open(c) && open(c+1) &&
               std::hypot(c%w-u[3].toInt()/10.,c/w-u[4].toInt()/10.)<2.8) {site=c;next=c+1;break;}
        }
        QVERIFY(site>=0);
        QVERIFY(!build(10,next));
        QVERIFY(build(9,site));
        QVERIFY(!build(10,next));
        QVERIFY(m.tick(90));
        QVERIFY(m.data()["cap"].toInt()>9);
        QVERIFY(build(10,next));
        QVERIFY(!m.play(guest,{{"op","sell"},{"cell",site}}));
        QVERIFY(m.tick(40));
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(m.play(host,{{"op","sell"},{"cell",site}}));
        QCOMPARE(m.data()["cap"].toInt(),9);
    }

    void frontierWallLinesAreAtomicAndUseTheSamePriceAsSingleGates() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const auto initial=m.data();
        const int home=initial["home"].toInt(), w=initial["w"].toInt();
        const auto build=[&](int from,int to) {
            return m.play(host,{{"op","build"},{"kind",Frontier::Wall},{"cell",from},{"to",to}});
        };
        QVERIFY(!build(home-1,home+1)); // Cannot overwrite the castle.
        QVERIFY(!build(home-w,home+1));
        QVERIFY(!build(home-w,w*w));
        QCOMPARE(m.data(),initial);
        QVERIFY(build(home-w-1,home-w+1));
        const auto after=m.data();
        QCOMPARE(after["sites"].toArray().size(),4);
        QCOMPARE(after["gold"].toInt(),initial["gold"].toInt()-24);
        QCOMPARE(after["wood"].toInt(),initial["wood"].toInt()-54);
        QVERIFY(!build(home-w+2,home-w));
        QCOMPARE(m.data(),after);
        QVERIFY(m.tick(16));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierRedirectsOnlyTheSelectedSupplyAndRejectsForeignDeposits() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const auto initial=m.data();
        const auto haul=initial["haul"].toArray();
        const auto reroute=[&](int from) { return m.play(host,{{"op","divert"},{"cell",from}}); };
        QVERIFY(!reroute(m.view(guest)["data"].toObject()["haul"].toArray()[1].toInt()));
        for(int slot:{1,3}) {
            const int from=haul[slot].toInt();
            QVERIFY(reroute(from));
            const auto now=m.data()["haul"].toArray();
            QVERIFY(now[slot]!=from && now[slot].toInt()>=0);
            QVERIFY(!reroute(from));
            if(slot==1) QCOMPARE(now[3],haul[3]);
            QVERIFY(ChannelGame::validView(m.view()));
        }
        QCOMPARE(m.data()["gold"],initial["gold"]);
    }

    void frontierRaidOnlyCutsTheThreatenedSupplyUntilItsOwnerReroutes() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const auto d=m.data();
        const int home=d["home"].toInt(), w=d["w"].toInt(), mine=d["haul"].toArray()[1].toInt();
        // Leave the mine unguarded. An enemy knight stays just outside castle range.
        QVERIFY(m.play(host,{{"op","move"},{"cell",home+4*w},{"guard",true},{"id",0},{"kind",0}}));
        QVERIFY(m.play(guest,{{"op","move"},{"cell",mine-w},{"id",0},{"kind",Frontier::Knight}}));
        QVERIFY(m.tick(145));
        const auto before=m.data();
        QCOMPARE(before["blocked"],1);
        QVERIFY(!m.view(guest)["data"].toObject().contains("blocked"));
        QVERIFY(m.tick(25));
        const auto underAttack=m.data();
        QCOMPARE(underAttack["gold"].toInt()-before["gold"].toInt(),4);
        QCOMPARE(underAttack["wood"].toInt()-before["wood"].toInt(),14);
        QVERIFY(m.play(host,{{"op","divert"},{"cell",mine}}));
        QVERIFY(!m.data().contains("blocked"));
        QVERIFY(m.tick(25));
        QCOMPARE(m.data()["gold"].toInt()-underAttack["gold"].toInt(),14);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierSellingAnUnrelatedBuildingPreservesTheChosenSupplies() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int at=m.data()["home"].toInt()+1;
        QVERIFY(m.play(host,{{"op","build"},{"kind",Frontier::Barracks},{"cell",at}}));
        QVERIFY(m.tick(60));
        const int mine=m.data()["haul"].toArray()[1].toInt();
        QVERIFY(m.play(host,{{"op","divert"},{"cell",mine}}));
        const auto chosen=m.data()["haul"].toArray();
        QVERIFY(m.play(host,{{"op","sell"},{"cell",at}}));
        QCOMPARE(m.data()["haul"].toArray(),chosen);
    }

    void frontierForecastTracksDeliveredSuppliesAndOnlyOwnStocks() {
        Match m(42);
        QVERIFY(m.start("frontier"));
        const auto initial=m.data();
        QCOMPARE(initial["supply"].toArray(),QJsonArray({160,90,7,7}));
        QVERIFY(m.play(host,{{"op","assign"},{"miners",3}}));
        QVERIFY(m.tick(25));
        const auto d=m.data();
        QCOMPARE(d["supply"].toArray(),QJsonArray({157,89,7,7}));
        QCOMPARE(d["gold"].toInt()-initial["gold"].toInt(),3*d["supply"].toArray()[2].toInt());
        QCOMPARE(d["wood"].toInt()-initial["wood"].toInt(),d["supply"].toArray()[3].toInt());
        QCOMPARE(m.view(guest)["data"].toObject()["supply"].toArray(),QJsonArray({158,88,7,7}));
        auto bad=m.view(); auto edit=d;
        edit["supply"]=QJsonArray{161,89,7,7};bad["data"]=edit;
        QVERIFY(!ChannelGame::validView(bad));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierRiverOrdersNeedResearchAndAnExploredLaunch() {
        Match m(42);
        QVERIFY(m.start("frontier"));
        const auto initial=m.data();
        const int home=initial["home"].toInt(), w=initial["w"].toInt(), mill=home+2*w;
        int lake=-1;
        for(int i=0;i<w*w;++i) {
            if(initial["map"].toArray()[i/w].toString().at(i%w)=='W') { lake=i; break; }
        }
        QVERIFY(lake>=0);
        const auto sail=[&](int at) {
            return m.play(host,{{"op","move"},{"id",0},{"kind",Frontier::Soldier},{"cell",at}});
        };
        QVERIFY(!sail(lake));
        QVERIFY(m.play(host,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",mill}}));
        QVERIFY(m.tick(100));
        QVERIFY(!sail(lake));
        QVERIFY(m.play(host,{{"op","research"},{"cell",mill}}));
        QVERIFY(m.tick(38));
        QVERIFY(sail(lake));
        QVERIFY(m.tick(62));
        const auto position=[&] {
            const auto u=m.data()["units"].toArray()[0].toArray();
            return qRound(u[3].toInt()/10.)+w*qRound(u[4].toInt()/10.);
        };
        QCOMPARE(position(),lake);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(!m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",lake}}));
        QVERIFY(!m.play(host,{{"op","build"},{"kind",Frontier::Tower},{"cell",lake}}));
        QVERIFY(sail(home));
        QVERIFY(m.tick(62));
        QVERIFY(position()!=lake);
        const int dry=position();
        QCOMPARE(m.data()["map"].toArray()[dry/w].toString().at(dry%w),'G');
        QVERIFY(std::abs(dry%w-home%w)<=2 && std::abs(dry/w-home/w)<=2);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierFlankingOrderPassesTheChosenWaypointBeforeReturningHome() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const auto d=m.data();
        const int w=d["w"].toInt(), home=d["home"].toInt();
        auto via=[&](int v){return m.play(host,{{"op","move"},{"kind",Frontier::Soldier},{"id",0},
                                              {"cell",home},{"via",v}});};
        QVERIFY(!via(-1));
        QVERIFY(!via(w*w));
        QVERIFY(!via(home));
        QVERIFY(via(home+3));
        bool seen=false;
        for(int i=0;i<30;++i) {
            QVERIFY(m.tick(1));
            const auto u=m.data()["units"].toArray()[0].toArray();
            // A 200 ms step can cross the turn and already start the return.
            if(std::abs(u[3].toInt()-10*(home%w+3))<=2 && std::abs(u[4].toInt()-10*(home/w))<=2) seen=true;
        }
        QVERIFY(seen);
        QCOMPARE(m.data()["units"].toArray()[0].toArray()[6],-1);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierMirroredMountainPassesAndIslandsVaryTheApproach() {
        QSet<int> layouts;
        for(int seed=1;seed<=36;++seed) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            const auto d=m.data();
            QVERIFY(d.contains("landscape"));
            layouts.insert(d["landscape"].toInt());
            auto bad=m.view();auto copy=d;copy["landscape"]=8;bad["data"]=copy;
            QVERIFY(!ChannelGame::validView(bad));
            QVERIFY(ChannelGame::validView(m.view()));
        }
        QCOMPARE(layouts.size(),3);
    }

    void frontierGuardsHoldTheirLineAndCanBeRecalled() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        const int dest=home+2*w;
        const auto press=[&](int at) {
            return m.play(host,{{"op","move"},{"cell",at},{"kind",0},{"id",0},{"guard",true}});
        };
        QVERIFY(!press(-1));
        QVERIFY(press(dest));
        QVERIFY(m.tick(30));
        const auto guards=m.data()["guard"].toArray();
        QCOMPARE(guards.size(),2);
        // North/south orders form a horizontal screen perpendicular to the advance.
        const auto line=m.data()["units"].toArray();
        QCOMPARE(line[0].toArray()[4].toInt(),10*(dest/w));
        QCOMPARE(line[1].toArray()[4].toInt(),10*(dest/w));
        QVERIFY(line[0].toArray()[3]!=line[1].toArray()[3]);
        QVERIFY(!m.view(guest)["data"].toObject().contains("guard"));
        QVERIFY(ChannelGame::validView(m.view()));
        auto bad=m.view();auto copy=m.data();copy["guard"]=QJsonArray{guards[0],guards[0]};bad["data"]=copy;
        QVERIFY(!ChannelGame::validView(bad));
        QVERIFY(m.play(host,{{"op","move"},{"cell",home},{"kind",0},{"id",0}}));
        QVERIFY(!m.data().contains("guard"));
    }

    void frontierEscortUsesOneNearbyFighterAndNeverTakesOrdersForAnEnemy() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int mine=m.data()["haul"].toArray()[1].toInt();
        const QJsonObject order{{"op","escort"},{"cell",mine}};
        QVERIFY(!m.play(guest,order));
        QVERIFY(m.play(host,order));
        QCOMPARE(m.data()["guard"].toArray().size(),1);
        int assigned=0;
        for(auto item:m.data()["units"].toArray()) assigned+=item.toArray()[6]==mine;
        QCOMPARE(assigned,1);
        QVERIFY(m.tick(35));
        QCOMPARE(m.data()["guard"].toArray().size(),1);
    }

    void frontierCompletedOutpostSuppliesItsOwnMineAndReturnsControlWhenSold() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        const int dx=home%w-w/2, dy=home/w-w/2;
        const int step=std::abs(dx)>=std::abs(dy)?(dx>0?1:-1):(dy>0?w:-w);
        const int fort=home+6*step;
        QVERIFY(m.play(host,{{"op","move"},{"cell",fort},{"id",0},{"kind",2}}));
        QVERIFY(m.play(host,{{"op","research"},{"cell",home}}));
        QVERIFY(m.tick(60));
        QVERIFY(m.play(host,{{"op","build"},{"cell",fort},{"kind",Frontier::Keep}}));
        QVERIFY(m.tick(72));
        QCOMPARE(m.data()["haul"].toArray()[0],fort);
        int before=m.data()["gold"].toInt();
        QVERIFY(m.tick(25));
        QCOMPARE(m.data()["gold"].toInt()-before,24);
        QVERIFY(m.play(host,{{"op","sell"},{"cell",fort}}));
        QCOMPARE(m.data()["haul"].toArray()[0],home);
        before=m.data()["gold"].toInt();
        QVERIFY(m.tick(25));
        QCOMPARE(m.data()["gold"].toInt()-before,20);
    }

    void frontierRaidsUseSurveyedWaterAndKeepLandTroopsOnTheBridges() {
        for(int seed=1;seed<=8;++seed) {
            Arcade game;
            game.game="frontier";
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            game.substitutes.insert(0,host);
            game.substitutes.insert(1,guest);
            for(int t=0;t<2200 && !game.finished;++t) {
                game.tick();
                if(t%5) continue;
                for(int seat:{0,1}) {
                    const auto d=game.view(seat);
                    const int w=d["w"].toInt();
                    bool afloat=false, onLand=false;
                    for(const auto item:d["units"].toArray()) {
                        const auto u=item.toArray();
                        if(u[1]!=seat) continue;
                        const int x=qRound(u[3].toInt()/10.), y=qRound(u[4].toInt()/10.);
                        if(d["map"].toArray()[y].toString().at(x)=='W') {
                            QVERIFY(d["boats"].toBool());
                            afloat=true;
                        } else if(u[6].toInt()>=0) onLand=true;
                    }
                    if(afloat && onLand) return;
                }
            }
        }
        QFAIL("No split river raid in eight bot matches");
    }

    void frontierBotsBuildConnectedDefencesAndTakeEconomicOutposts() {
        bool wall=false, outpost=false;
        for(int seed=1;seed<=12 && !(wall && outpost);++seed) {
            Arcade game;
            game.game="frontier";
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            game.substitutes.insert(0,host);
            game.substitutes.insert(1,guest);
            for(int t=1;t<=1350 && !game.finished;++t) {
                game.tick();
                if(t%6) continue;
                for(int seat:{0,1}) {
                    const auto d=game.view(seat);
                    const int w=d["w"].toInt();
                    QSet<int> gates;
                    for(auto item:d["sites"].toArray()) {
                        const auto b=item.toArray();
                        if(b[1]!=seat) continue;
                        const int cell=b[0].toInt();
                        if(b[2]==Frontier::Keep && d["haul"].toArray()[0]==cell) outpost=true;
                        if(b[2]==Frontier::Wall && b[4]==Frontier::Construct) gates.insert(cell);
                    }
                    for(int cell:gates)
                        if((gates.contains(cell+1) && gates.contains(cell+2)) ||
                           (gates.contains(cell+w) && gates.contains(cell+2*w))) wall=true;
                }
                if(wall && outpost) break;
            }
        }
        QVERIFY(wall);
        QVERIFY(outpost);
    }

    void frontierBotCanSecureASecondMineBeforeItsFirstMajorOffensive() {
        // A quiet start gives an explorer time to scout a deposit and build.
        for(int seed=1;seed<=12;++seed) {
            Arcade game;
            game.game="frontier";
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            game.substitutes.insert(1,guest);
            for(int t=1;t<=450 && !game.finished;++t) {
                game.tick();
                if(t%10) continue;
                const auto d=game.view(1);
                const auto haul=d["haul"].toArray();
                if(haul[0]!=d["home"] && haul[1].toInt()>=0 && d["alive"].toArray()[0].toBool()) {
                    for(auto row:d["sites"].toArray()) {
                        const auto b=row.toArray();
                        if(b[1]==1 && b[2]==Frontier::Keep && b[0]==haul[0] && b[4]!=Frontier::Construct) return;
                    }
                }
            }
        }
        QFAIL("No bot supplied a mine from its own outpost in the first 90 seconds");
    }

    void frontierDistantGarrisonsDoNotKeepFullArmiesOnPermanentAlert() {
        Arcade game;
        game.game="frontier";
        QVERIFY(game.arrangeSeats(12,2));
        QRandomGenerator map(1);
        game.launch(12,map.generate());
        for(int i=0;i<12;++i) game.substitutes.insert(i,QString::number(i));
        // A long battle is fine. All twelve seats waiting on a distant garrison is not.
        for(int t=0;t<9000 && !game.finished;++t) game.tick();
        if(game.finished) return;
        const auto initial=game.view(0)["alive"].toArray();
        for(int t=0;t<1200 && !game.finished;++t) {
            game.tick();
            if(t%50) continue;
            for(int i=0;i<12;++i) {
                if(!initial[i].toBool()) continue;
                const auto d=game.view(i);
                if(d["alive"].toArray()!=initial) return;
                const auto homes=d["homes"].toArray();
                for(auto row:d["units"].toArray()) {
                    const auto u=row.toArray();
                    if(u[1]!=i || u[6].toInt()<0) continue;
                    for(int j=1-i%2;j<12;j+=2) if(initial[j].toBool() && homes[j]==u[6]) return;
                }
            }
        }
        QVERIFY2(game.finished,"Neither army pushed towards an enemy village for four minutes");
    }

    void frontierHarvestExhaustsDepositsWithoutSendingWorkerPositions() {
        Match m(42);
        QVERIFY(m.start("frontier"));
        const auto first=m.data();
        const int w=first["w"].toInt();
        const auto haul=first["haul"].toArray();
        QCOMPARE(haul.size(),4);
        const int mine=haul[1].toInt();
        QVERIFY(mine>=0);
        QCOMPARE(first["map"].toArray()[mine/w].toString().at(mine%w),'M');
        QVERIFY(m.tick(2500));
        QCOMPARE(m.data()["map"].toArray()[mine/w].toString().at(mine%w),'G');
        QVERIFY(m.data()["haul"].toArray()[1]!=mine);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierIdleGarrisonInterceptsRaidersButDoesNotOverrideMarchOrders() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int home=m.data()["home"].toInt(), centre=m.data()["monument"].toArray()[0].toInt();
        const auto army=m.data()["units"].toArray();
        const int scout=army[0].toArray()[0].toInt();
        QVERIFY(m.play(host,{{"op","move"},{"cell",centre},{"kind",0},{"id",scout}}));
        QVERIFY(m.play(guest,{{"op","move"},{"cell",home},{"kind",0},{"id",0}}));
        bool sortie=false;
        for(int i=0;i<130 && !sortie;++i) {
            QVERIFY(m.tick(1));
            const auto view=m.data();
            const auto units=view["units"].toArray();
            for(auto item:units) {
                const auto row=item.toArray();
                if(row[1]!=0 || row[6]==-1) continue;
                if(row[0]==scout) {
                    if(i<20) QCOMPARE(row[6].toInt(),centre);
                } else if(row[6]!=home) {
                    QVERIFY(std::any_of(units.begin(),units.end(),[](auto u){return u.toArray()[1]==1;}));
                    sortie=true;
                }
            }
        }
        QVERIFY(sortie);
    }

    void frontierBotsReactToVisibleRaidsAndIgnorePrivateResearch() {
        for(int seed:{1,3,7,9,23,52}) {
            Arcade quiet;
            quiet.game="frontier";
            QVERIFY(quiet.arrangeSeats(2,2));
            quiet.launch(2,seed);
            quiet.substitutes.insert(1,guest);
            auto research=quiet, raid=quiet;
            const auto enemy=quiet.view(1)["home"].toInt();
            QVERIFY(research.act(0,{{"op","research"},{"cell",quiet.view(0)["home"]}}));
            QVERIFY(raid.act(0,{{"op","move"},{"cell",enemy},{"kind",0},{"id",0}}));
            bool intercepted=false;
            for(int step=1;step<=110;++step) {
                quiet.tick();
                research.tick();
                raid.tick();
                // No scouting report can distinguish these two openings.
                QCOMPARE(research.view(1),quiet.view(1));
                const auto data=raid.view(1);
                const int width=data["w"].toInt();
                QSet<int> contacts;
                for(auto row:data["units"].toArray()) {
                    auto unit=row.toArray();
                    if(unit[1]!=0) continue;
                    contacts.insert(qRound(unit[3].toInt()/10.)+width*qRound(unit[4].toInt()/10.));
                }
                for(auto row:data["units"].toArray()) {
                    auto unit=row.toArray();
                    if(unit[1]==1 && unit[6]!=enemy && contacts.contains(unit[6].toInt())) intercepted=true;
                }
            }
            QVERIFY2(intercepted,qPrintable(QString::number(seed)));
        }
    }

    void frontierOrdersDoNotReplayAResolvedVolley() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int enemy=m.data()["homes"].toArray()[1].toInt();
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",enemy}}));
        for (int i=0;i<350 && m.data()["shots"].toArray().isEmpty();++i) QVERIFY(m.tick(1));
        QVERIFY(!m.data()["shots"].toArray().isEmpty());
        const auto before=m.data();
        QVERIFY(!m.play(host,{{"op","assign"},{"miners",-1}}));
        QCOMPARE(m.data(),before);
        QVERIFY(m.play(host,{{"op","assign"},{"miners",0}}));
        QVERIFY(m.data()["shots"].toArray().isEmpty());
        QVERIFY(m.view(guest)["data"].toObject()["shots"].toArray().isEmpty());
        for (int i=0;i<40 && m.data()["shots"].toArray().isEmpty();++i) QVERIFY(m.tick(1));
        QVERIFY(!m.data()["shots"].toArray().isEmpty());
    }

    void frontierSubstituteStartsCastleRepairsUnderSiege() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int home=m.data()["home"].toInt(), enemy=m.data()["homes"].toArray()[1].toInt();
        QVERIFY(m.play(host,{{"op","build"},{"cell",home+1},{"kind",Frontier::Forge}}));
        QVERIFY(m.tick(64));
        QVERIFY(m.play(host,{{"op","build"},{"cell",home-1},{"kind",Frontier::Workshop}}));
        QVERIFY(m.tick(150));
        for(int i=0;i<3;++i)
            QVERIFY(m.play(host,{{"op","train"},{"cell",home-1},{"kind",Frontier::Catapult}}));
        QVERIFY(m.tick(130));
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",enemy}}));
        const auto castle=[&](const QJsonObject& data) {
            for(auto item:data["sites"].toArray()) {
                const auto site=item.toArray();
                if(site[0]==enemy) return site;
            }
            return QJsonArray{};
        };
        // Hand over as soon as the castle has lost a full repair's worth of health.
        const auto damaged=[&] {
            auto site=castle(m.data());
            return !site.isEmpty() && site[3].toInt()<=515;
        };
        for(int i=0;i<350 && !damaged();++i) QVERIFY(m.tick(1));
        QVERIFY(damaged());
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.tick(12));
        const auto site=castle(m.view("bot-1")["data"].toObject());
        QVERIFY(!site.isEmpty());
        QCOMPARE(site[4].toInt(),int(Frontier::Repair));
    }

    void frontierBotReplacesAnAbsentGarrisonOnFirstContact() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(300)); // Earn the supplies needed by this later-game scenario.
        const int home=m.data()["home"].toInt(), enemy=m.data()["homes"].toArray()[1].toInt();
        const int w=m.data()["w"].toInt(), camp=enemy+1;
        QVERIFY(m.play(guest,{{"op","build"},{"cell",camp},{"kind",Frontier::Barracks}}));
        QVERIFY(m.play(guest,{{"op","build"},{"cell",enemy-1},{"kind",Frontier::Mill}}));
        QVERIFY(m.tick(60));
        for(int i=0;i<3;++i)
            QVERIFY(m.play(guest,{{"op","train"},{"cell",camp},{"kind",Frontier::Soldier}}));
        QVERIFY(m.tick(135));
        // Send the whole army to a distant corner, then attack the empty village.
        const int corner=(enemy/w<w/2?0:w*(w-1))+(enemy%w<w/2?0:w-1);
        QVERIFY(m.play(guest,{{"op","move"},{"cell",corner},{"id",0},{"kind",0}}));
        QVERIFY(m.tick(135));
        QVERIFY(m.play(host,{{"op","move"},{"cell",enemy},{"id",0},{"kind",0}}));
        for(int i=0;i<250 && m.data()["sites"].toArray().size()==1;++i) QVERIFY(m.tick(1));
        QVERIFY(m.data()["sites"].toArray().size()>1);
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.tick(12));
        const auto defence=m.view("bot-1")["data"].toObject();
        for(auto item:defence["sites"].toArray()) {
            const auto b=item.toArray();
            if(b[0]!=camp) continue;
            QCOMPARE(b[4].toInt(),int(Frontier::Train));
            QVERIFY(b[6].toArray().size()>1);
            QCOMPARE(b[6].toArray().last().toInt(),int(Frontier::Soldier));
            return;
        }
        QFAIL("Barracks lost before the first response");
    }

    void frontierReinforcesTheAttackedFlankWithRangedTroops() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(300)); // Earn the supplies needed by this later-game scenario.
        const int enemy=m.data()["homes"].toArray()[1].toInt();
        QVERIFY(m.play(guest,{{"op","build"},{"cell",enemy+1},{"kind",Frontier::Barracks}}));
        QVERIFY(m.play(guest,{{"op","build"},{"cell",enemy-1},{"kind",Frontier::Sawmill}}));
        QVERIFY(m.tick(60));
        QVERIFY(m.play(guest,{{"op","train"},{"cell",enemy+1},{"kind",Frontier::Archer}}));
        QVERIFY(m.tick(50));
        const int camp=m.data()["home"].toInt()+1;
        QVERIFY(m.play(host,{{"op","build"},{"cell",camp},{"kind",Frontier::Barracks}}));
        QVERIFY(m.tick(60));
        for(int i=0;i<2;++i)
            QVERIFY(m.play(host,{{"op","train"},{"cell",camp},{"kind",Frontier::Soldier}}));
        QVERIFY(m.tick(90));
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.play(host,{{"op","move"},{"cell",enemy},{"id",0},{"kind",Frontier::Soldier}}));
        bool covered=false;
        for(int i=0;i<180 && !covered;++i) {
            QVERIFY(m.tick(1));
            const auto view=m.view("bot-1")["data"].toObject();
            const auto units=view["units"].toArray();
            int target=-1,visible=0;
            for(auto item:units) {
                const auto u=item.toArray();
                if(u[1]==0) ++visible;
                else if(u[2]==Frontier::Archer) target=u[6].toInt();
            }
            if(visible>=2 && target>=0 && target!=enemy) {
                for(auto item:units) {
                    const auto u=item.toArray();
                    // A defensive screen now takes adjacent positions instead of stacking.
                    const int at=u[6].toInt(), w=view["w"].toInt();
                    if(u[1]==1 && u[2]==Frontier::Soldier && at>=0 &&
                       std::abs(at%w-target%w)+std::abs(at/w-target/w)<=2) covered=true;
                }
            }
        }
        QVERIFY(covered);
    }

    void frontierBotsKeepDevelopingTheirEconomyAfterAnEarlyRaid() {
        for(int seed:{1,3,7,9,23,52}) {
            Arcade a;
            a.game="frontier";
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(2,seed);
            a.substitutes.insert(1,guest);
            QVERIFY(a.act(0,{{"op","move"},{"cell",a.view(1)["home"]},{"id",0},{"kind",0}}));
            for(int step=0;step<300;++step) a.tick();
            const auto response=a.view(1);
            QVERIFY(response["alive"].toArray()[1].toBool());
            QVERIFY2(response["tech"].toInt()&1,qPrintable(QString::number(seed)));
            QVERIFY(response["specialists"].toInt()!=0);
            QVERIFY(response["pop"].toInt()>response["workers"].toInt());
        }
    }

    void frontierResearchOffersAreSharedButChoicesArePrivate() {
        QSet<QByteArray> pairs;
        for(int seed=1;seed<=12;++seed) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            const int home=m.data()["home"].toInt(), other=m.view(guest)["data"].toObject()["home"].toInt();
            const auto select=[&](int k) {return m.play(host,{{"op","specialize"},{"kind",k}});};
            QVERIFY(!select(1));
            QVERIFY(m.data()["offer"].toArray().isEmpty());
            QVERIFY(m.play(host,{{"op","research"},{"cell",home}}));
            QVERIFY(m.play(guest,{{"op","research"},{"cell",other}}));
            QVERIFY(m.tick(36));
            const auto offer=m.data()["offer"].toArray();
            QCOMPARE(offer.size(),2);
            QVERIFY(offer[0]!=offer[1]);
            pairs.insert(QJsonDocument(offer).toJson());
            QCOMPARE(m.view(guest)["data"].toObject()["offer"].toArray(),offer);
            for(int k=0;k<=7;++k) if(!offer.contains(k)) QVERIFY(!select(k));
            const int gold=m.data()["gold"].toInt();
            QVERIFY(select(offer[0].toInt()));
            QVERIFY(!select(offer[1].toInt()));
            QCOMPARE(m.data()["gold"].toInt(),gold);
            QCOMPARE(m.data()["specialists"].toInt(),1<<offer[0].toInt());
            QCOMPARE(m.view(guest)["data"].toObject()["specialists"].toInt(),0);
            QVERIFY(m.data()["offer"].toArray().isEmpty());
            QVERIFY(ChannelGame::validView(m.view()));
            auto bad=m.view(); auto data=m.data();
            data["offer"]=QJsonArray{2,2}; bad["data"]=data;
            QVERIFY(!ChannelGame::validView(bad));
            data.remove("offer");data["specialists"]=128;bad["data"]=data;
            QVERIFY(!ChannelGame::validView(bad));
        }
        QVERIFY(pairs.size()>2);
    }

    void frontierEconomicOpeningCanDefendBeforeTheFirstSiege() {
        for(int seed:{1,3,7,9,23,52}) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",2},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            int home=m.data()["home"].toInt();
            QVERIFY(m.tick(50));
            QVERIFY(m.play(host,{{"op","train"},{"cell",home},{"kind",0}}));
            QVERIFY(m.tick(50));
            QVERIFY(m.play(host,{{"op","build"},{"cell",home-2},{"kind",3}}));
            QVERIFY(m.tick(50));
            QVERIFY(m.play(host,{{"op","build"},{"cell",home+2},{"kind",1}}));
            QVERIFY(m.tick(90));
            for(int i=0;i<3;++i) { QVERIFY(m.play(host,{{"op","train"},{"cell",home+2},{"kind",1}})); QVERIFY(m.tick(44)); }
            QVERIFY(m.tick(400));
            QVERIFY(m.game.active());
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }

    void frontierHasPrivateEconomiesAndBuildingSpecificOrders() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        QCOMPARE(m.game.protocol(), "arcade.frontier.2");
        const auto initial=m.data();
        QVERIFY(ChannelGame::validView(m.view()));
        const auto home=initial["home"].toInt(), w=initial["w"].toInt();
        const int enemy=m.view(guest)["data"].toObject()["home"].toInt();
        QCOMPARE(initial["map"].toArray()[enemy/w].toString().at(enemy%w), '?');
        QCOMPARE(initial["sites"].toArray().size(),1);
        auto build=[&](int k, int c){return m.play(host,{{"op","build"},{"kind",k},{"cell",c}});};
        auto job=[&](int c, QString op){
            QJsonObject input{{"op",op},{"cell",c}};
            if(op=="train") input.insert("kind",c==home+2?1:c==home-2?2:0);
            return m.play(host,input);
        };
        QVERIFY(!build(1,enemy));
        QVERIFY(!build(2,home));
        QVERIFY(!job(enemy,"train"));
        QVERIFY(!job(home,"repair"));
        QVERIFY(build(1,home+2));
        QVERIFY(!build(1,home+2));
        QVERIFY(build(2,home-2));
        QVERIFY(!job(home+2,"train"));
        const int gold=m.data()["gold"].toInt();
        QVERIFY(m.tick(65));
        QVERIFY(m.data()["gold"].toInt()>gold);
        QVERIFY(m.data()["wood"].toInt()>initial["wood"].toInt()-100);
        QCOMPARE(m.view(guest)["data"].toObject()["sites"].toArray().size(),1);
        QVERIFY(job(home,"research"));
        QVERIFY(!job(home,"train"));
        QVERIFY(m.tick(100)); // Accumulate supplies for both training orders.
        QVERIFY(job(home+2,"train"));
        QVERIFY(job(home-2,"train"));
        QVERIFY(m.tick(60));
        QCOMPARE(m.data()["tech"].toInt(),1);
        QVERIFY(!job(home,"research"));
        QCOMPARE(m.data()["pop"].toInt(),8);
        QVERIFY(job(home+2,"research"));
        QVERIFY(job(home-2,"research"));
        QVERIFY(m.tick(60));
        QCOMPARE(m.data()["tech"].toInt(),7);
        QVERIFY(job(home,"train"));
        QVERIFY(!job(home+2,"train"));
        QVERIFY(build(3,home+w*2));
        QVERIFY(m.tick(60));
        QCOMPARE(m.data()["cap"].toInt(),13);
        QCOMPARE(m.data()["pop"].toInt(),9);
        QVERIFY(ChannelGame::validView(m.view()));
        auto bad=m.view(); auto data=m.data(); data["units"]=QJsonArray{QJsonValue(QJsonArray{1,2})}; bad["data"]=data;
        QVERIFY(!ChannelGame::validView(bad));
    }

    void frontierBarracksReserveAndRallyRecruitsInOrder() {
        Match m(42);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int base=m.data()["home"].toInt(), w=m.data()["w"].toInt(), hall=base+2;
        const auto train=[&](int k){return m.play(host,{{"op","train"},{"cell",hall},{"kind",k}});};
        const auto rally=[&](const QString& who,int to){return m.play(who,{{"op","rally"},{"cell",hall},{"to",to}});};
        QVERIFY(m.play(host,{{"op","build"},{"cell",hall},{"kind",1}}));
        QVERIFY(!rally(host,base));
        QVERIFY(m.play(host,{{"op","build"},{"cell",base-2},{"kind",5}}));
        QVERIFY(m.tick(100));
        QVERIFY(!rally(guest,base));
        QVERIFY(!rally(host,w*w));
        const int target=base+4-w;
        QVERIFY(rally(host,target));
        QVERIFY(train(1));
        QVERIFY(train(3));
        const auto paid=m.data();
        QVERIFY(train(1));
        QCOMPARE(m.data()["pop"].toInt(),9);
        QVERIFY(!train(1));
        QVERIFY(!m.play(host,{{"op","sell"},{"cell",hall}}));
        QVERIFY(!m.play(guest,{{"op","cancel"},{"cell",hall}}));
        QVERIFY(m.play(host,{{"op","cancel"},{"cell",hall}}));
        QCOMPARE(m.data(),paid);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(m.tick(44));
        auto first=m.data()["units"].toArray().last().toArray();
        QCOMPARE(first.at(2).toInt(),1);
        QCOMPARE(first.at(6).toInt(),target);
        QCOMPARE(m.data()["pop"].toInt(),8);
        QVERIFY(!m.play(host,{{"op","cancel"},{"cell",hall}}));
        QVERIFY(rally(host,-1));
        QVERIFY(m.tick(48));
        const auto second=m.data()["units"].toArray().last().toArray();
        QCOMPARE(second.at(2).toInt(),3);
        QCOMPARE(second.at(6).toInt(),-1);
        QCOMPARE(m.data()["pop"].toInt(),8);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierSawmillNearTreesImprovesOnlyWoodUntilSold() {
        Match near(42),far(42);
        for(auto* m:{&near,&far}) {
            QVERIFY(m->start("frontier"));
            const int base=m->data()["home"].toInt(),w=m->data()["w"].toInt();
            QVERIFY(m->play(host,{{"op","build"},{"cell",base+(m==&near?2*w:-2)},{"kind",5}}));
            QVERIFY(m->tick(48));
        }
        QCOMPARE(near.data()["wood"],far.data()["wood"]);
        QVERIFY(near.tick(25)); QVERIFY(far.tick(25));
        QCOMPARE(near.data()["wood"].toInt()-far.data()["wood"].toInt(),4);
        QCOMPARE(near.data()["gold"],far.data()["gold"]);
        for(auto* m:{&near,&far}) {
            const int base=m->data()["home"].toInt(),w=m->data()["w"].toInt();
            QVERIFY(m->play(host,{{"op","sell"},{"cell",base+(m==&near?2*w:-2)}}));
            QVERIFY(m->tick(25));
        }
        QCOMPARE(near.data()["wood"].toInt()-far.data()["wood"].toInt(),4);
    }

    void frontierTrainingFollowsTheBuildingAndCompletedPrerequisite() {
        Match m(42);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int base=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        const auto build=[&](int c,int k){return m.play(host,{{"op","build"},{"cell",c},{"kind",k}});};
        const auto train=[&](int c,int k){return m.play(host,{{"op","train"},{"cell",c},{"kind",k}});};
        QVERIFY(build(base+2,1));
        QVERIFY(m.tick(35));
        QVERIFY(!train(base+2,3));
        QVERIFY(build(base-2,5));
        QVERIFY(!train(base+2,3));
        QVERIFY(!build(base+w,8));
        QVERIFY(m.tick(50));
        QVERIFY(!train(base-2,3));
        QVERIFY(!train(base+2,4));
        QVERIFY(!train(base+2,7));
        QVERIFY(train(base+2,3));
        QVERIFY(!train(base+2,2));
        QVERIFY(m.tick(48));
        QCOMPARE(m.data()["units"].toArray().last().toArray()[2].toInt(),3);
        QVERIFY(m.tick(180));
        QVERIFY(build(base+w,6));
        QVERIFY(build(base+2*w,7));
        QVERIFY(!build(base-2*w,8));
        QVERIFY(m.tick(76));
        QVERIFY(build(base-2*w,8));
        QVERIFY(train(base+2*w,4));
        QVERIFY(m.tick(64));
        QVERIFY(train(base+2*w,5));
        QVERIFY(!train(base-2*w,6));
        QVERIFY(build(base+w+1,3));
        QVERIFY(m.tick(80));
        QVERIFY(train(base-2*w,6));
        QVERIFY(m.tick(80));
        const auto troops=m.data()["units"].toArray();
        QCOMPARE(troops.size(),6);
        for(int i=0;i<6;++i) QCOMPARE(troops[i].toArray()[2].toInt(),i+1);
        QVERIFY(m.tick(260));
        for(int cell:{base-2,base+w,base+2*w,base-2*w})
            QVERIFY(m.play(host,{{"op","research"},{"cell",cell}}));
        QVERIFY(m.tick(50));
        QCOMPARE(m.data()["tech"].toInt(),480);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(ChannelGame::validView(m.view(guest)));
        QVERIFY(!m.view(guest)["data"].toObject()["tech"].toInt());
    }

    void frontierSellingReturnsThreeQuartersOnceToTheOwner() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        const int base=m.data()["home"].toInt(), cell=base+2;
        const QJsonObject sell{{"op","sell"},{"cell",cell}};
        QVERIFY(!m.play(host,{{"op","sell"},{"cell",base}}));
        QVERIFY(m.play(host,{{"op","build"},{"cell",cell},{"kind",1}}));
        QVERIFY(!m.play(host,sell));
        QVERIFY(m.tick(60));
        QVERIFY(!m.play(guest,sell));
        const auto before=m.data();
        QVERIFY(m.play(host,sell));
        QVERIFY(!m.data().contains("lost"));
        QCOMPARE(m.data()["gold"].toInt(),before["gold"].toInt()+37);
        QCOMPARE(m.data()["wood"].toInt(),before["wood"].toInt()+37);
        QVERIFY(!m.play(host,sell));
        QVERIFY(m.play(host,{{"op","build"},{"cell",cell},{"kind",1}}));
    }

    void frontierEveryStatueBridgeHasADryLanding() {
        for(int seed=1;seed<=24;++seed) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            const auto v=m.data();
            const int c=v["monument"].toArray()[0].toInt(), w=v["w"].toInt();
            for(int step:{1,-1,w,-w}) {
                QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",c+3*step}}));
                QVERIFY(m.tick(70));
                QString map;
                for(auto row:m.data()["map"].toArray()) map+=row.toString().toUpper();
                const int cross=qAbs(step)==1?w:1;
                int decks=0;
                for(int d:{-cross,0,cross}) {
                    if(map[c+4*step+d]!='B') continue;
                    QCOMPARE(map[c+5*step+d],QChar('B'));
                    const auto bank=map[c+6*step+d];
                    QVERIFY(bank!='?' && bank!='W' && bank!='B');
                    ++decks;
                }
                QCOMPARE(decks,1);
            }
        }
    }

    void frontierStartPairsRotateAcrossTheSeededMap() {
        for(int seats:{2,4,6,8,10,12}) {
            QSet<int> directions;
            for(int seed=1;seed<=48;++seed) {
                Match m(seed);
                QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",seats},{"teams",2}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(host,"launch"));
                const auto data=m.data();
                const int centre=data["monument"].toArray()[0].toInt(), w=data["w"].toInt();
                const auto homes=data["homes"].toArray();
                int sx=0,sy=0;
                for(int i=0;i<seats;i+=2) {
                    const int base=homes[i].toInt();
                    QCOMPARE(base+homes[i+1].toInt(),2*centre);
                    sx+=base%w-centre%w;
                    sy+=base/w-centre/w;
                    for(int j=0;j<seats;++j) if(i!=j) {
                        const int other=homes[j].toInt();
                        QVERIFY(std::hypot(base%w-other%w,base/w-other/w)>=10);
                    }
                }
                directions.insert(!sx?0:!sy?1:sx*sy>0?2:3);
                QVERIFY(ChannelGame::validView(m.view()));
            }
            QCOMPARE(directions.size(),4);
        }
    }

    void frontierSingleHealthyScoutNeedsEightSecondsInsideTheCircle() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const auto monument=[&]{return m.data()["monument"].toArray();};
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",monument()[0]}}));
        for(int i=0;i<80 && !monument()[2].toInt();++i) QVERIFY(m.tick(1));
        QVERIFY(monument()[2].toInt()>0);
        QVERIFY(m.tick(38));
        QCOMPARE(monument()[1].toInt(),-1);
        QVERIFY(m.tick(1));
        QCOMPARE(monument()[1].toInt(),0);
    }

    void frontierTwoHealthyTroopsCannotCaptureInUnderFiveSeconds() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const auto monument=[&]{return m.data()["monument"].toArray();};
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",monument()[0]}}));
        int ticks=0,previous=0;
        bool accelerated=false;
        while(ticks<45 && monument()[1].toInt()<0) {
            QVERIFY(m.tick(1));
            const int progress=monument()[1].toInt()==0?4000:monument()[2].toInt();
            if(progress) ++ticks;
            const int step=progress-previous;
            QVERIFY(step==0 || step==100 || step==160 || progress==4000);
            QVERIFY(step<=160);
            accelerated |= step==160;
            previous=progress;
            QVERIFY(m.now<120);
        }
        QCOMPARE(monument()[1].toInt(),0);
        QVERIFY(accelerated && ticks>=25 && ticks<40);
    }

    void frontierMonumentPaysBothSuppliesOnlyToTheControllingSide() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const auto monument=[&]{return m.data()["monument"].toArray();};
        QCOMPARE(monument().size(),3);
        const int centre=monument()[0].toInt();
        QCOMPARE(monument()[1].toInt(),-1);
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",centre}}));
        QVERIFY(m.tick(86));
        QCOMPARE(monument()[1].toInt(),0);
        const auto before=m.data(), other=m.view(guest)["data"].toObject();
        QVERIFY(m.tick(25));
        for(auto key:{"gold","wood"}) {
            QCOMPARE(m.data()[key].toInt()-before[key].toInt(),18);
            QCOMPARE(m.view(guest)["data"].toObject()[key].toInt()-other[key].toInt(),14);
        }
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",before["home"]}}));
        QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",centre}}));
        QVERIFY(m.tick(105));
        QCOMPARE(monument()[1].toInt(),1);
        auto view=m.view();
        auto data=m.data();
        data["monument"]=QJsonArray{centre,2,-99};
        view["data"]=data;
        QVERIFY(!ChannelGame::validView(view));
    }

    void frontierArmyLeavesTheStatueVisibleWhenRallying() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const int centre=m.data()["monument"].toArray()[0].toInt(), w=m.data()["w"].toInt();
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",centre}}));
        QVERIFY(m.tick(100));
        QSet<int> occupied;
        const double radius=Frontier::rules()["radius"].toDouble();
        for(auto item:m.data()["units"].toArray()) {
            const auto u=item.toArray();
            if(u[1].toInt()!=0) continue;
            const int cell=u[3].toInt()/10+w*(u[4].toInt()/10);
            QVERIFY(cell!=centre && cell!=centre-w);
            const int dx=cell%w-centre%w, dy=cell/w-centre/w;
            QVERIFY(dx*dx+dy*dy<=radius*radius);
            occupied.insert(cell);
        }
        QCOMPARE(occupied.size(),2);
        QVERIFY(m.data()["statueActive"].toBool());
    }

    void frontierStatueRequiresPresenceAndControlDecaysBeforeRetaking() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const auto monument=[&]{return m.data()["monument"].toArray();};
        const auto active=[&](const QString& who){return m.view(who)["data"].toObject()["statueActive"].toBool();};
        const int centre=monument()[0].toInt(), home=m.data()["home"].toInt();
        const auto move=[&](const QString& who,int cell){
            return m.play(who,{{"op","move"},{"id",0},{"kind",2},{"cell",cell}});
        };
        QVERIFY(move(host,centre));
        QVERIFY(m.tick(86));
        QCOMPARE(monument()[1].toInt(),0);
        QVERIFY(active(host));
        QVERIFY(!active(guest));
        QVERIFY(move(host,home));
        QVERIFY(m.tick(10));
        QVERIFY(!active(host));
        QVERIFY(!active(guest));
        const int remaining=monument()[2].toInt();
        QVERIFY(remaining>0 && remaining<4000);
        QVERIFY(m.tick(40));
        QCOMPARE(monument()[1].toInt(),-1);
        QCOMPARE(monument()[2].toInt(),0);
        const auto before=m.data();
        QVERIFY(m.tick(25));
        for(auto key:{"gold","wood"}) QCOMPARE(m.data()[key].toInt()-before[key].toInt(),14);
        QVERIFY(move(guest,centre));
        QVERIFY(m.tick(86));
        QCOMPARE(monument()[1].toInt(),1);
        QVERIFY(active(guest));
        QVERIFY(!active(host));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierStatueHasOpenSymmetricReachableGroundForEverySize() {
        for(int seats:{2,4,6,8,10,12}) for(int seed=1;seed<=8;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",seats},{"teams",2}}));
            m.id=m.view()["id"].toString();
            for(int i=1;i<seats;++i) QVERIFY(m.act(QString::number(i,16).rightJustified(64,'0'),"join"));
            QVERIFY(m.act(host,"launch"));
            const auto initial=m.data();
            const int w=initial["w"].toInt(), centre=initial["monument"].toArray()[0].toInt();
            const int x=centre%w,y=centre/w;
            QCOMPARE(x,w/2);
            QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",centre}}));
            for(int t=0;t<4*w+40 && m.data()["monument"].toArray()[1].toInt()<0;++t) {
                QVERIFY(m.tick(1));
                const auto snapshot=m.data();
                const auto rider=snapshot["units"].toArray()[1].toArray();
                const int rx=qRound(rider[3].toInt()/10.), ry=qRound(rider[4].toInt()/10.);
                QVERIFY(snapshot["map"].toArray()[ry].toString().at(rx)!='W');
            }
            const auto map=m.data()["map"].toArray();
            for(int dy=-3;dy<=3;++dy) for(int dx=-3;dx<=3;++dx) {
                if(dx*dx+dy*dy>9) continue;
                QCOMPARE(map[y+dy].toString().at(x+dx).toUpper(),QChar('G'));
            }
            QCOMPARE(m.data()["monument"].toArray()[1].toInt(),0);
            QVERIFY(m.data()["statueActive"].toBool());
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }

    void frontierReinforcementsNeutraliseBeforeTakingAContestedStatue() {
        Match m(41);
        const QString ally(64,'c'), enemy(64,'d');
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        for(const auto& who:{guest,ally,enemy}) QVERIFY(m.act(who,"join"));
        QVERIFY(m.act(host,"launch"));
        const auto monument=[&]{return m.data()["monument"].toArray();};
        const int centre=monument()[0].toInt(), w=m.data()["w"].toInt();
        const auto ride=[&](const QString& who,int cell){
            return m.play(who,{{"op","move"},{"id",0},{"kind",2},{"cell",cell}});
        };
        QVERIFY(ride(guest,centre-2));
        QVERIFY(m.tick(100));
        QCOMPARE(monument()[1].toInt(),1);
        QVERIFY(!m.data().contains("pressure"));
        QVERIFY(ride(host,centre+2));
        QVERIFY(m.tick(60));
        QCOMPARE(m.data()["pressure"].toInt(),50);
        QCOMPARE(monument(),QJsonArray({centre,1,0}));
        QVERIFY(!m.view(guest)["data"].toObject()["statueActive"].toBool());
        auto bad=m.view();
        auto data=m.data();
        data["pressure"]=101;
        bad["data"]=data;
        QVERIFY(!ChannelGame::validView(bad));
        QVERIFY(ride(ally,centre-w+1));
        for(int i=0;i<80 && monument()[1].toInt()!=-1;++i) QVERIFY(m.tick(1));
        QCOMPARE(monument(),QJsonArray({centre,-1,0}));
        QCOMPARE(m.data()["pressure"].toInt(),66);
        QVERIFY(m.tick(39));
        QCOMPARE(monument()[1].toInt(),-1);
        QVERIFY(m.tick(1));
        QCOMPARE(monument(),QJsonArray({centre,0,0}));
        QVERIFY(m.data()["statueActive"].toBool());
        const auto before=m.view(ally)["data"].toObject();
        QVERIFY(m.tick(25));
        for(auto key:{"gold","wood"})
            QCOMPARE(m.view(ally)["data"].toObject()[key].toInt()-before[key].toInt(),18);
    }

    void frontierHealthShiftsPressureDuringCloseCombat() {
        Match m(59);
        QVERIFY(m.start("frontier"));
        const int centre=m.data()["monument"].toArray()[0].toInt();
        const int w=m.data()["w"].toInt();
        QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",1},{"cell",centre+w}}));
        QVERIFY(m.tick(35));
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",2},{"cell",centre+w+1}}));
        bool clash=false;
        for(int t=0;t<100 && !clash;++t) {
            const int prior=m.data()["monument"].toArray()[2].toInt();
            QVERIFY(m.tick(1));
            const auto data=m.data();
            if(!data.contains("pressure")) continue;
            const auto units=data["units"].toArray();
            int hp[2]={};
            for(auto row:units) {
                const auto u=row.toArray();
                if(u[2].toInt()==2-u[1].toInt()) hp[u[1].toInt()]=u[5].toInt();
            }
            // The soldier starts with 92 HP and the knight with 76.
            if(hp[0]==76 && hp[1]==92) {
                QCOMPARE(data["pressure"].toInt(),50);
                continue;
            }
            const int after=data["monument"].toArray()[2].toInt();
            const bool ahead=hp[0]*92>hp[1]*76;
            QCOMPARE(data["pressure"].toInt()>50,ahead);
            QVERIFY(ahead ? after>prior : after<prior);
            clash=true;
        }
        QVERIFY(clash);
    }

    void frontierOpeningBudgetRequiresAProductionOrEconomyChoice() {
        for(int seed:{1,32,96}) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            for(const auto& who:{host,guest}) {
                const auto data=m.view(who)["data"].toObject();
                QCOMPARE(data["gold"].toInt(),60);
                QCOMPARE(data["wood"].toInt(),50);
                const int home=data["home"].toInt(), w=data["w"].toInt();
                QVERIFY(m.play(who,{{"op","build"},{"kind",Frontier::Barracks},{"cell",home-1}}));
                QVERIFY(!m.play(who,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",home-w}}));
            }
            QVERIFY(m.tick(30));
            for(const auto& who:{host,guest}) {
                const auto data=m.view(who)["data"].toObject();
                const int home=data["home"].toInt(), w=data["w"].toInt();
                QVERIFY(!m.play(who,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",home-w}}));
                QVERIFY(!m.play(who,{{"op","train"},{"kind",Frontier::Soldier},{"cell",home-1}}));
            }
            QVERIFY(m.tick(45));
            for(const auto& who:{host,guest}) {
                const auto data=m.view(who)["data"].toObject();
                const int home=data["home"].toInt(), w=data["w"].toInt();
                QVERIFY(m.play(who,{{"op","train"},{"kind",Frontier::Soldier},{"cell",home-1}}));
                QVERIFY(!m.play(who,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",home-w}}));
            }
        }
        Match worker(32);
        QVERIFY(worker.start("frontier"));
        const int home=worker.data()["home"].toInt();
        QVERIFY(worker.play(host,{{"op","train"},{"kind",Frontier::Worker},{"cell",home}}));
        QCOMPARE(worker.data()["gold"].toInt(),32);
        QVERIFY(worker.tick(35));
        QCOMPARE(worker.data()["workers"].toInt(),4);
        QVERIFY(worker.tick(1));
        QCOMPARE(worker.data()["workers"].toInt(),5);
    }

    void frontierSecondOpeningBuildingNeedsSeveralDeliveries() {
        for(int seed=1;seed<=64;++seed) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            for(const auto& who:{host,guest}) {
                const int home=m.view(who)["data"].toObject()["home"].toInt();
                QVERIFY(m.play(who,{{"op","build"},{"kind",Frontier::Barracks},{"cell",home-1}}));
            }
            int built[2]={};
            for(int tick=1;tick<=100 && (!built[0] || !built[1]);++tick) {
                QVERIFY(m.tick(1));
                int seat=0;
                for(const auto& who:{host,guest}) {
                    const auto data=m.view(who)["data"].toObject();
                    const int home=data["home"].toInt(), w=data["w"].toInt();
                    if(!built[seat] && m.play(who,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",home-w}}))
                        built[seat]=tick;
                    ++seat;
                }
            }
            QCOMPARE(built[0],79);
            QCOMPARE(built[1],79);
        }
    }

    void frontierRecruitmentChargesTheAdvertisedResources() {
        for(int seed:{1,32,96}) {
            Match m(seed);
            QVERIFY(m.start("frontier"));
            QVERIFY(m.tick(300));
            const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
            QVERIFY(m.play(host,{{"op","build"},{"kind",Frontier::Barracks},{"cell",home-1}}));
            QVERIFY(m.play(host,{{"op","build"},{"kind",Frontier::Sawmill},{"cell",home-w}}));
            QVERIFY(m.play(host,{{"op","build"},{"kind",Frontier::Stable},{"cell",home+1}}));
            QVERIFY(ChannelGame::validView(m.view()));
            QVERIFY(m.tick(100));
            for(const auto& order: {QVector<int>{Frontier::Soldier,home-1,42,0},
                                    QVector<int>{Frontier::Archer,home-1,35,4},
                                    QVector<int>{Frontier::Knight,home+1,56,8}}) {
                const auto before=m.data();
                QVERIFY(m.play(host,{{"op","train"},{"kind",order[0]},{"cell",order[1]}}));
                QCOMPARE(m.data()["gold"].toInt(),before["gold"].toInt()-order[2]);
                QCOMPARE(m.data()["wood"].toInt(),before["wood"].toInt()-order[3]);
            }
        }
    }

    void frontierArchersRequireAScoutBeyondTheirOwnSight() {
        Arcade game;
        game.game="frontier";
        QVERIFY(game.arrangeSeats(2,2));
        game.launch(2,401);
        Frontier world;
        world.setup(game);
        game.clock=2;
        auto& town=world.towns[0];
        town.tech|=1<<Frontier::Sawmill;
        town.specialists|=1<<Frontier::Archer;
        const QPointF centre(world.monument%world.width,world.monument/world.width);
        // The target is within the upgraded bow range, outside the five-tile view.
        world.troops={{1,0,Frontier::Archer,57,centre,0,{}},
                      {2,1,Frontier::Soldier,92,centre+QPointF(5,2),0,{}}};
        const auto build=[&](int cell) {
            return world.act(game,0,{{"op","build"},{"kind",Frontier::Wall},{"cell",cell}});
        };
        QVERIFY(build(town.home+1));
        QVERIFY(world.act(game,1,{{"op","build"},{"kind",Frontier::Wall},{"cell",world.towns[1].home+1}}));
        QCOMPARE(world.view(game,0)["units"].toArray().size(),1);
        world.tick(game);
        const auto defenders=world.view(game,1)["units"].toArray();
        QCOMPARE(defenders.size(),1);
        QCOMPARE(defenders.at(0).toArray().at(5).toInt(),92);
        world.troops.append({3,0,Frontier::Soldier,92,centre+QPointF(3,1),0,{}});
        QVERIFY(build(town.home-1));
        ++game.clock;
        world.tick(game);
        const auto hits=world.view(game,0)["shots"].toArray();
        QVERIFY(!hits.isEmpty());
        QCOMPARE(hits.first().toArray()[2].toInt(),int(Frontier::Archer));
    }

    void frontierAutomaticBuildingHitsRequireAlliedSight() {
        bool fought=false;
        for(int seed=1;seed<=12;++seed) {
            Arcade game;
            game.game="frontier";
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            game.substitutes.insert(0,host);
            game.substitutes.insert(1,guest);
            for(int t=0;t<2000 && !game.finished;++t) {
                const auto before0=game.view(0), before1=game.view(1);
                game.tick();
                const auto after0=game.view(0), after1=game.view(1);
                for(int side=0;side<2;++side) {
                    const auto attacker=side?before1:before0, defender=side?before0:before1;
                    const auto after=side?after0:after1, attackerAfter=side?after1:after0;
                    const int w=attacker["w"].toInt();
                    for(auto oldRow:defender["sites"].toArray()) {
                        const auto old=oldRow.toArray();
                        if(old[1].toInt()==side) continue;
                        for(auto newRow:after["sites"].toArray()) {
                            const auto now=newRow.toArray();
                            if(now[0]!=old[0] || now[3].toInt()>=old[3].toInt()) continue;
                            fought=true;
                            const int cell=old[0].toInt();
                            QVERIFY2(attacker["map"].toArray()[cell/w].toString().at(cell%w).isUpper() ||
                                     attackerAfter["map"].toArray()[cell/w].toString().at(cell%w).isUpper(),
                                     "An automatic attack damaged a building outside allied sight");
                        }
                    }
                }
            }
        }
        QVERIFY(fought);
    }

    void frontierHealingAndRangedHitsOnlyReachVisibleCells() {
        Match m(21);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(175)); // Earn the supplies needed by this later-game scenario.
        const int base=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        QVERIFY(m.play(host,{{"op","build"},{"kind",7},{"cell",base-w}}));
        QVERIFY(m.tick(76));
        for(int kind:{5,4}) {
            QVERIFY(m.play(host,{{"op","train"},{"kind",kind},{"cell",base-w}}));
            QVERIFY(m.tick(64));
        }
        QVERIFY(m.play(guest,{{"op","move"},{"kind",0},{"id",0},{"cell",base}}));
        QVERIFY(m.play(host,{{"op","move"},{"kind",1},{"id",0},{"cell",base+w}}));
        QVERIFY(m.play(host,{{"op","move"},{"kind",5},{"id",0},{"cell",base-1}}));
        QVERIFY(m.play(host,{{"op","move"},{"kind",4},{"id",0},{"cell",base+1+w}}));
        bool healed=false, cast=false;
        for(int i=0;i<165;++i) {
            QVERIFY(m.tick(1));
            for(const auto& who:{host,guest}) {
                const auto data=m.view(who)["data"].toObject();
                const auto map=data["map"].toArray();
                for(auto item:data["shots"].toArray()) {
                    const auto shot=item.toArray();
                    for(int j:{0,1}) {
                        const int cell=shot[j].toInt();
                        QVERIFY(map[cell/w].toString().at(cell%w).isUpper());
                    }
                    healed |= shot[2].toInt()==5;
                    cast |= shot[2].toInt()==4;
                }
            }
        }
        QVERIFY(healed);
        QVERIFY(cast);
        auto view=m.view();
        auto data=m.data();
        data["shots"]=QJsonArray{QJsonValue(QJsonArray{base,-1,4})};
        view["data"]=data;
        QVERIFY(!ChannelGame::validView(view));
    }

    void frontierRejectsHealthAboveTheUnitTypesOwnMaximum() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        auto view=m.view();
        QVERIFY(ChannelGame::validView(view));
        auto data=m.data();
        auto units=data["units"].toArray();
        QCOMPARE(units.size(),2);
        for (int i=0; i<units.size(); ++i) {
            auto row=units[i].toArray();
            row[5]=row[5].toInt()+1;
            auto modified=units;
            modified[i]=row;
            data["units"]=modified;
            view["data"]=data;
            QVERIFY(!ChannelGame::validView(view));
        }
    }

    void frontierMillsAndPendingOrdersRespectEachVillagesLimit() {
        Match m(32);
        QVERIFY(m.start("frontier"));
        QVERIFY(m.tick(300)); // Earn the supplies needed by this later-game scenario.
        const int base=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        for(int x=-1;x<=0;++x)
            QVERIFY(m.play(host,{{"op","build"},{"kind",3},{"cell",base+w+x}}));
        QVERIFY(!m.play(host,{{"op","build"},{"kind",3},{"cell",base+2*w}}));
        QCOMPARE(m.data()["cap"].toInt(),9);
        QVERIFY(m.play(host,{{"op","build"},{"kind",1},{"cell",base-2}}));
        QVERIFY(m.tick(100));
        QCOMPARE(m.data()["cap"].toInt(),17);
        QVERIFY(!m.play(host,{{"op","build"},{"kind",1},{"cell",base+2}}));
        QVERIFY(m.play(host,{{"op","research"},{"cell",base+w}}));
        QVERIFY(m.tick(40));
        QCOMPARE(m.data()["cap"].toInt(),21);
        QCOMPARE(m.view(guest)["data"].toObject()["cap"].toInt(),9);
        for(int i=4;i<8;++i) {
            QVERIFY(m.play(host,{{"op","train"},{"kind",0},{"cell",base}}));
            QVERIFY(m.tick(36));
        }
        QVERIFY(!m.play(host,{{"op","train"},{"kind",0},{"cell",base}}));
        for(int i=10;i<21;++i) {
            QVERIFY(m.play(host,{{"op","train"},{"kind",1},{"cell",base-2}}));
            QCOMPARE(m.data()["pop"].toInt(),i+1);
            QVERIFY(m.tick(75));
        }
        QCOMPARE(m.data()["pop"].toInt(),21);
        QVERIFY(!m.play(host,{{"op","sell"},{"cell",base+w}}));
        QVERIFY(!m.play(host,{{"op","train"},{"kind",1},{"cell",base-2}}));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void frontierScoutsUseTheSeededBridgesAndNeverStepIntoWater() {
        QSet<int> crossings;
        QSet<QString> shores;
        for(int seed=1;seed<=24;++seed) {
            Match m(seed), repeat(seed);
            QVERIFY(m.start("frontier"));
            QVERIFY(repeat.start("frontier"));
            const auto initial=m.data();
            const int w=initial["w"].toInt();
            const int target=m.view(guest)["data"].toObject()["home"].toInt();
            const QJsonObject march{{"op","move"},{"id",0},{"kind",2},{"cell",target}};
            QVERIFY(m.play(host,march));
            QVERIFY(repeat.play(host,march));
            bool crossed=false;
            int elapsed=0;
            while(elapsed<80) {
                ++elapsed;
                QVERIFY(m.tick(1));
                const auto data=m.data();
                const auto knight=data["units"].toArray()[1].toArray();
                QCOMPARE(knight[2].toInt(),2);
                const int x=qRound(knight[3].toInt()/10.), y=qRound(knight[4].toInt()/10.);
                const auto tile=data["map"].toArray()[y].toString().at(x);
                QVERIFY(tile!='W' && tile!='?');
                if(tile=='B') {
                    crossings.insert(y*w+x);
                    crossed=true;
                }
                if(data["map"].toArray()[target/w].toString().at(target%w)!='?') break;
            }
            QVERIFY(crossed);
            QVERIFY(repeat.tick(elapsed));
            const auto map=repeat.data()["map"].toArray();
            QCOMPARE(map,m.data()["map"].toArray());
            QVERIFY(map[target/w].toString().at(target%w)!='?');
            QString shore;
            for(auto row:map) {
                auto line=row.toString().toUpper();
                for(int x=0;x<w;++x) if(line[x]!='W') line[x]='.';
                shore+=line;
            }
            shores.insert(shore);
            QVERIFY(ChannelGame::validView(repeat.view()));
        }
        QVERIFY(crossings.size()>=4);
        QVERIFY(shores.size()>=12);
    }

    void frontierLakesAreMirroredAndGroupsCanWalkAroundThem() {
        for(int seats:{2,4,6,8,10,12}) {
            Match m(550+seats);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",seats},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(guest,"join"));
            QVERIFY(m.act(host,"launch"));
            const auto map=m.data()["map"].toArray(), other=m.view(guest)["data"].toObject()["map"].toArray();
            const int w=m.data()["w"].toInt(), home=m.data()["home"].toInt();
            int lake=-1;
            for(int y=0;y<map.size();++y) {
                const QString left=map[y].toString(), right=other[map.size()-1-y].toString();
                for(int x=0;x<w;++x) {
                    if(left[x]=='?') continue;
                    QCOMPARE(left[x],right[w-1-x]);
                    if(left[x]=='W' && std::hypot(x-home%w,y-home/w)<=5) lake=y*w+x;
                }
            }
            QVERIFY(lake>=0);
            QVERIFY(!m.play(host,{{"op","build"},{"kind",1},{"cell",lake}}));
            const auto move=[&](int goal){return m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",goal}});};
            QVERIFY(!move(lake));
            // The central river can occupy this row. Pick a reachable tile
            // beyond the lake, using the same public move order as a player.
            int shore=-1;
            for(int dy=0;dy<=6 && shore<0;++dy) for(int sign:{1,-1}) {
                const int y=lake/w+sign*dy;
                if(y<0 || y>=map.size()) continue;
                const int candidate=y*w+home%w;
                if(move(candidate)) {shore=candidate;break;}
            }
            QVERIFY(shore>=0);
            QSet<int> positions;
            for(int t=0;t<46;++t) {
                QVERIFY(m.tick(1));
                const auto data=m.data();
                positions.clear();
                for(auto row:data["units"].toArray()) {
                    const auto u=row.toArray();
                    if(u[1].toInt()!=0) continue;
                    const int x=qRound(u[3].toInt()/10.), y=qRound(u[4].toInt()/10.);
                    QVERIFY(data["map"].toArray()[y].toString().at(x)!='W');
                    if(u[6].toInt()==-1) positions.insert(y*w+x);
                }
            }
            QCOMPARE(positions.size(),2);
            QVERIFY(positions.contains(shore));
        }
    }

    void frontierScoutsAndArmiesTakeIndependentOrders() {
        Match m(81);
        QVERIFY(m.start("frontier"));
        const auto remote=m.view(guest)["data"].toObject();
        const int target=remote["home"].toInt(), w=m.data()["w"].toInt();
        auto move=[&](int id,int kind,int cell){return m.play(host,{{"op","move"},{"id",id},{"kind",kind},{"cell",cell}});};
        QVERIFY(!move(remote["units"].toArray()[0].toArray()[0].toInt(),0,target));
        QVERIFY(!move(0,0,-1));
        QVERIFY(move(m.data()["units"].toArray()[1].toArray()[0].toInt(),0,target));
        QVERIFY(m.tick(12));
        auto units=m.data()["units"].toArray();
        QCOMPARE(units[0].toArray()[6].toInt(),-1);
        QCOMPARE(units[1].toArray()[6].toInt(),target);
        QVERIFY(move(0,1,target));
        QVERIFY(m.tick(55));
        QVERIFY(m.data()["map"].toArray()[target/w].toString()[target%w]!='?');
        QVERIFY(move(0,0,target));
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void frontierTrainingAndGroupOrdersLeaveIndividualTargetsSelectable() {
        Match m(73);
        QVERIFY(m.start("frontier"));
        const int home=m.data()["home"].toInt(), w=m.data()["w"].toInt();
        QVERIFY(m.play(host,{{"op","build"},{"kind",1},{"cell",home+2}}));
        QVERIFY(m.tick(100));
        QVERIFY(m.play(host,{{"op","train"},{"kind",1},{"cell",home+2}}));
        QVERIFY(m.tick(44));
        for (int step=0;step<2;++step) {
            QSet<int> occupied{home,home+2};
            for(auto entry:m.data()["units"].toArray()) {
                const auto unit=entry.toArray();
                if(unit[1].toInt()!=0) continue;
                const int cell=unit[3].toInt()/10+w*(unit[4].toInt()/10);
                QVERIFY(!occupied.contains(cell));
                occupied.insert(cell);
            }
            QCOMPARE(occupied.size(),5);
            if(!step) {
                QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",home-2}}));
                QVERIFY(m.tick(45));
            }
        }
    }

    void frontierRepairsConsumeWoodOnceAndRestoreCastleHealth() {
        Match m(96);
        QVERIFY(m.start("frontier"));
        const int home=m.data()["home"].toInt();
        const int w=m.data()["w"].toInt(), other=m.view(guest)["data"].toObject()["home"].toInt();
        const int away=home%w<other%w ? -3 : 3;
        QVERIFY(m.tick(150));
        QVERIFY(m.play(guest,{{"op","build"},{"kind",Frontier::Barracks},{"cell",other-1}}));
        QVERIFY(m.tick(85));
        for(int i=0;i<3;++i) QVERIFY(m.play(guest,{{"op","train"},{"kind",Frontier::Soldier},{"cell",other-1}}));
        QVERIFY(m.tick(132));
        QVERIFY(m.play(host,{{"op","move"},{"id",0},{"kind",0},{"cell",home+away+2*w}}));
        QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",home}}));
        auto hp=[&]{return m.data()["sites"].toArray()[0].toArray()[3].toInt();};
        const int full=hp();
        for(int i=0;i<200 && hp()==full;++i) QVERIFY(m.tick(1));
        QVERIFY(hp()<full);
        const int enemy=m.view(guest)["data"].toObject()["home"].toInt();
        QVERIFY(m.play(guest,{{"op","move"},{"id",0},{"kind",0},{"cell",enemy}}));
        const int before=hp(), wood=m.data()["wood"].toInt();
        const QJsonObject repair{{"op","repair"},{"cell",home}};
        QVERIFY(m.play(host,repair));
        QVERIFY(!m.play(host,repair));
        QCOMPARE(m.data()["wood"].toInt(),wood-12);
        QVERIFY(m.tick(15));
        QCOMPARE(hp(),full);
        QVERIFY(hp()>before);
        QVERIFY(hp()<=full);
    }

    void frontierAlliesKeepOneScoutAtTheSharedObjective() {
        Match m(59);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",8},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        const auto initial=m.data()["units"].toArray();
        QVERIFY(m.tick(10));
        int scouts=0;
        for(auto item:m.data()["units"].toArray()) {
            const auto row=item.toArray();
            if(row[1].toInt()%2==0 && row[2].toInt()==2 && !initial.contains(row)) ++scouts;
        }
        QCOMPARE(scouts,1);
    }

    void frontierSameSeedRepeatsBotBuildingsOtherSeedsVary() {
        QSet<int> positions;
        for(int i=0;i<8;++i) {
            Match m(i), repeat(i);
            for(auto* game:{&m,&repeat}) {
                QVERIFY(game->game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",4},{"teams",2}}));
                game->id=game->view()["id"].toString();
                QVERIFY(game->act(host,"launch"));
                QVERIFY(game->tick(24));
            }
            QCOMPARE(m.data(),repeat.data());
            for(auto site:m.data()["sites"].toArray()) {
                const auto row=site.toArray();
                if(row[1].toInt()==2 && row[2].toInt()==1) positions.insert(row[0].toInt());
            }
        }
        QVERIFY(positions.size()>1);
    }

    void frontierBalancedTeamsReclaimAndFinish() {
        for (int n : {2,4,6,8,10,12}) {
            Match m(15+n);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","frontier"},{"capacity",n},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            QVERIFY(m.game.end("disconnected",host));
            QVERIFY(m.game.awaitingReconnect());
            QVERIFY(m.game.resume(host));
            // Check for stalemates across a full strategy match, in simulated time.
            const int deadline=30*60*1000/m.game.interval();
            for(int i=0;i<deadline && m.game.computerPending();++i) {
                QVERIFY(m.tick(1));
                if(i%100==0) QVERIFY(ChannelGame::validView(m.view()));
            }
            QCOMPARE(m.view()["phase"], "finished");
            QVERIFY(ChannelGame::validView(m.view()));
            QCOMPARE(m.data()["results"].toArray().size(),n);
        }
    }

    void trailCrowdedGamesLeaveRoomForSteering() {
        int area=0;
        for(int seats=2;seats<=16;++seats) {
            Match m(34);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",seats},{"teams",seats}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            const auto data=m.data();
            const int w=data["w"].toInt(), h=data["h"].toInt();
            const auto fruit=data["fruit"].toArray();
            if(seats<=4) {
                QCOMPARE(w,900);
                QCOMPARE(h,510);
                QCOMPARE(fruit.size(),8+2*seats);
            } else {
                QVERIFY(w*h>area);
                QVERIFY(w*h>930*570); // The former five-seat field.
                QVERIFY(fruit.size()<8+2*seats);
            }
            if(seats==16) {
                QCOMPARE(w,1350);
                QCOMPARE(h,780);
                QCOMPARE(fruit.size(),24);
            }
            area=w*h;
        }
    }

    void trailTerritoryScalesWithSeatsAndRejectsMismatchedDimensions() {
        int area=0;
        for(const int seats:{2,6,10,16}) {
            Match m(34);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",seats},{"teams",seats},{"mode","territory"}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            const auto data=m.data();
            const auto marks=data["marks"].toArray();
            const int w=data["w"].toInt(), h=data["h"].toInt();
            QVERIFY(w*h>area);
            area=w*h;
            QCOMPARE(marks.size()*30,h);
            for(const auto& item : data["snakes"].toArray()) {
                const auto head=item.toArray()[0].toInt();
                QVERIFY(head>=0 && head<w*h);
            }
            for(const auto row:marks) QCOMPARE(row.toString().size()*30,w);
            for(int t=0;t<160;++t) {
                QVERIFY(m.tick(1));
                QVERIFY(ChannelGame::validView(m.view()));
            }
            auto invalid=m.view();
            auto bad=m.data();
            bad["w"]=w+30;
            invalid["data"]=bad;
            QVERIFY(!ChannelGame::validView(invalid));
        }
    }

    void trailRejectsInvalidHeadsAndPickups() {
        Match m(77);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",16},{"teams",16}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        const auto data=m.data();
        const int w=data["w"].toInt(), h=data["h"].toInt();
        const auto accepted=[&](QString key,QJsonArray first) {
            auto state=m.view();
            auto d=data;
            auto list=d[key].toArray();
            list[0]=first;
            d[key]=list;
            state["data"]=d;
            return ChannelGame::validView(state);
        };
        auto snake=data["snakes"].toArray().first().toArray();
        snake[0]=w*h-1;
        QVERIFY(accepted("snakes",snake));
        snake[0]=w*h;
        QVERIFY(!accepted("snakes",snake));
        QVERIFY(accepted("fruit",{w-1,h-1,4}));
        QVERIFY(!accepted("fruit",{w,h-1,4}));
        QVERIFY(!accepted("fruit",{w-1,h,4}));
        QVERIFY(!accepted("fruit",{0,0,5}));
    }

    void trailBotsCanOnlyReactToVisibleTurns_data() {
        QTest::addColumn<int>("seats");
        QTest::addColumn<int>("seed");
        QTest::addColumn<int>("steps");
        QTest::newRow("three-against-two") << 5 << 1 << 102;
        QTest::newRow("four-against-three") << 7 << 3 << 92;
        QTest::newRow("three-teams") << 9 << 4 << 127;
        QTest::newRow("four-teams") << 16 << 1 << 117;
    }

    void trailBotsCanOnlyReactToVisibleTurns() {
        QFETCH(int,seats);
        QFETCH(int,seed);
        QFETCH(int,steps);
        Match up(seed),down(seed);
        for (auto* m : {&up,&down}) {
            QVERIFY(m->game.start(host,"Host",0,500,{{"game","trail"},{"mode","baton"},{"duration",90},
                                                     {"capacity",seats},{"teams",Arcade::groups(seats)}}));
            m->id=m->view()["id"].toString();
            QVERIFY(m->act(host,"launch"));
            QVERIFY(m->tick(steps));
        }
        QVERIFY(up.play(host,{{"op","steer"},{"angle",-1.57}}));
        QVERIFY(down.play(host,{{"op","steer"},{"angle",1.57}}));
        QCOMPARE(up.data(),down.data());
        QVERIFY(up.tick(1));
        QVERIFY(down.tick(1));
        const auto a=up.data()["snakes"].toArray(), b=down.data()["snakes"].toArray();
        QCOMPARE(a.size(),seats);
        QCOMPARE(b.size(),seats);
        QVERIFY(a[0].toArray()[0]!=b[0].toArray()[0]);
        // The bots have not seen the turn yet. Only compare their chosen steps,
        // since a real collision can already change a tail or a score.
        for (int i=1;i<seats;++i) QCOMPARE(a[i].toArray()[0].toInt(),b[i].toArray()[0].toInt());
    }

    void trailBotsTravelAtTheSameSpeedAsPeople() {
        Match m(73);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        const int width=m.data()["w"].toInt(), height=m.data()["h"].toInt();
        double travelled[2]={};
        auto heads=m.data()["snakes"].toArray();
        for(int tick=0;tick<24;++tick) {
            QVERIFY(m.tick(1));
            const auto next=m.data()["snakes"].toArray();
            for(int i=0;i<2;++i) {
                const int old=heads[i].toArray()[0].toInt(), now=next[i].toArray()[0].toInt();
                travelled[i]+=std::hypot(std::remainder(double(now%width-old%width),double(width)),
                                         std::remainder(double(now/width-old/width),double(height)));
            }
            heads=next;
        }
        QVERIFY(travelled[0]>100);
        QVERIFY(std::abs(travelled[0]-travelled[1])<12);
    }

    void trailBotsCoverMoreGroundWhenTerritoryScores() {
        // Compare identical starts and elapsed time. The human holds course.
        // Revisiting the same cell grows no territory, even after a wrap.
        int covered[2]={};
        for(int seed=1;seed<=8;++seed) {
            for(int territory=0;territory<2;++territory) {
                Match m(seed);
                const QString mode=territory?"territory":"classic";
                QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode",mode}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(host,"launch"));
                const int width=m.data()["w"].toInt();
                QSet<int> visited;
                for(int tick=0;tick<450;++tick) {
                    QVERIFY(m.tick(1));
                    const int p=m.data()["snakes"].toArray()[1].toArray()[0].toInt();
                    visited.insert(p%width/30+p/width/30*(width/30));
                }
                covered[territory]+=int(visited.size());
            }
        }
        qInfo() << "Distinct cells visited in 8 games, territory / classic:" << covered[1] << covered[0];
        QVERIFY(covered[1]>covered[0]);
    }

    void trailSimultaneousTerritoryUsesTheClosestHead() {
        Match m(81);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode","territory"}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(guest,"join"));
        QVERIFY(m.act(host,"launch"));
        const int width=m.data()["w"].toInt();
        const auto initial=m.data()["snakes"].toArray();
        const int a=initial[0].toArray()[0].toInt(), b=initial[1].toArray()[0].toInt();
        const double tx=(a%width+b%width)/2., ty=(a/width+b/width)/2.;
        bool compared=false;
        for(int tick=0;tick<100 && !compared;++tick) {
            const auto data=m.data();
            const auto snakes=data["snakes"].toArray();
            for(int i=0;i<2;++i) {
                const int h=snakes[i].toArray()[0].toInt();
                QVERIFY(m.play(i?guest:host,{{"op","steer"},{"angle",std::atan2(ty-h/width,tx-h%width)}}));
            }
            QVERIFY(m.tick(1));
            const auto current=m.data();
            const auto rows=current["snakes"].toArray();
            const int h=rows[0].toArray()[0].toInt(), k=rows[1].toArray()[0].toInt();
            const int x=(h%width)/30, y=(h/width)/30;
            if(x!=(k%width)/30 || y!=(k/width)/30) continue;
            const double dh=std::hypot(h%width-(x*30+15),h/width-(y*30+15));
            const double dk=std::hypot(k%width-(x*30+15),k/width-(y*30+15));
            if(dh+2>=dk) continue;
            compared=true;
            QCOMPARE(current["marks"].toArray()[y].toString().at(x),QChar('A'));
        }
        QVERIFY(compared);
    }

    void sketchBotReadersGiveDifferentTeamsTheFirstOpportunity() {
        QSet<int> teams;
        for (int seed = 1; seed <= 12; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","draw"},{"capacity",16},{"teams",4}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            QVERIFY(m.play(host,{{"op","select"},{"index",0}}));
            // After a blank first sketch seat one draws. Observe the first correct reader.
            const int turnTicks = m.data()["seconds"].toInt() * 10;
            QVERIFY(turnTicks > 0);
            QVERIFY(m.tick(turnTicks));
            for (int t = 0; t < 60 && m.data()["author"].toInt() == 0; ++t)
                QVERIFY(m.tick(1));
            QCOMPARE(m.data()["author"].toInt(), 1);
            for (int t = 0; t < turnTicks; ++t) {
                QVERIFY(m.tick(1));
                const auto data = m.data();
                if (data["effect"] == "correct") {
                    const int reader = data["mark"].toInt(-1);
                    QVERIFY(reader > 1);
                    teams.insert(m.view()["players"].toArray()[reader].toObject()["team"].toInt());
                    break;
                }
            }
        }
        QVERIFY(teams.size() >= 3);
    }

    void neonUnclaimedMissionsDrawAtTimeout_data() {
        QTest::addColumn<QString>("mode");
        for (auto mode : {"classic", "control", "escort", "core", "rescue"})
            QTest::newRow(mode) << QString::fromLatin1(mode);
    }

    void neonUnclaimedMissionsDrawAtTimeout() {
        QFETCH(QString, mode);
        Arcade game;
        game.game = "neon";
        game.mode = mode;
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        // This route never moves a control point onto either stationary spawn.
        game.launch(2, 1);
        for (int tick = 1; tick < 1200; ++tick) game.tick();
        QVERIFY(!game.finished);
        game.tick();
        QCOMPARE(game.scores[0] + game.scores[1], 0);
        QVERIFY(game.finished);
        QCOMPARE(game.winner, -1);
    }

    void neonCarryingTheCoreScoresUntilHit() {
        Arcade game;
        game.game = "neon";
        game.mode = "core";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const auto objective = [&] { return game.view(0)["objective"].toArray(); };
        const double aim = game.view(0)["pilots"].toArray().at(0).toArray().at(0).toDouble() > 13.5
            ? std::numbers::pi : 0.;
        for (int tick = 0; tick < 60 && objective()[2].toInt() < 0; ++tick) {
            QVERIFY(game.act(0, {{"op","walk"},{"x",0},{"y",1},{"angle",aim}}));
            game.tick();
        }
        QCOMPARE(objective()[2].toInt(), 0);
        for (int tick = 1; tick < 35; ++tick) game.tick();
        QCOMPARE(game.scores[0], 0);
        game.tick();
        QCOMPARE(game.scores[0], 1);
        QVERIFY(game.act(1, {{"op","pulse"},{"angle",aim - std::numbers::pi}}));
        QCOMPARE(objective()[2].toInt(), -1);
        QVERIFY(objective()[0].toDouble() >= 0);
        QCOMPARE(game.scores[1], 0);
    }

    void neonControlMovesWithoutPayingTheEscortBonus_data() {
        QTest::addColumn<int>("seed");
        QTest::newRow("centre-reselected") << 4;
        QTest::newRow("right-edge-with-pilot") << 263;
    }
    void neonControlMovesWithoutPayingTheEscortBonus() {
        QFETCH(int, seed);
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, seed);
        const auto start = game.view(0)["objective"].toArray();
        for (int tick = 1; tick < 180; ++tick) game.tick();
        QCOMPARE(game.view(0)["objective"].toArray(), start);
        game.tick();
        const auto point = game.view(0)["objective"].toArray();
        QVERIFY(point[0] != start[0] || point[1] != start[1]);
        // A pilot already standing in the new zone still needs three seconds.
        for (int tick = 1; tick < 30; ++tick) {
            QCOMPARE(game.scores[0] + game.scores[1], 0);
            game.tick();
        }
        QCOMPARE(game.scores[0] + game.scores[1], point[2].toInt() >= 0 ? 1 : 0);
    }

    void neonRescueCannotCollectTheSameMarkerTwice() {
        Arcade game;
        game.game = "neon";
        game.mode = "rescue";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 4);
        QVERIFY(enterNeonLane(game));
        const auto pilot = game.view(0)["pilots"].toArray().at(0).toArray();
        const double aim = pilot[0].toDouble() > 13.5 ? std::numbers::pi : 0.;
        for (int tick = 0; tick < 51; ++tick) {
            if (tick % 3 == 0)
                QVERIFY(game.act(0, {{"op","walk"},{"x",0},{"y",1},{"angle",aim}}));
            game.tick();
        }
        QCOMPARE(game.scores[0], 1);
    }

    void neonRescueScoresAnExtraPointForRevivingAnAlly() {
        Arcade game;
        game.game = "neon";
        game.mode = "rescue";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(16, 4));
        game.launch(16, 42);
        for (int seat = 0; seat < game.capacity; ++seat) game.substitutes.insert(seat, QString{});
        auto previous = game.view(0)["pilots"].toArray();
        while (!game.finished && game.clock < game.duration * 10) {
            const auto before = game.scores;
            game.tick();
            const auto pilots = game.view(0)["pilots"].toArray();
            for (int seat = 0; seat < game.capacity; ++seat) {
                if (game.scores[seat] - before[seat] != 2) continue;
                const auto team = game.view(seat);
                for (int ally = 0; ally < game.capacity; ++ally) {
                    if (game.sides[ally] != game.sides[seat] || previous.at(ally).toArray()[4].toInt()) continue;
                    if (pilots.at(ally).toArray()[4].toInt() != 1) continue;
                    QVERIFY(team["wards"].toArray().contains(ally));
                    game.substitutes.remove(ally);
                    QVERIFY(game.act(ally, {{"op","pulse"},{"angle",0.}}));
                    QVERIFY(!game.view(seat)["wards"].toArray().contains(ally));
                    return;
                }
                QFAIL("Two rescue points require a revived teammate");
            }
            previous = pilots;
        }
        QFAIL("The squad did not rescue a teammate");
    }

    void neonEscortScoresForTravelAndArrival() {
        Arcade game;
        game.game = "neon";
        game.mode = "escort";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 4);
        QVERIFY(enterNeonLane(game));
        const auto x = [&](int seat) {
            return game.view(seat)["pilots"].toArray().at(seat).toArray().at(0).toDouble();
        };
        // Approach from the right, leaving the other pilot behind at the left pad.
        const int pilot = x(0) > x(1) ? 0 : 1;
        const auto point = [&] { return game.view(pilot)["objective"].toArray(); };
        for (int step = 0; step < 240; ++step) {
            const double distance = point().at(0).toDouble() - x(pilot);
            QVERIFY(game.act(pilot, {{"op","walk"},{"x",0},{"y",std::clamp(distance * 5., -1., 1.)},{"angle",0}}));
            const int score = game.scores[pilot];
            game.tick();
            if (point().at(0).toDouble() < 3.) {
                QCOMPARE(score, 5);
                QCOMPARE(game.scores[pilot], score + 3);
                QVERIFY(game.finished);
                QCOMPARE(game.winner, pilot);
                return;
            }
        }
        QFAIL("A pilot following the payload never reached the finish");
    }

    void neonContestedControlRequiresANewFullHold() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const double aim = game.view(0)["pilots"].toArray().at(0).toArray().at(0).toDouble() > 13.5
            ? std::numbers::pi : 0.;
        const auto progress = [&] { return game.view(0)["objective"].toArray().at(3).toInt(); };
        // Both follow the open lane. The second arrives ten ticks later.
        for (int tick = 0; tick < 60; ++tick) {
            if (tick < 48) QVERIFY(game.act(0, {{"op","walk"},{"x",0},{"y",1},{"angle",aim}}));
            if (tick >= 10) QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",1},{"angle",aim - std::numbers::pi}}));
            game.tick();
            if (tick == 42) QVERIFY(progress() > 0);
        }
        QCOMPARE(progress(), 0);
        for (int tick = 0; tick < 25; ++tick) game.tick();
        QCOMPARE(game.scores[0] + game.scores[1], 0);
        for (int tick = 0; tick < 20 && !progress(); ++tick) {
            QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",1},{"angle",aim}}));
            game.tick();
        }
        QCOMPARE(progress(), 1);
        for (int tick = 1; tick < 30; ++tick) {
            QCOMPARE(game.scores[0] + game.scores[1], 0);
            game.tick();
        }
        QCOMPARE(game.scores[0], 1);
    }

    void neonReadyRepairIdentifiesOnlyTheAllyWhoWillReceiveIt() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(8, 2));
        game.launch(8, 42);
        for (int i = 0; i < 8; ++i) {
            QVERIFY(!game.view(i).contains("repair"));
            game.substitutes.insert(i, QString{});
        }
        // Take back the controls as soon as an injured ally is in reach.
        for (int tick = 0; tick < 600 && !game.finished; ++tick) {
            game.tick();
            for (int i = 0; i < 8; ++i) {
                const auto before = game.view(i);
                const int target = before["repair"].toInt(-1);
                if (target < 0 || target == i) continue;
                QCOMPARE(game.sides[target], game.sides[i]);
                game.substitutes.remove(i);
                const auto health = [target](QJsonObject state) {
                    return state["pilots"].toArray()[target].toArray()[3].toInt();
                };
                QVERIFY(game.act(i, {{"op","repair"}}));
                QCOMPARE(health(game.view(i)), health(before) + 1);
                QVERIFY(!game.view(i).contains("repair"));
                QVERIFY(!game.act(i, {{"op","repair"}}));
                return;
            }
        }
        QFAIL("No pilot saw their repair target before being able to help");
    }

    void neonHealthyBotsCanProtectInjuredPartners() {
        for(int seed=1;seed<=8;++seed) {
            Arcade a;
            a.game="neon";a.mode="control";a.duration=120;
            QVERIFY(a.arrangeSeats(8,2));
            a.launch(8,seed);
            for(int i=0;i<8;++i)a.substitutes.insert(i,QString{});
            auto rows=a.view(0)["pilots"].toArray();
            while(!a.finished && a.clock<600) {
                const auto before=rows[2].toArray();
                a.tick();
                auto view=a.view(0);
                rows=view["pilots"].toArray();
                const auto ally=rows[2].toArray();
                if(before[3]==3 && ally[3]==3 && ally[9]==0 && ally[13].toInt()>before[13].toInt()) {
                    QVERIFY(ally[7].toInt()>0);
                    QCOMPARE(view["radar"],a.view(2)["radar"]);
                    return;
                }
            }
        }
        QFAIL("A healthy partner never used a ready repair to support the squad");
    }

    void neonCustomTeamsShareOnlyTheirOwnSightings() {
        Arcade a;
        a.game="neon";a.duration=120;
        QVERIFY(a.arrangeSeats(4,2));
        a.sides={1,1,0,0};
        a.launch(4,12);
        for(int i=0;i<4;++i)a.substitutes.insert(i,QString{});
        int privateFrames=0;
        for(int t=0;t<240 && !a.finished;++t) {
            a.tick();
            const auto one=a.view(0), two=a.view(2);
            QCOMPARE(one["radar"],a.view(1)["radar"]);
            QCOMPARE(two["radar"],a.view(3)["radar"]);
            if(one["radar"]!=two["radar"]) ++privateFrames;
            for(int i=2;i<4;++i) {
                const auto mark=one["radar"].toArray()[i].toArray();
                if(mark.isEmpty() || mark[2].toInt() || mark[3].toBool())
                    QCOMPARE(one["pilots"].toArray()[i].toArray()[0].toDouble(),-1.);
            }
        }
        QVERIFY(privateFrames>0);
    }

    void neonOpenLaneSightAndFireHaveTheSameLimit() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(6, 6));
        game.launch(6, 42);
        const auto pilot = [&](int viewer, int subject) {
            return game.view(viewer)["pilots"].toArray()[subject].toArray();
        };
        // The opposing pads on the open middle row are 24 cells apart.
        int west = -1, east = -1;
        for (int i = 0; i < 6; ++i) {
            const double x = pilot(i, i)[0].toDouble();
            if (x == 3.5) west = i;
            if (x == 27.5) east = i;
        }
        QVERIFY(west >= 0 && east >= 0);
        const auto move = [&](int seat, double step, double angle) {
            return game.act(seat, {{"op","walk"},{"x",0},{"y",step/.205},{"angle",angle}});
        };
        // Back both pilots up by half a cell, exactly to the exclusive limit.
        for (int i = 0; i < 4; ++i) {
            QVERIFY(move(west, -.125, 0));
            QVERIFY(move(east, -.125, std::numbers::pi));
            game.tick();
        }
        QCOMPARE(pilot(east,east)[0].toDouble()-pilot(west,west)[0].toDouble(), 25.);
        QCOMPARE(pilot(west,east)[0].toDouble(), -1.);
        QVERIFY(game.act(west, {{"op","pulse"},{"angle",0}}));
        QCOMPARE(pilot(west,west)[10].toInt(), 0);
        QVERIFY(move(west, .125, 0));
        QVERIFY(move(east, 0, 0)); // Looking away.
        game.tick();
        QCOMPARE(pilot(west,east)[0].toDouble(), pilot(east,east)[0].toDouble());
        QCOMPARE(pilot(east,west)[0].toDouble(), -1.);
        QVERIFY(move(west, 0, 0));
        for (int i = 0; i < 4; ++i) game.tick();
        QVERIFY(game.act(west, {{"op","pulse"},{"angle",0}}));
        QCOMPARE(pilot(west,west)[10].toInt(), 1);
        QCOMPARE(pilot(east,east)[3].toInt(), 2);
    }

    void neonGrazingShotsCountFromEitherDirection() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const auto pilot = [&](int i) { return game.view(i)["pilots"].toArray()[i].toArray(); };
        const int west = pilot(0)[0].toDouble() < pilot(1)[0].toDouble() ? 0 : 1;
        const int east = 1 - west;
        for (int t = 0; t < 44; ++t) {
            for (int seat : {west, east})
                QVERIFY(game.act(seat, {{"op","walk"},{"x",0},{"y",.125/.205},
                                        {"angle", seat == west ? 0. : std::numbers::pi}}));
            game.tick();
        }
        QCOMPARE(pilot(east)[0].toDouble() - pilot(west)[0].toDouble(), 9.);
        const double edge = std::atan2(.35, 9.);
        for (int seat : {west, east}) {
            const double heading = seat == west ? 0. : std::numbers::pi;
            QVERIFY(game.act(seat, {{"op","walk"},{"x",0},{"y",0},{"angle",heading}}));
            QVERIFY(game.act(seat, {{"op","pulse"},{"angle",heading + edge + 1e-7}}));
            QCOMPARE(pilot(seat)[10].toInt(), 0);
        }
        for (int t = 0; t < 5; ++t) game.tick();
        QVERIFY(game.act(west, {{"op","pulse"},{"angle",edge}}));
        QVERIFY(game.act(east, {{"op","pulse"},{"angle",std::numbers::pi + edge}}));
        QCOMPARE(pilot(west)[10].toInt(), 1);
        QCOMPARE(pilot(east)[10].toInt(), 1);
    }

    void neonClassicReservesScaleWithMatchDuration_data() {
        QTest::addColumn<int>("seconds");
        QTest::addColumn<int>("lives");
        QTest::newRow("short") << 120 << 4;
        QTest::newRow("standard") << 180 << 5;
        QTest::newRow("long") << 240 << 6;
    }
    void neonClassicReservesScaleWithMatchDuration() {
        QFETCH(int, seconds);
        QFETCH(int, lives);
        for (const int seats : {2, 4}) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = seconds;
            QVERIFY(game.arrangeSeats(seats, 2));
            game.launch(seats, 1201);
            for (int viewer = 0; viewer < seats; ++viewer) {
                const auto state = game.view(viewer);
                QCOMPARE(state["goal"].toInt(), seats == 2 ? 4 * lives : 24);
                QCOMPARE(state["maxLives"].toInt(2), lives);
                for (const auto& pilot : state["pilots"].toArray())
                    QCOMPARE(pilot.toArray()[4].toInt(), lives);
            }
        }
    }

    void frontierBotsAbandonTheRuinsAfterACastleFalls() {
        // Several villages send reinforcements during the first siege.
        Arcade game;
        game.game = "frontier";
        QVERIFY(game.arrangeSeats(12, 2));
        game.launch(12, 8218);
        for (int seat = 0; seat < game.capacity; ++seat)
            game.substitutes.insert(seat, QString{});
        for (int tick = 0; tick < 6000 && !game.finished; ++tick) {
            game.tick();
            if (tick % 12) continue;
            const auto view = game.view(0);
            const auto alive = view["alive"].toArray(), homes = view["homes"].toArray();
            if (!alive.contains(false)) continue;
            int advancing = 0;
            for (int seat = 0; seat < game.capacity; ++seat) {
                for (auto unit : game.view(seat)["units"].toArray()) {
                    const auto row = unit.toArray();
                    if (row[1].toInt() != seat || row[6].toInt() < 0) continue;
                    for (int rival = 1 - seat % 2; rival < game.capacity; rival += 2) {
                        if (row[6] != homes[rival]) continue;
                        QVERIFY2(alive[rival].toBool(), "Reinforcements are marching to a defeated village");
                        ++advancing;
                    }
                }
            }
            QVERIFY(advancing > 0);
            return;
        }
        QFAIL("No castle fell during the siege");
    }

    void frontierAlliedBotsCanBreakAStalledSiege_data() {
        QTest::addColumn<int>("seed");
        QTest::addColumn<int>("minutes");
        QTest::newRow("stalled opening") << 7103 << 40;
        QTest::newRow("isolated reinforcements") << 8216 << 40;
        QTest::newRow("attrition after breach") << 7114 << 40;
        QTest::newRow("late breakthrough") << 7110 << 40;
        QTest::newRow("islet outposts promoted to castles") << 8211 << 40;
        QTest::newRow("both defenders keep repairing") << 15048 << 45;
    }

    void frontierAlliedBotsCanBreakAStalledSiege() {
        QFETCH(int, seed);
        Arcade game;
        game.game = "frontier";
        QVERIFY(game.arrangeSeats(12, 2));
        game.launch(2, seed);
        game.substitutes.insert(0, host);
        game.substitutes.insert(1, guest);
        int firstLoss = -1;
        // The opening may take longer on a defended map. Keep the wait
        // after elimination bounded independently of the opening length.
        QFETCH(int, minutes);
        for (int tick = 0; tick < minutes*60*5 && !game.finished; ++tick) {
            game.tick();
            if (tick % 25 || firstLoss >= 0) continue;
            const auto towns = game.view(0)["alive"].toArray();
            if (towns.contains(false)) firstLoss = tick;
        }
        QVERIFY2(game.finished, "The siege did not resolve within the simulated match budget");
        QVERIFY(firstLoss >= 0);
        QVERIFY2(game.clock - firstLoss < 4500, "The first defeated seat waited over 15 minutes");
    }

    void neonClassicSquadsCanOrientBeforeTheFirstVolley() {
        Arcade game;
        game.game = "neon";
        game.duration = 180;
        QVERIFY(game.arrangeSeats(16, 4));
        game.launch(16, 42);
        auto protectedSeat = [&](int seat) { return game.view(seat)["wards"].toArray().contains(seat); };
        for (int i = 0; i < 16; ++i) QVERIFY(protectedSeat(i));
        QVERIFY(game.act(0, {{"op","pulse"},{"angle",0.0}}));
        QVERIFY(!protectedSeat(0));
        for (int tick = 0; tick < 19; ++tick) game.tick();
        QVERIFY(protectedSeat(1));
        game.tick();
        QVERIFY(!protectedSeat(1));
    }

    void neonClassicSquadsStayInPlayUntilTheScoreRaceIsNearlyOver() {
        for (const int seats : {9, 16}) {
            int longWaits = 0;
            for (int seed = 41; seed <= 52; ++seed) {
                Arcade game;
                game.game = "neon";
                game.duration = 180;
                QVERIFY(game.arrangeSeats(seats, Arcade::teamCount(game.game, seats)));
                game.launch(1, seed);
                game.substitutes.insert(0, host);
                int out = -1;
                while (!game.finished && game.clock < game.duration * 10) {
                    game.tick();
                    if (out >= 0 || game.clock % 10) continue;
                    for (auto p : game.view(0)["pilots"].toArray())
                        if (!p.toArray()[4].toInt()) out = game.clock;
                }
                QVERIFY(game.finished);
                if (out >= 0 && game.clock - out > 200) ++longWaits;
            }
            QVERIFY2(longWaits <= 3, qPrintable(QString("Long waits in %1 of 12 matches with %2 pilots").arg(longWaits).arg(seats)));
        }
    }

    void relicCarrierCanGetHelpAgainstAShadowingGuard() {
        // The guard can mirror every sideways step. An escort can clear the lane.
        for (int seed : {10379, 10437, 10689}) {
            Arcade game;
            game.game = "relic";
            QVERIFY(game.arrangeSeats(2, 2));
            game.launch(2, seed);
            game.substitutes.insert(0, host);
            game.substitutes.insert(1, guest);
            for (int move = 0; move < 120 && !game.finished; ++move) game.tick();
            QVERIFY2(game.finished && game.scores.contains(2), qPrintable(QString("No second delivery on %1").arg(seed)));
        }
    }

    void relicDuelOffersBothPlayersAnOpeningMoveBeforeTheFirstPickup() {
        QSet<int> openings;
        for (int seed = 1; seed <= 48; ++seed) {
            Arcade game;
            game.game = "relic";
            QVERIFY(game.arrangeSeats(2, 2));
            game.launch(2, seed);
            const auto start = game.view(0);
            const int stone = start["stone"].toInt(-1);
            openings.insert(stone);
            for (const auto piece : start["units"].toArray()) {
                const int p = piece.toArray()[0].toInt();
                const int x = std::abs(stone % 7 - p % 7), y = std::abs(stone / 7 - p / 7);
                QVERIFY2((x && y) || x + y > 2, "A starting piece can take the relic on the first move");
            }
        }
        QCOMPARE(openings.size(), 2);
    }

    void neonDuelBotsCanRecoverAfterLosingTheFirstLife() {
        int quick = 0, recovered = 0;
        for (int seed = 1201; seed <= 1264; ++seed) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 180;
            QVERIFY(game.arrangeSeats(2, 2));
            game.launch(1, seed);
            game.substitutes.insert(0, QString{});
            int behind = -1;
            while (!game.finished && game.clock < game.duration * 10) {
                game.tick();
                if (behind >= 0) continue;
                const auto pilots = game.view(0)["pilots"].toArray();
                QCOMPARE(pilots.size(), 2);
                const int a = pilots[0].toArray()[4].toInt(), b = pilots[1].toArray()[4].toInt();
                if (a != b) behind = a < b ? 0 : 1;
            }
            QVERIFY(game.finished);
            quick += game.clock < 450;
            recovered += behind >= 0 && game.winner == behind;
        }
        QVERIFY2(quick <= 6, "Most standard duels should leave room for a second engagement");
        QVERIFY2(recovered > 0, "A first loss must leave a route to victory");
    }

    void neonFullSquadsHaveTimeToRegroupBeforeElimination() {
        int intact = 0;
        for (int seed = 1; seed <= 12; ++seed) {
            Arcade game;
            game.game = "neon";
            game.duration = 180;
            QVERIFY(game.arrangeSeats(16, 4));
            game.launch(1, seed);
            game.substitutes.insert(0, QString{});
            // Test real firefights with all seats active, including the substitute.
            for (int tick = 0; tick < 250 && !game.finished; ++tick) game.tick();
            const auto pilots = game.view(0)["pilots"].toArray();
            QCOMPARE(pilots.size(), 16);
            if (std::all_of(pilots.cbegin(), pilots.cend(), [](const auto& pilot) {
                    return pilot.toArray().at(4).toInt() > 0;
                })) ++intact;
        }
        QVERIFY2(intact >= 6, qPrintable(QString::number(intact)));
    }

    void neonBotsCanReturnFireAcrossAnOpenLane() {
        int hits = 0, shots = 0;
        // Find maps with a skilled bot in the open middle lane. The generous
        // reticle for small targets must not turn every shot into a hit.
        for (int seed = 1; seed <= 256; ++seed) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(6, 2));
            game.launch(5, seed);
            // Watch the bot from a teammate's view. Only seat five is a bot.
            if (game.profile(5).skill != 2) continue;
            const auto start = game.view(1)["pilots"].toArray()[5].toArray();
            if (start[0].toDouble() != 3.5 && start[0].toDouble() != 27.5) continue;
            // The opponent opens fire, giving up their initial protection.
            QVERIFY(game.act(4, {{"op","pulse"},{"angle",0.0}}));
            const int previous = shots;
            for (int tick = 0; tick < 24; ++tick) {
                game.tick();
                const auto view = game.view(1)["pilots"].toArray();
                const auto bot = view[5].toArray(), target = view[4].toArray();
                QVERIFY(target[0].toDouble() >= 0);
                const double dx = target[0].toDouble() - bot[0].toDouble();
                const double dy = target[1].toDouble() - bot[1].toDouble();
                QVERIFY(std::hypot(dx, dy) > 19);
                if (!bot[11].toInt()) continue;
                QVERIFY(tick > 0);
                QVERIFY(std::cos(std::atan2(dy, dx) - bot[2].toDouble()) > .99);
                ++shots;
                hits += bot[10].toInt();
                break;
            }
            QCOMPARE(shots, previous + 1);
        }
        QVERIFY(hits > 0 && hits < shots);
    }

    void neonBotsChooseDifferentApproachesWhileReloading() {
        for (int seed : {8, 16}) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(6, 2));
            game.launch(5, seed);
            QCOMPARE(game.profile(5).style, seed == 8 ? BotProfile::Cautious : BotProfile::Bold);
            QVERIFY(game.act(4, {{"op","pulse"},{"angle",0.0}}));
            const auto teammate = [&] { return game.view(1)["pilots"].toArray()[5].toArray(); };
            const auto start = teammate();
            while (game.clock < 30 && !teammate()[11].toInt()) game.tick();
            QCOMPARE(teammate()[11].toInt(), 1);
            game.tick();
            const auto after = teammate();
            QVERIFY(after[6].toInt() > 0);
            const double sidestep = std::abs(after[1].toDouble() - start[1].toDouble());
            if (game.profile(5).style == BotProfile::Cautious) QVERIFY(sidestep > .2); // Cautious, leave the firing line.
            else QVERIFY(sidestep < .05); // Bold, keep closing the distance.
        }
    }

    void neonCoverBlocksBothDirectionsAtTheSameCorner() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const auto pilot = [&](int seat) { return game.view(seat)["pilots"].toArray()[seat].toArray(); };
        const auto row = game.view(0)["map"].toArray()[12].toString();
        int wall = 4;
        while (wall < 22 && (row[wall] == '.' || row[wall + 1] != '.')) ++wall;
        QVERIFY(wall < 22);
        const int west = pilot(0)[0].toDouble() < 13.5 ? 0 : 1, east = 1 - west;
        const auto move = [&](int seat, int x, int y, int ticks) {
            // An eighth of a tile per tick, so both diagonals meet exactly at the corner.
            for (int tick = 0; tick < ticks; ++tick) {
                QVERIFY(game.act(seat, {{"op","walk"},{"x",y*.125/.205},{"y",x*.125/.205},{"angle",0}}));
                game.tick();
            }
            QVERIFY(game.act(seat, {{"op","walk"},{"x",0},{"y",0},{"angle",0}}));
        };
        move(west, 1, 0, (wall - 3)*8);
        move(east, -1, 0, (22 - wall)*8);
        move(east, 0, -1, 8);
        QCOMPARE(pilot(west)[0].toDouble(), wall + .5);
        QCOMPARE(pilot(east)[0].toDouble(), wall + 1.5);
        QCOMPARE(pilot(east)[1].toDouble(), 12.5);
        QVERIFY(game.act(west, {{"op","pulse"},{"angle",-std::numbers::pi/4}}));
        QVERIFY(game.act(east, {{"op","pulse"},{"angle",3*std::numbers::pi/4}}));
        QCOMPARE(pilot(west)[10].toInt(), 0);
        QCOMPARE(pilot(east)[10].toInt(), 0);
        // Step back into the open aisle. Both pilots can now tag each other.
        move(east, 0, 1, 8);
        QVERIFY(game.act(west, {{"op","pulse"},{"angle",0}}));
        QVERIFY(game.act(east, {{"op","pulse"},{"angle",std::numbers::pi}}));
        QCOMPARE(pilot(west)[10].toInt(), 1);
        QCOMPARE(pilot(east)[10].toInt(), 1);
    }

    void neonPulsesCannotBendAroundCover() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        // An open lane separates the pads. Both pilots stand near the same edge.
        for (int i : {0, 1})
            QVERIFY(game.act(i, {{"op","walk"},{"x",0},{"y",-1},{"angle",std::numbers::pi / 2}}));
        game.tick();
        game.tick();
        for (int i : {0, 1})
            QVERIFY(game.act(i, {{"op","walk"},{"x",0},{"y",0},{"angle",0}}));
        const auto pilots = [&] { return game.view(0)["pilots"].toArray(); };
        const double aim = pilots()[0].toArray()[0].toDouble() > 13.5 ? std::numbers::pi : 0.;
        // The beam crosses into the row of walls a few tiles ahead. The pilot
        // centre remains visible and within the original angular tolerance.
        const auto map = game.view(0)["map"].toArray();
        QVERIFY(map[12].toString().mid(8, 11).count('.') < 11);
        QVERIFY(game.act(0, {{"op","pulse"},{"angle",aim + (aim ? .032 : -.032)}}));
        QCOMPARE(pilots()[0].toArray()[10].toInt(), 0);
        for (int i = 0; i < 5; ++i) game.tick();
        QVERIFY(game.act(0, {{"op","pulse"},{"angle",aim}}));
        QCOMPARE(pilots()[0].toArray()[10].toInt(), 1);
    }

    void neonFirstValidShotEndsProtection_data() {
        QTest::addColumn<bool>("miss");
        QTest::newRow("hit") << false;
        QTest::newRow("miss") << true;
    }

    void neonFirstValidShotEndsProtection() {
        QFETCH(bool, miss);
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const auto pilot = [&](int seat) { return game.view(seat)["pilots"].toArray()[seat].toArray(); };
        const auto protectedFrom = [&](int viewer) { return game.view(viewer)["wards"].toArray().contains(1); };
        const double aim = pilot(0)[0].toDouble() > 13.5 ? std::numbers::pi : 0.;
        auto fire = [&](int seat, double angle) {
            return game.act(seat, {{"op","pulse"},{"angle",angle}});
        };
        for (int shot = 0; shot < 3; ++shot) {
            if (shot) for (int i = 0; i < 5; ++i) game.tick();
            QVERIFY(fire(0, aim));
        }
        QCOMPARE(pilot(1)[4].toInt(), 1);
        QVERIFY(protectedFrom(1));
        QVERIFY(enterNeonLane(game, 1));
        QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",0},{"angle",aim - std::numbers::pi}}));
        for (int i = 0; i < 5; ++i) game.tick();
        QVERIFY(protectedFrom(0));
        QVERIFY(fire(0, aim));
        QCOMPARE(pilot(1)[3].toInt(), 3);
        QVERIFY(!fire(1, 8.));
        QVERIFY(protectedFrom(1));
        QCOMPARE(pilot(1)[5].toInt(), 8);
        QVERIFY(fire(1, miss ? std::numbers::pi/2 : aim - std::numbers::pi));
        QCOMPARE(pilot(1)[5].toInt(), 7);
        QCOMPARE(pilot(0)[3].toInt(), miss ? 3 : 2);
        QVERIFY(!protectedFrom(1));
        QVERIFY(!protectedFrom(0));
        for (int i = 0; i < 5; ++i) game.tick();
        QVERIFY(fire(0, aim));
        QCOMPARE(pilot(1)[3].toInt(), 2);
    }

    void neonRespawnWaitsForANewSighting() {
        Arcade game;
        game.game = "neon";
        game.mode = "control";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 42);
        QVERIFY(enterNeonLane(game));
        const auto pilot = [&](int viewer, int index) { return game.view(viewer)["pilots"].toArray()[index].toArray(); };
        const double aim = pilot(0, 0)[0].toDouble() > 13.5 ? std::numbers::pi : 0.;
        for (int tick = 0; tick < 10; ++tick) {
            QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",1},{"angle",aim - std::numbers::pi}}));
            game.tick();
        }
        QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",0},{"angle",aim - std::numbers::pi}}));
        for (int shot = 0; shot < 3; ++shot) {
            if (shot) for (int tick = 0; tick < 5; ++tick) game.tick();
            QVERIFY(pilot(0, 1)[0].toDouble() > 0);
            QVERIFY(game.act(0, {{"op","pulse"},{"angle",aim}}));
        }
        QCOMPARE(pilot(1, 1)[4].toInt(), 1);
        QVERIFY(game.view(1)["wards"].toArray().contains(1));
        QVERIFY(!game.view(0)["wards"].toArray().contains(1));
        // A refresh immediately after the shot must not reuse the old sighting.
        QCOMPARE(pilot(0, 1)[0].toDouble(), -1.);
        QVERIFY(game.act(0, {{"op","walk"},{"x",0},{"y",0},{"angle",aim - std::numbers::pi}}));
        game.tick();
        QCOMPARE(pilot(0, 1)[0].toDouble(), -1.);
        QVERIFY(!game.view(0).contains("wards"));
        QVERIFY(enterNeonLane(game, 1));
        // Looking down the open lane again reveals the new position and protection together.
        QVERIFY(game.act(0, {{"op","walk"},{"x",0},{"y",0},{"angle",aim}}));
        game.tick();
        QCOMPARE(pilot(0, 1)[0].toDouble(), pilot(1, 1)[0].toDouble());
        QVERIFY(game.view(0)["wards"].toArray().contains(1));
        for (int tick = 0; tick < 8; ++tick) game.tick();
        QVERIFY(!game.view(1).contains("wards"));
    }

    void neonRespawnAvoidsTheOpenCrossfireWhenAnAllyHasCover() {
        Arcade game;
        game.game = "neon";
        game.mode = "classic";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(6, 2));
        game.launch(6, 31);
        const auto pilot = [&](int seat) { return game.view(seat)["pilots"].toArray()[seat].toArray(); };
        // Four and five face each other down the open gallery. Vacate one
        // friendly pad behind cover while the opening shields wear off.
        const auto safe = pilot(1);
        const auto exposed = pilot(5);
        const auto shooter = pilot(4);
        QCOMPARE(exposed[1], shooter[1]);
        for (int tick = 0; tick < 20; ++tick) {
            QVERIFY(game.act(1, {{"op","walk"},{"x",0},{"y",1},{"angle",safe[2]}}));
            game.tick();
        }
        QVERIFY(std::abs(pilot(1)[1].toDouble() - safe[1].toDouble()) > 1.5);
        const double aim = exposed[0].toDouble() < shooter[0].toDouble() ? std::numbers::pi : 0.;
        for (int shot = 0; shot < 3; ++shot) {
            if (shot) for (int tick = 0; tick < 5; ++tick) game.tick();
            QVERIFY(game.act(4, {{"op","pulse"},{"angle",aim}}));
        }
        const auto returned = pilot(5);
        QCOMPARE(returned[4].toInt(), exposed[4].toInt() - 1);
        QVERIFY(game.view(5)["wards"].toArray().contains(5));
        QCOMPARE(returned[0], safe[0]);
        QCOMPARE(returned[1], safe[1]);
    }

    void neonBotReturningFireDropsShieldOnTheShot() {
        Arcade game;
        game.game = "neon";
        game.mode = "classic";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(6, 2));
        game.launch(5, 31);
        // Only one opponent is exposed. Track the bot from a teammate's view.
        QVERIFY(game.act(4, {{"op","pulse"},{"angle",std::numbers::pi}}));
        for (int tick = 0; tick < 20; ++tick) {
            const auto view = game.view(1);
            const int shots = view["pilots"].toArray()[5].toArray()[11].toInt();
            QCOMPARE(view["wards"].toArray().contains(5), shots == 0);
            if (shots == 1) return;
            QVERIFY(game.act(4, {{"op","walk"},{"x",0},{"y",1},{"angle",std::numbers::pi}}));
            game.tick();
        }
        QFAIL("The exposed opponent should provoke a return shot before the shield times out");
    }

    void neonBotsLoseProtectionOnlyOnFireOrTimeout() {
        int respawns = 0, expired = 0;
        for (const int seed : {1, 10, 15, 20, 27, 47}) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(16, 4));
            game.launch(4, seed);
            for (int seat = 0; seat < 4; ++seat) game.substitutes.insert(seat, QString{});
            struct Spawn { int tick, shots; };
            QHash<int, Spawn> start;
            // Observe the opening ward at tick zero and subsequent respawns.
            while (!game.finished && game.clock < 360) {
                // Each team sees all its own pilots including those behind cover.
                for (int team = 0; team < 4; ++team) {
                    const auto view = game.view(team);
                    const auto wards = view["wards"].toArray(), pilots = view["pilots"].toArray();
                    QCOMPARE(pilots.size(), 16);
                    for (int seat = team; seat < 16; seat += 4) {
                        const int shots = pilots.at(seat).toArray().at(11).toInt();
                        if (wards.contains(seat)) {
                            if (!start.contains(seat)) {
                                start.insert(seat, {game.clock, shots});
                                if (game.clock) ++respawns;
                            }
                            QCOMPARE(shots, start.value(seat).shots);
                            QVERIFY(game.clock - start.value(seat).tick < 20);
                        } else if (start.contains(seat)) {
                            const auto spawn = start.take(seat);
                            if (game.clock - spawn.tick < 20) {
                                QCOMPARE(shots, spawn.shots + 1);
                            } else {
                                QCOMPARE(game.clock - spawn.tick, 20);
                                ++expired;
                            }
                        }
                    }
                }
                game.tick();
            }
        }
        QVERIFY(respawns > 0);
        QVERIFY(expired > 0);
    }

    void neonEliminatedPilotsDoNotLeaveLiveContacts() {
        Arcade game;
        game.game = "neon";
        game.mode = "classic";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(16, 4));
        // This layout gives both a witnessed elimination and one behind cover.
        game.launch(4, 2);
        int confirmed = 0, hidden = 0;
        while (!game.finished && game.clock < game.duration * 10) {
            game.tick();
            for (int team = 0; team < 4; ++team) {
                const auto view = game.view(team);
                const auto radar = view["radar"].toArray(), pilots = view["pilots"].toArray();
                for (int i = 0; i < pilots.size(); ++i) {
                    if (pilots[i].toArray()[4].toInt()) continue;
                    const auto mark = radar[i].toArray();
                    if (mark.isEmpty()) ++hidden;
                    else {
                        QVERIFY2(mark[3].toBool(), "An eliminated pilot is still marked as a live contact");
                        ++confirmed;
                    }
                }
            }
        }
        QVERIFY(confirmed && hidden);
    }

    void neonEliminationDoesNotBroadcastAPermanentHit() {
        for (int seed = 1; seed <= 4; ++seed) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(16, 4));
            game.launch(16, seed);
            for (int i = 0; i < 16; ++i) game.substitutes.insert(i, QString{});
            while (!game.finished && game.clock < 900) {
                game.tick();
                for (int i = 0; i < 16; ++i) {
                    const auto view = game.view(i);
                    if (view["pilots"].toArray()[i].toArray()[4] != 0 || !view.contains("incoming")) continue;
                    for (int t = 0; t < 5; ++t) game.tick();
                    if (game.finished) break;
                    QVERIFY(!game.view(i).contains("incoming"));
                    return;
                }
            }
        }
        QFAIL("No player was eliminated before the final exchange");
    }

    void neonBotTurnsToAnExposedCarrierBeforeANearerDecoy() {
        // Free for all avoids shared sightings. Seat zero moves first with
        // exactly the last published positions still in front of it.
        for (int seed = 1; seed <= 12; ++seed) {
            Arcade game;
            game.game = "neon";
            game.mode = "core";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(16, 16));
            game.launch(16, seed);
            for (int i = 0; i < 16; ++i) game.substitutes.insert(i, QString{});
            while (!game.finished && game.clock < 480) {
                game.tick();
                const auto view = game.view(0);
                const int holder = view["objective"].toArray()[2].toInt();
                if (holder <= 0 || game.finished || view["wards"].toArray().contains(holder)) continue;
                const auto rows = view["pilots"].toArray(), self = rows[0].toArray();
                if (!self[4].toInt() || !self[5].toInt() || rows[holder].toArray()[0].toDouble() < 0) continue;
                const auto delta = [&](int i) {
                    const auto row = rows[i].toArray();
                    return QPointF(row[0].toDouble() - self[0].toDouble(), row[1].toDouble() - self[1].toDouble());
                };
                const auto goal = delta(holder);
                const auto range = goal.manhattanLength();
                if (range < 3 || range > 11) continue;
                const double aim = std::atan2(goal.y(), goal.x());
                for (int j = 1; j < rows.size(); ++j) {
                    const auto other = delta(j);
                    if (rows[j].toArray()[0].toDouble() < 0 ||
                        QPointF::dotProduct(other, other) >= QPointF::dotProduct(goal, goal) ||
                        std::cos(std::atan2(other.y(), other.x()) - aim) > .95) continue;
                    game.tick();
                    const auto heading = game.view(0)["pilots"].toArray()[0].toArray()[2].toDouble();
                    QVERIFY(std::cos(heading - aim) > .999);
                    return;
                }
            }
        }
        QFAIL("No carrier and nearer decoy crossed the same field of view");
    }

    void neonOnlyReportsABearingDuringAHit() {
        Match m(1);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","neon"},{"capacity",16},{"teams",4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        bool hit = false;
        for (int tick=0; tick<600 && m.game.active(); ++tick) {
            const auto view = m.view();
            const auto data = view["data"].toObject();
            const bool impact = data["pilots"].toArray().at(0).toArray().at(9).toInt() > 0;
            QCOMPARE(data.contains("incoming"),impact);
            if (impact) {
                hit = true;
                QVERIFY(ChannelGame::validView(view));
                auto invalid = view;
                auto payload = data;
                payload["incoming"] = 8;
                invalid["data"] = payload;
                QVERIFY(!ChannelGame::validView(invalid));
                payload = data;
                payload["wards"] = QJsonArray{16};
                invalid["data"] = payload;
                QVERIFY(!ChannelGame::validView(invalid));
            } else if (hit) return;
            QVERIFY(m.tick(1));
        }
        QFAIL("Expected an impact followed by a quiet frame");
    }

    void neonBotsFaceTheTargetBeforeFiringFromTeamSightings() {
        int shots = 0, turns = 0;
        for (int seed = 1; seed <= 8; ++seed) {
            Arcade game;
            game.game = "neon";
            game.mode = "classic";
            game.duration = 120;
            QVERIFY(game.arrangeSeats(16, 4));
            game.launch(1, seed);
            // The four members of the same squad share a public view. Read one
            // of them each time to observe the bot's heading and spent ammo.
            auto previous = game.view(0)["pilots"].toArray();
            while (!game.finished && game.clock < 240) {
                game.tick();
                const auto current = game.view(0)["pilots"].toArray();
                for (int i : {4, 8, 12}) {
                    const auto from = previous[i].toArray(), to = current[i].toArray();
                    if (to[11].toInt() == from[11].toInt() || to[4] != from[4]) continue;
                    ++shots;
                    // The view rounds angles to hundredths of a radian.
                    if (std::cos(to[2].toDouble() - from[2].toDouble()) < std::cos(.70)) ++turns;
                }
                previous = current;
            }
        }
        QVERIFY(shots > 0);
        QCOMPARE(turns, 0);
    }

    void neonSquadsCanRegroupAfterTheOpeningExchange() {
        int playing = 0;
        for (int seed = 1; seed <= 12; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","neon"},{"capacity",16},{"teams",4}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            for (int i=0; i<300 && m.game.active(); ++i) QVERIFY(m.tick(1));
            QVERIFY(ChannelGame::validView(m.view()));
            if (m.game.active()) ++playing;
        }
        QVERIFY2(playing >= 9, qPrintable(QString::number(playing)));
    }

    void neonGalleriesHaveConnectedRoomsAndAlternativeApproaches() {
        for (int seats = 2; seats <= 16; ++seats) {
            QSet<QString> entrances;
            for (int seed = 1; seed <= 32; ++seed) {
                Arcade a;
                a.game = "neon";
                a.mode = "escort";
                a.duration = 120;
                QVERIFY(a.arrangeSeats(seats, Arcade::groups(seats)));
                a.launch(seats, seed);
                const auto state = a.view(0);
                QStringList rows;
                for (const auto& row : state["map"].toArray()) rows.append(row.toString());
                const int n = rows.size(), mid = n/2;
                int stairs = -1, open = 0;
                for (int y = 0; y < n; ++y) {
                    if (stairs < 0 && rows[y].contains('4')) stairs = y;
                    for (int x = 0; x < n; ++x) {
                        QCOMPARE(rows[y][x], rows[n-1-y][n-1-x]);
                        if (rows[y][x] != '.') continue;
                        QVERIFY(x && y && x<n-1 && y<n-1);
                        ++open;
                    }
                }
                QVERIFY2(stairs >= 6 && stairs <= mid-4, "A distinct upper gallery must flank each side of the hall");
                entrances.insert(rows[stairs]);
                for (int x = 1; x < n-1; ++x) QCOMPARE(rows[mid][x], QChar('.'));
                // Each wing connects to the central floor and to both neighbours.
                for (int lo : {1, stairs+1, n-stairs}) {
                    const int hi = lo==1 ? stairs : lo==stairs+1 ? n-1-stairs : n-1;
                    QVERIFY(rows[stairs].mid(lo,hi-lo).contains(".."));
                    for (int x=lo; x<hi; ++x) {
                        if (rows[stairs][x]!='.') continue;
                        for (int y=stairs-2; y<=stairs+2; ++y) QCOMPARE(rows[y][x], QChar('.'));
                    }
                    int doors = 0, walls = 0;
                    for (int y = lo; y < hi; ++y) {
                        if (rows[y][stairs]=='.') ++doors;
                        else ++walls;
                    }
                    QVERIFY(doors >= 2 && walls >= 3);
                }
                QVector<int> cells{mid*n + mid};
                QSet<int> seen{cells.front()};
                for (int at=0; at<cells.size(); ++at) {
                    for (int step : {1,-1,n,-n}) {
                        const int cell=cells[at]+step;
                        if (seen.contains(cell) || rows[cell/n][cell%n]!='.') continue;
                        cells.append(cell);
                        seen.insert(cell);
                    }
                }
                QCOMPARE(cells.size(), open);
                for (auto item : state["gems"].toArray()) {
                    auto pos=item.toArray();
                    QVERIFY(seen.contains(int(pos[1].toDouble())*n+int(pos[0].toDouble())));
                }
            }
            QVERIFY2(entrances.size()>=4, "Changing the seed must change the routes");
        }
    }

    void neonDuelOffersBothSidesTheSameEscapeSupplies() {
        for(int seed=1;seed<=32;++seed) {
            Arcade game;
            game.game="neon";game.duration=120;
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            const auto view=game.view(0);
            const auto gems=view["gems"].toArray(), rows=view["map"].toArray();
            int repairs=0, boosts=0;
            for(const auto item:gems) {
                const auto g=item.toArray();
                if(g[2]==0) continue;
                const auto x=g[0].toDouble(), y=g[1].toDouble();
                QVERIFY(rows[int(y)].toString().at(int(x))=='.');
                QVERIFY(gems.contains(QJsonArray{rows.size()-x,rows.size()-y,g[2]}));
                if(g[2]==1) ++repairs;
                if(g[2]==2) ++boosts;
            }
            QVERIFY(repairs>=2 && boosts>=2);
        }
    }

    void neonEachSpawnHasAReachableEnergyCell() {
        for (int seats : {2,4,8,16}) for (int seed=1;seed<=12;++seed) {
            Arcade game;
            game.game="neon";game.duration=120;
            QVERIFY(game.arrangeSeats(seats,Arcade::groups(seats)));
            game.launch(seats,seed);
            const auto view=game.view(0);
            const auto grid=view["map"].toArray();
            const int n=grid.size();
            QSet<int> cells;
            for(const auto& item:view["gems"].toArray()) {
                const auto gem=item.toArray();
                if(gem[2]==0)cells.insert(int(gem[0].toDouble())+n*int(gem[1].toDouble()));
            }
            for(int i=0;i<seats;++i) {
                const auto pilot=game.view(i)["pilots"].toArray()[i].toArray();
                const int start=int(pilot[0].toDouble())+n*int(pilot[1].toDouble());
                QVector<int> distance(n*n,-1), queue{start};
                distance[start]=0;
                int closest=-1;
                for(int j=0;j<queue.size();++j) {
                    const int cell=queue[j];
                    if(cells.contains(cell)) {closest=distance[cell];break;}
                    for(int offset:{1,-1,n,-n}) {
                        const int next=cell+offset;
                        if(distance[next]>=0 || grid[next/n].toString().at(next%n)!='.')continue;
                        distance[next]=distance[cell]+1;queue.append(next);
                    }
                }
                QVERIFY2(closest>=0 && closest<=5,qPrintable(QString("%1 seats, seed %2, pilot %3: %4 tiles to energy").arg(seats).arg(seed).arg(i).arg(closest)));
            }
        }
    }

    void neonDepletedPilotCanReturnToTheSameEnergyCell() {
        Arcade game;
        game.game="neon";game.duration=120;
        QVERIFY(game.arrangeSeats(2,2));
        game.launch(2,1);
        auto state=[&] {return game.view(0)["pilots"].toArray()[0].toArray();};
        const double away=state()[2].toDouble()+std::acos(-1.);
        for(int i=0;i<8;++i) {
            QVERIFY(game.act(0,{{"op","pulse"},{"angle",away}}));
            for(int t=0;t<5;++t)game.tick();
        }
        QCOMPARE(state()[5].toInt(),0);
        QVERIFY(!game.act(0,{{"op","pulse"},{"angle",away}}));
        const auto initial=game.view(0);
        const auto grid=initial["map"].toArray();
        const int n=grid.size(),start=int(state()[0].toDouble())+n*int(state()[1].toDouble());
        QSet<int> cells;
        for(const auto& item:initial["gems"].toArray()) {
            const auto gem=item.toArray();
            if(gem[2]==0)cells.insert(int(gem[0].toDouble())+n*int(gem[1].toDouble()));
        }
        QVector<int> parent(n*n,-1), queue{start}, path;
        parent[start]=start;
        for(int j=0;j<queue.size();++j) {
            const int cell=queue[j];
            if(cells.contains(cell)) {
                for(int at=cell;at!=start;at=parent[at])path.prepend(at);
                break;
            }
            for(int offset:{1,-1,n,-n}) {
                const int next=cell+offset;
                if(parent[next]>=0 || grid[next/n].toString().at(next%n)!='.')continue;
                parent[next]=cell;queue.append(next);
            }
        }
        QVERIFY(!path.isEmpty() && path.size()<=5);
        for(int cell:path) {
            const QPointF target(cell%n+.5,cell/n+.5);
            for(int t=0;t<7;++t) {
                const auto p=state();
                const QPointF diff=target-QPointF(p[0].toDouble(),p[1].toDouble());
                const double distance=std::hypot(diff.x(),diff.y());
                if(distance<.08)break;
                QVERIFY(game.act(0,{{"op","walk"},{"x",0},{"y",std::min(1.,distance/.205)},{"angle",std::atan2(diff.y(),diff.x())}}));
                game.tick();
            }
        }
        QVERIFY(game.act(0,{{"op","walk"},{"x",0},{"y",0},{"angle",away}}));
        QCOMPARE(state()[5].toInt(),8);
        QCOMPARE(state()[12].toInt(),1);
        QVERIFY(game.act(0,{{"op","pulse"},{"angle",away}}));
        for(int t=0;t<30;++t)game.tick();
        QCOMPARE(state()[5].toInt(),7);
        for(int t=0;t<45;++t)game.tick();
        QCOMPARE(state()[5].toInt(),8);
        QCOMPARE(state()[12].toInt(),2);
    }

    void neonSpawnLooksAlongAnOpenApproach() {
        for(int seats:{2,4,8,12,16})for(int seed=1;seed<=12;++seed) {
            Arcade a;
            a.game="neon";a.duration=120;
            QVERIFY(a.arrangeSeats(seats,Arcade::groups(seats)));
            a.launch(seats,seed);
            const auto map=a.view(0)["map"].toArray();
            for(int i=0;i<seats;++i) {
                const auto p=a.view(i)["pilots"].toArray()[i].toArray();
                for(int step=1;step<=24;++step) {
                    const auto x=int(p[0].toDouble()+std::cos(p[2].toDouble())*step/8);
                    const auto y=int(p[1].toDouble()+std::sin(p[2].toDouble())*step/8);
                    QCOMPARE(map[y].toString().at(x),QChar('.'));
                }
            }
        }
    }

    void cloudAllBotTeamsCoverBothApproaches() {
        for(int seed=1;seed<=128;++seed) {
            Arcade a;
            a.game="cloud";
            QVERIFY(a.arrangeSeats(4,2));
            a.launch(1,seed);
            for(int k=0;k<4;++k)
                QVERIFY(a.act(0,{{"op","place"},{"lane",0},{"slot",k},{"kind",0}}));
            int lanes=0;
            for(const auto& item:a.view(0)["units"].toArray()) {
                const auto unit=item.toArray();
                if(unit[0].toInt()%2)lanes|=1<<unit[1].toInt();
            }
            QCOMPARE(lanes,3);
        }
    }

    void neonDuelStartsBehindCover_data() {
        QTest::addColumn<QString>("mode");
        for (const auto& mode : Arcade::modes("neon"))
            QTest::newRow(qPrintable(mode)) << mode;
    }

    void neonDuelStartsBehindCover() {
        QFETCH(QString, mode);
        for (int seed = 1; seed <= 12; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","neon"},{"capacity",2},{"teams",2},{"mode",mode}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            QVERIFY(m.tick(6));
            QVERIFY(m.data()["radar"].toArray()[1].toArray().isEmpty());
        }
    }

    void neonBotsStartWithTheSameWeaponCooldown() {
        Match m(42);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","neon"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        const auto pilots=m.data()["pilots"].toArray();
        QCOMPARE(pilots[0].toArray()[6].toInt(),0);
        QCOMPARE(pilots[2].toArray()[6].toInt(),0);
        QVERIFY(m.play(host,{{"op","pulse"},{"angle",0}}));
        QCOMPARE(m.data()["pilots"].toArray()[0].toArray()[6].toInt(),5);
        QVERIFY(!m.play(host,{{"op","pulse"},{"angle",0}}));
        QVERIFY(m.tick(5));
        QCOMPARE(m.data()["pilots"].toArray()[0].toArray()[6].toInt(),0);
    }

    void trailVariantsKeepTheirStateValid() {
        for (const QString mode : {"classic","loops","territory","shed","baton","bounty","symbiosis"}) {
            Match m(81);
            QVERIFY2(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode",mode}}),qPrintable(mode));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(guest,"join"));
            QVERIFY(m.act(host,"launch"));
            const int width=m.data()["w"].toInt(), height=m.data()["h"].toInt();
            QVERIFY(!m.play(host,{{"op","steer"},{"angle",8}}));
            QVERIFY(!m.play(host,{{"op","shed"}})); // Initial tail is too short.
            for (int step=0;step<150;++step) {
                const auto data=m.data();
                const int head=data["snakes"].toArray()[0].toArray()[0].toInt();
                const double x=head%width, y=head/width;
                double best=1e9, angle=0;
                for (auto v:data["fruit"].toArray()) {
                    const auto f=v.toArray();
                    const double dx=std::remainder(f[0].toInt()-x,double(width)), dy=std::remainder(f[1].toInt()-y,double(height));
                    if (std::hypot(dx,dy)<best) { best=std::hypot(dx,dy); angle=std::atan2(dy,dx); }
                }
                QVERIFY(m.play(host,{{"op","steer"},{"angle",angle}}));
                QVERIFY(m.tick(1));
                if (step%10==0) QVERIFY2(ChannelGame::validView(m.view()),qPrintable(mode));
                if (mode=="shed" && m.data()["stats"].toArray()[0].toArray()[0].toInt()>=6) {
                    QVERIFY(m.play(host,{{"op","shed"}}));
                    QVERIFY(!m.play(host,{{"op","shed"}}));
                    const auto debris = m.data()["debris"].toArray();
                    QVERIFY(!debris.isEmpty());
                    QCOMPARE(m.data()["abilities"].toArray()[0].toArray()[0].toInt(),6);
                    QVERIFY(m.tick(10));
                    QCOMPARE(m.data()["debris"].toArray(),debris);
                    QCOMPARE(m.data()["abilities"].toArray()[0].toArray()[0].toInt(),5);
                    break;
                }
            }
            const auto data=m.data();
            if (mode=="territory") {
                const auto grid = data["marks"].toArray().toVariantList();
                QCOMPARE(grid.size(),17);
                QVERIFY(std::any_of(grid.cbegin(),grid.cend(),[](const auto& row){return row.toString().contains('A');}));
            }
            if (mode=="baton") QCOMPARE(data["token"].toArray().size(),3);
            if (mode=="symbiosis" || mode=="shed") QCOMPARE(data["abilities"].toArray().size(),2);
            if (mode=="bounty") QVERIFY(data.contains("traces"));
            QVERIFY2(ChannelGame::validView(m.view()),qPrintable(mode));
        }
    }
    void trailLongSnakesLeaveSpaceAfterAnUnshieldedCollision() {
        Match m(32);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",16},{"teams",16}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        auto previous = m.data()["stats"].toArray();
        for (int step=0; step<1200 && m.tick(1); ++step) {
            const auto stats = m.data()["stats"].toArray();
            for (int i=0; i<stats.size(); ++i) {
                const auto old = previous[i].toArray(), row = stats[i].toArray();
                if (old[0].toInt()<14 || row[2]==old[2] || row[0].toInt()>=old[0].toInt()) continue;
                // Keep five links, halve the excess. Allow one pickup on the contact tick.
                QVERIFY(row[0].toInt()<=5+(old[0].toInt()+1-5)/2);
                QVERIFY(row[0].toInt()>=5);
                QVERIFY(row[1].toInt()>=old[1].toInt());
                QCOMPARE(row[5].toInt(),1);
                return;
            }
            previous=stats;
        }
        QFAIL("Expected a long snake to hit a body");
    }
    void trailStatusOnlyChangesWithVisibleEffects() {
        Match m(32);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",16},{"teams",16}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        int changes = 0, hiddenTicks = 0;
        auto previous = m.data()["stats"].toArray();
        for (int step=0; step<150; ++step) {
            QVERIFY(m.tick(1));
            const auto stats = m.data()["stats"].toArray();
            for (int i=0; i<stats.size(); ++i) {
                const auto old = previous[i].toArray(), row = stats[i].toArray();
                for (int k=3; k<6; ++k) {
                    if (old[k]==row[k]) continue;
                    ++changes;
                    if (old[k].toInt()>0 && row[k].toInt()>0) ++hiddenTicks;
                }
            }
            previous = stats;
        }
        QVERIFY(changes>0);
        QCOMPARE(hiddenTicks,0);
    }
    void trailRelayFormsTeamsOnlyWhenEverybodyHasAPartner() {
        Match m(32);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",4},{"teams",4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(host,"resize",{{"mode","baton"}}));
        QCOMPARE(m.view()["sides"].toArray(),QJsonArray({0,1,0,1}));
        QVERIFY(m.act(host,"resize",{{"capacity",3}}));
        QCOMPARE(m.view()["teams"].toInt(),3);
        QVERIFY(m.act(host,"resize",{{"capacity",9}}));
        QCOMPARE(m.view()["teams"].toInt(),3);
        QVERIFY(m.act(host,"resize",{{"mode","classic"}}));
        QCOMPARE(m.view()["teams"].toInt(),9);
        QVERIFY(m.act(host,"resize",{{"mode","baton"}}));
        QVERIFY(m.act(host,"launch"));
        QVERIFY(m.tick(100));
        QVERIFY(ChannelGame::validView(m.view()));
    }
    void relayScoresOnlyCompleteSecondsOfPossession() {
        Match m(41);
        QVERIFY(m.collectBaton());
        const int holder=m.data()["token"].toArray()[2].toInt();
        auto score = [&] { return m.view()["players"].toArray()[holder].toObject()["score"].toInt(); };
        QCOMPARE(score(),0);
        QVERIFY(m.tick(9));
        QCOMPARE(score(),0);
        QVERIFY(m.tick(1));
        QCOMPARE(score(),1);
        QVERIFY(m.tick(10));
        QCOMPARE(score(),2);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void relayPickupLockIsSharedAndExpiresEvenAfterRejoining() {
        Match m(41);
        QVERIFY(m.collectBaton());
        const int holder=m.data()["token"].toArray()[2].toInt();
        for (int elapsed=0;elapsed<25;++elapsed) {
            if (elapsed==4) QVERIFY(m.game.end("disconnected",guest));
            if (elapsed==8) QVERIFY(m.game.resume(guest));
            QCOMPARE(m.data()["token"].toArray()[2].toInt(),holder);
            QCOMPARE(m.data()["grip"].toInt(),5-elapsed/5);
            if (elapsed>=4 && elapsed<8)
                QVERIFY(m.view(guest)["data"].toObject().isEmpty());
            else
                QCOMPARE(m.view(guest)["data"].toObject()["grip"],m.data()["grip"]);
            QVERIFY(ChannelGame::validView(m.view()));
            QVERIFY(m.tick(1));
        }
        QCOMPARE(m.data()["grip"].toInt(),m.data()["token"].toArray()[2].toInt()==holder ? 0 : 5);
    }

    void relayBotCutsOffAStraightRunAcrossTheArenaEdge() {
        Match m(3);
        QVERIFY(m.collectBaton(true));
        // No further commands. A pursuer following the tail at equal speed
        // cannot catch up, even after repeated crossings of the same arena.
        int elapsed=0;
        while (elapsed<500 && m.data()["token"].toArray()[2].toInt()==0) {
            QVERIFY(m.tick(1));
            ++elapsed;
        }
        QVERIFY(elapsed>=25);
        QCOMPARE(m.data()["token"].toArray()[2].toInt(),1);
    }

    void relayTeamsLeaveSpaceAroundTheCarrier() {
        Match m(24);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",16},{"teams",4},{"mode","baton"},{"duration",90}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        int carried=0, crowded=0, steals=0, passes=0, previous=-1;
        const auto sides=m.view()["sides"].toArray();
        for (int tick=0;tick<900;++tick) {
            QVERIFY(m.tick(1));
            const auto arena=m.data();
            const int carrier=arena["token"].toArray()[2].toInt();
            if (carrier<0) continue;
            if (previous>=0 && previous!=carrier) {
                if (sides[carrier]==sides[previous]) ++passes;
                else ++steals;
            }
            previous=carrier;
            ++carried;
            const int w=arena["w"].toInt();
            const auto heads=arena["snakes"].toArray();
            const int pos=heads[carrier].toArray()[0].toInt();
            int neighbours=0;
            for (int i=0;i<heads.size();++i) if (i!=carrier) {
                const int other=heads[i].toArray()[0].toInt();
                // A 21 px portrait spans about 50 world units on a phone.
                const int x=pos%w-other%w,y=pos/w-other/w;
                if (x*x+y*y<50*50) ++neighbours;
            }
            if (neighbours>=2) ++crowded;
        }
        QVERIFY2(crowded*2<carried, qPrintable(QString("%1 crowded ticks out of %2").arg(crowded).arg(carried)));
        QVERIFY(passes>0 && steals>0);
    }

    void relayAcceptsAnAbsentLockButRejectsImpossibleDurations() {
        Match m(41);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode","baton"}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(host,"launch"));
        auto view=m.view(), data=m.data();
        QCOMPARE(data["token"].toArray()[2].toInt(),-1);
        data.remove("grip");
        view["data"]=data;
        QVERIFY(ChannelGame::validView(view));
        data["grip"]=1;
        view["data"]=data;
        QVERIFY(!ChannelGame::validView(view));
        QVERIFY(m.tick(100));
        view=m.view();
        data=m.data();
        QVERIFY(data["token"].toArray()[2].toInt()>=0);
        for (auto value : QJsonArray{-1,6,2.5,"3"}) {
            data["grip"]=value;
            view["data"]=data;
            QVERIFY(!ChannelGame::validView(view));
        }
    }
    void trailSymbiosisPairsNearbyPlayers() {
        Match m(32);
        QVERIFY(m.game.start(host,"Host",0,500,{{"game","trail"},{"capacity",2},{"teams",2},{"mode","symbiosis"}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(guest,"join"));
        QVERIFY(m.act(host,"launch"));
        QVERIFY(m.play(guest,{{"op","steer"},{"angle",3.141592653589793}}));
        for (int step=0;step<40 && m.data()["abilities"].toArray()[0].toArray()[1].toInt()<0;++step)
            QVERIFY(m.tick(1));
        const auto abilities=m.data()["abilities"].toArray();
        QCOMPARE(abilities[0].toArray()[1].toInt(),1);
        QCOMPARE(abilities[1].toArray()[1].toInt(),0);
        QCOMPARE(abilities[0].toArray()[2].toInt(),5);
        QVERIFY(m.tick(9));
        QCOMPARE(m.data()["abilities"].toArray(),abilities);
        QVERIFY(m.tick(1));
        QCOMPARE(m.data()["abilities"].toArray()[0].toArray()[2].toInt(),4);
        QVERIFY(ChannelGame::validView(m.view()));
    }
    void disconnectedCloudPlayerKeepsTheirFormation() {
        Match m(32);
        QVERIFY(m.start("cloud"));
        QVERIFY(m.play(guest,{{"op","place"},{"lane",0},{"slot",0},{"kind",2}}));
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.play(host,{{"op","place"},{"lane",0},{"slot",0},{"kind",0}}));
        auto d=m.data();
        QVERIFY(d["ready"].toArray()[1].toBool());
        for (int i=1;i<4;++i)
            QVERIFY(m.play(host,{{"op","place"},{"lane",i/2},{"slot",i%2},{"kind",i%3}}));
        d=m.data();
        QVERIFY(d["fighting"].toBool());
        bool giant=false;
        for (auto value:d["units"].toArray()) {
            const auto u=value.toArray();
            if(u[0].toInt()==1 && u[1].toInt()==0 && u[2].toInt()==2) giant=true;
        }
        QVERIFY(giant);
        QVERIFY(ChannelGame::validView(m.view()));
    }
    void stormBotsPreferGoldTheyCanReachBeforeItShifts() {
        int now = 0, later = 0;
        for (int seed = 1; seed <= 64; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            const auto view=m.data();
            const int gold=view["wind"].toInt(), next=view["nextGold"].toInt();
            // The first defender answers a rush on the ordinary bridge.
            // Neither bonus platform is contested when reinforcements leave.
            QVERIFY(m.play(host,{{"op","deploy"},{"kind",2},{"lane",3-gold-next}}));
            QVERIFY(m.tick(40));
            for (const auto& unit : m.data()["units"].toArray()) {
                const auto row=unit.toArray();
                // The third deployment is the bot's first reinforcement.
                if (row[1]!=1 || row[0]!=3) continue;
                if (row[2]==gold) ++now;
                if (row[2]==next) ++later;
            }
        }
        qInfo()<<"Unopposed bonus bridge, current / next"<<now<<later;
        QVERIFY(now > later);
        QVERIFY(later > 0);
    }

    void stormBotsContestAnUnopposedOpeningRush() {
        for(int seed=1;seed<=36;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            const int lane=seed%3;
            QVERIFY(m.play(host,{{"op","deploy"},{"kind",1},{"lane",lane}}));
            QVERIFY(m.tick(20));
            const auto group=m.data()["units"].toArray();
            QVERIFY(std::any_of(group.begin(),group.end(),[&](const auto& entry) {
                const auto row=entry.toArray();
                return row[1].toInt()==1 && row[2].toInt()==lane;
            }));
        }
    }

    void stormControlAllowsTimeForCounterDeployment() {
        Match m(41);
        QVERIFY(m.start("storm"));
        for(int lane=0;lane<3;++lane)
            QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",lane}}));
        QVERIFY(m.tick(150));
        QVERIFY(m.game.active());
        QVERIFY(m.data()["points"].toArray()[0].toInt()>0);
        QVERIFY(m.play(guest,{{"op","deploy"},{"kind",2},{"lane",1}}));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void cloudRespondsToLastWavesWinnerWithoutRevealingOrders() {
        int losses = 0, counters = 0;
        for (int seed = 1; seed <= 60; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","cloud"},{"capacity",2},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            for (int wave = 0; wave < 2; ++wave) {
                const auto duels=m.data()["duels"].toArray();
                QVERIFY(m.data()["units"].toArray().isEmpty());
                for (int i=0; i<4; ++i)
                    QVERIFY(m.play(host,{{"op","place"},{"kind",seed%3},{"slot",i},{"lane",0}}));
                QVERIFY(!m.data().contains("duels"));
                if (wave==0) {
                    for(int i=0; i<200 && m.data()["fighting"].toBool(); ++i) QVERIFY(m.tick(1));
                    continue;
                }
                if (duels.isEmpty() || duels[0].toInt()<0 || duels[0].toInt()>=9) continue;
                ++losses;
                const int counter=(duels[0].toInt()/3+2)%3;
                // The first defender on that road faces the charge.
                for (const auto& unit : m.data()["units"].toArray()) {
                    const auto row=unit.toArray();
                    if (row[0].toInt()!=1 || row[1].toInt()!=0) continue;
                    counters+=row[2].toInt()==counter;
                    break;
                }
            }
        }
        QVERIFY(losses>=12);
        // A majority adapt, while some personalities still keep their own formation.
        QVERIFY2(counters*2>losses && counters<losses,qPrintable(QString("%1 / %2").arg(counters).arg(losses)));
    }

    void cloudShowsTheBreachedLaneDuringPlanningOnly() {
        Match m(43);
        QVERIFY(m.start("cloud"));
        for(int seat=0;seat<2;++seat) for(int i=0;i<4;++i)
            QVERIFY(m.play(seat?guest:host,{{"op","place"},{"kind",1},{"slot",i},{"lane",seat}}));
        QVERIFY(!m.data().contains("breach"));
        for(int i=0;i<200 && m.data()["fighting"].toBool();++i) QVERIFY(m.tick(1));
        QCOMPARE(m.data()["breach"].toInt(),2);
        QCOMPARE(m.view(guest)["data"].toObject()["breach"].toInt(),1);
    }

    void cloudReportsOnlyYourOwnSuccessfulFightersDuringPlanning() {
        Match m(43);
        QVERIFY(m.start("cloud"));
        for (int wave=1;wave<=2;++wave) {
            for(int seat=0;seat<2;++seat) for(int i=0;i<4;++i)
                QVERIFY(m.play(seat?guest:host,{{"op","place"},{"kind",seat+1},{"slot",i},{"lane",seat}}));
            QVERIFY(!m.data().contains("scorers"));
            for(int i=0;i<300 && m.data()["fighting"].toBool();++i) QVERIFY(m.tick(1));
            QCOMPARE(m.data()["wave"].toInt(),wave+1);
            QCOMPARE(m.data()["scorers"].toArray(),QJsonArray({1,1,1,1}));
            QCOMPARE(m.view(guest)["data"].toObject()["scorers"].toArray(),QJsonArray({5,5,5,5}));
            QVERIFY(ChannelGame::validView(m.view()));
        }
        for (const auto& invalid : {QJsonArray{6},QJsonArray{-1},QJsonArray{1,1,1,1,1}}) {
            auto view=m.view();
            auto data=m.data();
            data["scorers"]=invalid;
            view["data"]=data;
            QVERIFY(!ChannelGame::validView(view));
        }
    }

    void stormOnlyLimitsTheQueueOnEachSideOfEachBridge() {
        Match m(16);
        QVERIFY(m.start("storm"));
        for (int i=0;i<5;++i) {
            QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",i%3}}));
            QVERIFY(m.tick(7));
        }
        QVERIFY(m.tick(10));
        QVERIFY(m.data()["power"].toInt() >= 200);
        QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",2}}));
        for (int i=0;i<3;++i) {
            QVERIFY(m.tick(14));
            QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",2}}));
        }
        QVERIFY(m.tick(14));
        QVERIFY(!m.play(host,{{"op","deploy"},{"kind",0},{"lane",2}}));
        QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",1}}));
        QVERIFY(m.play(guest,{{"op","deploy"},{"kind",0},{"lane",2}}));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void stormForecastAndSupplyAreAuthoritative() {
        Match m(16);
        QVERIFY(m.start("storm"));
        const auto initial=m.data();
        const int forecast=initial["nextGold"].toInt();
        const int nextLinks=initial["nextLinks"].toInt();
        QVERIFY(nextLinks>=1 && nextLinks<=3);
        QCOMPARE(m.view(guest)["data"].toObject()["nextLinks"].toInt(),nextLinks);
        QVERIFY(forecast!=initial["wind"].toInt());
        QCOMPARE(initial["terrain"].toArray().size(),3);
        QVERIFY(!m.play(host,{{"op","supply"},{"kind",1}}));
        QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",0}}));
        QVERIFY(m.tick(18));
        QCOMPARE(m.data()["control"].toArray()[0].toInt(),0);
        QVERIFY(m.play(host,{{"op","supply"},{"kind",1}}));
        QVERIFY(!m.play(host,{{"op","supply"},{"kind",2}}));
        QVERIFY(m.play(host,{{"op","deploy"},{"kind",0},{"lane",1}}));
        QVERIFY(m.data()["spent"].toBool());
        QVERIFY(!m.view(guest)["data"].toObject().contains("spent"));
        QVERIFY(m.tick(57));
        QVERIFY(!m.data().contains("spent"));
        QCOMPARE(m.data()["wind"].toInt(),forecast);
        QCOMPARE(m.data()["links"].toInt(),nextLinks);
        QCOMPARE(m.data()["supply"].toInt(),0);
        QVERIFY(ChannelGame::validView(m.view()));
    }
    void islandSymmetricOpeningsHaveEqualTravelTimes() {
        for (int n : {2,3,4,5,6,7,8}) {
            Arcade game;
            game.game = "islands";
            QVERIFY(game.arrangeSeats(n, n));
            game.launch(n, 42);
            for (int seat = 0; seat < n; ++seat)
                QVERIFY(game.act(seat, {{"op","route"},{"from",2*seat},{"to",2*seat+1}}));
            for (int t = 0; t < 45; ++t) game.tick();
            const auto ships = game.view(0)["ships"].toArray();
            QVector<QList<int>> progress(n);
            for (const auto& value : ships) {
                const auto row = value.toArray();
                progress[row[2].toInt()].append(row[3].toInt());
            }
            QVERIFY(!progress[0].isEmpty());
            for (int seat = 1; seat < n; ++seat) QCOMPARE(progress[seat], progress[0]);
        }
    }

    void islandMirroredLighthouseCrossingsHaveNoSeatAdvantage() {
        Arcade game;
        game.game = "islands";
        QVERIFY(game.arrangeSeats(2, 2));
        // Find a pair of opposed lighthouses with open approaches.
        for (int seed = 1; seed <= 100; ++seed) {
            game.launch(2, seed);
            const auto view = game.view(0);
            const auto ports = view["ports"].toArray();
            if (ports[4].toArray()[6] == 3 && view["tide"] != 0 && view["nextTide"] != 0) break;
        }
        for (int seat : {0, 1}) {
            const int origin = seat * 2;
            QCOMPARE(game.view(0)["ports"].toArray()[4 + origin].toArray()[6].toInt(), 3);
            QVERIFY(game.act(seat, {{"op","route"},{"from",origin},{"to",4 + origin}}));
        }
        for (int i = 0; i < 300 && game.scores[0] == 1; ++i) game.tick();
        QCOMPARE(game.scores[1], 2);
        auto toggleCrossings = [&] {
            for (int seat : {0, 1})
                QVERIFY(game.act(seat, {{"op","route"},{"from",4 + 2 * seat},{"to",6 - 2 * seat}}));
        };
        toggleCrossings();
        bool launched = false;
        for (int i = 0; i < 200; ++i) {
            game.tick();
            QList<int> progress[2];
            for (const auto& vessel : game.view(0)["ships"].toArray()) {
                const auto row = vessel.toArray();
                if (row[0].toInt() >= 4) progress[row[2].toInt()].append(row[3].toInt());
            }
            QCOMPARE(progress[0], progress[1]);
            if (launched && progress[0].isEmpty()) return;
            if (!launched && !progress[0].isEmpty()) {
                launched = true;
                toggleCrossings(); // Follow the same salvo until both arrivals.
            }
        }
        QFAIL("The lighthouse exchange did not complete");
    }

    void islandFirstCaptureMatchesTheAnnouncedArrivalOrder() {
        for (int seed : {163,166,181,246}) {
            Arcade game;
            game.game = "islands";
            QVERIFY(game.arrangeSeats(4,4));
            game.launch(4,seed);
            // Rival captains attack the same neutral port. A later departure
            // can overtake an earlier ship, even within a single host tick.
            for (int seat : {0,1})
                QVERIFY(game.act(seat, {{"op","route"},{"from",2*seat},{"to",1}}));
            auto view = game.view(0);
            for (int t = 0; t < 240; ++t) {
                const auto previous = view["ports"].toArray()[1].toArray();
                const auto arrivals = view["ships"].toArray();
                game.tick();
                view = game.view(0);
                const auto port = view["ports"].toArray()[1].toArray();
                if (port[2].toInt() < 0) continue;
                const int defenders = previous[3].toInt() + previous[7].toInt();
                QVERIFY(arrivals.size() > defenders);
                QCOMPARE(port[2], arrivals[defenders].toArray()[2]);
                break;
            }
            QVERIFY(view["ports"].toArray()[1].toArray()[2].toInt() >= 0);
        }
    }

    void islandSubstituteRepurposesRedundantSupplyLines() {
        Arcade game;
        game.game = "islands";
        QVERIFY(game.arrangeSeats(4,4));
        game.launch(4,1);
        const auto port = [&](int i) { return game.view(0)["ports"].toArray()[i].toArray(); };
        const auto links = port(0)[5].toArray();
        QCOMPARE(links.size(), 4);
        for (int i = 0; i < 3; ++i)
            QVERIFY(game.act(0, {{"op","route"},{"from",0},{"to",links[i]}}));
        // Let the player take three ports, then disconnect with a full route list.
        for (int t = 0; t < 300; ++t) game.tick();
        for (int i = 0; i < 3; ++i) QCOMPARE(port(links[i].toInt())[2].toInt(), 0);
        QVERIFY(port(0)[5].toArray().contains(links[3]));
        game.substitutes.insert(0,QString{});
        for (int t = 0; t < 50; ++t) game.tick();
        QVERIFY(port(0)[4].toArray().contains(links[3]));
        QCOMPARE(port(0)[4].toArray().size(), 3);
    }

    void islandPairsHaveMatchingResourcesAndDistinctInnerPorts() {
        for (int n : {2,3,4}) for (int seed=1;seed<=32;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(host,"Host",0,500,{{"game","islands"},{"capacity",n},{"teams",n}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(host,"launch"));
            const auto ports=m.data()["ports"].toArray();
            QSet<int> kinds;
            for (int i=0;i<n;++i) {
                const auto a=ports[2*n+i].toArray(), b=ports[3*n+i].toArray();
                QCOMPARE(a[6],b[6]);
                QCOMPARE(a[3],b[3]);
                QCOMPARE(ports[2*i+1].toArray()[3],ports[1].toArray()[3]);
                kinds.insert(a[6].toInt());
            }
            QCOMPARE(kinds.size(),n);
        }
    }

    void islandTypesAndTidesAreSeededAndRoutesSurvive() {
        Match a(81), b(81);
        QVERIFY(a.start("islands"));
        QVERIFY(b.start("islands"));
        const auto ports=a.data()["ports"].toArray();
        QCOMPARE(ports,b.data()["ports"].toArray());
        const int to=ports[0].toArray()[5].toArray()[0].toInt();
        QVERIFY(a.play(host,{{"op","route"},{"from",0},{"to",to}}));
        const int tide=a.data()["tide"].toInt();
        const int forecast=a.data()["nextTide"].toInt(-1);
        QVERIFY(forecast>=0 && forecast!=tide);
        QCOMPARE(b.data()["nextTide"],forecast);
        QVERIFY(a.tick(150));
        QCOMPARE(a.data()["tide"],forecast);
        QVERIFY(a.data()["nextTide"]!=forecast);
        QVERIFY(a.data()["tide"].toInt()!=tide);
        QVERIFY(a.data()["ports"].toArray()[0].toArray()[4].toArray().contains(to));
        QVERIFY(ChannelGame::validView(a.view()));
    }
};
QTEST_GUILESS_MAIN(StrategyTests)
#include "strategy_tests.moc"
