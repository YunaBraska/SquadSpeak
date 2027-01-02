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

Invitations show the creator, game name, artwork and Join in the office and text chat.
The board starts at full width. [Chat and Hosts](voice-chat.md#office-rooms)
share a drawer or a pinned sidebar. On short screens with at least 568 pixels
of usable width, game chat moves to the side to leave room for the controls.
Rotating back restores the drawer without changing the saved desktop layout.
Switching views keeps the board, voice
connection and unsent drafts. Leave in the game header exits the game.
Open Hosts to leave the room. There is no separate game window.
The same voice avatars, speaking levels, animation preference and mute indicators
are used in chat and game. During play, speakers appear over the playing
field with their name and voice portrait. The overlay leaves the title
and controls in place and passes taps and drags through to the game.
Reading another text chat leaves the voice source unchanged.

At launch, the native channel host checks the human seats. When at least
two humans share a team, microphones stay within each team of that match.
The channel host enforces this for UDP and TLS before forwarding audio.
Other matches and listeners cannot hear or speak into a team. Substitution
and reconnect preserve the scope. Lobby, solo, opponents without human
teammates and results use the participant's current office room. Outside a
room-aware channel they use channel voice. The temporary team audience takes
precedence over room membership. Channel text remains public, radio plays in
the lobby and screen audio follows the viewer subscription. Reading another chat keeps voice in place.
Changing voice channels requires confirming departure.

An optional `teamVoice: true` in the participant snapshot enables both the team
indicator and the team chat recipient, including during Elements setup.
The host checks membership in the same match and team for each delivery.
Room chat remains the default. A draft for an expired recipient stays private. Older hosts omit it, so clients display channel voice. There are
no new audio packets or game versions. The channel host can access the audio.
Existing participants open their game instead of joining again.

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
Cancel preserves both game and voice. Confirm leaves the game. In direct
Elements a known departure, disconnect or existing transport timeout awards the other
player a win, including during setup. A lone invitation is cancelled. Unknown host
shutdown ends the game without inventing a winner. There is no additional turn timer.
Victory and defeat show both avatars, remaining pieces and captured pieces.

Games reuse authenticated encrypted channel transport and its access rules. There
is no game server, database or account. The channel host remains authoritative,
while the participant who creates a game is its owner. Secret setup and pending
choices must stay private. Clients serialize admission requests. If room membership
changes the chat key before the host acknowledges a start or join, the client
resends the pending request with the same ID. Leaving voice or disconnecting
clears it. The host rejects simultaneous participation and stale turn actions,
so neither can add a player or advance a turn twice. Direct Elements does not
resume after disconnect.

Only active games remain on the host. Results are sent once to participants and
removed from host memory. Clients retain current invitations and at most one
personal result, dismissed with its close action or when a new game starts. No game
cards enter persisted chat history. A broken connection may miss the remote result
and instead show a local disconnection outcome. No result-replay cache is added.
Late voice participants receive current open invitations. Capability negotiation
preserves baseline chat for clients without games under SS-165.

## Arcade in a voice channel

Use the arcade cabinet in the office. New gardens include one. Builders can select a floor tile and place one from **Interactive furniture**. Choosing a game invites the channel immediately. A lobby stays open until its creator starts it. In team games, the host can drag a friend to an open seat or select the friend and then the seat. Choose four seats and two teams to play together against two bots. Participants keep an **Open** card in chat while the lobby waits, including
when it fills immediately after a rematch. Others see **Join** while seats are available.
A rematch has its own invitation and match ID. Starting or cancelling the lobby removes its card.
Closing an invitation hides its office banner for that guest. A compact entry in room chat
keeps **Join** available until the lobby fills or closes. If someone else takes the last seat,
the guest sees the occupancy. A free seat makes the invitation actionable again.
Other guests are unaffected. A new lobby gets a fresh banner.
Only the creator changes seat count, team format, selectable variants or deck language.
The game shelf shows a typical time. No one needs to choose a clock. The host fixes
the actual limit at launch, after the last seat change and the objective draw.
Neon Tag and Blackout give each participant a brief objective without blocking input.
In Blackout it changes with each sector. Boards with their own opening prompt
keep it unobstructed. There is no ready button.

| Game | Standard | Larger or multi-step | Clock applies to |
| --- | ---: | ---: | --- |
| Tangletrail | 2:30 | 4:00 | Whole game |
| Neon Tag | 3:00 | 4:00 | Whole game, unless the match is decided earlier |
| Blackout | 20:00 | 30:00 | Whole operation of 10 or 15 sectors |
| Word Rescue | 1:30 | 2:00 | Each guessing round |
| Quick Sketch | 0:45 | 1:00 | Each drawing round |

More than eight seats or a non-classic variant gets the longer clock.
Neon Tag draws its variant from the eligible pool once per match. Rescue
requires at least two players on every side. A new draw may repeat a mode.
In Blackout the host draws a sequence of objectives, not a single variant.
Earlier clients can still create an invitation with a supported explicit
duration or variant. A lobby cannot change the duration or the Neon Tag
objective. Other games keep their own victory conditions.
Reducing capacity cannot remove people. In Neon Tag the selected format
survives a resize, including a temporary reduction to two seats. When the
lobby grows, both players see the original choice of squads or free for all.
Leaving as the creator cancels the lobby. The launch action fills vacancies with named
bots prefixed with `#`. Bots occupy game seats only. The host derives a
cautious, bold or flexible style and one of three skill levels from the match
seed and seat. These influence decisions, such as placement and timing,
without extra resources or damage. Substitutes use the same seat profile.
A bot inherits its seat’s information and action limits. For example, a substitute
can deduce a safe chest from its own lantern, while an Elements ally can defend
a teammate’s exposed position without knowing which piece hides the core.
No bot settings are sent to participants. Hosts use the same seeded shuffle
across C++ standard libraries. Tangletrail and Grenzlande round moving
positions to 1/65536 of a board unit to limit steering drift across math
libraries. The host still resolves every move and sends each player their view.

A missing Arcade player becomes a bot
while another person remains and the channel host is available. The first
remaining person manages the rematch. A temporary disconnect reserves
the seat for the same authenticated voice identity. On return, that player
takes over the current position, including the bot’s actions. The host
sends the complete view for that player and restarts the delta baseline.
Choosing Leave waives the reservation. If the last person disconnects
unexpectedly, the channel host suspends the match in memory for 60 seconds.
The channel host can stop an individual suspended match under Hosting.
Returning to play removes that action. Expiry discards only that match.
Stopping or restarting the channel host clears all matches. There is no host migration.

Select **ⓘ** beside the game title in the lobby or during play for an illustrated
guide in the app language. Longer guides show the goal and first steps together.
Select **More** for advanced rules. Tap a card in Schatzschlaf or a piece in Elements to
see its effect. On the Elements practice board, select the glowing fighter and
pick a dot to move or the crossed swords to attack. Choose Water, Fire or Ice
to try each matchup. Arrow keys move focus and Enter selects a square.
These examples stay on the device. The match clock keeps running.

In builds with radio the room owner can open Radio from the game header. Closing it returns
to the same match. Stars are stored locally per hosted channel and put matching
stations first in the browser, playback order and desktop shortcuts. Creating
a game in someone else's channel does not grant control of its radio.

Seats count humans and bots. One human can start alone when bots fill the remaining
places. The picker shows the minimum and maximum. The lobby offers valid team sizes.

| Game | Seats | Rules |
| --- | --- | --- |
| Wolkenwacht | 2 to 16, even | Two teams, one castle and two lanes each. Deploy four units privately. The fourth placement locks the formation. Combat then resolves automatically. Each wave starts with four new choices. The first castle to fall loses. Simultaneous falls are a draw. |
| Inselreiche | 2 to 8 | Tap a source and a destination to set an automatic route. Tap the route to remove it. Win by holding every island with no enemy ships left. |
| Dämmerwald | 2 to 12 | One to four teams. One star, separate lives. Survivors visit each active team once, clockwise. A successful tower earns gold for its team. Cooperative play continues until the crystal falls. |
| Schatzschlaf | 2 to 10 | Choose three of six cards over the table. Tap a selection again to undo it. The third pick deals the hand automatically. Hide a trap and open chests. Cards persist across rounds. The last survivor wins. |
| Tangletrail | 2 to 16 | Steer with a pointer or arrow keys or WASD. Score the most points before time runs out. The results highlight longest trail and fewest collisions. |
| Neon Tag | 2 to 16 | Squads or free for all. Move with WASD or the touch pad, turn with the pointer and click to pulse. Collect cells and repair nearby allies. |
| Blackout | 2 to 16 | One squad. Follow the objective, use squad abilities, and reach extraction together. |
| Elements | 2, 4 or 8 | The same fourteen pieces and hidden roles per player. Larger games use two teams. Eliminating a player removes their pieces. |
| Reliktjagd | 2, 4, 6, 8 | Duel or play in pairs. Bring two relics to your team's camp. Extra steps and transformations cost mana. |
| Wortrettung | 2 to 16 | Choose a word for another player to guess. Roles rotate each round. |
| Kritzelblitz | 2 to 16 | Draw while the other players guess. Hints gradually lower the score. |
| Sturmbrücke | 2 to 12, even | Two equal teams. Drag a unit onto one of three bridges or select it and tap the bridge. Hold any of the three middle islands to score. The golden bridge counts double and changes every 15 seconds. First team to 60 wins. |
| Nachhall | 2 to 4 | Complete the expedition objective, bank three clues, solve a panel and decide where to send the last power. Everyone shares the outcome. |
| Grenzlande | 2 to 12, even | Two equal teams. Protect your castle and destroy every opposing castle. Each player owns one village. Team members share vision. |
| Funkenhain | 2 to 8 | Connect routes, enclose land and reclaim guards. Highest score wins. |
| Nebelkonvoi | 2 to 12, even | Two equal teams plot simultaneous orders. Sink the opposing fleet. A mutual sinking is a draw. |

**Nebelkonvoi** uses one chart with two banks and a strait. Each captain
commands a 9×9 sector. Opposite seats have rotated coasts and independent
deployments. The grid aligns along shared water. Landscape and portrait
layouts rearrange sectors without changing their identifiers or coordinates.
Select a ship to move or rotate it and assign a sonar, shield or decoy
module. Duplicate modules are allowed. The long hull carries three uses
and the two shorter ones carry two each. A sunk ship loses any unused
charges. Any surviving ship can fire. Hold a sector to enlarge it without
placing an order. Tap the captain's name to toggle the sector view.
The order strip selects one action at a time. Hover or press to preview
the target coordinate and affected cells. A crossed circle indicates an
invalid target. A short tap on a valid target commits the order on release.
Dragging cancels the preview. Switching actions on the same side keeps
the current zoom. Tab focuses an eligible sector. Use arrow keys to aim,
Home to centre, Enter or Space to act and Escape to clear the preview.
The host resolves orders together. Clients play the salvo once, even
when a chat message refreshes the board. The status line follows the
current shot and hides enemy origins. At impact it shows the result.
Points linger over the hit while the next projectile flies.
Module charges disappear when the ship sinks on screen.
The client reuses flight effects once the wake has faded. A larger volley
reserves more time before the next order. When both fleets sink together
in a duel, both captains share the same place even if their scores differ.

- Fire targets one unexplored cell of any living opponent, across the map
  if desired. One shot can remove at most one section. An amber miss means
  at least one intact section is immediately north, south, east or west
  within that sector. A cold miss also clears these neighbours. The hint
  disappears when the last adjacent section is hit.
- One scan per team can be active at a time,
  from the order through the following volley. It counts intact sections
  and decoys on a five-cell cross. A teammate firing inside that cross
  can use the fix once to correct a miss to an unreserved contact. A direct
  hit in the cross also uses the fix. A miss leaves the fix available if
  all contacts are already targeted. Shield and decoy interception still
  apply. The operator cannot guide their own shot. While an empty scan
  is active, automatic fire skips the entire cross even when nearby hits
  would otherwise make it an attractive target.
- Place a shield on allied
  water to intercept the first salvo aimed inside 3×3. A decoy requires empty
  unexplored allied water and attracts the first salvo aimed inside 5×5.
  Devices stay until triggered. The oldest applicable device fires first.
  Bots prefer decoy sites covering the most intact sections of their own
  ships. A wreck alone is never a reason to spend a charge.

The host accepts one order per living seat and resolves them together.
With multiple humans, deployment defaults after 60 seconds and a missing
order becomes a bot choice after 35 seconds. Everyone can play sooner.
Solo play waits for the human. Damage is simultaneous. Each hit earns two
points, sinking adds one, an assisted hit earns the spotter one and a save
earns two. Winning depends on surviving as a team.

Only allies receive deployments, pending targets, devices and sonar readings.
A crossfire hit adds the spotter seat to the allied shot. It lets the crew
see both contributors at impact. Incoming shots never carry the spotter.
Incoming shells omit both launcher and origin (both fields are −1), sorted
by destination so the rotating seat priority cannot identify the shooter.
During playback only, the defending crew can receive `covers` entries
`[local shot index, defending seat, buoy cell]`. The animation starts at
the consumed buoy and credits the captain who placed it. Without this
information the interception comes from mist and credits no individual.
Clients animate incoming fire from the strait. The opponent's hit statistics
and points are hidden until the results table. Team views resume on
reconnect, using the same snapshots and deltas as the other Arcade games.

Funkenhain uses the shared lobby, seeded bots, camera, results and rematch.
Each player starts at a castle. Pick one of three tiles. A plus marks
a fit. Tap a curved arrow to turn the tile to fit. Gold traces the selected
district. Bright strokes mark open edges, including those on distant tiles. A star shows the district
value. The score strip highlights the leaders, and the check mark shows
points awarded immediately. Compare **Keep guard** with the available
features. An hourglass marks the current end value of an open claim.
A lock means that feature cannot take a guard. You can only
place a guard on the tile you are playing. Tapping an old tile shows
its value and leaders. You can still claim an unoccupied open district
by connecting a new tile and placing your guard on the new part.
An arrow shows returning guards. Tapping the same square keeps the preview.
To cancel, tap the selected hand tile or press Escape. Only the check mark
sends the move to the host. The score, sound and turn marker change together
when the tile lands. The landing remains visible with reduced interface
motion. A reconnect that skips moves restores the board directly.

- Match every touching edge. Land meets land. Roads and rivers only meet
  their own kind or a castle gate. A single exit represents a terminus.
  Routes cannot leave the board or force a road and a river into one gap.
- Each seat starts with five guards. Choose a free feature or the empty
  symbol to keep a guard. A road and its village are separate features,
  as are a river and its farmland. A new connection can join occupied
  districts. The most guards win. Tied leaders each score the full value.
- Routes close when all exits connect. Land closes when no adjacent
  unoccupied square remains. Closing returns all guards, even on another
  player's turn. Closed routes give one point per tile. Closed land gives
  two. A castle is a terminus worth zero.
- Open areas score only on the last move. Each tile is then worth one
  point. The final standings separate points already won from points
  awarded for still open areas. Both are derived from the same placements.
- With at most two guards left, the arrow suggests a useful move when
  possible. It fills an open edge or caps a route and spends no guard.

Tap an occupied tile to inspect the separate features, owners, open edges,
tile score and district total in place of the hand. Selecting a clipped
tile reveals it before confirmation.
The optional overlay traces boundaries and route centres. Ties split the
line between leaders. Clients derive outlines and legal rotations locally.
Bots weigh connections to their guarded features, completion, potential
end scores and remaining guards. On their own final turn they maximise the
margin over their strongest rival instead of keeping guards in reserve.
Joining an unrelated feature earns no automatic connection bonus.
The season stays fixed throughout the match.
Lighting, reflections, weather and placement highlights are drawn locally.

The camera follows the growing footprint within a 17 × 17 grid. There are
48, 48, 72, 72, 95, 96, 119 or 120 moves for one through eight seats. Every
seat gets the same number of turns. The highest total wins. Tied leaders
end in a draw. The results show total, current territory and banked points.
A new cell records position, type, exits, seat and the one guard choice.
The ordered moves derive territory ownership and the remaining guards
locally. An existing cell never changes on the wire. Reconnecting clients receive a complete board and roster.

Grenzlande uses the same lobby and vacancy rules as Sturmbrücke. Choose an
even capacity from two to twelve. For example, five people in six seats start
three against three with one bot.

In Grenzlande, tap an empty grass tile within five cells of your castle
to build. Tap a damaged building to repair it with wood. Each building
handles one active job at a time. The castle trains workers and improves deliveries.
A normal delivery provides seven gold or wood. A barracks costs 50 gold
and 50 wood and takes 12 seconds. A sawmill costs 45 of each and takes
9.6 seconds. With 60 gold and 50 wood at the start, building either first
delays the other. The same prices and order durations apply to bots.

| Training | Gold | Wood | Base seconds |
|---|---:|---:|---:|
| Worker | 28 | 0 | 7.2 |
| Soldier | 42 | 0 | 8.8 |
| Archer | 35 | 4 | 9.6 |
| Knight | 56 | 8 | 10.8 |

Each village starts with two miners and two woodcutters. Select a worker
or the worker control, then tap the gold mine or the forest to move one
worker to that resource. Selecting a resource first also offers a +1 action.
Workers choose their routes and deliver automatically. Workers, troops
and units in training share nine spaces
per village. A completed mill adds four spaces, or six with research.
Two researched mills and two completed keeps bring the village to 61 people,
including at most eight workers. Each keep provides 20 spaces. The limits
per village are two mills, three guard towers, two keeps, ten wall segments
and one of each other building, including the castle. Construction
reserves a slot immediately. Destruction or sale frees that slot. Sell a
completed idle building other than the castle for 75% of each construction
resource, rounded down separately. A mill must still support the current
population including trainees after the sale. Completed research stays.

- Worker distribution shows each resource's current output for a full
  five-second cycle. Tap the active source for remaining loads and the value
  per worker. The host derives this private forecast from the same supply
  routes as deliveries. Blockades, exhaustion, the statue and a full store
  can change the next payment.
- Sawmill research equips the village with skiffs. A direct land order still
  uses the bridges. Order a group to surveyed water, or choose water as a
  waypoint and the opposite bank as the destination. Troops launch and
  disembark automatically and move more slowly afloat. They keep their
  usual attack, sight and health rules. This lets archers cover a landing
  while the main force pins a bridge. A rival can intercept the crossing.
  The existing move command carries both legs. Boat art is derived locally
  from terrain. No additional unit, resource or lobby mode is required.
- A visible enemy within 1.25 tiles of a supply line cuts its base delivery
  to two. Tap the active source to divert to another safe deposit or assign
  one available fighter to guard it. The statue bonus remains independent.
  An exhausted source automatically switches to another deposit if possible.
- After castle research, a scout within three tiles can establish a keep
  outside the other building zones. A keep supplies nearby deposits and
  adds two per delivery. An intact finished keep takes over after the castle
  falls. Only the loss of the last stronghold eliminates the village.
- Tap a wall's end tile or drag from the start to build a straight line.
  The entire line must be legal and affordable. Allies pass through gates.
  A completed wall between an archer and a nearby defender absorbs three
  damage from the arrow. Catapults can fire over it. Aim at a visible
  building to prioritize it over other structures.
- Training buildings take up to three orders, including the active one.
  Each reserves its cost and population immediately. Cancel the last
  waiting order to get its cost back. The active order always continues.
- Use the flag on a military building to send new recruits to a known
  land cell. Tap the flagged cell or building again in flag mode to reset.
  Only the owner sees the queue and flag.
- Barracks train soldiers and, after a sawmill is built, archers. Research
  archery at the sawmill. A completed sawmill beside a forest, including
  diagonally, becomes the wood drop-off and adds two wood per delivery.
  Stables train knights.
- A mage tower trains mages with area damage and healers who aid nearby
  allies. A forge improves attack and armour and unlocks the workshop.
  Its catapults prioritize buildings. Guard towers fire automatically.
- Research applies across the village. Each training or construction order
  needs its prerequisite building to be standing and complete when issued.
  Research milestones one, three and five each offer two of six specialities.
  Each side sees the same seeded pairs. The choice is private. Soldiers resist
  arrows, knights counter archers and siege engines, archers gain reach,
  mages cover more ground, healers work faster and catapults break
  fortifications faster.

Tap an individual fighter, or select a troop type or the whole army.
Tap the map or minimap to give a destination. Units find river crossings
and fight automatically. Order a move away from a fight to withdraw.
Use the flag to route through a waypoint, the shield to hold a screen, or
the castle to withdraw. The surviving team wins
regardless of individual points. Results include deliveries, buildings
completed and enemies defeated.

Tap the statue icon to centre the map or send selected troops to its
clearing. A single ring shows capture progress until both teams enter
the radius of 2.2 tiles. It then splits by relative strength. The statue
keeps its owner's colour and the flag identifies control. Armies, flags and
health bars use team colours. A dot identifies the player. A gold rim
marks your own troops.

Each living troop contributes 50 points for presence and up to 50 more
in proportion to its remaining health. A full-strength knight and a
full-strength archer count equally. Equal forces freeze control. The
stronger team first neutralises opposing control at double speed, then
starts capturing from zero. A neutral statue needs 4,000 points. Each
200 ms tick adds the difference in strength, limited to 25 to 160 points
for a nonzero lead. One healthy troop alone takes eight seconds. Even
a large force needs five seconds. Empty ground loses 100 points per tick.

The owner earns one extra gold and one extra wood per village delivery
only while it holds the advantage. A tie, withdrawal or opposing advantage
suspends the bonus immediately. A partial takeover cannot earn a bonus.

The private match seed picks an east-west or north-south valley, or one
of two diagonal fronts. Each opponent starts a half turn away with the
same terrain, supply distances and crossings. Two, four, six and eight
seats use square maps of 39, 41, 47 and 53 tiles per side. Ten and twelve
seats use 59 and 69. The seed varies ridges, woodland and river islands.
Four bridges
lead to dry ground around the statue. Two flank bridges bypass it.
Automatic raids keep one allied guard at the statue, unless the castle
itself needs defending. Every twelve seconds an idle scout can replace
a missing guard or support one outmatched defender. Explicit movement
orders include the guard.
Humans and bots use the same routes. The host plans once per group order
and reuses routes to castles while the terrain stays fixed. Routes stay on
the host.

Clients draw banks from revealed cells and use the public match ID for
decorative details. Workers follow the same curves as the local supply roads.
The host sends deliveries and job countdown changes in whole seconds,
without worker animation frames. Castle locations are public.
Explored terrain stays known, but units and buildings outside team vision
are omitted. A client recalls up to eight lost contacts for eight seconds.
Revealing the cell again clears the mark. The host sends no contact history.
Only the owner sees training, research, blocked supplies and movement orders.
The location, owner and capture progress of the statue are public.
Only teams with sight of the contested statue get the strength ratio. Hits
carry the two visible cells and attack type. The client draws trajectories,
weapon effects, figures, light and weather locally.
When an owned building falls, that player's view can also include one
lost building cell (`lost`) for this update. It does not expose an unseen
attacker. A sale or loss of vision never raises an attack alert. Accepted
player orders clear the previous volley so it cannot play a second time.

In Schatzschlaf, hold a card to read it and release without playing it.
A tap plays it immediately. For a targeted card,
choose a highlighted chest to complete the action or tap the card again
to deselect it. Cards are optional. An opened chest stays visible and cannot be opened
again. Once every remaining chest is trapped or open, the table clears
with an animation. The next deal starts with six chests plus two per
survivor. Players and bots place traps independently, so their choices
may overlap. After a refill each survivor has the same chance to start.
Compass points to the half with fewer traps and highlights its unknown
chests. Lantern counts traps in the two neighbouring positions. Both
clues remain private and update after the first opening of a double turn.
Bluff puts a public marker on a closed chest without revealing its
contents. Seal locks a chest until
your next turn. Trade offers the next player a blind card swap. If either
side would have nothing to swap, only the cardholder gets a disabled
action. The last lethal hit locks the rankings before the dragon finishes
its attack, so a connection loss during that animation cannot transfer
the win to a substitute. Bribe
costs one treasure and makes the next player open a chest before you.
Ghost Whisper enters the draft only after an elimination. The last
eliminated player may suggest a chest privately without delaying play.

Tangletrail keeps the 900 × 510 field and 12 to 16 pickups for two to four
players. From five seats onward the field grows with each seat. At 16 seats
it measures 1350 × 780 and holds 24 pickups. The host tries to keep new
pickups clear of other pickups and heads. Only shields and magnets glow.
Steering, collisions, territory and paths all use the same arena dimensions.
Bots check the space to turn behind a pickup before chasing it. On an
unshielded collision, long snakes shed half of their growth beyond the
starting size if this frees more space than the usual quarter. Scores
and personal length records survive.

Tangletrail defaults to Classic. The host can choose one other mode in
the lobby. In Loop hunt, close a loop around fruit. Territory scores the
squares you still control. Bots weigh cells along safe routes and bold
bots favour capturing enemy squares. Shedding turns part of your tail into temporary
obstacles. In Territory and Relay fruit extends the tail without awarding points.

In Relay the carrier scores one point per full second of uninterrupted
possession, including a second completed at the instant of a handoff.
After a pickup the lock counts down for 2.5 seconds, then the flag signals
that another player can take the baton. The optional `grip` field counts
remaining half seconds from five to zero in the existing game state. Four
or more players compete in teams. A pass to a teammate earns the previous
carrier three extra points. Both the live rank and the results use team
totals, with each player's own points shown in the table. On each team
only the closest eligible bot targets the baton. Other bots collect
pickups and can take over as the carrier moves. Rival bots can cut
across the wrapping edges to intercept a straight run. Turning
changes their predicted meeting point. All runners have the same speed.
The whole arena steers your runner, even when the pointer crosses
another portrait. In a crowd the carrier and your name get priority.

In Bounty, follow the leader to collect their
trail markers. Symbiosis links two snakes temporarily so they steer and
share points together. All heads advance at the same speed. The nearest
head claims a contested fruit, trail marker, baton or territory cell.
Equal distances leave the reward unclaimed or the cell neutral. Collisions
are evaluated before any body is shortened.

In Wolkenwacht, place a giant ahead of another unit to intercept part of
its first incoming hit. Three sprouts on one lane form a swarm.
During deployment a shield marks cover and a double arrow marks the swarm.
During combat the host includes a pair of unit indices only on a tick when
a giant actually absorbs damage. Clients animate the pair together.
The host chooses one condition for the whole match. Wind accelerates one lane for both teams. Frost increases unit health,
sunshine helps sprouts and clouds help front-line giants. Bots can respond
to a breach in the previous wave without seeing opponents' current orders.
The rook counts the player's damage to the opposing castle. The crossed
swords count defeated units. A fighter that reaches a gate and scores
finishes its advance there, including on the last tick of a wave.
Hits vary with the match seed, tick and attacker. Repeating a formation
does not end a match. A castle must fall. If both fall together, the game
ends in a draw.

Blackout and Neon Tag share first-person movement and projection. Move
the mouse toward a side of the arena to keep turning. Move back into
the centre or press Escape to stop. Passing teammates fade at close range
so they cannot block the sight. Opponents remain visible at the same range.
The renderer keeps wall materials and lighting stable under frame pressure.

Blackout starts each sector with the squad in the insertion bay. Bots
wait for a player to leave the bay or hit a sentry. Losing the last
connection pauses the match as in other Arcade games. Once the squad
moves out, alternating sentries approach the hub along the walkable paths.
They stop short of the bay. The others guard the outer objectives.
The host generates a separate deck 27 to 41 cells wide with staggered airlocks.
Each pair starts on its own arc around the reactor, facing the route to its first cache.
The first step is clear even with all 16 seats occupied.
Colored thresholds around the reactor lead to the northern cold vaults,
southern repair presses, western garden and eastern switchyard. The cold
aisles bend and the presses have T-shaped footprints. Starting at four
seats, the wider side halls also have a planter and switchgear for cover.
Turbines and presses use the shared scene clock while visible. Their moving
parts are local decorations. The host map defines cover and passage.
The outer service loop lets scouts flank sentries or reach a fallen teammate
without crossing the cargo ramp. The outer contours, ramps, cover and side
passages vary with the seed. Each sector has 4 to 11 stations. The host draws
one assignment per sector, using each of six once before allowing repeats.
After that, consecutive sectors still have different assignments.

| Assignment | After disabling a sentry |
| --- | --- |
| Rescue | Collect the cores and carry a survivor to extraction. |
| Defence | Collect the cores and hold a point against reinforcements for 20 seconds. |
| Rescue and defence | Pick up the survivor, defend the point, then extract. |
| Triangulation | Collect the cores in the order marked on the map. |
| Sabotage | A destroyed or hacked sentry counts immediately. No pickup required. |
| Delivery | Collect the cores and carry a parcel from the pickup to the marked drop zone. |

Approach a survivor or parcel to pick it up. If the carrier falls, a partner
can take over where they fell. The hold resumes with the previous progress
when the squad returns. Defence favours junctions with several approaches.
Every four seconds of the hold, reinforcements can enter out of sight and
move towards the point. Cover the approaches to deny them an entry.
The hold allows one reinforcement at a time for squads of 2–7, two for
8–15 and three for 16. A hacked or disabled attacker still occupies a
slot. Hunters responding to noise can arrive separately.

A separate gold cache is optional and awards ten points to its collector
once per sector. Each scout can carry eight shots.
Ammunition does not regenerate on a timer or when entering a new sector.
Visit the cyan crates (seven seconds to replenish) or use a supplier.
Everyone must be alive and within three cells of the exit with a clear line
of sight before time runs out. The host sets the optional `atExit` flag
for scouts who have reached the extraction point on their return route.
The waypoint leads to the current objective. The last extraction wins.
Earlier extractions generate a new deck from the match seed. The mission
clock, specialist selection, cooldowns and scores carry over.
A downed scout takes priority for nearby partners, the nearest rescuer
and the nearest available bot. Follow the distress signal and press R or
tap the repair control. Both games use the same repair action.

In the Blackout lobby each member can change their own specialist. Seats
start with a role, and duplicates are allowed. Bots fill underrepresented
roles first. The role follows the player
through launch and reconnect. Use F or the highlighted ability beside the
repair control. The host checks the same targets for the button, human
actions and bot actions. Only successful uses start a 15-second cooldown.

| Specialist | Ability |
| --- | --- |
| Medic | Revive a visible downed partner up to six cells away. |
| Hacker | Turn the closest visible sentry within eight cells into an ally for ten seconds, clearing any EMP. Recover its core while it is under control. |
| Scout | Reveal active sentries through walls for the whole squad for ten seconds. |
| Guard | Place a stationary shield for ten seconds. Sentry shots cannot damage partners within three cells. |
| Saboteur | Interrupt and disable hostile sentries within six cells for eight seconds. |
| Supplier | Refill energy and restore the repair action for visible partners and yourself within four cells. |

Blackout requires `arcade.evac.4`. Other games keep their own revisions.
The contract tuple carries the sector and count, phase, hold ticks and goal,
carrier, assignment and survivor or parcel coordinates. The host sends
`side` as [x, y, available, points] and `supply` as a list of [x, y, refill ticks].
A zero refill time means that the crate can be used.
Lobby selections and ability uses
travel as game actions. The host sends the viewer's readiness and remaining
cooldown, team scan, shield locations and sentry effects in game updates.
The original repair action remains available to every specialist.

Every sector starts with one marked sentry on the newly generated map.
A player must sneak up to it, shoot it down or hack it and collect the core
before control expires. EMP buys time for a quiet approach. The optional
`keySite` points to the first station while it is armed and hostile. The
ordinary objective and bearing guide clients without the marker as well.
Computer teammates can cover other approaches and rescue casualties.
They cannot clear the marked sentry, even through a hacked turret. A
disconnected seat follows the same restriction until the player returns.
An active rescue takes precedence over the route to the marked sentry.

Hold Shift, tap the footprints or move the stick no further than halfway to
avoid detection from three to eight cells away. Inside three cells a sentry
can still see a quiet scout. Firing exposes the shooter for 2.5 seconds.
A single damaging shot leaves the two-second charge running while the
sentry still has armour. Break sight, disable the sentry or destroy it
before it fires. Switching targets also resets the charge. Only the
targeted scout receives the optional `alarm`
station index in their view. If several sentries aim at one scout, the
indicator shows the one closest to firing.

A scout who closes to 1.45 cells in sight, quietly and without recent
gunfire, can disarm a sentry before it fires. All normal pickup, sequence
and sabotage rules still apply. The last walk sample sets the stance.
A stationary scout can signal the same intent with `quiet: true` on a
zero-length walk. Bots cover a quiet approach outside the detection radius
until they need to interrupt a lock or rescue a teammate.

Each tick with gunfire adds 12 to squad noise, including missed shots.
Incoming fire takes precedence and adds 18 instead. The second and last thirds
of the operation add 25% and 50% respectively, rounded down. Securing the
optional cache removes up to 32 noise immediately and halves subsequent
noise for the whole squad in this sector. Hunters already in pursuit stay
active. When hunters are present, an armed support bot can move up to
cover a revived partner before the shield drops. The optional `noise`
meter caps at 100 and falls by two per tick after 2.5 seconds of silence.
Crossing 32, 64 or 96 calls in hunters if there is a blind approach at
least five cells from every standing scout. Each new high-water mark
unlocks a wave of one drone for 2–7 players, two for 8–15 or three for 16.
Defeated drones count against this sector budget.
Surviving hunters follow the last audible incident using one shared route
field. On arrival they check branches of that field for two cells in the
first sector and up to three later on, then return to the last sound and
stop. Fresh noise redirects the search. An amber scanner shows patrol
movement. A lock on the local scout adds a charge arc to the radar.
Hunters still need a clear shot and use the same warning as sentries.
EMP interrupts pursuit. Hacking turns a drone against other machines for
ten seconds, then shuts it down. Hunters never count as mission cores.

The host omits `drones` when none are active. Each row contains x, y,
armour, charge visible only to the target, EMP ticks and hack ticks.
All routes and wave budgets stay on the host.

In Neon Tag, the pink prism marks the central lane. The planet is north,
the firebird south, the blossom trees west and the blue spires east.
Both games project their landmarks from the host map. The scenery needs no
extra network messages and occupies no additional walkable cells.

The two games share a pilot rig and weapon timeline. Travel distance drives
the stride. Only visible joints interpolate, while aiming and cover use the
current game positions. Weapon recoil is local. Only a higher hit count from
the host produces the hit marker and contact sound. An incoming hit uses the
existing coarse bearing for stereo direction. These effects do not require
new event messages or a game revision.

In classic Neon Tag, squads start together and duelists have cover between
their starting positions. The last surviving squad wins. Otherwise the team
with the most points among surviving squads wins at the time limit or
when a squad reaches its score target. A classic one-on-one duel gives
each pilot four, five or six lives for a two, three or four minute match.
The respective targets are 16, 20 and 24. This leaves time to contest
energy cells and try another route after a lost exchange. Larger classic
matches grant the same lives per pilot. The target is six points per seat
up to a maximum of 64. A hit scores one point, with
one more for taking a life. In objective modes with at most two pilots
per team on average, everyone gets one life per minute of the time limit.
Larger squads start with two lives per pilot. The optional `maxLives` field keeps the HUD in sync on
rejoin. Its absence means two lives.
Tied leaders draw. Bots use the same weapon cooldown, cells and repairs as people.
Starting positions face an open lane and have a reachable energy cell.
The same line of sight and range of just under 25 cells apply to spotting
and firing. Bots wait out a target's hit flash before shooting again.
A bot following a marker or a friendly carrier can return fire while
strafing towards its assignment. It still needs its own clear line of
sight, time to aim and ammunition.
The host prefers unoccupied pads away from the last fight,
especially those screened from opponents by walls. Losing a life clears
old live radar contacts. Other squads must spot the pilot again.
The local radar rotates with the pilot within a 12-cell radius.
The expanded map keeps north up.
Distant squadmates and live sightings stay on the rim. A lost contact
fades at its last reported position for up to five seconds. The nearby
view highlights the nearest refill when energy is at two or less and
the nearest health pickup when damaged. Tap the radar or its objective
strip to toggle the full arena and all public pickups. Both views use
the same squad reports, including while spectating.
A depleted cell recharges in place. The left touch pad moves while a
second contact aims or fires. Releasing an aim drag does not fire.
Only the victim's view includes an optional eight-way incoming bearing
during the hit flash. It is calculated before respawn and contains neither
the shooter's identity nor their position. The indicator turns with the
view until a life is lost, then keeps the bearing at impact. A pulse needs
both a line of sight to the target and a clear path along the aim ray.
Respawning clears the old sighting before any view can reveal the new
position. The optional `wards` list names only visible pilots under temporary
spawn protection. The shield beside the hearts also outlines the aim point while
protected. The centre dot stays visible as the weapon returns to its normal sight.
For people and bots, protection ends after 20 ticks (two seconds) or when
the host accepts their first shot, even on a miss. Movement, aiming and
rejected shots leave the protection intact. A revived pilot must aim again.
The reticle confirms your own hits. When a visible opponent loses a life,
hearts briefly show the remaining lives at the last place you saw that
pilot. A teammate can cause that loss. The cue never follows a hidden respawn.
The optional `repair` seat is visible to the acting pilot only. It points to
the weakest reachable squadmate (including yourself) when repair is ready.
The host checks current cover, range and shield levels again on use.
Bots disregard protected targets and move on from an empty last sighting.
In Core, a fresh sighting of the carrier takes priority over nearer opponents
only inside the bot's own firing cone and range.

In Quick Sketch, each bot compares the visible strokes against its vocabulary
after an individual, repeatable reaction delay. Several bots can respond to
the same drawing at once.

In Inselreiche, a fortress shows its defenders and up to three shield
points. Landings remove defenders first, then shields. An occupied
fortress recovers one shield point per production cycle. Harbors speed up
departures, shipyards produce more units and lighthouses open longer routes. Trade
supports connected friendly ports. Volcanoes stop producing at high tide.
Reefs, currents and the center whirlpool change travel time. A closed
route resumes automatically when the tide reopens it. Opposite inner ports
match in type and defenders. All neutral coastal ports start equally defended.
Travel times use a circular map. The shape of the screen does not affect
the cost of a crossing. Bots account for incoming fleets when choosing a
target and can redirect supplies from a safe port to a contested front.
The thin route arrow shows where ships sail. Mirrored lighthouse crossings
in a duel have equal travel times for equal garrisons. The two water levels
show the current tide and the next one, separated by the countdown.
Holding one of your routes highlights its endpoints. Release on that route
to remove it. Moving off the route cancels the gesture without an order.

If a captain disconnects while holding every island, the remaining enemy
fleet still plays out. The captain keeps credit if no island is lost.
A recapture or choosing Leave ends that claim. A connected player can
still start the rematch.

Sturmbrücke starts with the first deployment. Each player spends their own
energy. Sprouts counter foxes, foxes counter giants and giants counter sprouts.
On neutral ground without support the counter survives a one-on-one duel.
Damage rolls can favour the counter but cannot erase its advantage.
Terrain, armour and support from connected islands can alter that outcome.
Each side can queue five units per bridge. Only the leading units fight or
claim points. Tied simultaneous strikes can remove both leaders.
Each defeated leader falls away from its side of the deck while the next
fighter advances. The departing pose cannot fight or claim the island.

Players can spread their forces across bridges without a personal unit cap.
The player sees their own remaining supply discount until they use it.
At launch, the same pair of neighbouring approaches crosses at both castles.
One or both pairs of neighbouring islands have a transverse bridge (↔).
Each uncontested island adds one damage to its team's strikes on each
connected island. Both teams resolve support from the same start-of-tick
positions. Dragging over a gate highlights its destination. Tapping the
island directly selects the same route. Dropping outside a route cancels
the order without spending energy. Gates change the path, never the time
needed for the same unit to reach its destination. Matching the terrain
adds two movement steps per tick and one damage per strike. Holding a
platform unlocks a supply choice. The forecast shows which platform turns
gold next. Bots weigh travel time against the next rotation.

An enemy on a connected island halves normal scoring (½). Gold always
scores double (×2). Team standings use the final counters from the host.
Individual contributions round down separately and can add up to less
than the team total.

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
so the same seat does not always miss out on short expeditions. Companions
try to keep the mission site and its required role available. Only people
can invite a companion. Bots skip optional detours that would cost the group
an available encounter or its last two rations. The mission, archive and
required relays still take priority. After a disconnect,
the remaining people still get help from the crew at the end of their turns.
On the map, the crew travels together. Cover and the arrival sound follow
the last step. Reduced motion preserves the journey and simplifies the flash.

A scout visiting the depot secures a ration on each of the next two
crossings. A medic answering SOS restores one health on both crossings.
Using the technician at a required relay lights the next two sectors
and absorbs one damage at each archive.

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

With Radio code selected, the operator enters four symbols. Other human
seats see disjoint parts of the sequence and can describe them in voice.
The host redistributes hints after a disconnect. A single human receives
the entire sequence. The public scenery seed cannot derive this code.

Then compare the three recordings. Two matching waveforms point to one
system and one is interference. The next human chooses one of three
actions drawn from ventilation, radio, lab and rail. A correct choice
reveals the discovery. At least one rescue, one room and four remaining
hearts unlock the full homecoming. A wrong choice or zero health ends the
expedition in defeat. Shared decisions pass to the next connected human.

The shared result and personal rankings are separate. A retained clue
earns its finder three points. Discarding it removes that credit, even
when a teammate drops it. The first two rescues per player earn two each
and the first three required relays earn one each. Every room built and
the solved panel count as repairs worth two each. Completing the assigned
task earns a one-time two-point bonus for the person responsible. For
water this is the finder of the first deposited crate. The table shows
uncapped activity counts, highlights column leaders and shares tied ranks.

In Dämmerwald, Wolkenwacht, Sturmbrücke, Inselreiche, Grenzlande, Schatzschlaf, Reliktjagd, Funkenhain, Nebelkonvoi and Elements, pinch or use the mouse
wheel to zoom at the pointer. Drag the enlarged board to pan. The magnifier
in the header switches to a close view and the frame fits the whole board.
In Inselreiche, tap a home port and a marked destination or drag from the
port. The destination lights up before release. Drop on open water to
cancel. Tap the route or select its source and tap the destination marked
× to remove it. Start a pan on open water. With a keyboard, use Tab to
choose a harbour and Enter or Space to select it. Focus returns to the
source after adding or removing a route.

In Inselreiche, Nebelkonvoi, Schatzschlaf and Funkenhain the camera brings
the whole focused port, target cell, chest or tile into view when zoomed
in. Camera changes stay on the device. When switching between matches,
the new board reads its first frame and camera target directly from the
incoming match, even if the screen dimensions stay unchanged.

In Dämmerwald the arrows at each screen edge count enemies beyond it.
Tap an arrow to see the group. A red exclamation mark warns that a unit
is about to reach your crystal. Tap it to centre the crystal. In Grenzlande
a similar warning locates an attack on your village, prioritising the
castle. Both actions keep the zoom and the current order. With reduced
motion on, the camera moves immediately.
On compact Elements boards, setup starts at your camp. Use the frame to
see the full board. A gold glow marks legal placements and fighters that
can move. Select one to focus its light and show its destinations. Opponents
see a glow based on public information only. Hidden roles remain secret. A dot on the chat icon marks unread messages while you play.

Dämmerwald grows from 23 × 23 cells with one player to 45 × 45 with twelve.
Each seat adds two rows and two columns. The host generates a pair of
equal-length paths with an outer bend, a loop or a second crossing further
inland. With one or two teams, staggered inner bends on opposite arms
give both arms the same length and different places to build.
With three or four teams, the bends leave space for the next gate.
Both arms rotate together for each team. The host encodes their cells
once per match. A desktop view that fits full 16-pixel cells starts at
map scale. Small displays start at the local gate. A unit follows the
ordered path through a crossing and can revisit a cell without retracing an
edge. With adjacent gates each approach stays in its own sector until the
star. The last three cells run straight, leaving room for towers in all
four quadrants around the star. Two teams play opposite each other. With
three teams one compass direction stays empty. A free cell off the road belongs to the nearest gate.
Cells equally close to multiple gates are shared. Defeated teams release
their land. Build on allied or shared cells between waves. During combat,
existing towers can still be managed. Tap a tower to inspect its owner,
base stats and applied bonuses. Towers next to each other, even diagonally,
draw within their individual tiles. Selling a neighbour restores the larger
silhouette of an isolated tower. The target cell, level and attack radius
stay the same. New towers start at full
health. The health bar appears after damage.

Human teammates take turns choosing one card per wave from two seeded
options. Choosing a card readies the whole team. Once all surviving teams
are ready, the wave starts automatically. Automatic picks favour the most
tower levels affected. A new combination, such as a frost wave, breaks
a tie. Automatic picks avoid the risky second card on every third wave. An explicit risk pick gives that tower type three
bonus attack damage and costs four tower health for the wave. Other teams
see the resulting bonuses once combat starts. Offers stay private.

Poison plus haste creates a cloud every third hit. Additional poison
extends the cloud. Reach adds a group effect to frost and wind. Bolt
chains farther with haste. Power plus vitality adds damage at half
health or below. Escorts can heal a neighbor. Bosses telegraph a pulse
before damaging towers. Every fifth wave rewards a flawless defense.

The host resolves combat before units move. The board follows a moving
target during the shot and shows its wound and new status at impact.
Lightning jumps to the next scout after contact. When a fatal shot can
be matched to a unit, its reward appears at impact. Wave income remains
immediate. These cues use the existing combat events and health reports.
Automated defenders count only unstunned enemies moving at full speed
when deciding whether to spend an ice storm.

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

Towers target the closest eligible
enemy, including rival towers. Fire splashes ground enemies, wind specializes
in flyers, frost slows either type and lightning chains between both. Kills
pay the whole team. The wave preview shows incoming enemy types. Starting
in wave three, an armoured escort resists two points of direct damage
except from lightning. Stuns interrupt its healing. Frost delays the
telegraphed boss pulse. At level four, frost and wind gain area control
and fire and lightning can reach an extra target.
Each gate receives the same seeded formation. Health increases
each wave, more sharply after wave seven, and movement speeds up in stages.
Larger parties face more enemies. In co-op, groups of three or more
face stronger foes after wave seven. From wave nine, boss waves bring a
second boss for four players and a third for seven, alternating paths.
Each player owns up to four towers.
Humans and bots have the same limit. Selling or losing a tower releases
its slot. A tower can be upgraded three times for 9, 15 and 32 gold. A sale returns 75% of its cost including upgrades, rounded down.

The host sends the two approaches per team once, in clockwise team order.
The client derives blocked build cells from those paths once per map.
A moving enemy uses either direction on one approach. The host resolves
the turn at the gate and skips fallen teams at the star. Star impacts
identify the affected team and report the lives actually lost. A loss of
one is implicit. A boss can take two or three when enough lives remain.
The client updates the visible health bar on impact. The star and the
team bar show the same loss total during a burst of consecutive hits.
Once the number fades, the next hit starts a new total.

Word Rescue and Quick Sketch use one seat per team for two or three players,
two teams for four to eight, three for nine to twelve, and four thereafter.
Seats alternate across teams. The mean score per seat decides the winning
team. Word Rescue rotates the guessing seat and assigns the word to a member
of another team. Drawing remains open to every other player. Human word
selection is untimed. Only the player choosing a word sees the choices.
Everyone else sees that player's portrait with a face-down hand. Picking
a word starts the round immediately. The submit button stays inactive for
a repeated letter in Word Rescue. Bot guesses, drawing speed, hints and the
points available in Quick Sketch scale with the chosen time. Only active
guessers see the potential reward. In Quick Sketch each correct guess also
earns the artist 10 points, except in the separately scored relay mode.
Word Rescue scores depend on mistakes.
The reveal lasts the same length at every setting.

On short landscape screens the roles and controls sit beside the paper.
Rotating the device keeps the drawing and any unsent guess in place.
Quick Sketch and the office whiteboard share the same drawing surface.
An unchanged sequence of points needs no repaint on a clock tick or
acknowledgement. Two sequences of the same length may have different ink.

- Team hints let teammates see the word and each submit one clue.
  Identical clues cancel. A unique clue speeds up a bot's letter guesses
  by a factor of 1.5. It never uses the secret answer to interpret a clue.
  A mistake opens one guess to another team
  when a non-author opponent is available.
- Human artists with a human reader get two extra localized prompts
  alongside a template. If the artist or all eligible readers are bots,
  all three prompts have drawing templates.
- Sketch relay passes a caption to the next artist and shows the chain
  in the results. Readers can type ahead. They can send only while the
  drawing contains ink. Clearing the page preserves their draft.
  A bot starts a new template if it cannot draw the
  previous caption. In Flipbook, only the artist sees the new blank page.
  Readers keep the drawing on screen until both pages have ink. The frames
  then alternate locally even with reduced motion. Readers can also step
  through them by hand. Bots use the previous page while the active one
  has too few points to recognize a shape.
- Neon Tag also offers a core to hold, an escort route, rotating control
  points and rescue markers. Hits give no points in these modes. Carrying
  the core earns a point every 3.5 seconds. A hit drops it. Uncontested
  escort and control both earn a point every three seconds. Opposition or
  leaving the zone resets the hold. Only the escort earns three extra points
  for arrival. The control point moves every 18 seconds. A rescue marker
  pays one point plus one if it revives a teammate. Both moving markers must
  choose a different walkable site on their next placement. For a neutral
  control point the radar shows a flag, distance and bearing. The timer
  starts when a squad holds it uncontested.
  A pilot with only one or two shots left can take a short, unobstructed
  detour to an energy cell. Close fights, carrying the core and defending
  a held zone or escort take priority over topping up.
  The radar and the bots use the same squad sightings. People
  and bots share movement speed and a five-tick firing cooldown. Bot
  difficulty changes reaction time and aim. A healthy bot can use its
  repair on a nearby injured teammate. A supporting pilot can escort a
  friendly carrier. In escort one bot follows the marker while squadmates
  cover the lane ahead and behind. If the lead pilot falls, the next bot
  moves in. At a control point the squad defends inside the capture radius.
  Last sightings expire once per team after five seconds.

**Play again** keeps seats, team format, language and selectable variants.
It draws fresh objectives for Neon Tag and Blackout and recalculates the clock.
A guest may opt in before or after this happens. Only a waiting invitation
from that creator in the same channel for the same title and previous match
ID can fulfill the request. Closing the results cancels a pending opt-in.

### Relic Hunt

Computer players consider public mana and movement cards when assessing
threats to a carrier. On the final approach they favour an open gate,
a legal pass or a favourable duel. On boards with three or four teams,
supporting units can contest the next pickup when the carrier is too far
away to intercept. These are decisions under the same rules as human turns.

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
walks one cell per turn and cannot change element. Tap an adjacent partner
marked with an open palm to pass the relic. Both pieces stay put. A pass
earns no walking or duel bonus. A house marks the middle of your home
edge when free. With a carrier selected, a gold house replaces the
footprint on an open destination that would score. The board and turn
indicator hand over together on landing. A delivery then updates the
team's tally and the progress toward two relics.

The base of each fighter matches its player's portrait ring. The rim shows
the team colour. Your own pieces have rounded bases, as in Elements.
Footprints show the distance. A blue diamond on the destination shows the
total mana cost, including a change of element. Each element choice shows
the opponent it defeats. Outlined gold diamonds preview the transformation
cost without spending mana. A second step normally costs
one mana, a transformation two. Choosing the current element spends nothing.
Paired teams can see their current and next movement cards. These grant a
free second step, a cheaper transformation, mana on an untransformed single
step or a refill after a duel. Open gates connect empty destinations for
escorts on alternate circuits.

Blocked seats are skipped in duels and paired games. Crossing the first
seat completes a circuit even if that seat is blocked. Cards rotate and
gates change then. Each player recovers one mana every three circuits, up
to three. Only accepted moves count toward the match limit of 120 moves
for two or four players, 180 for six and 240 for eight. At the limit or
when nobody can act, the highest team total wins and tied leaders draw.

The host schedules one decision per bot turn after one second. No game
timer runs while a human considers a move.
Bots save transformation mana on the uncontested approach. A partner can
get ahead of the carrier to receive a pass or clear the route home. When
an opponent carries the relic, bold bots give chase. Other bots favor
covering the central respawn while still taking captures.

### Compatibility and traffic

Chat and voice do not require games. Direct Elements keeps the released
`channel-games` protocol. Arcade requires `binary-chat` and one identifier per title, initially
`arcade.<title>.1`. All seat counts and modes of a title share that
identifier. For example, a Relic Hunt lobby can grow from a duel to four
pairs without renegotiating support or replacing the invitation.

Use `Arcade::titles()` for menu order, board, modes, time presets and
the single supported revision of each game. Change only that game's
revision when a **released** client cannot interpret the new state or play
by the same rules. New games start at revision 1. Keep that ID through development.
Compatible bot, graphics and tuning changes keep their identifiers.
Use matching builds for pre-release tests. Intermediate development
formats need no additional decoders. Blackout already used revisions 1-3 in
testing. Keep its existing revision 4 so incompatible builds cannot match.

The picker, invitations, remote controls and host admission use the same
negotiated set. Clients ignore unknown identifiers. A join with a known
match UUID but no matching identifier fails without exposing the board.
The room chat stays available. Every registered title is exercised through
a room connection with matching and newer revisions, plus the preceding
revision when one exists. Lobby and player objects may carry optional keys.
The same applies to populated game data within its size budget. Required
fields and team assignments still have to validate.

The host validates actions and serializes lobby changes. It sends full views
at launch and termination. During play it compares each participant's view
after removing hidden choices and positions. On the existing ordered, encrypted
connection a delta identifies that match, replaces changed fields and updates
arrays by index when sparse. For fixed-width map and territory rows, an
offset and the changed text replace a whole row when shorter. When only
scores change in the roster, the
players field carries the integer scores in seat order. Takeovers and
other roster changes still carry player records. Drawing strokes append points. Clearing replaces
the stroke list. The client validates the reconstructed state just like a full
view. A connection change discards the baseline. Unchanged views are skipped.
Direct clients and remote controllers use the same patch rules. A change
to the match identity, owner or top-level field set needs a fresh full view.
Deeply nested edits replace the affected array at the receiver’s depth limit.
Large index patches revert to complete rows when that saves bytes.
Rendering, sound and purely local animations do not change the rules revision.
An incompatible change to actions or required state changes only the
affected title’s revision. Unknown games stay out of that peer's lobby.
On the wire, a regular game delta inside the encrypted chat body starts
with 0x82, a 16-byte match UUID and an eight-byte server clock. A one-byte
width and two-byte row count precede a dense matrix of signed 16-bit unit
values. Zero dimensions omit the matrix. The remaining delta is a compact
JSON object. Sparse or irregular units and values outside the signed range
stay in that object. Integers use network byte order. The receiver checks
dimensions and length before constructing rows. An accompanying request
receipt keeps the complete JSON object inside the same encrypted envelope.

When the reliable socket backlog reaches 16 KiB, a newer unsent steering
sample can replace a pending one in Neon Tag, Blackout and Tangletrail. The host
keeps one pending match ID for that connection and recomputes its next
delta from the last transmitted view. The office and games share a 40 ms
retry timer. This leaves space for discrete actions, chat and results.
Queued TLS bytes still arrive in order.

Discrete play actions queue locally up to 32 entries with one outstanding
player serial. A rejection, phase change or disconnect clears stale work.
Neon Tag, Blackout and Tangletrail can send several inputs from the same view. The
host accepts up to 16 serials of lag. Reconnecting, losing a life or going
down advances that seat beyond this window. A new Blackout sector advances
all seats. A delayed walk or shot cannot take effect at the new position.
Neon Tag and Blackout also release movement until the next walk command.
Elements uses its existing turn checks. Drawing previews include
unacknowledged points until confirmation.
The client combines adjacent unsent drawing samples into batches of up
to 12 points. Clearing the canvas removes trailing unsent strokes. In
Grenzlande, consecutive unsent destinations for the same selection and
worker allocations keep the latest value. An intervening command preserves
the order of operations. The in-flight command remains unchanged.
Tangletrail transmits each head as a row-major index (y × arena width + x)
and sampled body offsets separately from changing statistics. The client
expands these when receiving a frame. All participants must run the same
pre-release position format.
The host sends active flags for shields, magnets and collision protection,
whole seconds for visible ability timers, and remaining fade steps for
traces only during the last 2.2 seconds.
Remote play uses the same deltas between complete authorized remote snapshots.
Only active players receive live board updates. Clients submit nested `input`
for `play`. The usual simulation interval is 100 ms. Sturmbrücke
advances every 200 ms after the first deployment. The
first view carries the crossed pair and the two-bit link mask. Cross-links
can change every 15 seconds when the gold platform changes. Clients interpolate movement and support effects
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
aspect ratio. Outside Neon Tag and Blackout, games move scenery
layers in response to the pointer or touch. Board positions, lanes, drawing
strokes and input targets stay fixed.
Android, iPhone and iPad can also use local tilt relative to the starting
orientation. Leaving or hiding a game stops sensor sampling. No position
or tilt is saved or sent. The private host random stream remains separate.

Office and game scenes use the same motion driver. Elapsed time drives
movement, hits and cue throttling. The office clock supplies local sunlight
and calendar time. Offscreen actors settle at their destination. Retiring
the last path stops movement ticks without cutting off an impact. After
resuming, even a short trip must start immediately. Input, speech levels,
host ticks and pet routes remain independent of the drawing rate.

Reduced motion quiets office ambience and parallax. In play, the board keeps
its motion and aiming rules. First-person views never use decorative tilt.
The office scales walking time with ground distance and marks
the destination and arrival. Opening chat narrows the camera's free movement
area to keep the local name and feet above the tools. Closing chat restores
the requested zoom. Reduced motion skips the board entrance fade.
Radio bars hold still and floating notes disappear. Playback
continues without extra network events.
The Apple appearance observer and Qt motion hints on Windows and Android
follow system changes. Linux also checks the desktop settings portal
when available. Missing preferences leave motion enabled.

A white portrait ring identifies the local player during a match. Hovering
over or tapping a portrait on a map highlights its player's units or holdings
locally. Team colours identify opposing armies. A personal colour beside a
health bar appears when the projected bar is at least 20 logical pixels wide.
The local marker stays visible even when the colour dot is hidden. Score
gains use the player's published score, including after a reconnect.

Stormbridge, Cloudwatch, Duskwood and Frontier Realms share procedural
figure strips. A scene generates a standing pose and eight walking poses for
each visible combination of design, upgrade, colour and resolution. A mirrored
unit, another stride phase or a hit reuses the same pixels. Static icons only
need one pose and can reuse the first frame of an animated strip. Each
window keeps up to 4 MiB of recent strips for reuse across boards and rematches.
The game guide and Tangletrail use the same pickup designs. Sleeping Treasure,
Duskwood and Frontier Realms share one coin design. Displayed actors retain
their strips independently. Graphics memory and the
active working set are additional. Zoom and screen density select 48, 80, 112
or 144 physical pixels per side. Software rendering also uses smaller steps
down to 32 pixels. Hit targets and positions stay in board coordinates.
Cloudwatch and Stormbridge use directional artwork. The front ranks face
one another. On a crossing, the projected path sets the direction of travel.
Health trails, missiles and contested capture shares use the scene clock.
A drawn bow holds until the missile release at 185 ms. A prepared melee
attack starts in the contact pose. Damage interrupts a swing. All three
phases use the existing pose strip.

During planning, Cloudwatch may send the last confirmed defeat on each
road in `duels`. A negative entry means no duel. The other entries encode
winning side × 9 + winning unit type × 3 + defeated unit type. Skilled
bots can counter one observed winner without seeing the next formation.
Stormbridge publishes the next crossing mask as `nextLinks`. Island Realms
orders ships by remaining journey time when ships launch. Simultaneous
arrivals resolve in the same order shown to the defender. Frontier
Realms sends `nextLoad` (0 for gold, 1 for wood) to describe the next
delivery without sending worker positions.
A volley checks its firing cells and unit types once per visible fighter.
Cloudwatch publishes only confirmed attacker and target pairs on combat
ticks. Each pair uses the same two six-bit slots as guard transfers. The
client draws the connection locally, even for a departing unit. The
Duskwood range preview clips the road drawing to the selected radius.

The scene graph reuses generated textures for weather, trail segments and
ships. Island Realms projects ports once per layout and caps the size of
each harbour by its nearest neighbour. Ships interpolate between route
updates on the same board coordinates used for input. Zoom and screen
rotation keep the ships on their routes.
Software rendering draws the trail segments from a shared image atlas
in one scene node, with one dirty region for the arena. Tangletrail samples
intermediate positions between the host's 100 ms updates. Small margins keep
lighting and tilt without animating particles behind the opaque board.
Stormbridge samples the same projected paths for hit testing and travel.
A matching seal on the card and the platform identifies the terrain bonus.
Team colours appear on armour and personal colours on the health bars.

The office and the games draw from the same procedural scenery. Frontier
Realms, Echoes and Island Realms share trees with the office. Echoes draws
office furniture in ruins and contributes its skyline to some window views.
Island Realms uses Frontier Realms buildings for its fortress and workshop.
The office and the games also share benches, lanterns and seasonal trim.
Outdoor scenes derive daylight from the UTC minute and a match-specific
offset. Match weather, calendar events and season use the shared creation
timestamp and match seed, including after a reconnect. Moving clouds, sun
position and isolated lightning or frost attacks do not change the climate.
The office keeps its host clock and supplied weather. It shares the local
sky calculation when the host has no weather data. These are client-side
decisions and require no new network fields.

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
  vertically. No diagonal move or jump is allowed. Both an empty neighbour
  and a neighbouring enemy are legal destinations. If no fighter has either
  at the start of the player's turn, that player is eliminated. Allies
  continue playing. The last surviving side wins.
- Water defeats fire, fire defeats ice, and ice defeats water. The losing piece
  is removed. Equal elements require both players to choose a new element
  privately, repeating if necessary until there is a winner. The surviving
  piece retains that element on subsequent moves and encounters.
- Opposing piece roles remain hidden until combat reveals them. The surviving
  piece's revealed element remains visible. Private setup and pending choices
  must never be included in the opponent's or an uninvolved reader's snapshot.
- A trap removes an attacker and remains on its square. Capturing the opposing
  Core or eliminating their movable pieces wins the match.
- A computer setting up a seat picks its Core on the back rank of that camp
  and a trap on any other starting square. During play it routes towards
  concealed opponents using a single distance field per turn. Gaps between
  camps and known traps block routes. This estimate treats fighters as mobile.
  The normal move rules still check each step. No bot can inspect a concealed
  enemy role or a pending selection.

Fire, water and ice have distinct shapes as well as colors. Short melting,
extinguishing and freezing effects explain outcomes while keeping the board visible.
The impact sound follows the meeting point on screen. The turn marker passes to
the next player after recovery. The last arrow points from the source towards the
contested square, even if the defender won. Gameplay movement and impact
remain visible with reduced interface motion. Artwork and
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
An accessible description preserves the complete rule. Movement and combat
play out before the result appears. Local transfers follow the board and
HUD during zoom. Clients animate from existing state changes. They never
send animation frames or audio samples.

App/Bot Sounds controls the local effects. Muting the microphone leaves these
cues enabled. Zero volume silences them. A critical hit can interrupt a
routine shot. Dämmerwald groups routine shots across a volley and allows
one ambient cue every 1.25 seconds. A crystal breach has priority.
For directional effects the client selects a stereo variant in the left or
right third of the local view. The centre plays the original sample.
Voice, results and menu cues remain centred. Direction uses information
already visible to the listener. It adds no network events.

The result screen requests its cue once, after the last visible effect.
Victory, defeat and a draw use different arrangements. A new match or a
chat announcement can cut the cue short. A cue that misses its moment
during a chat notification is discarded. Reopening a result never replays
it. Game effects and result cues start at 32% of their selected gain during
speech. If someone starts talking mid-effect, the gain drops over five
10 ms playback ticks and stays down until that cue ends. This avoids
volume changes between words. All cues are synthesized offline and
packaged as local PCM files. There is no looping background music.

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

### Office and game quality

Qualify each entry in `Arcade::titles()` separately, including Blackout,
and the office. Keep a failing case open until it passes on the affected
platform. Record the revision, build, renderer, viewport, seed, player mix,
duration and observed result. A simulated session can verify mechanics.
First-time comprehension, enjoyment and listening quality need people.

1. **Play through.** Use two connected clients and fill remaining seats with
   bots. Check the first decision, a contested action, the result and a
   rematch. Exercise a small party and the maximum. Compare several seeds,
   roles and bot styles. Measure time to react, time between turns and early
   eliminations. Investigate forced strategies and long stretches without choices.
2. **Read the scene.** Check touch and keyboard at compact and wide sizes.
   With sound off, identify the active player, allies, target, impact and
   outcome. Check silhouettes, depth, shadows, time of day and weather.
   With isolated audio, check cue priority, repetition and overlap with speech.
3. **Interrupt it.** Resize, hide during movement, restore, change display,
   lose UDP, reconnect and leave. Verify voice continuity, input release,
   private state, permission changes and a clean return to the room. Run
   interactions with and without capture. Screenshot timing must never
   determine when a control can be clicked.
4. **Compare like for like.** Repeat the same scene idle, under sustained
   load and after a rematch. Compare CPU, resident memory, frame-time
   percentiles, longest input delay and bytes per peer with the baseline.
   Watch for unfinished work after hiding or leaving. Keep measurements of
   simulation, rendering and transport separate. Recheck all consumers
   after a shared change.

Start with `test_twoPlayersFillRemainingSeatsWithBots` and
`test_arcadeMotionFollowsTheVisibleGame` in `tests/tst_channel_controls.qml`.
For the office, use `test_studioBusyOfficeConvergesWithEightMovingResidents`
and `test_studioArtWalksAcrossGardenAndFurnishedInteriorWithoutRepaintingFloor`.
These tests cover entry, layout and lifecycle. Select a distinct interaction
per game before assessing the full session.

For each registered game, open help at 568 × 320 and verify that the example
and first action are visible together. Select the last piece in Elements and
the last card in Sleeping Treasure. Keep the selection and its explanation
in view. Run `test_shortGameHelpShowsTheFirstActionBesideTheExample` and
`test_arcadeLobbyAndPlay`. Check the automatic time, opening cue, mode and team format
against the host state with platform accessibility enabled.

For Blackout, check the last standing player with 15 rescue portraits at
both radar sizes. The mission, aim and thumb controls must remain clear.
Tapping the mission must leave ammunition unchanged. In Neon Tag, open
help while moving and firing. Both actions must stop until fresh input.

### Elements and shared room access

Exercise participant-created invitations, voice-only disclosure, parallel games, full lobbies and
cross-channel/host attempts to join a second game. Verify private setup, invalid
or overlapping role selections, automatic readiness, legal/illegal moves, alternating
turns, neutral first encounters, one-sided choice against an established element,
all elemental outcomes, hidden tie choices, retained elements, trap and target encounters,
replayed commands and terminal outcomes through the actual UI and TLS path.
Verify Leave, view reopening, disconnect, host stop, late readers and restart.
Reject observer actions, unrelated channels, private/external chats and invalid
commands. Check the chat drawer and pinned sidebar, keyboard/touch controls, reduced
motion, actual avatar consistency, adjacent element choices, close/leave/switch/quit
confirmation and cancellation, and voice/chat remaining usable during play.

An iPhone Simulator run in portrait and landscape is sufficient for the mobile
game-interface acceptance. A physical iPhone is not required for this journey.
Use native orientation and touch input, including opening chat during play, computer
confirmation, setup, moves, scrollable help and cancelled/confirmed departure.
