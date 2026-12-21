/// What the player put on the board.
public enum Mark: UInt8, Codable, Sendable { case empty, pebble, sprout }

public struct Move: Codable, Hashable, Sendable {
    public var cells: [Int]
    public var before: [Mark]
}

/// The player's board, with undo, mistakes and hints counted for stars.
public struct PlayState: Codable, Hashable, Sendable {
    public let puzzle: Puzzle
    public private(set) var marks: [Mark]
    public private(set) var history: [Move] = []
    public private(set) var mistakes = 0
    public private(set) var hintsUsed = 0
    public private(set) var solved = false

    public init(_ p: Puzzle) {
        puzzle = p
        marks = [Mark](repeating: .empty, count: p.cellCount)
        for g in p.givens { marks[g] = .sprout }
        for s in p.stones { marks[s] = .pebble }
    }

    public func isLocked(_ c: Int) -> Bool { puzzle.givens.contains(c) || puzzle.stones.contains(c) }

    public var sprouts: Set<Int> { Set(marks.indices.filter { marks[$0] == .sprout }) }

    /// Tap: empty → pebble → sprout → empty (like Queens: one tap marks, two taps plant).
    @discardableResult
    public mutating func tap(_ c: Int) -> Mark {
        let next: Mark = switch marks[c] { case .empty: .pebble; case .pebble: .sprout; case .sprout: .empty }
        set([c], to: next)
        return next
    }

    /// Long press or plant mode: put a sprout (or remove it) directly.
    public mutating func toggleSprout(_ c: Int) {
        set([c], to: marks[c] == .sprout ? .empty : .sprout)
    }

    /// Drag with pebbles: marks many cells in one undo step. Only empty cells change.
    @discardableResult
    public mutating func dragPebbles(_ cells: [Int]) -> Int {
        let targets = cells.filter { marks[$0] == .empty && !isLocked($0) }
        set(targets, to: .pebble)
        return targets.count
    }

    public mutating func set(_ cells: [Int], to mark: Mark) {
        let cells = cells.filter { !isLocked($0) && marks[$0] != mark }
        guard !cells.isEmpty, !solved else { return }
        history.append(Move(cells: cells, before: cells.map { marks[$0] }))
        let conflictsBefore = conflicts
        for c in cells { marks[c] = mark }
        if mark == .sprout {
            // A mistake = a new sprout that breaks a rule.
            let now = conflicts
            if cells.contains(where: { now.contains($0) }) && now.count > conflictsBefore.count { mistakes += 1 }
        }
        solved = Rules.isSolution(puzzle, sprouts: sprouts)
    }

    public var historyCount: Int { history.count }

    /// One drag stroke = one undo step: fold every move since `i` into a single move.
    public mutating func squashHistory(from i: Int) {
        guard i >= 0, history.count - i > 1 else { return }
        var cells: [Int] = [], before: [Mark] = []
        for m in history[i...] { for (c, b) in zip(m.cells, m.before) where !cells.contains(c) { cells.append(c); before.append(b) } }
        history.removeSubrange(i...)
        history.append(Move(cells: cells, before: before))
    }

    public mutating func undo() {
        guard !solved, let m = history.popLast() else { return }
        for (c, b) in zip(m.cells, m.before) { marks[c] = b }
    }

    public mutating func reset() {
        let p = puzzle, h = hintsUsed, mi = mistakes
        self = PlayState(p)
        hintsUsed = h; mistakes = mi
    }

    /// Cells that break a rule right now (shown with the red glow and wilted sprouts).
    public var conflicts: Set<Int> { Rules.violations(puzzle, sprouts: sprouts) }

    /// Auto-mark booster: pebbles on every cell that can't hold a sprout because of the sprouts already planted.
    @discardableResult
    public mutating func autoMark() -> [Int] {
        let g = Geometry(puzzle)
        // By the rules only, from every flower that breaks none: reading the solution here made the booster
        // a free guess checker (round 6: plant a guess, press Pebbles, see whether anything gets marked).
        let s = sprouts.subtracting(conflicts)
        var out = Set<Int>()
        for c in s { for nb in g.neighbors[c] where marks[nb] == .empty { out.insert(nb) } }
        for u in g.units where u.filter({ s.contains($0) }).count >= puzzle.perUnit {
            for c in u where marks[c] == .empty { out.insert(c) }
        }
        let cells = out.sorted()
        set(cells, to: .pebble)
        return cells
    }

    /// Put back a board the player left unfinished (saved on every move). Locked cells keep their mark.
    public mutating func restore(marks m: [Mark], mistakes mi: Int, hints h: Int) {
        guard m.count == marks.count else { return }
        for i in m.indices where !isLocked(i) { marks[i] = m[i] }
        mistakes = mi; hintsUsed = h
        solved = Rules.isSolution(puzzle, sprouts: sprouts)
    }

    /// Public so the magic watering can counts as a hint (stars, daily share) like the hint booster.
    public mutating func countHint() { hintsUsed += 1 }

    public var progress: Double {
        Double(sprouts.intersection(puzzle.solution).count) / Double(puzzle.sproutCount)
    }
}
