import SwiftUI
import UIKit
import BloomCore

// MARK: Daily puzzle

enum DailyPuzzle {
    /// GameScreen level code for "today's daily".
    static let levelCode = 0
    static var today: (y: Int, m: Int, d: Int) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return (c.year!, c.month!, c.day!)
    }
    static var key: String { let t = today; return "\(t.y)-\(t.m)-\(t.d)" }
    static var doneToday: Bool { Progress.shared.d.dailyDone.contains(key) }
    static var number: Int { let t = today; return max(1, Daily.number(year: t.y, month: t.m, day: t.d)) }
    static func puzzle() -> GeneratedPuzzle { let t = today; return Daily.puzzle(year: t.y, month: t.m, day: t.d) }
    /// Holiday weeks (Dec 20 – Jan 10, local date) pay double: the season's new players see it on day one.
    static var holiday: Bool { RC.eventOn && RC.int("event_mult", min: 1, max: 5) > 1 }
    static var prize: (coins: Int, dew: Int) {
        let m = holiday ? RC.int("event_mult", min: 1, max: 5) : 1
        return (RC.int("daily_coins", max: 5000) * m, RC.int("daily_dew", max: 100) * m)
    }

    /// Days in a row with the daily solved, counting back from today (or yesterday if today is still open).
    static var streak: Int {
        let done = Set(Progress.shared.d.dailyDone)
        let cal = Calendar(identifier: .gregorian)
        var day = Date()
        if !done.contains(dayKey(day)) { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var n = 0
        while done.contains(dayKey(day)) { n += 1; day = cal.date(byAdding: .day, value: -1, to: day)! }
        return n
    }
    /// Place in the week of days in a row: 1…7 (0 = no run). The seventh day pays a seed and dew on top.
    /// Before today's puzzle is solved a finished week shows as a new, empty one (it used to show 7 of 7
    /// and then drop to 1 after the solve).
    static var weekDay: Int {
        let s = streak
        if s == 0 { return 0 }
        return doneToday ? (s - 1) % 7 + 1 : s % 7
    }
    static let weekPrize = (seeds: 1, dew: 10)
    /// The device clock was moved back past a day already played: no prize for "old" days (round 5).
    static var clockMovedBack: Bool {
        let ud = UserDefaults.standard
        let t = Self.today
        let today = t.y * 372 + t.m * 31 + t.d   // grows with the local date in any time zone
        let seen = ud.integer(forKey: "daily_last_day")
        if today >= seen { ud.set(today, forKey: "daily_last_day"); return false }
        return true
    }
    static func dayKey(_ d: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }
    static var nextMidnight: Date {
        let cal = Calendar(identifier: .gregorian), start = cal.startOfDay(for: Date())
        // By the calendar: on a daylight-saving day the next midnight is 23 or 25 hours away.
        return cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 3600)
    }
}

