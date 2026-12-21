import SwiftUI
import BloomCore

/// One restorable garden object: 3 stages, each bought with garden stars.
struct Decor: Identifiable {
    let id: String          // sprite: decor_<id>_<stage>
    let x: CGFloat, y: CGFloat   // center on the garden background, 0...1
    let w: CGFloat          // width as a share of the screen width
    let z: Double
    let costs: [Int]        // stars for stage 1, 2, 3

    /// Restore order = the order the player is asked to do them (tasks list).
    static let all: [Decor] = [
        Decor(id: "path",       x: 0.50, y: 0.70, w: 0.46, z: 0,  costs: [2, 4, 6]),
        Decor(id: "bench",      x: 0.74, y: 0.62, w: 0.28, z: 6,  costs: [3, 5, 7]),
        Decor(id: "fountain",   x: 0.50, y: 0.50, w: 0.30, z: 4,  costs: [4, 6, 9]),
        Decor(id: "arch",       x: 0.30, y: 0.31, w: 0.17, z: 2,  costs: [3, 5, 7]),
        Decor(id: "birdhouse",  x: 0.91, y: 0.42, w: 0.12, z: 3,  costs: [3, 4, 6]),
        Decor(id: "pond",       x: 0.22, y: 0.59, w: 0.32, z: 5,  costs: [5, 7, 10]),
        Decor(id: "lanterns",   x: 0.27, y: 0.78, w: 0.28, z: 8,  costs: [4, 6, 8]),
        Decor(id: "tree",       x: 0.88, y: 0.66, w: 0.26, z: 7,  costs: [5, 7, 10]),
        Decor(id: "swing",      x: 0.10, y: 0.44, w: 0.13, z: 3,  costs: [4, 6, 8]),
        Decor(id: "greenhouse", x: 0.20, y: 0.37, w: 0.30, z: 2,  costs: [6, 9, 12]),
        Decor(id: "gazebo",     x: 0.73, y: 0.38, w: 0.32, z: 2,  costs: [7, 10, 14]),
        Decor(id: "fence",      x: 0.74, y: 0.82, w: 0.32, z: 9,  costs: [4, 6, 8]),
    ]
    /// Japanese garden (opens when the cottage garden is fully golden). Sprites decor_japan_<obj>_<stage>.
    static let japan: [Decor] = [
        Decor(id: "japan_lantern",  x: 0.17, y: 0.73, w: 0.20, z: 8, costs: [6, 9, 12]),
        Decor(id: "japan_bridge",   x: 0.28, y: 0.41, w: 0.40, z: 2, costs: [7, 10, 14]),
        Decor(id: "japan_koi",      x: 0.27, y: 0.56, w: 0.44, z: 4, costs: [8, 11, 15]),
        Decor(id: "japan_bonsai",   x: 0.82, y: 0.60, w: 0.24, z: 6, costs: [7, 10, 13]),
        Decor(id: "japan_teahouse", x: 0.72, y: 0.43, w: 0.44, z: 3, costs: [9, 13, 18]),
        Decor(id: "japan_bamboo",   x: 0.80, y: 0.75, w: 0.28, z: 9, costs: [6, 9, 12]),
    ]
    /// Desert oasis (opens after the Japanese garden).
    static let desert: [Decor] = [
        Decor(id: "desert_well",   x: 0.30, y: 0.47, w: 0.36, z: 4, costs: [8, 11, 15]),
        Decor(id: "desert_tent",   x: 0.70, y: 0.40, w: 0.42, z: 2, costs: [9, 13, 17]),
        Decor(id: "desert_palm",   x: 0.86, y: 0.56, w: 0.30, z: 5, costs: [8, 12, 16]),
        Decor(id: "desert_cactus", x: 0.22, y: 0.71, w: 0.34, z: 8, costs: [7, 10, 14]),
        Decor(id: "desert_pots",   x: 0.79, y: 0.74, w: 0.28, z: 9, costs: [7, 10, 13]),
        Decor(id: "desert_arch",   x: 0.50, y: 0.33, w: 0.30, z: 1, costs: [9, 13, 18]),
    ]
    /// Tropical garden (after the desert).
    static let tropic: [Decor] = [
        Decor(id: "tropic_waterfall", x: 0.27, y: 0.45, w: 0.42, z: 3, costs: [9, 13, 17]),
        Decor(id: "tropic_hut",       x: 0.72, y: 0.42, w: 0.40, z: 2, costs: [10, 14, 19]),
        Decor(id: "tropic_parrot",    x: 0.85, y: 0.62, w: 0.20, z: 6, costs: [8, 11, 15]),
        Decor(id: "tropic_bananas",   x: 0.18, y: 0.68, w: 0.30, z: 7, costs: [8, 12, 16]),
        Decor(id: "tropic_lagoon",    x: 0.50, y: 0.36, w: 0.40, z: 1, costs: [9, 13, 18]),
        Decor(id: "tropic_totem",     x: 0.79, y: 0.75, w: 0.24, z: 9, costs: [8, 11, 15]),
    ]
    /// Moonlit garden, the last one.
    static let moon: [Decor] = [
        Decor(id: "moon_gate",        x: 0.50, y: 0.33, w: 0.22, z: 1, costs: [10, 14, 19]),
        Decor(id: "moon_moonwell",    x: 0.29, y: 0.50, w: 0.40, z: 3, costs: [11, 15, 20]),
        Decor(id: "moon_telescope",   x: 0.75, y: 0.45, w: 0.38, z: 2, costs: [10, 14, 19]),
        Decor(id: "moon_owlpost",     x: 0.13, y: 0.61, w: 0.20, z: 5, costs: [9, 13, 17]),
        Decor(id: "moon_swing",       x: 0.80, y: 0.63, w: 0.32, z: 6, costs: [11, 16, 21]),
        Decor(id: "moon_glowshrooms", x: 0.23, y: 0.76, w: 0.26, z: 8, costs: [9, 13, 17]),
    ]
    /// 0-based index of the garden an object belongs to.
    static func gardenIndex(of id: String) -> Int { Garden.all.firstIndex { $0.decor.contains { $0.id == id } } ?? 0 }
    static func byId(_ id: String) -> Decor? { Garden.all.lazy.flatMap(\.decor).first { $0.id == id } }
    static var totalCost: Int { all.reduce(0) { $0 + $1.costs.reduce(0, +) } }
    /// Coins on top of stars only for the last (golden) stage, 40 per star: the first two passes
    /// through the garden are stars only, so there is no early coin wall (review r2).
    static func coinCost(stars: Int, stage: Int, garden: Int = 0) -> Int {
        stage >= 2 ? stars * RC.ints("gold_per_star", count: 5)[min(max(garden, 0), 4)] : 0
    }
}

