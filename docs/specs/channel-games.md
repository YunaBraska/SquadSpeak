# Channel games

Scope owner: SS-169. The first game is an ICQ RPS-inspired tactical board game,
reinterpreted with fire, water and ice. The owner confirmed these reconstructed
rules on 2026-11-14.

## Shared experience

Any participant in a native SquadSpeak voice channel can create and own a game.
Several games may run in one channel. Each identity participates in at most one
active game across channels and hosts. Starting or joining another game never
silently replaces the current game. Voice membership is required to receive
invitations or game state. External providers and private conversations do not
offer this action.

Invitations show the creator, game name, artwork and Join. On compact screens
Chat and Game share the main panel. At 840 logical pixels and above the game
stays visible while Hosts and Chat share the sidebar, initially showing Chat.
Resizing moves one chat panel, preserving its recipient, draft and read receipts.
The Chat tab keeps its unread marker until a visible message is read. Switching
views preserves the game and voice connection. There is no separate game window.
The same voice avatars, speaking levels, animation preference and mute indicators
are used in chat and game. Existing participants open their game instead of joining again.

In the direct two-player Elements game, the creator can click the empty opponent seat and confirm a local computer opponent.
It occupies the second seat and removes the invitation. A concurrent human join and
computer request cannot create an extra player. The computer uses the same game
actions and only its redacted player view, never secret opposing roles or choices.
One host-owned timer paces computer actions beyond combat animation and cancels
work when the game ends. It creates no account, voice participant or persisted data.

Setup proceeds by hovering and clicking one Trap, then one Core on distinct home
squares. Selection immediately readies the player and locks setup. Ready avatars
glow. When both are ready, one player's avatar indicates their turn. There is no
countdown or extra Ready button. First-fight and tied-fight element choices appear
beside the player's fighting piece. The information button provides concise rules
and tappable figure descriptions. Gameplay itself has no permanent rule paragraph.

The door button requests confirmation before leaving an active game.
Switching to chat does not leave it. Voice leave, channel switch and application quit use the same confirmation.
Cancel preserves both game and voice. Confirm leaves the game. In a two-player
game a known departure, disconnect or existing transport timeout awards the other
player a win, including during setup. A lone invitation is cancelled. Unknown host
shutdown ends the game without inventing a winner. There is no additional turn timer.
Victory and defeat show both avatars, remaining pieces and captured pieces.

Games reuse authenticated encrypted channel transport and its access rules. There
is no game server, database or account. The channel host remains authoritative,
while the participant who creates a game is its owner. Secret setup and pending
choices must stay private. Clients serialize admission requests. The host rejects
simultaneous participation and stale turn actions, so neither can add a player or
advance a turn twice. Disconnect never automatically rejoins a game.

Only active games remain on the host. Results are sent once to participants and
removed from host memory. Clients retain current invitations and at most one
personal result, dismissed with its close action or when a new game starts. No game
cards enter persisted chat history. A broken connection may miss the remote result
and instead show a local disconnection outcome. No result-replay cache is added.
Late voice participants receive current open invitations. Capability negotiation
preserves baseline chat for clients without games under SS-165.

## Arcade in a voice channel

Open **Chat → + → Arcade** and pick a game to invite the channel immediately. A lobby stays open until its creator starts it. Participants keep an **Open** card in chat while the lobby waits, including
when it fills immediately after a rematch. Others see **Join** while seats are available.
A rematch has its own invitation and match ID. Starting or cancelling the lobby removes its card.
Only the creator changes seat count, team options, time or deck language in the lobby.
The three times are directly selectable. Guests see the selected time. The
middle value is the default, and a rematch keeps the previous selection.

| Game | Short | Standard | Long | Clock applies to |
| --- | ---: | ---: | ---: | --- |
| Tangletrail | 1:30 | 2:30 | 4:00 | Whole game |
| Neon Tag | 2:00 | 3:00 | 4:00 | Whole game, unless the match is decided earlier |
| Word Rescue | 1:00 | 1:30 | 2:00 | Each guessing round |
| Quick Sketch | 0:30 | 0:45 | 1:00 | Each drawing round |

The host validates the time on creation and on changes. Once play starts,
the choice is fixed. Other games keep their own victory conditions.
Reducing capacity cannot remove people. Leaving
as the creator cancels the lobby. The launch action fills vacancies with named
bots prefixed with `#`. Bots occupy game seats only. An active game with more
than two seats ends without a winner if a player leaves or disconnects.

