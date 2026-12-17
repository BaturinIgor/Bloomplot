import SwiftUI
import BloomCore

/// Everything the player owns. Saved as one JSON blob locally and mirrored to iCloud key-value storage.
struct PlayerData: Codable, Equatable {
    var level = 1
    var stars: [Int: Int] = [:]
    var coins = 300
    var dew = 15
    /// Spendable stars for restoring the garden (earned = stars, bosses ×2).
    var gardenStars = 0
    var boosters: [String: Int] = ["hint": 3, "automark": 2, "magic": 1]
    /// decor id -> stage 0...3
    var decor: [String: Int] = [:]
    /// album card id -> copies
    var cards: [String: Int] = [:]
    var seeds = 0
    var streak = 0
    var bestStreak = 0
    var dailyDone: [String] = []
    var race: RaceState? = nil
    var raceWins = 0
    var sound = true
    var music = true
    var noAds = false
    var starterBought = false
    var tutorialDone = false
    var seenIntro = false
    var savedAt: Double = 0

    init() {}
    // Tolerant decoding: new fields get defaults when an older save is read.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil ?? def }
        level = v(.level, 1); stars = v(.stars, [:]); coins = v(.coins, 300); dew = v(.dew, 15)
        gardenStars = v(.gardenStars, 0); boosters = v(.boosters, ["hint": 3, "automark": 2, "magic": 1])
        decor = v(.decor, [:]); cards = v(.cards, [:]); seeds = v(.seeds, 0); streak = v(.streak, 0)
        bestStreak = v(.bestStreak, 0); dailyDone = v(.dailyDone, []); race = v(.race, nil); raceWins = v(.raceWins, 0)
        sound = v(.sound, true); music = v(.music, true); noAds = v(.noAds, false); starterBought = v(.starterBought, false)
        tutorialDone = v(.tutorialDone, false); seenIntro = v(.seenIntro, false); savedAt = v(.savedAt, 0)
    }
}

/// Saved progress. One shared instance; views observe it.
final class Progress: ObservableObject {
    static let shared = Progress()
    @Published var d: PlayerData { didSet { if d != oldValue { scheduleSave() } } }

    private let key = "player_v1"
    private var saveWork: DispatchWorkItem?

    private init() {
        let ud = UserDefaults.standard
        var local = (ud.data(forKey: key)).flatMap { try? JSONDecoder().decode(PlayerData.self, from: $0) } ?? PlayerData()
        // Migrate the very first prototype keys.
        if ud.data(forKey: key) == nil, ud.integer(forKey: "level") > 1 { local.level = ud.integer(forKey: "level") }
        if !Launch.isScreenshot {
            let cloud = NSUbiquitousKeyValueStore.default
            cloud.synchronize()
            if let data = cloud.data(forKey: key), let remote = try? JSONDecoder().decode(PlayerData.self, from: data),
               Progress.better(remote, than: local) { local = remote }
        }
        if let lv = Launch.int("-level") { local.level = max(local.level, lv); local.tutorialDone = true; local.seenIntro = true }
        if Launch.isScreenshot { Progress.screenshotFill(&local) }
        d = local
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: NSUbiquitousKeyValueStore.default, queue: .main) { [weak self] _ in
            guard let self, let data = NSUbiquitousKeyValueStore.default.data(forKey: self.key),
                  let remote = try? JSONDecoder().decode(PlayerData.self, from: data),
                  Progress.better(remote, than: self.d) else { return }
            self.d = remote
        }
    }

    /// Cloud wins only when it is clearly further (another device played more).
    static func better(_ a: PlayerData, than b: PlayerData) -> Bool {
        if a.level != b.level { return a.level > b.level }
        return a.stars.values.reduce(0, +) > b.stars.values.reduce(0, +)
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow() {
        guard !Launch.isScreenshot else { return }
        var copy = d; copy.savedAt = Date().timeIntervalSince1970
        guard let data = try? JSONEncoder().encode(copy) else { return }
        UserDefaults.standard.set(data, forKey: key)
        NSUbiquitousKeyValueStore.default.set(data, forKey: key)
    }

    // MARK: convenience
    var level: Int { get { d.level } set { d.level = newValue } }
    var coins: Int { get { d.coins } set { d.coins = newValue } }
    var stars: [Int: Int] { get { d.stars } set { d.stars = newValue } }
    var totalStars: Int { d.stars.values.reduce(0, +) }
    func boosters(_ id: String) -> Int { d.boosters[id] ?? 0 }

    /// A finished main-path level. Returns what was granted, for the win screen.
    @discardableResult
    func finish(level: Int, kind: Progression.Kind, stars: Int, mistakes: Int, hints: Int) -> WinReward {
        let firstTime = level >= d.level
        let prev = d.stars[level] ?? 0
        d.stars[level] = max(prev, stars)
        let newStars = max(0, stars - prev)
        let garden = kind == .boss ? newStars * 2 : newStars
        d.gardenStars += garden
        // Clean solve (no mistakes, no hints) keeps the streak alive.
        if mistakes == 0 && hints == 0 { d.streak += 1 } else { d.streak = 0 }
        d.bestStreak = max(d.bestStreak, d.streak)
        let mult = Streak.multiplier(d.streak)
        let base = Scoring.coins(kind: kind, stars: stars)
        let coins = firstTime ? Int((Double(base) * mult).rounded()) : base / 4
        d.coins += coins
        var seed = false
        if firstTime { d.level = level + 1; if Meta.seedLevel(level) { d.seeds += 1; seed = true } }
        var racePts = 0
        if firstTime, var r = d.race, r.active { racePts = 1; r.addPlayerWin(); d.race = r }
        Analytics.log("level_win", ["level": level, "stars": stars, "mistakes": mistakes, "hints": hints, "streak": d.streak])
        if firstTime && [10, 25, 50, 100].contains(level) { Analytics.log("level_\(level)_reached") }
        return WinReward(coins: coins, gardenStars: garden, seed: seed, streak: d.streak, multiplier: mult, racePoints: racePts)
    }

    static func screenshotFill(_ p: inout PlayerData) {
        if let v = Launch.int("-gstars") { p.gardenStars = v }
        if let v = Launch.int("-decor") { for o in Decor.all.prefix(v) { p.decor[o.id] = 3 } ; for o in Decor.all.dropFirst(v).prefix(3) { p.decor[o.id] = 1 } }
        if let v = Launch.int("-cards") { for c in Meta.cards.prefix(v) { p.cards[c.id] = 1 } }
        if let v = Launch.int("-streak") { p.streak = v }
        if let v = Launch.int("-seeds") { p.seeds = v }
        if Launch.value("-race") != nil { p.race = RaceState.start(now: Date()); p.race?.debugFill() }
        for l in 1..<max(1, p.level) { p.stars[l] = p.stars[l] ?? (l % 7 == 0 ? 2 : 3) }
    }
}

struct WinReward: Equatable {
    var coins = 0, gardenStars = 0
    var seed = false
    var streak = 0
    var multiplier = 1.0
    var racePoints = 0
}
