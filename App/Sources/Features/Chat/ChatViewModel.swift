import SwiftUI
import GRDB
import NexusKit

/// ChatGPT-style assistant: sessions, streaming answers, file attachments, Fast/Deep (AI Council) modes.
@MainActor
final class ChatViewModel: ObservableObject {
    struct Message: Identifiable, Equatable {
        let id: String
        let role: ChatTurn.Role
        var text: String
        var attachments: [LibraryFile]
        var engine: String?
        var steps: [MultimodalPipeline.Step] = []
        var isStreaming = false
        var error: String?
        /// The exact user content sent to the model (question + retrieved context), reused for history
        /// so follow-up turns extend the model's KV cache instead of re-reading the whole chat.
        var sent: String?
        static func == (a: Message, b: Message) -> Bool { a.id == b.id && a.text == b.text && a.isStreaming == b.isStreaming && a.error == b.error && a.steps.count == b.steps.count }
    }

    enum Mode: String, CaseIterable { case fast = "Fast", deep = "Deep" }

    @Published var sessions: [ChatSessionRecord] = []
    @Published var current: ChatSessionRecord?
    @Published var messages: [Message] = []
    @Published var input = ""
    @Published var pending: [LibraryFile] = []
    @Published var mode: Mode = .fast
    @Published var status = ""
    @Published var busy = false
    private var task: Task<Void, Never>?
    private let pipeline = MultimodalPipeline()

    var app: AppState { AppState.shared }
    var ai: AIHub { AIHub.shared }

    func loadSessions() {
        guard let store = app.store else { return }
        sessions = (try? store.writer.read { db in try ChatSessionRecord.fetchAll(db, sql: "SELECT * FROM chatSession WHERE mode = 'assistant' ORDER BY pinned DESC, updatedAt DESC") }) ?? []
        if current == nil, let first = sessions.first { open(first) }
    }

    func open(_ s: ChatSessionRecord) {
        current = s
        let records = (try? app.store.writer.read { db in try ChatMessageRecord.fetchAll(db, sql: "SELECT * FROM chatMessage WHERE sessionId = ? ORDER BY createdAt", arguments: [s.id]) }) ?? []
        messages = records.map { r in
            Message(id: r.id, role: ChatTurn.Role(rawValue: r.role) ?? .assistant, text: r.text,
                    attachments: r.attachmentIds.compactMap { app.library.file(id: $0) }, engine: r.engine)
        }
    }

    func newChat() {
        stop()
        current = nil
        messages = []
        pending = []
    }

    func delete(_ s: ChatSessionRecord) {
        _ = try? app.store.writer.write { db in
            try db.execute(sql: "DELETE FROM chatMessage WHERE sessionId = ?", arguments: [s.id])
            try ChatSessionRecord.deleteOne(db, key: s.id)
        }
        if current?.id == s.id { newChat() }
        loadSessions()
    }

    func stop() {
        task?.cancel()
        task = nil
        busy = false
        status = ""
        if let i = messages.lastIndex(where: { $0.isStreaming }) { messages[i].isStreaming = false }
    }

    func attach(_ files: [LibraryFile]) {
        for f in files where !pending.contains(where: { $0.id == f.id }) { pending.append(f) }
    }

