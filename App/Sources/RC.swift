import Foundation
import BloomCore
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseRemoteConfig)
import FirebaseRemoteConfig
#endif

/// Numbers that can be tuned without an app update (Firebase Remote Config).
/// Every key ships with the value the game had before, so offline, in screenshots and without
/// Firebase the game behaves exactly as built. Fetched values are applied at the NEXT launch:
/// prices and prizes never change in the middle of a session.
enum RC {
    static let defaults: [String: String] = [
        // Rewarded-ad views a day, per place.
        "cap_shop_coins": "3", "cap_win_double": "5", "cap_free_hint": "3", "cap_free_automark": "2",
        "cap_free_magic": "1", "cap_keep_streak": "1",
        "shop_ad_coins": "50",
        // Daily puzzle prize and the dates of the doubled-prize event (MM-DD, local date; may wrap the year).
        "daily_coins": "150", "daily_dew": "3",
        "event_from": "12-20", "event_to": "01-18", "event_mult": "2",
        // Race prizes by place (1, 2, 3, the rest).
        "race_coins": "500,300,180,80", "race_dew": "10,5,3,0",
        // Coins per star for the golden stage, by garden.
        "gold_per_star": "40,40,40,40,40",
        // Booster prices (coins each; packs are ×3) and the level of the one starter-pack offer.
        "price_hint": "150", "price_automark": "120", "price_magic": "250",
        // 12, not 7: by the sim few installs reach 15, and at 7 the offer met players who had not run out of anything.
        "offer_level": "12",
        // The level that opens the daily puzzle (kept at 10 until the daily has an easy tier).
        "unlock_daily": "10",
    ]

    private static var live = false
    /// The first read of ANY key takes a snapshot of ALL keys, kept until the app closes: prices never flip
    /// in mid-session when a late `activate` lands, and one session never mixes two sets (a price from the
    /// new set with a prize from the old one).
    private static var memo: [String: String] = [:]
    private static let memoLock = NSLock()

    static func start() {
        #if canImport(FirebaseRemoteConfig) && canImport(FirebaseCore)
        guard !Launch.isScreenshot, FirebaseApp.app() != nil else { return }
        let rc = RemoteConfig.remoteConfig()
        var d: [String: NSObject] = [:]
        for (k, v) in defaults { d[k] = v as NSString }
        rc.setDefaults(d)
        live = true
        // What an earlier session fetched becomes active now; this session's fetch waits for the next launch.
        rc.activate { _, _ in
            rc.fetch { _, _ in }
        }
        #endif
    }

    static func string(_ key: String) -> String {
        memoLock.lock(); defer { memoLock.unlock() }
        #if canImport(FirebaseRemoteConfig)
        if live, memo.isEmpty {
            let rc = RemoteConfig.remoteConfig()
            for (k, shipped) in defaults {
                let v: String? = rc.configValue(forKey: k).stringValue
                if let v, !v.isEmpty { memo[k] = v } else { memo[k] = shipped }
            }
        }
        #endif
        return memo[key] ?? defaults[key] ?? ""
    }

    /// Bounds for the lists: a typing slip in the console must not become a coin wall or a coin flood.
    private static let listBounds: [String: ClosedRange<Int>] = [
        "gold_per_star": 10...200, "race_coins": 0...2000, "race_dew": 0...30,
    ]

    /// A whole number within sane bounds; anything unreadable falls back to the shipped value.
    static func int(_ key: String, min lo: Int = 0, max hi: Int = 1_000_000) -> Int {
        Config.int(string(key), shipped: Int(defaults[key] ?? "") ?? 0, lo: lo, hi: hi)
    }

    /// A comma list of whole numbers with exactly `count` items, else the shipped list.
    static func ints(_ key: String, count: Int) -> [Int] {
        let shipped = (defaults[key] ?? "").split(separator: ",").compactMap { Int($0) }
        return Config.ints(string(key), shipped: shipped, count: count, bounds: listBounds[key] ?? 0...1_000_000)
    }

    /// True while today (local date) is inside the event window from `event_from` to `event_to`.
    static var eventOn: Bool {
        // Gregorian on purpose: a phone set to the Buddhist, Persian or Hebrew calendar has other months.
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: Date())
        return Config.inWindow(from: string("event_from"), to: string("event_to"), month: c.month ?? 0, day: c.day ?? 0)
    }
}
