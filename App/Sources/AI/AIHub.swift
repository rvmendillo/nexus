import Foundation
import UIKit
import NexusKit
import os

/// The one shared AI runtime for the whole app (Chat, Files, Twin, Storybook, Synthesis…).
/// Keeps a single local model resident, routes vision work to a vision-capable model, falls back
/// to Apple Intelligence, and releases memory when iOS asks.
@MainActor
final class AIHub: ObservableObject {
    static let shared = AIHub()

    enum EngineState: Equatable {
        case idle
        case loading(Double, String)
        case ready(String)
        case failed(String)
    }

    enum Purpose { case chat, analysis, twin, story, vision, council }

    struct CouncilOpinion: Identifiable, Hashable {
        let id = UUID()
        let engine: String
        let text: String
        let seconds: Double
    }

    @Published private(set) var state: EngineState = .idle
    @Published private(set) var loadedModelID: String?
    @Published private(set) var appleStatus: AppleIntelligence.Status = .unknown("")
    @Published private(set) var isGenerating = false
    @Published var preferredModelID: String? = UserDefaults.standard.string(forKey: "ai.preferred") {
        didSet { UserDefaults.standard.set(preferredModelID, forKey: "ai.preferred") }
    }
    @Published var preferAppleIntelligence: Bool = UserDefaults.standard.bool(forKey: "ai.preferApple") {
        didSet { UserDefaults.standard.set(preferAppleIntelligence, forKey: "ai.preferApple") }
    }
    @Published var councilModelIDs: [String] = UserDefaults.standard.stringArray(forKey: "ai.council") ?? [] {
        didSet { UserDefaults.standard.set(councilModelIDs, forKey: "ai.council") }
    }
    @Published var autoLoadOnLaunch: Bool = UserDefaults.standard.object(forKey: "ai.autoload") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoLoadOnLaunch, forKey: "ai.autoload") }
    }

    private var engine: LlamaEngine?
    private var loading: Task<LlamaEngine, Error>?
    private var loadingID: String?

    private init() {
        appleStatus = AppleIntelligence.status()
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleMemoryWarning() }
        }
    }

    // MARK: Status

    func refreshAppleStatus() { appleStatus = AppleIntelligence.status() }

    var installedModels: [ModelSpec] { ModelStore.shared.installedModels }
    var hasLocalModel: Bool { !installedModels.isEmpty }
    var canGenerate: Bool { hasLocalModel || appleStatus.isAvailable }
    var canSee: Bool { installedModels.contains { $0.hasVision } }

    var activeEngineName: String {
        if let id = loadedModelID, let spec = ModelStore.shared.spec(id) { return spec.name }
        if preferAppleIntelligence && appleStatus.isAvailable { return "Apple Intelligence" }
        if let id = bestModelID(needVision: false), let spec = ModelStore.shared.spec(id) { return spec.name }
        if appleStatus.isAvailable { return "Apple Intelligence" }
        return "NEXUS Analytics"
    }

    static var availableMemory: Int64 {
        let free = Int64(os_proc_available_memory())
        return free > 0 ? free : Int64(ProcessInfo.processInfo.physicalMemory) / 2
    }

    func bestModelID(needVision: Bool) -> String? {
        let installed = installedModels
        if let p = preferredModelID, let spec = installed.first(where: { $0.id == p }), !needVision || spec.hasVision { return p }
        if let loaded = loadedModelID, let spec = installed.first(where: { $0.id == loaded }), !needVision || spec.hasVision { return loaded }
        let candidates = installed.filter { !needVision || $0.hasVision }
        let order = ModelCatalog.presets.map { $0.id }
        return candidates.sorted { (order.firstIndex(of: $0.id) ?? 999) < (order.firstIndex(of: $1.id) ?? 999) }.first?.id
    }

    // MARK: Loading

    @discardableResult
    func load(_ modelID: String) async throws -> LlamaEngine {
        if let engine, loadedModelID == modelID { return engine }
        if let loading, loadingID == modelID { return try await loading.value }
        guard let spec = ModelStore.shared.spec(modelID), ModelStore.shared.isInstalled(spec) else { throw AIError.noModel }
        unload()
        let free = AIHub.availableMemory
        var context = spec.contextLength
        if spec.estimatedRAM > free {
            context = 2_048
            let reduced = Int64(Double(spec.totalBytes) * 1.08) + Int64(context) * 120_000
            if reduced > free + 300_000_000 && free > 0 { throw AIError.insufficientMemory(spec.name) }
        } else if free < 3_500_000_000 {
            // Small models leave room for a longer conversation window; big ones keep 4K.
            context = min(context, spec.totalBytes < 2_000_000_000 ? 8_192 : 4_096)
        }
        let path = ModelStore.shared.modelURL(spec).path
        let mmproj = ModelStore.shared.mmprojURL(spec)?.path
        state = .loading(0, spec.name)
        loadingID = modelID
        let config = LlamaEngine.Configuration(contextLength: context, batchSize: 512, threads: LlamaEngine.recommendedThreads, gpuLayers: 999, mmprojPath: mmproj)
        let task = Task<LlamaEngine, Error> {
            try await LlamaEngine.load(path: path, configuration: config) { p in
                Task { @MainActor in
                    if case .loading = AIHub.shared.state { AIHub.shared.state = .loading(p, spec.name) }
                }
            }
        }
        loading = task
        do {
            let e = try await task.value
            engine = e
            loadedModelID = modelID
            loading = nil
            loadingID = nil
            state = .ready(spec.name)
            return e
        } catch {
            loading = nil
            loadingID = nil
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    func unload() {
        engine = nil
        loadedModelID = nil
        if case .loading = state { return }
        state = .idle
    }

    func modelDeleted(_ id: String) {
        if loadedModelID == id { unload() }
        if preferredModelID == id { preferredModelID = nil }
        councilModelIDs.removeAll { $0 == id }
    }

    private func handleMemoryWarning() {
        guard !isGenerating else { return }
        if engine != nil {
            unload()
            state = .failed("Freed AI memory because iOS was running low. It will reload automatically when needed.")
        }
    }

    /// Warm the preferred model at launch so the first chat answer is fast.
    func warmUp() async {
        refreshAppleStatus()
        guard autoLoadOnLaunch, engine == nil, let id = bestModelID(needVision: false) else { return }
        _ = try? await load(id)
    }

    // MARK: Generation

    /// Streams a reply. Chooses a vision model for images, else the preferred local model, else Apple Intelligence.
    func generate(_ turns: [ChatTurn], images: [RGBImage] = [], purpose: Purpose = .chat, sampling: LlamaEngine.Sampling = .balanced) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                isGenerating = true
                defer { isGenerating = false }
                do {
                    let useApple = images.isEmpty && appleStatus.isAvailable && (preferAppleIntelligence || !hasLocalModel)
                    if useApple {
                        let system = turns.first { $0.role == .system }?.content ?? ""
                        let prompt = AIHub.flatten(turns.filter { $0.role != .system })
                        for try await piece in AppleIntelligence.stream(instructions: system, prompt: prompt, temperature: Double(sampling.temperature), maxTokens: sampling.maxTokens) {
                            continuation.yield(piece)
                        }
                        continuation.finish()
                        return
                    }
                    guard let id = bestModelID(needVision: !images.isEmpty) else {
                        throw images.isEmpty ? AIError.noModel : AIError.noVisionModel
                    }
                    let engine = try await load(id)
                    let budget = max(1_500, (engine.info.contextLength - sampling.maxTokens - 300) * 3)
                    var fitted = AIHub.fit(turns, maxCharacters: budget)
                    var shrink = 1
                    while true {
                        do {
                            for try await piece in engine.stream(turns: fitted, images: images, sampling: sampling) {
                                if Task.isCancelled { break }
                                continuation.yield(piece)
                            }
                            break
                        } catch LlamaEngineError.promptTooLong where shrink < 4 {
                            // Dense text (emoji, CJK, code) tokenizes heavier than estimated: trim harder and retry.
                            shrink *= 2
                            fitted = AIHub.fit(turns, maxCharacters: max(800, budget / shrink))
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

    /// Non-streaming convenience.
    func complete(system: String, prompt: String, purpose: Purpose = .analysis, sampling: LlamaEngine.Sampling = .precise, images: [RGBImage] = []) async throws -> String {
        var out = ""
        for try await piece in generate([.system(system), .user(prompt)], images: images, purpose: purpose, sampling: sampling) { out += piece }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// AI Council: several independent engines analyse the same evidence; the chair merges their views.
    func council(question: String, evidence: String, analyticFacts: String, progress: @escaping (String) -> Void) async -> (opinions: [CouncilOpinion], answer: String) {
        var opinions: [CouncilOpinion] = [CouncilOpinion(engine: "NEXUS Analytics", text: analyticFacts, seconds: 0)]
        let prompt = "QUESTION: \(question)\n\nEVIDENCE:\n\(evidence)"
        if appleStatus.isAvailable {
            progress("Asking Apple Intelligence…")
            let t0 = Date()
            var text = ""
            do {
                for try await p in AppleIntelligence.stream(instructions: Prompts.analyst, prompt: String(prompt.prefix(AppleIntelligence.maxPromptCharacters)), temperature: 0.4, maxTokens: 500) { text += p }
                opinions.append(CouncilOpinion(engine: "Apple Intelligence", text: text, seconds: Date().timeIntervalSince(t0)))
            } catch {}
        }
        let primary = bestModelID(needVision: false)
        var members: [String] = []
        if let primary { members.append(primary) }
        for id in councilModelIDs where id != primary && ModelStore.shared.spec(id).map(ModelStore.shared.isInstalled) == true && members.count < 3 { members.append(id) }
        for id in members {
            guard let spec = ModelStore.shared.spec(id) else { continue }
            progress("Consulting \(spec.name)…")
            let t0 = Date()
            do {
                let engine = try await load(id)
                var text = ""
                for try await p in engine.stream(turns: [.system(Prompts.analyst), .user(String(prompt.prefix(9_000)))], sampling: .precise) { text += p }
                opinions.append(CouncilOpinion(engine: spec.name, text: text.trimmingCharacters(in: .whitespacesAndNewlines), seconds: Date().timeIntervalSince(t0)))
            } catch {
                opinions.append(CouncilOpinion(engine: spec.name, text: "Skipped: \(error.localizedDescription)", seconds: 0))
            }
        }
        if let primary, loadedModelID != primary { _ = try? await load(primary) }
        progress("Bringing it all together…")
        let merged = opinions.map { "VIEW (\($0.engine)):\n\($0.text)" }.joined(separator: "\n\n")
        let synthesisPrompt = "QUESTION: \(question)\n\n\(merged)"
        let answer = (try? await complete(system: Prompts.synthesizer, prompt: synthesisPrompt, purpose: .council, sampling: .balanced))
            ?? opinions.dropFirst().first?.text ?? analyticFacts
        return (opinions, answer)
    }

    // MARK: Helpers

    static func flatten(_ turns: [ChatTurn]) -> String {
        turns.map { t in t.role == .user ? "User: \(t.content)" : "Assistant: \(t.content)" }.joined(separator: "\n\n") + "\n\nAssistant:"
    }

    /// Keeps the system prompt and the newest turns within a character budget.
    static func fit(_ turns: [ChatTurn], maxCharacters: Int) -> [ChatTurn] {
        guard let system = turns.first, system.role == .system else { return turns }
        var rest = Array(turns.dropFirst())
        var total = system.content.count + rest.map { $0.content.count }.reduce(0, +)
        while total > maxCharacters && rest.count > 1 {
            total -= rest.removeFirst().content.count
        }
        if total > maxCharacters, var last = rest.last {
            last.content = String(last.content.suffix(max(500, maxCharacters - system.content.count)))
            rest[rest.count - 1] = last
        }
        var sys = system
        if sys.content.count > maxCharacters / 2 { sys.content = String(sys.content.prefix(maxCharacters / 2)) }
        return [sys] + rest
    }
}
