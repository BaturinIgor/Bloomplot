import BloomCore
import Foundation

// bloomgen bench FROM TO        — generate main-path levels, print grade and timing
// bloomgen export FROM TO FILE  — write levels as JSON (ship them in the app bundle)
// bloomgen show LEVEL           — print one board as letters
// bloomgen bots FROM TO DAYS    — bots play every level + DAYS dailies; prints failures and the curve

let args = CommandLine.arguments
func board(_ p: Puzzle) -> String {
    let letters = Array("ABCDEFGHIJ")
    var out = ""
    let sol = Set(p.solution), giv = Set(p.givens), st = Set(p.stones)
    for r in 0..<p.size {
        var line = ""
        for c in 0..<p.size {
            let i = r * p.size + c
            let ch = String(letters[p.regions[i]])
            line += st.contains(i) ? "#" : (giv.contains(i) ? "*" : (sol.contains(i) ? ch.lowercased() : ch))
        }
        out += line + "\n"
    }
    return out
}

switch args.count > 1 ? args[1] : "bench" {
case "show":
    let lv = Int(args[2]) ?? 1
    let g = Progression.puzzle(level: lv)
    print(board(g.puzzle))
    print(g.grade)
case "golden":
    // Fingerprints of fixed levels and dailies, in the form the golden test table uses.
    for lv in Golden.levels { print("GOLDEN L\(lv) \(Progression.puzzle(level: lv).puzzle.fingerprint)") }
    for d in Golden.days { print("GOLDEN D\(d.0)-\(d.1)-\(d.2) \(Daily.puzzle(year: d.0, month: d.1, day: d.2).puzzle.fingerprint)") }
case "bots":
    let from = Int(args[2]) ?? 1, to = Int(args[3]) ?? 300, days = args.count > 4 ? Int(args[4]) ?? 90 : 90
    var fails: [String] = []
    struct Row { var lv: Int; var size: Int; var score: Int; var hardest: Int; var casual: Double; var hints: Int; var time: Double }
    var rows: [Row] = []
    func check(_ name: String, _ g: GeneratedPuzzle, time: Double) -> Row? {
        let p = g.puzzle
        func fail(_ why: String) { fails.append("\(name): \(why)") }
        if !Rules.isWellFormed(p) { fail("beds not well formed") }
        if !Rules.isSolution(p, sprouts: Set(p.solution)) { fail("stored solution breaks rules") }
        if !Solver.isUnique(p) { fail("more than one answer") }
        for st in p.stones where p.solution.contains(st) { fail("stone on a flower cell \(st)") }
        for gv in p.givens where !p.solution.contains(gv) { fail("given not in solution \(gv)") }
        // 1. Logic bot (every trick): must finish the board exactly.
        let e = LogicEngine(p)
        let (grid, steps) = e.solve()
        let planted = (0..<p.cellCount).filter { grid[$0] == .sprout }
        if planted != p.solution { fail("logic bot could not finish") }
        // 2. Casual bot (no group tricks, no what-if): how much of the board it settles alone.
        let (cg, _) = e.solve(maxTechnique: .confinement)
        let decided = cg.filter { $0 != .unknown }.count
        let casual = Double(decided) / Double(p.cellCount)
        // 3. Hint bot: only presses Hint from an empty board.
        var s = PlayState(p); var hints = 0
        while !s.solved && hints < 600 { HintEngine.useHint(on: &s); hints += 1 }
        if !s.solved { fail("hint bot stuck after \(hints) hints") }
        // 4. Careless bot: plants one wrong flower that breaks no rule yet, then must recover with hints.
        var c = PlayState(p)
        let sol = Set(p.solution)
        if let wrong = (0..<p.cellCount).first(where: { x in !sol.contains(x) && !c.isLocked(x) && Rules.violations(p, sprouts: c.sprouts.union([x])).isEmpty }) {
            c.toggleSprout(wrong)
            if HintEngine.hint(for: c) != .wrongSprout(cell: wrong) { fail("hint did not point at the wrong flower") }
            var k = 0
            while !c.solved && k < 600 { HintEngine.useHint(on: &c); k += 1 }
            if !c.solved { fail("careless bot never recovered") }
        }
        // 5. Solution typed in, any order: wins, and no mistake is counted.
        var w = PlayState(p)
        for x in p.solution.shuffled() where !w.isLocked(x) { _ = w.tap(x); _ = w.tap(x) }
        if !w.solved || w.mistakes > 0 { fail("planting the answer did not win (mistakes \(w.mistakes))") }
        _ = steps
        return Row(lv: 0, size: p.size, score: g.grade.score, hardest: g.grade.hardest.rawValue, casual: casual, hints: hints, time: time)
    }
    // Levels whose board misses its difficulty band today. The generator is fixed by its salt, so the list
    // is exact: a NEW miss (after any change to the generator, the grader or the bands) fails the run, and a
    // level that starts to match is reported so the list can shrink. They go away with the next planned
    // change of boards (round 6 meeting: one change, one re-pin of the golden fingerprints).
    let knownBandMisses: Set<Int> = [105, 110, 225, 265, 285]
    var healed: [Int] = []
    for lv in from...to {
        let t = Date(); let g = Progression.puzzle(level: lv); let dt = Date().timeIntervalSince(t)
        if !g.matchedBand, !knownBandMisses.contains(lv) { fails.append("band: level \(lv) misses its difficulty band (score \(g.grade.score), \(g.attempts) tries)") }
        if g.matchedBand, knownBandMisses.contains(lv) { healed.append(lv) }
        if var r = check("level \(lv)", g, time: dt) { r.lv = lv; rows.append(r) }
    }
    if !healed.isEmpty { print("BAND now matched, take off the known list: \(healed)") }
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 19))!
    var dailyWorst = 0.0, dailyScores: [Int] = []
    for d in 0..<days {
        let date = cal.date(byAdding: .day, value: d, to: start)!
        let comp = cal.dateComponents([.year, .month, .day], from: date)
        let t = Date(); let g = Daily.puzzle(year: comp.year!, month: comp.month!, day: comp.day!); let dt = Date().timeIntervalSince(t)
        dailyWorst = max(dailyWorst, dt); dailyScores.append(g.grade.score)
        _ = check("daily \(comp.year!)-\(comp.month!)-\(comp.day!)", g, time: dt)
    }
    print("CURVE (per 20 levels): levels | size | avg score | max score | what-if levels | casual bot settles | avg hints | worst gen")
    for b in stride(from: from, through: to, by: 20) {
        let r = rows.filter { $0.lv >= b && $0.lv < b + 20 }
        guard !r.isEmpty else { continue }
        let avg = Double(r.map(\.score).reduce(0, +)) / Double(r.count)
        print(String(format: "%4d-%-4d | %@ | %6.1f | %4d | %2d | %5.1f%% | %5.1f | %.2fs", b, min(to, b + 19),
                     Set(r.map(\.size)).sorted().map(String.init).joined(separator: "/"), avg, r.map(\.score).max()!,
                     r.filter { $0.hardest >= Technique.contradiction.rawValue }.count,
                     r.map(\.casual).reduce(0, +) / Double(r.count) * 100, Double(r.map(\.hints).reduce(0, +)) / Double(r.count),
                     r.map(\.time).max()!))
    }
    // Spikes: a level much harder than the 10 before it (the "wall" feeling).
    for (i, r) in rows.enumerated() where i >= 10 {
        let prev = rows[(i - 10)..<i].map(\.score)
        let avg = Double(prev.reduce(0, +)) / 10
        if Double(r.score) > avg * 2.2 && r.score > 40 { print(String(format: "SPIKE level %d score %d vs %.0f before", r.lv, r.score, avg)) }
    }
    // Curve rules (round 5): a tricky bed is harder than the normal levels around it, a boss harder
    // than the tricky beds before it. Violations are failures, so CI goes red.
    for (i, r) in rows.enumerated() {
        let k = Progression.kind(r.lv)
        guard k != .normal, r.lv > 10 else { continue }
        let near = rows[max(0, i - 10)..<i]
        let normals = near.filter { Progression.kind($0.lv) == .normal }.map(\.score)
        let trickies = near.filter { Progression.kind($0.lv) == .hard }.map(\.score)
        if k == .hard, let m = normals.max(), r.score <= m { fails.append("curve: tricky \(r.lv) score \(r.score) <= normal max \(m)") }
        if k == .boss, let m = trickies.max(), r.score <= m { fails.append("curve: boss \(r.lv) score \(r.score) <= tricky max \(m)") }
    }
    print(String(format: "DAILY %d days: score %d–%d, worst gen %.2fs", days, dailyScores.min() ?? 0, dailyScores.max() ?? 0, dailyWorst))
    print("FAILURES \(fails.count)")
    for f in fails.prefix(80) { print("FAIL " + f) }
    if !fails.isEmpty { exit(1) }
