/// What kind of board to make.
public struct GeneratorConfig: Codable, Hashable, Sendable {
    public var size: Int
    public var perUnit: Int
    public var stones: Int
    /// The board must need at least this trick…
    public var minTechnique: Technique
    /// …and no trick harder than this.
    public var maxTechnique: Technique
    /// Golden sprouts may be added to make a board easier.
    public var allowGivens: Bool
    /// Optional score window inside the band (sum of trick weights).
    public var minScore: Int
    public var maxScore: Int

    public init(size: Int, perUnit: Int = 1, stones: Int = 0, minTechnique: Technique = .autoClear, maxTechnique: Technique = .contradiction,
                allowGivens: Bool = false, minScore: Int = 0, maxScore: Int = .max) {
        self.size = size; self.perUnit = perUnit; self.stones = stones
        self.minTechnique = minTechnique; self.maxTechnique = maxTechnique
        self.allowGivens = allowGivens; self.minScore = minScore; self.maxScore = maxScore
    }
}

public struct GeneratedPuzzle: Codable, Sendable {
    public var puzzle: Puzzle
    public var grade: Grade
    public var attempts: Int
    /// false when the band could not be hit and the closest board was returned.
    public var matchedBand: Bool
}

public enum Generator {
    public static func make(_ cfg: GeneratorConfig, seed: UInt64, maxAttempts: Int = 400) -> GeneratedPuzzle {
        var rng = SplitMix64(seed: seed)
        var best: (Puzzle, Grade, Int)?   // distance
        for attempt in 1...maxAttempts {
            guard let sol = randomSolution(cfg, &rng) else { continue }
            let stones = pickStones(cfg, solution: sol, &rng)
            guard let regions = growRegions(cfg, solution: sol, &rng) else { continue }
            var p = Puzzle(size: cfg.size, perUnit: cfg.perUnit, regions: regions, stones: stones, givens: [], solution: sol)
            guard makeUnique(&p, &rng) else { continue }

            var grade = LogicEngine(p).grade()
            // Too hard or needs guessing: plant golden sprouts until it fits.
            if cfg.allowGivens {
                var tries = 0
                while (!grade.solvedByLogic || grade.hardest > cfg.maxTechnique || grade.score > cfg.maxScore) && tries < cfg.size * cfg.perUnit / 3 + 1 {
                    let free = p.solution.filter { !p.givens.contains($0) }
                    guard !free.isEmpty else { break }
                    p.givens = (p.givens + [rng.pick(free)]).sorted()
                    grade = LogicEngine(p).grade()
                    tries += 1
                }
            }
            let d = distance(grade, cfg)
            if d == 0 { return GeneratedPuzzle(puzzle: p, grade: grade, attempts: attempt, matchedBand: true) }
            if grade.solvedByLogic, best == nil || d < best!.2 { best = (p, grade, d) }
        }
        if let b = best { return GeneratedPuzzle(puzzle: b.0, grade: b.1, attempts: maxAttempts, matchedBand: false) }
        // Extremely unlikely: fall back to any unique board with givens until logic solves it.
        var cfg2 = cfg; cfg2.allowGivens = true; cfg2.minTechnique = .autoClear; cfg2.maxTechnique = .contradiction
        cfg2.minScore = 0; cfg2.maxScore = .max
        return make(cfg2, seed: seed &+ 1, maxAttempts: maxAttempts)
    }

    static func distance(_ g: Grade, _ cfg: GeneratorConfig) -> Int {
        guard g.solvedByLogic else { return 10_000 }
        var d = 0
        if g.hardest < cfg.minTechnique { d += 100 * (cfg.minTechnique.rawValue - g.hardest.rawValue) }
        if g.hardest > cfg.maxTechnique { d += 100 * (g.hardest.rawValue - cfg.maxTechnique.rawValue) }
        if g.score < cfg.minScore { d += cfg.minScore - g.score }
        if g.score > cfg.maxScore { d += g.score - cfg.maxScore }
        return d
    }

    // MARK: pieces

    static func randomSolution(_ cfg: GeneratorConfig, _ rng: inout SplitMix64) -> [Int]? {
        let n = cfg.size, k = cfg.perUnit
        var masks: [Int] = []
        for m in 0..<(1 << n) where m.nonzeroBitCount == k && (m & (m >> 1)) == 0 { masks.append(m) }
        var colCount = [Int](repeating: 0, count: n)
        var rows: [Int] = []
        var budget = 20_000
        func rec(_ r: Int, _ prev: Int) -> Bool {
            budget -= 1
            if budget < 0 { return false }
            if r == n { return colCount.allSatisfy { $0 == k } }
            let block = prev | (prev << 1) | (prev >> 1)
            var opts = masks.filter { $0 & block == 0 }
            rng.shuffle(&opts)
            let rowsLeft = n - r - 1
            for m in opts {
                var ok = true
                for c in 0..<n where (m >> c) & 1 == 1 && colCount[c] >= k { ok = false; break }
                guard ok else { continue }
                for c in 0..<n where (m >> c) & 1 == 1 { colCount[c] += 1 }
                for c in 0..<n {
                    let cap = (m >> c) & 1 == 1 ? rowsLeft / 2 : (rowsLeft + 1) / 2
                    if k - colCount[c] > cap { ok = false; break }
                }
                if ok { rows.append(m); if rec(r + 1, m) { return true }; rows.removeLast() }
                for c in 0..<n where (m >> c) & 1 == 1 { colCount[c] -= 1 }
            }
            return false
        }
        guard rec(0, 0) else { return nil }
        var sol: [Int] = []
        for (r, m) in rows.enumerated() { for c in 0..<n where (m >> c) & 1 == 1 { sol.append(r * n + c) } }
        return sol
    }

