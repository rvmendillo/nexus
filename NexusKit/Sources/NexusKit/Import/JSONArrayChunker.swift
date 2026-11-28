import Foundation

/// Splits a huge top-level JSON array into slices of whole elements without parsing it all at once,
/// so multi-hundred-MB exports (Google My Activity, Spotify history…) import with bounded memory.
enum JSONArrayChunker {
    /// Calls `body` with JSON-array data for every `maxElements` elements. Returns false (without calling
    /// `body`) when the data isn't a top-level array, so the caller can fall back to a normal parse.
    static func forEachChunk(_ data: Data, maxElements: Int = 4_000, _ body: (Data) throws -> Void) rethrows -> Bool {
        let bytes = [UInt8](data)
        var i = 0
        // Skip a UTF-8 BOM and leading whitespace.
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { i = 3 }
        while i < bytes.count, isSpace(bytes[i]) { i += 1 }
        guard i < bytes.count, bytes[i] == UInt8(ascii: "[") else { return false }
        i += 1

        var depth = 0
        var inString = false
        var escaped = false
        var elementStart: Int?
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(maxElements)

        func flush() throws {
            guard !ranges.isEmpty else { return }
            var chunk = Data([UInt8(ascii: "[")])
            for (n, r) in ranges.enumerated() {
                if n > 0 { chunk.append(UInt8(ascii: ",")) }
                chunk.append(contentsOf: bytes[r])
            }
            chunk.append(UInt8(ascii: "]"))
            ranges.removeAll(keepingCapacity: true)
            try body(chunk)
        }

        while i < bytes.count {
            let b = bytes[i]
            if inString {
                if escaped { escaped = false }
                else if b == UInt8(ascii: "\\") { escaped = true }
                else if b == UInt8(ascii: "\"") { inString = false }
                i += 1
                continue
            }
            switch b {
            case UInt8(ascii: "\""):
                inString = true
                if depth == 0 && elementStart == nil { elementStart = i }
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                if depth == 0 && elementStart == nil { elementStart = i }
                depth += 1
            case UInt8(ascii: "}"):
                depth -= 1
            case UInt8(ascii: "]"):
                if depth == 0 {
                    // End of the top-level array.
                    if let s = elementStart { ranges.append(s..<trimEnd(bytes, i)) }
                    try flush()
                    return true
                }
                depth -= 1
            case UInt8(ascii: ","):
                if depth == 0, let s = elementStart {
                    ranges.append(s..<trimEnd(bytes, i))
                    elementStart = nil
                    if ranges.count >= maxElements { try flush() }
                }
            default:
                if depth == 0 && elementStart == nil && !isSpace(b) { elementStart = i }
            }
            i += 1
        }
        // Truncated file: hand over whatever complete elements we found.
        try flush()
        return true
    }

    private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 }

    private static func trimEnd(_ bytes: [UInt8], _ end: Int) -> Int {
        var e = end
        while e > 0, isSpace(bytes[e - 1]) { e -= 1 }
        return e
    }
}
