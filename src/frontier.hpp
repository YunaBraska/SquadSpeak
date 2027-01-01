#pragma once
#include <QJsonArray>
#include <QJsonObject>
#include <QPointF>
#include <QVector>
#include <array>

struct Arcade;

// Only the channel host owns the world. Players see their team's explored terrain.
struct Frontier final {
    enum Kind { Castle, Barracks, Stable, Mill, Tower, Sawmill, Forge, Sanctum, Workshop, Keep, Wall };
    enum Unit { Worker, Soldier, Knight, Archer, Mage, Healer, Catapult };
    enum Task { Idle, Construct, Train, Research, Repair };
    struct Town {
        int home, gold=60, wood=50, workers=4, miners=2, tech=0;
        int delivered=0, built=0, kills=0, raid=0;
        bool alive=true;
        int specialists=0;
        // Last observed threat. Keep a response through a brief retreat into fog.
        int alertUntil=0, siegeUntil=0, regroupUntil=0;
        int nextOrder=0;
        struct Route { int hub=-1, resource=-1; bool outpost=false; };
        Route haul[2];
        QVector<int> approach; // A static map needs at most one route field per castle.
    };
    struct Site {
        int owner, kind, cell, hp;
        Task job=Idle;
        int due=0, rally=-1;
        QVector<int> recruits{}; // First is in training. All reserve population and supplies.
    };
    struct Troop {
        int id, owner, kind, hp;
        QPointF pos;
        int nextHit=0;
        QVector<int> route; // Next waypoint at the back. Never sent to a client.
        bool guarding=false;
        int target() const { return route.isEmpty() ? -1 : route.front(); }
    };
    int width=0, height=0, serial=0, landscape=0;
    QVector<Town> towns;
    QVector<Site> sites;
    QVector<Troop> troops;
    QString ground, fog[2];
    QVector<quint8> deposits;
    mutable QJsonArray knownTerrain[2];
    std::array<int,6> disciplines{Soldier,Knight,Archer,Mage,Healer,Catapult};
    int monument=-1, holder=-1, claim=0;
    struct Shot { int from, to, kind, lostBy=-1; };
    QVector<Shot> shots;

    void setup(Arcade&);
    bool act(Arcade&, int seat, const QJsonObject&);
    bool tick(Arcade&);
    QJsonObject view(const Arcade&, int seat) const;
    static QJsonObject rules();
    static bool valid(const QJsonObject& data,int capacity,bool finished);
private:
    QPointF point(int cell) const { return {double(cell%width),double(cell/width)}; }
    int cellAt(QPointF p) const { return qRound(p.y())*width+qRound(p.x()); }
    bool barrier(int cell) const { return ground[cell]=='W' || ground[cell]=='R'; }
    QVector<int> routesTo(int goal,int navalSide=-1) const;
    bool direct(Troop& unit,int goal,const QVector<int>& next) const;
    void sight(int sides=3);
    int pressure[2]={};
    int lastDefeat=0; // Host-side siege coordination. A promoted keep is not a defeat.
    bool paying(int side) const { return holder==side && pressure[side]>pressure[1-side]; }
    bool underSiege(int s) const;
    int population(int s) const;
    int limit(int s) const;
    bool ready(int s,int kind) const;
    bool nearTrees(int cell) const;
    int woodDepot(int s) const;
    bool assignHaul(int s,int divert=-1);
    bool blockaded(int s,const Town::Route& route) const;
    bool canSettle(int s,int cell) const;
    int openCell(int cell,int id=0,bool fromRight=false) const;
    void spawn(int s,int kind,int cell);
    int offerIndex(const Town&) const;
    bool command(Arcade&,int s);
};
