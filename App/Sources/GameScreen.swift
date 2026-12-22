import SwiftUI
import BloomCore

/// Soft garden backdrop until the zone background art arrives.
/// Garden zones in play order; each owns 40 levels, then the cycle repeats.
enum Zone: String, CaseIterable {
    case cottage, japan, desert, tropic, moon
    static func of(level: Int) -> Zone { allCases[((max(1, level) - 1) / 40) % allCases.count] }
    /// Where a level is played: in the garden being restored now, so home and puzzle are one place
    /// (round 5: level 200 was under the moon while home was the desert). Once every garden is golden
    /// the levels tour them again, 40 levels each. Screenshots keep the tour for variety unless `-zone` is given.
    static func playing(level: Int) -> Zone {
        if let z = Launch.value("-zone").flatMap({ Zone(rawValue: $0) }) { return z }
        let d = Progress.shared.d.decor
        if Launch.isScreenshot || Garden.done(all: d) { return of(level: level) }
        return Garden.current(d).zone
    }
}

/// Painted zone background, filled edge to edge (center crop) behind everything.
struct GardenBackground: View {
    var zone: Zone = .cottage
    var puzzle = true
    var body: some View {
        GeometryReader { g in
            Art.image("bg_\(zone.rawValue)_\(puzzle ? "puzzle" : "garden")")
                .resizable().scaledToFill()
                .frame(width: g.size.width, height: g.size.height).clipped()
        }
        .ignoresSafeArea()
    }
}

struct GameScreen: View {
    let level: Int
    let onExit: () -> Void
    let onNext: () -> Void
    @StateObject private var model: GameModel
    @EnvironmentObject var progress: Progress
    @State private var outOf: String? = nil
    @State private var tut: [L10n.Key] = []
    @State private var showRules = false
    @State private var newRule: (String, L10n.Key, String)? = nil
    @State private var showShop = false

    init(level: Int, puzzle: GeneratedPuzzle, onExit: @escaping () -> Void, onNext: @escaping () -> Void) {
        self.level = level; self.onExit = onExit; self.onNext = onNext
        _model = StateObject(wrappedValue: GameModel(level: level, puzzle: puzzle))
    }

