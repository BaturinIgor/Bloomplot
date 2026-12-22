import SwiftUI

/// Wide painted button (btn_green, btn_gold, btn_blue …) with an outlined label. Fixed height, text shrinks to fit.
struct PillButton: View {
    let bg: String
    let text: String
    var icon: String? = nil
    var height: CGFloat = 60
    var width: CGFloat? = nil
    var size: CGFloat = 22
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button { if disabled { Sound.play(.thud); return }; Sound.play(.click); action() } label: {
            HStack(spacing: 6) {
                if let icon { Art.image(icon).resizable().scaledToFit().frame(height: height * 0.5) }
                OutlinedText(text: text, size: size)
            }
            .padding(.horizontal, height * 0.42)
            .frame(width: width, height: height)
            .background {
                if let wide = Art.wideButton(bg) {
                    // The leafy art is a bit taller than the button body so the leaves can stick out.
                    Art.slice(wide, height: height * 1.12).frame(height: height * 1.12)
                } else {
                    Art.image(bg).resizable(capInsets: EdgeInsets(top: 20, leading: 40, bottom: 20, trailing: 40))
                }
            }
            .saturation(disabled ? 0 : 1).opacity(disabled ? 0.75 : 1)
        }
        .buttonStyle(Squish())
    }
}

/// Round icon button on a cream disc, with an optional red badge count.
struct IconButton: View {
    let icon: String
    var size: CGFloat = 58
    var badge: Int = 0
    var label: String? = nil
    /// Feature not open yet: grey icon with a lock and the unlock level instead of the label.
    var lockedUntil: Int? = nil
    /// A short still tag on the icon's top-left corner ("×2" while the daily pays double).
    var tag: String? = nil
    let action: () -> Void
    var body: some View {
        Button { if lockedUntil != nil { Sound.play(.thud); return }; Sound.play(.click); action() } label: {
            VStack(spacing: 0) {
                Art.image(icon).resizable().scaledToFit().frame(width: size, height: size)
                    .saturation(lockedUntil == nil ? 1 : 0).opacity(lockedUntil == nil ? 1 : 0.75)
                    .overlay(alignment: .bottomTrailing) {
                        if lockedUntil != nil { Art.image("ui_lock").resizable().scaledToFit().frame(width: 24, height: 24).offset(x: 4, y: 2) }
                    }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                    .overlay(alignment: .topLeading) {
                        if let tag, lockedUntil == nil {
                            OutlinedText(text: tag, size: 13, color: Color(red: 1, green: 0.85, blue: 0.3))
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(Art.slice("reward_chip", height: 24, capFrac: 0.5))
                                .offset(x: -10, y: -6)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            ZStack {
                                Art.image("ui_dot").resizable().frame(width: 24, height: 24)
                                Text("\(min(badge, 99))").font(.nunito(12)).foregroundColor(.white)
                            }
                            .attention(true)          // something new waits here: the dot hops now and then
                            .offset(x: 6, y: -4)
                        }
                    }
                // Up to two lines, never "…" and never below 12 pt.
                if let lv = lockedUntil { OutlinedText(text: L10n.level(lv), size: 12, lines: 2).frame(width: size + 30) }
                else if let label { OutlinedText(text: label, size: 12, lines: 2).frame(width: size + 30) }
            }
        }
        .buttonStyle(Squish())
    }
}

/// Currency counter: icon + number on a wooden pill, optional "+" opens the shop.
struct CurrencyPill: View {
    let icon: String
    let value: Int
    var width: CGFloat = 104
    var plus: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 2) {
            Art.image(icon).resizable().scaledToFit().frame(width: 30, height: 30)
            Spacer(minLength: 0)
            Text(Format.short(value)).font(.nunito(17)).foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                .lineLimit(1).minimumScaleFactor(0.71)
            Spacer(minLength: 0)
            if let plus {
                Button { Sound.play(.click); plus() } label: {
                    Art.image("hud_plus").resizable().scaledToFit().frame(width: 28, height: 28)
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(Squish())
                .padding(.trailing, -10)
            }
        }
        .padding(.leading, -4).padding(.trailing, plus == nil ? 10 : 4)
        .frame(width: width, height: 36)
        .background(Art.slice("hud_plaque", height: 34, capFrac: 0.5).padding(.leading, 8))
    }
}

enum Format {
    /// Compact number in the game's language ("12K", "1,2 тыс.", "1.2万"…); plain digits under 10 000.
    static func short(_ v: Int) -> String {
        guard v >= 10_000 else { return "\(v)" }
        if #available(iOS 15.0, *) {
            return v.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(Locale(identifier: L10n.code)))
        }
        return "\(v / 1000)K"
    }
    /// Streak multiplier "1.25" / "1,25" by language.
    static func mult(_ x: Double) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: L10n.code)
        f.minimumFractionDigits = 0; f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: x)) ?? "\(x)"
    }
    /// "23 h 59 min" in the game's language (abbreviated units from the system).
    static func duration(_ s: Int) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = s >= 3600 ? [.hour, .minute] : [.minute, .second]
        var cal = Calendar(identifier: .gregorian); cal.locale = Locale(identifier: L10n.code)
        f.calendar = cal
        return f.string(from: TimeInterval(max(0, s))) ?? ""
    }
}

/// Painted parchment panel (9-slice) used by every popup.
struct Parchment: View {
    var body: some View {
        Art.image("panel_square").resizable(capInsets: EdgeInsets(top: 60, leading: 60, bottom: 60, trailing: 60))
    }
}

