import SwiftUI
import Charts
import NexusKit

struct ExploreView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Explore").font(.largeTitle.weight(.bold)).foregroundStyle(.white).padding(.top, 8)
                Text("Every angle of your data, interactive").font(.subheadline).foregroundStyle(.white.opacity(0.6))
                Group {
                    NavigationLink { KnowledgeGraphView() } label: { NavTile(title: "Knowledge Graph", subtitle: "Interests, people, places and life areas as a living universe", symbol: "point.3.filled.connected.trianglepath.dotted", colors: [Theme.gold, Theme.pink]) }
                    NavigationLink { LifeTimelineView() } label: { NavTile(title: "Timeline", subtitle: "Search and scroll through every moment", symbol: "calendar.day.timeline.left", colors: [Theme.cyan, Theme.mint]) }
                    NavigationLink { PeopleView() } label: { NavTile(title: "People & relationships", subtitle: "Who you talk to, who reaches out, how close", symbol: "person.2.fill", colors: [Theme.pink, Theme.violet]) }
                    NavigationLink { InterestsView() } label: { NavTile(title: "Interests", subtitle: "What captures your attention, rising and fading", symbol: "star.fill", colors: [Theme.violet, Theme.cyan]) }
                    NavigationLink { ActivityView() } label: { NavTile(title: "Rhythms & habits", subtitle: "Heatmaps, peak hours, streaks, sleep and steps", symbol: "waveform.path.ecg", colors: [Theme.mint, Theme.cyan]) }
                    NavigationLink { MediaTasteView() } label: { NavTile(title: "Music, video & media", subtitle: "Artists, channels, shows and searches", symbol: "music.note.tv.fill", colors: [Theme.coral, Theme.gold]) }
                    NavigationLink { LanguageView() } label: { NavTile(title: "Words & language", subtitle: "Your vocabulary, phrases, emoji and tone", symbol: "text.bubble.fill", colors: [Theme.cyan, Theme.violet]) }
                    NavigationLink { YearInReviewView() } label: { NavTile(title: "Year in Review", subtitle: "Your story, year by year, as animated slides", symbol: "calendar.badge.clock", colors: [Theme.gold, Theme.coral]) }
                    NavigationLink { DiscoverView() } label: { NavTile(title: "Discover", subtitle: "Swipe through surprising facts about you", symbol: "lightbulb.max.fill", colors: [Theme.pink, Theme.gold]) }
                    NavigationLink { QuizView() } label: { NavTile(title: "How well do you know yourself?", subtitle: "A quiz generated from your own data", symbol: "gamecontroller.fill", colors: [Theme.violet, Theme.pink]) }
                    NavigationLink { FilesView() } label: { NavTile(title: "Files", subtitle: "View and analyze photos, PDFs, documents, tables and media", symbol: "folder.fill", colors: [Theme.cyan, Theme.violet]) }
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

struct InterestsView: View {
    @EnvironmentObject var app: AppState
    @State private var selected: InterestScore?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let cats = app.analysis.interests.categories
                if cats.isEmpty { EmptyStateView(symbol: "star", title: "No interests yet", message: "Import data with likes, searches, watch or listening history.") }
                if !cats.isEmpty {
                    Chart(cats.prefix(12)) { c in
                        BarMark(x: .value("Score", c.score), y: .value("Interest", c.name))
                            .foregroundStyle(c.trend > 0.2 ? Theme.mint : c.trend < -0.2 ? Theme.violet : Theme.cyan)
                            .cornerRadius(6)
                            .annotation(position: .trailing) { Image(systemName: c.trend > 0.2 ? "arrow.up.right" : c.trend < -0.2 ? "arrow.down.right" : "minus").font(.caption2).foregroundStyle(.white.opacity(0.7)) }
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.85)) } }
                    .frame(height: CGFloat(min(12, cats.count)) * 30 + 20)
                    .glassCard()
                    Text(String(format: "Interest breadth: %.0f%% — %@", app.analysis.interests.diversity * 100, app.analysis.interests.diversity > 0.75 ? "wide-ranging curiosity" : "a few deep passions")).font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                ForEach(cats) { c in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            GradientIcon(symbol: c.symbol, size: 34)
                            VStack(alignment: .leading) {
                                Text(c.name).font(.headline).foregroundStyle(.white)
                                Text("\(c.signals) signals · \(c.sources.map { SourceKind.from($0).displayName }.joined(separator: ", "))").font(.caption).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                            Text("\(Int(c.score))").font(.title3.weight(.bold)).foregroundStyle(Theme.accentGradient)
                        }
                        if !c.entities.isEmpty { FlowLayout { ForEach(c.entities.prefix(8)) { Chip(text: $0.name) } } }
                        ForEach(c.evidence.prefix(selected?.id == c.id ? 6 : 2)) { e in
                            Text("“\(e.text)”").font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
                        }
                    }
                    .glassCard()
                    .onTapGesture { withAnimation { selected = selected?.id == c.id ? nil : c } }
                }
                if !app.analysis.interests.platformTopics.isEmpty {
                    SectionHeader(title: "Topics platforms think you like", subtitle: "From Instagram/Facebook/Spotify/X inferred interests", symbol: "eye.fill")
                    FlowLayout { ForEach(app.analysis.interests.platformTopics.prefix(40)) { Chip(text: $0.name) } }
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Interests")
    }
}

