import SwiftUI
import BloomCore

/// Which popup / sheet is open over the garden.
/// Features open as the player learns the game (not all on day one).
enum Unlocks {
    static let race = 8
    /// Tunable (Remote Config). A player who has already played a daily keeps it, whatever the value becomes.
    static var daily: Int { Progress.shared.d.dailyDone.isEmpty ? RC.int("unlock_daily", min: 3, max: 30) : 1 }
}

enum HomeSheet: Identifiable, Equatable {
    case shop, album, race, settings, seeds, daily, map, restore(String), noStars
    var id: String { "\(self)" }
}

/// Home: the cottage garden the player restores with stars, plus all entry points.
struct GardenScreen: View {
    @EnvironmentObject var progress: Progress
    let onPlay: (Int) -> Void
    @State private var sheet: HomeSheet? = nil
    @State private var dailyNudge = false
    @State private var poof: String? = nil
    /// Breeze: −1…1, moved in short gusts (not an endless loop), so the idle garden mostly rests.
    @State private var breeze: Double = 0
    @State private var justBuilt: String? = nil
    /// The garden that was just finished: stays on screen with a celebration until the player moves on.
    @State private var finished: Garden? = nil
    @State private var showDone = false
    @State private var chestPrize = false
    /// The hedgehog's one line on first entering a garden (round 5: nothing said whose garden this is or why).
    @State private var intro: Zone? = nil
    /// False once the garden screen is gone: delayed pieces (offer, intro line) check it first.
    @State private var onScreen = true

    /// Stage by stage: first every object gets stage 1, then stage 2, then the golden stage 3,
    /// so the garden fills up early and coins are only asked for in the last pass.
    var garden: Garden { finished ?? Garden.current(progress.d.decor) }
    var gardenIndex: Int { (Garden.all.firstIndex { $0.zone == garden.zone } ?? 0) + 1 }

