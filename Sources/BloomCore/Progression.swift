/// Difficulty curve of the main path: saw-tooth (every 5th level harder, every 20th a «boss» bed),
/// bigger boards over time, stones from level 41, «two per row» bosses from level 200.
public enum Progression {
    public enum Kind: String, Codable, Sendable { case normal, hard, boss }

    public struct Spec: Codable, Hashable, Sendable {
        public var level: Int
        public var kind: Kind
        public var config: GeneratorConfig
    }

    /// Main-path salt. Changing it changes every level, so never change it after release.
    public static let salt: UInt64 = 0xB100_3D9A_0001

    public static func kind(_ level: Int) -> Kind {
        if level % 20 == 0 { return .boss }
        if level % 5 == 0 { return .hard }
        return .normal
    }

    public static func spec(_ level: Int) -> Spec {
        let kind = kind(level)
        var size: Int
        var lo: Technique, hi: Technique
        var minScore = 0, maxScore = Int.max
        var givens = false
        switch level {
        case ...3:    size = 5; lo = .lastSpot; hi = .lastSpot; givens = true
        case ...10:   size = 5; lo = .lastSpot; hi = .confinement; givens = true
        case ...25:   size = 6; lo = .lastSpot; hi = .confinement
        case ...45:   size = 6; lo = .confinement; hi = .confinement
        case ...70:   size = 7; lo = .confinement; hi = .groupConfinement
        case ...110:  size = 7; lo = .confinement; hi = .groupConfinement; minScore = 14
        case ...160:  size = 8; lo = .confinement; hi = .groupConfinement; minScore = 18
        case ...240:  size = 8; lo = .groupConfinement; hi = .contradiction
        case ...350:  size = 9; lo = .groupConfinement; hi = .contradiction
        default:      size = level % 3 == 0 ? 10 : 9; lo = .groupConfinement; hi = .contradiction; minScore = 30
        }
        // Ceiling of a normal level here; tricky beds and bosses are measured against it.
        let normalCeil = max(minScore + 10, 8 + level / 6)
        let trickyCeil = normalCeil + 4 + max(4, normalCeil / 5)
        switch kind {
        case .normal: if level > 10 { maxScore = normalCeil }
        case .hard:
            lo = min(.contradiction, Technique(rawValue: lo.rawValue + 1)!); hi = max(hi, lo)
            if level > 120 { hi = .contradiction }   // 8×8 group-only boards can't reach the tricky band
            // «Tricky bed» must be noticeably harder than its neighbours, not just a different technique label.
            // Band = normal ceiling + 4 … + a third more (round 5: tricky beds fell into the normal band,
            // or spiked 3× above it). Bosses start right above this band.
            if level > 10 { minScore = max(minScore, normalCeil + 4); maxScore = trickyCeil }
        case .boss:
            size = min(10, size + 1)
            lo = min(.contradiction, Technique(rawValue: lo.rawValue + 1)!)
            // Early bosses: a step up, not a wall. No what-if chains before level 100, and a score cap
            // that the golden-sprout pass enforces.
            hi = level < 100 ? max(lo, .groupConfinement) : .contradiction
            maxScore = min(level < 60 ? 45 : level < 200 ? 80 : 120, trickyCeil + 24)   // a step, not a 3× wall
            // Always above the tricky beds around it (round 5: boss 100 scored below tricky 90).
            minScore = max(minScore, trickyCeil + 1)
            givens = true
        }
        var perUnit = 1
        if kind == .boss && level >= 200 && level % 40 == 0 { perUnit = 2; size = 10; lo = .lastSpot; hi = .contradiction; minScore = trickyCeil + 1; maxScore = trickyCeil + 40; givens = true }
        let stones = level > 40 && level % 3 == 1 ? min(3, 1 + level / 150) : 0
        let cfg = GeneratorConfig(size: size, perUnit: perUnit, stones: stones, minTechnique: lo, maxTechnique: hi,
                                  allowGivens: givens, minScore: minScore, maxScore: maxScore)
        return Spec(level: level, kind: kind, config: cfg)
    }

