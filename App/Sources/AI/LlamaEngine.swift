import Foundation
import llama
import NexusKit

/// Packed 8-bit RGB pixels, the input format of the llama.cpp multimodal projector.
struct RGBImage: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
}

enum LlamaEngineError: LocalizedError {
    case modelLoadFailed(String)
    case contextCreateFailed
    case tokenizeFailed
    case decodeFailed(Int32)
    case visionNotSupported
    case visionEncodeFailed(Int32)
    case promptTooLong(Int, Int)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .modelLoadFailed(let name): return "Couldn't open the model \(name). The file may be incomplete or not a GGUF model."
        case .contextCreateFailed: return "The model couldn't start. Try a smaller model or close other apps to free memory."
        case .tokenizeFailed: return "The model couldn't read that text."
        case .decodeFailed(let code): return "The model stopped unexpectedly (code \(code))."
        case .visionNotSupported: return "This model can't look at images. Choose a vision model (for example Qwen3.5) in AI Models."
        case .visionEncodeFailed(let code): return "The model couldn't process the image (code \(code))."
        case .promptTooLong(let n, let max): return "That request is too long for the model (\(n) of \(max) tokens)."
        case .cancelled: return "Stopped."
        }
    }
}

/// Thread-confined wrapper around one llama.cpp model + context (+ optional mtmd vision projector).
/// Every llama.cpp call runs on the engine's private serial queue.
final class LlamaEngine: @unchecked Sendable {
    struct Configuration: Sendable {
        var contextLength: Int = 4096
        var batchSize: Int = 512
        var threads: Int = LlamaEngine.recommendedThreads
        var gpuLayers: Int32 = 999
        var mmprojPath: String?
    }

    struct Sampling: Sendable {
        var maxTokens: Int = 900
        var temperature: Float = 0.7
        var topK: Int32 = 40
        var topP: Float = 0.92
        var minP: Float = 0.05
        var repeatPenalty: Float = 1.08
        var repeatLastN: Int32 = 128
        var seed: UInt32 = UInt32.random(in: 1..<UInt32.max)

        static let balanced = Sampling()
        static let precise = Sampling(maxTokens: 700, temperature: 0.3, topK: 30, topP: 0.85)
        static let creative = Sampling(maxTokens: 1100, temperature: 0.9, topK: 60, topP: 0.95)
    }

    struct Info: Sendable {
        var architecture: String
        var summary: String
        var parameterCount: UInt64
        var sizeBytes: UInt64
        var trainContext: Int
        var contextLength: Int
        var format: ChatFormat
        var isRecurrent: Bool
        var hasVision: Bool
        var hasAudio: Bool
    }

