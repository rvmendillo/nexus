import AVFoundation

/// Procedurally generated, royalty-free background music: a gentle music-box melody over a soft pad.
/// Uses a pentatonic scale so every note sounds pleasant; mood changes key, tempo and brightness.
final class StoryMusic: @unchecked Sendable {
    static let shared = StoryMusic()

    enum Mood: Int { case bright = 0, calm = 1, stormy = 2 }

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let state = SynthState()
    private(set) var isPlaying = false

    func start(mood: Mood) {
        if !isPlaying { state.apply(mood) } else { state.requestedMood = mood.rawValue }
        guard !isPlaying else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
            let s = state
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                for frame in 0..<Int(frameCount) {
                    let v = s.nextSample()
                    for buffer in abl {
                        buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = v
                    }
                }
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.55
            try engine.start()
            source = node
            isPlaying = true
        } catch {
            isPlaying = false
        }
    }

    func setMood(_ mood: Mood) { state.requestedMood = mood.rawValue }

    /// Lowers the music while narration speaks.
    func duck(_ ducked: Bool) { state.targetGain = ducked ? 0.35 : 1.0 }

    func stop() {
        guard isPlaying else { return }
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
        isPlaying = false
    }
}

/// Real-time synth state; touched only from the audio render thread after configuration.
final class SynthState: @unchecked Sendable {
    private let sampleRate = 44_100.0
    private struct Voice { var freq = 0.0; var phase = 0.0; var amp = 0.0; var decay = 0.9999; var active = false }
    private var voices = [Voice](repeating: Voice(), count: 12)
    private var padPhases = [0.0, 0.0, 0.0]
    private var sampleCounter = 0
    private var samplesPerStep = 11_025
    private var step = 0
    private var scale: [Double] = []
    private var chords: [[Double]] = []
    private var rng: UInt64 = 0x1234_5678
    private var gain = 1.0
    var targetGain = 1.0
    var requestedMood = 1
    private var currentMood = -1
    private var brightness = 0.25
    private var padLevel = 0.05

    func apply(_ mood: StoryMusic.Mood) {
        currentMood = mood.rawValue
        requestedMood = mood.rawValue
        let root: Double
        switch mood {
        case .bright:
            root = 523.25 // C5
            scale = [0, 2, 4, 7, 9, 12, 14, 16].map { root * pow(2, Double($0) / 12) }
            chords = [[0, 4, 7], [7, 11, 14], [9, 12, 16], [5, 9, 12]].map { $0.map { 130.81 * pow(2, Double($0) / 12) } }
            samplesPerStep = Int(sampleRate * 60 / 104 / 2)
            brightness = 0.3; padLevel = 0.045
        case .calm:
            root = 440 // A4 major pentatonic
            scale = [0, 2, 4, 7, 9, 12, 14].map { root * pow(2, Double($0) / 12) }
            chords = [[0, 4, 7], [5, 9, 12], [7, 11, 14], [5, 9, 12]].map { $0.map { 110 * pow(2, Double($0) / 12) } }
            samplesPerStep = Int(sampleRate * 60 / 84 / 2)
            brightness = 0.22; padLevel = 0.05
        case .stormy:
            root = 392 // G minor pentatonic
            scale = [0, 3, 5, 7, 10, 12, 15].map { root * pow(2, Double($0) / 12) }
            chords = [[0, 3, 7], [8, 12, 15], [3, 7, 10], [10, 14, 17]].map { $0.map { 98 * pow(2, Double($0) / 12) } }
            samplesPerStep = Int(sampleRate * 60 / 72 / 2)
            brightness = 0.18; padLevel = 0.055
        }
    }

    private func random() -> Double {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Double(rng % 10_000) / 10_000
    }

    private func trigger(_ freq: Double, amp: Double) {
        if let i = voices.firstIndex(where: { !$0.active }) ?? voices.indices.min(by: { voices[$0].amp < voices[$1].amp }) {
            voices[i] = Voice(freq: freq, phase: 0, amp: amp, decay: pow(0.001, 1 / (sampleRate * 1.6)), active: true)
        }
    }

    func nextSample() -> Float {
        if sampleCounter == 0 && requestedMood != currentMood, let m = StoryMusic.Mood(rawValue: requestedMood) { apply(m) }
        guard !scale.isEmpty else { return 0 }
        if sampleCounter == 0 {
            // Melody: mostly stepwise motion across the pentatonic scale, with rests for breathing room.
            if step % 8 != 7 || random() < 0.3 {
                let idx = Int(random() * Double(scale.count)) % scale.count
                trigger(scale[idx], amp: 0.16 + random() * 0.06)
                if step % 4 == 0 { trigger(scale[idx] / 2, amp: 0.07) }
            }
            step += 1
        }
        sampleCounter = (sampleCounter + 1) % samplesPerStep
        gain += (targetGain - gain) * 0.0005
        var out = 0.0
        for i in voices.indices where voices[i].active {
            let p = voices[i].phase
            // bell-like tone: fundamental + soft overtones
            out += voices[i].amp * (sin(p) + brightness * sin(2 * p) + brightness * 0.4 * sin(3.01 * p))
            voices[i].phase += 2 * .pi * voices[i].freq / sampleRate
            if voices[i].phase > 2 * .pi { voices[i].phase -= 2 * .pi }
            voices[i].amp *= voices[i].decay
            if voices[i].amp < 0.0005 { voices[i].active = false }
        }
        let chord = chords[(step / 16) % chords.count]
        for (k, f) in chord.enumerated() {
            padPhases[k] += 2 * .pi * f / sampleRate
            if padPhases[k] > 2 * .pi { padPhases[k] -= 2 * .pi }
            out += padLevel * sin(padPhases[k])
        }
        return Float(tanh(out * gain * 0.9))
    }
}
