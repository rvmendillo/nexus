import SwiftUI
import UniformTypeIdentifiers
import NexusKit

struct ModelsView: View {
    @EnvironmentObject var models: ModelStore
    @EnvironmentObject var ai: AIHub
    @State private var filter = "Recommended"
    @State private var showImport = false
    @State private var showHF = false
    @State private var confirmDelete: ModelSpec?
    @State private var error: String?

    let filters = ["Recommended", "Vision", "All", "Installed"]
    var ram: Double { Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 }

    var shown: [ModelSpec] {
        switch filter {
        case "Vision": return models.allModels.filter { $0.hasVision }
        case "Installed": return models.installedModels
        case "All": return models.allModels
        default: return models.allModels.filter { $0.tier == .recommended || $0.tier == .lite }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deviceCard
                appleCard
                if let id = ai.loadedModelID, let spec = models.spec(id) { loadedCard(spec) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(filters, id: \.self) { f in Button { filter = f } label: { Chip(text: f, selected: filter == f) } } }
                }
                ForEach(shown) { spec in ModelCard(spec: spec, onDelete: { confirmDelete = spec }, onError: { error = $0 }) }
                if let importing = models.importingName {
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.cyan)
                        Text("Copying \(importing) into NEXUS…").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    }
                    .glassCard()
                }
                HStack {
                    Button { showImport = true } label: { Label("Import GGUF from Files", systemImage: "square.and.arrow.down") }
                    Spacer()
                    Button { showHF = true } label: { Label("Add from Hugging Face", systemImage: "plus.circle") }
                }
                .font(.subheadline.weight(.semibold))
                .glassCard()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Download speed").font(.headline).foregroundStyle(.white)
                    Stepper("Parallel connections: \(models.lanes)", value: $models.lanes, in: 1...8).foregroundStyle(.white)
                    Text("NEXUS downloads big models in 16 MB pieces over several connections at once, keeps finished pieces if you leave, and verifies the SHA-256 before installing. Keep the app open while downloading for best speed.")
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                    Text("Models use \(formatBytes(models.storageUsed)) on this iPhone.").font(.caption).foregroundStyle(Theme.cyan)
                }
                .glassCard()
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("AI Models")
        .fileImporter(isPresented: $showImport, allowedContentTypes: [UTType(filenameExtension: "gguf") ?? .data, .data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let model = urls.first { !$0.lastPathComponent.lowercased().contains("mmproj") } ?? urls.first
            let projector = urls.first { $0.lastPathComponent.lowercased().contains("mmproj") }
            if let model {
                Task {
                    do { _ = try await models.importGGUF(from: model, projector: projector) } catch { self.error = error.localizedDescription }
                }
            }
        }
        .sheet(isPresented: $showHF) { AddHuggingFaceSheet().presentationDetents([.medium]) }
        .alert("Delete \(confirmDelete?.name ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete download", role: .destructive) { if let s = confirmDelete { models.delete(s) } }
            if confirmDelete?.isCustom == true || confirmDelete?.id.hasPrefix("hf-") == true {
                Button("Remove from list", role: .destructive) { if let s = confirmDelete { models.removeCustom(s) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This frees \(formatBytes(confirmDelete?.totalBytes ?? 0)). You can download it again anytime.") }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        .onAppear { models.refresh(); ai.refreshAppleStatus() }
    }

    var deviceCard: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: "iphone.gen3", size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: "%.0f GB memory", ram.rounded())).font(.headline).foregroundStyle(.white)
                Text("\(formatBytes(AIHub.availableMemory)) free for AI right now").font(.caption).foregroundStyle(.white.opacity(0.65))
                Text("Models run fully on this iPhone with Metal GPU acceleration — no account, no API key, no internet after download.").font(.caption2).foregroundStyle(.white.opacity(0.5))
            }
        }
        .glassCard()
    }

    var appleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GradientIcon(symbol: "apple.intelligence", colors: [Theme.pink, Theme.violet], size: 38)
                VStack(alignment: .leading) {
                    Text("Apple Intelligence").font(.headline).foregroundStyle(.white)
                    Text(ai.appleStatus.message).font(.caption).foregroundStyle(ai.appleStatus.isAvailable ? Theme.mint : .white.opacity(0.6))
                }
                Spacer()
            }
            if ai.appleStatus.isAvailable {
                Toggle("Prefer for chat (no download needed)", isOn: $ai.preferAppleIntelligence).font(.subheadline).foregroundStyle(.white)
                Text("Apple's on-device model is fast and private. Downloaded models add vision, longer context and more languages; both join the AI Council in Deep mode.").font(.caption2).foregroundStyle(.white.opacity(0.55))
            }
        }
        .glassCard()
    }

    func loadedCard(_ spec: ModelSpec) -> some View {
        HStack {
            Image(systemName: "bolt.fill").foregroundStyle(Theme.mint)
            VStack(alignment: .leading) {
                Text("\(spec.name) is loaded").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text("Shared by Chat, Files, Twin, Storybook and Synthesis").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Button("Unload") { ai.unload() }.font(.caption.weight(.semibold))
        }
        .glassCard()
    }
}

struct ModelCard: View {
    let spec: ModelSpec
    var onDelete: () -> Void
    var onError: (String) -> Void
    @EnvironmentObject var models: ModelStore
    @EnvironmentObject var ai: AIHub
    @State private var loading = false

