import Foundation

/// Everything the player owns. Saved as one JSON blob locally and mirrored to iCloud key-value storage.
/// Lives in BloomCore so that decoding old saves and merging two devices are covered by the Linux tests.
public struct PlayerData: Codable, Equatable {
    public var level = 1
    public var stars: [Int: Int] = [:]
    public var coins = 300
    public var dew = 15
    /// Spendable stars for restoring the garden (earned = stars, bosses ×2).
    public var gardenStars = 0
    public var boosters: [String: Int] = ["hint": 3, "automark": 2, "magic": 1]
    /// decor id -> stage 0...3
    public var decor: [String: Int] = [:]
    /// album card id -> copies
    public var cards: [String: Int] = [:]
    public var seeds = 0
    public var streak = 0
    public var bestStreak = 0
    public var dailyDone: [String] = []
    public var race: RaceState? = nil
    public var raceWins = 0
    public var sound = true
    public var music = true
    public var noAds = false
    public var starterBought = false
    public var tutorialDone = false
    public var seenIntro = false
    public var savedAt: Double = 0
    /// Purchase journal: StoreKit transaction id -> pack id. Survives iCloud merges so paid items are never lost.
    public var paidTx: [String: String] = [:]
    /// Levels already won once (replays don't feed the clean streak).
    public var maxWon = 0
    /// Per-device earned/spent counters for every balance, so iCloud merges never lose or duplicate currency.
    public var tallies: [String: Tally] = [:]
    /// One-time things that already happened (album prizes paid, starter offer shown…). Merged as a union.
    public var flags: Set<String> = []
    /// Share text of today's daily (so it can be shared again after closing the win screen).
    public var dailyShare: [String: String] = [:]

    public init() {}
    // Tolerant decoding: new fields get defaults when an older save is read.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil ?? def }
        level = v(.level, 1); stars = v(.stars, [:]); coins = v(.coins, 300); dew = v(.dew, 15)
        gardenStars = v(.gardenStars, 0); boosters = v(.boosters, ["hint": 3, "automark": 2, "magic": 1])
        decor = v(.decor, [:]); cards = v(.cards, [:]); seeds = v(.seeds, 0); streak = v(.streak, 0)
        bestStreak = v(.bestStreak, 0); dailyDone = v(.dailyDone, []); race = v(.race, nil); raceWins = v(.raceWins, 0)
        sound = v(.sound, true); music = v(.music, true); noAds = v(.noAds, false); starterBought = v(.starterBought, false)
        tutorialDone = v(.tutorialDone, false); seenIntro = v(.seenIntro, false); savedAt = v(.savedAt, 0)
        paidTx = v(.paidTx, [:]); maxWon = v(.maxWon, max(0, level - 1))
        tallies = v(.tallies, [:]); flags = v(.flags, []); dailyShare = v(.dailyShare, [:])
    }
}

/// «Flower Race»: 24-hour race up 10 steps (matches the painted track) against four bot gardeners. Each new level won = one step.
/// The prizes come from Remote Config and live in the app (an extension in Meta.swift).
public struct RaceState: Codable, Equatable {
    public var startedAt: Double
    public var endsAt: Double
    public var player = 0
    public var bots: [Bot]
    public var claimed = false
    public var place: Int? = nil       // finishing place, 1-based, once the player reaches the top

    public struct Bot: Codable, Equatable {
        public var name: String; public var guest: String; public var pace: Double; public var steps = 0
        public init(name: String, guest: String, pace: Double, steps: Int = 0) { self.name = name; self.guest = guest; self.pace = pace; self.steps = steps }
    }
    public static let goal = 10

    public init(startedAt: Double, endsAt: Double, bots: [Bot]) { self.startedAt = startedAt; self.endsAt = endsAt; self.bots = bots }

    public var active: Bool { !claimed && Date().timeIntervalSince1970 < endsAt && place == nil }

