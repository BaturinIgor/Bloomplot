import Foundation
import StoreKit
#if canImport(FirebaseAnalytics)
import FirebaseCore
import FirebaseAnalytics
#endif

/// Тип сборки для user property `build_type` в Firebase: appstore, testflight или debug.
/// По нему в статистике (DevDash на iPhone, GA4) отсекаются TestFlight, сборки из Xcode и запуски ревьюерами Apple:
/// ревьюер получает сборку из песочницы App Store, как TestFlight.
enum BuildTypeLabel: String {
    case debug, testflight, appstore

    /// Debug и симулятор - debug; Release из песочницы App Store (TestFlight, Xcode, App Review) - testflight.
    static func make(isDebug: Bool, isSimulator: Bool, isSandbox: Bool) -> BuildTypeLabel {
        if isDebug || isSimulator { return .debug }
        return isSandbox ? .testflight : .appstore
    }

    /// Вызывать сразу после FirebaseApp.configure(). Сначала ставит быстрый ответ по имени файла чека,
    /// потом уточняет через AppTransaction (iOS 16+, без запросов входа).
    static func apply() {
        #if canImport(FirebaseAnalytics)
        guard FirebaseApp.app() != nil else { return }
        set(make(isDebug: isDebugBuild, isSimulator: isSimulator, isSandbox: hasSandboxReceipt))
        Task.detached(priority: .utility) {
            guard let result = try? await AppTransaction.shared else { return }
            let sandbox: Bool
            switch result {
            case .verified(let t), .unverified(let t, _): sandbox = t.environment != .production
            }
            set(make(isDebug: isDebugBuild, isSimulator: isSimulator, isSandbox: sandbox))
        }
        #endif
    }

    private static func set(_ type: BuildTypeLabel) {
        #if canImport(FirebaseAnalytics)
        FirebaseAnalytics.Analytics.setUserProperty(type.rawValue, forName: "build_type")
        #endif
    }

    /// У TestFlight и установки из Xcode чек называется sandboxReceipt.
    static var hasSandboxReceipt: Bool { Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" }

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
}
