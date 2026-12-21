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
    /// Purchase journal: StoreKit transaction id -> pack id. Survives iCloud merges so paid items are never lost.
    var paidTx: [String: String] = [:]
    /// Levels already won once (replays don't feed the clean streak).
    var maxWon = 0
    /// Per-device earned/spent counters for every balance, so iCloud merges never lose or duplicate currency.
    var tallies: [String: Tally] = [:]
    /// One-time things that already happened (album prizes paid, starter offer shown…). Merged as a union.
    var flags: Set<String> = []
    /// Share text of today's daily (so it can be shared again after closing the win screen).
    var dailyShare: [String: String] = [:]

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
        paidTx = v(.paidTx, [:]); maxWon = v(.maxWon, max(0, level - 1))
        tallies = v(.tallies, [:]); flags = v(.flags, []); dailyShare = v(.dailyShare, [:])
    }
}

/// Saved progress. One shared instance; views observe it.
final class Progress: ObservableObject {
    static let shared = Progress()
    @Published var d: PlayerData {
        didSet {
            guard !quiet, d != oldValue else { return }
            // Every local change to a balance is written into this device's tally.
            var nd = d
            Ledger.record(&nd.tallies, old: Progress.balances(oldValue), new: Progress.balances(d), device: Progress.device)
            if nd != d { quiet = true; d = nd; quiet = false }
            scheduleSave()
        }
    }

    private let key = "player_v1"
    private var saveWork: DispatchWorkItem?
    private var quiet = false
    private var lastSavedAt: Double = 0

    /// Stable id of this install (only used as a tally key).
    static let device: String = {
        // identifierForVendor differs on every physical device, also after a backup restore or Quick Start,
        // so two phones never share one tally key.
        let ud = UserDefaults.standard
        let vendor = UIDevice.current.identifierForVendor.map { String($0.uuidString.prefix(8)) }
        if let v = vendor { ud.set(v, forKey: "device_id"); return v }
        if let id = ud.string(forKey: "device_id") { return id }
        let id = String(UUID().uuidString.prefix(8)); ud.set(id, forKey: "device_id"); return id
    }()

    static func balances(_ p: PlayerData) -> [String: Int] {
        var r = ["coins": p.coins, "dew": p.dew, "gardenStars": p.gardenStars, "seeds": p.seeds]
        for (k, v) in p.boosters { r["b_" + k] = v }
        return r
    }
    static func setBalances(_ p: inout PlayerData, _ r: [String: Int]) {
        p.coins = r["coins"] ?? p.coins; p.dew = r["dew"] ?? p.dew
        p.gardenStars = r["gardenStars"] ?? p.gardenStars; p.seeds = r["seeds"] ?? p.seeds
        for (k, v) in r where k.hasPrefix("b_") { p.boosters[String(k.dropFirst(2))] = max(0, v) }
    }
    /// Two saves with the same content (the save time doesn't count).
    static func same(_ a: PlayerData, _ b: PlayerData) -> Bool { var x = a, y = b; x.savedAt = 0; y.savedAt = 0; return x == y }

