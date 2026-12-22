import StoreKit
import SwiftUI
import BloomCore

/// StoreKit 2. Product ids are created in App Store Connect from tools/ci/store_catalog.json.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let prefix = "com.dawnwell.bloomplot."

    struct Pack { let id: String; let coins: Int; let dew: Int; let seeds: Int; let boosters: Int; let icon: String; let fallback: String }
    nonisolated static let packs: [Pack] = [
        Pack(id: "starter", coins: 1500, dew: 40, seeds: 0, boosters: 3, icon: "shop_bundle", fallback: "$1.99"),
        Pack(id: "coins_s", coins: 600, dew: 0, seeds: 0, boosters: 0, icon: "shop_coins_1", fallback: "$0.99"),
        Pack(id: "coins_m", coins: 3500, dew: 0, seeds: 0, boosters: 0, icon: "shop_coins_3", fallback: "$4.99"),
        Pack(id: "coins_l", coins: 8000, dew: 0, seeds: 0, boosters: 0, icon: "shop_coins_5", fallback: "$9.99"),
        Pack(id: "dew_s", coins: 0, dew: 40, seeds: 0, boosters: 0, icon: "shop_dew_1", fallback: "$1.99"),
        Pack(id: "dew_m", coins: 0, dew: 120, seeds: 0, boosters: 0, icon: "shop_dew_3", fallback: "$4.99"),
        Pack(id: "dew_l", coins: 0, dew: 600, seeds: 0, boosters: 0, icon: "shop_dew_5", fallback: "$19.99"),
    ]

    @Published private(set) var products: [String: Product] = [:]
    @Published var busy = false
    @Published var message: String? = nil
    private var updates: Task<Void, Never>?
    private var granted = false

    private init() {
        updates = Task { [weak self] in
            for await r in StoreKit.Transaction.updates { await self?.handle(r) }
        }
        Task { await load() }
    }

    func load() async {
        guard !Launch.isScreenshot else { return }
        Diag.mark("skLoad")
        let ids = Store.packs.map { Store.prefix + $0.id }
        if let ps = try? await Product.products(for: ids) {
            products = Dictionary(uniqueKeysWithValues: ps.map { ($0.id.replacingOccurrences(of: Store.prefix, with: ""), $0) })
        }
    }

    /// Contents of a pack. A repeat starter purchase still delivers everything.
    nonisolated static func add(_ p: Pack, to d: inout PlayerData) {
        if p.id == "starter" { d.starterBought = true }
        d.coins += p.coins; d.dew += p.dew; d.seeds += p.seeds
        for b in ["hint", "automark", "magic"] { d.boosters[b, default: 0] += p.boosters }
    }

    /// Called at launch so interrupted / Ask-to-Buy purchases are delivered right away.
    func start() { if products.isEmpty { Task { await load() } } }

    /// Real App Store price. Until products load (offline) the button shows no price: never a fake "$" one.
    /// Screenshots use the US fallback prices.
    func price(_ id: String) -> String {
        if let p = products[id] { return p.displayPrice }
        return Launch.isScreenshot ? (Store.packs.first { $0.id == id }?.fallback ?? "") : "—"
    }

    func buy(_ id: String) async {
        guard !busy else { return }   // a second tap while the sheet is opening buys nothing
        busy = true; defer { busy = false }
        if products[id] == nil { await load() }   // first open was offline: try again
        guard let p = products[id] else { message = L10n.t(.storeUnavailable); return }
        Analytics.log("iap_start", ["id": id])
        do {
            let r = try await p.purchase()
            switch r {
            case .success(let v): await handle(v)
            case .pending: message = L10n.t(.purchasePending)   // Ask to Buy / bank check: delivered later via Transaction.updates
            default: break
            }
        } catch { message = L10n.t(.storeUnavailable) }
    }

    func restore() async {
        busy = true; defer { busy = false }
        message = nil
        try? await AppStore.sync()
        granted = false
        for await r in StoreKit.Transaction.currentEntitlements { await handle(r, restoring: true) }
        // All products are consumables: progress itself is restored by iCloud, so usually nothing new arrives.
        message = granted ? L10n.t(.restored) : L10n.t(.restoredNone)
    }

    private func handle(_ r: VerificationResult<StoreKit.Transaction>, restoring: Bool = false) async {
        guard case .verified(let t) = r else { return }
        let id = t.productID.replacingOccurrences(of: Store.prefix, with: "")
        if t.revocationDate == nil, let pack = Store.packs.first(where: { $0.id == id }) {
            let tx = String(t.id)
            let pr = Progress.shared
            if pr.d.paidTx[tx] == nil && !UserDefaults.standard.bool(forKey: "tx_\(tx)") {
                if !(restoring && id != "starter") { grant(pack) }
                pr.d.paidTx[tx] = id
                UserDefaults.standard.set(true, forKey: "tx_\(tx)")
                await pr.saved()   // persist before finishing the transaction (never a blocking wait on the main thread)
                // The transaction carries what was paid (iOS 17+); the loaded product is the fallback.
                let price = products[id]
                var value = NSDecimalNumber(decimal: price?.price ?? 0).doubleValue
                var currency = price?.priceFormatStyle.currencyCode ?? ""
                if #available(iOS 17.0, *), let paid = t.price {
                    value = NSDecimalNumber(decimal: paid).doubleValue
                    if let c = t.currency?.identifier { currency = c }
                }
                if !restoring { Analytics.log("purchase", ["id": id, "value": value, "currency": currency]) }
            }
        }
        await t.finish()
    }

    private func grant(_ p: Pack) {
        Store.add(p, to: &Progress.shared.d)
        granted = true
        Sound.play(.coin)
        message = L10n.t(.thanks)
    }
}