    var body: some View {
        GeometryReader { geo in
            let _ = Diag.body("G")
            let w = geo.size.width, h = geo.size.height
            let frameBorder = min(w, h) * 0.045
            let boardSide = min(w - 20 - frameBorder * 2, h * 0.6)
            let tuck = boardSide / CGFloat(model.size) * 0.02   // the tray lies a hair over the board edge (no seam)
            VStack(spacing: 0) {
                topBar.padding(.horizontal, 16).padding(.top, 6)
                Spacer(minLength: 8)
                ZStack {
                    // The board's shadow comes from a still shape under it: a shadow on the live board
                    // was drawn again on every move (round 6 perf).
                    RoundedRectangle(cornerRadius: frameBorder * 1.2)
                        .fill(Color(red: 0.36, green: 0.24, blue: 0.13))
                        .frame(width: boardSide + frameBorder * 2 - 6, height: boardSide + frameBorder * 2 - 6)
                        .shadow(color: .black.opacity(0.22), radius: 10, y: 6)
                    BoardView(model: model, side: boardSide).environment(\.layoutDirection, .leftToRight)
                        .background(Color(red: 0.52, green: 0.36, blue: 0.21))
                    Art.frame(border: frameBorder + tuck)
                        .frame(width: boardSide + frameBorder * 2, height: boardSide + frameBorder * 2)
                        .allowsHitTesting(false)
                    if tut.first == .tapPlant, let c = tutorialCell {
                        let cs = boardSide / CGFloat(model.size)
                        TapHand()
                            .position(x: (CGFloat(c % model.size) + 0.5) * cs, y: (CGFloat(c / model.size) + 0.5) * cs)
                            .frame(width: boardSide, height: boardSide)
                    }
                }
                Spacer(minLength: 4).frame(maxHeight: 14)
                // When the hedgehog talks, it steps aside to the right and the bubble sits on its left,
                // so the speech never covers the speaker (round 5: only the hat showed).
                let talking = !model.showWin && (tut.first != nil || model.hintWhy != nil)
                let gh = min(h * 0.17, 150)
                let bubbleW = min(w - 32, 360) - (talking ? gh * 0.62 : 0)
                ZStack(alignment: .bottom) {
                    LiveGardener(box: model.gardener)
                        .frame(height: gh)
                        .scaleEffect(talking ? 0.7 : 1, anchor: .bottom)
                        .offset(x: talking ? min(w - 32, 360) / 2 - gh * 0.3 : 0)
                        .opacity(model.showWin ? 0 : 1)   // the win screen has its own cheering hedgehog
                    Group {
                        if let k = tut.first, !model.showWin {
                            TutorialBubble(text: L10n.t(k), width: bubbleW, showButton: k != .tapPlant) { nextTip() }
                        } else if let why = model.hintWhy, !model.showWin {
                            TutorialBubble(text: L10n.t(why), width: bubbleW, showButton: false) {}
                                .allowsHitTesting(false)
                        }
                    }
                    .offset(x: talking ? -gh * 0.31 : 0)
                    .padding(.bottom, gh * 0.12)
                }
                .frame(height: gh)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: talking)
                Spacer(minLength: 6)
                boosters.padding(.horizontal, 16).padding(.bottom, 8)
            }
            .frame(width: w, height: h)
        }
        .background(GardenBackground(zone: Zone.playing(level: level)))
        .overlay {
            if model.showWin || Launch.value("-screen") == "win" && model.state.solved {
                WinOverlay(model: model, onNext: model.isDaily ? onExit : onNext, onHome: onExit,
                           onShop: { withAnimation { showShop = true } }).transition(.opacity)
            }
        }
        .overlay { if let id = outOf { OutOfBoosterPopup(id: id, onClose: { withAnimation { outOf = nil } },
                                                          onShop: { withAnimation { outOf = nil; showShop = true } }) } }
        .overlay { if showShop { ShopScreen(onClose: { withAnimation { showShop = false } }) } }
        .overlay {
            if showRules {
                RulesPopup(two: model.puzzle.perUnit > 1, stones: !model.puzzle.stones.isEmpty, boss: model.kind == .boss,
                           onClose: { withAnimation { showRules = false } })
            }
        }
        .overlay {
            if let nr = newRule {
                NewRulePopup(key: nr.1, image: nr.2) {
                    progress.d.flags.insert(nr.0)
                    withAnimation { newRule = NewRulePopup.pending(model: model) }
                }
                .id(nr.0)   // a second card on the same board is a new popup, not the closed one again
            }
        }
        .onAppear {
            Sound.music(model.kind == .boss || model.isDaily ? "golden" : "merge")
            if !model.isDaily { tut = Tutorial.steps(level: level) }
            if tut.first == .tapPlant { model.onlyCell = tutorialCell }
            if Launch.value("-sheet") == "rules" { showRules = true }
            if Launch.value("-sheet") == "hint" { model.hint() }
            if Launch.value("-sheet") == "outof" { outOf = "hint" }
            if !Launch.isScreenshot || Launch.value("-sheet") == "newrule" { newRule = NewRulePopup.pending(model: model) }
        }
        .onDisappear { model.stopEffects() }
        .onChange(of: model.state.sprouts.count) { _ in
            // The hand step ends as soon as the first flower is planted.
            if tut.first == .tapPlant, model.state.sprouts.count > 0 { nextTip() }
        }
    }

    /// First unplanted solution cell in the middle rows: where the hand points on level 1.
    private var tutorialCell: Int? {
        model.puzzle.solution.sorted { abs($0 / model.size - model.size / 2) < abs($1 / model.size - model.size / 2) }
            .first { !model.state.isLocked($0) && !model.state.sprouts.contains($0) }
    }

    private func nextTip() {
        guard !tut.isEmpty else { return }   // a second tap on the fading last tip
        withAnimation(.easeInOut(duration: 0.25)) { tut.removeFirst() }
        model.onlyCell = tut.first == .tapPlant ? tutorialCell : nil
        if tut.isEmpty { Tutorial.finish(level: level) }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { Sound.play(.click); onExit() } label: { Art.image("btn_back").resizable().frame(width: 48, height: 48) }
                .buttonStyle(Squish()).accessibilityLabel(L10n.back)
            Button { Sound.play(.click); withAnimation { showRules = true } } label: { Art.image("ic_help").resizable().scaledToFit().frame(width: 40, height: 40) }
                .buttonStyle(Squish()).accessibilityLabel(L10n.t(.howTo))
            VStack(spacing: 0) {
                // Daily: the number is the big line and "Daily puzzle" the small one, so long names
                // ("Puzzle del giorno") never squeeze the title into "…" on an SE.
                OutlinedText(text: model.isDaily ? "#\(model.dailyNumber)" : L10n.level(level), size: 26, minScale: 0.5)
                if model.isDaily {
                    OutlinedText(text: L10n.t(.daily), size: 14, color: Color(red: 1, green: 0.88, blue: 0.5), minScale: 0.86)
                } else if model.kind != .normal {
                    OutlinedText(text: model.kind == .boss ? L10n.boss : L10n.tricky, size: 14,
                                 color: Color(red: 1, green: 0.88, blue: 0.5), minScale: 0.86)
                }
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            VStack(spacing: 2) {
                // Stars this board can still give (round 5: stars were invisible until the win screen).
                HStack(spacing: 1) {
                    ForEach(0..<3, id: \.self) { i in
                        Art.image("cur_star").resizable().scaledToFit().frame(width: 17, height: 17)
                            .saturation(i < model.stars ? 1 : 0).opacity(i < model.stars ? 1 : 0.45)
                            .scaleEffect(i < model.stars ? 1 : 0.85)
                            .animation(.spring(response: 0.3, dampingFraction: 0.5), value: model.stars)
                    }
                }
                if progress.d.streak > 0 { StreakBadge(streak: progress.d.streak).scaleEffect(0.8) }
            }
            .fixedSize()
        }
        .frame(height: 50)
    }

    private var boosters: some View {
        HStack(spacing: 0) {
            BoosterButton(image: "b_undo", label: L10n.undo, count: nil) { model.undo() }
            Spacer(minLength: 0)
            BoosterButton(image: "b_automark", label: L10n.pebbles, count: progress.boosters("automark")) { use("automark") }
            Spacer(minLength: 0)
            BoosterButton(image: "b_magic_can", label: L10n.t(.magic), count: progress.boosters("magic")) { use("magic") }
            Spacer(minLength: 0)
            // After the first tap the hedgehog has only shown where to look: the button now offers the move itself.
            BoosterButton(image: "b_hint", label: model.pendingHint != nil ? L10n.raw("hintShow") : L10n.hint,
                          count: model.pendingHint != nil ? nil : progress.boosters("hint")) { use("hint") }
                .attention(model.pendingHint != nil, hop: true, shine: false)
        }
        .padding(.horizontal, 4)
        .opacity(model.showWin || Launch.value("-screen") == "win" ? 0 : 1)
        .animation(.easeInOut(duration: 0.25), value: model.showWin)
    }

    private func use(_ id: String) {
        if !model.useBooster(id) { Sound.play(.thud); withAnimation { outOf = id } }
    }
}

