import SwiftUI
import Combine
import UIKit
import BloomCore

/// The garden board: beds, wooden edging between beds, sprouts, pebbles, flowers and glows.
struct BoardView: View {
    @ObservedObject var model: GameModel
    let side: CGFloat
    @State private var dragCells: [Int] = []
    @State private var dragStart: Int? = nil
    @GestureState private var touching = false   // falls back to false also when the system cancels the gesture
    @State private var ripples: [Ripple] = []
    @State private var bursts: [Burst] = []
    @State private var seenBloom: Set<Int> = []
    struct Ripple: Identifiable { let id = UUID(); let c: Int }
    struct Burst: Identifiable { let id = UUID(); let c: Int }

    var cell: CGFloat { side / CGFloat(model.size) }

    var body: some View {
        let n = model.size
        let _ = Diag.body("B")
        ZStack(alignment: .topLeading) {
            // The board itself never changes during a level: drawn once as one flattened layer,
            // so a tap re-renders only the cells' content, not 4 layers × n² clipped tiles.
            BoardBase(n: n, cell: cell, regions: model.puzzle.regions,
                      beds: (0..<(n * n)).map { model.bed(of: $0).bed })
                .equatable()
            // Glows under content
            ForEach(0..<(n * n), id: \.self) { c in glow(c).offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell) }
            FlashGlows(flash: model.flash, n: n, cell: cell,
                       skip: model.hintCells.union(model.conflicts.filter { model.state.marks[$0] == .sprout }))
            // Cell content
            ForEach(0..<(n * n), id: \.self) { c in
                CellContent(c: c, cell: cell, mark: model.state.marks[c],
                            isStone: model.puzzle.stones.contains(c), isGiven: model.puzzle.givens.contains(c),
                            bad: model.conflicts.contains(c), bloomed: model.bloomed.contains(c),
                            budded: model.budded.contains(c), shaking: model.shakeCell == c,
                            flower: model.bed(of: c).flower)
                    .equatable()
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
            // Little puff of soil where a flower is planted.
            PuffLayer(model: model, n: n, cell: cell)
            // A finished bed or line: a shine runs across it with a few glints.
            // One band of light under one mask for the whole line (round 6: a sweep per cell cost up to
            // 3n clipped gradients and broke into steps at cell borders).
            SweepLayer(flash: model.flash, n: n, cell: cell)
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
        // A banner or the app switcher can cancel a stroke without `onEnded`: close it here, or the next
        // tap is swallowed and the next stroke glues every move since into one undo step.
        .onChange(of: touching) { on in
            guard !on else { return }
            DispatchQueue.main.async {
                guard !touching, dragStart != nil || !dragCells.isEmpty else { return }
                if !dragCells.isEmpty { model.endStroke() }
                dragCells = []; dragStart = nil
            }
        }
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
            .updating($touching) { _, on, _ in on = true }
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
                if !dragCells.isEmpty { model.endStroke() }
                dragCells = []
                dragStart = nil
            }
    }

    @ViewBuilder private func glow(_ c: Int) -> some View {
        let color: Color? = {
            if model.hintCells.contains(c) { return Color(red: 1.0, green: 0.82, blue: 0.3) }
            if model.conflicts.contains(c) && model.state.marks[c] == .sprout { return Color(red: 0.95, green: 0.35, blue: 0.3) }
            if model.hintUnits.contains(c) { return Color(red: 1.0, green: 0.92, blue: 0.6) }
            return nil
        }()
        if let color {
            RoundedRectangle(cornerRadius: cell * 0.18)
                .fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.35)], center: .center, startRadius: 0, endRadius: cell * 0.7))
                // The pale wash alone vanished on the yellow, cream and peach beds: a warm rim keeps it readable.
                .overlay(RoundedRectangle(cornerRadius: cell * 0.18).strokeBorder(Color(red: 0.62, green: 0.36, blue: 0.08).opacity(0.6), lineWidth: max(1.5, cell * 0.045)))
                .frame(width: cell * 0.92, height: cell * 0.92)
                .offset(x: cell * 0.04, y: cell * 0.04)
                .transition(.opacity)
        }
    }
}

