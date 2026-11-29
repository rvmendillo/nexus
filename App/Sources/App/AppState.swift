import Foundation
import SwiftUI
import GRDB
import NexusKit

/// Central app state: owns the vault, cached analysis, imports and background jobs.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    enum Phase: Equatable { case launching, ready, failed(String) }

    struct AnalysisStatus: Equatable { var phase: String; var fraction: Double }

    struct ImportJob: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var phase: String = "Waiting"
        var fraction: Double = 0
        var detail: String = ""
        var summary: ImportSummary?
        var error: String?
        var force: Bool = false
        var url: URL
        static func == (a: ImportJob, b: ImportJob) -> Bool { a.id == b.id && a.phase == b.phase && a.fraction == b.fraction && a.error == b.error && a.summary?.fingerprint == b.summary?.fingerprint }
    }

    @Published var phase: Phase = .launching
    @Published var launchProgress: Double = 0
    @Published var launchMessage = "Waking up your universe"
    @Published var analysis = VaultAnalysis()
    @Published var analysisStatus: AnalysisStatus?
    @Published var importJobs: [ImportJob] = []
    @Published var pendingReimport: ImportJob?
    @Published var itemCount = 0
    @Published var selectedTab: MainTab = .home
    @Published var toast: String?
    @Published var identityAliases: [String] = []
    @Published var hasDemoData = false

    private(set) var store: VaultStore!
    private(set) var library: FileLibrary!
    private var analysisTask: Task<Void, Never>?
    private var importQueue: Task<Void, Never>?
    /// Source paths currently being copied in, so a quick re-scan never queues the same file twice.
    private var stagingSources: Set<String> = []

    var userFirstName: String? { identityAliases.first.flatMap { $0.split(separator: " ").first.map(String.init) } }
    var hasData: Bool { itemCount > 0 }

    // MARK: Launch

    func bootstrap() async {
        guard store == nil else { return }
        do {
            setLaunch(0.1, "Opening your private vault")
            try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("nexus-staging", isDirectory: true))
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let url = base.appendingPathComponent("Vault/nexus.sqlite")
            store = try await Task.detached(priority: .userInitiated) { try VaultStore.open(at: url) }.value
            library = FileLibrary(store: store)
            setLaunch(0.35, "Loading your insights")
            let s = store!
            if let cached = await Task.detached(priority: .userInitiated, operation: { s.loadAnalysis(VaultAnalysis.self, key: "vault") }).value {
                analysis = cached.value
            }
            if ProcessInfo.processInfo.arguments.contains("-demo-data"), !DemoData.isLoaded(in: s) {
                // UI tests and demos: a fictional sample life, analysed before Home appears.
                setLaunch(0.45, "Creating a sample life")
                analysis = await Task.detached(priority: .userInitiated) { () -> VaultAnalysis? in
                    _ = try? DemoData.load(into: s)
                    guard let a = try? AnalysisEngine(store: s).compute(selfReport: nil) else { return nil }
                    s.saveAnalysis(a, key: "vault", version: a.dataVersion)
                    return a
                }.value ?? analysis
            }
            hasDemoData = DemoData.isLoaded(in: store)
            itemCount = (try? store.itemCount()) ?? 0
            identityAliases = IdentityResolver.aliases(in: store)
            setLaunch(0.6, "Preparing on-device AI")
            ModelStore.shared.refresh()
            AIHub.shared.refreshAppleStatus()
            setLaunch(0.85, "Almost there")
            try? await Task.sleep(nanoseconds: 250_000_000)
            setLaunch(1, "Ready")
            withAnimation(.easeInOut(duration: 0.45)) { phase = .ready }
            Task { await self.afterLaunch() }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func setLaunch(_ p: Double, _ m: String) {
        withAnimation(.easeOut(duration: 0.3)) { launchProgress = p }
        launchMessage = m
    }

    private func afterLaunch() async {
        await migrateLegacyVaultIfNeeded()
        await scanInbox()
        if analysis.dataVersion != store.dataVersion || (analysis.isEmpty && itemCount > 0) { refreshAnalysis() }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await AIHub.shared.warmUp()
    }

    /// NEXUS 2.x stored everything in a JSON file; bring those records into the new vault once.
    private func migrateLegacyVaultIfNeeded() async {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let legacy = base.appendingPathComponent("nexus-vault.json")
        guard FileManager.default.fileExists(atPath: legacy.path), store.string("legacy.migrated") == nil else { return }
        toast = "Bringing over your NEXUS 2 data…"
        enqueueImport([legacy], force: false, silent: true, localCopy: .temporary)
        store.set("1", for: "legacy.migrated")
    }

    /// Files dropped into NEXUS › Import in the Files app, or opened with "Open in NEXUS".
    func scanInbox() async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let importDir = docs.appendingPathComponent("Import", isDirectory: true)
        try? FileManager.default.createDirectory(at: importDir, withIntermediateDirectories: true)
        let readme = importDir.appendingPathComponent("Drop your exports here.txt")
        if !FileManager.default.fileExists(atPath: readme.path) {
            try? "Put Instagram/Facebook/Google/Spotify/WhatsApp export ZIP or JSON files in this folder, then open NEXUS. They'll be imported automatically and moved to Imported.".write(to: readme, atomically: true, encoding: .utf8)
        }
        var found: [URL] = []
        for dir in [importDir, docs.appendingPathComponent("Inbox", isDirectory: true)] {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            found += files.filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != readme.lastPathComponent }
        }
        if !found.isEmpty { enqueueImport(found, force: false, localCopy: .move) }
    }

    // MARK: Imports

    /// How a picked or opened source becomes the local copy NEXUS imports from.
    enum LocalCopy {
        /// Move into Files › NEXUS › Imported (iOS already handed us a private copy, or it sits in our Import/Inbox folder).
        case move
        /// Copy into Files › NEXUS › Imported (opened in place from another app or cloud provider).
        case copy
        /// Temporary copy, removed when finished imports are cleared (folders, the NEXUS 2 vault).
        case temporary
    }

    static var importedFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Imported", isDirectory: true)
    }

    func enqueueImport(_ urls: [URL], force: Bool, silent: Bool = false, localCopy: LocalCopy = .copy) {
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-staging", isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        var queued: [ImportJob] = []
        for url in urls {
            let key = url.standardizedFileURL.path
            guard !stagingSources.contains(key) else { continue }
            stagingSources.insert(key)
            queued.append(ImportJob(name: url.lastPathComponent, phase: "Copying", force: force, url: url))
        }
        guard !queued.isEmpty else { return }
        importJobs.append(contentsOf: queued)
        let keepDir = AppState.importedFolder
        // Copy off the main thread: picked files can be large or still downloading from iCloud.
        Task {
            for job in queued {
                let source = job.url
                let move = localCopy == .move || AppState.isPrivateCopy(source)
                let outcome = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                    Result {
                        let dest = localCopy == .temporary
                            ? staging.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + source.lastPathComponent)
                            : AppState.uniqueDestination(for: source.lastPathComponent, in: keepDir)
                        return try AppState.stage(source, to: dest, move: move)
                    }
                }.value
                stagingSources.remove(source.standardizedFileURL.path)
                guard let i = importJobs.firstIndex(where: { $0.id == job.id }) else { continue }
                switch outcome {
                case .success(let local):
                    importJobs[i].url = local
                    importJobs[i].phase = "Waiting"
                case .failure(let error):
                    importJobs[i].phase = "Failed"
                    importJobs[i].error = "Couldn't copy the file into NEXUS: \(error.localizedDescription). Try again once it has fully downloaded, or put it in Files › On My iPhone › NEXUS › Import."
                }
                runImportQueue()
            }
        }
    }

    /// True for files iOS already copied into this app's temporary folder (document picker "as copy").
    nonisolated static func isPrivateCopy(_ url: URL) -> Bool {
        let tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        return url.resolvingSymlinksInPath().path.hasPrefix(tmp)
    }

    /// `name` inside `folder`, adding " 2", " 3"… before the extension if that name is taken.
    nonisolated static func uniqueDestination(for name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var candidate = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    /// Makes the local copy: moves when we already own the file, otherwise copies it with file coordination,
    /// so iCloud/File Provider items that aren't downloaded yet are fetched first.
    nonisolated static func stage(_ url: URL, to dest: URL, move: Bool = false) throws -> URL {
        let fm = FileManager.default
        if url.resolvingSymlinksInPath().path == dest.resolvingSymlinksInPath().path { return url }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
        if move, (try? fm.moveItem(at: url, to: dest)) != nil { return dest }
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            do { try fm.copyItem(at: readable, to: dest) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
        return dest
    }

    func rescan(_ job: ImportJob) {
        pendingReimport = nil
        importJobs.append(ImportJob(name: job.name, force: true, url: job.url))
        runImportQueue()
    }

    private func runImportQueue() {
        guard importQueue == nil else { return }
        importQueue = Task {
            while let index = importJobs.firstIndex(where: { $0.phase == "Waiting" }) {
                let job = importJobs[index]
                let id = job.id
                let engine = ImportEngine(store: store)
                importJobs[index].phase = "Starting"
                do {
                    let summary = try await Task.detached(priority: .userInitiated) {
                        try engine.run(url: job.url, options: ImportOptions(forceRescan: job.force)) { p in
                            Task { @MainActor in
                                guard let i = AppState.shared.importJobs.firstIndex(where: { $0.id == id }) else { return }
                                AppState.shared.importJobs[i].phase = p.phase
                                AppState.shared.importJobs[i].fraction = p.fraction
                                AppState.shared.importJobs[i].detail = p.detail
                            }
                        }
                    }.value
                    if let i = importJobs.firstIndex(where: { $0.id == id }) {
                        importJobs[i].summary = summary
                        importJobs[i].phase = summary.alreadyImported ? "Already imported" : "Done"
                        importJobs[i].fraction = 1
                        if summary.alreadyImported { pendingReimport = importJobs[i] }
                    }
                    if !summary.documents.isEmpty || (!summary.media.isEmpty && summary.media.count <= 40) {
                        await importAttachments(summary: summary, from: job.url, engine: engine)
                    }
                    Haptics.success()
                } catch {
                    if let i = importJobs.firstIndex(where: { $0.id == id }) {
                        importJobs[i].phase = "Failed"
                        importJobs[i].error = error.localizedDescription
                    }
                    Haptics.error()
                }
            }
            itemCount = (try? store.itemCount()) ?? itemCount
            identityAliases = IdentityResolver.aliases(in: store)
            importQueue = nil
            refreshAnalysis()
        }
    }

    /// Documents (and small sets of media) inside exports go to the Files library for viewing/analysis.
    private func importAttachments(summary: ImportSummary, from url: URL, engine: ImportEngine) async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-attach", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        for entry in (summary.documents + (summary.media.count <= 40 ? summary.media : [])).prefix(60) {
            let dest = tmp.appendingPathComponent((entry.path as NSString).lastPathComponent)
            if (try? await Task.detached { try engine.extract(entryPath: entry.path, from: url, to: dest) }.value) != nil {
                _ = try? await library.add(dest)
                try? FileManager.default.removeItem(at: dest)
            }
        }
    }

    func importMedia(from job: ImportJob, limit: Int) async {
        guard let summary = job.summary else { return }
        let engine = ImportEngine(store: store)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-media", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let picks = summary.media.sorted { ($0.timestamp ?? 0) > ($1.timestamp ?? 0) }.prefix(limit)
        var n = 0
        for entry in picks {
            let dest = tmp.appendingPathComponent(String(UUID().uuidString.prefix(6)) + "-" + (entry.path as NSString).lastPathComponent)
            if (try? await Task.detached { try engine.extract(entryPath: entry.path, from: job.url, to: dest) }.value) != nil {
                _ = try? await library.add(dest, analyze: false)
                try? FileManager.default.removeItem(at: dest)
                n += 1
            }
        }
        toast = "Added \(n) photos & videos to Files"
    }

    func clearFinishedJobs() {
        let finished = importJobs.filter { $0.phase == "Done" || $0.phase == "Failed" || $0.phase == "Already imported" }
        for job in finished where job.url.path.contains("nexus-staging") { try? FileManager.default.removeItem(at: job.url) }
        importJobs.removeAll { j in finished.contains { $0.id == j.id } }
    }

    /// Adds records produced by device or account connectors.
    func ingest(_ items: [Item], conversations: [Conversation] = [], label: String) async -> VaultStore.UpsertResult {
        let s = store!
        let result = (try? await Task.detached(priority: .userInitiated) { () -> VaultStore.UpsertResult in
            let r = try s.upsert(items, importId: "connector:\(label)")
            if !conversations.isEmpty { try s.upsert(conversations: conversations); try s.refreshConversationStats() }
            s.bumpDataVersion()
            return r
        }.value) ?? VaultStore.UpsertResult()
        itemCount = (try? store.itemCount()) ?? itemCount
        toast = "\(label): \(result.inserted) new, \(result.updated) updated"
        refreshAnalysis()
        return result
    }

    // MARK: Analysis

    func refreshAnalysis(force: Bool = false) {
        guard let store else { return }
        if !force, analysis.dataVersion == store.dataVersion, !analysis.isEmpty || itemCount == 0 { return }
        analysisTask?.cancel()
        analysisStatus = AnalysisStatus(phase: "Starting analysis", fraction: 0.01)
        let selfReport = store.codable([Int].self, for: "selfReport.miniIPIP")
        let s = store
        analysisTask = Task {
            let result = await Task.detached(priority: .utility) { () -> VaultAnalysis? in
                let engine = AnalysisEngine(store: s)
                let a = try? engine.compute(selfReport: selfReport) { p in
                    Task { @MainActor in AppState.shared.analysisStatus = AnalysisStatus(phase: p.phase, fraction: p.fraction) }
                }
                if let a { s.saveAnalysis(a, key: "vault", version: a.dataVersion) }
                return a
            }.value
            if let result, !Task.isCancelled {
                withAnimation(.spring(duration: 0.5)) { analysis = result }
                InsightNotifier.schedule(result)
            }
            analysisStatus = nil
        }
    }

    // MARK: Sample data

    /// Loads a clearly fictional sample life so every feature can be explored before importing.
    func loadDemoData() async {
        guard let s = store else { return }
        toast = "Creating a sample life…"
        let result = try? await Task.detached(priority: .userInitiated) { try DemoData.load(into: s) }.value
        hasDemoData = DemoData.isLoaded(in: s)
        itemCount = (try? s.itemCount()) ?? itemCount
        identityAliases = IdentityResolver.aliases(in: s)
        toast = "Sample life loaded (\((result?.inserted ?? 0).formatted()) fictional records). Remove it anytime in Settings."
        refreshAnalysis(force: true)
    }

    /// Removes only the sample records; anything you imported stays.
    func removeDemoData() async {
        guard let s = store else { return }
        try? await Task.detached(priority: .userInitiated) { try DemoData.remove(from: s) }.value
        hasDemoData = false
        itemCount = (try? s.itemCount()) ?? 0
        identityAliases = IdentityResolver.aliases(in: s)
        toast = "Sample data removed"
        refreshAnalysis(force: true)
    }

    func saveSelfReport(_ answers: [Int]) {
        store.setCodable(answers, for: "selfReport.miniIPIP")
        refreshAnalysis(force: true)
    }

    var selfReport: [Int]? { store?.codable([Int].self, for: "selfReport.miniIPIP") }

    func setIdentity(_ names: [String]) async {
        let s = store!
        try? await Task.detached { try IdentityResolver.setAliases(names, store: s) }.value
        identityAliases = names
        refreshAnalysis(force: true)
    }

    func eraseEverything() async {
        let s = store!
        try? await Task.detached { try s.eraseAll() }.value
        for f in library.files { library.delete(f) }
        analysis = VaultAnalysis()
        itemCount = 0
        identityAliases = []
        hasDemoData = false
        importJobs.removeAll()
    }

    func deleteSource(_ source: String) async {
        let s = store!
        try? await Task.detached { try s.deleteItems(source: source) }.value
        itemCount = (try? store.itemCount()) ?? 0
        refreshAnalysis(force: true)
    }
}

enum MainTab: String, CaseIterable, Hashable {
    case home, explore, chat, you, connect
}
