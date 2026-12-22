import UIKit
import BloomCore

/// CI only (launch argument -perf SECONDS): counts frames, hitches, CPU and peak memory while the
/// app plays itself, then writes Documents/perf.txt. Never runs in the shipped app's normal use.
@MainActor
final class PerfProbe: NSObject {
    static let shared = PerfProbe()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var frames = 0, hitches = 0, freezes = 0
    private var worst: Double = 0
    private var peakMB: Double = 0
    private var startWall = Date()
    private var startCPU: Double = 0
    private var bigAt: [String] = []
    private var lastEvent = ""
    private var lastEventAt = Date.distantPast
    /// Names what the game just did, so a long frame can be tied to its cause (round 6).
    func event(_ name: String) { guard link != nil else { return }; lastEvent = name; lastEventAt = Date() }
    var note = ""                                 // what the self-play saw at the end              // when the long frames happened (s since start)

    nonisolated static var enabled: Bool { Launch.value("-perf") != nil }

    func start() {
        guard Self.enabled, link == nil else { return }
        let secs = Double(Launch.value("-perf") ?? "") ?? 20
        // Give the screen 2 s to load before measuring.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            startWall = Date(); startCPU = Self.cpuSeconds()
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common); link = l
            DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [self] in finish() }
        }
    }

    @objc private func tick(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0 else { return }
        let ms = (l.timestamp - last) * 1000
        frames += 1
        worst = max(worst, ms)
        if ms > 34 { hitches += 1 }          // dropped two or more frames at 60 Hz
        if ms > 250 { freezes += 1 }
        if ms > 100, bigAt.count < 60 {
            let ev = Date().timeIntervalSince(lastEventAt) < 0.35 ? lastEvent : "~" + Diag.now   // no game event: the hang finder's trail
            bigAt.append(String(format: "%.1fs:%.0fms:%@", Date().timeIntervalSince(startWall), ms, ev))
        }
        if frames % 30 == 0 { peakMB = max(peakMB, Self.footprintMB()) }
    }

    private func finish() {
        link?.invalidate(); link = nil
        peakMB = max(peakMB, Self.footprintMB())
        let wall = Date().timeIntervalSince(startWall)
        let cpu = (Self.cpuSeconds() - startCPU) / max(0.1, wall) * 100
        let text = String(format: "scene=%@ seconds=%.1f frames=%d fps=%.1f hitches=%d freezes=%d worst_ms=%.0f cpu_pct=%.0f peak_mb=%.0f juice=%@ %@ long=[%@] diag=%@\n",
                          Launch.value("-screen") ?? "?", wall, frames, Double(frames) / max(0.1, wall), hitches, freezes, worst, cpu, peakMB, Juice.on ? "on" : "off", note, bigAt.joined(separator: " "), Diag.now)
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("perf.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        print("PERF " + text)
    }

    static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// New "alive" effects; CI perf runs them with -nojuice too, to see what they cost.
enum Juice {
    nonisolated static let on = Launch.value("-nojuice") == nil
}

/// Calm mode (round 5, heat): with Reduce Motion, Low Power Mode, or a phone that is already warm,
/// endless idle motion stops (garden breeze, badge hops, rays). One-shot feedback on taps stays.
enum Calm {
    nonisolated static var on: Bool {
        if Launch.value("-calm") != nil { return true }
        let pi = ProcessInfo.processInfo
        return UIAccessibility.isReduceMotionEnabled || pi.isLowPowerModeEnabled
            || pi.thermalState == .serious || pi.thermalState == .critical
    }
}
