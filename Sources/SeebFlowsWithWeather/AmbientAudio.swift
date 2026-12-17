import AVFoundation

/// How loud each ambient layer should be for a condition (0...1).
struct AmbientMix {
    var rain: Float
    var wind: Float

    init(condition: WeatherCondition, windSpeed: Double) {
        switch condition {
        case .clear: (rain, wind) = (0, 0.05)
        case .partlyCloudy: (rain, wind) = (0, 0.08)
        case .cloudy: (rain, wind) = (0, 0.15)
        case .fog: (rain, wind) = (0, 0.06)
        case .drizzle: (rain, wind) = (0.30, 0.08)
        case .rain: (rain, wind) = (0.55, 0.12)
        case .heavyRain: (rain, wind) = (0.85, 0.20)
        case .snow: (rain, wind) = (0, 0.18)
        case .thunderstorm: (rain, wind) = (0.75, 0.25)
        }
        wind *= Float(0.6 + min(windSpeed / 40, 1) * 0.8)
    }

    var isAudible: Bool { rain > 0.001 || wind > 0.001 }
}

/// Synthesised rain, wind and thunder: no audio files to bundle or license.
final class AmbientAudio {
    private let engine = AVAudioEngine()
    private let synth: NoiseSynth
    private var sourceNode: AVAudioSourceNode?
    private var stopWork: DispatchWorkItem?

    init() {
        synth = NoiseSynth(sampleRate: engine.outputNode.outputFormat(forBus: 0).sampleRate)
    }

    func update(mix: AmbientMix, enabled: Bool, volume: Float) {
        let master = volume * volume  // perceptual-ish curve for the slider
        if enabled && mix.isAudible {
            startIfNeeded()
            synth.setTargets(rain: mix.rain * master, wind: mix.wind * master, thunder: master)
        } else {
            synth.setTargets(rain: 0, wind: 0, thunder: 0)
            scheduleStop()
        }
    }

    /// Thunder follows the flash after a short, distance-like delay.
    func thunder() {
        guard engine.isRunning else { return }
        let synth = self.synth
        DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 0.6...2.5)) {
            synth.triggerThunder()
        }
    }

    private func startIfNeeded() {
        stopWork?.cancel()
        stopWork = nil
        guard !engine.isRunning else { return }

        if sourceNode == nil {
            let synth = self.synth
            let format = AVAudioFormat(standardFormatWithSampleRate: synth.sampleRate, channels: 2)!
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
                synth.render(frameCount: Int(frameCount), bufferList: bufferList)
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            sourceNode = node
        }

        do {
            try engine.start()
        } catch {
            NSLog("Seeb Flows With Weather: audio engine failed to start: \(error)")
        }
    }

    /// Let the fade-out finish, then stop the engine so it costs nothing while silent.
    private func scheduleStop() {
        guard engine.isRunning, stopWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.engine.stop()
            self?.stopWork = nil
        }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
}

/// Real-time noise generator. Targets are written from the main thread and read
/// on the audio thread; single Float writes are effectively atomic here.
final class NoiseSynth {
    let sampleRate: Double

    private var targetRain: Float = 0
    private var targetWind: Float = 0
    private var thunderGain: Float = 0
    private var thunderRequested = false

    private var rain: Float = 0
    private var wind: Float = 0
    private var thunderLevel: Float = 0
    private var thunderEnv: Float = 0
    private var gustPhase: Double = 0

    private let smoothing: Float
    private let thunderAttack: Float
    private let thunderDecay: Float
    private var channels = [NoiseChannel(seed: 0x1234_5678), NoiseChannel(seed: 0x8765_4321)]

    init(sampleRate: Double) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 48_000
        smoothing = Float(1 / (1.5 * self.sampleRate))          // ~1.5 s fades
        thunderAttack = Float(1 / (0.12 * self.sampleRate))
        thunderDecay = Float(exp(-1 / (2.2 * self.sampleRate)))
    }

    func setTargets(rain: Float, wind: Float, thunder: Float) {
        targetRain = rain
        targetWind = wind
        thunderGain = thunder
    }

    func triggerThunder() { thunderRequested = true }

    func render(frameCount: Int, bufferList: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if thunderRequested {
            thunderRequested = false
            thunderLevel = .random(in: 0.6...1)
        }

        let gustStep = 2 * Double.pi * 0.07 / sampleRate
        let channelCount = min(buffers.count, channels.count)

        for i in 0..<frameCount {
            rain += (targetRain - rain) * smoothing
            wind += (targetWind - wind) * smoothing

            gustPhase += gustStep
            if gustPhase > 2 * .pi { gustPhase -= 2 * .pi }
            let gust = Float(0.65 + 0.35 * sin(gustPhase))

            thunderEnv += (thunderLevel - thunderEnv) * thunderAttack
            thunderLevel *= thunderDecay
            let thunder = thunderEnv * thunderGain

            for c in 0..<channelCount {
                let sample = channels[c].next(rain: rain, wind: wind * gust, thunder: thunder)
                buffers[c].mData?.assumingMemoryBound(to: Float.self)[i] = sample
            }
        }
    }
}

struct NoiseChannel {
    private var state: UInt32
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0
    private var b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var brown: Float = 0
    private var previousWhite: Float = 0
    private var dropEnv: Float = 0
    private var rumble: Float = 0

    init(seed: UInt32) { state = seed }

    /// xorshift32 — allocation- and lock-free, safe on the audio thread.
    private mutating func white() -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Float(state) / Float(UInt32.max) * 2 - 1
    }

    mutating func next(rain: Float, wind: Float, thunder: Float) -> Float {
        let w = white()

        // Pink noise (Paul Kellet's filter): the bed of the rain.
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        let pink = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11
        b6 = w * 0.115926

        // Brown noise: wind and the source for thunder rumble.
        brown = (brown + 0.02 * w) / 1.02

        // Individual droplets: sparse, quickly decaying high-passed clicks.
        if rain > 0.001, (white() + 1) * 0.5 < rain * 0.0006 {
            dropEnv = 0.3 + (white() + 1) * 0.35
        }
        dropEnv *= 0.992
        let drops = (w - previousWhite) * dropEnv
        previousWhite = w

        rumble += 0.008 * (brown * 3.5 - rumble)

        let sample = rain * (pink * 0.55 + drops * 0.35) + wind * brown * 3 + thunder * rumble * 6
        return max(-1, min(1, sample))
    }
}
