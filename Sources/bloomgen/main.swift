import BloomCore
import Foundation

// bloomgen bench FROM TO        — generate main-path levels, print grade and timing
// bloomgen export FROM TO FILE  — write levels as JSON (ship them in the app bundle)
// bloomgen show LEVEL           — print one board as letters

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
case "export":
    let from = Int(args[2]) ?? 1, to = Int(args[3]) ?? 100
    var all: [Puzzle] = []
    for lv in from...to { all.append(Progression.puzzle(level: lv).puzzle) }
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    try! enc.encode(all).write(to: URL(fileURLWithPath: args[4]))
    print("wrote \(all.count) levels")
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
