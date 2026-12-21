.pragma library
const crystalLives = 12
// Each family shares materials. Keep explicit impacts, defensive cues and weather intact.
const materials = {
    cloud: ["wind","tower","trap"], relic: ["fold","coins","ward"],
    forest: ["tower","coins","trap"], convoy: ["rigging","reef","trap"],
    echo: ["phase","bell","mist"], funken: ["phase","spark","mist"],
    frontier: ["tower","coins","ward"], storm: ["sprout","spark","ward"],
    trail: ["sprout","sprout","mist"], islands: ["reef","bell","mist"],
    loot: ["fold","coins","trap"], word: ["ink","bell","mist"],
    draw: ["ink","spark","fold"], neon: ["phase","spark","ward"]
}
// Keep speech, UI and outcomes centred. Only localisable contacts have a
// stereo pair. The middle third stays stable while the camera tracks a unit.
const directional = new Set(["game-tower","game-ward","game-mist","game-trap","game-freeze","game-extinguish","game-melt","game-bolt","game-fire","game-frost","game-wind","game-reef","game-coins","game-spark","game-rigging"])
function actionCue(game, kind, pan=0) {
    const sounds=materials[game]
    let sample=kind
    if (sounds) {
        if (kind==="game-choose" || kind==="game-move") sample="game-"+sounds[0]
        else if (kind==="piece-core") sample="game-"+sounds[1]
        else if (kind==="game-trap" || kind==="game-extinguish") sample="game-"+sounds[2]
    }
    return directional.has(sample) && Math.abs(pan)>1/3 ? sample+(pan<0?"-left":"-right") : sample
}
function title(id) {
    switch (id) {
    case "convoy": return qsTranslate("ArcadeInfo","Fog Convoy")
    case "funken": return qsTranslate("ArcadeInfo","Spark Grove")
    case "frontier": return qsTranslate("FrontierBoard","Frontier Realms")
    case "storm": return qsTranslate("ArcadeInfo", "Stormbridge")
    case "echo": return qsTranslate("ArcadeInfo", "Echoes")
    case "cloud": return qsTranslate("ArcadeInfo", "Cloudwatch")
    case "forest": return qsTranslate("ArcadeInfo", "Duskwood")
    case "islands": return qsTranslate("ArcadeInfo", "Island Realms")
    case "loot": return qsTranslate("ArcadeInfo", "Sleeping Treasure")
    case "trail": return qsTranslate("ArcadeInfo", "Tangletrail")
    case "neon": return qsTranslate("ArcadeInfo", "Neon Tag")
    case "elements": return qsTranslate("GameCard", "Elements")
    case "relic": return qsTranslate("ArcadeInfo", "Relic Hunt")
    case "word": return qsTranslate("ArcadeInfo", "Word Rescue")
    case "draw": return qsTranslate("ArcadeInfo", "Quick Sketch")
    default: return qsTranslate("ArcadeInfo", "Arcade")
    }
}
function color(i) { return ["#66ddff","#ff887d","#f6d16a","#90efa5","#cea2ff","#ffa4df","#9cafff","#ffba84","#50cfba","#f9f09e","#d7ef7a","#b8b2f3","#e487a3","#a4d6ff","#8bede1","#fdf4e9"][i] || "#dededa" }
// Seats are public, stable across views and independent of team assignment.
// Keep the first eight hues far apart for the small pieces on an Elements board.
const inks = ["#5de5ff","#ff677c","#a7f353","#ce91ff","#ffd04b","#61f1b6","#ff92e2","#ff9748",
              "#829aff","#fcff93","#ffadc2","#54b4f7","#00cf95","#ff7250","#b1a2ed","#ffeed6"]