    var nextTask: (Decor, Int)? {
        for stage in 0..<3 { for o in garden.decor where (progress.d.decor[o.id] ?? 0) == stage { return (o, stage) } }
        return nil
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                GardenBackground(zone: garden.zone, puzzle: false)
                    .id(garden.zone).transition(.opacity)
                decorLayer(w: w, h: h)
                // Hedgehog on the lawn
                GardenerView(mood: .wave).frame(height: min(h * 0.2, 170))
                    .position(x: w * 0.5, y: h * 0.62)
                    .allowsHitTesting(false)
                VStack(spacing: 0) {
                    topBar.padding(.horizontal, 12).padding(.top, 4)
                    HStack(alignment: .top) {
                        VStack(spacing: 10) {
                            IconButton(icon: "dq_trophy", size: 50, badge: progress.level >= Unlocks.race ? raceBadge : 0, label: L10n.t(.race),
                                       lockedUntil: progress.level >= Unlocks.race ? nil : Unlocks.race) { open(.race) }
                            IconButton(icon: "pack_1", size: 50, badge: progress.d.seeds, label: L10n.t(.seeds)) { open(.seeds) }
                            IconButton(icon: "card_back", size: 50, label: L10n.t(.album)) { open(.album) }
                        }
                        Spacer(minLength: 4)
                        // Which garden this is and how far the journey has come.
                        VStack(spacing: 0) {
                            OutlinedText(text: L10n.zoneName(garden.zone), size: 19, minScale: 0.7)
                            OutlinedText(text: String(format: L10n.t(.gardenNum), gardenIndex, Garden.all.count), size: 13, minScale: 0.95)
                        }
                        .padding(.top, 2)
                        Spacer(minLength: 4)
                        VStack(spacing: 10) {
                            IconButton(icon: "ic_shop", size: 50, label: L10n.t(.shop)) { open(.shop) }
                            IconButton(icon: "ic_daily", size: 50, badge: DailyPuzzle.doneToday || progress.level < Unlocks.daily ? 0 : 1, label: L10n.t(.daily),
                                       lockedUntil: progress.level >= Unlocks.daily ? nil : Unlocks.daily,
                                       tag: DailyPuzzle.holiday && !DailyPuzzle.doneToday ? "×\(RC.int("event_mult", min: 1, max: 5))" : nil) { open(.daily) }
                                .scaleEffect(dailyNudge ? 1.3 : 1)
                            IconButton(icon: "ic_settings", size: 46, label: nil) { open(.settings) }
                        }
                    }
                    .padding(.horizontal, 10).padding(.top, 8)
                    Spacer()
                    taskBubble.padding(.bottom, 10)
                    HStack(spacing: 10) {
                        IconButton(icon: "node_current", size: 54, label: L10n.t(.map)) { open(.map) }
                        PillButton(bg: "btn_green", text: "\(L10n.play) · \(L10n.level(progress.level))", height: 66, size: 24) {
                            onPlay(progress.level)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 12)
                }
                if let poof { PoofView().frame(width: 180, height: 180).position(position(of: poof, w: w, h: h)).id(poof) }
                sheetLayer
                if showDone { gardenDonePopup }
                if chestPrize { chestPrizePopup }
                if let z = intro {
                    // A story moment: the garden dims, the hedgehog speaks.
                    Color.black.opacity(0.35).ignoresSafeArea().transition(.opacity)
                    let gh = min(h * 0.2, 170)
                    GardenerView(mood: .wave).frame(height: gh)
                        .position(x: w * 0.5, y: h * 0.62)
                        .allowsHitTesting(false)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        TutorialBubble(text: L10n.raw("intro_\(z.rawValue)"), width: min(w - 32, 360), button: .letsGo) {
                            progress.d.flags.insert("intro_\(z.rawValue)")
                            withAnimation(.easeOut(duration: 0.25)) { intro = nil }
                            // The very first "Let's go!" goes straight into the first puzzle: the garden with
                            // its buttons used to be one more screen between a new player and the game.
                            if z == .cottage, progress.level == 1, progress.d.maxWon == 0 {
                                Analytics.log("intro_play")
                                onPlay(1)
                            }
                        }
                    }
                    .frame(width: w, height: max(0, h * 0.62 - gh * 0.5 + 12), alignment: .bottom)
                    .position(x: w * 0.5, y: max(0, h * 0.62 - gh * 0.5 + 12) / 2)
                }
            }
            .frame(width: w, height: h)
        }
        .task {
            // A gust: a few soft swings, then stillness. Paused under any popup and in calm mode.
            while !Task.isCancelled {
                let quiet = sheet != nil || showDone || chestPrize || intro != nil || Calm.on || Launch.isScreenshot && !PerfProbe.enabled
                if !quiet {
                    for k in [1.0, -1.0, 0.8, -0.6, 0] {
                        withAnimation(.easeInOut(duration: 1.3)) { breeze = k }
                        try? await Task.sleep(nanoseconds: 1_300_000_000)
                        if Task.isCancelled { return }
                    }
                }
                try? await Task.sleep(nanoseconds: 4_500_000_000)
            }
        }
        .onDisappear { onScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: DeepLink.arrived)) { _ in if onScreen { openLink() } }
        .onAppear {
            Sound.music("main")
            progress.d.race?.tick()
            onScreen = true
            LevelCache.prefetch(progress.level)
            Art.warm(Art.levelSprites + ["bg_\(Zone.playing(level: progress.level).rawValue)_puzzle"])
            if progress.level >= Unlocks.daily && !DailyPuzzle.doneToday { LevelCache.prefetch(DailyPuzzle.levelCode) }
            openLink()
            if let s = Launch.value("-sheet") {
                sheet = Self.sheet(named: s)
                if s == "intro" { intro = garden.zone }
                if s == "restore", let t = nextTask { sheet = .restore(t.0.id) }
            }
            // One gentle starter-pack offer after the player has a feel for the game (level 7+), once.
            else if !Launch.isScreenshot, progress.level >= RC.int("offer_level", min: 3, max: 500), !progress.d.starterBought,
                    !progress.d.flags.contains("starter_offer_shown") {
                // Shown only if the player is still on a quiet garden screen; otherwise it waits for the next visit.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    guard onScreen, sheet == nil, intro == nil, !showDone else { return }
                    progress.d.flags.insert("starter_offer_shown")
                    withAnimation { sheet = .shop }
                    Analytics.log("offer_show", ["id": "starter", "place": "level"])
                }
            }
            else { maybeIntro() }
        }
    }

    /// A link from the App Store event (bloomplot://daily). Only a window the player has already unlocked opens.
    private func openLink() {
        guard let s = DeepLink.pending else { return }
        DeepLink.pending = nil
        Analytics.log("link_open", ["host": s, "locked": progress.level < Unlocks.daily ? 1 : 0])
        guard s == "daily", sheet == nil, intro == nil else { return }
        if progress.level < Unlocks.daily {
            // Not open yet: the Daily button (it shows the level that opens it) hops twice, so the link answers.
            Task { @MainActor in
                for _ in 0..<2 {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { dailyNudge = true }
                    try? await Task.sleep(nanoseconds: 320_000_000)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { dailyNudge = false }
                    try? await Task.sleep(nanoseconds: 380_000_000)
                }
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) { sheet = .daily }
    }

    static func sheet(named s: String) -> HomeSheet? {
        switch s { case "shop": .shop; case "album": .album; case "race": .race; case "settings": .settings; case "seeds": .seeds; case "daily": .daily; case "map": .map; default: nil }
    }

    /// New race to start, or a prize waiting: finished at the top, or time ran out and it isn't claimed yet.
    private var raceBadge: Int {
        guard let r = progress.d.race else { return 1 }
        let over = r.place != nil || Date().timeIntervalSince1970 >= r.endsAt
        return over && !r.claimed ? 1 : 0
    }

    private func open(_ s: HomeSheet) {
        let name: String = { if case .restore = s { return "restore" }; return String(describing: s) }()
        Analytics.log("open_\(name)")
        withAnimation(.easeInOut(duration: 0.2)) { sheet = s }
    }

    // MARK: garden objects
    /// Degrees of breeze sway; 0 for things that should stand still (buildings, water, paths).
    static func sway(_ id: String) -> Double {
        switch id {
        case "tree", "desert_palm", "japan_bamboo", "tropic_bananas": return 1.2
        case "swing", "moon_swing", "lanterns", "japan_lantern", "birdhouse", "tropic_parrot", "moon_owlpost": return -1.0
        case "japan_bonsai", "moon_glowshrooms": return 0.6
        default: return 0
        }
    }

    private func position(of id: String, w: CGFloat, h: CGFloat) -> CGPoint {
        guard let o = Decor.byId(id) else { return .zero }
        return CGPoint(x: o.x * w, y: o.y * h)
    }

    @ViewBuilder private func decorLayer(w: CGFloat, h: CGFloat) -> some View {
        ForEach(garden.decor.sorted { $0.z < $1.z }) { o in
            let stage = progress.d.decor[o.id] ?? 0
            let isNext = nextTask?.0.id == o.id
            if stage > 0 || isNext {
                Art.image("decor_\(o.id)_\(max(1, stage))").resizable().scaledToFit()
                    .frame(width: o.w * w)
                    .modifier(DecorLook(ghost: stage == 0, moon: garden.zone == .moon))
                    .scaleEffect(justBuilt == o.id ? 1.08 : 1)
                    // Living things sway a little in the breeze (built objects only, one shared clock).
                    .rotationEffect(.degrees(stage > 0 ? Self.sway(o.id) * breeze : 0), anchor: .bottom)
                    .id("\(o.id)_\(stage)")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .position(x: o.x * w, y: o.y * h)
                    .onTapGesture { if stage < 3 { open(.restore(o.id)) } }
            }
        }
    }

    // MARK: next task
    @ViewBuilder private var taskBubble: some View {
        if let (o, stage) = nextTask {
            let cost = o.costs[stage]
            let coins = Decor.coinCost(stars: cost, stage: stage, garden: Decor.gardenIndex(of: o.id))
            let can = progress.d.gardenStars >= cost && progress.d.coins >= coins
            Button { Sound.play(.click); open(.restore(o.id)) } label: {
                HStack(spacing: 10) {
                    Art.image("decor_\(o.id)_\(stage + 1)").resizable().scaledToFit().frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 0) {
                        InkText(text: L10n.decorName(o.id), size: 17)
                        InkText(text: L10n.t(stage == 0 ? .restore : .upgrade), size: 13).lineLimit(1)
                    }
                    .frame(width: 150, alignment: .leading)
                    HStack(spacing: 2) {
                        Art.image("cur_star").resizable().scaledToFit().frame(width: 26)
                        OutlinedText(text: "\(cost)", size: 18)
                    }
                    .padding(.horizontal, 10).frame(height: 40)
                    .background(Art.chip(can ? "btn_gold" : "btn_grey", height: 40))
                    .attention(can, hop: false, shine: true)
                    .overlay(alignment: .bottom) {
                        if coins > 0 {
                            HStack(spacing: 2) {
                                Art.image("cur_coin").resizable().scaledToFit().frame(width: 16)
                                OutlinedText(text: Format.short(coins), size: 13, minScale: 0.95)
                            }
                            .offset(y: 14)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                // the strip art has ~10 pt of transparent margin top and bottom: pull it out so text sits on the painted band
                .background(Art.image("panel_strip").resizable(capInsets: EdgeInsets(top: 16, leading: 30, bottom: 16, trailing: 30)).padding(.vertical, -5))
            }
            .buttonStyle(Squish())
            .offset(y: breeze > 0.5 && can ? -3 : 0)
        } else {
            // Garden finished: extra stars keep paying out (seed + coins per 25) until the next garden opens.
            let ready = progress.d.gardenStars >= Economy.starChestStars
            Button {
                guard ready else { return }
                progress.d.gardenStars -= Economy.starChestStars; progress.d.seeds += 1; progress.d.coins += Economy.starChestCoins
                Sound.play(.reveal); Haptics.success()
                withAnimation(.easeInOut(duration: 0.25)) { chestPrize = true }
                Analytics.log("star_chest")
            } label: {
                HStack(spacing: 10) {
                    Art.image("star_chest").resizable().scaledToFit().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 0) {
                        InkText(text: L10n.t(.starChest), size: 17)
                        InkText(text: L10n.t(.starChestText), size: 12).multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 160, alignment: .leading)
                    HStack(spacing: 2) {
                        Art.image("cur_star").resizable().scaledToFit().frame(width: 26)
                        OutlinedText(text: "\(min(progress.d.gardenStars, Economy.starChestStars))/\(Economy.starChestStars)", size: 16)
                    }
                    .padding(.horizontal, 8).frame(height: 40)
                    .background(Art.chip(ready ? "btn_gold" : "btn_grey", height: 40))
                    .attention(ready, hop: false, shine: true)
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                // the strip art has ~10 pt of transparent margin top and bottom: pull it out so text sits on the painted band
                .background(Art.image("panel_strip").resizable(capInsets: EdgeInsets(top: 16, leading: 30, bottom: 16, trailing: 30)).padding(.vertical, -5))
            }
            .buttonStyle(Squish())
            .offset(y: breeze > 0.5 && ready ? -3 : 0)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            CurrencyPill(icon: "cur_star", value: progress.d.gardenStars, width: 96)
            Spacer(minLength: 0)
            CurrencyPill(icon: "cur_coin", value: progress.d.coins, width: 112) { open(.shop) }
            CurrencyPill(icon: "cur_dew", value: progress.d.dew, width: 96) { open(.shop) }
        }
    }

    // MARK: popups
    @ViewBuilder private var sheetLayer: some View {
        switch sheet {
        case .none: EmptyView()
        case .restore(let id): RestorePopup(id: id, onClose: close, onBuilt: built, onPlay: { close(); onPlay(progress.level) },
                                                  onShop: { withAnimation(.easeInOut(duration: 0.2)) { sheet = .shop } })
        case .shop: ShopScreen(onClose: close).transition(.opacity)
        case .album: AlbumScreen(onClose: close).transition(.opacity)
        case .race: RacePopup(onClose: close, onPlay: { close(); onPlay(progress.level) })
        case .settings: SettingsPopup(onClose: close)
        case .seeds: SeedOpenPopup(onClose: close)
        case .daily: DailyPopup(onClose: close, onPlay: { close(); onPlay(DailyPuzzle.levelCode) })
        case .map: MapScreen(onClose: close, onPlay: { lv in close(); onPlay(lv) }).transition(.opacity)
        case .noStars: EmptyView()
        }
    }

    private func close() { withAnimation(.easeInOut(duration: 0.2)) { sheet = nil } }

    private func built(_ id: String) {
        // Finishing a garden: keep it on screen (same transaction, so the next garden never flashes in),
        // let the puff play, then celebrate before fading to the next one.
        if finished == nil, let g = Garden.all.first(where: { $0.decor.contains { $0.id == id } }), g.done(progress.d.decor) {
            finished = g
            Analytics.log("garden_done", ["zone": g.zone.rawValue])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                Sound.play(.win); Haptics.success()
                withAnimation(.easeInOut(duration: 0.3)) { showDone = true }
            }
        }
        close()
        Sound.play(.reveal)
        Haptics.success()
        poof = id
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { justBuilt = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { withAnimation(.spring()) { justBuilt = nil } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { poof = nil }
    }
}

extension GardenScreen {
    /// "Garden complete!" card over the golden garden, then a slow fade into the next garden.
    @ViewBuilder var gardenDonePopup: some View {
        let next = Garden.current(progress.d.decor)
        let last = Garden.done(all: progress.d.decor)
        ZStack {
            PetalRain(count: 22)
            Popup(title: L10n.t(.gardenDone), onClose: moveOn) {
                InkText(text: String(format: L10n.t(.gardenNum), gardenIndex, Garden.all.count), size: 17)
                if last {
                    Art.image("star_chest").resizable().scaledToFit().frame(width: 96, height: 96)
                    InkText(text: L10n.t(.allGardens), size: 16)
                } else {
                    InkText(text: L10n.t(.gardenNext), size: 16)
                    OutlinedText(text: L10n.zoneName(next.zone), size: 22, color: Color(red: 1, green: 0.92, blue: 0.55))
                    if let first = next.decor.first {
                        Art.image("decor_\(first.id)_3").resizable().scaledToFit().frame(height: 96)
                    }
                }
                PillButton(bg: "btn_green", text: L10n.t(.letsGo), height: 60, width: 230, action: moveOn)
            }
        }
        .transition(.opacity)
    }

    func moveOn() {
        Sound.play(.click)
        withAnimation(.easeInOut(duration: 0.25)) { showDone = false }
        withAnimation(.easeInOut(duration: 1.2).delay(0.2)) { finished = nil }
        // The new garden has faded in: the hedgehog says where we are.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if onScreen { maybeIntro() } }
    }

    /// Shows the garden's opening line once. Players who are already at work in a garden (updated
    /// from an older version) are not told a story they have lived through.
    func maybeIntro() {
        guard !Launch.isScreenshot, sheet == nil, !showDone, finished == nil, intro == nil else { return }
        let g = Garden.current(progress.d.decor)
        let flag = "intro_\(g.zone.rawValue)"
        guard !progress.d.flags.contains(flag), !Garden.done(all: progress.d.decor) else { return }
        if g.decor.contains(where: { (progress.d.decor[$0.id] ?? 0) > 0 }) { progress.d.flags.insert(flag); return }
        withAnimation(.easeOut(duration: 0.3)) { intro = g.zone }
        Analytics.log("garden_intro", ["zone": g.zone.rawValue])
    }

    /// The star chest pays out with a card, not silently.
    @ViewBuilder var chestPrizePopup: some View {
        Popup(title: L10n.t(.starChest), onClose: { withAnimation(.easeInOut(duration: 0.2)) { chestPrize = false } }) {
            Art.image("star_chest").resizable().scaledToFit().frame(width: 110, height: 110)
            HStack(spacing: 18) {
                HStack(spacing: 4) { Art.image("mystery_seed_closed").resizable().scaledToFit().frame(width: 40, height: 40); OutlinedText(text: "+1", size: 20) }
                HStack(spacing: 4) { Art.image("cur_coin").resizable().scaledToFit().frame(width: 34, height: 34); OutlinedText(text: "+\(Economy.starChestCoins)", size: 20) }
            }
            PillButton(bg: "btn_green", text: L10n.t(.claim), height: 58, width: 220) { withAnimation(.easeInOut(duration: 0.2)) { chestPrize = false } }
        }
        .transition(.opacity)
    }
}

/// The painted dust puff (6 frames) played once when something is built.
struct PoofView: View {
    @State private var frame = 1
    var body: some View {
        Art.image("poof_\(frame)").resizable().scaledToFit()
            .task {
                for f in 1...6 { frame = f; try? await Task.sleep(nanoseconds: 90_000_000) }
            }
            .allowsHitTesting(false)
    }
}

struct RestorePopup: View {
    @EnvironmentObject var progress: Progress
    let id: String
    let onClose: () -> Void
    let onBuilt: (String) -> Void
    let onPlay: () -> Void
    var onShop: (() -> Void)? = nil
    var body: some View {
        let o = Decor.byId(id) ?? Decor.all[0]   // an id this version does not know never crashes the popup
        let stage = progress.d.decor[id] ?? 0
        let cost = o.costs[min(2, stage)]
        // The golden stage 3 also takes coins: the main coin sink besides boosters.
        let coins = Decor.coinCost(stars: cost, stage: stage, garden: Decor.gardenIndex(of: o.id))
        let can = progress.d.gardenStars >= cost && progress.d.coins >= coins
        Popup(title: L10n.decorName(id), onClose: onClose) {
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { s in
                    Art.image("decor_\(id)_\(s)").resizable().scaledToFit().frame(width: 88, height: 88)
                        .saturation(s <= stage ? 1 : s == stage + 1 ? 1 : 0).opacity(s <= stage + 1 ? 1 : 0.45)
                        .overlay(alignment: .bottomTrailing) {
                            if s <= stage { Art.image("ui_check").resizable().frame(width: 26, height: 26) }
                        }
                }
            }
            InkText(text: L10n.t(stage == 0 ? .restoreHint : .upgradeHint), size: 15)
            if can {
                if coins > 0 { costRow(cost, coins) }
                PillButton(bg: "btn_gold", text: coins > 0 ? L10n.t(.upgrade) : "\(L10n.t(stage == 0 ? .restore : .upgrade))  \(cost)",
                           icon: coins > 0 ? nil : "cur_star", height: 58, width: 250) {
                    // An iCloud merge may have finished this object while the popup was open: never pay for a 4th stage.
                    guard (progress.d.decor[id] ?? 0) == stage, stage < 3 else { onClose(); return }
                    progress.d.gardenStars -= cost; progress.d.coins -= coins
                    progress.d.decor[id] = stage + 1
                    Analytics.log("decor_build", ["id": id, "stage": stage + 1, "coins": coins])
                    onBuilt(id)
                }
            } else {
                if coins > 0 { costRow(cost, coins) }
                if progress.d.gardenStars < cost { InkText(text: L10n.need(cost - progress.d.gardenStars), size: 15) }
                if progress.d.gardenStars >= cost, progress.d.coins < coins, let onShop {
                    // Stars are there, only coins are short: say how many and offer the shop.
                    HStack(spacing: 4) {
                        InkText(text: L10n.t(.notEnough), size: 15)
                        Art.image("cur_coin").resizable().scaledToFit().frame(width: 22, height: 22)
                        InkText(text: Format.short(coins - progress.d.coins), size: 15)
                    }
                    .onAppear { Analytics.log("coin_short", ["id": id, "short": coins - progress.d.coins, "price": coins]) }
                    PillButton(bg: "btn_gold", text: L10n.t(.getCoins), icon: "cur_coin", height: 54, width: 230, size: 19, action: onShop)
                    if !progress.d.starterBought { StarterOfferRow(place: "golden_stage") }
                }
                PillButton(bg: "btn_green", text: L10n.play, height: 58, width: 220, action: onPlay)
            }
        }
    }
    private func costRow(_ stars: Int, _ coins: Int) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) { Art.image("cur_star").resizable().scaledToFit().frame(width: 26, height: 26)
                InkText(text: "\(progress.d.gardenStars)/\(stars)", size: 17) }
                .opacity(progress.d.gardenStars >= stars ? 1 : 0.6)
            HStack(spacing: 4) { Art.image("cur_coin").resizable().scaledToFit().frame(width: 26, height: 26)
                InkText(text: Format.short(coins), size: 17) }
                .opacity(progress.d.coins >= coins ? 1 : 0.6)
        }
    }
}

/// Colour filters only where they change something: a built object in a daylight garden gets none, so a
/// gust of wind does not push every swaying sprite through two filters on every frame.
private struct DecorLook: ViewModifier {
    let ghost: Bool   // not built yet: a faded grey silhouette shows where it will stand
    let moon: Bool    // moonlit garden: objects take the cool night light of the backdrop
    func body(content: Content) -> some View {
        let night = Color(red: 0.80, green: 0.86, blue: 1.0)
        if ghost && moon { content.saturation(0).colorMultiply(night).opacity(0.55) }
        else if ghost { content.saturation(0).opacity(0.55) }
        else if moon { content.colorMultiply(night) }
        else { content }
    }
}

/// The last link the system opened the game with; the garden reads it when it is on screen.
enum DeepLink {
    static var pending: String?
    static let arrived = Notification.Name("bloomplot.link")
    static func take(_ url: URL) {
        guard url.scheme == "bloomplot", let host = url.host, host == "daily" else { return }
        pending = host
        NotificationCenter.default.post(name: arrived, object: nil)
    }
}
