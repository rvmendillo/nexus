import Foundation
import ZIPFoundation

/// Extracts readable text from ZIP-based document formats (DOCX, PPTX, XLSX, ODT/ODS/ODP, EPUB)
/// and summarises structured data, entirely on-device.
public enum OfficeText {
    public static func extract(url: URL, maxCharacters: Int = 120_000) -> String? {
        guard let archive = try? Archive(url: url, accessMode: .read) else { return nil }
        let ext = url.pathExtension.lowercased()
        var paths: [String] = []
        for entry in archive where entry.type == .file {
            let p = entry.path
            switch ext {
            case "docx": if p == "word/document.xml" || p.hasPrefix("word/footnotes") { paths.append(p) }
            case "pptx": if p.hasPrefix("ppt/slides/slide") && p.hasSuffix(".xml") { paths.append(p) }
            case "xlsx": if p == "xl/sharedStrings.xml" { paths.append(p) }
            case "odt", "ods", "odp": if p == "content.xml" { paths.append(p) }
            case "epub": if p.hasSuffix(".xhtml") || p.hasSuffix(".html") || p.hasSuffix(".htm") { paths.append(p) }
            default: break
            }
        }
        paths.sort { a, b in a.localizedStandardCompare(b) == .orderedAscending }
        var out = ""
        for p in paths {
            guard let entry = archive[p] else { continue }
            var data = Data()
            _ = try? archive.extract(entry, skipCRC32: true) { data.append($0) }
            var xml = String(decoding: data, as: UTF8.self)
            xml = xml.replacingOccurrences(of: "</w:p>|</a:p>|<text:p[^>]*>|</p>|<br[^>]*>|</si>", with: "\n", options: .regularExpression)
            let text = TextUtils.stripHTML(xml)
            if !text.isEmpty { out += (ext == "pptx" ? "\n— Slide —\n" : "\n") + text }
            if out.count > maxCharacters { break }
        }
        let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxCharacters))
    }

    public static func listArchive(url: URL, limit: Int = 200) -> [String] {
        guard let archive = try? Archive(url: url, accessMode: .read) else { return [] }
        var names: [String] = []
        for entry in archive where entry.type == .file {
            names.append(entry.path)
            if names.count >= limit { break }
        }
        return names
    }

    /// Human-readable profile of a CSV table: columns, types and simple statistics.
    public static func describeCSV(_ text: String) -> (summary: String, table: CSVTable) {
        let t = CSVTable(text: text, maxRows: 200_000)
        var lines = ["\(t.rows.count.formatted()) rows × \(t.header.count) columns"]
        for (i, h) in t.header.enumerated().prefix(30) {
            let values = t.rows.prefix(20_000).compactMap { i < $0.count ? $0[i] : nil }.filter { !$0.isEmpty }
            let numbers = values.compactMap { Double($0.replacingOccurrences(of: ",", with: "")) }
            if numbers.count > values.count / 2, !numbers.isEmpty {
                let mean = numbers.reduce(0, +) / Double(numbers.count)
                lines.append("• \(h): numeric, min \(fmt(numbers.min()!)), max \(fmt(numbers.max()!)), average \(fmt(mean))")
            } else {
                var freq: [String: Int] = [:]
                for v in values { freq[v, default: 0] += 1 }
                let top = freq.sorted { $0.value > $1.value }.prefix(3).map { "\(TextUtils.truncate($0.key, 24)) (\($0.value))" }
                lines.append("• \(h): \(freq.count) distinct values; most common: \(top.joined(separator: ", "))")
            }
        }
        return (lines.joined(separator: "\n"), t)
    }

    public static func describeJSON(_ data: Data) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return "Not valid JSON." }
        func shape(_ v: Any, depth: Int) -> String {
            if depth > 2 { return "…" }
            if let d = v as? [String: Any] {
                let keys = d.keys.sorted().prefix(12).map { k in "\(k): \(shape(d[k]!, depth: depth + 1))" }
                return "{ " + keys.joined(separator: ", ") + (d.count > 12 ? ", … (\(d.count) keys)" : "") + " }"
            }
            if let a = v as? [Any] { return "[\(a.count) items" + (a.first.map { " of " + shape($0, depth: depth + 1) } ?? "") + "]" }
            if v is String { return "text" }
            if v is NSNumber { return "number" }
            return "value"
        }
        return shape(root, depth: 0)
    }

    static func fmt(_ x: Double) -> String { abs(x) >= 1000 ? String(format: "%.0f", x) : String(format: "%.2f", x) }
}
