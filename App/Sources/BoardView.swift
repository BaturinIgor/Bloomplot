import SwiftUI
import BloomCore

/// The garden board: beds, wooden edging between beds, sprouts, pebbles, flowers and glows.
struct BoardView: View {
    @ObservedObject var model: GameModel
    let side: CGFloat
    @State private var dragCells: [Int] = []
    @State private var dragStart: Int? = nil
    @State private var ripples: [Ripple] = []
    @State private var bursts: [Burst] = []
    @State private var seenBloom: Set<Int> = []
    struct Ripple: Identifiable { let id = UUID(); let c: Int }
    struct Burst: Identifiable { let id = UUID(); let c: Int }

    var cell: CGFloat { side / CGFloat(model.size) }

    var body: some View {
        let n = model.size
        ZStack(alignment: .topLeading) {
            // Beds
            ForEach(0..<(n * n), id: \.self) { c in
                Art.image(model.bed(of: c).bed).resizable()
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell)
            }
            // Thin grid inside beds
            Path { p in
                for i in 1..<n {
                    p.move(to: CGPoint(x: CGFloat(i) * cell, y: 0)); p.addLine(to: CGPoint(x: CGFloat(i) * cell, y: side))
                    p.move(to: CGPoint(x: 0, y: CGFloat(i) * cell)); p.addLine(to: CGPoint(x: side, y: CGFloat(i) * cell))
                }
            }
            .stroke(Color(red: 0.35, green: 0.22, blue: 0.12).opacity(0.18), lineWidth: 1)
            // Glows under content
            ForEach(0..<(n * n), id: \.self) { c in glow(c).offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell) }
            // Wooden edging between beds
            edging
            // Cell content
            ForEach(0..<(n * n), id: \.self) { c in
                CellContent(model: model, c: c, cell: cell)
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell)
            }
            // Tap ripples and petal bursts (code effects; Gemini glows bleed pink)
            ForEach(ripples) { r in
                RippleView(size: cell).offset(x: CGFloat(r.c % n) * cell, y: CGFloat(r.c / n) * cell)
            }
            ForEach(bursts) { b in
                PetalBurst(size: cell).offset(x: CGFloat(b.c % n) * cell, y: CGFloat(b.c / n) * cell)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .onReceive(model.$bloomed) { now in
            let fresh = now.subtracting(seenBloom)
            seenBloom = now
            guard !fresh.isEmpty, fresh.count < model.size * model.size else { return }
            let added = fresh.map { Burst(c: $0) }
            bursts.append(contentsOf: added)
            let ids = Set(added.map(\.id))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { bursts.removeAll { ids.contains($0.id) } }
        }
        .contentShape(Rectangle())
        .gesture(dragGesture)
    }

    private func index(at p: CGPoint) -> Int? {
        let n = model.size
        let col = Int(p.x / cell), row = Int(p.y / cell)
        guard col >= 0, col < n, row >= 0, row < n else { return nil }
        return row * n + col
    }

    /// Tap = cycle pebble → sprout → empty. Drag from an empty cell = paint pebbles.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard let c = index(at: v.location) else { return }
                if dragStart == nil { dragStart = index(at: v.startLocation) }
                let moved = hypot(v.translation.width, v.translation.height) > cell * 0.45
                if moved, let s = dragStart, model.state.marks[s] == .empty || dragCells.contains(s) {
                    if dragCells.isEmpty { dragCells = [s]; model.pebble([s]) }
                    if !dragCells.contains(c) { dragCells.append(c); model.pebble([c]) }
                }
            }
            .onEnded { v in
                if dragCells.isEmpty, let c = index(at: v.location), c == dragStart {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { model.tap(c) }
                    let r = Ripple(c: c); ripples.append(r)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ripples.removeAll { $0.id == r.id } }
                }
                dragCells = []
                dragStart = nil
            }
    }

    @ViewBuilder private func glow(_ c: Int) -> some View {
        let color: Color? = {
            if model.hintCells.contains(c) { return Color(red: 1.0, green: 0.82, blue: 0.3) }
            if model.conflicts.contains(c) && model.state.marks[c] == .sprout { return Color(red: 0.95, green: 0.35, blue: 0.3) }
            if model.completedUnits.contains(c) { return Color(red: 0.55, green: 0.9, blue: 0.45) }
            if model.hintUnits.contains(c) { return Color(red: 1.0, green: 0.92, blue: 0.6) }
            return nil
        }()
        if let color {
            RoundedRectangle(cornerRadius: cell * 0.18)
                .fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.35)], center: .center, startRadius: 0, endRadius: cell * 0.7))
                .frame(width: cell * 0.92, height: cell * 0.92)
                .blur(radius: cell * 0.05)
                .offset(x: cell * 0.04, y: cell * 0.04)
                .transition(.opacity)
        }
    }

    /// Edging between different beds, drawn as continuous runs (one board per straight run, ends kept by
    /// cap insets) so there are no seams at every cell. Clipped to the board so nothing pokes out.
    private var edging: some View {
        let n = model.size
        let r = model.puzzle.regions
        // runs: (fixed line index, start, length)
        var vRuns: [(Int, Int, Int)] = []   // line after column `col`, rows start..<start+len
        var hRuns: [(Int, Int, Int)] = []   // line below row `row`, cols start..<start+len
        for col in 0..<(n - 1) {
            var row = 0
            while row < n {
                if r[row * n + col] != r[row * n + col + 1] {
                    var e = row; while e + 1 < n && r[(e + 1) * n + col] != r[(e + 1) * n + col + 1] { e += 1 }
                    vRuns.append((col, row, e - row + 1)); row = e + 1
                } else { row += 1 }
            }
        }
        for row in 0..<(n - 1) {
            var col = 0
            while col < n {
                if r[row * n + col] != r[(row + 1) * n + col] {
                    var e = col; while e + 1 < n && r[row * n + e + 1] != r[(row + 1) * n + e + 1] { e += 1 }
                    hRuns.append((row, col, e - col + 1)); col = e + 1
                } else { col += 1 }
            }
        }
        let t = max(5, cell * 0.15)
        // Post caps where boards turn or meet (not on straight runs), so corners never show a seam.
        func vSeg(_ col: Int, _ row: Int) -> Bool { row >= 0 && row < n && r[row * n + col] != r[row * n + col + 1] }
        func hSeg(_ row: Int, _ col: Int) -> Bool { col >= 0 && col < n && r[row * n + col] != r[(row + 1) * n + col] }
        var posts: [(Int, Int)] = []
        for row in 0..<(n - 1) { for col in 0..<(n - 1) {
            let up = vSeg(col, row), down = vSeg(col, row + 1), left = hSeg(row, col), right = hSeg(row, col + 1)
            let count = [up, down, left, right].filter { $0 }.count
            if count >= 3 || (count == 2 && !(up && down) && !(left && right)) { posts.append((col + 1, row + 1)) }
        } }
        let ps = t * 1.6
        // Keep the board ends along the run's length only (the thickness is drawn much smaller than the art).
        let capH = EdgeInsets(top: 0, leading: 30, bottom: 0, trailing: 30)
        let capV = EdgeInsets(top: 30, leading: 0, bottom: 30, trailing: 0)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(hRuns.enumerated()), id: \.offset) { _, e in
                let len = CGFloat(e.2) * cell + t
                Art.image("edging_1").resizable(capInsets: capH).frame(width: len, height: t)
                    .offset(x: CGFloat(e.1) * cell - t / 2, y: CGFloat(e.0 + 1) * cell - t / 2)
            }
            ForEach(Array(vRuns.enumerated()), id: \.offset) { _, e in
                let len = CGFloat(e.2) * cell + t
                Art.image("edging_0").resizable(capInsets: capV).frame(width: t, height: len)
                    .offset(x: CGFloat(e.0 + 1) * cell - t / 2, y: CGFloat(e.1) * cell - t / 2)
            }
            ForEach(Array(posts.enumerated()), id: \.offset) { _, p in
                Art.image("edging_post").resizable().frame(width: ps, height: ps)
                    .offset(x: CGFloat(p.0) * cell - ps / 2, y: CGFloat(p.1) * cell - ps / 2)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
    }
}

