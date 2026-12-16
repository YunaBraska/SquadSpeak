#include "arcade.hpp"
#include "party_deck.hpp"
#include "party_lexicons.hpp"
#include <QLocale>
#include <QTextBoundaryFinder>
#include <algorithm>
#include <QMap>
#include <cmath>

namespace {
template <typename T> QJsonArray numbers(const T& values) {
    QJsonArray result;
    for (const auto v : values) result.append(v);
    return result;
}
} // namespace

void Arcade::Loot::deal(Arcade& a) {
    if (hands.isEmpty()) {
        hands.resize(a.capacity);
        alive = a.capacity;
    }
    ++round;
    boxes.fill(-1, 6 + 2 * alive);
    stage = "draft";
    effect.clear();
    delay = 0;
    target = victim = -1;
    left = next = 1;
    used = false;
    reverse = false;
    for (int i = 0; i < hands.size(); ++i) {
        auto& h = hands[i];
        h.offer.clear();
        h.own.clear();
        h.risk.clear();
        h.safe.clear();
        h.ready = h.placed = !h.life;
        if (!h.life) continue;
        h.offer = {0, 1, 2, 3, 4, a.roll(5)};
        std::shuffle(h.offer.begin(), h.offer.end(), a.random);
    }
    for (int i = a.humans; i < a.capacity; ++i)
        if (hands[i].life) act(a, i, {{"op", "draft"}, {"picks", QJsonArray{0, 1, 2}}});
}

bool Arcade::Loot::act(Arcade& a, int s, const QJsonObject& in) {
    const auto op = in.value("op").toString();
    const int box = in.value("box").toInt(-1);
    auto& h = hands[s];
    if (!h.life || delay > 0) return false;
    bool closed = box >= 0 && box < boxes.size() && boxes[box] != -2;
    if (stage == "draft" && op == "draft" && !h.ready) {
        const auto picks = in.value("picks").toArray();
        if (picks.size() != 3) return false;
        QVector<int> chosen;
        for (auto v : picks) {
            int k = v.toInt(-1);
            if (k < 0 || k >= 6 || chosen.contains(k)) return false;
            chosen.append(k);
        }
        for (int k : chosen) h.cards.append(h.offer[k]);
        h.offer.clear();
        h.ready = true;
        if (std::all_of(hands.begin(), hands.end(), [](auto& p) { return p.ready; })) {
            stage = "place";
            if (!std::any_of(hands.begin(), hands.begin() + a.humans, [](auto& p) { return p.life > 0; })) delay = 1;
        }
        return true;
    }
    if (stage == "place" && op == "place" && !h.placed && closed) {
        h.own.insert(box);
        boxes[box] = s;
        h.placed = true;
        if (std::all_of(hands.begin(), hands.begin() + a.humans, [](auto& p) { return p.placed; })) delay = 1;
        return true;
    }
    if (stage != "open" || s != turn) return false;
    if (op == "card" && !used) {
        const int index = in.value("index").toInt(-1);
        if (index < 0 || index >= h.cards.size()) return false;
        const int kind = h.cards[index];
        if ((kind == 0 || kind == 1) &&
            (!closed || h.own.contains(box) || h.risk.contains(box) || (kind == 0 && h.safe.contains(box))))
            return false;
        if (kind == 0) (boxes[box] >= 0 ? h.risk : h.safe).insert(box);
        if (kind == 1) {
            boxes[box] = s;
            h.own.insert(box);
            for (auto& p : hands) p.safe.remove(box);
        }
        if (kind == 2) left = 0;
        if (kind == 3) next = 2;
        if (kind == 4) reverse = !reverse;
        h.cards.removeAt(index);
        used = true;
        effect = "card" + QString::number(kind);
        target = -1;
        victim = s;
        delay = 12;
        return true;
    }
    if (op != "open" || !closed) return false;
    bool hit = boxes[box] >= 0;
    boxes[box] = -2;
    target = box;
    victim = s;
    --left;
    if (hit) {
        effect = QStringList{"fire", "ice", "water"}[a.roll(3)];
        delay = 15;
        if (--h.life == 0) {
            h.rank = alive--;
            left = 0;
            int retire = 2;
            for (int i = boxes.size() - 1; i >= 0 && retire; --i)
                if (boxes[i] == -1) {
                    boxes[i] = -2;
                    --retire;
                }
            if (alive == 1)
                for (auto& p : hands)
                    if (p.life) p.rank = 1;
        }
    } else {
        effect = "gold";
        ++a.scores[s];
        delay = 14;
    }
    return true;
}