/// One cell's piece of a bed: sides on a bed border are pulled in by `gap`; a corner with both sides on
/// the border is rounded by `radius`; an inner corner gets a rounded notch of `gap`, so the wooden groove
/// turns smoothly. Corners are quadratic curves (no arc direction pitfalls in flipped coordinates).
struct BedCellShape: Shape {
    struct Edges: Equatable {
        var top, right, bottom, left: Bool
        var notchTL, notchTR, notchBR, notchBL: Bool
    }
    let edges: Edges
    let gap: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let e = edges
        let x0 = rect.minX + (e.left ? gap : 0), x1 = rect.maxX - (e.right ? gap : 0)
        let y0 = rect.minY + (e.top ? gap : 0), y1 = rect.maxY - (e.bottom ? gap : 0)
        let rad = min(radius, (x1 - x0) / 2, (y1 - y0) / 2)
        // corners clockwise: point, incoming dir, outgoing dir, convex?, notch?
        let cs: [(CGPoint, CGVector, CGVector, Bool, Bool)] = [
            (CGPoint(x: x0, y: y0), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0), e.top && e.left, e.notchTL),
            (CGPoint(x: x1, y: y0), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), e.top && e.right, e.notchTR),
            (CGPoint(x: x1, y: y1), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), e.bottom && e.right, e.notchBR),
            (CGPoint(x: x0, y: y1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), e.bottom && e.left, e.notchBL),
        ]
        var p = Path()
        for (i, c) in cs.enumerated() {
            let (pt, din, dout, convex, notch) = c
            let k: CGFloat = convex ? rad : (notch ? gap : 0)
            let a = CGPoint(x: pt.x - din.dx * k, y: pt.y - din.dy * k)
            let b = CGPoint(x: pt.x + dout.dx * k, y: pt.y + dout.dy * k)
            if i == 0 { p.move(to: a) } else { p.addLine(to: a) }
            if convex {
                p.addQuadCurve(to: b, control: pt)
            } else if notch {
                p.addQuadCurve(to: b, control: CGPoint(x: a.x + dout.dx * k, y: a.y + dout.dy * k))
            }
        }
        p.closeSubpath()
        return p
    }
}

/// One cell's plant or pebble. Plain values in, so SwiftUI skips every cell a move didn't touch.
private struct CellContent: View, Equatable {
    let c: Int
    let cell: CGFloat
    let mark: Mark
    let isStone: Bool
    let isGiven: Bool
    let bad: Bool
    let bloomed: Bool
    let budded: Bool
    let shaking: Bool
    let flower: String

