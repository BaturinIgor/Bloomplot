import GameKit
import StoreKit
import SwiftUI
import BloomCore

/// Zero-budget growth: Game Center boards, a well-timed rating ask, and a shareable daily result.
enum GameCenter {
    static let starsBoard = "com.dawnwell.bloomplot.lb.stars"
    static let streakBoard = "com.dawnwell.bloomplot.lb.streak"
    private static var ready = false
    /// The system's own sign-in sheet, when it offered one. We never show it unasked, only from the Settings button.
    private static var signIn: UIViewController?

    static func start() {
        guard !Launch.isScreenshot else { return }
        GKLocalPlayer.local.authenticateHandler = { vc, _ in
            // We never force the sign-in sheet: players who skip it just play without boards.
            signIn = vc
            ready = vc == nil && GKLocalPlayer.local.isAuthenticated
            if ready { submit() }
        }
    }

    /// Settings entry (round 5: the store page promised Game Center, the game had no way in).
    static func openBoards() {
        if GKLocalPlayer.local.isAuthenticated { GKAccessPoint.shared.trigger(state: .leaderboards) {}; return }
        // Not signed in: the system sheet if iOS offered one, else one line saying where to sign in
        // (there is no Game Center app to open any more, the old `gamecenter:` link did nothing).
        let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow?.rootViewController
        var top = root
        while let p = top?.presentedViewController { top = p }
        if let vc = signIn, let top, vc.presentingViewController == nil { top.present(vc, animated: true) }
        else { Task { @MainActor in Store.shared.message = L10n.t(.gcSignIn) } }
    }

    static func submit() {
        guard ready else { return }
        let d = Progress.shared.d
        // Never more than the levels won could give (a damaged or edited save must not top the board).
        let stars = min(d.stars.values.reduce(0, +), max(0, d.maxWon) * 3)
        let streak = min(d.bestStreak, max(0, d.maxWon))
        Task {
            try? await GKLeaderboard.submitScore(stars, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [starsBoard])
            try? await GKLeaderboard.submitScore(streak, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [streakBoard])
        }
    }
}

enum RatingAsk {
    /// Ask after a clean 3-star win: the first time on any level from 6 on (round 6: exact levels 9/24/50
    /// with zero mistakes reached too few players, the store page still said "not enough ratings"),
    /// later only on a tricky bed or a big garden; at most once per 90 days and 3 times ever.
    /// True when the rating sheet was requested for this win (so no other system prompt joins it).
    @discardableResult
    static func maybeAsk(level: Int, stars: Int, mistakes: Int) -> Bool {
        guard !Launch.isScreenshot, stars == 3, mistakes == 0, level >= 6 else { return false }
        let ud = UserDefaults.standard
        let count = ud.integer(forKey: "rate_count")
        guard count == 0 || level % 5 == 0 else { return false }
        let last = ud.double(forKey: "rate_last")
        guard count < 3, Date().timeIntervalSince1970 - last > 90 * 86400 else { return false }
        WinCard.whenSettled(after: 3.0) {   // after the coins have counted up, and only while the win card is up
            Diag.mark("rateAsk")
            guard ud.integer(forKey: "rate_count") == count else { return }   // an earlier win already asked
            guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
            SKStoreReviewController.requestReview(in: scene)
            ud.set(count + 1, forKey: "rate_count")
            ud.set(Date().timeIntervalSince1970, forKey: "rate_last")
            Analytics.log("rate_ask", ["level": level])
        }
        return true
    }
}

/// Spoiler-free share: number, time, stars and a row of flowers for a clean solve. Never the board.
enum DailyShare {
    static var link: String { AppInfo.storeURL.absoluteString }
    static func text(number: Int, seconds: Int, stars: Int, hints: Int, mistakes: Int) -> String {
        Daily.shareText(number: number, seconds: seconds, stars: stars, hintsUsed: hints, mistakes: mistakes) + "\n" + link
    }
}

/// Puzzles are built off the main thread ahead of time (next level while the win screen shows,
/// current level while the player is on the home screen), so entering a level never freezes.
enum LevelCache {
    private static var store: [Int: GeneratedPuzzle] = [:]
    private static var pending: Set<Int> = []
    private static let lock = NSLock()
    static var lastTiming = "-"
    // Not .utility: a level the player opens may wait on this queue for its own prefetch, and right after
    // launch the system starves utility work for seconds.
    private static let queue = DispatchQueue(label: "bloomplot.levels", qos: .userInitiated)