bool Arcade::Loot::tick(Arcade& a) {
    if (--delay > 0) return false;
    if (stage == "place") {
        for (int i = a.humans; i < hands.size(); ++i)
            if (hands[i].life) {
                int k = a.roll(boxes.size());
                while (boxes[k] >= 0) k = (k + 1) % boxes.size();
                hands[i].own.insert(k);
                boxes[k] = i;
                hands[i].placed = true;
            }
        stage = "open";
        turn = round == 1 ? 0 : a.roll(a.capacity);
        while (!hands[turn].life) turn = (turn + 1) % a.capacity;
    } else if (stage == "open") {
        if (alive == 1) {
            a.finished = true;
            a.winner = turn;
            while (!hands[a.winner].life) a.winner = (a.winner + 1) % a.capacity;
            return true;
        }
        if (boxes.count(-2) == boxes.size()) {
            deal(a);
            return true;
        }
        if (!left) {
            do turn = (turn + (reverse ? -1 : 1) + a.capacity) % a.capacity;
            while (!hands[turn].life);
            left = next;
            next = 1;
            used = false;
        }
    }
    if (turn < a.humans || stage != "open") return true;
    if (!effect.isEmpty() || victim < 0) {
        effect.clear();
        victim = turn;
        delay = 14;
        return true;
    }
    auto& h = hands[turn];
    QVector<int> closed, unknown;
    for (int i = 0; i < boxes.size(); ++i)
        if (boxes[i] != -2) {
            closed.append(i);
            if (!h.own.contains(i) && !h.risk.contains(i)) unknown.append(i);
        }
    if (unknown.isEmpty()) unknown = closed;
    int k = unknown[a.roll(unknown.size())];
    if (!h.safe.isEmpty())
        for (int i : unknown)
            if (h.safe.contains(i)) k = i;
    if (!used && !h.cards.isEmpty() && (closed.size() <= 3 || a.roll(4))) {
        int index = a.roll(h.cards.size());
        if (act(a, turn, {{"op", "card"}, {"index", index}, {"box", k}})) return true;
    }
    return act(a, turn, {{"op", "open"}, {"box", k}});
}

QJsonObject Arcade::Loot::view(const Arcade&, int seat) const {
    QJsonArray life, rank, ready, shown;
    const auto& me = hands[seat];
    for (auto& h : hands) {
        life.append(h.life);
        rank.append(h.rank);
        ready.append(stage == "draft" ? h.ready : h.placed);
    }
    for (int i = 0; i < boxes.size(); ++i)
        shown.append(boxes[i] == -2 ? -1 : me.own.contains(i) || me.risk.contains(i) ? 2 : me.safe.contains(i) ? 1 : 0);
    return {{"life", life},
            {"rank", rank},
            {"round", round},
            {"turn", turn},
            {"ready", ready},
            {"stage", stage},
            {"effect", effect},
            {"boxes", shown},
            {"hand", numbers(me.cards)},
            {"offer", numbers(me.offer)},
            {"target", target},
            {"victim", victim},
            {"used", used},
            {"left", left},
            {"next", next},
            {"reverse", reverse},
            {"busy", delay > 0}};
}

namespace {
static_assert([] {
    for (const auto& entry : PartyDeck::languages) {
        size_t count = 1;
        for (auto c = entry.drawings; *c; ++c) if (*c == '|') ++count;
        if (count != std::size(PartyDeck::sketches)) return false;
    }
    return true;
}());
const PartyDeck::Lexicon* lexicon(const QString& code) {
    for (const auto& entry : PartyDeck::languages)
        if (code == QLatin1StringView(entry.code)) return &entry;
    return nullptr;
}

QStringList letters(const QString& word) {
    QStringList result;
    QTextBoundaryFinder finder(QTextBoundaryFinder::Grapheme, word);
    for (qsizetype i = 0, end = finder.toNextBoundary(); end >= 0; i = end, end = finder.toNextBoundary())
        result.append(word.sliced(i, end - i));
    return result;
}

// Normalize the guessing phase so hints, points and bots follow the same
// curve at each preset. Word selection and the reveal have their own pace.
int progress(const Arcade& a, int ticks) {
    return ticks * Arcade::durations(a.game).at(1).toInt() / a.duration;
}
int pointsForGuess(const Arcade::Party& p, int elapsed) {
    return p.drawing ? std::max(5, 100 - elapsed / 5 - (elapsed / 100) * 12) : 10 * (7 - p.mistakes);
}
QString masked(const Arcade::Party& p, int elapsed) {
    auto parts = letters(p.word);
    const auto count = std::count_if(parts.cbegin(), parts.cend(), [](const auto& part) { return part.front().isLetter(); });
    int reveal = std::min(int(count - 1), elapsed / 100);
    for (auto& part : parts)
        if (part.front().isLetter() && (p.drawing ? reveal-- <= 0 : !p.guessed.contains(part))) part = "_";
    return parts.join("");
}
QPoint decode(int point) {
    const int v = std::abs(point) - 1;
    return {v % 500, v / 500};
}
} // namespace

