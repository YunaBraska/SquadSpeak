#include "../src/channel_game.hpp"
#include "../src/party_lexicons.hpp"
#include "../src/party_deck.hpp"
#include <QElapsedTimer>
#include <QLocale>
#include <QLineF>
#include <QJsonArray>
#include <QJsonDocument>
#include <QTest>
#include <numbers>

namespace {
const QString owner(64, 'a');
const QString guest(64, 'b');
const QString observer(64, 'c');

struct Match final {
    ChannelGame game;
    QString id;
    qint64 now = 1000;
    explicit Match(quint32 seed) : game(seed) {}
    bool launchPair(const QString& mode) {
        if (!game.start(owner,"Host",0,100,{{"game",mode},{"capacity",2},{"teams",2}})) return false;
        id=view()["id"].toString();
        return act(1,"join").accepted && act(0,"launch").accepted;
    }
    bool assembleBlackoutSquad(int seats) {
        if (!game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}})) return false;
        id=view()["id"].toString();
        return act(1,"join").accepted;
    }
    bool prepare(int core0 = 35, int trap0 = 36, int core1 = 0, int trap1 = 1) {
        if (!game.start(owner, "Owner", now++, 123456)) return false;
        id = game.view(owner).value("id").toString();
        return act(1, "join").accepted && act(0, "setup", {{"core", core0}, {"trap", trap0}}).accepted
            && act(1, "setup", {{"core", core1}, {"trap", trap1}}).accepted;
    }
    QJsonObject view(const QString& viewer = owner) const { return game.view(viewer); }
    ChannelGame::Result act(int player, const QString& action, const QJsonObject& selection = {}, int round = -1) {
        return game.act(id, round < 0 ? view().value("round").toInt() : round,
            player == 0 ? owner : guest, player == 0 ? "Owner" : "Guest", action, selection, now++);
    }
    bool move(int player, int from, int to) { return act(player, "move", {{"from", from}, {"to", to}}).accepted; }
    QJsonArray board() const {
        auto result = view(owner).value("board").toArray();
        const auto other = view(guest).value("board").toArray();
        for (int i = 0; i < 42; ++i) if (other[i].toObject().value("owner") == guest) result[i] = other[i];
        return result;
    }
};

// Enter the wing along the actual HUD bearing. Return fire when marked
// instead of asking the bots to win while both human controls stay idle.
bool leadBlackout(Match& m,const QJsonObject& data) {
    const auto p=data["pilots"].toArray()[0].toArray();
    if (!p[3].toInt()) return true;
    if (data.contains("alarm") && p[5].toInt() && !p[6].toInt()) {
        const auto st=data["stations"].toArray().at(data["alarm"].toInt()).toArray();
        const auto angle=std::atan2(st[1].toDouble()-p[1].toDouble(),st[0].toDouble()-p[0].toDouble());
        return m.act(0,"play",{{"op","pulse"},{"angle",angle}}).accepted;
    }
    return m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted;
}

// Enter quietly, even if a faster teammate already picked up another core.
// Follow the same bearing as a player. A downed scout waits for the team.
bool breachBlackout(Match& m,const QJsonObject& data) {
    if (!data.contains("keySite")) return leadBlackout(m,data);
    if (!data["pilots"].toArray().at(0).toArray().at(3).toInt()) return true;
    return m.act(0,"play",{{"op","walk"},{"x",0},{"y",.49},{"angle",data["heading"].toDouble()/100}}).accepted;
}

bool walkBlackoutTo(Match& match, QPointF target) {
    const auto rows=match.view()["data"].toObject()["map"].toArray();
    const int n=rows.size(), end=int(target.y())*n+int(target.x());
    QVector<int> route(n*n,-1), queue{end};
    route[end]=end;
    for (int i=0;i<queue.size();++i) for (int next : {queue[i]-1,queue[i]+1,queue[i]-n,queue[i]+n}) {
        if (route[next]>=0 || rows[next/n].toString().at(next%n)!='.') continue;
        route[next]=queue[i]; queue.append(next);
    }
    for (int tick=0;tick<1200 && match.game.active();++tick) {
        const auto data=match.view()["data"].toObject();
        const auto pilot=data["pilots"].toArray()[0].toArray();
        if (!pilot[3].toInt()) return false;
        const QPointF point(pilot[0].toDouble(),pilot[1].toDouble());
        if (std::hypot(point.x()-target.x(),point.y()-target.y())<.7) return true;
        const int next=route[int(point.y())*n+int(point.x())];
        if (next<0) return false;
        const QPointF step=next==end ? target : QPointF(next%n+.5,next/n+.5);
        const double angle=std::atan2(step.y()-point.y(),step.x()-point.x());
        if (!match.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",angle}}).accepted ||
            !match.game.advanceComputer(match.now++).accepted) return false;
    }
    return false;
}

int firstEnglishSketch(const Arcade& game) {
    const auto subject=game.view(0)["choices"].toArray().first().toString();
    for(const auto& entry:PartyDeck::languages) if(QLatin1StringView(entry.code)=="en")
        return QString::fromUtf8(entry.drawings).toUpper().split('|').indexOf(subject);
    return -1;
}

bool drawSketch(Arcade& game, int shape, bool miniature=false) {
    QJsonArray batch;
    const auto& original=PartyDeck::sketches[shape];
    for(int i=0;i<original.size();++i) {
        int point=original[i];
        if(miniature) {
            const int v=std::abs(point)-1;
            const int small=(v/500/2+5)*500+(v%500)/2+1;
            point=point<0 ? -small : small;
        }
        batch.append(point);
        if(batch.size()==Arcade::Party::strokeBatch || i+1==original.size()) {
            if(!game.act(0,{{"op","ink"},{"points",batch}}))return false;
            batch={};
        }
    }
    return true;
}

// Find a real choice without depending on the order of the translated deck.
bool selectPrompt(Arcade& game, const QString& word) {
    for (int seed=1;seed<=1500;++seed) {
        game.launch(2,seed);
        const auto choices=game.view(1)["choices"].toArray();
        for (int i=0;i<choices.size();++i)
            if (choices.at(i)==word) return game.act(1,{{"op","select"},{"index",i}});
    }
    return false;
}
}

class ChannelGameTests final : public QObject {
    Q_OBJECT
    static void arcadeRosterCases() {
        QTest::addColumn<QString>("mode");
        QTest::addColumn<QString>("variant");
        QTest::addColumn<int>("seats");
        QTest::addColumn<int>("teams");
        for (const auto& game : Arcade::titles()) {
            const auto& id=game.id;
            QTest::newRow(qPrintable(id+"-pair")) << id << QString("classic") << 2 << Arcade::teamCount(id,2);
            for (const auto& variant : Arcade::modes(id)) {
                int seats=16, teams=0;
                for (;seats>=2;--seats) {
                    teams=variant=="baton" ? Arcade::groups(seats) : Arcade::teamCount(id,seats,4);
                    if (Arcade::supported(id,seats,teams,variant)) break;
                }
                QVERIFY2(seats>=2,qPrintable(id));
                QTest::newRow(qPrintable(id+"-"+variant+"-full")) << id << variant << seats << teams;
            }
        }
    }

    static void markReachable(QByteArray& floor, int n, int start) {
        QVERIFY(start>=0 && start<floor.size());
        QCOMPARE(floor.at(start),'.');
        QVector<int> pending{start};
        floor[start]='x';
        while (!pending.empty()) {
            const int next=pending.takeLast();
            for (const int cell : {next-1,next+1,next-n,next+n}) {
                QVERIFY(cell>=0 && cell<floor.size());
                if (floor[cell]!='.') continue;
                floor[cell]='x';
                pending.append(cell);
            }
        }
    }

private slots:
    void trailPickupsStartClearOfEachOtherAndThePlayers() {
        for(int seats=2;seats<=16;++seats) {
            for(quint32 seed=1;seed<=64;++seed) {
                Arcade game;
                game.game="trail"; game.duration=90;
                QVERIFY(game.arrangeSeats(seats,seats));
                game.launch(1,seed);
                const auto data=game.view(0);
                const int width=data["w"].toInt();
                const auto heads=data["snakes"].toArray(), fruit=data["fruit"].toArray();
                QCOMPARE(heads.size(),seats);
                QVERIFY(fruit.size()>=12);
                QVector<QPoint> items;
                for(const auto& row:fruit) {
                    const auto f=row.toArray();
                    const QPoint spot(f[0].toInt(),f[1].toInt());
                    for(const auto& other:items)
                        QVERIFY2(QPoint::dotProduct(spot-other,spot-other)>=55*55,"Pickup symbols overlap");
                    for(const auto& snake:heads) {
                        const int pos=snake.toArray()[0].toInt();
                        const QPoint delta=spot-QPoint(pos%width,pos/width);
                        QVERIFY2(QPoint::dotProduct(delta,delta)>=54*54,"Pickup hidden by a starting avatar");
                    }
                    items.append(spot);
                }
            }
        }
    }

    void trailIdentifiesTheActualCollisionSource() {
        Arcade game;
        game.game="trail"; game.mode="classic"; game.duration=90;
        QVERIFY(game.arrangeSeats(8,8));
        game.launch(1,73u);
        for (int tick=0; tick<800; ++tick) {
            QVERIFY(game.tick());
            const auto stats=game.view(0)["stats"].toArray();
            for (const auto& value:stats) {
                const auto row=value.toArray();
                if (row.at(2).toInt()==0) continue;
                QVERIFY(row.size()>6);
                QVERIFY(row.at(6).toInt()>=1 && row.at(6).toInt()<=8);
                return;
            }
        }
        QFAIL("Expected a collision on the fixed route");
    }

    void elementsBotsProtectTheSameRankInEveryCamp_data() {
        QTest::addColumn<int>("seats");
        for(int size:{2,4,8}) QTest::newRow(qPrintable(QString::number(size)))<<size;
    }

    void elementsBotsProtectTheSameRankInEveryCamp() {
        QFETCH(int,seats);
        Match m(1);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","elements"},{"capacity",seats},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        for(const auto& id:{owner,guest}) {
            QVERIFY(m.game.end("disconnected",id));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(m.game.resume(id));
        }
        while(m.view()["phase"]=="preparing") QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto state=m.view(observer);
        QCOMPARE(state["phase"].toString(),QString("playing"));
        const int width=state["width"].toInt();
        const auto board=state["board"].toArray();
        for(const auto& player:state["players"].toArray()) {
            const auto view=m.view(player.toObject()["id"].toString());
            const int core=view["core"].toInt(-1);
            QVERIFY(core>=0 && core<board.size());
            QVERIFY(core<width || core>=board.size()-width ||
                    (width>7 && (core%width==0 || core%width==width-1)));
            QCOMPARE(board.at(core).toObject()["kind"].toString(),QString("hidden"));
            QVERIFY(core!=view["trap"].toInt());
        }
    }

    void elementsBotsReachTheOpposingCamp_data() {
        QTest::addColumn<int>("seats");
        QTest::addColumn<int>("seed");
        QTest::newRow("advance-past-the-core") << 2 << 106;
        QTest::newRow("gap-between-camps") << 8 << 1;
        QTest::newRow("revealed-trap-on-the-route") << 8 << 104;
        QTest::newRow("chasing-a-revealed-fighter") << 8 << 9;
    }

    void elementsBotsReachTheOpposingCamp() {
        QFETCH(int,seats);
        QFETCH(int,seed);
        Match m(seed);
        QVERIFY(m.game.start(owner,"Owner",0,500,{{"game","elements"},{"capacity",seats},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        // Keep both human seats connected between turns so their teams stay in play.
        // The budget catches repeated retreats. Matches have no turn limit.
        for(int step=0;step<200*seats && m.game.active();++step) {
            QString substitute;
            if(!m.game.computerPending()) {
                for(const auto& id:{owner,guest}) {
                    QVERIFY(m.game.end("disconnected",id));
                    if(m.game.computerPending()) { substitute=id; break; }
                    QVERIFY(m.game.resume(id));
                }
            }
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            if(!substitute.isEmpty() && m.game.active()) QVERIFY(m.game.resume(substitute));
        }
        QCOMPARE(m.view()["phase"].toString(),QString("finished"));
        QVERIFY(!m.view()["winner"].toString().isEmpty());
    }

    void elementsSubstituteDefendsTheCoreBeforeTakingABait() {
        Match m(1);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","elements"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.act(0,"setup",{{"core",35},{"trap",36}}).accepted);
        QVERIFY(m.act(1,"setup",{{"core",2},{"trap",0}}).accepted);
        if(m.view()["turn"]==guest) QVERIFY(m.move(1,7,14));
        QVERIFY(m.move(0,30,23));
        QVERIFY(m.move(1,9,16));
        QVERIFY(m.move(0,34,27));
        QVERIFY(m.move(1,16,15));
        QVERIFY(m.move(0,23,16));
        QVERIFY(m.move(1,13,20));
        QVERIFY(m.move(0,16,9));
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        // Both targets are hidden. Only the fighter at 9 threatens core 2.
        QCOMPARE(m.view()["duel"].toObject()["to"].toInt(-1),9);
    }

    void relicOddGroupsOnlyNeedOneComputerToCompleteTheLastPair() {
        for(int n : {3,5,7}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","relic"},{"teams",(n+1)/2},{"capacity",n+1}}));
            m.id=m.view()["id"].toString();
            for(int i=1;i<n;++i)
                QVERIFY(m.game.act(m.id,1,QString(64,QChar('0'+i)),"Guest","join",{},m.now++).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view();
            QVERIFY(ChannelGame::validView(view));
            const auto players=view["players"].toArray();
            QCOMPARE(players.size(),n+1);
            QCOMPARE(std::count_if(players.begin(),players.end(),[](const QJsonValue& p) {
                return p.toObject()["computer"].toBool();
            }),1);
        }
    }

    void relicSecondRaceLeavesRoomToIntercept() {
        int restarts = 0;
        for(int seed=1;seed<=32;++seed) {
            Arcade a;
            a.game="relic";
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(2,seed);
            for(int i=0;i<2;++i) a.substitutes.insert(i,QString{});
            while(!a.finished && !a.scores[0] && !a.scores[1] && a.clock<120) a.tick();
            if (a.finished || a.scores[0]+a.scores[1]!=1) continue;
            ++restarts;
            const auto data=a.view(0);
            const auto pieces=data["units"].toArray();
            QCOMPARE(pieces.size(),12);
            const auto closest=[&](int pos) {
                int best=3;
                for(auto row:pieces) {
                    const int p=row.toArray()[0].toInt();
                    const int dx=std::abs(pos%7-p%7), dy=std::abs(pos/7-p/7);
                    if(!dx || !dy) best=std::min(best,dx+dy);
                }
                return best;
            };
            const int stone=data["stone"].toInt(-1);
            QVERIFY(stone>=14 && stone<28);
            for(int j=14;j<28;++j)
                QVERIFY2(closest(stone)>=closest(j),"A safer central lane exists outside the waiting fighters' reach");
        }
        QVERIFY2(restarts>0,"No live second race after a first capture");
    }

    void relicSubstituteCutsOffAnUncatchableCarrier() {
        Match m(6);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","relic"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        auto move=[&](int side,int piece,int dst){
            return m.act(side,"play",{{"op","move"},{"unit",piece},{"to",dst}},
                         m.view(side?guest:owner)["round"].toInt()).accepted;
        };
        // Pick up in the neutral lane, then head down the left edge.
        QCOMPARE(m.view()["data"].toObject()["stone"].toInt(-1),17);
        QVERIFY(move(0,0,14));
        QVERIFY(move(1,9,8));
        for (int dst : {15,16,17,16}) {
            QVERIFY(move(0,0,dst));
            QVERIFY(move(1,6,dst%2 ? 12 : 13));
        }
        QVERIFY(move(0,0,15));
        QVERIFY(move(1,8,23));
        QVERIFY(move(0,0,14));
        QCOMPARE(m.view()["data"].toObject()["carrier"].toInt(-1),0);
        QVERIFY(m.game.end("disconnected",guest));
        QCOMPARE(m.game.interval(), 1000);
        m.now += m.game.interval();
        QVERIFY(m.game.advanceComputer(m.now).changed);
        QCOMPARE(m.view()["data"].toObject()["to"].toInt(),21);
    }

    void neonEscortKeepsScoutsAheadAndBehindTheConvoy() {
        Arcade game;
        game.game = "neon";
        game.mode = "escort";
        game.duration = 120;
        QVERIFY(game.arrangeSeats(16, 4));
        // A human watches their three bots advance down the open lane.
        QVector<bool> bots(game.capacity, false);
        for (int i : {4, 8, 12}) bots[i] = true;
        game.launch(bots, 3);
        int together = 0;
        for (int tick = 0; tick < 200; ++tick) {
            game.tick();
            const auto view = game.view(0);
            const auto marker = view["objective"].toArray();
            const auto pilots = view["pilots"].toArray();
            bool behind = false, ahead = false;
            for (int i : {4, 8, 12}) {
                const auto pilot = pilots.at(i).toArray();
                if (std::abs(pilot[1].toDouble() - marker[1].toDouble()) > .8) continue;
                const double dx = pilot[0].toDouble() - marker[0].toDouble();
                behind |= dx < -2.8 && dx > -6;
                ahead |= dx > 2.8 && dx < 6;
            }
            if (behind && ahead && marker[2].toInt() == 4) {
                if (++together == 10) return;
            } else together = 0;
        }
        QFAIL("No escort with both approaches covered for a second");
    }

    void neonLowEnergySubstitutesCollectNearbyCells() {
        int opportunities=0, collected=0;
        for (quint32 seed=1;seed<=32;++seed) {
            Arcade game;
            game.game="neon"; game.mode="control"; game.duration=120;
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(2,seed);
            // A disconnected pilot leaves one charge after seven shots.
            for (int shot=0;shot<7;++shot) {
                QVERIFY(game.act(0,{{"op","pulse"},{"angle",0}}));
                for (int tick=0;tick<5;++tick) game.tick();
            }
            // Step across the approach instead of leaving the cell directly
            // between the spawn and the objective.
            for (int tick=0;tick<10;++tick) {
                QVERIFY(game.act(0,{{"op","walk"},{"angle",0},{"x",1},{"y",0}}));
                game.tick();
            }
            const auto before=game.view(0);
            const auto pilot=before["pilots"].toArray().at(0).toArray();
            QCOMPARE(pilot[5].toInt(),1);
            bool nearby=false;
            for (const auto& value:before["gems"].toArray()) {
                const auto cell=value.toArray();
                if (cell[2].toInt()==0 && std::hypot(cell[0].toDouble()-pilot[0].toDouble(),
                                                      cell[1].toDouble()-pilot[1].toDouble())<4)
                    nearby=true;
            }
            if (!nearby) continue;
            ++opportunities;
            game.substitutes.insert(0,"disconnected");
            for (int tick=0;tick<35 && !game.finished;++tick) game.tick();
            const auto after=game.view(0)["pilots"].toArray().at(0).toArray();
            collected+=after[12].toInt()>pilot[12].toInt();
        }
        qInfo()<<"Low-energy substitutes collected a nearby cell"<<collected<<"of"<<opportunities;
        QVERIFY(opportunities>=20);
        // Some cells are behind cover and should not cause a detour.
        QVERIFY(collected>=opportunities/2);
    }

    void neonTeamViewsShareOnlyFreshFriendlyData() {
        Arcade game;
        game.game="neon"; game.mode="control"; game.duration=120;
        QVERIFY(game.arrangeSeats(4,2));
        game.launch(4,17);
        const auto scout=[&](int viewer) { return game.view(viewer)["pilots"].toArray()[0].toArray(); };
        const auto initial=scout(2);
        QVERIFY(initial[0].toDouble()>0);
        QCOMPARE(scout(1)[0].toDouble(),-1.);
        QVERIFY(game.act(0,{{"op","walk"},{"x",0},{"y",1},{"angle",.71}}));
        QCOMPARE(scout(2)[2].toDouble(),.71);
        QCOMPARE(scout(1)[2].toDouble(),0.);
        QVERIFY(game.act(0,{{"op","pulse"},{"angle",.71}}));
        QCOMPARE(scout(2)[5].toInt(),7);
        QCOMPARE(scout(3)[5].toInt(),0);
        game.tick();
        QCOMPARE(scout(2)[6].toInt(),4);
    }

    void neonObjectiveGuardReturnsFireWithoutLeavingThePoint() {
        for (const auto& mode : {"control","escort"}) {
            Arcade game;
            game.game="neon"; game.mode=mode; game.duration=120;
            QVERIFY(game.arrangeSeats(2,2));
            game.launch(1,1);
            // Step two cells out of cover, face down the open lane, then fire
            // from beyond the chase radius as the guard reaches the point.
            for (int tick=0;tick<10;++tick) {
                QVERIFY(game.act(0,{{"op","walk"},{"x",0},{"y",1},{"angle",std::numbers::pi/2}}));
                game.tick();
            }
            QVERIFY(game.act(0,{{"op","walk"},{"x",0},{"y",0},{"angle",0}}));
            for (int tick=10;tick<42;++tick) game.tick();
            const auto group=game.view(0)["pilots"].toArray();
            const auto me=group[0].toArray(), guard=group[1].toArray();
            const double dx=guard[0].toDouble()-me[0].toDouble(), dy=guard[1].toDouble()-me[1].toDouble();
            QVERIFY(dx>9);
            QVERIFY(game.act(0,{{"op","pulse"},{"angle",std::atan2(dy,dx)}}));
            QCOMPARE(game.view(0)["pilots"].toArray()[0].toArray()[10].toInt(),1);
            for (int tick=0;tick<24;++tick) game.tick();
            const auto after=game.view(0);
            QCOMPARE(after["objective"].toArray()[2].toInt(),1);
            QVERIFY2(after["pilots"].toArray()[1].toArray()[11].toInt()>0,mode);
        }
    }

    void neonControlSquadCoversMoreThanTheCentre() {
        int spread=0,stacked=0;
        for(int seed=1;seed<=64;++seed) {
            Arcade a;
            a.game="neon"; a.mode="control"; a.duration=120;
            QVERIFY(a.arrangeSeats(8,2));
            a.launch(1,seed);
            for(int t=0;t<170;++t) {
                a.tick();
                if(t<65) continue;
                const auto d=a.view(0);
                const auto objective=d["objective"].toArray(), group=d["pilots"].toArray();
                int centre=0,wing=0;
                for(int seat:{2,4,6}) {
                    const auto u=group.at(seat).toArray();
                    if(!u[4].toInt()) continue;
                    const double distance=std::hypot(u[0].toDouble()-objective[0].toDouble(),u[1].toDouble()-objective[1].toDouble());
                    centre+=distance<.8;
                    wing+=distance>1.3 && distance<2.8;
                }
                spread+=centre && wing;
                stacked+=centre>1;
            }
        }
        qInfo()<<"Squad holds centre and wing"<<spread<<"stacked"<<stacked;
        QVERIFY(spread>2*stacked);
    }

    void trailBonusStartsWithAPickupAndStaysPut() {
        for(int seats:{2,8}) {
            for(quint32 seed=1;seed<=64;++seed) {
                Arcade game;
                game.game="trail"; game.duration=90;
                QVERIFY(game.arrangeSeats(seats,seats));
                game.launch(1,seed);
                for(int tick=1;tick<200;++tick) game.tick();
                QVERIFY(game.view(0)["gold"].toArray().isEmpty());
                game.tick();
                const auto data=game.view(0);
                const auto zone=data["gold"].toArray(),items=data["fruit"].toArray();
                QCOMPARE(zone.size(),2);
                bool covered=false;
                for(const auto& item:items) {
                    const auto p=item.toArray();
                    const auto dx=std::abs(p[0].toInt()-zone[0].toInt());
                    const auto dy=std::abs(p[1].toInt()-zone[1].toInt());
                    const int x=std::min(dx,data["w"].toInt()-dx), y=std::min(dy,data["h"].toInt()-dy);
                    covered |= x*x+y*y<95*95;
                }
                QVERIFY2(covered,"A newly visible double-points area needs a target");
                for(int tick=201;tick<300;++tick) game.tick();
                QCOMPARE(game.view(0)["gold"].toArray(),zone);
                game.tick();
                QVERIFY(game.view(0)["gold"].toArray().isEmpty());
            }
        }
    }

    void trailBotsCollectDuringTheDoublePointsWindow() {
        // Separating overlapping fruit changes which seeds offer five points.
        // On the original 64 boards the bot collected ten or more in five games.
        int highValueGames=0;
        for(quint32 seed=1;seed<=64;++seed) {
            Arcade a;
            a.game="trail"; a.duration=90;
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(1,seed);
            int largest=0;
            for(int tick=1;tick<=230;++tick) {
                const int previous=a.scores[1];
                a.tick();
                if(tick>=200) largest=std::max(largest,a.scores[1]-previous);
            }
            if(largest>=10) ++highValueGames;
        }
        QVERIFY(highValueGames>=5);
    }

    void trailBotsKeepAnEscapeRouteWhenChasingPickups() {
        int collisions=0, points=0;
        for (const quint32 seed : {73u, 119u, 241u, 503u}) {
            Arcade game;
            game.game="trail"; game.mode="classic"; game.duration=90;
            QVERIFY(game.arrangeSeats(8,8));
            game.launch(1,seed);
            for (int tick=0;tick<250;++tick) QVERIFY(game.tick());
            const auto stats=game.view(0)["stats"].toArray();
            QCOMPARE(stats.size(),8);
            for (int i=1;i<stats.size();++i) collisions+=stats[i].toArray()[2].toInt();
            for (int i=1;i<game.scores.size();++i) points+=game.scores[i];
        }
        qInfo("Trail bot sample: %d collisions, %d points",collisions,points);
        QVERIFY(collisions<=65);
        QVERIFY(points>=1800);
    }

    void islandGrowthSurvivesShipsLeaving() {
        Arcade a;
        a.game="islands";
        QVERIFY(a.arrangeSeats(2,2));
        a.launch(2,73);
        const auto initial=a.view(0)["ports"].toArray()[0].toArray();
        QCOMPARE(initial.size(),9);
        const int level=initial[8].toInt();
        QVERIFY(level>0);
        const int destination=initial[5].toArray().first().toInt();
        QVERIFY(a.act(0,{{"op","route"},{"from",0},{"to",destination}}));
        bool departed=false;
        for(int i=0;i<300 && !a.finished;++i) {
            a.tick();
            const auto port=a.view(0)["ports"].toArray()[0].toArray();
            if(port[2].toInt()!=0) break;
            if(port[3].toInt()<initial[3].toInt()) {
                departed=true;
                QVERIFY(port[8].toInt()>=level);
            }
        }
        QVERIFY(departed);
    }

    void convoyBotOffersItsSonarBeforeAlliesFireWithoutRevealingItToOpponents() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.act(0,"play",{{"op","module"},{"slot",0},{"kind",2}}).accepted);
        for(int p:{0,1}) QVERIFY(m.act(p,"play",{{"op","ready"}},m.view(p?guest:owner)["round"].toInt()).accepted);
        const auto orders=m.view()["data"].toObject()["orders"].toArray();
        QCOMPARE(orders.size(),1);
        const auto ping=orders.first().toArray();
        QCOMPARE(ping[0].toInt(),2);
        QCOMPARE(ping[1].toInt(),1);
        QVERIFY(m.view(guest)["data"].toObject()["orders"].toArray().isEmpty());
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(m.act(0,"play",{{"op","order"},{"wave",1},{"kind",0},{"target",ping[2]},{"cell",ping[3]}}).accepted);
        QVERIFY(m.view(guest)["data"].toObject()["orders"].toArray().isEmpty());
        QVERIFY(m.game.end("disconnected",guest));
        for(int j=0;j<3 && !m.view()["data"].toObject()["resolving"].toBool();++j)
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto echoes=m.view()["data"].toObject()["echoes"].toArray();
        QCOMPARE(echoes.size(),1);
        QCOMPARE(echoes.first().toArray()[0].toInt(),2);
    }

    void convoyModulesCanBeConcentratedOnOneAbility() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        const auto play=[&](QJsonObject input) {
            return m.act(0,"play",input,m.view()["round"].toInt()).accepted;
        };
        for(int slot=0;slot<3;++slot)
            QVERIFY(play({{"op","module"},{"slot",slot},{"kind",3}}));
        const auto charges=m.view()["data"].toObject()["charges"].toArray();
        QCOMPARE(charges[1].toInt(),0);
        QCOMPARE(charges[2].toInt(),0);
        QCOMPARE(charges[3].toInt(),7); // Three sections plus two pairs.
        const auto ships=m.view()["data"].toObject()["fleets"].toArray()[0].toArray();
        QCOMPARE(ships[0].toArray()[4].toInt(),3);
        QCOMPARE(ships[1].toArray()[4].toInt(),2);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(!play({{"op","module"},{"slot",3},{"kind",3}}));
        QVERIFY(!play({{"op","module"},{"slot",0},{"kind",0}}));
    }

    void lobbyDepartureInvalidatesPendingSeatSwap() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"teams",2},{"capacity",4}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.game.act(m.id,m.view()["round"].toInt(),observer,"Third","join",{},m.now++).accepted);
        const int round=m.view()["round"].toInt();
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(!m.act(0,"team",{{"slot",0},{"with",1}},round).accepted);
        QCOMPARE(m.view()["players"].toArray().first().toObject()["id"].toString(),owner);
    }

    void friendsCanJoinTheSameSideAgainstBots() {
        for (const QString game : {"cloud","storm","frontier","forest","elements","convoy","relic","neon"}) {
            Match m(73);
            QVERIFY2(m.game.start(owner,"Host",0,500,{{"game",game},{"teams",2},{"capacity",4}}),qPrintable(game));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            const QJsonObject move{{"slot",1},{"with",2}};
            QVERIFY(!m.act(1,"team",move).accepted);
            QVERIFY(!m.act(0,"team",{{"slot",1},{"with",4}}).accepted);
            QVERIFY(m.act(0,"team",move).accepted);
            QCOMPARE(m.view(guest)["players"].toArray()[1].toObject()["team"].toInt(-1),0);
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view(guest);
            QVERIFY2(ChannelGame::validView(view),qPrintable(game));
            QCOMPARE(m.game.teamOf(guest),0);
            QVERIFY(m.game.teamVoice());
            const auto players=view["players"].toArray();
            for(int i=0;i<4;i++) {
                const auto p=players[i].toObject();
                QCOMPARE(p["computer"].toBool(),p["team"].toInt()==1);
            }
            if(game!="elements") QVERIFY2(!view["data"].toObject().isEmpty(),qPrintable(game));
            QVERIFY(m.game.end("disconnected",guest));
            QVERIFY(m.game.teamVoice());
            QVERIFY(m.game.resume(guest));
            QCOMPARE(m.game.teamOf(guest),0);
        }
    }

    void lobbySeatSwapKeepsCreatorAuthorityAndReconnectsToNewTeam() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","cloud"},{"teams",2},{"capacity",4}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.game.act(m.id,m.view()["round"].toInt(),observer,"Third","join",{},m.now++).accepted);
        const QJsonObject swap{{"slot",0},{"with",1}};
        QVERIFY(!m.act(1,"team",swap).accepted);
        QVERIFY(!m.act(0,"team",{{"slot",0},{"with",4}}).accepted);
        QVERIFY(!m.act(0,"team",{{"slot",0},{"with",0}}).accepted);
        QVERIFY(m.act(0,"team",swap).accepted);
        auto lobby=m.view();
        QCOMPARE(lobby["owner"].toString(),owner);
        QCOMPARE(lobby["players"].toArray()[0].toObject()["id"].toString(),guest);
        QCOMPARE(lobby["players"].toArray()[1].toObject()["id"].toString(),owner);
        QVERIFY(ChannelGame::validView(lobby));
        QVERIFY(!m.act(0,"team",swap,1).accepted);
        QVERIFY(!m.act(0,"launch",{},1).accepted);
        QVERIFY(!m.act(1,"launch").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(!m.act(0,"team",swap).accepted);
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.game.resume(guest));
        auto resumed=m.view(guest);
        QVERIFY(ChannelGame::validView(resumed));
        QCOMPARE(resumed["players"].toArray()[0].toObject()["id"].toString(),guest);
        QCOMPARE(resumed["players"].toArray()[0].toObject()["team"].toInt(),0);
    }

    void convoyKeepsOrdersAndSonarInsideTheTeam() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.game.act(m.id,1,observer,"Ally","join",{},m.now++).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&](const QString& id){return m.view(id)["data"].toObject();};
        const auto play=[&](const QString& id,QJsonObject cmd){
            return m.game.act(m.id,m.view(id)["round"].toInt(),id,"Player","play",cmd,m.now++).accepted;
        };
        QVERIFY(ChannelGame::validView(m.view()));
        QCOMPARE(data(observer)["fleets"].toArray()[0].toArray().size(),3);
        QVERIFY(data(guest)["fleets"].toArray()[0].toArray().isEmpty());
        QVERIFY(!play(owner,{{"op","place"},{"slot",0},{"cell",8},{"vertical",false}}));
        QVERIFY(!play(owner,{{"op","place"},{"slot",2},{"cell",81},{"vertical",true}}));
        for (auto id : {owner,guest,observer}) QVERIFY(play(id,{{"op","ready"}}));
        QCOMPARE(data(owner)["wave"].toInt(),1);
        auto order=[](int kind,int target,int cell){return QJsonObject{{"op","order"},{"wave",1},{"kind",kind},{"target",target},{"cell",cell}};};
        const auto target=data(guest)["fleets"].toArray()[1].toArray()[0].toArray()[1].toInt();
        const auto home=data(owner)["fleets"].toArray()[0].toArray()[0].toArray()[1].toInt();
        QVERIFY(!play(owner,order(0,2,home)));
        QVERIFY(!play(owner,order(0,1,-1)));
        QVERIFY(play(owner,order(1,1,target)));
        QVERIFY(!play(owner,order(0,1,target)));
        QCOMPARE(data(observer)["orders"].toArray().size(),1);
        QVERIFY(data(guest)["orders"].toArray().isEmpty());
        QVERIFY(play(observer,order(0,1,target)));
        QVERIFY(play(guest,order(0,0,home)));
        QVERIFY(!data(observer)["echoes"].toArray().isEmpty());
        for (auto ping:data(guest)["echoes"].toArray()) QCOMPARE(ping.toArray()[0].toInt(),3);
        QVERIFY(ChannelGame::validView(m.view(observer)));
        QVERIFY(m.game.end("disconnected",observer));
        QVERIFY(m.game.resume(observer));
        QCOMPARE(data(observer)["echoes"],data(owner)["echoes"]);
        for (int i=0;i<20 && data(owner)["wave"]==1;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data(owner)["wave"].toInt(),2);
        QVERIFY(!play(owner,order(0,1,target)));
    }

    void convoyCrossfireUsesOneTeamContactAndConcealsTheOrigin() {
        Match m(213);
        const QString far(64,'d');
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        const auto data=[&](const QString& id){return m.view(id)["data"].toObject();};
        const auto play=[&](const QString& id,QJsonObject cmd){
            return m.game.act(m.id,m.view(id)["round"].toInt(),id,"Player","play",cmd,m.now++).accepted;
        };
        for (auto id:{guest,observer,far})
            QVERIFY(m.game.act(m.id,1,id,"Player","join",{},m.now++).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(play(observer,{{"op","module"},{"slot",1},{"kind",3}}));
        for (auto id:{owner,guest,observer,far}) QVERIFY(play(id,{{"op","ready"}}));
        auto order=[&](const QString& id,int kind,int target,int cell){
            return play(id,{{"op","order"},{"wave",data(id)["wave"]},{"kind",kind},{"target",target},{"cell",cell}});
        };
        const auto farFleet=data(far)["fleets"].toArray()[3].toArray();
        const auto water=data(far)["water"].toArray()[3].toArray();
        QSet<int> hull;
        for (auto v:farFleet) {
            const auto r=v.toArray();
            for(int j=0;j<(r[0]==0?3:2);++j) hull.insert(r[1].toInt()+j*r[2].toInt());
        }
        int aim=-1;
        for (int p=0;p<81 && aim<0;++p) {
            if (!(water[p/9].toInt() & (1<<(p%9))) || hull.contains(p)) continue;
            for (int h:hull) if (std::abs(p%9-h%9)+std::abs(p/9-h/9)==1) aim=p;
        }
        QVERIFY(aim>=0);
        const int home=data(owner)["fleets"].toArray()[0].toArray()[0].toArray()[1].toInt();
        QVERIFY(order(owner,1,3,aim));
        QVERIFY(!order(observer,1,3,farFleet[0].toArray()[1].toInt()));
        QVERIFY(order(observer,0,3,aim));
        QVERIFY(order(guest,1,0,home));
        QVERIFY(order(far,0,0,home));
        const auto report=data(owner);
        QCOMPARE(report["stats"].toArray()[3].toArray()[0].toInt(),6);
        QCOMPARE(report["stats"].toArray()[0].toArray()[0].toInt(),6);
        QCOMPARE(report["stats"].toArray()[0].toArray()[3].toInt(),1);
        QCOMPARE(report["charges"].toArray()[1].toInt(),2);
        QCOMPARE(report["echoes"].toArray().size(),1);
        int contacts=-1; // One section in the cross was just hit.
        for(int p:hull) if(std::abs(p%9-aim%9)+std::abs(p/9-aim/9)==1) ++contacts;
        QCOMPARE(report["echoes"].toArray()[0].toArray()[3].toInt(),contacts);
        QCOMPARE(report["echoes"].toArray()[0].toArray()[4].toInt(),0);
        for (auto id:{owner,far}) {
            QVERIFY(ChannelGame::validView(m.view(id)));
            const auto shots=data(id)["volley"].toArray();
            QCOMPARE(shots.size(),2);
            for (auto v:shots) {
                const auto shot=v.toArray();
                const bool incoming=shot[1]==(id==owner ? 0 : 3);
                QCOMPARE(shot[0]==-1,incoming);
                QCOMPARE(shot[4]==-1,incoming);
                if (incoming) QCOMPARE(shot.size(),5);
                if (shot[1]==3) {
                    QVERIFY(hull.contains(shot[2].toInt()));
                    if (!incoming) {
                        QCOMPARE(shot.size(),6);
                        QCOMPARE(shot[5].toInt(),0); // The sonar operator who earned the assist.
                        QCOMPARE(data(observer)["volley"].toArray(),shots);
                    }
                }
            }
            QCOMPARE(m.view(id)["players"].toArray()[id==owner ? 3 : 2].toObject()["score"].toInt(),0);
            auto unsafe=m.view(id);
            auto leaked=data(id);
            leaked["volley"]=QJsonArray{QJsonValue(QJsonArray{-1,id==owner?0:3,home,1,-1,0})};
            unsafe["data"]=leaked;
            QVERIFY(!ChannelGame::validView(unsafe));
            leaked["volley"]=QJsonArray{QJsonValue(QJsonArray{id==owner?3:2,id==owner?0:3,home,1,aim})};
            unsafe["data"]=leaked;
            QVERIFY(!ChannelGame::validView(unsafe));
        }
        int revealSeconds=0;
        while (data(owner)["resolving"].toBool() && revealSeconds<12) {
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            ++revealSeconds;
        }
        QVERIFY(revealSeconds>=3 && revealSeconds<12);
        QVERIFY(!order(owner,1,3,aim));
        QVERIFY(!order(guest,0,0,home));
        for (int tick=0;tick<45 && data(owner)["wave"].toInt()<3;++tick)
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data(owner)["wave"].toInt(),3);
        QVERIFY(data(owner)["echoes"].toArray().isEmpty());
    }

    void convoyBotProtectsLiveSectionsAfterLosingItsLeadShip() {
        Match m(13);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        auto before=m.view()["data"].toObject();
        int placed=0;
        for(int tick=0;tick<8000 && m.game.active();++tick) {
            const auto update=m.game.advanceComputer(m.now++);
            QVERIFY(update.accepted);
            if (!update.changed) continue;
            const auto after=m.view()["data"].toObject();
            for(auto item:after["buoys"].toArray()) {
                const auto buoy=item.toArray();
                if (buoy[0]!=2 || buoy[1]!=3 || before["buoys"].toArray().contains(item)) continue;
                // Check at placement time, before the simultaneous shots land.
                ++placed;
                const int p=buoy[3].toInt();
                const auto marks=before["marks"].toArray()[2].toString();
                bool protects=false;
                for(auto row:before["fleets"].toArray()[2].toArray()) {
                    const auto ship=row.toArray();
                    for(int i=0;i<(ship[0]==0?3:2);++i) {
                        const int q=ship[1].toInt()+i*ship[2].toInt();
                        if(marks[q]=='0' && std::abs(q/9-p/9)<=2 && std::abs(q%9-p%9)<=2)
                            protects=true;
                    }
                }
                QVERIFY(protects);
            }
            before=after;
        }
        QVERIFY(placed>0);
    }

    void convoyReservedContactCreditsTheSpotterOnTheDirectHit() {
        Match m(213);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",6},{"teams",2}}));
        m.id=m.view()["id"].toString();
        const auto act=[&](int seat,const QString& op,const QJsonObject& input={}) {
            const QString id(64, QChar('a'+seat));
            return m.game.act(m.id,m.view(id)["round"].toInt(),id,
                              "Player",op,input,m.now++).accepted;
        };
        for(int i=1;i<6;++i) QVERIFY(act(i,"join"));
        QVERIFY(act(0,"launch"));
        for(int i=0;i<6;++i) QVERIFY(act(i,"play",{{"op","ready"}}));
        const auto enemy=m.view(guest)["data"].toObject();
        const auto sea=enemy["water"].toArray()[1].toArray();
        QVector<int> hull;
        for(auto ship:enemy["fleets"].toArray()[1].toArray()) {
            const auto row=ship.toArray();
            for(int j=0;j<(row[0]==0?3:2);++j) hull.append(row[1].toInt()+j*row[2].toInt());
        }
        // The sonar cross contains exactly one hull section, already reserved by seat 4.
        int empty=-1, contact=-1;
        for(int p=0;p<81;++p) {
            if (!(sea[p/9].toInt() & (1<<(p%9))) || hull.contains(p)) continue;
            int adjacent=0;
            for(int q:hull) if(std::abs(p/9-q/9)+std::abs(p%9-q%9)==1) {contact=q; ++adjacent;}
            if(adjacent==1) {empty=p;break;}
        }
        QVERIFY(empty>=0);
        const auto order=[&](int seat,int kind,int target,int cell) {
            return act(seat,"play",{{"op","order"},{"wave",1},{"kind",kind},{"target",target},{"cell",cell}});
        };
        QVERIFY(order(0,1,1,empty));
        QVERIFY(order(2,0,1,empty));
        QVERIFY(order(4,0,1,contact));
        for (int i:{1,3,5})
            QVERIFY(order(i,0,i-1,m.view()["data"].toObject()["fleets"].toArray()[i-1].toArray()[0].toArray()[1].toInt()));
        const auto report=m.view()["data"].toObject();
        const auto shots=report["volley"].toArray();
        QCOMPARE(shots[0].toArray()[3],0);
        QCOMPARE(shots[1].toArray()[2],contact);
        QCOMPARE(shots[1].toArray()[3],1);
        QCOMPARE(report["stats"].toArray()[0].toArray()[3],1);
        QCOMPARE(shots[1].toArray()[5],0);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void convoyTimeoutAvoidsWaterClearedByTeamSonar() {
        Match m(19);
        QVERIFY(m.launchPair("convoy"));
        const auto data=[&](){return m.view()["data"].toObject();};
        const auto play=[&](int seat,const QJsonObject& in) {
            return m.act(seat,"play",in,m.view(seat ? guest : owner)["round"].toInt()).accepted;
        };
        for (int slot:{1,2}) QVERIFY(play(0,{{"op","module"},{"slot",slot},{"kind",1}}));
        for (int slot:{0,2}) QVERIFY(play(1,{{"op","module"},{"slot",slot},{"kind",2}}));
        for (int seat:{0,1}) QVERIFY(play(seat,{{"op","ready"}}));
        const auto order=[&](int seat,int kind,int cell) {
            return play(seat,{{"op","order"},{"wave",data()["wave"]},{"kind",kind},{"target",1},{"cell",cell}});
        };
        // Two hits and two warm misses surround 34. Guards stay on the far shore.
        const int probes[]={25,33,35,43,34};
        for(int i=0;i<5;++i) {
            QVERIFY(order(0,i==4 ? 1 : 0,probes[i]));
            QVERIFY(order(1,2,i+1));
            for(int t=0;t<5 && data()["resolving"].toBool();++t)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(data()["wave"],6);
        QCOMPARE(data()["echoes"].toArray().at(0).toArray().at(3),0);
        QCOMPARE(data()["marks"].toArray()[1].toString().at(34),QChar('0'));
        QVERIFY(order(1,2,9));
        for(int t=0;t<40 && !data()["resolving"].toBool();++t)
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto shots=data()["volley"].toArray();
        QCOMPARE(shots.size(),1);
        const int aim=shots[0].toArray()[2].toInt();
        QVERIFY2(aim!=34,"An empty sonar contact overrides the surrounding hit pattern");
    }

    void convoyMissDistinguishesAdjacentShipsFromEmptyWater() {
        Match m(73);
        QVERIFY(m.launchPair("convoy"));
        const auto rival=m.view(guest)["data"].toObject();
        const auto water=rival["water"].toArray()[1].toArray();
        const auto line=rival["fleets"].toArray()[1].toArray();
        const auto home=m.view()["data"].toObject()["fleets"].toArray()[0].toArray()[0].toArray();
        int near=-1, clear=-1;
        for (int p=0;p<81;++p) {
            if (!(water[p/9].toInt() & (1<<(p%9)))) continue;
            int closest=20;
            for (auto v:line) {
                const auto ship=v.toArray();
                for(int j=0;j<(ship[0]==0?3:2);++j) {
                    const int q=ship[1].toInt()+ship[2].toInt()*j;
                    closest=std::min(closest,std::abs(p%9-q%9)+std::abs(p/9-q/9));
                }
            }
            if (closest==1) near=p;
            if (closest>2) clear=p;
        }
        QVERIFY(near>=0 && clear>=0);
        QVERIFY(m.act(0,"play",{{"op","ready"}}).accepted);
        QVERIFY(m.act(1,"play",{{"op","ready"}},m.view(guest)["round"].toInt()).accepted);
        for (int wave:{1,2}) {
            const int aim=wave==1?near:clear;
            QVERIFY(m.act(0,"play",{{"op","order"},{"wave",wave},{"kind",0},{"target",1},{"cell",aim}}).accepted);
            QVERIFY(m.act(1,"play",{{"op","order"},{"wave",wave},{"kind",0},{"target",0},
                         {"cell",home[1].toInt()+(wave-1)*home[2].toInt()}},m.view(guest)["round"].toInt()).accepted);
            const auto report=m.view()["data"].toObject();
            const auto marks=report["marks"].toArray()[1].toString();
            QCOMPARE(marks[aim],wave==1 ? '3' : '1');
            QCOMPARE(report["stats"].toArray()[1].toArray()[0].toInt(),7);
            QCOMPARE(report["stats"].toArray()[0].toArray()[0].toInt(),7-wave);
            for (int i=0;i<20 && m.view()["data"].toObject()["resolving"].toBool();++i)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
    }

    void convoyRescuesFollowThePlacedBuoyOnlyForItsCrew() {
        Match m(213);
        const QString far(64,'d');
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",4},{"teams",2}}));
        m.id=m.view()["id"].toString();
        const auto data=[&](const QString& id){return m.view(id)["data"].toObject();};
        const auto play=[&](const QString& id,QJsonObject cmd){
            return m.game.act(m.id,m.view(id)["round"].toInt(),id,"Player","play",cmd,m.now++).accepted;
        };
        for (auto id:{guest,observer,far})
            QVERIFY(m.game.act(m.id,1,id,"Player","join",{},m.now++).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        for (auto id:{owner,observer}) QVERIFY(play(id,{{"op","module"},{"slot",0},{"kind",2}}));
        for (auto id:{owner,guest,observer,far}) QVERIFY(play(id,{{"op","ready"}}));
        const auto fleets=data(owner)["fleets"].toArray();
        const int home=fleets[0].toArray()[0].toArray()[1].toInt();
        const int ally=fleets[2].toArray()[0].toArray()[1].toInt();
        const auto order=[&](const QString& id,int kind,int target,int cell){
            return play(id,{{"op","order"},{"wave",1},{"kind",kind},{"target",target},{"cell",cell}});
        };
        QVERIFY(order(owner,2,2,ally));
        QVERIFY(order(observer,2,0,home));
        QVERIFY(order(guest,0,0,home));
        QVERIFY(order(far,0,2,ally));
        // Host resolution starts with seat 3. The defensive view sorts by destination.
        const QJsonArray expected{QJsonArray{0,2,home},QJsonArray{1,0,ally}};
        for (auto id:{owner,observer}) {
            QVERIFY(ChannelGame::validView(m.view(id)));
            QCOMPARE(data(id)["covers"].toArray(),expected);
            QCOMPARE(data(id)["volley"].toArray(),QJsonArray({QJsonArray{-1,0,home,3,-1},QJsonArray{-1,2,ally,3,-1}}));
        }
        for (auto id:{guest,far}) {
            QVERIFY(ChannelGame::validView(m.view(id)));
            QVERIFY(!data(id).contains("covers"));
            for (auto shot:data(id)["volley"].toArray()) QCOMPARE(shot.toArray().size(),5);
        }
        auto view=m.view();
        auto d=data(owner);
        d.remove("covers");
        view["data"]=d;
        QVERIFY(ChannelGame::validView(view));
        for (const auto& bad:{QJsonArray{2,2,home},QJsonArray{0,1,home},QJsonArray{0,2,81},QJsonArray{1,0,ally}}) {
            d["covers"]=QJsonArray{bad,expected[1]};
            view["data"]=d;
            QVERIFY(!ChannelGame::validView(view));
        }
        while (data(owner)["resolving"].toBool()) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(!data(owner).contains("covers"));
    }

    void convoyShieldsAndDecoysInterceptOneVolleyEach() {
        Match m(18);
        QVERIFY(m.launchPair("convoy"));
        const auto data=[&](){return m.view()["data"].toObject();};
        const auto ships=data()["fleets"].toArray()[0].toArray();
        const int home=ships[0].toArray()[1].toInt();
        const auto water=data()["water"].toArray()[0].toArray();
        QVERIFY(m.act(0,"play",{{"op","module"},{"slot",1},{"kind",2}}).accepted);
        QVERIFY(m.act(0,"play",{{"op","ready"}}).accepted);
        QVERIFY(m.act(1,"play",{{"op","ready"}},m.view(guest)["round"].toInt()).accepted);
        auto cmd=[&](int player,int kind,int cell){
            const auto view=m.view(player?guest:owner);
            return m.act(player,"play",{{"op","order"},{"wave",data()["wave"]},{"kind",kind},{"target",0},{"cell",cell}},
                         view["round"].toInt()).accepted;
        };
        QVERIFY(!cmd(0,3,home));
        QVERIFY(!cmd(0,1,home));
        QVERIFY(cmd(0,2,home));
        QVERIFY(cmd(1,0,home));
        QCOMPARE(data()["volley"].toArray()[0].toArray()[3].toInt(),3);
        QVERIFY(data()["buoys"].toArray().isEmpty());
        QCOMPARE(data()["stats"].toArray()[0].toArray()[0].toInt(),7);
        while (data()["resolving"].toBool()) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        int lure=-1;
        for (int p=0;p<81;++p) if ((water[p/9].toInt() & (1<<(p%9))) && cmd(0,3,p)) {lure=p;break;}
        QVERIFY(lure>=0);
        QVERIFY(cmd(1,0,lure));
        QCOMPARE(data()["volley"].toArray()[0].toArray()[3].toInt(),4);
        QCOMPARE(data()["covers"].toArray(),QJsonArray{QJsonValue(QJsonArray{0,0,lure})});
        QVERIFY(!m.view(guest)["data"].toObject().contains("covers"));
        QCOMPARE(data()["stats"].toArray()[0].toArray()[4].toInt(),2);
        QCOMPARE(data()["charges"].toArray(),QJsonArray({0,3,1,1}));
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void convoyAllSizesFinishWithFairCoastsAndPrivateFleets() {
        QSet<QByteArray> maps;
        int volleys=0, games=0, largest=0;
        constexpr int samples=48;
        for (int n:{2,4,6,8,10,12}) {
            int turns=0, first=0, hits=0, assists=0, saves=0, wins=0, ties=0;
            for (int seed=0;seed<samples;++seed) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Host",0,100,{{"game","convoy"},{"capacity",n},{"teams",2}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(1,"join").accepted);
                QVERIFY(m.act(0,"launch").accepted);
                const auto data=m.view()["data"].toObject();
                const auto water=data["water"].toArray();
                maps.insert(QJsonDocument(water).toJson(QJsonDocument::Compact));
                for (int i=0;i<n;i+=2) for (int p=0;p<81;++p) {
                    const auto wet=[&](int seat,int cell){return !!(water[seat].toArray()[cell/9].toInt() & (1<<(cell%9)));};
                    QCOMPARE(wet(i,p),wet(i+1,80-p));
                }
                int ticks=0, firstLoss=0;
                while (m.game.active() && ++ticks<8000) {
                    auto result=m.game.advanceComputer(m.now++);
                    QVERIFY(result.accepted);
                    if (!result.changed) continue;
                    if (ticks%10!=0 && firstLoss && m.game.active()) continue;
                    const auto view=m.view();
                    QVERIFY(ChannelGame::validView(view));
                    const auto d=view["data"].toObject();
                    if (!firstLoss) for (auto v:d["stats"].toArray())
                        if (!v.toArray()[0].toInt()) firstLoss=d["wave"].toInt();
                    const auto rows=d["fleets"].toArray();
                    for (int i=0;i<n;++i) QCOMPARE(rows[i].toArray().isEmpty(),i%2!=0);
                    largest=std::max(largest,int(QJsonDocument(view).toJson(QJsonDocument::Compact).size()));
                }
                QVERIFY(!m.game.active());
                QVERIFY(ChannelGame::validView(m.view(guest)));
                auto invalid=m.view();
                auto bad=invalid["data"].toObject();
                bad["volley"]=QJsonArray{QJsonValue(QJsonArray{0,1,81,1,7})};
                invalid["data"]=bad;
                QVERIFY(!ChannelGame::validView(invalid));
                const auto end=m.view()["data"].toObject();
                turns+=end["wave"].toInt();
                first+=firstLoss;
                int hp[2]={};
                for (int i=0;i<n;++i) {
                    const auto line=end["stats"].toArray()[i].toArray();
                    hp[i%2]+=line[0].toInt();
                    hits+=line[1].toInt();
                    assists+=line[3].toInt();
                    saves+=line[4].toInt();
                }
                wins+=hp[0]>0;
                ties+=hp[0]==hp[1];
                ++games;
            }
            volleys+=turns;
            qInfo()<<"players"<<n<<"turns"<<double(turns)/samples<<"first loss"<<double(first)/samples
                   <<"assists/hits"<<assists<<hits<<"saves"<<saves<<"wins/draws"<<wins<<ties;
        }
        QVERIFY(maps.size()>40);
        qInfo()<<"Convoy timed games"<<games<<"mean rounds"<<double(volleys)/games<<"largest sampled JSON view"<<largest;
    }

    void funkenhainExitsMustMatchBeforeAndAfterRotation() {
        const QJsonArray rows{QJsonArray{8,8,9,15,0,0},QJsonArray{9,8,5,10,0,1}};
        QJsonObject data{{"board",rows},{"turn",0},{"moves",1},{"limit",48},
            {"offer",QJsonArray{QJsonArray{5,10},QJsonArray{6,10},QJsonArray{2,0}}}};
        auto preview=[&](int k,int r){return Arcade::Funken::preview(data,1,10,8,k,r);};
        QVERIFY(!preview(0,0).isEmpty());
        QVERIFY(preview(0,1).isEmpty());
        QVERIFY(preview(1,0).isEmpty());
        QVERIFY(preview(2,0).isEmpty());
        auto bad=rows;
        bad.append(QJsonArray{10,8,6,10,0,1});
        data["board"]=bad;
        QVERIFY(Arcade::Funken::map(data,1).isEmpty());
    }

    void funkenhainHostRejectsMismatchedEdgesAndAllowsTheCorrectRotation() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",1},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        for(int step=0;step<48;++step) {
            const auto before=m.view();
            const auto data=before["data"].toObject();
            const auto sites=Arcade::Funken::map(data,1)["sites"].toArray();
            QVERIFY(!sites.isEmpty());
            for(const auto& site:sites) {
                const int cell=site.toArray()[0].toInt(), bits=site.toArray()[1].toInt();
                for(int k=0;k<3;++k) {
                    const int angles=(bits>>(k*4))&15;
                    if(!angles || angles==15)continue;
                    int fit=0,bad=0;
                    while(!(angles&(1<<fit)))++fit;
                    while(angles&(1<<bad))++bad;
                    QJsonObject cmd{{"op","place"},{"x",cell%17},{"y",cell/17},{"kind",k},{"rotation",bad}};
                    QVERIFY(!m.act(0,"play",cmd).accepted);
                    QCOMPARE(m.view(),before);
                    cmd["rotation"]=fit;
                    QVERIFY(m.act(0,"play",cmd).accepted);
                    QVERIFY(ChannelGame::validView(m.view()));
                    return;
                }
            }
            const auto first=sites.first().toArray();
            const int cell=first[0].toInt(),bits=first[1].toInt();
            QVERIFY(bits>0 && bits<4096);
            int slot=0;
            while(!(bits&(1<<slot)))++slot;
            QVERIFY(m.act(0,"play",{{"op","place"},{"x",cell%17},{"y",cell/17},{"kind",slot/4},{"rotation",slot%4}}).accepted);
        }
        QFAIL("Expected a tile with both matching and incompatible rotations");
    }

    void funkenhainOpenRoadKeepsGuardUntilItsLastExitCloses() {
        QJsonArray rows{QJsonArray{8,8,9,15,0,0},QJsonArray{9,8,5,10,0,1},
                        QJsonArray{10,8,5,10,0,0},QJsonArray{11,8,5,10,0,0}};
        const auto inspect=[&]{return Arcade::Funken::inspect({{"board",rows}},1,10,8);};
        const auto stock=[&]{return Arcade::Funken::map({{"board",rows}},1)["free"].toArray().at(0).toInt();};
        const int before=stock();
        QVERIFY(!inspect()["closed"].toBool());
        rows.append(QJsonArray{12,8,5,8,0,0});
        QVERIFY(inspect()["closed"].toBool());
        QCOMPARE(inspect()["region"].toInt(),4);
        QCOMPARE(stock(),before+1);
    }

    void funkenhainCompletingAnotherPlayersForestReturnsTheirGuard() {
        QJsonArray rows{QJsonArray{7,8,9,15,0,0},QJsonArray{11,8,9,15,1,0},
                        QJsonArray{8,8,1,0,0,1},QJsonArray{8,7,0,0,1,0},QJsonArray{8,9,0,0,0,0}};
        const auto inspect=[&]{return Arcade::Funken::inspect({{"board",rows}},2,8,8);};
        const auto stock=[&]{return Arcade::Funken::map({{"board",rows}},2)["free"].toArray().at(0).toInt();};
        const int before=stock();
        QVERIFY(!inspect()["closed"].toBool());
        const QJsonObject data{{"board",rows},{"turn",1},{"moves",3},{"limit",48},
                               {"offer",QJsonArray{QJsonArray{2,0},QJsonArray{1,0},QJsonArray{0,0}}}};
        // Closing the forest pays its owner, even if the builder saves their guard.
        const auto preview=Arcade::Funken::preview(data,2,9,8,0,0,0);
        const auto others=preview["others"].toObject();
        QCOMPARE(others.size(),1);
        QCOMPARE(others["0"].toObject()["points"].toInt(),2);
        QCOMPARE(others["0"].toObject()["returned"].toInt(),1);
        QCOMPARE(preview["returning"].toArray(),QJsonArray{2});
        QCOMPARE(preview["points"].toInt(-1),0);
        QCOMPARE(preview["returned"].toInt(-1),0);
        // Joining the forest instead leaves it open.
        const auto extension=Arcade::Funken::preview(data,2,9,8,1,0,0);
        QVERIFY(!extension.isEmpty() && extension["others"].toObject().isEmpty());
        QVERIFY(extension["returning"].toArray().isEmpty());
        rows.append(QJsonArray{9,8,2,0,1,0});
        QVERIFY(inspect()["closed"].toBool());
        QCOMPARE(inspect()["region"].toInt(),2);
        QCOMPARE(stock(),before+1);
    }

    void funkenhainPlacesRotatedTilesForIndependentSeats() {
        Match m(42);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto initial=m.view()["data"].toObject();
        QCOMPARE(initial["limit"].toInt(),48);
        QCOMPARE(initial["turn"].toInt(),0);
        QCOMPARE(initial["offer"].toArray().size(),3);
        const auto board=initial["board"].toArray();
        QCOMPARE(board.size(),2);
        const auto castle=board[0].toArray();
        const int x=castle[0].toInt()+1,y=castle[1].toInt();
        const QJsonObject place{{"op","place"},{"x",x},{"y",y},{"kind",0},{"rotation",1}};
        QVERIFY(!m.act(1,"play",place).accepted);
        QVERIFY(!m.act(0,"play",{{"op","place"},{"x",99},{"y",y},{"kind",0},{"rotation",1}}).accepted);
        QVERIFY(m.act(0,"play",place).accepted);
        const auto after=m.view()["data"].toObject();
        QCOMPARE(after["turn"].toInt(),1);
        QCOMPARE(after["moves"].toInt(),1);
        QCOMPARE(after["board"].toArray().size(),3);
        QVERIFY(!m.act(0,"play",place).accepted);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void funkenhainPreviewMatchesTheAuthoritativeScore() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto initial=m.view()["data"].toObject();
        const auto castle=initial["board"].toArray()[0].toArray();
        const int x=castle[0].toInt()+1,y=castle[1].toInt();
        const auto preview=Arcade::Funken::preview(initial,2,x,y,0,1);
        QVERIFY(!preview.isEmpty());
        QVERIFY(Arcade::Funken::preview(initial,2,99,y,0,1).isEmpty());
        QVERIFY(Arcade::Funken::preview(initial,2,x,y,3,1).isEmpty());
        QVERIFY(m.act(0,"play",{{"op","place"},{"x",x},{"y",y},{"kind",0},{"rotation",1}}).accepted);
        const auto next=m.view()["data"].toObject();
        QCOMPARE(m.view()["players"].toArray()[0].toObject()["score"].toInt(),
                 preview["points"].toInt());
        QCOMPARE(next["board"].toArray().last().toArray()[5],preview["guard"]);
        auto bad=m.view();
        auto roster=bad["players"].toArray();
        auto first=roster[0].toObject(); first.insert("score",999); roster[0]=first; bad["players"]=roster;
        QVERIFY(!ChannelGame::validView(bad));
        bad=m.view();
        auto data=bad["data"].toObject(); auto board=data["board"].toArray();
        auto row=board[0].toArray(); row[4]=1; board[0]=row; data["board"]=board; bad["data"]=data;
        QVERIFY(!ChannelGame::validView(bad));
    }

    void funkenhainComparesKeepingTheGuardWithEachFreeFeature() {
        QJsonObject data{{"board",QJsonArray{QJsonArray{7,8,9,15,0,0},QJsonArray{8,8,4,0,0,0}}},
                         {"turn",0},{"moves",1},{"limit",48},
                         {"offer",QJsonArray{QJsonArray{5,5},QJsonArray{1,0},QJsonArray{2,0}}}};
        const auto check=[&](QJsonArray choices,QJsonArray deferred) {
            for(int guard=0;guard<=2;++guard) {
                const auto preview=Arcade::Funken::preview(data,1,9,8,0,0,guard);
                if(choices[guard].isNull()) {
                    QVERIFY(preview.isEmpty());
                    continue;
                }
                QCOMPARE(preview["choices"].toArray(),choices);
                QCOMPARE(preview["points"],choices[guard]);
                QCOMPARE(preview["deferred"].toArray(),deferred);
            }
        };
        check({0,0,0},{0,1,2}); // A road or a village of two tiles, both still open.
        data["board"]=QJsonArray{QJsonArray{7,8,9,15,0,0},QJsonArray{8,8,4,0,0,1}};
        check({0,0,QJsonValue::Null},{0,1,QJsonValue::Null});
    }

    void funkenhainPreviewFollowsTheChosenSideAndDistantOpenings() {
        QJsonArray rows{QJsonArray{7,8,9,15,0,0},QJsonArray{8,8,4,0,0,0}};
        QJsonObject data{{"board",rows},{"turn",0},{"moves",1},{"limit",48},
                         {"offer",QJsonArray{QJsonArray{5,5},QJsonArray{1,0},QJsonArray{2,0}}}};
        const auto town=Arcade::Funken::preview(data,1,9,8,0,0,2);
        QCOMPARE(town["guard"].toInt(),2);
        QCOMPARE(town["owners"].toInt(),1);
        QCOMPARE(town["open"].toInt(),5);
        QCOMPARE(town["gaps"].toArray(),QJsonArray({5,7}));
        QCOMPARE(town["votes"].toArray(),QJsonArray({1}));
        rows.append(QJsonArray{9,8,5,5,0,2});
        data["board"]=rows;
        const auto info=Arcade::Funken::inspect(data,1,9,8);
        for(auto key:{"terrain","cells","gaps","owners","votes","region","open","closed"})
            QCOMPARE(town[key],info["other"].toObject()[key]);
        QCOMPARE(info["owners"].toInt(),0);
        QCOMPARE(info["open"].toInt(),2);
    }

    void funkenhainOpenLandOnlyScoresAtTheEnd() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",1},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        const auto initial=m.view()["data"].toObject();
        const auto castle=initial["board"].toArray()[0].toArray();
        const int x=castle[0].toInt()+1,y=castle[1].toInt();
        const auto site=Arcade::Funken::inspect(initial,1,castle[0].toInt(),y);
        QCOMPARE(site["owners"].toInt(),1);
        QCOMPARE(site["field"].toInt(-1),0);
        QVERIFY(Arcade::Funken::inspect(initial,1,x,y).isEmpty());
        QVERIFY(m.act(0,"play",{{"op","place"},{"x",x},{"y",y},{"kind",0},{"rotation",1}}).accepted);
        const auto data=m.view()["data"].toObject();
        const auto info=Arcade::Funken::inspect(data,1,x,y);
        QVERIFY(info["field"].toInt()>0);
        QVERIFY(!info["closed"].toBool());
        QCOMPARE(m.view()["players"].toArray()[0].toObject()["score"].toInt(),0);
        QVERIFY(!data.contains("contracts") && !data.contains("bonuses"));
        for(int step=1;step<48;++step) {
            const auto view=m.view();
            const auto snapshot=view["data"].toObject();
            const auto reachable=Arcade::Funken::map(snapshot,1)["sites"].toArray();
            QVERIFY(!reachable.isEmpty());
            const auto chosen=reachable.last().toArray();
            const int pos=chosen[0].toInt(),slot=qCountTrailingZeroBits(unsigned(chosen[1].toInt()));
            const auto preview=Arcade::Funken::preview(snapshot,1,pos%17,pos/17,slot/4,slot%4,0);
            QVERIFY(m.act(0,"play",{{"op","place"},{"x",pos%17},{"y",pos/17},{"kind",slot/4},{"rotation",slot%4},{"guard",0}}).accepted);
            const int score=m.view()["players"].toArray()[0].toObject()["score"].toInt();
            const auto district=Arcade::Funken::inspect(m.view()["data"].toObject(),1,x,y);
            QCOMPARE(score,(step==47 || district["closed"].toBool()) ? district["region"].toInt() : 0);
            QCOMPARE(score,view["players"].toArray()[0].toObject()["score"].toInt()+preview["points"].toInt());
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }

    void funkenhainGuardIsOptionalAndTheSixthIsRejected() {
        Match m(32);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",1},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        for(int i=1;i<=6;++i) {
            const auto data=m.view()["data"].toObject();
            const auto offer=data["offer"].toArray();
            int kind=0;
            const auto last=data["board"].toArray().last().toArray()[2].toInt();
            while(offer[kind].toArray()[0]==last || (last==5 && offer[kind].toArray()[0]==4) ||
                  (last==6 && offer[kind].toArray()[0]==3)) ++kind;
            QJsonObject cmd{{"op","place"},{"x",8+i},{"y",8},{"kind",kind},{"rotation",0},{"guard",1}};
            QCOMPARE(m.act(0,"play",cmd).accepted,i<=5);
            if(i==6) {
                cmd["guard"]=0;
                QVERIFY(m.act(0,"play",cmd).accepted);
            }
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }

    void funkenhainOffersAReachableExtensionWhenGuardsRunLow() {
        Match m(1);
        QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",1},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        for(int i=1;i<=3;++i) {
            const auto data=m.view()["data"].toObject();
            const auto offer=data["offer"].toArray();
            int k=0;
            while(offer[k].toArray()[1]!=0) ++k;
            QVERIFY(m.act(0,"play",{{"op","place"},{"x",8+(i==1)-(i==2)},{"y",8+(i==3)},{"kind",k},{"rotation",0},{"guard",1}}).accepted);
        }
        const auto data=m.view()["data"].toObject();
        const auto tip=Arcade::Funken::map(data,1)["tip"].toArray();
        QCOMPARE(tip.size(),3);
        const auto preview=Arcade::Funken::preview(data,1,tip[0].toInt(),tip[1].toInt(),0,tip[2].toInt(),0);
        QVERIFY(preview.contains("points"));
        QCOMPARE(preview["guard"].toInt(),0);
        int gaps=0;
        for(int i=1;i<=3;++i)
            gaps+=Arcade::Funken::inspect(data,1,8+(i==1)-(i==2),8+(i==3))["open"].toInt();
        QVERIFY(m.act(0,"play",{{"op","place"},{"x",tip[0]},{"y",tip[1]},{"kind",0},{"rotation",tip[2]},{"guard",0}}).accepted);
        const auto next=m.view()["data"].toObject();
        for(int i=1;i<=3;++i)
            gaps-=Arcade::Funken::inspect(next,1,8+(i==1)-(i==2),8+(i==3))["open"].toInt();
        QVERIFY(gaps>0);
    }

    void funkenhainParallelRoadsDoNotCloseAnExposedVillage() {
        const QJsonArray rows{QJsonArray{7,8,9,15,0,0},QJsonArray{8,8,5,5,0,2},
                              QJsonArray{9,8,5,5,0,0}};
        const auto village=Arcade::Funken::inspect({{"board",rows}},1,8,8)["other"].toObject();
        QCOMPARE(village["region"].toInt(),2);
        QCOMPARE(village["open"].toInt(),5);
        QCOMPARE(village["closed"],false);
    }

    void funkenhainSeparateGuardedDistrictsCanJoinButCannotBeClaimedTwice() {
        const QJsonArray rows{QJsonArray{7,8,9,15,0,0},QJsonArray{11,8,9,15,1,0},
                              QJsonArray{8,8,4,0,0,1},QJsonArray{10,8,4,0,1,1}};
        QJsonObject data{{"board",rows},{"turn",0},{"moves",2},{"limit",48},
                         {"offer",QJsonArray{QJsonArray{5,5},QJsonArray{1,0},QJsonArray{2,0}}}};
        const auto preview=Arcade::Funken::preview(data,2,9,8,0,0);
        QCOMPARE(preview["allowed"].toInt(),1);
        auto joined=rows;
        joined.append(QJsonArray{9,8,5,5,0,1});
        data["board"]=joined;
        const auto info=Arcade::Funken::inspect(data,2,9,8);
        QCOMPARE(info["owners"].toInt(),1);
        const auto town=info["other"].toObject();
        QCOMPARE(town["owners"].toInt(),3);
        QVERIFY(!town["closed"].toBool());
        QCOMPARE(town["leaders"].toArray(),QJsonArray({0,1}));
        QCOMPARE(town["region"].toInt(),3);
        joined.append(QJsonArray{9,7,5,4,1,0});
        data["board"]=joined;
        QVERIFY(!Arcade::Funken::inspect(data,2,8,8)["closed"].toBool());
        // Both exits of the road are capped, then the surrounding village closes.
        joined.append(QJsonArray{9,9,5,1,0,0});
        for(int y:{7,9}) for(int x:{8,10}) joined.append(QJsonArray{x,y,0,0,1,0});
        // The villages across the route exits belong to separate districts.
        data["board"]=joined;
        const auto complete=Arcade::Funken::inspect(data,2,8,8);
        QVERIFY(complete["closed"].toBool());
        QCOMPARE(complete["region"].toInt(),6);
        const auto map=Arcade::Funken::map(data,2);
        QCOMPARE(map["free"].toArray(),QJsonArray({5,5}));
        QCOMPARE(map["tiles"].toArray()[2].toArray()[6],0);
        QCOMPARE(map["tiles"].toArray()[4].toArray()[6],0);
        // The overlay links both villages through the tile's secondary district only.
        const auto townId=map["tiles"].toArray()[2].toArray().at(10).toInt(-1);
        QVERIFY(townId>=0);
        const auto crossing=map["tiles"].toArray()[4].toArray();
        QCOMPARE(crossing.at(11).toInt(-1),townId);
        QVERIFY(crossing.at(10).toInt(-1)!=townId);
        joined[4]=QJsonArray{9,8,5,5,0,2};
        data["board"]=joined;
        QVERIFY(Arcade::Funken::inspect(data,2,9,8).isEmpty());
    }

    void funkenhainScalesAndBotsFinish() {
        int empty=0, turns=0, low=0;
        QVector<qint64> timings;
        const int limits[]={48,48,72,72,95,96,119,120};
        for(int seats=1;seats<=8;++seats) for(quint32 seed=1;seed<=3;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",seats},{"teams",seats}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QCOMPARE(m.view()["data"].toObject()["limit"].toInt(),limits[seats-1]);
            for(int step=0;step<limits[seats-1];++step) {
                const auto data=m.view()["data"].toObject();
                if(m.game.computerPending()) {
                    const int free=Arcade::Funken::map(data,seats)["free"].toArray().at(data["turn"].toInt()).toInt(-1);
                    QVERIFY(free>=0 && free<=5);
                    ++turns;
                    empty+=free==0;
                    low+=free<=2;
                    QElapsedTimer clock;
                    clock.start();
                    QVERIFY(m.game.advanceComputer(m.now++).accepted);
                    timings.append(clock.nsecsElapsed());
                }
                else {
                    const auto sites=Arcade::Funken::map(data,seats)["sites"].toArray();
                    QVERIFY(!sites.isEmpty());
                    const auto placement=sites.at((step+seed)%sites.size()).toArray();
                    const int cell=placement[0].toInt(),bits=placement[1].toInt();
                    QVERIFY(bits>0 && bits<4096);
                    int slot=step%12;
                    while(!(bits&(1<<slot)))slot=(slot+1)%12;
                    QVERIFY(m.act(0,"play",{{"op","place"},{"x",cell%17},{"y",cell/17},
                                           {"kind",slot/4},{"rotation",slot%4}}).accepted);
                }
                QVERIFY(ChannelGame::validView(m.view()));
                if(m.view()["phase"]=="finished") break;
            }
            QCOMPARE(m.view()["phase"].toString(),QString("finished"));
            QCOMPARE(m.view()["data"].toObject()["moves"].toInt(),limits[seats-1]);
            auto falseWinner=m.view();
            falseWinner["winner"]=falseWinner["winner"]=="" ? owner : QString{};
            QVERIFY(!ChannelGame::validView(falseWinner));
        }
        QVERIFY(!timings.isEmpty());
        std::sort(timings.begin(),timings.end());
        qInfo()<<"Funkenhain bot turns"<<turns<<"two or fewer"<<low<<"none"<<empty
               <<"advanceComputer microseconds p50"<<timings[turns/2]/1000<<"p95"<<timings[turns*95/100]/1000;
    }

    void funkenhainBotDoesNotSaveGuardsForANonexistentTurn() {
        Arcade a;
        a.game="funken";
        QVERIFY(a.arrangeSeats(4,4));
        a.launch(1,37);
        for(int move=0;move<69;++move) {
            if(move%4) { QVERIFY(a.tick()); continue; }
            const auto sites=Arcade::Funken::map(a.view(0),4)["sites"].toArray();
            QVERIFY(!sites.isEmpty());
            const auto spot=sites.at((move+37)%sites.size()).toArray();
            const int cell=spot[0].toInt(),slot=qCountTrailingZeroBits(unsigned(spot[1].toInt()));
            QVERIFY(a.act(0,{{"op","place"},{"x",cell%17},{"y",cell/17},{"kind",slot/4},{"rotation",slot%4}}));
        }
        const auto data=a.view(0);
        QCOMPARE(data["turn"].toInt(),1);
        const int before=a.scores[1];
        QVERIFY(a.tick());
        QVERIFY(!a.finished);
        const auto placed=a.view(0)["board"].toArray().last().toArray();
        const auto cards=data["offer"].toArray();
        int best=-1;
        for(int k=0;k<cards.size();++k) {
            const auto card=cards[k].toArray();
            if(card[0]!=placed[2]) continue;
            const int mask=card[1].toInt();
            for(int r=0;r<4;++r) {
                if((((mask<<r)|(mask>>(4-r)))&15)!=placed[3].toInt()) continue;
                for(int guard=0;guard<=2;++guard) {
                    const auto move=Arcade::Funken::preview(data,4,placed[0].toInt(),placed[1].toInt(),k,r,guard);
                    if(!move.isEmpty()) best=std::max(best,move["points"].toInt());
                }
            }
        }
        QCOMPARE(a.scores[1]-before,best);
    }

    void funkenhainLastTurnUsesPointsInsteadOfSavingGuards() {
        Arcade a;
        a.game="funken";
        QVERIFY(a.arrangeSeats(2,2));
        a.launch(1,19);
        for(int i=0;i<47;++i) {
            if(i%2) { QVERIFY(a.tick()); continue; }
            const auto sites=Arcade::Funken::map(a.view(0),2)["sites"].toArray();
            QVERIFY(!sites.isEmpty());
            const auto spot=sites.first().toArray();
            const int cell=spot[0].toInt(),slot=qCountTrailingZeroBits(unsigned(spot[1].toInt()));
            QVERIFY(a.act(0,{{"op","place"},{"x",cell%Arcade::Funken::width},{"y",cell/Arcade::Funken::width},
                             {"kind",slot/4},{"rotation",slot%4}}));
        }
        const auto data=a.view(0);
        const auto sites=Arcade::Funken::map(data,2)["sites"].toArray();
        QVERIFY(!sites.isEmpty());
        int expected=0;
        for(auto site:sites) {
            const int cell=site.toArray()[0].toInt(), bits=site.toArray()[1].toInt();
            for(int j=0;j<12;++j) if(bits&(1<<j)) for(int guard=0;guard<=2;++guard) {
                const auto move=Arcade::Funken::preview(data,2,cell%Arcade::Funken::width,cell/Arcade::Funken::width,j/4,j%4,guard);
                if(!move.isEmpty()) expected=std::max(expected,move["points"].toInt());
            }
        }
        const int before=a.scores[1];
        QVERIFY(a.tick());
        QVERIFY(a.finished);
        QCOMPARE(a.scores[1]-before,expected);
    }

    void wordRescueAcceptsLatinVariants_data() {
        QTest::addColumn<QString>("language");
        QTest::addColumn<QString>("solution");
        QTest::addColumn<QString>("letter");
        QTest::addColumn<QString>("mask");
        QTest::addColumn<QString>("answer");
        QTest::newRow("umlaut") << QString("de") << QString("KÄSE") << QString("a") << QString("_Ä__") << QString("kase");
        QTest::newRow("caron") << QString("de") << QString("KÄSE") << QString("ǎ") << QString("_Ä__") << QString("kásé");
        QTest::newRow("combining mark") << QString("de") << QString("KÄSE") << QString("a\u0308") << QString("_Ä__") << QString("kąse");
        QTest::newRow("ogonek") << QString("pl") << QString("CIĄGNIK") << QString("á") << QString("__Ą____") << QString("ciagnik");
        QTest::newRow("stroke") << QString("pl") << QString("BAKŁAŻAN") << QString("l") << QString("___Ł____") << QString("baklazan");
        QTest::newRow("dotted and dotless") << QString("tr") << QString("FISKİYE") << QString("i") << QString("_I__İ__") << QString("fiskiye");
    }

    void wordRescueAcceptsLatinVariants() {
        QFETCH(QString, language);
        QFETCH(QString, solution);
        QFETCH(QString, letter);
        QFETCH(QString, mask);
        QFETCH(QString, answer);
        Arcade a;
        a.game="word"; a.language=language; a.duration=90;
        QVERIFY(a.arrangeSeats(2,2));
        QVERIFY(selectPrompt(a,solution));
        const auto guess=[&](const QString& text){return a.act(0,{{"op","guess"},{"text",text}});};
        QVERIFY(guess(letter));
        const auto hit=a.view(0);
        QCOMPARE(hit["mask"].toString(),mask);
        QCOMPARE(hit["effect"].toString(),"letter");
        QCOMPARE(hit["mistakes"].toInt(),0);
        for (const auto& variant : language=="de" ? QStringList{"A","ä","á","ǎ","ą","a\u0308"} : QStringList{letter})
            QVERIFY(!guess(variant));
        QCOMPARE(a.view(0),hit);
        QVERIFY(guess(answer));
        QCOMPARE(a.view(0)["effect"].toString(),"correct");
        QCOMPARE(a.view(0)["mask"].toString(),solution);
        QCOMPARE(a.view(0)["attempts"].toArray().at(0).toInt(),2);
    }

    void wordRescueStillCountsUnrelatedMistakes() {
        Arcade a;
        a.game="word"; a.language="de"; a.duration=90;
        QVERIFY(a.arrangeSeats(2,2));
        QVERIFY(selectPrompt(a,"KÄSE"));
        QVERIFY(a.act(0,{{"op","guess"},{"text","ü"}}));
        QVERIFY(!a.act(0,{{"op","guess"},{"text","u"}}));
        QVERIFY(a.act(0,{{"op","guess"},{"text","Kasse"}}));
        QCOMPARE(a.view(0)["mistakes"].toInt(),2);
        QCOMPARE(a.view(0)["mask"].toString(),"____");
        for (const auto& letter : {"k","a","s","e"})
            QVERIFY(a.act(0,{{"op","guess"},{"text",letter}}));
        QCOMPARE(a.view(0)["effect"].toString(),"correct");
        QCOMPARE(a.view(0)["mask"].toString(),"KÄSE");
    }

    void wordRescueKeepsDistinctVowelsInHindi() {
        Arcade a;
        a.game="word"; a.language="hi"; a.duration=90;
        QVERIFY(a.arrangeSeats(2,2));
        QVERIFY(selectPrompt(a,"किला"));
        QVERIFY(a.act(0,{{"op","guess"},{"text","केला"}}));
        QCOMPARE(a.view(0)["effect"].toString(),"miss");
        QVERIFY(a.act(0,{{"op","guess"},{"text","किला"}}));
        QCOMPARE(a.view(0)["effect"].toString(),"correct");
    }

    void wordBotFinishesAccentedRoundsWithoutRepeatingLetters() {
        for (const auto& language : {"de","pl","tr","vi"}) {
            Arcade a;
            a.game="word"; a.language=language; a.duration=60;
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(1,17);
            for (int i=0; i<700 && a.pending(); ++i) a.tick();
            QVERIFY(a.act(0,{{"op","select"},{"index",0}}));
            for (int i=0; i<600 && a.view(0)["phase"]==1; ++i) a.tick();
            const auto outcome=a.view(0);
            QVERIFY2(outcome["mistakes"]==6 || outcome["solved"].toArray()[1]==1, language);
            auto guesses=outcome["guessed"].toString().split(' ',Qt::SkipEmptyParts);
            QVERIFY(!guesses.isEmpty());
            QCOMPARE(guesses.removeDuplicates(),0);
            for (const auto& ch : guesses)
                QVERIFY2(ch.size()==1 && ch[0]>='A' && ch[0]<='Z',qPrintable(ch));
        }
    }

    void wordBotCanDeduceWholeAnswersFromVisibleClues() {
        int deductions=0;
        for(int seed=1;seed<=12;++seed) {
            Arcade a;
            a.game="word"; a.language="en"; a.duration=60;
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(1,seed);
            for(int i=0;i<700 && a.pending();++i) a.tick();
            QVERIFY(a.act(0,{{"op","select"},{"index",0}}));
            QString previous;
            for(int i=0;i<600;++i) if(a.tick()) {
                const auto d=a.view(0);
                if(d["phase"]==2) {
                    if(d["solved"].toArray()[1].toInt() && d["guessed"].toString()==previous) {
                        QVERIFY(!previous.isEmpty());
                        ++deductions;
                    }
                    break;
                }
                previous=d["guessed"].toString();
            }
        }
        QVERIFY(deductions>0);
    }

    void sketchBotCanRecognizeSmallDrawingsAwayFromTheCentre_data() {
        QTest::addColumn<bool>("turnPage");
        QTest::newRow("single page") << false;
        QTest::newRow("drawing on the other page") << true;
    }
    void sketchBotCanRecognizeSmallDrawingsAwayFromTheCentre() {
        QFETCH(bool, turnPage);
        Arcade a;
        a.game="draw"; a.language="en"; a.duration=45;
        if (turnPage) a.mode="flip";
        QVERIFY(a.arrangeSeats(2,2));
        a.launch(1,33);
        const int shape=firstEnglishSketch(a);
        QVERIFY(shape>=0);
        QVERIFY(a.act(0,{{"op","select"},{"index",0}}));
        QVERIFY(drawSketch(a,shape,true));
        if (turnPage) {
            const auto ink=a.view(1)["strokes"].toArray();
            QVERIFY(a.act(0,{{"op","frame"}}));
            QVERIFY(a.view(1)["strokes"].toArray().isEmpty());
            QCOMPARE(a.view(1)["other"].toArray(),ink);
        }
        for(int i=0;i<245;++i) a.tick();
        QCOMPARE(a.view(0)["solved"].toArray()[1].toInt(),1);
    }

    void sketchReadersWaitForNewEvidenceBeforeGuessingAgain() {
        Arcade game;
        game.game="draw"; game.language="en"; game.duration=45;
        QVERIFY(game.arrangeSeats(16,4));
        game.launch(1,33);
        const int shape=firstEnglishSketch(game);
        QVERIFY(shape>=0);
        QVERIFY(game.act(0,{{"op","select"},{"index",0}}));
        QVERIFY(drawSketch(game,shape==0 ? 1 : 0));
        for(int i=0;i<265;++i)game.tick();
        const auto before=game.view(0);
        for(int i=1;i<16;++i) {
            QCOMPARE(before["solved"].toArray()[i].toInt(),0);
            QCOMPARE(before["attempts"].toArray()[i].toInt(),1);
        }
        QVERIFY(game.act(0,{{"op","clear"}}));
        QVERIFY(drawSketch(game,shape));
        for(int i=0;i<70;++i)game.tick();
        const auto after=game.view(0);
        for(int i=1;i<16;++i) {
            QCOMPARE(after["solved"].toArray()[i].toInt(),1);
            QCOMPARE(after["attempts"].toArray()[i].toInt(),2);
        }
    }

    void funkenhainBotsGrowTheirExistingRegions() {
        int connected=0, opportunities=0;
        for(quint32 seed=1;seed<=4;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",4},{"teams",4}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            for(int step=0;step<24;++step) {
                const auto data=m.view()["data"].toObject();
                const int seat=data["turn"].toInt();
                const auto prior=Arcade::Funken::map(data,4)["tiles"].toArray();
                if(!m.game.computerPending()) {
                    const auto sites=Arcade::Funken::map(data,4)["sites"].toArray();
                    QVERIFY(!sites.isEmpty());
                    const auto site=sites.at((step+seed)%sites.size()).toArray();
                    const int cell=site[0].toInt(), bits=site[1].toInt();
                    int slot=step%12;
                    while(!(bits&(1<<slot)))slot=(slot+1)%12;
                    QVERIFY(m.act(0,"play",{{"op","place"},{"x",cell%17},{"y",cell/17},
                                           {"kind",slot/4},{"rotation",slot%4}}).accepted);
                    continue;
                }
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                const auto next=Arcade::Funken::map(m.view()["data"].toObject(),4)["tiles"].toArray();
                const auto placed=next.last().toArray();
                bool joins=false;
                for(int i=0;i<prior.size();++i) {
                    const auto old=prior[i].toArray(), now=next[i].toArray();
                    for(int layer=0;layer<2;++layer) {
                        if(!(old[5+2*layer].toInt()&(1<<seat)))continue;
                        const int root=now[10+layer].toInt();
                        if(root>=0 && (root==placed[10].toInt() || root==placed[11].toInt())) joins=true;
                    }
                }
                ++opportunities;
                connected+=joins;
            }
        }
        qInfo()<<"Funkenhain connected bot placements"<<connected<<"/"<<opportunities;
        QVERIFY(connected*100>=opportunities*50);
    }

    void funkenhainSeedsAreRepeatableAndVaried() {
        QSet<QByteArray> maps;
        for(quint32 seed=1;seed<=12;++seed) {
            QByteArray first;
            for(int run=0;run<2;++run) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Owner",m.now++,123456,{{"game","funken"},{"capacity",4},{"teams",4}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(0,"launch").accepted);
                const auto data=m.view()["data"].toObject();
                const auto map=QJsonDocument(data).toJson(QJsonDocument::Compact);
                if(run) QCOMPARE(map,first); else first=map;
                QVERIFY(ChannelGame::validView(m.view()));
            }
            maps.insert(first);
        }
        QVERIFY(maps.size()>=8);
    }

    void elementsLastFighterBehindOwnCoreAndTrapCannotAttack_data() {
        QTest::addColumn<bool>("trapWins");
        QTest::newRow("captured-fighter") << false;
        QTest::newRow("trap-wins-last-battle") << true;
    }

    void elementsLastFighterBehindOwnCoreAndTrapCannotAttack() {
        QFETCH(bool,trapWins);
        Match m(1);
        QVERIFY(m.prepare(36,28,0,1));
        const auto clash=[&](int side,int from,int to) {
            if(!m.move(side,from,to)) return false;
            if(!m.act(0,"choose",{{"choice","fire"}}).accepted) return false;
            return m.view()["phase"]!="duel" || m.act(1,"choose",{{"choice","water"}}).accepted;
        };
        // Corner 35 is sealed by core 36 and trap 28. A single water fighter
        // clears the remaining two ranks by taking each advancing opponent.
        if(m.view()["turn"]==owner) {
            QVERIFY(m.move(0,29,22));
            QVERIFY(m.move(1,8,15));
            QVERIFY(clash(0,22,15));
            QVERIFY(m.move(1,15,22));
        } else {
            QVERIFY(m.move(1,8,15));
            QVERIFY(m.move(0,29,22));
            QVERIFY(clash(1,15,22));
        }
        int attacker=22, gap=29;
        for(int next:{30,31,32,33,34,41,40,39,38}) {
            QVERIFY(m.move(0,next,gap));
            QVERIFY(clash(1,attacker,gap));
            attacker=gap;
            gap=next;
        }
        QVERIFY(m.move(0,37,38));
        if(trapWins) {
            // The last free fighter attacks and loses. The opponent then
            // steps on the trap just before the blocked player's turn.
            QVERIFY(m.move(1,7,14));
            QVERIFY(m.move(0,38,31));
            QVERIFY(m.move(1,14,21));
            QVERIFY(m.move(0,31,38));
            QVERIFY(m.move(1,13,20));
            QVERIFY(clash(0,38,39));
            QVERIFY(m.move(1,21,28));
            QCOMPARE(m.view()["lastBattle"].toObject()["winner"],owner);
        } else {
            QVERIFY(clash(1,39,38));
        }
        const auto board=m.board();
        QCOMPARE(board[35].toObject()["kind"],"neutral");
        QCOMPARE(board[36].toObject()["kind"],"core");
        QCOMPARE(board[28].toObject()["kind"],"trap");
        QVERIFY(!m.move(0,35,28) && !m.move(0,35,36));
        QCOMPARE(m.view()["phase"],"finished");
        QCOMPARE(m.view()["winner"],guest);
        for (const auto& viewer : {owner,guest,observer}) QVERIFY(ChannelGame::validView(m.view(viewer)));
        const auto results=m.view(guest)["players"].toArray();
        QCOMPARE(results[1].toObject()["defeated"].toInt(),11);
        QVERIFY(results[0].toObject()["moves"].toInt()>=11);
        QCOMPARE(results[0].toObject()["defeated"].toInt(),int(trapWins));
        const auto publicBoard=m.view(guest)["board"].toArray();
        for(int cell : {35,36}) QCOMPARE(publicBoard[cell].toObject()["kind"],"hidden");
        QCOMPARE(publicBoard[28].toObject()["kind"],trapWins ? "trap" : "hidden");
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void teamVoiceUsesLobbyAssignmentsAndIgnoresBotSeats() {
        for (const auto& game : Arcade::protocols().keys()) {
            Match m(21);
            const int teams = Arcade::teamCount(game, 4);
            QVERIFY2(m.game.start(owner, "Host", 0, 100, {{"game",game},{"capacity",4},{"teams",teams}}),qPrintable(game));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            if (game == "neon") {
                QVERIFY(m.act(0,"team",{{"slot",1}}).accepted);
            } else {
                QVERIFY(m.game.act(m.id, 1, observer, "Third", "join", {}, m.now++).accepted);
            }
            QVERIFY(!m.view().contains("teamVoice"));
            QVERIFY(m.act(0,"launch").accepted);
            QCOMPARE(m.view(guest)["teamVoice"].toBool(), teams < 4);
            QVERIFY2(ChannelGame::validView(m.view(guest)),qPrintable(game));
        }
    }

    void cloudShowsOnlyActualDamageTransfers() {
        Arcade a;
        a.game="cloud";
        QVERIFY(a.arrangeSeats(2,2));
        a.launch(2,73);
        auto& board=std::get<Arcade::Cloud>(a.board);
        board.fighting=true;
        board.units={{0,0,2,490,13,9,0,0},{0,0,0,460,8,9,1,1},{1,0,1,451,8,0,2,0}};
        QVERIFY(a.view(0)["blocks"].toArray().isEmpty());
        a.tick();
        QCOMPARE(a.view(0)["blocks"].toArray(),QJsonArray({1})); // guard 0, protected 1
        QCOMPARE(a.view(1)["blocks"],a.view(0)["blocks"]);
        QCOMPARE(a.view(1)["strikes"].toArray(),QJsonArray({2*64+1}));
        a.tick();
        QVERIFY(!a.view(0).contains("strikes"));
        QVERIFY(a.view(0)["blocks"].toArray().isEmpty());
    }

    void cloudMirrorsKeepPlayingWhileBothCastlesStand() {
        for (int kind = 0; kind < 3; ++kind) {
            Arcade a;
            a.game = "cloud";
            QVERIFY(a.arrangeSeats(2, 2));
            a.launch(2, 73);
            for (int wave = 0; wave < 3 && !a.finished; ++wave) {
                for (int seat = 0; seat < 2; ++seat)
                    for (int slot = 0; slot < 4; ++slot)
                        QVERIFY(a.act(seat, {{"op","place"},{"lane",slot/2},{"slot",slot%2},{"kind",kind}}));
                for (int step = 0; step < 500 && a.pending(); ++step) a.tick();
            }
            QVERIFY(!a.finished);
            QCOMPARE(a.winner, -1);
            const auto lives = a.view(0)["lives"].toArray();
            QVERIFY(lives[0].toInt() > 0 && lives[1].toInt() > 0);
            QCOMPARE(a.view(0)["wave"].toInt(), 4);
        }
    }

    void largeTeamsHavePlayableBoardsAndPrivateViews() {
        for (const auto& game : QStringList{"forest","storm","frontier"}) {
            for (const int count : {10,12}) {
                Arcade a;
                a.game = game;
                QVERIFY2(a.arrangeSeats(count, game == "forest" ? 4 : 2), qPrintable(game));
                a.launch(1, 21);
                a.substitutes.insert(0,"host");
                if (game == "forest") std::get<ForestDefense>(a.board).control(0,true);
                for (int i=0; i<640 && !a.finished; ++i) {
                    a.tick();
                    if (i%50 == 0) {
                        auto state=a.view(0);
                        QVERIFY(!state.isEmpty());
                        if (game == "forest") QVERIFY(ForestDefense::valid(state,count));
                        if (game == "frontier") {
                            QCOMPARE(state["homes"].toArray().size(), count);
                            QSet<int> homes;
                            for (auto home : state["homes"].toArray()) homes.insert(home.toInt());
                            QCOMPARE(homes.size(),count);
                            QVERIFY(Frontier::valid(state,count,a.finished));
                        }
                    }
                }
            }
        }
    }

    void relicEscortsSaveTransformationManaOnAnOpenBoard() {
        for (int seed = 1; seed <= 32; ++seed) {
            Arcade game;
            game.game = "relic";
            QVERIFY(game.arrangeSeats(4, 2));
            game.launch(1, seed);
            game.substitutes.insert(0, "user");
            const auto start = game.view(0)["units"].toArray();
            QVERIFY(game.tick());
            const auto after = game.view(0);
            QCOMPARE(after["moves"].toInt(), 1);
            // No escort can engage an enemy or reach the relic on this opening.
            const auto positions = after["units"].toArray();
            for (int i = 0; i < 3; ++i)
                QCOMPARE(positions[i].toArray()[1].toInt(), start[i].toArray()[1].toInt());
        }
    }

    void relicEscortsKeepTheirElementWhenAlliesCarryAndNoDuelOccurs() {
        int escorts = 0;
        for (int seed = 1; seed <= 12; ++seed) {
            Arcade game;
            game.game = "relic";
            QVERIFY(game.arrangeSeats(8, 4));
            game.launch(1, seed);
            // The local player stays near home. Watch the other pairs escort their carriers.
            while (!game.finished && game.clock < 110) {
                const auto before = game.view(0);
                const int seat = before["turn"].toInt();
                if (seat == 0) {
                    bool moved = false;
                    for (int unit = 0; unit < 3 && !moved; ++unit)
                        for (int cell = 80; cell >= 0 && !moved; --cell)
                            moved = game.act(0, {{"op","move"},{"unit",unit},{"to",cell}});
                    QVERIFY(moved);
                    continue;
                }
                QVERIFY(game.tick());
                const int carrier = before["carrier"].toInt();
                if (carrier < 0 || game.sides[seat] != game.sides[carrier / 3]) continue;
                const auto after = game.view(0);
                if (before["duels"] != after["duels"]) continue;
                ++escorts;
                for (int i = 3 * seat; i < 3 * seat + 3; ++i)
                    QCOMPARE(after["units"].toArray()[i].toArray()[1], before["units"].toArray()[i].toArray()[1]);
            }
        }
        QVERIFY(escorts > 0);
    }

    void relicEightBotsMakeProgressInsteadOfRepeatingHandoffs() {
        int draws = 0, completed = 0;
        for (int seed = 1; seed <= 128; ++seed) {
            Arcade a;
            a.game = "relic";
            QVERIFY(a.arrangeSeats(8, 4));
            a.launch(0, seed);
            while (!a.finished && a.clock < 300) a.tick();
            QVERIFY(a.finished);
            if (a.winner < 0) ++draws;
            if (a.winner >= 0) {
                int deliveries = 0;
                for (int i=0;i<a.capacity;++i)
                    if (a.sides[i] == a.sides[a.winner]) deliveries += a.scores[i];
                if (deliveries == 2) ++completed;
            }
        }
        qInfo("128 relic races, %d completed by delivery, %d draws",completed,draws);
        QVERIFY(completed >= 96);
        // Most four-team matches should have a clear winner, even though
        // multiple teams can deliver once and tie at the move limit.
        QVERIFY2(draws * 3 <= 128, qPrintable(QString("Draws: %1/128").arg(draws)));
    }

    void islandsBotsResolveContestedFronts_data() {
        QTest::addColumn<int>("seats");
        QTest::addColumn<int>("seed");
        for (int seed : {301, 309, 774, 785, 892, 913, 938})
            QTest::addRow("duel-%d", seed) << 2 << seed;
        for (int seed : {382, 673, 707, 766, 772, 794, 905, 986})
            QTest::addRow("four-%d", seed) << 4 << seed;
        // The central harbour is in range of many lighthouses. Squads must
        // change targets rather than trading this one island indefinitely.
        for (int seed : {6,8,23,26,93})
            QTest::addRow("eight-%d", seed) << 8 << seed;
    }

    void islandsBotsResolveContestedFronts() {
        QFETCH(int, seats);
        QFETCH(int, seed);
        Arcade a;
        a.game = "islands";
        QVERIFY(a.arrangeSeats(seats, seats));
        a.launch(0, seed);
        while (!a.finished && a.clock < 12000) a.tick();
        QVERIFY(a.finished && a.winner >= 0);
        QCOMPARE(a.scores[a.winner], 4 * seats + 1);
    }

    void fullLobbyKeepsCompactBotNamesDistinct() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Cosmic Duck", 0, 500,
                             {{"game","trail"},{"capacity",16},{"teams",Arcade::teamCount("trail",16)}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        const auto players = m.view()["players"].toArray();
        QCOMPARE(players.size(), 16);
        QSet<QString> names;
        for (const auto& seat : players) {
            const QString name = seat.toObject()["name"].toString().section(' ', -1);
            QVERIFY2(!names.contains(name), qPrintable(name));
            names.insert(name);
        }
    }

    void soloLaunchFillsVacanciesWithoutOpeningTeamChatOrRejoin_data() { arcadeRosterCases(); }
    void soloLaunchFillsVacanciesWithoutOpeningTeamChatOrRejoin() {
        QFETCH(QString,mode);
        QFETCH(QString,variant);
        QFETCH(int,seats);
        QFETCH(int,teams);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500,
                             {{"game",mode},{"capacity",seats},{"teams",teams},{"mode",variant}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        const auto playing = m.view();
        QVERIFY(ChannelGame::validView(playing));
        QVERIFY(!playing["teamVoice"].toBool());
        const auto players = playing["players"].toArray();
        QCOMPARE(players.size(), seats);
        for (const auto& seat : players)
            QCOMPARE(seat.toObject()["computer"].toBool(), seat.toObject()["id"].toString() != owner);
        QVERIFY(!m.game.resume(observer));
        QVERIFY(!m.act(1, "join").accepted);
        QCOMPARE(m.view(), playing);
    }

    void fullLobbyKeepsEverySeatAndRejectsLateJoiners_data() { arcadeRosterCases(); }
    void fullLobbyKeepsEverySeatAndRejectsLateJoiners() {
        QFETCH(QString,mode);
        QFETCH(QString,variant);
        QFETCH(int,seats);
        QFETCH(int,teams);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500,
                             {{"game",mode},{"capacity",seats},{"teams",teams},{"mode",variant}}));
        m.id = m.view()["id"].toString();
        QStringList ids{owner};
        for (int i = 1; i < seats; ++i) {
            ids.append(QString::number(i, 16).rightJustified(64, '0'));
            QVERIFY(m.game.act(m.id, m.view()["round"].toInt(), ids.last(), QString::number(i),
                               "join", {}, m.now++).accepted);
        }
        const auto refuseExtraSeat = [&] {
            const auto before = m.view();
            QVERIFY(!m.game.act(m.id, before["round"].toInt(), observer, "Late", "join", {}, m.now++).accepted);
            QCOMPARE(m.view(), before);
        };
        refuseExtraSeat();
        QVERIFY(m.act(0, "launch").accepted);
        refuseExtraSeat();
        for (const auto& id : ids) {
            QVERIFY(m.game.contains(id));
            const auto state = m.view(id);
            QVERIFY(ChannelGame::validView(state));
            QCOMPARE(state["players"].toArray().size(), seats);
            const auto data = state["data"].toObject();
            if (mode == "islands") QCOMPARE(data["ports"].toArray().size(), 4 * seats + 1);
            if (mode == "loot") QCOMPARE(data["boxes"].toArray().size(), 6 + 2 * seats);
            if (mode == "word" || mode == "draw") QCOMPARE(data["total"].toInt(), seats);
        }
        const auto play = [&](int seat, const QJsonObject& input) {
            return m.game.act(m.id, m.view(ids[seat])["round"].toInt(), ids[seat], "Player",
                              "play", input, m.now++).accepted;
        };
        if (mode == "islands") {
            const auto goals = m.view()["data"].toObject()["ports"].toArray()[0].toArray()[5].toArray();
            QVERIFY(!goals.isEmpty());
            QVERIFY(play(0, {{"op","route"},{"from",0},{"to",goals[0]}}));
        } else if (mode == "loot") {
            for (int i = 0; i < seats; ++i)
                QVERIFY(play(i, {{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
            for (int i = 0; i < seats; ++i)
                QVERIFY(play(i, {{"op","place"},{"box",i}}));
        } else if (mode == "draw" || mode == "word") {
            const int author = m.view()["data"].toObject()["author"].toInt();
            QVERIFY(play(author, {{"op","select"},{"index",0}}));
            const auto answer = m.view(ids[author])["data"].toObject()["mask"].toString();
            QVERIFY(!answer.isEmpty());
            const auto guess = [&](int seat) { return play(seat, {{"op","guess"},{"text",answer}}); };
            if (mode == "draw" && variant != "relay") {
                for (int i = 0; i < seats; ++i)
                    if (i != author) QVERIFY(guess(i));
            } else {
                const int reader = m.view()["data"].toObject()["turn"].toInt();
                if (variant == "relay") {
                    QVERIFY(!guess(reader));
                    QVERIFY(play(author, {{"op","ink"},{"points",QJsonArray{-1,23}}}));
                }
                QVERIFY(guess(reader));
            }
        }
        QVERIFY(m.game.end("disconnected", ids.last()));
        QVERIFY(m.game.resume(ids.last()));
        QVERIFY(ChannelGame::validView(m.view(ids.last())));
    }

    void voiceScopeFollowsHumanSeatsFromLaunchUntilResults() {
        for (int humans : {1, 2, 3}) {
            Match m(32);
            QVERIFY(m.game.start(owner, "Host", 0, 100, {{"game","cloud"},{"capacity",4},{"teams",2}}));
            m.id = m.view()["id"].toString();
            if (humans >= 2) QVERIFY(m.act(1,"join").accepted);
            if (humans == 3) QVERIFY(m.game.act(m.id, 1, observer, "Ally", "join", {}, m.now++).accepted);
            QVERIFY(!m.view().contains("teamVoice"));
            QVERIFY(m.act(0,"launch").accepted);
            QCOMPARE(m.view()["teamVoice"].toBool(), humans == 3);
            QVERIFY(ChannelGame::validView(m.view()));
            if (humans == 3) {
                QVERIFY(m.game.end("disconnected",observer));
                QVERIFY(m.view()["teamVoice"].toBool());
                QVERIFY(m.game.resume(observer));
                QVERIFY(m.view(observer)["teamVoice"].toBool());
                auto legacy = m.view();
                legacy.remove("teamVoice");
                QVERIFY(ChannelGame::validView(legacy));
                legacy.insert("teamVoice", "true");
                QVERIFY(!ChannelGame::validView(legacy));
            }
            QVERIFY(m.game.end("cancelled"));
            QVERIFY(!m.view().contains("teamVoice"));
        }
    }

    void arcadeViewAcceptsOptionalFieldsButRequiresValidTeamAssignments_data() { arcadeRosterCases(); }
    void arcadeViewAcceptsOptionalFieldsButRequiresValidTeamAssignments() {
        QFETCH(QString,mode);
        QFETCH(QString,variant);
        QFETCH(int,seats);
        QFETCH(int,teams);
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 100,
                             {{"game",mode},{"capacity",seats},{"teams",teams},{"mode",variant}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        const auto lobby=m.view(guest);
        QVERIFY(m.act(0,"launch").accepted);
        for (auto state : {lobby,m.view(guest)}) {
            QVERIFY(ChannelGame::validView(state));
            state.insert("future",QJsonObject{{"icons",QJsonArray{2,4}}});
            auto roster=state["players"].toArray();
            auto player=roster[1].toObject();
            player.insert("future",true);
            roster[1]=player;
            state.insert("players",roster);
            // Empty game payloads are reserved for lobbies and the separate Elements board.
            auto data=state["data"].toObject();
            if (!data.isEmpty()) {
                data.insert("future",42);
                state.insert("data",data);
            }
            QVERIFY(ChannelGame::validView(state));
            player.insert("team",teams);
            roster[1]=player;
            state.insert("players",roster);
            QVERIFY(!ChannelGame::validView(state));
        }
    }

    void neonRejoiningRequiresFreshMovement_data() {
        QTest::addColumn<int>("botSteps");
        QTest::newRow("before-next-step") << 0;
        QTest::newRow("after-substitute-moves") << 1;
    }
    void neonRejoiningRequiresFreshMovement() {
        QFETCH(int,botSteps);
        Match m(32);
        QVERIFY(m.launchPair("neon"));
        const auto pilot=[&]{ return m.view(guest)["data"].toObject()["pilots"].toArray().at(1).toArray(); };
        const auto walk=[&]{
            return m.act(1,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",pilot().at(2)}},
                         m.view(guest)["round"].toInt()).accepted;
        };
        QVERIFY(walk());
        QVERIFY(m.game.end("disconnected",guest));
        for (int step=0;step<botSteps;++step) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(m.game.resume(guest));
        const auto arrival=pilot();
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(pilot().at(0),arrival.at(0));
        QCOMPARE(pilot().at(1),arrival.at(1));
        QVERIFY(walk());
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(pilot().at(0)!=arrival.at(0) || pilot().at(1)!=arrival.at(1));
    }

    void delayedControlsCannotExposeANewLife() {
        Match m(32);
        QVERIFY(m.game.start(owner,"Host",0,100,{{"game","neon"},{"capacity",2},{"teams",2},
                                                {"mode","control"},{"duration",120}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto pilot=[&](int i) {
            return m.view(i ? guest : owner)["data"].toObject()["pilots"].toArray().at(i).toArray();
        };
        // Step out from both pads into the open lane.
        for (int tick=0;tick<=10;++tick) {
            for (int i=0;i<2;++i) {
                const double angle=pilot(i)[0].toDouble()>13.5 ? std::numbers::pi : 0.;
                QVERIFY(m.act(i,"play",{{"op","walk"},{"angle",angle},{"x",tick<10 ? 1 : 0},{"y",0}},
                              m.view(i ? guest : owner)["round"].toInt()).accepted);
            }
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        const int before=m.view(guest)["round"].toInt();
        const QJsonObject shot{{"op","pulse"},{"angle",pilot(0)[2]}};
        for (int hit=0;hit<3;++hit) {
            if (hit) for (int t=0;t<5;++t) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(m.act(0,"play",shot).accepted);
        }
        const auto spawn=pilot(1);
        QCOMPARE(spawn[4],1);
        const QJsonObject walk{{"op","walk"},{"angle",spawn[2]},{"x",0},{"y",1}};
        QVERIFY(!m.act(1,"play",walk,before).accepted);
        QVERIFY(!m.act(1,"play",shot,before).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(pilot(1)[0],spawn[0]);
        QCOMPARE(pilot(1)[1],spawn[1]);
        QCOMPARE(pilot(1)[5],spawn[5]);
        QVERIFY(m.act(1,"play",walk,m.view(guest)["round"].toInt()).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(pilot(1)[0]!=spawn[0] || pilot(1)[1]!=spawn[1]);
    }

    void steeringBurstMustComeFromTheCurrentConnection_data() {
        QTest::addColumn<QString>("mode");
        QTest::newRow("neon") << QString("neon");
        QTest::newRow("trail") << QString("trail");
    }
    void steeringBurstMustComeFromTheCurrentConnection() {
        QFETCH(QString,mode);
        Match m(32);
        QVERIFY(m.launchPair(mode));
        const auto turn=[&]{ return m.view(guest)["round"].toInt(); };
        const auto steer=[&](int round, double angle) {
            QJsonObject input{{"op","steer"},{"angle",angle}};
            if (mode=="neon") input={{"op","walk"},{"angle",angle},{"x",0},{"y",1}};
            return m.act(1,"play",input,round).accepted;
        };
        for (int visit=0;visit<2;++visit) {
            const int previous=turn();
            QVERIFY(m.game.end("disconnected",guest));
            QVERIFY(m.game.resume(guest));
            const int current=turn();
            QVERIFY(!steer(previous,1.3));
            QCOMPARE(turn(),current);
            // Consecutive commands issued against the same fresh snapshot still work.
            QVERIFY(steer(current,0.5));
            QVERIFY(steer(current,0.8));
        }
    }

    void arcadeDisconnectedSeatKeepsPlayingAndRejectsLateInputs_data() { arcadeRosterCases(); }
    void arcadeDisconnectedSeatKeepsPlayingAndRejectsLateInputs() {
        QFETCH(QString,mode);
        QFETCH(QString,variant);
        QFETCH(int,seats);
        QFETCH(int,teams);
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 100,
                             {{"game",mode},{"capacity",seats},{"teams",teams},{"mode",variant}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QCOMPARE(m.view()["players"].toArray().size(),seats);
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY2(m.game.active(),qPrintable(mode));
        QVERIFY(!m.game.contains(guest));
        QVERIFY(m.view()["players"].toArray()[1].toObject()["computer"].toBool());
        QVERIFY2(ChannelGame::validView(m.view()),qPrintable(mode));
        QVERIFY(!m.act(1,"leave").accepted);
        if (mode=="forest") {
            QVERIFY(m.act(0,"play",{{"op","ready"}}).accepted);
            QVERIFY(m.game.computerPending());
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(m.view()["data"].toObject()["phase"]=="fight");
        }
        if (mode=="loot") QVERIFY(m.view()["data"].toObject()["ready"].toArray()[1].toBool());
        QVERIFY(!m.game.resume(observer));
        QVERIFY(m.game.resume(guest));
        QVERIFY(!m.game.resume(guest));
        QVERIFY(m.game.contains(guest));
        QVERIFY(ChannelGame::validView(m.view(guest)));
        QVERIFY(m.game.end("left",guest));
        QVERIFY(!m.game.resume(guest));
        QVERIFY(m.game.end("left",owner));
        QVERIFY(!m.game.active());
    }

    void arcadeStopsSimulationUntilAHumanReturns() {
        for (const auto& mode : Arcade::protocols().keys()) {
            Match m(32);
            QVERIFY(m.game.start(owner, "Host", 0, 100, {{"game",mode},{"capacity",2},{"teams",Arcade::teamCount(mode,2)}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.game.end("disconnected", owner));
            QVERIFY(m.game.end("disconnected", guest));
            QVERIFY2(m.game.active(), qPrintable(mode));
            QVERIFY(!m.game.computerPending());
            QVERIFY(!m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.resume(observer));
            QVERIFY(m.game.resume(owner));
            QVERIFY2(ChannelGame::validView(m.view()), qPrintable(mode));
            QVERIFY(m.game.resume(guest));
            QVERIFY2(ChannelGame::validView(m.view(guest)), qPrintable(mode));
        }
    }

    void stormRoutesAreSeededSharedAndValidated() {
        QSet<int> layouts;
        for (int seed = 0; seed < 32; ++seed) {
            int layout = -1;
            for (int run = 0; run < 2; ++run) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
                m.id = m.view()["id"].toString();
                QVERIFY(m.act(1,"join").accepted);
                QVERIFY(m.act(0,"launch").accepted);
                auto state = m.view();
                auto data = state["data"].toObject();
                const int crossing = data["crossing"].toInt(-1), links = data["links"].toInt(-1);
                QVERIFY(crossing == 0 || crossing == 1);
                QVERIFY(links >= 1 && links <= 3);
                QCOMPARE(data, m.view(guest)["data"].toObject());
                if (run) QCOMPARE(crossing * 4 + links, layout);
                layout = crossing * 4 + links;
                layouts.insert(layout);
                for (auto bad : {QJsonObject{{"crossing",2}}, QJsonObject{{"links",0}}, QJsonObject{{"links",4}}}) {
                    auto invalid = data;
                    invalid.insert(bad.begin().key(), bad.begin().value());
                    state["data"] = invalid;
                    QVERIFY(!ChannelGame::validView(state));
                }
            }
        }
        QCOMPARE(layouts.size(), 6);
    }

    void stormCountersWinAnUnsupportedDuelOnNeutralGround_data() {
        QTest::addColumn<int>("seed");
        for (int seed=0; seed<64; ++seed) QTest::newRow(qPrintable(QString::number(seed))) << seed;
    }

    void stormCountersWinAnUnsupportedDuelOnNeutralGround() {
        QFETCH(int, seed);
        for (int kind = 0; kind < 3; ++kind) {
            for (int side : {0, 1}) {
                Match m(seed);
                QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","storm"},{"capacity",2},{"teams",2}}));
                m.id = m.view()["id"].toString();
                QVERIFY(m.act(1,"join").accepted);
                QVERIFY(m.act(0,"launch").accepted);
                const auto terrain = m.view()["data"].toObject()["terrain"].toArray().toVariantList();
                const int lane = terrain.indexOf((kind + 2) % 3);
                for (int player : {0, 1}) {
                    const int round = m.view(player ? guest : owner)["round"].toInt();
                    const int type = player == side ? kind : (kind + 1) % 3;
                    QVERIFY(m.act(player, "play", {{"op","deploy"},{"kind",type},{"lane",lane}}, round).accepted);
                }
                for (int i = 0; i < 46; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                const auto units = m.view()["data"].toObject()["units"].toArray();
                QCOMPARE(units.size(), 1);
                QCOMPARE(units.first().toArray()[3].toInt(), kind);
                QCOMPARE(units.first().toArray()[1].toInt(), side);
            }
        }
    }

    void stormHeldIslandsOnlySupportLinkedDuels() {
        bool sawLinked = false, sawGap = false;
        for (int seed = 0; seed < 12; ++seed) {
            for (int side : {0, 1}) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
                m.id = m.view()["id"].toString();
                QVERIFY(m.act(1,"join").accepted);
                QVERIFY(m.act(0,"launch").accepted);
                const int links = m.view()["data"].toObject()["links"].toInt();
                const int flank = seed % 2 ? 0 : 2;
                const bool linked = links & (flank == 0 ? 1 : 2);
                sawLinked |= linked;
                sawGap |= !linked;
                QVERIFY(m.act(side,"play",{{"op","deploy"},{"kind",1},{"lane",flank}}).accepted);
                for (int player : {0, 1}) {
                    const auto round = m.view(player ? guest : owner)["round"].toInt();
                    QVERIFY(m.act(player,"play",{{"op","deploy"},{"kind",0},{"lane",1}},round).accepted);
                }
                for (int i = 0; i < 18; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                const auto data = m.view()["data"].toObject();
                const auto units = data["units"].toArray();
                const int terrainBonus = data["terrain"].toArray()[1].toInt() == 0 ? 1 : 0;
                QCOMPARE(units.size(), 3);
                QCOMPARE(data["control"].toArray()[flank].toInt(), side);
                QVERIFY(qAbs(units[1+side].toArray()[5].toInt() - (11 - terrainBonus)) <= 1);
                QVERIFY(qAbs(units[2-side].toArray()[5].toInt() - (11 - terrainBonus - int(linked))) <= 1);
                QCOMPARE(data["links"].toInt(), links);
                QVERIFY(ChannelGame::validView(m.view()));
            }
        }
        QVERIFY(sawLinked && sawGap);
    }

    void stormReinforcementsQueueBehindTheirLeader() {
        Match m(32);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        for (auto k : {0,1}) QVERIFY(m.act(0,"play",{{"op","deploy"},{"kind",k},{"lane",1}}).accepted);
        for (int i=0;i<20;++i) {
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto units=m.view()["data"].toObject()["units"].toArray();
            QCOMPARE(units.size(),2);
            const int lead=units[0].toArray()[4].toInt(), behind=units[1].toArray()[4].toInt();
            QVERIFY(behind<=std::max(0,lead-39));
        }
    }

    void blackoutAmmunitionDoesNotRegenerateWithoutSupplies() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        for (int shot=0;shot<8;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
            for (int tick=0;tick<5;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],0);
        for (int tick=0;tick<20;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],0);
        QVERIFY(!m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
        QVERIFY(!m.view()["data"].toObject()["gems"].toArray().isEmpty());
    }

    void blackoutSuppliesRefillAndOptionalObjectiveScores() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        // This scenario isolates the supply cooldown. Let each shot die
        // down instead of calling a squad of drones onto the supply crate.
        for (int shot=0;shot<8;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
            for (int tick=0;tick<31;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(m.view()["data"].toObject()["drones"].toArray().isEmpty());
        const auto supply=m.view()["data"].toObject()["supply"].toArray()[0].toArray();
        QVERIFY(walkBlackoutTo(m,{supply[0].toDouble(),supply[1].toDouble()}));
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],8);
        QVERIFY(m.view()["data"].toObject()["supply"].toArray()[0].toArray()[2].toInt()>0);
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",0}}).accepted);
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
        const int remaining=m.view()["data"].toObject()["supply"].toArray()[0].toArray()[2].toInt();
        for (int tick=1;tick<remaining;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],7);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],8);
        const auto side=m.view()["data"].toObject()["side"].toArray();
        const int score=m.view()["players"].toArray()[0].toObject()["score"].toInt();
        QVERIFY(walkBlackoutTo(m,{side[0].toDouble(),side[1].toDouble()}));
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(!m.view()["data"].toObject()["side"].toArray()[2].toBool());
        QCOMPARE(m.view()["players"].toArray()[0].toObject()["score"].toInt(),score+10);
    }

    void blackoutOrderedAndSabotageContractsResolveDifferently() {
        for (int kind : {3,4}) {
            bool seen=false;
            for (int seed=1;seed<=64 && !seen;++seed) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(0,"launch").accepted);
                if (m.view()["data"].toObject()["contract"].toArray()[6]!=kind) continue;
                for (int tick=0;tick<2000 && m.game.active();++tick) {
                    const auto before=m.view()["data"].toObject();
                    if (before["cargo"].toInt()>0) break;
                    QVERIFY(leadBlackout(m,before));
                    QVERIFY(m.game.advanceComputer(m.now++).accepted);
                    const auto after=m.view()["data"].toObject();
                    if (after["cargo"].toInt()==0) continue;
                    const auto stations=after["stations"].toArray();
                    if (kind==3) QCOMPARE(stations[0].toArray()[2],-1);
                    else {
                        for (const auto& value:stations) {
                            const auto st=value.toArray();
                            if (st[2]!=-1) continue;
                            bool distant=true;
                            for (const auto& player:after["pilots"].toArray()) {
                                const auto p=player.toArray();
                                distant &= std::hypot(st[0].toDouble()-p[0].toDouble(),st[1].toDouble()-p[1].toDouble())>1.2;
                            }
                            seen |= distant;
                        }
                    }
                    if (kind==3) seen=true;
                    break;
                }
            }
            QVERIFY2(seen,qPrintable(QString("Contract %1 never showed its distinct behavior").arg(kind)));
        }
    }

    void blackoutContractsIncludeOptionalRewardsAndNewObjectives() {
        QSet<int> kinds;
        for (int seed=1;seed<=64;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view();
            const auto data=view["data"].toObject();
            kinds.insert(data["contract"].toArray()[6].toInt());
            const auto side=data["side"].toArray();
            QCOMPARE(side.size(),4);
            QVERIFY(side[2].toBool()); QVERIFY(side[3].toInt()>0);
            QVERIFY(ChannelGame::validView(view));
        }
        for (int kind=0;kind<6;++kind) QVERIFY(kinds.contains(kind));
    }

    void blackoutAcceptsPublishedMissionLengthsAndValidatesSectorProgress() {
        QCOMPARE(Arcade::durations("evac"),QJsonArray({600,1200,1800}));
        for (int seconds : {600,1200,1800}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1},{"duration",seconds}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view();
            const auto contract=view["data"].toObject()["contract"].toArray();
            QCOMPARE(contract.size(),9);
            QCOMPARE(contract[0],1);
            QCOMPARE(contract[1],seconds/120);
            QCOMPARE(contract[2],0);
            QVERIFY(contract[6].toInt()>=0 && contract[6].toInt()<=5);
            QVERIFY(ChannelGame::validView(view));
            auto invalid=view;
            auto changed=view["data"].toObject();
            auto corrupted=contract;
            corrupted[0]=0; changed.insert("contract",corrupted); invalid.insert("data",changed);
            QVERIFY(!ChannelGame::validView(invalid));
            corrupted=contract; corrupted[3]=1; changed.insert("contract",corrupted); invalid.insert("data",changed);
            QVERIFY(!ChannelGame::validView(invalid));
            corrupted=contract; corrupted[5]=0; changed.insert("contract",corrupted); invalid.insert("data",changed);
            QVERIFY(!ChannelGame::validView(invalid));
        }
    }

    void blackoutCampaignCompletesVariedSectors() {
        for (int seats : {2,16}) for (int duration : {600,1200,1800}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1},{"duration",duration}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QSet<int> kinds, phases;
            QSet<QString> layouts;
            bool threatened=false, escorted=false, transported=false;
            int previousSector=0, previousKind=-1;
            QSet<int> firstThree;
            for (int tick=0;tick<duration*10 && m.game.active();++tick) {
                const auto data=m.view()["data"].toObject();
                const auto contract=data["contract"].toArray();
                kinds.insert(contract[6].toInt()); phases.insert(contract[2].toInt());
                if (contract[0].toInt()!=previousSector) {
                    const int kind=contract[6].toInt();
                    if (previousSector) {
                        QVERIFY(kind!=previousKind);
                        QVERIFY(!data.contains("alarm"));
                        QVERIFY(!data.contains("wards"));
                        for (const auto& value:data["pilots"].toArray()) {
                            const auto pilot=value.toArray();
                            QCOMPARE(pilot[3],3);
                            QVERIFY(pilot[5].toInt()>=0 && pilot[5].toInt()<=8);
                            QCOMPARE(pilot[8],0); QCOMPARE(pilot[9],0);
                        }
                    }
                    previousSector=contract[0].toInt(); previousKind=kind;
                    if (previousSector<=3) firstThree.insert(kind);
                }
                if (tick%25==0) QVERIFY(ChannelGame::validView(m.view()));
                if (contract[2].toInt()==2 && data["stations"].toArray()[0].toArray()[2].toInt()>0) threatened=true;
                if (contract[6].toInt()==5 && contract[2].toInt()==4) transported=true;
                if (contract[6].toInt()==5 && contract[2].toInt()==3) {
                    QCOMPARE(contract[5],-1); QCOMPARE(contract[7],-1); QCOMPARE(contract[8],-1);
                }
                const int carrier=contract[5].toInt(-1);
                if (carrier>=0) {
                    const auto pilot=data["pilots"].toArray()[carrier].toArray();
                    QCOMPARE(contract[7],pilot[0]); QCOMPARE(contract[8],pilot[1]);
                    escorted=true;
                }
                layouts.insert(QString::fromUtf8(QJsonDocument(data["map"].toArray()).toJson(QJsonDocument::Compact)));
                if (data.contains("keySite") || data["cargo"]==0) QVERIFY(breachBlackout(m,data));
                else if (data["cargo"]==data["goal"]) {
                    const auto p=data["pilots"].toArray()[0].toArray(), goal=data["objective"].toArray();
                    if (std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble())>1)
                        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                }
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
            const auto view=m.view();
            const auto data=view["data"].toObject();
            QVERIFY2(view["winner"]==owner,qPrintable(QString("seats %1, duration %2, contract %3")
                .arg(seats).arg(duration).arg(QString::fromUtf8(QJsonDocument(data["contract"].toArray()).toJson(QJsonDocument::Compact)))));
            QCOMPARE(kinds.size(),std::min(6,duration/120));
            QCOMPARE(firstThree.size(),3);
            QVERIFY(phases.contains(0) && phases.contains(1) && phases.contains(2) && phases.contains(3));
            QVERIFY(layouts.size()>1);
            QVERIFY(threatened && escorted);
            if (kinds.contains(5)) QVERIFY(transported);
            QVERIFY(ChannelGame::validView(view));
            qInfo("Blackout %d seats, %d second limit: %d seconds",seats,duration,duration-data["seconds"].toInt());
        }
    }

    void blackoutShortCampaignAllowsTimeForHumanDecisions() {
        for (int seats : {2,16}) {
            int minimum=600, maximum=0;
            QSet<QString> sequences;
            for (int seed=1;seed<=8;++seed) {
                Match m(seed);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1},{"duration",600}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(0,"launch").accepted);
                int sector=0, phase=-1, pause=0, previousKind=-1;
                QSet<int> firstThree;
                QString sequence;
                for (int tick=0;tick<6000 && m.game.active();++tick) {
                    const auto data=m.view()["data"].toObject();
                    const auto contract=data["contract"].toArray(), p=data["pilots"].toArray()[0].toArray();
                    const auto goal=data["objective"].toArray();
                    if (sector!=contract[0].toInt()) {
                        sector=contract[0].toInt();
                        const int kind=contract[6].toInt();
                        if (previousKind>=0) QVERIFY(kind!=previousKind);
                        previousKind=kind; sequence+=QString::number(kind);
                        if (sector<=3) firstThree.insert(kind);
                        if (kind==0 || kind==2 || kind==5) {
                            const double x=contract[7].toDouble(), y=contract[8].toDouble();
                            QCOMPARE(data["map"].toArray()[int(y)].toString().at(int(x)),QChar('.'));
                            for (const auto& value:data["stations"].toArray()) {
                                const auto station=value.toArray();
                                QVERIFY(std::hypot(station[0].toDouble()-x,station[1].toDouble()-y)>=2);
                            }
                        }
                        phase=-1;
                    }
                    if (phase!=contract[2].toInt()) {
                        phase=contract[2].toInt(); pause=10;
                        if (p[3].toInt()>0) QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",p[2]}}).accepted);
                    }
                    if (pause) --pause;
                    else if (data.contains("keySite") || data["cargo"]==0) QVERIFY(breachBlackout(m,data));
                    else if (p[3].toInt()>0 && data["cargo"]==data["goal"] &&
                             std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble())>1)
                        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                    QVERIFY(m.game.advanceComputer(m.now++).accepted);
                }
                const auto view=m.view();
                const auto data=view["data"].toObject();
                QVERIFY2(view["winner"]==owner,qPrintable(QString("seats %1, seed %2, seconds left %3, contract %4")
                    .arg(seats).arg(seed).arg(data["seconds"].toInt())
                    .arg(QString::fromUtf8(QJsonDocument(data["contract"].toArray()).toJson(QJsonDocument::Compact)))));
                QCOMPARE(firstThree.size(),3);
                sequences.insert(sequence);
                const int elapsed=600-data["seconds"].toInt();
                minimum=std::min(minimum,elapsed); maximum=std::max(maximum,elapsed);
            }
            QVERIFY(sequences.size()>1);
            qInfo("Blackout %d seats, 600 second limit, eight seeds: %d–%d seconds",seats,minimum,maximum);
        }
    }

    void blackoutSectorTransitionKeepsCooldownAndClearsCombatEffects() {
        bool verified=false;
        for (int seed=1;seed<=20 && !verified;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1},{"duration",600}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"role",{{"role","scout"}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            if (m.view()["data"].toObject()["contract"].toArray()[6]!=0) continue;
            bool used=false;
            int energyAtExit=-1, lastInput=0;
            for (int tick=0;tick<6000 && m.game.active();++tick) {
                const auto data=m.view()["data"].toObject();
                const auto contract=data["contract"].toArray(), players=data["pilots"].toArray();
                if (contract[0].toInt()==2) {
                    if (!used) break;
                    QVERIFY(data["ability"].toArray()[0].toInt()>0);
                    QCOMPARE(players[0].toArray()[5],energyAtExit);
                    const QJsonObject step{{"op","walk"},{"angle",0},{"x",0},{"y",1}};
                    QVERIFY(!m.act(0,"play",step,lastInput).accepted);
                    QVERIFY(m.act(0,"play",step).accepted);
                    for (const auto& value:players) {
                        const auto p=value.toArray();
                        QCOMPARE(p[3],3); QVERIFY(p[5].toInt()>=0 && p[5].toInt()<=8);
                        QCOMPARE(p[8],0); QCOMPARE(p[9],0);
                    }
                    QVERIFY(!data.contains("wards")); QVERIFY(!data.contains("alarm"));
                    verified=true; break;
                }
                const auto goal=data["objective"].toArray();
                if (contract[2].toInt()==3 && !used) {
                    bool near=true;
                    for (const auto& value:players) {
                        const auto p=value.toArray();
                        near &= std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble())<3.2;
                    }
                    const auto pilot=players[0].toArray();
                    for (const auto& value:data["supply"].toArray()) {
                        const auto supply=value.toArray();
                        near &= std::hypot(supply[0].toDouble()-pilot[0].toDouble(),supply[1].toDouble()-pilot[1].toDouble())>1.3;
                    }
                    if (near && !pilot[6].toInt() && pilot[5].toInt()>0) {
                        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
                        energyAtExit=pilot[5].toInt()-1;
                        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted); used=true;
                    }
                }
                const auto p=players[0].toArray();
                if (data.contains("keySite") || data["cargo"]==0) QVERIFY(breachBlackout(m,data));
                else if (data["cargo"]==data["goal"] && std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble())>1)
                    QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                lastInput=m.view()["round"].toInt();
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
        }
        QVERIFY2(verified,"Could not exercise a cooldown at a real sector transition");
    }

    void blackoutCarrierDownDuringDefenseResumesTheHold() {
        bool verified=false;
        for (int seed=1;seed<=30 && !verified;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1},{"duration",600}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"role",{{"role","supplier"}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            if (m.view()["data"].toObject()["contract"].toArray()[6]!=2) continue;
            int held=-1;
            bool casualty=false;
            for (int tick=0;tick<5500 && m.game.active();++tick) {
                const auto own=m.view(), other=m.view(guest);
                const auto data=own["data"].toObject();
                const auto contract=data["contract"].toArray();
                const auto pilot=data["pilots"].toArray()[0].toArray();
                const int phase=contract[2].toInt();
                if (casualty && phase==2) {
                    QVERIFY(contract[3].toInt()>=held);
                    QCOMPARE(data["cargo"],data["goal"]);
                    verified=true; break;
                }
                if (!pilot[3].toInt()) {
                    if (phase!=1 || held<0) break;
                    casualty=true;
                    QCOMPARE(data["cargo"],data["goal"]);
                    QCOMPARE(data["stations"].toArray()[0].toArray()[2],-1);
                    const auto od=other["data"].toObject();
                    if (od.contains("repair")) m.act(1,"play",{{"op","repair"}},other["round"].toInt());
                    else m.act(1,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",od["heading"].toDouble()/100}},other["round"].toInt());
                } else if (phase==2 && contract[5]==0) {
                    if (!contract[3].toInt()) {
                        m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}},own["round"].toInt());
                    } else {
                        held=contract[3].toInt();
                        const auto st=data["stations"].toArray()[0].toArray();
                        const double angle=std::atan2(st[1].toDouble()-pilot[1].toDouble(),st[0].toDouble()-pilot[0].toDouble());
                        const double d=std::hypot(st[0].toDouble()-pilot[0].toDouble(),st[1].toDouble()-pilot[1].toDouble());
                        m.act(0,"play",{{"op","walk"},{"x",0},{"y",d>1.5 ? 1 : 0},{"angle",angle}},own["round"].toInt());
                    }
                } else {
                    // Reach the hold without calling reinforcements on the waiting rescuer.
                    m.act(0,"play",{{"op","walk"},{"x",0},{"y",phase==0 ? .49 : 1.},
                                    {"angle",data["heading"].toDouble()/100}},own["round"].toInt());
                }
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
        }
        QVERIFY2(verified,"Could not exercise a carrier downed during a real defense");
    }

    void blackoutSurvivorStartsOnClearGroundAwayFromCores() {
        QSet<int> checked;
        for (int seats=2;seats<=16;++seats) for (int seed=1;seed<=8;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto data=m.view()["data"].toObject();
            const auto contract=data["contract"].toArray();
            const int kind=contract[6].toInt(-1);
            if (kind!=0 && kind!=2 && kind!=5) continue;
            QVERIFY(contract[7].isDouble() && contract[8].isDouble());
            const double x=contract[7].toDouble(), y=contract[8].toDouble();
            const auto map=data["map"].toArray();
            QVERIFY(y>=0 && y<map.size());
            const auto row=map[int(y)].toString();
            QVERIFY(x>=0 && x<row.size());
            QCOMPARE(row.at(int(x)),QChar('.'));
            const auto stations=data["stations"].toArray();
            QVERIFY(!stations.isEmpty());
            for (const auto& value:stations) {
                const auto station=value.toArray();
                QVERIFY(std::hypot(station[0].toDouble()-x,station[1].toDouble()-y)>=2);
            }
            checked.insert(kind);
        }
        QCOMPARE(checked,(QSet<int>{0,2,5}));
    }

    void blackoutLobbyRolesDefaultAndAllowConcurrentChoices() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        const auto initial=m.view()["players"].toArray();
        QVERIFY(!initial[0].toObject()["role"].toString().isEmpty());
        QVERIFY(!initial[1].toObject()["role"].toString().isEmpty());
        const int round=m.view()["round"].toInt();
        QVERIFY(m.act(0,"role",{{"role","scout"}},round).accepted);
        QVERIFY(m.act(1,"role",{{"role","guard"}},round).accepted);
        QVERIFY(!m.act(0,"role",{{"role","hacker"}},round).accepted);
        const auto chosen=m.view()["players"].toArray();
        QCOMPARE(chosen[0].toObject()["role"],"scout");
        QCOMPARE(chosen[1].toObject()["role"],"guard");
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.game.end("disconnected",guest));
        QCOMPARE(m.view()["players"].toArray()[1].toObject()["role"],"guard");
        QVERIFY(m.game.resume(guest));
        QCOMPARE(m.view()["players"].toArray()[1].toObject()["role"],"guard");
    }

    void blackoutSpecialistsChooseIndependentlyAndScoutForTheSquad() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(!m.act(0,"role",{{"role","invalid"}}).accepted);
        QVERIFY(!m.act(0,"role",{{"role",""}}).accepted);
        QVERIFY(m.act(0,"role",{{"role","scout"}}).accepted);
        QVERIFY(m.act(1,"role",{{"role","scout"}}).accepted);
        QCOMPARE(m.view()["players"].toArray()[0].toObject()["role"],"scout");
        QCOMPARE(m.view()["players"].toArray()[1].toObject()["role"],"scout");
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.view()["data"].toObject()["ability"].toArray()[2].toBool());
        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
        QVERIFY(!m.act(0,"play",{{"op","ability"}}).accepted);
        QVERIFY(!m.view()["data"].toObject()["ability"].toArray()[2].toBool());
        const auto host=m.view()["data"].toObject(), ally=m.view(guest)["data"].toObject();
        QVERIFY(host["ability"].toArray()[0].toInt()>0);
        QVERIFY(ally["reveal"].toInt()>0);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void blackoutSpecialistsUseEquipmentAndGuardTheSquad() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"role",{{"role","supplier"}}).accepted);
        QVERIFY(m.act(1,"role",{{"role","guard"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(!m.view()["data"].toObject()["ability"].toArray()[2].toBool());
        QVERIFY(!m.act(0,"play",{{"op","ability"}}).accepted);
        const auto initial=m.view()["data"].toObject()["pilots"].toArray()[0].toArray();
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",initial[2]}}).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],7);
        QVERIFY(m.view()["data"].toObject()["ability"].toArray()[2].toBool());
        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[5],8);
        QVERIFY(!m.act(0,"play",{{"op","ability"}}).accepted);
        QVERIFY(m.act(1,"play",{{"op","ability"}},m.view(guest)["round"].toInt()).accepted);
        const auto shield=m.view()["data"].toObject()["shields"].toArray()[0].toArray();
        const auto guard=m.view()["data"].toObject()["pilots"].toArray()[1].toArray();
        QCOMPARE(shield[0],guard[0]); QCOMPARE(shield[1],guard[1]);
        QVERIFY(shield[2].toInt()>0);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(m.view()["data"].toObject()["shields"].toArray()[0].toArray()[2].toInt()<shield[2].toInt());
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void blackoutGuardsKeepBothFieldsWhenRolesRepeat() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"role",{{"role","guard"}}).accepted);
        QVERIFY(m.act(1,"role",{{"role","guard"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
        QVERIFY(m.act(1,"play",{{"op","ability"}},m.view(guest)["round"].toInt()).accepted);
        const auto shields=m.view()["data"].toObject()["shields"].toArray();
        QCOMPARE(shields.size(),2);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void blackoutHackAndEmpAffectNearbySecurity() {
        for (const QString role : {"hacker", "saboteur"}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"role",{{"role",role}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            bool used=false;
            for (int tick=0;tick<200 && m.game.active() && !used;++tick) {
                const auto data=m.view()["data"].toObject();
                used=m.act(0,"play",{{"op","ability"}}).accepted;
                QCOMPARE(used,data["ability"].toArray()[2].toBool());
                if (used) break;
                QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
            QVERIFY2(used,qPrintable(role));
            const auto effects=m.view()["data"].toObject()["effects"].toArray();
            bool observed=false;
            for (const auto& effect:effects) observed |= effect.toArray()[role=="hacker" ? 1 : 0].toInt()>0;
            QVERIFY(observed);
            QVERIFY(!m.act(0,"play",{{"op","ability"}}).accepted);
        }
    }

    void blackoutHackedSentryIsFriendlyAndItsCargoIsImmediatelyAvailable() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"role",{{"role","hacker"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        bool hacked=false;
        for (int tick=0;tick<200 && m.game.active() && !hacked;++tick) {
            const auto d=m.view()["data"].toObject();
            hacked=m.act(0,"play",{{"op","ability"}}).accepted;
            if (hacked) break;
            QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",d["heading"].toDouble()/100}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(hacked);
        auto data=m.view()["data"].toObject();
        const auto effects=data["effects"].toArray();
        int target=-1;
        for (int i=0;i<effects.size();++i) if(effects[i].toArray()[1].toInt()>0) target=i;
        QVERIFY(target>=0);
        const auto station=data["stations"].toArray()[target].toArray(), pilot=data["pilots"].toArray()[0].toArray();
        const double angle=std::atan2(station[1].toDouble()-pilot[1].toDouble(),station[0].toDouble()-pilot[0].toDouble());
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",angle}}).accepted);
        QCOMPARE(m.view()["data"].toObject()["stations"].toArray()[target].toArray()[2],station[2]);
        for (int tick=0;tick<60 && m.game.active() && m.view()["data"].toObject()["cargo"].toInt()==0;++tick) {
            const auto d=m.view()["data"].toObject();
            const auto p=d["pilots"].toArray()[0].toArray();
            const auto aim=std::atan2(station[1].toDouble()-p[1].toDouble(),station[0].toDouble()-p[0].toDouble());
            QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",aim}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(m.view()["data"].toObject()["cargo"],1);
        QCOMPARE(m.view()["data"].toObject()["stations"].toArray()[target].toArray()[2],-1);
    }

    void blackoutBotsFillMissingSpecialtiesBeforeRepeating() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",6},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"role",{{"role","hacker"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QSet<QString> roles;
        for (const auto& entry:m.view()["players"].toArray()) roles.insert(entry.toObject()["role"].toString());
        QCOMPARE(roles.size(),6);
    }

    void blackoutTakingOverASentryEndsTheEmpShutdown() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"role",{{"role","saboteur"}}).accepted);
        QVERIFY(m.act(1,"role",{{"role","hacker"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        bool takeover=false;
        for (int tick=0;tick<150 && !takeover;++tick) {
            const auto one=m.view(), two=m.view(guest);
            if (one["data"].toObject()["ability"].toArray()[2].toBool() &&
                two["data"].toObject()["ability"].toArray()[2].toBool()) {
                QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
                QVERIFY(m.act(1,"play",{{"op","ability"}},two["round"].toInt()).accepted);
                for (auto v:m.view()["data"].toObject()["effects"].toArray()) {
                    auto effect=v.toArray();
                    if (effect[1].toInt()) {
                        QCOMPARE(effect[0].toInt(),0);
                        takeover=true;
                    }
                }
                break;
            }
            for (int seat:{0,1}) {
                const auto view=seat ? two : one;
                const auto heading=view["data"].toObject()["heading"].toDouble()/100;
                QVERIFY(m.act(seat,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",heading}},view["round"].toInt()).accepted);
            }
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(takeover);
    }

    void blackoutBotsChooseRolesAndUseTheirAbilities() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",6},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        const auto players=m.view()["players"].toArray();
        QCOMPARE(players[2].toObject()["role"],"scout");
        QCOMPARE(players[3].toObject()["role"],"guard");
        bool scouted=false, guarded=false;
        for (int tick=0;tick<1200 && m.game.active() && !(scouted && guarded);++tick) {
            QVERIFY(leadBlackout(m,m.view()["data"].toObject()));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto data=m.view()["data"].toObject();
            scouted |= data["reveal"].toInt()>0;
            guarded |= !data["shields"].toArray().isEmpty();
        }
        QVERIFY(scouted);
        QVERIFY(guarded);
    }

    void blackoutMedicRevivesAtRange() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(1,"role",{{"role","medic"}}).accepted);
        QVERIFY(m.act(0,"role",{{"role","supplier"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        bool down=false;
        for (int tick=0;tick<300 && m.game.active();++tick) {
            const auto view=m.view(), data=view["data"].toObject();
            const auto p=data["pilots"].toArray()[0].toArray(), goal=data["objective"].toArray();
            if (!p[3].toInt()) {down=true;break;}
            if (std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble())>.9)
                QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}},view["round"].toInt()).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(down);
        bool revived=false;
        for (int tick=0;tick<200 && m.game.active() && !revived;++tick) {
            const auto view=m.view(guest), data=view["data"].toObject();
            const auto pilots=data["pilots"].toArray();
            const auto medic=pilots[1].toArray(), casualty=pilots[0].toArray();
            const double distance=std::hypot(medic[0].toDouble()-casualty[0].toDouble(),medic[1].toDouble()-casualty[1].toDouble());
            revived=m.act(1,"play",{{"op","ability"}},view["round"].toInt()).accepted;
            if (revived) { QVERIFY(distance>1.5); break; }
            QVERIFY(m.act(1,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}},view["round"].toInt()).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(revived);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[0].toArray()[3],2);
        bool repaired=false;
        for (int tick=0;tick<60 && m.game.active() && !repaired;++tick) {
            const auto view=m.view(guest), data=view["data"].toObject();
            const auto p=data["pilots"].toArray()[1].toArray(), target=data["pilots"].toArray()[0].toArray();
            if (std::hypot(target[1].toDouble()-p[1].toDouble(),target[0].toDouble()-p[0].toDouble())<3.5)
                repaired=m.act(1,"play",{{"op","repair"}},view["round"].toInt()).accepted;
            if (repaired) break;
            const auto angle=std::atan2(target[1].toDouble()-p[1].toDouble(),target[0].toDouble()-p[0].toDouble());
            QVERIFY(m.act(1,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",angle}},view["round"].toInt()).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(repaired);
        QVERIFY(m.view()["data"].toObject()["pilots"].toArray()[1].toArray()[7].toInt()>0);
        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
        QCOMPARE(m.view()["data"].toObject()["pilots"].toArray()[1].toArray()[7],0);
    }

    void blackoutAcceptsSimultaneousOrdersAndScalesToTheFullSquad() {
        int previous = 0;
        for (int n = 2; n <= 16; ++n) {
            Match m(73);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","evac"},{"capacity",n},{"teams",1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            const auto data = [&] { return m.view()["data"].toObject(); };
            const auto start = data();
            QVERIFY(ChannelGame::validView(m.view()));
            auto invalid = m.view();
            auto corrupt = start;
            corrupt.insert("cargo",start["goal"].toInt()+1);
            invalid.insert("data",corrupt);
            QVERIFY(!ChannelGame::validView(invalid));
            const auto pilots = start["pilots"].toArray();
            QCOMPARE(pilots.size(), n);
            QVERIFY(start["map"].toArray().size() >= previous);
            if (n == 16) QVERIFY(previous > 32);
            previous = start["map"].toArray().size();
            QVERIFY(start["stations"].toArray().size() >= 3);
            const int round = m.view()["round"].toInt();
            for (int i : {0, 1}) {
                const double angle = pilots[i].toArray().at(2).toDouble();
                QVERIFY(m.act(i, "play", {{"op","walk"},{"x",0},{"y",1},{"angle",angle}}, round).accepted);
                QVERIFY(m.act(i, "play", {{"op","pulse"},{"angle",angle}}, round).accepted);
            }
            QVERIFY(!m.act(0, "play", {{"op","extract"}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto updated = data()["pilots"].toArray();
            QCOMPARE(updated, m.view(guest)["data"].toObject()["pilots"].toArray());
            for (int i : {0, 1}) {
                QCOMPARE(updated[i].toArray()[11], 1);
                QCOMPARE(updated[i].toArray()[3], 3);
                QVERIFY(updated[i].toArray()[0] != pilots[i].toArray()[0] ||
                        updated[i].toArray()[1] != pilots[i].toArray()[1]);
            }
        }
    }

    void actionArenasGiveInsertionAndWingsDistinctContours() {
        for (const QString game : {"evac", "neon"}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game",game},{"capacity",2},{"teams",game=="evac" ? 1 : 2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto rows=m.view()["data"].toObject()["map"].toArray();
            const int n=rows.size(), mid=n/2;
            const auto tile=[&](int x,int y) { return rows[y].toString().at(x); };
            if (game=="evac") {
                const int radius=mid/3;
                for (int x : {-1,1}) for (int y : {-1,1})
                    QVERIFY(tile(mid+x*(radius-1),mid+y*(radius-1))!='.');
                // The repair bay has staggered machinery. Its silhouette should
                // still differ from the opposite cargo racks in a monochrome map.
                bool narrow=false;
                for(int y=n-mid/2+2; y<n-2; ++y)
                    for(int x=2; x<n-2; ++x)
                        narrow |= tile(x,y)!='.' && tile(x-1,y)=='.' && tile(x+1,y)=='.';
                QVERIFY(narrow);
            } else {
                const int wing=(n/3)&~1;
                QVERIFY(tile(wing-1,wing-1)!='.');
                QVERIFY(tile(n-wing,n-wing)!='.');
            }
        }
    }

    void blackoutWingsHaveDistinctNavigableRoomOutlines() {
        for (int seats : {2, 8, 16}) for (int seed=1; seed<=8; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto rows=m.view()["data"].toObject()["map"].toArray();
            const int n=rows.size(), wing=(n/2)/2;
            const auto tile=[&](int x,int y) { return rows[y].toString().at(x); };
            bool northStep=false, southT=false, westRecess=false, eastRecess=false;
            for (int y=2; y<wing-3; ++y) for (int x=3; x<n-4; ++x)
                northStep |= tile(x,y)=='1' && tile(x,y+1)=='.' && tile(x+1,y+1)=='1';
            for (int y=n-wing+2; y<=n-3; ++y) for (int x=4; x<n-4; ++x)
                southT |= tile(x-1,y)=='1' && tile(x,y)=='1' && tile(x+1,y)=='1' && (tile(x,y+1)=='1' || tile(x,y-1)=='1');
            for (int y=wing+2; y<n-wing-2; ++y) {
                westRecess |= tile(4,y)=='3';
                eastRecess |= tile(n-5,y)=='3';
            }
            QVERIFY(northStep);
            QVERIFY(southT);
            QVERIFY(westRecess);
            QVERIFY(eastRecess);
            // Once the side aisles are wide enough, each gets an island of
            // real cover instead of a larger empty rectangle.
            const int hub=n/2-n/6;
            if(hub>=10) {
                for (int side : {-1,1}) {
                    int cover=0;
                    for (int x=6; x<hub-1; ++x) for(int y=wing+2; y<n-wing-2; ++y)
                        cover+=tile(side<0?x:n-1-x,y)!='.';
                    QVERIFY(cover>=4);
                }
            }
        }
    }

    void blackoutSeedChangesTheAsymmetricSidePassages() {
        QSet<QString> west, east;
        for (int seed=1;seed<=32;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto rows=m.view()["data"].toObject()["map"].toArray();
            const int n=rows.size(), wing=(n/2)/2;
            QString left,right;
            for (int y=wing+2;y<n-wing-2;++y) {
                const auto row=rows[y].toString();
                left+=row.mid(3,2); right+=row.mid(n-5,2);
            }
            west.insert(left); east.insert(right);
        }
        QVERIFY(west.size()>1); QVERIFY(east.size()>1);
    }

    void blackoutMaintenanceLoopConnectsEveryWingAndSheltersInsertion() {
        for (int seats=2; seats<=16; ++seats) for (int seed=1; seed<=8; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const auto rows=m.view()["data"].toObject()["map"].toArray();
            const int n=rows.size(), mid=n/2;
            QByteArray floor;
            for (const auto& row : rows) floor+=row.toString().toLatin1();
            QCOMPARE(floor.size(),n*n);
            for (int i=1;i<n-1;++i) {
                for (int edge : {1,n-2}) {
                    QCOMPARE(floor[edge*n+i],'.');
                    QCOMPARE(floor[i*n+edge],'.');
                }
            }
            const auto data=m.view()["data"].toObject();
            const auto scouts=data["pilots"].toArray();
            QCOMPARE(scouts.at(0).toArray().at(2).toDouble(),data["heading"].toDouble()/100);
            for (int i=0;i<scouts.size();++i) {
                const auto p=scouts[i].toArray();
                const double x=p[0].toDouble(), y=p[1].toDouble(), angle=p[2].toDouble();
                // Each scout starts on open floor with a clear first step.
                for (double step : {0.,1.})
                    QCOMPARE(floor.at(int(y+step*std::sin(angle))*n+int(x+step*std::cos(angle))),'.');
                for (int j=0;j<i;++j) {
                    const auto other=scouts[j].toArray();
                    const double gap=std::hypot(x-other[0].toDouble(),y-other[1].toDouble());
                    QVERIFY(gap>=1.35);
                    if (i%2 && j==i-1) QVERIFY(gap<3);
                }
            }
            // From the centre a squad can reach every bay, but no straight
            // line of fire runs all the way through the insertion chamber.
            const int start=mid*n+mid;
            for (int step : {1,-1,n,-n}) {
                int distance=1;
                while (distance<mid && floor[start+step*distance]=='.') ++distance;
                QVERIFY(distance>=3 && distance<mid);
            }
            markReachable(floor,n,start);
            QVERIFY(!floor.contains('.'));
        }
    }

    void blackoutTeamWaitsForPlayersToLeaveInsertionBeforeClearingTheWing() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(16));
        QVERIFY(m.act(0,"launch").accepted);
        for (int tick=0;tick<150;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto start=m.view()["data"].toObject();
        QCOMPARE(start["cargo"],0);
        for (const auto& value:start["pilots"].toArray()) QCOMPARE(value.toArray()[11],0);
        // The guest can lead. No extra ready button, host action or vote.
        for(int tick=0;tick<400;++tick) {
            const auto view=m.view(guest), d=view["data"].toObject();
            if (d["cargo"].toInt()>0) return;
            if (d["pilots"].toArray()[1].toArray()[3].toInt())
                QVERIFY(m.act(1,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",d["heading"].toDouble()/100}},view["round"].toInt()).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QFAIL("Guest movement did not start the squad");
    }

    void blackoutRejoiningPilotCanBreachTheSameMarkedSite() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"launch").accepted);
        const auto initial=m.view()["data"].toObject();
        QCOMPARE(initial["keySite"],0);
        auto invalid=m.view();
        auto forged=initial;
        forged["keySite"]=1;
        invalid["data"]=forged;
        QVERIFY(!ChannelGame::validView(invalid));
        QVERIFY(m.game.end("disconnected",guest));
        for (int i=0;i<20;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(m.game.resume(guest));
        QCOMPARE(m.view(guest)["data"].toObject()["keySite"],initial["keySite"]);
        for (int tick=0;tick<300;++tick) {
            const auto view=m.view(guest), data=view["data"].toObject();
            QVERIFY(ChannelGame::validView(view));
            if (!data.contains("keySite")) {
                QVERIFY(data["stations"].toArray()[0].toArray()[2].toInt()<=0);
                QVERIFY(!m.view()["data"].toObject().contains("keySite"));
                return;
            }
            QVERIFY(m.act(1,"play",{{"op","walk"},{"x",0},{"y",.49},{"angle",data["heading"].toDouble()/100}},
                          view["round"].toInt()).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QFAIL("A returning guest could not disarm the marked sentry");
    }

    void blackoutFollowingTheArrowCannotClearTheSector() {
        for (const int seats : {2,4,16}) {
            Match m(1);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            bool deployed=false;
            for (int tick=0;tick<1200 && m.game.active();++tick) {
                const auto data=m.view()["data"].toObject();
                const auto contract=data["contract"].toArray();
                QCOMPARE(contract[0],1);
                QCOMPARE(data["keySite"],0);
                const auto sentry=data["stations"].toArray()[0].toArray();
                QVERIFY(sentry[2].toInt()>0);
                QCOMPARE(data["effects"].toArray()[0].toArray()[1],0);
                const auto pilot=data["pilots"].toArray()[0].toArray();
                if (pilot[3].toInt()>0)
                    QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                deployed |= data["cargo"].toInt()>0 || data.contains("alarm") || pilot[3].toInt()<3;
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
            QVERIFY(deployed);
        }
    }

    void blackoutSideCacheDampensGunfireForTheWholeSquad() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view(guest)["data"].toObject(); };
        const auto cache=data()["side"].toArray();
        QVERIFY(cache[2].toBool());
        QVERIFY(walkBlackoutTo(m,{cache[0].toDouble(),cache[1].toDouble()}));
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",0}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(!data()["side"].toArray()[2].toBool());
        const int before=data()["noise"].toInt();
        const double away=data()["pilots"].toArray()[1].toArray()[2].toDouble()-std::numbers::pi;
        QVERIFY(m.act(1,"play",{{"op","pulse"},{"angle",away}},m.view(guest)["round"].toInt()).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["noise"].toInt(),before+6);
        QCOMPARE(m.view()["data"].toObject()["noise"],data()["noise"]);
    }

    void neonRoundsGiveBothTeamsTimeForACounterattack() {
        QStringList tooShort;
        for (const int seats : {2,4,16}) for (const auto& mode : Arcade::modes("neon")) {
            if (mode=="rescue" && seats==2) continue;
            QList<int> times;
            for (int seed=1;seed<=12;++seed) {
                Arcade a;
                a.game="neon"; a.mode=mode;
                QVERIFY(a.arrangeSeats(seats,Arcade::teamCount(a.game,seats)));
                a.duration=a.roundSeconds();
                a.launch(0,seed);
                for (int i=0;i<a.duration*10 && !a.finished;++i) a.tick();
                QVERIFY(a.finished);
                times.append(a.clock/10);
                if (a.clock<300) {
                    QVector<int> points(a.teams);
                    for (int i=0;i<seats;++i) points[a.sides[i]]+=a.scores[i];
                    tooShort<<QString("%1 seats, %2, seed %3: %4 seconds, high score %5")
                               .arg(seats).arg(mode).arg(seed).arg(times.last())
                               .arg(*std::max_element(points.begin(),points.end()));
                }
            }
            std::sort(times.begin(),times.end());
            const double median=(times[5]+times[6])/2.;
            qInfo()<<"Neon Tag seconds, seats / mode / min / median / max"<<seats<<mode<<times.first()<<median<<times.last();
        }
        QVERIFY2(tooShort.isEmpty(),qPrintable(tooShort.join(", ")));
    }

    void blackoutNoiseEscalatesInThreeWavesUntilAmmoRunsOut() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const double away=data()["pilots"].toArray()[0].toArray()[2].toDouble()-std::numbers::pi;
        for(int shot=1;shot<=8;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",away}}).accepted);
            for (int i=0;i<5;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto view=data();
            QCOMPARE(view["drones"].toArray().size(),shot*12/32);
            QCOMPARE(view["cargo"],0);
            QVERIFY(ChannelGame::validView(m.view(guest)));
        }
        QCOMPARE(data()["pilots"].toArray()[0].toArray()[5],0);
    }

    void blackoutStealthLeaderCanHoldFireThenReleaseTheSquad() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(16));
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view(guest)["data"].toObject(); };
        const auto move=[&](double speed,bool quiet) {
            const auto view=m.view(guest);
            return m.act(1,"play",{{"op","walk"},{"x",0},{"y",speed},{"quiet",quiet},
                  {"angle",view["data"].toObject()["heading"].toDouble()/100}},view["round"].toInt()).accepted;
        };
        const auto firing=[&] {
            for(const auto& pilot:data()["pilots"].toArray())
                if (pilot.toArray()[11].toInt()) return true;
            return false;
        };
        for(int tick=0;tick<150;++tick) {
            if (tick<=24) QVERIFY(move(tick<24 ? .49 : 0.,true));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!firing());
        }
        QVERIFY(!data().contains("noise"));
        QVERIFY(move(0.,false));
        for(int tick=0;tick<100 && !firing();++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(firing());
    }

    void blackoutDefendersHaveToWatchMoreThanOneApproach_data() {
        QTest::addColumn<int>("seats");
        QTest::addColumn<int>("seed");
        QTest::newRow("fireteam") << 4 << 9;
        QTest::newRow("full-squad") << 16 << 1;
    }

    void blackoutDefendersHaveToWatchMoreThanOneApproach() {
        QFETCH(int,seats);
        QFETCH(int,seed);
        Match m(seed);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1},{"duration",600}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        QVector<QPointF> entries;
        int pressure=0;
        QHash<int,QPointF> origins;
        bool advanced=false, completed=false;
        for (int t=0;t<1800 && m.game.active();++t) {
            const auto data=m.view()["data"].toObject();
            const auto contract=data["contract"].toArray();
            QCOMPARE(contract[6].toInt(),1);
            if (contract[2].toInt()==3) { completed=true; break; }
            if (contract[2].toInt()==2) {
                const auto patrol=data["stations"].toArray();
                for (int i=0;i<patrol.size();++i) {
                    const auto enemy=patrol[i].toArray();
                    if (enemy[2].toInt()<=0) { origins.remove(i); continue; }
                    const QPointF point(enemy[0].toDouble(),enemy[1].toDouble());
                    if (!origins.contains(i)) {
                        origins.insert(i,point);
                        entries.append(point);
                    }
                    if (QLineF(origins.value(i),point).length()>1) advanced=true;
                }
                pressure=std::max(pressure,int(origins.size()));
            }
            if (data.contains("keySite") || data["cargo"]==0 || data["cargo"]==data["goal"]) QVERIFY(breachBlackout(m,data));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(completed);
        if (seats==4) QCOMPARE(pressure,1);
        else QVERIFY(pressure>=2 && pressure<=3);
        QVERIFY(entries.size()>=2);
        QVERIFY2(advanced,"Reinforcements must approach instead of materialising on a firing pad");
        QVERIFY(std::any_of(entries.cbegin(),entries.cend(),[&](QPointF p) {
            return QLineF(entries.front(),p).length()>3;
        }));
    }

    void blackoutDronesSweepAroundTheLastShotThenStandDown() {
        // The second cache is in an empty wing. The partner stays in the hub.
        Match m(72);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const auto point=[](QJsonArray v) { return QPointF(v[0].toDouble(),v[1].toDouble()); };
        const auto start=point(data()["pilots"].toArray()[0].toArray());
        const auto cache=point(data()["supply"].toArray()[1].toArray());
        QVERIFY(walkBlackoutTo(m,cache));
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",0}}).accepted);
        const auto at=point(data()["pilots"].toArray()[0].toArray());
        const QPointF heard(int(at.x())+.5,int(at.y())+.5);
        for(int shot=0;shot<3;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
            for(int i=0;i<5;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(walkBlackoutTo(m,start));
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",0}}).accepted);
        bool arrived=false, searched=false;
        for(int tick=0;tick<200;++tick) {
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto drone=data()["drones"].toArray().at(0).toArray();
            QVERIFY(!drone.isEmpty());
            const auto pos=point(drone);
            const auto distance=std::hypot(pos.x()-heard.x(),pos.y()-heard.y());
            if(distance<.08) arrived=true;
            if(arrived && distance>1.5) searched=true;
            if(arrived) QVERIFY(distance<=3.01);
            if(tick>180) QVERIFY(distance<.08);
        }
        QVERIFY(arrived);
        QVERIFY(searched);
        // Even a single new shot redirects a surviving hunter. It does not
        // need to cross another wave threshold or spawn a second drone.
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",0}}).accepted);
        for(int i=0;i<9;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto hunters=data()["drones"].toArray();
        QCOMPARE(hunters.size(),1);
        const auto offset=point(hunters[0].toArray())-heard;
        QVERIFY(std::hypot(offset.x(),offset.y())>.8);
    }
    void blackoutGunfireDrawsAResponseToTheLastHeardPosition() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const auto initial=data();
        const auto crew=initial["pilots"].toArray();
        const auto p=crew[0].toArray();
        const auto away=p[2].toDouble()-std::numbers::pi;
        // A miss still makes noise. The first shot warns the whole team,
        // but does not put enemies in the room without a chance to respond.
        for(int shot=0;shot<3;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",away}}).accepted);
            for(int i=0;i<5;++i)QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(data()["noise"].toInt()>0);
            QCOMPARE(m.view(guest)["data"].toObject()["noise"],data()["noise"]);
            if(!shot)QVERIFY(data()["drones"].toArray().isEmpty());
        }
        const auto first=data()["drones"].toArray();
        QVERIFY(!first.isEmpty());
        QVERIFY(ChannelGame::validView(m.view()));
        QCOMPARE(data()["goal"],initial["goal"]);
        QCOMPARE(data()["cargo"],0);
        const auto at=first[0].toArray();
        QVERIFY(std::hypot(at[0].toDouble()-p[0].toDouble(),at[1].toDouble()-p[1].toDouble())>4.);
        for(int i=0;i<12;++i)QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto moved=data()["drones"].toArray().at(0).toArray();
        QVERIFY(moved[0]!=at[0] || moved[1]!=at[1]);
        QCOMPARE(data()["map"].toArray()[int(moved[1].toDouble())].toString().at(int(moved[0].toDouble())),QChar('.'));
        const int heat=data()["noise"].toInt();
        for(int i=0;i<24;++i)QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(data()["noise"].toInt()<heat);
        auto invalid=m.view();
        auto report=data();
        report.insert("noise",101);
        invalid["data"]=report;
        QVERIFY(!ChannelGame::validView(invalid));
        report=data();
        report.insert("drones",QJsonArray{QJsonArray{-1,5,3,0,0,0}});
        invalid["data"]=report;
        QVERIFY(!ChannelGame::validView(invalid));
    }

    void blackoutTeamCanStopReinforcementsWithoutLosingAQuestTarget() {
        Match m(73);
        QVERIFY(m.assembleBlackoutSquad(2));
        QVERIFY(m.act(0,"role",{{"role","saboteur"}}).accepted);
        QVERIFY(m.act(1,"role",{{"role","hacker"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const auto first=data();
        const auto p=first["pilots"].toArray()[0].toArray();
        const double away=p[2].toDouble()-std::numbers::pi;
        for(int shot=0;shot<3;++shot) {
            QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",away}}).accepted);
            for (int i=0;i<5;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        for (int i=0;i<140;++i) {
            const auto drone=data()["drones"].toArray().at(0).toArray();
            if (drone[3].toInt()>0 && std::hypot(drone[0].toDouble()-p[0].toDouble(),drone[1].toDouble()-p[1].toDouble())<6
                && m.view(guest)["data"].toObject()["ability"].toArray()[2].toBool()) break;
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(m.act(0,"play",{{"op","ability"}}).accepted);
        const auto disabled=data()["drones"].toArray().at(0).toArray();
        QCOMPARE(disabled[3],0);
        QCOMPARE(disabled[4],80);
        QVERIFY(m.act(1,"play",{{"op","ability"}},m.view(guest)["round"].toInt()).accepted);
        const auto hacked=data()["drones"].toArray().at(0).toArray();
        QCOMPARE(hacked[4],0);
        QCOMPARE(hacked[5],100);
        for (int i=0;i<100;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(data()["drones"].toArray().isEmpty());
        QVERIFY(!data().contains("noise"));
        QCOMPARE(data()["cargo"],0);
        QCOMPARE(data()["goal"],first["goal"]);
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void blackoutQuietTeamCanDisarmACoreWithoutGunfire() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",4},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        bool moved=false;
        const auto bot=data()["pilots"].toArray()[1].toArray();
        for(int tick=0;tick<450;++tick) {
            const auto view=data();
            const auto scout=view["pilots"].toArray()[0].toArray();
            for(auto pilot:view["pilots"].toArray())QCOMPARE(pilot.toArray()[11].toInt(),0);
            const auto partner=view["pilots"].toArray()[1].toArray();
            moved|=partner[0]!=bot[0] || partner[1]!=bot[1];
            QVERIFY(view["drones"].toArray().isEmpty());
            if (scout[12].toInt()>0) {
                QVERIFY(moved);
                QCOMPARE(scout[3].toInt(),3);
                QVERIFY(view["cargo"].toInt()>0);
                return;
            }
            QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",.49},{"angle",view["heading"].toDouble()/100}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QFAIL("A quietly approaching scout never recovered the first core");
    }

    void blackoutSecurityPatrolsAndReturnsFireUnderPressure() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const auto initial=data()["stations"].toArray()[0].toArray();
        bool moved=false, fired=false;
        for (int tick=0;tick<200;++tick) {
            const auto d=data();
            const auto st=d["stations"].toArray()[0].toArray(), p=d["pilots"].toArray()[0].toArray();
            if (st[0]!=initial[0] || st[1]!=initial[1]) moved=true;
            const int x=int(st[0].toDouble()), y=int(st[1].toDouble());
            QCOMPARE(d["map"].toArray()[y].toString().at(x),QChar('.'));
            if (d.contains("alarm") && d["alarm"].toInt()==0 && st[3].toInt()>=12) {
                const double angle=std::atan2(st[1].toDouble()-p[1].toDouble(),st[0].toDouble()-p[0].toDouble());
                QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",angle}}).accepted);
                const auto hit=data()["stations"].toArray()[0].toArray();
                QCOMPARE(hit[2].toInt(),st[2].toInt()-1);
                QCOMPARE(hit[3],st[3]);
                fired=true;
                for(int i=st[3].toInt();i<20;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                QCOMPARE(data()["pilots"].toArray()[0].toArray()[3].toInt(),p[3].toInt()-1);
                break;
            }
            QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",d["heading"].toDouble()/100}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(moved);
        QVERIFY(fired);
    }

    void blackoutQuietScoutBreaksSentryContactUntilFiring() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        int sentry=-1;
        for (int tick=0;tick<200 && sentry<0;++tick) {
            const auto d=data();
            QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",d["heading"].toDouble()/100}}).accepted);
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto next=data();
            const auto pilot=next["pilots"].toArray()[0].toArray(), stations=next["stations"].toArray();
            for (int i=0;i<stations.size();++i) {
                const auto st=stations[i].toArray();
                if(st[3].toInt()>0 && std::hypot(st[0].toDouble()-pilot[0].toDouble(),st[1].toDouble()-pilot[1].toDouble())>3.2) {sentry=i;break;}
            }
        }
        QVERIFY2(sentry>=0,"A sprinting scout must draw a distant sentry warning");
        QCOMPARE(data()["alarm"].toInt(-1),sentry);
        QVERIFY(!m.view(guest)["data"].toObject().contains("alarm"));
        auto invalid=m.view();
        auto report=data();
        report.insert("alarm",report["stations"].toArray().size());
        invalid.insert("data",report);
        QVERIFY(!ChannelGame::validView(invalid));
        const auto hp=data()["pilots"].toArray()[0].toArray()[3].toInt();
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",0}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["stations"].toArray()[sentry].toArray()[3].toInt(),0);
        QVERIFY(!data().contains("alarm"));
        for(int i=0;i<22;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["pilots"].toArray()[0].toArray()[3].toInt(),hp);
        const auto d=data();
        const auto p=d["pilots"].toArray()[0].toArray(), st=d["stations"].toArray()[sentry].toArray();
        const auto away=std::atan2(p[1].toDouble()-st[1].toDouble(),p[0].toDouble()-st[0].toDouble());
        const auto toward=std::atan2(st[1].toDouble()-p[1].toDouble(),st[0].toDouble()-p[0].toDouble());
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0.5},{"angle",toward}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["stations"].toArray()[sentry].toArray()[3].toInt(),0);
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0.51},{"angle",toward}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["stations"].toArray()[sentry].toArray()[3].toInt(),1);
        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",0},{"angle",away}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["stations"].toArray()[sentry].toArray()[3].toInt(),0);
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",away}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["stations"].toArray()[sentry].toArray()[3].toInt(),1);
        QCOMPARE(data()["pilots"].toArray()[0].toArray()[3].toInt(),hp);
        for(int i=0;i<19;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["pilots"].toArray()[0].toArray()[3].toInt(),hp-1);
    }

    void blackoutCloserPartnerGetsTheFullSentryWarning() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        // The lead scout stops just inside detection range. The second runs
        // past them to draw the sentry and must not inherit its charge.
        int station=-1, previous=0;
        for (int tick=0; tick<200; ++tick) {
            for (int i=0; i<2; ++i) {
                if (i && tick<7) continue;
                const auto view=m.view(i ? guest : owner);
                const auto d=view["data"].toObject();
                const auto p=d["pilots"].toArray()[i].toArray(), o=d["objective"].toArray();
                const double distance=std::hypot(o[0].toDouble()-p[0].toDouble(),o[1].toDouble()-p[1].toDouble());
                const int speed=(!i && distance<2.6) ? 0 : 1;
                QVERIFY(m.act(i,"play",{{"op","walk"},{"x",0},{"y",speed},{"angle",d["heading"].toDouble()/100}},view["round"].toInt()).accepted);
            }
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto lead=m.view()["data"].toObject(), partner=m.view(guest)["data"].toObject();
            if (previous>1 && partner["alarm"].toInt(-1)==station) {
                QCOMPARE(partner["stations"].toArray()[station].toArray()[3].toInt(),1);
                QVERIFY(lead["alarm"].toInt(-1)!=station);
                return;
            }
            station=lead["alarm"].toInt(-1);
            previous=station<0 ? 0 : lead["stations"].toArray()[station].toArray()[3].toInt();
        }
        QFAIL("The second scout never drew the first scout's sentry");
    }

    void blackoutPartnerCanReviveAFallenScoutAndInterruptTheSentry() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data = [&](int seat) { return m.view(seat ? guest : owner)["data"].toObject(); };
        auto walk = [&](int seat) {
            const auto d = data(seat);
            return m.act(seat,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",d["heading"].toDouble()/100}},m.view(seat ? guest : owner)["round"].toInt()).accepted;
        };
        bool down = false;
        for (int t = 0; t < 300; ++t) {
            const auto d = data(0);
            const auto p = d["pilots"].toArray().at(0).toArray(), o = d["objective"].toArray();
            if (p[3] == 0) { down = true; break; }
            if (std::hypot(o[0].toDouble()-p[0].toDouble(),o[1].toDouble()-p[1].toDouble()) > .9) QVERIFY(walk(0));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QVERIFY(down);
        // The last scout starts back at insertion. A teammate outside the
        // repair radius needs a route now, not only after finding them.
        const auto sidekick = data(1);
        const auto targetBeforeRescue = sidekick["objective"].toArray();
        QCOMPARE(targetBeforeRescue[2],0);
        const auto casualty = sidekick["pilots"].toArray().at(0).toArray();
        // Pilots are rounded in the compact view.
        for (int axis : {0,1})
            QVERIFY(std::abs(targetBeforeRescue[axis].toDouble()-casualty[axis].toDouble())<.01);
        QVERIFY(!walk(0));
        QVERIFY(!m.act(0,"play",{{"op","repair"}}).accepted);
        QVERIFY(!m.act(1,"play",{{"op","repair"}},m.view(guest)["round"].toInt()).accepted);
        for (int t = 0; t < 240 && data(1)["repair"] != 0; ++t) {
            QVERIFY(walk(1));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(data(1)["repair"], 0);
        QVERIFY(m.act(1,"play",{{"op","repair"}},m.view(guest)["round"].toInt()).accepted);
        QCOMPARE(data(1)["objective"].toArray().at(2),-1);
        QVERIFY(walk(0));
        const auto player = data(0)["pilots"].toArray().at(0).toArray();
        const auto target = data(0)["objective"].toArray();
        const double bearing = std::atan2(target[1].toDouble()-player[1].toDouble(),target[0].toDouble()-player[0].toDouble());
        QVERIFY(m.act(0,"play",{{"op","pulse"},{"angle",bearing}}).accepted);
        QCOMPARE(data(1)["pilots"].toArray().at(0).toArray().at(10), 1);
        QCOMPARE(data(1)["pilots"].toArray().at(1).toArray().at(13), 1);
    }

    void blackoutTeamCannotWinByWaitingAtTheExit() {
        Match m(17);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",2},{"teams",1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        for (int tick = 0; tick < m.view()["duration"].toInt()*10 && m.game.active(); ++tick)
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view()["phase"],"finished");
        QVERIFY(m.view()["winner"].toString().isEmpty());
    }

    void blackoutBotsSecureTheCachesAndReturnToTheirTeammate() {
        for (int n : {2, 5, 9, 16}) for (int seed = 1; seed <= 8; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",n},{"teams",1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            const int limit = m.view()["duration"].toInt()*10;
            bool walkingHome = false;
            for (int tick = 0; tick < limit && m.game.active(); ++tick) {
                const auto data = m.view()["data"].toObject();
                if (data.contains("keySite") || data["cargo"]==0) QVERIFY(breachBlackout(m,data));
                else if (data["cargo"] == data["goal"]) {
                    const auto p = data["pilots"].toArray().at(0).toArray(), goal = data["objective"].toArray();
                    const auto distance = std::hypot(goal[0].toDouble()-p[0].toDouble(),goal[1].toDouble()-p[1].toDouble());
                    // Cargo can be complete while the squad still has to revive a scout or escort a survivor.
                    if (data["contract"].toArray().at(2)==3 && goal[2]==-1 && distance>4) walkingHome=true;
                    if (distance > 1)
                        QVERIFY(m.act(0,"play",{{"op","walk"},{"x",0},{"y",1},{"angle",data["heading"].toDouble()/100}}).accepted);
                }
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            }
            QVERIFY2(walkingHome,qPrintable(QString("seed %1, squad %2, cargo %3")
                .arg(seed).arg(n).arg(m.view()["data"].toObject()["cargo"].toInt())));
            const auto d = m.view()["data"].toObject();
            QVERIFY2(m.view()["winner"] == owner,
                     qPrintable(QString("seed %1, squad %2, cargo %3, returned %4, contract %5, pilots %6, remaining %7")
                         .arg(seed).arg(n).arg(d["cargo"].toInt()).arg(d["returned"].toInt())
                         .arg(QString::fromUtf8(QJsonDocument(d["contract"].toArray()).toJson(QJsonDocument::Compact)))
                         .arg(QString::fromUtf8(QJsonDocument(d["pilots"].toArray()).toJson(QJsonDocument::Compact)))
                         .arg(d["seconds"].toInt())));
            QVERIFY(ChannelGame::validView(m.view()));
            QCOMPARE(d["returned"], n);
            QVERIFY(d["atExit"].toBool());
            auto invalid=m.view();
            auto forged=d;
            forged["atExit"]="false";
            invalid["data"]=forged;
            QVERIFY(!ChannelGame::validView(invalid));
            QCOMPARE(d["cargo"],d["goal"]);
        }
    }

    void echoBunkerUsesBankedSalvageAndHasTwoSockets() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        auto data = [&] { return m.view()["data"].toObject(); };
        auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
        auto build = [&](int kind) { return play({{"op", "build"}, {"kind", kind}, {"sector", data()["sector"]}}); };
        QCOMPARE(data()["rooms"].toArray(), QJsonArray{});
        QVERIFY(!build(0));
        QVERIFY(play({{"op", "home"}}));
        QVERIFY(!build(0));
        QVERIFY(play({{"op", "next"}, {"route", 0}}));
        QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 3}}));
        QVERIFY(play({{"op", "home"}}));
        QVERIFY(!build(3));
        QVERIFY(build(0));
        QVERIFY(!build(0));
        QVERIFY(!build(1));
        QVERIFY(!play({{"op", "build"}, {"kind", 1}, {"sector", 1}}));
        const int before = data()["food"].toInt();
        QVERIFY(play({{"op", "next"}, {"route", 1}}));
        QCOMPARE(data()["food"].toInt(), std::min(10, before + 1));
        QVERIFY(play({{"op", "visit"}, {"site", 1}, {"role", 1}}));
        QVERIFY(play({{"op", "home"}}));
        QVERIFY(build(2));
        QCOMPARE(data()["rooms"].toArray(), (QJsonArray{0, 2}));
        QVERIFY(!build(1));
        QVERIFY(play({{"op", "next"}, {"route", 1}}));
        QVERIFY(data()["strength"].toInt() <= 2);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void echoEquipmentBelongsToTheSenderAndSurvivesTravel() {
        Match m(16);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 2}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(m.act(0, "launch").accepted);
        auto data = [&] { return m.view()["data"].toObject(); };
        auto play = [&](int seat, QJsonObject in) {
            return m.act(seat, "play", in, m.view(seat ? guest : owner)["round"].toInt()).accepted;
        };
        QJsonObject equip{{"op", "equip"}, {"kind", 2}, {"sector", 1}};
        QVERIFY(!play(0, equip));
        QVERIFY(play(0, {{"op", "visit"}, {"site", 0}, {"role", 0}}));
        QVERIFY(play(1, {{"op", "home"}}));
        QCOMPARE(data()["turn"], 0);
        const int serial = m.view(guest)["round"].toInt();
        QVERIFY(!play(1, {{"op", "build"}, {"kind", 0}, {"sector", 1}}));
        QVERIFY(!play(1, {{"op", "equip"}, {"kind", 0}, {"seat", 0}, {"sector", 1}}));
        QVERIFY(play(1, equip));
        QVERIFY(!m.act(1, "play", {{"op", "equip"}, {"kind", 0}, {"sector", 1}}, serial).accepted);
        QVERIFY(play(0, {{"op", "equip"}, {"kind", 3}, {"sector", 1}}));
        QCOMPARE(data()["gear"].toArray(), (QJsonArray{3, 2}));
        QCOMPARE(data()["turn"], 0);
        QVERIFY(play(0, {{"op", "next"}, {"route", 1}}));
        QCOMPARE(data()["gear"].toArray(), (QJsonArray{3, 2}));
        QVERIFY(play(1, {{"op", "home"}}));
        QVERIFY(!play(1, {{"op", "equip"}, {"kind", 0}, {"sector", 1}}));
        QCOMPARE(m.view(guest)["data"], m.view()["data"]);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void echoEncountersCostOneExtraRationAndExpireAfterTwoSectors() {
        QSet<int> met;
        for (int seed = 1; seed <= 48; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto data = [&] { return m.view()["data"].toObject(); };
            auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
            const auto encounter = data()["encounter"].toObject();
            const int site = encounter["site"].toInt(-1), kind = encounter["kind"].toInt(-1);
            QVERIFY(site > 0 && site <= 3 && kind >= 0 && kind < 3);
            met.insert(kind);
            const auto prior = data();
            QJsonObject visit{{"op", "visit"}, {"site", site}, {"role", 1}, {"help", kind}, {"sector", 1}};
            visit["sector"] = 2;
            QVERIFY(!play(visit));
            visit["sector"] = 1;
            visit["help"] = (kind + 1) % 3;
            QVERIFY(!play(visit));
            QCOMPARE(data(), prior);
            visit["help"] = kind;
            QVERIFY(play(visit));
            QVERIFY(!play(visit));
            QCOMPARE(data()["food"].toInt(), 4 + (site == 1 ? 2 : 0));
            QCOMPARE(data()["support"].toArray().at(kind), 3);
            QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 0}}));
            for (int left = 2; left >= 0; --left) {
                QVERIFY(play({{"op", "home"}}));
                QCOMPARE(data()["support"].toArray().at(kind), left + 1);
                QVERIFY(play({{"op", "next"}, {"route", 0}}));
                QCOMPARE(data()["support"].toArray().at(kind), left);
                if (left) QVERIFY(data()["encounter"].toObject()["kind"] != kind);
                QCOMPARE(data()["need"].toInt(), kind == 2 && left ? 0 : 1);
                QVERIFY(ChannelGame::validView(m.view()));
            }
        }
        QCOMPARE(met.size(), 3);
    }

    void echoRoutesLeadToDifferentAdvertisedCompanionsWithRealBenefits() {
        QSet<int> met;
        for (int seed = 1; seed <= 48; ++seed) {
            QJsonArray options;
            for (int choice : {0, 1}) {
                Match m(seed);
                QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
                m.id = m.view()["id"].toString();
                QVERIFY(m.act(0, "launch").accepted);
                auto data = [&] { return m.view()["data"].toObject(); };
                auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
                const int initial = data()["encounter"].toObject()["kind"].toInt();
                QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 1}}));
                QVERIFY(play({{"op", "home"}}));
                const auto contacts = data()["contacts"].toArray();
                QCOMPARE(contacts.size(), 2);
                QVERIFY(contacts[0] != contacts[1] && !contacts.contains(initial));
                if (choice == 0) options = contacts;
                QCOMPARE(contacts, options);
                auto invalid = m.view(), forged = data();
                forged["contacts"] = QJsonArray{contacts[1], contacts[0]};
                invalid["data"] = forged;
                QVERIFY(!ChannelGame::validView(invalid));
                QVERIFY(play({{"op", "next"}, {"route", choice}}));
                QVERIFY(!data().contains("contacts"));
                const auto offer = data()["encounter"].toObject();
                const int kind = offer["kind"].toInt(), site = offer["site"].toInt();
                QCOMPARE(kind, contacts[choice].toInt());
                met.insert(kind);
                QVERIFY(play({{"op", "visit"}, {"site", site}, {"role", 1}, {"help", kind}, {"sector", 2}}));
                QVERIFY(play({{"op", "home"}}));
                QVERIFY(!data()["contacts"].toArray().contains(kind));
                QVERIFY(play({{"op", "next"}, {"route", 1}}));
                const auto before = data();
                QCOMPARE(before["support"].toArray()[kind], 2);
                if (kind == 3) {
                    QVERIFY(play({{"op", "visit"}, {"site", 2}, {"role", 1}}));
                    QCOMPARE(data()["food"].toInt(), std::min(10, before["food"].toInt() + 1));
                } else if (kind == 4 || kind == 5) {
                    const int relay = before["focus"].toInt();
                    QVERIFY(relay > 0 && before["sites"].toArray()[relay].toObject()["relay"].toBool());
                    if (kind == 5) {
                        for (auto v : before["moves"].toArray()[relay].toArray()) QVERIFY(v.toInt(-1) >= 0);
                    }
                    QVERIFY(play({{"op", "visit"}, {"site", relay}, {"role", 1}}));
                    if (kind == 5) QVERIFY(data()["hp"].toInt() >= before["hp"].toInt());
                    if (kind == 4) {
                        const int count = data()["items"].toArray().size();
                        QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 0}}));
                        QCOMPARE(data()["items"].toArray().size(), count);
                        QCOMPARE(data()["copies"], 1);
                    }
                }
                QVERIFY(ChannelGame::validView(m.view()));
            }
        }
        QCOMPARE(met.size(), 6);
    }

    void echoCompanionsProtectThePartyAndOverlappingAlliesExpireIndependently() {
        for (int seed = 1; seed <= 32; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto data = [&] { return m.view()["data"].toObject(); };
            auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
            for (int sector = 1; sector <= 4; ++sector) {
                const auto before = data();
                const auto encounter = before["encounter"].toObject();
                const int site = encounter["site"].toInt(), kind = encounter["kind"].toInt();
                const auto support = before["support"].toArray();
                QCOMPARE(support[kind], 0);
                if (sector >= 3) QVERIFY(support.contains(1) && support.contains(2));
                const bool dog = support[0] != 0, drone = support[1] != 0;
                const int target = before["target"].toInt();
                const int role = target == site ? 1 : 3;
                const auto delta = before["moves"].toArray()[site].toArray()[role].toInt(99);
                if (dog) {
                    const bool rivals = site == 1 && before["escort"].toInt() < 0;
                    QVERIFY(delta >= (rivals ? -1 : 0));
                }
                QVERIFY(play({{"op", "visit"}, {"site", site}, {"role", role}, {"help", kind}, {"sector", sector}}));
                QCOMPARE(data()["hp"].toInt(), before["hp"].toInt() + delta);
                QCOMPARE(data()["last"].toObject()["lost"].toInt(), drone || target == site ? -1 : target);
                QCOMPARE(data()["support"].toArray()[kind], 3);
                QVERIFY(ChannelGame::validView(m.view()));
                QVERIFY(play({{"op", "home"}}));
                QVERIFY(play({{"op", "next"}, {"route", 0}}));
            }
        }
    }

    void echoEquipmentChangesActualOutcomesAndTheirPreviews() {
        for (int gear = 0; gear < 4; ++gear) {
            int baseline = 0;
            for (int test : {0, 1}) {
                const int equipped = test ? gear : (gear == 0 ? 1 : 0);
                Match m(32);
                QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
                m.id = m.view()["id"].toString();
                QVERIFY(m.act(0, "launch").accepted);
                auto data = [&] { return m.view()["data"].toObject(); };
                auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
                QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 3}}));
                QVERIFY(play({{"op", "home"}}));
                if (equipped) QVERIFY(play({{"op", "equip"}, {"kind", equipped}, {"sector", 1}}));
                const int hp = data()["hp"].toInt();
                QVERIFY(play({{"op", "build"}, {"kind", 1}, {"sector", 1}}));
                QVERIFY(play({{"op", "next"}, {"route", 0}}));
                QCOMPARE(data()["hp"], hp + 1);
                const auto prior = data();
                if (gear == 2) {
                    QVERIFY(play({{"op", "visit"}, {"site", prior["focus"]}, {"role", 1}}));
                    QCOMPARE(data()["need"], 0);
                }
                const auto before = data();
                // The scout avoids ambushes. A medic takes the full hit at the archive.
                const int relay = prior["sites"].toArray()[1].toObject()["relay"].toBool() ? 1 : 3;
                const int site = gear == 0 ? 1 : gear == 1 ? 3 : gear == 2 ? 0 : relay;
                const int role = gear >= 2 ? 2 : 1;
                const auto delta = before["moves"].toArray()[site].toArray()[role].toInt(99);
                QVERIFY(play({{"op", "visit"}, {"site", site}, {"role", role}}));
                QCOMPARE(data()["hp"].toInt(), before["hp"].toInt() + delta);
                const int result = gear == 0 ? data()["food"].toInt() : delta;
                if (!test)
                    baseline = result;
                else if (gear == 3)
                    QCOMPARE(result, std::min(0, baseline + 2));
                else
                    QCOMPARE(result, baseline + (gear == 2 ? 1 : 2));
                QVERIFY(ChannelGame::validView(m.view()));
            }
        }
    }

    void echoRejectsImpossibleInventoryAndPrematureOutcomes() {
        Match m(42);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(!m.act(0, "play", {{"op", "final"}, {"choice", 0}}).accepted);
        QVERIFY(!m.act(0, "play", {{"op", "drop"}, {"index", 0}}).accepted);
        auto state = m.view();
        auto data = state["data"].toObject();
        data["copies"] = 3;
        state["data"] = data;
        QVERIFY(!ChannelGame::validView(state));
        state = m.view();
        state["phase"] = "finished";
        QVERIFY(!ChannelGame::validView(state));
        QVERIFY(m.act(0, "play", {{"op", "visit"}, {"site", 0}, {"role", 3}}).accepted);
        data = m.view()["data"].toObject();
        QCOMPARE(data["copies"].toInt(), 1);
        QVERIFY(data["items"].toArray().isEmpty());
        QVERIFY(!m.act(0, "play", {{"op", "visit"}, {"site", 2}, {"role", 3}}).accepted);
        QVERIFY(m.act(0, "play", {{"op", "home"}}).accepted);
        QCOMPARE(m.view()["data"].toObject()["saved"].toInt(), 1);
    }

    void echoRelaysChangeTheRouteAndForecastEveryVisit() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        auto data = [&] { return m.view()["data"].toObject(); };
        auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
        QCOMPARE(data()["sites"].toArray().size(), 4);
        QCOMPARE(data()["need"], 0);
        QVERIFY(!play({{"op", "next"}, {"route", 1}}));
        QVERIFY(play({{"op", "visit"}, {"site", 3}, {"role", 1}}));
        QCOMPARE(data()["rescued"], 1);
        QCOMPARE(data()["target"], 0);
        const auto before = data();
        const int change = before["moves"].toArray().at(0).toArray().at(0).toInt(-99);
        QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 0}}));
        QCOMPARE(data()["hp"].toInt(), before["hp"].toInt() + change);
        QVERIFY(play({{"op", "home"}}));
        const auto routes = data()["routes"].toArray();
        QCOMPARE(routes.size(), 2);
        QVERIFY(routes[0] != routes[1]);
        QVERIFY(!play({{"op", "next"}, {"route", 2}}));
        QVERIFY(play({{"op", "next"}, {"route", 1}}));
        QCOMPARE(quint32(data()["seed"].toDouble()) % 4, quint32(routes[1].toInt()));
        QCOMPARE(data()["need"], 1);
        const auto locked = data();
        QVERIFY(!play({{"op", "visit"}, {"site", 0}, {"role", 3}}));
        QCOMPARE(data(), locked);
        int relay = 1;
        while (relay < 4 && !locked["sites"].toArray()[relay].toObject()["relay"].toBool()) ++relay;
        QVERIFY(relay < 4);
        QVERIFY(play({{"op", "visit"}, {"site", relay}, {"role", 1}}));
        QCOMPARE(data()["need"], 0);
        QVERIFY(play({{"op", "visit"}, {"site", 0}, {"role", 0}}));
        QCOMPARE(data()["clues"].toArray().size(), 2);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void echoBotsLeaveOptionalRescuesForThePlayers() {
        Match m(5);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 2}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        const auto data = [&] { return m.view()["data"].toObject(); };
        const auto encounter = data()["encounter"].toObject();
        QCOMPARE(data()["mission"], 3);
        QCOMPARE(encounter["site"], 3);
        QCOMPARE(encounter["kind"], 0);
        QVERIFY(m.act(0, "play", {{"op","visit"}, {"site",0}, {"role",1}}).accepted);
        if (m.game.computerPending()) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(data()["turn"], 0);
        QVERIFY(!data()["sites"].toArray().at(3).toObject()["used"].toBool());
        QVERIFY(m.act(0, "play", {{"op","visit"}, {"site",3}, {"role",0}, {"help",0}, {"sector",1}}).accepted);
        QCOMPARE(data()["support"].toArray().at(0), 3);
    }

    void echoBotsSecureTheMissionAfterTheArchive_data() {
        QTest::addColumn<int>("mission");
        QTest::addColumn<int>("site");
        QTest::newRow("medic at threatened camp") << 1 << 2;
        QTest::newRow("collect threatened supplies") << 2 << 1;
    }

    void echoBotsSecureTheMissionAfterTheArchive() {
        QFETCH(int, mission);
        QFETCH(int, site);
        for (int seed = 0; seed < 128; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 2}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto data = [&] { return m.view()["data"].toObject(); };
            if (data()["mission"] != mission) continue;
            QVERIFY(m.act(0, "play", {{"op","visit"}, {"site",0}, {"role",1}}).accepted);
            if (data()["target"] != site) continue;
            const auto before = data();
            QVERIFY(before["hp"].toInt() > 4);
            QVERIFY(before["moves"].toArray()[site].toArray()[mission==1 ? 2 : 0].toInt(-9) >= -3);
            QVERIFY(m.game.computerPending());
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(data()["last"].toObject()["site"].toInt(), site);
            if (mission == 1) QCOMPARE(data()["last"].toObject()["role"], 2);
            else {
                QCOMPARE(data()["missionSeat"], -1);
                QVERIFY(m.act(0, "play", {{"op","home"}}).accepted);
            }
            QCOMPARE(data()["missionSeat"], 1);
            QVERIFY(ChannelGame::validView(m.view()));
            return;
        }
        QFAIL("Expected a threatened mission site after the first clue");
    }

    void echoCompanionsStillPlayWhenTheLastHumanSeatDisconnects() {
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 4}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.game.end("disconnected", guest));
        QVERIFY(m.act(0,"play",{{"op","visit"},{"site",2},{"role",1}}).accepted);
        QVERIFY(m.game.computerPending());
        QCOMPARE(m.view()["data"].toObject()["turn"],2);
        QVERIFY(m.game.resume(guest));
        for (int i=0; i<2 && m.game.computerPending(); ++i)
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(!m.game.computerPending());
        QVERIFY(m.act(0,"play",{{"op","home"}}).accepted);
        QCOMPARE(m.view(guest)["data"].toObject()["turn"],1);
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void echoBotsLeaveTheFirstFieldDecisionToAPlayer() {
        Match m(71);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 4}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(m.act(0, "play", {{"op", "visit"}, {"site", 0}, {"role", 0}}).accepted);
        QVERIFY(m.game.computerPending());
        for (int i = 0; i < 3 && m.game.computerPending(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(!m.game.computerPending());
        QVERIFY(m.act(0, "play", {{"op", "home"}}).accepted);
        QVERIFY(m.act(0, "play", {{"op", "next"}, {"route", 0}}).accepted);
        QVERIFY(!m.game.computerPending());
        QCOMPARE(m.view()["data"].toObject()["turn"], 0);
    }

    void echoBotSeatsShareTheFirstOpportunityAcrossSectors() {
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 4}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        for (int sector = 1; sector <= 3; ++sector) {
            QVERIFY(m.act(0, "play", {{"op", "visit"}, {"site", 2}, {"role", 1}}).accepted);
            QCOMPARE(m.view()["data"].toObject()["turn"], sector);
            for (int i = 0; i < 3 && m.game.computerPending(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.computerPending());
            if (sector == 3) break;
            QVERIFY(m.act(0, "play", {{"op", "home"}}).accepted);
            QVERIFY(m.act(0, "play", {{"op", "next"}, {"route", 1}}).accepted);
        }
    }

    void echoScoutedDepotProvidesTwoDeliveries() {
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","echo"},{"capacity",1},{"teams",1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.act(0,"play",{{"op","visit"},{"site",1},{"role",1}}).accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        QCOMPARE(data()["aid"].toArray(),QJsonArray({0,2,0}));
        for (const int remaining : {1,0,0}) {
            const int before = data()["food"].toInt();
            QVERIFY(m.act(0,"play",{{"op","next"}}).accepted);
            QCOMPARE(data()["food"].toInt(),before-(data()["sector"]==4 ? 1 : 0));
            QCOMPARE(data()["aid"].toArray()[1].toInt(),remaining);
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }

    void echoCarryingEvidenceSavesARelayButCostsFood() {
        Match m(32);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(m.act(0, "play", {{"op", "visit"}, {"site", 0}, {"role", 1}}).accepted);
        QVERIFY(m.act(0, "play", {{"op", "next"}}).accepted);
        const auto d = m.view()["data"].toObject();
        QCOMPARE(d["saved"], 0);
        QCOMPARE(d["items"].toArray(), QJsonArray{0});
        QCOMPARE(d["food"], 4);
        QCOMPARE(d["need"], 0);
        QVERIFY(m.act(0, "play", {{"op", "drop"}, {"index", 0}}).accepted);
        QVERIFY(m.view()["data"].toObject()["clues"].toArray().isEmpty());
    }

    void echoRejectsCorruptForecastsAndPhantomRescues() {
        Match m(27);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        auto state = m.view();
        const auto d = state["data"].toObject();
        for (auto bad : {QJsonObject{{"rescued", 1}}, QJsonObject{{"need", 2}}, QJsonObject{{"focus", 4}},
                         QJsonObject{{"gear", QJsonArray{0, 1}}}, QJsonObject{{"gear", QJsonArray{4}}},
                         QJsonObject{{"rooms", QJsonArray{1}}}, QJsonObject{{"support", QJsonArray{0, 2, 0, 0, 0, 0}}},
                         QJsonObject{{"support", QJsonArray{3, 3, 3, 0, 0, 0}}}, QJsonObject{{"encounter", QJsonObject{}}},
                         QJsonObject{{"routes", QJsonArray{0, 2}}}, QJsonObject{{"moves", QJsonArray{}}}}) {
            auto invalid = d;
            invalid.insert(bad.begin().key(), bad.begin().value());
            state["data"] = invalid;
            QVERIFY(!ChannelGame::validView(state));
        }
    }

    void echoDefeatAfterARescueStillReachesTheScoreboard() {
        for (int seed = 0; seed < 64; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 1}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto visit = [&](int site, int role) {
                return m.act(0, "play", {{"op", "visit"}, {"site", site}, {"role", role}}).accepted;
            };
            QVERIFY(visit(0, 3));
            QVERIFY(visit(3, 0));
            if (!visit(1, 2) || m.view()["phase"] != "finished") continue;
            const auto d = m.view()["data"].toObject();
            QCOMPARE(d["hp"], 0);
            QCOMPARE(d["rescued"], 1);
            QVERIFY(ChannelGame::validView(m.view()));
            QVERIFY(m.view()["winner"].toString().isEmpty());
            return;
        }
        QFAIL("Expected a route that exhausts health on the last visit");
    }

    void echoTeamExpeditionsRequireCorroborationAndHumanChoices() {
        QSet<int> endings, missions, puzzles, partitions, wiring;
        bool late = false;
        QSet<int> misleadingFirst;
        for (int seed = 0; seed < 288; ++seed) {
            Match m(seed);
            const int seats = 1 + seed % 4, humans = 1 + seed / 4 % seats;
            const QStringList people{owner, guest, observer, QString(64, 'd')};
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", seats}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            for (int i = 1; i < humans; ++i)
                QVERIFY(
                    m.game.act(m.id, m.view()["round"].toInt(), people[i], people[i], "join", {}, m.now++).accepted);
            if (seed >= 256) QVERIFY(m.act(0, "resize", {{"mode","radio"}}).accepted);
            QVERIFY(m.act(0, "launch").accepted);
            for (int step = 0; step < 80; ++step) {
                const auto state = m.view(), d = state["data"].toObject();
                QVERIFY(ChannelGame::validView(state));
                if (d["stage"] != "puzzle" || state["mode"] != "radio")
                    for (int i = 1; i < humans; ++i) QCOMPARE(d, m.view(people[i])["data"].toObject());
                const int mission = d["mission"].toInt(-1);
                QVERIFY(mission >= 0 && mission < 4);
                missions.insert(mission);
                QVERIFY(d["missionSeat"].isDouble());
                QVERIFY(!d.contains("results"));
                if (d["stage"] != "puzzle") QVERIFY(!d.contains("panel"));
                if (d["stage"] != "final") QVERIFY(d["choices"].toArray().isEmpty());
                const int seat = d["turn"].toInt();
                QCOMPARE(m.game.computerPending(), seat >= humans);
                if (d["stage"] == "final") break;
                if (seat >= humans) {
                    QVERIFY(m.game.advanceComputer(m.now++).accepted);
                    continue;
                }
                const auto play = [&](QJsonObject in) {
                    return m.game
                        .act(m.id, m.view(people[seat])["round"].toInt(), people[seat], people[seat], "play", in,
                             m.now++)
                        .accepted;
                };
                if (d["stage"] == "puzzle") {
                    QVERIFY(d["missionSeat"].toInt(-1) >= 0);
                    QCOMPARE(d["saved"], 3);
                    auto panel = d["panel"].toArray();
                    QCOMPARE(panel.size(), 5);
                    if (state["mode"] == "radio") {
                        for (int k = 1; k <= 4; ++k) {
                            int count = 0;
                            for (int i = 0; i < humans; ++i) {
                                auto individual=m.view(people[i]);
                                QVERIFY(ChannelGame::validView(individual));
                                auto hint=individual["data"].toObject()["panel"].toArray()[k].toInt();
                                if (i==seat && humans>1) QCOMPARE(hint,-1);
                                if (hint>=0) { panel[k] = hint; ++count; }
                            }
                            QCOMPARE(count,1);
                        }
                        if (humans == 2) {
                            const auto helper = people[1 - seat];
                            QVERIFY(m.game.end("disconnected", helper));
                            const auto solo = m.view(people[seat]);
                            QVERIFY(ChannelGame::validView(solo));
                            QCOMPARE(solo["data"].toObject()["panel"].toArray(), panel);
                            QVERIFY(m.game.resume(helper));
                            QCOMPARE(m.view(people[seat])["data"].toObject()["panel"].toArray()[1].toInt(), -1);
                        }
                    }
                    puzzles.insert(panel[0].toInt());
                    if (panel[0] == 0) {
                        // Each elbow connects adjacent ports in clockwise order, starting at north.
                        auto port = [&](int cell, int direction) {
                            const int start = panel[cell + 1].toInt();
                            return start == direction || (start + 1) % 4 == direction;
                        };
                        wiring.insert(4 * panel[1].toInt() + panel[2].toInt());
                        int edges = 0;
                        for (int cell = 0; cell < 4; ++cell) {
                            const int horizontal = cell%2 ? 3 : 1, vertical = cell<2 ? 2 : 0;
                            QCOMPARE(port(cell,horizontal),port(cell^1,(horizontal+2)%4));
                            QCOMPARE(port(cell,vertical),port(cell^2,(vertical+2)%4));
                            edges += port(cell,horizontal) + port(cell,vertical);
                        }
                        QCOMPARE(edges,6); // Three connections join four elbows.
                    }
                    QVERIFY(!play({{"op", "final"}, {"choice", 0}}));
                    QVERIFY(!play({{"op", "solve"}, {"tiles", QJsonArray{0, 1, 2}}}));
                    auto tiles = panel;
                    tiles.removeFirst();
                    if (panel[0] == 3) {
                        for (int i = 1; i < 4; ++i) QVERIFY(tiles[i] != tiles[i - 1]);
                    } else if (panel[0] == 4) {
                        QVERIFY(std::count(tiles.cbegin(), tiles.cend(), QJsonValue(1)) >= 2 && tiles.contains(0));
                    } else if (panel[0] == 5) {
                        // Enumerate the splits without assuming the generator's chosen solution.
                        const auto weights = tiles;
                        int split = 0;
                        for (int mask = 1; mask < 8; ++mask) {
                            int sum = 0;
                            for (int j = 0; j < 4; ++j) sum += (mask & (1 << j) ? 1 : -1) * weights[j].toInt();
                            if (sum == 0) {
                                QCOMPARE(split, 0);
                                split = mask;
                            }
                        }
                        QVERIFY(split);
                        for (int j = 0; j < 4; ++j) tiles[j] = (split >> j) & 1;
                        partitions.insert(std::count(tiles.cbegin(), tiles.cend(), QJsonValue(1)) == 2 ? 2 : 1);
                        QVERIFY(!play({{"op", "solve"}, {"tiles", weights}}));
                    }
                    auto wrong = tiles;
                    wrong[0] = panel[0].toInt() >= 4 ? 1 - wrong[0].toInt() : (wrong[0].toInt() + 1) % 4;
                    QVERIFY(!play({{"op", "solve"}, {"tiles", wrong}}));
                    QCOMPARE(m.view()["data"], d);
                    QVERIFY(play({{"op", "solve"}, {"tiles", tiles}}));
                    QCOMPARE(m.view()["data"].toObject()["turn"], (seat + 1) % humans);
                    QVERIFY(!play({{"op", "solve"}, {"tiles", tiles}}));
                } else if (d["stage"] == "bunker") {
                    if (d["saved"] == 3) {
                        QVERIFY(d["missionSeat"] == -1);
                        late = true;
                    }
                    if (mission == 3 && d["missionSeat"] == -1 && d["saved"] == 3)
                        QVERIFY(play({{"op", "build"}, {"sector", d["sector"]}, {"kind", 0}}));
                    else
                        QVERIFY(play({{"op", "next"}, {"route", d["hp"].toInt() < 5 ? 1 : 0}}));
                } else if (d["saved"] == 3 && d["missionSeat"] == -1 && !d["items"].toArray().size()) {
                    int site = mission == 0 ? 3 : mission == 1 ? 2 : 1;
                    QVERIFY(play({{"op", "visit"}, {"site", site}, {"role", mission == 1 ? 2 : 1}}));
                } else if (d["saved"] == 3) {
                    QVERIFY(play({{"op", "home"}}));
                } else if (d["sites"].toArray()[0].toObject()["used"].toBool() || d["focus"].toInt() < 0) {
                    QVERIFY(play({{"op", "home"}}));
                } else {
                    const int site = d["focus"].toInt(), role = d["role"].toInt();
                    const auto delta = d["moves"].toArray().at(site).toArray().at(role);
                    QVERIFY(delta.isDouble());
                    QVERIFY(play({{"op", "visit"}, {"site", site}, {"role", role}}));
                    QCOMPARE(m.view()["data"].toObject()["hp"].toInt(), d["hp"].toInt() + delta.toInt());
                }
            }
            const auto d = m.view()["data"].toObject();
            QCOMPARE(d["stage"], "final");
            const int decider = d["turn"].toInt(-1);
            QVERIFY(decider >= 0 && decider < humans);
            QVERIFY(!m.game.computerPending());
            const auto clues = d["clues"].toArray(), choices = d["choices"].toArray();
            QCOMPARE(clues.size(), 3);
            int solution = -1;
            for (int i = 0; i < 3; i++)
                for (int j = 0; j < i; j++) {
                    QVERIFY(clues[i] != clues[j]);
                    if (clues[i].toInt() / 3 == clues[j].toInt() / 3) solution = clues[i].toInt() / 3;
                }
            QVERIFY(solution >= 0);
            endings.insert(solution);
            if (clues[0].toInt() / 3 != solution) misleadingFirst.insert(solution);
            const int correct =
                int(std::find(choices.cbegin(), choices.cend(), QJsonValue(solution)) - choices.cbegin());
            QVERIFY(correct < 3);
            const int answer = (correct + seed % 2) % 3;
            QVERIFY(m.game.act(m.id, m.view(people[decider])["round"].toInt(), people[decider], people[decider],
                               "play", {{"op", "final"}, {"choice", answer}}, m.now++).accepted);
            QCOMPARE(m.view()["phase"], "finished");
            const auto outcome = m.view()["data"].toObject();
            const auto rows = outcome["results"].toArray();
            QCOMPARE(rows.size(), seats);
            int cluesClaimed = 0, rescues = 0, repairs = 0;
            for (int i = 0; i < seats; ++i) {
                const auto row = rows[i].toArray();
                QCOMPARE(row.size(), 4);
                cluesClaimed += row[0].toInt();
                rescues += row[1].toInt();
                repairs += row[3].toInt();
                QCOMPARE(m.view()["players"].toArray()[i].toObject()["score"].toInt(),
                         row[0].toInt() * 3 + 2 * std::min(2, row[1].toInt()) + std::min(3, row[2].toInt()) +
                             2 * row[3].toInt() + 2 * (outcome["missionSeat"] == i));
            }
            QVERIFY(outcome["missionSeat"].toInt(-1) >= 0 && outcome["missionSeat"].toInt() < seats);
            QCOMPARE(cluesClaimed, 3);
            QCOMPARE(rescues, outcome["rescued"].toInt());
            QCOMPARE(repairs, outcome["rooms"].toArray().size() + 1);
            auto corrupted = m.view();
            auto forged = outcome;
            forged["results"] = QJsonArray{};
            corrupted["data"] = forged;
            QVERIFY(!ChannelGame::validView(corrupted));
            corrupted = m.view();
            auto players = corrupted["players"].toArray();
            auto player = players[0].toObject();
            player["score"] = 10000;
            players[0] = player;
            corrupted["players"] = players;
            QVERIFY(!ChannelGame::validView(corrupted));
            QCOMPARE(m.view()["winner"].toString(), seed % 2 ? QString{} : owner);
            QVERIFY(ChannelGame::validView(m.view()));
            QVERIFY(!m.act(0, "play", {{"op", "final"}, {"choice", 0}}).accepted);
        }
        QCOMPARE(missions.size(), 4);
        QCOMPARE(wiring.size(), 4);
        QCOMPARE(puzzles.size(), 6);
        QCOMPARE(partitions.size(), 2);
        QVERIFY(late);
        QCOMPARE(endings.size(), 4);
        QCOMPARE(misleadingFirst.size(), 4);
    }

    void echoStartsWithAPlayableFirstMoveAndProtectsTheSolution() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", 2}, {"teams", 1}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(m.act(0, "launch").accepted);
        const auto initial = m.view();
        QVERIFY(ChannelGame::validView(initial));
        const auto d = initial["data"].toObject();
        QCOMPARE(d["stage"].toString(), "field");
        QCOMPARE(d["turn"].toInt(), 0);
        QCOMPARE(d["sites"].toArray().size(), 4);
        QVERIFY(d["clues"].toArray().isEmpty());
        QVERIFY(!d.contains("solution"));
        QVERIFY(
            !m.act(1, "play", {{"op", "visit"}, {"site", 0}, {"role", 0}}, m.view(guest)["round"].toInt()).accepted);
        QVERIFY(!m.act(0, "play", {{"op", "visit"}, {"site", 4}, {"role", 0}}).accepted);
        QVERIFY(m.act(0, "play", {{"op", "visit"}, {"site", 0}, {"role", 1}}).accepted);
        const auto after = m.view()["data"].toObject();
        QCOMPARE(after["turn"].toInt(), 1);
        QCOMPARE(after["food"].toInt(), d["food"].toInt() - 1);
        QCOMPARE(after["clues"].toArray().size(), 1);
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void stormDeploymentsSpendOnlyTheActingPlayersEnergy() {
        Match m(73);
        QVERIFY(!m.game.start(owner, "Host", 0, 500, {{"game","storm"},{"capacity",3},{"teams",2}}));
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","storm"},{"capacity",4},{"teams",2}}));
        m.id = m.view()["id"].toString();
        QCOMPARE(m.game.protocol(), QString("arcade.storm.1"));
        QVERIFY(!m.act(0,"resize",{{"capacity",5}}).accepted);
        QVERIFY(m.act(0,"resize",{{"capacity",2}}).accepted);
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(!m.game.computerPending());
        const auto initial = m.view();
        for (auto bad : {QJsonObject{{"op","deploy"},{"lane",0},{"kind",-1}},
                         QJsonObject{{"op","deploy"},{"lane",3},{"kind",0}},
                         QJsonObject{{"op","deploy"},{"lane",0.5},{"kind",1}},
                         QJsonObject{{"op","deploy"},{"lane",0},{"kind",1},{"owner",1}}})
            QVERIFY(!m.act(0,"play",bad).accepted);
        QCOMPARE(m.view(),initial);
        const QJsonObject deploy{{"op","deploy"},{"lane",0},{"kind",2}};
        QVERIFY(m.act(0,"play",deploy).accepted);
        QVERIFY(m.game.computerPending());
        QVERIFY(!m.act(0,"play",deploy).accepted);
        QCOMPARE(m.view()["data"].toObject()["power"].toInt(),200);
        QCOMPARE(m.view(guest)["data"].toObject()["power"].toInt(),600);
        QVERIFY(m.act(1,"play",deploy,m.view(guest)["round"].toInt()).accepted);
        QCOMPARE(m.view()["data"].toObject()["units"],m.view(guest)["data"].toObject()["units"]);
        auto badView = m.view();
        auto data = badView["data"].toObject();
        auto units = data["units"].toArray();
        units.append(units.first());
        data["units"] = units;
        badView["data"] = data;
        QVERIFY(!ChannelGame::validView(badView));
        for (int i=0;i<50;++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto end = m.view()["data"].toObject();
        QVERIFY(end["units"].toArray().size() <= 1);
        QCOMPARE(end, m.view(guest)["data"].toObject());
    }

    void stormBonusRotatesAndTheFirstTeamToSixtyWins() {
        Match m(41);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const int first = m.view()["data"].toObject()["wind"].toInt();
        for (int lane=0;lane<3;++lane)
            QVERIFY(m.act(0,"play",{{"op","deploy"},{"kind",0},{"lane",lane}}).accepted);
        for (int i=1;i<=360 && m.game.active();++i) {
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto v=m.view();
            QVERIFY(ChannelGame::validView(v));
            if (i==75) QVERIFY(v["data"].toObject()["wind"].toInt()!=first);
        }
        QCOMPARE(m.view()["winner"].toString(),owner);
        QCOMPARE(m.view()["data"].toObject()["points"].toArray().first().toInt(),60);
        QVERIFY(!m.game.computerPending());
    }

    void stormBotsFinishSeededMatchesWithBoundedTeams() {
        for (int n : {2,4,6,8,10,12}) {
            Match m(57);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",n},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.act(0,"play",{{"op","deploy"},{"lane",1},{"kind",1}}).accepted);
            // A contested crossing can deny both sides income. Check a full
            // match even with both reinforcement queues saturated.
            for (int t=0;t<4500 && m.game.active();++t) {
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                if (t%8==0) QVERIFY(ChannelGame::validView(m.view()));
            }
            QCOMPARE(m.view()["phase"].toString(),QString("finished"));
            QVERIFY(ChannelGame::validView(m.view()));
        }
    }
    void forestViewEnforcesBothByteBudgetsIndependently() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","forest"},{"capacity",8},{"teams",4}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(0,"launch").accepted);
        auto view=m.view();
        auto data=view["data"].toObject();
        auto pad=[](QJsonObject& json,qsizetype bytes) {
            json.insert("extra","");
            const auto used=QJsonDocument(json).toJson(QJsonDocument::Compact).size();
            json.insert("extra",QString(bytes-used,'a'));
        };
        pad(data,16*1024);
        view.insert("data",data);
        QVERIFY(ChannelGame::validView(view));
        pad(data,16*1024+1);
        view.insert("data",data);
        QVERIFY(!ChannelGame::validView(view));
        view=m.view();
        pad(view,48*1024);
        QVERIFY(ChannelGame::validView(view));
        pad(view,48*1024+1);
        QVERIFY(!ChannelGame::validView(view));
    }

    void forestSubstitutesKeepAnIceStormInReserve() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","forest"},{"capacity",3},{"teams",1}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.game.act(m.id,m.view()["round"].toInt(),observer,"Third","join",{},m.now++).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data=[&] { return m.view()["data"].toObject(); };
        const auto card=data()["offers"].toArray().at(0).toArray().at(1);
        QVERIFY(m.act(0,"play",{{"op","card"},{"wave",1},{"card",card}}).accepted);
        QVERIFY(m.game.advanceComputer(m.now++).changed);
        QCOMPARE(data()["phase"].toString(),"fight");
        QVERIFY(m.game.end("disconnected",guest));
        QVERIFY(m.game.end("disconnected",observer));
        // Five scouts, no towers. Both substitutes see the same incoming group.
        for (int tick=1;tick<=40;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto attackers=data()["mobs"].toArray();
        QCOMPARE(attackers.size(),5);
        for (const auto& unit:attackers) QVERIFY(unit.toObject()["slow"].toInt()>0);
        const auto skills=data()["skill"].toArray();
        QCOMPARE(skills.at(0).toInt(),0);
        QCOMPARE(skills.at(1).toInt()+skills.at(2).toInt(),110);
        // Once the first storm has ended the second defender can take over.
        for (int tick=41;tick<=80;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto followUp=data()["skill"].toArray();
        QCOMPARE(followUp.at(1).toInt()+followUp.at(2).toInt(),70+110);
    }

    void forestSleepsBetweenBotPreparationAndLastHumanConfirmation() {
        for (const int seats : {2, 4}) {
            Match m(73);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","forest"},{"capacity",seats},{"teams",1}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            if (seats > 2) {
                QVERIFY(m.game.computerPending());
                QVERIFY(m.game.advanceComputer(m.now++).changed);
            }
            QVERIFY(!m.game.computerPending());
            QVERIFY(m.act(0,"play",{{"op","ready"}}).accepted);
            const auto before = m.view();
            QVERIFY(!m.game.computerPending());
            QVERIFY(!m.game.advanceComputer(m.now+10000).accepted);
            QCOMPARE(m.view(),before);
            m.now += 10001;
            QVERIFY(m.act(1,"play",{{"op","ready"}},m.view(guest)["round"].toInt()).accepted);
            QVERIFY(m.game.computerPending());
            QVERIFY(m.game.advanceComputer(m.now++).changed);
            QCOMPARE(m.view()["data"].toObject()["phase"].toString(),"fight");
            for (int i=0; i<1000 && m.game.computerPending(); ++i)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.computerPending());
            QCOMPARE(m.view()["data"].toObject()["phase"].toString(),"build");
        }
    }

    void soloPilotsNeverDrawARescueWithoutTeammates() {
        for (const int seats:{2,4,16}) for (int seed=1;seed<=32;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","neon"},{"capacity",seats},{"teams",seats}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.view()["mode"]!="rescue");
        }
    }

    void squadsReceiveTheSameAutomaticCampaignAtBothEndsOfTheLobbyRange() {
        for (const int seats:{2,16}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","evac"},{"capacity",seats},{"teams",1}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(!m.act(0,"resize",{{"duration",600}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view(), other=m.view(guest);
            const auto contract=other["data"].toObject()["contract"].toArray();
            QCOMPARE(contract,view["data"].toObject()["contract"].toArray());
            QCOMPARE(contract[1],seats==2 ? 10 : 15);
            QCOMPARE(other["duration"],seats==2 ? 1200 : 1800);
        }
    }

    void cancelledLobbyStillGivesGuestsAValidReplaySource() {
        Match m(73);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","word"},{"capacity",2},{"teams",2}}));
        m.id=m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.game.end("cancelled"));
        const auto cancelled=m.view(guest);
        QCOMPARE(cancelled["phase"],"cancelled");
        QVERIFY(ChannelGame::validView(cancelled));
    }

    void roundSetupChoosesTheSameObjectiveAndClockForEveryone() {
        QSet<QString> seen;
        for (int seed=1;seed<=64;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","neon"},{"capacity",4},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(!m.view().contains("durations"));
            QVERIFY(!m.act(0,"resize",{{"duration",120}}).accepted);
            QVERIFY(!m.act(0,"resize",{{"mode","control"}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=m.view(), other=m.view(guest);
            const auto mode=view["mode"].toString("classic");
            QCOMPARE(other["mode"],view["mode"]);
            QCOMPARE(view["duration"].toInt(),mode=="classic" ? 180 : 240);
            QCOMPARE(other["data"].toObject()["seconds"],view["duration"]);
            QVERIFY(ChannelGame::validView(other));
            if (seen.contains(mode)) continue;
            seen.insert(mode);
            if (mode!="classic") QCOMPARE(other["data"].toObject()["objective"].toArray().size(),4);
            for (int tick=0;tick<2400 && m.game.active();++tick) {
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                if (tick<250 || tick%100==0) QVERIFY(ChannelGame::validView(m.view(guest)));
            }
            QCOMPARE(m.view()["phase"],"finished");
            QVERIFY(ChannelGame::validView(m.view(guest)));
        }
        QCOMPARE(seen,QSet<QString>({"classic","core","control","rescue","escort"}));
    }

    void lobbyTimeLimitsMatchTheGameClock_data() {
        QTest::addColumn<QString>("title");
        QTest::addColumn<QJsonArray>("choices");
        QTest::newRow("trail") << QString("trail") << QJsonArray{90,150,240};
        QTest::newRow("neon") << QString("neon") << QJsonArray{120,180,240};
        QTest::newRow("word") << QString("word") << QJsonArray{60,90,120};
        QTest::newRow("draw") << QString("draw") << QJsonArray{30,45,60};
    }
    void lobbyTimeLimitsMatchTheGameClock() {
        QFETCH(QString, title);
        QFETCH(QJsonArray, choices);
        for (const auto& limit : choices) {
            Match m(73);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game",title},{"teams",2},{"capacity",2},{"duration",limit},{"mode","classic"}}));
            m.id = m.view()["id"].toString();
            QCOMPARE(m.view()["duration"],limit);
            QVERIFY(!m.view().contains("durations"));
            QVERIFY(m.act(1,"join").accepted);
            for (const auto& candidate:choices) {
                QVERIFY(!m.act(1,"resize",{{"duration",candidate}}).accepted);
                QVERIFY(!m.act(0,"resize",{{"duration",candidate}}).accepted);
            }
            QCOMPARE(m.view(guest)["duration"], limit);
            QVERIFY(!m.view(guest).contains("durations"));
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(!m.act(0,"resize",{{"duration",choices[0]}}).accepted);
            QVERIFY(!m.view().contains("durations"));
            const bool party = title == "word" || title == "draw";
            if (party) {
                QVERIFY(!m.game.computerPending());
                QVERIFY(m.act(title == "word" ? 1 : 0,"play",{{"op","select"},{"index",0}}).accepted);
            }
            const auto data = [&] { return m.view(guest)["data"].toObject(); };
            QCOMPARE(data()["seconds"], limit);
            auto invalid = m.view();
            auto forged = invalid["data"].toObject();
            forged["seconds"] = limit.toInt() + 1;
            invalid["data"] = forged;
            QVERIFY(!ChannelGame::validView(invalid));
            for (int tick = 1; tick < limit.toInt() * 10; ++tick)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(data()["seconds"].toInt(), 1);
            QVERIFY(ChannelGame::validView(m.view(guest)));
            QVERIFY(m.game.advanceComputer(m.now++).changed);
            QCOMPARE(data()["seconds"].toInt(-1), 0);
            QVERIFY(ChannelGame::validView(m.view(guest)));
            if (party) {
                QCOMPARE(data()["phase"].toInt(), 2);
                for (int i=0; i<48; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                QCOMPARE(data()["phase"].toInt(), 0);
                QCOMPARE(data()["seconds"], limit);
                QVERIFY(!m.game.computerPending());
            } else {
                QCOMPARE(m.view()["phase"].toString(), "finished");
            }
        }
    }

    void rejectsInvalidLimitsAtCreationInLobbyAndOnReceipt() {
        for (const auto& title : {"draw","word","neon","trail","forest"}) {
            const QJsonObject config{{"game",title},{"teams",2},{"capacity",2}};
            Match m(11);
            QVERIFY(m.game.start(owner, "Host", 0, 500, config));
            const auto original = m.view();
            m.id = original["id"].toString();
            if (QString(title) == "forest") {
                QVERIFY(!original.contains("duration"));
                QVERIFY(!original.contains("durations"));
                QVERIFY(!m.act(0,"resize",{{"duration",90}}).accepted);
            }
            for (const auto& limit : QJsonArray{0, -1, 15, 45.25, 241, "90", true, QJsonValue::Null}) {
                auto invalid = config;
                invalid["duration"] = limit;
                Match another(11);
                QVERIFY(!another.game.start(owner,"Host",0,500,invalid));
                QVERIFY(!m.act(0,"resize",{{"duration",limit}}).accepted);
                auto forged = original;
                forged["duration"] = limit;
                QVERIFY(!ChannelGame::validView(forged));
                QCOMPARE(m.view(),original);
            }
        }
    }

    void neonObjectiveDuelsHaveReservesForTheChosenDuration() {
        for (const auto& mode : Arcade::modes("neon")) {
            if (mode=="classic") continue;
            for (const auto seconds : Arcade::durations("neon")) {
                Match m(15);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","neon"},{"capacity",2},{"teams",2},
                                                       {"mode",mode},{"duration",seconds}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(1,"join").accepted);
                QVERIFY(m.act(0,"launch").accepted);
                const auto data=m.view(guest)["data"].toObject();
                const int lives=seconds.toInt()/60;
                QCOMPARE(data["maxLives"].toInt(2),lives);
                for (const auto& pilot : data["pilots"].toArray()) QCOMPARE(pilot.toArray()[4],lives);
                QVERIFY(ChannelGame::validView(m.view(guest)));
            }
        }
    }

    void neonPickupsAndMovingObjectivesStayReachable() {
        for (int seats=2; seats<=16; ++seats) for (int seed=1; seed<=8; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","neon"},{"capacity",seats},{"teams",Arcade::teamCount("neon",seats)},{"mode","control"}}));
            m.id=m.view()["id"].toString();
            QVERIFY(!m.act(0,"resize",{{"mode","core"}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            const auto view=[&] { return m.view()["data"].toObject(); };
            const auto data=view();
            const auto rows=data["map"].toArray();
            const int n=rows.size();
            QByteArray floor;
            for (const auto& row : rows) floor+=row.toString().toLatin1();
            QCOMPARE(floor.size(),n*n);
            const auto cell=[&](const QJsonArray& p) { return int(p[0].toDouble())+n*int(p[1].toDouble()); };
            markReachable(floor,n,cell(data["pilots"].toArray().at(0).toArray()));
            const auto check=[&](const QJsonArray& p) {
                const int index=cell(p);
                QVERIFY2(floor.at(index)=='x', qPrintable(QString("seats %1 seed %2 cell %3,%4")
                     .arg(seats).arg(seed).arg(index%n).arg(index/n)));
            };
            for (const auto& g : data["gems"].toArray()) check(g.toArray());
            check(data["objective"].toArray());
            for (int i=0; i<180; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto next=view()["objective"].toArray();
            QVERIFY(cell(next)!=cell(data["objective"].toArray()));
            check(next);
        }
    }

    void hostSelectsObjectivesAndGuestsCannotChangeThem_data() {
        QTest::addColumn<QString>("title");
        QTest::addColumn<QString>("mode");
        for (auto mode : {"relay", "flip"})
            QTest::newRow(mode) << QString("draw") << QString(mode);
        QTest::newRow("hints") << QString("word") << QString("hints");
    }

    void hostSelectsObjectivesAndGuestsCannotChangeThem() {
        QFETCH(QString, title);
        QFETCH(QString, mode);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game",title},{"teams",2},{"capacity",4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(!m.act(1,"resize",{{"mode",mode}}).accepted);
        QVERIFY(!m.act(0,"resize",{{"mode","invalid"}}).accepted);
        QVERIFY(m.act(0,"resize",{{"mode",mode}}).accepted);
        QCOMPARE(m.view(guest)["mode"].toString(), mode);
        QVERIFY(m.act(0,"launch").accepted);
        auto state = [&] { return m.view(guest)["data"].toObject(); };
        QVERIFY(ChannelGame::validView(m.view(guest)));
        if (title == "draw") {
            QVERIFY(m.act(0,"play",{{"op","select"},{"index",0}}).accepted);
            QVERIFY(m.act(0,"play",{{"op","ink"},{"points",QJsonArray{-1,5001}}}).accepted);
            if (mode == "flip") {
                QVERIFY(m.act(0,"play",{{"op","frame"}}).accepted);
                QCOMPARE(state()["other"].toArray(),QJsonArray({-1,5001}));
                QVERIFY(state()["strokes"].toArray().isEmpty());
                QVERIFY(m.act(0,"play",{{"op","frame"}}).accepted);
                QCOMPARE(state()["strokes"].toArray().size(),2);
            } else {
                QCOMPARE(state()["mask"].toString(), QString());
                QVERIFY(m.act(1,"play",{{"op","guess"},{"text","Castle"}},m.view(guest)["round"].toInt()).accepted);
                QCOMPARE(state()["phase"].toInt(), 2);
                QVERIFY(!state().contains("gallery"));
            }
        }
    }

    void relayCarriesCaptionsAndRevealsTheGalleryOnlyAtTheEnd() {
        Match m(25);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","draw"},{"teams",2},{"capacity",4},{"mode","relay"}}));
        m.id = m.view()["id"].toString();
        const QStringList people{owner, guest, observer, QString(64, 'd')};
        for (int i = 1; i < people.size(); ++i)
            QVERIFY(m.game.act(m.id, 1, people[i], "Guest", "join", {}, m.now++).accepted);
        QVERIFY(m.act(0, "launch").accepted);
        auto play = [&](int seat, QJsonObject input) {
            return m.game.act(m.id, m.view(people[seat])["round"].toInt(), people[seat], "Guest",
                              "play", input, m.now++).accepted;
        };
        const QStringList captions{"RED", "BLUE", "SUN", "MOON"};
        QJsonArray expected;
        QSet<int> artists;
        for (int i = 0; i < captions.size(); ++i) {
            const auto data = m.view()["data"].toObject();
            const int writer = data["author"].toInt(), reader = data["turn"].toInt();
            artists.insert(writer);
            if (!i) QVERIFY(play(writer, {{"op","select"},{"index",0}}));
            const auto prompt = m.view(people[writer])["data"].toObject()["mask"].toString();
            QVERIFY(!prompt.isEmpty());
            if (i) QCOMPARE(prompt, captions[i - 1]);
            QVERIFY(m.view(people[reader])["data"].toObject()["mask"].toString().isEmpty());
            const QJsonArray stroke{-1, 23 + i};
            QVERIFY(play(writer, {{"op","ink"},{"points",stroke}}));
            QVERIFY(!play((reader + 1) % 4, {{"op","guess"},{"text","Early"}}));
            QVERIFY(play(reader, {{"op","guess"},{"text",captions[i]}}));
            QVERIFY(!m.view()["data"].toObject().contains("gallery"));
            expected.append(QJsonArray{writer, prompt, captions[i], stroke});
            for (int tick = 0; tick < 48; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(ChannelGame::validView(m.view()));
        }
        QCOMPARE(artists.size(), 4);
        QCOMPARE(m.view()["phase"].toString(), QString("finished"));
        QCOMPARE(m.view()["data"].toObject()["round"].toInt(), 4);
        for (const auto& person : people)
            QCOMPARE(m.view(person)["data"].toObject()["gallery"].toArray(), expected);
    }

    void sketchSurvivesArtistLeavingWithAWordWithoutATemplate() {
        Match m(27);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","draw"},{"teams",2},{"capacity",2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        QVERIFY(m.act(0,"play",{{"op","select"},{"index",1}}).accepted);
        const auto answer = m.view()["data"].toObject()["mask"].toString();
        const auto hidden = m.view(guest)["data"].toObject()["mask"].toString();
        QVERIFY(answer != hidden);
        QVERIFY(m.game.end("disconnected", owner));
        for (int tick = 0; tick < 25; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QCOMPARE(m.view(guest)["data"].toObject()["mask"].toString(), hidden);
        QVERIFY(m.game.resume(owner));
        QCOMPARE(m.view()["data"].toObject()["mask"].toString(), answer);
        QVERIFY(m.act(0,"play",{{"op","ink"},{"points",QJsonArray{-1,23}}}).accepted);
        QVERIFY(ChannelGame::validView(m.view(guest)));
    }

    void uniqueClueSpeedsUpTheSubstituteWithoutSharingItWithOpponents() {
        for (bool duplicate : {false,true}) {
            Match m(15);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","word"},{"teams",2},{"capacity",6}}));
            m.id=m.view()["id"].toString();
            const QStringList ids{owner,guest,observer,QString(64,'d'),QString(64,'e')};
            for (int i=1;i<ids.size();++i)
                QVERIFY(m.game.act(m.id,1,ids[i],"Guest","join",{},m.now++).accepted);
            QVERIFY(m.act(0,"resize",{{"mode","hints"}}).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.act(1,"play",{{"op","select"},{"index",0}}).accepted);
            QVERIFY(m.game.end("disconnected",owner));
            for (int i : {2,4}) {
                if (i==4 && !duplicate) break;
                QVERIFY(m.game.act(m.id,m.view(ids[i])["round"].toInt(),ids[i],"Guest","play",
                                   {{"op","hint"},{"text","Yellow"}},m.now++).accepted);
            }
            // At three seconds of the two-minute hint round only a unique
            // clue has given the replacement time to make a guess.
            for (int t=0;t<30;++t) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            auto view=m.view(guest)["data"].toObject();
            QVERIFY(view["hints"].toArray().isEmpty());
            QCOMPARE(view["attempts"].toArray()[0].toInt(),duplicate?0:1);
        }
    }

    void hintsArePrivateAndDuplicatesDisappear() {
        Match m(15);
        QVERIFY(m.game.start(owner,"Host",0,500,{{"game","word"},{"teams",2},{"capacity",6}}));
        m.id=m.view()["id"].toString();
        const QStringList ids{owner,guest,observer,QString(64,'d'),QString(64,'e')};
        for(int i=1;i<ids.size();++i)
            QVERIFY(m.game.act(m.id,1,ids[i],"Guest","join",{},m.now++).accepted);
        QVERIFY(m.act(0,"resize",{{"mode","hints"}}).accepted);
        QVERIFY(m.act(0,"launch").accepted);
        auto play=[&](int i, QJsonObject input){
            return m.game.act(m.id,m.view(ids[i])["round"].toInt(),ids[i],"Guest","play",input,m.now++).accepted;
        };
        QVERIFY(play(1,{{"op","select"},{"index",0}}));
        auto disguised=m.view(guest)["data"].toObject()["mask"].toString();
        disguised.insert(1,QChar(0x0301));
        QVERIFY(!play(2,{{"op","hint"},{"text",disguised}}));
        QVERIFY(play(2,{{"op","hint"},{"text","Yellow"}}));
        auto hints=[&](int i){return m.view(ids[i])["data"].toObject()["hints"].toArray();};
        QCOMPARE(hints(0),QJsonArray({"YELLOW"}));
        QVERIFY(hints(1).isEmpty());
        QVERIFY(!play(2,{{"op","hint"},{"text","More"}}));
        QVERIFY(play(4,{{"op","hint"},{"text","yéllow"}}));
        QVERIFY(hints(0).isEmpty());
        QVERIFY(play(0,{{"op","guess"},{"text","Unlikely"}}));
        QCOMPARE(m.view()["data"].toObject()["turn"].toInt(),3);
    }

    void onlyBotAuthorsChooseAutomaticallyAfterThinking() {
        for(const auto& title:{"draw","word"}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game",title},{"teams",2},{"capacity",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            if(m.view()["data"].toObject()["author"]==0) {
                QVERIFY(!m.game.computerPending());
                QCOMPARE(m.view()["data"].toObject()["choices"].toArray().size(),3);
            } else {
                for(int tick=0;tick<17;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                QCOMPARE(m.view()["data"].toObject()["phase"].toInt(),0);
                for(int tick=17;tick<34;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                QCOMPARE(m.view()["data"].toObject()["phase"].toInt(),1);
            }
        }
    }

    void everySketchOfferedToBotReadersHasADrawingTemplate() {
        for(const auto& language:PartyDeck::languages) {
            const QString code=QString::fromLatin1(language.code);
            const auto templates=QLocale(code).toUpper(QString::fromUtf8(language.drawings).normalized(QString::NormalizationForm_C)).split('|');
            for(auto mode:{"classic","relay","flip"}) {
                Match m(73);
                QVERIFY(m.game.start(owner,"Host",0,500,{{"game","draw"},{"teams",2},{"capacity",2},{"mode",mode},{"language",code}}));
                m.id=m.view()["id"].toString();
                QVERIFY(m.act(0,"launch").accepted);
                const auto choices=m.view()["data"].toObject()["choices"].toArray();
                QCOMPARE(choices.size(),3);
                for(auto option:choices) QVERIFY2(templates.contains(option.toString()), qPrintable(code));
            }
        }
    }

    void humanSketchesUseMoreThanTheBotTemplates() {
        QSet<QString> prompts;
        for (int seed=1;seed<=50;++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","draw"},{"teams",2},{"capacity",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            for (auto item : m.view()["data"].toObject()["choices"].toArray()) prompts.insert(item.toString());
        }
        QVERIFY(prompts.size()>36);
    }

    void sketchHintAndScoreScaleWithRoundLength() {
        QString mask;
        for (int duration : {30,45,60}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","draw"},{"teams",2},{"capacity",2},{"duration",duration}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.act(0,"play",{{"op","select"},{"index",0}}).accepted);
            const auto answer = m.view()["data"].toObject()["mask"].toString();
            const auto reader = [&] { return m.view(guest)["data"].toObject(); };
            const QString hidden = reader()["mask"].toString();
            const int hintAt = (100 * duration + 44) / 45;
            for (int tick=1; tick<hintAt; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(reader()["mask"].toString(),hidden);
            QVERIFY(m.game.advanceComputer(m.now++).changed);
            QVERIFY(reader()["mask"].toString() != hidden);
            for (int tick=hintAt; tick<duration*5; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto shown = reader();
            if (mask.isEmpty()) mask = shown["mask"].toString();
            QCOMPARE(shown["mask"].toString(), mask);
            QVERIFY(mask.contains('_'));
            QCOMPARE(shown["value"].toInt(),31);
            QVERIFY(m.act(1,"play",{{"op","guess"},{"text",answer}},m.view(guest)["round"].toInt()).accepted);
            QCOMPARE(m.view()["players"].toArray()[1].toObject()["score"],shown["value"]);
        }
    }

    void sketchBotDrawsAtTheSameRelativePace() {
        QJsonArray halfway;
        for (int seconds : {30,45,60}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","draw"},{"teams",2},{"capacity",2},{"duration",seconds}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.act(0,"play",{{"op","select"},{"index",0}}).accepted);
            // The first sketch expires without a stroke. The bot draws the second.
            for (int i=0; i<10*seconds+48; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto view = [&] { return m.view()["data"].toObject(); };
            QCOMPARE(view()["author"].toInt(),1);
            for (int tick=0;tick<34 && view()["phase"]==0;++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(view()["phase"].toInt(),1);
            QCOMPARE(view()["seconds"].toInt(),seconds);
            for (int i=0; i<2*seconds; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto part = view()["strokes"].toArray();
            QVERIFY(!part.isEmpty());
            if (halfway.isEmpty()) halfway = part;
            QCOMPARE(part,halfway);
            for (int i=0; i<2*seconds; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(view()["strokes"].toArray().size()>halfway.size());
        }
    }

    void wordBotUsesTheSelectedGuessingTime() {
        for (int seconds : {60,90,120}) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","word"},{"teams",2},{"capacity",2},{"duration",seconds}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            // After the first timeout, the human chooses without a countdown.
            for (int i=0; i<34+seconds*10+48 && m.game.computerPending(); ++i)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.computerPending());
            QVERIFY(m.act(0,"play",{{"op","select"},{"index",0}}).accepted);
            const auto attempts = [&] { return m.view()["data"].toObject()["attempts"].toArray().at(1).toInt(); };
            for (int tick=1; tick<seconds/3; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(attempts(),0);
            QVERIFY(m.game.advanceComputer(m.now++).changed);
            QCOMPARE(attempts(),1);
        }
    }

    void previousInvitationCannotChangeTheLobbyOrBypassItsSeatLimit() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","convoy"},{"teams",2},{"capacity",4}}));
        m.id = m.view()["id"].toString();
        const int invited = m.view()["round"].toInt();
        QVERIFY(m.act(0, "resize", {{"capacity",2}}).accepted);
        const auto resized = m.view();
        QVERIFY(!m.act(0, "launch", {}, invited).accepted);
        QVERIFY(!m.act(0, "resize", {{"capacity",4}}, invited).accepted);
        QVERIFY(!m.act(1, "join", {}, 0).accepted);
        QVERIFY(!m.act(1, "join", {}, resized["round"].toInt() + 1).accepted);
        QCOMPARE(m.view(), resized);
        QVERIFY(m.act(1, "join", {}, invited).accepted);
        const auto full = m.view();
        QVERIFY(!m.act(1, "join", {}, invited).accepted);
        QVERIFY(!m.game.act(m.id, invited, observer, "Late", "join", {}, m.now++).accepted);
        QCOMPARE(m.view(), full);
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(!m.game.act(m.id, invited, observer, "Late", "join", {}, m.now++).accepted);
    }

    void partyLobbyBalancesTeamsAndLetsOnlyOwnerChangeLanguage() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","draw"},{"teams",2},{"capacity",4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(!m.act(1,"resize",{{"language","fr"}}).accepted);
        QVERIFY(!m.act(0,"resize",{{"language","no-such-language"}}).accepted);
        QVERIFY(m.act(0,"resize",{{"language","fr"}}).accepted);
        QCOMPARE(m.view()["language"].toString(),"fr");
        for (int n=2; n<=16; ++n) {
            QVERIFY(m.act(0,"resize",{{"capacity",n}}).accepted);
            int k = n<=3 ? n : std::max(2,(n+3)/4);
            QCOMPARE(m.view()["teams"].toInt(),k);
            const auto sides=m.view()["sides"].toArray();
            for(int i=0;i<n;++i) QCOMPARE(sides[i].toInt(),i%k);
        }
    }

    void relicLobbyKeepsDuelsAndAddsOnlyWholePairs() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "relic"}, {"teams", 2}, {"capacity", 2}}));
        m.id = m.view()["id"].toString();
        QCOMPARE(m.game.protocol(), "arcade.relic.1");
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(!m.act(1, "resize", {{"capacity", 4}}).accepted);
        for (int n : {3, 5, 7, 9, 10})
            QVERIFY(!m.act(0, "resize", {{"capacity", n}}).accepted);
        for (int n : {4, 6, 8, 2}) {
            QVERIFY(m.act(0, "resize", {{"capacity", n}}).accepted);
            QCOMPARE(m.game.protocol(), "arcade.relic.1");
            const int teams = std::max(2, n / 2);
            const auto view = m.view();
            QVERIFY(ChannelGame::validView(view));
            QCOMPARE(view["teams"].toInt(), teams);
            for (int i = 0; i < n; ++i)
                QCOMPARE(view["sides"].toArray().at(i).toInt(), i % teams);
        }
        QVERIFY(m.act(0, "launch").accepted);
        QCOMPARE(m.view()["data"].toObject()["units"].toArray().size(), 12);
        QVERIFY(m.act(0, "play", {{"op", "move"}, {"unit", 0}, {"to", 21}}).accepted);
    }

    void relicPairsGiveEachPlayerAnEqualOpening_data() {
        QTest::addColumn<int>("n");
        QTest::newRow("two-pairs") << 4;
        QTest::newRow("three-pairs") << 6;
        QTest::newRow("four-pairs") << 8;
    }
    void relicPairsGiveEachPlayerAnEqualOpening() {
        QFETCH(int, n);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "relic"}, {"teams", n / 2}, {"capacity", n}}));
        m.id = m.view()["id"].toString();
        QStringList ids{owner};
        for (int i = 1; i < n; ++i) {
            ids.append(QString(64, QChar('0' + i)));
            QVERIFY(m.game.act(m.id, 1, ids.last(), "Guest", "join", {}, m.now++).accepted);
        }
        QVERIFY(m.act(0, "launch").accepted);
        const auto initial = m.view()["data"].toObject();
        QCOMPARE(initial["stone"].toInt(), 40);
        const auto units = initial["units"].toArray();
        QCOMPARE(units.size(), 3 * n);
        QSet<int> occupied;
        for (int i = 0; i < n; ++i) {
            QSet<int> kinds;
            int closest = 100;
            for (int j = 0; j < 3; ++j) {
                auto p = units.at(3 * i + j).toArray();
                kinds.insert(p[1].toInt());
                int pos = p[0].toInt(), x = pos % 9 - 4, y = pos / 9 - 4;
                occupied.insert(pos);
                closest = std::min(closest, n == 6 ? std::max({std::abs(x), std::abs(y), std::abs(x + y)})
                                                   : std::abs(x) + std::abs(y));
            }
            QCOMPARE(kinds.size(), 3);
            QCOMPARE(closest, n == 6 ? 3 : 4);
        }
        QCOMPARE(occupied.size(), 3 * n);
        for (int i = 0; i < n; ++i) {
            const auto state = m.view(ids[i]);
            QVERIFY(ChannelGame::validView(state));
            QCOMPARE(state["data"].toObject()["turn"].toInt(), i);
            auto move = [&](int unit, int dst) {
                return m.game
                    .act(m.id, state["round"].toInt(), ids[i], "Player", "play",
                         {{"op", "move"}, {"unit", unit}, {"to", dst}}, m.now++)
                    .accepted;
            };
            const int mate = (i + n / 2) % n;
            const int pos = units.at(3 * i).toArray().at(0).toInt();
            QVERIFY(!move(3 * mate, pos));
            QVERIFY(!move(3 * i, -1));
            bool moved = false;
            for (int step : {-9, 9, 1, -1, -8, 8})
                if ((moved = move(3 * i, pos + step))) break;
            QVERIFY(moved);
        }
        QCOMPARE(m.view()["data"].toObject()["turn"].toInt(), 0);
        auto invalid = m.view();
        auto data = invalid["data"].toObject();
        data.insert("turn", n);
        invalid.insert("data", data);
        QVERIFY(!ChannelGame::validView(invalid));
    }

    void relicCircuitsRotateCardsAcrossSkippedSeats() {
        Arcade game;
        game.game = "relic";
        QVERIFY(game.arrangeSeats(4, 2));
        game.launch(4, 73);
        const auto move = [&](int seat, int unit, int dst) {
            return game.act(seat, {{"op","move"},{"unit",unit},{"to",dst}});
        };
        // Close off seat zero in its home corner with its partner's pieces.
        const QList<int> first{64,63,72,65,64,63,74,73,54,63,54,63,54,63};
        const QList<int> partner{60,59,58,57,56,55,67,66,65,64,76,75,74,54};
        for (int r = 0; r < first.size(); ++r) {
            QVERIFY(move(0, r < 3 ? 0 : r == 6 || r == 7 ? 2 : 1, first[r]));
            QVERIFY(move(1, 3, r%2 ? 15 : 16));
            QVERIFY(move(2, r < 6 || r == 13 ? 6 : r < 10 ? 7 : 8, partner[r]));
            QVERIFY(move(3, 9, r%2 ? 11 : 10));
        }
        const auto blocked = game.view(0);
        QCOMPARE(blocked["turn"].toInt(), 1);
        QVERIFY(blocked["gates"].toArray().isEmpty());
        QVERIFY(move(1, 3, 16));
        QVERIFY(move(2, 8, 75)); // Free the previously blocked seat.
        QCOMPARE(game.view(0)["cards"], blocked["cards"]);
        QVERIFY(move(3, 9, 10));
        const auto again = game.view(0);
        QCOMPARE(again["turn"].toInt(), 0);
        QCOMPARE(again["moves"].toInt(), 59);
        QVERIFY(again["cards"] != blocked["cards"]);
        QCOMPARE(again["gates"].toArray(), QJsonArray({48,32}));
        QVERIFY(move(0, 2, 74));
        QCOMPARE(game.view(0)["cards"], again["cards"]);
    }

    void relicHandoffDoesNotEarnWalkingMana() {
        Arcade game;
        game.game = "relic";
        QVERIFY(game.arrangeSeats(8, 4));
        game.launch(8, 7);
        // Spend a point on turn one, collect the relic and meet the partner.
        const int paths[8][3] = {{48,39,40},{20,19,20},{16,15,16},{62,61,62},
                                 {50,41,60},{56,55,56},{10,11,10},{26,25,26}};
        for (int circuit = 0; circuit < 3; ++circuit) {
            for (int seat = 0; seat < 8; ++seat) {
                const int unit = 3*seat + (seat == 0 || (seat == 4 && circuit < 2));
                QVERIFY(game.act(seat, {{"op","move"},{"unit",unit},{"to",paths[seat][circuit]}}));
            }
        }
        const auto before = game.view(0);
        QCOMPARE(before["cards"].toArray()[0].toInt(), 2);
        QCOMPARE(before["mana"].toArray()[0].toInt(), 2);
        QCOMPARE(before["carrier"].toInt(), 1);
        QVERIFY(game.act(0, {{"op","move"},{"unit",1},{"to",41}}));
        const auto after = game.view(0);
        QCOMPARE(after["carrier"].toInt(), 13);
        QCOMPARE(after["units"], before["units"]);
        QCOMPARE(after["mana"], before["mana"]);
    }

    void relicCannotSpendManaToKeepItsCurrentElement() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","relic"},{"capacity",2},{"teams",2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto before = m.view();
        const int kind = before["data"].toObject()["units"].toArray()[0].toArray()[1].toInt();
        QVERIFY(!m.act(0,"play",{{"op","move"},{"unit",0},{"to",21},{"kind",kind}}).accepted);
        QCOMPARE(m.view(), before);
        QVERIFY(m.act(0,"play",{{"op","move"},{"unit",0},{"to",21}}).accepted);
    }

    void relicDuelSkipsAnImmobilePlayerInsteadOfWaitingForever() {
        Arcade game;
        game.game = "relic";
        QVERIFY(game.arrangeSeats(2, 2));
        game.launch(2, 74);
        const auto move = [&](int seat, int unit, int dst, int change = -1) {
            return game.act(seat, {{"op","move"},{"unit",unit},{"to",dst},{"kind",change}});
        };
        // Red retreats into a 2 × 3 corner. Blue surrounds the corner while
        // Red uses its last transformation. No adjacent duel is winnable.
        const QList<int> retreat{35,31,24,23,22,29,27,26,25,24,23,22,21,28,39,38,37};
        const QList<int> surround{8,15,22,16,23,18,25,24,31,27,34,33,32,39,38,14,4,21};
        const QList<int> attackers{11,11,11,8,8,7,7,7,7,6,6,6,6,6,6,9,10,9};
        for (int i = 0; i < retreat.size(); ++i) {
            QVERIFY(move(0, i == 0 ? 0 : i < 6 ? 2 : i < 14 ? 3 : 5, retreat[i]));
            QVERIFY(move(1, 6, i % 2 ? 13 : 20));
        }
        for (int i = 0; i < surround.size(); ++i) {
            QVERIFY(move(0, 3, i % 2 ? 28 : 21, i == surround.size()-1 ? 2 : -1));
            QVERIFY(move(1, attackers[i], surround[i]));
        }
        QVERIFY(!game.finished);
        QCOMPARE(game.view(0)["turn"].toInt(), 1);
        QVERIFY(move(1, 9, 14));
        QCOMPARE(game.view(0)["turn"].toInt(), 0);
        QVERIFY(move(0, 3, 21));
    }

    void pairedRelicMoves_data() {
        QTest::addColumn<QString>("rule");
        for (auto rule : {"delivery", "pass", "portal"}) QTest::newRow(rule) << QString(rule);
    }

    void pairedRelicMoves() {
        QFETCH(QString, rule);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "relic"}, {"teams", 2}, {"capacity", 4}}));
        m.id = m.view()["id"].toString();
        const QStringList ids{owner, guest, observer, QString(64, 'd')};
        for (int i = 1; i < 4; ++i)
            QVERIFY(m.game.act(m.id, 1, ids[i], "Guest", "join", {}, m.now++).accepted);
        QVERIFY(m.act(0, "launch").accepted);
        const auto move = [&](int player, int unit, int dst, int kind = -1) {
            const auto view = m.view(ids[player]);
            return m.game
                .act(m.id, view["round"].toInt(), ids[player], "Guest", "play",
                     {{"op", "move"}, {"unit", unit}, {"to", dst}, {"kind", kind}}, m.now++)
                .accepted;
        };
        const auto data = [&] { return m.view()["data"].toObject(); };
        if (rule == "portal") {
            QVERIFY(move(0, 1, 48));
            QVERIFY(move(1, 3, 16));
            QVERIFY(move(2, 7, 50));
            QVERIFY(move(3, 9, 10));
            QCOMPARE(data()["gates"].toArray(), QJsonArray({48,32}));
            QVERIFY(move(0, 1, 32));
            QCOMPARE(data()["units"].toArray()[1].toArray()[0].toInt(), 32);
            QVERIFY(ChannelGame::validView(m.view()));
            return;
        }
        if (rule == "pass") {
            const auto firstCard = data()["cards"].toArray();
            for (int r = 0; r < 3; ++r) {
                QVERIFY(move(0, 1, QList<int>{48,39,40}[r]));
                QVERIFY(move(1, 3, r%2 ? 15 : 16));
                if (r == 2) QVERIFY(move(2, 6, 60));
                else QVERIFY(move(2, 7, r ? 41 : 50));
                QVERIFY(move(3, 9, r%2 ? 11 : 10));
            }
            QVERIFY(move(0, 1, 41));
            QCOMPARE(data()["carrier"].toInt(), 7);
            QCOMPARE(data()["units"].toArray()[1].toArray()[0].toInt(), 40);
            QCOMPARE(data()["duels"].toArray()[0].toInt(), 0);
            QVERIFY(firstCard != data()["cards"].toArray());
            QVERIFY(ChannelGame::validView(m.view()));
            return;
        }
        // One escort brings the stone back, then clears the central gate for their partner.
        const QList<int> first{48, 39, 40, 49, 58, 67, 76, 67, 66, 57, 66};
        const QList<int> second{50, 41, 42, 41, 42, 41, 40, 49, 58, 67, 76};
        for (int round = 0; round < first.size(); ++round) {
            if (round == 3) QVERIFY(!move(0, 1, 58)); // A carrier can only walk one cell.
            QVERIFY(move(0, 1, first[round]));
            QVERIFY(move(1, 3, round % 2 ? 15 : 16));
            if (round == 2) {
                const auto kind = m.view()["data"].toObject()["units"].toArray().at(1).toArray().at(1).toInt();
                QVERIFY(!move(2, 7, 40, (kind + 2) % 3)); // Even a winning element cannot take an ally.
            }
            QVERIFY(move(2, 7, second[round]));
            QVERIFY(ChannelGame::validView(m.view()));
            if (round + 1 < first.size()) {
                QCOMPARE(m.view()["phase"].toString(), "playing");
                QVERIFY(move(3, 9, round % 2 ? 11 : 10));
            }
        }
        QCOMPARE(m.view()["phase"].toString(), "finished");
        QCOMPARE(m.view()["winner"].toString(), owner);
        const auto players = m.view()["players"].toArray();
        QCOMPARE(players[0].toObject()["score"].toInt(), 1);
        QCOMPARE(players[2].toObject()["score"].toInt(), 1);
        QVERIFY(!move(3, 9, 10));
    }

    void relicMoveLimitLeavesEqualTeamsTied() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "relic"}, {"teams", 2}, {"capacity", 4}}));
        m.id = m.view()["id"].toString();
        const QStringList ids{owner, guest, observer, QString(64, 'd')};
        for (int i = 1; i < 4; ++i)
            QVERIFY(m.game.act(m.id, 1, ids[i], "Guest", "join", {}, m.now++).accepted);
        QVERIFY(m.act(0, "launch").accepted);
        const int home[] = {65, 15, 69, 11};
        for (int round = 0; round < 30; ++round) {
            for (int seat = 0; seat < 4; ++seat) {
                const auto before = m.view(ids[seat]);
                QCOMPARE(before["phase"].toString(), "playing");
                int to = home[seat] + (round % 2 ? 0 : (seat == 0 || seat == 3 ? -1 : 1));
                QVERIFY(m.game
                            .act(m.id, before["round"].toInt(), ids[seat], "Player", "play",
                                 {{"op", "move"}, {"unit", 3 * seat}, {"to", to}}, m.now++)
                            .accepted);
            }
        }
        QCOMPARE(m.view()["phase"].toString(), "finished");
        QVERIFY(m.view()["winner"].toString().isEmpty());
        QVERIFY(ChannelGame::validView(m.view()));
    }

    void relicBotsReturnControlAfterEveryPairHasMoved() {
        for (int n : {4, 6, 8}) {
            Match m(31);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "relic"}, {"teams", n / 2}, {"capacity", n}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto pos = m.view()["data"].toObject()["units"].toArray().first().toArray().first().toInt();
            QVERIFY(m.act(0, "play", {{"op", "move"}, {"unit", 0}, {"to", pos - 9}}).accepted);
            for (int seat = 1; seat < n; ++seat) {
                QVERIFY(m.game.computerPending());
                QCOMPARE(m.game.interval(), 1000);
                m.now += m.game.interval();
                QVERIFY(m.game.advanceComputer(m.now).changed);
                QCOMPARE(m.view()["data"].toObject()["moves"].toInt(), seat + 1);
            }
            QVERIFY(!m.game.computerPending());
            QVERIFY(ChannelGame::validView(m.view()));
            const auto data = m.view()["data"].toObject();
            QCOMPARE(data["turn"].toInt(), 0);
        }
    }

    void eightSeatElementsGivesEveryPlayerTheSameOpening() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "elements"}, {"teams", 2}, {"capacity", 8}}));
        m.id = m.view()["id"].toString();
        QStringList ids{owner};
        for (int i = 1; i < 8; ++i) {
            ids.append(QString(64, QChar('0' + i)));
            QVERIFY(m.game.act(m.id, 1, ids.last(), QString::number(i), "join", {}, m.now++).accepted);
        }
        QVERIFY(m.act(0, "launch").accepted);
        const auto initial = m.view();
        QVERIFY(ChannelGame::validView(initial));
        const auto board = initial["board"].toArray();
        const int width = initial["width"].toInt();
        QCOMPARE(width, 23);
        const auto distance = [width](int a, int b) {
            return std::abs(a % width - b % width) + std::abs(a / width - b / width);
        };
        QMap<QString, QList<int>> pieces;
        for (int i = 0; i < board.size(); ++i) {
            const auto id = board[i].toObject().value("owner").toString();
            if (!id.isEmpty()) pieces[id].append(i);
        }
        const auto sides = initial["sides"].toArray();
        QSet<int> centerDistances, enemyDistances;
        for (int seat = 0; seat < ids.size(); ++seat) {
            const auto& id = ids[seat];
            QCOMPARE(pieces[id].size(), 14);
            QList<int> rear;
            int center = width * 2, enemy = width * 2;
            for (const int cell : pieces[id]) {
                center = std::min(center, distance(cell, board.size() / 2));
                for (int other = 0; other < ids.size(); ++other)
                    if (sides[seat] != sides[other])
                        for (const int target : pieces[ids[other]]) enemy = std::min(enemy, distance(cell, target));
                if (cell % width == 0 || cell % width == width - 1 || cell / width == 0 || cell / width == width - 1)
                    rear.append(cell);
            }
            QCOMPARE(rear.size(), 7);
            centerDistances.insert(center);
            enemyDistances.insert(enemy);
            QVERIFY(m.game.act(m.id, 1, id, id, "setup", {{"core", rear[2]}, {"trap", rear[4]}}, m.now++).accepted);
        }
        QCOMPARE(centerDistances.size(), 1);
        QCOMPARE(enemyDistances.size(), 1);

        // Try each opening through the host before committing one move per seat.
        for (int i = 0; i < ids.size(); ++i) {
            const auto state = m.view();
            const auto id = state["turn"].toString();
            const int round = state["round"].toInt();
            QList<QJsonObject> moves;
            for (const int from : pieces.take(id)) {
                for (const int to : {from - 1, from + 1, from - width, from + width}) {
                    auto trial = m.game;
                    QJsonObject step{{"from", from}, {"to", to}};
                    if (!trial.act(m.id, round, id, id, "move", step, m.now).accepted) continue;
                    QVERIFY(distance(to, board.size() / 2) < distance(from, board.size() / 2));
                    moves.append(step);
                }
            }
            QCOMPARE(moves.size(), 7);
            QVERIFY(m.game.act(m.id, round, id, id, "move", moves.first(), m.now++).accepted);
        }
    }

    void fullArcadeGamesHavePlayableClientViews_data() {
        QTest::addColumn<QString>("mode");
        QTest::addColumn<int>("size");
        QTest::addColumn<int>("teams");
        QTest::newRow("cloud") << QString("cloud") << 16 << 2;
        QTest::newRow("forest") << QString("forest") << 8 << 4;
        QTest::newRow("islands") << QString("islands") << 4 << 4;
        QTest::newRow("loot") << QString("loot") << 6 << 6;
        QTest::newRow("elements-4") << QString("elements") << 4 << 2;
        QTest::newRow("elements-8") << QString("elements") << 8 << 2;
        QTest::newRow("relic") << QString("relic") << 2 << 2;
        QTest::newRow("trail") << QString("trail") << 16 << 16;
        QTest::newRow("neon") << QString("neon") << 16 << 4;
        QTest::newRow("draw") << QString("draw") << 16 << 4;
        QTest::newRow("word") << QString("word") << 16 << 4;
    }
    void fullArcadeGamesHavePlayableClientViews() {
        QFETCH(QString, mode);
        QFETCH(int, size);
        QFETCH(int, teams);
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500,
                             {{"game", mode}, {"teams", teams}, {"capacity", size}}));
        m.id = m.view()["id"].toString();
        QCOMPARE(m.game.protocol(), Arcade::protocols().value(mode));
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(ChannelGame::validView(m.view()));
        QVERIFY(!m.act(1, "play", {{"op", "ready"}}).accepted);
        auto play = [&](QJsonObject in) { return m.act(0, "play", in).accepted; };
        if (mode == "elements") {
            const auto board = m.view()["board"].toArray();
            int own = -1, all = 0;
            for (int i = 0; i < board.size(); ++i) {
                const auto p = board.at(i).toObject();
                if (p.contains("owner")) ++all;
                if (p.value("owner") == owner && own == -1) own = i;
            }
            QCOMPARE(all, 14 * size);
            QVERIFY(m.act(0, "setup", {{"core", own}, {"trap", own + 1}}).accepted);
            for (int i = 1; i < size; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(m.view()["phase"].toString(), "playing");
        } else if (mode == "cloud") {
            QVERIFY(!play({{"op", "ready"}}));
            for (int i = 0; i < 4; ++i)
                QVERIFY(play({{"op", "place"}, {"lane", i / 2}, {"slot", i % 2}, {"kind", i % 3}}));
            QVERIFY(!play({{"op", "place"}, {"lane", 0}, {"slot", 3}, {"kind", 2}}));
            QVERIFY(m.view()["data"].toObject()["fighting"].toBool());
            const auto group = m.view()["data"].toObject()["units"].toArray();
            for (int i = 0; i < size; ++i)
                QCOMPARE(
                    std::count_if(group.begin(), group.end(), [&](auto v) { return v.toArray().first().toInt() == i; }),
                    4);
        } else if (mode == "forest") {
            auto mismatch = m.view();
            mismatch["teams"] = 3;
            QJsonArray sides;
            auto roster = mismatch["players"].toArray();
            for (int i = 0; i < size; ++i) {
                sides.append(i % 3);
                auto player = roster[i].toObject();
                player["team"] = i % 3;
                roster[i] = player;
            }
            mismatch["sides"] = sides;
            mismatch["players"] = roster;
            QVERIFY(!ChannelGame::validView(mismatch));
            QVERIFY(play({{"op", "ready"}}));
        } else if (mode == "islands")
            QVERIFY(play({{"op", "route"}, {"from", 0}, {"to", 1}}));
        else if (mode == "loot") {
            QVERIFY(!play({{"op", "draft"}, {"picks", QJsonArray{0, 0, 1}}}));
            QVERIFY(play({{"op", "draft"}, {"picks", QJsonArray{0, 1, 2}}}));
            QVERIFY(play({{"op", "place"}, {"box", 0}}));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(play({{"op", "open"}, {"box", 0}}));
        } else if (mode == "trail") {
            QVERIFY(!play({{"op", "boost"}}));
            QVERIFY(play({{"op", "steer"}, {"angle", 1.3}}));
        }
        else if (mode == "neon") {
            QVERIFY(play({{"op", "pulse"}, {"angle", 1.0}}));
            QVERIFY(!play({{"op", "pulse"}, {"angle", 1.0}}));
        } else if (mode == "relic")
            QVERIFY(play({{"op", "move"}, {"unit", 0}, {"to", 21}}));
        else if (mode == "draw") {
            QVERIFY(play({{"op", "select"}, {"index", 0}}));
            QVERIFY(play({{"op", "ink"}, {"points", QJsonArray{-1, 100, 200}}}));
        } else if (mode == "word")
            QVERIFY(m.view()["data"].toObject()["choices"].toArray().isEmpty());
        QVERIFY(ChannelGame::validView(m.view()));
        const int ticks = mode=="trail" || mode=="neon" ? 2400 : 2000;
        for (int i = 0; i < ticks && m.game.computerPending(); ++i) {
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            if (i % 20 == 0) QVERIFY(ChannelGame::validView(m.view()));
        }
        QVERIFY(ChannelGame::validView(m.view()));
        if (mode == "trail" || mode == "neon") QCOMPARE(m.view()["phase"].toString(), "finished");
        if (mode == "islands" && !m.game.active()) {
            const auto ports = m.view()["data"].toObject()["ports"].toArray();
            for (auto p : ports) QCOMPARE(p.toArray().at(2), ports.first().toArray().at(2));
        }
    }
    void islandCaptainDuringTheLastRepelledLanding_data() {
        QTest::addColumn<QString>("departure");
        QTest::addColumn<bool>("reconnect");
        QTest::newRow("dropped") << QString("disconnected") << false;
        QTest::newRow("returned") << QString("disconnected") << true;
        QTest::newRow("left") << QString("left") << false;
    }

    void islandCaptainDuringTheLastRepelledLanding() {
        QFETCH(QString, departure);
        QFETCH(bool, reconnect);
        Match m(133);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","islands"},{"teams",2},{"capacity",2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        // Establish a supply chain around the coast, then close in on the
        // guest. The last ships are still crossing after their port falls.
        for (int step=0; step<300 && m.game.active(); ++step) {
            const auto data=m.view()["data"].toObject();
            const auto ports=data["ports"].toArray();
            const int held=m.view()["players"].toArray()[0].toObject()["score"].toInt();
            if (held==9) break;
            for (const auto& [from,to] : {std::pair{0,1},{0,3},{0,4},{1,5},{3,7},{4,8},{5,6},{7,6},
                                          {8,6},{1,2},{3,2},{6,2},{7,2},{2,1}}) {
                const auto p=ports[from].toArray();
                const int seat=from==2 ? 1 : 0;
                if (p[2]!=seat || !p[5].toArray().contains(to) || p[4].toArray().contains(to)) continue;
                if ((to==2 && held<8) || (from==2 && p[3].toInt()>9)) continue;
                const int round=m.view(seat ? guest : owner)["round"].toInt();
                QVERIFY(m.act(seat,"play",{{"op","route"},{"from",from},{"to",to}},round).accepted);
            }
            for(int i=0;i<5 && m.game.active();++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(m.view()["players"].toArray()[0].toObject()["score"].toInt(),9);
        QVERIFY(m.game.active());
        const auto data=m.view()["data"].toObject();
        const auto ships=data["ships"].toArray();
        QVERIFY(std::any_of(ships.begin(),ships.end(),[](auto ship){return ship.toArray()[2]==1;}));
        QVERIFY(data["ports"].toArray()[1].toArray()[3].toInt()>4);
        QVERIFY(m.game.end(departure,owner));
        QCOMPARE(m.view(guest)["owner"],guest);
        if (reconnect) QVERIFY(m.game.resume(owner));
        if (departure=="left") QVERIFY(!m.game.resume(owner));
        for(int i=0; i<100 && m.game.active(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        const auto result=m.view(guest);
        QCOMPARE(result["phase"],"finished");
        QCOMPARE(result["winner"].toString(),departure=="left" ? QString("bot-0") : owner);
        QCOMPARE(result["owner"],reconnect ? owner : guest);
        QCOMPARE(result["players"].toArray()[0].toObject()["computer"].toBool(),departure=="left");
        QVERIFY(ChannelGame::validView(result));
    }

    void islandMajorityDoesNotEndTheGameEvenAfterThreeMinutes() {
        Match m(53);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "islands"}, {"teams", 2}, {"capacity", 2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(m.act(0, "launch").accepted);
        auto route = [&](int from, int to) {
            return m.act(0, "play", {{"op", "route"}, {"from", from}, {"to", to}}).accepted;
        };
        QVERIFY(!route(2, 1));
        const auto first = m.view()["data"].toObject()["ports"].toArray()[0].toArray()[5].toArray();
        QVERIFY(!first.isEmpty());
        QVERIFY(route(0, first[0].toInt()));
        // A single route can capture an island, but cannot end the match.
        for (int i = 0; i < 2000; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(m.view()["players"].toArray().at(0).toObject()["score"].toInt() > 1);
        QCOMPARE(m.view()["phase"].toString(), "playing");
        // Expand using currently open straits. Revisit as the tide changes.
        for (int step = 0; step < 100 && m.game.active(); ++step) {
            const auto ports = m.view()["data"].toObject()["ports"].toArray();
            for (int i = 0; i < ports.size(); ++i) {
                const auto p = ports[i].toArray();
                if (p[2].toInt() != 0) continue;
                const auto routes = p[4].toArray(), goals = p[5].toArray();
                for (auto goal : goals) {
                    const int j = goal.toInt();
                    if (ports[j].toArray()[2].toInt() == 0 || routes.contains(goal)) continue;
                    if (routes.size() < 3) QVERIFY(route(i, j));
                    else for (auto old : routes)
                        if (ports[old.toInt()].toArray()[2].toInt() == 0) {
                            QVERIFY(route(i, old.toInt()));
                            break;
                        }
                    break;
                }
            }
            for (int i = 0; i < 100 && m.game.active(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(m.view()["phase"].toString(), "finished");
        QCOMPARE(m.view()["winner"].toString(), owner);
        QCOMPARE(m.view()["players"].toArray().at(0).toObject()["score"].toInt(), 9);
    }
    void cloudWavesAdvanceAutomaticallyAfterDeployment() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","cloud"},{"teams",2},{"capacity",4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        for (int i = 0; i < 4; ++i)
            QVERIFY(m.act(0, "play", {{"op","place"},{"lane",i / 2},{"slot",i % 2},{"kind",i % 3}}).accepted);
        const auto wave = m.view()["data"].toObject();
        QVERIFY(wave["fighting"].toBool());
        QCOMPARE(wave.keys(), QStringList({"fighting", "kills", "line", "lives", "ready", "units", "wave", "wind"}));
        for (int i = 0; i < 300 && m.game.computerPending(); ++i) {
            QVERIFY(ChannelGame::validView(m.view()));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        QCOMPARE(m.view()["data"].toObject()["wave"].toInt(), 2);
    }

    void lootReplacementPlacesTrapsWithoutReadingOtherPlayersChoices() {
        int hidden=0;
        for(int attempt=0;attempt<2;++attempt) {
            Match m(73);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","loot"},{"capacity",2},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            for (int i=0;i<2;++i)
                QVERIFY(m.act(i,"play",{{"op","draft"},{"picks",QJsonArray{0,1,2}}},
                              m.view(i?guest:owner)["round"].toInt()).accepted);
            QVERIFY(m.act(0,"play",{{"op","place"},{"box",hidden}}).accepted);
            QVERIFY(m.game.end("disconnected",guest));
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(m.game.resume(guest));
            const auto view=m.view(guest);
            QVERIFY(ChannelGame::validView(view));
            const auto known=view["data"].toObject()["boxes"].toArray().toVariantList();
            QCOMPARE(known.count(2),1);
            // Replay the same deal, changing only a placement the bot cannot see.
            if (attempt) QCOMPARE(known.indexOf(2),hidden);
            hidden=known.indexOf(2);
        }
    }

    void lootRestockedTableDrawsOnlyFromLivingSeats() {
        int starts=0;
        constexpr int rounds=384;
        for(int seed=1;seed<=rounds;++seed) {
            Arcade a;
            a.game="loot";
            QVERIFY(a.arrangeSeats(3,3));
            a.launch(3,seed);
            const auto play=[&](int seat,const QJsonObject& input) {
                if(!a.act(seat,input))return false;
                for(int tick=0;tick<64 && a.pending();++tick)a.tick();
                return !a.pending();
            };
            for(int first:{0,1}) {
                for(int i=first;i<3;++i)
                    QVERIFY(play(i,{{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
                for(int i=first;i<3;++i)QVERIFY(play(i,{{"op","place"},{"box",i}}));
                if(first) break;
                // Two traps knock out seat zero. Clear the last safe chest to refill.
                for(int box:{0,3,4,1,5,6,7,8,9,10,11})
                    QVERIFY(play(a.view(1)["turn"].toInt(),{{"op","open"},{"box",box}}));
                QCOMPARE(a.view(1)["life"].toArray(),QJsonArray({0,2,2}));
            }
            const int turn=a.view(1)["turn"].toInt();
            QVERIFY(turn==1 || turn==2);
            if(turn==1)++starts;
        }
        // A draw among all three followed by a walk to the next survivor gives seat one 2/3.
        QVERIFY2(starts>rounds*4/10 && starts<rounds*6/10,qPrintable(QString::number(starts)));
    }

    void lootSecondOpeningUsesRemainingTraps_data() {
        QTest::addColumn<int>("kind");
        QTest::newRow("compass") << int(Arcade::Loot::Compass);
        QTest::newRow("lantern") << int(Arcade::Loot::Lantern);
    }

    void lootSecondOpeningUsesRemainingTraps() {
        QFETCH(int,kind);
        for (int seed=1;seed<=256;++seed) {
            Arcade a;
            a.game="loot";
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(2,seed);
            const int doubleCard=a.view(0)["offer"].toArray().toVariantList().indexOf(int(Arcade::Loot::Double));
            const int clue=a.view(1)["offer"].toArray().toVariantList().indexOf(kind);
            if (doubleCard<0 || clue<0) continue;
            const auto play=[&](int seat,const QJsonObject& input) {
                if (!a.act(seat,input)) return false;
                for (int tick=0;tick<64 && a.pending();++tick) a.tick();
                return !a.pending();
            };
            for (int seat:{0,1}) {
                const int pick=seat ? clue : doubleCard;
                QVERIFY(play(seat,{{"op","draft"},{"picks",QJsonArray{pick,(pick+1)%6,(pick+2)%6}}}));
            }
            QVERIFY(play(0,{{"op","place"},{"box",0}}));
            QVERIFY(play(1,{{"op","place"},{"box",9}}));
            QVERIFY(play(0,{{"op","card"},{"index",0}}));
            QVERIFY(play(0,{{"op","open"},{"box",8}}));
            QVERIFY(play(1,{{"op","card"},{"index",0},{"box",1}}));
            for (int opened:{0,1}) {
                if (opened) QVERIFY(play(1,{{"op","open"},{"box",0}}));
                QCOMPARE(a.view(1)["left"].toInt(),2-opened);
                QVERIFY(!a.view(0).contains("lantern") && !a.view(0).contains("compass"));
                if (kind==Arcade::Loot::Lantern)
                    QCOMPARE(a.view(1)["lantern"].toArray(),QJsonArray({1,1-opened}));
                else
                    QCOMPARE(a.view(1)["compass"].toInt(),2-opened);
            }
            return;
        }
        QFAIL("No matching offers");
    }

    void lootSubstituteUsesThePlayersSafeLanternClue() {
        for(int seed=1;seed<=64;++seed) {
            Arcade a;
            a.game="loot";
            QVERIFY(a.arrangeSeats(2,2));
            a.launch(2,seed);
            const auto draft=a.view(0)["offer"].toArray();
            const int pos=draft.toVariantList().indexOf(int(Arcade::Loot::Lantern));
            if(pos<0) continue;
            QVERIFY(a.act(0,{{"op","draft"},{"picks",QJsonArray{pos,(pos+1)%6,(pos+2)%6}}}));
            QVERIFY(a.act(1,{{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
            QVERIFY(a.act(0,{{"op","place"},{"box",8}}));
            QVERIFY(a.act(1,{{"op","place"},{"box",9}}));
            for(int i=0;i<60 && a.pending();++i) a.tick();
            QVERIFY(a.act(0,{{"op","card"},{"index",0},{"box",3}}));
            QCOMPARE(a.view(0)["lantern"].toArray(),QJsonArray({3,0}));
            QVERIFY(!a.view(1).contains("lantern"));
            a.substitutes.insert(0,owner);
            for(int i=0;i<80 && a.pending() && a.view(0)["turn"]==0;++i) a.tick();
            const auto boxes=a.view(1)["boxes"].toArray();
            QVERIFY(boxes[2]==-1 || boxes[4]==-1);
            return;
        }
        QFAIL("No lantern offered");
    }

    void lootBotQuestionsAPlayersSecondWarningAfterAVisibleBluff() {
        Arcade a;
        a.game="loot";
        QVERIFY(a.arrangeSeats(2,2));
        a.launch(2,22);
        // Seat zero drew two flags. Seat one has a peek to check the second.
        QVERIFY(a.act(0,{{"op","draft"},{"picks",QJsonArray{2,4,0}}}));
        QVERIFY(a.act(1,{{"op","draft"},{"picks",QJsonArray{2,4,0}}}));
        QVERIFY(a.act(0,{{"op","place"},{"box",8}}));
        QVERIFY(a.act(1,{{"op","place"},{"box",9}}));
        const auto settle=[&] { for(int i=0;i<60 && a.pending();++i) a.tick(); };
        settle();
        QVERIFY(a.act(0,{{"op","card"},{"index",0},{"box",1}}));
        settle();
        QVERIFY(a.act(0,{{"op","open"},{"box",1}}));
        QCOMPARE(a.view(1)["effect"].toString(),"gold");
        settle();
        QVERIFY(a.act(1,{{"op","open"},{"box",2}}));
        settle();
        QVERIFY(a.act(0,{{"op","card"},{"index",0},{"box",3}}));
        settle();
        QVERIFY(a.act(0,{{"op","open"},{"box",4}}));
        QCOMPARE(a.view(1)["boxes"].toArray()[3].toInt(),0);
        a.substitutes.insert(1,guest);
        for(int i=0;i<100 && a.pending() && a.view(0)["boxes"].toArray()[3]!=-1;++i) a.tick();
        QCOMPARE(a.view(0)["boxes"].toArray()[3].toInt(),-1);
    }

    void lootRestocksAfterTheLastSafeChestAndNeverReopens() {
        Match m(10);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","loot"},{"teams",2},{"capacity",2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        auto play = [&](int seat, QJsonObject op) {
            return m.act(seat,"play",op,m.view(seat ? guest : owner)["round"].toInt()).accepted;
        };
        auto data = [&] { return m.view()["data"].toObject(); };
        for (int i=0; i<2; ++i) QVERIFY(play(i, {{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
        for (int i=0; i<2; ++i) QVERIFY(play(i, {{"op","place"},{"box",i}}));
        QVERIFY(m.game.advanceComputer(m.now++).accepted);
        bool refreshed = false;
        for (int i=2; i<10; ++i) {
            const int seat = data()["turn"].toInt();
            if (i>2) QVERIFY(!play(seat, {{"op","open"},{"box",i-1}}));
            QVERIFY(play(seat, {{"op","open"},{"box",i}}));
            QCOMPARE(data()["boxes"].toArray()[i].toInt(), -1);
            QCOMPARE(m.view(guest)["data"].toObject()["boxes"].toArray()[i].toInt(), -1);
            for (int j=0; j<64 && m.game.computerPending(); ++j) {
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                if (data()["effect"]=="refill") refreshed = true;
            }
        }
        QVERIFY(refreshed);
        QCOMPARE(data()["stage"].toString(), "draft");
        QCOMPARE(data()["round"].toInt(), 2);
        QCOMPARE(data()["boxes"].toArray(), QJsonArray({0,0,0,0,0,0,0,0,0,0}));
        QCOMPARE(data()["life"].toArray(), QJsonArray({2,2}));
        QCOMPARE(data()["hand"].toArray().size(), 3);
    }

    void lootCardsApplyOnceAndRespectPrivateInformation_data() {
        QTest::addColumn<int>("kind");
        const QStringList names{"peek","trap","skip","double","reverse","compass","bluff","trade","lantern","seal","bribe"};
        for (int i=0; i<names.size(); ++i) QTest::newRow(qPrintable(names[i])) << i;
    }
    void lootCardsApplyOnceAndRespectPrivateInformation() {
        QFETCH(int, kind);
        using Card = Arcade::Loot;
        for (int seed=0; seed<64; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","loot"},{"teams",2},{"capacity",2}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(m.act(0,"launch").accepted);
            auto view = [&](int seat=0) { return m.view(seat ? guest : owner); };
            auto data = [&](int seat=0) { return view(seat)["data"].toObject(); };
            auto play = [&](int seat, QJsonObject op) {
                return m.act(seat,"play",op,view(seat)["round"].toInt()).accepted;
            };
            auto settle = [&] {
                for (int i=0; i<40 && m.game.computerPending(); ++i)
                    if (!m.game.advanceComputer(m.now++).accepted) return false;
                return !m.game.computerPending() && ChannelGame::validView(view()) && ChannelGame::validView(view(1));
            };
            auto boxes = [&](int seat) { return data(seat)["boxes"].toArray(); };
            const auto draft = data()["offer"].toArray();
            QVERIFY(!draft.contains(Card::Whisper));
            if (!draft.contains(kind)) continue;
            const int pos = draft.toVariantList().indexOf(kind);
            QVERIFY(play(0, {{"op","draft"},{"picks",QJsonArray{pos,(pos+1)%6,(pos+2)%6}}}));
            QVERIFY(play(1, {{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
            QVERIFY(play(0, {{"op","place"},{"box",0}}));
            QVERIFY(play(1, {{"op","place"},{"box",2}}));
            QVERIFY(settle());
            const QJsonObject card{{"op","card"},{"index",0},{"box",kind == Card::Peek ? 2 : 1}};
            QVERIFY(!play(1,card));
            if (kind == Card::Bribe) {
                QVERIFY(!play(0,card));
                QVERIFY(play(0,{{"op","open"},{"box",1}}));
                QVERIFY(settle());
                QVERIFY(play(1,{{"op","open"},{"box",3}}));
                QVERIFY(settle());
            }
            QVERIFY(play(0,card));
            QVERIFY(!play(0,card));
            int visibleTicks=0;
            while(data()["busy"].toBool() && visibleTicks<40) {
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                ++visibleTicks;
            }
            QVERIFY2(visibleTicks>=18,"Card feedback must finish before another action is accepted");
            QVERIFY(settle());
            QCOMPARE(data()["hand"].toArray().size(),2);
            QVERIFY(!play(0,card));
            switch (kind) {
            case Card::Peek:
                QCOMPARE(boxes(0)[2].toInt(),2);
                QVERIFY(!data(1).contains("lantern"));
                break;
            case Card::Trap:
                QCOMPARE(boxes(0)[1].toInt(),2);
                QCOMPARE(boxes(1)[1].toInt(),0);
                break;
            case Card::Skip: QCOMPARE(data()["turn"].toInt(),1); return;
            case Card::Double: QCOMPARE(data()["next"].toInt(),2); break;
            case Card::Reverse: QVERIFY(data()["reverse"].toBool()); break;
            case Card::Compass:
                QCOMPARE(data()["compass"].toInt(),-1);
                QVERIFY(!data(1).contains("compass"));
                break;
            case Card::Bluff:
                QCOMPARE(data(1)["flags"].toArray()[1].toInt(),1);
                QCOMPARE(boxes(1)[1].toInt(),0);
                break;
            case Card::Trade:
                QVERIFY(!play(0,{{"op","trade"}}));
                break;
            case Card::Lantern:
                QCOMPARE(data()["lantern"].toArray(),QJsonArray({1,2}));
                QVERIFY(!data(1).contains("lantern"));
                break;
            case Card::Seal: QVERIFY(!play(0,{{"op","open"},{"box",1}})); break;
            case Card::Bribe:
                QCOMPARE(data()["turn"].toInt(),1);
                QCOMPARE(view()["players"].toArray()[0].toObject()["score"].toInt(),0);
                QVERIFY(!play(1,card));
                QVERIFY(play(1,{{"op","open"},{"box",4}}));
                QVERIFY(settle());
                QCOMPARE(data()["turn"].toInt(),0);
                QVERIFY(play(0,{{"op","open"},{"box",5}}));
                return;
            }
            QVERIFY(play(0,{{"op","open"},{"box",4}}));
            QVERIFY(settle());
            QCOMPARE(data()["turn"].toInt(),1);
            QVERIFY(!data().contains("compass") && !data().contains("lantern"));
            if (kind==Card::Double) QCOMPARE(data()["left"].toInt(),2);
            if (kind==Card::Seal) {
                QVERIFY(!play(1,{{"op","open"},{"box",1}}));
                QVERIFY(play(1,{{"op","open"},{"box",5}}));
                QVERIFY(settle());
                QVERIFY(play(0,{{"op","open"},{"box",1}}));
            }
            if (kind==Card::Trade) {
                QCOMPARE(data(1)["merchant"].toInt(-1),0);
                QVERIFY(play(1,{{"op","trade"}}));
                QVERIFY(settle());
                QVERIFY(!play(1,{{"op","trade"}}));
                QCOMPARE(data()["hand"].toArray().size(),2);
                QCOMPARE(data(1)["hand"].toArray().size(),3);
            }
            return;
        }
        QFAIL("Card never offered");
    }

    void lootWhisperOnlyAfterEliminationAndNeverBlocksTheTurn() {
        for (int seed=0; seed<64; ++seed) {
            Match m(seed);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","loot"},{"teams",3},{"capacity",3}}));
            m.id = m.view()["id"].toString();
            const QStringList people{owner,guest,observer};
            for (int i=1;i<3;++i) QVERIFY(m.game.act(m.id,1,people[i],"Guest","join",{},m.now++).accepted);
            QVERIFY(m.act(0,"launch").accepted);
            auto data = [&](int seat=0) { return m.view(people[seat])["data"].toObject(); };
            auto play = [&](int seat, QJsonObject input) {
                if (!m.game.act(m.id,m.view(people[seat])["round"].toInt(),people[seat],"Player","play",input,m.now++).accepted) return false;
                for (int i=0;i<64 && m.game.computerPending();++i)
                    if (!m.game.advanceComputer(m.now++).accepted) return false;
                return ChannelGame::validView(m.view(people[seat]));
            };
            for (int i=0;i<3;++i) {
                QVERIFY(!data(i)["offer"].toArray().contains(Arcade::Loot::Whisper));
                QVERIFY(play(i,{{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
            }
            for (int i=0;i<3;++i) QVERIFY(play(i,{{"op","place"},{"box",i}}));
            for (int box : {0,3,4,1,5,6,7,8,9,10,11})
                QVERIFY(play(data()["turn"].toInt(),{{"op","open"},{"box",box}}));
            QCOMPARE(data()["life"].toArray()[0].toInt(),0);
            QCOMPARE(data()["boxes"].toArray().size(),10);
            const int pos=data(1)["offer"].toArray().toVariantList().indexOf(int(Arcade::Loot::Whisper));
            if (pos<0) continue;
            QVERIFY(play(1,{{"op","draft"},{"picks",QJsonArray{pos,(pos+1)%6,(pos+2)%6}}}));
            QVERIFY(play(2,{{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
            for (int i=1;i<3;++i) QVERIFY(play(i,{{"op","place"},{"box",i}}));
            if (data()["turn"]==2) QVERIFY(play(2,{{"op","open"},{"box",4}}));
            QVERIFY(play(1,{{"op","card"},{"index",3}}));
            QVERIFY(!play(2,{{"op","whisper"},{"box",5}}));
            QVERIFY(play(0,{{"op","whisper"},{"box",5}}));
            QVERIFY(!play(0,{{"op","whisper"},{"box",6}}));
            QCOMPARE(data(1)["whisper"].toInt(-1),5);
            QVERIFY(!data(2).contains("whisper"));
            QVERIFY(play(1,{{"op","open"},{"box",6}}));
            QVERIFY(!data(1).contains("whisper"));
            return;
        }
        QFAIL("No whisper after elimination");
    }

    void lootOnlyOffersTradeWhenBothHandsHaveSomethingToExchange() {
        Match m(1);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game","loot"},{"teams",2},{"capacity",2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1,"join").accepted);
        QVERIFY(m.act(0,"launch").accepted);
        const auto data = [&](const QString& id) { return m.view(id)["data"].toObject(); };
        QCOMPARE(data(owner)["offer"].toArray().first().toInt(),int(Arcade::Loot::Trade));
        const auto play = [&](int seat, QJsonObject op) {
            if (!m.act(seat,"play",op,m.view(seat ? guest : owner)["round"].toInt()).accepted) return false;
            for (int i = 0; i < 40 && m.game.computerPending(); ++i)
                if (!m.game.advanceComputer(m.now++).accepted) return false;
            return !m.game.computerPending();
        };
        QVERIFY(play(0, {{"op","draft"},{"picks",QJsonArray{0,1,2}}}));
        QVERIFY(play(1, {{"op","draft"},{"picks",QJsonArray{1,3,5}}}));
        QVERIFY(play(0, {{"op","place"},{"box",0}}));
        QVERIFY(play(1, {{"op","place"},{"box",1}}));
        for (int i = 2; i < 8; i+=2) {
            QVERIFY(!data(owner).contains("tradeBlocked"));
            QVERIFY(play(0, {{"op","open"},{"box",i}}));
            QVERIFY(play(1, {{"op","card"},{"index",0},{"box",i+1}}));
            QVERIFY(play(1, {{"op","open"},{"box",i+1}}));
        }
        QVERIFY(data(guest)["hand"].toArray().isEmpty());
        QVERIFY(data(owner)["tradeBlocked"].toBool());
        QVERIFY(!data(guest).contains("tradeBlocked"));
        QVERIFY(!play(0, {{"op","card"},{"index",0}}));
        QCOMPARE(data(owner)["hand"].toArray().size(), 3);
        QVERIFY(ChannelGame::validView(m.view()));
    }
    void lootCardsAreOptionalAndTheLastSurvivorWins_data() {
        QTest::addColumn<QString>("departure");
        QTest::newRow("connected") << QString{};
        QTest::newRow("connection lost during last strike") << QStringLiteral("disconnected");
        QTest::newRow("winner leaves during last strike") << QStringLiteral("left");
    }
    void lootCardsAreOptionalAndTheLastSurvivorWins() {
        QFETCH(QString, departure);
        QString survivor;
        Match m(10);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "loot"}, {"teams", 2}, {"capacity", 2}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(m.act(0, "launch").accepted);
        auto play = [&](int who, const QJsonObject& in) {
            return m.act(who, "play", in, m.view(who ? guest : owner)["round"].toInt()).accepted;
        };
        for (int step = 0; step < 40 && m.game.active(); ++step) {
            const auto data = m.view()["data"].toObject();
            if (data.value("stage") == "draft") {
                for (int i = 0; i < 2; ++i) {
                    for (auto v : m.view(i ? guest : owner)["data"].toObject()["offer"].toArray())
                        QVERIFY(v.toInt() >= 0 && v.toInt() <= Arcade::Loot::Bribe);
                    QVERIFY(play(i, {{"op", "draft"}, {"picks", QJsonArray{0, 1, 2}}}));
                }
                QCOMPARE(m.view()["data"].toObject()["hand"].toArray().size(), data.value("round").toInt() * 3);
                QVERIFY(play(0, {{"op", "place"}, {"box", 0}}));
                QVERIFY(play(1, {{"op", "place"}, {"box", 0}}));
            } else {
                const int seat = data.value("turn").toInt();
                const auto boxes = data.value("boxes").toArray();
                int box = 0;
                while (box < boxes.size() && boxes[box] == -1) ++box;
                QVERIFY(box < boxes.size());
                QVERIFY(play(seat, {{"op", "open"}, {"box", box}}));
                if (m.view()["data"].toObject()["life"].toArray()[seat] == 0) {
                    survivor = seat ? owner : guest;
                    if (departure == "disconnected") m.game.end(departure, survivor);
                    if (departure == "left") QVERIFY(m.act(1 - seat, "leave").accepted);
                }
            }
            for (int i = 0; i < 64 && m.game.computerPending(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        const auto data = m.view()["data"].toObject();
        QVERIFY(data["round"].toInt() > 1);
        QCOMPARE(m.view()["phase"].toString(), "finished");
        QCOMPARE(m.view()["winner"].toString(), survivor);
        const int winner = m.view()["winner"].toString() == owner ? 0 : 1;
        QCOMPARE(data["rank"].toArray().at(winner).toInt(), 1);
        QCOMPARE(data["life"].toArray().at(1 - winner).toInt(), 0);
    }
    void radarDoesNotLeakUnseenOpponentsToTheClient() {
        Match m(73);
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "neon"}, {"teams", 2}, {"capacity", 8}}));
        m.id = m.view()["id"].toString();
        QVERIFY(m.act(0, "launch").accepted);
        for (int i = 0; i < 20; ++i) {
            const auto data = m.view()["data"].toObject();
            for (int j = 0; j < 8; ++j) {
                const auto mark = data["radar"].toArray().at(j).toArray();
                const bool hidden = j % 2 == 1 && (mark.isEmpty() || mark.at(2).toInt() > 0 || mark.at(3).toBool());
                const double x = data["pilots"].toArray().at(j).toArray().at(0).toDouble();
                if (hidden) QCOMPARE(x, -1.);
                else
                    QVERIFY(x >= 1);
            }
            QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
    }
    void invalidNestedArcadeDataIsRejected() {
        for (auto mode : {"neon", "trail", "loot", "islands", "cloud", "draw", "relic"}) {
            Match m(1);
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", mode}, {"teams", 2}, {"capacity", 2}}));
            m.id = m.view()["id"].toString();
            QVERIFY(m.act(0, "launch").accepted);
            auto view = m.view();
            QVERIFY(ChannelGame::validView(view));
            auto data = view["data"].toObject();
            for (auto key : {"pilots", "snakes", "life", "ports", "line", "strokes", "units"})
                if (data.contains(key)) {
                    auto list = data.value(key).toArray();
                    if (list.isEmpty()) list.append("x");
                    else
                        list[0] = "x";
                    data.insert(key, list);
                }
            view.insert("data", data);
            QVERIFY2(!ChannelGame::validView(view), mode);
        }
    }
    void ownerControlsLobbyAdmissionAndBots() {
        Match m(73);
        QVERIFY(!m.game.start(owner, "Host", 0, 500, {{"game", "cloud"}, {"teams", 2}, {"capacity", 17}}));
        QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "cloud"}, {"teams", 2}, {"capacity", 4}}));
        m.id = m.view()["id"].toString();
        QVERIFY(ChannelGame::validView(m.view(observer)));
        QVERIFY(m.act(1, "join").accepted);
        QVERIFY(!m.act(1, "launch").accepted);
        QVERIFY(!m.act(1, "resize", {{"capacity", 8}}).accepted);
        QVERIFY(m.act(0, "resize", {{"capacity", 6}}).accepted);
        QVERIFY(m.act(0, "launch").accepted);
        QVERIFY(!m.game.act(m.id, 1, observer, "Late", "join", {}, 1337).accepted);
        QCOMPARE(m.view()["players"].toArray().size(), 6);
        for (auto v : {owner, guest}) {
            QVERIFY(ChannelGame::validView(m.view(v)));
            QCOMPARE(m.view(v)["data"].toObject()["line"].toArray(), QJsonArray({-1, -1, -1, -1, -1, -1, -1, -1}));
        }
        QVERIFY(m.act(0, "play", {{"op", "place"}, {"lane", 0}, {"slot", 0}, {"kind", 1}}).accepted);
        QCOMPARE(m.view(guest)["data"].toObject()["line"].toArray().first().toInt(), -1);
        QVERIFY(m.act(0, "play", {{"op", "place"}, {"lane", 0}, {"slot", 0}, {"kind", 2}}).accepted);
        QVERIFY(m.act(0, "play", {{"op", "place"}, {"lane", 0}, {"slot", 0}, {"kind", -1}}).accepted);
        QVERIFY(!m.act(0, "play", {{"op", "place"}, {"lane", 2}, {"slot", 0}, {"kind", 0}}).accepted);
    }
    void computerSeatIsCreatorOnlyAndAtomicWithHumanJoin_data() {
        QTest::addColumn<bool>("humanFirst");
        QTest::newRow("computer-first") << false;
        QTest::newRow("human-first") << true;
    }
    void computerSeatIsCreatorOnlyAndAtomicWithHumanJoin() {
        QFETCH(bool, humanFirst);
        Match match(3);
        QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
        match.id = match.view().value("id").toString();
        const auto waiting = match.view();
        QVERIFY(!match.game.act(match.id, 1, observer, "Observer", "computer", {}, match.now++).accepted);
        QVERIFY(!match.act(0, "computer", {}, 0).accepted);
        QVERIFY(!match.act(0, "computer", {{"extra", true}}).accepted);
        QCOMPARE(match.view(), waiting);
        if (humanFirst) {
            QVERIFY(match.act(1, "join").changed);
            QVERIFY(!match.act(0, "computer").accepted);
            QVERIFY(!match.game.computerPending());
        } else {
            QVERIFY(match.act(0, "computer").changed);
            QCOMPARE(match.view().value("phase").toString(), QString("preparing"));
            const auto players = match.view().value("players").toArray();
            QCOMPARE(players.size(), 2);
            QCOMPARE(players[1].toObject().value("id").toString(), QString("computer"));
            QVERIFY(players[1].toObject().value("computer").toBool());
            const auto full = match.view();
            QVERIFY(!match.act(0, "computer").accepted);
            QVERIFY(!match.act(1, "join").accepted);
            QCOMPARE(match.view(), full);
            QVERIFY(match.game.computerPending());
            QVERIFY(match.game.advanceComputer(match.now++).changed);
            QVERIFY(!match.game.computerPending());
            QVERIFY(match.view("computer").value("setup").toBool());
            for (const auto& viewer : {owner, observer, QString("computer")}) QVERIFY(ChannelGame::validView(match.view(viewer)));
            auto malformed = match.view(); auto people = malformed.value("players").toArray();
            auto computer = people[1].toObject(); computer.insert("computer", false); people[1] = computer;
            malformed.insert("players", people); QVERIFY(!ChannelGame::validView(malformed));
            for (const auto& marker : {QJsonValue("true"), QJsonValue(1), QJsonValue(QJsonValue::Null)}) {
                malformed = match.view(); people = malformed.value("players").toArray();
                computer = people[1].toObject(); computer.insert("computer", marker); people[1] = computer;
                malformed.insert("players", people); QVERIFY(!ChannelGame::validView(malformed));
            }
            malformed = match.view(); people = malformed.value("players").toArray();
            auto human = people[0].toObject(); human.insert("computer", true); people[0] = human;
            malformed.insert("players", people); QVERIFY(!ChannelGame::validView(malformed));
        }
    }

    void computerDecisionsIgnoreOpponentHiddenRolesAndPendingChoice() {
        Match first(7), second(7);
        for (auto* match : {&first, &second}) {
            QVERIFY(match->game.start(owner, "Owner", match->now++, 123456));
            match->id = match->view().value("id").toString();
            QVERIFY(match->act(0, "computer").accepted);
        }
        QVERIFY(first.act(0, "setup", {{"core", 35}, {"trap", 36}}).accepted);
        QVERIFY(second.act(0, "setup", {{"core", 40}, {"trap", 41}}).accepted);
        for (auto* match : {&first, &second}) QVERIFY(match->game.advanceComputer(match->now++).changed);
        QCOMPARE(first.view("computer").value("board"), second.view("computer").value("board"));
        QCOMPARE(first.view().value("turn"), second.view().value("turn"));
        const auto board = first.view("computer").value("board").toArray();
        int column = 0;
        while (board[7 + column].toObject().value("kind") != "neutral") ++column;
        const auto computerMove = [&](Match& match, int from, int to) {
            return match.game.act(match.id, match.view().value("round").toInt(), "computer", "Computer", "move",
                {{"from", from}, {"to", to}}, match.now++).accepted;
        };
        const bool humanStarts = first.view().value("turn") == owner;
        for (auto* match : {&first, &second}) {
            if (humanStarts) {
                QVERIFY(match->move(0, 28 + column, 21 + column));
                QVERIFY(computerMove(*match, 7 + column, 14 + column));
                QVERIFY(match->move(0, 21 + column, 14 + column));
            } else {
                QVERIFY(computerMove(*match, 7 + column, 14 + column));
                QVERIFY(match->move(0, 28 + column, 21 + column));
                QVERIFY(computerMove(*match, 14 + column, 21 + column));
            }
            QCOMPARE(match->view().value("phase").toString(), QString("duel"));
        }
        QVERIFY(first.act(0, "choose", {{"choice", "fire"}}).accepted);
        QVERIFY(second.act(0, "choose", {{"choice", "water"}}).accepted);
        QVERIFY(first.view("computer").value("choice").toString().isEmpty());
        QVERIFY(second.view("computer").value("choice").toString().isEmpty());
        QVERIFY(first.game.advanceComputer(first.now++).changed);
        QVERIFY(second.game.advanceComputer(second.now++).changed);
        const auto computerRole = humanStarts ? "defence" : "attack";
        QCOMPARE(first.view().value("lastBattle").toObject().value(computerRole), second.view().value("lastBattle").toObject().value(computerRole));
        for (auto* match : {&first, &second}) QVERIFY(match->game.end("left", owner));
        for (auto* match : {&first, &second}) {
            const auto terminal = match->view();
            QVERIFY(!match->game.computerPending());
            QVERIFY(!match->game.advanceComputer(match->now++).accepted);
            QCOMPARE(match->view(), terminal);
        }
    }

    void seededComputerMatchCompletesThroughLegalActions() {
        Match match(13);
        QRandomGenerator human(41);
        QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
        match.id = match.view().value("id").toString();
        QVERIFY(match.act(0, "computer").accepted);
        QVERIFY(match.act(0, "setup", {{"core", 35}, {"trap", 36}}).accepted);
        int actions = 0;
        while (match.game.active() && actions++ < 2000) {
            if (match.game.computerPending()) {
                QVERIFY(match.game.advanceComputer(match.now++).changed);
            } else if (match.view().value("phase") == "duel") {
                const QStringList elements{"fire", "water", "ice"};
                QVERIFY(match.act(0, "choose", {{"choice", elements[int(human.bounded(3))]}}).changed);
            } else {
                QCOMPARE(match.view().value("turn").toString(), owner);
                const auto board = match.view().value("board").toArray();
                QVector<QJsonObject> moves;
                for (int from = 0; from < 42; ++from) {
                    const auto piece = board[from].toObject();
                    if (piece.value("owner") != owner || piece.value("kind") == "core" || piece.value("kind") == "trap") continue;
                    for (int to = 0; to < 42; ++to)
                        if (std::abs(from / 7 - to / 7) + std::abs(from % 7 - to % 7) == 1
                            && board[to].toObject().value("owner") != owner) moves.append(QJsonObject{{"from", from}, {"to", to}});
                }
                if (moves.isEmpty()) QVERIFY(match.act(0, "leave").changed);
                else QVERIFY(match.act(0, "move", moves[int(human.bounded(quint32(moves.size())))]).changed);
            }
            QVERIFY(ChannelGame::validView(match.view(owner)));
            QVERIFY(ChannelGame::validView(match.view("computer")));
        }
        QVERIFY2(actions < 2000, "The seeded public match must complete within its bounded action budget.");
        QCOMPARE(match.view().value("phase").toString(), QString("finished"));
        QVERIFY(match.view().value("winner") == owner || match.view().value("winner") == "computer");
        QVERIFY(!match.game.computerPending());
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void elementalBattles_data() {
        QTest::addColumn<QString>("attack");
        QTest::addColumn<QString>("defence");
        QTest::addColumn<QString>("effect");
        QTest::addColumn<bool>("attackerWins");
        QTest::newRow("fire-water") << QString("fire") << QString("water") << QString("extinguish") << false;
        QTest::newRow("ice-fire") << QString("ice") << QString("fire") << QString("melt") << false;
        QTest::newRow("water-ice") << QString("water") << QString("ice") << QString("freeze") << false;
        QTest::newRow("fire-ice") << QString("fire") << QString("ice") << QString("melt") << true;
        QTest::newRow("fire-fire") << QString("fire") << QString("fire") << QString("tie") << false;
        QTest::newRow("water-fire") << QString("water") << QString("fire") << QString("extinguish") << true;
        QTest::newRow("ice-water") << QString("ice") << QString("water") << QString("freeze") << true;
        QTest::newRow("water-water") << QString("water") << QString("water") << QString("tie") << false;
        QTest::newRow("ice-ice") << QString("ice") << QString("ice") << QString("tie") << false;
    }
    void elementalBattles() {
        QFETCH(QString, attack); QFETCH(QString, defence);
        QFETCH(QString, effect); QFETCH(bool, attackerWins);
        Match match(3); QVERIFY(match.prepare());
        const int column = 0;
        const auto first = match.view().value("turn") == owner ? 0 : 1;
        const auto a = first == 0 ? 28 + column : 7 + column;
        const auto b = first == 0 ? 7 + column : 28 + column;
        const auto from = first == 0 ? 21 + column : 14 + column;
        const auto to = first == 0 ? 14 + column : 21 + column;
        QCOMPARE(match.board()[a].toObject().value("kind").toString(), QString("neutral"));
        QCOMPARE(match.board()[b].toObject().value("kind").toString(), QString("neutral"));
        QVERIFY(match.move(first, a, from));
        QVERIFY(!match.view(observer).value("board").toArray()[from].toObject().value("revealed").toBool());
        QCOMPARE(match.view(observer).value("board").toArray()[from].toObject().value("kind").toString(), QString("hidden"));
        QVERIFY(!match.move(first, from, to));
        QVERIFY(match.move(1 - first, b, to));
        QVERIFY(match.move(first, from, to));
        QCOMPARE(match.view().value("phase").toString(), QString("duel"));
        QCOMPARE(match.view().value("lastBattle").toObject().value("effect").toString(), QString("choose"));
        QVERIFY(ChannelGame::validView(match.view(observer)));
        QVERIFY(match.act(first, "choose", {{"choice", attack}}).accepted);
        QCOMPARE(match.view(observer).value("board").toArray()[from].toObject().value("kind").toString(), QString("neutral"));
        QVERIFY(match.act(1 - first, "choose", {{"choice", defence}}).accepted);
        const auto result = match.view(observer);
        const auto battle = result.value("lastBattle").toObject();
        QCOMPARE(battle.value("attack").toString(), attack);
        QCOMPARE(battle.value("defence").toString(), defence);
        QCOMPARE(battle.value("effect").toString(), effect);
        const auto board = result.value("board").toArray();
        if (effect == "tie") {
            QCOMPARE(result.value("phase").toString(), QString("duel"));
            QCOMPARE(result.value("round").toInt(), 4);
            QVERIFY(battle.value("winner").toString().isEmpty());
            QVERIFY(!board[from].toObject().isEmpty());
        } else {
            QCOMPARE(result.value("phase").toString(), QString("playing"));
            QCOMPARE(result.value("round").toInt(), 4);
            QVERIFY(board[from].toObject().isEmpty());
            QCOMPARE(battle.value("winner").toString(), attackerWins ? (first == 0 ? owner : guest) : (first == 0 ? guest : owner));
            QCOMPARE(board[to].toObject().value("kind").toString(), attackerWins ? attack : defence);
            QCOMPARE(result.value("turn").toString(), first == 0 ? guest : owner);
        }
        QVERIFY(ChannelGame::validView(result));
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(guest)));
    }

    void tieChoicesRemainSecretAndReplaceBothWeapons() {
        Match match(3); QVERIFY(match.prepare());
        const int first = match.view().value("turn") == owner ? 0 : 1;
        const int from = first == 0 ? 21 : 14, to = first == 0 ? 14 : 21;
        QVERIFY(match.move(first, first == 0 ? 28 : 7, from));
        QVERIFY(match.move(1 - first, first == 0 ? 7 : 28, to));
        QVERIFY(match.move(first, from, to));
        QVERIFY(match.act(0, "choose", {{"choice", "ice"}}).changed);
        QCOMPARE(match.view(owner).value("choice").toString(), QString("ice"));
        QVERIFY(match.view(guest).value("choice").toString().isEmpty());
        QVERIFY(match.view(observer).value("choice").toString().isEmpty());
        QCOMPARE(match.view(observer).value("board").toArray()[to].toObject().value("kind").toString(), QString("neutral"));
        const auto repeated = match.act(0, "choose", {{"choice", "ice"}});
        QVERIFY(repeated.accepted); QVERIFY(!repeated.changed);
        QVERIFY(!match.act(0, "choose", {{"choice", "water"}}).accepted);
        QVERIFY(!match.act(1, "choose", {{"choice", "rock"}}).accepted);
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(observer)));
        QVERIFY(match.act(1, "choose", {{"choice", "ice"}}).changed);
        QCOMPARE(match.view().value("round").toInt(), 4);
        QCOMPARE(match.view().value("phase").toString(), QString("duel"));
        for (const auto cell : {from, to}) QCOMPARE(match.view(observer).value("board").toArray()[cell].toObject().value("kind").toString(), QString("ice"));
        QVERIFY(match.view().value("choice").toString().isEmpty());
        QVERIFY(!match.act(0, "choose", {{"choice", "fire"}}, 3).accepted);
        QVERIFY(match.act(first, "choose", {{"choice", "fire"}}).accepted);
        QCOMPARE(match.view(observer).value("board").toArray()[from].toObject().value("kind").toString(), QString("ice"));
        QVERIFY(match.act(1 - first, "choose", {{"choice", "water"}}).accepted);
        QCOMPARE(match.view().value("round").toInt(), 5);
        QCOMPARE(match.view().value("phase").toString(), QString("playing"));
        const auto survivor = match.view(observer).value("board").toArray()[to].toObject();
        QCOMPARE(survivor.value("owner").toString(), first == 0 ? guest : owner);
        QCOMPARE(survivor.value("kind").toString(), QString("water"));
        QVERIFY(survivor.value("revealed").toBool());
        QVERIFY(match.move(1 - first, to, from));
        QCOMPARE(match.view(observer).value("board").toArray()[from].toObject(), survivor);
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void onlyNeutralOpponentChoosesAgainstAnEstablishedElement_data() {
        QTest::addColumn<bool>("establishedAttacks");
        QTest::newRow("neutral-attacks") << false;
        QTest::newRow("established-attacks") << true;
    }
    void onlyNeutralOpponentChoosesAgainstAnEstablishedElement() {
        QFETCH(bool, establishedAttacks);
        Match match(3); QVERIFY(match.prepare());
        const int first = match.view().value("turn") == owner ? 0 : 1;
        const int a = first == 0 ? 28 : 7, b = first == 0 ? 7 : 28;
        const int from = first == 0 ? 21 : 14, to = first == 0 ? 14 : 21;
        QVERIFY(match.move(first, a, from)); QVERIFY(match.move(1 - first, b, to));
        QVERIFY(match.move(first, from, to));
        QVERIFY(match.act(first, "choose", {{"choice", "fire"}}).accepted);
        QVERIFY(match.act(1 - first, "choose", {{"choice", "ice"}}).accepted);
        QVERIFY(match.move(1 - first, b + 1, to + 1));
        const int target = establishedAttacks ? to + 1 : to;
        if (establishedAttacks) QVERIFY(match.move(first, to, target));
        else {
            QVERIFY(match.move(first, a + 1, from + 1));
            QVERIFY(match.move(1 - first, to + 1, target));
        }
        QCOMPARE(match.view().value("phase").toString(), QString("duel"));
        QVERIFY(!match.act(first, "choose", {{"choice", "ice"}}).accepted);
        auto completedChoice = match.view(first == 0 ? guest : owner);
        auto players = completedChoice.value("players").toArray();
        auto neutral = players[1 - first].toObject(); neutral.insert("chosen", true); players[1 - first] = neutral;
        completedChoice.insert("players", players); completedChoice.insert("choice", "water");
        QVERIFY(!ChannelGame::validView(completedChoice));
        auto invalidPhase = match.view(observer); invalidPhase.insert("phase", "playing"); invalidPhase.insert("duel", QJsonObject{});
        QVERIFY(!ChannelGame::validView(invalidPhase));
        auto wrongBattle = match.view(observer); auto battle = wrongBattle.value("lastBattle").toObject();
        battle.insert("defence", "ice"); wrongBattle.insert("lastBattle", battle);
        QVERIFY(!ChannelGame::validView(wrongBattle));
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(guest)));
        QVERIFY(match.act(1 - first, "choose", {{"choice", "water"}}).accepted);
        QCOMPARE(match.view().value("phase").toString(), QString("playing"));
        const auto piece = match.view(observer).value("board").toArray()[target].toObject();
        QCOMPARE(piece.value("kind").toString(), QString("water"));
        QCOMPARE(piece.value("owner").toString(), first == 0 ? guest : owner);
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void coreCaptureAndPersistentTrap_data() {
        QTest::addColumn<bool>("trap");
        QTest::newRow("core") << false;
        QTest::newRow("trap") << true;
    }
    void coreCaptureAndPersistentTrap() {
        QFETCH(bool, trap);
        Match match(3); QVERIFY(match.prepare(35, 36, trap ? 0 : 7, trap ? 7 : 1));
        QCOMPARE(match.view().value("turn").toString(), owner);
        QVERIFY(match.move(0, 28, 21)); QVERIFY(match.move(1, 13, 20));
        QVERIFY(match.move(0, 21, 14)); QVERIFY(match.move(1, 20, 13));
        QVERIFY(match.move(0, 14, 7));
        const auto result = match.view(observer);
        QCOMPARE(result.value("lastBattle").toObject().value("effect").toString(), trap ? QString("trap") : QString("capture"));
        QVERIFY(result.value("board").toArray()[14].toObject().isEmpty());
        if (trap) {
            QCOMPARE(result.value("board").toArray()[7].toObject().value("kind").toString(), QString("trap"));
            QCOMPARE(result.value("board").toArray()[7].toObject().value("owner").toString(), guest);
            QCOMPARE(result.value("phase").toString(), QString("playing"));
            QVERIFY(match.game.active());
        } else {
            QCOMPARE(result.value("winner").toString(), owner);
            QCOMPARE(result.value("phase").toString(), QString("finished"));
            QVERIFY(!match.game.active());
            QVERIFY(!match.move(1, 13, 20));
            QCOMPARE(match.view(guest).value("core").toInt(), -1);
            auto forgedForfeit = result; forgedForfeit.insert("reason", "left");
            QVERIFY(!ChannelGame::validView(forgedForfeit));
        }
        QVERIFY(ChannelGame::validView(result));
        QVERIFY(ChannelGame::validView(match.view(guest)));
    }

    void eliminatingEveryMovablePieceWinsWithoutCapturingCore() {
        Match match(3); QVERIFY(match.prepare(35, 28, 0, 1));
        int guestLosses = 0;
        int waitingCell = 34;
        for (int action = 0; action < 400 && match.game.active(); ++action) {
            if (match.view().value("turn") == owner) {
                const auto target = waitingCell == 34 ? 27 : 34;
                QVERIFY(match.move(0, waitingCell, target));
                waitingCell = target;
                continue;
            }
            // Drive each real guest piece into the trap through currently empty cells.
            const auto board = match.board();
            bool moved = false;
            for (int source = 0; source < 42 && !moved; ++source) {
                const auto piece = board[source].toObject();
                if (piece.value("owner") != guest || piece.value("kind") == "core" || piece.value("kind") == "trap") continue;
                QVector<int> previous(42, -1), queue{source};
                previous[source] = source;
                for (int head = 0; head < queue.size() && previous[28] < 0; ++head) {
                    const auto from = queue[head];
                    for (int to = 0; to < 42; ++to) {
                        if (previous[to] >= 0 || std::abs(from / 7 - to / 7) + std::abs(from % 7 - to % 7) != 1
                            || (to != 28 && !board[to].toObject().isEmpty())) continue;
                        previous[to] = from; queue.append(to);
                    }
                }
                if (previous[28] < 0) continue;
                int next = 28;
                while (previous[next] != source) next = previous[next];
                QVERIFY(match.move(1, source, next));
                if (next == 28) ++guestLosses;
                moved = true;
            }
            QVERIFY2(moved, "Every remaining guest weapon must have a route to the exposed trap.");
            QVERIFY(ChannelGame::validView(match.view(owner)));
            QVERIFY(ChannelGame::validView(match.view(guest)));
        }
        QCOMPARE(guestLosses, 12);
        QCOMPARE(match.view().value("phase").toString(), QString("finished"));
        QCOMPARE(match.view().value("winner").toString(), owner);
        const auto board = match.board();
        QCOMPARE(board[0].toObject().value("kind").toString(), QString("core"));
        QCOMPARE(board[28].toObject().value("kind").toString(), QString("trap"));
        QCOMPARE(match.view().value("lastBattle").toObject().value("effect").toString(), QString("trap"));
    }

    void completingSetupLocksHiddenRolesAndReadiesImmediately() {
        Match match(3);
        QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
        match.id = match.view().value("id").toString();
        QVERIFY(match.act(0, "setup", {{"core", 35}, {"trap", 36}}).changed);
        QCOMPARE(match.view().value("phase").toString(), QString("waiting"));
        QVERIFY(match.view().value("players").toArray()[0].toObject().value("ready").toBool());
        QVERIFY(!match.view().contains("readyMs"));
        const auto before = match.view();
        const auto repeated = match.act(0, "setup", {{"core", 35}, {"trap", 36}});
        QVERIFY(repeated.accepted); QVERIFY(!repeated.changed);
        QCOMPARE(match.view(), before);
        QVERIFY(!match.act(0, "setup", {{"core", 37}, {"trap", 38}}).accepted);
        QVERIFY(!match.act(0, "ready").accepted);
        QMap<QString, int> kinds;
        for (const auto& value : match.view().value("board").toArray()) {
            const auto piece = value.toObject();
            if (!piece.isEmpty()) ++kinds[piece.value("kind").toString()];
        }
        QCOMPARE(kinds, (QMap<QString, int>{{"core", 1}, {"trap", 1}, {"neutral", 12}}));
        QVERIFY(match.act(1, "join").changed);
        QCOMPARE(match.view().value("phase").toString(), QString("preparing"));
        QVERIFY(match.act(1, "setup", {{"core", 0}, {"trap", 1}}).changed);
        QCOMPARE(match.view().value("phase").toString(), QString("playing"));
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(guest)));
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void invalidMoves_data() {
        QTest::addColumn<QString>("action"); QTest::addColumn<QJsonObject>("selection");
        QTest::newRow("negative") << QString("move") << QJsonObject{{"from", -1}, {"to", 21}};
        QTest::newRow("outside") << QString("move") << QJsonObject{{"from", 28}, {"to", 42}};
        QTest::newRow("fractional") << QString("move") << QJsonObject{{"from", 28.5}, {"to", 21}};
        QTest::newRow("diagonal") << QString("move") << QJsonObject{{"from", 28}, {"to", 22}};
        QTest::newRow("jump") << QString("move") << QJsonObject{{"from", 28}, {"to", 14}};
        QTest::newRow("row-wrap") << QString("move") << QJsonObject{{"from", 28}, {"to", 27}};
        QTest::newRow("friendly") << QString("move") << QJsonObject{{"from", 28}, {"to", 29}};
        QTest::newRow("enemy") << QString("move") << QJsonObject{{"from", 7}, {"to", 14}};
        QTest::newRow("core") << QString("move") << QJsonObject{{"from", 35}, {"to", 28}};
        QTest::newRow("trap") << QString("move") << QJsonObject{{"from", 36}, {"to", 29}};
        QTest::newRow("extra-field") << QString("move") << QJsonObject{{"from", 28}, {"to", 21}, {"extra", true}};
        QTest::newRow("setup-locked") << QString("setup") << QJsonObject{{"core", 37}, {"trap", 38}};
        QTest::newRow("no-duel") << QString("choose") << QJsonObject{{"choice", "fire"}};
    }
    void invalidMoves() {
        QFETCH(QString, action); QFETCH(QJsonObject, selection);
        Match match(3); QVERIFY(match.prepare());
        const auto initial = match.view();
        QVERIFY(!match.act(0, action, selection).accepted);
        QCOMPARE(match.view(), initial);
    }

    void replayDepartureAndRestartCannotMutateAnotherGame() {
        Match match(3); QVERIFY(match.prepare());
        const auto initial = match.view();
        QVERIFY(!match.game.act(match.id, 1, observer, "Observer", "move", {{"from", 28}, {"to", 21}}, match.now++).accepted);
        QVERIFY(!match.game.act("wrong-id", 1, owner, "Owner", "move", {{"from", 28}, {"to", 21}}, match.now++).accepted);
        QCOMPARE(match.view(), initial);
        QVERIFY(match.move(0, 28, 21));
        const auto moved = match.view();
        QVERIFY(!match.act(0, "move", {{"from", 28}, {"to", 21}}, 1).accepted);
        QVERIFY(!match.act(1, "move", {{"from", 7}, {"to", 14}}, 1).accepted);
        QCOMPARE(match.view(), moved);
        QVERIFY(match.act(1, "leave").changed);
        QVERIFY(!match.game.active());
        QCOMPARE(match.view().value("winner").toString(), owner);
        QCOMPARE(match.view().value("phase").toString(), QString("finished"));
        QVERIFY(match.view().value("turn").toString().isEmpty());
        QVERIFY(!match.act(1, "leave").accepted);
        QVERIFY(!match.game.end("again"));
        QVERIFY(ChannelGame::validView(match.view()));
        const auto oldId = match.id;
        QVERIFY(match.game.start(owner, "Owner", match.now++, 234567));
        match.id = match.view().value("id").toString();
        QVERIFY(match.id != oldId);
        QCOMPARE(match.view().value("phase").toString(), QString("waiting"));
        QVERIFY(!match.view().value("setup").toBool());
        QVERIFY(match.view().value("lastBattle").toObject().isEmpty());
        QVERIFY(!match.game.act(oldId, 1, guest, "Guest", "join", {}, match.now++).accepted);
        QCOMPARE(match.view().value("players").toArray().size(), 1);
    }

    void leavingOrDisconnectingAwardsTheOpponent_data() {
        QTest::addColumn<QString>("stage");
        QTest::addColumn<int>("departing");
        QTest::addColumn<QString>("reason");
        for (const auto* stage : {"unprepared", "one-prepared", "playing", "duel", "after-battle"})
            for (int departing = 0; departing < 2; ++departing)
                for (const auto* reason : {"left", "disconnected"})
                    QTest::newRow(qPrintable(QString("%1-%2-%3").arg(stage).arg(departing).arg(reason)))
                        << QString(stage) << departing << QString(reason);
    }
    void leavingOrDisconnectingAwardsTheOpponent() {
        QFETCH(QString, stage); QFETCH(int, departing); QFETCH(QString, reason);
        Match match(3);
        if (stage == "unprepared" || stage == "one-prepared") {
            QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
            match.id = match.view().value("id").toString();
            QVERIFY(match.act(1, "join").accepted);
            if (stage == "one-prepared") QVERIFY(match.act(0, "setup", {{"core", 35}, {"trap", 36}}).accepted);
        } else {
            QVERIFY(match.prepare());
            if (stage == "duel" || stage == "after-battle") {
                const int first = match.view().value("turn") == owner ? 0 : 1;
                const int from = first == 0 ? 21 : 14, to = first == 0 ? 14 : 21;
                QVERIFY(match.move(first, first == 0 ? 28 : 7, from));
                QVERIFY(match.move(1 - first, first == 0 ? 7 : 28, to));
                QVERIFY(match.move(first, from, to));
                if (stage == "duel") QVERIFY(match.act(0, "choose", {{"choice", "water"}}).accepted);
                else {
                    QVERIFY(match.act(first, "choose", {{"choice", "fire"}}).accepted);
                    QVERIFY(match.act(1 - first, "choose", {{"choice", "ice"}}).accepted);
                }
            }
        }
        const auto before = match.view();
        QVERIFY(!match.game.end(reason, observer));
        QVERIFY(!match.game.end("cancelled", departing == 0 ? owner : guest));
        QCOMPARE(match.view(), before);
        if (reason == "left") QVERIFY(match.act(departing, "leave").changed);
        else QVERIFY(match.game.end(reason, departing == 0 ? owner : guest));
        QCOMPARE(match.view().value("phase").toString(), QString("finished"));
        QCOMPARE(match.view().value("winner").toString(), departing == 0 ? guest : owner);
        QCOMPARE(match.view().value("reason").toString(), reason);
        QVERIFY(!match.game.active());
        QVERIFY(match.view().value("turn").toString().isEmpty());
        QVERIFY(match.view().value("duel").toObject().isEmpty());
        QVERIFY(match.view(owner).value("choice").toString().isEmpty());
        QVERIFY(match.view(guest).value("choice").toString().isEmpty());
        for (const auto& player : match.view().value("players").toArray())
            QVERIFY(!player.toObject().value("chosen").toBool());
        for (const auto& viewer : {owner, guest, observer}) QVERIFY(ChannelGame::validView(match.view(viewer)));
        const auto ended = match.view();
        QVERIFY(!match.game.end(reason, departing == 0 ? owner : guest));
        QVERIFY(!match.act(departing, "leave").accepted);
        QCOMPARE(match.view(), ended);
        for (const auto& replacement : {QString{}, QString("arbitrary")}) {
            auto invalid = ended; invalid.insert("reason", replacement);
            QVERIFY(!ChannelGame::validView(invalid));
        }
        auto invalid = ended; invalid.insert("winner", observer);
        QVERIFY(!ChannelGame::validView(invalid));
        invalid = ended; invalid.insert("phase", "cancelled");
        QVERIFY(!ChannelGame::validView(invalid));
        if (stage == "unprepared" || stage == "one-prepared") {
            invalid = ended; invalid.insert("round", 2);
            QVERIFY(!ChannelGame::validView(invalid));
            auto board = ended.value("board").toArray();
            auto piece = board[28].toObject(); piece.insert("revealed", true); board[28] = piece;
            invalid = ended; invalid.insert("board", board);
            QVERIFY(!ChannelGame::validView(invalid));
        }
        if (stage == "duel") {
            auto battle = ended.value("lastBattle").toObject();
            battle.insert("attack", "ice"); battle.insert("defence", "ice"); battle.insert("effect", "tie");
            invalid = ended; invalid.insert("lastBattle", battle);
            QVERIFY(!ChannelGame::validView(invalid));
        }
    }

    void loneDepartureAndUnknownShutdownDoNotInventAWinner_data() {
        QTest::addColumn<bool>("twoPlayers");
        QTest::addColumn<QString>("departing");
        QTest::newRow("lone-departure") << false << owner;
        QTest::newRow("lone-shutdown") << false << QString{};
        QTest::newRow("two-player-unknown-shutdown") << true << QString{};
    }
    void loneDepartureAndUnknownShutdownDoNotInventAWinner() {
        QFETCH(bool, twoPlayers); QFETCH(QString, departing);
        Match match(3);
        QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
        match.id = match.view().value("id").toString();
        if (twoPlayers) QVERIFY(match.act(1, "join").accepted);
        QVERIFY(match.game.end("disconnected", departing));
        QCOMPARE(match.view().value("phase").toString(), QString("cancelled"));
        QVERIFY(match.view().value("winner").toString().isEmpty());
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void snapshotValidationRejectsMalformedKnownFieldsButAllowsExtensions() {
        Match match(3); QVERIFY(match.prepare());
        const auto state = match.view();
        QVERIFY(ChannelGame::validView(state));
        auto extended = state;
        extended.insert("hostId", observer); extended.insert("connected", true); extended.insert("error", "");
        auto players = extended.value("players").toArray(); auto player = players[0].toObject();
        player.insert("future", "optional"); players[0] = player; extended.insert("players", players);
        QVERIFY(ChannelGame::validView(extended));
        for (const auto& key : state.keys()) {
            auto missing = state; missing.remove(key);
            QVERIFY2(!ChannelGame::validView(missing), qPrintable(key));
        }
        for (const auto& replacement : {QJsonValue(-1), QJsonValue(1.5), QJsonValue("1")}) {
            auto invalid = state; invalid.insert("round", replacement);
            QVERIFY(!ChannelGame::validView(invalid));
        }
        auto board = state.value("board").toArray();
        auto invalid = state; auto shortBoard = board; shortBoard.removeLast(); invalid.insert("board", shortBoard);
        QVERIFY(!ChannelGame::validView(invalid));
        auto cell = board[28].toObject(); cell.insert("owner", observer); board[28] = cell; invalid = state; invalid.insert("board", board);
        QVERIFY(!ChannelGame::validView(invalid));
        board = state.value("board").toArray(); cell = board[28].toObject(); cell.insert("kind", "hidden"); cell.insert("revealed", true); board[28] = cell;
        invalid = state; invalid.insert("board", board); QVERIFY(!ChannelGame::validView(invalid));
        board = state.value("board").toArray(); board[21] = board[28]; invalid = state; invalid.insert("board", board);
        QVERIFY(!ChannelGame::validView(invalid));
        players = state.value("players").toArray(); players[1] = players[0]; invalid = state; invalid.insert("players", players);
        QVERIFY(!ChannelGame::validView(invalid));
        invalid = state; invalid.insert("choice", "fire"); QVERIFY(!ChannelGame::validView(invalid));
        invalid = state; invalid.insert("turn", observer); QVERIFY(!ChannelGame::validView(invalid));
        invalid = state; invalid.insert("duel", QJsonObject{{"from", 14}, {"to", 21}}); QVERIFY(!ChannelGame::validView(invalid));
        invalid = state; invalid.insert("future", QString(17000, 'x')); QVERIFY(!ChannelGame::validView(invalid));
        invalid = state; invalid.insert("setup", "true"); QVERIFY(!ChannelGame::validView(invalid));
    }

    void disconnectSnapshotsRemainValidDuringSecretDuel() {
        Match match(3); QVERIFY(match.prepare());
        const int first = match.view().value("turn") == owner ? 0 : 1;
        const int from = first == 0 ? 21 : 14, to = first == 0 ? 14 : 21;
        QVERIFY(match.move(first, first == 0 ? 28 : 7, from));
        QVERIFY(match.move(1 - first, first == 0 ? 7 : 28, to));
        QVERIFY(match.move(first, from, to));
        QVERIFY(match.act(0, "choose", {{"choice", "water"}}).accepted);
        auto disconnected = match.view();
        disconnected.insert("phase", "cancelled"); disconnected.insert("reason", "disconnected");
        disconnected.insert("choice", ""); disconnected.insert("turn", ""); disconnected.insert("duel", QJsonObject{});
        auto players = disconnected.value("players").toArray();
        for (qsizetype i = 0; i < players.size(); ++i) { auto player = players[i].toObject(); player.insert("chosen", false); players[i] = player; }
        disconnected.insert("players", players);
        QVERIFY(ChannelGame::validView(disconnected));
        QVERIFY(match.game.end("disconnected"));
        QCOMPARE(match.view(), disconnected);
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }

    void setupIsPrivateAndRequiredBeforePlay() {
        Match match(17);
        QVERIFY(match.game.start(owner, "Owner", match.now++, 123456));
        match.id = match.view().value("id").toString();
        QVERIFY(ChannelGame::validView(match.view()));
        QVERIFY(!match.act(0, "ready").accepted);
        QVERIFY(match.act(1, "join").accepted);
        QVERIFY(!match.game.act(match.id, 1, observer, "Observer", "join", {}, match.now++).accepted);
        for (const auto& selection : {QJsonObject{{"core", 35}, {"trap", 35}},
                QJsonObject{{"core", 0}, {"trap", 1}}, QJsonObject{{"core", 35}},
                QJsonObject{{"core", 35.5}, {"trap", 36}}}) {
            const auto before = match.view();
            QVERIFY(!match.act(0, "setup", selection).accepted);
            QCOMPARE(match.view(), before);
        }
        QVERIFY(match.act(0, "setup", {{"core", 35}, {"trap", 36}}).changed);
        const auto ownView = match.view(owner);
        QCOMPARE(ownView.value("core").toInt(), 35);
        QCOMPARE(ownView.value("trap").toInt(), 36);
        QVERIFY(ownView.value("players").toArray()[0].toObject().value("ready").toBool());
        const auto publicView = match.view(observer);
        QCOMPARE(publicView.value("core").toInt(), -1);
        QVERIFY(!publicView.value("setup").toBool());
        const auto board = publicView.value("board").toArray();
        QCOMPARE(board.size(), 42);
        for (int i = 28; i < 42; ++i) QCOMPARE(board[i].toObject().value("kind").toString(), QString("hidden"));
        QVERIFY(!match.move(0, 28, 21));
        QVERIFY(match.act(1, "setup", {{"core", 0}, {"trap", 1}}).changed);
        QCOMPARE(match.view().value("phase").toString(), QString("playing"));
        QVERIFY(ChannelGame::validView(match.view(owner)));
        QVERIFY(ChannelGame::validView(match.view(guest)));
        QVERIFY(ChannelGame::validView(match.view(observer)));
    }
};
QTEST_GUILESS_MAIN(ChannelGameTests)
#include "channel_game_tests.moc"
