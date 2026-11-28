import Foundation
import UIKit

struct DownloadStatus: Equatable {
    var received: Int64
    var total: Int64
    var speed: Double
    var lanes: Int
    var phase: String
    var fraction: Double { total > 0 ? min(1, Double(received) / Double(total)) : 0 }
    var eta: TimeInterval? { speed > 1 && total > received ? Double(total - received) / speed : nil }
}

/// Owns on-device model files: catalog state, parallel downloads, resume, verification, import and deletion.
@MainActor
final class ModelStore: ObservableObject {
    static let shared = ModelStore()

    enum InstallState: Equatable {
        case notInstalled
        case partial(Int64)
        case downloading(DownloadStatus)
        case installed
        case failed(String)
    }

    @Published private(set) var states: [String: InstallState] = [:]
    @Published private(set) var customModels: [ModelSpec] = []
    @Published var lanes: Int = UserDefaults.standard.object(forKey: "models.lanes") as? Int ?? 6 {
        didSet { UserDefaults.standard.set(lanes, forKey: "models.lanes") }
    }

    let root: URL
    private var downloaders: [String: [ParallelDownloader]] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let customKey = "models.custom.v1"

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var r = root
        try? r.setResourceValues(values)
        if let data = UserDefaults.standard.data(forKey: customKey), let list = try? JSONDecoder().decode([ModelSpec].self, from: data) {
            customModels = list
        }
        refresh()
    }

    var allModels: [ModelSpec] { ModelCatalog.presets + customModels }
    var installedModels: [ModelSpec] { allModels.filter { isInstalled($0) } }
    var isDownloadingAnything: Bool { states.values.contains { if case .downloading = $0 { return true } else { return false } } }

    func spec(_ id: String) -> ModelSpec? { allModels.first { $0.id == id } }
    func directory(for spec: ModelSpec) -> URL { root.appendingPathComponent(spec.id, isDirectory: true) }
    func modelURL(_ spec: ModelSpec) -> URL { directory(for: spec).appendingPathComponent(spec.file) }
    func mmprojURL(_ spec: ModelSpec) -> URL? { spec.mmprojFile.map { directory(for: spec).appendingPathComponent($0) } }

    func isInstalled(_ spec: ModelSpec) -> Bool {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: modelURL(spec).path)[.size] as? NSNumber)?.int64Value else { return false }
        if !spec.isCustom && size != spec.bytes { return false }
        if let mm = mmprojURL(spec) {
            guard let mmSize = (try? fm.attributesOfItem(atPath: mm.path)[.size] as? NSNumber)?.int64Value else { return false }
            if let expected = spec.mmprojBytes, !spec.isCustom, mmSize != expected { return false }
        }
        return true
    }

    func refresh() {
        for spec in allModels {
            if case .downloading = states[spec.id] { continue }
            if isInstalled(spec) { states[spec.id] = .installed; continue }
            let partial = ParallelDownloader.resumableBytes(for: modelURL(spec)) + (mmprojURL(spec).map { ParallelDownloader.resumableBytes(for: $0) } ?? 0)
            states[spec.id] = partial > 0 ? .partial(partial) : .notInstalled
        }
    }

    var storageUsed: Int64 {
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in en { total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return total
    }

    // MARK: Download

    func download(_ spec: ModelSpec) {
        guard tasks[spec.id] == nil, !isInstalled(spec) else { return }
        try? FileManager.default.createDirectory(at: directory(for: spec), withIntermediateDirectories: true)
        states[spec.id] = .downloading(DownloadStatus(received: 0, total: spec.totalBytes, speed: 0, lanes: 0, phase: "Starting"))
        UIApplication.shared.isIdleTimerDisabled = true
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "model-download") { [weak self] in
                Task { @MainActor in self?.endBackgroundTask() }
            }
        }
        let laneCount = lanes
        var jobs: [ParallelDownloader] = []
        var alreadyBytes: Int64 = 0
        if mainFileComplete(spec) {
            alreadyBytes += spec.bytes
        } else {
            jobs.append(ParallelDownloader(source: spec.url, destination: modelURL(spec), expectedBytes: spec.isCustom ? nil : spec.bytes,
                                           expectedSHA256: spec.isCustom ? nil : spec.sha256, lanes: laneCount))
        }
        if let mmURL = spec.mmprojURL, let mmDest = mmprojURL(spec) {
            let mmSize = (try? FileManager.default.attributesOfItem(atPath: mmDest.path)[.size] as? NSNumber)?.int64Value
            if let mmSize, spec.isCustom || mmSize == (spec.mmprojBytes ?? -1) {
                alreadyBytes += mmSize
            } else {
                jobs.append(ParallelDownloader(source: mmURL, destination: mmDest, expectedBytes: spec.isCustom ? nil : spec.mmprojBytes,
                                               expectedSHA256: spec.isCustom ? nil : spec.mmprojSHA256, lanes: max(2, laneCount / 2)))
            }
        }
        downloaders[spec.id] = jobs
        let total = spec.totalBytes
        let id = spec.id
        let offset = alreadyBytes
        tasks[id] = Task { [weak self] in
            let tracker = ProgressTracker(count: jobs.count)
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for (index, downloader) in jobs.enumerated() {
                        group.addTask {
                            try await downloader.run { p in
                                let snapshot = tracker.update(index: index, progress: p)
                                Task { @MainActor [weak self] in
                                    guard let self, case .downloading = self.states[id] else { return }
                                    self.states[id] = .downloading(DownloadStatus(received: snapshot.received + offset, total: max(total, snapshot.total + offset),
                                                                                  speed: snapshot.speed, lanes: snapshot.lanes, phase: snapshot.phase))
                                }
                            }
                        }
                    }
                    try await group.waitForAll()
                }
                self?.finish(id: id, error: nil)
            } catch {
                self?.finish(id: id, error: error)
            }
        }
    }

    private func mainFileComplete(_ spec: ModelSpec) -> Bool {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: modelURL(spec).path)[.size] as? NSNumber)?.int64Value else { return false }
        return spec.isCustom ? size > 0 : size == spec.bytes
    }

    private func finish(id: String, error: Error?) {
        tasks[id] = nil
        downloaders[id] = nil
        if let error {
            if let e = error as? ParallelDownloader.DownloadError, case .cancelled = e {
                states[id] = .notInstalled
            } else if (error as? CancellationError) != nil {
                states[id] = .notInstalled
            } else {
                states[id] = .failed(error.localizedDescription)
            }
            if case .notInstalled = states[id], let spec = spec(id) {
                let partial = ParallelDownloader.resumableBytes(for: modelURL(spec)) + (mmprojURL(spec).map { ParallelDownloader.resumableBytes(for: $0) } ?? 0)
                if partial > 0 { states[id] = .partial(partial) }
            }
        } else {
            states[id] = .installed
            Haptics.success()
        }
        if tasks.isEmpty {
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    func pause(_ spec: ModelSpec) {
        downloaders[spec.id]?.forEach { $0.cancel() }
        tasks[spec.id]?.cancel()
    }

    func delete(_ spec: ModelSpec) {
        pause(spec)
        try? FileManager.default.removeItem(at: directory(for: spec))
        states[spec.id] = .notInstalled
        AIHub.shared.modelDeleted(spec.id)
    }

    func removeCustom(_ spec: ModelSpec) {
        delete(spec)
        customModels.removeAll { $0.id == spec.id }
        persistCustom()
        states[spec.id] = nil
    }

    private func persistCustom() {
        if let data = try? JSONEncoder().encode(customModels) { UserDefaults.standard.set(data, forKey: customKey) }
    }

    // MARK: Import / custom

    /// Copies a GGUF picked from Files into NEXUS. An optional projector (mmproj) enables vision.
    func importGGUF(from url: URL, projector: URL? = nil) throws -> ModelSpec {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        let id = "custom-" + String(StableHashLite.hex(name).prefix(10))
        var spec = ModelSpec(id: id, name: name, publisher: "Imported", parameters: "?", quant: "GGUF", repo: "local", file: url.lastPathComponent,
                             bytes: 0, sha256: "", mmprojFile: projector?.lastPathComponent, mmprojBytes: nil, mmprojSHA256: nil,
                             capabilities: projector == nil ? [.text] : [.text, .vision], tier: .recommended, contextLength: 4096,
                             summary: "Imported from Files.", license: "Unknown", isCustom: true)
        let dir = directory(for: spec)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(spec.file)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: url, to: dest)
        if let projector {
            let ps = projector.startAccessingSecurityScopedResource()
            defer { if ps { projector.stopAccessingSecurityScopedResource() } }
            let pdest = dir.appendingPathComponent(projector.lastPathComponent)
            try? FileManager.default.removeItem(at: pdest)
            try FileManager.default.copyItem(at: projector, to: pdest)
        }
        spec = ModelSpec(id: spec.id, name: spec.name, publisher: spec.publisher, parameters: spec.parameters, quant: spec.quant, repo: spec.repo,
                         file: spec.file, bytes: Int64((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), sha256: "",
                         mmprojFile: spec.mmprojFile, mmprojBytes: nil, mmprojSHA256: nil, capabilities: spec.capabilities, tier: spec.tier,
                         contextLength: spec.contextLength, summary: spec.summary, license: spec.license, isCustom: true)
        customModels.removeAll { $0.id == spec.id }
        customModels.append(spec)
        persistCustom()
        states[spec.id] = .installed
        return spec
    }

    /// Adds any public GGUF on Hugging Face (e.g. "bartowski/Some-Model-GGUF" + file name). No token needed.
    func addFromHuggingFace(repo: String, file: String, projector: String?) async throws -> ModelSpec {
        struct Entry: Decodable { let path: String; let size: Int64?; let lfs: LFS?; struct LFS: Decodable { let oid: String?; let size: Int64? } }
        let api = URL(string: "https://huggingface.co/api/models/\(repo)/tree/main?recursive=true")!
        let (data, response) = try await URLSession.shared.data(from: api)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw NSError(domain: "NEXUS", code: 1, userInfo: [NSLocalizedDescriptionKey: "Couldn't find \(repo) on Hugging Face (it may be private or gated)."]) }
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard let main = entries.first(where: { $0.path == file }) else { throw NSError(domain: "NEXUS", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(file) isn't in \(repo)."]) }
        let mm = projector.flatMap { p in entries.first { $0.path == p } }
        let spec = ModelSpec(id: "hf-" + String(StableHashLite.hex(repo + file).prefix(10)), name: (file as NSString).deletingPathExtension, publisher: repo.components(separatedBy: "/").first ?? "Hugging Face",
                             parameters: "?", quant: "GGUF", repo: repo, file: file, bytes: main.lfs?.size ?? main.size ?? 0, sha256: main.lfs?.oid ?? "",
                             mmprojFile: mm?.path, mmprojBytes: mm?.lfs?.size ?? mm?.size, mmprojSHA256: mm?.lfs?.oid,
                             capabilities: mm == nil ? [.text] : [.text, .vision], tier: .recommended, contextLength: 4096,
                             summary: "Added from Hugging Face (\(repo)).", license: "See model card", isCustom: false)
        customModels.removeAll { $0.id == spec.id }
        customModels.append(spec)
        persistCustom()
        refresh()
        return spec
    }
}

/// Combines progress from the weights + projector downloads.
final class ProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var parts: [ParallelDownloader.Progress?]
    init(count: Int) { parts = Array(repeating: nil, count: count) }

    func update(index: Int, progress: ParallelDownloader.Progress) -> (received: Int64, total: Int64, speed: Double, lanes: Int, phase: String) {
        lock.lock(); defer { lock.unlock() }
        parts[index] = progress
        let p = parts.compactMap { $0 }
        let phase = p.contains { $0.phase == "Downloading" } ? "Downloading" : (p.first?.phase ?? "Starting")
        return (p.reduce(0) { $0 + $1.received }, p.reduce(0) { $0 + $1.total }, p.reduce(0) { $0 + $1.bytesPerSecond }, p.reduce(0) { $0 + $1.activeLanes }, phase)
    }
}

enum StableHashLite {
    static func hex(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }
}
