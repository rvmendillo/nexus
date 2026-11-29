import Foundation
import GRDB

/// The on-device knowledge vault: a single SQLite database (WAL) with full-text search.
public final class VaultStore: @unchecked Sendable {
    public let writer: any DatabaseWriter
    public let url: URL?

    public struct UpsertResult: Sendable, Equatable {
        public var inserted = 0
        public var updated = 0
        public var unchanged = 0
        public init() {}
        public var total: Int { inserted + updated + unchanged }
        public static func + (a: UpsertResult, b: UpsertResult) -> UpsertResult {
            var r = a
            r.inserted += b.inserted; r.updated += b.updated; r.unchanged += b.unchanged
            return r
        }
    }

    public static func open(at url: URL) throws -> VaultStore {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA cache_size = -16000")
            try db.execute(sql: "PRAGMA temp_store = MEMORY")
        }
        let pool = try DatabasePool(path: url.path, configuration: config)
        let store = VaultStore(writer: pool, url: url)
        try store.migrate()
        return store
    }

    public static func inMemory() throws -> VaultStore {
        let store = VaultStore(writer: try DatabaseQueue(), url: nil)
        try store.migrate()
        return store
    }

    init(writer: any DatabaseWriter, url: URL?) {
        self.writer = writer
        self.url = url
    }

    // MARK: Schema

    private func migrate() throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "item") { t in
                t.primaryKey("id", .text)
                t.column("source", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("timestamp", .double)
                t.column("title", .text)
                t.column("body", .text)
                t.column("actor", .text)
                t.column("isSelf", .boolean)
                t.column("threadId", .text)
                t.column("counterpart", .text)
                t.column("url", .text)
                t.column("category", .text)
                t.column("value", .double)
                t.column("lat", .double)
                t.column("lon", .double)
                t.column("importId", .text)
                t.column("contentHash", .text).notNull()
                t.column("meta", .text)
                t.column("selfFixed", .boolean).notNull().defaults(to: false)
            }
            try db.execute(sql: """
                CREATE INDEX item_ts ON item(timestamp);
                CREATE INDEX item_source_kind ON item(source, kind);
                CREATE INDEX item_kind_ts ON item(kind, timestamp);
                CREATE INDEX item_thread ON item(threadId, timestamp);
                CREATE INDEX item_actor ON item(actor);
                CREATE INDEX item_counterpart ON item(counterpart);
                """)
            try db.create(virtualTable: "itemFts", using: FTS5()) { t in
                t.synchronize(withTable: "item")
                t.tokenizer = .unicode61()
                t.column("title")
                t.column("body")
                t.column("actor")
                t.column("counterpart")
            }
            try db.create(table: "conversation") { t in
                t.primaryKey("id", .text)
                t.column("source", .text).notNull()
                t.column("title", .text).notNull()
                t.column("participants", .text).notNull()
                t.column("isGroup", .boolean).notNull()
                t.column("messageCount", .integer).notNull().defaults(to: 0)
                t.column("selfCount", .integer).notNull().defaults(to: 0)
                t.column("firstTimestamp", .double)
                t.column("lastTimestamp", .double)
            }
            try db.create(table: "importRecord") { t in
                t.primaryKey("id", .text)
                t.column("fingerprint", .text).notNull().indexed()
                t.column("fileName", .text).notNull()
                t.column("fileSize", .integer).notNull()
                t.column("sources", .text).notNull()
                t.column("importedAt", .double).notNull()
                t.column("itemCount", .integer).notNull()
                t.column("inserted", .integer).notNull()
                t.column("updated", .integer).notNull()
                t.column("unchanged", .integer).notNull()
                t.column("mediaCount", .integer).notNull()
                t.column("note", .text)
            }
            try db.create(table: "libraryFile") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("ext", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("size", .integer).notNull()
                t.column("relativePath", .text).notNull()
                t.column("importedAt", .double).notNull()
                t.column("createdAt", .double)
                t.column("extractedText", .text)
                t.column("summary", .text)
                t.column("analysis", .text)
                t.column("analysisLevel", .integer).notNull().defaults(to: 0)
                t.column("analyzedAt", .double)
                t.column("tags", .text)
                t.column("lat", .double)
                t.column("lon", .double)
            }
            try db.create(virtualTable: "fileFts", using: FTS5()) { t in
                t.synchronize(withTable: "libraryFile")
                t.tokenizer = .unicode61()
                t.column("name")
                t.column("extractedText")
                t.column("summary")
            }
            try db.create(table: "chatSession") { t in
                t.primaryKey("id", .text)
                t.column("title", .text).notNull()
                t.column("mode", .text).notNull()
                t.column("personaKey", .text)
                t.column("createdAt", .double).notNull()
                t.column("updatedAt", .double).notNull()
                t.column("pinned", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "chatMessage") { t in
                t.primaryKey("id", .text)
                t.column("sessionId", .text).notNull().indexed().references("chatSession", onDelete: .cascade)
                t.column("role", .text).notNull()
                t.column("text", .text).notNull()
                t.column("createdAt", .double).notNull()
                t.column("attachments", .text)
                t.column("citations", .text)
                t.column("engine", .text)
                t.column("promptText", .text)
            }
            try db.create(table: "analysis") { t in
                t.primaryKey("key", .text)
                t.column("json", .text).notNull()
                t.column("dataVersion", .integer).notNull()
                t.column("computedAt", .double).notNull()
            }
            try db.create(table: "kv") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
            try db.create(table: "journalEntry") { t in
                t.primaryKey("id", .text)
                t.column("createdAt", .double).notNull()
                t.column("text", .text).notNull()
                t.column("mood", .integer).notNull()
                t.column("tags", .text)
                t.column("reflection", .text)
            }
            try db.create(table: "goal") { t in
                t.primaryKey("id", .text)
                t.column("title", .text).notNull()
                t.column("detail", .text)
                t.column("area", .text).notNull()
                t.column("createdAt", .double).notNull()
                t.column("targetDate", .double)
                t.column("progress", .double).notNull()
                t.column("status", .text).notNull()
                t.column("origin", .text).notNull()
                t.column("evidence", .text)
            }
        }
        try migrator.migrate(writer)
    }

    // MARK: Items

    /// Inserts new items, updates changed ones (same identity, different content) and counts
    /// identical re-imports as unchanged. A known `isSelf` is never overwritten with "unknown".
    @discardableResult
    public func upsert(_ items: [Item], importId: String? = nil) throws -> UpsertResult {
        guard !items.isEmpty else { return UpsertResult() }
        var unique: [String: Item] = [:]
        unique.reserveCapacity(items.count)
        for var item in items {
            item.importId = importId
            unique[item.id] = item
        }
        let batch = Array(unique.values)
        return try writer.write { db in
            var result = UpsertResult()
            var existing: [String: String] = [:]
            for chunk in stride(from: 0, to: batch.count, by: 400) {
                let slice = batch[chunk..<min(chunk + 400, batch.count)]
                let placeholders = Array(repeating: "?", count: slice.count).joined(separator: ",")
                let rows = try Row.fetchAll(db, sql: "SELECT id, contentHash FROM item WHERE id IN (\(placeholders))",
                                            arguments: StatementArguments(slice.map { $0.id }))
                for row in rows { existing[row["id"]] = row["contentHash"] }
            }
            let insert = try db.cachedStatement(sql: """
                INSERT INTO item (id, source, kind, timestamp, title, body, actor, isSelf, threadId, counterpart, url, category, value, lat, lon, importId, contentHash, meta, selfFixed)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            let update = try db.cachedStatement(sql: """
                UPDATE item SET source = ?, kind = ?, timestamp = ?, title = ?, body = ?, actor = ?, isSelf = COALESCE(?, isSelf),
                threadId = ?, counterpart = ?, url = ?, category = ?, value = ?, lat = ?, lon = ?, importId = ?, contentHash = ?, meta = ?,
                selfFixed = MAX(selfFixed, ?)
                WHERE id = ?
                """)
            for item in batch {
                if let hash = existing[item.id] {
                    if hash == item.contentHash {
                        result.unchanged += 1
                    } else {
                        try update.execute(arguments: [item.source, item.kind, item.timestamp, item.title, item.body, item.actor, item.isSelf,
                                                       item.threadId, item.counterpart, item.url, item.category, item.value, item.lat, item.lon,
                                                       item.importId, item.contentHash, item.meta, item.selfFixed, item.id])
                        result.updated += 1
                    }
                } else {
                    try insert.execute(arguments: [item.id, item.source, item.kind, item.timestamp, item.title, item.body, item.actor, item.isSelf,
                                                   item.threadId, item.counterpart, item.url, item.category, item.value, item.lat, item.lon,
                                                   item.importId, item.contentHash, item.meta, item.selfFixed])
                    result.inserted += 1
                }
            }
            return result
        }
    }

    public func upsert(conversations: [Conversation]) throws {
        guard !conversations.isEmpty else { return }
        try writer.write { db in
            for c in conversations {
                if var existing = try Conversation.fetchOne(db, key: c.id) {
                    let merged = Set(existing.participantList).union(c.participantList)
                    existing.title = c.title.isEmpty ? existing.title : c.title
                    existing.participants = (try? String(decoding: JSONSerialization.data(withJSONObject: Array(merged).sorted()), as: UTF8.self)) ?? existing.participants
                    existing.isGroup = existing.isGroup || c.isGroup
                    try existing.update(db)
                } else {
                    try c.insert(db)
                }
            }
        }
    }

    /// Recomputes message counts and date ranges for conversations.
    public func refreshConversationStats(ids: [String]? = nil) throws {
        try writer.write { db in
            let filter = ids.map { list -> String in
                list.isEmpty ? "WHERE 0" : "WHERE id IN (\(list.map { "'\($0.replacingOccurrences(of: "'", with: "''"))'" }.joined(separator: ",")))"
            } ?? ""
            try db.execute(sql: """
                UPDATE conversation SET
                  messageCount = (SELECT count(*) FROM item WHERE item.threadId = conversation.id AND item.kind = 'message'),
                  selfCount = (SELECT count(*) FROM item WHERE item.threadId = conversation.id AND item.kind = 'message' AND item.isSelf = 1),
                  firstTimestamp = (SELECT min(timestamp) FROM item WHERE item.threadId = conversation.id),
                  lastTimestamp = (SELECT max(timestamp) FROM item WHERE item.threadId = conversation.id)
                \(filter)
                """)
        }
    }

    public func itemCount() throws -> Int {
        try writer.read { db in try Item.fetchCount(db) }
    }

    public func item(id: String) throws -> Item? {
        try writer.read { db in try Item.fetchOne(db, key: id) }
    }

    public func items(sql: String, arguments: StatementArguments = StatementArguments()) throws -> [Item] {
        try writer.read { db in try Item.fetchAll(db, sql: sql, arguments: arguments) }
    }

    /// A random meaningful moment the user wrote or shared (Memory Lane). Uses a random rowid start,
    /// so it stays instant on vaults with millions of records.
    public func randomMoment(seed: UInt64? = nil) throws -> Item? {
        let filter = """
            body IS NOT NULL AND length(body) BETWEEN 25 AND 420 AND timestamp IS NOT NULL AND isSelf = 1
            AND kind IN ('message','post','comment','note','journal','email','aiChat')
            """
        return try writer.read { db in
            guard let maxRow = try Int64.fetchOne(db, sql: "SELECT max(rowid) FROM item"), maxRow > 0 else { return nil }
            let r = seed.map { Int64($0 % UInt64(maxRow)) } ?? Int64.random(in: 0...maxRow)
            if let hit = try Item.fetchOne(db, sql: "SELECT * FROM item WHERE rowid >= ? AND \(filter) ORDER BY rowid LIMIT 1", arguments: [r]) { return hit }
            return try Item.fetchOne(db, sql: "SELECT * FROM item WHERE \(filter) LIMIT 1")
        }
    }

    /// Reverse-chronological page of items with optional filters.
    public func timeline(before: Double? = nil, after: Double? = nil, sources: [String] = [], kinds: [String] = [], limit: Int = 120) throws -> [Item] {
        var clauses = ["timestamp IS NOT NULL"]
        var args: [DatabaseValueConvertible?] = []
        if let before { clauses.append("timestamp < ?"); args.append(before) }
        if let after { clauses.append("timestamp >= ?"); args.append(after) }
        if !sources.isEmpty { clauses.append("source IN (\(Array(repeating: "?", count: sources.count).joined(separator: ",")))"); args += sources }
        if !kinds.isEmpty { clauses.append("kind IN (\(Array(repeating: "?", count: kinds.count).joined(separator: ",")))"); args += kinds }
        args.append(limit)
        return try writer.read { db in
            try Item.fetchAll(db, sql: "SELECT * FROM item WHERE \(clauses.joined(separator: " AND ")) ORDER BY timestamp DESC LIMIT ?",
                              arguments: StatementArguments(args))
        }
    }

    /// Full-text search ranked by BM25 with a recency tie-breaker.
    public func search(_ query: String, limit: Int = 40, kinds: [String] = []) throws -> [Item] {
        guard let pattern = FTS5Pattern(matchingAnyTokenIn: query) else { return [] }
        var sql = "SELECT item.* FROM item JOIN itemFts ON itemFts.rowid = item.rowid WHERE itemFts MATCH ?"
        var args: [DatabaseValueConvertible?] = [pattern]
        if !kinds.isEmpty {
            sql += " AND item.kind IN (\(Array(repeating: "?", count: kinds.count).joined(separator: ",")))"
            args += kinds
        }
        sql += " ORDER BY bm25(itemFts, 2.0, 1.0, 0.6, 0.6) LIMIT ?"
        args.append(limit)
        return try writer.read { db in try Item.fetchAll(db, sql: sql, arguments: StatementArguments(args)) }
    }

    /// How often the user used a word or phrase, month by month (their own messages, posts, notes…).
    public struct WordTrend: Sendable {
        public var term: String
        public var months: [NamedCount]
        public var total: Int
        public var first: Item?
        public var last: Item?
        public var examples: [Item]
    }

    public func wordTrend(_ term: String, examples: Int = 6) throws -> WordTrend? {
        let cleaned = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let pattern = FTS5Pattern(matchingPhrase: cleaned) else { return nil }
        let base = "FROM item JOIN itemFts ON itemFts.rowid = item.rowid WHERE itemFts MATCH ? AND item.isSelf = 1 AND item.timestamp IS NOT NULL"
        return try writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT strftime('%Y-%m', item.timestamp, 'unixepoch') AS m, count(*) AS c \(base) GROUP BY m ORDER BY m", arguments: [pattern])
            let months = rows.map { NamedCount(name: $0["m"], count: $0["c"]) }
            let total = months.reduce(0) { $0 + $1.count }
            let first = try Item.fetchOne(db, sql: "SELECT item.* \(base) ORDER BY item.timestamp ASC LIMIT 1", arguments: [pattern])
            let last = try Item.fetchOne(db, sql: "SELECT item.* \(base) ORDER BY item.timestamp DESC LIMIT 1", arguments: [pattern])
            let samples = try Item.fetchAll(db, sql: "SELECT item.* \(base) ORDER BY item.timestamp DESC LIMIT ?", arguments: [pattern, examples])
            return WordTrend(term: cleaned, months: months, total: total, first: first, last: last, examples: samples)
        }
    }

    public func searchFiles(_ query: String, limit: Int = 20) throws -> [LibraryFile] {
        guard let pattern = FTS5Pattern(matchingAnyTokenIn: query) else { return [] }
        return try writer.read { db in
            try LibraryFile.fetchAll(db, sql: """
                SELECT libraryFile.* FROM libraryFile JOIN fileFts ON fileFts.rowid = libraryFile.rowid
                WHERE fileFts MATCH ? ORDER BY bm25(fileFts) LIMIT ?
                """, arguments: [pattern, limit])
        }
    }

    public struct Count: Sendable, Hashable, Codable {
        public var key: String
        public var count: Int
    }

    public func counts(by column: String, whereClause: String = "1") throws -> [Count] {
        let allowed: Set<String> = ["source", "kind", "category", "actor", "counterpart"]
        guard allowed.contains(column) else { return [] }
        return try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT \(column) AS k, count(*) AS c FROM item WHERE \(whereClause) AND \(column) IS NOT NULL GROUP BY \(column) ORDER BY c DESC")
                .map { Count(key: $0["k"], count: $0["c"]) }
        }
    }

    public func dateRange() throws -> (Double, Double)? {
        try writer.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT min(timestamp) AS a, max(timestamp) AS b FROM item WHERE timestamp IS NOT NULL"),
                  let a: Double = row["a"], let b: Double = row["b"] else { return nil }
            return (a, b)
        }
    }

    public func conversations(limit: Int = 500) throws -> [Conversation] {
        try writer.read { db in
            try Conversation.fetchAll(db, sql: "SELECT * FROM conversation WHERE messageCount > 0 ORDER BY messageCount DESC LIMIT ?", arguments: [limit])
        }
    }

    public func messages(threadId: String, limit: Int = 5_000) throws -> [Item] {
        try writer.read { db in
            try Item.fetchAll(db, sql: "SELECT * FROM item WHERE threadId = ? AND kind = 'message' ORDER BY timestamp ASC LIMIT ?", arguments: [threadId, limit])
        }
    }

    // MARK: Identity

    /// Recomputes which messages the user wrote, from their names/aliases (case- and accent-insensitive).
    public func applyIdentity(aliases: [String]) throws {
        let keys = Set((aliases + ["You"]).map(TextUtils.personKey).filter { !$0.isEmpty })
        try writer.write { db in
            let rows = try Row.fetchAll(db, sql: "SELECT DISTINCT actor FROM item WHERE actor IS NOT NULL AND kind IN ('message','email')")
            let selfActors = rows.compactMap { $0["actor"] as String? }.filter { keys.contains(TextUtils.personKey($0)) }
            try db.execute(sql: "UPDATE item SET isSelf = 0 WHERE kind = 'message' AND actor IS NOT NULL AND selfFixed = 0")
            for chunk in stride(from: 0, to: selfActors.count, by: 300) {
                let slice = Array(selfActors[chunk..<min(chunk + 300, selfActors.count)])
                try db.execute(sql: "UPDATE item SET isSelf = 1 WHERE kind IN ('message','email') AND selfFixed = 0 AND actor IN (\(Array(repeating: "?", count: slice.count).joined(separator: ",")))",
                               arguments: StatementArguments(slice))
            }
        }
        try refreshConversationStats()
    }

    public struct ActorStat: Sendable, Hashable, Codable {
        public var name: String
        public var threads: Int
        public var messages: Int
    }

    /// People who appear as message authors, with how many distinct threads they appear in.
    public func actorStats(limit: Int = 30) throws -> (stats: [ActorStat], totalThreads: Int) {
        try writer.read { db in
            let total = try Int.fetchOne(db, sql: "SELECT count(DISTINCT threadId) FROM item WHERE kind = 'message'") ?? 0
            let stats = try Row.fetchAll(db, sql: """
                SELECT actor, count(DISTINCT threadId) AS t, count(*) AS n FROM item
                WHERE kind = 'message' AND actor IS NOT NULL GROUP BY actor ORDER BY t DESC, n DESC LIMIT ?
                """, arguments: [limit]).map { ActorStat(name: $0["actor"], threads: $0["t"], messages: $0["n"]) }
            return (stats, total)
        }
    }

    // MARK: Key-value & analysis cache

    public func string(_ key: String) -> String? {
        try? writer.read { db in try String.fetchOne(db, sql: "SELECT value FROM kv WHERE key = ?", arguments: [key]) }
    }

    public func set(_ value: String?, for key: String) {
        try? writer.write { db in
            if let value {
                try db.execute(sql: "INSERT INTO kv(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", arguments: [key, value])
            } else {
                try db.execute(sql: "DELETE FROM kv WHERE key = ?", arguments: [key])
            }
        }
    }

    public func codable<T: Decodable>(_ type: T.Type, for key: String) -> T? {
        guard let s = string(key), let data = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public func setCodable<T: Encodable>(_ value: T?, for key: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else { set(nil, for: key); return }
        set(String(decoding: data, as: UTF8.self), for: key)
    }

    public var dataVersion: Int { Int(string("dataVersion") ?? "0") ?? 0 }

    @discardableResult
    public func bumpDataVersion() -> Int {
        let v = dataVersion + 1
        set(String(v), for: "dataVersion")
        return v
    }

    public func saveAnalysis<T: Encodable>(_ value: T, key: String, version: Int? = nil) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let record = AnalysisRecord(key: key, json: String(decoding: data, as: UTF8.self), dataVersion: version ?? dataVersion, computedAt: Date().timeIntervalSince1970)
        try? writer.write { db in try record.save(db) }
    }

    public func loadAnalysis<T: Decodable>(_ type: T.Type, key: String) -> (value: T, version: Int, computedAt: Date)? {
        guard let record = try? writer.read({ db in try AnalysisRecord.fetchOne(db, key: key) }),
              let value = try? JSONDecoder().decode(T.self, from: Data(record.json.utf8)) else { return nil }
        return (value, record.dataVersion, Date(timeIntervalSince1970: record.computedAt))
    }

    public func clearAnalyses() {
        try? writer.write { db in _ = try AnalysisRecord.deleteAll(db) }
    }

    // MARK: Ledger

    public func importRecord(fingerprint: String) throws -> ImportRecord? {
        try writer.read { db in
            try ImportRecord.fetchOne(db, sql: "SELECT * FROM importRecord WHERE fingerprint = ? ORDER BY importedAt DESC LIMIT 1", arguments: [fingerprint])
        }
    }

    public func importHistory(limit: Int = 200) throws -> [ImportRecord] {
        try writer.read { db in try ImportRecord.fetchAll(db, sql: "SELECT * FROM importRecord ORDER BY importedAt DESC LIMIT ?", arguments: [limit]) }
    }

    public func save(_ record: ImportRecord) throws {
        try writer.write { db in try record.save(db) }
    }

    // MARK: Deletion

    public func deleteItems(source: String) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM item WHERE source = ?", arguments: [source])
            try db.execute(sql: "DELETE FROM conversation WHERE source = ?", arguments: [source])
        }
        bumpDataVersion()
    }

    public func eraseAll() throws {
        try writer.write { db in
            for table in ["item", "conversation", "importRecord", "libraryFile", "chatMessage", "chatSession", "analysis", "journalEntry", "goal"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
            try db.execute(sql: "DELETE FROM kv WHERE key NOT LIKE 'pref.%'")
        }
    }
}
