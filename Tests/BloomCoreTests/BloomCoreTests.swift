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

    /// A lawful but wrong flower, then Pebbles: one hint takes the flower off together with every pebble
    /// that lies where a flower must grow, and one undo brings it all back.
    func testOneHintMendsAWrongGuess() {
        for lv in [5, 27, 55] {
            let p = Progression.puzzle(level: lv).puzzle
            let g = Geometry(p)
            var done = false
            for c in 0..<p.cellCount where !p.solution.contains(c) {
                var s = PlayState(p)
                guard !s.isLocked(c) else { continue }
                s.toggleSprout(c)
                guard s.conflicts.isEmpty else { continue }
                let marked = s.autoMark()
                let covered = p.solution.filter { s.marks[$0] == .pebble && !s.isLocked($0) }
                guard !covered.isEmpty else { continue }
                XCTAssertFalse(marked.isEmpty)
                let before = s.marks
                let h = HintEngine.useHint(on: &s)
                XCTAssertEqual(h, .wrongSprout(cell: c))
                XCTAssertEqual(s.marks[c], .empty)
                for x in covered { XCTAssertNotEqual(s.marks[x], .pebble) }
                s.undo()
                XCTAssertEqual(s.marks, before)
                done = true; break
            }
            XCTAssertTrue(done, "level \(lv): no lawful wrong guess that Pebbles covers")
            _ = g
        }
    }

    /// A board painted with pebbles must not give the answer away: a hint lifts one pebble.
    func testHintNeverUnveilsTheBoard() {
        let p = Progression.puzzle(level: 27).puzzle
        var s = PlayState(p)
        s.set((0..<p.cellCount).filter { !s.isLocked($0) }, to: .pebble)
        let open0 = s.marks.filter { $0 == .empty }.count
        HintEngine.useHint(on: &s)
        XCTAssertLessThanOrEqual(s.marks.filter { $0 == .empty }.count - open0, 1)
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

/// The save file and the merge of two devices (asked for three review rounds in a row).
final class SaveTests: XCTestCase {
    /// A save written by version 1.0.1 (every field of that version).
    static let save101 = """
    {"level":57,"stars":{"1":3,"2":3,"56":2},"coins":1840,"dew":22,"gardenStars":14,
     "boosters":{"hint":2,"automark":1,"magic":0},"decor":{"path":3,"bench":2},"cards":{"rose":2,"tulip":1},
     "seeds":1,"streak":4,"bestStreak":11,"dailyDone":["2026-12-19","2026-12-20"],
     "race":{"startedAt":1797800000,"endsAt":1797886400,"player":3,"claimed":false,
             "bots":[{"name":"fox","guest":"guest_fox","pace":15.2,"steps":2},{"name":"owl","guest":"guest_owl","pace":21,"steps":1},
                     {"name":"frog","guest":"guest_frog","pace":30.5,"steps":1},{"name":"bunny","guest":"guest_bunny","pace":41,"steps":0}]},
     "raceWins":2,"sound":true,"music":false,"noAds":false,"starterBought":true,"tutorialDone":true,"seenIntro":true,
     "savedAt":1797801234.5,"paidTx":{"2000000111":"starter"},"maxWon":56,
     "tallies":{"coins":{"earned":{"AAAA1111":3040},"spent":{"AAAA1111":1500}},"dew":{"earned":{"AAAA1111":17},"spent":{"AAAA1111":10}},
                "gardenStars":{"earned":{"AAAA1111":96},"spent":{"AAAA1111":82}},"seeds":{"earned":{"AAAA1111":14},"spent":{"AAAA1111":13}},
                "b_hint":{"earned":{"AAAA1111":6},"spent":{"AAAA1111":7}},"b_automark":{"earned":{},"spent":{"AAAA1111":1}},
                "b_magic":{"earned":{},"spent":{"AAAA1111":1}}},
     "flags":["starter_offer_shown","race_claimed_1797700000"],"dailyShare":{"2026-12-20":"Bloomplot #20"}}
    """
    /// A save from the first prototype builds: only the oldest fields.
    static let saveOld = """
    {"level":9,"stars":{"1":3},"coins":415,"dew":15,"gardenStars":5,"boosters":{"hint":1},"decor":{"path":1},"sound":false}
    """

    func decode(_ s: String) throws -> PlayerData { try JSONDecoder().decode(PlayerData.self, from: Data(s.utf8)) }

    func testReadsSaveOf101() throws {
        let p = try decode(Self.save101)
        XCTAssertEqual(p.level, 57); XCTAssertEqual(p.stars[56], 2); XCTAssertEqual(p.coins, 1840); XCTAssertEqual(p.dew, 22)
        XCTAssertEqual(p.boosters["magic"], 0); XCTAssertEqual(p.decor["path"], 3); XCTAssertEqual(p.cards["rose"], 2)
        XCTAssertEqual(p.race?.player, 3); XCTAssertEqual(p.race?.bots.count, 4); XCTAssertFalse(p.music)
        XCTAssertTrue(p.starterBought); XCTAssertEqual(p.paidTx["2000000111"], "starter"); XCTAssertEqual(p.maxWon, 56)
        XCTAssertEqual(p.tallies["coins"]?.net, 1540); XCTAssertTrue(p.flags.contains("starter_offer_shown"))
        XCTAssertEqual(p.dailyDone.count, 2)
        // Written and read again, nothing changes.
        let again = try JSONDecoder().decode(PlayerData.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(again, p)
    }

    func testOldSaveGetsDefaults() throws {
        let p = try decode(Self.saveOld)
        XCTAssertEqual(p.level, 9); XCTAssertEqual(p.coins, 415); XCTAssertFalse(p.sound); XCTAssertTrue(p.music)
        XCTAssertEqual(p.maxWon, 8, "levels below the current one count as won")
        XCTAssertTrue(p.tallies.isEmpty); XCTAssertTrue(p.flags.isEmpty); XCTAssertNil(p.race)
        XCTAssertEqual(p.boosters["hint"], 1)
    }

    func testBrokenFieldDoesNotLoseTheSave() throws {
        // One field of the wrong type must not throw away the level and the coins.
        let p = try decode(#"{"level":31,"coins":900,"stars":"oops","race":7}"#)
        XCTAssertEqual(p.level, 31); XCTAssertEqual(p.coins, 900); XCTAssertTrue(p.stars.isEmpty); XCTAssertNil(p.race)
    }

    /// Two phones start from one save, play apart, and meet in iCloud.
    func testTwoDevicesMerge() throws {
        let start = try decode(Self.save101)
        var a = start, b = start
        func change(_ p: inout PlayerData, device: String, _ body: (inout PlayerData) -> Void) {
            let old = SaveMerge.balances(p); body(&p)
            Ledger.record(&p.tallies, old: old, new: SaveMerge.balances(p), device: device)
        }
        change(&a, device: "AAAA1111") { $0.coins += 200; $0.level = 60; $0.maxWon = 59; $0.stars[57] = 3; $0.streak = 7; $0.decor["bench"] = 3 }
        a.savedAt = start.savedAt + 100
        change(&b, device: "BBBB2222") { $0.coins -= 450; $0.boosters["hint", default: 0] += 3; $0.dew += 3; $0.level = 58; $0.maxWon = 57
                                         $0.stars[57] = 2; $0.streak = 0; $0.cards["lily"] = 1; $0.dailyDone.append("2026-12-21") }
        b.flags.insert("album_done_spring"); b.savedAt = start.savedAt + 200

        let m = SaveMerge.merge(a, b), m2 = SaveMerge.merge(b, a)
        XCTAssertTrue(SaveMerge.same(m, m2), "the order of the two saves must not matter")
        XCTAssertEqual(m.level, 60); XCTAssertEqual(m.maxWon, 59); XCTAssertEqual(m.stars[57], 3)
        XCTAssertEqual(m.coins, 1840 + 200 - 450, "earned on one phone and spent on the other both count")
        XCTAssertEqual(m.dew, 25); XCTAssertEqual(m.boosters["hint"], 5); XCTAssertEqual(m.boosters["magic"], 0)
        XCTAssertEqual(m.gardenStars, 14); XCTAssertEqual(m.seeds, 1)
        XCTAssertEqual(m.decor["bench"], 3); XCTAssertEqual(m.cards["lily"], 1); XCTAssertEqual(m.cards["rose"], 2)
        XCTAssertEqual(m.streak, 7, "the streak follows the phone that went further")
        XCTAssertEqual(m.dailyDone.last, "2026-12-21"); XCTAssertTrue(m.flags.contains("album_done_spring"))
        XCTAssertEqual(m.paidTx.count, 1); XCTAssertTrue(m.starterBought)
        // Meeting again changes nothing (no ping-pong between two open phones).
        XCTAssertTrue(SaveMerge.same(SaveMerge.merge(m, a), m)); XCTAssertTrue(SaveMerge.same(SaveMerge.merge(m, b), m))
    }

    func testClaimedRaceIsGoneEverywhere() throws {
        var a = try decode(Self.save101), b = a
        b.flags.insert("race_claimed_\(Int(b.race!.startedAt))"); b.race = nil; b.savedAt += 50
        a.race?.player = 9; a.savedAt += 100          // the other phone still shows the race, further along
        XCTAssertNil(SaveMerge.merge(a, b).race, "a prize taken on one phone can't be taken again on the other")
        XCTAssertNil(SaveMerge.merge(b, a).race)
    }

    func testOldSideKeepsItsPurchase() throws {
        // A save from before the tallies meets a new one: the purchase only the old side knows is added once.
        var old = try decode(Self.saveOld); old.paidTx = ["77": "coins_s"]; old.savedAt = 10
        var new = PlayerData(); new.level = 12; new.savedAt = 20
        let m = SaveMerge.merge(new, old) { pack, p in if pack == "coins_s" { p.coins += 600 } }
        XCTAssertEqual(m.coins, 300 + 600); XCTAssertEqual(m.level, 12); XCTAssertEqual(m.paidTx["77"], "coins_s")
        let again = SaveMerge.merge(m, old) { pack, p in if pack == "coins_s" { p.coins += 600 } }
        XCTAssertEqual(again.coins, 900, "the same purchase is never added twice")
    }

    func testRaceClockAndPlace() {
        let t0 = Date(timeIntervalSince1970: 1_797_800_000)
        var r = RaceState.start(now: t0)
        XCTAssertEqual(r.bots.count, 4); XCTAssertEqual(RaceState.start(now: t0), r, "the same start time gives the same rivals")
        r.tick(now: t0.addingTimeInterval(12 * 3600))
        XCTAssertTrue(r.bots.allSatisfy { $0.steps < RaceState.goal }, "nobody finishes in the first 12 hours")
        for _ in 0..<RaceState.goal { r.addPlayerWin(now: t0.addingTimeInterval(12 * 3600)) }
        XCTAssertEqual(r.place, 1)
        var slow = RaceState.start(now: t0)
        slow.tick(now: t0.addingTimeInterval(30 * 3600))     // the clock stops at the 24th hour
        XCTAssertEqual(slow.finalPlace, 1 + slow.bots.filter { $0.steps > 0 }.count)
        XCTAssertTrue(slow.bots.contains { $0.steps < RaceState.goal }, "the slowest rival never finishes in a day")
    }
}

final class StrokeTests: XCTestCase {
    /// A drag that lays pebbles cell by cell is folded into one undo step that restores the board
    /// exactly, including a cell the stroke touched twice.
    func testSquashedStrokeUndoesInOneStep() {
        let p = Progression.puzzle(level: 30).puzzle
        var rng = SplitMix64(seed: 77)
        for _ in 0..<40 {
            var s = PlayState(p)
            var free = (0..<p.cellCount).filter { !s.isLocked($0) }
            for i in stride(from: free.count - 1, to: 0, by: -1) { free.swapAt(i, rng.int(below: i + 1)) }
            s.tap(free[0])                                   // an earlier move that must survive
            let before = s.marks, start = s.historyCount
            let n = rng.int(below: 6) + 2
            for c in free[1...n] { s.dragPebbles([c]) }      // the stroke, one cell at a time
            s.tap(free[1])                                   // the same cell again inside the stroke
            s.squashHistory(from: start)
            XCTAssertEqual(s.historyCount, start + 1)
            s.undo()
            XCTAssertEqual(s.marks, before)
            XCTAssertEqual(s.historyCount, start)
        }
        // Nothing to fold: a stroke of one move, or a start past the end, changes nothing.
        var s = PlayState(p)
        let c = (0..<p.cellCount).first { !s.isLocked($0) }!
        s.tap(c); s.squashHistory(from: 0); XCTAssertEqual(s.historyCount, 1)
        s.squashHistory(from: 5); XCTAssertEqual(s.historyCount, 1)
    }
}

final class ConfigTests: XCTestCase {
    func testIntFallsBackAndClamps() {
        XCTAssertEqual(Config.int("12", shipped: 7, lo: 3, hi: 500), 12)
        XCTAssertEqual(Config.int(" 12 ", shipped: 7), 12)
        XCTAssertEqual(Config.int("", shipped: 7), 7)
        XCTAssertEqual(Config.int(nil, shipped: 7), 7)
        XCTAssertEqual(Config.int("12.5", shipped: 7), 7)
        XCTAssertEqual(Config.int("abc", shipped: 7), 7)
        XCTAssertEqual(Config.int("1", shipped: 7, lo: 3, hi: 500), 3)
        XCTAssertEqual(Config.int("99999", shipped: 7, lo: 3, hi: 500), 500)
        XCTAssertEqual(Config.int("-4", shipped: 7), 0)
    }

    /// A list is taken whole or not at all.
    func testListIsAllOrNothing() {
        let shipped = [40, 40, 40, 40, 40]
        XCTAssertEqual(Config.ints("40,45,50,55,60", shipped: shipped, count: 5, bounds: 10...200), [40, 45, 50, 55, 60])
        XCTAssertEqual(Config.ints(" 40, 45 ,50,55,60 ", shipped: shipped, count: 5, bounds: 10...200), [40, 45, 50, 55, 60])
        XCTAssertEqual(Config.ints("40,45,50,55", shipped: shipped, count: 5, bounds: 10...200), shipped, "too short")
        XCTAssertEqual(Config.ints("40,45,50,55,60,70", shipped: shipped, count: 5, bounds: 10...200), shipped, "too long")
        XCTAssertEqual(Config.ints("40,45,x,55,60,70", shipped: shipped, count: 5, bounds: 10...200), shipped,
                       "a broken item must not be dropped so that the rest shifts into place")
        XCTAssertEqual(Config.ints("40,45,,55,60", shipped: shipped, count: 5, bounds: 10...200), shipped, "an empty item")
        XCTAssertEqual(Config.ints("40,45,50,55,6000", shipped: shipped, count: 5, bounds: 10...200), shipped, "a typing slip")
        XCTAssertEqual(Config.ints("", shipped: shipped, count: 5), shipped)
        XCTAssertEqual(Config.ints(nil, shipped: shipped, count: 5), shipped)
    }

    func testEventWindow() {
        // The shipped winter window wraps the year, both ends included.
        for (m, d, on) in [(12, 19, false), (12, 20, true), (12, 31, true), (1, 1, true), (1, 18, true), (1, 19, false), (7, 1, false)] {
            XCTAssertEqual(Config.inWindow(from: "12-20", to: "01-18", month: m, day: d), on, "\(m)-\(d)")
        }
        XCTAssertTrue(Config.inWindow(from: "03-01", to: "03-07", month: 3, day: 7))
        XCTAssertFalse(Config.inWindow(from: "03-01", to: "03-07", month: 3, day: 8))
        XCTAssertTrue(Config.inWindow(from: "05-05", to: "05-05", month: 5, day: 5))
        for bad in ["", "13-01", "00-10", "12-32", "12", "a-b", "12-20-01"] {
            XCTAssertFalse(Config.inWindow(from: bad, to: "01-18", month: 1, day: 1), bad)
            XCTAssertFalse(Config.inWindow(from: "12-20", to: bad, month: 1, day: 1), bad)
        }
    }
}