/// Popup chrome: dim, parchment card with ribbon title and a close button. Content gets a fixed width.
struct Popup<Content: View>: View {
    let title: String
    var width: CGFloat = 330
    /// Side inset inside the parchment; text-heavy cards use more so lines never touch the painted rim.
    var inset: CGFloat = 18
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var shown = false
    @State private var cardH: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            // Never wider than the screen minus 16 pt margins (close button included), never taller than the safe area.
            let w = min(width, g.size.width - 42)
            let availH = g.size.height - 40
            let fit = cardH > 0 ? min(1, availH / cardH) : 1
            ZStack {
                Color.black.opacity(shown ? 0.45 : 0).ignoresSafeArea().onTapGesture { close() }
                VStack(spacing: 12) {
                    content()
                }
                .padding(.top, 46).padding(.bottom, 22).padding(.horizontal, inset)
                .frame(width: w)
                .background(Parchment())
                .overlay(alignment: .top) {
                    ZStack {
                        Art.image("ui_ribbon_pink").resizable().frame(width: min(w - 20, 290), height: 62)
                        OutlinedText(text: title, size: 22).frame(width: min(w - 90, 220)).offset(y: -3)
                    }.offset(y: -30)
                }
                .overlay(alignment: .topTrailing) {
                    Button { Sound.play(.click); close() } label: {
                        Art.image("btn_close").resizable().frame(width: 44, height: 44)
                    }.buttonStyle(Squish()).offset(x: 10, y: -14)
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { c in Color.clear.preference(key: PopupHeight.self, value: c.size.height + 44) })
                .scaleEffect((shown ? 1 : 0.85) * fit).opacity(shown ? 1 : 0)
                .offset(y: 15)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .onPreferenceChange(PopupHeight.self) { cardH = $0 }
        .onAppear { withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) { shown = true } }
    }
    private func close() {
        withAnimation(.easeIn(duration: 0.15)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onClose() }
    }
}

/// Dark text for parchment backgrounds.
struct InkText: View {
    let text: String
    var size: CGFloat = 16
    var lines: Int = 3
    var body: some View {
        Text(text).font(.nunito(size)).foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
            .multilineTextAlignment(.center).lineLimit(lines).minimumScaleFactor(min(1, max(0.7, 12 / size)))   // never below 12 pt
    }
}

/// Floating petals and butterflies (painted sprites) for celebratory moments.
struct PetalRain: View {
    var count = 18
    @State private var go = false
    var body: some View {
        GeometryReader { g in
            ForEach(0..<count, id: \.self) { i in
                let names = ["fx_petal_pink", "fx_petal_yellow", "fx_petal_white", "fx_petal_lilac", "fx_leaf_1", "fx_leaf_2"]
                let x = CGFloat((i * 53) % 100) / 100 * g.size.width
                Art.image(names[i % names.count]).resizable().scaledToFit().frame(width: 22 + CGFloat(i % 3) * 6)
                    .rotationEffect(.degrees(go ? Double(200 + i * 40) : 0))
                    .position(x: x + (go ? CGFloat((i % 5) - 2) * 30 : 0), y: go ? g.size.height + 40 : -40 - CGFloat(i * 23))
                    .animation(.easeIn(duration: 2.4 + Double(i % 5) * 0.35).delay(Double(i) * 0.06), value: go)
            }
        }
        .allowsHitTesting(false)
        .onAppear { go = true }
    }
}

/// Soft sun rays behind a prize (code effect: Gemini glows always bleed pink).
struct SunRays: View {
    var color = Color(red: 1, green: 0.93, blue: 0.6)
    @State private var spin = false
    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(LinearGradient(colors: [color.opacity(0.55), color.opacity(0)], startPoint: .bottom, endPoint: .top))
                    .frame(width: 26, height: 150).offset(y: -75).rotationEffect(.degrees(Double(i) * 30))
            }
            Circle().fill(RadialGradient(colors: [color.opacity(0.8), color.opacity(0)], center: .center, startRadius: 4, endRadius: 90))
                .frame(width: 180, height: 180)
        }
        // One slow turn that eases to a stop (an endless spin kept the GPU busy on a waiting win screen).
        .rotationEffect(.degrees(spin ? 90 : 0))
        .onAppear { if !Calm.on { withAnimation(.easeOut(duration: 8)) { spin = true } } }
        .allowsHitTesting(false)
    }
}

private struct PopupHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Every few seconds, while `active`: a little hop (badges) and/or a light band across (affordable
/// buttons). One sleeping task per view, cancelled when the view goes away; nothing runs when idle.
struct Attention: ViewModifier {
    var active: Bool
    var hop = true
    var shine = false
    var every: Double = 2.8
    var corner: CGFloat = 12
    @State private var up = false
    @State private var sweep = false
    func body(content: Content) -> some View {
        content
            .overlay {
                if shine && active {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.35)
                            .rotationEffect(.degrees(18))
                            .offset(x: sweep ? g.size.width * 1.2 : -g.size.width * 0.5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: corner))
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(hop && up ? 1.15 : 1)
            .task(id: active) {
                guard active, Juice.on, !Calm.on, !Launch.isScreenshot || PerfProbe.enabled else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: UInt64(every * 1_000_000_000))
                    if Task.isCancelled { break }
                    if hop { withAnimation(.spring(response: 0.2, dampingFraction: 0.4)) { up = true } }
                    if shine {
                        // Reset without animation in its own transaction, then sweep: otherwise both land
                        // in one transaction and the shine only ever runs once.
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { sweep = false }
                        try? await Task.sleep(nanoseconds: 30_000_000)
                        withAnimation(.easeInOut(duration: 0.7)) { sweep = true }
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if hop { withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { up = false } }
                }
            }
    }
}

extension View {
    func attention(_ active: Bool, hop: Bool = true, shine: Bool = false, corner: CGFloat = 12) -> some View {
        modifier(Attention(active: active, hop: hop, shine: shine, corner: corner))
    }
}
