.pragma library
const crystalLives = 12
// Each family shares materials. Keep explicit impacts, defensive cues and weather intact.
const materials = {
    cloud: ["wind","tower","trap"], relic: ["fold","coins","ward"],
    forest: ["tower","coins","trap"], convoy: ["rigging","reef","trap"],
    evac: ["rigging","bell","trap"], echo: ["phase","bell","mist"], funken: ["fold","spark","mist"],
    frontier: ["tower","coins","ward"], storm: ["sprout","spark","ward"],
    trail: ["sprout","sprout","mist"], islands: ["reef","bell","mist"],
    loot: ["fold","coins","trap"], word: ["ink","bell","mist"],
    draw: ["ink","spark","fold"], neon: ["phase","spark","ward"]
}
// Keep speech, UI and outcomes centred. Only localisable contacts have a
// stereo pair. The middle third stays stable while the camera tracks a unit.
const directional = new Set(["game-neon-damage","game-neon-shield","game-tower","game-ward","game-mist","game-trap","game-freeze","game-extinguish","game-melt","game-bolt","game-fire","game-frost","game-wind","game-reef","game-coins","game-spark","game-rigging"])
// A parabolic arc adds up to four times its height to the vertical
// tangent. Keep short throws moving toward their destination.
function flightArc(start,end,peak,sideways) {
    const span=sideways ? Math.abs(end.x-start.x) : Math.abs(end.y-start.y)
    return Math.min(peak,span*.2,Math.min(start.y,end.y)*.65)
}

// Boards use either seat numbers or player IDs. Ordinary moves only
// matter to the mover and the player receiving control.
function turnCue(actor, next, self) {
    return actor===self ? "game-move" : next===self ? "game-phase" : ""
}

