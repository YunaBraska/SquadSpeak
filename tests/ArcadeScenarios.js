.pragma library

// Published choices are independent of the host's runtime catalogue. A missing
// title must fail the shelf test instead of silently removing all its scenarios.
const pairs = [2,4,6,8,10,12]
const seats = {
    cloud:[...pairs,14,16], forest:range(12), islands:range(8), loot:range(10),
    trail:range(16), neon:range(16), elements:[2,4,8], relic:[2,4,6,8],
    word:range(16), draw:range(16), storm:pairs, echo:range(4),
    frontier:pairs, funken:range(8), convoy:pairs, evac:range(16)
}

function range(max) {
    return Array.from({length:max-1},(_,i)=>i+2)
}

function titles() {
    return Object.keys(seats).map(game=>({tag:game,game,sizes:seats[game]}))
}

function lobbyAndPlay() {
    const games=Object.keys(seats)
    return games.map(id=>({tag:id,game:id,narrow:false})).concat(games.map(id=>({tag:id+"-narrow",game:id,narrow:true})),
        [{tag:"echo-radio",game:"echo",mode:"radio",narrow:true},
         {tag:"draw-flip",game:"draw",mode:"flip",narrow:true},
         {tag:"draw-relay",game:"draw",mode:"relay",narrow:true},
         ...["word","draw","forest","neon","evac"].map(game=>({tag:game+"-landscape",game,narrow:true,width:568,height:320})),
         {tag:"word-hints",game:"word",mode:"hints",narrow:true},
         {tag:"neon-short",game:"neon",narrow:true,width:393,height:611},
         {tag:"neon-phone",game:"neon",narrow:true,width:360,height:720},
         {tag:"neon-sixteen",game:"neon",targetCapacity:16,narrow:true},
         {tag:"neon-full-wide",game:"neon",targetCapacity:16,narrow:false,width:1280,height:800},
         ...["loops","territory","shed","baton","bounty","symbiosis"].map(mode=>({tag:"trail-"+mode,game:"trail",mode:mode,narrow:true})),
         {tag:"trail-sixteen",game:"trail",mode:"territory",narrow:true,fullArena:true},
         {tag:"islands-four-small",game:"islands",seats:4,narrow:true,small:true},
         {tag:"islands-eight-narrow",game:"islands",targetCapacity:8,narrow:true},
         {tag:"loot-ten-narrow",game:"loot",targetCapacity:10,narrow:true},
         {tag:"word-sixteen-narrow",game:"word",targetCapacity:16,narrow:true},
         {tag:"draw-sixteen-narrow",game:"draw",targetCapacity:16,narrow:true},
         {tag:"storm-eight",game:"storm",narrow:false,seats:8},
         {tag:"storm-twelve",game:"storm",narrow:true,seats:12},
         {tag:"frontier-twelve",game:"frontier",narrow:true,seats:12},
         {tag:"forest-twelve",game:"forest",narrow:true,targetCapacity:12,groups:4},
         {tag:"forest-twelve-small",game:"forest",narrow:true,targetCapacity:12,groups:4,width:320,height:568},
         {tag:"forest-twelve-wide",game:"forest",narrow:false,targetCapacity:12,groups:4,width:1280,height:800},
         {tag:"cloud-sixteen",game:"cloud",narrow:false,seats:16},
         {tag:"cloud-sixteen-small",game:"cloud",narrow:true,seats:16,width:320,height:568},
         {tag:"storm-small",game:"storm",narrow:true,small:true},
         {tag:"echo-small",game:"echo",narrow:true,small:true},
         {tag:"draw-small",game:"draw",narrow:true,small:true},
         {tag:"frontier-small",game:"frontier",narrow:true,small:true},
         {tag:"frontier-eight-narrow",game:"frontier",narrow:true,seats:8},
         {tag:"relic-duel",game:"relic",narrow:false,seats:2},
         {tag:"elements-small",game:"elements",narrow:true,width:320,height:568},
         {tag:"relic-small",game:"relic",narrow:true,small:true,seats:8,width:320,height:568},
         {tag:"relic-six-narrow",game:"relic",narrow:true,seats:6},
         {tag:"relic-eight-narrow",game:"relic",narrow:true,seats:8},
         {tag:"relic-eight",game:"relic",narrow:false,seats:8},
         {tag:"loot-six-narrow",game:"loot",narrow:true,tableSize:6},
         {tag:"loot-nine-narrow",game:"loot",narrow:true,tableSize:9},
         {tag:"forest-three-narrow",game:"forest",narrow:true,groups:3},
         {tag:"forest-eight-narrow",game:"forest",narrow:true,groups:4},
         {tag:"forest-eight",game:"forest",narrow:false,groups:4}])
}