struct ActivityView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        let o = app.analysis.overview
        let r = app.analysis.rhythm
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(title: "active days", value: o.activeDays.formatted(), symbol: "calendar", tint: Theme.cyan)
                    StatTile(title: "longest streak", value: "\(o.longestStreak)d", symbol: "flame.fill", tint: Theme.coral)
                    StatTile(title: "chronotype", value: r.chronotype, symbol: "clock.fill", tint: Theme.gold)
                    StatTile(title: "after midnight", value: r.lateNightShare.percentString, symbol: "moon.stars.fill", tint: Theme.violet)
                    if let s = r.averageSleepHours { StatTile(title: "avg sleep", value: String(format: "%.1fh", s), symbol: "bed.double.fill", tint: Theme.mint) }
                    if let s = r.averageSteps { StatTile(title: "avg steps", value: String(format: "%.0f", s), symbol: "figure.walk", tint: Theme.mint) }
                }
                VStack(alignment: .leading) {
                    Text("When you're active").font(.headline).foregroundStyle(.white)
                    HeatmapView(grid: o.heatmap)
                }.glassCard()
                VStack(alignment: .leading) {
                    Text("By weekday").font(.headline).foregroundStyle(.white)
                    Chart(Array(r.weekday.enumerated()), id: \.offset) { i, v in
                        BarMark(x: .value("Day", Calendar.current.shortWeekdaySymbols[i]), y: .value("Share", v)).foregroundStyle(Theme.accentGradient).cornerRadius(5)
                    }
                    .chartYAxis(.hidden)
                    .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.7)) } }
                    .frame(height: 150)
                }.glassCard()
                VStack(alignment: .leading) {
                    Text("Mood by month").font(.headline).foregroundStyle(.white)
                    Chart(o.monthly.filter { $0.sentiment != nil }) { m in
                        LineMark(x: .value("Month", Date(timeIntervalSince1970: m.date), unit: .month), y: .value("Tone", m.sentiment ?? 0))
                            .foregroundStyle(Theme.gold).interpolationMethod(.catmullRom)
                        PointMark(x: .value("Month", Date(timeIntervalSince1970: m.date), unit: .month), y: .value("Tone", m.sentiment ?? 0))
                            .foregroundStyle((m.sentiment ?? 0) >= 0 ? Theme.mint : Theme.coral).symbolSize(20)
                    }
                    .chartYAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(.white.opacity(0.08)) } }
                    .chartXAxis { AxisMarks(values: .stride(by: .year)) { _ in AxisValueLabel(format: .dateTime.year()).foregroundStyle(.white.opacity(0.6)) } }
                    .frame(height: 160)
                }.glassCard()
                if !app.analysis.overview.sources.isEmpty {
                    VStack(alignment: .leading) {
                        Text("Where your data comes from").font(.headline).foregroundStyle(.white)
                        Chart(app.analysis.overview.sources.prefix(8)) { s in
                            SectorMark(angle: .value("Count", s.count), innerRadius: .ratio(0.55), angularInset: 1.5)
                                .foregroundStyle(by: .value("Source", SourceKind.from(s.name).displayName))
                                .cornerRadius(4)
                        }
                        .chartForegroundStyleScale(range: Theme.palette)
                        .chartLegend(position: .bottom) .foregroundStyle(.white)
                        .frame(height: 240)
                    }.glassCard()
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Rhythms & habits")
    }
}

