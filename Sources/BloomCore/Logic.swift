/// Human-style deduction. It grades difficulty (which tricks a player needs) and powers hints.
public enum Technique: Int, Codable, Comparable, Sendable, CaseIterable {
    /// Clear around a sprout and finish full lines. Free, done by the auto-mark booster.
    case autoClear = 0
    /// A line or bed has exactly as many free cells as sprouts it still needs.
    case lastSpot = 1
    /// A bed lies inside one row/column (or a row inside one bed): clear the rest.
    case confinement = 2
    /// The same for 2–4 beds that fill 2–4 lines together.
    case groupConfinement = 3
    /// «If I plant here, something breaks»: one step of what-if.
    case contradiction = 4

    public static func < (a: Technique, b: Technique) -> Bool { a.rawValue < b.rawValue }

    var weight: Int { [0, 1, 3, 6, 12][rawValue] }
}

public enum CellState: UInt8, Codable, Sendable { case unknown, sprout, empty }

public struct LogicStep: Sendable, Equatable {
    public var technique: Technique
    /// Lines/beds that explain the step (for highlighting the hint).
    public var units: [UnitRef]
    public var plant: [Int]
    public var clear: [Int]
    /// For a contradiction: the cell that was tried.
    public var trial: Int?
}

public struct Grade: Codable, Sendable, Equatable {
    public var solvedByLogic: Bool
    public var hardest: Technique
    public var score: Int
    public var steps: Int
}

public struct LogicEngine: Sendable {
    public let puzzle: Puzzle
    public let geometry: Geometry
    let k: Int
    let n: Int
    /// For every cell: index of its row unit, col unit, region unit inside geometry.units.
    let rowOf: [Int], colOf: [Int], regOf: [Int]

    public init(_ p: Puzzle) {
        puzzle = p
        geometry = Geometry(p)
        k = p.perUnit
        n = p.size
        rowOf = (0..<p.cellCount).map { $0 / p.size }
        colOf = (0..<p.cellCount).map { $0 % p.size }
        regOf = p.regions
    }

    public func initialGrid() -> [CellState] {
        var g = [CellState](repeating: .unknown, count: puzzle.cellCount)
        for s in puzzle.stones { g[s] = .empty }
        for s in puzzle.givens { g[s] = .sprout }
        return g
    }

    // MARK: steps

    public func nextStep(_ grid: [CellState], maxTechnique: Technique = .contradiction) -> LogicStep? {
        if let s = autoClear(grid) { return s }
        if let s = lastSpot(grid) { return s }
        if maxTechnique >= .confinement, let s = confinement(grid, maxGroup: 1) { return s }
        if maxTechnique >= .groupConfinement, let s = confinement(grid, maxGroup: min(4, n / 2)) { return s }
        if maxTechnique >= .contradiction, let s = contradiction(grid) { return s }
        return nil
    }

    public func apply(_ s: LogicStep, to grid: inout [CellState]) {
        for c in s.plant { grid[c] = .sprout }
        for c in s.clear where grid[c] == .unknown { grid[c] = .empty }
    }

    func autoClear(_ grid: [CellState]) -> LogicStep? {
        var clear = Set<Int>()
        var units: [UnitRef] = []
        for i in 0..<grid.count where grid[i] == .sprout {
            for nb in geometry.neighbors[i] where grid[nb] == .unknown { clear.insert(nb) }
        }
        for (ui, u) in geometry.units.enumerated() {
            if u.lazy.filter({ grid[$0] == .sprout }).count >= k {
                let free = u.filter { grid[$0] == .unknown }
                if !free.isEmpty { clear.formUnion(free); units.append(geometry.unitRefs[ui]) }
            }
        }
        guard !clear.isEmpty else { return nil }
        return LogicStep(technique: .autoClear, units: units, plant: [], clear: clear.sorted(), trial: nil)
    }

    func lastSpot(_ grid: [CellState]) -> LogicStep? {
        for (ui, u) in geometry.units.enumerated() {
            let need = k - u.lazy.filter({ grid[$0] == .sprout }).count
            guard need > 0 else { continue }
            let free = u.filter { grid[$0] == .unknown }
            if free.count == need {
                // With 2 per unit the free cells must not touch, otherwise this is a contradiction, not a placement.
                if need > 1 && free.contains(where: { a in free.contains { b in b != a && geometry.neighbors[a].contains(b) } }) { continue }
                return LogicStep(technique: .lastSpot, units: [geometry.unitRefs[ui]], plant: free, clear: [], trial: nil)
            }
        }
        return nil
    }

