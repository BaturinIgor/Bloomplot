import SwiftUI
import UIKit

/// Sprites live as loose PNGs in the "Sprites" folder of the bundle. Cached after first load.
enum Art {
    /// NSCache: bounded and emptied by iOS under memory pressure (a plain dictionary only ever grew,
    /// so iOS dropped the app from the background sooner).
    private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 160 * 1_048_576; return c }()

    static func ui(_ name: String) -> UIImage? {
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Sprites")
                ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Sprites"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        let cost = img.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(img, forKey: name as NSString, cost: cost)
        return img
    }

    static func image(_ name: String) -> Image {
        if let u = ui(name) { return Image(uiImage: u) }
        return Image(systemName: "questionmark").renderingMode(.template)
    }

    /// Wooden tray around the board as a 9-slice: its 67 px wood is shown `border` points thick
    /// (caps take 140 px so the rounded inner corners stay whole).
    static func frame(border: CGFloat) -> Image {
        guard let src = ui("board_tray"), let cg = src.cgImage else { return Image(systemName: "square") }
        let scale = 67.0 / max(1, border)
        let img = UIImage(cgImage: cg, scale: scale, orientation: .up)
        let cap = 140.0 / scale
        return Image(uiImage: img).resizable(capInsets: EdgeInsets(top: cap, leading: cap, bottom: cap, trailing: cap), resizingMode: .stretch)
    }
}

/// The 10 bed kinds: texture, its flower, and an accent colour for glows and labels.
struct BedKind {
    let bed: String
    let flower: String
    let accent: Color

    static let all: [BedKind] = [
        BedKind(bed: "bed_pink", flower: "rose", accent: Color(red: 0.95, green: 0.55, blue: 0.6)),
        BedKind(bed: "bed_yellow", flower: "sunflower", accent: Color(red: 0.98, green: 0.78, blue: 0.25)),
        BedKind(bed: "bed_blue", flower: "cornflower", accent: Color(red: 0.4, green: 0.55, blue: 0.95)),
        BedKind(bed: "bed_mint", flower: "lily", accent: Color(red: 0.5, green: 0.85, blue: 0.6)),
        BedKind(bed: "bed_lilac", flower: "hyacinth", accent: Color(red: 0.55, green: 0.4, blue: 0.75)),
        BedKind(bed: "bed_peach", flower: "peony", accent: Color(red: 0.98, green: 0.65, blue: 0.5)),
        BedKind(bed: "bed_coral", flower: "poppy", accent: Color(red: 0.9, green: 0.35, blue: 0.3)),
        BedKind(bed: "bed_cream", flower: "daisy", accent: Color(red: 0.98, green: 0.92, blue: 0.75)),
        BedKind(bed: "bed_lavender", flower: "lavender", accent: Color(red: 0.75, green: 0.65, blue: 0.9)),
        BedKind(bed: "bed_teal", flower: "hydrangea", accent: Color(red: 0.25, green: 0.7, blue: 0.72)),
    ]
}

extension Font {
    /// Nunito Black for Latin/Cyrillic/Greek. Scripts Nunito lacks (CJK, Thai, Devanagari, Arabic) get the
    /// system rounded heavy font for the whole string, so one line never mixes two weights.
    static func nunito(_ size: CGFloat) -> Font {
        Font.usesSystemScript ? .system(size: size * 0.95, weight: .heavy, design: .rounded) : .custom("Nunito-Black", size: size)
    }
    static let usesSystemScript: Bool = ["ja", "ko", "zh-Hans", "zh-Hant", "th", "hi", "ar"].contains(L10n.code)
}

/// Warm text with a soft dark outline, readable on any bed or background.
struct OutlinedText: View {
    let text: String
    var size: CGFloat = 20
    var color: Color = .white
    var minScale: CGFloat = 0.6
    var lines = 1
    var body: some View {
        Text(text).font(.nunito(size)).foregroundColor(color)
            .shadow(color: Color(red: 0.3, green: 0.18, blue: 0.08).opacity(0.85), radius: 0, x: 0, y: 2)
            .shadow(color: Color(red: 0.3, green: 0.18, blue: 0.08).opacity(0.5), radius: 2)
            .lineLimit(lines).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: lines > 1)
            .minimumScaleFactor(min(1, max(minScale, 12 / size)))   // never below 12 pt
    }

}

extension Art {
    /// Horizontal 3-slice: the art is drawn exactly `height` points tall and only the flat middle stretches;
    /// the ends (`capFrac` of the art's height each) keep their leaves and rounded shape.
    static func slice(_ name: String, height: CGFloat, capFrac: CGFloat = 0.6) -> Image {
        guard let src = ui(name), let cg = src.cgImage, height > 0 else { return image(name) }
        let scale = CGFloat(cg.height) / height
        let img = UIImage(cgImage: cg, scale: scale, orientation: .up)
        let cap = height * capFrac
        return Image(uiImage: img).resizable(capInsets: EdgeInsets(top: 0, leading: cap, bottom: 0, trailing: cap), resizingMode: .stretch)
    }

    /// New leafy wide buttons replace the old flat ones.
    /// Small price chips on the new wide-button art (round 5: old btn_* pills looked off next to them).
    /// Grey = the gold chip desaturated, so disabled reads clearly without a second picture.
    @ViewBuilder static func chip(_ bg: String, height: CGFloat) -> some View {
        if bg == "btn_grey" { slice("btn_wide_gold", height: height).saturation(0).opacity(0.9) }
        else if let w = wideButton(bg) { slice(w, height: height) }
        else { image(bg).resizable() }
    }

    static func wideButton(_ bg: String) -> String? {
        ["btn_green": "btn_wide_green", "btn_gold": "btn_wide_gold", "btn_blue": "btn_wide_blue", "btn_purple": "btn_wide_purple"][bg]
    }
}
