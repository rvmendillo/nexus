import SwiftUI
import NexusKit

struct TwinPickerView: View {
    @EnvironmentObject var app: AppState
    @State private var search = ""
    var body: some View {
        List {
            Section {
                Text("Conversation Twins are clearly-labelled simulations. NEXUS learns how someone texts — length, slang, Taglish, emoji, humour — from your real chats, then replies in their style using their actual past replies as examples.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.7))
            }
            .listRowBackground(Color.clear)
            Section("You") {
                NavigationLink { TwinChatView(name: app.identityAliases.first ?? "You", isSelf: true) } label: {
                    HStack { Avatar(name: app.identityAliases.first ?? "You", size: 40); VStack(alignment: .leading) { Text("Your past self").font(.headline); Text("Texts like you do").font(.caption).foregroundStyle(.secondary) } }
                }
            }
            Section("People from your chats") {
                ForEach(app.analysis.people.filter { $0.received >= 30 && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }.prefix(80)) { p in
                    NavigationLink { TwinChatView(name: p.name, isSelf: false) } label: {
                        HStack { Avatar(name: p.name, size: 40); VStack(alignment: .leading) { Text(p.name).font(.headline); Text("\(p.received.formatted()) of their messages to learn from").font(.caption).foregroundStyle(.secondary) } }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .searchable(text: $search)
        .navigationTitle("Conversation Twins")
    }
}

@MainActor
final class TwinViewModel: ObservableObject {
    struct Bubble: Identifiable, Equatable { let id = UUID(); let fromTwin: Bool; let text: String }
    enum Mode: String, CaseIterable { case realistic = "Realistic", echo = "Real replies" }

    @Published var style: PersonaStyle?
    @Published var bubbles: [Bubble] = []
    @Published var typing = false
    @Published var loading = true
    @Published var mode: Mode = .realistic
    @Published var input = ""
    @Published var speakReplies = false
    /// A stable, per-person voice pitch so different twins sound different.
    var voicePitch: Float {
        let h = name.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value }
        return 0.85 + Float(h % 40) / 100
    }
    let name: String
    let isSelf: Bool
    private var history: [ChatTurn] = []

    init(name: String, isSelf: Bool) { self.name = name; self.isSelf = isSelf }

    func load() async {
        let store = AppState.shared.store!
        let n = name, s = isSelf
        let aliases = AppState.shared.identityAliases
        style = try? await Task.detached(priority: .userInitiated) { try PersonaAnalyzer.build(store: store, name: n, isSelf: s, aliases: aliases) }.value
        loading = false
        if !AIHub.shared.canGenerate { mode = .echo }
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let style, !typing else { return }
        input = ""
        bubbles.append(Bubble(fromTwin: false, text: text))
        typing = true
        Task {
            let replies: [String]
            if mode == .realistic && AIHub.shared.canGenerate {
                let examples = PersonaAnalyzer.similarExchanges(style, to: text, limit: 10)
                var turns: [ChatTurn] = [.system(Prompts.twin(style: style, isSelf: isSelf))]
                for ex in examples.reversed() {
                    turns.append(.user(String(ex.prompt.prefix(300))))
                    turns.append(.assistant(ex.reply.joined(separator: "\n")))
                }
                turns += history.suffix(10)
                turns.append(.user(text))
                var sampling = LlamaEngine.Sampling.creative
                sampling.maxTokens = max(60, min(220, Int(style.averageWords * 6 * max(1, style.burstSize))))
                // Real past exchanges go in as genuine chat turns, so the model imitates the rhythm, not a transcript.
                var raw = ""
                do {
                    for try await piece in AIHub.shared.generate(turns, purpose: .twin, sampling: sampling) { raw += piece }
                } catch {
                    raw = ""
                }
                let cleaned = (raw.components(separatedBy: "\nUser:").first ?? raw)
                    .replacingOccurrences(of: "Assistant:", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                replies = PersonaAnalyzer.stylize(cleaned.isEmpty ? (examples.first?.reply.joined(separator: "\n") ?? "…") : cleaned, style: style, seed: bubbles.count)
            } else {
                let best = PersonaAnalyzer.similarExchanges(style, to: text, limit: 5)
                let pick = best.isEmpty ? [style.samples.randomElement() ?? "…"] : best[bubbles.count % max(1, min(3, best.count))].reply
                replies = Array(pick.prefix(4))
            }
            history.append(.user(text))
            history.append(.assistant(replies.joined(separator: "\n")))
            // Human-like pacing: typing time scales with message length and their burst habit.
            for r in replies {
                let delay = min(2.8, 0.5 + Double(r.count) * 0.035)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                bubbles.append(Bubble(fromTwin: true, text: r))
                if speakReplies { Speaker.shared.enqueue(r, rate: 0.52, pitch: voicePitch) }
                Haptics.soft()
            }
            typing = false
        }
    }
}

struct TwinChatView: View {
    let name: String
    let isSelf: Bool
    @StateObject private var vm: TwinViewModel
    @State private var showStyle = false

    init(name: String, isSelf: Bool) {
        self.name = name
        self.isSelf = isSelf
        _vm = StateObject(wrappedValue: TwinViewModel(name: name, isSelf: isSelf))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "theatermasks.fill").foregroundStyle(Theme.gold)
                Text("Simulation of \(isSelf ? "your texting style" : name) — not the real person.").font(.caption2).foregroundStyle(.white.opacity(0.7))
                Spacer()
            }
            .padding(10).background(Theme.gold.opacity(0.12))
            if vm.loading {
                Spacer(); ProgressView("Learning how \(isSelf ? "you" : name) texts…").tint(Theme.cyan).foregroundStyle(.white); Spacer()
            } else if let style = vm.style, style.messageCount < 15 {
                Spacer()
                EmptyStateView(symbol: "person.fill.questionmark", title: "Not enough messages", message: "NEXUS found only \(style.messageCount) messages from \(name). Import more conversations to build a realistic twin.").padding()
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(vm.bubbles) { b in
                                HStack {
                                    if !b.fromTwin { Spacer(minLength: 60) }
                                    Text(b.text).padding(.horizontal, 13).padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(b.fromTwin ? Color.white.opacity(0.12) : Color(red: 0.0, green: 0.52, blue: 1.0)))
                                        .foregroundStyle(.white)
                                    if b.fromTwin { Spacer(minLength: 60) }
                                }
                                .id(b.id)
                                .transition(.scale(scale: 0.9, anchor: b.fromTwin ? .leading : .trailing).combined(with: .opacity))
                            }
                            if vm.typing { HStack { TypingDots().padding(12).background(Capsule().fill(Color.white.opacity(0.12))); Spacer() }.id("typing") }
                        }
                        .padding(12)
                        .animation(.spring(duration: 0.3), value: vm.bubbles)
                    }
                    .onChange(of: vm.bubbles.count) { _, _ in withAnimation { proxy.scrollTo(vm.bubbles.last?.id, anchor: .bottom) } }
                }
                HStack(spacing: 8) {
                    TextField("Message \(isSelf ? "your past self" : name)…", text: $vm.input, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                        .foregroundStyle(.white)
                        .onSubmit { vm.send() }
                    Button { vm.send() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)).foregroundStyle(Theme.cyan) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.ultraThinMaterial)
            }
        }
        .background(CosmicBackground())
        .navigationTitle(isSelf ? "Past you" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Mode", selection: $vm.mode) { ForEach(TwinViewModel.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Toggle(isOn: $vm.speakReplies) { Label("Speak replies", systemImage: "speaker.wave.2.fill") }
                    Button { showStyle = true } label: { Label("Texting style", systemImage: "person.text.rectangle") }
                    Button { vm.bubbles = [] } label: { Label("Clear", systemImage: "trash") }
                } label: { Image(systemName: "slider.horizontal.3") }
            }
        }
        .sheet(isPresented: $showStyle) { if let s = vm.style { StyleCard(style: s).presentationDetents([.medium, .large]) } }
        .task { await vm.load() }
    }
}

struct StyleCard: View {
    let style: PersonaStyle
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("How \(style.isSelf ? "you text" : style.name + " texts")").font(.title2.weight(.bold))
                Text(style.styleSummary).font(.subheadline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(title: "messages learned", value: style.messageCount.formatted(), symbol: "text.bubble.fill")
                    StatTile(title: "words / message", value: String(format: "%.1f", style.averageWords), symbol: "textformat.size")
                    StatTile(title: "emoji / message", value: String(format: "%.2f", style.emojiRate), symbol: "face.smiling")
                    StatTile(title: "messages per burst", value: String(format: "%.1f", style.burstSize), symbol: "square.stack.fill")
                }
                if !style.catchphrases.isEmpty { Text("Catchphrases").font(.headline); FlowLayout { ForEach(style.catchphrases, id: \.self) { Chip(text: $0) } } }
                if !style.topEmojis.isEmpty { Text("Emoji: " + style.topEmojis.joined(separator: " ")).font(.title3) }
                if let d = style.replyDelayMinutes { Text(String(format: "Typical reply delay: %.0f min", d)).font(.caption).foregroundStyle(.secondary) }
                Text(String(format: "Style confidence %.0f%% · %@", style.confidence * 100, style.languageMix)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }
}
