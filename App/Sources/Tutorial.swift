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
    /// The hand step has no button: it ends when the player plants on the shown cell.
    var showButton = true
    var button: L10n.Key = .gotIt
    let onNext: () -> Void
    @State private var shown = false
    var body: some View {
        VStack(spacing: 8) {
            Text(text)
                .font(.nunito(17)).foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width - 92)   // clear of the bubble's painted rim (cap insets 48)
            if showButton {
                PillButton(bg: "btn_green", text: L10n.t(button), height: 46, width: 160, size: 17) { Sound.play(.click); onNext() }
            }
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
            // The index fingertip is at the picture's bottom-left (≈ −26, +26 pt from its centre):
            // shift up-right so the tip lands on the cell centre at the bottom of the tap.
            .offset(x: 26, y: down ? -25 : -35)
            .scaleEffect(down ? 0.9 : 1)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { down = true } }
    }
}

/// «?» popup: the rules of THIS board (two-per-row and stones change them), always one tap away.
struct RulesPopup: View {
    var two = false
    var stones = false
    var boss = false
    let onClose: () -> Void
    var body: some View {
        Popup(title: L10n.t(.howTo), inset: 30, onClose: onClose) {
            ForEach(Self.rows(two: two, stones: stones, boss: boss), id: \.0) { k, img in RuleRow(key: k, image: img) }
            PillButton(bg: "btn_green", text: L10n.t(.gotIt), height: 50, width: 180) { onClose() }
        }
    }
    static func rows(two: Bool, stones: Bool, boss: Bool) -> [(L10n.Key, String)] {
        var r: [(L10n.Key, String)] = [(two ? .rule1Two : .rule1, "flower_rose_bloom"), (.rule2, "sprout")]
        if stones { r.append((.ruleStone, "t_stone")) }
        r.append((.rule3, "pebble"))
        if boss { r.append((.ruleBoss, "node_boss")) }
        return r
    }
}

private struct RuleRow: View {
    let key: L10n.Key
    let image: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Art.image(image).resizable().scaledToFit().frame(width: 36, height: 36)
            InkText(text: L10n.t(key), size: 16, lines: 6)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One-time card the first time a board brings something new: the first big garden (boss),
/// the first stones, the first two-per-row board.
struct NewRulePopup: View {
    let key: L10n.Key
    let image: String
    let onClose: () -> Void
    var body: some View {
        Popup(title: L10n.t(.newRule), inset: 30, onClose: onClose) {
            Art.image(image).resizable().scaledToFit().frame(height: 96)
            InkText(text: L10n.t(key), size: 18, lines: 6).fixedSize(horizontal: false, vertical: true)
            PillButton(bg: "btn_green", text: L10n.t(.gotIt), height: 52, width: 190) { onClose() }
        }
    }

    /// The new thing on this board the player hasn't been told about yet (flag key, text, picture).
    static func pending(model: GameModel) -> (String, L10n.Key, String)? {
        guard !model.isDaily else { return nil }
        let f = Progress.shared.d.flags
        if Launch.value("-rule") == "whatif" { return ("intro_whatif", .ruleWhatIf, "b_hint") }
        if model.puzzle.perUnit > 1, !f.contains("intro_two") { return ("intro_two", .rule1Two, "flower_rose_bloom") }
        if !model.puzzle.stones.isEmpty, !f.contains("intro_stones") { return ("intro_stones", .ruleStone, "t_stone") }
        if model.kind == .boss, !f.contains("intro_boss") { return ("intro_boss", .ruleBoss, "node_boss") }
        // The first board that cannot be finished without trying a flower in the mind (round 5).
        if model.needsWhatIf, !f.contains("intro_whatif") { return ("intro_whatif", .ruleWhatIf, "b_hint") }
        return nil
    }
}
