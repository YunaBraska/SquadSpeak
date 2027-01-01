#include "../src/forest_defense.hpp"
#include <QJsonArray>
#include <QJsonDocument>
#include <QSet>
#include <QTest>
#include <algorithm>

static QVector<bool> roadsOf(const QJsonObject& state) {
    const int width = state["width"].toInt();
    QVector<bool> roads(width * width);
    for (const auto& path : state["paths"].toArray())
        for (const auto& cell : path.toArray()) roads[cell.toInt()] = true;
    return roads;
}

class ForestDefenseTests final : public QObject {
    Q_OBJECT
private slots:
    void towerPreviewMatchesAnActualWindSiege() {
        ForestDefense game;
        game.start(51, 2, 2, 2);
        const auto initial=game.view(0);
        const auto roads=roadsOf(initial);
        const int w=initial["width"].toInt();
        int site=-1;
        for(int i=w/2-1; i<roads.size()-2; i+=w) {
            if(!roads[i] && !roads[i+2]) { site=i; break; }
        }
        QVERIFY(site>=0);
        for (int i=0;i<2;++i) {
            QVERIFY(game.act(i,{{"op","build"},{"kind","wind"},{"cell",site+2*i}}));
            const auto offer=game.view(i)["offers"].toArray()[i].toArray();
            const int card=offer[1].toInt()!=18 ? offer[1].toInt() : offer[2].toInt();
            QVERIFY(game.act(i,{{"op","card"},{"wave",1},{"card",card}}));
        }
        const auto rules=ForestDefense::towerCosts();
        QCOMPARE(rules["damage"].toObject()["wind"].toInt(),9);
        const int siege=rules["siege"].toObject()["wind"].toInt();
        QCOMPARE(siege,2);
        for (int tick=0;tick<5;++tick) {
            game.tick();
            const auto towers=game.view(0)["towers"].toArray();
            const auto target=towers[1].toObject();
            const int loss=target["maxHp"].toInt()-target["hp"].toInt();
            if (!loss) continue;
            QCOMPARE(loss,siege);
            return;
        }
        QFAIL("Wind towers in range of one another never fired");
    }

    void constructionRespectsLivingTeamTerritory() {
        ForestDefense game;
        game.start(51, 2, 2, 2);
        const auto v=game.view(0);
        const int w=v["width"].toInt();
        const auto roads=roadsOf(v);
        int home=-1, enemy=-1;
        for(int p=0;p<roads.size();++p) {
            if(roads[p] || p%w==w/2) continue;
            if(p%w<w/2 && home<0) home=p;
            if(p%w>w/2 && enemy<0) enemy=p;
        }
        QVERIFY(home>=0 && enemy>=0);
        QVERIFY(game.act(0,{{"op","build"},{"kind","frost"},{"cell",home}}));
        QVERIFY(!game.act(0,{{"op","build"},{"kind","frost"},{"cell",enemy}}));
        QVERIFY(game.act(1,{{"op","build"},{"kind","frost"},{"cell",enemy}}));
    }

    void automaticFrostDraftUnlocksTheWaveWhenBothCardsMatch() {
        for(int seed=1;seed<=1024;++seed) {
            ForestDefense game;
            game.start(seed,1,1,1);
            const auto v=game.view(0);
            const auto offer=v["offers"].toArray()[0].toArray();
            if(offer[1].toInt()>=6 || offer[2].toInt()!=2)continue;
            const auto roads=roadsOf(v);
            int cell=0;
            while(roads[cell])++cell;
            QVERIFY(game.act(0,{{"op","build"},{"kind","frost"},{"cell",cell}}));
            QVERIFY(game.act(0,{{"op","ready"}}));
            game.tick();
            const auto cards=game.view(0)["boosts"].toArray()[0].toArray();
            QCOMPARE(cards[2].toInt(),1);
            return;
        }
        QFAIL("No frost pair offered");
    }

    void choosingTheWaveCardStartsTheWave() {
        ForestDefense game;
        game.start(51,1,1,1);
        const auto v=game.view(0);
        const int card=v["offers"].toArray()[0].toArray()[1].toInt();
        QVERIFY(game.act(0,{{"op","card"},{"wave",1},{"card",card}}));
        game.tick();
        QCOMPARE(game.view(0)["phase"].toString(),QString("fight"));
    }

    void choosingCardsStillPreparesBotsAndLetsTeammatesBuildUntilWaveStarts() {
        ForestDefense game;
        game.start(51, 6, 2, 4);
        const auto initial=game.view(0);
        const auto roads=roadsOf(initial);
        const int width=initial["width"].toInt();
        int home=-1,enemy=-1;
        for(int cell=0;cell<roads.size();++cell) {
            if(roads[cell] || cell%width==width/2)continue;
            if(cell%width<width/2 && home<0)home=cell;
            if(cell%width>width/2 && enemy<0)enemy=cell;
        }
        QVERIFY(home>=0 && enemy>=0);
        const int chosen=initial["offers"].toArray()[0].toArray()[1].toInt();
        QVERIFY(game.act(0,{{"op","card"},{"wave",1},{"card",chosen}}));
        QVERIFY(!game.act(2,{{"op","build"},{"cell",enemy},{"kind","frost"}}));
        QVERIFY(game.act(2,{{"op","build"},{"cell",home},{"kind","frost"}}));
        game.tick();
        QCOMPARE(game.view(0)["phase"],QJsonValue("build"));
        const auto towers=game.view(0)["towers"].toArray();
        QVERIFY(std::any_of(towers.begin(),towers.end(),[](auto tower){return tower.toObject()["owner"]==4;}));
        const int other=game.view(1)["offers"].toArray()[1].toArray()[1].toInt();
        QVERIFY(game.act(1,{{"op","card"},{"wave",1},{"card",other}}));
        game.tick();
        QCOMPARE(game.view(0)["phase"],QJsonValue("fight"));
    }

    void newTowersAreForbiddenDuringWavesForHumansAndBots() {
        ForestDefense game;
        game.start(51,2,1,1);
        const auto initial=game.view(0);
        const auto roads=roadsOf(initial);
        int cell=0;
        while(roads[cell])++cell;
        QVERIFY(game.act(0,{{"op","build"},{"cell",cell},{"kind","frost"}}));
        const int id=game.view(0)["towers"].toArray().first().toObject()["id"].toInt();
        const int chosen=initial["offers"].toArray()[0].toArray()[1].toInt();
        QVERIFY(game.act(0,{{"op","card"},{"wave",1},{"card",chosen}}));
        game.tick();
        QCOMPARE(game.view(0)["phase"],QJsonValue("fight"));
        auto state=game.view(0);
        QSet<int> towers;
        for(const auto& tower:state["towers"].toArray()) {
            const auto t=tower.toObject();
            towers.insert(t["id"].toInt());
        }
        const auto placed=state["towers"].toArray();
        do {++cell;} while(roads[cell] || std::any_of(placed.begin(),placed.end(),[&](auto t){return t.toObject()["cell"]==cell;}));
        QVERIFY(!game.act(0,{{"op","build"},{"cell",cell},{"kind","frost"}}));
        QVERIFY(game.act(0,{{"op","upgrade"},{"id",id}}));
        for(int tick=0;tick<200 && game.view(0)["phase"]=="fight";++tick) {
            game.tick();
            for(const auto& tower:game.view(0)["towers"].toArray())QVERIFY(towers.contains(tower.toObject()["id"].toInt()));
        }
    }

    void newlyBuiltTowersHaveFullHealth() {
        ForestDefense game;
        game.start(51,1,1,1);
        const auto roads=roadsOf(game.view(0));
        int cell=0;
        while (roads[cell]) ++cell;
        QVERIFY(game.act(0,{{"op","build"},{"kind","frost"},{"cell",cell}}));
        const auto tower=game.view(0)["towers"].toArray().first().toObject();
        QCOMPARE(tower["hp"],tower["maxHp"]);
    }

    void eachBuilderHasFourSlotsRegardlessOfTeamSize() {
        for(int seats=1;seats<=12;++seats) {
            for(int teams=1;teams<=std::min(4,seats);++teams) {
                ForestDefense game;
                game.start(51,seats,teams,seats);
                for(int s=0;s<seats;++s) QCOMPARE(game.view(s)["limit"].toInt(),4);
            }
        }
    }