struct DailyPopup: View {
    @EnvironmentObject var progress: Progress
    let onClose: () -> Void
    let onPlay: () -> Void
    var body: some View {
        Popup(title: L10n.t(.daily), onClose: onClose) {
            Art.image("dq_calendar").resizable().scaledToFit().frame(height: 92)
            InkText(text: "#\(DailyPuzzle.number)", size: 20)
            InkText(text: L10n.t(.dailyText), size: 15)
            HStack(spacing: 14) {
                HStack(spacing: 4) { Art.image("cur_coin").resizable().frame(width: 28, height: 28); InkText(text: "\(DailyPuzzle.prize.coins)", size: 18) }
                HStack(spacing: 4) { Art.image("cur_dew").resizable().scaledToFit().frame(width: 24, height: 28); InkText(text: "\(DailyPuzzle.prize.dew)", size: 18) }
                if DailyPuzzle.holiday {
                    OutlinedText(text: "×\(RC.int("event_mult", min: 1, max: 5))", size: 18, color: Color(red: 1, green: 0.85, blue: 0.3))
                        .padding(.horizontal, 10).padding(.vertical, 2)
                        .background(Art.slice("reward_chip", height: 34, capFrac: 0.5))
                }
            }
            // The week: one pot per day in a row; the seventh holds a mystery seed and dew.
            HStack(spacing: 3) {
                ForEach(1...7, id: \.self) { i in
                    let got = i <= DailyPuzzle.weekDay
                    if i == 7 {
                        Art.image("mystery_seed_closed").resizable().scaledToFit().frame(width: 34, height: 34)
                            .saturation(got ? 1 : 0.7)
                            .overlay(alignment: .bottomTrailing) {
                                if got { Art.image("ui_check").resizable().scaledToFit().frame(width: 16, height: 16) }
                            }
                    } else {
                        Art.image(got ? "node_done" : "pot_empty").resizable()   // an empty pot, not a padlock: nothing here is locked or sold
                           .scaledToFit().padding(.horizontal, got ? 0 : 5).frame(width: 30, height: 30, alignment: .bottom)
                    }
                }
            }
            if DailyPuzzle.streak > 0 {
                HStack(spacing: 4) {
                    Art.image("streak_flame_2").resizable().scaledToFit().frame(width: 22, height: 22)
                    InkText(text: String(format: L10n.raw("dailyStreak"), DailyPuzzle.streak), size: 14)
                }
            }
            if DailyPuzzle.doneToday {
                InkText(text: L10n.t(.dailyDone), size: 16)
                HStack(spacing: 6) {
                    InkText(text: L10n.t(.nextIn), size: 15)
                    Text(DailyPuzzle.nextMidnight, style: .timer)
                        .font(.nunito(17)).monospacedDigit().foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                }
                if let share = progress.d.dailyShare[DailyPuzzle.key] {
                    ShareLink(item: share) {
                        HStack(spacing: 8) {
                            Art.image("ic_share").resizable().scaledToFit().frame(width: 28, height: 28)
                            OutlinedText(text: L10n.t(.share), size: 19)
                        }
                        .frame(width: 220, height: 54)
                        .background(Art.image("btn_blue").resizable())
                    }
                    .buttonStyle(Squish())
                }
            } else {
                PillButton(bg: "btn_green", text: L10n.play, height: 58, width: 220, action: onPlay)
            }
        }
    }
}

// MARK: Settings

