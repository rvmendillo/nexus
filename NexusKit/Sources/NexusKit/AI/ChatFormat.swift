import Foundation

/// A single turn of a chat conversation sent to a local model.
public struct ChatTurn: Hashable, Sendable {
    public enum Role: String, Sendable { case system, user, assistant }
    public var role: Role
    public var content: String

    public init(role: Role, content: String) { self.role = role; self.content = content }

    public static func system(_ text: String) -> ChatTurn { .init(role: .system, content: text) }
    public static func user(_ text: String) -> ChatTurn { .init(role: .user, content: text) }
    public static func assistant(_ text: String) -> ChatTurn { .init(role: .assistant, content: text) }
}

/// Prompt formats for the model families NEXUS ships presets for. Detected from the GGUF's
/// `tokenizer.chat_template` (falling back to `general.architecture`) so imported GGUFs work too.
public enum ChatFormat: String, Codable, Sendable, CaseIterable {
    case chatml, chatmlNoThink, gemma, gemma4, llama3, phi, mistral, granite

    public static func detect(template: String?, architecture: String?) -> ChatFormat {
        let t = template ?? ""
        if t.contains("<|turn>") { return .gemma4 }
        if t.contains("<start_of_turn>") { return .gemma }
        if t.contains("<|start_header_id|>") { return .llama3 }
        if t.contains("<|start_of_role|>") { return .granite }
        if t.contains("[INST]") { return .mistral }
        if t.contains("<|assistant|>") && t.contains("<|end|>") { return .phi }
        if t.contains("<|im_start|>") { return t.contains("<think>") ? .chatmlNoThink : .chatml }
        let arch = (architecture ?? "").lowercased()
        if arch.hasPrefix("gemma4") { return .gemma4 }
        if arch.hasPrefix("gemma") { return .gemma }
        if arch == "llama" { return .llama3 }
        if arch.hasPrefix("phi") { return .phi }
        if arch.hasPrefix("granite") { return .granite }
        if arch.hasPrefix("mistral") { return .mistral }
        if arch.hasPrefix("qwen3") || arch.hasPrefix("qwen35") || arch == "smollm3" { return .chatmlNoThink }
        return .chatml
    }

    /// Strings that end an assistant turn if the model does not emit an end-of-generation token.
    public var stopStrings: [String] {
        switch self {
        case .chatml, .chatmlNoThink: return ["<|im_end|>", "<|im_start|>", "<|endoftext|>"]
        case .gemma4: return ["<turn|>", "<|turn>"]
        case .gemma: return ["<end_of_turn>", "<start_of_turn>"]
        case .llama3: return ["<|eot_id|>", "<|start_header_id|>", "<|end_of_text|>"]
        case .phi: return ["<|end|>", "<|user|>", "<|assistant|>", "<|endoftext|>"]
        case .mistral: return ["</s>", "[INST]"]
        case .granite: return ["<|end_of_text|>", "<|start_of_role|>"]
        }
    }

    /// Merges consecutive turns with the same role (several templates require strict alternation).
    public static func normalized(_ turns: [ChatTurn]) -> [ChatTurn] {
        var out: [ChatTurn] = []
        for turn in turns where !turn.content.isEmpty || turn.role == .assistant {
            if let last = out.last, last.role == turn.role, turn.role != .system {
                out[out.count - 1].content += "\n\n" + turn.content
            } else {
                out.append(turn)
            }
        }
        // Templates expect the first non-system turn to be from the user.
        if let firstNonSystem = out.firstIndex(where: { $0.role != .system }), out[firstNonSystem].role == .assistant {
            out.insert(.user("Hello."), at: firstNonSystem)
        }
        return out
    }

