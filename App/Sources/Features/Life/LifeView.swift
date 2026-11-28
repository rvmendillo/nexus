import SwiftUI
import NexusKit

struct LifeView: View {
    @EnvironmentObject var app: AppState
    @State private var openDirection: String?
    private var life: LifeAnalysis { app.analysis.life }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !life.lifeSummary.isEmpty {
                    Text(life.lifeSummary).font(.callout).foregroundStyle(.white.opacity(0.85)).glassCard()
                }
                SectionHeader(title: "Life wheel", subtitle: "Where your attention goes (from all your data)", symbol: "circle.circle.fill")
                LifeWheel(domains: life.wheel).frame(height: 320).glassCard()
                if !life.chapters.isEmpty {
                    SectionHeader(title: "Life chapters", subtitle: "Periods detected from shifts in people, interests and mood", symbol: "book.pages.fill")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) { ForEach(life.chapters) { ChapterCard(chapter: $0) } }
                    }
                }
                section("Strengths", "What your data says you're good at", "bolt.heart.fill", life.strengths, Theme.mint)
                section("Growth areas", "Honest, actionable patterns worth attention", "arrow.up.forward.circle.fill", life.growthAreas, Theme.gold)
                goals
                if !life.directions.isEmpty {
                    SectionHeader(title: "Recommended directions", subtitle: "Reasoned suggestions with first steps", symbol: "arrow.triangle.turn.up.right.diamond.fill")
                    ForEach(life.directions) { d in directionCard(d) }
                }
                section("Watch-outs", "Possible blind spots", "exclamationmark.triangle.fill", life.risks, Theme.coral)
                section("Recent changes", "Last 3 months vs the year before", "waveform.path.ecg", life.recentChanges, Theme.cyan)
                Text("These findings are patterns in your data, not judgments. Use them as prompts for reflection.").font(.caption).foregroundStyle(.white.opacity(0.5))
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Life Analysis")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    func section(_ title: String, _ subtitle: String, _ symbol: String, _ items: [Finding], _ tint: Color) -> some View {
        if !items.isEmpty {
            SectionHeader(title: title, subtitle: subtitle, symbol: symbol)
            ForEach(items) { FindingRow(finding: $0, tint: tint) }
        }
    }

    var goals: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Goals & intentions", subtitle: "Things you've said you want — plus your own goals", symbol: "flag.checkered")
                NavigationLink("Manage") { GoalsView() }.font(.subheadline.weight(.semibold))
            }
            if life.goals.isEmpty {
                Text("No goal statements found yet. Add your own goals to track them here.").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            ForEach(life.goals.prefix(8)) { g in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "flag.fill").foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.title).font(.subheadline).foregroundStyle(.white)
                        Text(g.detail).font(.caption).foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
        }
        .glassCard()
    }

    func directionCard(_ d: Direction) -> some View {
        let open = openDirection == d.id
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.spring(duration: 0.35)) { openDirection = open ? nil : d.id } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(d.domain.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Theme.cyan)
                        Text(d.title).font(.headline).foregroundStyle(.white)
                    }
                    Spacer()
                    ProgressRing(progress: d.fit, lineWidth: 4).frame(width: 34, height: 34)
                        .overlay(Text("\(Int(d.fit * 100))").font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
                }
            }.buttonStyle(.plain)
            Text(d.why).font(.subheadline).foregroundStyle(.white.opacity(0.78))
            if open {
                ForEach(Array(d.steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).frame(width: 22, height: 22).background(Circle().fill(Theme.accentGradient)).foregroundStyle(.black)
                        Text(s).font(.subheadline).foregroundStyle(.white)
                    }
                }
                NavigationLink { ChatView(initialQuestion: "Help me plan this direction: \(d.title). \(d.why)") } label: {
                    Label("Plan this with NEXUS", systemImage: "sparkles").font(.subheadline.weight(.semibold))
                }
            }
        }
        .glassCard()
    }
}

/// Polar "rose" chart: each domain is a wedge whose length shows attention and colour shows tone.
struct LifeWheel: View {
    let domains: [DomainScore]
    @State private var appear: Double = 0
    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let r = min(geo.size.width, geo.size.height) / 2 * 0.78
            let n = max(1, domains.count)
            ZStack {
                ForEach(1...4, id: \.self) { i in Circle().stroke(Color.white.opacity(0.07)).frame(width: r * 2 * CGFloat(i) / 4, height: r * 2 * CGFloat(i) / 4) }
                ForEach(Array(domains.enumerated()), id: \.offset) { i, d in
                    let start = Angle.degrees(Double(i) / Double(n) * 360 - 90 + 2)
                    let end = Angle.degrees(Double(i + 1) / Double(n) * 360 - 90 - 2)
                    let len = r * CGFloat(max(0.08, d.attention / 100) * appear)
                    Path { p in p.move(to: c); p.addArc(center: c, radius: len, startAngle: start, endAngle: end, clockwise: false); p.closeSubpath() }
                        .fill(LinearGradient(colors: [Theme.color(for: i).opacity(0.9), Theme.color(for: i).opacity(0.35)], startPoint: .center, endPoint: .bottom))
                    let mid = (start.radians + end.radians) / 2
                    VStack(spacing: 1) {
                        Image(systemName: d.symbol).font(.caption)
                        Text(d.name.components(separatedBy: " ").first ?? d.name).font(.system(size: 9, weight: .semibold))
                        Text("\(Int(d.attention))").font(.system(size: 9).monospacedDigit()).opacity(0.7)
                    }
                    .foregroundStyle(.white)
                    .position(x: c.x + (r + 16) * CGFloat(cos(mid)), y: c.y + (r + 16) * CGFloat(sin(mid)))
                }
                Circle().fill(Theme.night).frame(width: 34, height: 34).overlay(Image(systemName: "person.fill").foregroundStyle(Theme.cyan))
            }
        }
        .onAppear { withAnimation(.spring(duration: 1.1)) { appear = 1 } }
    }
}

struct ChapterCard: View {
    let chapter: LifeChapter
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(chapter.mood > 0.15 ? Theme.gold : chapter.mood < -0.05 ? Theme.violet : Theme.cyan).frame(width: 10, height: 10)
                Text("\(formatDate(chapter.start)) – \(formatDate(chapter.end))").font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
            Text(chapter.title).font(.headline).foregroundStyle(.white).lineLimit(2)
            Text(chapter.summary).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(5)
            Spacer(minLength: 0)
            HStack { ForEach(chapter.people.prefix(3), id: \.self) { Chip(text: $0.components(separatedBy: " ").first ?? $0, symbol: "person.fill") } }
        }
        .frame(width: 250, height: 210, alignment: .topLeading)
        .glassCard()
    }
}