    public static func start(now: Date) -> RaceState {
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
    public mutating func tick(now: Date = Date()) {
        let hours = (min(now.timeIntervalSince1970, endsAt) - startedAt) / 3600
        for i in bots.indices { bots[i].steps = min(RaceState.goal, Int(Double(RaceState.goal) * hours / bots[i].pace)) }
    }

    public mutating func addPlayerWin(now: Date = Date()) {
        tick(now: now)
        player = min(RaceState.goal, player + 1)
        if player >= RaceState.goal && place == nil { place = 1 + bots.filter { $0.steps >= RaceState.goal }.count }
    }

    /// Place when time runs out: everyone ranked by steps (ties go to the player).
    public var finalPlace: Int { place ?? (1 + bots.filter { $0.steps > player }.count) }

    public mutating func debugFill() { player = 7; bots[0].steps = 9; bots[1].steps = 6; bots[2].steps = 4; bots[3].steps = 2 }
}

/// Field-by-field merge of two saves (this device + iCloud).
public enum SaveMerge {
    public static func balances(_ p: PlayerData) -> [String: Int] {
        var r = ["coins": p.coins, "dew": p.dew, "gardenStars": p.gardenStars, "seeds": p.seeds]
        for (k, v) in p.boosters { r["b_" + k] = v }
        return r
    }
    public static func setBalances(_ p: inout PlayerData, _ r: [String: Int]) {
        p.coins = r["coins"] ?? p.coins; p.dew = r["dew"] ?? p.dew
        p.gardenStars = r["gardenStars"] ?? p.gardenStars; p.seeds = r["seeds"] ?? p.seeds
        for (k, v) in r where k.hasPrefix("b_") { p.boosters[String(k.dropFirst(2))] = max(0, v) }
    }
    /// Two saves with the same content (the save time doesn't count).
    public static func same(_ a: PlayerData, _ b: PlayerData) -> Bool { var x = a, y = b; x.savedAt = 0; y.savedAt = 0; return x == y }

    /// Progress fields take the best of both; balances are rebuilt from both devices' tallies (nothing
    /// earned or spent anywhere is lost); settings and the race come from the newer save.
    /// `addPack` gives a bought pack's contents (the catalogue lives in the app); it is only used for
    /// saves from before the tallies.
    public static func merge(_ a: PlayerData, _ b: PlayerData, addPack: (String, inout PlayerData) -> Void = { _, _ in }) -> PlayerData {
        let newer = a.savedAt >= b.savedAt ? a : b, older = a.savedAt >= b.savedAt ? b : a
        var m = newer
        m.level = max(a.level, b.level)
        m.maxWon = max(a.maxWon, b.maxWon)
        m.stars = a.stars.merging(b.stars, uniquingKeysWith: max)
        m.decor = a.decor.merging(b.decor, uniquingKeysWith: max)
        m.cards = a.cards.merging(b.cards, uniquingKeysWith: max)
        m.dailyDone = Array(Ledger.sortedDays(Array(Set(a.dailyDone).union(b.dailyDone))).suffix(60))
        m.flags = a.flags.union(b.flags)
        // Race: a race claimed anywhere is gone everywhere; otherwise the later race, best progress.
        let races = [a.race, b.race].compactMap { $0 }.filter { !m.flags.contains("race_claimed_\(Int($0.startedAt))") }
        if let latest = races.map(\.startedAt).max() {
            let same = races.filter { $0.startedAt == latest }
            m.race = same.max { ($0.player, $0.place == nil ? 0 : 1) < ($1.player, $1.place == nil ? 0 : 1) }
        } else { m.race = nil }
        // Clean streak belongs to the save that has gone further.
        let further = a.maxWon >= b.maxWon ? a : b
        m.streak = further.streak
        m.dailyShare = a.dailyShare.merging(b.dailyShare) { x, _ in x }.filter { m.dailyDone.contains($0.key) }
        m.paidTx = a.paidTx.merging(b.paidTx) { x, _ in x }
        m.bestStreak = max(a.bestStreak, b.bestStreak)
        m.raceWins = max(a.raceWins, b.raceWins)
        m.starterBought = a.starterBought || b.starterBought
        m.noAds = a.noAds || b.noAds
        m.tutorialDone = a.tutorialDone || b.tutorialDone
        m.seenIntro = a.seenIntro || b.seenIntro
        func ledgered(_ p: PlayerData) -> Bool { !p.tallies.isEmpty || balances(p) == balances(PlayerData()) }
        if ledgered(a) && ledgered(b) {
            m.tallies = Ledger.merge(a.tallies, b.tallies)
            setBalances(&m, Ledger.balances(base: balances(PlayerData()), tallies: m.tallies))
        } else {
            // Old save without tallies on one side: newer balances + any purchase only the older side knows.
            for (tx, pack) in older.paidTx where newer.paidTx[tx] == nil { addPack(pack, &m) }
        }
        return m
    }
}
