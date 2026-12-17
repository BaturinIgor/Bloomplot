import Foundation
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
#endif

/// Firebase is configured only when CI wrote GoogleService-Info.plist into the bundle
/// (Secrets folder). Without it (local / simulator builds) every call is a no-op.
enum Analytics {
    private(set) static var enabled = false

    static func start() {
        #if canImport(FirebaseCore)
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil,
              FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
        #if canImport(FirebaseAnalytics)
        // Consent mode v2: nothing is stored until the consent step (Google UMP) has run;
        // ad storage/personalisation stay denied for good (ads are npa=1, no ATT).
        FirebaseAnalytics.Analytics.setConsent([.analyticsStorage: .denied, .adStorage: .denied,
                                                .adUserData: .denied, .adPersonalization: .denied])
        #endif
        enabled = true
        #endif
    }

    /// Called once the consent step is done: analytics storage on only where consent was given or isn't required.
    static func setAnalyticsConsent(_ granted: Bool) {
        guard enabled else { return }
        #if canImport(FirebaseAnalytics)
        FirebaseAnalytics.Analytics.setConsent([.analyticsStorage: granted ? .granted : .denied])
        #endif
    }

    /// Event names: snake_case, ≤ 40 chars. Params: String / Int / Double only.
    static func log(_ name: String, _ params: [String: Any] = [:]) {
        guard enabled else { return }
        #if canImport(FirebaseAnalytics)
        FirebaseAnalytics.Analytics.logEvent(name, parameters: params.isEmpty ? nil : params)
        #endif
    }

    static func setUser(_ key: String, _ value: String) {
        guard enabled else { return }
        #if canImport(FirebaseAnalytics)
        FirebaseAnalytics.Analytics.setUserProperty(value, forName: key)
        #endif
    }
}