function actionCue(game, kind, pan=0) {
    const sounds=materials[game]
    let sample=kind
    if (sounds) {
        if (kind==="game-move") sample="game-"+sounds[0]
        else if (kind==="piece-core") sample="game-"+sounds[1]
        else if (kind==="game-trap" || kind==="game-extinguish") sample="game-"+sounds[2]
    }
    return directional.has(sample) && Math.abs(pan)>1/3 ? sample+(pan<0?"-left":"-right") : sample
}
function title(id) {
    switch (id) {
    case "evac": return "Blackout"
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
function rank(scores, total) { return 1+scores.filter(value=>value>total).length }
function neonHoldTicks(mode) { return mode==="core" ? 35 : 30 }
function neonSeconds(ticks) {
    return (ticks>30 ? (ticks/10).toLocaleString(Qt.locale(),"f",1) : Math.ceil(ticks/10))+" s"
}
function neonProtection() { return qsTranslate("GameHelp","Your first shot ends protection") }
// One instruction per start. Reuse the same terms, icons and timings as help.
function briefing(id, mode, task, count, compact) {
    if (id==="neon") {
        if (!mode || mode==="classic") return qsTranslate("GameHelp","Move, aim and tap to tag")
        if (mode==="rescue") return variantName(mode)+"   SOS  →  +1 ★"
        return variantName(mode)+"   "+neonSeconds(neonHoldTicks(mode))+"  →  +1 ★"
    }
    const rescue=qsTranslate("EchoBoard","Rescue"), hold=qsTranslate("ArcadeInfo","Control point")+"  20 s"
    const core=qsTranslate("GamePane","Core")
    const route=[rescue, hold, rescue+" → "+hold, core+"   1 → 2 ... "+count,
        "◎ × "+count, qsTranslate("EchoBoard","Supplies")+" → "+qsTranslate("ArcadeInfo","Escort")]
    const exit=compact ? "⚑" : "⚑ "+qsTranslate("FrontierBoard","Rally point")
    return (task===4 || task===3 ? "" : core+" → ")+(route[task] || core)+" → "+exit
}

function variantName(id,game,capacity) {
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
    case "hints":
        // One player guesses, one sets the word. A third can steal a guess
        // after a miss. Only a team with a second member can offer clues.
        if (capacity===2) return ""
        if (capacity===3) return "A × → "+qsTranslate("GamePane","%1's turn").arg("B")
        return qsTranslate("ArcadeInfo","Team hints")
    case "relay": return qsTranslate("ArcadeInfo","Sketch relay")
    case "flip": return qsTranslate("ArcadeInfo","Flipbook")
    case "radio": return qsTranslate("ArcadeInfo","Radio code")
    default: return title(game)
    }
}
// Lobby, map and order buttons must stay legible without a platform symbol font.
function mark(c,id,x,y,size,ink) {
    c.save()
    c.translate(x-size/2,y-size/2); c.scale(size/24,size/24)
    c.lineWidth=2; c.strokeStyle=ink; c.fillStyle=ink; c.lineCap="round"; c.lineJoin="round"
    function line(...p) {
        c.beginPath(); c.moveTo(p[0],p[1])
        for(let i=2;i<p.length;i+=2)c.lineTo(p[i],p[i+1])
        c.stroke()
    }
    function ring(x,y,r) {
        c.beginPath(); c.arc(x,y,r,0,Math.PI*2); c.stroke()
    }
    switch(id) {
    case "swords":
        line(20,21,3,4,3,3,7,4,12,9)
        line(14,20,20,14)
        line(4,21,21,4,21,3,17,4,14,7)
        line(4,14,10,20)
        break
    case "key":
        ring(7,8,5); line(11,11,21,21,23,19); line(16,16,19,13)
        break
    case "fire":
        ring(12,12,8); line(12,1,12,7); line(12,17,12,23); line(1,12,7,12); line(17,12,23,12)
        break
    case "sonar":
        ring(12,12,9); line(12,12,18,6); ring(8,10,1)
        c.beginPath(); c.arc(12,12,5,0,Math.PI*.65); c.stroke()
        break
    case "defense":
        line(12,2,21,6,19,16,12,22,5,16,3,6,12,2); line(8,11,11,14,16,9)
        break
    case "decoy":
        line(8,16,10,7,14,7,16,16); line(12,3,12,7); line(2,18,7,16,12,19,17,16,22,18)
        line(3,5,5,7); line(21,5,19,7)
        break
    case "loops": ring(12,12,9); ring(12,12,4); break
    case "territory":
        c.strokeRect(3,3,18,18); line(3,9,21,9); line(3,15,21,15); line(9,3,9,21); line(15,3,15,21)
        c.fillRect(9,9,6,6)
        break
    case "shed":
        ring(6,6,3); ring(6,18,3); line(9,8,21,20); line(9,16,21,4)
        break
    case "baton": line(5,22,5,3,20,3,16,8,20,13,5,13); break
    case "bounty": line(12,1,15,9,23,12,15,15,12,23,9,15,1,12,9,9,12,1); break
    case "symbiosis": ring(7.5,12,5.5); ring(16.5,12,5.5); break
    case "core": line(12,2,21,12,12,22,3,12,12,2); ring(12,12,2); break
    case "escort": line(7,4,14,12,7,20,1,12,7,4); line(13,12,23,12); line(19,8,23,12,19,16); break
    case "length":
        c.beginPath(); c.moveTo(2,18)
        c.bezierCurveTo(17,21,6,6,17,6); c.stroke()
        ring(19,6,2.6)
        break
    case "impact":
        line(12,2,15,7,21,5,19,12,23,17,16,17,12,22,9,17,2,19,5,12,2,6,9,8,12,2)
        break
    case "counterclockwise":
    case "clockwise":
        if(id==="counterclockwise") { c.translate(24,0); c.scale(-1,1) }
        c.beginPath(); c.arc(12,12,8,.86,Math.PI*2); c.stroke()
        line(15,9,20,12,23,7)
        break
    case "control": ring(12,12,9); line(12,6,12,12,16,14); break
    case "revive":
        ring(12,12,8); line(8,12,16,12); line(12,8,12,16)
        line(12,1,12,4); line(12,20,12,23); line(1,12,4,12); line(20,12,23,12)
        break
    case "hack":
        line(8,6,2,12,8,18); line(16,6,22,12,16,18); line(14,4,10,20)
        break
    case "ammo":
        for(const x of [3,10,17])line(x,20,x,8,x+2,4,x+4,8,x+4,20,x,20)
        break
    case "parcel":
        line(2,7,12,2,22,7,22,17,12,22,2,17,2,7,12,12,22,7);line(12,12,12,22)
        break
    case "delivery":
        line(2,13,2,21,22,21,22,13);line(12,2,12,16);line(6,10,12,16,18,10)
        break
    case "supply":
        line(3,8,21,8,21,21,3,21,3,8,7,3,17,3,21,8)
        line(12,11,12,18); line(8.5,14.5,15.5,14.5)
        break
    case "rescue":
        line(12,21,2,11,2,7,5,4,9,4,12,7,15,4,19,4,22,7,22,11,12,21); line(9,12,15,12); line(12,9,12,15)
        break
    case "relay":
        line(3,21,4,16,17,3,21,7,8,20,3,21); line(14,6,18,10); line(13,19,22,19,19,16)
        break
    case "flip": c.strokeRect(7,3,13,14); line(3,7,3,21,16,21); line(10,9,17,9,14,6); break
    case "hints": ring(12,9,7); line(9,18,15,18); line(10,22,14,22); line(12,16,12,10); break
    case "radio":
        ring(12,12,1)
        for(const r of [6,10]) for(const a of [0,Math.PI]) {
            c.beginPath(); c.arc(12,12,r,a-.85,a+.85); c.stroke()
        }
        break
    default: line(12,2,15,9,22,10,17,15,18,22,12,18,6,22,7,15,2,10,9,9,12,2)
    }
    c.restore()
}

function art(i) { return "games/arcade/" + i + ".png" }
function clock(seconds) { return Math.floor(seconds/60)+":"+(seconds%60 < 10 ? "0":"")+seconds%60 }

// Middle elision hides the only distinguishing word in e.g. Mira Juno Winterfeld
// and Mira Nova Winterfeld. Use that word on compact markers only.
function fieldName(player,players) {
    const name=player?.name || ""
    const first=name.indexOf(" "), last=name.lastIndexOf(" ")
    // The host reserves distinct animal names before it fills vacant seats.
    if(player?.computer && last>0)return "#"+name.slice(last+1)
    if(first<1 || last<=first+1)return name
    const prefix=name.slice(0,first+1), suffix=name.slice(last)
    const distinct=name.slice(first+1,last).trim()
    if(!distinct || players.some(p=>p.name===distinct))return name
    return players.some(p=>p.name && p.name!==name && p.name.startsWith(prefix) && p.name.endsWith(suffix))
        ? distinct : name
}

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
            qsTranslate("LootBoard","Count traps in the two lit chests."),
            qsTranslate("LootBoard","Lock a chest until your next turn."),
            qsTranslate("LootBoard","Pay one treasure. The next player opens first."),
            qsTranslate("LootBoard","An eliminated player can suggest a chest.")]
}
