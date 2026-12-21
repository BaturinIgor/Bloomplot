import SwiftUI
import BloomCore

enum GardenerMood: String { case idle = "master", blink, happy, cheer, sad, surprised, thinking, pointing, wave, water1, water2, sleep }

/// One level on screen: wraps the core PlayState and adds timing, highlights and the bloom sequence.
@MainActor
final class GameModel: ObservableObject {
    let level: Int
    let puzzle: Puzzle
    let kind: Progression.Kind
    /// This board needs the «what if» trick (the hardest step of its grading).
    let needsWhatIf: Bool
    let geometry: Geometry
    /// region index -> bed kind index
    let bedOfRegion: [Int]

    @Published private(set) var state: PlayState {
        // Recomputed once per move, not once per cell per redraw.
        didSet { if state.sprouts != oldValue.sprouts { conflicts = state.conflicts } }
    }
    private(set) var conflicts: Set<Int> = []
    @Published var mood: GardenerMood = .idle
    @Published var hintCells: Set<Int> = []
    @Published var hintUnits: Set<Int> = []
    /// One line from the hedgehog saying WHY the hint is true.
    /// A hint comes in two steps: the hedgehog first shows where to look and says why (that spends the hint);
    /// a second tap on Hint plays the move out for free. Any move by the player drops the offer.
    @Published var pendingHint: Hint? = nil
    @Published var hintWhy: L10n.Key? = nil        // cells of the lines/beds that explain a hint
    @Published var bloomed: Set<Int> = []           // cells whose flower is fully open
    @Published var budded: Set<Int> = []            // cells showing the bud
    @Published var showWin = false
    @Published var lastPlanted: Int? = nil
    @Published var shakeCell: Int? = nil
    private var chain = 0                           // finished beds/lines in a row, for the rising chime
    @Published var completedUnits: Set<Int> = []    // cells of rows/cols/beds that are correctly finished (green flash)
    @Published var reward = WinReward()
    /// Paid boosters used this level (they break the clean-solve streak like hints do).
    private(set) var boostersUsed = 0

    let startedAt = Date()
    private(set) var seconds = 0
    /// Time spent with the app in the background is not play time (the daily share shows the real solve time).
    private var pausedTotal: TimeInterval = 0
    private var pausedAt: Date? = nil
    private var observers: [NSObjectProtocol] = []
    private var moodTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    private var shakeTask: Task<Void, Never>?
    /// The bloom wave and its pops: cancelled when the level screen goes away.
    private var waveTask: Task<Void, Never>?

    /// Called when the level screen closes: nothing keeps popping or buzzing on the next screen.
    func stopEffects() {
        saveUnfinished()
        waveTask?.cancel(); hintTask?.cancel(); shakeTask?.cancel(); moodTask?.cancel()
    }

