import Foundation
import UserNotifications

/// Local reminders only (no server, no tracking): the new daily puzzle at 9:00 and the race's last hour.
/// Permission is asked once, right after the first daily win, when the reminder clearly makes sense.
enum Notify {
    static func askAfterFirstDaily() {
        guard !Launch.isScreenshot, !Progress.shared.d.flags.contains("notif_asked") else { return }
        Progress.shared.d.flags.insert("notif_asked")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                Analytics.log("notif_permission", ["granted": ok ? 1 : 0])
                if ok { DispatchQueue.main.async { reschedule() } }
            }
        }
    }

    /// Called on launch and when the app goes to the background.
    static func reschedule() {
        guard !Launch.isScreenshot else { return }
        let c = UNUserNotificationCenter.current()
        c.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            DispatchQueue.main.async {
                c.removePendingNotificationRequests(withIdentifiers: ["daily", "race"])
                let p = Progress.shared
                if p.level >= Unlocks.daily {
                    let body = UNMutableNotificationContent()
                    body.title = "Bloomplot"; body.body = L10n.t(.notifDaily); body.sound = .default
                    var at = DateComponents(); at.hour = 9
                    c.add(UNNotificationRequest(identifier: "daily", content: body,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: true)))
                }
                if let r = p.d.race, r.active, r.place == nil {
                    let left = r.endsAt - Date().timeIntervalSince1970 - 3600
                    if left > 60 {
                        let body = UNMutableNotificationContent()
                        body.title = "Bloomplot"; body.body = L10n.t(.notifRace); body.sound = .default
                        c.add(UNNotificationRequest(identifier: "race", content: body,
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
                    }
                }
            }
        }
    }
}
