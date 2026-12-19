import AVFoundation

/// Licensed audio (see Audio/CREDITS.txt): short SFX players kept warm, one looping music track.
enum Sound {
    enum Fx: String { case click, coin, card_flip, pack_open, sparkle, thud, tick, win, fanfare, fail, pop = "merge_pop", reveal = "dig_reveal", stamp, hop = "board_hop" }

    private static var players: [String: [AVAudioPlayer]] = [:]
    private static var music: AVAudioPlayer?
    private static var currentTrack: String?
    private static var configured = false

    private static func configure() {
        guard !configured else { return }
        configured = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// rate > 1 raises the pitch (used for the rising chime when beds and lines complete in a row).
    static func play(_ fx: Fx, volume: Float = 0.8, rate: Float = 1) {
        guard Progress.shared.d.sound, !Launch.isScreenshot || PerfProbe.enabled, Launch.value("-nosound") == nil else { return }
        // Starting a player can take a moment (file, audio engine): never on the main thread mid-animation.
        queue.async {
            configure()
            let name = "sfx_" + fx.rawValue
            var list = players[name] ?? []
            if let free = list.first(where: { !$0.isPlaying }) {
                free.volume = volume; free.rate = rate; free.currentTime = 0; free.play(); return
            }
            guard list.count < 4, let url = Bundle.main.url(forResource: name, withExtension: "caf", subdirectory: "Audio"),
                  let p = try? AVAudioPlayer(contentsOf: url) else { return }
            p.enableRate = true
            p.volume = volume; p.rate = rate; p.prepareToPlay(); p.play()
            list.append(p); players[name] = list
        }
    }

    private static let queue = DispatchQueue(label: "bloomplot.sfx", qos: .userInitiated)

    /// track: "main" (garden), "merge" (puzzle), "golden" (boss / daily)
    static func music(_ track: String) {
        guard !Launch.isScreenshot else { return }
        configure()
        guard Progress.shared.d.music else { music?.pause(); return }
        if currentTrack == track, let m = music { if !m.isPlaying { m.play() }; return }
        let file = track == "main" ? "music_main" : track == "golden" ? "music_golden" : "music_event_merge"
        guard let url = Bundle.main.url(forResource: file, withExtension: "m4a", subdirectory: "Audio"),
              let p = try? AVAudioPlayer(contentsOf: url) else { return }
        music?.stop()
        p.numberOfLoops = -1; p.volume = 0; p.play(); p.setVolume(0.35, fadeDuration: 1.2)
        music = p; currentTrack = track
    }

    static func musicToggled() {
        if Progress.shared.d.music { let t = currentTrack ?? "main"; currentTrack = nil; music(t) } else { music?.pause() }
    }
}
