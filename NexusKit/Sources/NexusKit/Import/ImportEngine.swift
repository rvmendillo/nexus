import Foundation
import ZIPFoundation

public struct ImportProgress: Sendable {
    public var phase: String
    public var fraction: Double
    public var detail: String
}

public struct ImportOptions: Sendable {
    public var forceRescan = false
    public var maxJSONBytes: Int64 = 400 * 1024 * 1024
    /// JSON files larger than this whose top level is an array are parsed in slices (bounded memory).
    public var chunkedJSONBytes: Int = 48 * 1024 * 1024
    public init(forceRescan: Bool = false) { self.forceRescan = forceRescan }
}

public struct ArchiveEntryRef: Codable, Sendable, Hashable {
    public var path: String
    public var size: Int64
    public var timestamp: Double?
}

public struct ImportSummary: Codable, Sendable {
    public var fileName: String
    public var fingerprint: String
    public var sources: [String]
    public var parsed: Int
    public var inserted: Int
    public var updated: Int
    public var unchanged: Int
    public var conversations: Int
    public var warnings: [String]
    public var alreadyImported: Bool
    public var previousImportDate: Double?
    public var duration: Double
    public var media: [ArchiveEntryRef]
    public var documents: [ArchiveEntryRef]
    public var ownerNames: [String]

    public var headline: String {
        if alreadyImported { return "Already imported" }
        if parsed == 0 { return "No supported records found" }
        return "\(inserted.formatted()) new · \(updated.formatted()) updated · \(unchanged.formatted()) unchanged"
    }
}

public enum ImportError: LocalizedError {
    case unreadable(String)
    case empty
    public var errorDescription: String? {
        switch self {
        case .unreadable(let name): return "NEXUS couldn't open \(name). If it's a ZIP, make sure the download finished; if it came from iCloud, wait until it's fully downloaded."
        case .empty: return "That file didn't contain anything NEXUS can read."
        }
    }
}

/// Turns export archives, folders and files into vault items with dedup and update detection.
public final class ImportEngine: @unchecked Sendable {
    public let store: VaultStore
    public init(store: VaultStore) { self.store = store }

