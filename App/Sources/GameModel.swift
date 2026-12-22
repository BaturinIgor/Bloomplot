import SwiftUI
import Combine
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
    /// The hedgehog's mood lives in its own object: three mood changes per move used to re-evaluate
    /// the whole level screen each time (round 6 perf).
    let gardener = MoodBox()
    var mood: GardenerMood { get { gardener.mood } set { gardener.mood = newValue } }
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
    /// A flower was just planted in this cell (soil puff). A subject, not state: nothing else redraws.
    let planted = PassthroughSubject<Int, Never>()
    @Published var shakeCell: Int? = nil
    private var chain = 0                           // finished beds/lines in a row, for the rising chime
    /// Cells of rows/cols/beds that are correctly finished (green flash). In its own object: the flash is
    /// set and cleared 0.7 s later, and as `@Published` here each of the two redrew the whole level screen
    /// (top bar, boosters, hedgehog) on every correct flower.
    let flash = FlashBox()
    var completedUnits: Set<Int> { get { flash.cells } set { flash.cells = newValue } }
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
    private var flashTask: Task<Void, Never>?

    /// Called when the level screen closes: nothing keeps popping or buzzing on the next screen.
    func stopEffects() {
        saveUnfinished()
        waveTask?.cancel(); hintTask?.cancel(); shakeTask?.cancel(); moodTask?.cancel(); flashTask?.cancel()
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
        slot = level == DailyPuzzle.levelCode ? "d" : (level < Progress.shared.level ? "r" : "l")
        state = PlayState(g.puzzle)
        if let f = Launch.double("-fill") { prefill(f) }
        restoreUnfinished()
        conflicts = state.conflicts
        Haptics.warmUp()
        // The next board grows quietly while this one is played (it used to start on the win frame,
        // fighting the bloom wave for the cores).
        if level != DailyPuzzle.levelCode, level >= Progress.shared.level, !Launch.isScreenshot || PerfProbe.enabled { LevelCache.prefetch(level + 1) }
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

    private struct Saved: Codable { var key: String; var state: PlayState; var boosters: Int; var seconds: Double; var hintPaid: Bool }
    /// Three slots (round 6): a daily or a replay opened in the middle of a level no longer wipes that level.
    private let slot: String
    private var savedKey: String { "bloom_unfinished_" + slot }
    private var saveKey: String { isDaily ? "d" + dailyKey : "l\(level)" }
    /// Play time from an earlier sitting of this same board.
    private var priorSeconds: Double = 0
    private var saveTask: Task<Void, Never>?

    private func restoreUnfinished() {
        guard !Launch.isScreenshot else { return }
        let ud = UserDefaults.standard
        ud.removeObject(forKey: "bloom_unfinished")   // the single slot of the first 1.0.2 test builds
        guard let data = ud.data(forKey: savedKey), let s = try? JSONDecoder().decode(Saved.self, from: data),
              s.key == saveKey, s.state.puzzle == puzzle, !s.state.solved else { return }
        state = s.state          // marks, mistakes, hints and the undo history
        boostersUsed = s.boosters
        priorSeconds = s.seconds
        // A hint that was paid for but not played yet is offered again.
        if s.hintPaid {
            let h = HintEngine.hint(for: state)
            if h != .none { pendingHint = h; show(h, played: false) }
        }
    }

    /// Saved a moment after a move (not on the tap's own frame) and at once when the screen or app goes away.
    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.saveUnfinished()
        }
    }

    func saveUnfinished() {
        // The perf run saves like a real session (restore stays off there, so runs do not leak into each other).
        guard !Launch.isScreenshot || PerfProbe.enabled else { return }
        saveTask?.cancel()
        let ud = UserDefaults.standard
        if state.solved { ud.removeObject(forKey: savedKey); return }
        let touched = state.marks.indices.contains { !state.isLocked($0) && state.marks[$0] != .empty }
        // An emptied board with clean counters is a fresh board; a hint or a mistake is kept even on an empty one.
        guard touched || state.mistakes > 0 || state.hintsUsed > 0 || boostersUsed > 0 else {
            if let data = ud.data(forKey: savedKey), let s = try? JSONDecoder().decode(Saved.self, from: data), s.key == saveKey {
                ud.removeObject(forKey: savedKey)
            }
            return
        }
        let s = Saved(key: saveKey, state: state, boosters: boostersUsed, seconds: playedSeconds, hintPaid: pendingHint != nil)
        if let d = try? JSONEncoder().encode(s) { ud.set(d, forKey: savedKey) }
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
        Diag.mark("tap0")
        clearWhy()
        let before = state.mistakes
        let m = state.tap(c)
        Diag.mark("tap1")
        if PerfProbe.enabled { PerfProbe.shared.event(m == .sprout ? "plant" : m == .pebble ? "pebble" : "clear") }
        if !state.solved { Haptics.tap() }   // the winning tap gets one buzz (success), not two in one frame
        if m == .sprout {
            planted.send(c)
            if state.mistakes > before { mistake(c) } else { if Juice.on { Sound.play(.pop, volume: 0.55) }; checkLines(around: c) }
        } else if m == .pebble {
            if Juice.on { Sound.play(.tick, volume: 0.35) }
        }
        Diag.mark("tap2")
        afterMove()
        Diag.mark("tap3")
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
        saveSoon()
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
        saveSoon()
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
        planted.send(c)
        hintCells = [c]; hintUnits = []
        if hintWhy != nil { hintWhy = nil }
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
        saveSoon()
    }

    /// Step two (a second tap on Hint): the hedgehog makes the move.
    func playHint() {
        guard pendingHint != nil, !state.solved else { pendingHint = nil; return }
        pendingHint = nil
        // Worked out again: Pebbles or the watering can may have changed the board since step one.
        let h = HintEngine.hint(for: state)
        guard h != .none else { return }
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
        // Only the bed lights up. With one flower per line, every flower "fills" its row and column, so a cross
        // of light and a success buzz praised any flower at all, a wrong guess included (round 6).
        if let ui = geometry.unitsOfCell[c].last {
            let u = geometry.units[ui]
            let s = u.filter { sprouts.contains($0) }
            // One flower per bed (295 levels of 300): any lawful flower would "finish" its bed, a wrong guess
            // too, so the praise is kept for a bed the player has closed: every other cell is a pebble or a stone.
            let closed = puzzle.perUnit > 1 || !u.contains { state.marks[$0] == .empty }
            if s.count == puzzle.perUnit && closed && !s.contains(where: { bad.contains($0) }) { done.formUnion(u) }
        }
        if done.isEmpty { setMood(.happy, for: 0.7); return }
        // Each bed or line finished in a row rings a little higher (reset by a mistake).
        chain += 1
        if Juice.on, !state.solved { Sound.note(.sparkle, chain - 1, volume: 0.7) }
        withAnimation(.easeOut(duration: 0.2)) { completedUnits = done }
        setMood(.happy, for: 1.0)
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.5)) { self?.completedUnits = [] }
        }
    }

    private func afterMove() {
        if state.solved { win(); saveUnfinished() } else { saveSoon() }
    }

    var shareText: String { DailyShare.text(number: dailyNumber, seconds: seconds, stars: stars, hints: state.hintsUsed, mistakes: state.mistakes) }
    /// The daily is pinned to the day it was opened, so a solve after midnight still counts for that day.
    let dailyKey = DailyPuzzle.key
    let dailyNumber = DailyPuzzle.number

    private func win() {
        Diag.mark("win0")
        seconds = Launch.isScreenshot ? 134 : max(1, Int(playedSeconds))
        setMood(.cheer, for: 100)
        Haptics.success()
        Diag.mark("win1")
        // Bloom wave: row by row, bud first, then open.
        let cells = puzzle.solution.sorted()
        waveTask = Task { [weak self] in
            for (i, c) in cells.enumerated() {
                try? await Task.sleep(nanoseconds: i == 0 ? 250_000_000 : 110_000_000)
                if Task.isCancelled { return }
                Diag.mark("wave\(i)")
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { _ = self?.budded.insert(c) }
                if PerfProbe.enabled { PerfProbe.shared.event("bloom") }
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
            Diag.mark("jingle")
            Sound.duckMusic(for: 2.5)
            // The fanfare is for the big moments (a boss garden, a new streak step); every other win gets the jingle.
            let big = self?.kind == .boss || [3, 6, 10].contains(self?.reward.streak ?? 0) && (self?.reward.firstTime ?? false)
            Sound.play(big ? .fanfare : .win)
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { return }
            Diag.mark("card")
            withAnimation(.easeInOut(duration: 0.35)) { self?.showWin = true }
        }
        // Safety net: whatever happens to the bloom wave, a solved board always gets its win screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Double(cells.count) * 0.11 + 3.0) { [weak self] in
            guard let self, !self.showWin else { return }
            withAnimation(.easeInOut(duration: 0.35)) { self.showWin = true }
        }
        Diag.mark("win2")
        if isDaily {
            let p = Progress.shared
            let isNew = !p.d.dailyDone.contains(dailyKey)
            let fresh = isNew && !DailyPuzzle.clockMovedBack
            var week = false
            // A day reached by moving the clock back is marked solved without a prize, so it does not
            // stay "open" with a silent +0 on every win.
            if isNew && !fresh { p.d.dailyDone = Array((p.d.dailyDone + [dailyKey]).suffix(60)) }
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
            reward = Progress.shared.finish(level: level, kind: kind, stars: stars,
                                            mistakes: state.mistakes, hints: state.hintsUsed)
            Diag.mark("win3")
            let asked = RatingAsk.maybeAsk(level: level, stars: stars, mistakes: state.mistakes)
            // One system prompt per win: when the rating sheet shows, the reminders question waits for the next win.
            if reward.firstTime, level >= 10, level <= 20, !asked { Notify.askOnce() }
        }
        Diag.mark("win4")
        GameCenter.submit()
        Diag.mark("win5")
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
        // -idle: the level is left alone, to see what an untouched board costs (heat is mostly idle time).
        if Launch.value("-idle") != nil { PerfProbe.shared.note = "idle"; return }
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
        // `-clean 1` (store frame 1): flowers only, no pebble on every ruled-out cell.
        if Launch.value("-clean") == nil { state.autoMark() }
        if state.solved { win() }
    }
}