/// Shop: one page, no scrolling. Starter bundle, boosters for coins, coin and dew packs, free ad coins.
struct ShopScreen: View {
    @EnvironmentObject var progress: Progress
    @ObservedObject var store = Store.shared
    @ObservedObject var ads = Ads.shared
    let onClose: () -> Void

    static var boosterPrices: [(String, Int)] {
        [("hint", RC.int("price_hint", min: 10, max: 5000)), ("automark", RC.int("price_automark", min: 10, max: 5000)),
         ("magic", RC.int("price_magic", min: 10, max: 5000))]
    }
    static let magicDew = 15

    var body: some View {
        Popup(title: L10n.t(.shop), width: 356, onClose: onClose) {
            if !progress.d.starterBought {
                StarterOfferRow()
            }
            HStack(spacing: 8) {
                ForEach(Self.boosterPrices, id: \.0) { b in
                    VStack(spacing: 2) {
                        Art.image(Boosters.icon(b.0)).resizable().scaledToFit().frame(width: 52, height: 52)
                            .overlay(alignment: .bottomTrailing) { OutlinedText(text: "×3", size: 14) }
                        Button { buyBooster(b.0, b.1) } label: {
                            HStack(spacing: 2) { Art.image("cur_coin").resizable().frame(width: 18, height: 18); OutlinedText(text: "\(b.1 * 3)", size: 14) }
                                .frame(width: 90, height: 34).background(Art.chip(progress.d.coins >= b.1 * 3 ? "btn_green" : "btn_grey", height: 34))
                        }.buttonStyle(Squish())
                    }
                }
            }
            HStack(spacing: 8) { ForEach(Store.packs[1...3], id: \.id) { packTile($0) } }
            HStack(spacing: 8) { ForEach(Store.packs[4...6], id: \.id) { packTile($0) } }
            HStack(spacing: 10) {
                PillButton(bg: "btn_blue", text: "+\(RC.int("shop_ad_coins", max: 1000))", icon: "ic_video", height: 50, width: 150, size: 18, disabled: !ads.canReward("shop_coins")) {
                    ads.showRewarded(place: "shop_coins") { progress.d.coins += RC.int("shop_ad_coins", max: 1000) }
                }
                // Dew buys the strongest booster. Seeds are never sold (no paid random rewards).
                // Price inside the button: magic can ×3 for 15 dew.
                let canDew = progress.d.dew >= Self.magicDew
                Button {
                    guard canDew else { Sound.play(.fail); return }
                    progress.d.dew -= Self.magicDew; progress.d.boosters["magic", default: 0] += 3; Sound.play(.coin)
                    Analytics.log("spend_dew", ["item": "magic3", "dew": Self.magicDew])
                } label: {
                    HStack(spacing: 4) {
                        Art.image("b_magic_can").resizable().scaledToFit().frame(height: 30)
                        OutlinedText(text: "×3", size: 16).fixedSize()
                        Art.image("cur_dew").resizable().scaledToFit().frame(height: 20)
                        OutlinedText(text: "\(Self.magicDew)", size: 16).fixedSize()
                    }
                    .frame(width: 150, height: 50)
                    .background(Art.image("btn_purple").resizable())
                    .saturation(canDew ? 1 : 0).opacity(canDew ? 1 : 0.75)
                }
                .buttonStyle(Squish())
            }
            if let m = store.message { InkText(text: m, size: 13).onTapGesture { store.message = nil } }
        }
        .overlay { if store.busy { ProgressView().scaleEffect(1.4) } }
    }