struct RoundIcon: View {
    let image: String
    var size: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Art.image(image).resizable().scaledToFit().padding(size * 0.16)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.75)))
                .overlay(Circle().stroke(Color(red: 0.45, green: 0.3, blue: 0.15).opacity(0.6), lineWidth: 2))
        }
        .buttonStyle(Squish())
    }
}

struct BoosterButton: View {
    let image: String
    let label: String
    var count: Int? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Art.image(image).resizable().scaledToFit().padding(12)
                    .frame(width: 64, height: 64)
                    .background(Art.image("booster_disc").resizable().scaledToFit().frame(width: 70, height: 70)
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 3))
                    .overlay(alignment: .topTrailing) {
                        if let count {
                            ZStack {
                                Art.image("count_badge").resizable().frame(width: 28, height: 28)
                                Text(count > 0 ? "\(count)" : "+").font(.nunito(13)).foregroundColor(.white)
                            }.offset(x: 4, y: -2)
                        }
                    }
                OutlinedText(text: label, size: 13).frame(width: 80)
            }
        }
        .buttonStyle(Squish())
    }
}

struct Squish: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// The level's hedgehog: only this small view follows the mood, not the whole screen.
struct LiveGardener: View {
    @ObservedObject var box: MoodBox
    var body: some View { GardenerView(mood: box.mood) }
}