@MainActor
final class MoodBox: ObservableObject { @Published var mood: GardenerMood = .idle }

@MainActor
final class FlashBox: ObservableObject { @Published var cells: Set<Int> = [] }

/// One prepared generator per kind (a new one per tap was late and cost the Taptic Engine a warm-up each time).
@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let softGen = UIImpactFeedbackGenerator(style: .soft)
    private static let note = UINotificationFeedbackGenerator()
    /// CI perf variant -nohaptics: the simulator has no Taptic Engine, so its calls may be what stalls there.
    nonisolated static let muted = Launch.value("-nohaptics") != nil
    /// Settings switch "Vibration", kept per device (a phone and an iPad may want different things).
    static var userOff = UserDefaults.standard.bool(forKey: "haptics_off") {
        didSet { UserDefaults.standard.set(userOff, forKey: "haptics_off") }
    }
    static var off: Bool { muted || userOff }
    /// Wakes the Taptic Engine before the first tap of a level (the first buzz used to cost a long frame).
    static func warmUp() { guard !off else { return }; light.prepare(); softGen.prepare(); note.prepare() }
    static func tap() { guard !off else { return }; light.impactOccurred(); light.prepare() }
    static func soft() { guard !off else { return }; softGen.impactOccurred(intensity: 0.6); softGen.prepare() }
    static func success() { guard !off else { return }; note.notificationOccurred(.success); note.prepare() }
    static func error() { guard !off else { return }; note.notificationOccurred(.error); note.prepare() }
}