function playerColor(seat) { return inks[seat] || "#dededa" }
// These modes score occupied cells and baton possession. Fruit only grows the tail.
function trailFruitScores(mode) { return mode!=="territory" && mode!=="baton" }
function variantName(id,game) {
    switch (id) {
    case "loops": return qsTranslate("ArcadeInfo","Loop hunt")
    case "territory": return qsTranslate("ArcadeInfo","Territory")
    case "shed": return qsTranslate("ArcadeInfo","Shedding")
    case "baton": return qsTranslate("ArcadeInfo","Relay")
    case "bounty": return qsTranslate("ArcadeInfo","Bounty")
    case "symbiosis": return qsTranslate("ArcadeInfo","Symbiosis")
    case "core": return qsTranslate("ArcadeInfo","Hold the core")
    case "escort": return qsTranslate("ArcadeInfo","Escort")
    case "control": return qsTranslate("ArcadeInfo","Control point")
    case "rescue": return qsTranslate("EchoBoard","Rescue")
    case "hints": return qsTranslate("ArcadeInfo","Team hints")
    case "relay": return qsTranslate("ArcadeInfo","Sketch relay")
    case "flip": return qsTranslate("ArcadeInfo","Flipbook")
    case "radio": return qsTranslate("ArcadeInfo","Radio code")
    default: return title(game)
    }
}
function variant(id) {
    return ({classic:"★", radio:"◖ • • • ◗ → ◆", hints:"? + ? → ✓", relay:"✎ → ? → ✎", flip:"▧ ⇄ ▨",
             loops:"◎", territory:"▦", shed:"✂", baton:"⚑", bounty:"✦", symbiosis:"∞",
             core:"◆ ◷", escort:"◆ → ⚑", control:"◎ ◷", rescue:"♥ +"})[id] || "★"
}

function art(i) { return "games/arcade/" + i + ".png" }
function clock(seconds) { return Math.floor(seconds/60)+":"+(seconds%60 < 10 ? "0":"")+seconds%60 }

function turnLabel(players,seat,turn) {
    return turn===seat ? qsTranslate("GamePane","Your turn") :
        qsTranslate("GamePane","%1's turn").arg(players?.[turn]?.name||"")
}

function teamName(id, side) {
    const names = ["Aurora","Vega","Orion","Nova","Atlas","Hydra","Sirius","Juno","Cosmo","Lyra","Draco","Luna","Rigel","Phoenix","Io","Sol"]
    const start = parseInt((id || "0").slice(0,6),16)
    return names[(start+side*7)%names.length]
}

function echoMission(index) {
    return [qsTranslate("EchoBoard","Evacuate survivors"),qsTranslate("EchoBoard","Find a cure"),
            qsTranslate("EchoBoard","Restore the water supply"),qsTranslate("EchoBoard","Rebuild the bunker")][index] || ""
}

// Optional team distinction. The mission and individual scores stand on their own.
function echoBonus(d) {
    if (d.mission===undefined) return ""
    const target=[3,8,2,2][d.mission]
    const value=[d.rescued,d.hp,d.supplies,d.rooms?.length][d.mission] || 0
    const label=["SOS","♥",qsTranslate("EchoBoard","Supplies"),"⚙"][d.mission]
    return (value>=target?"★ ":"☆ ")+label+" "+Math.min(value,target)+"/"+target
}

function echoAnswer(system) {
    return ["↺   "+qsTranslate("EchoBoard","Reverse airflow"),"◉   "+qsTranslate("EchoBoard","Answer the signal"),
            "✚   "+qsTranslate("EchoBoard","Supply the lab"),"⇉   "+qsTranslate("EchoBoard","Start the train")][system] || ""
}

// Busy includes the bot's thinking time. Only an action in flight hides the turn.
function lootActor(d) {
    if (d.stage!=="open" || d.effect) return -1
    return d.ghost!==undefined && d.whisper===undefined ? d.ghost : d.turn
}
function lootLabels() {
    return [qsTranslate("LootBoard","Peek"),
            qsTranslate("LootBoard","Trap"),
            qsTranslate("LootBoard","Skip"),
            qsTranslate("LootBoard","Double"),
            qsTranslate("LootBoard","Reverse"),
            qsTranslate("LootBoard","Compass"),
            qsTranslate("LootBoard","Bluff"),
            qsTranslate("LootBoard","Trade"),
            qsTranslate("LootBoard","Lantern"),
            qsTranslate("LootBoard","Seal"),
            qsTranslate("LootBoard","Bribe"),
            qsTranslate("LootBoard","Ghost whisper")]
}

function lootHints() {
    return [qsTranslate("LootBoard","Inspect a chest privately."),
            qsTranslate("LootBoard","Hide a trap in a chest."),
            qsTranslate("LootBoard","Skip your turn."),
            qsTranslate("LootBoard","Next player opens two chests."),
            qsTranslate("LootBoard","Reverse the turn order."),
            qsTranslate("LootBoard","Find the half with fewer traps. ↔ means equal."),
            qsTranslate("LootBoard","Mark any chest with a public question mark."),
            qsTranslate("LootBoard","Offer the next player a blind card swap."),
            qsTranslate("LootBoard","Count traps immediately left and right."),
            qsTranslate("LootBoard","Lock a chest until your next turn."),
            qsTranslate("LootBoard","Pay one treasure. The next player opens first."),
            qsTranslate("LootBoard","An eliminated player can suggest a chest.")]
}
