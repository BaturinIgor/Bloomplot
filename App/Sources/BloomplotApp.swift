import SwiftUI

@main
struct BloomplotApp: App {
    @StateObject private var progress = Progress.shared
    init() {
        Analytics.start()
        Analytics.setUser("lang", L10n.code)
        RC.start()   // before the first screen reads a price or a prize
    }
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(progress)
                .preferredColorScheme(.light)
                .environment(\.layoutDirection, L10n.direction)
                .onOpenURL { DeepLink.take($0) }
                .onChange(of: phase) { p in if p != .active { progress.saveOnLeave(); Notify.reschedule() } else { Sound.yieldOrResume() } }
        }
    }
}

/// Launch arguments used by CI screenshots: -level N, -screen home|game|win, -fill 0..1.
enum Launch {
    /// Read once: `ProcessInfo.arguments` builds a new array on every call, and views ask on every pass.
    private static let a = ProcessInfo.processInfo.arguments
    static func value(_ key: String) -> String? {
        guard let i = a.firstIndex(of: key), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static func int(_ key: String) -> Int? { value(key).flatMap(Int.init) }
    static func double(_ key: String) -> Double? { value(key).flatMap(Double.init) }
    /// `-real 1` (CI only): the launch still opens the asked screen, but everything else runs as on a player's phone
    /// (store, ads, Game Center, saved level, prompts), so the perf self-play covers the real win path.
    static let isScreenshot: Bool = value("-screen") != nil && value("-real") == nil
}

struct RootView: View {
    @EnvironmentObject var progress: Progress
    @State private var playing: Int? = nil

    var body: some View {
        let _ = Diag.body("R")
        ZStack {
            if let lv = playing {
                LevelLoader(level: lv, onExit: { withAnimation(.easeInOut(duration: 0.35)) { playing = nil } },
                           onNext: { withAnimation(.easeInOut(duration: 0.35)) { playing = progress.level } })
                    .id(lv)
                    .transition(.opacity)
            } else {
                GardenScreen(onPlay: { lv in withAnimation(.easeInOut(duration: 0.35)) { playing = lv } })
                    .transition(.opacity)
            }
        }
        // Opaque ground under the cross-fade: without it the white window showed through mid-fade.
        .background(Color(red: 0.36, green: 0.47, blue: 0.26).ignoresSafeArea())
        .onAppear {
            if let s = Launch.value("-screen"), s != "home" { playing = Launch.int("-level") ?? progress.level }
            if !Launch.isScreenshot { Store.shared.start(); Ads.shared.start(); GameCenter.start() }
            PerfProbe.shared.start()
            Diag.start()
            Sound.warmUp()
        }
    }
}