    static var recommendedThreads: Int {
        max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))
    }

    private static let backend: Void = {
        llama_backend_init()
        llama_log_set({ level, text, _ in
            #if DEBUG
            if level.rawValue >= GGML_LOG_LEVEL_ERROR.rawValue, let text { fputs(String(cString: text), stderr) }
            #endif
        }, nil)
        mtmd_helper_log_set({ level, text, _ in
            #if DEBUG
            if level.rawValue >= GGML_LOG_LEVEL_ERROR.rawValue, let text { fputs(String(cString: text), stderr) }
            #endif
        }, nil)
    }()

    let path: String
    private(set) var info: Info
    private let queue: DispatchQueue
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private var mctx: OpaquePointer?
    private var batch: OpaquePointer?
    private var cached: [llama_token] = []
    private var cacheValid = true
    /// Exact text (prompt + raw generated pieces) that `cached` was produced from.
    private var cachedText = ""
    private let batchSize: Int

    // MARK: Loading

    static func load(path: String, configuration: Configuration, progress: (@Sendable (Double) -> Void)? = nil) async throws -> LlamaEngine {
        let queue = DispatchQueue(label: "nexus.llama.engine", qos: .userInitiated)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let engine = try LlamaEngine(path: path, configuration: configuration, queue: queue, progress: progress)
                    continuation.resume(returning: engine)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private final class ProgressBox {
        let report: (@Sendable (Double) -> Void)?
        init(_ report: (@Sendable (Double) -> Void)?) { self.report = report }
    }

    private init(path: String, configuration: Configuration, queue: DispatchQueue, progress: (@Sendable (Double) -> Void)?) throws {
        _ = LlamaEngine.backend
        self.path = path
        self.queue = queue
        self.batchSize = max(32, configuration.batchSize)

        var mparams = llama_model_default_params()
        mparams.n_gpu_layers = configuration.gpuLayers
        mparams.load_mode = LLAMA_LOAD_MODE_MMAP
        let box = Unmanaged.passRetained(ProgressBox(progress))
        defer { box.release() }
        mparams.progress_callback = { value, userData in
            if let userData {
                Unmanaged<ProgressBox>.fromOpaque(userData).takeUnretainedValue().report?(Double(value))
            }
            return true
        }
        mparams.progress_callback_user_data = box.toOpaque()

        guard let model = llama_model_load_from_file(path, mparams) else {
            throw LlamaEngineError.modelLoadFailed((path as NSString).lastPathComponent)
        }
        self.model = model
        self.vocab = llama_model_get_vocab(model)

        let trainContext = Int(llama_model_n_ctx_train(model))
        let nCtx = max(512, min(configuration.contextLength, trainContext > 0 ? trainContext : configuration.contextLength))

        var cparams = llama_context_default_params()
        cparams.n_ctx = UInt32(nCtx)
        cparams.n_batch = UInt32(batchSize)
        cparams.n_ubatch = UInt32(min(batchSize, 512))
        cparams.n_seq_max = 1
        cparams.n_threads = Int32(configuration.threads)
        cparams.n_threads_batch = Int32(configuration.threads)
        cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
        cparams.no_perf = true

        guard let ctx = llama_init_from_model(model, cparams) else {
            llama_model_free(model)
            self.model = nil
            throw LlamaEngineError.contextCreateFailed
        }
        self.ctx = ctx
        self.batch = llama_batch_ext_init(ctx)

        let template = llama_model_chat_template(model, nil).map { String(cString: $0) }
        let architecture = LlamaEngine.metaString(model, key: "general.architecture") ?? "unknown"
        var descBuffer = [CChar](repeating: 0, count: 256)
        _ = llama_model_desc(model, &descBuffer, descBuffer.count)
        let summary = String(cString: descBuffer)

        var hasVision = false
        var hasAudio = false
        if let mmproj = configuration.mmprojPath, FileManager.default.fileExists(atPath: mmproj) {
            var mp = mtmd_context_params_default()
            mp.use_gpu = true
            mp.n_threads = Int32(configuration.threads)
            mp.print_timings = false
            mp.warmup = false
            if let mctx = mtmd_init_from_file(mmproj, model, mp) {
                self.mctx = mctx
                hasVision = mtmd_support_vision(mctx)
                hasAudio = mtmd_support_audio(mctx)
            }
        }

        self.info = Info(
            architecture: architecture,
            summary: summary,
            parameterCount: llama_model_n_params(model),
            sizeBytes: llama_model_size(model),
            trainContext: trainContext,
            contextLength: Int(llama_n_ctx(ctx)),
            format: ChatFormat.detect(template: template, architecture: architecture),
            isRecurrent: llama_model_is_recurrent(model) || llama_model_is_hybrid(model),
            hasVision: hasVision,
            hasAudio: hasAudio
        )
    }

    deinit {
        if let mctx { mtmd_free(mctx) }
        if let batch { llama_batch_ext_free(batch) }
        if let ctx { llama_free(ctx) }
        if let model { llama_model_free(model) }
    }

    private static func metaString(_ model: OpaquePointer, key: String) -> String? {
        var buffer = [CChar](repeating: 0, count: 512)
        let n = llama_model_meta_val_str(model, key, &buffer, buffer.count)
        guard n >= 0 else { return nil }
        if Int(n) >= buffer.count {
            buffer = [CChar](repeating: 0, count: Int(n) + 1)
            _ = llama_model_meta_val_str(model, key, &buffer, buffer.count)
        }
        return String(cString: buffer)
    }

    // MARK: Public API

    /// Number of tokens a text would take, used to budget prompts before generation.
    func countTokens(_ text: String) -> Int {
        queue.sync { (try? tokenize(text, addSpecial: false).count) ?? text.utf8.count / 3 }
    }

    /// Clears the KV cache (e.g. when the app is backgrounded or memory is low).
    func resetCache() {
        queue.async { [self] in
            if let ctx { llama_memory_clear(llama_get_memory(ctx), true) }
            cached.removeAll()
            cachedText = ""
            cacheValid = true
        }
    }

    final class CancelToken: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func cancel() { lock.lock(); value = true; lock.unlock() }
    }

    /// Streams the assistant reply for a conversation. Images require a loaded vision projector.
    func stream(turns: [ChatTurn], images: [RGBImage] = [], sampling: Sampling = .balanced) -> AsyncThrowingStream<String, Error> {
        let token = CancelToken()
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in token.cancel() }
            queue.async { [self] in
                do {
                    try self.run(turns: turns, images: images, sampling: sampling, cancel: token) { piece in
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    // MARK: Generation (runs on `queue`)

    private func run(turns: [ChatTurn], images: [RGBImage], sampling: Sampling, cancel: CancelToken, emit: (String) -> Void) throws {
        guard let ctx, let vocab else { throw LlamaEngineError.contextCreateFailed }
        let nCtx = Int(llama_n_ctx(ctx))
        let memory = llama_get_memory(ctx)
        var nPast: Int

        if images.isEmpty || mctx == nil || !info.hasVision {
            if !images.isEmpty { throw LlamaEngineError.visionNotSupported }
            let prompt = info.format.render(turns)
            var tokens: [llama_token]
            if cacheValid, !cached.isEmpty, !cachedText.isEmpty, prompt.hasPrefix(cachedText) {
                // Fast path: the new conversation extends what's already evaluated — only tokenize the delta.
                tokens = cached + (try tokenize(String(prompt.dropFirst(cachedText.count)), addSpecial: false))
            } else {
                tokens = try tokenize(prompt, addSpecial: true)
            }
            guard tokens.count < nCtx - 8 else { throw LlamaEngineError.promptTooLong(tokens.count, nCtx) }

            var common = 0
            if cacheValid {
                let limit = min(cached.count, tokens.count)
                while common < limit && cached[common] == tokens[common] { common += 1 }
            }
            if common >= tokens.count { common = tokens.count - 1 }
            if !cacheValid || common < cached.count {
                if !cacheValid || !llama_memory_seq_rm(memory, 0, llama_pos(common), -1) {
                    llama_memory_clear(memory, true)
                    common = 0
                }
            }
            cached = Array(tokens[..<common])
            cacheValid = true
            cachedText = ""
            try decode(Array(tokens[common...]), startPos: common, cancel: cancel)
            cached = tokens
            cachedText = prompt
            nPast = tokens.count
        } else {
            guard let mctx else { throw LlamaEngineError.visionNotSupported }
            llama_memory_clear(memory, true)
            cached.removeAll()
            cachedText = ""
            cacheValid = false

            let marker = String(cString: mtmd_default_marker())
            var withMarkers = turns
            if let idx = withMarkers.lastIndex(where: { $0.role == .user }) {
                withMarkers[idx].content = String(repeating: marker + "\n", count: images.count) + withMarkers[idx].content
            }
            let prompt = info.format.render(withMarkers)

            var bitmaps: [OpaquePointer?] = images.map { image in
                image.pixels.withUnsafeBufferPointer { mtmd_bitmap_init(UInt32(image.width), UInt32(image.height), $0.baseAddress) }
            }
            defer { for b in bitmaps { if let b { mtmd_bitmap_free(b) } } }
            guard let chunks = mtmd_input_chunks_init() else { throw LlamaEngineError.visionEncodeFailed(-1) }
            defer { mtmd_input_chunks_free(chunks) }

            let rc: Int32 = prompt.withCString { cString in
                var input = mtmd_input_text(text: cString, text_len: strlen(cString), add_special: true, parse_special: true)
                return bitmaps.withUnsafeMutableBufferPointer { buffer in
                    mtmd_tokenize(mctx, chunks, &input, UnsafePointer(buffer.baseAddress), buffer.count)
                }
            }
            guard rc == 0 else { throw LlamaEngineError.visionEncodeFailed(rc) }
            let needed = Int(mtmd_helper_get_n_tokens(chunks))
            guard needed < nCtx - 32 else { throw LlamaEngineError.promptTooLong(needed, nCtx) }
            if cancel.isCancelled { throw LlamaEngineError.cancelled }

            var newPast: llama_pos = 0
            let erc = mtmd_helper_eval_chunks(mctx, ctx, chunks, 0, 0, Int32(batchSize), true, &newPast)
            guard erc == 0 else { throw LlamaEngineError.visionEncodeFailed(erc) }
            nPast = Int(newPast)
        }

        let sampler = makeSampler(sampling, vocab: vocab)
        defer { llama_sampler_free(sampler) }
        var filter = StreamingOutputFilter(stops: info.format.stopStrings)
        var utf8 = UTF8Accumulator()
        var generated = 0
        // Raw bytes of every token that made it into the KV cache, so `cachedText` mirrors `cached` exactly.
        var decodedBytes: [UInt8] = []

        while generated < sampling.maxTokens && nPast < nCtx - 1 {
            if cancel.isCancelled { break }
            let token = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            let bytes = piece(token, vocab: vocab)
            let text = utf8.append(bytes)
            if !text.isEmpty {
                let visible = filter.feed(text)
                if !visible.isEmpty { emit(visible) }
                if filter.stopped { break }
            }
            try decode([token], startPos: nPast, cancel: cancel)
            if cacheValid {
                cached.append(token)
                decodedBytes += bytes
            }
            nPast += 1
            generated += 1
        }
        if cacheValid, !cachedText.isEmpty {
            // Invalid/partial UTF-8 can't be matched as text next turn; fall back to token-prefix reuse.
            if let generatedText = String(bytes: decodedBytes, encoding: .utf8) { cachedText += generatedText } else { cachedText = "" }
        }
        let rest = filter.feed(utf8.flush()) + filter.finish()
        if !rest.isEmpty { emit(rest) }
    }

    private func decode(_ tokens: [llama_token], startPos: Int, cancel: CancelToken) throws {
        guard let ctx, let batch, !tokens.isEmpty else { return }
        var start = 0
        var pos = llama_pos(startPos)
        while start < tokens.count {
            if cancel.isCancelled && tokens.count > 1 { throw LlamaEngineError.cancelled }
            let end = min(start + batchSize, tokens.count)
            llama_batch_ext_clear(batch)
            for i in start..<end {
                let idx = llama_batch_ext_add_token(batch, 0, tokens[i])
                guard idx >= 0 else { throw LlamaEngineError.decodeFailed(idx) }
                var p = pos
                _ = llama_batch_ext_set_pos(batch, idx, &p)
                pos += 1
                if i == tokens.count - 1 { _ = llama_batch_ext_set_output_logits(batch, idx, true) }
            }
            let rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard rc == 0 else {
                cacheValid = false
                throw LlamaEngineError.decodeFailed(rc)
            }
            start = end
        }
    }

    private func tokenize(_ text: String, addSpecial: Bool) throws -> [llama_token] {
        guard let vocab else { throw LlamaEngineError.tokenizeFailed }
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 16)
        var n = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), addSpecial, true)
        if n < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-n) + 16)
            n = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), addSpecial, true)
        }
        guard n >= 0 else { throw LlamaEngineError.tokenizeFailed }
        return Array(tokens.prefix(Int(n)))
    }

    private func piece(_ token: llama_token, vocab: OpaquePointer) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var n = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, true)
        if n < 0 {
            buffer = [CChar](repeating: 0, count: Int(-n) + 8)
            n = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, true)
        }
        guard n > 0 else { return [] }
        return buffer.prefix(Int(n)).map { UInt8(bitPattern: $0) }
    }

    private func makeSampler(_ s: Sampling, vocab: OpaquePointer) -> UnsafeMutablePointer<llama_sampler> {
        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())!
        llama_sampler_chain_add(chain, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), s.repeatLastN, s.repeatPenalty, 0, 0))
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(s.topK))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(s.topP, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_min_p(s.minP, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(s.temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(s.seed))
        return chain
    }
}
