#include "arcade.hpp"
#include "party_deck.hpp"
#include "party_lexicons.hpp"
#include <QLocale>
#include <QTextBoundaryFinder>
#include <algorithm>
#include <QMap>
#include <array>
#include <cmath>

namespace {
template <typename T> QJsonArray numbers(const T& values) {
    QJsonArray result;
    for (const auto v : values) result.append(v);
    return result;
}
} // namespace

// During a double opening the first chest can change both private clues.
int Arcade::Loot::compassDirection() const {
    if (!compass) return 0;
    int balance = 0;
    for (int i = 0; i < boxes.size(); ++i)
        if (boxes[i] >= 0) balance += i < boxes.size()/2 ? 1 : -1;
    return balance == 0 ? 2 : balance > 0 ? -1 : 1;
}

int Arcade::Loot::lanternCount() const {
    return int(boxes[(lantern + boxes.size() - 1) % boxes.size()] >= 0)
         + int(boxes[(lantern + 1) % boxes.size()] >= 0);
}

void Arcade::Loot::deal(Arcade& a) {
    if (hands.isEmpty()) {
        hands.resize(a.capacity);
        alive = a.capacity;
    }
    ++round;
    boxes.fill(-1, 6 + 2 * alive);
    flags.fill(0, boxes.size());
    seals.fill(0, boxes.size());
    stage = "draft";
    effect.clear();
    delay = 0;
    compass = false;
    target = victim = merchant = briber = ghost = whisper = lantern = -1;
    left = next = 1;
    used = reverse = false;
    for (auto& h : hands) {
        h.offer.clear();
        h.own.clear();
        h.risk.clear();
        h.safe.clear();
        h.ready = h.placed = !h.life;
        if (!h.life) continue;
        if (h.cards.size() > 253) { h.ready = true; continue; }
        // Two information/defence options, three different actions and a wild slot.
        const int kinds = alive < a.capacity ? Whisper + 1 : Bribe + 1;
        h.offer = {a.roll(2) ? Peek : Compass, a.roll(2) ? Skip : Seal};
        while (h.offer.size() < 5) {
            const int kind = a.roll(kinds);
            if (!h.offer.contains(kind)) h.offer.append(kind);
        }
        h.offer.append(a.roll(kinds));
        Arcade::shuffle(h.offer, a.random);
    }
    if (std::all_of(hands.begin(), hands.end(), [](const auto& h) { return h.ready; })) stage = "place";
    fillBots(a);
}

int Arcade::Loot::following(int seat) const {
    do seat = (seat + (reverse ? -1 : 1) + hands.size()) % hands.size();
    while (!hands[seat].life);
    return seat;
}

bool Arcade::Loot::canOfferTrade(int seat) const {
    return hands[seat].cards.size() > 1 && !hands[following(seat)].cards.isEmpty();
}

void Arcade::Loot::advise(Arcade& a) {
    if (ghost < 0 || !a.bot(ghost) || whisper >= 0) return;
    const auto& spirit = hands[ghost];
    QVector<int> candidates;
    for (int i = 0; i < boxes.size(); ++i) {
        if (boxes[i] == -2 || seals[i] || spirit.risk.contains(i) || spirit.own.contains(i)) continue;
        if (spirit.safe.contains(i)) { whisper = i; return; }
        candidates.append(i);
    }
    if (!candidates.isEmpty()) whisper = candidates[a.roll(candidates.size())];
}

void Arcade::Loot::fillBots(Arcade& a) {
    if (stage == "draft") {
        for (int i = 0; i < a.capacity; ++i) {
            if (!a.bot(i) || hands[i].ready) continue;
            const auto bot = a.profile(i);
            const auto& offer = hands[i].offer;
            QVector<int> order{0,1,2,3,4,5};
            // Shuffle is already part of the deal. Prefer information, pressure or flexibility.
            std::stable_partition(order.begin(), order.end(), [&](int j) {
                const int card = offer[j];
                if (bot.style == BotProfile::Cautious) return card==Peek || card==Compass || card==Skip;
                if (bot.style == BotProfile::Bold) return card==Trap || card==Double || card==Bribe;
                return card==Lantern || card==Seal || card==Trade;
            });
            act(a, i, {{"op","draft"},{"picks",QJsonArray{order[0],order[1],order[2]}}});
        }
    }
    if (stage == "place") {
        for (int i = 0; i < a.capacity; ++i)
            if (!a.bot(i) && !hands[i].placed) return;
        delay = 1;
    }
    if (stage == "open") {
        advise(a);
        if (!delay && a.bot(turn)) delay = 1;
    }
}

