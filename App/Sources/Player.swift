import SwiftUI
import BloomCore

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

    static func balances(_ p: PlayerData) -> [String: Int] { SaveMerge.balances(p) }
    static func setBalances(_ p: inout PlayerData, _ r: [String: Int]) { SaveMerge.setBalances(&p, r) }
    /// Two saves with the same content (the save time doesn't count).
    static func same(_ a: PlayerData, _ b: PlayerData) -> Bool { SaveMerge.same(a, b) }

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
                                               object: NSUbiquitousKeyValueStore.default, queue: nil) { [weak self] _ in
            // Never `queue: .main` here: the store's own thread would wait for the main thread, and the main
            // thread may be waiting for a save that is inside the store.
            DispatchQueue.main.async {
                guard let self, let data = NSUbiquitousKeyValueStore.default.data(forKey: self.key),
                      let remote = try? JSONDecoder().decode(PlayerData.self, from: data) else { return }
                Diag.mark("cloudIn")
                self.absorb(remote)
            }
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

    /// Field-by-field merge of two saves (this device + iCloud); the rules and their tests are in BloomCore.
    static func merge(_ a: PlayerData, _ b: PlayerData) -> PlayerData {
        SaveMerge.merge(a, b) { pack, m in
            if let p = Store.packs.first(where: { $0.id == pack }) { Store.add(p, to: &m) }
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    /// Encoding and the two stores run on one serial queue, in order, off the main thread (the save used
    /// to land on a frame of the win celebration). The main thread NEVER waits for this queue: a system
    /// sheet over the win card makes the app inactive, and a blocked main thread there is a frozen game.
    /// `then` runs on the save queue when the bytes are in both stores.
    private static let saveQueue = DispatchQueue(label: "bloomplot.save", qos: .userInitiated)
    func saveNow(then: (() -> Void)? = nil) {
        guard !Launch.isScreenshot || PerfProbe.enabled else { then?(); return }
        saveWork?.cancel()
        var copy = d; copy.savedAt = Date().timeIntervalSince1970; lastSavedAt = copy.savedAt
        // The perf run pays the real cost of a save but writes beside the real one, so its runs stay independent.
        let key = PerfProbe.enabled ? "player_perf" : self.key
        Self.saveQueue.async {
            if let data = try? JSONEncoder().encode(copy) {
                UserDefaults.standard.set(data, forKey: key)
                NSUbiquitousKeyValueStore.default.set(data, forKey: key)
            }
            then?()
        }
    }
    /// The app is leaving the screen: save, and ask the system for the few moments the write needs.
    func saveOnLeave() {
        Diag.mark("leave")
        var task = UIBackgroundTaskIdentifier.invalid
        let end = { DispatchQueue.main.async { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } } }
        task = UIApplication.shared.beginBackgroundTask(withName: "save") { end() }
        saveNow { end() }
    }
    /// For a purchase: the grant is on disk before the transaction is finished.
    func saved() async { await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in saveNow { c.resume() } } }

    // MARK: convenience
    var level: Int { get { d.level } set { d.level = newValue } }
    var coins: Int { get { d.coins } set { d.coins = newValue } }
    var stars: [Int: Int] { get { d.stars } set { d.stars = newValue } }
    var totalStars: Int { d.stars.values.reduce(0, +) }
    func boosters(_ id: String) -> Int { d.boosters[id] ?? 0 }

    /// A finished main-path level. Returns what was granted, for the win screen.
    @discardableResult
    func finish(level: Int, kind: Progression.Kind, stars: Int, mistakes: Int, hints: Int) -> WinReward {
        // One write to `d` for the whole win: each assignment used to run the ledger, publish to every
        // screen and re-arm the save on its own (eight times on the frame the win celebration starts).
        Diag.mark("fin0")
        var m = d
        let firstTime = level > m.maxWon && level >= m.level
        let prev = m.stars[level] ?? 0
        m.stars[level] = max(prev, stars)
        let newStars = max(0, stars - prev)
        let garden = kind == .boss ? newStars * 2 : newStars
        m.gardenStars += garden
        // Clean first-time solve (no mistakes, no hints) grows the streak; replays never change it.
        var lost = 0
        if firstTime {
            if mistakes == 0 && hints == 0 { m.streak += 1 } else { if m.streak >= 3 { lost = m.streak }; m.streak = 0 }
            m.maxWon = max(m.maxWon, level)
        }
        m.bestStreak = max(m.bestStreak, m.streak)
        let mult = Streak.multiplier(m.streak)
        let base = Scoring.coins(kind: kind, stars: stars)
        let coins = firstTime ? Int((Double(base) * mult).rounded()) : base / 4
        m.coins += coins
        var seed = false
        if firstTime { m.level = level + 1; if Meta.seedLevel(level) { m.seeds += 1; seed = true } }
        var racePts = 0
        if firstTime, var r = m.race, r.active { racePts = 1; r.addPlayerWin(); m.race = r }
        // Funnel event only for first wins; replays are counted apart.
        Diag.mark("fin1")
        d = m
        Diag.mark("fin2")
        var info: [String: Any] = ["level": level, "stars": stars, "mistakes": mistakes, "hints": hints, "streak": m.streak]
        // Every 5th level also says what the player holds, so the economy sim can be checked against real players.
        if firstTime && level % 5 == 0 { info["coins"] = m.coins; info["dew"] = m.dew; info["garden_stars"] = m.gardenStars }
        Analytics.log(firstTime ? "level_win" : "level_replay_win", info)
        if firstTime && [10, 25, 50, 100].contains(level) { Analytics.log("level_\(level)_reached") }
        return WinReward(coins: coins, gardenStars: garden, seed: seed, streak: m.streak, multiplier: mult, racePoints: racePts, firstTime: firstTime, lostStreak: lost)
    }

    static func screenshotFill(_ p: inout PlayerData) {
        if let v = Launch.int("-gstars") { p.gardenStars = v }
        if let v = Launch.int("-coins") { p.coins = v }
        if Launch.value("-golden") != nil { for o in Decor.all { p.decor[o.id] = 2 } }
        if let v = Launch.int("-decor") { let ds = Garden.all.flatMap(\.decor); for o in ds.prefix(v) { p.decor[o.id] = 3 }
            if Launch.value("-bare") == nil { for o in ds.dropFirst(v).prefix(3) { p.decor[o.id] = 1 } } }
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