    /// A-units whose free cells lie inside exactly as many B-lines: those B-lines are used up by A.
    func confinement(_ grid: [CellState], maxGroup: Int) -> LogicStep? {
        let minGroup = maxGroup == 1 ? 1 : 2
        guard maxGroup >= minGroup else { return nil }
        // kinds: 0 rows, 1 cols, 2 regions (offsets n*kind in geometry.units)
        let pairs: [(Int, Int)] = [(2, 0), (2, 1), (0, 2), (1, 2)]
        func lineIndex(_ kind: Int, _ cell: Int) -> Int { kind == 0 ? rowOf[cell] : (kind == 1 ? colOf[cell] : regOf[cell]) }
        func need(_ unit: Int) -> Int { k - geometry.units[unit].lazy.filter({ grid[$0] == .sprout }).count }

        for (aKind, bKind) in pairs {
            let aUnits = (0..<n).map { aKind * n + $0 }.filter { need($0) > 0 }
            guard aUnits.count >= minGroup else { continue }
            var freeOf: [Int: [Int]] = [:]
            var linesOf: [Int: Set<Int>] = [:]
            for a in aUnits {
                let free = geometry.units[a].filter { grid[$0] == .unknown }
                freeOf[a] = free
                linesOf[a] = Set(free.map { lineIndex(bKind, $0) })
            }
            for size in minGroup...maxGroup where size <= aUnits.count {
                var found: LogicStep?
                forEachCombination(aUnits.count, size) { idx in
                    let group = idx.map { aUnits[$0] }
                    var lines = Set<Int>()
                    for a in group { lines.formUnion(linesOf[a]!); if lines.count > size { return false } }
                    guard lines.count == size else { return false }
                    let needA = group.reduce(0) { $0 + need($1) }
                    let needB = lines.reduce(0) { $0 + need(bKind * n + $1) }
                    guard needA == needB else { return false }
                    let inGroup = Set(group.flatMap { geometry.units[$0] })
                    var clear: [Int] = []
                    for l in lines { for c in geometry.units[bKind * n + l] where grid[c] == .unknown && !inGroup.contains(c) { clear.append(c) } }
                    guard !clear.isEmpty else { return false }
                    let refs = group.map { geometry.unitRefs[$0] } + lines.sorted().map { geometry.unitRefs[bKind * n + $0] }
                    found = LogicStep(technique: size == 1 ? .confinement : .groupConfinement, units: refs, plant: [], clear: clear.sorted(), trial: nil)
                    return true
                }
                if let f = found { return f }
            }
        }
        return nil
    }

    func contradiction(_ grid: [CellState]) -> LogicStep? {
        for c in 0..<grid.count where grid[c] == .unknown {
            var g = grid
            g[c] = .sprout
            if propagatesToContradiction(&g) {
                return LogicStep(technique: .contradiction, units: [], plant: [], clear: [c], trial: c)
            }
        }
        return nil
    }

    /// Applies only the cheap rules until nothing changes; true if the board breaks.
    func propagatesToContradiction(_ g: inout [CellState]) -> Bool {
        for _ in 0..<(n * n) {
            if isBroken(g) { return true }
            if let s = autoClear(g) ?? lastSpot(g) { apply(s, to: &g) } else { break }
        }
        return isBroken(g)
    }

    public func isBroken(_ g: [CellState]) -> Bool {
        for u in geometry.units {
            var s = 0, f = 0
            for c in u { if g[c] == .sprout { s += 1 } else if g[c] == .unknown { f += 1 } }
            if s > k || s + f < k { return true }
        }
        for i in 0..<g.count where g[i] == .sprout {
            for nb in geometry.neighbors[i] where g[nb] == .sprout { return true }
        }
        return false
    }

    public func isComplete(_ g: [CellState]) -> Bool {
        g.lazy.filter { $0 == .sprout }.count == puzzle.sproutCount && !isBroken(g)
    }

    // MARK: grading

    public func solve(from start: [CellState]? = nil, maxTechnique: Technique = .contradiction) -> (grid: [CellState], steps: [LogicStep]) {
        var g = start ?? initialGrid()
        var steps: [LogicStep] = []
        while !isComplete(g), !isBroken(g), let s = nextStep(g, maxTechnique: maxTechnique) {
            apply(s, to: &g)
            steps.append(s)
            if steps.count > 4 * puzzle.cellCount { break }
        }
        return (g, steps)
    }

    public func grade() -> Grade {
        let (g, steps) = solve()
        let hardest = steps.map(\.technique).max() ?? .autoClear
        let score = steps.reduce(0) { $0 + $1.technique.weight }
        return Grade(solvedByLogic: isComplete(g), hardest: hardest, score: score, steps: steps.count)
    }
}

/// Calls body for each k-combination of 0..<n (indices ascending). Stops when body returns true.
func forEachCombination(_ n: Int, _ k: Int, _ body: ([Int]) -> Bool) {
    guard k > 0, k <= n else { return }
    var idx = Array(0..<k)
    while true {
        if body(idx) { return }
        var i = k - 1
        while i >= 0 && idx[i] == n - k + i { i -= 1 }
        if i < 0 { return }
        idx[i] += 1
        for j in (i + 1)..<k { idx[j] = idx[j - 1] + 1 }
    }
}