    var state: ModelStore.InstallState { models.states[spec.id] ?? .notInstalled }
    var fits: Bool { spec.estimatedRAM < Int64(Double(ProcessInfo.processInfo.physicalMemory) * 0.55) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GradientIcon(symbol: spec.hasVision ? "eye.fill" : "cpu", colors: spec.hasVision ? [Theme.pink, Theme.gold] : [Theme.cyan, Theme.violet], size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(spec.name).font(.headline).foregroundStyle(.white)
                        if ai.preferredModelID == spec.id { Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.gold) }
                    }
                    Text("\(spec.publisher) · \(spec.parameters) · \(spec.quant) · \(spec.displaySize)").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text(spec.tier.label).font(.caption2.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.1))).foregroundStyle(.white.opacity(0.8))
            }
            Text(spec.summary).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            FlowLayout(spacing: 6) {
                ForEach(spec.capabilities, id: \.self) { c in Chip(text: c.rawValue.capitalized, symbol: symbol(c)) }
                Chip(text: fits ? "Runs well on this iPhone" : "May need more memory", symbol: fits ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
            }
            switch state {
            case .downloading(let s):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: s.fraction).tint(Theme.cyan)
                    HStack {
                        Text("\(s.phase) · \(formatBytes(s.received)) of \(formatBytes(s.total))").font(.caption.monospacedDigit())
                        Spacer()
                        Text("\(formatBytes(Int64(s.speed)))/s · \(s.lanes) lanes" + (s.eta.map { " · \(formatETA($0))" } ?? "")).font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    Button("Pause") { models.pause(spec) }.font(.caption.weight(.semibold))
                }
            case .partial(let bytes):
                HStack {
                    Text("Paused at \(formatBytes(bytes))").font(.caption).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button { models.download(spec) } label: { Label("Resume", systemImage: "play.fill") }.font(.subheadline.weight(.semibold))
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                }
            case .installed:
                HStack(spacing: 10) {
                    if ai.loadedModelID == spec.id {
                        Label("Loaded", systemImage: "bolt.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint)
                    } else {
                        Button {
                            loading = true
                            Task {
                                do { _ = try await ai.load(spec.id); ai.preferredModelID = spec.id } catch { onError(error.localizedDescription) }
                                loading = false
                            }
                        } label: { Label(loading ? "Loading…" : "Load", systemImage: "play.circle.fill") }
                        .font(.subheadline.weight(.semibold)).disabled(loading)
                    }
                    Button { ai.preferredModelID = spec.id } label: { Label("Primary", systemImage: ai.preferredModelID == spec.id ? "star.fill" : "star") }.font(.caption)
                    Button {
                        if ai.councilModelIDs.contains(spec.id) { ai.councilModelIDs.removeAll { $0 == spec.id } } else { ai.councilModelIDs.append(spec.id) }
                    } label: { Label("Council", systemImage: ai.councilModelIDs.contains(spec.id) ? "person.3.fill" : "person.3") }.font(.caption)
                    Spacer()
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                }
                if case .loading(let p, let name) = ai.state, name == spec.name { ProgressView(value: p).tint(Theme.mint) }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Text(message).font(.caption).foregroundStyle(Theme.coral)
                    Button { models.download(spec) } label: { Label("Try again", systemImage: "arrow.clockwise") }.font(.subheadline.weight(.semibold))
                }
            case .notInstalled:
                Button { models.download(spec) } label: {
                    Label("Download \(spec.displaySize)", systemImage: "arrow.down.circle.fill").font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 9)
                }
                .buttonStyle(GlowButtonStyle())
            }
        }
        .glassCard()
    }

    func symbol(_ c: ModelSpec.Capability) -> String {
        switch c {
        case .text: return "text.bubble"
        case .vision: return "eye"
        case .multilingual: return "globe"
        case .reasoning: return "brain"
        case .fast: return "bolt"
        case .embedding: return "point.3.connected.trianglepath.dotted"
        }
    }

    func formatETA(_ t: TimeInterval) -> String {
        t > 3600 ? String(format: "%.0fh %.0fm", t / 3600, (t.truncatingRemainder(dividingBy: 3600)) / 60) : t > 60 ? String(format: "%.0fm %.0fs", t / 60, t.truncatingRemainder(dividingBy: 60)) : String(format: "%.0fs", t)
    }
}

struct AddHuggingFaceSheet: View {
    @EnvironmentObject var models: ModelStore
    @Environment(\.dismiss) var dismiss
    @State private var repo = ""
    @State private var file = ""
    @State private var projector = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Any public GGUF on Hugging Face") {
                    TextField("Repository (e.g. bartowski/Qwen2.5-7B-Instruct-GGUF)", text: $repo).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("File (e.g. Qwen2.5-7B-Instruct-Q4_K_M.gguf)", text: $file).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Vision projector (optional mmproj file)", text: $projector).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if let error { Text(error).foregroundStyle(.red) }
                Button(busy ? "Checking…" : "Add model") {
                    busy = true
                    Task {
                        do {
                            let spec = try await models.addFromHuggingFace(repo: repo.trimmingCharacters(in: .whitespaces), file: file.trimmingCharacters(in: .whitespaces), projector: projector.isEmpty ? nil : projector)
                            models.download(spec)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                        busy = false
                    }
                }
                .disabled(repo.isEmpty || file.isEmpty || busy)
            }
            .navigationTitle("Add model")
        }
    }
}
