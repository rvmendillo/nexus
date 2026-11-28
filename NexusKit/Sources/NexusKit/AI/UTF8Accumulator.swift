import Foundation

/// Collects raw bytes produced token-by-token by a language model and releases only complete
/// UTF-8 characters, so emoji and non-Latin scripts never render as replacement characters.
public struct UTF8Accumulator: Sendable {
    private var pending: [UInt8] = []

    public init() {}

    public mutating func append(_ bytes: [UInt8]) -> String {
        pending += bytes
        let end = UTF8Accumulator.completePrefixLength(pending)
        guard end > 0 else { return "" }
        let text = String(decoding: pending[..<end], as: UTF8.self)
        pending.removeFirst(end)
        return text
    }

    public mutating func flush() -> String {
        defer { pending.removeAll() }
        return String(decoding: pending, as: UTF8.self)
    }

    /// Length of the longest prefix that does not end in the middle of a multi-byte sequence.
    static func completePrefixLength(_ bytes: [UInt8]) -> Int {
        guard !bytes.isEmpty else { return 0 }
        var i = bytes.count - 1
        var continuation = 0
        while i >= 0 && continuation < 4 {
            let b = bytes[i]
            if b & 0xC0 == 0x80 {
                continuation += 1
                i -= 1
                continue
            }
            let need: Int
            if b >= 0xF0 { need = 4 } else if b >= 0xE0 { need = 3 } else if b >= 0xC0 { need = 2 } else { need = 1 }
            return bytes.count - i < need ? i : bytes.count
        }
        return bytes.count
    }
}