Select **ⓘ** beside the game title in the lobby or during play for an illustrated
guide in the app language. Tap a card in Schatzschlaf or a piece in Elements to
see its effect. These are local examples. The match clock keeps running.

| Game | Seats | Rules |
| --- | --- | --- |
| Wolkenwacht | 2 to 16, even | Two teams, one castle and two lanes each. Deploy four units privately. The fourth placement locks the formation. Combat then resolves automatically. Each wave starts with four new choices. Waves continue until a castle falls. |
| Inselreiche | 2 to 4 | Tap a destination or drag from an island to set up automatic routes. Tap again to remove a route. Win by holding every island with no enemy ships left. |
| Dämmerwald | 1 to 8 | One to four teams. One star, separate lives. Survivors visit each active team once, clockwise. A successful tower earns gold for its team. Cooperative play continues until the crystal falls. |
| Schatzschlaf | 2 to 6 | Choose three of six cards over the table. Tap a selection again to undo it. The third pick deals the hand automatically. Hide a trap and open chests. Cards persist across rounds. The last survivor wins. |
| Tangletrail | 2 to 16 | Steer with a pointer or arrow keys or WASD. Score the most points before time runs out. The results highlight longest trail and fewest collisions. |
| Neon Tag | 2 to 16 | Squads or free for all. Move with WASD or the touch pad, turn with the pointer and click to pulse. Collect cells and repair nearby allies. |
| Elements | 2, 4 or 8 | The same fourteen pieces and hidden roles per player. Larger games use two teams. Eliminating a player removes their pieces. |
| Reliktjagd | 2, 4, 6, 8 | Duel or play in pairs. Bring two relics to your team's camp. Extra steps and transformations cost mana. |
| Wortrettung | 2 to 16 | Choose a word for another player to guess. Roles rotate each round. |
| Kritzelblitz | 2 to 16 | Draw while the other players guess. Hints gradually lower the score. |
| Sturmbrücke | 2, 4, 6, 8 | Two equal teams. Drag a unit onto one of three bridges or select it and tap the bridge. Holding the middle platform earns points. The golden bridge counts double and changes every 15 seconds. First team to 60 wins. |
| Nachhall | 1 to 4 | Complete the expedition objective, bank three clues, solve a panel and decide where to send the last power. Everyone shares the outcome. |

Sturmbrücke starts with the first deployment. Each player spends their own
energy. Sprouts counter foxes, foxes counter giants and giants counter sprouts.
Each side can queue five units per bridge. Only the leading units fight or
claim points. Tied simultaneous strikes can remove both leaders.

At launch, the same pair of neighbouring approaches crosses at both castles.
One or both pairs of neighbouring islands have a transverse bridge (↔).
Each uncontested island adds one damage to its team's strikes on each
connected island. Both teams resolve support from the same start-of-tick
positions. Dragging over a gate highlights its destination. Tapping the
island directly selects the same route. Gates change the path, never the
time needed for the same unit to reach its destination.

Nachhall starts with dwindling food in the bunker. Tap the highlighted
archive to collect the first clue. The mission line also shows what the
expedition needs. Rescue survivors at SOS, visit camp as the medic to
find a cure, deliver a supply crate to restore water, or build a room.
Complete the assigned task before or after banking three clues. A team
that still needs a task can keep exploring without losing those clues.

After the first clue or on returning to the bunker, a star shows the optional
team goal. Win with three rescued groups, eight hearts, two delivered crates
or two rooms, respectively. The star reflects the final state. Personal
points and the normal victory conditions are unchanged.

Choose a role and visit a site. Each role can act once per
sector. The guard blocks three damage, the scout diverts the wave and avoids
ambushes, the medic restores up to four health at camp and the technician
copies an archive clue without using one of the three backpack slots.
The host previews the net health change for each legal combination. A wave
destroys its marked site if the group goes elsewhere without the scout.
Rescue a stranded group to block two damage on the next visit in this sector
and restore one heart when crossing into the next sector. If the wave takes
the SOS site, rivals at the next depot add one to its base damage.
Coastal storms always start at wave strength three before antenna protection.

The first archive is online. After returning with one or two clues, visit
one or two sites marked with a lightning bolt to restore archive power.
Each network has a spare source. Moving directly to the next sector saves
one connection but costs one ration and carries the current load forward.
A visit costs one ration. Tap a carried item twice to discard it.
Returning to the bunker banks clues and restores one heart and one ration.
Forest and city depots supply three rations, coastal and snowy depots supply
three hearts. The two routes out offer different landscapes and up to two
extra rations or hearts. Bots help on site. People choose departures,
the first visit and when to return. The first bot changes with the sector
so the same seat does not always miss out on short expeditions.

