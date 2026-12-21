import XCTest
@testable import BloomCore

final class RulesTests: XCTestCase {
    func testGeometry() {
        let g = Geometry(Puzzle(rows: ["AB", "AB"]))
        XCTAssertEqual(g.rows, [[0, 1], [2, 3]])
        XCTAssertEqual(g.cols, [[0, 2], [1, 3]])
        XCTAssertEqual(g.neighbors[0].sorted(), [1, 2, 3])
    }

    func testViolations() {
        let q = Puzzle(rows: ["AAA", "BBB", "CCC"])
        XCTAssertEqual(Rules.violations(q, sprouts: [0, 4]), [0, 4])        // touch diagonally
        XCTAssertEqual(Rules.violations(q, sprouts: [0, 2]), [0, 2])        // same row
        XCTAssertTrue(Rules.violations(q, sprouts: [0, 5]).isEmpty)
    }

    func testCombinations() {
        var seen: [[Int]] = []
        forEachCombination(4, 2) { seen.append($0); return false }
        XCTAssertEqual(seen, [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3]])
    }
}

final class SolverTests: XCTestCase {
    func testFindsKnownSolution() {
        // Beds hand-made around solution (0,0) (1,2) (2,4) (3,1) (4,3).
        let p = Puzzle(rows: ["ABBBB",
                              "AACBB",
                              "AACCE",
                              "DDDCE",
                              "DDEEE"])
        let sols = Solver.solutions(p, limit: 5)
        XCTAssertFalse(sols.isEmpty)
        for s in sols { XCTAssertTrue(Rules.isSolution(p, sprouts: Set(s))) }
    }

    func testTwoPerUnitSolutionGenerator() {
        var rng = SplitMix64(seed: 7)
        let cfg = GeneratorConfig(size: 10, perUnit: 2)
        let sol = Generator.randomSolution(cfg, &rng)
        XCTAssertNotNil(sol)
        XCTAssertEqual(sol?.count, 20)
    }
}

final class GeneratorTests: XCTestCase {
    func testDeterministic() {
        let a = Progression.puzzle(level: 12).puzzle
        let b = Progression.puzzle(level: 12).puzzle
        XCTAssertEqual(a, b)
    }

    func testFirstLevelsAreUniqueAndLogical() {
        for lv in 1...40 {
            let g = Progression.puzzle(level: lv)
            let p = g.puzzle
            XCTAssertTrue(Rules.isWellFormed(p), "level \(lv) beds")
            XCTAssertTrue(Solver.isUnique(p), "level \(lv) unique")
            XCTAssertTrue(Rules.isSolution(p, sprouts: Set(p.solution)), "level \(lv) solution")
            XCTAssertTrue(g.grade.solvedByLogic, "level \(lv) logic")
            XCTAssertEqual(p.size, Progression.spec(lv).config.size)
        }
    }

    func testLaterSizesAndStones() {
        for lv in [61, 100, 161, 241, 361] {
            let g = Progression.puzzle(level: lv)
            XCTAssertTrue(Solver.isUnique(g.puzzle), "level \(lv)")
            XCTAssertTrue(g.grade.solvedByLogic, "level \(lv)")
            for s in g.puzzle.stones { XCTAssertFalse(g.puzzle.solution.contains(s)) }
        }
    }

    func testTwoPerRowBoss() {
        let lv = 200
        XCTAssertEqual(Progression.spec(lv).config.perUnit, 2)
        let g = Progression.puzzle(level: lv)
        XCTAssertEqual(g.puzzle.solution.count, 20)
        XCTAssertTrue(Solver.isUnique(g.puzzle))
        XCTAssertTrue(Rules.isWellFormed(g.puzzle))
    }

    func testLogicSolutionMatchesSolver() {
        let p = Progression.puzzle(level: 33).puzzle
        let e = LogicEngine(p)
        let (grid, _) = e.solve()
        let sprouts = (0..<p.cellCount).filter { grid[$0] == .sprout }
        XCTAssertEqual(sprouts, p.solution)
    }
}

final class PlayTests: XCTestCase {
    var p: Puzzle { Progression.puzzle(level: 7).puzzle }

    func testTapCycleAndUndo() {
        var s = PlayState(p)
        let c = (0..<p.cellCount).first { !s.isLocked($0) }!
        XCTAssertEqual(s.tap(c), .pebble)
        XCTAssertEqual(s.tap(c), .sprout)
        XCTAssertEqual(s.tap(c), .empty)
        s.undo()
        XCTAssertEqual(s.marks[c], .sprout)
    }

    func testSolveByPlantingSolution() {
        var s = PlayState(p)
        for c in p.solution where s.marks[c] != .sprout { s.toggleSprout(c) }
        XCTAssertTrue(s.solved)
        XCTAssertEqual(s.mistakes, 0)
        XCTAssertEqual(Scoring.stars(mistakes: s.mistakes, hintsUsed: s.hintsUsed), 3)
    }