struct SettingsPopup: View {
    @EnvironmentObject var progress: Progress
    @ObservedObject var store = Store.shared
    @ObservedObject var ads = Ads.shared
    let onClose: () -> Void
    @State private var credits = false
    @State private var remindersOff = Notify.off
    @State private var hapticsOff = Haptics.userOff
    @State private var denied = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        content
            .onAppear { Notify.isDenied { denied = $0 } }
            .onChange(of: phase) { if $0 == .active { Notify.isDenied { denied = $0 } } }
    }
    private var content: some View {
        Popup(title: L10n.t(.settings), onClose: onClose) {
            if credits {
                // Short credits on one page (no scroll); the full list ships in Audio/CREDITS.txt.
                Text(Self.shortCredits).font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let r = Diag.report {
                    Text("diag: " + r).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                PillButton(bg: "btn_blue", text: L10n.back, height: 50, width: 180) { credits = false }
            } else {
                if Art.ui("ic_bell") != nil, Art.ui("ic_vibration") != nil {
                    // Four switches in the height of two rows (the popup is full on a 4.7" phone); each icon
                    // carries its name for VoiceOver.
                    HStack(spacing: 16) {
                        mini(L10n.t(.sound), "ic_sound", progress.d.sound) { progress.d.sound.toggle() }
                        mini(L10n.t(.music), "ic_music", progress.d.music) { progress.d.music.toggle(); Sound.musicToggled() }
                    }
                    HStack(spacing: 16) {
                        // iOS says no: the switch shows "off" (it used to show "on" and do nothing), and a tap
                        // opens the system page where reminders can be allowed.
                        mini(L10n.t(.reminders), "ic_bell", !remindersOff && !denied) {
                            if denied {
                                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                            } else { Notify.off.toggle(); remindersOff = Notify.off }
                        }
                        mini(L10n.t(.vibration), "ic_vibration", !hapticsOff) { Haptics.userOff.toggle(); hapticsOff = Haptics.userOff; Haptics.tap() }
                    }
                } else {
                    toggle(L10n.t(.sound), "ic_sound", progress.d.sound) { progress.d.sound.toggle() }
                    toggle(L10n.t(.music), "ic_music", progress.d.music) { progress.d.music.toggle(); Sound.musicToggled() }
                }
                PillButton(bg: "btn_blue", text: L10n.t(.restorePurchases), height: 50, width: 250, size: 17, disabled: store.busy) { Task { await store.restore() } }
                PillButton(bg: "btn_purple", text: "Game Center", height: 50, width: 250, size: 17) { GameCenter.openBoards() }
                if store.busy { ProgressView().tint(Color(red: 0.36, green: 0.22, blue: 0.12)) }
                else if let m = store.message { InkText(text: m, size: 14).frame(width: 260).onTapGesture { store.message = nil } }
                PillButton(bg: "btn_gold", text: L10n.t(.support), icon: "ic_mail", height: 50, width: 250, size: 17) {
                    if let u = URL(string: "mailto:dawnwell.app+bloomplot@gmail.com?subject=Bloomplot") { UIApplication.shared.open(u) }
                }
                PillButton(bg: "btn_gold", text: L10n.t(.credits), icon: "ic_info", height: 50, width: 250, size: 17) { credits = true }
                HStack(spacing: 16) {
                    Button { if let u = URL(string: "https://baturinigor.github.io/bloomplot/privacy.html") { UIApplication.shared.open(u) } } label: {
                        InkText(text: L10n.t(.privacy), size: 14).underline()
                    }
                    if ads.privacyOptionsRequired {
                        Button { ads.showPrivacyOptions() } label: { InkText(text: L10n.t(.adChoices), size: 14).underline() }
                    }
                }
            }
        }
    }
    private func mini(_ t: String, _ icon: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Sound.play(.click); act() } label: {
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Art.image(icon).resizable().scaledToFit().frame(width: 34, height: 34)
                    Art.image(on ? "toggle_on" : "toggle_off").resizable().scaledToFit().frame(width: 74, height: 36)
                }
                InkText(text: t, size: 13, lines: 1).frame(width: 118)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(Squish())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
    private func toggle(_ t: String, _ icon: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        HStack {
            Art.image(icon).resizable().scaledToFit().frame(width: 34, height: 34)
            InkText(text: t, size: 18)
            Spacer()
            Button { Sound.play(.click); act() } label: { Art.image(on ? "toggle_on" : "toggle_off").resizable().scaledToFit().frame(width: 74, height: 36) }
        }
        .frame(width: 260)
    }
    static let shortCredits = """
Music: "Indie Meditations" by Yanni Ziangos (YannZ), CC BY 4.0
Sounds: "Level Up!" by bart, CC BY 3.0; "Won!" by spuispuin, CC BY 4.0; Kenney (kenney.nl), CC0; rubberduck "100 CC0 SFX", CC0
Sources: opengameart.org · Licenses: creativecommons.org/licenses
Audio trimmed and normalised.
Fonts: Nunito (The Nunito Project Authors), Yeseva One (Cyreal), SIL Open Font License 1.1
Art: made for Bloomplot.
"""
    static let creditsText: String = {
        guard let u = Bundle.main.url(forResource: "CREDITS", withExtension: "txt", subdirectory: "Audio"),
              let s = try? String(contentsOf: u) else { return "" }
        return s
    }()
}

// MARK: Mystery Seeds

struct SeedOpenPopup: View {
    @EnvironmentObject var progress: Progress
    let onClose: () -> Void
    @State private var phase = 0          // 0 closed, 1 cracking, 2 open, 3 prizes
    @State private var prizes: [Meta.SeedPrize] = []
    @State private var wobble: Double = 0   // degrees; short shakes while closed, still once open
    @State private var burstID = 0

