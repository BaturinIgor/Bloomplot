import AVFoundation

/// Licensed audio (see Audio/CREDITS.txt): short SFX players kept warm, one looping music track.
/// All SFX state lives on one serial queue; music lives on the main thread.
enum Sound {
    enum Fx: String { case click, coin, card_flip, pack_open, sparkle, thud, tick, win, fanfare, fail, pop = "merge_pop", reveal = "dig_reveal", stamp, hop = "board_hop" }

    private static var players: [String: [AVAudioPlayer]] = [:]   // queue only
    private static var configured = false                         // queue only
    private static var music: AVAudioPlayer?                       // main only
    private static var currentTrack: String?                       // main only
    private static var wanted: String?                             // main only: the track the screen asked for
    private static var musicVolume: Float = 0.35
    private static var observer: NSObjectProtocol?

    private static let queue = DispatchQueue(label: "bloomplot.sfx", qos: .userInitiated)

    /// Session setup off the main thread, once. Also listens for calls/alarms so music comes back after them.
    private static func configure() {
        guard !configured else { return }
        configured = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        DispatchQueue.main.async {
            guard observer == nil else { return }
            observer = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { n in
                guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
                queue.async { try? AVAudioSession.sharedInstance().setActive(true) }
                DispatchQueue.main.async { Diag.mark("audioInt"); yieldOrResume() }
            }
            // The player's own music or podcast starts or stops while the game is open.
            NotificationCenter.default.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: nil) { _ in
                DispatchQueue.main.async { Diag.mark("audioHint"); yieldOrResume() }
            }
        }
    }

    static func play(_ fx: Fx, volume: Float = 0.8) { play(file: "sfx_" + fx.rawValue, volume: volume) }

    /// The rising chime: note 0…7 of a pentatonic scale, pre-rendered (rate alone would not change pitch).
    static func note(_ fx: Fx, _ step: Int, volume: Float = 0.8) {
        play(file: "sfx_\(fx.rawValue)_\(min(7, max(0, step)))", volume: volume)
    }

    private static func play(file name: String, volume: Float) {
        guard Progress.shared.d.sound, !Launch.isScreenshot || PerfProbe.enabled, Launch.value("-nosound") == nil else { return }
        // Starting a player can take a moment (file, audio engine): never on the main thread mid-animation.
        queue.async {
            configure()
            var list = players[name] ?? []
            if let free = list.first(where: { !$0.isPlaying }) {
                free.volume = volume; free.currentTime = 0; free.play(); return
            }
            guard list.count < 4, let url = Bundle.main.url(forResource: name, withExtension: "caf", subdirectory: "Audio"),
                  let p = try? AVAudioPlayer(contentsOf: url) else { return }
            p.volume = volume; p.prepareToPlay(); p.play()
            list.append(p); players[name] = list
        }
    }

    /// Load every effect once at launch, off the main thread, so the first chime of a level
    /// doesn't open a file mid-animation (perf run: first plays caused the long frames).
    static func warmUp() {
        guard !Launch.isScreenshot || PerfProbe.enabled else { return }
        queue.async {
            configure()
            var names = ["click", "coin", "sparkle", "tick", "win", "fanfare", "fail", "merge_pop", "dig_reveal"].map { "sfx_" + $0 }
            for i in 0..<8 { names += ["sfx_sparkle_\(i)", "sfx_merge_pop_\(i)"] }
            for n in names where players[n] == nil {
                guard let url = Bundle.main.url(forResource: n, withExtension: "caf", subdirectory: "Audio"),
                      let p = try? AVAudioPlayer(contentsOf: url) else { continue }
                p.prepareToPlay(); players[n] = [p]
            }
        }
    }

    /// Music steps back under a jingle, then returns.
    @MainActor static func duckMusic(for seconds: Double) {
        // The player's calls go to the audio server; on a phone they can wait for it, so not on the main
        // thread and not on the frame of the last flower.
        guard let m = music else { return }
        let v = musicVolume
        queue.async { if m.isPlaying { m.setVolume(v * 0.3, fadeDuration: 0.2) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if music === m { queue.async { m.setVolume(v, fadeDuration: 0.8) } }
        }
    }

    /// track: "main" (garden), "merge" (puzzle), "golden" (boss / daily)
    @MainActor static func music(_ track: String) {
        guard !Launch.isScreenshot || PerfProbe.enabled && Launch.value("-nosound") == nil else { return }
        queue.async { configure() }
        wanted = track
        guard Progress.shared.d.music else { music?.pause(); return }
        // A cozy puzzle is often played under a podcast: the game's music never plays over the player's own audio.
        guard !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint else { music?.pause(); return }
        if currentTrack == track, let m = music { if !m.isPlaying { m.play() }; return }
        let file = track == "main" ? "music_main" : track == "golden" ? "music_golden" : "music_event_merge"
        guard let url = Bundle.main.url(forResource: file, withExtension: "m4a", subdirectory: "Audio"),
              let p = try? AVAudioPlayer(contentsOf: url) else { return }
        // The old track fades out instead of stopping dead.
        if let old = music {
            old.setVolume(0, fadeDuration: 0.6)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { if music !== old { old.stop() } }
        }
        p.numberOfLoops = -1; p.volume = 0; p.play(); p.setVolume(musicVolume, fadeDuration: 1.2)
        music = p; currentTrack = track
    }

    /// Called when other audio starts or stops, after a call, and when the app comes back to the front.
    @MainActor static func yieldOrResume() {
        guard !Launch.isScreenshot else { return }
        if AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint { music?.pause(); return }
        guard Progress.shared.d.music, let t = wanted ?? currentTrack else { return }
        music(t)
    }

    @MainActor static func musicToggled() {
        if Progress.shared.d.music { let t = wanted ?? currentTrack ?? "main"; currentTrack = nil; music(t) } else { music?.pause() }
    }
}
