import SwiftUI

@main
struct BloomplotApp: App {
    @StateObject private var progress = Progress.shared
    init() {
        Analytics.start()
        Analytics.setUser("lang", L10n.code)
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(progress)
                .preferredColorScheme(.light)
                .environment(\.layoutDirection, L10n.direction)
        }
    }
}

/// Saved progress: highest unlocked level and stars per level.
final class Progress: ObservableObject {
    static let shared = Progress()
    @Published var level: Int { didSet { UserDefaults.standard.set(level, forKey: "level") } }
    @Published var stars: [Int: Int] { didSet { save() } }
    @Published var coins: Int { didSet { UserDefaults.standard.set(coins, forKey: "coins") } }

    private init() {
        let d = UserDefaults.standard
        level = max(1, d.integer(forKey: "level"))
        coins = d.object(forKey: "coins") as? Int ?? 200
        if let data = d.data(forKey: "stars"), let s = try? JSONDecoder().decode([Int: Int].self, from: data) { stars = s } else { stars = [:] }
        if let lv = Launch.int("-level") { level = lv }
    }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(stars), forKey: "stars") }
    var totalStars: Int { stars.values.reduce(0, +) }
}

/// Launch arguments used by CI screenshots: -level N, -screen home|game|win, -fill 0..1.
enum Launch {
    static func value(_ key: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: key), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static func int(_ key: String) -> Int? { value(key).flatMap(Int.init) }
    static func double(_ key: String) -> Double? { value(key).flatMap(Double.init) }
}

struct RootView: View {
    @EnvironmentObject var progress: Progress
    @State private var playing: Int? = nil

    var body: some View {
        ZStack {
            if let lv = playing {
                GameScreen(level: lv, onExit: { withAnimation(.easeInOut(duration: 0.35)) { playing = nil } },
                           onNext: { withAnimation(.easeInOut(duration: 0.35)) { playing = progress.level } })
                    .id(lv)
                    .transition(.opacity)
            } else {
                HomeScreen(onPlay: { withAnimation(.easeInOut(duration: 0.35)) { playing = progress.level } })
                    .transition(.opacity)
            }
        }
        .onAppear {
            if let s = Launch.value("-screen"), s != "home" { playing = progress.level }
        }
    }
}