    void fourTowersCannotUseUpAnAlliesSlotsAndSellingFreesOne() {
        ForestDefense game;
        game.start(51,2,1,2);
        game.control(0,true);
        game.control(1,true);
        for (int i=0;i<2000 && !game.finished();++i) {
            game.tick();
            auto v=game.view(0);
            auto towers=v["towers"].toArray();
            if (towers.size()!=8 || v["gold"].toArray()[0].toInt()<12 || v["phase"]!="build") continue;
            QVERIFY(ForestDefense::valid(v,2));
            int mine=0, ally=-1, own=-1;
            for (int k=0;k<towers.size();++k) {
                if (towers[k].toObject()["owner"]==0) { ++mine; own=k; }
                else ally=k;
            }
            QCOMPARE(mine,4);
            auto changed=towers[ally].toObject();
            changed["owner"]=0;
            towers[ally]=changed;
            v["towers"]=towers;
            QVERIFY(!ForestDefense::valid(v,2));
            game.control(0,false);
            int cell=0;
            const auto roads=roadsOf(v);
            while (roads[cell] || std::any_of(towers.begin(),towers.end(),[&](const auto& t){
                return t.toObject()["cell"]==cell;
            })) ++cell;
            const QJsonObject place{{"op","build"},{"kind","frost"},{"cell",cell}};
            QVERIFY(!game.act(0,place));
            QVERIFY(game.act(0,{{"op","sell"},{"id",towers[own].toObject()["id"]}}));
            QVERIFY(game.act(0,place));
            QVERIFY(ForestDefense::valid(game.view(0),2));
            return;
        }
        QFAIL("Two allies must be able to field four towers each");
    }

    void largeCooperativeWavesSendLateBossesOnBothApproaches() {
        ForestDefense game;
        game.start(51,4,1,1);
        game.control(0,true);
        QSet<int> early, late, paths;
        for (int tick=0;tick<4000 && !game.finished();++tick) {
            game.tick();
            const auto v=game.view(0);
            const int wave=v["wave"].toInt();
            if (wave>9) break;
            if (wave!=3 && wave!=9) continue;
            for (auto item:v["mobs"].toArray()) {
                const auto mob=item.toObject();
                if (mob["type"]!=4) continue;
                if (wave==3) early.insert(mob["id"].toInt());
                else {
                    late.insert(mob["id"].toInt());
                    paths.insert(mob["path"].toInt());
                }
            }
        }
        QCOMPARE(early.size(),1);
        QCOMPARE(late.size(),2);
        QCOMPARE(paths.size(),2);
    }

    void duelOpeningLetsBothPlayersRecoverAfterMissingAnApproach() {
        ForestDefense game;
        game.start(51,2,2,2);
        // Even with no towers, both teams should be able to defend the first boss.
        for(int wave=1;wave<=2;++wave) {
            const int count=game.view(0)["total"].toInt();
            for(int s=0;s<2;++s)QVERIFY(game.act(s,{{"op","ready"}}));
            game.tick();
            QCOMPARE(game.view(0)["total"].toInt(),count);
            for(int step=0;step<800 && game.pending();++step)game.tick();
            const auto view=game.view(0);
            QCOMPARE(view["phase"].toString(),QString("build"));
            QCOMPARE(view["lives"].toArray()[0],view["lives"].toArray()[1]);
            QVERIFY(view["lives"].toArray()[0].toInt()>0);
        }
        QCOMPARE(game.view(0)["formation"].toArray()[4].toInt(),2);
    }

    void teamBossWaveGivesBothApproachesAThreatAfterTheFirstBoss() {
        ForestDefense game;
        game.start(51,12,4,1);
        game.control(0,true);
        QSet<int> approaches;
        int announced=0;
        for(int step=0;step<4000 && !game.finished();++step) {
            const auto v=game.view(0);
            if(v["wave"]==5 && v["phase"]=="build")announced=v["formation"].toArray()[4].toInt();
            if(v["wave"]==6) {
                for(auto entry:v["mobs"].toArray()) {
                    const auto mob=entry.toObject();
                    if(mob["type"]==4)approaches.insert(mob["path"].toInt());
                }
            }
            if(v["wave"]==7)break;
            game.tick();
        }
        QCOMPARE(announced,8);
        QCOMPARE(approaches.size(),announced);
    }

    void botOpeningsVaryByMatchAndRepeatForTheSameSeed() {
        QSet<QString> kinds;
        for (int seed=1; seed<=24; ++seed) {
            QJsonArray initial;
            for (int attempt=0; attempt<2; ++attempt) {
                ForestDefense game;
                game.start(seed,2,2,1);
                game.tick();
                const auto towers=game.view(0)["towers"].toArray();
                QVERIFY(!towers.isEmpty());
                const auto first=towers.first().toObject();
                QCOMPARE(first["owner"].toInt(),1);
                kinds.insert(first["kind"].toString());
                if (attempt) QCOMPARE(towers,initial);
                else initial=towers;
            }
        }
        QCOMPARE(kinds.size(),3);
    }

    void frostRangeHitsNearbyEnemiesAndEliteOfferHasAVisibleCost() {
        bool sawFrost=false, sawElite=false;
        for (int seed=0; seed<100 && !(sawFrost && sawElite); ++seed) {
            ForestDefense game;
            game.start(seed,1,1,1);
            const auto view=game.view(0);
            const auto cards=view["offers"].toArray().first().toArray();
            if (cards[1]!=2 && cards[2]!=2) continue;
            const int w=view["width"].toInt(), middle=w*w/2;
            QVERIFY(game.act(0,{{"op","build"},{"cell",middle+w},{"kind","frost"}}));
            QVERIFY(game.act(0,{{"op","build"},{"cell",middle-w},{"kind","bolt"}}));
            QVERIFY(game.act(0,{{"op","card"},{"wave",1},{"card",2}}));
            for(int wave=1;wave<=3 && !game.finished();++wave) {
                if(wave==3) {
                    const auto build=game.view(0);
                    const int card=build["offers"].toArray().first().toArray()[2].toInt();
                    QCOMPARE(build["risk"],card);
                    QVERIFY(game.act(0,{{"op","card"},{"wave",wave},{"card",card}}));
                }
                QVERIFY(game.act(0,{{"op","ready"}}));
                game.tick();
                if(wave==3) {
                    const auto fight=game.view(0);
                    QVERIFY(fight["charged"].toArray()[0].toInt(-1)>=0);
                    sawElite=true;
                }
                for(int t=0;t<400 && game.pending();++t) {
                    game.tick();
                    for(auto event:game.view(0)["events"].toArray())
                        if(event.toObject()["kind"]==8) sawFrost=true;
                }
            }
        }
        QVERIFY(sawFrost && sawElite);
    }


