import GameKit
import StoreKit
import SwiftUI
import BloomCore

/// Zero-budget growth: Game Center boards, a well-timed rating ask, and a shareable daily result.
enum GameCenter {
    static let starsBoard = "com.dawnwell.bloomplot.lb.stars"
    static let streakBoard = "com.dawnwell.bloomplot.lb.streak"
    private static var ready = false

    static func start() {
        guard !Launch.isScreenshot else { return }
        GKLocalPlayer.local.authenticateHandler = { vc, _ in
            // We never force the sign-in sheet: players who skip it just play without boards.
            ready = vc == nil && GKLocalPlayer.local.isAuthenticated
            if ready { submit() }
        }
    }

    static func submit() {
        guard ready else { return }
        let d = Progress.shared.d
        let stars = d.stars.values.reduce(0, +)
        Task {
            try? await GKLeaderboard.submitScore(stars, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [starsBoard])
            try? await GKLeaderboard.submitScore(d.bestStreak, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [streakBoard])
        }
    }
}

enum RatingAsk {
    /// Ask only after a clean 3-star win on chosen levels, at most once per 90 days and 3 times ever.
    static let levels: Set<Int> = [9, 24, 50, 90, 150]
    static func maybeAsk(level: Int, stars: Int, mistakes: Int) {
        guard !Launch.isScreenshot, stars == 3, mistakes == 0, levels.contains(level) else { return }
        let ud = UserDefaults.standard
        let count = ud.integer(forKey: "rate_count")
        let last = ud.double(forKey: "rate_last")
        guard count < 3, Date().timeIntervalSince1970 - last > 90 * 86400 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
            SKStoreReviewController.requestReview(in: scene)
            ud.set(count + 1, forKey: "rate_count")
            ud.set(Date().timeIntervalSince1970, forKey: "rate_last")
            Analytics.log("rate_ask", ["level": level])
        }
    }
}

/// Wordle-style text: the board as coloured squares with a flower on every planted cell.
enum DailyShare {
    static let link = "https://baturinigor.github.io/bloomplot/"
    private static let squares = ["🟥", "🟧", "🟨", "🟩", "🟦", "🟪", "🟫", "⬜", "🟩", "🟦"]

    static func text(puzzle: Puzzle, solution: [Int], seconds: Int, mistakes: Int) -> String {
        let n = puzzle.size
        let flowers = Set(solution)
        var rows: [String] = []
        for r in 0..<n {
            var line = ""
            for c in 0..<n {
                let i = r * n + c
                line += flowers.contains(i) ? "🌸" : squares[puzzle.regions[i] % squares.count]
            }
            rows.append(line)
        }
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        let clean = mistakes == 0 ? " ✨" : ""
        return "Bloomplot #\(DailyPuzzle.number)  ⏱ \(time)\(clean)\n" + rows.joined(separator: "\n") + "\n" + link
    }
}
