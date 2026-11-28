import SwiftUI
import Charts
import NexusKit

struct PersonalityView: View {
    @EnvironmentObject var app: AppState
    @State private var expanded: String?
    private var p: PersonalityProfile { app.analysis.personality }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                radar
                SectionHeader(title: "Your Big Five", subtitle: "Tap a trait to see exactly what shaped it", symbol: "chart.bar.doc.horizontal")
                ForEach(p.traits) { trait in traitCard(trait) }
                typeCard
                valuesCard
                riasecCard
                styleCard(title: "Communication style", subtitle: "How you come across in messages", symbol: "bubble.left.and.text.bubble.right.fill", axes: p.communication)
                styleCard(title: "Thinking style", subtitle: "How you reason and where your attention points", symbol: "lightbulb.fill", axes: p.cognitive)
                emotionsCard
                rhythmCard
                if !p.contradictions.isEmpty {
                    SectionHeader(title: "Tensions & contradictions", subtitle: "Signals that point in different directions", symbol: "arrow.triangle.branch")
                    ForEach(p.contradictions, id: \.self) { c in
                        Text(c).font(.subheadline).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, alignment: .leading).glassCard(padding: 14, cornerRadius: 16)
                    }
                }
                coverageCard
                NavigationLink { QuestionnaireView() } label: {
                    NavTile(title: p.hasSelfReport ? "Retake the self-report" : "Take the 2-minute self-report", subtitle: "20 questions (Mini-IPIP). Blended with your data and shown side by side.", symbol: "checklist.checked", colors: [Theme.gold, Theme.coral])
                }.buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(p.caveats, id: \.self) { Text("• " + $0).font(.caption).foregroundStyle(.white.opacity(0.55)) }
                }
            }
            .padding(16)
            .padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle("Personality")
        .navigationBarTitleDisplayMode(.inline)
    }

    var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("YOUR ARCHETYPE").font(.caption.weight(.bold)).foregroundStyle(Theme.cyan)
                    Text(p.archetype).font(.title.weight(.heavy)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                    Text(p.archetypeDescription).font(.subheadline).foregroundStyle(.white.opacity(0.78))
                }
                Spacer()
                ZStack {
                    ProgressRing(progress: p.overallConfidence, lineWidth: 6).frame(width: 66, height: 66)
                    VStack(spacing: 0) {
                        Text("\(Int(p.overallConfidence * 100))%").font(.headline.monospacedDigit()).foregroundStyle(.white)
                        Text("conf.").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            Text(p.evidenceSummary).font(.caption).foregroundStyle(.white.opacity(0.55))
        }
        .glassCard(padding: 18, cornerRadius: 26)
    }

    var radar: some View {
        VStack(spacing: 8) {
            RadarChart(labels: p.traits.map { $0.name }, values: p.traits.map { $0.score },
                       low: p.traits.map { $0.low }, high: p.traits.map { $0.high },
                       secondary: p.hasSelfReport ? p.traits.map { $0.selfReport ?? $0.score } : nil)
                .frame(height: 300)
            HStack(spacing: 14) {
                Label("Estimate", systemImage: "circle.fill").foregroundStyle(Theme.cyan)
                Label("Uncertainty", systemImage: "square.fill").foregroundStyle(Theme.cyan.opacity(0.35))
                if p.hasSelfReport { Label("Self-report", systemImage: "line.diagonal").foregroundStyle(Theme.gold) }
            }
            .font(.caption2)
        }
        .glassCard()
    }

    func traitCard(_ t: TraitEstimate) -> some View {
        let isOpen = expanded == t.id
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.spring(duration: 0.35)) { expanded = isOpen ? nil : t.id } } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(t.name).font(.headline).foregroundStyle(.white)
                        ConfidencePill(value: t.confidence)
                        Spacer()
                        Text("\(Int(t.score))").font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Theme.accentGradient)
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.white.opacity(0.5))
                    }
                    RangeBar(score: t.score, low: t.low, high: t.high, color: color(t.id), selfReport: t.selfReport)
                    HStack {
                        Text(lowLabel(t.id)).font(.caption2).foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text("range \(Int(t.low))–\(Int(t.high))").font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text(highLabel(t.id)).font(.caption2).foregroundStyle(.white.opacity(0.5))
                    }
                    Text(t.summary).font(.subheadline).foregroundStyle(.white.opacity(0.82)).multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            if isOpen {
                Divider().overlay(Color.white.opacity(0.15))
                Text("What this means").font(.caption.weight(.bold)).foregroundStyle(Theme.cyan)
                Text("Higher: \(t.highMeaning)\nLower: \(t.lowMeaning)").font(.caption).foregroundStyle(.white.opacity(0.7))
                if let s = t.selfReport {
                    Text("You rated yourself \(Int(s)); your behaviour alone suggests \(Int(t.observed)).").font(.caption).foregroundStyle(Theme.gold)
                }
                Text("Evidence that shaped this").font(.caption.weight(.bold)).foregroundStyle(Theme.cyan).padding(.top, 4)
                ForEach(t.drivers) { d in
                    HStack(spacing: 8) {
                        Image(systemName: d.effect >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                            .foregroundStyle(d.effect >= 0 ? Theme.mint : Theme.coral)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.name).font(.caption.weight(.semibold)).foregroundStyle(.white)
                            Text(d.value + (d.z >= 0 ? " · above typical" : " · below typical")).font(.caption2).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Capsule().fill(d.effect >= 0 ? Theme.mint : Theme.coral).frame(width: CGFloat(min(60, abs(d.effect) * 30) + 4), height: 5)
                    }
                }
                if t.drivers.isEmpty { Text("No evidence yet — showing a neutral starting point.").font(.caption).foregroundStyle(.white.opacity(0.6)) }
            }
        }
        .glassCard(padding: 16, cornerRadius: 20)
    }

    func color(_ id: String) -> Color {
        switch id { case "openness": return Theme.violet; case "conscientiousness": return Theme.mint; case "extraversion": return Theme.gold; case "agreeableness": return Theme.pink; default: return Theme.cyan }
    }
    func lowLabel(_ id: String) -> String {
        switch id { case "openness": return "Practical"; case "conscientiousness": return "Spontaneous"; case "extraversion": return "Reserved"; case "agreeableness": return "Direct"; default: return "Steady" }
    }
    func highLabel(_ id: String) -> String {
        switch id { case "openness": return "Curious"; case "conscientiousness": return "Organized"; case "extraversion": return "Outgoing"; case "agreeableness": return "Warm"; default: return "Sensitive" }
    }

    var typeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Type: \(p.typeCode)", subtitle: "Jungian-style letters derived from your Big Five (for fun & reflection)", symbol: "person.fill.questionmark")
            }
            ForEach(axisRows, id: \.0) { row in
                AxisRow(left: row.1, right: row.2, value: row.3, detail: "Clarity \(Int(p.typeClarity[row.0] ?? 0))%")
            }
        }
        .glassCard()
    }

    var axisRows: [(String, String, String, Double)] {
        func v(_ id: String) -> Double { ((p.traits.first { $0.id == id }?.score ?? 50) - 50) / 50 }
        return [("E/I", "Introvert (I)", "Extravert (E)", v("extraversion")), ("N/S", "Sensing (S)", "Intuition (N)", v("openness")),
                ("F/T", "Thinking (T)", "Feeling (F)", v("agreeableness")), ("J/P", "Perceiving (P)", "Judging (J)", v("conscientiousness"))]
    }

    var valuesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Core values", subtitle: "What your attention and words prioritize", symbol: "star.circle.fill")
            Chart(p.values.prefix(7)) { v in
                BarMark(x: .value("Score", v.score), y: .value("Value", v.name))
                    .foregroundStyle(Theme.accentGradient)
                    .cornerRadius(6)
                    .annotation(position: .trailing) { Text("\(Int(v.score))").font(.caption2).foregroundStyle(.white.opacity(0.7)) }
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.85)) } }
            .frame(height: CGFloat(min(7, p.values.count)) * 34 + 10)
            if let top = p.values.first { Text("\(top.name): \(top.detail)").font(.caption).foregroundStyle(.white.opacity(0.6)) }
        }
        .glassCard()
    }

    var riasecCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Interest code: \(p.hollandCode)", subtitle: "Holland (RIASEC) — the kinds of work that tend to energize you", symbol: "hexagon.fill")
            let order = ["R", "I", "A", "S", "E", "C"]
            let sorted = order.compactMap { code in p.riasec.first { $0.detail == code } }
            if sorted.count == 6 {
                RadarChart(labels: sorted.map { String($0.name.split(separator: " ").first ?? "") }, values: sorted.map { $0.score }, color: Theme.gold)
                    .frame(height: 240)
            }
        }
        .glassCard()
    }

    func styleCard(title: String, subtitle: String, symbol: String, axes: [StyleAxis]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: subtitle, symbol: symbol)
            if axes.isEmpty { Text("Import conversations where you're the sender to unlock this.").font(.caption).foregroundStyle(.white.opacity(0.6)) }
            ForEach(axes) { a in AxisRow(left: a.left, right: a.right, value: a.value, detail: a.detail) }
        }
        .glassCard()
    }

    var emotionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Emotional palette", subtitle: "Emotion words per 100 words you write", symbol: "heart.text.square.fill")
            Chart(p.emotions) { e in
                BarMark(x: .value("Emotion", e.name), y: .value("Rate", e.score))
                    .foregroundStyle(by: .value("Emotion", e.name))
                    .cornerRadius(6)
            }
            .chartForegroundStyleScale(range: [Theme.gold, Theme.pink, Theme.cyan, Theme.coral, Theme.violet, Theme.mint])
            .chartLegend(.hidden)
            .chartYAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(.white.opacity(0.1)); AxisValueLabel().foregroundStyle(.white.opacity(0.6)) } }
            .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(.white.opacity(0.8)) } }
            .frame(height: 180)
            let l = app.analysis.language
            Text(String(format: "Tone %.0f/100 · %.0f%% of your messages are clearly positive, %.0f%% negative.", l.toneIndex, l.positiveShare * 100, l.negativeShare * 100))
                .font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .glassCard()
    }

    var rhythmCard: some View {
        let r = app.analysis.rhythm
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Chronotype: \(r.chronotype)", subtitle: "When you're most active", symbol: "clock.fill")
            Chart(Array(r.hourly.enumerated()), id: \.offset) { h, v in
                BarMark(x: .value("Hour", h), y: .value("Share", v))
                    .foregroundStyle(h < 5 ? Theme.violet : h < 12 ? Theme.gold : h < 18 ? Theme.cyan : Theme.pink)
                    .cornerRadius(3)
            }
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) { v in AxisValueLabel { if let h = v.as(Int.self) { Text(h == 0 ? "12a" : h < 12 ? "\(h)a" : h == 12 ? "12p" : "\(h - 12)p") } }.foregroundStyle(.white.opacity(0.6)) } }
            .chartYAxis(.hidden)
            .frame(height: 140)
            Text(String(format: "Peak around %@ · %.0f%% after midnight · routine regularity %.0f%%", Fmt.hourString(r.peakHour), r.lateNightShare * 100, r.regularity * 100))
                .font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .glassCard()
    }

    var coverageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Evidence coverage", subtitle: "More independent sources → narrower ranges", symbol: "checkmark.shield.fill")
            ForEach(p.coverage) { c in
                HStack {
                    Image(systemName: c.available ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(c.available ? Theme.mint : .white.opacity(0.4))
                    Text(c.name).font(.subheadline).foregroundStyle(.white)
                    Spacer()
                    Text(c.amount).font(.caption).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.trailing)
                }
            }
        }
        .glassCard()
    }
}

