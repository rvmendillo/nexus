import SwiftUI
import Charts
import NexusKit

struct PeopleView: View {
    @EnvironmentObject var app: AppState
    @State private var search = ""
    @State private var tier = "All"
    let tiers = ["All", "Inner circle", "Close", "Regular", "Fading", "Acquaintance"]

    var people: [PersonStat] {
        app.analysis.people.filter { (tier == "All" || $0.tier == tier) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(tiers, id: \.self) { t in Button { tier = t } label: { Chip(text: t, selected: tier == t) } } }
                }
                if !app.analysis.people.isEmpty {
                    Chart(app.analysis.people.prefix(10)) { p in
                        BarMark(x: .value("Messages", p.sent), y: .value("Person", p.name))
                            .foregroundStyle(Theme.cyan)
                        BarMark(x: .value("Messages", p.received), y: .value("Person", p.name))
                            .foregroundStyle(Theme.pink)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.85)) } }
                    .frame(height: 300)
                    HStack { Label("You sent", systemImage: "circle.fill").foregroundStyle(Theme.cyan); Label("They sent", systemImage: "circle.fill").foregroundStyle(Theme.pink) }.font(.caption2)
                }
            }
            .listRowBackground(Color.clear)
            ForEach(people) { p in
                NavigationLink { PersonDetailView(person: p) } label: { PersonRow(person: p) }
                    .listRowBackground(Color.white.opacity(0.04))
            }
        }
        .scrollContentBackground(.hidden)
        .background(CosmicBackground())
        .navigationTitle("People")
        .searchable(text: $search, prompt: "Search people")
        .overlay { if app.analysis.people.isEmpty { EmptyStateView(symbol: "person.2.fill", title: "No conversations yet", message: "Import Messenger, Instagram, WhatsApp or Telegram chats to see your relationships.").padding() } }
    }
}

struct PersonRow: View {
    let person: PersonStat
    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: person.name, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(person.name).font(.headline).foregroundStyle(.white)
                Text("\(person.total.formatted()) messages · \(person.tier)").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            ProgressRing(progress: person.closeness / 100, lineWidth: 4).frame(width: 30, height: 30)
        }
    }
}

struct Avatar: View {
    let name: String
    var size: CGFloat = 40
    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
        let idx = abs(name.hashValue) % Theme.palette.count
        Circle()
            .fill(LinearGradient(colors: [Theme.color(for: idx), Theme.color(for: idx + 2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(Text(initials.uppercased()).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white))
    }
}

struct PersonDetailView: View {
    let person: PersonStat
    @EnvironmentObject var app: AppState
    @State private var recent: [Item] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Avatar(name: person.name, size: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(person.name).font(.title2.weight(.bold)).foregroundStyle(.white)
                        Text(person.tier).font(.subheadline).foregroundStyle(Theme.cyan)
                        Text("\(formatDate(person.first)) – \(formatDate(person.last))").font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(title: "you sent", value: person.sent.formatted(), symbol: "arrow.up.circle.fill", tint: Theme.cyan)
                    StatTile(title: "they sent", value: person.received.formatted(), symbol: "arrow.down.circle.fill", tint: Theme.pink)
                    StatTile(title: "closeness", value: "\(Int(person.closeness))", symbol: "heart.fill", tint: Theme.gold)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Who reaches out").font(.headline).foregroundStyle(.white)
                    let total = max(1, person.initiatedBySelf + person.initiatedByThem)
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            Capsule().fill(Theme.cyan).frame(width: geo.size.width * CGFloat(person.initiatedBySelf) / CGFloat(total))
                            Capsule().fill(Theme.pink)
                        }
                    }.frame(height: 12)
                    Text("You start \(person.initiatedBySelf) conversations, \(person.name.split(separator: " ").first.map(String.init) ?? "they") start \(person.initiatedByThem).").font(.caption).foregroundStyle(.white.opacity(0.65))
                    if let a = person.replyMinutesSelf, let b = person.replyMinutesThem {
                        Text(String(format: "Typical reply: you %.0f min · them %.0f min", a, b)).font(.caption).foregroundStyle(.white.opacity(0.65))
                    }
                    Text(String(format: "Tone you send %+.2f · tone you receive %+.2f · %.0f%% after midnight", person.sentimentToThem, person.sentimentFromThem, person.lateNightShare * 100)).font(.caption).foregroundStyle(.white.opacity(0.65))
                }
                .glassCard()
                if !person.monthly.isEmpty {
                    VStack(alignment: .leading) {
                        Text("Messages over time").font(.headline).foregroundStyle(.white)
                        Chart(person.monthly) { m in
                            BarMark(x: .value("Month", m.name), y: .value("Messages", m.count)).foregroundStyle(Theme.accentGradient).cornerRadius(3)
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.5)) } }
                        .frame(height: 150)
                    }
                    .glassCard()
                }
                if !person.topWords.isEmpty || !person.sharedInterests.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        if !person.sharedInterests.isEmpty {
                            Text("You talk about").font(.headline).foregroundStyle(.white)
                            FlowLayout { ForEach(person.sharedInterests, id: \.self) { Chip(text: $0, symbol: "star.fill") } }
                        }
                        if !person.topWords.isEmpty {
                            Text("Their signature words").font(.headline).foregroundStyle(.white)
                            FlowLayout { ForEach(person.topWords, id: \.self) { Chip(text: $0) } }
                        }
                        if !person.topEmojis.isEmpty { Text("Emoji: " + person.topEmojis.joined(separator: " ")).font(.title3) }
                    }
                    .glassCard()
                }
                NavigationLink { TwinChatView(name: person.name, isSelf: false) } label: {
                    NavTile(title: "Chat with \(person.name.split(separator: " ").first.map(String.init) ?? person.name)'s twin", subtitle: "A simulation of how they text, from your real conversations", symbol: "person.2.wave.2.fill", colors: [Theme.pink, Theme.violet])
                }.buttonStyle(.plain)
                NavigationLink { ChatView(initialQuestion: "What's my relationship with \(person.name) like, based on our conversations? Any patterns or advice?") } label: {
                    NavTile(title: "Ask NEXUS about this relationship", subtitle: "Patterns, highlights and advice", symbol: "sparkles")
                }.buttonStyle(.plain)
                if !recent.isEmpty {
                    SectionHeader(title: "Recent messages", symbol: "bubble.left.and.bubble.right")
                    ForEach(recent) { m in
                        HStack {
                            if m.isSelf == true { Spacer(minLength: 40) }
                            Text(m.body ?? "").font(.subheadline).padding(10)
                                .background(RoundedRectangle(cornerRadius: 16).fill(m.isSelf == true ? Theme.cyan.opacity(0.3) : Color.white.opacity(0.08)))
                                .foregroundStyle(.white)
                            if m.isSelf != true { Spacer(minLength: 40) }
                        }
                    }
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let store = app.store, let tid = person.threadIds.first else { return }
            recent = Array(((try? await Task.detached { try store.messages(threadId: tid, limit: 100_000) }.value) ?? []).suffix(30))
        }
    }
}
