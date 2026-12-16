.pragma library
const boards = {
    cloud:"Cloud", forest:"Forest", islands:"Island", loot:"Loot", trail:"Trail", neon:"Neon",
    elements:"Elements", relic:"Relic", word:"Party", draw:"Party", storm:"Storm", echo:"Echo"
}
const games = Object.keys(boards)
const crystalLives = 12
function title(id) {
    switch (id) {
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
function sizes(id) {
    if (id === "elements") return [2,4,8]
    if (id === "echo") return [1,2,3,4]
    if (id === "storm" || id === "relic") return [2,4,6,8]
    if (id === "cloud") return [2,4,6,8,10,12,14,16]
    const max = ({forest:8,islands:4,loot:6})[id] || 16
    let list = []
    for (let i=id === "forest" ? 1 : 2; i<=max; ++i) list.push(i)
    return list
}
function color(i) { return ["#66ddff","#ff887d","#f6d16a","#90efa5","#cea2ff","#ffa4df","#9cafff","#ffba84","#50cfba","#f9f09e","#d7ef7a","#b8b2f3","#e487a3","#a4d6ff","#8bede1","#fdf4e9"][i] || "#dededa" }
// Seats are public, stable across views and independent of team assignment.
// Keep the first eight hues far apart for the small pieces on an Elements board.
const inks = ["#5de5ff","#ff677c","#a7f353","#ce91ff","#ffd04b","#61f1b6","#ff92e2","#ff9748",
              "#829aff","#fcff93","#ffadc2","#54b4f7","#00cf95","#ff7250","#b1a2ed","#ffeed6"]
function playerColor(seat) { return inks[seat] || "#dededa" }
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

function lootLabels() {
    return [qsTranslate("LootBoard","Peek"),
            qsTranslate("LootBoard","Trap"),
            qsTranslate("LootBoard","Skip"),
            qsTranslate("LootBoard","Double"),
            qsTranslate("LootBoard","Reverse")]
}

function lootHints() {
    return [qsTranslate("LootBoard","Inspect a chest privately."),
            qsTranslate("LootBoard","Hide a trap in a chest."),
            qsTranslate("LootBoard","Skip your turn."),
            qsTranslate("LootBoard","Next player opens two chests."),
            qsTranslate("LootBoard","Reverse the turn order.")]
}