enum Fmt {
    static func hourString(_ h: Int) -> String {
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12)\(h < 12 ? "am" : "pm")"
    }
}

struct QuestionnaireView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var answers: [Int] = Array(repeating: 0, count: 20)
    private let labels = ["Very inaccurate", "Inaccurate", "Neutral", "Accurate", "Very accurate"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("How well does each statement describe you? Answer as you generally are now, not as you wish to be.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                ProgressView(value: Double(answers.filter { $0 > 0 }.count), total: 20).tint(Theme.cyan)
                ForEach(Array(MiniIPIP.questions.enumerated()), id: \.offset) { i, q in
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(i + 1). \(q.text)").font(.headline).foregroundStyle(.white)
                        HStack(spacing: 6) {
                            ForEach(1...5, id: \.self) { v in
                                Button { answers[i] = v; Haptics.tap() } label: {
                                    Text("\(v)").font(.headline.monospacedDigit())
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(answers[i] == v ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.07))))
                                        .foregroundStyle(answers[i] == v ? .black : .white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack { Text(labels[0]); Spacer(); Text(labels[4]) }.font(.caption2).foregroundStyle(.white.opacity(0.45))
                    }
                    .glassCard(padding: 14, cornerRadius: 18)
                }
                Button {
                    app.saveSelfReport(answers)
                    Haptics.success()
                    dismiss()
                } label: { Text("See my blended results").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14) }
                .buttonStyle(GlowButtonStyle())
                .disabled(answers.contains(0))
                .opacity(answers.contains(0) ? 0.5 : 1)
                Text("Items: Mini-IPIP (Donnellan et al., 2006), International Personality Item Pool — public domain.").font(.caption2).foregroundStyle(.white.opacity(0.4))
            }
            .padding(16)
            .padding(.bottom, 80)
        }
        .cosmicScreen()
        .navigationTitle("Self-report")
        .onAppear { if let saved = app.selfReport, saved.count == 20 { answers = saved } }
    }
}
