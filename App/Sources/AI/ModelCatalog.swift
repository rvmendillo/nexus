import Foundation

/// A downloadable on-device model. All presets are public Hugging Face files (no account or API key)
/// with sizes and SHA-256 digests verified against the Hugging Face API.
struct ModelSpec: Identifiable, Codable, Hashable, Sendable {
    enum Capability: String, Codable, Sendable, CaseIterable { case text, vision, multilingual, reasoning, fast, embedding }
    enum Tier: String, Codable, Sendable, CaseIterable {
        case lite, recommended, pro, max
        var label: String {
            switch self {
            case .lite: return "Lite"
            case .recommended: return "Recommended"
            case .pro: return "Pro"
            case .max: return "Max"
            }
        }
    }

    let id: String
    let name: String
    let publisher: String
    let parameters: String
    let quant: String
    let repo: String
    let file: String
    let bytes: Int64
    let sha256: String
    let mmprojFile: String?
    let mmprojBytes: Int64?
    let mmprojSHA256: String?
    let capabilities: [Capability]
    let tier: Tier
    let contextLength: Int
    let summary: String
    let license: String
    var isCustom: Bool = false

    var url: URL { URL(string: "https://huggingface.co/\(repo)/resolve/main/\(file)")! }
    var mmprojURL: URL? { mmprojFile.map { URL(string: "https://huggingface.co/\(repo)/resolve/main/\($0)")! } }
    var totalBytes: Int64 { bytes + (mmprojBytes ?? 0) }
    var hasVision: Bool { mmprojFile != nil }
    /// Rough working-set estimate: weights + projector + KV cache/compute buffers.
    var estimatedRAM: Int64 { Int64(Double(totalBytes) * 1.12) + Int64(contextLength) * 120_000 }
    var displaySize: String { ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file) }
}