bool Arcade::Loot::act(Arcade& a, int s, const QJsonObject& in) {
    const auto op = in.value("op").toString();
    const int box = in.value("box").toInt(-1);
    auto& h = hands[s];
    const bool closed = box >= 0 && box < boxes.size() && boxes[box] != -2 && !seals[box];
    if (delay > 0) return false;
    if (stage == "open" && op == "whisper" && ghost == s && whisper < 0 && closed) {
        whisper = box;
        return true;
    }
    if (!h.life) return false;
    if (stage == "draft" && op == "draft" && !h.ready) {
        const auto picks = in.value("picks").toArray();
        if (picks.size() != 3) return false;
        QVector<int> chosen;
        for (auto v : picks) {
            const int k = v.toInt(-1);
            if (k < 0 || k >= h.offer.size() || chosen.contains(k)) return false;
            chosen.append(k);
        }
        for (int k : chosen) h.cards.append(h.offer[k]);
        h.offer.clear();
        h.ready = true;
        if (std::all_of(hands.begin(), hands.end(), [](const auto& p) { return p.ready; })) {
            stage = "place";
            fillBots(a);
        }
        return true;
    }
    if (stage == "place" && op == "place" && !h.placed && closed) {
        h.own.insert(box);
        boxes[box] = s;
        h.placed = true;
        fillBots(a);
        return true;
    }
    if (stage != "open" || s != turn) return false;
    if (op == "trade" && merchant >= 0 && merchant != s && !h.cards.isEmpty()) {
        auto& offered = hands[merchant].cards;
        if (offered.isEmpty()) return false;
        const int give = a.roll(h.cards.size());
        const int take = a.roll(offered.size());
        std::swap(h.cards[give], offered[take]);
        // A trade targets a seat. The card faces stay private to their new owners.
        target = merchant;
        merchant = -1;
        effect = "card" + QString::number(Trade);
        victim = s;
        delay = 18;
        return true;
    }
    if (op == "card" && !used) {
        const int index = in.value("index").toInt(-1);
        if (index < 0 || index >= h.cards.size()) return false;
        const int kind = h.cards[index];
        const bool aimed = kind == Peek || kind == Trap || kind == Bluff || kind == Seal || kind == Lantern;
        if (aimed && !closed) return false;
        if ((kind == Peek || kind == Trap) &&
            (h.own.contains(box) || h.risk.contains(box) || (kind == Peek && h.safe.contains(box)))) return false;
        switch (kind) {
        case Peek:
            (boxes[box] >= 0 ? h.risk : h.safe).insert(box);
            break;
        case Trap:
            boxes[box] = s;
            h.own.insert(box);
            // Any previously safe chest might have changed. Never identify the new trap by clearing just one.
            for (auto& p : hands) p.safe.clear();
            break;
        case Skip: left = 0; break;
        case Double: next = 2; break;
        case Reverse: reverse = !reverse; break;
        case Compass: compass = true; break;
        case Bluff:
            if (flags[box]) return false;
            flags[box] = s + 1;
            break;
        case Trade:
            if (!canOfferTrade(s)) return false;
            merchant = s;
            break;
        case Lantern: lantern = box; break;
        case Seal: {
            int available = 0;
            for (int i = 0; i < boxes.size(); ++i)
                if (boxes[i] != -2 && !seals[i]) ++available;
            if (available < 2) return false;
            seals[box] = s + 1;
            break;
        }
        case Bribe:
            if (!a.scores[s]) return false;
            --a.scores[s];
            briber = s;
            break;
        case Whisper:
            if (alive == a.capacity) return false;
            for (int i = 0; i < a.capacity; ++i)
                if (!hands[i].life && (ghost < 0 || hands[i].rank < hands[ghost].rank)) ghost = i;
            advise(a);
            break;
        default: return false;
        }
        if (kind != Trade) merchant = -1;
        h.cards.removeAt(index);
        used = true;
        effect = "card" + QString::number(kind);
        target = -1;
        victim = s;
        delay = 18;
        return true;
    }
    if (op != "open" || !closed) return false;
    if (merchant != s) merchant = -1;
    const bool hit = boxes[box] >= 0;
    // Only the public opening can change the reputation of the flag's author.
    // The result survives a refill but never leaves this match.
    if (flags[box]) {
        auto& trust = hands[flags[box]-1].credibility;
        trust = std::clamp(trust + (hit ? 1 : -1), -2, 2);
    }
    boxes[box] = -2;
    flags[box] = 0;
    target = box;
    victim = s;
    if (briber < 0) --left;
    if (hit) {
        effect = QStringList{"fire", "ice", "water"}[a.roll(3)];
        delay = 20;
        if (--h.life == 0) {
            h.rank = alive--;
            if (briber < 0) left = 0;
            merchant = -1;
            for (int& lock : seals) if (lock == s + 1) lock = 0;
            if (alive == 1)
                for (auto& p : hands)
                    if (p.life) p.rank = 1;
        }
    } else {
        effect = "gold";
        ++a.scores[s];
        delay = 18;
    }
    return true;
}