    public func render(_ rawTurns: [ChatTurn], addAssistantPrefix: Bool = true) -> String {
        let turns = ChatFormat.normalized(rawTurns)
        var s = ""
        switch self {
        case .chatml, .chatmlNoThink:
            for t in turns {
                // Past assistant turns keep the empty reasoning block used at generation time, so the
                // re-rendered conversation is a byte-exact extension of what is already in the KV cache.
                let think = self == .chatmlNoThink && t.role == .assistant ? "<think>\n\n</think>\n\n" : ""
                s += "<|im_start|>\(t.role.rawValue)\n\(think)\(t.content)<|im_end|>\n"
            }
            if addAssistantPrefix {
                s += "<|im_start|>assistant\n"
                if self == .chatmlNoThink { s += "<think>\n\n</think>\n\n" }
            }
        case .gemma4:
            for t in turns {
                let role = t.role == .assistant ? "model" : t.role.rawValue
                s += "<|turn>\(role)\n\(t.content.trimmingCharacters(in: .whitespacesAndNewlines))<turn|>\n"
            }
            if addAssistantPrefix { s += "<|turn>model\n" }
        case .gemma:
            var system = ""
            var rest = turns
            if let first = rest.first, first.role == .system {
                system = first.content + "\n\n"
                rest.removeFirst()
            }
            for (i, t) in rest.enumerated() {
                let role = t.role == .assistant ? "model" : "user"
                s += "<start_of_turn>\(role)\n" + (i == 0 ? system : "")
                s += t.content.trimmingCharacters(in: .whitespacesAndNewlines) + "<end_of_turn>\n"
            }
            if rest.isEmpty && !system.isEmpty { s += "<start_of_turn>user\n\(system)<end_of_turn>\n" }
            if addAssistantPrefix { s += "<start_of_turn>model\n" }
        case .llama3:
            for t in turns { s += "<|start_header_id|>\(t.role.rawValue)<|end_header_id|>\n\n\(t.content)<|eot_id|>" }
            if addAssistantPrefix { s += "<|start_header_id|>assistant<|end_header_id|>\n\n" }
        case .phi:
            for t in turns { s += "<|\(t.role.rawValue)|>\(t.content)<|end|>" }
            if addAssistantPrefix { s += "<|assistant|>" }
        case .mistral:
            for t in turns {
                switch t.role {
                case .system: s += "[SYSTEM_PROMPT]\(t.content)[/SYSTEM_PROMPT]"
                case .user: s += "[INST]\(t.content)[/INST]"
                case .assistant: s += "\(t.content)</s>"
                }
            }
        case .granite:
            for t in turns { s += "<|start_of_role|>\(t.role.rawValue)<|end_of_role|>\(t.content)<|end_of_text|>\n" }
            if addAssistantPrefix { s += "<|start_of_role|>assistant<|end_of_role|>" }
        }
        return s
    }
}

/// Incrementally cleans streamed model output: drops reasoning blocks, cuts at stop strings,
/// and holds back partial markers that might still turn into a stop string.
public struct StreamingOutputFilter {
    private var buffer = ""
    private var inThink = false
    public private(set) var stopped = false
    public let stops: [String]
    private let thinkOpen = ["<think>", "<|channel>"]
    private let thinkClose = ["</think>", "<channel|>"]
    private let dropTokens = ["<|im_end|>", "<end_of_turn>", "<turn|>", "<|eot_id|>", "<|end|>", "</s>", "<|end_of_text|>", "<|endoftext|>"]

    public init(stops: [String]) { self.stops = stops }

    /// Feed a new piece; returns text that is safe to show now.
    public mutating func feed(_ piece: String) -> String {
        guard !stopped else { return "" }
        buffer += piece
        var output = ""
        while true {
            if inThink {
                if let close = firstMatch(of: thinkClose, in: buffer) {
                    buffer = String(buffer[close.upperBound...])
                    inThink = false
                    continue
                }
                // keep only a tail long enough to detect a split closing marker
                if buffer.count > 16 { buffer = String(buffer.suffix(16)) }
                return output
            }
            if let open = firstMatch(of: thinkOpen, in: buffer) {
                let before = String(buffer[..<open.lowerBound])
                let (text, hitStop) = cutAtStop(before)
                output += text
                if hitStop { stopped = true; buffer = ""; return output }
                buffer = String(buffer[open.upperBound...])
                inThink = true
                continue
            }
            let (text, hitStop) = cutAtStop(buffer)
            if hitStop {
                output += text
                stopped = true
                buffer = ""
                return output
            }
            // hold back a possible partial marker at the end
            let hold = holdBackLength(buffer)
            let emitEnd = buffer.index(buffer.endIndex, offsetBy: -hold)
            output += String(buffer[..<emitEnd])
            buffer = String(buffer[emitEnd...])
            return clean(output)
        }
    }

    /// Flush remaining text at the end of generation.
    public mutating func finish() -> String {
        guard !stopped, !inThink else { return "" }
        let (text, _) = cutAtStop(buffer)
        buffer = ""
        return clean(text)
    }

    private func clean(_ s: String) -> String {
        var out = s
        for token in dropTokens where out.contains(token) { out = out.replacingOccurrences(of: token, with: "") }
        return out
    }

    private func cutAtStop(_ s: String) -> (String, Bool) {
        var earliest: Range<String.Index>?
        for stop in stops {
            if let r = s.range(of: stop), earliest == nil || r.lowerBound < earliest!.lowerBound { earliest = r }
        }
        if let r = earliest { return (clean(String(s[..<r.lowerBound])), true) }
        return (s, false)
    }

    private func firstMatch(of markers: [String], in s: String) -> Range<String.Index>? {
        var best: Range<String.Index>?
        for m in markers {
            if let r = s.range(of: m), best == nil || r.lowerBound < best!.lowerBound { best = r }
        }
        return best
    }

    private func holdBackLength(_ s: String) -> Int {
        let markers = stops + thinkOpen + dropTokens
        var hold = 0
        for m in markers {
            let maxLen = min(m.count - 1, s.count)
            if maxLen <= 0 { continue }
            for len in stride(from: maxLen, through: 1, by: -1) where len > hold {
                if s.hasSuffix(String(m.prefix(len))) { hold = len; break }
            }
        }
        return hold
    }
}