    private func buyBooster(_ id: String, _ price: Int) {
        guard progress.d.coins >= price * 3 else { Sound.play(.fail); return }
        progress.d.coins -= price * 3
        progress.d.boosters[id, default: 0] += 3
        Sound.play(.coin)
        Analytics.log("booster_buy", ["id": id])
    }

    private func packTile(_ p: Store.Pack) -> some View {
        Button { Task { await store.buy(p.id) } } label: {
            VStack(spacing: 0) {
                Art.image(p.icon).resizable().scaledToFit().frame(width: 66, height: 56)
                HStack(spacing: 2) {
                    Art.image(p.coins > 0 ? "cur_coin" : "cur_dew").resizable().scaledToFit().frame(width: 16, height: 16)
                    InkText(text: Format.short(max(p.coins, p.dew)), size: 15)
                }
                OutlinedText(text: store.price(p.id), size: 14)
                    .frame(width: 88, height: 30).background(Art.chip("btn_gold", height: 30))
            }
            .frame(width: 100, height: 120)
            .background(Art.image("btn_cream").resizable(capInsets: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)))
        }
        .buttonStyle(Squish())
    }
}

/// The starter bundle as one row. It lives in the shop and also appears at the moments it helps:
/// out of a booster, or short of coins for a golden stage. Gone for good once bought.
struct StarterOfferRow: View {
    @ObservedObject var store = Store.shared
    var place = "shop"
    var body: some View {
        let p = Store.packs[0]
        Button {
            Analytics.log("offer_tap", ["id": p.id, "place": place])
            Task { await store.buy(p.id) }
        } label: {
            HStack(spacing: 8) {
                Art.image(p.icon).resizable().scaledToFit().frame(width: 66, height: 66)
                VStack(alignment: .leading, spacing: 2) {
                    OutlinedText(text: L10n.t(.starter), size: 18, color: Color(red: 1, green: 0.92, blue: 0.55))
                    HStack(spacing: 3) {
                        mini("cur_coin", p.coins); mini("cur_dew", p.dew); if p.seeds > 0 { mini("mystery_seed_closed", p.seeds) }
                        // All three boosters, ×3 each (not one hint icon).
                        mini("b_hint", p.boosters); mini("b_automark", p.boosters); mini("b_magic_can", p.boosters)
                    }
                }
                Spacer(minLength: 0)
                ZStack {
                    if store.busy { ProgressView().tint(.white) }
                    else { OutlinedText(text: store.price(p.id), size: 16) }
                }
                .frame(width: 72, height: 40).background(Art.image("btn_green").resizable())
                .saturation(store.products[p.id] == nil && !Launch.isScreenshot ? 0 : 1)
            }
            .padding(8).frame(maxWidth: 316)
            .background(Art.image("tile_gold").resizable(capInsets: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)))
            .overlay(alignment: .topLeading) { Art.image("ui_ribbon_sale").resizable().frame(width: 46, height: 46).offset(x: -10, y: -12) }
        }
        .buttonStyle(Squish())
        .disabled(store.busy)
        .overlay(alignment: .bottom) {
            // Outside the shop nothing else shows "pending" or "store unavailable".
            if place != "shop", let m = store.message {
                OutlinedText(text: m, size: 12).padding(.horizontal, 12).frame(height: 24)
                    .background(Art.slice("reward_chip", height: 24, capFrac: 0.5)).offset(y: 14)
            }
        }
        .onAppear { if place != "shop" { store.message = nil; store.start(); Analytics.log("offer_show", ["id": p.id, "place": place]) } }
    }
    private func mini(_ icon: String, _ n: Int) -> some View {
        VStack(spacing: 0) { Art.image(icon).resizable().scaledToFit().frame(width: 22, height: 22); Text(Format.short(n)).font(.nunito(12)).foregroundColor(.white).lineLimit(1).fixedSize() }
    }
}
