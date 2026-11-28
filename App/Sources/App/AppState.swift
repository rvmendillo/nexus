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

    private(set) var store: VaultStore!
    private(set) var library: FileLibrary!
    private var analysisTask: Task<Void, Never>?
    private var importQueue: Task<Void, Never>?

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
        enqueueImport([legacy], force: false, silent: true)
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
        if !found.isEmpty { enqueueImport(found, force: false, moveAfter: true) }
    }

    // MARK: Imports

    func enqueueImport(_ urls: [URL], force: Bool, silent: Bool = false, moveAfter: Bool = false) {
        var local: [URL] = []
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-staging", isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let dest = staging.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + url.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                local.append(dest)
                if moveAfter { archiveImported(url) }
            } catch {
                importJobs.append(ImportJob(name: url.lastPathComponent, phase: "Failed", error: "Couldn't read the file: \(error.localizedDescription)", url: url))
            }
            _ = isDir
        }
        for url in local {
            let name = String(url.lastPathComponent.drop { $0 != "-" }.dropFirst())
            importJobs.append(ImportJob(name: name.isEmpty ? url.lastPathComponent : name, url: url))
        }
        runImportQueue(force: force)
    }

    private func archiveImported(_ url: URL) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let done = docs.appendingPathComponent("Imported", isDirectory: true)
        try? FileManager.default.createDirectory(at: done, withIntermediateDirectories: true)
        let dest = done.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: url, to: dest)
    }

    func rescan(_ job: ImportJob) {
        pendingReimport = nil
        importJobs.append(ImportJob(name: job.name, url: job.url))
        runImportQueue(force: true)
    }

    private func runImportQueue(force: Bool) {
        guard importQueue == nil else { return }
        importQueue = Task {
            while let index = importJobs.firstIndex(where: { $0.phase == "Waiting" }) {
                let job = importJobs[index]
                let id = job.id
                let engine = ImportEngine(store: store)
                importJobs[index].phase = "Starting"
                do {
                    let summary = try await Task.detached(priority: .userInitiated) {
                        try engine.run(url: job.url, options: ImportOptions(forceRescan: force)) { p in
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
            }
            analysisStatus = nil
        }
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