/// The hedgehog gardener: swaps mood frames, takes a slow breath and blinks now and then.
/// Breathing comes in single breaths with rests between (an endless animation kept the screen
/// redrawing 60 times a second for as long as the player was thinking).
struct GardenerView: View {
    let mood: GardenerMood
    @State private var breathe = false
    @State private var blinking = false

    var body: some View {
        let frame = (mood == .idle && blinking) ? GardenerMood.blink : mood
        ZStack {
            Art.image("gardener_\(frame.rawValue)").resizable().scaledToFit()
                .id(frame)
                .transition(.opacity)
        }
        .scaleEffect(x: 1, y: breathe ? 1.03 : 1, anchor: .bottom)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64.random(in: 2_200_000_000...3_800_000_000))
                if !Calm.on {
                    withAnimation(.easeInOut(duration: 1.0)) { breathe = true }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    withAnimation(.easeInOut(duration: 1.1)) { breathe = false }
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                }
                if Task.isCancelled { break }
                blinking = true
                try? await Task.sleep(nanoseconds: 140_000_000)
                blinking = false
            }
        }
    }
}

/// Opens a level: shows the garden with a thinking hedgehog (and a way back) while a big board grows
/// on the level queue, then fades into the game. The main thread never builds a board.
struct LevelLoader: View {
    let level: Int
    let onExit: () -> Void
    let onNext: () -> Void
    @State private var puzzle: GeneratedPuzzle? = nil

    var body: some View {
        ZStack {
            if let p = puzzle {
                GameScreen(level: level, puzzle: p, onExit: onExit, onNext: onNext).transition(.opacity)
            } else {
                GeometryReader { g in
                    ZStack {
                        VStack(spacing: 10) {
                            GardenerView(mood: .thinking).frame(height: min(g.size.height * 0.2, 170))
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                OutlinedText(text: L10n.t(.planting), size: 20)
                            }
                            .padding(.horizontal, 18).padding(.vertical, 8)
                            .background(Art.slice("reward_chip", height: 44, capFrac: 0.5))
                        }
                        .position(x: g.size.width / 2, y: g.size.height * 0.5)
                        Button { Sound.play(.click); onExit() } label: { Art.image("btn_back").resizable().frame(width: 48, height: 48) }
                            .buttonStyle(Squish()).accessibilityLabel(L10n.back)
                            .position(x: 40, y: 31)
                    }
                }
                .background(GardenBackground(zone: Zone.playing(level: level)))
                .transition(.opacity)
            }
        }
        .task {
            // Also when a level opens without the garden before it (continue after a relaunch, "Let's go").
            Art.warm(Art.levelSprites)
            let t0 = Date()
            let p = await LevelCache.load(level)
            withAnimation(.easeInOut(duration: 0.25)) { puzzle = p }
            // CI launches only: how long the board took to open (the screenshot and perf steps wait for this file).
            if Launch.value("-screen") != nil {
                let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("level_open.txt")
                try? (String(format: "%.0f", Date().timeIntervalSince(t0) * 1000) + "(" + LevelCache.lastTiming.replacingOccurrences(of: " ", with: ",") + ")").write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}