    private init() {
        let ud = UserDefaults.standard
        var local = (ud.data(forKey: key)).flatMap { try? JSONDecoder().decode(PlayerData.self, from: $0) } ?? PlayerData()
        // Migrate the very first prototype keys.
        if ud.data(forKey: key) == nil, ud.integer(forKey: "level") > 1 { local.level = ud.integer(forKey: "level") }
        // Saves from before the tallies: what differs from the starting balances counts as this device's.
        if local.tallies.isEmpty {
            Ledger.record(&local.tallies, old: Progress.balances(PlayerData()), new: Progress.balances(local), device: Progress.device)
        }
        for f in ["starter_offer_shown"] + Meta.albums.map({ "album_done_\($0)" }) where ud.bool(forKey: f) { local.flags.insert(f) }
        lastSavedAt = local.savedAt
        if !Launch.isScreenshot {
            let cloud = NSUbiquitousKeyValueStore.default
            cloud.synchronize()
            if let data = cloud.data(forKey: key), let remote = try? JSONDecoder().decode(PlayerData.self, from: data),
               !Progress.same(remote, local) { local = Progress.merge(local, remote) }
        }
        if let lv = Launch.int("-level") { local.level = max(local.level, lv); local.tutorialDone = Launch.value("-screen") != "tutorial"; local.seenIntro = true }
        if Launch.isScreenshot { Progress.screenshotFill(&local) }
        d = local
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: NSUbiquitousKeyValueStore.default, queue: .main) { [weak self] _ in
            guard let self, let data = NSUbiquitousKeyValueStore.default.data(forKey: self.key),
                  let remote = try? JSONDecoder().decode(PlayerData.self, from: data) else { return }
            self.absorb(remote)
        }
    }

    /// Take in a save another device pushed to iCloud. Saves back only if the result adds something
    /// the remote copy doesn't have, so two open devices don't bounce the same data forever.
    private func absorb(_ remote: PlayerData) {
        guard !Progress.same(remote, d) else { return }
        var local = d; local.savedAt = lastSavedAt
        var m = Progress.merge(local, remote)
        m.savedAt = d.savedAt
        guard !Progress.same(m, d) else { return }
        quiet = true; d = m; quiet = false
        if !Progress.same(m, remote) { scheduleSave() } else {
            if let data = try? JSONEncoder().encode(m) { UserDefaults.standard.set(data, forKey: key) }
        }
    }

    /// Field-by-field merge of two saves (this device + iCloud). Progress fields take the best of both;
    /// balances are rebuilt from both devices' tallies (nothing earned or spent anywhere is lost);
    /// settings and the race come from the newer save.
    static func merge(_ a: PlayerData, _ b: PlayerData) -> PlayerData {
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
            for (tx, pack) in older.paidTx where newer.paidTx[tx] == nil {
                if let p = Store.packs.first(where: { $0.id == pack }) { Store.add(p, to: &m) }
            }
        }
        return m
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow() {
        guard !Launch.isScreenshot else { return }
        var copy = d; copy.savedAt = Date().timeIntervalSince1970; lastSavedAt = copy.savedAt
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
        let firstTime = level > d.maxWon && level >= d.level
        let prev = d.stars[level] ?? 0
        d.stars[level] = max(prev, stars)
        let newStars = max(0, stars - prev)
        let garden = kind == .boss ? newStars * 2 : newStars
        d.gardenStars += garden
        // Clean first-time solve (no mistakes, no hints) grows the streak; replays never change it.
        var lost = 0
        if firstTime {
            if mistakes == 0 && hints == 0 { d.streak += 1 } else { if d.streak >= 3 { lost = d.streak }; d.streak = 0 }
            d.maxWon = max(d.maxWon, level)
        }
        d.bestStreak = max(d.bestStreak, d.streak)
        let mult = Streak.multiplier(d.streak)
        let base = Scoring.coins(kind: kind, stars: stars)
        let coins = firstTime ? Int((Double(base) * mult).rounded()) : base / 4
        d.coins += coins
        var seed = false
        if firstTime { d.level = level + 1; if Meta.seedLevel(level) { d.seeds += 1; seed = true } }
        var racePts = 0
        if firstTime, var r = d.race, r.active { racePts = 1; r.addPlayerWin(); d.race = r }
        // Funnel event only for first wins; replays are counted apart.
        var info: [String: Any] = ["level": level, "stars": stars, "mistakes": mistakes, "hints": hints, "streak": d.streak]
        // Every 5th level also says what the player holds, so the economy sim can be checked against real players.
        if firstTime && level % 5 == 0 { info["coins"] = d.coins; info["dew"] = d.dew; info["garden_stars"] = d.gardenStars }
        Analytics.log(firstTime ? "level_win" : "level_replay_win", info)
        if firstTime && [10, 25, 50, 100].contains(level) { Analytics.log("level_\(level)_reached") }
        return WinReward(coins: coins, gardenStars: garden, seed: seed, streak: d.streak, multiplier: mult, racePoints: racePts, firstTime: firstTime, lostStreak: lost)
    }

    static func screenshotFill(_ p: inout PlayerData) {
        if let v = Launch.int("-gstars") { p.gardenStars = v }
        if let v = Launch.int("-coins") { p.coins = v }
        if Launch.value("-golden") != nil { for o in Decor.all { p.decor[o.id] = 2 } }
        if let v = Launch.int("-decor") { let ds = Garden.all.flatMap(\.decor); for o in ds.prefix(v) { p.decor[o.id] = 3 } ; for o in ds.dropFirst(v).prefix(3) { p.decor[o.id] = 1 } }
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
    var dew = 0
    var streak = 0
    var multiplier = 1.0
    var racePoints = 0
    var firstTime = false
    /// Clean streak that this win broke (≥ 3): the win screen offers to keep it once.
    var lostStreak = 0
}