    private static let mediaExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "mp4", "mov", "m4v", "3gp", "webm", "mp3", "m4a", "aac", "wav", "opus", "ogg"]
    private static let documentExtensions: Set<String> = ["pdf", "docx", "doc", "pptx", "xlsx", "pages", "key", "numbers", "epub", "rtf", "odt"]

    struct Entry {
        let path: String
        let size: Int64
        let date: Double?
        let read: () throws -> Data
        let extractTo: (URL) throws -> Void
    }

    public func run(url: URL, options: ImportOptions = ImportOptions(), progress: @escaping @Sendable (ImportProgress) -> Void) throws -> ImportSummary {
        let started = Date()
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { throw ImportError.unreadable(url.lastPathComponent) }
        let name = url.lastPathComponent

        progress(ImportProgress(phase: "Checking file", fraction: 0.01, detail: name))
        let fingerprint: String
        if isDir.boolValue {
            fingerprint = folderFingerprint(url)
        } else {
            fingerprint = try SHA256Digest.hex(ofFile: url) { f in progress(ImportProgress(phase: "Checking file", fraction: 0.01 + 0.09 * f, detail: name)) }
        }
        if !options.forceRescan, let previous = try store.importRecord(fingerprint: fingerprint) {
            return ImportSummary(fileName: name, fingerprint: fingerprint, sources: previous.sources.split(separator: ",").map(String.init),
                                 parsed: previous.itemCount, inserted: 0, updated: 0, unchanged: previous.itemCount, conversations: 0,
                                 warnings: [], alreadyImported: true, previousImportDate: previous.importedAt,
                                 duration: Date().timeIntervalSince(started), media: [], documents: [], ownerNames: [])
        }

        let importId = UUID().uuidString
        let batcher = ImportBatcher(store: store, importId: importId)
        var context = ParseContext(archiveName: name)
        var media: [ArchiveEntryRef] = []
        var documents: [ArchiveEntryRef] = []
        let tempDir = fm.temporaryDirectory.appendingPathComponent("nexus-import-\(importId)", isDirectory: true)
        try? fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        progress(ImportProgress(phase: "Reading archive", fraction: 0.1, detail: name))
        var entries = try listEntries(url: url, isDirectory: isDir.boolValue)
        // Expand nested ZIPs (e.g. WhatsApp chat ZIPs inside a folder, multi-part Takeout bundles)
        var expanded: [Entry] = []
        for e in entries {
            if e.path.lowercased().hasSuffix(".zip") && e.size < 4_000_000_000 {
                let nested = tempDir.appendingPathComponent(UUID().uuidString + ".zip")
                if (try? e.extractTo(nested)) != nil, let inner = try? listEntries(url: nested, isDirectory: false) {
                    let prefix = (e.path as NSString).deletingPathExtension + "/"
                    expanded += inner.map { Entry(path: prefix + $0.path, size: $0.size, date: $0.date, read: $0.read, extractTo: $0.extractTo) }
                    continue
                }
            }
            expanded.append(e)
        }
        entries = expanded.filter { e in
            let p = e.path
            return !p.contains("__MACOSX") && !(p as NSString).lastPathComponent.hasPrefix(".") && !p.hasSuffix("/")
        }
        guard !entries.isEmpty else { throw ImportError.empty }

        context.platform = detectPlatform(entries.map { $0.path.lowercased() })

        // Owner pre-pass: profile files tell us whose archive this is.
        for e in entries where isProfileFile(e.path.lowercased()) {
            guard let data = try? e.read() else { continue }
            if e.path.lowercased().hasSuffix(".js"), let root = TwitterParser.payload(data) {
                _ = root
                TwitterParser.parse(file: "account.js", data: data, context: &context, sink: batcher)
            } else if let root = try? J.parse(data) {
                if let owner = MetaParsers.ownerName(from: root) { context.addOwner(owner); batcher.ownerHint(owner) }
                if let user = MetaParsers.ownerUsername(from: root) { context.addOwner(user); batcher.ownerHint(user) }
            }
        }
        for alias in IdentityResolver.aliases(in: store) { context.addOwner(alias) }

        let totalBytes = max(1, entries.reduce(Int64(0)) { $0 + $1.size })
        var processed: Int64 = 0
        let ordered = entries.sorted { a, b in priority(a.path) < priority(b.path) }
        for (index, entry) in ordered.enumerated() {
            processed += entry.size
            if index % 4 == 0 || entry.size > 2_000_000 {
                progress(ImportProgress(phase: "Reading your data", fraction: 0.1 + 0.8 * Double(processed) / Double(totalBytes),
                                        detail: (entry.path as NSString).lastPathComponent))
            }
            let lower = entry.path.lowercased()
            let ext = (lower as NSString).pathExtension
            if ImportEngine.mediaExtensions.contains(ext) {
                media.append(ArchiveEntryRef(path: entry.path, size: entry.size, timestamp: entry.date))
                continue
            }
            if ImportEngine.documentExtensions.contains(ext) {
                documents.append(ArchiveEntryRef(path: entry.path, size: entry.size, timestamp: entry.date))
                continue
            }
            context.entryDate = entry.date
            do {
                try parse(entry: entry, lowerPath: lower, ext: ext, context: &context, sink: batcher, tempDir: tempDir, options: options)
            } catch {
                batcher.warn("Skipped \((entry.path as NSString).lastPathComponent): \(error.localizedDescription)")
            }
        }

        progress(ImportProgress(phase: "Saving to your vault", fraction: 0.92, detail: "\(batcher.parsed.formatted()) records"))
        try batcher.finish()
        progress(ImportProgress(phase: "Recognizing you", fraction: 0.96, detail: ""))
        let owners = try IdentityResolver.autoResolve(store: store, hints: batcher.ownerHints)
        store.bumpDataVersion()

        let result = batcher.result
        let record = ImportRecord(id: importId, fingerprint: fingerprint, fileName: name, fileSize: fileSize(url),
                                  sources: batcher.sources.sorted().joined(separator: ","), importedAt: Date().timeIntervalSince1970,
                                  itemCount: batcher.parsed, inserted: result.inserted, updated: result.updated, unchanged: result.unchanged,
                                  mediaCount: media.count, note: batcher.warnings.first)
        try store.save(record)
        progress(ImportProgress(phase: "Done", fraction: 1, detail: ""))
        if batcher.parsed == 0 && media.isEmpty && documents.isEmpty {
            batcher.warn("No supported records were found. For Meta (Instagram/Facebook) exports choose JSON format, not HTML.")
        }
        return ImportSummary(fileName: name, fingerprint: fingerprint, sources: batcher.sources.sorted(), parsed: batcher.parsed,
                             inserted: result.inserted, updated: result.updated, unchanged: result.unchanged,
                             conversations: batcher.touchedThreads.count, warnings: batcher.warnings, alreadyImported: false,
                             previousImportDate: nil, duration: Date().timeIntervalSince(started), media: media, documents: documents,
                             ownerNames: owners)
    }

    /// Extracts a media/document entry from an archive (or copies it from a folder) to a destination.
    public func extract(entryPath: String, from url: URL, to destination: URL) throws {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if isDir.boolValue {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: url.appendingPathComponent(entryPath), to: destination)
            return
        }
        let archive = try Archive(url: url, accessMode: .read)
        // Support entries addressed inside a nested zip: "inner/path" where inner.zip exists
        if let entry = archive[entryPath] {
            try? FileManager.default.removeItem(at: destination)
            _ = try archive.extract(entry, to: destination, skipCRC32: true)
            return
        }
        for candidate in archive where candidate.path.lowercased().hasSuffix(".zip") {
            let prefix = (candidate.path as NSString).deletingPathExtension + "/"
            guard entryPath.hasPrefix(prefix) else { continue }
            let nested = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
            defer { try? FileManager.default.removeItem(at: nested) }
            _ = try archive.extract(candidate, to: nested, skipCRC32: true)
            try extract(entryPath: String(entryPath.dropFirst(prefix.count)), from: nested, to: destination)
            return
        }
        throw ImportError.unreadable(entryPath)
    }

    /// Releases temporary Foundation objects after each slice on Apple platforms.
    static func drainingAutoreleasePool<T>(_ body: () throws -> T) rethrows -> T {
        #if canImport(ObjectiveC)
        return try autoreleasepool { try body() }
        #else
        return try body()
        #endif
    }

    // MARK: Entry listing

    private func listEntries(url: URL, isDirectory: Bool) throws -> [Entry] {
        if isDirectory {
            var result: [Entry] = []
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
            guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
            let base = url.standardizedFileURL.path
            for case let file as URL in en {
                let values = try? file.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { continue }
                var rel = file.standardizedFileURL.path
                if rel.hasPrefix(base) { rel = String(rel.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
                result.append(Entry(path: rel, size: Int64(values?.fileSize ?? 0), date: values?.contentModificationDate?.timeIntervalSince1970,
                                    read: { try Data(contentsOf: file, options: .mappedIfSafe) },
                                    extractTo: { dest in
                                        try? FileManager.default.removeItem(at: dest)
                                        try FileManager.default.copyItem(at: file, to: dest)
                                    }))
            }
            return result
        }
        if isZip(url) {
            let archive: Archive
            do { archive = try Archive(url: url, accessMode: .read) } catch { throw ImportError.unreadable(url.lastPathComponent) }
            var result: [Entry] = []
            for entry in archive where entry.type == .file {
                let date = (entry.fileAttributes[.modificationDate] as? Date)?.timeIntervalSince1970
                result.append(Entry(path: entry.path, size: Int64(entry.uncompressedSize), date: date,
                                    read: {
                                        var data = Data()
                                        data.reserveCapacity(Int(min(entry.uncompressedSize, 512 * 1024 * 1024)))
                                        _ = try archive.extract(entry, bufferSize: 1 << 20, skipCRC32: true) { data.append($0) }
                                        return data
                                    },
                                    extractTo: { dest in
                                        try? FileManager.default.removeItem(at: dest)
                                        _ = try archive.extract(entry, to: dest, skipCRC32: true)
                                    }))
            }
            return result
        }
        let size = fileSize(url)
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970
        return [Entry(path: url.lastPathComponent, size: size, date: date,
                      read: { try Data(contentsOf: url, options: .mappedIfSafe) },
                      extractTo: { dest in
                          try? FileManager.default.removeItem(at: dest)
                          try FileManager.default.copyItem(at: url, to: dest)
                      })]
    }

    private func isZip(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let magic = (try? h.read(upToCount: 4)) ?? Data()
        return magic.count == 4 && magic[0] == 0x50 && magic[1] == 0x4B && (magic[2] == 0x03 || magic[2] == 0x05 || magic[2] == 0x07)
    }

    private func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private func folderFingerprint(_ url: URL) -> String {
        var parts: [String] = []
        if let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) {
            for case let f as URL in en {
                let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                parts.append("\(f.lastPathComponent)|\(v?.fileSize ?? 0)|\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)")
            }
        }
        return "folder:" + StableHash.hex(parts.sorted().joined(separator: "\n"))
    }

    // MARK: Detection

    func detectPlatform(_ paths: [String]) -> SourceKind? {
        func any(_ s: String) -> Bool { paths.contains { $0.contains(s) } }
        if any("your_instagram_activity") || any("instagram-") || paths.contains(where: { $0.hasPrefix("instagram") }) { return .instagram }
        if any("your_facebook_activity") || any("facebook-") || paths.contains(where: { $0.hasPrefix("facebook") }) { return .facebook }
        if any("data/tweets.js") || any("data/account.js") { return .twitter }
        if any("takeout/") { return .google }
        if any("streaminghistory") || any("streaming_history") || any("spotify") { return .spotify }
        if any("json/chat_history.json") { return .snapchat }
        if any("messages/index.json") && any("account/user.json") { return .discord }
        if any("connections.csv") && (any("profile.csv") || any("messages.csv")) { return .linkedin }
        if any("user_data_tiktok.json") || any("user_data.json") { return .tiktok }
        if any("apple_health_export") || any("export.xml") { return .health }
        return nil
    }

    private func isProfileFile(_ p: String) -> Bool {
        p.hasSuffix("personal_information.json") || p.hasSuffix("profile_information.json") || p.hasSuffix("data/account.js")
    }

    private func priority(_ path: String) -> Int {
        let p = path.lowercased()
        if p.hasSuffix("channel.json") { return 0 }
        if p.contains("/messages/") || p.contains("chat") { return 2 }
        return 1
    }

    // MARK: Dispatch

    private func parse(entry: Entry, lowerPath: String, ext: String, context: inout ParseContext, sink: ImportBatcher, tempDir: URL, options: ImportOptions) throws {
        let file = (lowerPath as NSString).lastPathComponent
        switch ext {
        case "json", "js":
            guard entry.size <= options.maxJSONBytes else {
                sink.warn("\(file) is too large to analyze on-device (\(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))).")
                return
            }
            let data = try entry.read()
            if ext == "js" || data.prefix(16).starts(with: Array("window.YTD".utf8)) {
                if ext == "js" && (lowerPath.contains("data/") || String(decoding: data.prefix(20), as: UTF8.self).hasPrefix("window.")) {
                    TwitterParser.parse(file: file, data: data, context: &context, sink: sink)
                }
                return
            }
            if data.count > options.chunkedJSONBytes {
                // Huge top-level arrays (Google My Activity, Spotify history…) are parsed in slices to cap memory.
                var ctx = context
                let handled = try JSONArrayChunker.forEachChunk(data) { chunk in
                    try ImportEngine.drainingAutoreleasePool {
                        let root = try J.parse(chunk)
                        try dispatchJSON(root, path: entry.path, lowerPath: lowerPath, file: file, context: &ctx, sink: sink)
                    }
                }
                if handled { context = ctx; return }
            }
            let root = try J.parse(data)
            try dispatchJSON(root, path: entry.path, lowerPath: lowerPath, file: file, context: &context, sink: sink)
        case "csv", "tsv":
            let text = String(decoding: try entry.read(), as: UTF8.self)
            if lowerPath.contains("messages/c") && file == "messages.csv" {
                DiscordParser.parseMessages(data: Data(text.utf8), path: entry.path, sink: sink)
                return
            }
            let table = CSVTable(text: text)
            if !CSVExportParser.parse(table: table, path: entry.path, context: context, sink: sink) {
                CSVExportParser.parseGeneric(table: table, path: entry.path, sink: sink)
            }
        case "txt":
            let text = decodeText(try entry.read())
            if WhatsAppParser.looksLikeWhatsApp(String(text.prefix(3_000))) {
                WhatsAppParser.parse(text: text, chatName: WhatsAppParser.chatName(from: entry.path, archiveName: context.archiveName), context: context, sink: sink)
            } else if !file.hasPrefix("readme") && !file.contains("license") {
                GenericParsers.parseText(text, path: entry.path, date: entry.date, sink: sink)
            }
        case "md", "markdown", "rtf":
            GenericParsers.parseText(decodeText(try entry.read()), path: entry.path, date: entry.date, sink: sink)
        case "html", "htm":
            if context.platform == .instagram || context.platform == .facebook {
                sink.warn("This Meta export is in HTML format. Request the JSON format for full analysis (messages, likes, comments).")
            }
            let text = TextUtils.stripHTML(decodeText(try entry.read()))
            if text.count > 40 { GenericParsers.parseText(text, path: entry.path, date: entry.date, sink: sink) }
        case "xml":
            if file == "export.xml" || lowerPath.contains("apple_health_export") {
                let dest = tempDir.appendingPathComponent(UUID().uuidString + ".xml")
                try entry.extractTo(dest)
                if let stream = InputStream(url: dest) { HealthXMLParser(sink: sink).run(stream: stream) }
                try? FileManager.default.removeItem(at: dest)
            } else if !file.contains("export_cda") {
                let text = TextUtils.stripHTML(decodeText(try entry.read()))
                if text.count > 40 { GenericParsers.parseText(text, path: entry.path, date: entry.date, sink: sink) }
            }
        case "mbox":
            let dest = tempDir.appendingPathComponent(UUID().uuidString + ".mbox")
            try entry.extractTo(dest)
            MailParser.parseMbox(url: dest, sink: sink)
            try? FileManager.default.removeItem(at: dest)
        case "eml":
            MailParser.parseEML(text: decodeText(try entry.read()), sink: sink)
        case "vcf":
            CardParser.parseVCF(decodeText(try entry.read()), sink: sink)
        case "ics":
            CardParser.parseICS(decodeText(try entry.read()), sink: sink)
        default:
            break
        }
    }

    private func dispatchJSON(_ root: Any, path: String, lowerPath: String, file: String, context: inout ParseContext, sink: ImportBatcher) throws {
        let snapchatFiles: Set<String> = ["chat_history.json", "friends.json", "user_profile.json", "location_history.json", "search_history.json"]
        if file == "nexus-vault.json" || (J.dicts(root).first?["kind"] != nil && J.dicts(root).first?["text"] != nil) {
            if GenericParsers.parseLegacyVault(root, sink: sink) { return }
        }
        if MetaParsers.isMessageFile(root) && (lowerPath.contains("messages") || lowerPath.contains("message_") || J.dict(root)?["participants"] != nil) {
            MetaParsers.parseMessages(root, path: path, context: context, sink: sink)
            return
        }
        if TelegramParser.matches(root) { TelegramParser.parse(root, context: &context, sink: sink); return }
        if AIChatParser.isChatGPT(root) { AIChatParser.parseChatGPT(root, sink: sink); return }
        if AIChatParser.isClaude(root) { AIChatParser.parseClaude(root, sink: sink); return }
        if GoogleParser.isMyActivity(root) { GoogleParser.parseMyActivity(root, path: path, sink: sink); return }
        if let d = J.dict(root) {
            if d["Browser History"] != nil { GoogleParser.parseChrome(root, sink: sink); return }
            if d["timelineObjects"] != nil { GoogleParser.parseSemanticLocation(root, sink: sink); return }
            if d["semanticSegments"] != nil { GoogleParser.parseTimelineSegments(root, sink: sink); return }
            if let locs = J.dicts(d["locations"]).first, locs["latitudeE7"] != nil { GoogleParser.parseRecords(root, sink: sink); return }
            if d["textContent"] != nil || d["listContent"] != nil { GoogleParser.parseKeep(root, sink: sink); return }
        }
        if file.hasPrefix("streaminghistory") || file.hasPrefix("streaming_history") || file.hasPrefix("endsong") || file.hasPrefix("yourlibrary")
            || file.hasPrefix("playlist") || file.hasPrefix("inferences") || file.hasPrefix("searchqueries") || file.hasPrefix("marquee") {
            SpotifyParser.parse(file: file, root: root, sink: sink)
            return
        }
        if context.platform == .snapchat || lowerPath.contains("json/"), snapchatFiles.contains(file), context.platform != .instagram, context.platform != .facebook {
            SnapchatParser.parse(file: file, root: root, context: context, sink: sink)
            return
        }
        if lowerPath.contains("messages/c") && file == "channel.json" { DiscordParser.parseChannel(root, path: path, sink: sink); return }
        if lowerPath.contains("messages/c") && file == "messages.json" {
            DiscordParser.parseMessages(data: (try? JSONSerialization.data(withJSONObject: root)) ?? Data(), path: path, sink: sink)
            return
        }
        if TikTokParser.matches(root) { TikTokParser.parse(root, context: context, sink: sink); return }
        let meta = context.platform == .instagram || context.platform == .facebook
            || lowerPath.contains("your_instagram_activity") || lowerPath.contains("your_facebook_activity")
            || J.dict(root).map { $0.keys.contains { k in k.hasSuffix("_v2") || k.contains("string_") || k.hasPrefix("relationships_") || k.hasPrefix("likes_") || k.hasPrefix("saved_") || k.hasPrefix("searches_") } } == true
            || J.dicts(root).first.map { $0["string_list_data"] != nil || $0["string_map_data"] != nil || $0["label_values"] != nil } == true
        if meta {
            if let owner = MetaParsers.ownerName(from: root) { context.addOwner(owner); sink.ownerHint(owner) }
            MetaParsers.parseActivity(root, path: path, context: context, sink: sink)
            return
        }
        GenericParsers.parseJSON(root, path: path, sink: sink)
    }

    private func decodeText(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        if data.count >= 2, data[0] == 0xFF, data[1] == 0xFE, let s = String(data: data, encoding: .utf16LittleEndian) { return s }
        if let s = String(data: data, encoding: .isoLatin1) { return s }
        return String(decoding: data, as: UTF8.self)
    }
}