struct MediaTasteView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        let o = app.analysis.overview
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                list("Top artists", "music.mic", o.topArtists, unit: "plays (×0.1h)")
                list("Top tracks", "music.note", o.topTracks, unit: "plays")
                list("Channels you watch", "play.rectangle.fill", o.topChannels, unit: "videos")
                list("Shows, films & books", "film.fill", o.topTitles, unit: "sessions")
                list("What you search for", "magnifyingglass", o.topSearches, unit: "times")
                list("Places", "mappin.and.ellipse", o.topPlaces, unit: "visits")
                list("Communities", "person.3.fill", o.topCommunities, unit: "posts")
                if o.topArtists.isEmpty && o.topChannels.isEmpty && o.topSearches.isEmpty {
                    EmptyStateView(symbol: "music.note.tv", title: "No media history yet", message: "Import Spotify, YouTube (Google Takeout), Netflix or Letterboxd exports.")
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Media taste")
    }

    @ViewBuilder
    func list(_ title: String, _ symbol: String, _ items: [NamedCount], unit: String) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: symbol).font(.headline).foregroundStyle(.white)
                let maxV = Double(items.first?.count ?? 1)
                ForEach(Array(items.prefix(10).enumerated()), id: \.offset) { i, item in
                    HStack {
                        Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5)).frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.subheadline).foregroundStyle(.white).lineLimit(1)
                            GeometryReader { g in Capsule().fill(Theme.accentGradient).frame(width: g.size.width * CGFloat(Double(item.count) / maxV)) }.frame(height: 4)
                        }
                        Text("\(item.count)").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .glassCard()
        }
    }
}

struct LanguageView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        let l = app.analysis.language
        let o = app.analysis.overview
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(title: "words written", value: l.words.formatted(), symbol: "pencil.line", tint: Theme.cyan)
                    StatTile(title: "unique words", value: l.uniqueWords.formatted(), symbol: "character.book.closed.fill", tint: Theme.violet)
                    StatTile(title: "words / message", value: String(format: "%.1f", l.averageWords), symbol: "text.alignleft", tint: Theme.gold)
                    StatTile(title: "tone", value: "\(Int(l.toneIndex))/100", symbol: "sun.max.fill", tint: Theme.mint)
                }
                WordTrendsCard(suggestions: o.topWords.prefix(8).map { $0.name })
                if !o.topWords.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your word cloud").font(.headline).foregroundStyle(.white)
                        WordCloud(words: Array(o.topWords.prefix(45)))
                    }.glassCard()
                }
                if !o.topPhrases.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Phrases you repeat").font(.headline).foregroundStyle(.white)
                        FlowLayout { ForEach(o.topPhrases.prefix(20)) { Chip(text: "\($0.name) · \($0.count)") } }
                    }.glassCard()
                }
                if !o.topEmojis.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Emoji").font(.headline).foregroundStyle(.white)
                        FlowLayout { ForEach(o.topEmojis) { e in Text("\(e.name) \(e.count)").font(.title3).padding(6).background(Capsule().fill(Color.white.opacity(0.08))) } }
                    }.glassCard()
                }
                if !l.languages.isEmpty {
                    VStack(alignment: .leading) {
                        Text("Languages you write in").font(.headline).foregroundStyle(.white)
                        Chart(l.languages) { lang in
                            SectorMark(angle: .value("Messages", lang.count), innerRadius: .ratio(0.5), angularInset: 2)
                                .foregroundStyle(by: .value("Language", lang.name))
                        }
                        .chartForegroundStyleScale(range: Theme.palette)
                        .frame(height: 200)
                    }.glassCard()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Style signals").font(.headline).foregroundStyle(.white)
                    Text(String(format: "Questions in %.0f%% of messages · exclamations %.0f%% · emoji %.2f per message · laughs %.0f%% · lowercase starts %.0f%%", l.questionRate * 100, l.exclamationRate * 100, l.emojiRate, l.laughRate * 100, l.lowercaseStartRate * 100))
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                    Text(String(format: "Analytic %.0f · Clout %.0f · Authenticity %.0f · Tone %.0f (50 = typical)", l.analyticIndex, l.cloutIndex, l.authenticityIndex, l.toneIndex))
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }.glassCard()
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Words & language")
    }
}

