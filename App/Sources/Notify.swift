import Foundation
import UserNotifications

/// Local reminders only (no server, no tracking): the new daily puzzle at 9:00, the race's last hour,
/// an evening nudge when a run of dailies is about to end, and two gentle "come back" notes
/// (after 2 and 5 days away) that are rebuilt every time the app closes, so an active player never sees them.
/// Permission is asked once, at a moment when a reminder clearly makes sense: the first daily win,
/// or the win on level 10 (round 5: asking only after a daily reached few players).
enum Notify {
    static func askAfterFirstDaily() { askOnce() }

    static func askOnce() {
        let ud = UserDefaults.standard   // per device: each phone asks once
        guard !Launch.isScreenshot, !ud.bool(forKey: "notif_asked") else { return }
        ud.set(true, forKey: "notif_asked")
        // After the win card has settled (2.5 s landed on the reward reveal and cost opt-ins).
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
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
                c.removePendingNotificationRequests(withIdentifiers: ["daily", "race", "streak", "back2", "back5"])
                let p = Progress.shared
                // One reminder at the next 9:00 that has an unsolved daily (rebuilt every time the app
                // goes to the background), so a solved day stays quiet and a player who stopped gets one, not forever.
                if p.level >= Unlocks.daily {
                    let cal = Calendar(identifier: .gregorian)
                    var next = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
                    if next <= Date() || DailyPuzzle.doneToday { next = cal.date(byAdding: .day, value: 1, to: next)! }
                    let body = UNMutableNotificationContent()
                    body.title = "Bloomplot"; body.body = L10n.t(.notifDaily); body.sound = .default
                    var at = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next)
                    at.calendar = cal   // else the year is read in the phone's own calendar (Buddhist in Thailand)
                    c.add(UNNotificationRequest(identifier: "daily", content: body,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
                }
                func note(_ id: String, _ text: String, at date: Date) {
                    guard date > Date().addingTimeInterval(60) else { return }
                    let body = UNMutableNotificationContent()
                    body.title = "Bloomplot"; body.body = text; body.sound = .default
                    let g = Calendar(identifier: .gregorian)
                    var at = g.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                    at.calendar = g
                    c.add(UNNotificationRequest(identifier: id, content: body,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
                }
                let cal = Calendar(identifier: .gregorian)
                // A run of two or more dailies, today's still open: one nudge at 20:00.
                if p.level >= Unlocks.daily, !DailyPuzzle.doneToday, DailyPuzzle.streak >= 2,
                   let eight = cal.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) {
                    note("streak", String(format: L10n.raw("notifStreak"), DailyPuzzle.streak), at: eight)
                }
                // Come-back notes at 18:30, two and five days after the last time the app was open.
                if p.level >= 3 {
                    for (id, days, key) in [("back2", 2, "notifBack"), ("back5", 5, "notifBack2")] {
                        if let day = cal.date(byAdding: .day, value: days, to: Date()),
                           let at = cal.date(bySettingHour: 18, minute: 30, second: 0, of: day) { note(id, L10n.raw(key), at: at) }
                    }
                }
                if let r = p.d.race, r.active, r.place == nil {
                    // An hour before the end, but never at night: a race started at 2:00 would ring at 1:00.
                    var when = Date(timeIntervalSince1970: r.endsAt - 3600)
                    let hour = cal.component(.hour, from: when)
                    if hour >= 22 || hour < 9 {
                        let day = hour < 9 ? cal.date(byAdding: .day, value: -1, to: when)! : when
                        when = cal.date(bySettingHour: 21, minute: 0, second: 0, of: day) ?? when
                    }
                    let left = when.timeIntervalSinceNow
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