/// Gardens are restored one after another; the next opens when every object of the last one is golden.
struct Garden {
    let zone: Zone
    let decor: [Decor]
    static let all: [Garden] = [Garden(zone: .cottage, decor: Decor.all), Garden(zone: .japan, decor: Decor.japan),
                                     Garden(zone: .desert, decor: Decor.desert),
                                     Garden(zone: .tropic, decor: Decor.tropic),
                                     Garden(zone: .moon, decor: Decor.moon)]
    func done(_ d: [String: Int]) -> Bool { decor.allSatisfy { (d[$0.id] ?? 0) >= 3 } }
    static func done(all d: [String: Int]) -> Bool { all.allSatisfy { $0.done(d) } }
    /// The garden the player is working on now (the last one once everything is golden).
    static func current(_ d: [String: Int]) -> Garden { all.first { !$0.done(d) } ?? all[all.count - 1] }
}

enum Rarity: Int, CaseIterable, Codable {
    case common, uncommon, rare, epic, legendary
    var leaf: String { ["rarity_common", "rarity_uncommon", "rarity_rare", "rarity_epic", "rarity_legendary"][rawValue] }
    var frame: String { ["card_frame_0", "card_frame_0", "card_frame_1", "card_frame_2", "card_frame_3"][rawValue] }
    var color: Color {
        [Color(white: 0.75), Color(red: 0.45, green: 0.78, blue: 0.35), Color(red: 0.35, green: 0.6, blue: 0.95),
         Color(red: 0.65, green: 0.45, blue: 0.9), Color(red: 1, green: 0.8, blue: 0.3)][rawValue]
    }
}

struct Card: Identifiable {
    let id: String      // sprite: card_<album>_<i>
    let album: String
    let index: Int
    var rarity: Rarity { index < 4 ? .common : index < 6 ? .uncommon : index == 6 ? .rare : index == 7 ? .epic : .legendary }
}

enum Meta {
    static let albums = ["cottage", "meadow", "japanese", "desert", "tropic", "moon"]
    static let cards: [Card] = albums.flatMap { a in (0..<9).map { Card(id: "card_\(a)_\($0)", album: a, index: $0) } }
    /// Coins for completing a whole album.
    static func albumPrize(_ a: String) -> Int { 500 + 250 * (albums.firstIndex(of: a) ?? 0) }

    /// A Mystery Seed after every 4th new level (and every boss).
    static func seedLevel(_ level: Int) -> Bool { level % 4 == 0 }

    enum SeedPrize: Equatable {
        case card(String, Rarity, isNew: Bool)
        case coins(Int)
        case booster(String, Int)
        case dew(Int)
    }

