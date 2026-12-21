import Foundation

/// Reading of tunable numbers (Remote Config strings) kept apart from Firebase, so it is tested on Linux.
/// A value that cannot be read, or lies outside its bounds, never reaches the game.
public enum Config {
    /// A whole number clamped to `lo...hi`; anything unreadable gives the shipped value.
    public static func int(_ raw: String?, shipped: Int, lo: Int = 0, hi: Int = 1_000_000) -> Int {
        guard let raw, let v = Int(raw.trimmingCharacters(in: .whitespaces)) else { return shipped }
        return Swift.min(hi, Swift.max(lo, v))
    }

    /// A comma list of whole numbers with exactly `count` items, each inside `bounds`; else the shipped list.
    /// A list is taken whole or not at all: one bad item must not mix new prices with old ones.
    public static func ints(_ raw: String?, shipped: [Int], count: Int, bounds: ClosedRange<Int> = 0...1_000_000) -> [Int] {
        guard let raw else { return shipped }
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        let v = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard v.count == parts.count, v.count == count, v.allSatisfy({ bounds.contains($0) }) else { return shipped }
        return v
    }

    /// "MM-DD" as month × 100 + day, or nil.
    public static func monthDay(_ s: String) -> Int? {
        let p = s.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard p.count == 2, let m = p[0], let d = p[1], (1...12).contains(m), (1...31).contains(d) else { return nil }
        return m * 100 + d
    }

    /// True when the gregorian date (month, day) lies inside the window "MM-DD"…"MM-DD", both ends included.
    /// The window may wrap the year (12-20 … 01-18). Unreadable ends mean "no event".
    public static func inWindow(from: String, to: String, month: Int, day: Int) -> Bool {
        guard let a = monthDay(from), let b = monthDay(to) else { return false }
        let t = month * 100 + day
        return a <= b ? (a...b).contains(t) : (t >= a || t <= b)
    }
}

/// Numbers of the economy that are not tunable remotely and are repeated by the sim (tools/sim).
public enum Economy {
    /// After the last garden: every `starChestStars` garden stars open a chest with a seed and coins.
    public static let starChestStars = 25
    public static let starChestCoins = 100
}