    public static func puzzle(level: Int) -> GeneratedPuzzle {
        Generator.make(spec(level).config, seed: SplitMix64.seed(salt, UInt64(level)))
    }
}

/// Stars for a finished board.
public enum Scoring {
    /// 3 stars: no hints and at most one mistake. 2 stars: at most one hint or three mistakes. Otherwise 1.
    public static func stars(mistakes: Int, hintsUsed: Int) -> Int {
        if hintsUsed == 0 && mistakes <= 1 { return 3 }
        if hintsUsed <= 1 && mistakes <= 3 { return 2 }
        return 1
    }

    /// Coins for a level: base by kind + bonus per star.
    public static func coins(kind: Progression.Kind, stars: Int) -> Int {
        let base = switch kind { case .normal: 20; case .hard: 35; case .boss: 60 }
        return base + 5 * stars
    }

    /// Renovation stars (the garden currency) = stars earned.
    public static func gardenStars(stars: Int, kind: Progression.Kind) -> Int { kind == .boss ? stars * 2 : stars }
}

/// One shared puzzle per day for everybody, with a Wordle-style share line.
public enum Daily {
    public static let salt: UInt64 = 0xDA11_7000_0001
    /// Day 1 of the daily numbering (for «Bloomplot #123»).
    public static let epoch = (year: 2026, month: 12, day: 1)

    /// weekday: 1 = Monday … 7 = Sunday. The daily opens early (level 12), so it stays friendly:
    /// weekdays at most a short chain of group reasoning (score ≤ 30), the weekend a bit longer (≤ 40),
    /// never "what if" contradictions. Golden sprouts may be added to keep it inside the window.
    public static func config(weekday: Int) -> GeneratorConfig {
        switch weekday {
        case 1: return GeneratorConfig(size: 7, minTechnique: .confinement, maxTechnique: .confinement, allowGivens: true, maxScore: 24)
        case 2, 3, 4, 5: return GeneratorConfig(size: 8, minTechnique: .confinement, maxTechnique: .groupConfinement, allowGivens: true, maxScore: 30)
        default: return GeneratorConfig(size: 8, minTechnique: .groupConfinement, maxTechnique: .groupConfinement, allowGivens: true, maxScore: 40)
        }
    }

    public static func puzzle(year: Int, month: Int, day: Int) -> GeneratedPuzzle {
        let wd = weekday(year: year, month: month, day: day)
        return Generator.make(config(weekday: wd), seed: SplitMix64.seed(salt, UInt64(year), UInt64(month), UInt64(day)))
    }

    /// Days since epoch + 1. Works without Foundation so the core stays portable.
    public static func number(year: Int, month: Int, day: Int) -> Int {
        dayIndex(year, month, day) - dayIndex(epoch.year, epoch.month, epoch.day) + 1
    }

    public static func weekday(year: Int, month: Int, day: Int) -> Int {
        // 1970-01-01 was a Thursday (4).
        let d = dayIndex(year, month, day)
        return ((d % 7) + 7 + 3) % 7 + 1
    }

    /// Days since 1970-01-01 (proleptic Gregorian).
    static func dayIndex(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// e.g. "Bloomplot #42 🌸 1:07 ⭐⭐⭐" plus a row of flowers that shows how clean the solve was.
    public static func shareText(number: Int, seconds: Int, stars: Int, hintsUsed: Int, mistakes: Int, title: String = "Bloomplot") -> String {
        let time = "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
        let starLine = String(repeating: "⭐", count: stars)
        var garden = String(repeating: "🌸", count: max(0, 5 - min(5, mistakes + hintsUsed)))
        garden += String(repeating: "🌱", count: min(5, mistakes + hintsUsed))
        return "\(title) #\(number) 🌼 \(time) \(starLine)\n\(garden)"
    }
}

/// The boards the golden test pins: one of every kind and size band, and three dailies.
public enum Golden {
    public static let levels = [1, 7, 20, 43, 100, 120, 200, 241, 280, 300, 320]
    public static let days = [(2026, 12, 25), (2027, 1, 3), (2027, 3, 14)]
}
