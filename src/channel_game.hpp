#pragma once

#include <QJsonObject>
#include <QRandomGenerator>
#include <QString>
#include <QVector>
#include "arcade.hpp"
#include <optional>

// One host-owned, in-memory activity. Transport supplies authenticated identities.
class ChannelGame final {
public:
    struct Result final { bool accepted = false; bool changed = false; QString error = {}; };
    explicit ChannelGame(std::optional<quint32> seed = std::nullopt) : seed_(seed) {}
    bool start(const QString& owner, const QString& name, qint64 now, qint64 created, const QJsonObject& config = {});
    [[nodiscard]] bool arcade() const { return arcade_.has_value(); }
    [[nodiscard]] QString protocol() const {
        return arcade_ ? Arcade::protocols().value(arcade_->game) : QStringLiteral("channel-games");
    }
    [[nodiscard]] bool waiting() const { return phase_ == "waiting"; }
    [[nodiscard]] bool playing() const { return active() && !waiting(); }
    [[nodiscard]] bool streaming() const {
        return arcade_ && phase_ == "playing" && (arcade_->game == "trail" || arcade_->game == "neon" || arcade_->game == "evac");
    }
    [[nodiscard]] int interval() const;
    Result act(const QString& id, int round, const QString& sender, const QString& name,
               const QString& action, const QJsonObject& selection, qint64 now);
    // A lost arcade seat can be reclaimed only by the authenticated returning peer.
    bool resume(const QString& identity);
    [[nodiscard]] bool awaitingReconnect() const {
        return active() && arcade_ && arcade_->humans > 0 && arcade_->substitutes.size() == arcade_->humans;
    }
    [[nodiscard]] QString titleId() const { return arcade_ ? arcade_->game : QStringLiteral("elements"); }
    [[nodiscard]] QString creatorName() const { return players_.value(0).name; }
    bool end(const QString& reason, const QString& departingIdentity = {});
    [[nodiscard]] bool computerPending() const;
    Result advanceComputer(qint64 now);
    [[nodiscard]] bool active() const;
    [[nodiscard]] bool contains(const QString& player) const;
    [[nodiscard]] bool teamVoice() const;
    [[nodiscard]] int teamOf(const QString& player) const;
    [[nodiscard]] QJsonObject view(const QString& viewer) const;
    [[nodiscard]] static bool validView(const QJsonObject& state);

private:
    struct Player final {
        QString id, name, choice = {}, role = {};
        int core = -1, trap = -1, serial = 1, moves = 0, defeated = 0, roleRound = 0;
    };
    struct Piece final {
        int owner = -1;
        QString kind;
        bool revealed = false;
        QString visibleKind(bool own) const {
            return own || revealed ? kind : QStringLiteral("hidden");
        }
    };
    std::optional<quint32> seed_;
    QRandomGenerator random_;
    QString id_, phase_, reason_, winner_, creator_;
    qint64 created_ = 0;
    int round_ = 1, turn_ = -1, duelFrom_ = -1, duelTo_ = -1;
    QVector<Player> players_;
    QVector<Piece> board_;
    std::optional<Arcade> arcade_;
    int width_ = 7;
    bool playable(int cell) const;
    bool allied(int first, int second) const;
    bool canMove(int seat, int from, int to) const;
    void eliminate(int seat, int victor);
    void advanceElementsTurn(int after);
    int botTurn() const;
    void finishArcade();
    Result lobby(const QString& sender, const QString& name, const QString& action, const QJsonObject& selection);
    QJsonObject lastBattle_;
};