private struct CellContent: View {
    @ObservedObject var model: GameModel
    let c: Int
    let cell: CGFloat

    var body: some View {
        let mark = model.state.marks[c]
        let isStone = model.puzzle.stones.contains(c)
        let isGiven = model.puzzle.givens.contains(c)
        let bad = model.conflicts.contains(c)
        ZStack {
            if isStone {
                Art.image("t_stone").resizable().scaledToFit().padding(cell * 0.06)
            } else if model.bloomed.contains(c) {
                Art.image("flower_\(model.bed(of: c).flower)_bloom").resizable().scaledToFit()
                    .padding(cell * 0.02).scaleEffect(1.12).offset(y: -cell * 0.08)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if model.budded.contains(c) {
                Art.image("flower_\(model.bed(of: c).flower)_bud").resizable().scaledToFit()
                    .padding(cell * 0.06).offset(y: -cell * 0.04)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if mark == .sprout {
                ZStack {
                    if isGiven {
                        Art.image("t_golden_sprout").resizable().scaledToFit().padding(cell * 0.1)
                    } else {
                        Art.image(bad ? "sprout_wilted" : "sprout").resizable().scaledToFit().padding(cell * 0.1)
                    }
                }
                .transition(.scale(scale: 0.3, anchor: .bottom).combined(with: .opacity))
            } else if mark == .pebble {
                Art.image("pebble").resizable().scaledToFit().padding(cell * 0.3)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .modifier(Shake(amount: model.shakeCell == c ? 1 : 0))
        .animation(.linear(duration: 0.4), value: model.shakeCell == c)
        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: mark)
        .animation(.easeInOut(duration: 0.25), value: bad)
        .allowsHitTesting(false)
    }
}

struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat { get { amount } set { amount = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(amount * .pi * 6) * 5, y: 0))
    }
}


/// Soft ring that spreads from a tapped cell.
private struct RippleView: View {
    let size: CGFloat
    @State private var go = false
    var body: some View {
        Circle()
            .stroke(Color.white.opacity(go ? 0 : 0.7), lineWidth: go ? 1 : size * 0.08)
            .frame(width: size * 0.5, height: size * 0.5)
            .scaleEffect(go ? 1.9 : 0.6)
            .frame(width: size, height: size)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.45)) { go = true } }
    }
}

/// A few painted petals that fly out when a flower opens.
private struct PetalBurst: View {
    let size: CGFloat
    @State private var go = false
    private static let names = ["fx_petal_pink", "fx_petal_yellow", "fx_petal_white", "fx_petal_lilac", "fx_leaf_1"]
    var body: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { i in
                let a = Double(i) / 6 * 2 * .pi + 0.4
                Art.image(Self.names[i % Self.names.count]).resizable().scaledToFit()
                    .frame(width: size * 0.26, height: size * 0.26)
                    .rotationEffect(.degrees(go ? Double(i) * 70 + 120 : 0))
                    .offset(x: go ? cos(a) * size * 0.75 : 0, y: go ? sin(a) * size * 0.75 + size * 0.2 : 0)
                    .opacity(go ? 0 : 1)
                    .scaleEffect(go ? 0.7 : 1)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 1.0)) { go = true } }
    }
}