    func testMistakeCounted() {
        var s = PlayState(p)
        let a = p.solution[0]
        let g = Geometry(p)
        s.toggleSprout(a)
        let touching = g.neighbors[a].first { !s.isLocked($0) }!
        s.toggleSprout(touching)
        XCTAssertEqual(s.mistakes, 1)
        XCTAssertFalse(s.conflicts.isEmpty)
    }

    func testAutoMarkClearsAround() {
        var s = PlayState(p)
        let a = p.solution.first { !p.givens.contains($0) }!
        s.toggleSprout(a)
        let marked = s.autoMark()
        XCTAssertFalse(marked.isEmpty)
        for c in marked { XCTAssertFalse(p.solution.contains(c)) }
    }

    func testHintsSolveWholeBoard() {
        for lv in [1, 9, 27, 55, 120] {
            var s = PlayState(Progression.puzzle(level: lv).puzzle)
            var guardCount = 0
            while !s.solved && guardCount < 400 { HintEngine.useHint(on: &s); guardCount += 1 }
            XCTAssertTrue(s.solved, "level \(lv)")
        }
    }

    func testHintFindsWrongSprout() {
        var s = PlayState(p)
        let sol = Set(p.solution)
        // A wrong cell that breaks no rule by itself (not next to a given, not in a given's line).
        let wrong = (0..<p.cellCount).first { c in
            !sol.contains(c) && !s.isLocked(c) && Rules.violations(p, sprouts: s.sprouts.union([c])).isEmpty
        }!
        s.toggleSprout(wrong)
        let h = HintEngine.hint(for: s)
        XCTAssertEqual(h, .wrongSprout(cell: wrong))
    }
}

final class DailyTests: XCTestCase {
    func testWeekdayAndNumber() {
        XCTAssertEqual(Daily.weekday(year: 2026, month: 12, day: 16), 3)   // Wednesday
        XCTAssertEqual(Daily.weekday(year: 2027, month: 1, day: 4), 1)     // Monday
        XCTAssertEqual(Daily.number(year: 2026, month: 12, day: 1), 1)
        XCTAssertEqual(Daily.number(year: 2027, month: 1, day: 1), 32)
    }

    func testDailyDeterministicAndUnique() {
        let a = Daily.puzzle(year: 2027, month: 3, day: 14)
        let b = Daily.puzzle(year: 2027, month: 3, day: 14)
        XCTAssertEqual(a.puzzle, b.puzzle)
        XCTAssertTrue(Solver.isUnique(a.puzzle))
    }

    func testShareText() {
        let t = Daily.shareText(number: 42, seconds: 67, stars: 3, hintsUsed: 0, mistakes: 1)
        XCTAssertTrue(t.hasPrefix("Bloomplot #42 🌼 1:07 ⭐⭐⭐"))
    }
}

final class LedgerTests: XCTestCase {
    func testTwoDevicesKeepBothEarnings() {
        let base = ["coins": 300]
        var a: [String: Tally] = [:], b: [String: Tally] = [:]
        Ledger.record(&a, old: ["coins": 300], new: ["coins": 450], device: "A")   // A earns 150
        Ledger.record(&b, old: ["coins": 300], new: ["coins": 200], device: "B")   // B spends 100
        let m = Ledger.merge(a, b)
        XCTAssertEqual(Ledger.balances(base: base, tallies: m)["coins"], 350)
        // Merging again (ping-pong) changes nothing.
        XCTAssertEqual(Ledger.merge(m, a), m)
        XCTAssertEqual(Ledger.merge(m, b), m)
    }

    func testLaterSpendOnOneDevice() {
        var a: [String: Tally] = [:]
        Ledger.record(&a, old: ["dew": 15], new: ["dew": 40], device: "A")
        let snapshot = a
        Ledger.record(&a, old: ["dew": 40], new: ["dew": 25], device: "A")
        let m = Ledger.merge(a, snapshot)   // old copy from iCloud must not undo the spend
        XCTAssertEqual(Ledger.balances(base: ["dew": 15], tallies: m)["dew"], 25)
    }

    func testDaysSortByDate() {
        XCTAssertEqual(Ledger.sortedDays(["2026-12-10", "2026-12-9", "2027-1-1"]), ["2026-12-9", "2026-12-10", "2027-1-1"])
    }
}