    func send(_ textOverride: String? = nil) {
        let text = (textOverride ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty, !busy else { return }
        input = ""
        let files = pending
        pending = []
        let session = ensureSession(title: text.isEmpty ? (files.first?.name ?? "Files") : text)
        let user = Message(id: UUID().uuidString, role: .user, text: text, attachments: files)
        let userID = user.id
        messages.append(user)
        persist(user, session: session)
        let reply = Message(id: UUID().uuidString, role: .assistant, text: "", attachments: [], engine: ai.activeEngineName, isStreaming: true)
        messages.append(reply)
        let replyID = reply.id
        busy = true
        Haptics.soft()
        let deep = mode == .deep
        task = Task {
            defer { busy = false; status = "" }
            do {
                if !files.isEmpty {
                    let result = await pipeline.analyzeWithStatus(files: files, library: app.library, question: text.isEmpty ? nil : text, deep: deep) { [weak self] s in self?.status = s }
                    update(replyID) { $0.text = result.answer; $0.steps = result.steps }
                    for f in files { app.library.saveAnalysis(f, summary: f.summary ?? "", details: result.answer) }
                } else if deep {
                    status = "Gathering what's relevant…"
                    let ctx = ContextBuilder.build(question: text, store: app.store, analysis: app.analysis)
                    let result = await ai.council(question: text, evidence: ctx.profile + "\n\n" + ctx.text, analyticFacts: app.analysis.synthesis.keyFacts.joined(separator: "\n")) { [weak self] s in self?.status = s }
                    update(replyID) { m in
                        m.text = result.answer
                        m.steps = result.opinions.map { MultimodalPipeline.Step(engine: $0.engine, role: "Council member", output: $0.text) }
                    }
                } else if ai.canGenerate {
                    status = "Thinking…"
                    let ctx = ContextBuilder.build(question: text, store: app.store, analysis: app.analysis)
                    var turns: [ChatTurn] = [.system(Prompts.assistant(profileCard: ctx.profile, userName: app.userFirstName))]
                    for m in messages.dropLast(2).suffix(16) where !m.text.isEmpty && m.error == nil {
                        turns.append(m.role == .user ? .user(m.sent ?? m.text) : .assistant(m.text))
                    }
                    let userTurn = ctx.text.isEmpty ? text : "\(text)\n\n[Relevant context from my data — use only if helpful]\n\(ctx.text)"
                    if let i = messages.firstIndex(where: { $0.id == userID }) { messages[i].sent = userTurn }
                    turns.append(.user(userTurn))
                    var first = true
                    // Coalesce tokens (~20 UI updates/s) so long answers don't re-render Markdown per token.
                    var buffered = ""
                    var lastFlush = Date.distantPast
                    for try await piece in ai.generate(turns, purpose: .chat, sampling: .balanced) {
                        if first { status = ""; first = false }
                        buffered += piece
                        if Date().timeIntervalSince(lastFlush) >= 0.05 {
                            let chunk = buffered
                            buffered = ""
                            lastFlush = Date()
                            update(replyID) { $0.text += chunk }
                        }
                    }
                    if !buffered.isEmpty {
                        let chunk = buffered
                        update(replyID) { $0.text += chunk }
                    }
                } else {
                    let answer = OfflineAnswerer.answer(text, analysis: app.analysis, store: app.store)
                    update(replyID) { $0.text = answer; $0.engine = "NEXUS Analytics" }
                }
            } catch {
                update(replyID) { $0.error = error.localizedDescription }
            }
            update(replyID) { $0.isStreaming = false; $0.engine = $0.engine ?? self.ai.activeEngineName }
            if let final = messages.first(where: { $0.id == replyID }) {
                persist(final, session: session)
            }
            touch(session)
            Haptics.tap()
        }
    }

    func regenerate() {
        guard !busy, let lastUser = messages.last(where: { $0.role == .user }) else { return }
        if let last = messages.last, last.role == .assistant {
            _ = try? app.store.writer.write { db in try ChatMessageRecord.deleteOne(db, key: last.id) }
            messages.removeLast()
        }
        if let idx = messages.lastIndex(where: { $0.id == lastUser.id }) {
            messages.remove(at: idx)
            _ = try? app.store.writer.write { db in try ChatMessageRecord.deleteOne(db, key: lastUser.id) }
        }
        pending = lastUser.attachments
        send(lastUser.text)
    }

    private func update(_ id: String, _ change: (inout Message) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }

    private func ensureSession(title: String) -> ChatSessionRecord {
        if let current { return current }
        let s = ChatSessionRecord(title: String(title.prefix(60)))
        try? app.store.writer.write { db in try s.insert(db) }
        current = s
        loadSessions()
        return s
    }

    private func touch(_ s: ChatSessionRecord) {
        var x = s
        x.updatedAt = Date().timeIntervalSince1970
        try? app.store.writer.write { db in try x.update(db) }
    }

    private func persist(_ m: Message, session: ChatSessionRecord) {
        var r = ChatMessageRecord(sessionId: session.id, role: m.role.rawValue, text: m.error.map { m.text + "\n\n⚠️ " + $0 } ?? m.text, attachments: m.attachments.map { $0.id }, engine: m.engine)
        r.id = m.id
        try? app.store.writer.write { db in try r.save(db) }
    }
}

extension MultimodalPipeline {
    func analyzeWithStatus(files: [LibraryFile], library: FileLibrary, question: String?, deep: Bool, status: @escaping (String) -> Void) async -> Result {
        let observer = Task { @MainActor in
            var last = ""
            while !Task.isCancelled {
                if self.status != last { last = self.status; status(last) }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        defer { observer.cancel() }
        return await analyze(files: files, library: library, question: question, deep: deep)
    }
}

/// Answers without any language model, using analysis results + search (always available).
enum OfflineAnswerer {
    static func answer(_ q: String, analysis a: VaultAnalysis, store: VaultStore) -> String {
        let lower = q.lowercased()
        if a.isEmpty { return "I don't have any of your data yet. Import an export in **Connect** and I'll be able to answer — and download an AI model in **AI Models** for full conversations." }
        var out = ""
        if lower.contains("personality") || lower.contains("who am i") || lower.contains("type") {
            out += "**\(a.personality.archetype)** (\(a.personality.typeCode))\n\n" + a.personality.traits.map { "- **\($0.name)**: \(Int($0.score))/100 — \($0.summary)" }.joined(separator: "\n")
        } else if lower.contains("strength") || lower.contains("weak") || lower.contains("improve") {
            out += "**Strengths**\n" + a.life.strengths.map { "- \($0.title): \($0.detail)" }.joined(separator: "\n")
            out += "\n\n**Growth areas**\n" + a.life.growthAreas.map { "- \($0.title): \($0.detail)" }.joined(separator: "\n")
        } else if lower.contains("interest") || lower.contains("hobby") {
            out += "Your top interests: " + a.interests.categories.prefix(6).map { "**\($0.name)**" }.joined(separator: ", ") + "."
        } else if let p = a.people.first(where: { lower.contains($0.name.lowercased().split(separator: " ").first.map(String.init) ?? "~") }) {
            out += "You and **\(p.name)** have exchanged \(p.total.formatted()) messages (\(p.tier.lowercased())). You started \(p.initiatedBySelf) conversations and they started \(p.initiatedByThem)."
        } else {
            out += a.synthesis.headline
            if let hits = try? store.search(q, limit: 6), !hits.isEmpty {
                out += "\n\n**Related moments**\n" + hits.map { "- \(formatDate($0.timestamp)): \(TextUtils.truncate($0.text, 140))" }.joined(separator: "\n")
            }
        }
        return out + "\n\n_For conversational answers, add an AI model in AI Models (no account or key needed)._"
    }
}
