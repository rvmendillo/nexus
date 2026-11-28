import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's built-in on-device language model (Apple Intelligence, iOS 26+). No download, no key.
enum AppleIntelligence {
    enum Status: Equatable {
        case available, notEnabled, notEligible, notReady, unsupportedOS, unknown(String)

        var isAvailable: Bool { self == .available }
        var message: String {
            switch self {
            case .available: return "Ready on this iPhone"
            case .notEnabled: return "Turn on Apple Intelligence in Settings to use it"
            case .notEligible: return "This device doesn't support Apple Intelligence"
            case .notReady: return "Apple Intelligence is still downloading its model"
            case .unsupportedOS: return "Requires iOS 26 or later"
            case .unknown(let s): return s.isEmpty ? "Unavailable" : s
            }
        }
    }

    static func status() -> Status {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled: return .notEnabled
                case .deviceNotEligible: return .notEligible
                case .modelNotReady: return .notReady
                @unknown default: return .unknown(String(describing: reason))
                }
            @unknown default:
                return .unknown("")
            }
        }
        #endif
        return .unsupportedOS
    }

    /// Apple's model has a ~4K-token window; keep prompts comfortably inside it.
    static let maxPromptCharacters = 9_000

    static func stream(instructions: String, prompt: String, temperature: Double = 0.7, maxTokens: Int = 900) -> AsyncThrowingStream<String, Error> {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return AsyncThrowingStream { continuation in
                let task = Task {
                    do {
                        let session = LanguageModelSession(instructions: String(instructions.prefix(3_000)))
                        let options = GenerationOptions(temperature: temperature, maximumResponseTokens: maxTokens)
                        var previous = ""
                        let stream = session.streamResponse(to: String(prompt.suffix(maxPromptCharacters)), options: options)
                        for try await snapshot in stream {
                            let content = snapshot.content
                            if content.hasPrefix(previous) {
                                let delta = String(content.dropFirst(previous.count))
                                if !delta.isEmpty { continuation.yield(delta) }
                                previous = content
                            } else {
                                continuation.yield(content)
                                previous += content
                            }
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
        #endif
        return AsyncThrowingStream { $0.finish(throwing: AIError.appleIntelligenceUnavailable) }
    }
}

enum AIError: LocalizedError {
    case noModel
    case noVisionModel
    case appleIntelligenceUnavailable
    case insufficientMemory(String)

    var errorDescription: String? {
        switch self {
        case .noModel: return "No AI model is ready yet. Download a model in AI Models (Qwen3.5 2B is a great start) or turn on Apple Intelligence."
        case .noVisionModel: return "To look at images, download a vision model such as Qwen3.5 2B or LFM2.5-VL in AI Models."
        case .appleIntelligenceUnavailable: return "Apple Intelligence isn't available on this device right now."
        case .insufficientMemory(let name): return "\(name) needs more memory than is free right now. Close other apps or choose a smaller model."
        }
    }
}
