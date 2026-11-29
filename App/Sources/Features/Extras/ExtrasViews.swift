import SwiftUI
import UIKit
import Charts
import GRDB
import NexusKit

struct YearInReviewView: View {
    @EnvironmentObject var app: AppState
    @State private var index = 0
    var years: [YearReview] { app.analysis.years.reversed() }
    var body: some View {
        ZStack {
            CosmicBackground()
            if years.isEmpty {
                EmptyStateView(symbol: "calendar", title: "No years yet", message: "Import data with dates to unlock your Year in Review.").padding()
            } else {
                TabView(selection: $index) {
                    ForEach(Array(years.enumerated()), id: \.offset) { i, y in YearSlide(year: y).tag(i).padding(.bottom, 40) }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
            }
        }
        .navigationTitle("Year in Review")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct YearSlide: View {
    let year: YearReview
    @State private var appear = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(String(year.year)).font(.system(size: 64, weight: .heavy, design: .rounded)).foregroundStyle(Theme.warmGradient)
                    .scaleEffect(appear ? 1 : 0.6).opacity(appear ? 1 : 0)
                Text("\(year.total.formatted()) moments · \(year.messagesSent.formatted()) messages sent").font(.headline).foregroundStyle(.white)
                ForEach(Array(year.highlights.enumerated()), id: \.offset) { i, h in
                    HStack(alignment: .top) {
                        Image(systemName: "sparkle").foregroundStyle(Theme.gold)
                        Text(h).foregroundStyle(.white)
                    }
                    .opacity(appear ? 1 : 0).offset(y: appear ? 0 : 20)
                    .animation(.spring(duration: 0.6).delay(0.15 * Double(i)), value: appear)
                }
                if !year.topPeople.isEmpty { rank("Your people", year.topPeople, "person.fill") }
                if !year.topArtists.isEmpty { rank("Your soundtrack", year.topArtists, "music.note") }
                if !year.topInterests.isEmpty { rank("Your obsessions", year.topInterests, "star.fill") }
                if !year.topPlaces.isEmpty { rank("Your places", year.topPlaces, "mappin") }
                if !year.topWords.isEmpty {
                    Text("Words of the year").font(.headline).foregroundStyle(.white)
                    FlowLayout { ForEach(year.topWords.prefix(10)) { Chip(text: $0.name) } }
                }
                Text("Busiest month: \(year.busiestMonth) · mood \(year.mood >= 0.1 ? "bright ☀️" : year.mood <= -0.05 ? "stormy 🌧️" : "steady 🌤️")").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            .padding(24)
        }
        .onAppear { withAnimation(.spring(duration: 0.8)) { appear = true } }
        .onDisappear { appear = false }
    }

    func rank(_ title: String, _ items: [NamedCount], _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).foregroundStyle(.white)
            ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { i, p in
                HStack {
                    Text("#\(i + 1)").font(.title3.weight(.heavy)).foregroundStyle(Theme.color(for: i)).frame(width: 40, alignment: .leading)
                    Image(systemName: symbol).foregroundStyle(.white.opacity(0.6))
                    Text(p.name).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    Text(p.count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .glassCard()
    }
}

struct DiscoverView: View {
    @EnvironmentObject var app: AppState
    @State private var index = 0
    @State private var shareImage: UIImage?
    var body: some View {
        ZStack {
            CosmicBackground()
            if app.analysis.insights.isEmpty {
                EmptyStateView(symbol: "lightbulb", title: "Nothing to discover yet", message: "Import some data first.").padding()
            } else {
                TabView(selection: $index) {
                    ForEach(Array(app.analysis.insights.enumerated()), id: \.offset) { i, card in
                        VStack(spacing: 20) {
                            Spacer()
                            GradientIcon(symbol: card.symbol, colors: [Theme.color(for: i), Theme.color(for: i + 1)], size: 90)
                            Text(card.category.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.5))
                            Text(card.title).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                            Text(card.value).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(.white).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                            Text(card.detail).font(.body).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                            Spacer()
                        }
                        .padding(28)
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                VStack { Spacer(); Text("\(index + 1) / \(app.analysis.insights.count)").font(.caption).foregroundStyle(.white.opacity(0.5)).padding(.bottom, 110) }
            }
        }
        .navigationTitle("Discover")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    let cards = app.analysis.insights
                    if cards.indices.contains(index) { shareImage = ShareableInsightCard.render(cards[index]) }
                } label: { Image(systemName: "square.and.arrow.up") }
                .disabled(app.analysis.insights.isEmpty)
            }
        }
        .sheet(isPresented: Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })) {
            if let shareImage { ShareSheet(items: [shareImage]) }
        }
    }
}

