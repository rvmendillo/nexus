import UIKit
import NexusKit

/// Builds a multi-page PDF "Life Report" from the analysis, entirely on-device.
enum LifeReport {
    static func make(analysis a: VaultAnalysis, narrative: String, name: String?) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NEXUS-Life-Report-\(Date().formatted(.iso8601.year().month().day())).pdf")
        let writer = PDFWriter()
        let data = writer.render { w in
            w.title("NEXUS Life Report")
            w.caption([name, "Generated \(Date().formatted(date: .long, time: .omitted))",
                       a.overview.totalItems > 0 ? "\(a.overview.totalItems.formatted()) records from \(a.overview.sources.count) sources" : nil]
                .compactMap { $0 }.joined(separator: " · "))
            w.space(10)
            w.lead(a.synthesis.headline)
            if !narrative.isEmpty {
                w.heading("In a nutshell")
                w.body(narrative)
            }
            for section in a.synthesis.sections {
                w.heading(section.title)
                w.body(section.body)
            }

            let p = a.personality
            w.heading("Personality — \(p.archetype) (\(p.typeCode))")
            if !p.archetypeDescription.isEmpty { w.body(p.archetypeDescription) }
            for t in p.traits {
                w.bar(label: t.name, value: t.score / 100, note: "\(Int(t.score)) · range \(Int(t.low))–\(Int(t.high)) · \(t.confidenceLabel.lowercased())")
                w.small(t.summary)
            }
            if !p.values.isEmpty { w.body("Values: " + p.values.prefix(5).map { "\($0.name) \(Int($0.score))" }.joined(separator: ", ")) }
            if !p.hollandCode.isEmpty { w.body("Holland interest code: \(p.hollandCode)") }

            let life = a.life
            if !life.strengths.isEmpty { w.heading("Strengths"); for f in life.strengths { w.bullet("\(f.title) — \(f.detail)") } }
            if !life.growthAreas.isEmpty { w.heading("Growth areas"); for f in life.growthAreas { w.bullet("\(f.title) — \(f.detail)") } }
            if !life.goals.isEmpty { w.heading("Goals you've mentioned"); for f in life.goals { w.bullet(f.title) } }
            if !life.directions.isEmpty {
                w.heading("Recommended directions")
                for d in life.directions {
                    w.bullet("\(d.title) — \(d.why)")
                    for s in d.steps.prefix(3) { w.small("   → \(s)") }
                }
            }

            if !a.interests.categories.isEmpty {
                w.heading("Interests")
                for c in a.interests.categories.prefix(10) {
                    let names = c.entities.prefix(3).map { $0.name }.joined(separator: ", ")
                    w.bar(label: c.name, value: c.score / 100, note: names)
                }
            }
            if !a.people.isEmpty {
                w.heading("People")
                for person in a.people.prefix(10) {
                    w.bullet("\(person.name) — \(person.total.formatted()) messages (\(person.tier.lowercased())); you started \(person.initiatedBySelf), they started \(person.initiatedByThem)")
                }
            }
            if !a.years.isEmpty {
                w.heading("Year by year")
                for y in a.years.sorted(by: { $0.year > $1.year }).prefix(5) {
                    w.subheading(String(y.year))
                    w.small("\(y.total.formatted()) moments · \(y.messagesSent.formatted()) messages sent · busiest: \(y.busiestMonth)")
                    for h in y.highlights.prefix(4) { w.bullet(h) }
                }
            }
            w.space(16)
            w.small("This report was generated privately on your iPhone by NEXUS from your own data. It reflects patterns, not verdicts — treat it as a mirror, not a label.")
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// Minimal paginating text layout on top of UIGraphicsPDFRenderer (US Letter, 0.75" margins).
final class PDFWriter {
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let margin: CGFloat = 54
    private var y: CGFloat = 0
    private var pageNumber = 0
    private var context: UIGraphicsPDFRendererContext?

    private var width: CGFloat { page.width - margin * 2 }
    private let ink = UIColor(red: 0.12, green: 0.12, blue: 0.2, alpha: 1)
    private let accent = UIColor(red: 0.36, green: 0.3, blue: 0.85, alpha: 1)
    private let muted = UIColor(white: 0.42, alpha: 1)

    func render(_ build: (PDFWriter) -> Void) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextCreator as String: "NEXUS", kCGPDFContextTitle as String: "NEXUS Life Report"]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)
        return renderer.pdfData { ctx in
            context = ctx
            newPage()
            build(self)
            context = nil
        }
    }

    private func newPage() {
        context?.beginPage()
        pageNumber += 1
        y = margin
        let footer = NSAttributedString(string: "NEXUS · page \(pageNumber)", attributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: muted])
        footer.draw(at: CGPoint(x: margin, y: page.height - margin / 2 - 6))
    }

    private func ensure(_ height: CGFloat) {
        if y + height > page.height - margin { newPage() }
    }

    private func draw(_ text: String, font: UIFont, color: UIColor, spacingAfter: CGFloat, indent: CGFloat = 0) {
        guard !text.isEmpty else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = 2
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let maxWidth = width - indent
        var bounds = attributed.boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let pageCapacity = page.height - margin * 2
        if bounds.height > pageCapacity {
            // Very long paragraph: split by sentences so each piece fits on a page.
            let parts = text.components(separatedBy: ". ")
            let half = max(1, parts.count / 2)
            draw(parts.prefix(half).joined(separator: ". ") + ".", font: font, color: color, spacingAfter: 2, indent: indent)
            draw(parts.dropFirst(half).joined(separator: ". "), font: font, color: color, spacingAfter: spacingAfter, indent: indent)
            return
        }
        ensure(bounds.height)
        bounds.origin = CGPoint(x: margin + indent, y: y)
        attributed.draw(with: CGRect(x: margin + indent, y: y, width: maxWidth, height: bounds.height + 2), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        y += ceil(bounds.height) + spacingAfter
    }

    func title(_ s: String) { draw(s, font: .systemFont(ofSize: 28, weight: .heavy), color: accent, spacingAfter: 4) }
    func caption(_ s: String) { draw(s, font: .systemFont(ofSize: 10), color: muted, spacingAfter: 6) }
    func lead(_ s: String) { draw(s, font: .systemFont(ofSize: 16, weight: .semibold), color: ink, spacingAfter: 10) }
    func heading(_ s: String) { ensure(60); space(6); draw(s, font: .systemFont(ofSize: 15, weight: .bold), color: accent, spacingAfter: 5) }
    func subheading(_ s: String) { ensure(40); draw(s, font: .systemFont(ofSize: 12, weight: .bold), color: ink, spacingAfter: 2) }
    func body(_ s: String) { draw(s, font: .systemFont(ofSize: 11), color: ink, spacingAfter: 7) }
    func small(_ s: String) { draw(s, font: .systemFont(ofSize: 9), color: muted, spacingAfter: 5) }
    func bullet(_ s: String) { draw("•  " + s, font: .systemFont(ofSize: 11), color: ink, spacingAfter: 4, indent: 6) }
    func space(_ h: CGFloat) { y += h }

    /// Label, a filled bar (0…1) and a short note on one line.
    func bar(label: String, value: Double, note: String) {
        ensure(20)
        let labelWidth: CGFloat = 150
        let barWidth: CGFloat = 170
        NSAttributedString(string: label, attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: ink])
            .draw(in: CGRect(x: margin, y: y, width: labelWidth - 8, height: 16))
        let track = CGRect(x: margin + labelWidth, y: y + 4, width: barWidth, height: 8)
        UIColor(white: 0.9, alpha: 1).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: 4).fill()
        accent.setFill()
        UIBezierPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: max(4, track.width * CGFloat(min(1, max(0, value)))), height: track.height), cornerRadius: 4).fill()
        NSAttributedString(string: note, attributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: muted])
            .draw(in: CGRect(x: track.maxX + 10, y: y + 1, width: width - labelWidth - barWidth - 10, height: 14))
        y += 20
    }
}
