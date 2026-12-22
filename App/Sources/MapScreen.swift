import SwiftUI
import BloomCore

/// Level map: 10 pots per page along a winding garden path, flipped with arrows (no scrolling).
/// Played levels can be replayed for more stars.
struct MapScreen: View {
    @EnvironmentObject var progress: Progress
    let onClose: () -> Void
    let onPlay: (Int) -> Void
    @State private var page = 0
    static let perPage = 10
    // zig-zag positions (x, y) as screen shares, bottom to top
    static let spots: [(CGFloat, CGFloat)] = [(0.28, 0.86), (0.62, 0.80), (0.80, 0.70), (0.50, 0.63), (0.22, 0.56),
                                              (0.42, 0.47), (0.74, 0.42), (0.62, 0.32), (0.30, 0.27), (0.55, 0.18)]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let first = page * Self.perPage + 1
            ZStack {
                GardenBackground(zone: Zone.playing(level: first), puzzle: true)
                // stepping stones between pots
                ForEach(0..<(Self.perPage - 1), id: \.self) { i in
                    let a = Self.spots[i], b = Self.spots[i + 1]
                    ForEach(1..<4, id: \.self) { k in
                        let t = CGFloat(k) / 4
                        Ellipse().fill(Color(red: 0.86, green: 0.8, blue: 0.68).opacity(0.85))
                            .frame(width: 16, height: 10)
                            .position(x: (a.0 + (b.0 - a.0) * t) * w, y: (a.1 + (b.1 - a.1) * t) * h)
                    }
                }
                ForEach(0..<Self.perPage, id: \.self) { i in
                    let lv = first + i
                    node(lv).position(x: Self.spots[i].0 * w, y: Self.spots[i].1 * h)
                }
                VStack {
                    HStack {
                        Button { Sound.play(.click); onClose() } label: { Art.image("btn_back").resizable().frame(width: 50, height: 50) }.buttonStyle(Squish())
                        Spacer()
                        OutlinedText(text: L10n.zoneName(Zone.playing(level: first)), size: 24)
                        Spacer()
                        CurrencyPill(icon: "cur_star", value: progress.totalStars, width: 92)
                    }
                    .padding(.horizontal, 12).padding(.top, 4)
                    Spacer()
                    HStack {
                        arrow(-1).opacity(page > 0 ? 1 : 0)
                        Spacer()
                        arrow(1).opacity((page + 1) * Self.perPage < progress.level ? 1 : 0.35)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 14)
                }
            }
            .frame(width: w, height: h)
        }
        .onAppear { page = (progress.level - 1) / Self.perPage }
    }

    private func arrow(_ d: Int) -> some View {
        Button {
            let n = page + d
            guard n >= 0, n * Self.perPage < progress.level + Self.perPage else { return }
            Sound.play(.hop)
            withAnimation(.easeInOut(duration: 0.25)) { page = n }
        } label: {
            Art.image("tut_arrow").resizable().scaledToFit().frame(width: 64, height: 54)
                .rotationEffect(.degrees(d > 0 ? -60 : 120))
        }
        .buttonStyle(Squish())
    }

    @ViewBuilder private func node(_ lv: Int) -> some View {
        let cur = progress.level
        let kind = Progression.kind(lv)
        let stars = progress.d.stars[lv] ?? 0
        let img = lv > cur ? "node_locked" : lv == cur ? "node_current" : kind == .boss ? "node_boss" : kind == .hard ? "node_special" : "node_done"
        let size: CGFloat = kind == .boss ? 92 : lv == cur ? 86 : 70
        Button {
            guard lv <= cur else { Sound.play(.thud); return }
            Sound.play(.click); onPlay(lv)
        } label: {
            VStack(spacing: -6) {
                Art.image(img).resizable().scaledToFit().frame(width: size, height: size)
                    .saturation(lv > cur ? 0.3 : 1)
                ZStack {
                    Art.image("plaque_cream").resizable().frame(width: 52, height: 26)
                    Text("\(lv)").font(.nunito(15)).foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                }
                if lv < cur {
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { i in Art.image(i < stars ? "star_gold" : "star_empty").resizable().frame(width: 16, height: 16) }
                    }.padding(.top, 6)
                }
            }
        }
        .buttonStyle(Squish())
    }
}