    var body: some View {
        Popup(title: L10n.t(.mysterySeed), onClose: onClose) {
            ZStack {
                if phase >= 2 { SunRays().frame(width: 220, height: 220) }
                Art.image(phase == 0 ? "mystery_seed_closed" : phase == 1 ? "mystery_seed_cracked" : "mystery_seed_open")
                    .resizable().scaledToFit().frame(height: 170)
                    .rotationEffect(.degrees(phase == 0 ? wobble : 0))
                    .id(phase).transition(.opacity)
            }
            .frame(height: 190)
            if phase == 3 {
                HStack(spacing: 10) { ForEach(Array(prizes.enumerated()), id: \.offset) { _, p in prizeView(p) } }
                    .overlay(PetalBurst(size: 150).id(burstID))
                    .transition(.scale.combined(with: .opacity))
            } else {
                InkText(text: progress.d.seeds > 0 ? L10n.seedsLeft(progress.d.seeds) : L10n.t(.seedHow), size: 15)
            }
            if phase == 0 || phase == 3 {
                if progress.d.seeds > 0 {
                    PillButton(bg: "btn_gold", text: L10n.t(.open), height: 58, width: 200) { open() }
                } else {
                    InkText(text: L10n.t(.seedHow2), size: 13)
                }
            }
        }
        .task {
            // The closed seed shakes now and then (it was an endless 2 Hz wobble, even after opening).
            while !Task.isCancelled {
                if phase == 0, !Calm.on {
                    for k in [5.0, -5.0, 4.0, -3.0, 0] {
                        withAnimation(.easeInOut(duration: 0.11)) { wobble = k }
                        try? await Task.sleep(nanoseconds: 110_000_000)
                    }
                }
                try? await Task.sleep(nanoseconds: 2_200_000_000)
            }
        }
    }

    @ViewBuilder private func prizeView(_ p: Meta.SeedPrize) -> some View {
        switch p {
        case .card(let id, let r, let isNew):
            VStack(spacing: 2) {
                CardView(id: id, owned: true, rarity: r).frame(width: 96)
                InkText(text: L10n.raw(id), size: 13).lineLimit(2).multilineTextAlignment(.center).frame(width: 110)
                if isNew { OutlinedText(text: L10n.t(.new), size: 14, color: Color(red: 1, green: 0.9, blue: 0.4)) }
            }
        case .coins(let n): reward("cur_coin", "+\(n)")
        case .dew(let n): reward("cur_dew", "+\(n)")
        case .booster(let id, let n): reward(Boosters.icon(id), "+\(n)")
        }
    }
    private func reward(_ icon: String, _ t: String) -> some View {
        VStack(spacing: 2) { Art.image(icon).resizable().scaledToFit().frame(width: 50, height: 50); InkText(text: t, size: 18) }
    }

    private func open() {
        guard progress.d.seeds > 0 else { return }
        Sound.play(.pack_open)
        withAnimation { phase = 1; prizes = [] }
        Haptics.soft()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            Sound.play(.reveal); Haptics.success()
            withAnimation(.easeInOut(duration: 0.3)) { phase = 2 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            var p = progress.d
            p.seeds -= 1
            var rng = SplitMix64(seed: UInt64(Date().timeIntervalSince1970 * 1000))
            let got = Meta.openSeed(&p, rng: &rng)
            progress.d = p
            Analytics.log("seed_open", ["seeds_left": p.seeds])
            burstID += 1
            Sound.play(.sparkle)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { prizes = got; phase = 3 }
        }
    }
}

enum Boosters {
    static func icon(_ id: String) -> String { id == "hint" ? "b_hint" : id == "automark" ? "b_automark" : "b_magic_can" }
    /// Coins for a pack of 3 (same as the shop).
    static func price(_ id: String) -> Int { (ShopScreen.boosterPrices.first { $0.0 == id }?.1 ?? 150) * 3 }
}

// MARK: Race

struct RacePopup: View {
    @EnvironmentObject var progress: Progress
    let onClose: () -> Void
    let onPlay: () -> Void
    @State private var now = Date()