Each banked recording or supply crate funds one of two bunker rooms.
The player on turn can build without spending a turn. At each new sector
a garden adds a ration, a clinic restores a heart and an antenna reduces
each wave by one. Each room can be built once.

In the bunker everyone can change their own gear, even between turns.
The pack recovers two rations at a depot, a medkit restores two hearts
on rescue, a visor absorbs one damage at an archive and gloves absorb
two at a relay that still needs power. These bonuses apply to the wearer’s
visits. Rooms and equipment reset with each new expedition.

Each route at the bunker previews a different encounter. Tap the portrait
on the field to meet that companion. Spending an extra ration on the visit
secures help for the next two sectors. A missed encounter grants no bonus.
Multiple companions can help together. Their badges show the time left.

| Companion | Benefit |
| --- | --- |
| Dog | Blocks two damage on the first visit in each sector. |
| Drone | Protects a skipped target from destruction. |
| Guide | Reduces the number of relays needed by one. |
| Fox | Finds two rations at camp. The visit still costs a ration. |
| Archivist | Every role can copy a recording without taking up backpack space. |
| Mechanic | Prevents damage at relay sites. |

The last three can appear from the second sector onwards. The next pair
excludes the current visitor and companions who will still be active.

Once the mission and the three recordings are secured, the next human
operator restores the controls in one of six ways.

- Rotate the cables to join both terminals.
- Tune four signal peaks to the gold marks.
- Cross four columns avoiding red squares. Move at most one row per column.
- Repeat four flashes. Replay the pattern as needed. Reduced motion keeps it visible.
- Light all four lamps. Each switch also toggles its horizontal and vertical neighbors.
- Move weights between the pans until both sides match. Either orientation works.

Then compare the three recordings. Two matching waveforms point to one
system and one is interference. The first player chooses one of three
actions drawn from ventilation, radio, lab and rail. A correct choice
reveals the discovery. At least one rescue, one room and four remaining
hearts unlock the full homecoming. A wrong choice or zero health ends the
expedition in defeat. Leaving cancels the cooperative expedition.

The shared result and personal rankings are separate. A retained clue
earns its finder three points. Discarding it removes that credit, even
when a teammate drops it. The first two rescues per player earn two each
and the first three required relays earn one each. Every room built and
the solved panel count as repairs worth two each. Completing the assigned
task earns a one-time two-point bonus for the person responsible. For
water this is the finder of the first deposited crate. The table shows
uncapped activity counts, highlights column leaders and shares tied ranks.

In Dämmerwald, Wolkenwacht, Sturmbrücke, Inselreiche, Reliktjagd and Elements, pinch or use the mouse
wheel to zoom at the pointer. Drag the enlarged board to pan. The magnifier
in the header switches to a close view and the frame fits the whole board.
In Inselreiche, dragging from an owned island still sets a route. Pan from
open water instead. These camera changes stay on the device.

Dämmerwald grows from 23 × 23 cells with one player to 37 × 37 with eight.
Each seat adds two rows and two columns. The host generates a pair of
equal-length paths with bends, loops, figure eights or braided crossings,
then rotates the pair for each team. A unit follows the ordered path through
a crossing. It can revisit a cell without retracing an edge. With adjacent gates each approach stays in its own
sector until the central crossing. Two teams play opposite each other. With
three teams one compass direction stays empty. Tap any unoccupied patch off
the road to build, or tap a tower to manage it. During construction, each
human on a surviving team confirms readiness. Bots confirm automatically.
There is no countdown. Once bots have prepared, the host stops scheduling
simulation ticks until the last human confirms. The counter excludes bots
and eliminated teams. All checks on avatars use existing game state.

Each active team earns one card per wave. Human teammates take turns
choosing between two seeded cards during construction. The picker may
change the choice until ready. If nobody picks, the host prefers the card
whose tower type has more total levels on that team. Bots use the same
rule. No extra vote, timer or confirmation is needed.

Cards apply to one tower type on the team, including future towers. Bonuses
add up until the match ends. Each copy grants one extra damage, 15% faster
recovery, half a cell of reach, 0.2 seconds of stun, one poison damage per
second for three seconds or two extra health. Bosses recover from stun in
half the time. After a stun, enemies get 1.2 seconds of immunity. Poison
refreshes on an equal or stronger hit. Tapping a tower shows its effective
range and the number of copies of each bonus.