bool Arcade::supportsLanguage(const QString& code) {
    return lexicon(code) != nullptr;
}

void Arcade::Party::deal(Arcade& a) {
    drawing = a.game == "draw";
    if (solved.isEmpty()) {
        solved.fill(0, a.capacity);
        attempts = solved;
        const auto* entry = lexicon(a.language);
        const auto words = QString::fromUtf8(drawing ? entry->drawings : entry->words);
        vocabulary = QLocale(a.language).toUpper(words.normalized(QString::NormalizationForm_C)).split('|');
    }
    phase = 0;
    time = mistakes = 0;
    word.clear();
    guessed.clear();
    effect.clear();
    correct.clear();
    strokes = {};
    choices.clear();
    mark = -1;
    author = drawing ? round : (round + 1) % a.capacity;
    turn = round;
    while (!drawing && a.sides[author] == a.sides[turn]) author = (author + 1) % a.capacity;
    if (deck.size() < 3) {
        deck = vocabulary;
        std::shuffle(deck.begin(), deck.end(), a.random);
    }
    for (int i = 0; i < 3; ++i) choices.append(deck.takeLast());
}
bool Arcade::Party::act(Arcade& a, int s, const QJsonObject& in) {
    const auto op = in.value("op").toString();
    if (phase == 0 && s == author && op == "select") {
        const int n = in.value("index").toInt(-1);
        if (n < 0 || n >= choices.size()) return false;
        word = choices[n];
        phase = 1;
        time = 0;
        return true;
    }
    if (phase != 1) return false;
    if (op == "ink" && drawing && s == author) {
        const auto points = in.value("points").toArray();
        if (points.isEmpty() || points.size() > 12 || strokes.size() + points.size() > 380) return false;
        for (auto point : points) {
            int v = point.toInt();
            if (!v || v < -130401 || v > 130401 || decode(v).x() > 400) return false;
        }
        for (auto point : points) strokes.append(point);
        return true;
    }
    if (op == "clear" && drawing && s == author) {
        strokes = {};
        return true;
    }
    if (op != "guess" || s == author || correct.contains(s) || (!drawing && turn != s)) return false;
    const auto text = in.value("text").toString().trimmed().normalized(QString::NormalizationForm_C);
    const auto guess = QLocale(a.language).toUpper(text).replace(QChar(0x2019), QChar(39));
    if (guess.isEmpty() || guess.size() > 48 || !guess.front().isLetter() ||
        std::any_of(guess.begin(), guess.end(), [](auto c) {
            return !c.isLetter() && !c.isMark() && c != ' ' && c != '-' && c != QChar(39);
        })) return false;
    const bool single = !drawing && letters(guess).size() == 1;
    if (single && guessed.contains(guess)) return false;
    ++attempts[s];
    mark = s;
    if (single) {
        guessed += guess;
        if (!letters(word).contains(guess)) ++mistakes;
    } else if (!drawing && guess != word)
        ++mistakes;
    if (guess == word || (!drawing && !masked(*this, 0).contains('_'))) {
        correct.insert(s);
        effect = "correct";
        ++solved[s];
        a.scores[s] += pointsForGuess(*this, progress(a, time));
        if (drawing) a.scores[author] += 10;
    } else
        effect = single && letters(word).contains(guess) ? "letter" : "miss";
    if (mistakes >= 6 || correct.size() == (drawing ? a.capacity - 1 : 1)) {
        phase = 2;
        time = 0;
    }
    return true;
}