    void oneChoicePerTeamRotatesAmongHumansAndSkipsNobodyAtLaunch() {
        ForestDefense game;
        game.start(7, 5, 2, 3);
        game.tick(); // prepare the bot seats
        const auto initial = game.view(0);
        const auto offers = initial["offers"].toArray();
        QCOMPARE(offers.size(), 2);
        const auto first = offers.first().toArray();
        QCOMPARE(first.size(), 4);
        QCOMPARE(first[0].toInt(), 0);
        QVERIFY(first[1] != first[2]);
        const int chosen = first[2].toInt();
        QJsonObject pick{{"op","card"},{"wave",1},{"card",chosen}};
        QVERIFY(!game.act(2, pick));
        QVERIFY(!game.act(0, {{"op","card"},{"wave",1},{"card",24}}));
        QVERIFY(!game.act(0, {{"op","card"},{"wave",1},{"card",1.25}}));
        QVERIFY(!game.act(0, {{"op","card"},{"wave",2},{"card",chosen}}));
        QVERIFY(game.act(0, pick));
        QVERIFY(!game.act(0, pick));
        QCOMPARE(game.view(2)["offers"].toArray().first().toArray().last().toInt(), chosen);
        QVERIFY(game.view(1)["offers"].toArray().first().toArray().isEmpty());
        for (int i = 0; i < 3; ++i) QVERIFY(game.act(i, {{"op","ready"}}));
        QVERIFY(!game.act(0, {{"op","card"},{"wave",1},{"card",first[1]}}));
        game.tick();
        const auto fight = game.view(0);
        QVERIFY(ForestDefense::valid(fight,5));
        QVERIFY(fight["offers"].toArray().isEmpty());
        QVERIFY(!game.act(0, pick));
        const auto boosts = fight["boosts"].toArray();
        QCOMPARE(boosts.first().toArray()[chosen].toInt(),1);
        for (const auto& team : boosts) {
            int sum = 0;
            for (const auto& count : team.toArray()) sum += count.toInt();
            QCOMPARE(sum,1);
        }
        for (int i=0; i<500 && game.pending(); ++i) game.tick();
        const auto next = game.view(2)["offers"].toArray();
        QCOMPARE(next.size(), 2);
        QCOMPARE(next[0].toArray()[0].toInt(), 2);
        QCOMPARE(game.view(1)["offers"].toArray()[1].toArray()[0].toInt(), 1);
        QVERIFY(!game.act(2, pick));
    }
    void offersAreSeededStackableAndRejectForgedBonuses() {
        QSet<int> deck;
        for (int seed = 0; seed < 256; ++seed) {
            ForestDefense game;
            game.start(seed, 2, 2, 1);
            auto view = game.view(0);
            QVERIFY(ForestDefense::valid(view, 2));
            const auto offers = view["offers"].toArray();
            QCOMPARE(offers.size(), 2);
            const auto choices = offers[0].toArray();
            QVERIFY(offers[1].toArray().isEmpty());
            QVERIFY(choices[1] != choices[2]);
            for (int i : {1,2}) deck.insert(choices[i].toInt());
            view["offers"] = QJsonArray{QJsonArray{1,2,2,3}, offers.last()};
            QVERIFY(!ForestDefense::valid(view, 2));
            view = game.view(0);
            auto rows = view["boosts"].toArray();
            auto row = rows.first().toArray();
            row[0] = 100;
            rows[0] = row;
            view["boosts"] = rows;
            QVERIFY(!ForestDefense::valid(view, 2));
        }
        QCOMPARE(deck.size(), 24);
    }
    void repeatedRangeCardsStackOnlyOnMatchingTowersAndResetNextMatch() {
        for (int seed = 0; seed < 512; ++seed) {
            ForestDefense game;
            game.start(seed, 1, 1, 1);
            const auto view = game.view(0);
            const auto offer = view["offers"].toArray().first().toArray();
            constexpr int frostReach = 2;
            if (offer[1] != frostReach && offer[2] != frostReach) continue;
            const int w = view["width"].toInt(), center = w * w / 2;
            QVERIFY(game.act(0, {{"op","build"},{"cell",center+w},{"kind","frost"}}));
            QVERIFY(game.act(0, {{"op","build"},{"cell",center-w},{"kind","bolt"}}));
            const auto original = game.view(0)["towers"].toArray();
            QVERIFY(game.act(0, {{"op","card"},{"wave",1},{"card",frostReach}}));
            QVERIFY(game.act(0, {{"op","ready"}}));
            for (int i=0; i<300 && game.pending(); ++i) game.tick();
            const auto next = game.view(0)["offers"].toArray().first().toArray();
            if (next[1] != frostReach && next[2] != frostReach) continue;
            QVERIFY(game.act(0, {{"op","card"},{"wave",2},{"card",frostReach}}));
            QVERIFY(game.act(0, {{"op","ready"}}));
            game.tick();
            const auto active = game.view(0);
            QVERIFY(ForestDefense::valid(active, 1));
            const auto towers = active["towers"].toArray();
            QCOMPARE(towers.size(), 2);
            QCOMPARE(towers[0].toObject()["range"].toInt(), original[0].toObject()["range"].toInt()+10);
            QCOMPARE(towers[1].toObject()["range"], original[1].toObject()["range"]);
            QCOMPARE(active["boosts"].toArray().first().toArray()[frostReach].toInt(), 2);
            game.start(seed, 1, 1, 1);
            QCOMPARE(game.view(0), view);
            return;
        }
        QFAIL("No two successive range offers found");
    }
    void eachFrostBonusChangesCombatAndAutomaticPickFavoursBuiltType() {
        QSet<int> checked;
        bool automatic = false;
        for (int seed = 0; seed < 256 && (checked.size() < 6 || !automatic); ++seed) {
            ForestDefense game;
            game.start(seed, 1, 1, 1);
            const auto board = game.view(0);
            const auto offer = board["offers"].toArray().first().toArray();
            const int second = offer[2].toInt();
            const bool skip = !automatic && second < 6 && offer[1].toInt() >= 6;
            const int card = second < 6 ? second : offer[1].toInt();
            if (card >= 6 || (!skip && checked.contains(card))) continue;
            const auto roads = roadsOf(board);
            const int gate = board["paths"].toArray().first().toArray().first().toInt();
            const int width = board["width"].toInt();
            for (int cell=0; cell<roads.size(); ++cell) {
                if (roads[cell] || qAbs(cell%width-gate%width)+qAbs(cell/width-gate/width)>2) continue;
                QVERIFY(game.act(0, {{"op","build"},{"cell",cell},{"kind","frost"}}));
                break;
            }
            if (!skip) QVERIFY(game.act(0, {{"op","card"},{"wave",1},{"card",card}}));
            QVERIFY(game.act(0, {{"op","ready"}}));
            game.tick();
            game.tick();
            const auto fight = game.view(0);
            QVERIFY(ForestDefense::valid(fight,1));
            QCOMPARE(fight["boosts"].toArray().first().toArray()[card].toInt(), 1);
            const auto tower = fight["towers"].toArray().first().toObject();
            const auto mob = fight["mobs"].toArray().first().toObject();
            QCOMPARE(tower["range"].toInt(), card==2 ? 39 : 34);
            QCOMPARE(tower["maxHp"].toInt(), card==5 ? 18 : 16);
            QVERIFY(qAbs(mob["hp"].toInt() - (card==0 ? 4 : 5)) <= 1);
            QCOMPARE(mob["fx"].toInt(), card==3 ? 2 : card==4 ? 1 : 0);
            QCOMPARE(mob["part"].toInt(), card==3 ? 0 : 2);
            if (card==1 || card==4) {
                for (int i=0; i<8; ++i) game.tick();
                QCOMPARE(game.view(0)["events"].toArray().size(), card==1 ? 1 : 0);
                if (card==4) {
                    game.tick();
                    // The next shot can switch to the new, closer enemy.
                    int damage = 0;
                    for (const auto& entry : game.view(0)["mobs"].toArray()) {
                        const auto enemy = entry.toObject();
                        damage += enemy["maxHp"].toInt() - enemy["hp"].toInt();
                    }
                    QVERIFY(damage >= 5 && damage <= 9); // two variable frost hits and the first poison tick
                }
            }
            checked.insert(card);
            automatic |= skip;
        }
        QCOMPARE(checked.size(), 6);
        QVERIFY(automatic);
    }
    void startsWithConnectedPathsAndValidState() {
        for (int teams = 1; teams <= 4; ++teams) {
            ForestDefense game;
            game.start(42, 8, teams, 8);
            const auto state = game.view(0);
            QVERIFY(ForestDefense::valid(state, 8));
            QVERIFY(!state.contains("version"));
            const int width = state.value("width").toInt();
            QCOMPARE(width, 37);
            QCOMPARE(state.value("height").toInt(), width);
            QVERIFY(!state.contains("roads"));
            QCOMPARE(state.value("paths").toArray().size(), teams * 2);
            for (const auto& value : state.value("paths").toArray()) {
                const auto cells = value.toArray();
                QVERIFY(cells.size() >= 2);
                for (qsizetype i = 1; i < cells.size(); ++i) {
                    const int a = cells[i - 1].toInt(), b = cells[i].toInt();
                    QCOMPARE(qAbs(a % width - b % width) + qAbs(a / width - b / width), 1);
                }
            }
        }
    }
    void squareMapsHaveCongruentArmsThroughTheCenter() {
        int previousWidth = 0;
        for (int seats = 1; seats <= 12; ++seats) {
            for (int teams = 1; teams <= qMin(4, seats); ++teams) {
                ForestDefense game;
                game.start(123, seats, teams, seats);
                const auto state = game.view(0);
                const int width = state["width"].toInt(), height = state["height"].toInt();
                QCOMPARE(width, height);
                QVERIFY(width % 2 == 1);
                if (teams == 1) {
                    QVERIFY(width > previousWidth);
                    previousWidth = width;
                }
                const int center = (height / 2) * width + width / 2;
                const auto paths = state["paths"].toArray();
                QCOMPARE(paths.size(), teams * 2);
                int length = -1;
                for (int team = 0; team < teams; ++team) {
                    for (int branch = 0; branch < 2; ++branch) {
                        const auto route = paths[team * 2 + branch].toArray();
                        if (length < 0) length = int(route.size());
                        QCOMPARE(route.size(), length);
                        QCOMPARE(route.last().toInt(), center);
                        if (!team) continue;
                        const auto original = paths[branch].toArray();
                        const int turns = teams == 2 ? 2 : team;
                        for (int i = 0; i < route.size(); ++i) {
                            int x = original[i].toInt() % width, y = original[i].toInt() / width;
                            for (int turn = 0; turn < turns; ++turn) {
                                const int nextX = width - 1 - y;
                                y = x; x = nextX;
                            }
                            QCOMPARE(route[i].toInt(), y * width + x);
                        }
                    }
                }
                QVERIFY(ForestDefense::valid(state, seats));
            }
        }
    }
    void differentSeedsVaryEvenSmallMaps() {
        for (const int seats : {1, 2, 4, 8}) {
            QSet<QByteArray> shapes;
            for (quint32 seed = 0; seed < 128; ++seed) {
                ForestDefense game;
                game.start(seed, seats, qMin(seats, 4), seats);
                const auto state = game.view(0);
                QVERIFY(ForestDefense::valid(state, seats));
                shapes.insert(QJsonDocument(state["paths"].toArray()).toJson(QJsonDocument::Compact));
            }
            qInfo() << "Distinct forest geometries for" << seats << "seats:" << shapes.size() << "/ 128";
            QVERIFY2(shapes.size() >= 80, "Seeds should vary path geometry, including on small maps");
        }
    }
    void mapsIncludeSingleLoopsFigureEightsAndOpenRoutes() {
        for (const int seats : {1, 3, 8}) {
            QSet<int> shapes;
            for (int seed = 0; seed < 96; ++seed) {
                ForestDefense game;
                game.start(seed, seats, std::min(seats, 4), seats);
                const auto state = game.view(0);
                QVERIFY(ForestDefense::valid(state, seats));
                const auto cells = state["paths"].toArray().first().toArray();
                QSet<int> visited;
                int crossings = 0;
                for (int i = 0; i < cells.size(); ++i) {
                    const int cell = cells[i].toInt();
                    if (visited.contains(cell)) ++crossings;
                    visited.insert(cell);
                    if (i > 1) QVERIFY(cells[i] != cells[i-2]);
                }
                shapes.insert(crossings);
            }
            QVERIFY(shapes.contains(0));
            QVERIFY(shapes.contains(1));
            QVERIFY(shapes.contains(2));
        }
    }
    void largerForestsOfferMultipleBendsAndTowerPockets() {
        for (const int teams : {2, 4}) {
            int winding = 0;
            for (quint32 seed = 0; seed < 64; ++seed) {
                ForestDefense game;
                game.start(seed, 8, teams, 8);
                const auto state = game.view(0);
                QVERIFY(ForestDefense::valid(state, 8));
                const auto routes = state["paths"].toArray();
                for (int branch = 0; branch < 2; ++branch) {
                    const auto cells = routes[branch].toArray();
                    int bends = 0, last = 0;
                    for (int i = 1; i < cells.size(); ++i) {
                        const int delta = cells[i].toInt() - cells[i - 1].toInt();
                        if (last && std::abs(delta) != std::abs(last)) ++bends;
                        last = delta;
                    }
                    // Count every corner, including horizontal turns in a loop.
                    if (bends >= 6) ++winding;
                }
            }
            qInfo() << "Multi-bend approaches for" << teams << "teams:" << winding << "/ 128";
            QVERIFY(winding >= 96);
        }
    }
    void approachesUseTheOuterGroundBeforeReachingTheStar() {
        for (const int seats : {1, 2, 4, 8}) {
            for (const int teams : {1, qMin(seats, 4)}) {
                int wideApproaches = 0;
                for (quint32 seed = 0; seed < 32; ++seed) {
                    ForestDefense game;
                    game.start(seed, seats, teams, seats);
                    const auto state = game.view(0);
                    QVERIFY(ForestDefense::valid(state, seats));
                    const int width = state["width"].toInt(), center = width / 2;
                    const auto paths = state["paths"].toArray();
                    for (int branch = 0; branch < 2; ++branch) {
                        int lateral = 0;
                        for (const auto& cell : paths[branch].toArray()) {
                            const int n = cell.toInt();
                            const int inward = teams == 1 && branch == 1 ? width - 1 - n % width : n % width;
                            if (inward <= center / 2)
                                lateral = qMax(lateral, qAbs(n / width - center));
                        }
                        if (lateral >= center / 2) ++wideApproaches;
                    }
                }
                qInfo() << "Outer approaches for" << seats << "seats," << teams << "teams:" << wideApproaches << "/ 64";
                QVERIFY2(wideApproaches >= 56, "Most approaches should use the outer ground near the gate");
            }
        }
    }
    void wideOuterBendsLeaveSpaceForTowersBetweenBothLegs() {
        for (quint32 seed = 0; seed < 64; ++seed) {
            ForestDefense game;
            game.start(seed, 8, 4, 8);
            const auto state = game.view(0);
            const int width = state["width"].toInt(), center = width/2;
            const auto roads = roadsOf(state);
            const auto path = state["paths"].toArray().first().toArray();
            int pockets = 0;
            for (int y = center+3; y < center+center/2; ++y) {
                int from = width, to = 0;
                for (const auto& cell : path) {
                    const int x = cell.toInt()%width;
                    if (cell.toInt()/width != y || x > center/2) continue;
                    from = qMin(from,x);
                    to = qMax(to,x);
                }
                for (int x = from+1; x < to; ++x)
                    if (!roads[y*width+x]) ++pockets;
            }
            QVERIFY2(pockets >= 3, "An outer loop should enclose usable tower positions");
        }
    }
    void oppositeApproachesUseTheCornersOfTheLargerForests() {
        for (const int teams : {1, 2}) {
            int wide = 0;
            for (quint32 seed = 0; seed < 128; ++seed) {
                ForestDefense game;
                game.start(seed, 8, teams, 8);
                const auto state = game.view(0);
                const int width = state["width"].toInt(), center = width / 2;
                const auto route = state["paths"].toArray().first().toArray();
                const auto outer = std::any_of(route.begin(), route.end(), [&](const auto& cell) {
                    return cell.toInt() % width < center / 2 &&
                           qAbs(cell.toInt() / width - center) * 4 >= center * 3;
                });
                if (outer) ++wide;
            }
            qInfo() << "Approaches in the far lateral sectors:" << wide << "/ 128 for" << teams << "teams";
            QVERIFY(wide >= 80);
        }
    }
    void oppositeApproachesUseDistinctInlandBends() {
        for (const int seats : {2, 4, 8}) {
            for (const int teams : {1, 2}) {
                int winding = 0;
                for (quint32 seed = 0; seed < 64; ++seed) {
                    ForestDefense game;
                    game.start(seed, seats, teams, seats);
                    const auto state = game.view(0);
                    const int width = state["width"].toInt(), center = width / 2;
                    const auto routes = state["paths"].toArray();
                    const auto a = routes[0].toArray(), b = routes[1].toArray();
                    QCOMPARE(a.size(), b.size());
                    int midSector[2]{};
                    bool mirrors = true;
                    for (int i = 0; i < a.size(); ++i) {
                        const int ax = a[i].toInt() % width, ay = a[i].toInt() / width;
                        const int bx = teams == 1 ? width - 1 - b[i].toInt() % width : b[i].toInt() % width;
                        const int by = teams == 1 ? b[i].toInt() / width : width - 1 - b[i].toInt() / width;
                        if (ax >= center / 2 && ax <= center - 3 && qAbs(ay - center) >= center / 2) ++midSector[0];
                        if (bx >= center / 2 && bx <= center - 3 && qAbs(by - center) >= center / 2) ++midSector[1];
                        if (ax != bx || ay != by) mirrors = false;
                    }
                    if (!mirrors && midSector[0] >= 3 && midSector[1] >= 3) ++winding;
                }
                qInfo() << "Distinct inland bends on both approaches:" << winding << "/ 64 for" << seats << "seats and" << teams << "teams";
                QVERIFY(winding >= 56);
            }
        }
    }
    void largeApproachesHaveTowerPositionsBetweenThreeRoadLegs() {
        int opportunities = 0;
        for (quint32 seed = 0; seed < 128; ++seed) {
            ForestDefense game;
            game.start(seed, 8, 4, 8);
            const auto state = game.view(0);
            const int width = state["width"].toInt(), center = width / 2;
            const auto roads = roadsOf(state);
            QSet<int> route;
            for (const auto& cell : state["paths"].toArray().first().toArray()) route.insert(cell.toInt());
            int pockets = 0;
            for (int x = center / 2; x < center - 2; ++x) {
                for (int y = center + 2; y < center + center / 2; ++y) {
                    const int cell = y * width + x;
                    if (roads[cell]) continue;
                    const auto reaches = [&](int direction) {
                        for (int step = 1; step <= 3; ++step)
                            if (route.contains(cell + direction * step)) return true;
                        return false;
                    };
                    if (reaches(-1) && reaches(1) && reaches(width)) ++pockets;
                }
            }
            if (pockets >= 4) ++opportunities;
        }
        qInfo() << "Approaches with at least four inner tower pockets:" << opportunities << "/ 128";
        QVERIFY(opportunities >= 112);
    }
    void outerRoutesRemainValidAndBuildableAtEveryTeamCount() {
        int shortest = 1000, longest = 0;
        for (int seats = 1; seats <= 12; ++seats) {
            for (int teams = 1; teams <= qMin(4, seats); ++teams) {
                for (quint32 seed = 0; seed < 32; ++seed) {
                    ForestDefense game;
                    game.start(seed * 2654435761u, seats, teams, seats);
                    const auto state = game.view(0);
                    QVERIFY2(ForestDefense::valid(state, seats), "Every generated route must pass the public snapshot validator");
                    const auto paths = state["paths"].toArray();
                    const int length = paths.first().toArray().size();
                    shortest = qMin(shortest, length);
                    longest = qMax(longest, length);
                    for (const auto& path : paths) QCOMPARE(path.toArray().size(), length);
                    const int width = state["width"].toInt();
                    const int center = width/2;
                    for(const auto& route : paths) {
                        for(const auto& value : route.toArray()) {
                            const int dx=qAbs(value.toInt()%width-center), dy=qAbs(value.toInt()/width-center);
                            QVERIFY2(!dx || !dy || qMax(dx,dy)>2, "Keep the inner tower pockets clear of bends");
                        }
                    }
                    const auto roads = roadsOf(state);
                    for (int team = 0; team < teams; ++team) {
                        const int gate = paths[team * 2].toArray().first().toInt();
                        int pockets = 0;
                        for (int cell = 0; cell < roads.size(); ++cell) {
                            const int distance = qAbs(cell % width - gate % width) + qAbs(cell / width - gate / width);
                            if (!roads[cell] && distance > 0 && distance <= 2) ++pockets;
                        }
                        QVERIFY2(pockets > 0, "Builders need a free square near each entrance");
                    }
                }
            }
        }
        qInfo() << "Valid approach lengths including endpoints:" << shortest << "to" << longest;
    }
    void rotatedArmsOnlyMeetAtTheCenterAcrossSeeds() {
        for (int seats = 1; seats <= 12; ++seats) {
            for (int teams = 1; teams <= qMin(4, seats); ++teams) {
                for (quint32 seed : {0u, 1u, 2u, 17u, 42u, 99u, 12345u, 0xffffffffu}) {
                    ForestDefense game, repeat;
                    game.start(seed, seats, teams, seats);
                    repeat.start(seed, seats, teams, seats);
                    const auto state = game.view(0);
                    QCOMPARE(state["paths"], repeat.view(0)["paths"]);
                    QVERIFY(ForestDefense::valid(state, seats));
                    const int width = state["width"].toInt(), center = width * (width / 2) + width / 2;
                    const auto paths = state["paths"].toArray();
                    QSet<int> otherArms;
                    for (int team = 0; team < teams; ++team) {
                        QSet<int> arm;
                        int length = -1;
                        for (int branch = 0; branch < 2; ++branch) {
                            const auto cells = paths[team * 2 + branch].toArray();
                            if (length < 0) length = int(cells.size());
                            QCOMPARE(cells.size(), length);
                            for (int i = 0; i < cells.size() - 1; ++i) {
                                const int cell = cells[i].toInt();
                                QVERIFY2(!otherArms.contains(cell), "Different teams' approaches must not intersect before the center");
                                arm.insert(cell);
                            }
                            QCOMPARE(cells.last().toInt(), center);
                        }
                        otherArms.unite(arm);
                    }
                }
            }
        }
    }
    void everyFreeNonRoadCellAcceptsABuild() {
        ForestDefense base;
        base.start(777, 8, 1, 8);
        const auto roads = roadsOf(base.view(0));
        for (int cell = 0; cell < roads.size(); ++cell) {
            ForestDefense game = base;
            const bool accepted = game.act(0, {{"op", "build"}, {"cell", cell}, {"kind", "frost"}});
            QCOMPARE(accepted, !roads[cell]);
        }
    }
    void rejectsInvalidCommandsAndProtectsOwnership() {
        ForestDefense game;
        game.start(7, 2, 2, 2);
        const auto initial = game.view(0);
        QVERIFY(!game.act(-1, {{"op", "ready"}}));
        QVERIFY(!game.act(2, {{"op", "ready"}}));
        QVERIFY(!game.act(0, {{"op", "build"}, {"cell", -1}, {"kind", "fire"}}));
        QVERIFY(!game.act(0, {{"op", "build"}, {"cell", 1.5}, {"kind", "fire"}}));
        QVERIFY(!game.act(0, {{"op", "build"}, {"cell", 1}, {"kind", "unknown"}}));
        QCOMPARE(game.view(0), initial);
        const auto roads = roadsOf(initial);
        int cell = -1;
        for (int i = 0; i < roads.size(); ++i)
            if (!roads[i]) {
                cell = i;
                break;
            }
        QVERIFY(cell >= 0);
        QVERIFY(game.act(0, {{"op", "build"}, {"cell", cell}, {"kind", "fire"}}));
        const auto tower = game.view(0).value("towers").toArray()[0].toObject();
        const int id = tower.value("id").toInt();
        QVERIFY(!game.act(1, {{"op", "upgrade"}, {"id", id}}));
        QVERIFY(!game.act(1, {{"op", "sell"}, {"id", id}}));
        QVERIFY(game.act(0, {{"op", "upgrade"}, {"id", id}}));
        const int left=game.view(0)["gold"].toArray()[0].toInt();
        const int invested=initial["gold"].toArray()[0].toInt()-left;
        QVERIFY(game.act(0, {{"op", "sell"}, {"id", id}}));
        QCOMPARE(game.view(0)["gold"].toArray()[0].toInt(),left+invested*3/4);
        QVERIFY(!game.act(0, {{"op", "sell"}, {"id", id}}));
    }
    void crystalImpactsDistinguishRegularEnemiesAndBosses_data() {
        QTest::addColumn<int>("seed");
        QTest::addColumn<int>("defenders");
        QTest::addColumn<int>("bossLoss");
        QTest::newRow("full damage") << 19 << 8 << 3;
        QTest::newRow("two lives left") << 4 << 2 << 2;
        QTest::newRow("last life") << 7 << 2 << 1;
    }
    void crystalImpactsDistinguishRegularEnemiesAndBosses() {
        QFETCH(int,seed);
        QFETCH(int,defenders);
        QFETCH(int,bossLoss);
        ForestDefense game;
        game.start(seed, 4, 1, 4);
        const auto initial = game.view(0);
        const int crystal = int(roadsOf(initial).size() / 2);
        const int width = initial["width"].toInt();
        const auto roads = roadsOf(initial);
        // Vary the first two waves of defence, then let a complete boss wave arrive.
        int placed = 0;
        for (int radius = 1; radius <= 3 && placed < defenders; ++radius) {
            for (int cell = 0; cell < roads.size() && placed < defenders; ++cell) {
                if (roads[cell] || qAbs(cell % width - width / 2) + qAbs(cell / width - width / 2) != radius)
                    continue;
                if (game.act(placed / 2, {{"op","build"},{"cell",cell},{"kind",placed % 2 ? "bolt" : "frost"}})) ++placed;
            }
        }
        QCOMPARE(placed, defenders);
        int life = 12;
        for (int wave = 1; wave <= 3; ++wave) {
            const auto view = game.view(0);
            QCOMPARE(view["lives"].toArray().first().toInt(), life);
            if (wave == 3) {
                for (const auto& value : view["towers"].toArray()) {
                    const auto tower = value.toObject();
                    QVERIFY(game.act(tower["owner"].toInt(), {{"op","sell"},{"id",tower["id"]}}));
                }
            }
            for (int seat = 0; seat < 4; ++seat) QVERIFY(game.act(seat, {{"op","ready"}}));
            game.tick();
            int lastHit = 0;
            for (int tick = 0; tick < 500 && !game.finished(); ++tick) {
                game.tick();
                const auto snapshot = game.view(0);
                for (const auto& entry : snapshot["events"].toArray()) {
                    const auto hit = entry.toObject();
                    if (hit["kind"] != 3) continue;
                    QCOMPARE(hit["to"].toInt(), crystal);
                    const int damage = hit["damage"].toInt(1);
                    QVERIFY(damage > 0 && damage <= life);
                    lastHit = damage;
                    life -= damage;
                    QVERIFY(ForestDefense::valid(snapshot, 4));
                    auto invalid = snapshot;
                    auto forged = hit;
                    forged["damage"] = 99;
                    invalid["events"] = QJsonArray{forged};
                    QVERIFY(!ForestDefense::valid(invalid, 4));
                    forged = hit;
                    forged["team"] = 1; // No second team in co-op.
                    invalid["events"] = QJsonArray{forged};
                    QVERIFY(!ForestDefense::valid(invalid, 4));
                }
                // Different movement speeds can put several impacts in one tick.
                QCOMPARE(snapshot["lives"].toArray().first().toInt(), life);
                if (snapshot["phase"] == "build") break;
            }
            if (wave == 3) {
                QCOMPARE(lastHit,bossLoss);
                QCOMPARE(life,bossLoss==3 ? 1 : 0);
            }
        }
    }
    void bossChargeRemainsVisibleAndIceDelaysThePulse_data() {
        QTest::addColumn<bool>("automated");
        QTest::newRow("manual") << false;
        QTest::newRow("bot-reacts-to-telegraph") << true;
    }
    void bossChargeRemainsVisibleAndIceDelaysThePulse() {
        QFETCH(bool, automated);
        ForestDefense game;
        game.start(19, 4, 1, 4);
        const auto initial = game.view(0);
        const auto roads = roadsOf(initial);
        const int width = initial["width"].toInt();
        int placed = 0;
        for (int radius = 1; radius <= 3 && placed < 8; ++radius) {
            for (int cell = 0; cell < roads.size() && placed < 8; ++cell) {
                if (roads[cell] || qAbs(cell % width - width / 2) + qAbs(cell / width - width / 2) != radius) continue;
                if (game.act(placed / 2, {{"op","build"},{"cell",cell},{"kind",placed % 2 ? "bolt" : "frost"}})) ++placed;
            }
        }
        QCOMPARE(placed, 8);
        for (int wave = 1; wave <= 2; ++wave) {
            for (int seat = 0; seat < 4; ++seat) QVERIFY(game.act(seat, {{"op","ready"}}));
            game.tick();
            for (int tick = 0; tick < 500 && game.view(0)["phase"] == "fight"; ++tick) game.tick();
            QCOMPARE(game.view(0)["phase"], QJsonValue("build"));
        }
        for (const auto& value : game.view(0)["towers"].toArray()) {
            const auto tower = value.toObject();
            QVERIFY(game.act(tower["owner"].toInt(), {{"op","sell"},{"id",tower["id"]}}));
        }
        for (int seat = 0; seat < 4; ++seat) QVERIFY(game.act(seat, {{"op","ready"}}));
        game.tick();
        int announced = -1, pulse = -1, warnings = 0;
        for (int tick = 0; tick < 180 && !game.finished(); ++tick) {
            game.tick();
            const auto state = game.view(0);
            QVERIFY(ForestDefense::valid(state, 4));
            if (automated && announced>=0 && tick==announced+1)
                QCOMPARE(state["skill"].toArray()[0].toInt(),110);
            for (const auto& event : state["events"].toArray()) {
                if (event.toObject()["kind"] == 12 && announced < 0) {
                    const auto mobs = state["mobs"].toArray();
                    const auto boss = std::find_if(mobs.begin(), mobs.end(), [](const auto& value) {
                        return value.toObject()["type"] == 4;
                    });
                    QVERIFY(boss != mobs.end());
                    QCOMPARE(boss->toObject()["warn"].toInt(), 1);
                    auto invalid = state;
                    auto enemies = mobs;
                    auto forged = boss->toObject();
                    forged["warn"] = 11;
                    enemies[boss - mobs.begin()] = forged;
                    invalid["mobs"] = enemies;
                    QVERIFY(!ForestDefense::valid(invalid,4));
                    if (automated) game.control(0,true);
                    else QVERIFY(game.act(0, {{"op","ice"}}));
                    announced = tick;
                }
                if (event.toObject()["kind"] == 13 && announced >= 0) pulse = tick;
            }
            for (const auto& mob : state["mobs"].toArray())
                if (mob.toObject()["type"] == 4 && mob.toObject().contains("warn")) ++warnings;
            if (pulse >= 0) break;
        }
        QVERIFY(announced >= 0 && pulse >= 0);
        QVERIFY(pulse - announced >= 18);
        QVERIFY(warnings >= 18);
    }

