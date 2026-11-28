import SwiftUI
import PDFKit
import AVKit
import QuickLook
import QuickLookThumbnailing
import UniformTypeIdentifiers
import NexusKit

struct FilesView: View {
    @EnvironmentObject var app: AppState
    @State private var showImporter = false
    @State private var filter: FileKind?
    @State private var search = ""
    @State private var selection = Set<String>()
    @State private var selecting = false
    @State private var analyzeFiles: [LibraryFile] = []

    var files: [LibraryFile] {
        app.library.files.filter { (filter == nil || $0.fileKind == filter) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || ($0.summary ?? "").localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        Button { filter = nil } label: { Chip(text: "All", selected: filter == nil) }
                        ForEach([FileKind.image, .pdf, .document, .text, .csv, .json, .audio, .video], id: \.self) { k in
                            Button { filter = k } label: { Chip(text: k.rawValue.capitalized, symbol: k.symbol, selected: filter == k) }
                        }
                    }
                }
                if app.library.files.isEmpty {
                    EmptyStateView(symbol: "folder.badge.plus", title: "No files yet", message: "Add photos, PDFs, Word/Excel/PowerPoint files, CSV, JSON, text, audio or video. NEXUS reads them on-device and its AI models analyze them together.", actionTitle: "Add files") { showImporter = true }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(files) { f in
                        if selecting {
                            Button { toggle(f) } label: { FileCell(file: f, selected: selection.contains(f.id)) }.buttonStyle(.plain)
                        } else {
                            NavigationLink { FileViewer(file: f) } label: { FileCell(file: f, selected: false) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button { analyzeFiles = [f] } label: { Label("Analyze with AI", systemImage: "sparkles") }
                                    Button(role: .destructive) { app.library.delete(f) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                }
                Text("\(app.library.files.count) files · \(formatBytes(app.library.totalSize))").font(.caption).foregroundStyle(.white.opacity(0.5))
            }
            .padding(16).padding(.bottom, 120)
        }
        .cosmicScreen()
        .navigationTitle("Files")
        .searchable(text: $search, prompt: "Search names and contents")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if selecting {
                    Button("Analyze \(selection.count)") { analyzeFiles = app.library.files.filter { selection.contains($0.id) }; selecting = false; selection = [] }
                        .disabled(selection.isEmpty)
                }
                Button(selecting ? "Cancel" : "Select") { selecting.toggle(); selection = [] }
                Button { showImporter = true } label: { Image(systemName: "plus") }
            }
        }
        .documentPicker(isPresented: $showImporter, types: [.item]) { urls in
            Task {
                for u in urls {
                    _ = try? await app.library.add(u)
                    if AppState.isPrivateCopy(u) { try? FileManager.default.removeItem(at: u) }
                }
            }
        }
        .sheet(isPresented: Binding(get: { !analyzeFiles.isEmpty }, set: { if !$0 { analyzeFiles = [] } })) {
            NavigationStack { FileAnalysisView(files: analyzeFiles) }
        }
    }

    func toggle(_ f: LibraryFile) { if selection.contains(f.id) { selection.remove(f.id) } else { selection.insert(f.id) } }
}

struct FileCell: View {
    let file: LibraryFile
    let selected: Bool
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 6) {
            FileThumb(file: file, size: 96)
                .overlay(alignment: .topTrailing) {
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.cyan).background(Circle().fill(.black)).padding(4) }
                    else if app.library.analyzing.contains(file.id) { ProgressView().tint(.white).padding(4) }
                    else if file.analysisLevel >= 2 { Image(systemName: "sparkles").font(.caption2).foregroundStyle(Theme.gold).padding(5) }
                }
            Text(file.name).font(.caption2).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
        }
    }
}

struct FileThumb: View {
    let file: LibraryFile
    var size: CGFloat = 60
    @EnvironmentObject var app: AppState
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.18).fill(Color.white.opacity(0.07))
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.18))
            } else {
                VStack(spacing: 2) {
                    Image(systemName: file.fileKind.symbol).font(.system(size: size * 0.32)).foregroundStyle(Theme.accentGradient)
                    if size > 50 { Text(file.ext.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.6)) }
                }
            }
        }
        .frame(width: size, height: size)
        .task(id: file.id) {
            let url = app.library.url(for: file)
            let req = QLThumbnailGeneratorRequestFactory.make(url: url, size: size)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { image = rep.uiImage }
        }
    }
}

enum QLThumbnailGeneratorRequestFactory {
    static func make(url: URL, size: CGFloat) -> QLThumbnailGenerator.Request {
        QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: UIScreen.main.scale, representationTypes: .all)
    }
}

/// Opens any file inside NEXUS: images, PDFs, text/code, CSV tables, JSON, audio/video, Office docs.
struct FileViewer: View {
    let file: LibraryFile
    @EnvironmentObject var app: AppState
    @State private var showAnalysis = false
    @State private var showShare = false