bool Arcade::Party::tick(Arcade& a) {
    ++time;
    if (phase == 0) return time >= 10 && act(a, author, {{"op", "select"}, {"index", a.roll(3)}});
    if (phase == 2) {
        if (time < 48) return false;
        if (++round >= a.capacity) {
            a.finished = true;
            // Each seat gets one round. Compare mean scores so an extra seat is no advantage.
            QVector<int> points(a.teams), members(a.teams);
            for (int i = 0; i < a.capacity; ++i) {
                points[a.sides[i]] += a.scores[i];
                ++members[a.sides[i]];
            }
            int best = 0;
            bool tied = false;
            for (int i = 1; i < a.teams; ++i) {
                const int delta = points[i] * members[best] - points[best] * members[i];
                if (delta > 0) best = i;
                if (delta >= 0) tied = delta == 0;
            }
            a.winner = tied ? -1 : int(a.sides.indexOf(best));
        } else
            deal(a);
        return true;
    }
    if (time >= a.duration * 10) {
        phase = 2;
        time = 0;
        return true;
    }
    const int elapsed = progress(a, time), previous = progress(a, time - 1);
    if (!drawing && turn >= a.humans && elapsed / 30 != previous / 30) {
        QMap<QString, int> rank;
        const auto mask = letters(masked(*this, elapsed));
        for (const auto& candidate : std::as_const(vocabulary)) {
            const auto item = letters(candidate);
            if (item.size() != mask.size()) continue;
            bool possible = true;
            for (int j = 0; j < mask.size(); ++j)
                if (mask[j] == "_" ? guessed.contains(item[j]) : mask[j] != item[j]) possible = false;
            if (possible)
                for (const auto& ch : item)
                    if (ch.front().isLetter() && !guessed.contains(ch)) ++rank[ch];
        }
        QString pick;
        int best = 0;
        for (auto it = rank.cbegin(); it != rank.cend(); ++it)
            if (it.value() > best) {
                best = it.value();
                pick = it.key();
            }
        if (best) return act(a, turn, {{"op", "guess"}, {"text", QString(pick)}});
    }
    if (drawing && author >= a.humans) {
        const auto& ink = PartyDeck::sketches[vocabulary.indexOf(word)];
        const int count = std::min<int>(ink.size(), elapsed * ink.size() / 180);
        while (strokes.size() < count) {
            const int v = ink[strokes.size()];
            const auto point = decode(v);
            const int encoded = std::clamp(point.y() + a.roll(5) - 2, 0, 260) * 500 +
                                std::clamp(point.x() + a.roll(5) - 2, 0, 400) + 1;
            strokes.append(v < 0 ? -encoded : encoded);
        }
    }
    // A bot can compare visible pen strokes with every template. It has no answer input.
    if (drawing && elapsed >= 100 && strokes.size() >= 12 && elapsed / 25 != previous / 25) {
        int reader = -1;
        for (int i = a.humans; i < a.capacity; ++i)
            if (i != author && !correct.contains(i)) {
                reader = i;
                break;
            }
        if (reader >= 0) {
            int best = INT_MAX;
            QString guess;
            for (int iSketch = 0; iSketch < vocabulary.size(); ++iSketch) {
                int distance = 0;
                for (int i = 0; i < strokes.size(); i += 4) {
                    auto pt = decode(strokes[i].toInt());
                    int nearest = 1000;
                    for (int v : PartyDeck::sketches[iSketch]) nearest = std::min(nearest, (pt - decode(v)).manhattanLength());
                    distance += nearest;
                }
                if (distance < best) {
                    best = distance;
                    guess = vocabulary[iSketch];
                }
            }
            if (best < strokes.size() * 7) return act(a, reader, {{"op", "guess"}, {"text", guess}});
        }
    }
    return time % 10 == 0 || (drawing && (elapsed / 100 != previous / 100 ||
           (author >= a.humans && elapsed <= 180 && time % 3 == 0)));
}
QJsonObject Arcade::Party::view(const Arcade& a, int s) const {
    const int elapsed = progress(a, time);
    return {{"phase", phase},
            {"author", author},
            {"turn", turn},
            {"round", round + 1},
            {"mark", mark},
            {"effect", effect},
            {"mistakes", mistakes},
            {"seconds", phase == 2 ? 0 : a.duration - time / 10},
            {"guessed", guessed.join(" ")},
            {"solved", numbers(solved)},
            {"attempts", numbers(attempts)},
            {"choices", phase == 0 && s == author ? QJsonArray::fromStringList(choices) : QJsonArray{}},
            {"mask", s == author || phase == 2 || correct.contains(s) ? word : masked(*this, elapsed)},
            {"strokes", strokes},
            {"correct", correct.contains(s)},
            {"value", pointsForGuess(*this, elapsed)},
            {"total", a.capacity}};
}
