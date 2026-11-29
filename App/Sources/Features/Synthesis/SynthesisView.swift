import SwiftUI
import NexusKit

/// Holistic "whole-person" synthesis: deterministic sections from every engine + an AI-written narrative.
struct SynthesisView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @State private var narrative = ""
    @State private var generating = false
    @State private var councilStatus = ""
    @State private var opinions: [AIHub.CouncilOpinion] = []
    @State private var error: String?
    @State private var share = false
    @State private var reportURL: URL?

    var s: Synthesis { app.analysis.synthesis }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(s.headline).font(.title2.weight(.bold)).foregroundStyle(.white).glassCard(padding: 18, cornerRadius: 24)
                aiCard
                ForEach(s.sections) { sec in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: sec.symbol).foregroundStyle(Theme.accentGradient)
                            Text(sec.title).font(.headline).foregroundStyle(.white)
                            Spacer()
                            if sec.confidence > 0 { ConfidencePill(value: sec.confidence) }
                        }
                        Text(sec.body).font(.subheadline).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    }
                    .glassCard()
                }
                if !s.keyFacts.isEmpty {
                    SectionHeader(title: "Key facts", symbol: "list.bullet.rectangle")
                    ForEach(s.keyFacts, id: \.self) { Text("• " + $0).font(.subheadline).foregroundStyle(.white.opacity(0.8)) }
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Synthesis")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { exportReport() } label: { Label("Life Report (PDF)", systemImage: "doc.richtext") }
                    Button { share = true } label: { Label("Share as text", systemImage: "text.alignleft") }
                } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityIdentifier("synthesis.share")
            }
        }
        .sheet(isPresented: $share) { ShareSheet(items: [exportText]) }
        .sheet(isPresented: Binding(get: { reportURL != nil }, set: { if !$0 { reportURL = nil } })) {
            if let reportURL { ShareSheet(items: [reportURL]) }
        }
        .onAppear { loadCached() }
    }

    func exportReport() {
        do {
            reportURL = try LifeReport.make(analysis: app.analysis, narrative: narrative, name: app.identityAliases.first)
            Haptics.success()
        } catch {
            self.error = "Couldn't create the PDF: \(error.localizedDescription)"
        }
    }

    var exportText: String {
        "NEXUS — Whole-Person Synthesis\n\n\(s.headline)\n\n" + (narrative.isEmpty ? "" : narrative + "\n\n") + s.sections.map { "\($0.title)\n\($0.body)" }.joined(separator: "\n\n")
    }

    var aiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GradientIcon(symbol: "sparkles", size: 34)
                VStack(alignment: .leading) {
                    Text("AI narrative").font(.headline).foregroundStyle(.white)
                    Text(ai.canGenerate ? "Written privately by \(ai.activeEngineName)" : "Add an AI model to generate a written synthesis").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            }
            if !narrative.isEmpty { MarkdownText(text: narrative) }
            if generating {
                HStack { ProgressView().tint(Theme.cyan); Text(councilStatus.isEmpty ? "Writing…" : councilStatus).font(.caption).foregroundStyle(.white.opacity(0.7)) }
            }
            if let error { Text(error).font(.caption).foregroundStyle(Theme.coral) }
            if !opinions.isEmpty {
                DisclosureGroup("How the AI Council reasoned (\(opinions.count) views)") {
                    ForEach(opinions) { o in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(o.engine).font(.caption.weight(.bold)).foregroundStyle(Theme.cyan)
                            Text(o.text).font(.caption).foregroundStyle(.white.opacity(0.75))
                        }.padding(.vertical, 4)
                    }
                }
                .font(.caption).tint(.white)
            }
            HStack {
                Button { Task { await generate(council: false) } } label: { Label(narrative.isEmpty ? "Write my synthesis" : "Rewrite", systemImage: "wand.and.stars").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9) }
                    .buttonStyle(GlowButtonStyle())
                Button { Task { await generate(council: true) } } label: { Label("AI Council", systemImage: "person.3.sequence.fill").font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.bordered).tint(Theme.violet)
            }
            .disabled(generating || !ai.canGenerate || app.analysis.isEmpty)
        }
        .glassCard()
    }

    func loadCached() {
        guard let store = app.store, let cached = store.string("synthesis.narrative.\(app.analysis.dataVersion)") else { return }
        narrative = cached
    }

    func generate(council: Bool) async {
        generating = true
        error = nil
        narrative = ""
        opinions = []
        defer { generating = false; councilStatus = "" }
        let evidence = s.profileCard + "\n\n" + s.sections.map { "\($0.title): \($0.body)" }.joined(separator: "\n")
        let ask = "Write a holistic, insightful synthesis of who I am based on all of this: identity, drives, relationships, attention, rhythms, emotions, current chapter, strengths, growth edges and the most promising direction. Use headings and short paragraphs. Be honest and specific, and kind."
        if council {
            let result = await ai.council(question: ask, evidence: evidence, analyticFacts: s.keyFacts.joined(separator: "\n")) { councilStatus = $0 }
            opinions = result.opinions
            narrative = result.answer
        } else {
            do {
                for try await piece in ai.generate([.system(Prompts.assistant(profileCard: s.profileCard, userName: app.userFirstName)), .user(ask + "\n\nDETAILS:\n" + evidence)], purpose: .analysis, sampling: .balanced) {
                    narrative += piece
                }
            } catch { self.error = error.localizedDescription }
        }
        if !narrative.isEmpty { app.store.set(narrative, for: "synthesis.narrative.\(app.analysis.dataVersion)") }
    }
}