    init(level: Int, puzzle g: GeneratedPuzzle) {
        self.level = level
        puzzle = g.puzzle
        kind = level == DailyPuzzle.levelCode ? .hard : Progression.kind(level)
        needsWhatIf = g.grade.hardest == .contradiction
        geometry = Geometry(g.puzzle)
        var order = Array(0..<BedKind.all.count)
        var rng = SplitMix64(seed: SplitMix64.seed(0xBED5, UInt64(level)))
        rng.shuffle(&order)
        bedOfRegion = Array(order.prefix(g.puzzle.size))
        state = PlayState(g.puzzle)
        if let f = Launch.double("-fill") { prefill(f) }
        restoreUnfinished()
        conflicts = state.conflicts
        if PerfProbe.enabled { autoplay() }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            let now = Date()
            Task { @MainActor in if self?.pausedAt == nil { self?.pausedAt = now }; self?.saveUnfinished() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            let now = Date()
            Task { @MainActor in
                guard let self, let t = self.pausedAt else { return }
                self.pausedTotal += now.timeIntervalSince(t); self.pausedAt = nil
            }
        })
    }

    // MARK: unfinished level (round 5: leaving a 10×10 lost the whole board)

    private struct Saved: Codable { var key: String; var solution: [Int]; var marks: [Mark]; var mistakes: Int; var hints: Int; var boosters: Int; var seconds: Double }
    private static let savedKey = "bloom_unfinished"
    private var saveKey: String { isDaily ? "d" + dailyKey : "l\(level)" }
    /// Play time from an earlier sitting of this same board.
    private var priorSeconds: Double = 0

    private func restoreUnfinished() {
        guard !Launch.isScreenshot, let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let s = try? JSONDecoder().decode(Saved.self, from: data),
              s.key == saveKey, s.solution == puzzle.solution else { return }
        state.restore(marks: s.marks, mistakes: s.mistakes, hints: s.hints)
        boostersUsed = s.boosters
        priorSeconds = s.seconds
    }

    func saveUnfinished() {
        guard !Launch.isScreenshot else { return }
        if state.solved { UserDefaults.standard.removeObject(forKey: Self.savedKey); return }
        let touched = state.marks.indices.contains { !state.isLocked($0) && state.marks[$0] != .empty }
        guard touched else { return }
        let s = Saved(key: saveKey, solution: puzzle.solution, marks: state.marks, mistakes: state.mistakes,
                      hints: state.hintsUsed, boosters: boostersUsed, seconds: playedSeconds)
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: Self.savedKey) }
    }

    private var playedSeconds: Double { priorSeconds + Date().timeIntervalSince(startedAt) - pausedTotal }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    var size: Int { puzzle.size }
    var isDaily: Bool { level == DailyPuzzle.levelCode }
    var stars: Int { Scoring.stars(mistakes: state.mistakes, hintsUsed: state.hintsUsed) }

    func bed(of cell: Int) -> BedKind { BedKind.all[bedOfRegion[puzzle.regions[cell]]] }

    // MARK: input

    /// Tutorial: while set, only this cell reacts (the hand step can't be done wrong).
    var onlyCell: Int? = nil

    func tap(_ c: Int) {
        guard !state.solved, !state.isLocked(c) else { return }
        if let o = onlyCell, o != c { Haptics.soft(); return }
        clearWhy()
        let before = state.mistakes
        let m = state.tap(c)
        Haptics.tap()
        if m == .sprout {
            lastPlanted = c
            if state.mistakes > before { mistake(c) } else { if Juice.on { Sound.play(.pop, volume: 0.55) }; checkLines(around: c) }
        } else if m == .pebble {
            if Juice.on { Sound.play(.tick, volume: 0.35) }
        }
        afterMove()
    }

    private var strokeStart: Int? = nil

    func pebble(_ cells: [Int]) {
        guard !state.solved, onlyCell == nil else { return }
        if strokeStart == nil { strokeStart = state.historyCount; clearWhy() }
        if state.dragPebbles(cells) > 0 { Haptics.soft(); if Juice.on { Sound.play(.tick, volume: 0.22) } }
    }

    /// End of a pebble drag: the whole stroke undoes in one step.
    func endStroke() {
        if let s = strokeStart { state.squashHistory(from: s) }
        strokeStart = nil
        saveUnfinished()
    }

    /// The hedgehog's "why" stays until the player's next move (it vanished after 4 s).
    private func clearWhy() {
        if hintWhy != nil { withAnimation(.easeOut(duration: 0.25)) { hintWhy = nil } }
        if pendingHint != nil {
            pendingHint = nil
            hintTask?.cancel()
            withAnimation(.easeOut(duration: 0.25)) { hintCells = []; hintUnits = [] }
        }
    }

    func undo() {
        clearWhy()
        state.undo()
        saveUnfinished()
        Haptics.soft()
        setMood(.thinking, for: 0.8)
    }

    /// Returns false when the player has none left (the screen then offers the shop).
    @discardableResult
    func useBooster(_ id: String) -> Bool {
        let p = Progress.shared
        guard onlyCell == nil else { return true }   // tutorial hand step: only the shown cell
        guard !state.solved else { return true }   // never offer the shop over the win screen
        if id == "hint", pendingHint != nil { playHint(); return true }   // second tap: the move, already paid for
        guard p.boosters(id) > 0 else { return false }
        // Spend only when the booster actually did something.
        var worked = true
        switch id {
        case "hint": hint()
        case "automark": worked = autoMark()
        case "magic": worked = magic()
        default: worked = false
        }
        guard worked else { return true }
        p.d.boosters[id, default: 0] -= 1
        // Pebbles only marks what logic already proves, so it never breaks the clean streak.
        if id != "automark" { boostersUsed += 1 }
        Analytics.log("booster_use", ["id": id, "level": level])
        return true
    }

    /// Magic watering can: plants one correct sprout in the bed that is furthest from done.
    @discardableResult
    func magic() -> Bool {
        guard !state.solved else { return false }
        let sprouts = state.sprouts
        let missing = puzzle.solution.filter { !sprouts.contains($0) }
        guard let c = missing.min(by: { a, b in
            let ra = geometry.regionCells[puzzle.regions[a]].filter { sprouts.contains($0) }.count
            let rb = geometry.regionCells[puzzle.regions[b]].filter { sprouts.contains($0) }.count
            return ra < rb }) else { return false }
        // Pull up wrong flowers that would clash with the new one (same row/column/bed or touching),
        // so the watering can never creates a conflict; then plant.
        let solution = Set(puzzle.solution)
        var clash = Set(geometry.neighbors[c])
        for u in geometry.unitsOfCell[c] { clash.formUnion(geometry.units[u]) }
        let wrong = sprouts.filter { !solution.contains($0) && clash.contains($0) }.sorted()
        if !wrong.isEmpty { state.set(wrong, to: .empty) }
        state.set([c], to: .sprout)
        state.countHint()   // round 5: the can was a free «perfect» (stars and the daily share only saw hints)
        lastPlanted = c
        hintCells = [c]
        setMood(.water1, for: 0.4) { self.setMood(.water2, for: 0.6) }
        Sound.play(.sparkle)
        checkLines(around: c)
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            withAnimation(.easeOut(duration: 0.4)) { self?.hintCells = [] }
        }
        afterMove()
        return true
    }

    @discardableResult
    func autoMark() -> Bool {
        let marked = state.autoMark()
        if marked.isEmpty { setMood(.thinking, for: 1.0); return false }
        Haptics.soft()
        setMood(.water1, for: 0.4) { self.setMood(.water2, for: 0.5) }
        return true
    }

    /// Step one: where to look and why. The board is not touched yet.
    func hint() {
        guard !state.solved else { return }
        let h = HintEngine.hint(for: state)
        guard h != .none else { return }
        state.countHint()
        pendingHint = h
        show(h, played: false)
        setMood(.pointing, for: 1.6)
        Haptics.soft()
        saveUnfinished()
    }

    /// Step two (a second tap on Hint): the hedgehog makes the move.
    func playHint() {
        guard let h = pendingHint, !state.solved else { pendingHint = nil; return }
        pendingHint = nil
        HintEngine.perform(h, on: &state)
        show(h, played: true)
        setMood(.pointing, for: 1.2)
        Haptics.soft()
        if Juice.on { Sound.play(.tick, volume: 0.35) }
        afterMove()
    }

    /// Lights the lines and beds that explain a hint; the target cells light up only once the move is
    /// played (or when there is no line to point at), so step one never gives the cell away.
    private func show(_ h: Hint, played: Bool) {
        var cells = Set<Int>()
        var units = Set<Int>()
        var why: L10n.Key? = nil
        switch h {
        case .conflict(let cs): cells = Set(cs); why = .whyConflict
        case .wrongSprout(let c), .wrongPebble(let c): cells = [c]; why = .whyWrong
        case .step(let s):
            cells = Set(s.plant + s.clear)
            for u in s.units { units.formUnion(cellsOf(u)) }
            switch s.technique {
            case .autoClear: why = .whyAuto
            case .lastSpot: why = .whyLast
            case .confinement: why = .whyConf
            case .groupConfinement: why = .whyGroup
            case .contradiction: why = .whyWhatIf
            }
        case .none: break
        }
        hintTask?.cancel()
        hintCells = (played || units.isEmpty) ? cells : []
        hintUnits = units
        withAnimation(.easeOut(duration: 0.25)) { hintWhy = why }
        guard played else { return }
        hintTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { self?.hintCells = []; self?.hintUnits = [] }
        }
    }

    func cellsOf(_ u: UnitRef) -> [Int] {
        switch u {
        case .row(let r): return geometry.rows[r]
        case .col(let c): return geometry.cols[c]
        case .region(let g): return geometry.regionCells[g]
        }
    }

    // MARK: feedback

    private func mistake(_ c: Int) {
        Haptics.error()
        chain = 0
        Sound.play(.fail, volume: 0.4)
        shakeCell = c
        setMood(.sad, for: 1.2)
        shakeTask?.cancel()
        shakeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            // No animation on the reset, or the cell shakes a second time on the way back.
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { self?.shakeCell = nil }
        }
    }

    /// Flashes lines and beds the new sprout filled by the rules (enough flowers, none breaking a rule).
    /// Judged by the rules only, never by the hidden solution, so the chime can't give the answer away.
    private func checkLines(around c: Int) {
        let sprouts = state.sprouts
        let bad = conflicts
        var done = Set<Int>()
        for ui in geometry.unitsOfCell[c] {
            let u = geometry.units[ui]
            let s = u.filter { sprouts.contains($0) }
            if s.count == puzzle.perUnit && !s.contains(where: { bad.contains($0) }) { done.formUnion(u) }
        }
        if done.isEmpty { setMood(.happy, for: 0.7); return }
        Haptics.success()
        // Each bed or line finished in a row rings a little higher (reset by a mistake).
        chain += 1
        if Juice.on, !state.solved { Sound.note(.sparkle, chain - 1, volume: 0.7) }
        withAnimation(.easeOut(duration: 0.2)) { completedUnits = done }
        setMood(.happy, for: 1.0)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation(.easeOut(duration: 0.5)) { self?.completedUnits = [] }
        }
    }

    private func afterMove() {
        if state.solved { win() }
        saveUnfinished()
    }

    var shareText: String { DailyShare.text(number: dailyNumber, seconds: seconds, stars: stars, hints: state.hintsUsed, mistakes: state.mistakes) }
    /// The daily is pinned to the day it was opened, so a solve after midnight still counts for that day.
    let dailyKey = DailyPuzzle.key
    let dailyNumber = DailyPuzzle.number

    private func win() {
        seconds = Launch.isScreenshot ? 134 : max(1, Int(playedSeconds))
        setMood(.cheer, for: 100)
        Haptics.success()
        // Bloom wave: row by row, bud first, then open.
        let cells = puzzle.solution.sorted()
        waveTask = Task { [weak self] in
            for (i, c) in cells.enumerated() {
                try? await Task.sleep(nanoseconds: i == 0 ? 250_000_000 : 110_000_000)
                if Task.isCancelled { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { _ = self?.budded.insert(c) }
                Haptics.soft()
                // The bloom wave climbs a little scale of soft pops.
                if Juice.on { Sound.note(.pop, i * 8 / max(1, cells.count), volume: 0.35) }
                let cc = c
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 260_000_000)
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { _ = self?.bloomed.insert(cc) }
                }
            }
            // The jingle lands on the full bloom, then the board stays in view a moment before the card.
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            Sound.duckMusic(for: 2.5)
            Sound.play((self?.stars ?? 0) == 3 || self?.kind == .boss ? .fanfare : .win)
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.35)) { self?.showWin = true }
        }
        // Safety net: whatever happens to the bloom wave, a solved board always gets its win screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Double(cells.count) * 0.11 + 3.0) { [weak self] in
            guard let self, !self.showWin else { return }
            withAnimation(.easeInOut(duration: 0.35)) { self.showWin = true }
        }
        if isDaily {
            let p = Progress.shared
            let fresh = !p.d.dailyDone.contains(dailyKey) && !DailyPuzzle.clockMovedBack
            var week = false
            if fresh {
                p.d.dailyDone = Array((p.d.dailyDone + [dailyKey]).suffix(60))
                p.d.dailyShare = [dailyKey: shareText]
                Notify.askAfterFirstDaily()
                p.d.coins += DailyPuzzle.prize.coins; p.d.dew += DailyPuzzle.prize.dew
                // Seven days in a row: a mystery seed and dew on top of the day's prize.
                if DailyPuzzle.streak > 0, DailyPuzzle.streak % 7 == 0 {
                    week = true
                    p.d.seeds += DailyPuzzle.weekPrize.seeds; p.d.dew += DailyPuzzle.weekPrize.dew
                    Analytics.log("daily_week", ["streak": DailyPuzzle.streak])
                }
            }
            reward = WinReward(coins: fresh ? DailyPuzzle.prize.coins : 0, seed: week,
                               dew: fresh ? DailyPuzzle.prize.dew + (week ? DailyPuzzle.weekPrize.dew : 0) : 0, firstTime: fresh)
            Analytics.log("daily_win", ["seconds": seconds, "stars": stars])
        } else {
            LevelCache.prefetch(level + 1)
            reward = Progress.shared.finish(level: level, kind: kind, stars: stars,
                                            mistakes: state.mistakes, hints: state.hintsUsed + boostersUsed)
            RatingAsk.maybeAsk(level: level, stars: stars, mistakes: state.mistakes)
            if reward.firstTime, level == 10 { Notify.askOnce() }
        }
        GameCenter.submit()
    }

    func setMood(_ m: GardenerMood, for seconds: Double, then: (() -> Void)? = nil) {
        moodTask?.cancel()
        withAnimation(.easeInOut(duration: 0.12)) { mood = m }
        moodTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if let then { then() } else { withAnimation(.easeInOut(duration: 0.15)) { self?.mood = .idle } }
        }
    }

    /// CI perf run: play the level like a player (pebbles, a wrong flower, then the solution) so every
    /// effect (puff, pebble drop, shine, chime, bloom wave, win count-up) is measured.
    private func autoplay() {
        let sol = puzzle.solution
        let others = (0..<(puzzle.size * puzzle.size)).filter { !sol.contains($0) && !state.isLocked($0) }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            for c in others.prefix(8) {
                try? await Task.sleep(nanoseconds: 180_000_000)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { self?.tap(c) }
            }
            for c in sol where self?.state.isLocked(c) == false {
                try? await Task.sleep(nanoseconds: 450_000_000)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) {
                    self?.tap(c)
                    if self?.state.marks[c] == .pebble { self?.tap(c) }
                }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self else { PerfProbe.shared.note = "model_gone"; return }
            let wrong = sol.filter { self.state.marks[$0] != .sprout && !self.state.isLocked($0) }
            PerfProbe.shared.note = "solved=\(self.state.solved) unplanted=\(wrong) sprouts=\(self.state.sprouts.count)/\(sol.count) mistakes=\(self.state.mistakes)"
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            PerfProbe.shared.note += " bloomed=\(self.bloomed.count) showWin=\(self.showWin)"
        }
    }

    /// CI screenshots: plant a share of the solution.
    private func prefill(_ share: Double) {
        let n = Int(Double(puzzle.solution.count) * share)
        for c in puzzle.solution.prefix(n) where !state.isLocked(c) { state.toggleSprout(c) }
        state.autoMark()
        if state.solved { win() }
    }
}

/// One prepared generator per kind (a new one per tap was late and cost the Taptic Engine a warm-up each time).
@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let softGen = UIImpactFeedbackGenerator(style: .soft)
    private static let note = UINotificationFeedbackGenerator()
    static func tap() { light.impactOccurred(); light.prepare() }
    static func soft() { softGen.impactOccurred(intensity: 0.6); softGen.prepare() }
    static func success() { note.notificationOccurred(.success); note.prepare() }
    static func error() { note.notificationOccurred(.error); note.prepare() }
}