One star sits in the middle. Each team starts with 12 lives, shown beside
its avatars even when the map is zoomed. Solo and cooperative waves enter
from two opposite sides. In competitive games each team has two lanes at
its gate. Enemies approach the star from outside. A hit costs only the
defending team one life, or three for a boss on every third wave. An enemy
that survives continues from the star out to the next active gate clockwise
and returns along its other lane. The circuit stops before the original
team, even if it has fallen. Eliminated teams lose their towers. The last
team standing wins. Solo and co-op have no wave limit.

All teams can build near the star. Towers target the closest eligible
enemy, including rival towers. Fire splashes ground enemies, wind specializes
in flyers, frost slows either type and lightning chains between both. Kills
pay the whole team. During construction the bat count previews incoming
flyers. Each gate receives the same seeded formation. Health increases
each wave, more sharply after wave seven, and movement speeds up in stages.
Larger parties face more enemies. A team shares its tower limit, up to 32
towers across the map. A tower can be upgraded three times for 9, 15 and
32 gold. A sale returns half its cost including upgrades.

The host sends the two approaches per team once, in clockwise team order.
The client derives blocked build cells from those paths once per map.
A moving enemy uses either direction on one approach. The host resolves
the turn at the gate and skips fallen teams at the star. Star impacts
identify the affected team and carry a damage value only for bosses.

Word Rescue and Quick Sketch use one seat per team for two or three players,
two teams for four to eight, three for nine to twelve, and four thereafter.
Seats alternate across teams. The mean score per seat decides the winning
team. Word Rescue rotates the guessing seat and assigns the word to a member
of another team. Drawing remains open to every other player. Human word
selection is untimed. Picking a word starts the round immediately. Bot
guesses, drawing speed, hints and the points available in Quick Sketch
scale with the chosen time. Word Rescue scores depend on mistakes.
The reveal lasts the same length at every setting.

**Play again** lets the same creator open a new lobby with the last settings.
A guest may opt in before or after this happens. Only a waiting invitation
from that creator in the same channel for the same title and previous match
ID can fulfill the request. Closing the results cancels a pending opt-in.

### Relic Hunt

A duel keeps six pieces per player on the original 7 × 6 board. With four,
six or eight seats, each player controls one figure of each element. Seats
rotate through every team before the second partners take their turns. Bots
fill open seats. A player cannot move or capture their partner's figures.
Players of each pair share a home edge and win together on their second
delivery. The table still records each player's deliveries and duels.

Paired games use a 9 × 9 grid with the relic in the center. For three teams
the board is a hexagon of radius four, with camps on alternate edges.
Axial coordinates use the same cell numbers as the square, with (0, 0) at
cell 40. The client orients the home edge toward the viewer. A carrier
walks one cell per turn and cannot change element. Each player recovers one
mana every three circuits, up to three. A blocked seat skips a turn. After
120, 180 or 240 moves respectively the highest team total wins, with equal
leaders drawing.

### Compatibility and traffic

Chat and voice do not require games. Direct Elements keeps the released
`channel-games` protocol. Arcade adds one identifier per title, initially
`arcade.<title>.1`. All seat counts and modes of a title share that
identifier. For example, a Relic Hunt lobby can grow from a duel to four
pairs without renegotiating support or replacing the invitation.

Only change a title’s identifier when a **released** client can no longer
interpret its state or play by the same rules. Development iterations
within a release replace each other. Compatible changes keep the same
identifier across releases.

The picker, invitations, remote controls and host admission use the same
negotiated set. Clients ignore unknown identifiers. A join with a known
match UUID but no matching identifier fails without exposing the board.

The host validates actions and serializes lobby changes. It sends full views
at launch and termination. During play it compares each participant's view
after removing hidden choices and positions. On the existing ordered, encrypted
connection a delta identifies that match, replaces changed fields and updates
arrays by index when sparse. Drawing strokes append points. Clearing replaces
the stroke list. The client validates the reconstructed state just like a full
view. A connection change discards the baseline. Unchanged views are skipped.
Remote play uses the same deltas between complete authorized remote snapshots.
Only active players receive live board updates. Clients submit nested `input`
for `play`. The usual simulation interval is 100 ms. Sturmbrücke
advances every 200 ms after the first deployment. The
first view carries the crossed pair and the two-bit link mask. Both remain
constant for that match. Clients interpolate movement and support effects
locally. A deployment still identifies the destination island by lane.
Nachhall waits for input and schedules a step after 1.25 seconds only
for bot turns. Building and equipping use the existing play action with
a sector and a kind. The authenticated seat owns the gear choice. Helping
adds the sector and visitor kind to a visit. The host rejects stale
choices. Companion durations advance only on sector changes. Only the bunker
view carries the two forecast IDs. The same seed, current visitor and active
support determine the encounter on the selected route. The mission
seat stays at −1 until the task is done. During the puzzle, the host
publishes the four-part challenge. Taps are local and only the complete
solution travels as a play action. The host checks the active operator
and every tile before revealing the final choices. Contribution rows
are only sent at the end and must agree with the roster scores. Weather, lighting
and particles use the existing match identity and public sector seed.

