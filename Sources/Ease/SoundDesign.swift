import AVFoundation
import AppKit

/// Ease's own sound palette, synthesised at runtime (no audio files to ship):
/// soft glass-bell chimes through a little hall reverb, plus an optional ambient bed during breaks.
@MainActor
final class SoundDesign {
    static let shared = SoundDesign()

    enum Cue: CaseIterable {
        case headsUp, breakStart, breakEnd, step, nudge, snooze, skip

        var title: String {
            switch self {
            case .headsUp: return "Heads-up"
            case .breakStart: return "Break starts"
            case .breakEnd: return "Welcome back"
            case .step: return "Next step"
            case .nudge: return "Look away"
            case .snooze: return "Snooze"
            case .skip: return "Skip"
            }
        }
    }

    enum Ambience: String, CaseIterable {
        case off, rain, pad, air
        var title: String {
            switch self {
            case .off: return "None"
            case .rain: return "Soft rain"
            case .pad: return "Warm pad"
            case .air: return "Open air"
            }
        }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private let chimeBus = AVAudioMixerNode()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var cache: [Cue: AVAudioPCMBuffer] = [:]

    private var ambienceNode: AVAudioSourceNode?
    private let ambienceBus = AVAudioMixerNode()
    private let ambienceState = AmbienceState()
    private var fadeTimer: Timer?
    private var idleStop: Timer?

    private init() {
        reverb.loadFactoryPreset(.mediumHall)
        reverb.wetDryMix = 32
        engine.attach(chimeBus)
        engine.attach(reverb)
        engine.attach(ambienceBus)
        engine.connect(chimeBus, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        engine.connect(ambienceBus, to: engine.mainMixerNode, format: format)
        for _ in 0..<4 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: chimeBus, format: format)
            players.append(p)
        }
        ambienceBus.outputVolume = 0
    }

    // MARK: Chimes

    func play(_ cue: Cue, force: Bool = false) {
        guard force || Prefs.soundsOn else { return }
        if Prefs.soundTheme == "system" {
            let name: String
            switch cue {
            case .breakStart: name = Prefs.startSound
            case .breakEnd: name = Prefs.endSound
            case .headsUp: name = "Tink"
            default: return
            }
            if let s = NSSound(named: NSSound.Name(name)) { s.volume = Float(Prefs.volume); s.play() }
            return
        }
        guard ensureRunning() else { return }
        let buffer = cache[cue] ?? render(cue)
        cache[cue] = buffer
        chimeBus.outputVolume = Float(Prefs.volume)
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.stop()
        player.scheduleBuffer(buffer, at: nil)
        player.play()
        scheduleIdleStop(after: Double(buffer.frameLength) / format.sampleRate + 3)
    }

    private struct Note { let freq: Double; let at: Double; let gain: Double; let decay: Double; let pan: Double }

    private func notes(for cue: Cue) -> [Note] {
        // Pentatonic-ish, airy, nothing that sounds like an alarm.
        switch cue {
        case .headsUp:   // a light double "ting" of glass
            return [Note(freq: 1318.5, at: 0, gain: 0.22, decay: 1.4, pan: 0.15),
                    Note(freq: 1975.5, at: 0.12, gain: 0.12, decay: 1.2, pan: -0.15)]
        case .breakStart: // slow descending settle — an exhale
            return [Note(freq: 1174.7, at: 0, gain: 0.26, decay: 3.2, pan: 0.25),
                    Note(freq: 880.0, at: 0.24, gain: 0.26, decay: 3.4, pan: -0.1),
                    Note(freq: 587.3, at: 0.50, gain: 0.30, decay: 4.2, pan: 0.0)]
        case .breakEnd:   // bright rising — welcome back
            return [Note(freq: 659.3, at: 0, gain: 0.24, decay: 2.2, pan: -0.25),
                    Note(freq: 784.0, at: 0.11, gain: 0.22, decay: 2.2, pan: -0.05),
                    Note(freq: 987.8, at: 0.22, gain: 0.22, decay: 2.4, pan: 0.1),
                    Note(freq: 1318.5, at: 0.34, gain: 0.20, decay: 3.0, pan: 0.25)]
        case .step:      // a single soft bowl tone
            return [Note(freq: 523.3, at: 0, gain: 0.18, decay: 2.6, pan: 0),
                    Note(freq: 784.0, at: 0.02, gain: 0.06, decay: 2.0, pan: 0.2)]
        case .nudge:     // a soft low double tap
            return [Note(freq: 392.0, at: 0, gain: 0.16, decay: 0.8, pan: 0),
                    Note(freq: 392.0, at: 0.22, gain: 0.12, decay: 1.0, pan: 0)]
        case .snooze:
            return [Note(freq: 784.0, at: 0, gain: 0.16, decay: 0.9, pan: 0)]
        case .skip:
            return [Note(freq: 880.0, at: 0, gain: 0.14, decay: 0.7, pan: 0.1),
                    Note(freq: 659.3, at: 0.09, gain: 0.14, decay: 0.9, pan: -0.1)]
        }
    }

