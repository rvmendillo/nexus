import Foundation

public enum TextUtils {
    /// Meta (Facebook/Instagram/Messenger) JSON exports store UTF-8 bytes as Latin-1 escapes
    /// ("Ã©" instead of "é", "ð\u{9f}\u{98}\u{82}" instead of "😂"). Re-decodes such strings.
    public static func fixMojibake(_ s: String) -> String {
        guard !s.isEmpty else { return s }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.utf8.count)
        var sawHigh = false
        for scalar in s.unicodeScalars {
            guard scalar.value < 256 else { return s }   // genuine Unicode already
            if scalar.value >= 0x80 { sawHigh = true }
            bytes.append(UInt8(scalar.value))
        }
        guard sawHigh else { return s }
        if let decoded = String(bytes: bytes, encoding: .utf8) { return decoded }
        return s
    }

    /// Removes tags, scripts and styles from HTML and decodes common entities.
    public static func stripHTML(_ html: String) -> String {
        var s = html
        for pattern in ["(?is)<script.*?</script>", "(?is)<style.*?</style>", "(?is)<head.*?</head>"] {
            s = s.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>|</p>|</div>|</li>|</tr>|</h[1-6]>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        let named: [String: String] = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–", "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”", "&ldquo;": "“"]
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        if out.contains("&#") {
            let regex = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);")
            let ns = out as NSString
            var result = ""
            var last = 0
            regex?.enumerateMatches(in: out, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let match else { return }
                result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                let code = ns.substring(with: match.range(at: 1))
                let value = code.hasPrefix("x") || code.hasPrefix("X") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                if let value, let scalar = Unicode.Scalar(value) { result.append(Character(scalar)) }
                last = match.range.location + match.range.length
            }
            result += ns.substring(from: last)
            out = result
        }
        return out
    }

    /// Canonical key for a person's name (case/diacritic-insensitive, collapses whitespace).
    public static func personKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}@._ ]", with: "", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    public static func clean(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    public static func truncate(_ s: String, _ max: Int) -> String {
        s.count <= max ? s : String(s.prefix(max - 1)) + "…"
    }

    /// Lower-cased word tokens (letters, digits, apostrophes); keeps non-Latin scripts.
    public static func words(_ s: String) -> [String] {
        var result: [String] = []
        var current = ""
        for ch in s.lowercased() {
            if ch.isLetter || ch.isNumber || ch == "'" || ch == "’" {
                current.append(ch == "’" ? "'" : ch)
            } else if !current.isEmpty {
                result.append(current.trimmingCharacters(in: CharacterSet(charactersIn: "'")))
                current = ""
            }
        }
        if !current.isEmpty { result.append(current.trimmingCharacters(in: CharacterSet(charactersIn: "'"))) }
        return result.filter { !$0.isEmpty }
    }

    public static func isEmoji(_ c: Character) -> Bool {
        guard let first = c.unicodeScalars.first else { return false }
        if first.properties.isEmojiPresentation { return true }
        return c.unicodeScalars.count > 1 && first.properties.isEmoji && first.value > 0x238C
    }

    public static func emojis(in s: String) -> [Character] { s.filter(isEmoji) }

    public static func firstURL(in s: String) -> String? {
        guard let r = s.range(of: "https?://[^\\s\"'<>]+", options: .regularExpression) else { return nil }
        return String(s[r])
    }
}
