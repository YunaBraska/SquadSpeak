#pragma once
#include "forest_defense.hpp"
#include "echo_expedition.hpp"
#include <QJsonArray>
#include <QJsonObject>
#include <QPointF>
#include <QMap>
#include <QRandomGenerator>
#include <QSet>
#include <variant>

// One instance lives on the channel host. Only view() crosses the wire.
struct Arcade final {
    QString game, language, rematchOf;
    static int groups(int n) { return n <= 3 ? n : std::max(2, (n + 3) / 4); }
    int capacity = 0, teams = 0, humans = 0, duration = 0;
    int clock = 0, winner = -1;
    bool finished = false;
    QVector<int> scores, sides;
    QRandomGenerator random;
    int roll(int n) { return int(random.bounded(quint32(n))); }
    int high() const;
    // Each title has one wire identifier across all lobby sizes and modes.
    static const QMap<QString, QString>& protocols();
    // Short, standard, long in seconds. Untimed games have no presets.
    static QJsonArray durations(const QString& game);
    static bool supportsLanguage(const QString& code);
    static bool supported(const QString& game, int capacity, int teams);
    static bool valid(const QJsonObject& state);
    bool arrangeSeats(int seats, int groupCount);
    void launch(int people, quint32 seed);
    bool act(int seat, const QJsonObject& input);
    bool tick();
    bool pending() const;
    QJsonObject view(int seat) const;
    struct Cloud {
        struct Unit {
            int owner, lane, kind, x, hp, delay, id;
        };
        QVector<Unit> units;
        QVector<QVector<int>> lines;
        QVector<int> lives{26, 26}, kills;
        QVector<bool> ready;
        int wave = 1, wind = 0;
        bool fighting = false;
        void plan(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Storm {
        struct Unit {
            int id, owner, lane, kind, hp;
            int progress=0, wait=0;
        };
        QVector<Unit> units;
        QVector<int> power, nextBot, kills, credit;
        int points[2]{}, control[3]{-1,-1,-1}, wind=0, serial=0;
        int crossing=0, links=0;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool deploy(int seat, int lane, int kind);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Islands {
        struct Port {
            int x, y, owner, stock, cursor = 0;
            QVector<int> routes;
        };
        struct Ship {
            int from, to, owner, time, length;
        };
        QVector<Port> ports;
        QVector<Ship> ships;
        QVector<int> captures;
        int pulse = 0;
        bool sailing = false;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Loot {
        struct Hand {
            QVector<int> offer, cards;
            QSet<int> own, safe, risk;
            bool ready = false, placed = false;
            int life = 2, rank = 0;
        };
        QVector<Hand> hands;
        QVector<int> boxes;
        QString stage, effect;
        int round = 0, turn = 0, left = 1, next = 1, delay = 0, target = -1, victim = -1, alive = 0;
        bool used = false, reverse = false;
        void deal(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Trail {
        struct Snake {
            QVector<QPointF> body;
            double angle = 0, aim = 0;
            int shield = 0, safe = 0, collisions = 0, longest = 5, magnet = 0, chain = 0,
                last = -100;
        };
        struct Fruit {
            QPointF p;
            int kind;
        };
        QVector<Snake> snakes;
        QVector<Fruit> fruit;
        QPointF gold;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Neon {
        struct Pilot {
            QPointF p, move;
            double angle = 0;
            int hp = 3, lives = 2, energy = 8, reload = 0, hits = 0, shots = 0, cells = 0, saves = 0, boost = 0,
                invul = 0, heal = 0, flash = 0, moveUntil = 0;
        };
        struct Gem {
            QPointF p;
            int kind, wait = 0;
        };
        QVector<Pilot> pilots;
        QVector<Gem> gems;
        QVector<QVector<QJsonArray>> radar;
        QStringList map;
        int theme = 0;
        void setup(Arcade&);
        bool clear(QPointF, QPointF) const;
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Party {
        QString word, effect;
        QStringList choices, deck, vocabulary, guessed;
        QVector<int> solved, attempts;
        QSet<int> correct;
        QJsonArray strokes;
        int author = 0, turn = 0, phase = 0, mistakes = 0, time = 0, round = 0, mark = -1;
        bool drawing = false;
        void deal(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Relic {
        struct Piece {
            int pos, kind;
        };
        QVector<Piece> units;
        int turn = 0, stone = 17, carrier = -1, moves = 0, from = -1, to = -1;
        QVector<int> mana, duels;
        static bool playable(int pos, int capacity);
        static int home(int pos, int capacity);
        static int distance(int from, int to, int capacity);
        int target(int unit, int dst, int swap, const Arcade& a) const;
        bool mobile(const Arcade& a) const;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    std::variant<std::monostate, Cloud, Islands, ForestDefense, Loot, Trail, Neon, Party, Relic, Storm, EchoExpedition> board;
};
