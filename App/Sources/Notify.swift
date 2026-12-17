import Foundation
import UserNotifications

/// Local reminders only (no server, no tracking): the new daily puzzle at 9:00 and the race's last hour.
/// Permission is asked once, right after the first daily win, when the reminder clearly makes sense.
enum Notify {
    static func askAfterFirstDaily() {
        let ud = UserDefaults.standard   // per device: each phone asks once
        guard !Launch.isScreenshot, !ud.bool(forKey: "notif_asked") else { return }
        ud.set(true, forKey: "notif_asked")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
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
                // One reminder at the next 9:00 that has an unsolved daily (rebuilt every time the app
                // goes to the background), so a solved day stays quiet and a player who stopped gets one, not forever.
                if p.level >= Unlocks.daily {
                    let cal = Calendar(identifier: .gregorian)
                    var next = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
                    if next <= Date() || DailyPuzzle.doneToday { next = cal.date(byAdding: .day, value: 1, to: next)! }
                    let body = UNMutableNotificationContent()
                    body.title = "Bloomplot"; body.body = L10n.t(.notifDaily); body.sound = .default
                    let at = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next)
                    c.add(UNNotificationRequest(identifier: "daily", content: body,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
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
