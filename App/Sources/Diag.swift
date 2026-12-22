import Foundation

/// Hang finder for test builds (Dec 22: build 171 froze on the last flower on a phone and in no simulator run).
/// The game leaves short marks as a win unfolds; a background timer watches the main thread, and when it has
/// not answered for 3 s the last mark is kept. Settings → Credits then shows it as one line.
/// REMOVE BEFORE RELEASE: `asc.py submit` refuses to send a version while this file exists.
enum Diag {
    private static let lock = NSLock()
    private static var crumb = "-"
    private static var bodies: [String: Int] = [:]
    private static var lastBeat = Date()
    private static var lastTick = Date()
    private static var recorded = false
    private static var timer: DispatchSourceTimer?
    static let key = "diag_hang"

    /// Hangs of 3 s and more, then the slow steps of a tap (ms), if any.
    static var report: String? {
        let parts = [UserDefaults.standard.string(forKey: key), UserDefaults.standard.string(forKey: key + "_slow").map { "slow: " + $0 }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " || ")
    }

    /// A step of the game's own logic.
    static func mark(_ s: String) {
        lock.lock()
        // Steps of one tap run back to back on the main thread: a long gap between two of them names the slow step.
        let t = Date(), gap = t.timeIntervalSince(lastMarkAt) * 1000
        let chain = { (n: String) in n.hasPrefix("tap") || n.hasPrefix("win") || n.hasPrefix("fin") }
        if let prev = trail.last, gap > 60, gap < 60_000, chain(prev), chain(s), s != "tap0" {
            slow.append(String(format: "%@-%@=%.0f", prev, s, gap)); if slow.count > 6 { slow.removeFirst() }
            UserDefaults.standard.set(slow.joined(separator: ","), forKey: key + "_slow")
        }
        lastMarkAt = t
        trail.append(s); if trail.count > 4 { trail.removeFirst() }
        crumb = trail.joined(separator: ">"); bodies = [:]; lock.unlock()
    }
    private static var trail: [String] = []
    private static var slow: [String] = []
    private static var lastMarkAt = Date()
    /// The trail and the body counts right now, without spaces (the perf run puts it beside a long frame).
    static var now: String {
        lock.lock(); defer { lock.unlock() }
        return crumb + "/" + bodies.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: ",")
            + (slow.isEmpty ? "" : "/slow:" + slow.joined(separator: ","))
    }
    /// A view body ran (a render loop shows as a huge count since the last mark).
    static func body(_ s: String) { lock.lock(); bodies[s, default: 0] += 1; lock.unlock() }

    static func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "bloomplot.diag", qos: .userInitiated))
        t.schedule(deadline: .now() + 1, repeating: 0.5)
        t.setEventHandler {
            let now = Date()
            lock.lock()
            // The whole app was asleep (background): not a hang.
            let slept = now.timeIntervalSince(lastTick) > 2
            lastTick = now
            if slept { lastBeat = now; recorded = false }
            let stalled = now.timeIntervalSince(lastBeat)
            let c = crumb, b = bodies, done = recorded
            if stalled > 3, !done { recorded = true }
            lock.unlock()
            if stalled > 3, !done {
                let counts = b.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: ",")
                let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
                let old = (UserDefaults.standard.string(forKey: key) ?? "").components(separatedBy: " | ").filter { !$0.isEmpty }
                UserDefaults.standard.set((old.suffix(4) + ["\(c) [\(counts)] \(f.string(from: now))"]).joined(separator: " | "), forKey: key)
            }
            DispatchQueue.main.async {
                lock.lock(); let was = recorded, since = lastBeat; lastBeat = Date(); recorded = false; lock.unlock()
                // The main thread came back: note how long it was away (no note = it never came back).
                if was, let s = UserDefaults.standard.string(forKey: key) {
                    UserDefaults.standard.set(s + String(format: " back=%.0fs", Date().timeIntervalSince(since)), forKey: key)
                }
            }
        }
        t.resume(); timer = t
    }
}