    var body: some View {
        ZStack {
            if isStone {
                Art.image("t_stone").resizable().scaledToFit().padding(cell * 0.06)
            } else if bloomed {
                Art.image("flower_\(flower)_bloom").resizable().scaledToFit()
                    .padding(cell * 0.02).scaleEffect(1.12).offset(y: -cell * 0.08)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if budded {
                Art.image("flower_\(flower)_bud").resizable().scaledToFit()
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
                            Art.image("flower_\(flower)_bud").resizable().scaledToFit()
                                .padding(cell * 0.06).offset(y: -cell * 0.04)
                        }
                    }
                }
                .transition(.scale(scale: 0.3, anchor: .bottom).combined(with: .opacity))
            } else if mark == .pebble {
                PebbleCluster(seed: c, cell: cell)
                    // Pebbles drop in from a little above and bounce (spring below).
                    .transition(.asymmetric(insertion: .offset(y: -cell * 0.22).combined(with: .scale(scale: 0.8)).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
        // Reduce Motion: the red glow alone says "wrong", nothing jerks.
        .modifier(Shake(amount: shaking && !UIAccessibility.isReduceMotionEnabled ? 1 : 0))
        .animation(.linear(duration: 0.4), value: shaking)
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

/// A few painted petals that fly out when a flower opens (also the confetti of a seed reveal).
struct PetalBurst: View {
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


/// "Nothing grows here" mark: 1-3 pebbles of different sizes, turned and placed differently in each
/// cell (fixed per cell, so they never jump), like the loose pebbles on the reference board.
private struct PebbleCluster: View {
    let seed: Int
    let cell: CGFloat
    // (x, y, size) in cell units around the centre; one layout per variant
    private static let layouts: [[(CGFloat, CGFloat, CGFloat)]] = [
        [(0, 0.02, 0.35)],
        [(-0.08, -0.04, 0.30), (0.14, 0.11, 0.17)],
        [(0.06, -0.07, 0.28), (-0.15, 0.10, 0.16), (0.16, 0.14, 0.13)],
        [(-0.05, 0.05, 0.32), (0.16, -0.12, 0.15)],
        [(0.02, -0.02, 0.25), (-0.13, -0.15, 0.14), (0.14, 0.15, 0.17)],
        [(0.04, 0.03, 0.31)],
    ]
    var body: some View {
        let h = (seed &* 2654435761) & 0x7fffffff
        let layout = Self.layouts[h % Self.layouts.count]
        ZStack {
            ForEach(Array(layout.enumerated()), id: \.offset) { i, p in
                let k = (h >> (4 + i * 5)) & 31
                // 8 different painted pebbles (prompt 298); light comes from the top, so only small turns
                let name = "pebble_\((h / 7 + i * 3) % 8)"
                // The shadow is a dark copy set a little lower: no blur pass per pebble.
                ZStack {
                    Art.image(name).renderingMode(.template).resizable().scaledToFit()
                        .foregroundColor(.black.opacity(0.28)).offset(y: cell * 0.02)
                    Art.image(name).resizable().scaledToFit()
                }
                    .frame(width: cell * p.2, height: cell * p.2)
                    .rotationEffect(.degrees(Double(k) * 1.6 - 25))
                    .offset(x: p.0 * cell, y: p.1 * cell)
            }
        }
        .frame(width: cell, height: cell)
    }
}


/// Its own little view with its own state: a puff never re-renders the board (model is not observed).
private struct PuffLayer: View {
    let model: GameModel
    let n: Int
    let cell: CGFloat
    @State private var puffs: [BoardView.Burst] = []
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(puffs) { b in
                SoilPuff(size: cell).offset(x: CGFloat(b.c % n) * cell, y: CGFloat(b.c / n) * cell)
            }
        }
        .frame(width: cell * CGFloat(n), height: cell * CGFloat(n), alignment: .topLeading)
        .allowsHitTesting(false)
        .onReceive(model.planted) { c in
            guard Juice.on, model.state.marks[c] == .sprout, !model.state.solved else { return }
            let p = BoardView.Burst(c: c); puffs.append(p)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { puffs.removeAll { $0.id == p.id } }
        }
    }
}

/// Small clods of soil that pop out of a cell when a flower is planted (0.45 s, then removed).
private struct SoilPuff: View {
    let size: CGFloat
    @State private var go = false
    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { i in
                let a = Double.pi * (1.1 + Double(i) * 0.2)          // fan upwards
                Circle()
                    .fill(Color(red: 0.45, green: 0.3, blue: 0.18).opacity(0.85))
                    .frame(width: size * (i % 2 == 0 ? 0.09 : 0.07), height: size * (i % 2 == 0 ? 0.09 : 0.07))
                    .offset(x: go ? cos(a) * size * 0.38 : 0, y: (go ? sin(a) * size * 0.3 : 0) + size * 0.22)
                    .opacity(go ? 0 : 1)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { go = true } }
    }
}

/// A soft band of light that runs once across a finished bed or line, with three glints.
/// Green glow on the cells of a finished bed or line. Watches only the flash, so its two changes per
/// correct flower redraw this layer and nothing else.
private struct FlashGlows: View {
    @ObservedObject var flash: FlashBox
    let n: Int
    let cell: CGFloat
    let skip: Set<Int>
    var body: some View {
        let color = Color(red: 0.55, green: 0.9, blue: 0.45)
        ZStack(alignment: .topLeading) {
            ForEach(flash.cells.subtracting(skip).sorted(), id: \.self) { c in
                RoundedRectangle(cornerRadius: cell * 0.18)
                    .fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.35)], center: .center, startRadius: 0, endRadius: cell * 0.7))
                    .frame(width: cell * 0.92, height: cell * 0.92)
                    .offset(x: CGFloat(c % n) * cell + cell * 0.04, y: CGFloat(c / n) * cell + cell * 0.04)
                    .transition(.opacity)
            }
        }
        .frame(width: CGFloat(n) * cell, height: CGFloat(n) * cell, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// The shine that runs across a finished bed or line (not with Reduce Motion: the green glow stays).
private struct SweepLayer: View {
    @ObservedObject var flash: FlashBox
    let n: Int
    let cell: CGFloat
    var body: some View {
        if Juice.on, !flash.cells.isEmpty, !UIAccessibility.isReduceMotionEnabled {
            UnitSweep(cells: flash.cells.sorted(), n: n, cell: cell).id(flash.cells)
        }
    }
}

private struct UnitSweep: View {
    let cells: [Int]
    let n: Int
    let cell: CGFloat
    @State private var go = false
    var body: some View {
        let xs = cells.map { $0 % n }, ys = cells.map { $0 / n }
        let x0 = CGFloat(xs.min() ?? 0) * cell, y0 = CGFloat(ys.min() ?? 0) * cell
        let w = CGFloat((xs.max() ?? 0) + 1) * cell - x0, h = CGFloat((ys.max() ?? 0) + 1) * cell - y0
        let glints = cells.isEmpty ? [] : [cells[0], cells[cells.count / 2], cells[cells.count - 1]]
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: cell * 0.8, height: h * 1.3 + cell)
                .rotationEffect(.degrees(20))
                .position(x: go ? w + cell : -cell, y: h / 2)
                .frame(width: w, height: h)
                .mask(alignment: .topLeading) {
                    Path { p in
                        for c in cells {
                            p.addRoundedRect(in: CGRect(x: CGFloat(c % n) * cell - x0 + cell * 0.05, y: CGFloat(c / n) * cell - y0 + cell * 0.05,
                                                        width: cell * 0.9, height: cell * 0.9),
                                             cornerSize: CGSize(width: cell * 0.16, height: cell * 0.16))
                        }
                    }
                    .frame(width: w, height: h)
                }
            ForEach(Array(Set(glints)), id: \.self) { c in
                Circle().fill(.white)
                    .frame(width: cell * 0.1, height: cell * 0.1)
                    .scaleEffect(go ? 1.4 : 0.1)
                    .opacity(go ? 0 : 1)
                    .position(x: (CGFloat(c % n) + 0.72) * cell - x0, y: (CGFloat(c / n) + 0.3) * cell - y0)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .offset(x: x0, y: y0)
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 0.6)) { go = true } }
    }
}