    void evolvedFrostTowerCastsAreaSlowWithoutRangeCard() {
        ForestDefense game;
        game.start(19, 4, 1, 4);
        const auto initial = game.view(0);
        const auto roads = roadsOf(initial);
        const int width = initial["width"].toInt();
        int placed = 0;
        for (int radius=1; radius<=3 && placed<7; ++radius) {
            for (int cell=0; cell<roads.size() && placed<7; ++cell) {
                if (roads[cell] || qAbs(cell%width-width/2)+qAbs(cell/width-width/2)!=radius) continue;
                if (game.act((placed+1)/2, {{"op","build"},{"cell",cell},{"kind",placed ? placed%2 ? "fire" : "wind" : "frost"}})) ++placed;
            }
        }
        QCOMPARE(placed,7);
        const auto frost = game.view(0)["towers"].toArray().first().toObject();
        const int id = frost["id"].toInt();
        bool evolved = false;
        for (int tick=0; tick<3000 && !game.finished(); ++tick) {
            const auto view = game.view(0);
            for (const auto& value : view["towers"].toArray()) {
                const auto tower = value.toObject();
                if (tower["id"] != id) continue;
                const int level = tower["level"].toInt();
                if (level==4) evolved=true;
                else if (view["gold"].toArray()[0].toInt()>=view["upgrades"].toArray()[level-1].toInt()) {
                    QVERIFY(game.act(0, {{"op","upgrade"},{"id",id}}));
                    if (level==3) evolved=true;
                }
            }
            if (view["phase"]=="build") {
                const auto offer = view["offers"].toArray().first().toArray();
                if (offer[0].toInt()>=0 && offer[3].toInt()<0) {
                    const int card = offer[1]==2 ? offer[2].toInt() : offer[1].toInt();
                    QVERIFY(game.act(offer[0].toInt(), {{"op","card"},{"wave",view["wave"].toInt()+1},{"card",card}}));
                }
                for (int seat=0;seat<4;++seat) QVERIFY(game.act(seat, {{"op","ready"}}));
            }
            game.tick();
            const auto state=game.view(0);
            QCOMPARE(state["boosts"].toArray().first().toArray()[2].toInt(),0);
            for (const auto& event : state["events"].toArray()) {
                if (event.toObject()["kind"]!=8) continue;
                QVERIFY(evolved);
                return;
            }
        }
        QVERIFY(evolved);
        QFAIL("An evolved frost tower must cast its area slow without a range card");
    }

