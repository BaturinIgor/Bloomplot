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
            // Beds: one raised soil tile per cell, with a hair of a gap so cells read like the reference
            ForEach(0..<(n * n), id: \.self) { c in
                Art.image(model.bed(of: c).bed).resizable()
                    .frame(width: cell * 0.97, height: cell * 0.97)
                    .offset(x: CGFloat(c % n) * cell + cell * 0.015, y: CGFloat(c / n) * cell + cell * 0.015)
            }
            // Glows under content
            ForEach(0..<(n * n), id: \.self) { c in glow(c).offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell) }
            // Wooden rims between beds, with a soft shadow on the soil
            edging.shadow(color: .black.opacity(0.28), radius: cell * 0.04, x: 0, y: cell * 0.03)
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
        let t = max(6, cell * 0.2)
        func vSeg(_ col: Int, _ row: Int) -> Bool { row >= 0 && row < n && r[row * n + col] != r[row * n + col + 1] }
        func hSeg(_ row: Int, _ col: Int) -> Bool { col >= 0 && col < n && r[row * n + col] != r[(row + 1) * n + col] }
        // Joints where rims turn or meet: L (base connects left+down), T (base misses up), X. Rotations clockwise.
        var joints: [(Int, Int, String, Double)] = []
        for row in 0..<(n - 1) { for col in 0..<(n - 1) {
            let up = vSeg(col, row), down = vSeg(col, row + 1), left = hSeg(row, col), right = hSeg(row, col + 1)
            let count = [up, down, left, right].filter { $0 }.count
            if count == 4 { joints.append((col + 1, row + 1, "rim_x", 0)) }
            else if count == 3 {
                let rot: Double = !up ? 0 : !right ? 90 : !down ? 180 : 270
                joints.append((col + 1, row + 1, "rim_t", rot))
            } else if count == 2 && !(up && down) && !(left && right) {
                let rot: Double = (left && down) ? 0 : (up && left) ? 90 : (right && up) ? 180 : 270
                joints.append((col + 1, row + 1, "rim_l", rot))
            }
        } }
        let js = t * 1.7
        // rim_h / rim_v are 64 px thick with round 32 px ends; runs stretch only their middle.
        let capH = EdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 32)
        let capV = EdgeInsets(top: 32, leading: 0, bottom: 32, trailing: 0)
        let k = t / 64
        return ZStack(alignment: .topLeading) {
            ForEach(Array(hRuns.enumerated()), id: \.offset) { _, e in
                let len = CGFloat(e.2) * cell + t
                Art.image("rim_h").resizable(capInsets: capH).frame(width: len / k, height: 64).scaleEffect(k, anchor: .topLeading)
                    .frame(width: len, height: t, alignment: .topLeading)
                    .offset(x: CGFloat(e.1) * cell - t / 2, y: CGFloat(e.0 + 1) * cell - t / 2)
            }
            ForEach(Array(vRuns.enumerated()), id: \.offset) { _, e in
                let len = CGFloat(e.2) * cell + t
                Art.image("rim_v").resizable(capInsets: capV).frame(width: 64, height: len / k).scaleEffect(k, anchor: .topLeading)
                    .frame(width: t, height: len, alignment: .topLeading)
                    .offset(x: CGFloat(e.0 + 1) * cell - t / 2, y: CGFloat(e.1) * cell - t / 2)
            }
            ForEach(Array(joints.enumerated()), id: \.offset) { _, j in
                Art.image(j.2).resizable().frame(width: js, height: js).rotationEffect(.degrees(j.3))
                    .offset(x: CGFloat(j.0) * cell - js / 2, y: CGFloat(j.1) * cell - js / 2)
            }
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
                        // The bed's own flower bud, so a planted bed reads at a glance; wilted sprout on a conflict.
                        if bad {
                            Art.image("sprout_wilted").resizable().scaledToFit().padding(cell * 0.1)
                        } else {
                            Art.image("flower_\(model.bed(of: c).flower)_bud").resizable().scaledToFit()
                                .padding(cell * 0.06).offset(y: -cell * 0.04)
                        }
                    }
                }
                .transition(.scale(scale: 0.3, anchor: .bottom).combined(with: .opacity))
            } else if mark == .pebble {
                Art.image("pebble_small").resizable().scaledToFit().padding(cell * 0.33)
                    .offset(x: CGFloat((c * 7) % 5 - 2) * cell * 0.03, y: CGFloat((c * 3) % 5 - 2) * cell * 0.03)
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