    var body: some View {
        Popup(title: L10n.t(.race), width: 350, onClose: onClose) {
            if let r = progress.d.race, !r.claimed {
                track(r).frame(height: 230)
                if let place = r.place {
                    let pz = r.prize(place: place)
                    InkText(text: L10n.place(place), size: 20)
                    prizeRow(pz)
                    PillButton(bg: "btn_gold", text: L10n.t(.claim), height: 56, width: 200) { claim(place) }
                } else if r.active {
                    InkText(text: L10n.t(.raceText), size: 14)
                    // Where the player stands now and what that place pays.
                    HStack(spacing: 8) {
                        InkText(text: L10n.place(r.finalPlace), size: 16).fixedSize()
                        prizeRow(r.prize(place: r.finalPlace))
                    }
                    HStack(spacing: 4) { Art.image("label_timer").resizable().scaledToFit().frame(height: 30); Text(Date(timeIntervalSince1970: r.endsAt), style: .timer)   // ticks by itself
                        .font(.nunito(16)).monospacedDigit().foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12)) }
                    PillButton(bg: "btn_green", text: L10n.play, height: 56, width: 200, action: onPlay)
                } else {
                    InkText(text: L10n.t(.raceOver) + " " + L10n.place(r.finalPlace), size: 16)
                    prizeRow(r.prize(place: r.finalPlace))
                    PillButton(bg: "btn_gold", text: L10n.t(.claim), height: 56, width: 200) { claim(r.finalPlace) }
                }
            } else {
                Art.image("dq_trophy").resizable().scaledToFit().frame(height: 110)
                InkText(text: L10n.t(.raceIntro), size: 15)
                prizeRow(RaceState.firstPrize)
                PillButton(bg: "btn_green", text: L10n.t(.start), height: 58, width: 220) {
                    progress.d.race = RaceState.start(now: Date())
                    Analytics.log("race_start")
                }
            }
        }
        .onAppear { progress.d.race?.tick(); now = Date() }
    }

    private func prizeRow(_ p: (coins: Int, dew: Int, seeds: Int)) -> some View {
        HStack(spacing: 12) {
            if p.coins > 0 { HStack(spacing: 3) { Art.image("cur_coin").resizable().frame(width: 26, height: 26); InkText(text: "\(p.coins)", size: 17).fixedSize() } }
            if p.dew > 0 { HStack(spacing: 3) { Art.image("cur_dew").resizable().scaledToFit().frame(width: 22, height: 26); InkText(text: "\(p.dew)", size: 17).fixedSize() } }
            if p.seeds > 0 { HStack(spacing: 3) { Art.image("mystery_seed_closed").resizable().scaledToFit().frame(width: 24, height: 28); InkText(text: "\(p.seeds)", size: 17).fixedSize() } }
        }
    }

    private func claim(_ place: Int) {
        guard var r = progress.d.race else { return }
        let pz = r.prize(place: place)
        r.claimed = true
        progress.d.coins += pz.coins; progress.d.dew += pz.dew; progress.d.seeds += pz.seeds
        if place == 1 { progress.d.raceWins += 1 }
        progress.d.flags.insert("race_claimed_\(Int(r.startedAt))")   // another device can't pay it again
        progress.d.race = nil
        if pz.coins + pz.dew + pz.seeds > 0 { Sound.play(.coin) }
        Analytics.log("race_claim", ["place": place, "steps": r.player])
    }

    /// The painted 12-step track; runners are guest portraits + the hedgehog.
    private func track(_ r: RaceState) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                Art.image("race_track").resizable().scaledToFill().frame(width: w, height: h).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                let lanes: [(String, Int)] = r.bots.map { ($0.guest, $0.steps) } + [("gardener_happy", r.player)]
                ForEach(Array(lanes.enumerated()), id: \.offset) { i, lane in
                    let t = CGFloat(lane.1) / CGFloat(RaceState.goal)
                    let y = h * (0.16 + CGFloat(i) * 0.17)
                    let rank = 1 + lanes.filter { $0.1 > lane.1 }.count
                    Art.image(lane.0).resizable().scaledToFit().frame(width: i == 4 ? 50 : 40, height: i == 4 ? 50 : 40)
                        .overlay(alignment: .topTrailing) {
                            OutlinedText(text: "\(rank)", size: 14, color: rank == 1 ? Color(red: 1, green: 0.85, blue: 0.3) : .white)
                                .offset(x: 6, y: -4)
                        }
                        .position(x: 24 + t * (w - 48), y: y)
                        .animation(.spring(response: 0.6, dampingFraction: 0.7), value: lane.1)
                }
            }
        }
    }
}
