import Foundation
import GRDB

/// One normalized piece of personal data (a message, like, search, event, listen, place …).
public struct Item: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "item"

    public var id: String
    public var source: String
    public var kind: String
    public var timestamp: Double?
    public var title: String?
    public var body: String?
    public var actor: String?
    public var isSelf: Bool?
    public var threadId: String?
    public var counterpart: String?
    public var url: String?
    public var category: String?
    public var value: Double?
    public var lat: Double?
    public var lon: Double?
    public var importId: String?
    public var contentHash: String
    public var meta: String?
    /// True when the source itself says who wrote the record (identity changes never override it).
    public var selfFixed: Bool

    public init(source: SourceKind, kind: ItemKind, timestamp: Double?, title: String? = nil, body: String? = nil,
                actor: String? = nil, isSelf: Bool? = nil, threadId: String? = nil, counterpart: String? = nil,
                url: String? = nil, category: String? = nil, value: Double? = nil, lat: Double? = nil, lon: Double? = nil,
                meta: [String: String]? = nil, identity: [String?]? = nil, selfFixed: Bool = false) {
        self.source = source.rawValue
        self.kind = kind.rawValue
        self.timestamp = timestamp.map { ($0 * 1000).rounded() / 1000 }
        self.title = TextUtils.clean(title).map { TextUtils.truncate($0, 2_000) }
        self.body = TextUtils.clean(body).map { TextUtils.truncate($0, 20_000) }
        self.actor = TextUtils.clean(actor)
        self.isSelf = isSelf
        self.threadId = threadId
        self.counterpart = TextUtils.clean(counterpart)
        self.url = TextUtils.clean(url)
        self.category = TextUtils.clean(category)
        self.value = value
        self.lat = lat
        self.lon = lon
        if let meta, !meta.isEmpty, let data = try? JSONSerialization.data(withJSONObject: meta, options: [.sortedKeys]) {
            self.meta = String(decoding: data, as: UTF8.self)
        } else {
            self.meta = nil
        }
        let ts = self.timestamp.map { String(format: "%.3f", $0) }
        let identityParts: [String?] = identity ?? [
            self.source, self.kind, threadId, ts, self.actor, self.counterpart,
            self.title.map { String($0.prefix(300)) }, self.body.map { String($0.prefix(600)) }, self.url
        ]
        self.id = StableHash.hex(identityParts)
        self.contentHash = StableHash.hex([
            self.source, self.kind, ts, self.title, self.body, self.actor, threadId, self.counterpart, self.url,
            self.category, value.map { String($0) }, lat.map { String($0) }, lon.map { String($0) }, self.meta
        ])
        self.importId = nil
        self.selfFixed = selfFixed && isSelf != nil
    }

    public var sourceKind: SourceKind { SourceKind.from(source) }
    public var itemKind: ItemKind { ItemKind.from(kind) }
    public var date: Date? { timestamp.map { Date(timeIntervalSince1970: $0) } }
    public var text: String { [title, body].compactMap { $0 }.joined(separator: " — ") }
    public var metaDictionary: [String: String] {
        guard let meta, let data = meta.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return dict
    }

    public enum Columns {
        public static let id = Column("id"), source = Column("source"), kind = Column("kind"), timestamp = Column("timestamp")
        public static let actor = Column("actor"), isSelf = Column("isSelf"), threadId = Column("threadId")
        public static let counterpart = Column("counterpart"), category = Column("category"), body = Column("body"), title = Column("title")
    }
}

/// A message thread (DM or group) from any messaging source.
public struct Conversation: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "conversation"
    public var id: String
    public var source: String
    public var title: String
    public var participants: String
    public var isGroup: Bool
    public var messageCount: Int
    public var selfCount: Int
    public var firstTimestamp: Double?
    public var lastTimestamp: Double?

    public init(id: String, source: SourceKind, title: String, participants: [String], isGroup: Bool? = nil) {
        self.id = id
        self.source = source.rawValue
        self.title = title
        var seen = Set<String>()
        let unique = participants.filter { !$0.isEmpty && seen.insert($0).inserted }
        self.participants = (try? String(decoding: JSONSerialization.data(withJSONObject: unique), as: UTF8.self)) ?? "[]"
        self.isGroup = isGroup ?? (unique.count > 2)
        self.messageCount = 0
        self.selfCount = 0
        self.firstTimestamp = nil
        self.lastTimestamp = nil
    }

    public var participantList: [String] {
        (try? JSONSerialization.jsonObject(with: Data(participants.utf8)) as? [String]) ?? []
    }
}

/// Ledger entry for every imported file, used to detect re-imports and report what changed.
public struct ImportRecord: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "importRecord"
    public var id: String
    public var fingerprint: String
    public var fileName: String
    public var fileSize: Int64
    public var sources: String
    public var importedAt: Double
    public var itemCount: Int
    public var inserted: Int
    public var updated: Int
    public var unchanged: Int
    public var mediaCount: Int
    public var note: String?
}