case "players":
    // Player-type data for the economy simulation (tools/sim/players.py). For every level: how many
    // hints a player needs who knows the tricks only up to a cap (1 last spot, 2 one-line confinement,
    // 3 group confinement, 4 what-if), always doing what they can before asking for help.
    let from = Int(args[2]) ?? 1, to = Int(args[3]) ?? 300, days = args.count > 4 ? Int(args[4]) ?? 30 : 30
    func need(_ e: LogicEngine, cap: Technique) -> (hints: Int, steps: Int) {
        var g = e.initialGrid(); var h = 0, n = 0
        while !e.isComplete(g) && n < 5000 {
            if let s = e.nextStep(g, maxTechnique: cap) { e.apply(s, to: &g) }
            else if let s = e.nextStep(g) { e.apply(s, to: &g); h += 1 }
            else { break }
            n += 1
        }
        return (h, n)
    }
    func row(_ tag: String, _ id: Int, _ kind: String, _ g: GeneratedPuzzle) {
        let e = LogicEngine(g.puzzle)
        let caps: [Technique] = [.lastSpot, .confinement, .groupConfinement, .contradiction]
        let r = caps.map { need(e, cap: $0) }
        print("\(tag),\(id),\(kind),\(g.puzzle.size),\(g.puzzle.solution.count),\(g.grade.score),\(g.grade.hardest.rawValue),"
              + r.map { String($0.hints) }.joined(separator: ",") + ",\(r[3].steps)")
    }
    print("PH,id,kind,size,flowers,score,hardest,h1,h2,h3,h4,steps")
    for lv in from...to { row("PL", lv, Progression.kind(lv).rawValue, Progression.puzzle(level: lv)) }
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 22))!
    for d in 0..<days {
        let c = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: d, to: start)!)
        row("PD", d + 1, "daily", Daily.puzzle(year: c.year!, month: c.month!, day: c.day!))
    }
