#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QVector>

// Host-owned deterministic simulation. Each tick represents 100 ms.
class ForestDefense final {
public:
    // Humans occupy the first seats. Invalid counts leave the game finished.
    void start(quint32 seed, int seats, int teams, int humans);
    void start(quint32 seed, int seats, int teams, const QVector<bool>& automated);
    // Accepts build(cell, kind), upgrade(id), sell(id), card(wave, card), ready, or ice.
    [[nodiscard]] bool act(int seat, const QJsonObject& input);
    // The host can sleep while the only remaining work is human input.
    [[nodiscard]] bool pending() const;
    void control(int seat, bool automated);
    void tick();
    [[nodiscard]] QJsonObject view(int seat) const;
    [[nodiscard]] bool finished() const;
    // Changes on simulation ticks that alter the public state.
    [[nodiscard]] int revision() const;
    // The first seat of the winning team, or -1 while playing or on a solo loss.
    [[nodiscard]] int winner() const;
    [[nodiscard]] int score(int seat) const;
    static QJsonObject towerCosts();
    static constexpr qsizetype maxStateBytes = 16 * 1024;
    [[nodiscard]] static bool valid(const QJsonObject& state, int seats);

private:
    struct Tower final {
        int id = 0, owner = 0, cell = 0, kind = 0, level = 1, hp = 16, cooldown = 0, shots = 0;
    };
    struct Mob final {
        int id = 0, origin = 0, path = 0, progress = 0, hp = 0, maxHp = 0, slow = 0, type = 0;
        int pulse = 0, stun = 0, immunity = 0, poison = 0, venom = 0, poisonOwner = -1;
        bool outward = false;
    };
    struct Event final {
        int from = 0, to = 0, kind = 0, crystalDamage = 0, team = -1;
    };
    // Shared only within one simulation state. Team offers never enter this snapshot.
    mutable QJsonObject publicBoard_;
    QJsonArray pathView_; // Geometry stays fixed across ticks, waves and seats.
    QJsonObject boardView() const;
    QVector<QVector<int>> paths_, boosts_, offers_;
    QVector<Tower> towers_;
    QVector<Mob> mobs_;
    QVector<Event> events_;
    struct Mist { int cell, owner, strength, remaining; };
    QVector<Mist> mist_;
    QVector<int> charged_, startLives_;
    QVector<int> gold_, scores_, lives_, ready_, spawned_, roads_, skill_;
    QVector<bool> automated_;
    quint32 random_ = 0, botSeed_ = 0;
    int width_ = 0, seats_ = 0, teams_ = 0, wave_ = 0, tick_ = 0;
    int nextId_ = 1, winner_ = -1, storm_ = 0, waveTick_ = 0, waveCount_ = 0;
    bool fighting_ = false, finished_ = true;
    [[nodiscard]] int roll(int limit);
    [[nodiscard]] int allocateId();
    [[nodiscard]] bool build(int seat, int cell, int kind);
    void automate(int seat);
    void offerCards();
    void beginWave();
    [[nodiscard]] int towerRange(const Tower& tower) const;
    [[nodiscard]] int towerHealth(const Tower& tower) const;
    void resolveCombat();
    void checkEnd();
    [[nodiscard]] int mobCell(const Mob& mob, int ahead = 0) const;
    [[nodiscard]] int perGate(int wave) const;
    [[nodiscard]] int enemyType(int wave, int index) const;
    [[nodiscard]] bool road(int cell) const;
    [[nodiscard]] bool buildable(int seat, int cell) const;
};
