import SwiftUI
import BloomCore

/// First-session teaching. Level 1: plant a flower (hand on a real solution cell), then rows/columns/beds,
/// then "never touch". Level 2: pebbles. After that the rules live behind the «?» button.
enum Tutorial {
    static func steps(level: Int) -> [L10n.Key] {
        guard !Launch.isScreenshot || Launch.value("-screen") == "tutorial" else { return [] }
        guard !Progress.shared.d.tutorialDone else { return [] }
        switch level {
        case 1: return [.tapPlant, .rule1, .rule2]
        case 2: return [.rule3]
        default: return []
        }
    }
    static func finish(level: Int) { if level >= 2 { Progress.shared.d.tutorialDone = true } }
}

/// Speech bubble from the hedgehog with a «Got it» button. Sits above the gardener, never over the board.
struct TutorialBubble: View {
    let text: String
    var width: CGFloat = 340
    let onNext: () -> Void
    @State private var shown = false
    var body: some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.nunito(17)).foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width - 56)
            PillButton(bg: "btn_green", text: L10n.t(.gotIt), height: 46, width: 160, size: 17) { Sound.play(.click); onNext() }
        }
        .padding(.top, 18).padding(.bottom, 36)   // bottom room for the bubble's tail
        .frame(width: width)
        .background(Art.image("panel_bubble").resizable(capInsets: EdgeInsets(top: 36, leading: 48, bottom: 52, trailing: 48)))
        .scaleEffect(shown ? 1 : 0.8).opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { shown = true } }
        .id(text)
    }
}

/// Pointing hand that taps a cell over and over until the player plants there.
struct TapHand: View {
    @State private var down = false
    var body: some View {
        Art.image("tut_hand").resizable().scaledToFit()
            .frame(width: 64, height: 64)
            .offset(x: 18, y: down ? 22 : 34)
            .scaleEffect(down ? 0.9 : 1)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { down = true } }
    }
}

/// «?» popup: the three rules, always one tap away during play.
struct RulesPopup: View {
    let onClose: () -> Void
    var body: some View {
        Popup(title: L10n.t(.howTo), onClose: onClose) {
            ForEach([L10n.Key.rule1, .rule2, .rule3], id: \.self) { k in
                HStack(alignment: .top, spacing: 10) {
                    Art.image(k == .rule1 ? "flower_rose_bloom" : k == .rule2 ? "sprout" : "pebble")
                        .resizable().scaledToFit().frame(width: 36, height: 36)
                    InkText(text: L10n.t(k), size: 16)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            PillButton(bg: "btn_green", text: L10n.t(.gotIt), height: 50, width: 180) { onClose() }
        }
    }
}
