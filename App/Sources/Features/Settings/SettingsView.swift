import SwiftUI
import GRDB
import NexusKit

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var lock: PrivacyLock
    @EnvironmentObject var ai: AIHub
    @State private var confirmErase = false
    @State private var exportURL: URL?
    @State private var dailyInsight = InsightNotifier.isEnabled

    var body: some View {
        List {
            Section("Identity") {
                NavigationLink { IdentityView() } label: {
                    VStack(alignment: .leading) {
                        Text("Which speaker is you?")
                        Text(app.identityAliases.isEmpty ? "Not set — tap to choose" : app.identityAliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("AI") {
                NavigationLink { ModelsView() } label: { Label("AI models", systemImage: "cpu") }
                Toggle("Load AI model at launch", isOn: $ai.autoLoadOnLaunch)
                LabeledContent("Apple Intelligence", value: ai.appleStatus.message)
            }
            Section {
                Toggle(isOn: $dailyInsight) {
                    VStack(alignment: .leading) {
                        Text("Daily insight")
                        Text("One discovery about you each morning at 9. Shown on your lock screen.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: dailyInsight) { _, on in
                    guard on != InsightNotifier.isEnabled else { return }
                    Task {
                        let result = await InsightNotifier.setEnabled(on, analysis: app.analysis)
                        if result != on { dailyInsight = result; app.toast = "Allow notifications for NEXUS in Settings to get daily insights." }
                    }
                }
            } header: { Text("Notifications") }
            Section("Privacy") {
                Toggle("Lock with Face ID", isOn: $lock.enabled)
                if GoogleConnector.isSignedIn {
                    Button(role: .destructive) { GoogleConnector.signOut(); app.toast = "Signed out of Google" } label: { Label("Sign out of Google", systemImage: "g.circle") }
                }
                Text("Your data never leaves this iPhone. NEXUS only goes online to download models you choose or when you connect an account.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Data") {
                LabeledContent("Records", value: app.itemCount.formatted())
                LabeledContent("Files", value: "\(app.library.files.count) · \(formatBytes(app.library.totalSize))")
                Button { app.refreshAnalysis(force: true) } label: { Label("Recompute analysis", systemImage: "arrow.triangle.2.circlepath") }
                Button { Task { exportURL = await BackupService.export(app: app) } } label: { Label("Export backup (database file)", systemImage: "square.and.arrow.up") }
                if app.hasData {
                    Button { exportURL = try? LifeReport.make(analysis: app.analysis, narrative: "", name: app.identityAliases.first) } label: {
                        Label("Export Life Report (PDF)", systemImage: "doc.richtext")
                    }
                }
                if app.hasDemoData {
                    Button(role: .destructive) { Task { await app.removeDemoData() } } label: { Label("Remove sample data", systemImage: "theatermasks") }
                } else if !app.hasData {
                    Button { Task { await app.loadDemoData() } } label: { Label("Explore with a sample life", systemImage: "theatermasks.fill") }
                }
                NavigationLink { SourcesManager() } label: { Label("Manage sources", systemImage: "tray.full") }
                Button(role: .destructive) { confirmErase = true } label: { Label("Erase everything", systemImage: "trash") }
            }
            Section("About") {
                LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")")
                Text("NEXUS uses llama.cpp (MIT), GRDB (MIT), ZIPFoundation (MIT), Apple frameworks, and open-weight models from Qwen, Google Gemma, Meta Llama, Microsoft Phi, Liquid AI, IBM Granite, Mistral and Hugging Face under their licenses. Personality items: IPIP Mini-IPIP (public domain).").font(.caption).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("Settings")
        .confirmationDialog("Erase all NEXUS data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { Task { await app.eraseEverything() } }
        } message: { Text("This deletes all imported records, files, chats and analysis from this iPhone. Downloaded AI models are kept.") }
        .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) { if let exportURL { ShareSheet(items: [exportURL]) } }
    }
}

struct IdentityView: View {
    @EnvironmentObject var app: AppState
    @State private var candidates: [VaultStore.ActorStat] = []
    @State private var selected = Set<String>()
    @State private var custom = ""
    var body: some View {
        List {
            Section {
                Text("Pick every name you appear as in your chats (e.g. your full name, nickname, username). NEXUS then analyzes only your own messages for personality and language — never your friends' words.").font(.footnote)
            }
            Section("Detected speakers") {
                ForEach(candidates, id: \.name) { c in
                    Button {
                        if selected.contains(c.name) { selected.remove(c.name) } else { selected.insert(c.name) }
                    } label: {
                        HStack {
                            Image(systemName: selected.contains(c.name) ? "checkmark.circle.fill" : "circle").foregroundStyle(Theme.cyan)
                            VStack(alignment: .leading) {
                                Text(c.name).foregroundStyle(.white)
                                Text("in \(c.threads) chats · \(c.messages.formatted()) messages").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section("Add a name") {
                HStack {
                    TextField("Another name you use", text: $custom)
                    Button("Add") { selected.insert(custom); custom = "" }.disabled(custom.isEmpty)
                }
            }
            Button("Save") { Task { await app.setIdentity(Array(selected)) } }.disabled(selected.isEmpty)
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("Your identity")
        .task {
            selected = Set(app.identityAliases)
            if let store = app.store { candidates = IdentityResolver.candidates(store: store) }
        }
    }
}

struct SourcesManager: View {
    @EnvironmentObject var app: AppState
    @State private var confirm: String?
    var body: some View {
        List {
            ForEach(app.analysis.overview.sources) { s in
                HStack {
                    Image(systemName: SourceKind.from(s.name).symbol).foregroundStyle(Theme.cyan)
                    Text(SourceKind.from(s.name).displayName)
                    Spacer()
                    Text(s.count.formatted()).foregroundStyle(.secondary)
                }
                .swipeActions { Button(role: .destructive) { confirm = s.name } label: { Label("Delete", systemImage: "trash") } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("Sources")
        .confirmationDialog("Delete all \(SourceKind.from(confirm).displayName) data?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("Delete", role: .destructive) { if let c = confirm { Task { await app.deleteSource(c) } } }
        }
    }
}

@MainActor
enum BackupService {
    /// Copies the vault database (consistent snapshot) into a shareable file.
    static func export(app: AppState) async -> URL? {
        guard let store = app.store else { return nil }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("NEXUS-backup-\(Date().formatted(.iso8601.year().month().day())).sqlite")
        try? FileManager.default.removeItem(at: dest)
        do {
            try await Task.detached {
                try store.writer.backup(to: DatabaseQueueFactory.make(path: dest.path))
            }.value
            return dest
        } catch { return nil }
    }
}

enum DatabaseQueueFactory {
    static func make(path: String) throws -> DatabaseQueue { try DatabaseQueue(path: path) }
}
