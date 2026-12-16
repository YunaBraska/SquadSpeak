#pragma once

#include <QJsonObject>
#include <QVector>

// Host-owned deterministic simulation. Each tick represents 100 ms.
class ForestDefense final {
public:
    // Humans occupy the first seats. Invalid counts leave the game finished.
    void start(quint32 seed, int seats, int teams, int humans);
    // Accepts build(cell, kind), upgrade(id), sell(id), ready, or ice.
    [[nodiscard]] bool act(int seat, const QJsonObject& input);
    // The host can sleep while the only remaining work is human input.
    [[nodiscard]] bool pending() const;
    void tick();
    [[nodiscard]] QJsonObject view(int seat) const;
    [[nodiscard]] bool finished() const;
    // Changes on simulation ticks that alter the public state.
    [[nodiscard]] int revision() const;
    // The first seat of the winning team, or -1 while playing or on a solo loss.
    [[nodiscard]] int winner() const;
    [[nodiscard]] int score(int seat) const;
    [[nodiscard]] static bool valid(const QJsonObject& state, int seats);

private:
    struct Path final {
        int team = 0, target = 0;
        QVector<int> cells;
    };
    struct Tower final {
        int id = 0, owner = 0, cell = 0, kind = 0, level = 1, hp = 8, cooldown = 0;
    };
    struct Mob final {
        int id = 0, team = 0, path = 0, progress = 0, hp = 0, maxHp = 0, slow = 0, type = 0;
    };
    struct Event final {
        int from = 0, to = 0, kind = 0, crystalDamage = 0;
    };
    QVector<Path> paths_;
    QVector<Tower> towers_;
    QVector<Mob> mobs_;
    QVector<Event> events_;
    QVector<int> gold_, scores_, lives_, ready_, spawned_, roads_, cores_, skill_;
    quint32 random_ = 0;
    int width_ = 0, seats_ = 0, teams_ = 0, humans_ = 0, wave_ = 0, tick_ = 0;
    int nextId_ = 1, winner_ = -1, storm_ = 0, waveTick_ = 0, waveCount_ = 0;
    bool fighting_ = false, finished_ = true;
    [[nodiscard]] int roll(int limit);
    [[nodiscard]] int allocateId();
    [[nodiscard]] bool build(int seat, int cell, int kind);
    void automate(int seat);
    void beginWave();
    void resolveCombat();
    void checkEnd();
    [[nodiscard]] int mobCell(const Mob& mob) const;
    [[nodiscard]] bool road(int cell) const;
};