struct WordCloud: View {
    let words: [NamedCount]
    var body: some View {
        let maxC = Double(words.map { $0.count }.max() ?? 1)
        FlowLayout(spacing: 6) {
            ForEach(Array(words.shuffledStable().enumerated()), id: \.offset) { i, w in
                let size = 12 + 22 * sqrt(Double(w.count) / maxC)
                Text(w.name)
                    .font(.system(size: size, weight: size > 24 ? .bold : .medium, design: .rounded))
                    .foregroundStyle(Theme.color(for: i))
            }
        }
    }
}

extension Array where Element == NamedCount {
    func shuffledStable() -> [NamedCount] { sorted { ($0.name.hashValue & 0xffff) < ($1.name.hashValue & 0xffff) } }
}

/// "How often did I say…?" — month-by-month use of any word or phrase in your own messages.
struct WordTrendsCard: View {
    @EnvironmentObject var app: AppState
    let suggestions: [String]
    @State private var term = ""
    @State private var trend: VaultStore.WordTrend?
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Word trends").font(.headline).foregroundStyle(.white)
            Text("How often did you say it — and when?").font(.caption).foregroundStyle(.white.opacity(0.6))
            HStack {
                Image(systemName: "text.magnifyingglass").foregroundStyle(Theme.cyan)
                TextField("Try a word or phrase", text: $term)
                    .foregroundStyle(.white)
                    .submitLabel(.search)
                    .onSubmit { run(term) }
                    .accessibilityIdentifier("language.wordTrend")
                if searching { ProgressView().tint(Theme.cyan) }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
            if trend == nil && !suggestions.isEmpty {
                FlowLayout { ForEach(suggestions, id: \.self) { w in Button { term = w; run(w) } label: { Chip(text: w) } } }
            }
            if let t = trend {
                if t.total == 0 {
                    Text("You haven't written “\(t.term)” in your imported messages.").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                } else {
                    Text("“\(t.term)” · \(t.total.formatted()) times").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.cyan)
                    Chart(t.months) { m in
                        BarMark(x: .value("Month", m.name), y: .value("Times", m.count))
                            .foregroundStyle(Theme.accentGradient)
                            .cornerRadius(3)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 140)
                    HStack {
                        if let f = t.first { Text("First: \(formatDate(f.timestamp))") }
                        Spacer()
                        if let l = t.last { Text("Latest: \(formatDate(l.timestamp))") }
                    }
                    .font(.caption2).foregroundStyle(.white.opacity(0.55))
                    ForEach(t.examples.prefix(4)) { e in
                        Text("“\(TextUtils.truncate(e.body ?? e.title ?? "", 140))”").font(.caption).foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
        .glassCard()
    }

    func run(_ word: String) {
        guard let store = app.store, !word.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searching = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { try? store.wordTrend(word) }.value
            withAnimation(.easeOut(duration: 0.3)) { trend = result ?? nil }
            searching = false
        }
    }
}