### Language and rendering

The host picks a common deck language for drawing and word games, initially
the interface language. Each player keeps their own UI language. The host
selects words locally and sends choices only to the author. All shipped
languages have a deck. Use the same order as the sketch templates when adding
a language. Guessing and hints use grapheme boundaries. Some words derive from
Unicode CLDR short names. See [third-party notices](../third-party/README.txt).

The public match UUID and scene name seed the scenery. The client draws the
forest, sea, vault, castle grounds and drawing and word scenes at the current
aspect ratio. Every arcade game except the first-person Neon Tag moves scenery
layers in response to the pointer or touch. Board positions, lanes, drawing
strokes and input targets stay fixed.
Android, iPhone and iPad can also use local tilt relative to the starting
orientation. Hiding the game, leaving it, moving the app to the background
or enabling reduced motion stops sensor sampling. No position or tilt is
saved or sent. The private host random stream remains separate.

Seat order determines each player's colour on every client. Avatar rings
and board pieces use the same palette. Team colours identify shared bases
and sides. Visible portraits use the chat avatar animation setting and voice
levels. A participant speaking in the channel activates their speaking animation
and ring. Bots have no voice level. These effects use no extra game messages.
The Qt Quick fixtures and the application smoke test start with reduced
motion off. Accessibility tests can enable it explicitly. Regular launches
continue to follow the platform preference.

## Elemental board rules

These confirmed rules define SquadSpeak's game. They do not claim that every
historical ICQ detail has been recovered:

- Two players use a board seven columns wide and six rows high. Each starts with
  fourteen pieces in their two home rows.
- With eight players, each edge of the 23-by-23 board has two mirrored camps.
  Seats alternate teams clockwise. Each camp has two adjacent rows of seven
  pieces. With the Core and trap in the rear, each front piece has one opening
  move toward the centre. All camps are equally far from the centre and the
  nearest opponent.
- Each player selects one immobile target and one immobile trap. The
  neutral target name is **Core** (German **Kern**). The twelve movable pieces
  begin neutral. There is no random element assignment or element quota.
- At their first encounter with another movable piece, neutral pieces choose
  fire, water or ice privately. If only one piece is neutral, only its player
  chooses. An established element remains unchanged until a tie. Choices are
  revealed together once all required players have chosen. A locked choice
  cannot be changed or exposed early.
- Players alternate moving one movable piece one square horizontally or
  vertically. No diagonal move or jump is allowed.
- Water defeats fire, fire defeats ice, and ice defeats water. The losing piece
  is removed. Equal elements require both players to choose a new element
  privately, repeating if necessary until there is a winner. The surviving
  piece retains that element on subsequent moves and encounters.
- Opposing piece roles remain hidden until combat reveals them. The surviving
  piece's revealed element remains visible. Private setup and pending choices
  must never be included in the opponent's or an uninvolved reader's snapshot.
- A trap removes an attacker and remains on its square. Capturing the opposing
  Core or eliminating their movable pieces wins the match.

Fire, water and ice have distinct shapes as well as colors. Short melting,
extinguishing and freezing effects explain outcomes while keeping the board visible. Reduced motion retains a brief visible impact and fade without travel or shaking. Artwork and
effects follow SquadSpeak's style and do not reuse ICQ assets. Pieces use detailed,
dimensional character artwork matching the avatars, with transparent silhouettes.
Concealed opponents share one neutral character with no role clues. Selection,
ownership markers and shadows are rendered separately by the app. Each viewer
sees their own pieces on blue rounded bases and opponents on red angular bases.
Setup uses the hover preview without floating cell labels or an instruction
figure. All figures must remain distinct and uncropped in compact and large windows.