    /// Additive "glass bell": a few inharmonic partials, a soft 6 ms attack and exponential decays.
    private func render(_ cue: Cue) -> AVAudioPCMBuffer {
        let ns = notes(for: cue)
        let sr = format.sampleRate
        let length = (ns.map { $0.at + $0.decay * 1.6 }.max() ?? 1)
        let frames = AVAudioFrameCount(length * sr)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let left = buffer.floatChannelData![0], right = buffer.floatChannelData![1]
        for i in 0..<Int(frames) { left[i] = 0; right[i] = 0 }

        let partials: [(ratio: Double, amp: Double, decay: Double)] = [
            (1.0, 1.0, 1.0), (2.0, 0.42, 0.6), (2.76, 0.22, 0.42), (5.40, 0.08, 0.22), (0.5, 0.10, 1.2),
        ]
        for n in ns {
            let start = Int(n.at * sr)
            let count = Int(n.decay * 1.6 * sr)
            let lg = sqrt(0.5 * (1 - n.pan)), rg = sqrt(0.5 * (1 + n.pan))
            for i in 0..<count where start + i < Int(frames) {
                let t = Double(i) / sr
                let attack = min(1, t / 0.006)
                var s = 0.0
                for p in partials {
                    s += p.amp * exp(-t / (n.decay * p.decay * 0.45)) * sin(2 * .pi * n.freq * p.ratio * t)
                }
                let v = Float(s * attack * n.gain * 0.5)
                left[start + i] += v * Float(lg)
                right[start + i] += v * Float(rg)
            }
        }
        return buffer
    }

    // MARK: Ambience

    func startAmbience() {
        let kind = Ambience(rawValue: Prefs.ambience) ?? .off
        guard Prefs.soundsOn, kind != .off, ensureRunning() else { return }
        if ambienceNode == nil {
            let state = ambienceState
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, abl -> OSStatus in
                state.render(frameCount: Int(frameCount), buffers: UnsafeMutableAudioBufferListPointer(abl))
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: ambienceBus, format: format)
            ambienceNode = node
        }
        ambienceState.kind = kind
        idleStop?.invalidate()
        fade(to: Float(Prefs.volume) * 0.55, over: 3)
    }

    func stopAmbience() {
        guard ambienceNode != nil else { return }
        fade(to: 0, over: 1.6) { [weak self] in
            self?.ambienceState.kind = .off
            self?.scheduleIdleStop(after: 4)
        }
    }

    private func fade(to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fadeTimer?.invalidate()
        let start = ambienceBus.outputVolume
        let began = Date()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let p = Float(min(1, Date().timeIntervalSince(began) / seconds))
                let eased = p * p * (3 - 2 * p)
                self.ambienceBus.outputVolume = start + (target - start) * eased
                if p >= 1 { timer.invalidate(); done?() }
            }
        }
    }

    // MARK: Engine lifetime (stopped when quiet, so the Mac's audio hardware can sleep)

    private func ensureRunning() -> Bool {
        idleStop?.invalidate()
        if engine.isRunning { return true }
        do { try engine.start(); return true } catch { return false }
    }

    private func scheduleIdleStop(after seconds: Double) {
        idleStop?.invalidate()
        idleStop = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.ambienceState.kind == .off else { return }
                self.engine.pause()
            }
        }
    }
}

/// Generates ambience on the audio thread. Plain class with simple state; written only from main
/// (the `kind` switch), which is fine for a single enum value.
final class AmbienceState: @unchecked Sendable {
    var kind: SoundDesign.Ambience = .off
    private var phase = [Double](repeating: 0, count: 6)
    private var lp1: Float = 0, lp2: Float = 0, lp3: Float = 0, rp1: Float = 0, rp2: Float = 0
    private var t: Double = 0
    private var seed: UInt32 = 0x1234567
    private let sampleRate = 44_100.0

    private func noise() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(Int32(bitPattern: seed)) / Float(Int32.max)
    }

    func render(frameCount: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        guard buffers.count >= 2,
              let l = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let r = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        let kind = self.kind
        for i in 0..<frameCount {
            var sl: Float = 0, sr: Float = 0
            switch kind {
            case .off:
                break
            case .rain:
                // Pink-ish noise with a slow swell, plus sparse brighter droplets.
                let n1 = noise(), n2 = noise()
                lp1 += 0.05 * (n1 - lp1); lp2 += 0.05 * (n2 - lp2)
                let swell = Float(0.75 + 0.25 * sin(t * 0.21))
                sl = (lp1 * 0.9 + n1 * 0.04) * swell
                sr = (lp2 * 0.9 + n2 * 0.04) * swell
                if noise() > 0.99993 { rp1 = 0.25 }
                rp1 *= 0.9985
                rp2 += 0.3 * (noise() * rp1 - rp2)
                sl += rp2; sr += rp2 * 0.7
            case .pad:
                // A soft A-major-9 drone with slow chorus.
                let freqs: [Double] = [110, 164.81, 220, 277.18, 329.63, 493.88]
                let amps: [Double] = [0.30, 0.20, 0.18, 0.12, 0.10, 0.05]
                var a = 0.0, b = 0.0
                for k in 0..<freqs.count {
                    let wobble = 1 + 0.002 * sin(t * (0.13 + Double(k) * 0.07))
                    phase[k] += 2 * .pi * freqs[k] * wobble / sampleRate
                    if phase[k] > 2 * .pi { phase[k] -= 2 * .pi }
                    let s = sin(phase[k]) * amps[k] * (0.7 + 0.3 * sin(t * 0.09 + Double(k)))
                    a += s * (k % 2 == 0 ? 1 : 0.6)
                    b += s * (k % 2 == 0 ? 0.6 : 1)
                }
                sl = Float(a * 0.5); sr = Float(b * 0.5)
            case .air:
                // Very low, wide wind: heavily filtered noise that rises and falls.
                let n1 = noise(), n2 = noise()
                lp1 += 0.012 * (n1 - lp1); lp2 += 0.012 * (n2 - lp2)
                lp3 += 0.012 * (lp1 - lp3)
                let gust = Float(0.55 + 0.45 * sin(t * 0.11) * sin(t * 0.047))
                sl = (lp1 * 2.4 + lp3) * gust
                sr = (lp2 * 2.4 + lp3) * gust
            }
            l[i] = sl
            r[i] = sr
            t += 1 / sampleRate
        }
    }

}