bool Arcade::Loot::tick(Arcade& a) {
    if (--delay > 0) return false;
    if (stage == "refill") {
        deal(a);
        return true;
    }
    const bool resolving = !effect.isEmpty();
    effect.clear();
    if (stage == "place") {
        for (int i = 0; i < hands.size(); ++i)
            if (!a.bot(i) && !hands[i].placed) return true;
        for (int i = 0; i < hands.size(); ++i)
            if (a.bot(i) && hands[i].life && !hands[i].placed) {
                // Placements are secret. Two players can choose the same chest.
                const int k = a.roll(boxes.size());
                hands[i].own.insert(k);
                boxes[k] = i;
                hands[i].placed = true;
            }
        stage = "open";
        turn = 0;
        if (round > 1) {
            int draw = a.roll(alive);
            while (!hands[turn].life || draw-- > 0) ++turn;
        }
    } else if (stage == "open" && resolving) {
        if (alive == 1) {
            a.finished = true;
            a.winner = hands[turn].life ? turn : following(turn);
            return true;
        }
        // Never force an opening when every remaining chest is a trap.
        if (!boxes.contains(-1)) {
            stage = effect = "refill";
            delay = 18;
            return true;
        }
        const int before = turn;
        if (briber >= 0) {
            if (turn == briber) turn = following(turn);
            else { turn = briber; briber = -1; }
        } else if (!left) {
            turn = following(turn);
            left = next;
            next = 1;
            used = false;
            compass = false;
            lantern = ghost = whisper = -1;
        }
        if (turn != before)
            for (int& lock : seals) if (lock == turn + 1) lock = 0;
        // A second forced opening must never wait forever behind the last seal.
        if (boxes.count(-2) + seals.size() - seals.count(0) == boxes.size()) seals.fill(0);
    }
    if (!a.bot(turn) || stage != "open") return true;
    if (resolving || victim < 0) {
        victim = turn;
        delay = 14;
        return true;
    }
    auto& h = hands[turn];
    const auto bot = a.profile(turn);
    if (merchant >= 0 && merchant != turn && a.roll(2) && act(a, turn, {{"op","trade"}})) return true;
    QVector<int> closed, unknown;
    for (int i = 0; i < boxes.size(); ++i)
        if (boxes[i] != -2 && !seals[i]) {
            closed.append(i);
            if (!h.own.contains(i) && !h.risk.contains(i)) unknown.append(i);
        }
    if (closed.isEmpty()) return false;
    const bool onlyRisks = unknown.isEmpty();
    if (onlyRisks) unknown = closed;
    int k = unknown[a.roll(unknown.size())];
    const int direction = compassDirection();
    if (direction == 1 || direction == -1)
        for (int i : unknown) if ((i < boxes.size()/2) == (direction == 1)) k = i;
    if (unknown.contains(whisper)) k = whisper;
    if (flags[k] && (bot.style==BotProfile::Cautious || hands[flags[k]-1].credibility>0))
        for (int i : unknown) if (!flags[i]) { k=i; break; }
    if (!onlyRisks && !direction && whisper<0 && (h.cards.contains(Peek) || bot.style==BotProfile::Bold))
        for (int i : unknown)
            if (flags[i] && flags[i]!=turn+1 && hands[flags[i]-1].credibility<0) { k=i; break; }
    if (lantern >= 0) {
        const int neighbours = lanternCount();
        const int n = int(boxes.size());
        const int left = (lantern + n - 1) % n, right = (lantern + 1) % n;
        // The lantern counts both neighbours. An open chest cannot be a trap.
        int safe = -1, alternative = -1;
        for (int i : unknown) {
            if (i != left && i != right) { alternative = i; continue; }
            const int other = i == left ? right : left;
            if (!neighbours || (neighbours == 1 && (h.own.contains(other) || h.risk.contains(other))))
                safe = i;
        }
        if (safe >= 0) k = safe;
        else if (alternative >= 0 && (k == left || k == right)) {
            const int other = k == left ? right : left;
            if (neighbours == 2 || (neighbours == 1 && (boxes[other] == -2 || h.safe.contains(other))))
                k = alternative;
        }
    }
    for (int i : unknown) if (h.safe.contains(i)) k = i;
    if (!used && !h.cards.isEmpty() && !h.safe.contains(k) &&
        (onlyRisks || h.life == 1 || closed.size() <= 3 || a.roll(5) < 2 + bot.skill)) {
        const auto play = [&](int kind) {
            const int index = int(h.cards.indexOf(kind));
            return index >= 0 && act(a, turn, {{"op","card"},{"index",index},{"box",k}});
        };
        if (onlyRisks && (play(Skip) || play(Bribe))) return true;
        if (!onlyRisks && (play(Peek) || (h.life == 1 && play(Skip)) || play(Compass))) return true;
        const int start = a.roll(h.cards.size());
        for (int i = 0; i < h.cards.size(); ++i) {
            const int kind = h.cards[(start+i) % h.cards.size()];
            if ((kind != Trap || unknown.size() > 1) && play(kind)) return true;
        }
    }
    return act(a, turn, {{"op","open"},{"box",k}});
}

