/// Deterministic random numbers. Levels and the daily puzzle are generated from a seed,
/// so every device gets the same board. We never use the standard library's shuffles,
/// because their algorithms may change between Swift versions.
public struct SplitMix64: Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform integer in 0..<bound (bound > 0).
    public mutating func int(below bound: Int) -> Int {
        precondition(bound > 0)
        let b = UInt64(bound)
        let limit = UInt64.max - UInt64.max % b
        while true {
            let v = next()
            if v < limit { return Int(v % b) }
        }
    }

    public mutating func chance(_ p: Double) -> Bool {
        Double(next() >> 11) / Double(1 << 53) < p
    }

    public mutating func shuffle<T>(_ a: inout [T]) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = int(below: i + 1)
            if i != j { a.swapAt(i, j) }
        }
    }

    public mutating func pick<T>(_ a: [T]) -> T { a[int(below: a.count)] }
}

public extension SplitMix64 {
    /// Mixes several numbers into one seed (levels, dates, salts).
    static func seed(_ parts: UInt64...) -> UInt64 {
        var r = SplitMix64(seed: 0x5EED_B100_4D00)
        var acc: UInt64 = 0
        for p in parts {
            acc ^= p &+ r.next()
            var m = SplitMix64(seed: acc)
            acc = m.next()
        }
        return acc
    }
}