/// A branded, story-sized image of one discovery, for sharing.
struct ShareableInsightCard: View {
    let card: InsightCard

    var body: some View {
        let colors = InsightCardView.colors(for: card)
        ZStack {
            LinearGradient(colors: [Theme.night, Theme.indigo, Color(red: 0.10, green: 0.05, blue: 0.22)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [colors[0].opacity(0.35), .clear], center: .top, startRadius: 10, endRadius: 320)
            VStack(spacing: 16) {
                Spacer()
                GradientIcon(symbol: card.symbol, colors: colors, size: 84)
                Text(card.category.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.55))
                Text(card.title).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                Text(card.value).font(.system(size: 38, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.5).lineLimit(3)
                Text(card.detail).font(.body).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                Spacer()
                HStack(spacing: 8) {
                    ConstellationLogo().frame(width: 24, height: 24)
                    Text("NEXUS").font(.caption.weight(.heavy)).tracking(3).foregroundStyle(Theme.accentGradient)
                }
            }
            .padding(32)
        }
        .frame(width: 360, height: 640)
    }

    @MainActor
    static func render(_ card: InsightCard) -> UIImage? {
        let renderer = ImageRenderer(content: ShareableInsightCard(card: card))
        renderer.scale = 3
        return renderer.uiImage
    }
}

struct QuizView: View {
    @EnvironmentObject var app: AppState
    @State private var current = 0
    @State private var picked: Int?
    @State private var score = 0
    var quiz: [QuizQuestion] { app.analysis.quiz }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if quiz.isEmpty {
                    EmptyStateView(symbol: "gamecontroller", title: "No quiz yet", message: "Import more data to generate questions about yourself.")
                } else if current >= quiz.count {
                    GradientIcon(symbol: "trophy.fill", colors: [Theme.gold, Theme.coral], size: 90)
                    Text("You scored \(score)/\(quiz.count)").font(.largeTitle.weight(.heavy)).foregroundStyle(.white)
                    Text(score == quiz.count ? "You know yourself perfectly! 🌟" : score >= quiz.count / 2 ? "Pretty self-aware! 👏" : "Your data has some surprises for you 😄").foregroundStyle(.white.opacity(0.8))
                    Button { current = 0; score = 0; picked = nil } label: { Text("Play again").font(.headline).padding(.horizontal, 24).padding(.vertical, 12) }.buttonStyle(GlowButtonStyle())
                } else {
                    let q = quiz[current]
                    ProgressView(value: Double(current), total: Double(quiz.count)).tint(Theme.cyan)
                    Text(q.question).font(.title2.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, opt in
                        Button {
                            guard picked == nil else { return }
                            picked = i
                            if i == q.answer { score += 1; Haptics.success() } else { Haptics.error() }
                        } label: {
                            HStack {
                                Text(opt).font(.headline).foregroundStyle(.white).multilineTextAlignment(.leading)
                                Spacer()
                                if picked != nil, i == q.answer { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint) }
                                else if picked == i { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.coral) }
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 16).fill(picked != nil && i == q.answer ? Theme.mint.opacity(0.25) : picked == i ? Theme.coral.opacity(0.25) : Color.white.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                    }
                    if picked != nil {
                        Text(q.explanation).font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        Button { current += 1; picked = nil } label: { Text(current + 1 == quiz.count ? "See score" : "Next").font(.headline).padding(.horizontal, 30).padding(.vertical, 12) }.buttonStyle(GlowButtonStyle())
                    }
                }
            }
            .padding(20).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Know yourself")
    }
}

