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

    static var report: String? { UserDefaults.standard.string(forKey: key) }

    /// A step of the game's own logic.
    static func mark(_ s: String) { lock.lock(); crumb = s; bodies = [:]; lock.unlock() }
    /// A view body ran (a render loop shows as a huge count since the last mark).
    static func body(_ s: String) { lock.lock(); bodies[s, default: 0] += 1; lock.unlock() }

    static func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "bloomplot.diag", qos: .utility))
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
                UserDefaults.standard.set("\(c) [\(counts)] \(f.string(from: now))", forKey: key)
            }
            DispatchQueue.main.async { lock.lock(); lastBeat = Date(); recorded = false; lock.unlock() }
        }
        t.resume(); timer = t
    }
}