QJsonObject Arcade::Loot::view(const Arcade&, int seat) const {
    QJsonArray life, rank, ready, shown;
    const auto& me = hands[seat];
    for (const auto& h : hands) {
        life.append(h.life);
        rank.append(h.rank);
        ready.append(stage == "draft" ? h.ready : h.placed);
    }
    for (int i = 0; i < boxes.size(); ++i)
        shown.append(boxes[i] == -2 ? -1 : me.own.contains(i) || me.risk.contains(i) ? 2 : me.safe.contains(i) ? 1 : 0);
    QJsonObject data{{"life",life}, {"rank",rank}, {"round",round}, {"turn",turn},
                     {"ready",ready}, {"stage",stage}, {"effect",effect}, {"boxes",shown},
                     {"hand",numbers(me.cards)}, {"offer",numbers(me.offer)},
                     {"target",target}, {"victim",victim}, {"used",used}, {"left",left},
                     {"next",next}, {"reverse",reverse}, {"busy",delay > 0}};
    if (flags.count(0) < flags.size()) data.insert("flags",numbers(flags));
    if (seals.count(0) < seals.size()) data.insert("seals",numbers(seals));
    if (stage == "open") {
        // Only the person holding Trade needs the hint. Never send another hand or its size.
        if (turn == seat && !used && !delay && me.cards.contains(Trade) && !canOfferTrade(seat))
            data.insert("tradeBlocked", true);
        if (turn == seat && compass) data.insert("compass",compassDirection());
        if (turn == seat && lantern >= 0) data.insert("lantern",QJsonArray{lantern,lanternCount()});
        if (turn == seat && merchant >= 0 && merchant != seat) data.insert("merchant",merchant);
        if (briber >= 0) data.insert("briber",briber);
        if (ghost == seat || turn == seat) {
            if (ghost >= 0) data.insert("ghost",ghost);
            if (whisper >= 0) data.insert("whisper",whisper);
        }
    }
    return data;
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
QJsonArray uniqueClues(const QMap<int, QString>& hints) {
    QJsonArray clues;
    const auto words = hints.values();
    if (words.size() < 2) return QJsonArray::fromStringList(words);
    QStringList keys;
    for (const auto& clue : words) keys.append(Arcade::Party::wordKey(clue));
    for (qsizetype i = 0; i < words.size(); ++i)
        if (keys.count(keys[i]) == 1) clues.append(words[i]);
    return clues;
}
int pointsForGuess(const Arcade::Party& p, int elapsed) {
    return p.drawing ? std::max(5, 100 - elapsed / 5 - (elapsed / 100) * 12) : 10 * (7 - p.mistakes);
}
QString masked(const Arcade::Party& p, int elapsed) {
    auto parts = letters(p.word);
    const auto count = std::count_if(parts.cbegin(), parts.cend(), [](const auto& part) { return part.front().isLetter(); });
    int reveal = std::min(int(count - 1), elapsed / 100);
    for (auto& part : parts)
        if (part.front().isLetter() && (p.drawing ? reveal-- <= 0 : !p.guessed.contains(Arcade::Party::wordKey(part)))) part = "_";
    return parts.join("");
}
QPoint decode(int point) {
    const int v = std::abs(point) - 1;
    return {v % 500, v / 500};
}
// Compare shapes in a common coordinate system, preserving aspect ratio.
// Translation and drawing size should not change a reader's guess.
QVector<QPoint> normalizedInk(const auto& points) {
    QVector<QPoint> shape;
    shape.reserve(points.size());
    int left=400,right=0,top=260,bottom=0;
    for(const auto& point:points) {
        const auto p=decode(QJsonValue(point).toInt());
        left=std::min(left,p.x()); right=std::max(right,p.x());
        top=std::min(top,p.y()); bottom=std::max(bottom,p.y());
        shape.append(p);
    }
    const int span=std::max(right-left,bottom-top);
    if(span<8) return {};
    for(auto& p:shape)
        p=QPoint((2*p.x()-left-right)*100/span,(2*p.y()-top-bottom)*100/span);
    return shape;
}
} // namespace

