import SwiftUI
import BloomCore

enum GardenerMood: String { case idle = "master", blink, happy, cheer, sad, surprised, thinking, pointing, wave, water1, water2, sleep }

/// One level on screen: wraps the core PlayState and adds timing, highlights and the bloom sequence.
@MainActor
final class GameModel: ObservableObject {
    let level: Int
    let puzzle: Puzzle
    let kind: Progression.Kind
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
    @Published var hintWhy: L10n.Key? = nil        // cells of the lines/beds that explain a hint
    @Published var bloomed: Set<Int> = []           // cells whose flower is fully open
    @Published var budded: Set<Int> = []            // cells showing the bud
    @Published var showWin = false
    @Published var lastPlanted: Int? = nil
    @Published var shakeCell: Int? = nil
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

    init(level: Int, puzzle g: GeneratedPuzzle) {
        self.level = level
        puzzle = g.puzzle
        kind = level == DailyPuzzle.levelCode ? .hard : Progression.kind(level)
        geometry = Geometry(g.puzzle)
        var order = Array(0..<BedKind.all.count)
        var rng = SplitMix64(seed: SplitMix64.seed(0xBED5, UInt64(level)))
        rng.shuffle(&order)
        bedOfRegion = Array(order.prefix(g.puzzle.size))
        state = PlayState(g.puzzle)
        if let f = Launch.double("-fill") { prefill(f) }
        conflicts = state.conflicts
        if let mode = Launch.value("-autoplay") { Task { @MainActor [weak self] in await self?.autoplay(mode) } }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            let now = Date()
            Task { @MainActor in if self?.pausedAt == nil { self?.pausedAt = now } }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            let now = Date()
            Task { @MainActor in
                guard let self, let t = self.pausedAt else { return }
                self.pausedTotal += now.timeIntervalSince(t); self.pausedAt = nil
            }
        })
    }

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
        let before = state.mistakes
        let m = state.tap(c)
        Haptics.tap()
        if m == .sprout {
            lastPlanted = c
            if state.mistakes > before { mistake(c) } else { checkLines(around: c) }
        }
        afterMove()
    }

    func pebble(_ cells: [Int]) {
        guard !state.solved, onlyCell == nil else { return }
        state.dragPebbles(cells)
        if !cells.isEmpty { Haptics.soft() }
    }

    func undo() {
        state.undo()
        Haptics.soft()
        setMood(.thinking, for: 0.8)
    }

    /// Returns false when the player has none left (the screen then offers the shop).
    @discardableResult
    func useBooster(_ id: String) -> Bool {
        let p = Progress.shared
        guard onlyCell == nil else { return true }   // tutorial hand step: only the shown cell
        guard !state.solved else { return true }   // never offer the shop over the win screen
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

    func hint() {
        guard !state.solved else { return }
        let h = HintEngine.useHint(on: &state)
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
        hintCells = cells
        hintUnits = units
        withAnimation(.easeOut(duration: 0.25)) { hintWhy = why }
        setMood(.pointing, for: 1.6)
        Haptics.soft()
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { self?.hintCells = []; self?.hintUnits = [] }
            try? await Task.sleep(nanoseconds: 2_200_000_000)   // the words stay a bit longer than the glow
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { self?.hintWhy = nil }
        }
        afterMove()
    }

    func cellsOf(_ u: UnitRef) -> [Int] {
        switch u {
        case .row(let r): return geometry.rows[r]
        case .col(let c): return geometry.cols[c]
        case .region(let g): return geometry.regionCells[g]
        }
    }


    // MARK: promo footage (CI `promo`: launch arguments only, never in the app)

    /// A bot that plays like a careful person: for every deduction it drops pebbles on the cleared cells,
    /// then plants (two taps, like a player). Modes: solve | explain (shows the hint glow and the gardener's
    /// «why» before each step) | mistake (plants a wrong sprout first, then undoes it) | puzzle (holds
    /// `-pause` seconds before the last sprout). `-speed` scales every wait (1 = calm human pace).
    @MainActor
    private func autoplay(_ mode: String) async {
        let speed = Launch.double("-speed") ?? 1
        func nap(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(max(0, s / speed) * 1_000_000_000)) }
        await nap(Launch.double("-delay") ?? 1.8)
        if mode == "mistake", let wrong = (0..<puzzle.cellCount).first(where: { c in
            !puzzle.solution.contains(c) && !state.isLocked(c) && state.marks[c] == .empty
                && geometry.neighbors[c].contains(where: { puzzle.solution.contains($0) }) }) {
            tap(wrong); await nap(0.3); tap(wrong)
            await nap(2.2)
            undo(); undo(); await nap(1.0)
        }
        var guardN = 0
        while !state.solved, guardN < 200 {
            guardN += 1
            guard case .step(let st) = HintEngine.hint(for: state) else { break }
            if mode == "explain", st.technique != .autoClear {
                var units = Set<Int>()
                for u in st.units { units.formUnion(cellsOf(u)) }
                withAnimation(.easeOut(duration: 0.25)) {
                    hintUnits = units; hintCells = Set(st.plant + st.clear)
                    hintWhy = [.whyAuto, .whyLast, .whyConf, .whyGroup, .whyWhatIf][st.technique.rawValue]
                }
                setMood(.pointing, for: 1.6)
                await nap(2.2)
                withAnimation(.easeOut(duration: 0.3)) { hintCells = []; hintUnits = [] }
            }
            for c in st.clear where state.marks[c] == .empty {
                pebble([c]); await nap(0.07)
            }
            if !st.clear.isEmpty { await nap(0.35) }
            for c in st.plant where state.marks[c] != .sprout {
                if mode == "puzzle", state.sprouts.count == puzzle.solution.count - 1 {
                    await nap(Launch.double("-pause") ?? 3)
                }
                if state.marks[c] == .empty { tap(c); await nap(0.22) }
                tap(c)
                await nap(0.75)
            }
            if mode == "explain" { withAnimation(.easeOut(duration: 0.3)) { hintWhy = nil } }
        }
    }

    // MARK: feedback

    private func mistake(_ c: Int) {
        Haptics.error()
        shakeCell = c
        setMood(.sad, for: 1.2)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            self?.shakeCell = nil
        }
    }

    /// Flashes lines and beds that the new sprout completed correctly.
    private func checkLines(around c: Int) {
        let sol = Set(puzzle.solution)
        let sprouts = state.sprouts
        var done = Set<Int>()
        for ui in geometry.unitsOfCell[c] {
            let u = geometry.units[ui]
            let s = u.filter { sprouts.contains($0) }
            if s.count == puzzle.perUnit && s.allSatisfy({ sol.contains($0) }) { done.formUnion(u) }
        }
        if done.isEmpty { setMood(.happy, for: 0.7); return }
        Haptics.success()
        withAnimation(.easeOut(duration: 0.2)) { completedUnits = done }
        setMood(.happy, for: 1.0)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation(.easeOut(duration: 0.5)) { self?.completedUnits = [] }
        }
    }

    private func afterMove() {
        if state.solved { win() }
    }

    var shareText: String { DailyShare.text(number: dailyNumber, seconds: seconds, stars: stars, hints: state.hintsUsed, mistakes: state.mistakes) }
    /// The daily is pinned to the day it was opened, so a solve after midnight still counts for that day.
    let dailyKey = DailyPuzzle.key
    let dailyNumber = DailyPuzzle.number

    private func win() {
        seconds = Launch.isScreenshot ? 134 : max(1, Int(Date().timeIntervalSince(startedAt) - pausedTotal))
        setMood(.cheer, for: 100)
        Haptics.success()
        // Bloom wave: row by row, bud first, then open.
        let cells = puzzle.solution.sorted()
        Task { [weak self] in
            for (i, c) in cells.enumerated() {
                try? await Task.sleep(nanoseconds: i == 0 ? 250_000_000 : 110_000_000)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { _ = self?.budded.insert(c) }
                Haptics.soft()
                let cc = c
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 260_000_000)
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { _ = self?.bloomed.insert(cc) }
                }
            }
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            withAnimation(.easeInOut(duration: 0.35)) { self?.showWin = true }
        }
        if isDaily {
            let p = Progress.shared
            let fresh = !p.d.dailyDone.contains(dailyKey)
            if fresh {
                p.d.dailyDone = Array((p.d.dailyDone + [dailyKey]).suffix(60))
                p.d.dailyShare = [dailyKey: shareText]
                Notify.askAfterFirstDaily()
                p.d.coins += DailyPuzzle.prize.coins; p.d.dew += DailyPuzzle.prize.dew
            }
            reward = WinReward(coins: fresh ? DailyPuzzle.prize.coins : 0, firstTime: fresh)
            Analytics.log("daily_win", ["seconds": seconds, "stars": stars])
        } else {
            LevelCache.prefetch(level + 1)
            reward = Progress.shared.finish(level: level, kind: kind, stars: stars,
                                            mistakes: state.mistakes, hints: state.hintsUsed + boostersUsed)
            RatingAsk.maybeAsk(level: level, stars: stars, mistakes: state.mistakes)
        }
        GameCenter.submit()
        Sound.play(.win)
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

    /// CI screenshots: plant a share of the solution.
    private func prefill(_ share: Double) {
        let n = Int(Double(puzzle.solution.count) * share)
        for c in puzzle.solution.prefix(n) where !state.isLocked(c) { state.toggleSprout(c) }
        state.autoMark()
        if state.solved { win() }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6) }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
