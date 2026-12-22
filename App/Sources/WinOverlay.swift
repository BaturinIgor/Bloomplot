import SwiftUI
import BloomCore

struct WinOverlay: View {
    @ObservedObject var model: GameModel
    @EnvironmentObject var progress: Progress
    @ObservedObject var ads = Ads.shared
    let onNext: () -> Void
    let onHome: () -> Void
    var onShop: (() -> Void)? = nil
    @State private var shown = 0
    @State private var bob = false
    @State private var doubled = false
    @State private var kept = false
    @State private var dewArmed = false       // first tap on the dew button arms it, the second one spends
    @State private var coinShown = 0          // counts up to the coins won, with ticks
    @State private var coinHop = false

    private func keep(_ n: Int, via: String) {
        progress.d.streak = n
        progress.d.bestStreak = max(progress.d.bestStreak, n)
        Sound.play(.reveal)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { kept = true }
        Analytics.log("keep_streak", ["streak": n, "via": via])
    }
    @State private var contentH: CGFloat = 0

    private var r: WinReward { model.reward }

    var body: some View {
        let _ = Diag.body("W")
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            SunRays().frame(width: 520, height: 520).offset(y: -170).opacity(0.55).allowsHitTesting(false)
            PetalRain(count: 22).ignoresSafeArea().allowsHitTesting(false)
            GeometryReader { g in
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .background(GeometryReader { c in Color.clear.preference(key: WinHeightKey.self, value: c.size.height) })
                    // Shrink as a whole when the extra buttons (×2, Share) don't fit an SE: nothing is cut.
                    .scaleEffect(contentH > 0 ? min(1, (g.size.height - 8) / contentH) : 1)
                    .frame(width: g.size.width, height: g.size.height)
            }
            .onPreferenceChange(WinHeightKey.self) { contentH = $0 }
        }
        .task {
            // Stars, then the coin count-up: one task that ends with this screen (nothing rings on the next level).
            for i in 0..<3 {
                try? await Task.sleep(nanoseconds: UInt64((i == 0 ? 0.25 : 0.22) * 1e9))
                if Task.isCancelled { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shown = i + 1 }
                if i < model.stars { Haptics.soft(); Sound.note(.sparkle, 2 + i * 2) }   // 1-2-3 climbs
            }
            try? await Task.sleep(nanoseconds: 340_000_000)
            await countCoins(to: r.coins)
        }
        .onAppear {
            Diag.mark("cardOn"); WinCard.appeared()
            if !Calm.on { withAnimation(.easeInOut(duration: 1.1).repeatCount(5, autoreverses: true)) { bob = true } }
        }
        .onDisappear { WinCard.gone() }
        .task(id: doubled) { if doubled { try? await Task.sleep(nanoseconds: 200_000_000); await countCoins(to: r.coins * 2) } }
    }

    /// The coin number ticks up to the prize, then the chip hops with a coin sound.
    private func countCoins(to total: Int) async {
        guard total > 0 else { coinShown = 0; return }
        if Launch.isScreenshot && PerfProbe.enabled == false || !Juice.on { coinShown = total; return }
        let from = coinShown, steps = 12
        for k in 1...steps {
            try? await Task.sleep(nanoseconds: 45_000_000)
            if Task.isCancelled { coinShown = total; return }
            coinShown = from + (total - from) * k / steps
            if k % 3 == 0 { Sound.play(.tick, volume: 0.3) }
        }
        Sound.play(.coin); Haptics.soft()
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) { coinHop = true }
        try? await Task.sleep(nanoseconds: 180_000_000)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { coinHop = false }
    }

    private var content: some View {
            VStack(spacing: 12) {
                ZStack {
                    Art.image(model.kind == .boss ? "win_wreath_gold" : "win_wreath").resizable().scaledToFit().frame(width: 300)   // a boss win looks different at a glance
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { i in
                            Art.image(i < model.stars ? "star_gold" : "star_empty").resizable().scaledToFit()
                                .frame(width: i == 1 ? 70 : 56, height: i == 1 ? 70 : 56)
                                .scaleEffect(shown > i ? 1 : 0.2).opacity(shown > i ? 1 : 0)
                                .offset(y: i == 1 ? -8 : 0)
                        }
                    }
                    .offset(y: -6)
                    // Title sits on the wreath's ribbon.
                    // The gold wreath has a bow and flowers there instead of a ribbon: the title gets its own plate.
                    if model.kind == .boss {
                        Art.image("reward_chip").resizable().frame(width: 196, height: 40).offset(y: 101)
                    }
                    InkText(text: L10n.win, size: 22)
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .frame(width: 168, height: 30)
                        .offset(y: 101)
                }
                .frame(width: 300, height: 292)
                // rewards row
                HStack(spacing: 10) {
                    if r.coins > 0 || !model.isDaily {
                        rewardChip("cur_coin", "+\(coinShown)", reserve: "+\(r.coins * (doubled ? 2 : 1))")
                            .scaleEffect(coinHop ? 1.18 : 1)
                    } else {
                        // A daily that pays nothing (already solved today, or the clock was moved back): words, not "+0".
                        InkText(text: L10n.t(.dailyDone), size: 15).lineLimit(2).minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center).frame(width: 250)
                    }
                    if r.gardenStars > 0 { rewardChip("cur_star", "+\(r.gardenStars)") }
                    if r.dew > 0 { rewardChip("cur_dew", "+\(r.dew)") }
                    if r.seed { rewardChip("mystery_seed_closed", "+1") }
                    if r.racePoints > 0 { rewardChip("dq_trophy", "+\(r.racePoints)") }
                }
                .opacity(shown >= 3 ? 1 : 0).offset(y: shown >= 3 ? 0 : 12)
                // Time · mistakes · hints, for players who like to measure themselves.
                HStack(spacing: 14) {
                    statChip("label_timer", String(format: "%d:%02d", model.seconds / 60, model.seconds % 60))
                    statChip("sprout_wilted", "\(model.state.mistakes)")
                    statChip("b_hint", "\(model.state.hintsUsed)")
                }
                // Numbers always sit on a plaque (round 5 UI: bare numbers on the dim backdrop).
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Art.slice("reward_chip", height: 38, capFrac: 0.5))
                .opacity(shown >= 3 ? 1 : 0)
                if r.streak > 0 || kept {
                    HStack(spacing: 6) {
                        // A kept streak shows its flame again, so the player sees what the ad or the dew bought.
                        StreakBadge(streak: kept ? r.lostStreak : r.streak)
                        OutlinedText(text: L10n.t(.cleanStreak), size: 15)
                        if !kept && r.multiplier > 1 { OutlinedText(text: "×\(Format.mult(r.multiplier))", size: 17, color: Color(red: 1, green: 0.85, blue: 0.3)) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 3)
                    .background(Art.slice("reward_chip", height: 38, capFrac: 0.5))
                    .opacity(shown >= 3 ? 1 : 0)
                }
                Art.image("gardener_cheer").resizable().scaledToFit().frame(height: model.isDaily ? 104 : 120)
                    .offset(y: bob ? -5 : 5)
                // A broken clean streak (3+) can be kept once: for an ad, or for 10 dew.
                if r.lostStreak > 0 && !kept {
                    // Say why the streak badge is gone before offering to keep it.
                    OutlinedText(text: String(format: L10n.t(.streakLost), r.lostStreak), size: 16)
                    HStack(spacing: 8) {
                        if ads.hasCap("keep_streak") {
                            PillButton(bg: "btn_purple", text: String(format: L10n.raw("keepStreak"), r.lostStreak), icon: "ic_video",
                                       height: 50, width: 200, size: 16, disabled: !ads.canReward("keep_streak")) {
                                ads.showRewarded(place: "keep_streak") { keep(r.lostStreak, via: "ad") }
                            }
                        }
                        Button {
                            guard progress.d.dew >= 10 else { onShop?(); return }   // not enough dew: the shop, not a dead button
                            // Dew is the rare currency: one stray tap must not spend it. The first tap arms the
                            // button (it turns gold with a check mark), the second one within 3 s pays.
                            guard dewArmed else {
                                Sound.play(.click)
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { dewArmed = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { dewArmed = false } }
                                return
                            }
                            progress.d.dew -= 10; keep(r.lostStreak, via: "dew")
                        } label: {
                            HStack(spacing: 3) {
                                Art.image("cur_dew").resizable().scaledToFit().frame(height: 22)
                                OutlinedText(text: "10", size: 16).fixedSize()
                                if dewArmed { Art.image("ui_check").resizable().scaledToFit().frame(height: 20) }
                            }
                            .frame(width: dewArmed ? 104 : 80, height: 50).background(Art.image(dewArmed ? "btn_gold" : "btn_blue").resizable())
                            .scaleEffect(dewArmed ? 1.08 : 1)
                            .saturation(progress.d.dew >= 10 ? 1 : 0)
                        }
                        .buttonStyle(Squish())
                    }
                }
                // First wins only (doubling a replay's few coins would just burn the daily cap);
                // greyed, not hidden, while no ad is loaded.
                if r.firstTime && r.coins > 0 && !doubled && ads.hasCap("win_double") {
                    PillButton(bg: "btn_purple", text: L10n.t(.double), icon: "ic_video", height: 52, width: 240, size: 18,
                               disabled: !ads.canReward("win_double")) {
                        Ads.shared.showRewarded(place: "win_double") {
                            progress.d.coins += r.coins
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { doubled = true }
                            Analytics.log("win_double", ["coins": r.coins])
                        }
                    }
                }
                if model.isDaily {
                    ShareLink(item: model.shareText) {
                        HStack(spacing: 8) {
                            Art.image("ic_share").resizable().scaledToFit().frame(width: 30, height: 30)
                            OutlinedText(text: L10n.t(.share), size: 20)
                        }
                        .frame(width: 240, height: 56)
                        .background(Art.image("btn_blue").resizable())
                    }
                    .buttonStyle(Squish())
                    .simultaneousGesture(TapGesture().onEnded { Analytics.log("daily_share") })
                }
                if model.isDaily {
                    // One way out of the daily: home.
                    PillButton(bg: "btn_green", text: L10n.home, height: 60, width: 240, action: onHome)
                } else {
                    PillButton(bg: "btn_green", text: "\(L10n.play) · \(L10n.level(progress.level))", height: 60, width: 260, size: 21, action: onNext)
                    PillButton(bg: "btn_blue", text: L10n.home, height: 48, width: 180, size: 18, action: onHome)
                }
            }
            .padding(.horizontal, 16)
    }

    private func statChip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Art.image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
            OutlinedText(text: text, size: 15).fixedSize()
        }
    }

    /// reserve: the final text, laid out invisibly so a counting number never makes the row jump.
    private func rewardChip(_ icon: String, _ text: String, reserve: String? = nil) -> some View {
        HStack(spacing: 4) {
            Art.image(icon).resizable().scaledToFit().frame(width: 30, height: 30)
            ZStack(alignment: .leading) {
                if let reserve { OutlinedText(text: reserve, size: 20).hidden() }
                OutlinedText(text: text, size: 20)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
        .background(Art.slice("reward_chip", height: 40, capFrac: 0.5))
    }
}

private struct WinHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Flame + number for the no-mistake streak. Flame art grows with the tier.
struct StreakBadge: View {
    let streak: Int
    var body: some View {
        let tier = streak >= 10 ? 4 : streak >= 6 ? 3 : streak >= 3 ? 2 : 1
        HStack(spacing: 2) {
            Art.image("streak_flame_\(tier)").resizable().scaledToFit().frame(width: 30, height: 30)
                .saturation(streak > 0 ? 1 : 0).opacity(streak > 0 ? 1 : 0.5)
            OutlinedText(text: "\(streak)", size: 18)
        }
    }
}

/// Shown when the player taps a booster with zero left: buy 3 for coins, or (hint only) one free for an ad.
struct OutOfBoosterPopup: View {
    let id: String
    let onClose: () -> Void
    var onShop: (() -> Void)? = nil
    @EnvironmentObject var progress: Progress
    @ObservedObject var ads = Ads.shared
    var body: some View {
        let price = Boosters.price(id)
        Popup(title: L10n.t(.outOf), onClose: onClose) {
            Art.image(Boosters.icon(id)).resizable().scaledToFit().frame(height: progress.d.starterBought ? 96 : 76)
            PillButton(bg: "btn_gold", text: "\(L10n.t(.buy)) ×3   \(price)", icon: "cur_coin", height: 56, width: 250, size: 19,
                       disabled: progress.d.coins < price) {
                guard progress.d.coins >= price else { return }
                progress.d.coins -= price
                progress.d.boosters[id, default: 0] += 3
                Sound.play(.coin)
                Analytics.log("booster_buy", ["id": id, "via": "coins"])
                onClose()
            }
            if progress.d.coins < price, let onShop {
                PillButton(bg: "btn_green", text: L10n.t(.getCoins), icon: "cur_coin", height: 52, width: 250, size: 18) { onShop() }
            }
            if ads.hasCap("free_\(id)") {
                PillButton(bg: "btn_purple", text: L10n.t(.free), icon: "ic_video", height: 52, width: 250, size: 18,
                           disabled: !ads.canReward("free_\(id)")) {
                    Ads.shared.showRewarded(place: "free_\(id)") {
                        progress.d.boosters[id, default: 0] += 1
                        Analytics.log("booster_buy", ["id": id, "via": "ad"])
                        onClose()
                    }
                }
            }
            // The bundle holds three of every booster: the moment it is worth showing (round 5).
            if !progress.d.starterBought { StarterOfferRow(place: "out_of_\(id)") }
        }
        // The bundle (or anything else) just delivered this booster: nothing left to offer here.
        .onChange(of: progress.boosters(id)) { n in if n > 0 { onClose() } }
    }
}

struct HomeScreen: View {
    @EnvironmentObject var progress: Progress
    let onPlay: () -> Void
    @State private var bob = false

    var body: some View {
        ZStack {
            GardenBackground(zone: .cottage, puzzle: false)
            VStack(spacing: 18) {
                Spacer()
                OutlinedText(text: "Bloomplot", size: 52, color: Color(red: 1, green: 0.95, blue: 0.75))
                OutlinedText(text: L10n.tagline, size: 18)
                Art.image("gardener_wave").resizable().scaledToFit().frame(maxHeight: 280)
                    .offset(y: bob ? -5 : 5)
                HStack(spacing: 6) {
                    Art.image("cur_star").resizable().scaledToFit().frame(width: 28, height: 28)
                    OutlinedText(text: "\(progress.totalStars)", size: 20)
                }
                Button(action: onPlay) {
                    OutlinedText(text: "\(L10n.play)  ·  \(L10n.level(progress.level))", size: 26)
                        .padding(.horizontal, 36).padding(.vertical, 16)
                        .background(Capsule().fill(Color(red: 0.42, green: 0.72, blue: 0.3)))
                        .overlay(Capsule().stroke(Color(red: 0.25, green: 0.45, blue: 0.15), lineWidth: 3))
                }
                .buttonStyle(Squish())
                Spacer()
            }
            .padding(16)
        }
        .onAppear { if !Calm.on { withAnimation(.easeInOut(duration: 1.4).repeatCount(5, autoreverses: true)) { bob = true } } }
    }
}