    void cooperativeWavesApproachFromBothSidesOfTheStar() {
        ForestDefense game;
        game.start(19, 1, 1, 1);
        const auto initial = game.view(0);
        const auto paths = initial["paths"].toArray();
        const int width = initial["width"].toInt();
        QCOMPARE(paths[0].toArray().first().toInt() % width, 0);
        QCOMPARE(paths[1].toArray().first().toInt() % width, width - 1);
        QVERIFY(game.act(0, {{"op","ready"}}));
        game.tick();
        QSet<int> entrances;
        for (int tick = 0; tick < 20; ++tick) {
            game.tick();
            for (const auto& value : game.view(0)["mobs"].toArray())
                entrances.insert(value.toObject()["path"].toInt());
        }
        QCOMPARE(entrances.size(), 2);
    }
    void soloTowersDefendTheirOwnCrystal() {
        ForestDefense game;
        game.start(19, 1, 1, 1);
        const auto initial = game.view(0);
        const auto roads = roadsOf(initial);
        const auto path = initial.value("paths").toArray()[0].toArray();
        const int gate = path[2].toInt();
        const int width = initial["width"].toInt();
        int placed = 0;
        for (int radius = 1; radius <= 3 && placed < 2; ++radius) {
            for (int cell = 0; cell < roads.size() && placed < 2; ++cell) {
                if (roads[cell] || qAbs(cell % width - gate % width) + qAbs(cell / width - gate / width) != radius)
                    continue;
                if (game.act(0, {{"op", "build"}, {"cell", cell}, {"kind", placed ? "frost" : "fire"}})) ++placed;
            }
        }
        QCOMPARE(placed, 2);
        for (int i = 0; i < 300 && !game.finished() && !game.score(0); ++i) {
            if (game.view(0).value("phase") == "build") {
                const bool ready = game.act(0, {{"op", "ready"}});
                QVERIFY(ready);
            }
            game.tick();
        }
        QVERIFY(game.score(0) >= 3);
        QVERIFY(game.view(0).value("gold").toArray()[0].toInt() >= 4);
    }
    QPair<int, int> opposingBuildSites(const QJsonObject& view) {
        const auto roads=roadsOf(view);
        const int width=view["width"].toInt();
        const auto paths=view["paths"].toArray();
        const int a=paths[0].toArray()[0].toInt(), b=paths[2].toArray()[0].toInt();
        const auto distance=[width](int p,int q) {
            const int dx=p%width-q%width, dy=p/width-q/width;
            return dx*dx+dy*dy;
        };
        QPair<int,int> best{-1,-1};
        int cost=INT_MAX;
        for(int p=0;p<roads.size();++p) {
            if(roads[p] || distance(p,a)>distance(p,b)) continue;
            for(int q : {p+1,p+width}) {
                if(q>=roads.size() || (q==p+1 && q%width==0) || roads[q] || distance(q,b)>distance(q,a)) continue;
                const int d=distance(p,q)+distance(p,width*width/2)+distance(q,width*width/2);
                if(d<cost) {cost=d;best={p,q};}
            }
        }
        return best;
    }
    void hostileTowersAwardBounty() {
        ForestDefense game;
        game.start(8, 2, 2, 2);
        const auto [first,second]=opposingBuildSites(game.view(0));
        QVERIFY(first >= 0);
        QVERIFY(game.act(0, {{"op", "build"}, {"cell", first}, {"kind", "fire"}}));
        QVERIFY(game.act(1, {{"op", "build"}, {"cell", second}, {"kind", "fire"}}));
        QVERIFY(game.act(0, {{"op", "ready"}}));
        QVERIFY(game.act(1, {{"op", "ready"}}));
        for (int i = 0; i < 50 && !game.score(0) && !game.score(1); ++i) game.tick();
        QVERIFY(game.score(0) >= 7 || game.score(1) >= 7);
        QCOMPARE(game.view(0).value("towers").toArray().size(), 1);
    }
    void alliesReceiveTheDestroyedTowerValue() {
        ForestDefense game;
        game.start(8, 4, 2, 4);
        const auto [first,second]=opposingBuildSites(game.view(0));
        QVERIFY(first>=0);
        QVERIFY(game.act(0, {{"op", "build"}, {"cell", first}, {"kind", "fire"}}));
        QVERIFY(game.act(1, {{"op", "build"}, {"cell", second}, {"kind", "fire"}}));
        for (int i = 0; i < 4; ++i) QVERIFY(game.act(i, {{"op", "ready"}}));
        for (int i = 0; i < 50 && !game.score(0) && !game.score(1); ++i) game.tick();
        const int team = game.score(0) > 0 ? 0 : 1;
        const auto gold = game.view(0)["gold"].toArray();
        QCOMPARE(gold.at(team + 2).toInt(), 28 + 8 + 14);
        QCOMPARE(gold.at(team).toInt(), 28 + 8);
        QCOMPARE(gold.at(3 - team).toInt(), 28 + 8);
    }
    void survivorsVisitEachTeamOnceClockwiseWithoutTeleporting() {
        ForestDefense game;
        game.start(42, 4, 4, 4);
        for (int seat = 0; seat < 4; ++seat) QVERIFY(game.act(seat, {{"op","ready"}}));
        game.tick();
        const auto initial = game.view(0);
        const int width = initial["width"].toInt(), center = width * width / 2;
        const int count = initial["total"].toInt();
        QVERIFY(count >= 4 && count < 12);
        QHash<int, int> previous;
        QHash<int, QList<int>> visits;
        int hits[4]{};
        for (int tick = 0; tick < 800; ++tick) {
            game.tick();
            const auto view = game.view(0);
            QVERIFY(ForestDefense::valid(view, 4));
            for (const auto& value : view["events"].toArray()) {
                const auto hit = value.toObject();
                if (hit["kind"] != 3) continue;
                QCOMPARE(hit["to"].toInt(), center);
                const int team = hit["team"].toInt(-1);
                QVERIFY(team >= 0 && team < 4);
                ++hits[team];
            }
            for (int team = 0; team < 4; ++team)
                QCOMPARE(view["lives"].toArray()[team].toInt(), 12 - hits[team]);
            for (const auto& value : view["mobs"].toArray()) {
                const auto mob = value.toObject();
                const int id = mob["id"].toInt(), team = mob["path"].toInt() / 2;
                const int cell = mob["cell"].toInt();
                auto& order = visits[id];
                if (order.empty()) {
                    QCOMPARE(cell, initial["paths"].toArray()[mob["path"].toInt()].toArray().first().toInt());
                    QVERIFY(cell % width == 0 || cell % width == width - 1 || cell / width == 0 || cell / width == width - 1);
                } else {
                    const int last = previous[id];
                    QVERIFY(qAbs(last % width - cell % width) + qAbs(last / width - cell / width) <= 1);
                    if (order.last() != team) {
                        QCOMPARE(team, (order.last() + 1) % 4);
                        QCOMPARE(cell, center);
                    }
                }
                if (order.empty() || order.last() != team) order.append(team);
                previous[id] = cell;
            }
            if (view["phase"] == "build") break;
        }
        QCOMPARE(game.view(0)["phase"].toString(), "build");
        QCOMPARE(visits.size(), count);
        for (const auto& order : visits) QCOMPARE(order.size(), 4);
        for (int hitsTaken : hits) QCOMPARE(hitsTaken, count);
    }
    void fallenTeamsLeaveNoTowersAndAreSkippedByTheCircuit() {
        ForestDefense game;
        game.start(19, 4, 4, 4);
        // Script the defences so that this routing check is independent of bot tactics.
        QVERIFY(game.act(0, {{"op","build"},{"cell",0},{"kind","fire"}}));
        const auto initial=game.view(0);
        const int width=initial["width"].toInt();
        for(int s=1;s<4;++s) {
            const auto path=initial["paths"].toArray()[2*s].toArray();
            const int nearGate=path[4].toInt();
            bool built=false;
            for(int offset:{1,-1,width,-width}) {
                if(game.act(s,{{"op","build"},{"cell",nearGate+offset},{"kind",s==1?"bolt":"fire"}})) {
                    built=true;
                    break;
                }
            }
            QVERIFY(built);
        }
        QHash<int,int> previous;
        bool skipped = false;
        for (int tick = 0; tick < 6000 && !game.finished(); ++tick) {
            if (!game.pending()) {
                const auto active=game.view(0)["lives"].toArray();
                for(int s=0;s<4;++s)
                    if(active[s].toInt()>0) QVERIFY(game.act(s, {{"op","ready"}}));
            }
            game.tick();
            const auto view = game.view(0);
            const auto lives = view["lives"].toArray();
            if (lives[0] == 0) {
                for (const auto& value : view["towers"].toArray()) QVERIFY(value.toObject()["owner"] != 0);
                QVERIFY(!game.act(0, {{"op","ready"}}));
            }
            for (const auto& entry : view["mobs"].toArray()) {
                const auto mob = entry.toObject();
                const int id = mob["id"].toInt(), team = mob["path"].toInt() / 2;
                if (previous.contains(id) && previous[id] != team) {
                    const int next = (previous[id] + 1) % 4;
                    if (next != team) {
                        QCOMPARE(lives[next].toInt(), 0);
                        skipped = true;
                    }
                }
                previous[id] = team;
            }
        }
        QVERIFY(skipped);
        QVERIFY(game.finished());
        QVERIFY(game.winner() > 0);
    }
    void elementalTowersHitNearbyEnemies() {
        for (const QString kind : {QString("fire"), QString("bolt")}) {
            ForestDefense game;
            game.start(17, 1, 1, 1);
            const auto initial = game.view(0);
            const auto roads = roadsOf(initial);
            const int width = initial["width"].toInt();
            const int gate = initial["paths"].toArray()[0].toArray().first().toInt();
            int site = -1;
            for (int cell = 0; cell < roads.size(); ++cell) {
                if (!roads[cell] && qAbs(cell % width - gate % width) + qAbs(cell / width - gate / width) <= 2) {
                    site = cell;
                    break;
                }
            }
            QVERIFY(site >= 0);
            QVERIFY(game.act(0, {{"op", "build"}, {"cell", site}, {"kind", kind}}));
            QVERIFY(game.act(0, {{"op", "ready"}}));
            bool cast = false, secondary = false;
            for (int tick = 0; tick < 250 && !secondary && !game.finished(); ++tick) {
                game.tick();
                const auto state = game.view(0);
                if (!cast && state["phase"] == "fight") cast = game.act(0, {{"op","ice"}});
                for (const auto& value : state["events"].toArray()) {
                    const auto event = value.toObject();
                    if (event["kind"].toInt() == (kind == "fire" ? 1 : 2) && event["from"].toInt() != site)
                        secondary = true;
                }
            }
            QVERIFY2(secondary, "Elemental towers must hit nearby secondary enemies");
        }
    }
    void towerSpecialtiesCoverDifferentWaves() {
        for (const QString kind : {QString("fire"), QString("wind"), QString("bolt"), QString("frost")}) {
            ForestDefense game;
            game.start(19, 1, 1, 1);
            const auto initial = game.view(0);
            const int center = int(roadsOf(initial).size()) / 2 + initial["width"].toInt();
            QVERIFY(game.act(0, {{"op","build"},{"cell",center + 1},{"kind",kind}}));
            for (int wave = 1; wave <= 2; ++wave) {
                const auto preview = game.view(0);
                const auto forecast=preview["formation"].toArray();
                QCOMPARE(forecast.size(),5);
                QCOMPARE(forecast[3].toInt()>0,wave==2);
                int total=0;
                for(auto count:forecast) total+=count.toInt();
                QCOMPARE(total,preview["total"]);
                QVERIFY(game.act(0, {{"op","ready"}}));
                game.tick();
                QSet<int> flyers;
                bool attacked = false;
                for (int tick = 0; tick < 200 && !game.finished(); ++tick) {
                    game.tick();
                    const auto state = game.view(0);
                    QVERIFY(ForestDefense::valid(state, 1));
                    for (const auto& value : state["events"].toArray())
                        if (value.toObject()["from"] == center + 1) attacked = true;
                    for (const auto& value : state["mobs"].toArray()) {
                        const auto m = value.toObject();
                        const bool flying = m["type"] == 3;
                        if (flying) flyers.insert(m["id"].toInt());
                        if ((kind == "fire" && flying) || (kind == "wind" && !flying))
                            QCOMPARE(m["hp"], m["maxHp"]);
                    }
                    if (state["phase"] == "build") break;
                }
                QCOMPARE(flyers.size(), forecast[3].toInt());
                QCOMPARE(attacked, wave == 2 || kind != "wind");
            }
        }
    }
    void iceStormSlowsIncomingEnemiesAndRecharges() {
        ForestDefense game;
        game.start(17, 1, 1, 1);
        QVERIFY(!game.act(0, {{"op", "ice"}}));
        QVERIFY(game.act(0, {{"op", "ready"}}));
        game.tick();
        game.tick();
        QVERIFY(game.act(0, {{"op", "ice"}}));
        const auto state = game.view(0);
        QVERIFY(ForestDefense::valid(state, 1));
        QCOMPARE(state["skill"].toArray()[0].toInt(), 110);
        QVERIFY(state["mobs"].toArray()[0].toObject()["slow"].toInt() > 0);
        QVERIFY(!game.act(0, {{"op", "ice"}}));
        QVERIFY(!game.act(0, {{"op", "ice"}, {"extra", true}}));
        game.tick();
        QCOMPARE(game.view(0)["skill"].toArray()[0].toInt(), 109);
    }
    void iceStormOnlySlowsTheCastersIncomingRoute() {
        ForestDefense game;
        game.start(18, 2, 2, 2);
        QVERIFY(game.act(0, {{"op", "ready"}}));
        QVERIFY(game.act(1, {{"op", "ready"}}));
        game.tick();
        game.tick();
        QVERIFY(game.act(0, {{"op", "ice"}}));
        for (const auto& value : game.view(0)["mobs"].toArray()) {
            const auto mob = value.toObject();
            const int pathTeam = mob["path"].toInt() / 2;
            QCOMPARE(mob["slow"].toInt() > 0, pathTeam == 0);
        }
        QCOMPARE(game.view(0)["skill"].toArray()[1].toInt(), 0);
    }
    void stormArrivesInEndlessCooperativePlay() {
        ForestDefense game;
        game.start(21, 8, 1, 1);
        bool storm = false;
        for (int i = 0; i < 2500 && !game.finished(); ++i) {
            const auto view = game.view(0);
            QVERIFY(ForestDefense::valid(view, 8));
            if (view.value("storm").toInt()) {
                storm = true;
                break;
            }
            if (view.value("phase") == "build") {
                const auto ready = view.value("ready").toArray();
                if (!ready[0].toInt()) {
                    const bool accepted = game.act(0, {{"op", "ready"}});
                    QVERIFY(accepted);
                }
            }
            game.tick();
        }
        QVERIFY(storm);
        QVERIFY(!game.finished());
        QCOMPARE(game.winner(), -1);
    }
    void deterministicTicksAndBoundedSnapshots() {
        ForestDefense a, b;
        a.start(1234, 4, 2, 2);
        b.start(1234, 4, 2, 2);
        for (auto* game : {&a, &b}) {
            QVERIFY(game->act(0, {{"op", "ready"}}));
            QVERIFY(game->act(1, {{"op", "ready"}}));
        }
        for (int i = 0; i < 8000 && !a.finished(); ++i) {
            const auto before = a.view(0);
            if (before.value("phase") == "build") {
                const auto ready = before.value("ready").toArray();
                for (int seat = 0; seat < 4; ++seat) {
                    if (ready[seat].toInt()) continue;
                    QCOMPARE(a.act(seat, {{"op", "ready"}}), b.act(seat, {{"op", "ready"}}));
                }
            }
            a.tick();
            b.tick();
            const auto state = a.view(0);
            QCOMPARE(state, b.view(0));
            QVERIFY(ForestDefense::valid(state, 4));
            QVERIFY(QJsonDocument(state).toJson(QJsonDocument::Compact).size() < 16384);
        }
        QVERIFY(a.finished());
        QVERIFY(a.winner() >= -1 && a.winner() < 4);
        QCOMPARE(a.score(-1), 0);
    }
    void maximumTeamMatchKeepsSnapshotsValidAndBounded() {
        ForestDefense game;
        game.start(490, 8, 4, 8);
        for (int seat = 0; seat < 8; ++seat) QVERIFY(game.act(seat, {{"op", "ready"}}));
        for (int tick = 0; tick < 500 && !game.finished(); ++tick) {
            const auto view = game.view(0);
            QVERIFY(ForestDefense::valid(view, 8));
            QVERIFY(QJsonDocument(view).toJson(QJsonDocument::Compact).size() < 16384);
            if (view["phase"] == "build")
                for (int seat = 0; seat < 8; ++seat)
                    if (!view["ready"].toArray()[seat].toInt()) {
                        const bool accepted = game.act(seat, {{"op", "ready"}});
                        QVERIFY(accepted);
                    }
            game.tick();
        }
    }
    void crowdedSquareMatchFitsTheSnapshotLimit() {
        ForestDefense game;
        game.start(490, 12, 4, 12);
        const auto initial = game.view(0);
        const int width = initial["width"].toInt();
        const auto roads = roadsOf(initial);
        QSet<int> occupied;
        for (int team = 0; team < 4; ++team) {
            const int cornerX = team == 1 || team == 2 ? width - 1 : 0;
            const int cornerY = team >= 2 ? width - 1 : 0;
            QVector<QPair<int, int>> sites;
            for (int cell = 0; cell < roads.size(); ++cell) {
                if (roads[cell] || occupied.contains(cell)) continue;
                const int distance = qAbs(cell % width - cornerX) + qAbs(cell / width - cornerY);
                sites.append({distance, cell});
            }
            std::sort(sites.begin(), sites.end(), [](const auto& a, const auto& b) { return a.first < b.first; });
            QVERIFY(sites.size() >= 6);
            int placed=0;
            for (const auto& site : sites) {
                const int cell=site.second;
                if (!game.act(team+4*(placed/2), {{"op","build"},{"cell",cell},{"kind","frost"}})) continue;
                occupied.insert(cell);
                if (++placed==6) break;
            }
            QCOMPARE(placed,6);
        }
        for (int seat=0;seat<12;++seat) QVERIFY(game.act(seat,{{"op","ready"}}));
        game.tick();
        bool sawMobs = false;
        for (int tick = 0; tick < 80; ++tick) {
            game.tick();
            const auto view = game.view(0);
            QVERIFY(ForestDefense::valid(view, 12));
            QVERIFY(QJsonDocument(view).toJson(QJsonDocument::Compact).size() < 16384);
            if (view["mobs"].toArray().size() == view["total"].toInt() && view["towers"].toArray().size() == 24) sawMobs = true;
        }
        QVERIFY(sawMobs);
    }
    void rejectsForgedSquareGeometry() {
        ForestDefense game;
        game.start(24, 4, 3, 4);
        const auto initial = game.view(0);
        QVERIFY(ForestDefense::valid(initial, 4));
        auto state = initial;
        state["width"] = state["width"].toInt() + 2;
        QVERIFY(!ForestDefense::valid(state, 4));
        state = initial;
        auto paths = state["paths"].toArray();
        paths[2] = paths[3];
        state["paths"] = paths;
        QVERIFY(!ForestDefense::valid(state, 4));
        for (int index : {0, 1, int(paths[0].toArray().size()) - 1}) {
            state = initial;
            paths = state["paths"].toArray();
            auto cells = paths[0].toArray();
            cells[index] = cells[2];
            paths[0] = cells;
            state["paths"] = paths;
            QVERIFY(!ForestDefense::valid(state, 4));
        }
    }
    void invalidSetupDoesNotGenerateAWavePreview() {
        ForestDefense game;
        game.start(19, 2, 0, 1);
        QVERIFY(game.finished());
        QVERIFY(!game.pending());
        QVERIFY(!game.act(0, {{"op","ready"}}));
        const auto view = game.view(0);
        QCOMPARE(view["total"].toInt(-1), 0);
        QVERIFY(view["formation"].toArray().isEmpty());
        QVERIFY(!ForestDefense::valid(view, 2));
    }
    void rejectsMalformedSnapshots() {
        ForestDefense game;
        game.start(3, 1, 1, 1);
        auto state = game.view(0);
        QVERIFY(ForestDefense::valid(state, 1));
        QVERIFY(!ForestDefense::valid(state, 2));
        state["formation"] = QJsonArray{state["total"],0,0,1,0};
        QVERIFY(!ForestDefense::valid(state, 1));
        state = game.view(0);
        state.insert("paths", QJsonArray{});
        QVERIFY(!ForestDefense::valid(state, 1));
        state = game.view(0);
        state.insert("gold", QJsonArray{QString("bad")});
        QVERIFY(!ForestDefense::valid(state, 1));
    }
};
QTEST_MAIN(ForestDefenseTests)
#include "forest_defense_tests.moc"
