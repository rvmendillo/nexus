import AVFoundation
import NaturalLanguage

/// Text-to-speech used for reading answers aloud and narrating the storybook.
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    @Published var isSpeaking = false
    @Published var spokenRange: NSRange?
    private let synth = AVSpeechSynthesizer()
    var onFinish: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, rate: Float = 0.47, pitch: Float = 1.05) {
        stop()
        enqueue(text, rate: rate, pitch: pitch)
    }

    /// Speaks after anything already queued (chat bursts arrive as several short messages).
    func enqueue(_ text: String, rate: Float = 0.5, pitch: Float = 1.0) {
        let clean = text.replacingOccurrences(of: "[*_#`>]", with: "", options: .regularExpression)
        guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let u = AVSpeechUtterance(string: clean)
        u.rate = rate
        u.pitchMultiplier = pitch
        u.voice = bestVoice(for: clean)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synth.speak(u)
        isSpeaking = true
    }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        isSpeaking = false
        spokenRange = nil
    }

    private func bestVoice(for text: String) -> AVSpeechSynthesisVoice? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let lang = recognizer.dominantLanguage?.rawValue ?? "en"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(lang == "tl" ? "fil" : lang) }
        return voices.first { $0.quality == .premium } ?? voices.first { $0.quality == .enhanced } ?? voices.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in self.spokenRange = characterRange }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.spokenRange = nil
            self.onFinish?()
        }
    }
}