bool Arcade::supportsLanguage(const QString& code) {
    return lexicon(code) != nullptr;
}

// Input and deck entries are already uppercased in the round's language.
// Fold only Latin marks. Removing every mark would also erase vowels in Hindi.
QString Arcade::Party::wordKey(const QString& upper) {
    if (std::all_of(upper.cbegin(), upper.cend(), [](QChar c) { return c.unicode() < 128; }))
        return upper;
    QString key;
    key.reserve(upper.size());
    bool latin = false;
    for (QChar c : upper.normalized(QString::NormalizationForm_D)) {
        if (latin && c.isMark()) continue;
        latin = c.script() == QChar::Script_Latin;
        // Strokes and hooks in the decks have no canonical decomposition.
        switch (c.unicode()) {
        case u'Ø': c = 'O'; break;
        case u'Ł': c = 'L'; break;
        case u'Đ': case u'Ɗ': c = 'D'; break;
        case u'Ħ': c = 'H'; break;
        case u'Ɓ': c = 'B'; break;
        case u'Ƙ': c = 'K'; break;
        }
        key += c;
    }
    return key.normalized(QString::NormalizationForm_C);
}

void Arcade::Party::deal(Arcade& a) {
    drawing = a.game == "draw";
    if (solved.isEmpty()) {
        solved.fill(0, a.capacity);
        attempts = solved;
        const auto* entry = lexicon(a.language);
        const auto words = QString::fromUtf8(drawing ? entry->drawings : entry->words);
        vocabulary = QLocale(a.language).toUpper(words.normalized(QString::NormalizationForm_C)).split('|');
        if (drawing) {
            // Reserve the first choice for a drawable template, including on takeover.
            const auto nouns = QLocale(a.language).toUpper(QString::fromUtf8(entry->words).normalized(QString::NormalizationForm_C));
            for (const auto& w : nouns.split('|'))
                if (w.size() >= 3 && w.size() <= 16 && !w.contains(' ') && !vocabulary.contains(w)) extra.append(w);
            extra.removeDuplicates();
            Arcade::shuffle(extra, a.random);
        }
    }
    phase = 0;
    time = mistakes = 0;
    word.clear();
    guessed.clear();
    hints.clear();
    other = {};
    reading.reset();
    if (drawing) lastGuess.fill(-1, a.capacity);
    effect.clear();
    correct.clear();
    strokes = {};
    choices.clear();
    mark = -1;
    author = drawing ? round : (round + 1) % a.capacity;
    turn = round;
    while (!drawing && a.sides[author] == a.sides[turn]) author = (author + 1) % a.capacity;
    if (a.mode == "relay") {
        author = (2 * round + (a.capacity % 2 == 0 && round >= a.capacity / 2)) % a.capacity;
        turn = (author + 1) % a.capacity;
        if (!caption.isEmpty() && ((!a.bot(author) && !a.bot(turn)) || vocabulary.contains(caption))) {
            phase = 1;
            word = caption;
        }
        caption.clear();
        if (phase == 1) return;
    }
    if (deck.size() < 3) {
        deck = vocabulary;
        Arcade::shuffle(deck, a.random);
    }
    choices.append(deck.takeLast());
    const int reader = a.mode == "relay" ? turn : a.nextHuman(author);
    const bool humanReader = reader >= 0 && reader != author && !a.bot(reader);
    auto& rest = drawing && !a.bot(author) && humanReader && extra.size() >= 2 ? extra : deck;
    choices.append(rest.takeLast());
    choices.append(rest.takeLast());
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
    if (op == "frame" && a.mode == "flip" && s == author) {
        strokes.swap(other);
        reading.reset();
        return true;
    }
    if (op == "ink" && drawing && s == author) {
        const auto points = in.value("points").toArray();
        if (points.isEmpty() || points.size() > strokeBatch || strokes.size() + points.size() > pointLimit(a.mode)) return false;
        for (auto point : points) {
            int v = point.toInt();
            if (!v || v < -130401 || v > 130401 || decode(v).x() > 400) return false;
        }
        for (auto point : points) strokes.append(point);
        reading.reset();
        return true;
    }
    if (op == "clear" && drawing && s == author) {
        strokes = {};
        reading.reset();
        return true;
    }
    const bool hint = op == "hint" && a.mode == "hints" && turn == round && s != turn &&
                      a.sides[s] == a.sides[round] && !hints.contains(s);
    if (!hint && (op != "guess" || s == author || correct.contains(s) ||
                  ((!drawing || a.mode == "relay") && turn != s))) return false;
    const auto text = in.value("text").toString().trimmed().normalized(QString::NormalizationForm_C);
    const auto guess = QLocale(a.language).toUpper(text).replace(QChar(0x2019), QChar(39));
    if (guess.isEmpty() || guess.size() > 48 || !guess.front().isLetter() ||
        std::any_of(guess.begin(), guess.end(), [](auto c) {
            return !c.isLetter() && !c.isMark() && c != ' ' && c != '-' && c != QChar(39);
        })) return false;
    const auto key = drawing ? guess : wordKey(guess);
    const auto target = drawing ? word : wordKey(word);
    if (hint) {
        if (guess.size() > 18 || guess.contains(' ') || key.contains(target) || target.contains(key)) return false;
        hints.insert(s, guess);
        return true;
    }
    if (a.mode == "relay") {
        if (strokes.isEmpty()) return false;
        caption = guess;
        ++attempts[s];
        mark = s;
        const bool matched = guess == word;
        effect = matched ? "correct" : "relay";
        if (matched) ++solved[s];
        a.scores[s] += matched ? 20 : 5;
        a.scores[author] += matched ? 20 : 5;
        phase = 2;
        time = 0;
        return true;
    }
    const bool single = !drawing && letters(key).size() == 1;
    if (single && guessed.contains(key)) return false;
    ++attempts[s];
    mark = s;
    if (single) guessed += key;
    const bool hit = single && letters(target).contains(key);
    if (!drawing && !hit && key != target) ++mistakes;
    if (key == target || (hit && !masked(*this, 0).contains('_'))) {
        correct.insert(s);
        effect = "correct";
        ++solved[s];
        a.scores[s] += pointsForGuess(*this, progress(a, time));
        if (drawing) a.scores[author] += 10;
    } else
        effect = hit ? "letter" : "miss";
    if (a.mode == "hints" && effect == "miss") {
        turn = round;
        if (s == round) {
            for (int offset = 1; offset < a.capacity; ++offset) {
                const int next = (round + offset) % a.capacity;
                if (next != author && a.sides[next] != a.sides[round]) { turn = next; break; }
            }
        }
    } else if (a.mode == "hints") turn = round;
    if (mistakes >= 6 || correct.size() == (drawing ? a.capacity - 1 : 1)) {
        phase = 2;
        time = 0;
    }
    return true;
}