    /// Opens one Mystery Seed: a card (new cards favoured) plus a small extra.
    static func openSeed(_ p: inout PlayerData, rng: inout SplitMix64) -> [SeedPrize] {
        var out: [SeedPrize] = []
        let roll = Double(rng.next() % 1000) / 1000
        let rarity: Rarity = roll < 0.55 ? .common : roll < 0.80 ? .uncommon : roll < 0.92 ? .rare : roll < 0.985 ? .epic : .legendary
        // Only albums up to the player's zone are open, so cards stay meaningful.
        let openAlbums = max(2, min(albums.count, 1 + p.level / 30))
        let pool = cards.filter { $0.rarity == rarity && albums.prefix(openAlbums).contains($0.album) }
        let missing = pool.filter { (p.cards[$0.id] ?? 0) == 0 }
        let pickFrom = (!missing.isEmpty && rng.next() % 10 < 7) ? missing : pool
        if let c = pickFrom.isEmpty ? nil : pickFrom[Int(rng.next() % UInt64(pickFrom.count))] {
            let isNew = (p.cards[c.id] ?? 0) == 0
            p.cards[c.id, default: 0] += 1
            out.append(.card(c.id, rarity, isNew: isNew))
            if !isNew { let refund = 15 * (rarity.rawValue + 1); p.coins += refund; out.append(.coins(refund)) }
        }
        switch rng.next() % 6 {
        case 0, 1: let n = 30 + Int(rng.next() % 4) * 10; p.coins += n; out.append(.coins(n))
        case 2: p.boosters["hint", default: 0] += 1; out.append(.booster("hint", 1))
        case 3: p.boosters["automark", default: 0] += 1; out.append(.booster("automark", 1))
        case 4: p.dew += 2; out.append(.dew(2))
        default: break
        }
        return out
    }

    static func albumComplete(_ a: String, _ p: PlayerData) -> Bool {
        cards.filter { $0.album == a }.allSatisfy { (p.cards[$0.id] ?? 0) > 0 }
    }
}

/// Clean-solve streak: no mistakes, no hints. Coins grow with the flame.
enum Streak {
    static func tier(_ s: Int) -> Int { s >= 10 ? 4 : s >= 6 ? 3 : s >= 3 ? 2 : s >= 1 ? 1 : 0 }
    static func multiplier(_ s: Int) -> Double { [1.0, 1.0, 1.25, 1.5, 2.0][tier(s)] }
}

/// «Flower Race»: 24-hour race up 10 steps (matches the painted track) against four bot gardeners. Each new level won = one step.
struct RaceState: Codable, Equatable {
    var startedAt: Double
    var endsAt: Double
    var player = 0
    var bots: [Bot]
    var claimed = false
    var place: Int? = nil       // finishing place, 1-based, once the player reaches the top

    struct Bot: Codable, Equatable { var name: String; var guest: String; var pace: Double; var steps = 0 }
    static let goal = 10

    var active: Bool { !claimed && Date().timeIntervalSince1970 < endsAt && place == nil }

    static func start(now: Date) -> RaceState {
        var rng = SplitMix64(seed: UInt64(now.timeIntervalSince1970))
        let guests = ["bunny", "fox", "squirrel", "frog", "owl", "duckling", "kitten", "robin"]
        var g = guests; rng.shuffle(&g)
        // Paced for a casual player: the fastest bot needs ~14 h, the slowest never finishes in a day.
        let paces = [14.0, 20.0, 28.0, 40.0].map { $0 + Double(rng.next() % 40) / 10 }
        let bots = zip(g.prefix(4), paces).map { Bot(name: $0.0, guest: "guest_\($0.0)", pace: $0.1) }
        let t = now.timeIntervalSince1970
        return RaceState(startedAt: t, endsAt: t + 24 * 3600, bots: bots)
    }

    /// Bot progress follows the clock (deterministic, so it is the same after a relaunch).
    mutating func tick(now: Date = Date()) {
        let hours = (min(now.timeIntervalSince1970, endsAt) - startedAt) / 3600
        for i in bots.indices { bots[i].steps = min(RaceState.goal, Int(Double(RaceState.goal) * hours / bots[i].pace)) }
    }

    mutating func addPlayerWin() {
        tick()
        player = min(RaceState.goal, player + 1)
        if player >= RaceState.goal && place == nil { place = 1 + bots.filter { $0.steps >= RaceState.goal }.count }
    }

    /// Place when time runs out: everyone ranked by steps (ties go to the player).
    var finalPlace: Int { place ?? (1 + bots.filter { $0.steps > player }.count) }

    static var firstPrize: (coins: Int, dew: Int, seeds: Int) { prize(place: 1) }
    /// Coins and dew by place come from Remote Config (shipped: 500/300/180/80 and 10/5/3/0); a seed for the top two.
    static func prize(place: Int) -> (coins: Int, dew: Int, seeds: Int) {
        let i = min(max(place, 1), 4) - 1
        return (RC.ints("race_coins", count: 4)[i], RC.ints("race_dew", count: 4)[i], place <= 2 ? 1 : 0)
    }
    /// A race the player never ran pays nothing (it used to pay the 4th-place coins for zero levels).
    func prize(place: Int) -> (coins: Int, dew: Int, seeds: Int) { player == 0 ? (0, 0, 0) : RaceState.prize(place: place) }

    mutating func debugFill() { player = 7; bots[0].steps = 9; bots[1].steps = 6; bots[2].steps = 4; bots[3].steps = 2 }
}