    var url: URL { app.library.url(for: file) }

    var body: some View {
        VStack(spacing: 0) {
            content
            if let s = file.summary, !s.isEmpty {
                Text(s).font(.caption).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, alignment: .leading).padding(10).background(.ultraThinMaterial)
            }
        }
        .background(Color.black)
        .navigationTitle(file.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showAnalysis = true } label: { Image(systemName: "sparkles") }
                Button { showShare = true } label: { Image(systemName: "square.and.arrow.up") }
            }
        }
        .sheet(isPresented: $showAnalysis) { NavigationStack { FileAnalysisView(files: [file]) } }
        .sheet(isPresented: $showShare) { ShareSheet(items: [url]) }
    }

    @ViewBuilder var content: some View {
        switch file.fileKind {
        case .image: ZoomableImage(url: url)
        case .pdf: PDFKitView(url: url)
        case .csv: CSVTableView(url: url)
        case .json: JSONTreeView(url: url)
        case .text: TextFileView(url: url, isHTML: ["html", "htm"].contains(file.ext))
        case .audio, .video: VideoPlayer(player: AVPlayer(url: url))
        default: QuickLookView(url: url)
        }
    }
}

struct ZoomableImage: View {
    let url: URL
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    var body: some View {
        GeometryReader { geo in
            if let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img).resizable().scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(scale).offset(offset)
                    .gesture(MagnifyGesture().onChanged { scale = max(1, min(6, last * $0.magnification)) }.onEnded { _ in last = scale })
                    .simultaneousGesture(DragGesture().onChanged { v in
                        guard scale > 1 else { return }
                        offset = CGSize(width: lastOffset.width + v.translation.width, height: lastOffset.height + v.translation.height)
                    }.onEnded { _ in lastOffset = offset })
                    .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5; last = scale; offset = .zero; lastOffset = .zero } }
            } else {
                Text("Can't display this image").foregroundStyle(.white)
            }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .black
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let c = QLPreviewController()
        c.dataSource = context.coordinator
        return c
    }
    func updateUIViewController(_ vc: QLPreviewController, context: Context) {}
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}

struct TextFileView: View {
    let url: URL
    var isHTML = false
    @State private var text = ""
    @State private var find = ""
    var body: some View {
        ScrollView {
            Text(highlighted).font(.system(.footnote, design: .monospaced)).foregroundStyle(.white).textSelection(.enabled).padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .searchable(text: $find, prompt: "Find in file")
        .task {
            var t = MediaAnalyzer.readText(url)
            if isHTML { t = TextUtils.stripHTML(t) }
            text = String(t.prefix(400_000))
        }
    }
    var highlighted: AttributedString {
        var a = AttributedString(text)
        guard !find.isEmpty else { return a }
        var search = a.startIndex
        while let r = a[search...].range(of: find, options: .caseInsensitive) {
            a[r].backgroundColor = .yellow.opacity(0.5)
            search = r.upperBound
        }
        return a
    }
}

struct CSVTableView: View {
    let url: URL
    @State private var table: CSVTable?
    @State private var summary = ""
    @State private var sortColumn: Int?
    @State private var ascending = true
    var rows: [[String]] {
        guard let t = table else { return [] }
        guard let c = sortColumn else { return Array(t.rows.prefix(2_000)) }
        return t.rows.prefix(5_000).sorted { a, b in
            let x = c < a.count ? a[c] : "", y = c < b.count ? b[c] : ""
            if let dx = Double(x), let dy = Double(y) { return ascending ? dx < dy : dx > dy }
            return ascending ? x < y : x > y
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !summary.isEmpty {
                DisclosureGroup("Column summary") { Text(summary).font(.caption).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, alignment: .leading) }
                    .padding(10).tint(.white)
            }
            ScrollView([.horizontal, .vertical]) {
                if let t = table {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                                HStack(spacing: 0) {
                                    ForEach(0..<t.header.count, id: \.self) { c in
                                        Text(c < r.count ? r[c] : "").font(.caption).foregroundStyle(.white).lineLimit(2).frame(width: 140, alignment: .leading).padding(6)
                                    }
                                }
                                .background(i % 2 == 0 ? Color.white.opacity(0.03) : Color.clear)
                            }
                        } header: {
                            HStack(spacing: 0) {
                                ForEach(Array(t.header.enumerated()), id: \.offset) { c, h in
                                    Button { if sortColumn == c { ascending.toggle() } else { sortColumn = c; ascending = true } } label: {
                                        HStack(spacing: 3) {
                                            Text(h).font(.caption.weight(.bold)).lineLimit(1)
                                            if sortColumn == c { Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 8)) }
                                        }
                                        .frame(width: 140, alignment: .leading).padding(6)
                                    }
                                    .foregroundStyle(Theme.cyan)
                                }
                            }
                            .background(Color(white: 0.1))
                        }
                    }
                }
            }
        }
        .task {
            let (s, t) = OfficeText.describeCSV(MediaAnalyzer.readText(url))
            summary = s; table = t
        }
    }
}