/// Report only (never fails): how long the big boards take to grow. Release build on the CI Mac;
/// an old iPhone is ~3–4× slower.
final class GenerationTimingTests: XCTestCase {
    func testBigBoardTiming() {
        var lines: [String] = []
        for lv in [60, 100, 120, 140, 160, 200, 220, 240, 260, 280, 300, 400] {
            let t = Date()
            let g = Progression.puzzle(level: lv)
            lines.append("level \(lv): \(g.puzzle.size)×\(g.puzzle.size) \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        }
        for d in 18...24 {
            let t = Date()
            let g = Daily.puzzle(year: 2026, month: 12, day: d)
            lines.append("daily 12-\(d): \(g.puzzle.size)×\(g.puzzle.size) \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        }
        print("TIMING\n" + lines.joined(separator: "\n"))
    }
}

final class PlayStateSaveTests: XCTestCase {
    let p = Progression.puzzle(level: 12).puzzle

    /// The unfinished level is saved as JSON: marks, undo history and counters must all come back.
    func testSaveKeepsBoardHistoryAndCounters() throws {
        var s = PlayState(p)
        let free = (0..<p.cellCount).filter { !s.isLocked($0) }
        s.tap(free[0]); s.tap(free[0])                 // a flower
        s.dragPebbles(Array(free[1...4]))              // one stroke of pebbles
        s.countHint()
        let data = try JSONEncoder().encode(s)
        var back = try JSONDecoder().decode(PlayState.self, from: data)
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.marks, s.marks)
        XCTAssertEqual(back.historyCount, s.historyCount)
        XCTAssertEqual(back.hintsUsed, 1)
        XCTAssertEqual(back.mistakes, s.mistakes)
        back.undo()                                    // the stroke goes back as one step
        for c in free[1...4] { XCTAssertEqual(back.marks[c], .empty) }
        XCTAssertEqual(back.marks[free[0]], .sprout)
    }

    /// A save made on another board must never be laid over this one.
    func testSaveBelongsToItsBoard() throws {
        let other = Progression.puzzle(level: 13).puzzle
        let data = try JSONEncoder().encode(PlayState(other))
        let back = try JSONDecoder().decode(PlayState.self, from: data)
        XCTAssertNotEqual(back.puzzle, p)
        XCTAssertEqual(back.puzzle, other)
    }

    /// Two-step hint: looking changes nothing; acting it out makes the move without a second count.
    func testTwoStepHint() {
        var s = PlayState(p)
        let before = s
        let h = HintEngine.hint(for: s)
        XCTAssertEqual(s, before, "looking at a hint must not touch the board")
        XCTAssertNotEqual(h, .none)
        s.countHint()
        HintEngine.perform(h, on: &s)
        XCTAssertNotEqual(s.marks, before.marks, "the second step makes the move")
        XCTAssertEqual(s.hintsUsed, 1)
        XCTAssertEqual(s.mistakes, 0)
        XCTAssertNotEqual(HintEngine.hint(for: s), h, "the next hint moves on")
    }

    /// A hint asked after the board changed is found again from the current board (round 6 bug).
    func testHintFollowsTheBoard() {
        var s = PlayState(p)
        let first = HintEngine.hint(for: s)
        let sol = Set(p.solution)
        guard let wrong = (0..<p.cellCount).first(where: { c in
            !sol.contains(c) && !s.isLocked(c) && Rules.violations(p, sprouts: s.sprouts.union([c])).isEmpty
        }) else { return XCTFail("no quiet wrong cell on this board") }
        s.toggleSprout(wrong)
        XCTAssertNotEqual(HintEngine.hint(for: s), first)
        XCTAssertEqual(HintEngine.hint(for: s), .wrongSprout(cell: wrong))
    }

    func testResetKeepsCounters() {
        var s = PlayState(p)
        let free = (0..<p.cellCount).filter { !s.isLocked($0) }
        s.tap(free[0]); s.countHint()
        s.reset()
        XCTAssertEqual(s.hintsUsed, 1)
        XCTAssertEqual(s.marks, PlayState(p).marks)
        XCTAssertEqual(s.historyCount, 0)
    }
}

/// Levels are generated on the phone from the level number, so a player on level 200 must get the same
/// board after an update. These numbers pin the boards; change them only on purpose (and never for
/// levels players may have half-finished). Print fresh values with `swift run bloomgen golden`.
final class GoldenLevelsTests: XCTestCase {
    static let expected: [String: UInt64] = [
        "L1": 15210077338937436399, "L7": 381870119225131968, "L20": 5971761899561461542, "L43": 9869904984102104980,
        "L100": 12075098577583798828, "L120": 4489957809940510295, "L200": 9905094629087888814,
        "L241": 8457311355090307800, "L280": 4019314545992464727, "L300": 10680923566935591719,
        "L320": 13650420985810373282,
        "D2026-12-25": 8051145991406425404, "D2027-1-3": 2931812359724883297, "D2027-3-14": 2408527765006942441,
    ]

    func testBoardsDidNotChange() {
        XCTAssertEqual(Self.expected.count, Golden.levels.count + Golden.days.count, "every golden board needs its number")
        for lv in Golden.levels {
            guard let want = Self.expected["L\(lv)"] else { continue }
            XCTAssertEqual(Progression.puzzle(level: lv).puzzle.fingerprint, want, "level \(lv) is a different board now")
        }
        for d in Golden.days {
            guard let want = Self.expected["D\(d.0)-\(d.1)-\(d.2)"] else { continue }
            XCTAssertEqual(Daily.puzzle(year: d.0, month: d.1, day: d.2).puzzle.fingerprint, want, "daily \(d) is a different board now")
        }
    }

    func testFingerprintSeesEveryField() {
        let a = Progression.puzzle(level: 43).puzzle
        var b = a; b.solution = Array(a.solution.dropLast())
        var c = a; c.perUnit = 2
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
        XCTAssertNotEqual(a.fingerprint, c.fingerprint)
        XCTAssertNotEqual(a.fingerprint, Progression.puzzle(level: 44).puzzle.fingerprint)
    }
}
