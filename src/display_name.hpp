#pragma once
#include <QRandomGenerator>
#include <QString>
#include <QSet>
#include <algorithm>
#include <array>

inline QString displayNameSuggestion(bool channel, const QSet<QString>& usedNouns = {}) {
    // Display names only. Device identity and access never depend on these words.
    static constexpr std::array adjectives{
        "Cosmic", "Dancing", "Dapper", "Dreamy", "Fluffy", "Gentle", "Glowing", "Jolly",
        "Lucky", "Lunar", "Mellow", "Mighty", "Mischievous", "Moonlit", "Mossy", "Nebulous",
        "Nimble", "Plucky", "Pocket", "Polka", "Quiet", "Sleepy", "Sneaky", "Snug",
        "Solar", "Sparkling", "Starry", "Sunny", "Velvet", "Wandering", "Whimsical", "Wobbly"};
    static constexpr std::array members{
        "Axolotl", "Badger", "Bumblebee", "Capybara", "Chameleon", "Dragon", "Duck", "Firefly",
        "Fox", "Gecko", "Gnome", "Griffin", "Hedgehog", "Jellyfish", "Kiwi", "Kraken",
        "Lemur", "Lynx", "Moth", "Narwhal", "Otter", "Owl", "Panda", "Penguin",
        "Puffin", "Quokka", "Raccoon", "Robot", "Salamander", "Turtle", "Walrus", "Wombat"};
    static constexpr std::array places{
        "Airship", "Arcade", "Attic", "Bakery", "Cabin", "Cafe", "Campfire", "Castle",
        "Clubhouse", "Conservatory", "Cove", "Den", "Garden", "Grotto", "Hammock", "Harbor",
        "Hideout", "Igloo", "Island", "Lighthouse", "Loft", "Meadow", "Observatory", "Orchard",
        "Outpost", "Parlor", "Planetarium", "Porch", "Station", "Teahouse", "Treehouse", "Workshop"};
    auto* random = QRandomGenerator::global();
    auto nouns = channel ? places : members;
    auto end = nouns.end();
    if (!usedNouns.isEmpty()) {
        end = std::remove_if(nouns.begin(), end, [&](const char* noun) {
            return usedNouns.contains(QString::fromLatin1(noun).toCaseFolded());
        });
        if (end == nouns.begin()) end = nouns.end();
    }
    return QString::fromLatin1(adjectives[random->bounded(quint32(adjectives.size()))]) + ' '
        + QString::fromLatin1(nouns[random->bounded(quint32(end - nouns.begin()))]);
}
