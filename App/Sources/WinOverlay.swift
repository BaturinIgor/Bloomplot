import SwiftUI
import BloomCore

struct WinOverlay: View {
    @ObservedObject var model: GameModel
    @EnvironmentObject var progress: Progress
    let onNext: () -> Void
    let onHome: () -> Void
    @State private var shown = 0
    @State private var bob = false
    @State private var doubled = false

    private var r: WinReward { model.reward }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            SunRays().frame(width: 520, height: 520).offset(y: -170).opacity(0.55).allowsHitTesting(false)
            PetalRain(count: 22).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 12) {
                ZStack {
                    Art.image("win_wreath").resizable().scaledToFit().frame(width: 300)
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
                    InkText(text: L10n.win, size: 22)
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .frame(width: 168, height: 30)
                        .offset(y: 101)
                }
                .frame(width: 300, height: 292)
                // rewards row
                HStack(spacing: 10) {
                    rewardChip("cur_coin", "+\(r.coins * (doubled ? 2 : 1))")
                    if r.gardenStars > 0 { rewardChip("cur_star", "+\(r.gardenStars)") }
                    if r.seed { rewardChip("mystery_seed_closed", "+1") }
                    if r.racePoints > 0 { rewardChip("dq_trophy", "+\(r.racePoints)") }
                }
                .opacity(shown >= 3 ? 1 : 0).offset(y: shown >= 3 ? 0 : 12)
                if r.streak > 0 {
                    HStack(spacing: 6) {
                        StreakBadge(streak: r.streak)
                        OutlinedText(text: L10n.t(.cleanStreak), size: 15)
                        if r.multiplier > 1 { OutlinedText(text: "×\(String(format: "%g", r.multiplier))", size: 17, color: Color(red: 1, green: 0.85, blue: 0.3)) }
                    }
                    .opacity(shown >= 3 ? 1 : 0)
                }
                Art.image("gardener_cheer").resizable().scaledToFit().frame(height: 130)
                    .offset(y: bob ? -5 : 5)
                if r.coins > 0 && !doubled && Ads.shared.canReward("win_double") {
                    PillButton(bg: "btn_purple", text: L10n.t(.double), icon: "ic_video", height: 52, width: 240, size: 18) {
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
                PillButton(bg: "btn_green", text: model.isDaily ? L10n.home : L10n.next, height: 60, width: 240, action: onNext)
                Button(action: onHome) { OutlinedText(text: L10n.home, size: 18) }.buttonStyle(Squish())
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            for i in 0..<3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 + Double(i) * 0.22) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shown = i + 1 }
                    if i < model.stars { Haptics.soft(); Sound.play(.sparkle) }
                }
            }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { bob = true }
        }
    }

    private func rewardChip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Art.image(icon).resizable().scaledToFit().frame(width: 30, height: 30)
            OutlinedText(text: text, size: 20)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.28)))
    }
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
    var body: some View {
        let price = Boosters.price(id)
        Popup(title: L10n.t(.outOf), onClose: onClose) {
            Art.image(Boosters.icon(id)).resizable().scaledToFit().frame(height: 96)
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
            if Ads.shared.canReward("free_\(id)") {
                PillButton(bg: "btn_purple", text: L10n.t(.free), icon: "ic_video", height: 52, width: 250, size: 18) {
                    Ads.shared.showRewarded(place: "free_\(id)") {
                        progress.d.boosters[id, default: 0] += 1
                        Analytics.log("booster_buy", ["id": id, "via": "ad"])
                        onClose()
                    }
                }
            }
        }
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
        .onAppear { withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { bob = true } }
    }
}