case "export":
    let from = Int(args[2]) ?? 1, to = Int(args[3]) ?? 100
    // The app ships these boards (App/Resources/Boards/levels.json) so a level opens at once: a tricky bed
    // took 3–7 s to grow on the phone's own generator. Keyed by level; the grade travels with the board.
    var all: [String: GeneratedPuzzle] = [:]
    let t0 = Date()
    for lv in from...to { all[String(lv)] = Progression.puzzle(level: lv) }
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    try! enc.encode(all).write(to: URL(fileURLWithPath: args[4]))
    print(String(format: "wrote %d levels in %.1f s", all.count, Date().timeIntervalSince(t0)))
default:
    let from = args.count > 2 ? Int(args[2]) ?? 1 : 1
    let to = args.count > 3 ? Int(args[3]) ?? 60 : 60
    var miss = 0
    var worst = 0.0
    let t0 = Date()
    for lv in from...to {
        let t = Date()
        let g = Progression.puzzle(level: lv)
        let dt = Date().timeIntervalSince(t)
        worst = max(worst, dt)
        if !g.matchedBand { miss += 1 }
        let s = Progression.spec(lv)
        print(String(format: "L%4d %@ %2dx%-2d k%d stones %d givens %d | %@ score %3d steps %3d | band %@ | tries %3d | %.2fs",
                     lv, s.kind.rawValue.padding(toLength: 6, withPad: " ", startingAt: 0), s.config.size, s.config.size, s.config.perUnit,
                     g.puzzle.stones.count, g.puzzle.givens.count, "\(g.grade.hardest)".padding(toLength: 16, withPad: " ", startingAt: 0),
                     g.grade.score, g.grade.steps, g.matchedBand ? "ok " : "MISS", g.attempts, dt))
    }
    print(String(format: "levels %d-%d: band missed %d, worst %.2fs, total %.1fs", from, to, miss, worst, Date().timeIntervalSince(t0)))
}
