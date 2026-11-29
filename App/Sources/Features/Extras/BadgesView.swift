import SwiftUI
import NexusKit

/// An achievement earned from patterns in the user's own data.
struct Badge: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let colors: [Color]
    /// 0…1 toward earning it.
    let progress: Double
    var earned: Bool { progress >= 1 }
}

enum BadgeBook {
    static func badges(for a: VaultAnalysis) -> [Badge] {
        var list: [Badge] = []
        func add(_ id: String, _ title: String, _ detail: String, _ symbol: String, _ colors: [Color], value: Double, goal: Double) {
            let progress = goal > 0 ? min(1, max(0, value / goal)) : 0
            list.append(Badge(id: id, title: title, detail: detail, symbol: symbol, colors: colors, progress: progress))
        }
        let o = a.overview
        let years = max(0, ((o.lastDate ?? 0) - (o.firstDate ?? 0)) / (365.25 * 86_400))
        let inner = a.people.filter { $0.tier.lowercased().contains("inner") }.count
        let languages = a.language.languages.filter { $0.count > 20 && !$0.name.lowercased().contains("other") }.count
        let reflections = o.kinds.filter { ["journal", "note", "aiChat"].contains($0.name) }.reduce(0) { $0 + $1.count }
        let topArtist = o.topArtists.first

        add("chatterbox", "Chatterbox", "Send 10,000 messages · \(o.selfMessages.formatted()) so far", "bubble.left.and.bubble.right.fill",
            [Theme.cyan, Theme.violet], value: Double(o.selfMessages), goal: 10_000)
        add("wordsmith", "Wordsmith", "Write 100,000 words · \(o.wordsWritten.formatted()) so far", "pencil.and.scribble",
            [Theme.gold, Theme.coral], value: Double(o.wordsWritten), goal: 100_000)
        add("streak", "Unbroken", "A 100-day activity streak · best \(o.longestStreak) days", "flame.fill",
            [Theme.coral, Theme.gold], value: Double(o.longestStreak), goal: 100)
        add("timetraveler", "Time Traveler", "Five years of history · \(String(format: "%.1f", years)) years", "clock.arrow.circlepath",
            [Theme.violet, Theme.pink], value: years, goal: 5)
        add("innercircle", "Inner Circle", "Five people in your inner circle · \(inner) now", "heart.circle.fill",
            [Theme.pink, Theme.coral], value: Double(inner), goal: 5)
        add("connector", "Super Connector", "Talk with 50 different people · \(a.people.count)", "person.3.fill",
            [Theme.mint, Theme.cyan], value: Double(a.people.count), goal: 50)
        add("nightowl", "Night Owl", "15% of your activity after midnight · \(Int(a.rhythm.lateNightShare * 100))%", "moon.stars.fill",
            [Theme.violet, Theme.cyan], value: a.rhythm.lateNightShare, goal: 0.15)
        add("curious", "Curious Mind", "15 different interests · \(a.interests.categories.count)", "sparkle.magnifyingglass",
            [Theme.cyan, Theme.mint], value: Double(a.interests.categories.count), goal: 15)
        add("polyglot", "Polyglot", "Write in two or more languages · \(languages)", "character.bubble.fill",
            [Theme.gold, Theme.mint], value: Double(languages), goal: 2)
        add("sunshine", "Sunshine", "Over 60% of your messages upbeat · \(Int(a.language.positiveShare * 100))%", "sun.max.fill",
            [Theme.gold, Theme.coral], value: a.language.positiveShare, goal: 0.6)
        add("athlete", "Athlete", "Eight workouts a month · \(String(format: "%.1f", a.rhythm.workoutsPerMonth ?? 0))", "figure.run",
            [Theme.mint, Theme.gold], value: a.rhythm.workoutsPerMonth ?? 0, goal: 8)
        add("walker", "10K Club", "Average 10,000 steps a day · \(Int(a.rhythm.averageSteps ?? 0).formatted())", "shoeprints.fill",
            [Theme.cyan, Theme.mint], value: a.rhythm.averageSteps ?? 0, goal: 10_000)
        add("superfan", "Superfan", "Play one artist 200 times · \(topArtist.map { "\($0.name) \($0.count)" } ?? "no music yet")", "music.note",
            [Theme.pink, Theme.violet], value: Double(topArtist?.count ?? 0), goal: 200)
        add("globetrotter", "Globetrotter", "20 different places · \(o.topPlaces.count)", "globe.asia.australia.fill",
            [Theme.cyan, Theme.violet], value: Double(o.topPlaces.count), goal: 20)
        add("reflective", "Reflective", "25 journal entries, notes or AI reflections · \(reflections)", "book.closed.fill",
            [Theme.violet, Theme.gold], value: Double(reflections), goal: 25)
        add("selfaware", "Self-Aware", "Take the 2-minute personality self-report", "person.text.rectangle.fill",
            [Theme.gold, Theme.pink], value: a.personality.hasSelfReport ? 1 : 0, goal: 1)
        return list.sorted(by: order)
    }

    /// Earned first, then closest to earning.
    private static func order(_ x: Badge, _ y: Badge) -> Bool {
        if x.earned != y.earned { return x.earned }
        return x.progress > y.progress
    }
}

struct BadgesView: View {
    @EnvironmentObject var app: AppState
    @State private var appear = false

    var badges: [Badge] { BadgeBook.badges(for: app.analysis) }

    var body: some View {
        let all = badges
        let earned = all.filter { $0.earned }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ProgressRing(progress: all.isEmpty ? 0 : Double(earned) / Double(all.count), lineWidth: 7)
                        .frame(width: 72, height: 72)
                        .overlay(Text("\(earned)/\(all.count)").font(.headline.monospacedDigit()).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your badges").font(.title2.weight(.bold)).foregroundStyle(.white)
                        Text("Earned from patterns in your own data. Import more, journal, move — and watch them light up.")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .glassCard()
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Array(all.enumerated()), id: \.element.id) { index, badge in
                        BadgeTile(badge: badge)
                            .scaleEffect(appear ? 1 : 0.85)
                            .opacity(appear ? 1 : 0)
                            .animation(.spring(duration: 0.5).delay(Double(index) * 0.03), value: appear)
                    }
                }
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { appear = true }
    }
}

struct BadgeTile: View {
    let badge: Badge
    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 5)
                Circle().trim(from: 0, to: badge.progress)
                    .stroke(LinearGradient(colors: badge.colors, startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: badge.symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(badge.earned ? AnyShapeStyle(LinearGradient(colors: badge.colors, startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.white.opacity(0.35)))
            }
            .frame(width: 70, height: 70)
            .shadow(color: badge.earned ? (badge.colors.first ?? Theme.cyan).opacity(0.6) : .clear, radius: 12)
            Text(badge.title).font(.subheadline.weight(.bold)).foregroundStyle(badge.earned ? .white : .white.opacity(0.7))
            Text(badge.detail).font(.caption2).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).lineLimit(3)
            if !badge.earned {
                Text("\(Int(badge.progress * 100))%").font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.cyan)
            } else {
                Label("Earned", systemImage: "checkmark.seal.fill").font(.caption2.weight(.semibold)).foregroundStyle(Theme.mint)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .glassCard(padding: 12, cornerRadius: 18)
    }
}
