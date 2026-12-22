import SwiftUI

/// One collectible card: painted picture in a rarity frame, or the card back when missing.
struct CardView: View {
    let id: String
    let owned: Bool
    var rarity: Rarity = .common
    var count = 1
    var body: some View {
        ZStack {
            if owned {
                Art.image(id).resizable().scaledToFill().padding(7).clipped()
                Art.image(rarity.frame).resizable()
                Art.image(rarity.leaf).resizable().scaledToFit().frame(width: 22).position(x: 16, y: 16)
                // Flower name on the frame's ribbon, only where it fits at 12 pt or more
                // (the big zoomed card, seed reveal). Small grid cards show the name when tapped.
                GeometryReader { g in
                    if g.size.width >= 150 {
                        let font = g.size.width * 0.12
                        Text(L10n.raw(id))
                            .font(.nunito(font))
                            .foregroundColor(Color(red: 0.36, green: 0.22, blue: 0.12))
                            .lineLimit(1).minimumScaleFactor(12 / font)
                            .frame(width: g.size.width * 0.66)
                            .position(x: g.size.width / 2, y: g.size.height * 0.875)
                    }
                }
            } else {
                Art.image("card_back").resizable().saturation(0.2).opacity(0.75)
            }
        }
        .aspectRatio(0.72, contentMode: .fit)
        .overlay(alignment: .bottomTrailing) {
            if owned && count > 1 {
                Text("×\(count)").font(.nunito(12)).foregroundColor(.white)
                    .padding(.horizontal, 5).background(Capsule().fill(Color.black.opacity(0.45))).offset(x: -4, y: -4)
            }
        }
    }
}

/// Six albums of nine cards. One album per page (no scrolling), arrows to flip.
struct AlbumScreen: View {
    @EnvironmentObject var progress: Progress
    let onClose: () -> Void
    @State private var page = 0
    @State private var zoom: Card? = nil

    var body: some View {
        let album = Meta.albums[page]
        let cards = Meta.cards.filter { $0.album == album }
        let have = cards.filter { (progress.d.cards[$0.id] ?? 0) > 0 }.count
        Popup(title: L10n.albumName(album), width: 350, onClose: onClose) {
            HStack(spacing: 6) {
                Art.image("bar_bg").resizable().frame(width: 200, height: 22)
                    .overlay(alignment: .leading) {
                        Art.image("bar_green").resizable().frame(width: max(18, 196 * CGFloat(have) / 9), height: 16).padding(.leading, 2)
                    }
                InkText(text: "\(have)/9", size: 16)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 8), count: 3), spacing: 8) {
                ForEach(cards) { c in
                    let n = progress.d.cards[c.id] ?? 0
                    CardView(id: c.id, owned: n > 0, rarity: c.rarity, count: n).frame(width: 92)
                        .onTapGesture { if n > 0 { withAnimation(.spring()) { zoom = c } } }
                }
            }
            if have == 9 {
                InkText(text: L10n.t(.albumDone), size: 14)
            } else {
                HStack(spacing: 4) {
                    InkText(text: L10n.t(.albumPrize), size: 13)
                    Art.image("cur_coin").resizable().frame(width: 22, height: 22)
                    InkText(text: "\(Meta.albumPrize(album))", size: 15)
                }
            }
            HStack {
                arrow(-1).opacity(page > 0 ? 1 : 0.3)
                Spacer()
                HStack(spacing: 6) { ForEach(0..<Meta.albums.count, id: \.self) { i in Circle().fill(i == page ? Color(red: 0.45, green: 0.7, blue: 0.3) : Color.black.opacity(0.2)).frame(width: 9, height: 9) } }
                Spacer()
                arrow(1).opacity(page < Meta.albums.count - 1 ? 1 : 0.3)
            }
            .frame(width: 290)
        }
        .overlay {
            if let z = zoom {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    CardView(id: z.id, owned: true, rarity: z.rarity).frame(width: 250)
                }
                .onTapGesture { withAnimation { zoom = nil } }
                .transition(.opacity)
            }
        }
        .onAppear { claimAlbums() }
    }

    private func arrow(_ d: Int) -> some View {
        Button {
            let n = page + d
            guard Meta.albums.indices.contains(n) else { return }
            Sound.play(.card_flip)
            withAnimation(.easeInOut(duration: 0.2)) { page = n }
        } label: {
            Art.image("btn_back").resizable().frame(width: 46, height: 46).scaleEffect(x: d > 0 ? -1 : 1, y: 1)
        }
        .buttonStyle(Squish())
    }

    /// Completed albums pay out once.
    private func claimAlbums() {
        for a in Meta.albums where Meta.albumComplete(a, progress.d) {
            let k = "album_done_\(a)"
            if !progress.d.flags.contains(k) {
                progress.d.flags.insert(k)
                progress.d.coins += Meta.albumPrize(a)
                Sound.play(.fanfare)
                Analytics.log("album_complete", ["album": a])
            }
        }
    }
}
