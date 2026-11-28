import SwiftUI
import UIKit

struct GradientIcon: View {
    let symbol: String
    var colors: [Color] = [Theme.cyan, Theme.violet]
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(LinearGradient(colors: colors.map { $0.opacity(0.9) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .frame(width: size, height: size)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(Theme.accentGradient) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(.white)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.6)) }
            }
            Spacer()
        }
        .padding(.top, 6)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var symbol: String = "sparkles"
    var tint: Color = Theme.cyan
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.headline).foregroundStyle(tint)
            Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14, cornerRadius: 18)
    }
}

struct NavTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    var colors: [Color] = [Theme.cyan, Theme.violet]
    var body: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: symbol, colors: colors, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.65)).lineLimit(2).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.35))
        }
        .glassCard(padding: 14, cornerRadius: 20)
        .contentShape(Rectangle())
    }
}

struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 8
    var colors: [Color] = [Theme.cyan, Theme.violet, Theme.cyan]
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(AngularGradient(colors: colors, center: .center), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(duration: 0.6), value: progress)
    }
}

/// Score with an uncertainty band (used for personality traits).
struct RangeBar: View {
    let score: Double
    let low: Double
    let high: Double
    var color: Color = Theme.cyan
    var selfReport: Double? = nil
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(color.opacity(0.28))
                    .frame(width: max(6, w * (high - low) / 100))
                    .offset(x: w * low / 100)
                Capsule().fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, w * score / 100))
                    .opacity(0.35)
                Circle().fill(.white).frame(width: 14, height: 14)
                    .shadow(color: color, radius: 6)
                    .offset(x: w * score / 100 - 7)
                if let selfReport {
                    Image(systemName: "person.fill").font(.system(size: 9)).foregroundStyle(Theme.gold)
                        .padding(3).background(Circle().fill(.black.opacity(0.6)))
                        .offset(x: w * selfReport / 100 - 8, y: -14)
                }
            }
        }
        .frame(height: 14)
    }
}

struct Chip: View {
    let text: String
    var symbol: String? = nil
    var selected: Bool = false
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption2) }
            Text(text).font(.footnote.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(Capsule().fill(selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.08))))
        .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0 : 0.12)))
        .foregroundStyle(selected ? .black : .white)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 14) {
            GradientIcon(symbol: symbol, size: 64)
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.white)
            Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(action: action) { Text(actionTitle).font(.headline).padding(.horizontal, 22).padding(.vertical, 12) }
                    .buttonStyle(GlowButtonStyle())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .glassCard()
    }
}

struct GlowButtonStyle: ButtonStyle {
    var colors: [Color] = [Theme.cyan, Theme.violet]
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.black)
            .background(Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)))
            .shadow(color: colors.first!.opacity(0.45), radius: configuration.isPressed ? 4 : 12)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// ChatGPT-style rendering of model output: headings, bullets, numbered lists, code and quotes.
struct MarkdownText: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let s):
                    Text(inline(s)).font(level == 1 ? .title3.weight(.bold) : .headline).foregroundStyle(.white).padding(.top, 4)
                case .bullet(let s, let indent):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Theme.cyan).frame(width: 5, height: 5).offset(y: -3)
                        Text(inline(s)).foregroundStyle(.white.opacity(0.92))
                    }.padding(.leading, CGFloat(indent) * 14)
                case .numbered(let n, let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(n).").font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.cyan)
                        Text(inline(s)).foregroundStyle(.white.opacity(0.92))
                    }
                case .code(let s):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(s).font(.system(.footnote, design: .monospaced)).foregroundStyle(.white.opacity(0.9)).padding(10)
                    }
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35)))
                case .quote(let s):
                    HStack(spacing: 8) {
                        Rectangle().fill(Theme.violet).frame(width: 3)
                        Text(inline(s)).italic().foregroundStyle(.white.opacity(0.8))
                    }
                case .paragraph(let s):
                    Text(inline(s)).foregroundStyle(.white.opacity(0.92))
                }
            }
        }
        .textSelection(.enabled)
    }

    enum Block { case heading(Int, String), bullet(String, Int), numbered(Int, String), code(String), quote(String), paragraph(String) }

    private var blocks: [Block] {
        var out: [Block] = []
        var para: [String] = []
        var code: [String]? = nil
        func flush() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para.removeAll() } }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("#") {
                flush()
                let level = line.prefix { $0 == "#" }.count
                out.append(.heading(level, String(line.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush()
                let indent = raw.prefix { $0 == " " }.count / 2
                out.append(.bullet(String(line.dropFirst(2)), indent))
            } else if let dot = line.firstIndex(of: "."), let n = Int(line[..<dot]), line[line.index(after: dot)...].hasPrefix(" ") {
                flush()
                out.append(.numbered(n, String(line[line.index(dot, offsetBy: 2)...])))
            } else if line.hasPrefix(">") {
                flush()
                out.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else {
                para.append(line)
            }
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(Theme.accentGradient.opacity(0.6)))
            .shadow(radius: 10)
    }
}

struct ConfidencePill: View {
    let value: Double
    var body: some View {
        let label = value >= 0.65 ? "Strong" : value >= 0.45 ? "Moderate" : value >= 0.3 ? "Limited" : "Early"
        let color: Color = value >= 0.65 ? Theme.mint : value >= 0.45 ? Theme.cyan : value >= 0.3 ? Theme.gold : Theme.coral
        Text("\(label) evidence")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

extension Double {
    var percentString: String { String(format: "%.0f%%", self * 100) }
}

extension Date {
    var shortString: String { formatted(date: .abbreviated, time: .omitted) }
}

func formatDate(_ ts: Double?) -> String {
    guard let ts else { return "—" }
    return Date(timeIntervalSince1970: ts).formatted(date: .abbreviated, time: .omitted)
}

func formatBytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