    static func pickStones(_ cfg: GeneratorConfig, solution: [Int], _ rng: inout SplitMix64) -> [Int] {
        guard cfg.stones > 0 else { return [] }
        let solSet = Set(solution)
        var free = (0..<(cfg.size * cfg.size)).filter { !solSet.contains($0) }
        rng.shuffle(&free)
        return Array(free.prefix(cfg.stones))
    }

    /// Grows beds from the solution cells. With 2 per bed, grows 2n small beds and pairs up touching ones.
    static func growRegions(_ cfg: GeneratorConfig, solution: [Int], _ rng: inout SplitMix64) -> [Int]? {
        let n = cfg.size
        let seeds = solution
        var owner = [Int](repeating: -1, count: n * n)
        for (i, s) in seeds.enumerated() { owner[s] = i }
        let geo = Geometry(Puzzle(size: n, regions: [Int](repeating: 0, count: n * n).enumerated().map { $0.offset % n }))
        var sizes = [Int](repeating: 1, count: seeds.count)
        var cellsOf = seeds.map { [$0] }
        var left = n * n - seeds.count
        // Some beds are "lazy" so shapes vary: long snakes next to small blobs.
        let appetite = (0..<seeds.count).map { _ in 0.35 + Double(rng.int(below: 100)) / 100.0 }
        while left > 0 {
            var frontier: [(Int, Int)] = []   // (bed, cell)
            for b in 0..<seeds.count {
                for c in cellsOf[b] { for nb in geo.orthogonal(c) where owner[nb] == -1 { frontier.append((b, nb)) } }
            }
            guard !frontier.isEmpty else { return nil }
            // Tournament: prefer smaller or hungrier beds.
            var choice = rng.pick(frontier)
            for _ in 0..<2 {
                let other = rng.pick(frontier)
                let a = Double(sizes[choice.0]) / appetite[choice.0]
                let b = Double(sizes[other.0]) / appetite[other.0]
                if b < a { choice = other }
            }
            owner[choice.1] = choice.0
            cellsOf[choice.0].append(choice.1)
            sizes[choice.0] += 1
            left -= 1
        }
        if cfg.perUnit == 1 {
            // No tiny beds on bigger boards (a 1-cell bed gives its flower away): ≥2 cells on 6–7, ≥3 on 8+.
            let minBed = n < 6 ? 0 : n < 8 ? 2 : 3
            return (sizes.min() ?? 0) < minBed ? nil : owner
        }

        // Pair up 2n small beds into n beds.
        let m = seeds.count
        var adj = [Set<Int>](repeating: [], count: m)
        for c in 0..<(n * n) { for nb in geo.orthogonal(c) where owner[nb] != owner[c] { adj[owner[c]].insert(owner[nb]) } }
        for _ in 0..<60 {
            var match = [Int](repeating: -1, count: m)
            var order = Array(0..<m)
            rng.shuffle(&order)
            // Beds with fewer options first.
            order.sort { adj[$0].count < adj[$1].count }
            var ok = true
            for b in order where match[b] == -1 {
                let opts = adj[b].filter { match[$0] == -1 }.sorted()
                guard !opts.isEmpty else { ok = false; break }
                let o = rng.pick(opts)
                match[b] = o; match[o] = b
            }
            guard ok else { continue }
            var label = [Int](repeating: -1, count: m)
            var next = 0
            for b in 0..<m where label[b] == -1 { label[b] = next; label[match[b]] = next; next += 1 }
            // Two solution cells of one bed must not touch (they can't both be sprouts otherwise).
            return owner.map { label[$0] }
        }
        return nil
    }

    /// Moves cells between beds until the board has exactly one answer.
    static func makeUnique(_ p: inout Puzzle, _ rng: inout SplitMix64) -> Bool {
        let solSet = Set(p.solution)
        let geo = Geometry(p)
        for _ in 0..<(p.size * 8) {
            let sols = Solver.solutions(p, limit: 2)
            if sols.count == 1 { return true }
            guard sols.count == 2 else { return false }
            let alt = sols.first { $0 != p.solution } ?? sols[1]
            var diff = alt.filter { !solSet.contains($0) }
            rng.shuffle(&diff)
            var moved = false
            for c in diff {
                let from = p.regions[c]
                var targets = Array(Set(geo.orthogonal(c).map { p.regions[$0] }).subtracting([from])).sorted()
                rng.shuffle(&targets)
                for t in targets {
                    var q = p
                    q.regions[c] = t
                    if regionConnected(q, from, geo) { p = q; moved = true; break }
                }
                if moved { break }
            }
            if !moved { return false }
        }
        return Solver.isUnique(p)
    }

    static func regionConnected(_ p: Puzzle, _ region: Int, _ geo: Geometry) -> Bool {
        let cells = (0..<p.cellCount).filter { p.regions[$0] == region }
        guard let start = cells.first else { return false }
        let set = Set(cells)
        var seen: Set<Int> = [start]
        var stack = [start]
        while let c = stack.popLast() {
            for nb in geo.orthogonal(c) where set.contains(nb) && !seen.contains(nb) { seen.insert(nb); stack.append(nb) }
        }
        return seen.count == cells.count
    }
}
