import SwiftUI
import NexusKit

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @State private var ask = ""
    @State private var showSettings = false

    private var a: VaultAnalysis { app.analysis }

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 5 ? "Still up" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
        return app.userFirstName.map { "\(part), \($0)" } ?? part
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                hero
                if !app.hasData { gettingStarted } else {
                    statsGrid
                    insightsCarousel
                    MemoryLaneCard()
                    ReconnectCard()
                }
                askBar
                SectionHeader(title: "Explore yourself", subtitle: "Deep dives built from all your data", symbol: "sparkles")
                destinations
                if !a.life.recentChanges.isEmpty {
                    SectionHeader(title: "What's changing", subtitle: "Compared with the year before", symbol: "waveform.path.ecg")
                    ForEach(a.life.recentChanges) { f in FindingRow(finding: f) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .cosmicScreen()
        .navigationBarHidden(true)
        .statusBarScrim()
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView() } }
        .refreshable { app.refreshAnalysis(force: true) }
    }

    var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).font(.largeTitle.weight(.bold)).foregroundStyle(.white)
                HStack(spacing: 6) {
                    Circle().fill(ai.canGenerate ? Theme.mint : Theme.gold).frame(width: 7, height: 7)
                    Text(ai.canGenerate ? "AI: \(ai.activeEngineName)" : "AI: download a model to chat").font(.caption).foregroundStyle(.white.opacity(0.65))
                }
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.title3).foregroundStyle(.white.opacity(0.85))
                    .frame(width: 42, height: 42).background(Circle().fill(.ultraThinMaterial))
            }
            .accessibilityIdentifier("home.settings")
        }
        .padding(.top, 8)
    }

    var hero: some View {
        NavigationLink { SynthesisView() } label: {
            HStack(spacing: 16) {
                ZStack {
                    ProgressRing(progress: max(0.05, a.personality.overallConfidence), lineWidth: 6).frame(width: 92, height: 92)
                    ConstellationLogo().frame(width: 64, height: 64)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.hasData ? a.personality.archetype : "Your universe awaits").font(.title3.weight(.bold)).foregroundStyle(.white)
                    Text(app.hasData ? a.synthesis.headline : "Import your data to discover your personality, life patterns and a complete picture of you — privately on this iPhone.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.75)).lineLimit(4).multilineTextAlignment(.leading)
                    if app.hasData {
                        HStack(spacing: 6) {
                            Chip(text: a.personality.typeCode, symbol: "brain.head.profile", selected: true)
                            Chip(text: "\(Int(a.personality.overallConfidence * 100))% confidence")
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .glassCard(padding: 18, cornerRadius: 26)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.hero")
    }

    var gettingStarted: some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Let's build your universe", subtitle: "Takes a few minutes. Everything stays on this iPhone.", symbol: "wand.and.stars")
            Button { app.selectedTab = .connect } label: {
                NavTile(title: "1 · Import your data", subtitle: "Instagram, Facebook, Messenger, WhatsApp, Google, Spotify, ChatGPT…", symbol: "square.and.arrow.down.fill", colors: [Theme.pink, Theme.violet])
            }.buttonStyle(.plain)
            NavigationLink { ModelsView() } label: {
                NavTile(title: "2 · Add an on-device AI", subtitle: ai.appleStatus.isAvailable ? "Apple Intelligence is ready. Add Qwen3.5 for vision + more power." : "Download Qwen3.5 2B (1.9 GB) — no account or key", symbol: "cpu", colors: [Theme.cyan, Theme.mint])
            }.buttonStyle(.plain)
            NavigationLink { QuestionnaireView() } label: {
                NavTile(title: "3 · Two-minute personality check", subtitle: "Compare how you see yourself with what your data shows", symbol: "person.text.rectangle.fill", colors: [Theme.gold, Theme.coral])
            }.buttonStyle(.plain)
            Button { Task { await app.loadDemoData() } } label: {
                NavTile(title: "Just looking? Try a sample life", subtitle: "Explore every feature with fictional data first — remove it anytime", symbol: "theatermasks.fill", colors: [Theme.violet, Theme.cyan])
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.demo")
        }
    }

    var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(title: "moments captured", value: a.overview.totalItems.formatted(), symbol: "sparkles", tint: Theme.cyan)
            StatTile(title: "people in your world", value: a.people.count.formatted(), symbol: "person.2.fill", tint: Theme.pink)
            StatTile(title: "words you've written", value: a.overview.wordsWritten.formatted(.number.notation(.compactName)), symbol: "pencil.line", tint: Theme.gold)
            StatTile(title: "interests detected", value: a.interests.categories.count.formatted(), symbol: "star.fill", tint: Theme.mint)
        }
    }

    var insightsCarousel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Discover", subtitle: "Swipe through what your data says", symbol: "lightbulb.max.fill")
                NavigationLink("See all") { DiscoverView() }.font(.subheadline.weight(.semibold))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(a.insights.prefix(14)) { card in InsightCardView(card: card).frame(width: 250) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    var askBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkle.magnifyingglass").foregroundStyle(Theme.accentGradient)
            TextField("Ask NEXUS anything about you…", text: $ask)
                .foregroundStyle(.white)
                .submitLabel(.send)
                .onSubmit { send() }
            if !ask.isEmpty {
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title2).foregroundStyle(Theme.cyan) }
            }
        }
        .glassCard(padding: 14, cornerRadius: 20)
    }

    func send() {
        let q = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        ChatLaunchRequest.shared.pending = q
        ask = ""
        app.selectedTab = .chat
    }

    var destinations: some View {
        VStack(spacing: 10) {
            NavigationLink { PersonalityView() } label: { NavTile(title: "Personality", subtitle: "Big Five with confidence ranges, type, values, communication style", symbol: "brain.head.profile", colors: [Theme.violet, Theme.pink]) }
            NavigationLink { LifeView() } label: { NavTile(title: "Life Analysis", subtitle: "Life wheel, chapters, strengths, weaknesses, goals & direction", symbol: "map.fill", colors: [Theme.mint, Theme.cyan]) }
            NavigationLink { SynthesisView() } label: { NavTile(title: "Whole-Person Synthesis", subtitle: "Everything connected into one holistic picture", symbol: "circle.hexagongrid.fill", colors: [Theme.cyan, Theme.violet]) }
            NavigationLink { KnowledgeGraphView() } label: { NavTile(title: "Knowledge Graph", subtitle: "Your interests, people and places as a living universe", symbol: "point.3.filled.connected.trianglepath.dotted", colors: [Theme.gold, Theme.pink]) }
            NavigationLink { StorybookView() } label: { NavTile(title: "Animated Storybook", subtitle: "Your life as a cartoon story with narration and music", symbol: "book.pages.fill", colors: [Theme.coral, Theme.gold]) }
            NavigationLink { TwinPickerView() } label: { NavTile(title: "Conversation Twin", subtitle: "Chat with a simulation of anyone from your imported chats", symbol: "person.2.wave.2.fill", colors: [Theme.pink, Theme.violet]) }
            NavigationLink { LifeTimelineView() } label: { NavTile(title: "Timeline", subtitle: "Every moment, searchable, by year, month and day", symbol: "calendar.day.timeline.left", colors: [Theme.cyan, Theme.mint]) }
        }
        .buttonStyle(.plain)
    }
}