struct JournalView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ai: AIHub
    @State private var entries: [JournalEntry] = []
    @State private var draft = ""
    @State private var mood = 0
    @State private var reflecting: String?

    let moods = [(-2, "😞"), (-1, "😕"), (0, "😐"), (1, "🙂"), (2, "😄")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("How are you, really?").font(.headline).foregroundStyle(.white)
                    HStack { ForEach(moods, id: \.0) { m in Button { mood = m.0 } label: { Text(m.1).font(.largeTitle).opacity(mood == m.0 ? 1 : 0.35) } } }
                    TextEditor(text: $draft).frame(minHeight: 110).scrollContentBackground(.hidden).padding(8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06))).foregroundStyle(.white)
                    Button { Task { await save() } } label: { Label("Save & reflect", systemImage: "sparkles").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11) }
                        .buttonStyle(GlowButtonStyle()).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .glassCard()
                if entries.count >= 3 {
                    Chart(entries.reversed()) { e in
                        LineMark(x: .value("Date", Date(timeIntervalSince1970: e.createdAt)), y: .value("Mood", e.mood)).foregroundStyle(Theme.gold).interpolationMethod(.catmullRom)
                        PointMark(x: .value("Date", Date(timeIntervalSince1970: e.createdAt)), y: .value("Mood", e.mood)).foregroundStyle(Theme.gold)
                    }
                    .chartYScale(domain: -2...2)
                    .frame(height: 120).glassCard()
                }
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(moods.first { $0.0 == e.mood }?.1 ?? "😐"); Text(Date(timeIntervalSince1970: e.createdAt).formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.white.opacity(0.5)) }
                        Text(e.text).foregroundStyle(.white)
                        if let r = e.reflection { Text(r).font(.subheadline).foregroundStyle(Theme.cyan.opacity(0.9)) }
                        if reflecting == e.id { ProgressView().tint(Theme.cyan) }
                    }
                    .glassCard()
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Journal")
        .task { load() }
    }

    func load() {
        entries = (try? app.store.writer.read { db in try JournalEntry.fetchAll(db, sql: "SELECT * FROM journalEntry ORDER BY createdAt DESC") }) ?? []
    }

    func save() async {
        var entry = JournalEntry(text: draft, mood: mood)
        draft = ""
        let created = entry
        _ = try? await app.store.writer.write { db in try created.insert(db) }
        let item = Item(source: .journal, kind: .journal, timestamp: entry.createdAt, body: entry.text, actor: "You", isSelf: true, value: Double(entry.mood), identity: ["journal", entry.id])
        _ = try? app.store.upsert([item])
        app.store.bumpDataVersion()
        load()
        guard ai.canGenerate else { return }
        reflecting = entry.id
        let reflection = try? await ai.complete(system: Prompts.assistant(profileCard: app.analysis.synthesis.profileCard, userName: app.userFirstName),
                                                prompt: "Here's my journal entry (mood \(entry.mood) on a -2…2 scale):\n\n\(entry.text)\n\nReflect back warmly in 2–3 sentences: what you notice, one gentle question, and one small helpful idea.", purpose: .chat, sampling: .balanced)
        entry.reflection = reflection
        let reflected = entry
        _ = try? await app.store.writer.write { db in try reflected.update(db) }
        reflecting = nil
        load()
    }
}

struct GoalsView: View {
    @EnvironmentObject var app: AppState
    @State private var goals: [Goal] = []
    @State private var newTitle = ""
    @State private var area: LifeDomain = .learning

