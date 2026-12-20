#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QVector>

struct Arcade;

// Host-owned cooperative expedition. Only view() crosses the network.
class EchoExpedition final {
public:
    void setup(Arcade&);
    void handover(const Arcade&);
    bool act(Arcade&, int seat, const QJsonObject&);
    bool tick(Arcade&);
    bool pending(const Arcade&) const;
    QJsonObject view(const Arcade&, int seat) const;
    static bool valid(const QJsonObject&, int capacity, const QJsonArray& players, bool radio);

private:
    struct Site {
        int x = 0, y = 0, harm = 0;
        bool ambush = false, relay = false, used = false, lost = false;
    };
    QVector<Site> sites_;
    struct Cargo {
        int kind, owner;
    };
    struct Contribution {
        int clues = 0, rescues = 0, relays = 0, repairs = 0;
    };
    QVector<Contribution> crew_;
    QVector<Cargo> items_;
    QJsonArray broadcast_;
    QVector<int> used_, evidence_, answers_;
    int mission_ = 0, escort_ = 0;
    int missionSeat_ = -1;
    QVector<int> aid_{0,0,0};
    bool illuminated_ = false;
    QVector<int> rooms_, gear_, support_{0, 0, 0, 0, 0, 0};
    int visitor_ = 0, meeting_ = 0;
    quint32 seed_ = 0;
    int sector_ = 1, turn_ = 0, hp_ = 8, food_ = 6, saved_ = 0, copies_ = 0, supplies_ = 0;
    int target_ = -1, strength_ = 0, rescued_ = 0, result_ = -1;
    int lastSite_ = -1, lastRole_ = -1, lastDamage_ = 0, lastLost_ = -1;
    QString stage_ = QStringLiteral("field");

    void sector(bool onFoot = false);
    int route(int choice) const;
    void dock(const Arcade&);
    int need() const;
    void announce();
    int total() const;
    bool available(int site, int role) const;
    bool assisted(int kind) const;
    int lostSite(int site, int role) const;
    int healthChange(int site, int role) const;
    struct Move {
        int site = -1, role = -1;
    };
    Move suggested(const Arcade&) const;
    void advance(const Arcade&);
    void finish(Arcade&, bool);
};
