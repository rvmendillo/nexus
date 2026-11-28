import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import NexusKit

struct ChatView: View {
    var initialQuestion: String? = nil
    @StateObject private var vm = ChatViewModel()
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @ObservedObject private var launch = ChatLaunchRequest.shared
    @State private var showSessions = false
    @State private var showFiles = false
    @State private var showImporter = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var preview: LibraryFile?
    @State private var showModels = false
    @State private var sentInitial = false
    @FocusState private var focused: Bool

    let suggestions = ["What stands out most in my data?", "Describe my personality honestly", "Who am I closest to, and how has it changed?", "What should I focus on this year?", "What are my strengths and blind spots?", "Summarize my last few months"]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if vm.messages.isEmpty { welcome }
                        ForEach(vm.messages) { m in
                            MessageBubble(message: m, onPreview: { preview = $0 }).id(m.id)
                        }
                        if !vm.status.isEmpty {
                            HStack(spacing: 8) { TypingDots(); Text(vm.status).font(.caption).foregroundStyle(.white.opacity(0.65)) }.id("status")
                        }
                        Color.clear.frame(height: 8).id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.messages.last?.text) { _, _ in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: vm.messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
            composer
        }
        .background(CosmicBackground())
        .navigationTitle(vm.current?.title ?? "NEXUS Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button { showSessions = true } label: { Image(systemName: "list.bullet") } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { vm.newChat() } label: { Label("New chat", systemImage: "square.and.pencil") }
                    Picker("Mode", selection: $vm.mode) {
                        Label("Fast", systemImage: "bolt.fill").tag(ChatViewModel.Mode.fast)
                        Label("Deep (AI Council)", systemImage: "person.3.sequence.fill").tag(ChatViewModel.Mode.deep)
                    }
                    Button { showModels = true } label: { Label("AI models", systemImage: "cpu") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showSessions) { sessionsSheet }
        .sheet(isPresented: $showModels) { NavigationStack { ModelsView() } }
        .sheet(isPresented: $showFiles) { FilePickerSheet { vm.attach($0) } }
        .sheet(item: $preview) { f in NavigationStack { FileViewer(file: f) } }
        .documentPicker(isPresented: $showImporter, types: [.item]) { urls in
            Task {
                for u in urls {
                    if let f = try? await app.library.add(u) { vm.attach([f]) }
                    if AppState.isPrivateCopy(u) { try? FileManager.default.removeItem(at: u) }
                }
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let f = await PickedMedia.addToLibrary(item, library: app.library) { vm.attach([f]) }
                }
                photoItems = []
            }
        }
        .onAppear {
            vm.loadSessions()
            if let q = initialQuestion, !sentInitial { sentInitial = true; vm.newChat(); vm.send(q) }
            consumeLaunch()
        }
        .onChange(of: launch.pending) { _, _ in consumeLaunch() }
    }

    func consumeLaunch() {
        if let q = launch.pending {
            launch.pending = nil
            vm.newChat()
            vm.send(q)
        }
    }

    var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ConstellationLogo().frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hi\(app.userFirstName.map { ", \($0)" } ?? "")! I'm NEXUS.").font(.title3.weight(.bold)).foregroundStyle(.white)
                    Text(ai.canGenerate ? "Ask me anything about your life, people, habits or files. Powered privately by \(ai.activeEngineName)." : "I can answer from your data now; add an AI model for full conversations.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
            }
            FlowLayout {
                ForEach(suggestions, id: \.self) { s in Button { vm.send(s) } label: { Chip(text: s, symbol: "sparkle") } }
            }
            if !ai.canGenerate {
                NavigationLink { ModelsView() } label: { NavTile(title: "Add an AI model", subtitle: "Qwen3.5 2B is fast, multilingual and can see images", symbol: "cpu", colors: [Theme.cyan, Theme.mint]) }.buttonStyle(.plain)
            }
        }
        .padding(.top, 20)
    }

    var composer: some View {
        VStack(spacing: 8) {
            if !vm.pending.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(vm.pending) { f in
                            HStack(spacing: 6) {
                                FileThumb(file: f, size: 34)
                                Text(f.name).font(.caption).lineLimit(1).frame(maxWidth: 120).foregroundStyle(.white)
                                Button { vm.pending.removeAll { $0.id == f.id } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)) }
                            }
                            .padding(6).background(Capsule().fill(Color.white.opacity(0.08)))
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button { showImporter = true } label: { Label("Files", systemImage: "folder") }
                    Button { showFiles = true } label: { Label("From NEXUS Files", systemImage: "tray.full") }
                } label: {
                    Image(systemName: "paperclip").font(.title3).foregroundStyle(.white.opacity(0.85)).frame(width: 36, height: 36)
                }
                PhotosPicker(selection: $photoItems, maxSelectionCount: 4, matching: .any(of: [.images, .videos])) {
                    Image(systemName: "photo").font(.title3).foregroundStyle(.white.opacity(0.85)).frame(width: 36, height: 36)
                }
                TextField(vm.mode == .deep ? "Ask the AI Council…" : "Message NEXUS", text: $vm.input, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color.white.opacity(0.08)))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("chat.input")
                if vm.busy {
                    Button { vm.stop() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 32)).foregroundStyle(Theme.coral) }
                } else {
                    Button { vm.send() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)).foregroundStyle(Theme.accentGradient) }
                        .disabled(vm.input.trimmingCharacters(in: .whitespaces).isEmpty && vm.pending.isEmpty)
                        .accessibilityIdentifier("chat.send")
                }
            }
            HStack {
                Image(systemName: vm.mode == .deep ? "person.3.sequence.fill" : "bolt.fill").font(.caption2)
                Text(vm.mode == .deep ? "Deep · AI Council" : "Fast · \(ai.activeEngineName)").font(.caption2)
                Spacer()
                if let last = vm.messages.last, last.role == .assistant, !vm.busy {
                    Button { vm.regenerate() } label: { Label("Regenerate", systemImage: "arrow.clockwise").font(.caption2) }
                }
            }
            .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    var sessionsSheet: some View {
        NavigationStack {
            List {
                Button { vm.newChat(); showSessions = false } label: { Label("New chat", systemImage: "square.and.pencil") }
                ForEach(vm.sessions) { s in
                    Button { vm.open(s); showSessions = false } label: {
                        VStack(alignment: .leading) {
                            Text(s.title).foregroundStyle(.white)
                            Text(Date(timeIntervalSince1970: s.updatedAt).formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in for i in idx { vm.delete(vm.sessions[i]) } }
            }
            .navigationTitle("Chats")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showSessions = false } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct MessageBubble: View {
    let message: ChatViewModel.Message
    var onPreview: (LibraryFile) -> Void
    @State private var showSteps = false

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 50)
                VStack(alignment: .trailing, spacing: 6) {
                    if !message.attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(message.attachments) { f in Button { onPreview(f) } label: { FileThumb(file: f, size: 64) } } }
                        }
                    }
                    if !message.text.isEmpty {
                        Text(message.text).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.accentGradient))
                            .textSelection(.enabled)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.caption).foregroundStyle(Theme.cyan)
                    Text(message.engine ?? "NEXUS").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                }
                if message.text.isEmpty && message.isStreaming {
                    TypingDots()
                } else {
                    MarkdownText(text: message.text)
                }
                if let error = message.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.coral)
                }
                if !message.steps.isEmpty {
                    DisclosureGroup(isExpanded: $showSteps) {
                        ForEach(message.steps) { s in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(s.engine) — \(s.role)").font(.caption.weight(.semibold)).foregroundStyle(Theme.cyan)
                                Text(s.output).font(.caption).foregroundStyle(.white.opacity(0.7))
                            }
                            .padding(.vertical, 3)
                        }
                    } label: {
                        Label("How \(message.steps.count) engines worked together", systemImage: "point.3.connected.trianglepath.dotted").font(.caption)
                    }
                    .tint(.white.opacity(0.7))
                }
                if !message.isStreaming && !message.text.isEmpty {
                    HStack(spacing: 16) {
                        Button { UIPasteboard.general.string = message.text; Haptics.tap() } label: { Image(systemName: "doc.on.doc") }
                        ShareLink(item: message.text) { Image(systemName: "square.and.arrow.up") }
                        Button { Speaker.shared.speak(message.text) } label: { Image(systemName: "speaker.wave.2") }
                    }
                    .font(.caption).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.06)))
        }
    }
}

struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate * 5
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle().fill(Theme.cyan).frame(width: 7, height: 7)
                        .scaleEffect(0.6 + 0.4 * abs(sin(t + Double(i) * 0.7)))
                }
            }
        }
    }
}

/// Brings a Photos pick into the NEXUS library as the original file (keeps HEIC/EXIF; videos as movies).
enum PickedMedia {
    struct Movie: Transferable {
        let url: URL
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(contentType: .movie) { movie in
                SentTransferredFile(movie.url)
            } importing: { received in
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("Video-\(UUID().uuidString.prefix(6)).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: received.file, to: dest)
                return Movie(url: dest)
            }
        }
    }

    @MainActor
    static func addToLibrary(_ item: PhotosPickerItem, library: FileLibrary) async -> LibraryFile? {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try? await item.loadTransferable(type: Movie.self) else { return nil }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            return try? await library.add(movie.url)
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        let ext = item.supportedContentTypes.first(where: { $0.conforms(to: .image) })?.preferredFilenameExtension ?? "jpg"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Photo-\(UUID().uuidString.prefix(6)).\(ext)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (try? data.write(to: tmp)) != nil else { return nil }
        return try? await library.add(tmp)
    }
}
