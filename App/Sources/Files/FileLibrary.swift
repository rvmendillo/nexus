import Foundation
import UIKit
import GRDB
import NexusKit

/// Files kept inside NEXUS: imported once, viewable, searchable, attachable in Chat and analyzable.
@MainActor
final class FileLibrary: ObservableObject {
    @Published private(set) var files: [LibraryFile] = []
    @Published private(set) var analyzing: Set<String> = []
    let store: VaultStore
    let root: URL

    init(store: VaultStore) {
        self.store = store
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        files = (try? store.writer.read { db in try LibraryFile.fetchAll(db, sql: "SELECT * FROM libraryFile ORDER BY importedAt DESC") }) ?? []
    }

    func url(for file: LibraryFile) -> URL { root.appendingPathComponent(file.relativePath) }

    func file(id: String) -> LibraryFile? { files.first { $0.id == id } ?? (try? store.writer.read { db in try LibraryFile.fetchOne(db, key: id) }) }

    /// Copies a file into the library (deduplicated by SHA-256) and runs baseline extraction.
    @discardableResult
    func add(_ source: URL, analyze: Bool = true) async throws -> LibraryFile {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let digest = try await Task.detached { try SHA256Digest.hex(ofFile: source) }.value
        if let existing = file(id: digest) { return existing }
        let ext = source.pathExtension.lowercased()
        let rel = "\(digest.prefix(16)).\(ext.isEmpty ? "bin" : ext)"
        let dest = root.appendingPathComponent(rel)
        try await Task.detached(priority: .userInitiated) {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: source, to: dest)
        }.value
        let size = Int64((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let created = (try? source.resourceValues(forKeys: [.creationDateKey]).creationDate)?.timeIntervalSince1970
        var record = LibraryFile(id: digest, name: source.lastPathComponent, ext: ext, kind: FileKind.from(extension: ext), size: size, relativePath: rel, createdAt: created)
        try await store.writer.write { [record] db in try record.insert(db) }
        reload()
        if analyze { record = await baseline(record) }
        return record
    }

    func add(image: UIImage, name: String) async throws -> LibraryFile {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(name.hasSuffix(".jpg") ? name : name + ".jpg")
        try image.jpegData(compressionQuality: 0.9)?.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try await add(tmp)
    }

    func delete(_ file: LibraryFile) {
        try? FileManager.default.removeItem(at: url(for: file))
        _ = try? store.writer.write { db in try LibraryFile.deleteOne(db, key: file.id) }
        reload()
    }

    func rename(_ file: LibraryFile, to name: String) {
        var f = file
        f.name = name
        try? store.writer.write { db in try f.update(db) }
        reload()
    }

    /// On-device extraction only (fast): text, facts, metadata. Upgraded later by AI analysis.
    @discardableResult
    func baseline(_ file: LibraryFile) async -> LibraryFile {
        guard file.analysisLevel < 1 else { return file }
        analyzing.insert(file.id)
        defer { analyzing.remove(file.id) }
        let content = await MediaAnalyzer.extract(url: url(for: file), kind: file.fileKind)
        var f = file
        f.extractedText = content.text.isEmpty ? nil : String(content.text.prefix(200_000))
        f.summary = content.facts.joined(separator: " · ")
        f.analysisLevel = 1
        f.analyzedAt = Date().timeIntervalSince1970
        f.createdAt = content.createdAt ?? f.createdAt
        f.lat = content.latitude
        f.lon = content.longitude
        let record = f
        try? await store.writer.write { db in try record.update(db) }
        reload()
        return f
    }

    func saveAnalysis(_ file: LibraryFile, summary: String, details: String) {
        var f = file
        f.analysis = details
        f.summary = summary
        f.analysisLevel = 2
        f.analyzedAt = Date().timeIntervalSince1970
        try? store.writer.write { db in try f.update(db) }
        reload()
    }

    var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }
}
