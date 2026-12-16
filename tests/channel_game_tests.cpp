#include "../src/channel_game.hpp"
#include <QJsonArray>
#include <QTest>

namespace {
const QString owner(64, 'a');
const QString guest(64, 'b');
const QString observer(64, 'c');

struct Match final {
    ChannelGame game;
    QString id;
    qint64 now = 1000;
    explicit Match(quint32 seed) : game(seed) {}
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
}

class ChannelGameTests final : public QObject {
    Q_OBJECT
private slots:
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
                for (int i = 0; i < 15; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
                const auto data = m.view()["data"].toObject();
                const auto units = data["units"].toArray();
                QCOMPARE(units.size(), 3);
                QCOMPARE(data["control"].toArray()[flank].toInt(), side);
                QCOMPARE(units[1+side].toArray()[5].toInt(), 11);
                QCOMPARE(units[2-side].toArray()[5].toInt(), linked ? 10 : 11);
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
        QSet<int> endings, missions, puzzles, partitions;
        bool late = false;
        QSet<int> misleadingFirst;
        for (int seed = 0; seed < 64; ++seed) {
            Match m(seed);
            const int seats = 1 + seed % 4, humans = 1 + seed / 4 % seats;
            const QStringList people{owner, guest, observer, QString(64, 'd')};
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game", "echo"}, {"capacity", seats}, {"teams", 1}}));
            m.id = m.view()["id"].toString();
            for (int i = 1; i < humans; ++i)
                QVERIFY(
                    m.game.act(m.id, m.view()["round"].toInt(), people[i], people[i], "join", {}, m.now++).accepted);
            QVERIFY(m.act(0, "launch").accepted);
            for (int step = 0; step < 80; ++step) {
                const auto state = m.view(), d = state["data"].toObject();
                QVERIFY(ChannelGame::validView(state));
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
                    const auto panel = d["panel"].toArray();
                    QCOMPARE(panel.size(), 5);
                    puzzles.insert(panel[0].toInt());
                    if (panel[0] == 0) {
                        // Each elbow connects adjacent ports in clockwise order, starting at north.
                        auto port = [&](int cell, int direction) {
                            const int start = panel[cell + 1].toInt();
                            return start == direction || (start + 1) % 4 == direction;
                        };
                        const int first = port(0, 3) ? 0 : 2;
                        QVERIFY(port(first, 3) && port(first + 1, 1));
                        QVERIFY(port(0, 2) && port(1, 2) && port(2, 0) && port(3, 0));
                        QVERIFY(port(2 - first, 1) && port(3 - first, 3));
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
            QCOMPARE(d["turn"], 0);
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
            QVERIFY(m.act(0, "play", {{"op", "final"}, {"choice", answer}}).accepted);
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
        QCOMPARE(end["units"].toArray().size(),0);
        QCOMPARE(end["points"].toArray(),QJsonArray({0,0}));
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
        for (int i=1;i<=180 && m.game.active();++i) {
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
        for (int n : {2,4,6,8}) {
            Match m(57);
            QVERIFY(m.game.start(owner,"Host",0,500,{{"game","storm"},{"capacity",n},{"teams",2}}));
            m.id=m.view()["id"].toString();
            QVERIFY(m.act(0,"launch").accepted);
            QVERIFY(m.act(0,"play",{{"op","deploy"},{"lane",1},{"kind",1}}).accepted);
            for (int t=0;t<1200 && m.game.active();++t) {
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
                if (t%8==0) QVERIFY(ChannelGame::validView(m.view()));
            }
            QCOMPARE(m.view()["phase"].toString(),QString("finished"));
            QVERIFY(ChannelGame::validView(m.view()));
        }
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
            QVERIFY(m.game.start(owner, "Host", 0, 500, {{"game",title},{"teams",2},{"capacity",2}}));
            m.id = m.view()["id"].toString();
            QCOMPARE(m.view()["duration"], choices[1]);
            QCOMPARE(m.view()["durations"].toArray(), choices);
            QVERIFY(m.act(1,"join").accepted);
            QVERIFY(!m.act(1,"resize",{{"duration",limit}}).accepted);
            const int revision = m.view()["round"].toInt();
            QVERIFY(m.act(0,"resize",{{"duration",limit}}).accepted);
            QVERIFY(!m.act(0,"resize",{{"duration",choices[0]}},revision).accepted);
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
            for (int i=0; i<10*seconds+48+10; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            const auto view = [&] { return m.view()["data"].toObject(); };
            QCOMPARE(view()["author"].toInt(),1);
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
            for (int i=0; i<10+seconds*10+48; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.computerPending());
            QVERIFY(m.act(0,"play",{{"op","select"},{"index",0}}).accepted);
            const auto attempts = [&] { return m.view()["data"].toObject()["attempts"].toArray().at(1).toInt(); };
            for (int tick=1; tick<seconds/3; ++tick) QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QCOMPARE(attempts(),0);
            QVERIFY(m.game.advanceComputer(m.now++).changed);
            QCOMPARE(attempts(),1);
        }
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

    void twoDifferentCarriersWinTogetherAndCannotAttackEachOther() {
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
            for (int j = 0; j < 100 && m.game.computerPending(); ++j)
                QVERIFY(m.game.advanceComputer(m.now++).accepted);
            QVERIFY(!m.game.computerPending());
            QVERIFY(ChannelGame::validView(m.view()));
            const auto data = m.view()["data"].toObject();
            QCOMPARE(data["moves"].toInt(), n);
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
        QCOMPARE(m.game.protocol(), "arcade." + mode + ".1");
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
        for (int i = 0; i < 2000 && m.game.computerPending(); ++i) {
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
        QVERIFY(route(0, 1));
        QVERIFY(route(0, 3));
        QVERIFY(route(0, 4));
        for (int i = 0; i < 800; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(route(4, 8));
        for (int i = 0; i < 1200; ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        QVERIFY(m.view()["players"].toArray().at(0).toObject()["score"].toInt() > 4);
        QCOMPARE(m.view()["phase"].toString(), "playing");
        QVERIFY(route(1, 2));
        QVERIFY(route(8, 5));
        QVERIFY(route(8, 6));
        QVERIFY(route(8, 7));
        for (int i = 0; i < 5000 && m.game.active(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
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

    void lootCardsAreOptionalAndTheLastSurvivorWins() {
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
                        QVERIFY(v.toInt() >= 0 && v.toInt() < 5);
                    QVERIFY(play(i, {{"op", "draft"}, {"picks", QJsonArray{0, 1, 2}}}));
                }
                QCOMPARE(m.view()["data"].toObject()["hand"].toArray().size(), data.value("round").toInt() * 3);
                QVERIFY(play(0, {{"op", "place"}, {"box", 0}}));
                QVERIFY(play(1, {{"op", "place"}, {"box", 0}}));
            } else {
                const int seat = data.value("turn").toInt();
                const auto boxes = data.value("boxes").toArray();
                int box = 0;
                for (int i = 1; i < boxes.size(); ++i)
                    if (boxes[i].toInt() != -1) box = i;
                QVERIFY(play(seat, {{"op", "open"}, {"box", box}}));
            }
            for (int i = 0; i < 17 && m.game.computerPending(); ++i) QVERIFY(m.game.advanceComputer(m.now++).accepted);
        }
        const auto data = m.view()["data"].toObject();
        QVERIFY(data["round"].toInt() > 1);
        QCOMPARE(m.view()["phase"].toString(), "finished");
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