enum ModelCatalog {
    static let presets: [ModelSpec] = [
        ModelSpec(id: "qwen35-2b", name: "Qwen3.5 2B", publisher: "Qwen", parameters: "2B", quant: "Q4_K_M",
                  repo: "unsloth/Qwen3.5-2B-GGUF", file: "Qwen3.5-2B-Q4_K_M.gguf", bytes: 1280835840, sha256: "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 668227264, mmprojSHA256: "7035e9cb8d7c6a9681d07eef9a364783e86ea4cd73faab2eabb4f43a101830c7",
                  capabilities: [.text, .vision, .multilingual, .fast], tier: .recommended, contextLength: 8192,
                  summary: "Best all-rounder for iPhone 16 Plus: fast chat, sees images, multilingual (great with Taglish).", license: "Apache-2.0"),
        ModelSpec(id: "qwen35-0.8b", name: "Qwen3.5 0.8B", publisher: "Qwen", parameters: "0.8B", quant: "Q4_K_M",
                  repo: "unsloth/Qwen3.5-0.8B-GGUF", file: "Qwen3.5-0.8B-Q4_K_M.gguf", bytes: 532517120, sha256: "bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 204987232, mmprojSHA256: "56e4c6cfe73b0c82e3e82bc518d7591997e61d81f723fc41a586f4fa69ea2453",
                  capabilities: [.text, .vision, .multilingual, .fast], tier: .lite, contextLength: 8192,
                  summary: "Tiny and very fast. Sees images. Good for quick answers and older iPhones.", license: "Apache-2.0"),
        ModelSpec(id: "lfm25-1.2b", name: "LFM2.5 1.2B", publisher: "Liquid AI", parameters: "1.2B", quant: "Q4_K_M",
                  repo: "LiquidAI/LFM2.5-1.2B-Instruct-GGUF", file: "LFM2.5-1.2B-Instruct-Q4_K_M.gguf", bytes: 730895168, sha256: "b1b3de114215d9507409a662a501a631095a479a419584e8a2ded6304b19b4f5",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .fast], tier: .lite, contextLength: 8192,
                  summary: "Very fast hybrid model — great second opinion in the AI Council.", license: "LFM Open"),
        ModelSpec(id: "llama32-3b", name: "Llama 3.2 3B", publisher: "Meta Llama", parameters: "3B", quant: "Q4_K_M",
                  repo: "bartowski/Llama-3.2-3B-Instruct-GGUF", file: "Llama-3.2-3B-Instruct-Q4_K_M.gguf", bytes: 2019377696, sha256: "6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .multilingual], tier: .recommended, contextLength: 8192,
                  summary: "Reliable instruction-follower; great for the Conversation Twin.", license: "Llama 3.2"),
        ModelSpec(id: "gemma4-e2b", name: "Gemma 4 E2B", publisher: "Google Gemma", parameters: "E2B", quant: "Q4_K_M",
                  repo: "unsloth/gemma-4-E2B-it-GGUF", file: "gemma-4-E2B-it-Q4_K_M.gguf", bytes: 3106738272, sha256: "740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 985654080, mmprojSHA256: "140be8d7849741f88c50757d529b84373ee8e27052cc2236855b537f4a8215fa",
                  capabilities: [.text, .vision, .multilingual], tier: .pro, contextLength: 8192,
                  summary: "Google's on-device Gemma 4. Strong multilingual chat and image understanding.", license: "Apache-2.0"),
        ModelSpec(id: "qwen35-4b", name: "Qwen3.5 4B", publisher: "Qwen", parameters: "4B", quant: "Q4_K_M",
                  repo: "unsloth/Qwen3.5-4B-GGUF", file: "Qwen3.5-4B-Q4_K_M.gguf", bytes: 2740937888, sha256: "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 672423616, mmprojSHA256: "cd88edcf8d031894960bb0c9c5b9b7e1fea6ebee02b9f7ce925a00d12891f864",
                  capabilities: [.text, .vision, .multilingual, .reasoning], tier: .pro, contextLength: 8192,
                  summary: "Higher quality reasoning and writing with vision. Needs more memory.", license: "Apache-2.0"),
        ModelSpec(id: "phi4-mini", name: "Phi-4 mini", publisher: "Microsoft Phi", parameters: "3.8B", quant: "Q4_K_M",
                  repo: "unsloth/Phi-4-mini-instruct-GGUF", file: "Phi-4-mini-instruct-Q4_K_M.gguf", bytes: 2491874272, sha256: "88c00229914083cd112853aab84ed51b87bdf6b9ce42f532d8c85c7c63b1730a",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .reasoning], tier: .pro, contextLength: 8192,
                  summary: "Strong analytical reasoning — good for deep analysis and the AI Council.", license: "MIT"),
        ModelSpec(id: "lfm25-vl-1.6b", name: "LFM2.5-VL 1.6B", publisher: "Liquid AI", parameters: "1.6B", quant: "Q4_K_M",
                  repo: "LiquidAI/LFM2.5-VL-1.6B-GGUF", file: "LFM2.5-VL-1.6B-Q4_K_M.gguf", bytes: 730896256, sha256: "aefc3c97c9eb30d9c0dd6af4c38250f5f5106b57c8cf92de7914c7d0a9c94da2",
                  mmprojFile: "mmproj-LFM2.5-VL-1.6b-Q8_0.gguf", mmprojBytes: 583109888, mmprojSHA256: "2ce89e610c56f3198ece2b86cf61743a08b9307279c89125eb2412ebb908689d",
                  capabilities: [.vision, .text, .fast], tier: .recommended, contextLength: 4096,
                  summary: "Fast vision model for photos, screenshots and scanned pages.", license: "LFM Open"),
        ModelSpec(id: "qwen3vl-2b", name: "Qwen3-VL 2B", publisher: "Qwen", parameters: "2B", quant: "Q4_K_M",
                  repo: "Qwen/Qwen3-VL-2B-Instruct-GGUF", file: "Qwen3VL-2B-Instruct-Q4_K_M.gguf", bytes: 1107409952, sha256: "089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae",
                  mmprojFile: "mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf", mmprojBytes: 445053216, mmprojSHA256: "f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82",
                  capabilities: [.vision, .text, .multilingual], tier: .recommended, contextLength: 4096,
                  summary: "Excellent at reading documents, charts and text in images.", license: "Apache-2.0"),
        ModelSpec(id: "lfm25-2.6b", name: "LFM2.5 2.6B", publisher: "Liquid AI", parameters: "2.6B", quant: "Q4_K_M",
                  repo: "LiquidAI/LFM2.5-2.6B-GGUF", file: "LFM2.5-2.6B-Q4_K_M.gguf", bytes: 1674455040, sha256: "02a8b7e17487d326e46d68ce0ba24211e1b80a14c4cd0597fa73c1cd697f52ed",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .multilingual], tier: .recommended, contextLength: 8192,
                  summary: "Balanced quality and speed with a hybrid architecture.", license: "LFM Open"),
        ModelSpec(id: "smollm3-3b", name: "SmolLM3 3B", publisher: "Hugging Face", parameters: "3B", quant: "Q4_K_M",
                  repo: "ggml-org/SmolLM3-3B-GGUF", file: "SmolLM3-Q4_K_M.gguf", bytes: 1915305312, sha256: "8334b850b7bd46238c16b0c550df2138f0889bf433809008cc17a8b05761863e",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .reasoning, .multilingual], tier: .recommended, contextLength: 8192,
                  summary: "Fully open 3B model with solid reasoning.", license: "Apache-2.0"),
        ModelSpec(id: "granite4-micro", name: "Granite 4.0 Micro", publisher: "IBM Granite", parameters: "3B", quant: "Q4_K_M",
                  repo: "ibm-granite/granite-4.0-micro-GGUF", file: "granite-4.0-micro-Q4_K_M.gguf", bytes: 2099502528, sha256: "97c417dcc0534b0737c74016fb2af083cb17c3b51eaac621192d23961b7024eb",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .reasoning], tier: .recommended, contextLength: 8192,
                  summary: "Precise, businesslike answers; a careful second opinion.", license: "Apache-2.0"),
        ModelSpec(id: "ministral3-3b", name: "Ministral 3 3B", publisher: "Mistral AI", parameters: "3B", quant: "Q4_K_M",
                  repo: "mistralai/Ministral-3-3B-Instruct-2512-GGUF", file: "Ministral-3-3B-Instruct-2512-Q4_K_M.gguf", bytes: 2147023008, sha256: "9ed150d4367e68df0ac8e1540f6ddc65b42d0ee26378329d1ecbca60f93fc5f8",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .multilingual], tier: .recommended, contextLength: 8192,
                  summary: "Mistral's edge model with natural, fluent writing.", license: "Apache-2.0"),
        ModelSpec(id: "gemma3-4b", name: "Gemma 3 4B", publisher: "Google Gemma", parameters: "4B", quant: "Q4_K_M",
                  repo: "unsloth/gemma-3-4b-it-GGUF", file: "gemma-3-4b-it-Q4_K_M.gguf", bytes: 2489894016, sha256: "04a43a22e8d2003deda5acc262f68ec1005fa76c735a9962a8c77042a74a7d19",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 851251328, mmprojSHA256: "731199e016ec5f227b8293fef839899472e0ee4c51adf5f9e5cb66f6558fa142",
                  capabilities: [.text, .vision, .multilingual], tier: .pro, contextLength: 4096,
                  summary: "Gemma 3 with image understanding.", license: "Gemma"),
        ModelSpec(id: "qwen3vl-4b", name: "Qwen3-VL 4B", publisher: "Qwen", parameters: "4B", quant: "Q4_K_M",
                  repo: "Qwen/Qwen3-VL-4B-Instruct-GGUF", file: "Qwen3VL-4B-Instruct-Q4_K_M.gguf", bytes: 2497281664, sha256: "66358cb18bb6b3b1b6675aa412c7a88ef01d228f481184d13668e5201c730a0a",
                  mmprojFile: "mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf", mmprojBytes: 453974304, mmprojSHA256: "30ba2c7dd3127a4561b6cba9d13d0f711c91bdb38742e2f56d73c8cb596bd06d",
                  capabilities: [.vision, .text, .multilingual, .reasoning], tier: .pro, contextLength: 4096,
                  summary: "Stronger visual reasoning for complex images and documents.", license: "Apache-2.0"),
        ModelSpec(id: "gemma3-1b", name: "Gemma 3 1B", publisher: "Google Gemma", parameters: "1B", quant: "Q4_K_M",
                  repo: "unsloth/gemma-3-1b-it-GGUF", file: "gemma-3-1b-it-Q4_K_M.gguf", bytes: 806058272, sha256: "8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .fast], tier: .lite, contextLength: 4096,
                  summary: "Small, quick Gemma for simple chat.", license: "Gemma"),
        ModelSpec(id: "llama32-1b", name: "Llama 3.2 1B", publisher: "Meta Llama", parameters: "1B", quant: "Q4_K_M",
                  repo: "bartowski/Llama-3.2-1B-Instruct-GGUF", file: "Llama-3.2-1B-Instruct-Q4_K_M.gguf", bytes: 807694464, sha256: "6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .fast], tier: .lite, contextLength: 8192,
                  summary: "Compact Llama for fast replies.", license: "Llama 3.2"),
        ModelSpec(id: "lfm25-350m", name: "LFM2.5 350M", publisher: "Liquid AI", parameters: "350M", quant: "Q4_K_M",
                  repo: "LiquidAI/LFM2.5-350M-GGUF", file: "LFM2.5-350M-Q4_K_M.gguf", bytes: 229312224, sha256: "7e6f72643caafc9a68256686638c4d7916f2cec76d1df478d4c3ddcd95a6aed4",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .fast], tier: .lite, contextLength: 4096,
                  summary: "Ultra-small model for instant replies and low-memory devices.", license: "LFM Open"),
        ModelSpec(id: "qwen3-4b", name: "Qwen3 4B", publisher: "Qwen", parameters: "4B", quant: "Q4_K_M",
                  repo: "Qwen/Qwen3-4B-GGUF", file: "Qwen3-4B-Q4_K_M.gguf", bytes: 2497280256, sha256: "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5",
                  mmprojFile: nil, mmprojBytes: nil, mmprojSHA256: nil,
                  capabilities: [.text, .reasoning, .multilingual], tier: .pro, contextLength: 8192,
                  summary: "Previous-generation Qwen with strong reasoning.", license: "Apache-2.0"),
        ModelSpec(id: "gemma4-e4b", name: "Gemma 4 E4B", publisher: "Google Gemma", parameters: "E4B", quant: "Q4_K_M",
                  repo: "unsloth/gemma-4-E4B-it-GGUF", file: "gemma-4-E4B-it-Q4_K_M.gguf", bytes: 4977171584, sha256: "85a896a047553e842f25297ee5b031d64ff30147d9c4af17b1e4b394cd1fab87",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 990372672, mmprojSHA256: "ddf46c21d7078e95338cfc22306b19b276a29a5ad089023449dd54d4b6170a51",
                  capabilities: [.text, .vision, .multilingual, .reasoning], tier: .max, contextLength: 4096,
                  summary: "Bigger Gemma 4 with better reasoning. Heavy on memory.", license: "Apache-2.0"),
        ModelSpec(id: "qwen35-9b", name: "Qwen3.5 9B", publisher: "Qwen", parameters: "9B", quant: "Q4_K_M",
                  repo: "unsloth/Qwen3.5-9B-GGUF", file: "Qwen3.5-9B-Q4_K_M.gguf", bytes: 5680522464, sha256: "03b74727a860a56338e042c4420bb3f04b2fec5734175f4cb9fa853daf52b7e8",
                  mmprojFile: "mmproj-F16.gguf", mmprojBytes: 918166080, mmprojSHA256: "f70dc3509053962b0d0d3ee8a7eacebf5d60aa560cad78254ae8698516ae029f",
                  capabilities: [.text, .vision, .multilingual, .reasoning], tier: .max, contextLength: 4096,
                  summary: "Largest preset. Excellent quality but may exceed iPhone memory — use the ad-hoc IPA with increased memory.", license: "Apache-2.0")
    ]

    static func preset(_ id: String) -> ModelSpec? { presets.first { $0.id == id } }
    static let defaultChatModelID = "qwen35-2b"
}
