import Foundation
import UserNotifications

/// Local reminders only (no server, no tracking): the new daily puzzle at 9:00, the race's last hour,
/// an evening nudge when a run of dailies is about to end, and two gentle "come back" notes
/// (after 2 and 5 days away) that are rebuilt every time the app closes, so an active player never sees them.
/// Permission is asked once, at a moment when a reminder clearly makes sense: the first daily win,
/// or the win on level 10 (round 5: asking only after a daily reached few players).
///
/// At most ONE note lands on any calendar day (round 6: 9:00 + 20:00 + the race could be three). When two
/// fall on the same day the more urgent one stays: race, then the run of dailies, then the daily, then "come back".
/// The Settings switch "Reminders" (per device) removes every pending note and stops new ones.
enum Notify {
    private static let ids = ["daily", "race", "streak", "back2", "back5"]
    /// Settings switch, kept per device: reminders on one phone say nothing about the other.
    static var off: Bool {
        get { UserDefaults.standard.bool(forKey: "reminders_off") }
        set {
            UserDefaults.standard.set(newValue, forKey: "reminders_off")
            Analytics.log("reminders_switch", ["on": newValue ? 0 : 1])
            if newValue { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }
            else if UserDefaults.standard.bool(forKey: "notif_asked") { reschedule() } else { askOnce(delay: 0.3, overWin: false) }
        }
    }

    /// True when iOS itself refuses notifications for the app (answered on the main thread).
    static func isDenied(_ done: @escaping (Bool) -> Void) {
        guard !Launch.isScreenshot else { done(false); return }
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let no = s.authorizationStatus == .denied
            DispatchQueue.main.async { done(no) }
        }
    }

    static func askAfterFirstDaily() { askOnce() }

    static func askOnce(delay: Double = 6, overWin: Bool = true) {
        let ud = UserDefaults.standard   // per device: each phone asks once
        guard !Launch.isScreenshot, !off, !ud.bool(forKey: "notif_asked") else { return }
        // After the win card has settled (2.5 s landed on the reward reveal and cost opt-ins), and never over
        // the next level: if the player has already left the card, the question waits for another win.
        let ask = {
            guard !ud.bool(forKey: "notif_asked") else { return }
            Diag.mark("notifAsk")
            ud.set(true, forKey: "notif_asked")
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
                Analytics.log("notif_permission", ["granted": ok ? 1 : 0])
                if ok { DispatchQueue.main.async { reschedule() } }
            }
        }
        if overWin { WinCard.whenSettled(after: delay - 1.5, ask) } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: ask) }
    }

    /// Called on launch and when the app goes to the background.
    static func reschedule() {
        guard !Launch.isScreenshot else { return }
        let c = UNUserNotificationCenter.current()
        if off { c.removePendingNotificationRequests(withIdentifiers: ids); return }
        c.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            DispatchQueue.main.async {
                c.removePendingNotificationRequests(withIdentifiers: ids)
                guard !off else { return }
                let p = Progress.shared
                let cal = Calendar(identifier: .gregorian)
                let now = Date()
                // Candidates in order of urgency; the day budget below keeps the first one of each day.
                var wanted: [(id: String, text: String, at: Date)] = []
                if let r = p.d.race, r.active, r.place == nil {
                    // An hour before the end, but never at night: a race started at 2:00 would ring at 1:00.
                    var when = Date(timeIntervalSince1970: r.endsAt - 3600)
                    let hour = cal.component(.hour, from: when)
                    if hour >= 22 || hour < 9 {
                        let day = hour < 9 ? cal.date(byAdding: .day, value: -1, to: when)! : when
                        when = cal.date(bySettingHour: 21, minute: 0, second: 0, of: day) ?? when
                    }
                    wanted.append(("race", L10n.t(.notifRace), when))
                }
                let dailyOpen = p.level >= Unlocks.daily
                // A run of two or more dailies, today's still open: one nudge at 20:00.
                if dailyOpen, !DailyPuzzle.doneToday, DailyPuzzle.streak >= 2,
                   let eight = cal.date(bySettingHour: 20, minute: 0, second: 0, of: now) {
                    wanted.append(("streak", String(format: L10n.raw("notifStreak"), DailyPuzzle.streak), eight))
                }
                // One reminder at the next 9:00 that has an unsolved daily (rebuilt every time the app
                // goes to the background), so a solved day stays quiet and a player who stopped gets one, not forever.
                if dailyOpen, var next = cal.date(bySettingHour: 9, minute: 0, second: 0, of: now) {
                    if next <= now || DailyPuzzle.doneToday { next = cal.date(byAdding: .day, value: 1, to: next)! }
                    wanted.append(("daily", L10n.t(.notifDaily), next))
                }
                // Come-back notes at 18:30, two and five days after the last time the app was open.
                if p.level >= 3 {
                    for (id, days, key) in [("back2", 2, "notifBack"), ("back5", 5, "notifBack2")] {
                        if let day = cal.date(byAdding: .day, value: days, to: now),
                           let at = cal.date(bySettingHour: 18, minute: 30, second: 0, of: day) { wanted.append((id, L10n.raw(key), at)) }
                    }
                }
                var taken = Set<DateComponents>()
                for w in wanted where w.at > now.addingTimeInterval(60) {
                    guard taken.insert(cal.dateComponents([.year, .month, .day], from: w.at)).inserted else { continue }
                    let body = UNMutableNotificationContent()
                    body.title = "Bloomplot"; body.body = w.text; body.sound = .default
                    var at = cal.dateComponents([.year, .month, .day, .hour, .minute], from: w.at)
                    at.calendar = cal   // else the year is read in the phone's own calendar (Buddhist in Thailand)
                    c.add(UNNotificationRequest(identifier: w.id, content: body,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
                }
            }
        }
    }
}
