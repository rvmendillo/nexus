import Foundation

// MARK: - JSON helpers

enum J {
    static func dict(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
    static func arr(_ v: Any?) -> [Any]? { v as? [Any] }
    static func dicts(_ v: Any?) -> [[String: Any]] { (v as? [Any])?.compactMap { $0 as? [String: Any] } ?? [] }
    static func str(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s.isEmpty ? nil : s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }
    static func num(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }
    static func bool(_ v: Any?) -> Bool? {
        switch v {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["true", "yes", "1"].contains(s.lowercased())
        default: return nil
        }
    }
    static func parse(_ data: Data) throws -> Any {
        try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
    /// Timestamp from a JSON value that may be an epoch number or a date string.
    static func time(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return DateParsing.fromEpoch(n.doubleValue) }
        if let s = v as? String { return DateParsing.parse(s) }
        return nil
    }
}

// MARK: - CSV

/// RFC 4180 CSV reader (quoted fields, embedded newlines, BOM, delimiter auto-detect).
public struct CSVTable: Sendable {
    public var header: [String]
    public var rows: [[String]]
    private var index: [String: Int] = [:]

    public init(text: String, maxRows: Int = 2_000_000) {
        var t = text
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        let delimiter = CSVTable.detectDelimiter(t)
        var all = CSVTable.parse(t, delimiter: delimiter, maxRows: maxRows)
        // LinkedIn exports start with "Notes:" lines before the real header
        while let first = all.first, first.count <= 1, all.count > 1 { all.removeFirst() }
        header = (all.first ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        rows = Array(all.dropFirst()).filter { !($0.count == 1 && $0[0].isEmpty) }
        for (i, h) in header.enumerated() { index[CSVTable.norm(h)] = i }
    }

    static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }

    public func has(_ names: String...) -> Bool { names.allSatisfy { index[CSVTable.norm($0)] != nil } }

    public func column(_ names: String...) -> Int? {
        for n in names { if let i = index[CSVTable.norm(n)] { return i } }
        return nil
    }

    public func value(_ row: [String], _ col: Int?) -> String? {
        guard let col, col < row.count else { return nil }
        let v = row[col].trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    static func detectDelimiter(_ text: String) -> Character {
        let firstLine = text.prefix(4_000).split(separator: "\n", maxSplits: 3).first.map(String.init) ?? ""
        let candidates: [Character] = [",", ";", "\t", "|"]
        return candidates.max { a, b in firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count } ?? ","
    }

    static func parse(_ text: String, delimiter: Character, maxRows: Int) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character? = nil
        while true {
            let ch: Character
            if let p = pending { ch = p; pending = nil } else if let n = iterator.next() { ch = n } else { break }
            if inQuotes {
                if ch == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else { inQuotes = false }
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"": if field.isEmpty { inQuotes = true } else { field.append(ch) }
                case delimiter: row.append(field); field = ""
                case "\n", "\r\n":
                    row.append(field); field = ""
                    rows.append(row); row = []
                    if rows.count >= maxRows { return rows }
                case "\r": break
                default: field.append(ch)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

// MARK: - Sink & context

/// Shared state while parsing one import (owner names, platform hint, warnings).
public struct ParseContext {
    public var platform: SourceKind?
    public var ownerKeys: Set<String> = []
    public var ownerIds: Set<String> = []
    public var archiveName: String
    public var entryDate: Double?

    public init(archiveName: String, platform: SourceKind? = nil) {
        self.archiveName = archiveName
        self.platform = platform
    }

    public func isOwner(_ name: String?) -> Bool? {
        guard let name, !ownerKeys.isEmpty else { return nil }
        return ownerKeys.contains(TextUtils.personKey(name))
    }

    public mutating func addOwner(_ name: String?) {
        guard let name = TextUtils.clean(name) else { return }
        ownerKeys.insert(TextUtils.personKey(name))
    }
}

public protocol ItemSink: AnyObject {
    func add(_ item: Item)
    func add(conversation: Conversation)
    func warn(_ message: String)
    func ownerHint(_ name: String)
}

/// Buffers parsed items and writes them to the vault in large transactions.
public final class ImportBatcher: ItemSink {
    private let store: VaultStore
    private let importId: String
    private var buffer: [Item] = []
    private var conversations: [String: Conversation] = [:]
    public private(set) var result = VaultStore.UpsertResult()
    public private(set) var parsed = 0
    public private(set) var warnings: [String] = []
    public private(set) var sources: Set<String> = []
    public private(set) var touchedThreads: Set<String> = []
    public private(set) var ownerHints: [String] = []
    private var flushError: Error?

    public init(store: VaultStore, importId: String) {
        self.store = store
        self.importId = importId
    }

    public func add(_ item: Item) {
        buffer.append(item)
        parsed += 1
        sources.insert(item.source)
        if let t = item.threadId { touchedThreads.insert(t) }
        if buffer.count >= 2_500 { flush() }
    }

    public func add(conversation: Conversation) {
        if var existing = conversations[conversation.id] {
            let merged = Set(existing.participantList).union(conversation.participantList)
            existing.participants = (try? String(decoding: JSONSerialization.data(withJSONObject: Array(merged).sorted()), as: UTF8.self)) ?? existing.participants
            existing.isGroup = existing.isGroup || conversation.isGroup || merged.count > 2
            conversations[conversation.id] = existing
        } else {
            conversations[conversation.id] = conversation
        }
    }

    public func warn(_ message: String) {
        if warnings.count < 50 && !warnings.contains(message) { warnings.append(message) }
    }

    public func ownerHint(_ name: String) {
        if !ownerHints.contains(name) { ownerHints.append(name) }
    }

    public func flush() {
        guard !buffer.isEmpty else { return }
        do {
            result = result + (try store.upsert(buffer, importId: importId))
        } catch {
            flushError = error
            warn("Some records could not be saved: \(error.localizedDescription)")
        }
        buffer.removeAll(keepingCapacity: true)
    }

    public func finish() throws {
        flush()
        try store.upsert(conversations: Array(conversations.values))
        if !touchedThreads.isEmpty { try store.refreshConversationStats(ids: Array(touchedThreads)) }
        if let flushError, result.total == 0 { throw flushError }
    }
}
