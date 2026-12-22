#pragma once
#include <QtGlobal>

// Stable per seat, including a temporary substitute. Drawing a profile leaves the map generator untouched.
struct BotProfile final {
    enum Style { Cautious, Bold, Flexible };
    Style style;
    int skill; // 0..2. Only affects decisions, never resources or damage.

    int patience; // extra time to commit, independent of skill
    int support;  // preference for reinforcing allies
    int curiosity; // preference for trying another option

    static constexpr quint32 mix(quint32 value) {
        value = (value ^ (value >> 16)) * 0x21f0aaadu;
        value = (value ^ (value >> 15)) * 0x735a2d97u;
        return value ^ (value >> 15);
    }
    static constexpr BotProfile forSeat(quint32 seed, int seat) {
        const auto bits = mix(seed + (quint32(seat) + 1) * 0x9e3779b9u);
        return {Style(bits % 3), int((bits / 3) % 3), int((bits >> 8) % 5),
                int((bits >> 16) % 5), int((bits >> 24) % 5)};
    }
};

// Independent of decision and map draws. A replay uses the same combat rolls.
constexpr int strikePower(int base, quint32 seed, int tick, int source) {
    const auto roll = BotProfile::mix(seed ^ (quint32(tick) * 0x9e3779b9u) ^ (quint32(source) * 0x85ebca6bu)) % 5;
    const int swing = qMax(1, base / 10);
    return qMax(1, base + (roll == 0 ? -swing : roll == 1 ? swing : 0));
}
