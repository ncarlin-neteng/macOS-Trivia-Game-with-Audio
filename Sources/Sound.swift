import AVFoundation

/// All music and effects are generated in code, so the app needs no audio files.
final class Sound {
    private let engine = AVAudioEngine()
    private let music = AVAudioPlayerNode()
    private let effects = AVAudioPlayerNode()
    private static let rate = 44_100.0
    private let format = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1)!
    private let loop: AVAudioPCMBuffer
    private let beep: AVAudioPCMBuffer
    private let urgentBeep: AVAudioPCMBuffer
    private let buzzer: AVAudioPCMBuffer
    private var musicOn = false
    private var musicPaused = false
    private var level: Float = 0

    /// Volume the music glides toward; lowered while the voice is talking.
    var targetLevel: Float = 0

    init(muted: Bool) {
        loop = Sound.buffer(Sound.composeLoop(), format)
        beep = Sound.buffer(Sound.tone([880], 0.11, 0.45), format)
        urgentBeep = Sound.buffer(Sound.tone([1318.5], 0.16, 0.5), format)
        buzzer = Sound.buffer(Sound.tone([196, 247, 294], 0.7, 0.5), format)
        for node in [music, effects] {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        if muted { engine.mainMixerNode.outputVolume = 0 }
        // Connecting a speaker or headphones stops the engine; bring the music back afterwards.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, self.musicOn else { return }
            self.playLoop()
        }
    }

    private func ready() -> Bool {
        if !engine.isRunning { try? engine.start() }
        return engine.isRunning
    }

    func startMusic() {
        musicOn = true
        musicPaused = false
        playLoop()
    }

    private func playLoop() {
        guard ready() else { return }
        music.stop()
        music.volume = level
        music.scheduleBuffer(loop, at: nil, options: .loops)
        if !musicPaused { music.play() }
    }

    func pause() {
        musicPaused = true
        music.pause()
    }

    func resume() {
        musicPaused = false
        if musicOn, ready() { music.play() }
    }

    func stop() {
        musicOn = false
        level = 0
        music.stop()
        effects.stop()
        engine.stop()
    }

    /// Called on every game tick to fade smoothly.
    func updateFade() {
        level += (targetLevel - level) * 0.15
        music.volume = level
    }

    func playBeep(urgent: Bool) { play(urgent ? urgentBeep : beep) }
    func playBuzzer() { play(buzzer) }

    private func play(_ buffer: AVAudioPCMBuffer) {
        guard ready() else { return }
        effects.scheduleBuffer(buffer, at: nil, options: .interrupts)
        effects.play()
    }

    // MARK: Synthesis

    private static func buffer(_ samples: [Float], _ format: AVAudioFormat) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        b.frameLength = b.frameCapacity
        samples.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return b
    }

    private static func tone(_ frequencies: [Double], _ seconds: Double, _ gain: Double) -> [Float] {
        let n = Int(seconds * rate)
        return (0..<n).map { i in
            let t = Double(i) / rate
            let envelope = min(1, t / 0.005) * min(1, (seconds - t) / 0.03)
            let wave = frequencies.reduce(0.0) { $0 + sin(2 * .pi * $1 * t) + 0.25 * sin(6 * .pi * $1 * t) }
            return Float(wave / Double(frequencies.count) * envelope * gain)
        }
    }

    /// A 16-bar original quiz-show groove: walking bass, off-beat chords, marimba tune, shaker.
    static func composeLoop() -> [Float] {
        let beat = 60.0 / 112.0
        let total = Int(16 * 4 * beat * rate)
        var out = [Double](repeating: 0, count: total)

        // Notes that ring past the end wrap to the start, which makes the loop seamless.
        func pluck(_ midi: Int, at beats: Double, decay: Double, gain: Double, harmonics: [(Double, Double)]) {
            let f = 440 * pow(2, Double(midi - 69) / 12)
            let start = Int(beats * beat * rate)
            for i in 0..<Int(decay * 5 * rate) {
                let t = Double(i) / rate
                var v = 0.0
                for (multiple, amount) in harmonics {
                    v += amount * exp(-t * multiple / (decay * 2)) * sin(2 * .pi * f * multiple * t)
                }
                out[(start + i) % total] += v * gain * min(1, t / 0.004) * exp(-t / decay)
            }
        }

        let bass = [(1.0, 1.0), (2.0, 0.4), (3.0, 0.15)]
        let keys = [(1.0, 1.0), (2.0, 0.3), (4.0, 0.1)]
        let marimba = [(1.0, 1.0), (4.0, 0.35), (10.0, 0.08)]

        let dm = [2, 5, 9, 12], g = [7, 11, 14, 17], c = [0, 4, 7, 11], a = [9, 13, 16, 19]
        let em = [4, 7, 11, 14], f = [5, 9, 12, 16], fm = [5, 8, 12, 14]
        let chords = [dm, g, c, a, dm, g, em, a, f, fm, em, a, dm, g, c, a]
        let rhythms: [[(Double, Int)]] = [
            [(0, 0), (0.5, 1), (1.5, 2), (2.5, 3), (3, 2)],
            [(0, 3), (1, 2), (1.5, 1), (2.5, 2)],
            [(0.5, 1), (1, 2), (1.5, 3), (3, 1), (3.5, 0)],
            [(0, 2), (0.5, 3), (2, 1)],
        ]
        for (bar, chord) in chords.enumerated() {
            let b = Double(bar * 4)
            let root = 36 + chord[0]
            let next = 36 + chords[(bar + 1) % chords.count][0]
            for (i, note) in [root, 36 + chord[1], 36 + chord[2], next + (next > root ? -1 : 1)].enumerated() {
                pluck(note, at: b + Double(i), decay: 0.28, gain: 0.34, harmonics: bass)
            }
            for offbeat in [0.5, 2.5] {
                for tone in chord { pluck(60 + tone % 12, at: b + offbeat, decay: 0.2, gain: 0.07, harmonics: keys) }
            }
            for (time, index) in rhythms[bar % 4] {
                pluck(72 + chord[index], at: b + time, decay: 0.16, gain: 0.2, harmonics: marimba)
            }
        }

        var seed: UInt32 = 7
        var previous = 0.0
        for step in 0..<(16 * 8) {
            let start = Int(Double(step) * 0.5 * beat * rate)
            for i in 0..<Int(0.05 * rate) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Double(seed) / Double(UInt32.max) * 2 - 1
                out[(start + i) % total] += (noise - previous) * (step % 2 == 1 ? 0.045 : 0.02) * exp(-Double(i) / rate / 0.015)
                previous = noise
            }
        }

        let peak = out.map(abs).max() ?? 1
        return out.map { Float($0 / peak * 0.7) }
    }
}
