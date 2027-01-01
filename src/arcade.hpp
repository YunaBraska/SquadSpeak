#pragma once
#include "bot_profile.hpp"
#include "convoy.hpp"
#include "forest_defense.hpp"
#include "frontier.hpp"
#include "echo_expedition.hpp"
#include <QJsonArray>
#include <QJsonObject>
#include <QPointF>
#include <QMap>
#include <QRandomGenerator>
#include <QSet>
#include <bit>
#include <cmath>
#include <iterator>
#include <optional>
#include <variant>

// One instance lives on the channel host. Only view() crosses the wire.
struct Arcade final {
    QString game, language, rematchOf, mode = "classic";
    static QStringList modes(const QString& game);
    static const QStringList& specialistRoles();
    // The picker offers at least two seats. Some simulations also support one.
    static constexpr int minLobbySeats = 2, maxSeats = 16;
    static bool selectableTeams(const QString& game) { return game == "forest" || game == "neon"; }
    static int squads(int n) { return std::max(2, (n + 3) / 4); }
    static int groups(int n) { return n <= 3 ? n : squads(n); }
    int capacity = 0, teams = 0, humans = 0, duration = 0;
    // A duel alone cannot tell us which format to restore when the lobby grows.
    bool neonSolo = false;
    // A disconnected seat retains its authenticated identity only in host memory.
    QMap<int, QString> substitutes;
    QVector<bool> computerSeats;
    bool bot(int seat) const { return computerSeats.value(seat,true) || substitutes.contains(seat); }
    int nextHuman(int after) const {
        for (int i = 1; i <= capacity; ++i)
            if (!bot((after + i) % capacity)) return (after + i) % capacity;
        return -1;
    }
    int clock = 0, winner = -1;
    bool finished = false;
    QVector<int> scores, sides;
    QStringList roles;
    quint32 botSeed = 0;
    BotProfile profile(int seat) const { return BotProfile::forSeat(botSeed, seat); }
    QRandomGenerator random;
    int roll(int n) { return int(random.bounded(quint32(n))); }
    // A seed must consume the same draws on libc++, libstdc++ and MSVC.
    // Forward Fisher-Yates with rejection keeps every remaining index equally likely.
    static void shuffle(auto& values, QRandomGenerator& rng) {
        const auto size = quint32(std::size(values));
        for (quint32 i = 0; i + 1 < size; ++i) {
            const quint32 remaining = size - i;
            const quint32 mask = std::bit_ceil(remaining) - 1;
            quint32 offset;
            do { offset = rng.generate() & mask; } while (offset >= remaining);
            if (offset) std::swap(values[i], values[i + offset]);
        }
    }
    // Stop sub-pixel differences between math libraries accumulating into
    // different steering and targeting decisions across a long match.
    static QPointF position(QPointF p) {
        constexpr double scale = 65536.0;
        return {std::round(p.x() * scale) / scale, std::round(p.y() * scale) / scale};
    }
    int high() const;
    struct Title {
        QString id, board;
        int revision = 1;
        QJsonArray seconds = {};
        QStringList variants = {};
    };
    static const QList<Title>& titles();
    // Each title has one wire identifier across all lobby sizes and modes.
    static const QMap<QString, QString>& protocols();
    // Short, standard, long in seconds. Untimed games have no presets.
    int roundSeconds() const;
    static QJsonArray durations(const QString& game);
    static bool supportsLanguage(const QString& code);
    static int teamCount(const QString& game, int seats, int previous = 2, bool solo = false);
    static bool supported(const QString& game, int capacity, int teams, const QString& mode = {});
    static bool valid(const QJsonObject& state);
    bool arrangeSeats(int seats, int groupCount);
    void launch(int people, quint32 seed);
    void launch(const QVector<bool>& computers, quint32 seed);
    bool act(int seat, const QJsonObject& input);
    bool tick();
    bool pending() const;
    void fillVacancies();
    QJsonObject view(int seat) const;
    struct Funken {
        static constexpr int width = 17, center = 8, castle = 9;
        struct Tile { int x, y, terrain, mask, seat, guard = 0; };
        QVector<Tile> board;
        QVector<QPair<int,int>> offer;
        int turn = 0, moves = 0, limit = 0;
        void deal(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
        static QJsonObject map(const QJsonObject& data, int seats);
        static QJsonObject preview(const QJsonObject& data, int seats, int x, int y, int kind, int rotation, int guard = -1);
        static QJsonObject inspect(const QJsonObject& data, int seats, int x, int y);
        static bool valid(const QJsonObject& state);
    };
    struct Cloud {
        struct Unit {
            int owner, lane, kind, x, hp, delay, id;
            int slot = 0;
            bool guarded = false;
        };
        QVector<Unit> units;
        QVector<QVector<int>> lines;
        QVector<QJsonArray> scorers;
        QJsonArray blocks, strikes;
        QVector<int> lives{26, 26}, kills;
        QVector<bool> ready;
        int wave = 1, wind = 0;
        int breached[2]{};
        int lastDuel[2]{-1,-1};
        bool fighting = false;
        void plan(Arcade&);
        void fillBots(Arcade&);
        void begin(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Storm {
        static constexpr int laneLimit = 5, terrainStride = 2, terrainAttack = 1;
        struct Unit {
            int id, owner, lane, kind, hp;
            int progress=0, wait=0;
        };
        QVector<Unit> units;
        QVector<int> power, nextBot, kills, credit;
        QVector<int> terrain, supply;
        QVector<bool> spent;
        int points[2]{}, control[3]{-1,-1,-1}, wind=0, serial=0;
        int crossing=0, links=0, nextLinks=0, nextGold=0;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool deploy(int seat, int lane, int kind);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Islands {
        static constexpr int routeLimit = 3;
        struct Port {
            QPointF position;
            int owner, stock, cursor = 0;
            QVector<int> routes;
            int type = 0, armor = 0, level = 0;
        };
        struct Ship {
            int from, to, owner, time, length;
        };
        QVector<Port> ports;
        QVector<QJsonArray> targets;
        void refreshRoutes(int capacity);
        QVector<Ship> ships;
        QJsonArray fleet;
        QVector<int> captures;
        int pulse = 0, tide = 0, nextTide = 0, salvo = 0;
        int defendingCaptain = -1;
        bool sailing = false;
        bool linked(int from, int to, int capacity) const;
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Loot {
        enum Card { Peek, Trap, Skip, Double, Reverse, Compass, Bluff, Trade, Lantern, Seal, Bribe, Whisper };
        struct Hand {
            QVector<int> offer, cards;
            QSet<int> own, safe, risk;
            bool ready = false, placed = false;
            int life = 2, rank = 0, credibility = 0;
        };
        QVector<Hand> hands;
        QVector<int> boxes, seals, flags;
        int lantern = -1;
        bool compass = false;
        int compassDirection() const;
        int lanternCount() const;
        int merchant = -1, briber = -1, ghost = -1, whisper = -1;
        QString stage, effect;
        int following(int seat) const;
        bool canOfferTrade(int seat) const;
        void advise(Arcade&);

        int round = 0, turn = 0, left = 1, next = 1, delay = 0, target = -1, victim = -1, alive = 0;
        bool used = false, reverse = false;
        void deal(Arcade&);
        void fillBots(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Trail {
        // Whole territory cells, with roughly the same proportions at every size.
        static constexpr int extra(int seats) { return std::max(0, seats - 4); }
        static constexpr int widthFor(int seats) { return seats <= 4 ? 900 : 990 + 30 * extra(seats); }
        static constexpr int heightFor(int seats) { return 510 + 30 * ((3 * extra(seats) + 2) / 4); }
        static constexpr int pickups(int seats) { return seats <= 4 ? 8 + 2 * seats : 16 + 2 * extra(seats) / 3; }
        int width=0, height=0;
        QPointF nearby(QPointF p) const;
        QPointF wrap(QPointF p) const;
        QPointF spawn(Arcade&) const;
        struct Snake {
            QVector<QPointF> body;
            double angle = 0, aim = 0;
            int shield = 0, safe = 0, collisions = 0, longest = 5, magnet = 0, chain = 0,
                last = -100, cooldown = 0, partner = -1, bond = 0, collisionSource = 0;
        };
        struct Fruit {
            QPointF p;
            int kind;
        };
        // Every seat sees the same arena until the next movement or shed.
        mutable QJsonObject arena;
        QVector<Snake> snakes;
        QVector<Fruit> fruit;
        QPointF gold, token;
        struct Trace { QPointF p; int owner, ttl; };
        QVector<Trace> debris, traces;
        QString marks;
        static constexpr int handoffTicks = 25;
        int holder = -1, takenAt = 0;
        bool shed(int seat);
        void setup(Arcade&);
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Neon {
        static constexpr double shotRange = 25.;
        struct Pilot {
            QPointF p, move;
            bool quiet = false;
            double angle = 0;
            int hp = 3, lives = 2, energy = 8, reload = 0, hits = 0, shots = 0, cells = 0, saves = 0, boost = 0,
                invul = 0, heal = 0, flash = 0, incoming = 0, moveUntil = 0, aimTarget = -1, reaction = 0, exposed = 0, ability = 0;
        };
        struct Gem {
            QPointF p;
            int kind, wait = 0;
        };
        QVector<Pilot> pilots;
        // Seats whose previous steering samples no longer apply, consumed by the host.
        unsigned resetControls = 0;
        QVector<QPointF> spawns;
        QVector<Gem> gems;
        struct Station {
            QPointF p;
            int armour = 3, charge = 0, target = -1, disabled = 0, hacked = 0, operatorSeat = -1, waypoint = -1;
            int sweep = 0; // 0 approaching sound, positive steps left, -1 returning
        };
        // Flow fields belong to the host. A station stops attracting players
        // when they recover its cargo. The last field leads to the airlock.
        QVector<Station> stations;
        QVector<QVector<int>> routes;
        struct Barrier { QPointF p; int time; };
        QVector<Barrier> barriers;
        int cargo = 0, reveal = 0;
        // Security shares one hit test and ability model. Only the original
        // sites carry cargo. Reinforcements follow the last audible incident.
        int sites = 0, noise = 0, quietTicks = 0;
        QVector<int> searchRoute;
        bool deployed = false;
        int sector = 1, sectorCount = 0, contractKind = 0, contractPhase = 0;
        int contractProgress = 0, carrier = -1, contractKindsSeen = 0;
        int resumePhase = 0, heldProgress = 0;
        QPointF extraction, survivor, defence, side;
        bool sideAvailable = true;
        QVector<QVector<int>> supplyRoutes;
        // The first generated site changes position every sector. A later
        // defence reuses its slot for drones, which are ordinary targets.
        const Station* keyStation() const {
            return sites && !contractPhase && stations.front().armour>0 && !stations.front().hacked
                       ? &stations.front() : nullptr;
        }
        void deploySquad(Arcade&);
        QVector<int> routeTo(QPointF target) const;
        int destination(const Arcade& a, int seat) const;
        QPointF destinationPoint(int goal) const;
        bool atExit(QPointF p) const;
        double routeHeading(QPointF from, int goal) const;
        void supportSquad(Arcade&, int seat, bool quiet);
        static constexpr int waveSize(int seats) { return 1+seats/8; }
        QPointF reinforcement(QPointF source, const QVector<int>& route, bool flank) const;
        void alertSecurity(const Arcade&, QPointF source, int intensity);
        bool secureCargo(Arcade&);
        struct Sighting {
            QPointF position;
            int tick = -1;
            bool down = false;
        };
        QVector<QVector<Sighting>> radar; // One last sighting per squad and pilot.
        QStringList map;
        // The maze is fixed for the deck. Team visibility lasts only until
        // the next command or tick, including actions between two ticks.
        mutable QJsonArray terrain;
        mutable QVector<QJsonObject> teamViews;
        QJsonObject teamView(const Arcade&, int sideIndex) const;
        int theme = 0, holder = -1, progress = 0;
        QPointF objective;
        void setup(Arcade&);
        bool clear(QPointF, QPointF) const;
        double spawnAngle(QPointF) const;
        int repairTarget(const Arcade&, int) const;
        QVector<int> abilityTargets(const Arcade&, int) const;
        bool act(Arcade&, int, const QJsonObject&);
        bool tick(Arcade&);
        QJsonObject view(const Arcade&, int) const;
    };
    struct Party {
        static QString wordKey(const QString& upper);
        static constexpr int strokeBatch = 12, strokeLimit = 380, relayLimit = 220;
        static int pointLimit(const QString& mode) { return mode == "relay" ? relayLimit : strokeLimit; }
        QString word, effect, caption;
        QMap<int, QString> hints;
        QStringList choices, deck, vocabulary, guessed;
        QVector<int> solved, attempts;
        QSet<int> correct;
        QJsonArray strokes, other, gallery;
        // Host only. All readers see the same ink but decide independently.
        struct Recognition { int shape, distance; };
        std::optional<Recognition> reading;
        QVector<int> lastGuess;
        QStringList extra;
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
        int turn = 0, stone = 17, carrier = -1, moves = 0, circuits = 0, from = -1, to = -1;
        QVector<int> mana, duels, cards, gates;
        int cost(int distance, int swap, const Arcade& a) const;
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
    std::variant<std::monostate, Cloud, Islands, ForestDefense, Loot, Trail, Neon, Party, Relic, Storm, EchoExpedition, Frontier, Funken, Convoy> board;
};