A compact water → fire → ice → water icon circle explains the rules in the
information panel and identifies invitations. The playing view has no permanent
rule paragraph or element circle. In compact landscape, the board uses the full
available height with Information and Leave in the side margins. The same
element icons become the nearby choices during a fight.
An accessible description preserves the complete rule. Movement, required choices,
combat outcomes and game end have short local cues through App/Bot Sounds.
Voice mute does not mute these cues. Disabled notification sounds or zero app
volume silence them. Opening an existing game or receiving unrelated chat traffic
must not replay old sounds. Movement visibly travels between squares. Combat has a short approach, impact and
losing-figure effect before revealing the result. The local board waits for that
brief transition before another action. Transient effects are dropped while another
notification or speech is playing. Match results still play in order.
Dämmerwald plays at most one local tower sound every 1.25 seconds, even
when several towers fire together. There is no looping background music.

The local game cues mix short adapted recordings from Kenney’s
[Impact Sounds](https://kenney.nl/assets/impact-sounds),
[RPG Audio](https://kenney.nl/assets/rpg-audio) and
[Casino Audio](https://kenney.nl/assets/casino-audio) collections (CC0).

The host remains the trusted authority, as for channel chat. This feature does
not introduce a separate game service or claim protection against a modified
host inspecting its own authoritative game state.

## Research and scope

The threat preview in Nachhall takes inspiration from the announced attacks in
[Into the Breach](https://www.subsetgames.com/itb.html). Limited cargo in
[DREDGE](https://www.dredge.game/) and the changing journeys in
[80 Days](https://www.inklestudios.com/80days/) informed the choice between
banking clues at the bunker and carrying them through another sector.

[Pocket Gamer's contemporary 2008 review](https://www.pocketgamer.com/rock-paper-scissors/review/)
describes the ICQ-linked mobile edition: fourteen pieces per side, twelve armed
pieces, player-selected trap and flag bearer, single-square turns, initially
hidden enemy weapons and a new choice when equal weapons meet. It is a firsthand
review of the mobile adaptation, not an original PC rules manual.

The current [RPS Ninja developer guide](https://rpsninja.uk/landing/de) documents
a classic 7×6 board, hidden setup, persistent traps and combat disclosure.
[Helpiqo's own rules](https://helpiqo.com/en/rps-duel) explicitly specify four
pieces per element, orthogonal movement and immobile flag/trap pieces. SquadSpeak's
later confirmed neutral-first-encounter rule replaces that initial distribution. These are
modern remakes and evidence for the proposed reconstruction, not authority for
every original ICQ detail.

The exact historical turn timeout, trap behavior and post-tie weapon persistence have not
been independently established from an original PC manual. The direct two-player mode retains its original rules.

## Acceptance

Exercise participant-created invitations, voice-only disclosure, parallel games, full lobbies and
cross-channel/host attempts to join a second game. Verify private setup, invalid
or overlapping role selections, automatic readiness, legal/illegal moves, alternating
turns, neutral first encounters, one-sided choice against an established element,
all elemental outcomes, hidden tie choices, retained elements, trap and target encounters,
replayed commands and terminal outcomes through the actual UI and TLS path.
Verify Leave, view reopening, disconnect, host stop, late readers and restart.
Reject observer actions, unrelated channels, private/external chats and invalid
commands. Check compact Chat/Game and wide Hosts/Chat layouts, keyboard/touch controls, reduced
motion, actual avatar consistency, adjacent element choices, close/leave/switch/quit
confirmation and cancellation, and voice/chat remaining usable during play.

An iPhone Simulator run in portrait and landscape is sufficient for the mobile
game-interface acceptance. A physical iPhone is not required for this journey.
Use native orientation and touch input, including Chat/Game switching, computer
confirmation, setup, moves, scrollable help and cancelled/confirmed departure.

## Later candidates

These use original SquadSpeak artwork and styling, not copied game assets:

- Light trails: steer a trail and avoid walls and other trails.
- Four in a row: a compact two-player turn-based game.
- Reversi: two players capture pieces by enclosing them.
- Dots and boxes: take turns completing little squares.
- Memory pairs: a shared board with alternating turns.
- Reaction duel: react to a signal, with early presses counting as a miss.
- Drawing guesses: one player draws while others guess in a game-specific input.

Real-time games need latency, input timing and capacity qualification. Reference examples
include [Board Game Arena's Connect Four](https://en.boardgamearena.com/gamepanel?game=connectfour)
and [AirConsole's group games](https://www.airconsole.com/games/games-for-groups).