bool Arcade::Party::tick(Arcade& a) {
    ++time;
    if (phase == 0)
        return time >= 18 + a.profile(author).patience * 4 && act(a, author, {{"op", "select"}, {"index", drawing && a.bot(author) ? 0 : a.roll(3)}});
    if (phase == 2) {
        if (time < 48) return false;
        if (a.mode == "relay") gallery.append(QJsonArray{author, word, caption, strokes});
        if (round + 1 >= a.capacity) {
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
        } else {
            ++round;
            deal(a);
        }
        return true;
    }
    if (time >= a.duration * 10) {
        phase = 2;
        time = 0;
        return true;
    }
    const int elapsed = progress(a, time), previous = progress(a, time - 1);
    // A unique teammate clue accelerates reasoning, without consulting the answer.
    const int interval = !drawing && a.bot(turn) && turn == round && !hints.isEmpty() &&
                         !uniqueClues(hints).isEmpty() ? 20 : 30;
    if (!drawing && a.bot(turn) && elapsed / interval != previous / interval) {
        const auto bot = a.profile(turn);
        QMap<QString, int> rank;
        const auto mask = letters(wordKey(masked(*this, elapsed)));
        QSet<QString> candidates;
        for (const auto& candidate : std::as_const(vocabulary)) {
            const auto key = wordKey(candidate);
            const auto item = letters(key);
            if (item.size() != mask.size()) continue;
            bool possible = true;
            for (int j = 0; j < mask.size(); ++j)
                if (mask[j] == "_" ? guessed.contains(item[j]) : mask[j] != item[j]) possible = false;
            if (possible && !candidates.contains(key)) {
                candidates.insert(key);
                // Coverage across words versus repeated letters in a single word.
                QSet<QString> counted;
                for (const auto& ch : item) {
                    if (!ch.front().isLetter() || guessed.contains(ch)) continue;
                    if (bot.style != BotProfile::Cautious || !counted.contains(ch))
                        rank[ch] += bot.style == BotProfile::Bold && counted.contains(ch) ? 2 : 1;
                    counted.insert(ch);
                }
            }
        }
        // A whole-word deduction needs evidence on the board, even when
        // the vocabulary contains only one word of a particular length.
        const int matches = int(candidates.size());
        if (matches == 1 && guessed.size() >= 4 - bot.skill && mask.count("_") + 2 <= mask.size() &&
            act(a, turn, {{"op","guess"}, {"text",*candidates.cbegin()}})) return true;
        // With guesses to spare a careful solver prefers a letter that
        // divides candidates. Near defeat, maximise the chance of a hit.
        if (bot.style == BotProfile::Cautious && bot.skill && matches > 2 && mistakes < 4)
            for (auto& hits : rank) hits = hits * (matches + 1 - hits);
        QString pick;
        int best = 0;
        for (auto it = rank.cbegin(); it != rank.cend(); ++it)
            if (it.value() > best) {
                best = it.value();
                pick = it.key();
            }
        if (best && bot.skill<2) {
            int choices=1;
            for (auto it=rank.cbegin();it!=rank.cend();++it)
                if (it.key()!=pick && it.value()*4 >= best*(2+bot.skill) && !a.roll(++choices)) pick=it.key();
        }
        if (best) return act(a, turn, {{"op", "guess"}, {"text", pick}});
    }
    if (drawing && a.bot(author) && vocabulary.contains(word)) {
        const auto& ink = PartyDeck::sketches[vocabulary.indexOf(word)];
        const auto bot = a.profile(author);
        const int duration = bot.style == BotProfile::Bold ? 155 : bot.style == BotProfile::Cautious ? 200 : 180;
        const int jitter = 4 - bot.skill;
        const int count = std::min<int>({pointLimit(a.mode), int(ink.size()), int(elapsed * ink.size() / duration)});
        if (strokes.size() < count) reading.reset();
        while (strokes.size() < count) {
            const int v = ink[strokes.size()];
            const auto point = decode(v);
            // Correlated hand motion instead of white noise at every point.
            int dy = a.roll(2*jitter+1) - jitter;
            int dx = a.roll(2*jitter+1) - jitter;
            if (v >= 0 && !strokes.isEmpty()) {
                const auto drift = decode(strokes.last().toInt()) - decode(ink[strokes.size()-1]);
                dx = (2 * drift.x() + dx) / 3;
                dy = (2 * drift.y() + dy) / 3;
            }
            const int inkY = std::clamp(point.y() + dy, 0, 260);
            const int inkX = std::clamp(point.x() + dx, 0, 400);
            const int encoded = inkY * 500 + inkX + 1;
            strokes.append(v < 0 ? -encoded : encoded);
            if (a.mode == "flip") {
                const int y = std::clamp(point.y() + (point.x() - 200) / 10, 0, 260);
                const int alternate = y * 500 + point.x() + 1;
                other.append(v < 0 ? -alternate : alternate);
            }
        }
    }
    // A bot can compare visible pen strokes with every template. It has no answer input.
    // Readers can still see the previous frame while the artist starts the next.
    constexpr int minimumPoints = 12;
    const auto& ink = strokes.size() >= minimumPoints ? strokes : other;
    if (drawing && elapsed >= 100 && ink.size() >= minimumPoints) {
        // Independent, repeatable reaction windows. No reader gets priority from
        // their seat, and a full table does not have to guess one seat at a time.
        bool answered = false;
        for (int reader = 0; reader < a.capacity; ++reader) {
            if (!a.bot(reader) || reader == author || correct.contains(reader) ||
                (a.mode == "relay" && reader != turn)) continue;
            const auto bot = a.profile(reader);
            const auto key = BotProfile::mix(a.botSeed ^ quint32(round * a.capacity + reader));
            const int first = 100 + int(key % 75) + 6 * (2 - bot.skill);
            if (elapsed < first || (previous >= first && (elapsed-first)/60 == (previous-first)/60)) continue;
            if (!reading) {
                static const auto templates=[] {
                    std::array<QVector<QPoint>,std::size(PartyDeck::sketches)> result;
                    std::transform(std::begin(PartyDeck::sketches),std::end(PartyDeck::sketches),result.begin(),
                                   [](const auto& ink){return normalizedInk(ink);});
                    return result;
                }();
                const auto shape=normalizedInk(ink);
                reading = Recognition{-1, INT_MAX};
                if (shape.isEmpty()) break;
                for (int iSketch = 0; iSketch < vocabulary.size(); ++iSketch) {
                    int distance = 0;
                    for (int i = 0; i < shape.size() && distance < reading->distance; i += 4) {
                        int nearest = 1000;
                        for (const auto& v : templates[iSketch]) nearest = std::min(nearest, (shape[i] - v).manhattanLength());
                        distance += nearest;
                    }
                    if (distance < reading->distance) reading = Recognition{iSketch, distance};
                }
            }
            const auto [candidate, distance] = *reading;
            if (candidate < 0 || lastGuess[reader] == candidate) continue;
            const int tolerance = (bot.style == BotProfile::Bold ? 8 : 5) + bot.skill;
            if ((distance < ink.size() * tolerance || (a.mode == "relay" && elapsed >= 250)) &&
                act(a, reader, {{"op","guess"}, {"text",vocabulary[candidate]}})) {
                lastGuess[reader] = candidate;
                answered = true;
            }
        }
        if (answered) return true;
    }
    return time % 10 == 0 || (drawing && (elapsed / 100 != previous / 100 ||
           (a.bot(author) && elapsed <= 200 && time % 3 == 0)));
}
QJsonObject Arcade::Party::view(const Arcade& a, int s) const {
    const int elapsed = progress(a, time);
    const bool helper = a.mode == "hints" && a.sides[s] == a.sides[round] && s != round;
    QJsonObject data{{"phase", phase},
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
            {"mask", s == author || helper || phase == 2 || correct.contains(s) ? word :
                     a.mode == "relay" ? QString{} : masked(*this, elapsed)},
            {"strokes", strokes},
            {"correct", correct.contains(s)},
            {"value", pointsForGuess(*this, elapsed)},
            {"total", a.capacity}};
    if (a.mode == "flip") data.insert("other", other);
    if (a.mode == "relay") {
        if (phase == 2) data.insert("caption", caption);
        if (a.finished) data.insert("gallery", gallery);
    }
    if (a.mode == "hints") {
        data.insert("hints", s == round ? uniqueClues(hints) : QJsonArray{});
        data.insert("helper", helper && turn == round && !hints.contains(s));
    }
    return data;
}