    /// Cache key: levels as they are, today's daily as a negative date code (never stale after midnight).
    private static func key(_ level: Int) -> Int {
        guard level == DailyPuzzle.levelCode else { return level }
        let t = DailyPuzzle.today; return -(t.y * 10000 + t.m * 100 + t.d)
    }
    /// Boards made at build time (Resources/Boards/levels.json), read once, off the main thread.
    /// The generator gives the very same board for a level; it stays as the fallback and for levels past the file.
    private static let shipped: [String: GeneratedPuzzle] = {
        guard let url = Bundle.main.url(forResource: "levels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: GeneratedPuzzle].self, from: data) else { return [:] }
        return all
    }()
    private static func build(_ level: Int) -> GeneratedPuzzle {
        if level == DailyPuzzle.levelCode { return DailyPuzzle.puzzle() }
        // A board of the wrong size can only come from a file built by other code: grow the level instead.
        if let g = shipped[String(level)], g.puzzle.size == Progression.spec(level).config.size { return g }
        return Progression.puzzle(level: level)
    }

    static func get(_ level: Int) -> GeneratedPuzzle {
        let k = key(level)
        lock.lock(); let inFlight = pending.contains(k); lock.unlock()
        // A prefetch for this board is already running: wait for it instead of building it twice.
        if inFlight { queue.sync {} }
        lock.lock(); let hit = store.removeValue(forKey: k); lock.unlock()
        return hit ?? build(level)
    }

    /// Board for a level, never built on the main thread. If a prefetch of this very board is running,
    /// wait for it (serial level queue); otherwise build right away on its own thread, so an unrelated
    /// prefetch (the daily) never delays the level the player tapped. The result stays cached, so
    /// backing out and coming in again is instant.
    static func load(_ level: Int) async -> GeneratedPuzzle {
        let k = key(level)
        lock.lock(); let hit = store[k]; let inFlight = pending.contains(k); lock.unlock()
        if let hit { return hit }
        let asked = Date()
        return await withCheckedContinuation { (c: CheckedContinuation<GeneratedPuzzle, Never>) in
            let work = {
                let began = Date()
                lock.lock(); let ready = store[k]; lock.unlock()
                let g = ready ?? build(level)
                lock.lock(); store[k] = g; trim(keep: k)
                // CI reads this: how long the board waited for a thread, and how long it took to make.
                lastTiming = String(format: "wait=%.0f build=%.0f", began.timeIntervalSince(asked) * 1000, Date().timeIntervalSince(began) * 1000)
                lock.unlock()
                c.resume(returning: g)
            }
            if inFlight { queue.async(execute: work) } else { DispatchQueue.global(qos: .userInitiated).async(execute: work) }
        }
    }

    private static func trim(keep k: Int) {
        if store.count > 4, let old = store.keys.filter({ $0 != k }).min(by: { abs($0) < abs($1) }) { store.removeValue(forKey: old) }
    }

    static func prefetch(_ level: Int) {
        guard level >= 1 || level == DailyPuzzle.levelCode else { return }
        let k = key(level)
        lock.lock(); let skip = store[k] != nil || pending.contains(k); if !skip { pending.insert(k) }; lock.unlock()
        guard !skip else { return }
        queue.async {
            let g = build(level)
            lock.lock()
            store[k] = g; pending.remove(k)
            trim(keep: k)
            lock.unlock()
        }
    }
}

enum AppInfo {
    /// App Store id of Bloomplot (App Store Connect → App Information → Apple ID).
    static let appStoreId = "6848620423"
    static var storeURL: URL { URL(string: "https://apps.apple.com/app/id\(appStoreId)")! }
}

/// System sheets (rating, notifications) belong to the win card: they open only while it is on screen and has
/// been there for a moment, never over the next level or the garden.
enum WinCard {
    private static var shownAt: Date?
    static func appeared() { shownAt = Date() }
    static func gone() { shownAt = nil; epoch += 1 }
    private static var epoch = 0
    /// Runs `work` once the card has been up for `after` seconds; gives up if the card is not there within 12 s.
    /// A card that closed in between ends the wait: the question is for the win it was asked on.
    static func whenSettled(after: Double, tries: Int = 24, epoch e: Int? = nil, _ work: @escaping () -> Void) {
        let e = e ?? epoch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard e == epoch else { return }
            if let t = shownAt, Date().timeIntervalSince(t) >= after { work() }
            else if tries > 0 { whenSettled(after: after, tries: tries - 1, epoch: e, work) }
        }
    }
}