/// A file kept inside NEXUS (imported document, photo, PDF, CSV …) with its analysis.
public struct LibraryFile: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "libraryFile"
    public var id: String
    public var name: String
    public var ext: String
    public var kind: String
    public var size: Int64
    public var relativePath: String
    public var importedAt: Double
    public var createdAt: Double?
    public var extractedText: String?
    public var summary: String?
    public var analysis: String?
    public var analysisLevel: Int
    public var analyzedAt: Double?
    public var tags: String?
    public var lat: Double?
    public var lon: Double?

    public init(id: String, name: String, ext: String, kind: FileKind, size: Int64, relativePath: String, createdAt: Double? = nil) {
        self.id = id
        self.name = name
        self.ext = ext
        self.kind = kind.rawValue
        self.size = size
        self.relativePath = relativePath
        self.importedAt = Date().timeIntervalSince1970
        self.createdAt = createdAt
        self.analysisLevel = 0
    }

    public var fileKind: FileKind { FileKind(rawValue: kind) ?? .other }
}

public enum FileKind: String, Codable, CaseIterable, Sendable {
    case image, pdf, text, csv, json, audio, video, document, archive, model, other

    public static func from(extension ext: String) -> FileKind {
        switch ext.lowercased() {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp": return .image
        case "pdf": return .pdf
        case "txt", "md", "markdown", "rtf", "log", "swift", "py", "js", "ts", "html", "htm", "xml", "yaml", "yml", "ics", "vcf", "mbox", "eml", "srt", "vtt", "c", "cpp", "h", "java", "kt", "go", "rs", "rb", "php", "css", "sh", "toml", "ini", "sql": return .text
        case "csv", "tsv": return .csv
        case "json", "geojson", "jsonl": return .json
        case "mp3", "m4a", "wav", "aac", "caf", "flac", "aiff", "ogg", "opus": return .audio
        case "mp4", "mov", "m4v", "3gp", "avi", "mkv", "webm": return .video
        case "doc", "docx", "pages", "xls", "xlsx", "numbers", "ppt", "pptx", "key", "odt", "ods", "odp", "epub": return .document
        case "zip": return .archive
        case "gguf": return .model
        default: return .other
        }
    }

    public var symbol: String {
        switch self {
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .text: return "doc.text"
        case .csv: return "tablecells"
        case .json: return "curlybraces"
        case .audio: return "waveform"
        case .video: return "film"
        case .document: return "doc"
        case .archive: return "doc.zipper"
        case .model: return "cpu"
        case .other: return "questionmark.folder"
        }
    }
}

public struct ChatSessionRecord: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "chatSession"
    public var id: String
    public var title: String
    public var mode: String
    public var personaKey: String?
    public var createdAt: Double
    public var updatedAt: Double
    public var pinned: Bool

    public init(title: String, mode: String = "assistant", personaKey: String? = nil) {
        self.id = UUID().uuidString
        self.title = title
        self.mode = mode
        self.personaKey = personaKey
        self.createdAt = Date().timeIntervalSince1970
        self.updatedAt = createdAt
        self.pinned = false
    }
}

public struct ChatMessageRecord: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "chatMessage"
    public var id: String
    public var sessionId: String
    public var role: String
    public var text: String
    public var createdAt: Double
    public var attachments: String?
    public var citations: String?
    public var engine: String?
    public var promptText: String?

    public init(sessionId: String, role: String, text: String, attachments: [String] = [], engine: String? = nil) {
        self.id = UUID().uuidString
        self.sessionId = sessionId
        self.role = role
        self.text = text
        self.createdAt = Date().timeIntervalSince1970
        self.attachments = attachments.isEmpty ? nil : (try? String(decoding: JSONSerialization.data(withJSONObject: attachments), as: UTF8.self))
        self.engine = engine
    }

    public var attachmentIds: [String] {
        guard let attachments else { return [] }
        return (try? JSONSerialization.jsonObject(with: Data(attachments.utf8)) as? [String]) ?? []
    }
}

public struct AnalysisRecord: Codable, FetchableRecord, PersistableRecord, Sendable {
    public static let databaseTableName = "analysis"
    public var key: String
    public var json: String
    public var dataVersion: Int
    public var computedAt: Double
}

public struct KVRecord: Codable, FetchableRecord, PersistableRecord, Sendable {
    public static let databaseTableName = "kv"
    public var key: String
    public var value: String
}

public struct JournalEntry: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "journalEntry"
    public var id: String
    public var createdAt: Double
    public var text: String
    public var mood: Int
    public var tags: String?
    public var reflection: String?

    public init(text: String, mood: Int, tags: [String] = []) {
        self.id = UUID().uuidString
        self.createdAt = Date().timeIntervalSince1970
        self.text = text
        self.mood = mood
        self.tags = tags.isEmpty ? nil : tags.joined(separator: ",")
    }
}

public struct Goal: Codable, FetchableRecord, PersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "goal"
    public var id: String
    public var title: String
    public var detail: String?
    public var area: String
    public var createdAt: Double
    public var targetDate: Double?
    public var progress: Double
    public var status: String
    public var origin: String
    public var evidence: String?

    public init(title: String, detail: String? = nil, area: String, origin: String = "user", evidence: String? = nil) {
        self.id = UUID().uuidString
        self.title = title
        self.detail = detail
        self.area = area
        self.createdAt = Date().timeIntervalSince1970
        self.progress = 0
        self.status = "active"
        self.origin = origin
        self.evidence = evidence
    }
}
