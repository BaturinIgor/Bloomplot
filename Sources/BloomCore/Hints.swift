/// What the hint shows. UI turns each case into a line from the gardener and highlights cells.
public enum Hint: Equatable, Sendable {
    /// Two sprouts touch or a line is crowded.
    case conflict(cells: [Int])
    /// This sprout can't be right (the board has one answer).
    case wrongSprout(cell: Int)
    /// A pebble covers the cell where a sprout must grow.
    case wrongPebble(cell: Int)
    /// A deduction: which trick, which lines explain it, what to plant or clear.
    case step(LogicStep)
    /// Board is already solved.
    case none
}

public enum HintEngine {
    /// Finds the next useful hint. Does not change the board; call `apply` to also act it out (paid hint).
    public static func hint(for s: PlayState) -> Hint {
        let p = s.puzzle
        if s.solved { return .none }
        let bad = s.conflicts
        if !bad.isEmpty { return .conflict(cells: bad.sorted()) }
        let sol = Set(p.solution)
        if let w = s.sprouts.sorted().first(where: { !sol.contains($0) }) { return .wrongSprout(cell: w) }
        if let w = p.solution.first(where: { s.marks[$0] == .pebble && !p.stones.contains($0) }) { return .wrongPebble(cell: w) }

        let engine = LogicEngine(p)
        var grid = engine.initialGrid()
        for c in 0..<p.cellCount {
            switch s.marks[c] {
            case .sprout: grid[c] = .sprout
            case .pebble: grid[c] = .empty
            case .empty: break
            }
        }
        if let step = engine.nextStep(grid) { return .step(step) }
        // Should not happen on generated boards: reveal one solution cell.
        if let c = p.solution.first(where: { s.marks[$0] != .sprout }) {
            return .step(LogicStep(technique: .lastSpot, units: [], plant: [c], clear: [], trial: nil))
        }
        return .none
    }

    /// Paid hint: shows and performs the hint (fixes a mistake or makes the deduction).
    @discardableResult
    public static func useHint(on s: inout PlayState) -> Hint {
        let h = hint(for: s)
        s.countHint()
        perform(h, on: &s)
        return h
    }

    /// Plays a hint out on the board without counting it again (the second step of a two-step hint).
    public static func perform(_ h: Hint, on s: inout PlayState) {
        switch h {
        case .conflict(let cells):
            // Remove the newest wrong sprout among the conflicts.
            let sol = Set(s.puzzle.solution)
            if let c = cells.first(where: { !sol.contains($0) && s.marks[$0] == .sprout }) { s.set([c], to: .empty) }
        case .wrongSprout(let c), .wrongPebble(let c):
            // One step mends the whole guess: the wrong mark and every pebble lying where a flower must grow
            // (Pebbles after a lawful but wrong flower covers real cells; that used to cost a hint each).
            let covered = s.puzzle.solution.filter { s.marks[$0] == .pebble && !s.isLocked($0) }
            s.set([c] + covered.filter { $0 != c }, to: .empty)
        case .step(let st):
            if !st.clear.isEmpty { s.set(st.clear, to: .pebble) }
            if !st.plant.isEmpty { s.set(st.plant, to: .sprout) }
        case .none: break
        }
    }
}
