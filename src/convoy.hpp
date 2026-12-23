#pragma once
#include <QJsonArray>
#include <QJsonObject>
#include <QVector>
#include <array>

struct Arcade;

// Only the host holds every fleet. The board sees its own team's ships and observations.
struct Convoy final {
    void setup(Arcade&);
    bool act(Arcade&, int seat, const QJsonObject&);
    bool pending(const Arcade&) const;
    bool tick(Arcade&);
    QJsonObject view(const Arcade&, int seat) const;
    static bool valid(const QJsonObject&, int seats);

    enum Kind { Fire, Sonar, Escort, Decoy };
    struct Ship {
        int kind, cell, step, module=Sonar, uses=length();
        int length() const { return kind == Fire ? 3 : 2; }
        bool covers(int p) const;
    };
    struct Order { int seat, kind, target, cell; };
    struct Fleet {
        std::array<int,9> water{};
        QVector<Ship> ships;
        QString marks = QString(81, '0'); // Unknown, clear, hit, nearby contact.
        int hp=7, hits=0, sinks=0, assists=0, saves=0;
        bool sea(int p) const;
        bool fits(Ship ship, int except) const;
        bool afloat(Ship ship) const;
        bool has(int kind) const;
        int ammo(int kind) const;
        void spend(int kind);
        bool open(int p) const { return sea(p) && marks[p]=='0'; }
    };
private:
    QVector<Fleet> fleets;
    struct Echo { int seat, target, cell, count, wave; bool guided=false; };
    QVector<Order> orders, buoys;
    QVector<Echo> scans;
    struct Shot {
        int from, target, cell, launch;
        int result=0, spotter=-1, defender=-1, device=-1;
    };
    QVector<Shot> volley;
    int wave=0, locked=0, delay=0, seconds=0;
    bool allIn(const Arcade&) const;
    bool contactActive(const Arcade&, int seat) const;
    bool allowed(const Arcade&, Order) const;
    Order automatic(Arcade&, int seat, bool spotter=false) const;
    void openWave(Arcade&);
    void resolve(Arcade&);
};