    var body: some View {
        List {
            Section("Add a goal") {
                TextField("e.g. Run a 10K by June", text: $newTitle)
                Picker("Area", selection: $area) { ForEach(LifeDomain.allCases, id: \.self) { Text($0.title).tag($0) } }
                Button("Add goal") { add() }.disabled(newTitle.isEmpty)
            }
            Section("Your goals") {
                if goals.isEmpty { Text("No goals yet").foregroundStyle(.secondary) }
                ForEach(goals) { g in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(g.title).font(.headline)
                            Spacer()
                            Text(g.progress.percentString).font(.caption.monospacedDigit()).foregroundStyle(Theme.cyan)
                        }
                        Text(LifeDomain(rawValue: g.area)?.title ?? g.area).font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { g.progress }, set: { v in update(g, progress: v) }), in: 0...1, step: 0.05).tint(Theme.cyan)
                    }
                }
                .onDelete { idx in for i in idx { delete(goals[i]) } }
            }
            if !app.analysis.life.goals.isEmpty {
                Section("Detected from your words") {
                    ForEach(app.analysis.life.goals) { g in
                        Button { newTitle = g.title } label: { Text(g.title).foregroundStyle(.white) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("Goals")
        .task { load() }
    }

    func load() { goals = (try? app.store.writer.read { db in try Goal.fetchAll(db, sql: "SELECT * FROM goal ORDER BY createdAt DESC") }) ?? [] }
    func add() {
        let g = Goal(title: newTitle, area: area.rawValue)
        try? app.store.writer.write { db in try g.insert(db) }
        newTitle = ""
        load()
    }
    func update(_ g: Goal, progress: Double) {
        var x = g; x.progress = progress; x.status = progress >= 1 ? "done" : "active"
        try? app.store.writer.write { db in try x.update(db) }
        if let i = goals.firstIndex(where: { $0.id == g.id }) { goals[i] = x }
    }
    func delete(_ g: Goal) {
        _ = try? app.store.writer.write { db in try Goal.deleteOne(db, key: g.id) }
        load()
    }
}

struct YouView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    ConstellationLogo().frame(width: 70, height: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.userFirstName ?? "You").font(.largeTitle.weight(.bold)).foregroundStyle(.white)
                        Text(app.analysis.personality.archetype + " · " + app.analysis.personality.typeCode).font(.subheadline).foregroundStyle(Theme.cyan)
                    }
                }
                .padding(.top, 8)
                NavigationLink { BadgesView() } label: {
                    NavTile(title: "Badges", subtitle: "\(BadgeBook.badges(for: app.analysis).filter { $0.earned }.count) achievements earned from your own data", symbol: "rosette", colors: [Theme.gold, Theme.violet])
                }
                .buttonStyle(.plain)
                Group {
                    NavigationLink { PersonalityView() } label: { NavTile(title: "Personality", subtitle: "Comprehensive trait analysis with evidence and confidence", symbol: "brain.head.profile", colors: [Theme.violet, Theme.pink]) }
                    NavigationLink { LifeView() } label: { NavTile(title: "Life Analysis", subtitle: "Strengths, weaknesses, goals and recommended direction", symbol: "map.fill", colors: [Theme.mint, Theme.cyan]) }
                    NavigationLink { SynthesisView() } label: { NavTile(title: "Whole-Person Synthesis", subtitle: "Holistic picture, optionally written by the AI Council", symbol: "circle.hexagongrid.fill", colors: [Theme.cyan, Theme.violet]) }
                    NavigationLink { TwinChatView(name: app.identityAliases.first ?? "You", isSelf: true) } label: { NavTile(title: "Talk to your past self", subtitle: "A twin that texts like you did", symbol: "person.fill.viewfinder", colors: [Theme.gold, Theme.pink]) }
                    NavigationLink { TwinPickerView() } label: { NavTile(title: "Conversation Twins", subtitle: "Simulated chats with people from your messages", symbol: "person.2.wave.2.fill", colors: [Theme.pink, Theme.violet]) }
                    NavigationLink { StorybookView() } label: { NavTile(title: "Storybook", subtitle: "Animated cartoon story of your life with music", symbol: "book.pages.fill", colors: [Theme.coral, Theme.gold]) }
                    NavigationLink { JournalView() } label: { NavTile(title: "Journal", subtitle: "Write, track mood, get gentle AI reflections", symbol: "book.closed.fill", colors: [Theme.cyan, Theme.mint]) }
                    NavigationLink { GoalsView() } label: { NavTile(title: "Goals", subtitle: "Track progress; NEXUS also detects goals you mention", symbol: "flag.checkered", colors: [Theme.gold, Theme.coral]) }
                    NavigationLink { QuestionnaireView() } label: { NavTile(title: "Personality self-report", subtitle: "Compare your view of yourself with your data", symbol: "checklist", colors: [Theme.violet, Theme.cyan]) }
                    NavigationLink { SettingsView() } label: { NavTile(title: "Settings & privacy", subtitle: "Identity, Face ID lock, backup, data management", symbol: "gearshape.fill", colors: [Color.gray, Theme.violet]) }
                }
                .buttonStyle(.plain)
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationBarHidden(true)
        .statusBarScrim()
    }
}
