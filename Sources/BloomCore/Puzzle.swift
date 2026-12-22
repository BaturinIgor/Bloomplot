/// A garden board. Cells are numbered row by row: index = row * size + col.
/// Rules (Queens / Star Battle): every row, column and region (garden bed) holds exactly
/// `perUnit` sprouts, and no two sprouts touch, not even diagonally.
public struct Puzzle: Codable, Hashable, Sendable {
    public var size: Int
    /// Sprouts per row, column and bed: 1 normally, 2 in the «two per row» variant.
    public var perUnit: Int
    /// Bed id of every cell, values 0..<size.
    public var regions: [Int]
    /// Stone cells: nothing can be planted there.
    public var stones: [Int]
    /// Golden sprouts planted from the start.
    public var givens: [Int]
    /// The unique solution, sorted cell indices.
    public var solution: [Int]

    public init(size: Int, perUnit: Int = 1, regions: [Int], stones: [Int] = [], givens: [Int] = [], solution: [Int] = []) {
        self.size = size
        self.perUnit = perUnit
        self.regions = regions
        self.stones = stones.sorted()
        self.givens = givens.sorted()
        self.solution = solution.sorted()
    }

    public var cellCount: Int { size * size }

    /// A stable number for this exact board (FNV-1a over every field). The golden tests compare it,
    /// so a change in the generator that would give players a different level N is caught before release.
    public var fingerprint: UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ v: Int) { h = (h ^ UInt64(truncatingIfNeeded: v)) &* 0x0000_0100_0000_01B3 }
        mix(size); mix(perUnit)
        for list in [regions, stones, givens, solution] { mix(list.count); for v in list { mix(v) } }
        return h
    }
    public var sproutCount: Int { size * perUnit }
    @inlinable public func row(_ c: Int) -> Int { c / size }
    @inlinable public func col(_ c: Int) -> Int { c % size }

    /// Builds a puzzle from rows of letters, one letter per bed ("AABB" …). Handy in tests and hand-made levels.
    public init(rows: [String], perUnit: Int = 1) {
        let n = rows.count
        var letters: [Character: Int] = [:]
        var regs: [Int] = []
        for r in rows {
            precondition(r.count == n, "board must be square")
            for ch in r {
                if letters[ch] == nil { letters[ch] = letters.count }
                regs.append(letters[ch]!)
            }
        }
        self.init(size: n, perUnit: perUnit, regions: regs)
    }
}

public enum UnitRef: Hashable, Codable, Sendable {
    case row(Int), col(Int), region(Int)
}

/// Precomputed lines and neighbours of a board.
public struct Geometry: Sendable {
    public let size: Int
    public let rows: [[Int]]
    public let cols: [[Int]]
    public let regionCells: [[Int]]
    public let neighbors: [[Int]]
    /// All units in a fixed order: rows, then columns, then beds.
    public let units: [[Int]]
    public let unitRefs: [UnitRef]
    /// For every cell: indices into `units` (its row, column and bed).
    public let unitsOfCell: [[Int]]

    public init(_ p: Puzzle) {
        let n = p.size
        size = n
        rows = (0..<n).map { r in (0..<n).map { r * n + $0 } }
        cols = (0..<n).map { c in (0..<n).map { $0 * n + c } }
        var regs = [[Int]](repeating: [], count: n)
        for i in 0..<(n * n) { regs[p.regions[i]].append(i) }
        regionCells = regs
        neighbors = (0..<(n * n)).map { i in
            let r = i / n, c = i % n
            var out: [Int] = []
            for dr in -1...1 { for dc in -1...1 where dr != 0 || dc != 0 {
                let rr = r + dr, cc = c + dc
                if rr >= 0, rr < n, cc >= 0, cc < n { out.append(rr * n + cc) }
            } }
            return out
        }
        units = rows + cols + regs
        unitRefs = (0..<n).map { UnitRef.row($0) } + (0..<n).map { UnitRef.col($0) } + (0..<n).map { UnitRef.region($0) }
        unitsOfCell = (0..<(n * n)).map { i in [i / n, n + i % n, 2 * n + p.regions[i]] }
    }

    /// Orthogonal neighbours (for bed shapes).
    public func orthogonal(_ i: Int) -> [Int] {
        let r = i / size, c = i % size
        var out: [Int] = []
        if r > 0 { out.append(i - size) }
        if r < size - 1 { out.append(i + size) }
        if c > 0 { out.append(i - 1) }
        if c < size - 1 { out.append(i + 1) }
        return out
    }
}

public enum Rules {
    /// Cells that break a rule with the given sprouts: crowded line or bed, touching sprouts, sprout on a stone.
    public static func violations(_ p: Puzzle, sprouts: Set<Int>, geometry g: Geometry? = nil) -> Set<Int> {
        let g = g ?? Geometry(p)
        var bad = Set<Int>()
        for u in g.units {
            let s = u.filter { sprouts.contains($0) }
            if s.count > p.perUnit { bad.formUnion(s) }
        }
        for s in sprouts {
            for nb in g.neighbors[s] where sprouts.contains(nb) { bad.insert(s); bad.insert(nb) }
        }
        let stones = Set(p.stones)
        for s in sprouts where stones.contains(s) { bad.insert(s) }
        return bad
    }

    public static func isSolution(_ p: Puzzle, sprouts: Set<Int>) -> Bool {
        guard sprouts.count == p.sproutCount else { return false }
        let g = Geometry(p)
        guard violations(p, sprouts: sprouts, geometry: g).isEmpty else { return false }
        for u in g.units where u.filter({ sprouts.contains($0) }).count != p.perUnit { return false }
        return true
    }

    /// Structural check of a board: beds are connected and numbered 0..<size.
    public static func isWellFormed(_ p: Puzzle) -> Bool {
        guard p.regions.count == p.cellCount, Set(p.regions) == Set(0..<p.size) else { return false }
        let g = Geometry(p)
        for cells in g.regionCells {
            guard let start = cells.first else { return false }
            let set = Set(cells)
            var seen: Set<Int> = [start]
            var stack = [start]
            while let c = stack.popLast() {
                for nb in g.orthogonal(c) where set.contains(nb) && !seen.contains(nb) { seen.insert(nb); stack.append(nb) }
            }
            if seen.count != cells.count { return false }
        }
        return true
    }
}