struct InsightCardView: View {
    let card: InsightCard
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                GradientIcon(symbol: card.symbol, colors: colors, size: 34)
                Spacer()
                Text(card.category.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.5))
            }
            Text(card.title).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
            Text(card.value).font(.title3.weight(.bold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
            Text(card.detail).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(3)
            Spacer(minLength: 0)
        }
        .frame(height: 170)
        .glassCard(padding: 16, cornerRadius: 22)
    }
    var colors: [Color] { InsightCardView.colors(for: card) }

    /// Stable per category (String.hashValue changes every launch).
    static func colors(for card: InsightCard) -> [Color] {
        let i = card.category.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return [Theme.color(for: i), Theme.color(for: i + 1)]
    }
}

struct FindingRow: View {
    let finding: Finding
    var tint: Color = Theme.cyan
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: finding.symbol).font(.title3).foregroundStyle(tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.title).font(.headline).foregroundStyle(.white)
                Text(finding.detail).font(.subheadline).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                if !finding.evidence.isEmpty {
                    Text(finding.evidence.prefix(3).joined(separator: " · ")).font(.caption).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
        }
        .glassCard(padding: 14, cornerRadius: 18)
    }
}

/// Memory Lane: a random moment you wrote or shared, with one tap for another.
struct MemoryLaneCard: View {
    @EnvironmentObject var app: AppState
    @State private var moment: Item?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Memory Lane", subtitle: "A moment from your past", symbol: "clock.arrow.circlepath")
                Button { shuffle() } label: {
                    Image(systemName: "shuffle").font(.headline).foregroundStyle(Theme.cyan)
                        .frame(width: 38, height: 38).background(Circle().fill(.ultraThinMaterial))
                }
                .accessibilityIdentifier("home.memoryLane.shuffle")
                .disabled(loading)
            }
            if let m = moment {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: SourceKind.from(m.source).symbol).foregroundStyle(Theme.gold)
                        Text(SourceKind.from(m.source).displayName).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        Text(formatDate(m.timestamp)).font(.caption).foregroundStyle(.white.opacity(0.55))
                    }
                    Text("“\(m.body ?? "")”").font(.body.weight(.medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    if let who = m.counterpart, !who.isEmpty {
                        Text("to \(who)").font(.caption).foregroundStyle(Theme.cyan)
                    }
                    if let ts = m.timestamp {
                        Text(ago(ts)).font(.caption2).foregroundStyle(.white.opacity(0.45))
                    }
                }
                .glassCard(padding: 16, cornerRadius: 20)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                .id(m.id)
            } else if loading {
                ProgressView().tint(Theme.cyan).frame(maxWidth: .infinity).padding()
            }
        }
        .task { if moment == nil { shuffle() } }
    }

    func shuffle() {
        guard let store = app.store else { return }
        loading = true
        Task {
            let next = await Task.detached(priority: .userInitiated) { try? store.randomMoment() }.value
            withAnimation(.spring(duration: 0.45)) { moment = next ?? moment }
            loading = false
            Haptics.soft()
        }
    }

    func ago(_ ts: Double) -> String {
        let days = Int((Date().timeIntervalSince1970 - ts) / 86_400)
        if days < 1 { return "today" }
        if days < 60 { return "\(days) days ago" }
        if days < 730 { return "\(days / 30) months ago" }
        return "\(days / 365) years ago"
    }
}

/// People you used to talk with a lot but haven't lately — a gentle nudge to reach out.
struct ReconnectCard: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        let fading = Array(app.analysis.people.filter { $0.tier == "Fading" }.sorted { $0.total > $1.total }.prefix(3))
        if !fading.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Reconnect", subtitle: "People you used to talk with a lot", symbol: "hand.wave.fill")
                ForEach(fading) { p in
                    NavigationLink { PersonDetailView(person: p) } label: {
                        HStack(spacing: 12) {
                            Avatar(name: p.name, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("\(p.total.formatted()) messages · last talked \(formatDate(p.last))").font(.caption).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.white.opacity(0.4))
                        }
                        .glassCard(padding: 12, cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