struct JSONTreeView: View {
    let url: URL
    @State private var root: JSONNode?
    var body: some View {
        List {
            if let root { JSONNodeView(node: root) } else { ProgressView() }
        }
        .scrollContentBackground(.hidden)
        .task {
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count < 60_000_000, let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                root = JSONNode(key: url.lastPathComponent, value: obj)
            }
        }
    }
}

struct JSONNode: Identifiable {
    let id = UUID()
    let key: String
    let value: Any
    var children: [JSONNode]? {
        if let d = value as? [String: Any] { return d.keys.sorted().prefix(500).map { JSONNode(key: $0, value: d[$0]!) } }
        if let a = value as? [Any] { return a.prefix(500).enumerated().map { JSONNode(key: "[\($0.offset)]", value: $0.element) } }
        return nil
    }
    var preview: String {
        if let d = value as? [String: Any] { return "{\(d.count)}" }
        if let a = value as? [Any] { return "[\(a.count)]" }
        if let s = value as? String { return "\"\(TextUtils.truncate(s, 80))\"" }
        return "\(value)"
    }
}

struct JSONNodeView: View {
    let node: JSONNode
    var body: some View {
        if let kids = node.children {
            DisclosureGroup {
                ForEach(kids) { JSONNodeView(node: $0) }
            } label: { row }
        } else {
            row
        }
    }
    var row: some View {
        HStack {
            Text(node.key).font(.caption.monospaced().weight(.semibold)).foregroundStyle(Theme.cyan)
            Text(node.preview).font(.caption.monospaced()).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
        }
    }
}

/// Runs the cooperative multimodal pipeline on one or more files and shows how each engine contributed.
struct FileAnalysisView: View {
    let files: [LibraryFile]
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @StateObject private var pipeline = MultimodalPipeline()
    @State private var question = ""
    @State private var result: MultimodalPipeline.Result?
    @State private var running = false
    @State private var deep = false
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(files) { f in VStack { FileThumb(file: f, size: 70); Text(f.name).font(.caption2).lineLimit(1).frame(width: 80).foregroundStyle(.white.opacity(0.7)) } } }
                }
                TextField("What do you want to know? (optional)", text: $question, axis: .vertical).padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08))).foregroundStyle(.white)
                Toggle(isOn: $deep) { Label("Deep: ask the whole AI Council", systemImage: "person.3.sequence.fill") }.tint(Theme.violet)
                Button { Task { await run() } } label: { Label(running ? "Analyzing…" : "Analyze", systemImage: "sparkles").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(GlowButtonStyle()).disabled(running)
                if running { HStack { ProgressView().tint(Theme.cyan); Text(pipeline.status).font(.caption).foregroundStyle(.white.opacity(0.7)) } }
                if let r = result {
                    MarkdownText(text: r.answer).glassCard()
                    SectionHeader(title: "How the engines worked together", symbol: "point.3.connected.trianglepath.dotted")
                    ForEach(r.steps) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.engine).font(.caption.weight(.bold)).foregroundStyle(Theme.cyan)
                            Text(s.role).font(.caption2).foregroundStyle(.white.opacity(0.5))
                            Text(s.output).font(.caption).foregroundStyle(.white.opacity(0.8))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(padding: 12, cornerRadius: 14)
                    }
                }
                if !ai.canSee {
                    Text("Tip: add a vision model (Qwen3.5 2B or LFM2.5-VL) so NEXUS can look at images, scanned pages and video frames — not just read their text.").font(.caption).foregroundStyle(Theme.gold)
                }
            }
            .padding(16)
        }
        .cosmicScreen()
        .navigationTitle("Analyze")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
    }

    func run() async {
        running = true
        result = await pipeline.analyze(files: files, library: app.library, question: question.isEmpty ? nil : question, deep: deep)
        if let r = result, let f = files.first, files.count == 1 { app.library.saveAnalysis(f, summary: f.summary ?? "", details: r.answer) }
        running = false
    }
}

struct FilePickerSheet: View {
    var onPick: ([LibraryFile]) -> Void
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var selection = Set<String>()
    var body: some View {
        NavigationStack {
            List(app.library.files, selection: $selection) { f in
                HStack { FileThumb(file: f, size: 40); Text(f.name).lineLimit(1) }.tag(f.id)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Attach files")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Attach") { onPick(app.library.files.filter { selection.contains($0.id) }); dismiss() }.disabled(selection.isEmpty) }
            }
            .overlay { if app.library.files.isEmpty { Text("No files in NEXUS yet").foregroundStyle(.secondary) } }
        }
    }
}
