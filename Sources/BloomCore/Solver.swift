/// Exact solver: counts solutions (up to a limit). Used to prove that a board has exactly one answer.
/// Row by row, each row picks a bitmask of `perUnit` non-touching columns.
public enum Solver {
    public static func solutions(_ p: Puzzle, limit: Int = 2) -> [[Int]] {
        let n = p.size, k = p.perUnit
        let stones = Set(p.stones), givens = Set(p.givens)

        var masks: [Int] = []
        for m in 0..<(1 << n) where m.nonzeroBitCount == k && (m & (m >> 1)) == 0 { masks.append(m) }

        var rowOptions = [[Int]](repeating: [], count: n)
        for r in 0..<n {
            var stoneMask = 0, givenMask = 0
            for c in 0..<n {
                if stones.contains(r * n + c) { stoneMask |= 1 << c }
                if givens.contains(r * n + c) { givenMask |= 1 << c }
            }
            rowOptions[r] = masks.filter { $0 & stoneMask == 0 && $0 & givenMask == givenMask }
        }

        // regionLeft[r][g]: free cells of bed g in rows r..<n
        var regionLeft = [[Int]](repeating: [Int](repeating: 0, count: n), count: n + 1)
        for r in stride(from: n - 1, through: 0, by: -1) {
            regionLeft[r] = regionLeft[r + 1]
            for c in 0..<n where !stones.contains(r * n + c) { regionLeft[r][p.regions[r * n + c]] += 1 }
        }

        var colCount = [Int](repeating: 0, count: n)
        var regCount = [Int](repeating: 0, count: n)
        var current: [Int] = []
        var found: [[Int]] = []

        func rec(_ r: Int, _ prev: Int) {
            if found.count >= limit { return }
            if r == n {
                if colCount.allSatisfy({ $0 == k }) && regCount.allSatisfy({ $0 == k }) { found.append(current.sorted()) }
                return
            }
            let block = prev | (prev << 1) | (prev >> 1)
            let rowsLeft = n - r - 1
            for m in rowOptions[r] where m & block == 0 {
                var ok = true
                var placed: [Int] = []
                var mm = m
                while mm != 0 {
                    let c = mm.trailingZeroBitCount
                    mm &= mm - 1
                    let i = r * n + c
                    let g = p.regions[i]
                    if colCount[c] >= k || regCount[g] >= k { ok = false }
                    colCount[c] += 1; regCount[g] += 1
                    placed.append(i)
                }
                if ok {
                    // Columns: a column can still take at most every other row.
                    for c in 0..<n {
                        let need = k - colCount[c]
                        let cap = (m >> c) & 1 == 1 ? rowsLeft / 2 : (rowsLeft + 1) / 2
                        if need > cap { ok = false; break }
                    }
                }
                if ok {
                    for g in 0..<n where k - regCount[g] > regionLeft[r + 1][g] { ok = false; break }
                }
                if ok {
                    current.append(contentsOf: placed)
                    rec(r + 1, m)
                    current.removeLast(placed.count)
                }
                for i in placed { colCount[i % n] -= 1; regCount[p.regions[i]] -= 1 }
                if found.count >= limit { return }
            }
        }
        rec(0, 0)
        return found
    }

    public static func isUnique(_ p: Puzzle) -> Bool { solutions(p, limit: 2).count == 1 }
}
