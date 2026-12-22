import SwiftUI
import UIKit
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// Rewarded ads only (never forced). Non-personalised (npa=1), no ATT prompt. Consent via Google UMP.
@MainActor
final class Ads: NSObject, ObservableObject {
    static let shared = Ads()
    static let rewardedUnit = "ca-app-pub-9867750696429328/4660695380"
    /// Daily caps per placement.
    static let caps: [String: Int] = ["shop_coins": 3, "win_double": 5, "free_hint": 3, "free_automark": 2, "free_magic": 1, "keep_streak": 1]
    /// Today's limit for a place: Remote Config (`cap_<place>`, 0–20) over the shipped number.
    static func cap(_ place: String) -> Int { caps[place] == nil ? 3 : RC.int("cap_\(place)", max: 20) }

    @Published private(set) var ready = false
    /// EEA/UK: the user must be able to change their ad consent later (Settings button).
    @Published private(set) var privacyOptionsRequired = false
    private var started = false
    private var retryDelay: Double = 30
    #if canImport(GoogleMobileAds)
    private var ad: RewardedAd?
    #endif
    private var onReward: (() -> Void)?
    private var earned = false

    func start() {
        guard !started, !Launch.isScreenshot else { return }
        started = true
        Ads.dropOldCounters()
        Task { await consentThenLoad() }
    }

    private func consentThenLoad() async {
        #if canImport(UserMessagingPlatform)
        let params = RequestParameters()
        _ = await withCheckedContinuation { (c: CheckedContinuation<Error?, Never>) in
            ConsentInformation.shared.requestConsentInfoUpdate(with: params) { c.resume(returning: $0) }
        }
        if ConsentInformation.shared.consentStatus == .required, let vc = Ads.topVC() {
            _ = await withCheckedContinuation { (c: CheckedContinuation<Error?, Never>) in
                ConsentForm.loadAndPresentIfRequired(from: vc) { c.resume(returning: $0) }
            }
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        Ads.applyAnalyticsConsent()
        guard ConsentInformation.shared.canRequestAds else { return }
        #else
        Analytics.setAnalyticsConsent(true)
        #endif
        #if canImport(GoogleMobileAds)
        MobileAds.shared.requestConfiguration.maxAdContentRating = .general
        MobileAds.shared.start { [weak self] _ in Task { @MainActor in self?.load() } }
        #endif
    }

    /// Analytics storage only with real consent: where GDPR applies, read the TCF string the consent
    /// form wrote (purpose 1 = store/access on device); "form completed" alone is not consent.
    static func applyAnalyticsConsent() {
        let ud = UserDefaults.standard
        #if canImport(UserMessagingPlatform)
        switch ConsentInformation.shared.consentStatus {
        case .notRequired: Analytics.setAnalyticsConsent(true); return
        case .unknown: Analytics.setAnalyticsConsent(false); return   // offline first launch: denied until the check runs
        default: break
        }
        #endif
        let gdpr = ud.integer(forKey: "IABTCF_gdprApplies") == 1
        let purposes = ud.string(forKey: "IABTCF_PurposeConsents") ?? ""
        Analytics.setAnalyticsConsent(!gdpr || purposes.hasPrefix("1"))
    }

    /// Opens Google's privacy options form (change or withdraw ad consent).
    func showPrivacyOptions() {
        #if canImport(UserMessagingPlatform)
        guard let vc = Ads.topVC() else { return }
        ConsentForm.presentPrivacyOptionsForm(from: vc) { _ in Task { @MainActor in Ads.applyAnalyticsConsent() } }
        #endif
    }

    private func load() {
        #if canImport(GoogleMobileAds)
        Diag.mark("adLoad")
        let req = Request()
        let extras = Extras(); extras.additionalParameters = ["npa": "1"]; req.register(extras)
        RewardedAd.load(with: Ads.rewardedUnit, request: req) { [weak self] ad, err in
            Task { @MainActor in
                guard let self else { return }
                self.ad = ad; self.ad?.fullScreenContentDelegate = self
                // Impression-level revenue for analytics (round 5: ad income was invisible).
                self.ad?.paidEventHandler = { v in
                    Analytics.log("ad_revenue", ["value": v.value.doubleValue, "currency": v.currencyCode,
                                                 "precision": v.precision.rawValue, "format": "rewarded"])
                }
                self.ready = ad != nil
                if err != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + self.retryDelay) { self.load() }
                    self.retryDelay = min(self.retryDelay * 2, 600)   // back off: 30 s → 10 min
                } else { self.retryDelay = 30 }
            }
        }
        #endif
    }

    private func dayKey(_ place: String) -> String {
        "ads_\(place)_\(Self.dayStamp)"
    }
    /// Gregorian on purpose (the phone's own calendar may be Buddhist or Persian), like every date in the game.
    private static var dayStamp: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return "\(c.year ?? 0)_\(c.month ?? 0)_\(c.day ?? 0)"
    }
    /// Yesterday's counters are of no use: without this a new key stayed in the settings file for every day played.
    static func dropOldCounters() {
        let ud = UserDefaults.standard, today = "_" + dayStamp
        for k in ud.dictionaryRepresentation().keys where k.hasPrefix("ads_") && !k.hasSuffix(today) { ud.removeObject(forKey: k) }
    }
    /// Still has views left today (button shown; greyed while no ad is loaded).
    func hasCap(_ place: String) -> Bool { UserDefaults.standard.integer(forKey: dayKey(place)) < Ads.cap(place) }
    func canReward(_ place: String) -> Bool { Launch.isScreenshot || ready && UserDefaults.standard.integer(forKey: dayKey(place)) < Ads.cap(place) }

    func showRewarded(place: String, reward: @escaping () -> Void) {
        #if canImport(GoogleMobileAds)
        guard canReward(place), let ad, let vc = Ads.topVC() else { return }
        onReward = reward; earned = false
        Analytics.log("ad_show", ["place": place])
        ad.present(from: vc) { [weak self] in
            Task { @MainActor in
                self?.earned = true
                UserDefaults.standard.set(UserDefaults.standard.integer(forKey: self?.dayKey(place) ?? "") + 1, forKey: self?.dayKey(place) ?? "")
                Analytics.log("ad_reward", ["place": place])
            }
        }
        #endif
    }

    static func topVC() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController { top = p }
        return top
    }
}

#if canImport(GoogleMobileAds)
extension Ads: FullScreenContentDelegate {
    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in
            if self.earned { self.onReward?(); Sound.play(.coin) }
            self.onReward = nil; self.ad = nil; self.ready = false
            // The next ad is fetched a little later: loading starts a web view on the main thread, and right
            // now the reward is flying to its counter (often in the middle of a level).
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            self.load()
        }
    }
    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.ad = nil; self.ready = false; self.load() }
    }
}
#endif
