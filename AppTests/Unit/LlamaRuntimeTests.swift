import XCTest
import NexusKit
@testable import NEXUS

/// Exercises the real llama.cpp runtime end to end with a ~1 MB model (TinyStories 260K, CPU only):
/// load, tokenize, stream, and a follow-up turn that extends the cached prompt.
final class LlamaRuntimeTests: XCTestCase {
    static let modelURL = URL(string: "https://huggingface.co/ggml-org/models/resolve/main/tinyllamas/stories260K.gguf")!

    func tinyModel() async throws -> URL {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("stories260K.gguf")
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        let (tmp, response) = try await URLSession.shared.download(from: LlamaRuntimeTests.modelURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw XCTSkip("Test model download unavailable") }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    @MainActor
    func testTinyModelStreamsAndReusesCacheAcrossTurns() async throws {
        let path = try await tinyModel().path
        let config = LlamaEngine.Configuration(contextLength: 512, batchSize: 64, threads: 2, gpuLayers: 0, mmprojPath: nil)
        let engine = try await LlamaEngine.load(path: path, configuration: config)
        XCTAssertGreaterThan(engine.info.parameterCount, 0)
        XCTAssertEqual(engine.info.contextLength, 512)
        XCTAssertGreaterThan(engine.countTokens("Once upon a time there was a little cat."), 3)

        var sampling = LlamaEngine.Sampling.precise
        sampling.maxTokens = 32
        sampling.seed = 7
        let turns: [ChatTurn] = [.system("You tell short stories."), .user("Once upon a time")]
        var first = ""
        for try await piece in engine.stream(turns: turns, sampling: sampling) { first += piece }

        // The follow-up extends the evaluated prompt (fast path); it must stream without errors too.
        var second = ""
        let followUp = turns + [.assistant(first), .user("What happened next?")]
        for try await piece in engine.stream(turns: followUp, sampling: sampling) { second += piece }
        XCTAssertFalse((first + second).isEmpty, "the model produced no text in two turns")

        // A prompt longer than the context window must fail cleanly, not crash.
        let huge = String(repeating: "cat dog bird ", count: 400)
        do {
            for try await _ in engine.stream(turns: [.user(huge)], sampling: sampling) {}
            XCTFail("expected promptTooLong")
        } catch LlamaEngineError.promptTooLong {
            // expected
        }
    }
}