/// Wood, bed lips, soil tiles and rail ridges: everything on the board that a move never changes.
private struct BoardBase: View, Equatable {
    let n: Int
    let cell: CGFloat
    let regions: [Int]
    let beds: [String]
    var side: CGFloat { cell * CGFloat(n) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Wooden base: shows as grooves between beds and runs straight into the tray
            Art.image("wood_groove").resizable(resizingMode: .tile)
                .frame(width: side, height: side)
            // Beds: soil tiles clipped to one rounded bed shape (inset at bed borders, rounded outer
            // corners, small rounded notch at inner corners), so each bed reads as one raised bed.
            // dark wooden lip around every bed (the inner half is hidden under the soil)
            ForEach(0..<(n * n), id: \.self) { c in
                BedCellShape(edges: bedEdges(c), gap: cell * 0.08, radius: cell * 0.16)
                    .stroke(Color(red: 0.36, green: 0.21, blue: 0.1).opacity(0.85), lineWidth: max(2, cell * 0.056))
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell)
            }
            ZStack(alignment: .topLeading) {
                ForEach(0..<(n * n), id: \.self) { c in
                    // the tile is drawn a bit larger so its wavy painted edge is cut off: soil fills the cell
                    ZStack {
                        Art.image(beds[c]).resizable()
                            .frame(width: cell * 1.14, height: cell * 1.14)
                        // the whole tile on top, so every cell keeps its own soft rounded edge
                        Art.image(beds[c]).resizable()
                            .frame(width: cell * 0.97, height: cell * 0.97)
                    }
                        .frame(width: cell, height: cell)
                        .clipShape(BedCellShape(edges: bedEdges(c), gap: cell * 0.08, radius: cell * 0.16))
                        .offset(x: CGFloat(c % n) * cell, y: CGFloat(c / n) * cell)
                }
            }
            // soft light ridge along the middle of each wooden rail between beds
            Path { p in
                let r = regions
                for y in 0..<n { for x in 0..<n {
                    let c = y * n + x
                    if x + 1 < n, r[c] != r[c + 1] {
                        p.move(to: CGPoint(x: CGFloat(x + 1) * cell, y: CGFloat(y) * cell))
                        p.addLine(to: CGPoint(x: CGFloat(x + 1) * cell, y: CGFloat(y + 1) * cell))
                    }
                    if y + 1 < n, r[c] != r[c + n] {
                        p.move(to: CGPoint(x: CGFloat(x) * cell, y: CGFloat(y + 1) * cell))
                        p.addLine(to: CGPoint(x: CGFloat(x + 1) * cell, y: CGFloat(y + 1) * cell))
                    }
                } }
            }
            .stroke(Color(red: 1.0, green: 0.9, blue: 0.7).opacity(0.6), style: StrokeStyle(lineWidth: max(1, cell * 0.025), lineCap: .round))
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .drawingGroup()
    }

    private func bedEdges(_ c: Int) -> BedCellShape.Edges {
        let r = regions
        let x = c % n, y = c / n
        func same(_ dx: Int, _ dy: Int) -> Bool {
            let xx = x + dx, yy = y + dy
            return xx >= 0 && xx < n && yy >= 0 && yy < n && r[yy * n + xx] == r[c]
        }
        let t = !same(0, -1), rr = !same(1, 0), b = !same(0, 1), l = !same(-1, 0)
        return .init(top: t, right: rr, bottom: b, left: l,
                     notchTL: !t && !l && !same(-1, -1), notchTR: !t && !rr && !same(1, -1),
                     notchBR: !b && !rr && !same(1, 1), notchBL: !b && !l && !same(-1, 1))
    }
}
