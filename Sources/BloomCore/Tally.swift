/// A per-device counter for one spendable balance (coins, dew, stars, boosters…).
/// Each device only ever grows its own `earned` and `spent` entries, so two saves merge
/// by taking the max per device and nothing earned or spent on either device is lost.
public struct Tally: Codable, Equatable {
    public var earned: [String: Int] = [:]
    public var spent: [String: Int] = [:]
    public init(earned: [String: Int] = [:], spent: [String: Int] = [:]) { self.earned = earned; self.spent = spent }

    public var net: Int { earned.values.reduce(0, +) - spent.values.reduce(0, +) }

    public mutating func record(_ delta: Int, device: String) {
        if delta > 0 { earned[device, default: 0] += delta } else if delta < 0 { spent[device, default: 0] -= delta }
    }

    public static func merge(_ a: Tally, _ b: Tally) -> Tally {
        Tally(earned: a.earned.merging(b.earned, uniquingKeysWith: max), spent: a.spent.merging(b.spent, uniquingKeysWith: max))
    }
}

public enum Ledger {
    /// Record every change between two balance snapshots for this device.
    public static func record(_ tallies: inout [String: Tally], old: [String: Int], new: [String: Int], device: String) {
        for k in Set(old.keys).union(new.keys) {
            let d = (new[k] ?? 0) - (old[k] ?? 0)
            if d != 0 { tallies[k, default: Tally()].record(d, device: device) }
        }
    }

    public static func merge(_ a: [String: Tally], _ b: [String: Tally]) -> [String: Tally] {
        a.merging(b) { Tally.merge($0, $1) }
    }

    /// Balances implied by the tallies on top of the starting values.
    public static func balances(base: [String: Int], tallies: [String: Tally]) -> [String: Int] {
        var r = base
        for (k, t) in tallies { r[k] = (base[k] ?? 0) + t.net }
        return r
    }

    /// Daily keys "y-m-d" sorted by date (string order puts 2026-12-10 before 2026-12-9).
    public static func sortedDays(_ keys: [String]) -> [String] {
        func n(_ s: String) -> Int {
            let p = s.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? p[0] * 10000 + p[1] * 100 + p[2] : 0
        }
        return keys.sorted { n($0) < n($1) }
    }
}
