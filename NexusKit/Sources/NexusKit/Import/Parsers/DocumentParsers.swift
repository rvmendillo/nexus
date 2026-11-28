import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Apple Health export.xml, streamed and rolled up into daily metrics + workouts.
final class HealthXMLParser: NSObject, XMLParserDelegate {
    private struct Agg { var sum = 0.0; var count = 0; var last = 0.0 }
    private var daily: [String: [String: Agg]] = [:]   // day -> metric -> agg
    private var workouts: [Item] = []
    private let sink: ItemSink
    private var recordCount = 0

    private static let sumMetrics: [String: (String, Double)] = [
        "HKQuantityTypeIdentifierStepCount": ("Steps", 1),
        "HKQuantityTypeIdentifierActiveEnergyBurned": ("Active energy (kcal)", 1),
        "HKQuantityTypeIdentifierAppleExerciseTime": ("Exercise minutes", 1),
        "HKQuantityTypeIdentifierFlightsClimbed": ("Flights climbed", 1),
        "HKQuantityTypeIdentifierDistanceWalkingRunning": ("Distance (km)", 1)
    ]
    private static let avgMetrics: [String: String] = [
        "HKQuantityTypeIdentifierRestingHeartRate": "Resting heart rate",
        "HKQuantityTypeIdentifierHeartRate": "Heart rate",
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": "Heart rate variability",
        "HKQuantityTypeIdentifierBodyMass": "Body weight",
        "HKQuantityTypeIdentifierVO2Max": "VO2 max",
        "HKQuantityTypeIdentifierWalkingSpeed": "Walking speed"
    ]

    init(sink: ItemSink) { self.sink = sink }

    func run(stream: InputStream) {
        let parser = XMLParser(stream: stream)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        parser.parse()
        flush()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        if elementName == "Record", let type = a["type"], let start = a["startDate"], start.count >= 10 {
            recordCount += 1
            let day = String(start.prefix(10))
            if let (name, _) = HealthXMLParser.sumMetrics[type], var v = Double(a["value"] ?? "") {
                if type == "HKQuantityTypeIdentifierDistanceWalkingRunning", a["unit"] == "mi" { v *= 1.609 }
                if type == "HKQuantityTypeIdentifierActiveEnergyBurned", a["unit"] == "kJ" { v /= 4.184 }
                daily[day, default: [:]][name, default: Agg()].sum += v
            } else if let name = HealthXMLParser.avgMetrics[type], let v = Double(a["value"] ?? "") {
                var agg = daily[day, default: [:]][name, default: Agg()]
                agg.sum += v; agg.count += 1; agg.last = v
                daily[day, default: [:]][name] = agg
            } else if type == "HKCategoryTypeIdentifierSleepAnalysis", let value = a["value"], value.contains("Asleep"),
                      let s = DateParsing.parse(start), let e = DateParsing.parse(a["endDate"]) {
                let wakeDay = String((a["endDate"] ?? start).prefix(10))
                daily[wakeDay, default: [:]]["Sleep (hours)", default: Agg()].sum += max(0, e - s) / 3600
            } else if type == "HKCategoryTypeIdentifierMindfulSession", let s = DateParsing.parse(start), let e = DateParsing.parse(a["endDate"]) {
                daily[day, default: [:]]["Mindful minutes", default: Agg()].sum += max(0, e - s) / 60
            }
        } else if elementName == "Workout" {
            let type = (a["workoutActivityType"] ?? "Workout").replacingOccurrences(of: "HKWorkoutActivityType", with: "")
            let pretty = type.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            let minutes = Double(a["duration"] ?? "")
            workouts.append(Item(source: .health, kind: .workout, timestamp: DateParsing.parse(a["startDate"]), title: pretty,
                                 body: a["totalDistance"].map { "Distance: \($0) \(a["totalDistanceUnit"] ?? "")" }, isSelf: true,
                                 category: "workout", value: minutes,
                                 identity: ["health-workout", a["startDate"], type]))
        }
    }

    private func flush() {
        for item in workouts { sink.add(item) }
        for (day, metrics) in daily {
            let ts = DateParsing.parse(day + " 12:00:00")
            for (name, agg) in metrics {
                let value = agg.count > 0 ? agg.sum / Double(agg.count) : agg.sum
                guard value > 0 else { continue }
                sink.add(Item(source: .health, kind: .health, timestamp: ts, title: name, isSelf: true, category: name,
                              value: (value * 100).rounded() / 100, identity: ["health-daily", name, day]))
            }
        }
        if recordCount == 0 { sink.warn("No Health records were found in export.xml.") }
    }
}

enum MailParser {
    /// Streams an mbox file message by message.
    static func parseMbox(url: URL, sink: ItemSink, limit: Int = 150_000) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        var carry = Data()
        var current: [String] = []
        var count = 0
        func finishMessage() {
            if !current.isEmpty, count < limit {
                if let item = parseMessage(lines: current) { sink.add(item); count += 1 }
            }
            current.removeAll(keepingCapacity: true)
        }
        while true {
            let chunk = (try? handle.read(upToCount: 1 << 20)) ?? Data()
            if chunk.isEmpty { break }
            carry.append(chunk)
            while let nl = carry.firstIndex(of: 0x0A) {
                let lineData = carry[carry.startIndex..<nl]
                carry.removeSubrange(carry.startIndex...nl)
                let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if line.hasPrefix("From ") && (current.isEmpty || current.last == "") {
                    finishMessage()
                } else {
                    current.append(line)
                }
            }
            if count >= limit { break }
        }
        if !carry.isEmpty { current.append(String(decoding: carry, as: UTF8.self)) }
        finishMessage()
    }

    static func parseEML(text: String, sink: ItemSink) {
        if let item = parseMessage(lines: text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }) {
            sink.add(item)
        }
    }

    static func parseMessage(lines: [String]) -> Item? {
        var headers: [String: String] = [:]
        var i = 0
        var lastKey: String?
        while i < lines.count {
            let line = lines[i]
            i += 1
            if line.isEmpty { break }
            if line.first == " " || line.first == "\t", let k = lastKey {
                headers[k, default: ""] += " " + line.trimmingCharacters(in: .whitespaces)
            } else if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].lowercased()
                headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                lastKey = key
            }
        }
        guard headers["from"] != nil || headers["subject"] != nil else { return nil }
        let bodyLines = Array(lines[i...])
        let body = extractBody(contentType: headers["content-type"] ?? "text/plain", encoding: headers["content-transfer-encoding"], lines: bodyLines)
        let subject = decodeHeader(headers["subject"] ?? "")
        let from = decodeHeader(headers["from"] ?? "")
        let to = decodeHeader(headers["to"] ?? "")
        let labels = headers["x-gmail-labels"] ?? ""
        let sent = labels.localizedCaseInsensitiveContains("sent")
        let threadId = headers["x-gm-thrid"].map { "email:" + $0 } ?? "email:" + StableHash.hex(subject.replacingOccurrences(of: "^(re|fwd?|aw|sv):\\s*", with: "", options: [.regularExpression, .caseInsensitive]).lowercased())
        return Item(source: .email, kind: .email, timestamp: DateParsing.parse(headers["date"]), title: subject.isEmpty ? "(no subject)" : subject,
                    body: String(body.prefix(6_000)), actor: displayName(from), isSelf: sent ? true : nil, threadId: threadId,
                    counterpart: displayName(to), category: labels.isEmpty ? nil : String(labels.prefix(120)),
                    identity: ["email", headers["message-id"] ?? (subject + (headers["date"] ?? ""))], selfFixed: sent)
    }

    static func displayName(_ address: String) -> String {
        let first = address.components(separatedBy: ",").first ?? address
        if let lt = first.firstIndex(of: "<") {
            let name = first[..<lt].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            if !name.isEmpty { return name }
            return first[first.index(after: lt)...].trimmingCharacters(in: CharacterSet(charactersIn: "> "))
        }
        return first.trimmingCharacters(in: .whitespaces)
    }

    static func extractBody(contentType: String, encoding: String?, lines: [String]) -> String {
        let ct = contentType.lowercased()
        if ct.contains("multipart"), let b = boundary(contentType) {
            var parts: [[String]] = []
            var current: [String]? = nil
            for l in lines {
                if l.hasPrefix("--" + b) {
                    if let c = current { parts.append(c) }
                    current = l.hasPrefix("--" + b + "--") ? nil : []
                } else {
                    current?.append(l)
                }
            }
            var html: String?
            for part in parts {
                var h: [String: String] = [:]
                var j = 0
                while j < part.count, !part[j].isEmpty {
                    if let colon = part[j].firstIndex(of: ":") { h[part[j][..<colon].lowercased()] = part[j][part[j].index(after: colon)...].trimmingCharacters(in: .whitespaces) }
                    j += 1
                }
                let pct = h["content-type"] ?? "text/plain"
                let rest = Array(part[min(j + 1, part.count)...])
                if pct.lowercased().contains("multipart") {
                    let nested = extractBody(contentType: pct, encoding: h["content-transfer-encoding"], lines: rest)
                    if !nested.isEmpty { return nested }
                } else if pct.lowercased().contains("text/plain") {
                    return decode(rest, encoding: h["content-transfer-encoding"])
                } else if pct.lowercased().contains("text/html") {
                    html = TextUtils.stripHTML(decode(rest, encoding: h["content-transfer-encoding"]))
                }
            }
            return html ?? ""
        }
        let text = decode(lines, encoding: encoding)
        return ct.contains("html") ? TextUtils.stripHTML(text) : text
    }

    static func boundary(_ contentType: String) -> String? {
        guard let r = contentType.range(of: "boundary=", options: .caseInsensitive) else { return nil }
        var b = String(contentType[r.upperBound...])
        if let semi = b.firstIndex(of: ";") { b = String(b[..<semi]) }
        return b.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
    }

    static func decode(_ lines: [String], encoding: String?) -> String {
        let enc = (encoding ?? "").lowercased()
        if enc.contains("base64") {
            let joined = lines.joined()
            if let data = Data(base64Encoded: joined, options: .ignoreUnknownCharacters) {
                return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            }
        }
        if enc.contains("quoted-printable") { return decodeQuotedPrintable(lines.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
    }

    static func decodeQuotedPrintable(_ s: String) -> String {
        var bytes: [UInt8] = []
        let input = s.replacingOccurrences(of: "=\n", with: "")
        var it = Array(input.utf8)[...]
        while let c = it.first {
            it = it.dropFirst()
            if c == UInt8(ascii: "="), it.count >= 2, let v = UInt8(String(decoding: it.prefix(2), as: UTF8.self), radix: 16) {
                bytes.append(v)
                it = it.dropFirst(2)
            } else {
                bytes.append(c)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// RFC 2047 encoded words (=?UTF-8?B?...?= / =?UTF-8?Q?...?=).
    static func decodeHeader(_ s: String) -> String {
        guard s.contains("=?") else { return s }
        let regex = try? NSRegularExpression(pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=")
        let ns = s as NSString
        var out = ""
        var last = 0
        regex?.enumerateMatches(in: s, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            let between = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            if !between.trimmingCharacters(in: .whitespaces).isEmpty { out += between }
            let mode = ns.substring(with: m.range(at: 2)).uppercased()
            let payload = ns.substring(with: m.range(at: 3))
            if mode == "B", let d = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) {
                out += String(decoding: d, as: UTF8.self)
            } else {
                out += decodeQuotedPrintable(payload.replacingOccurrences(of: "_", with: " "))
            }
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}

enum CardParser {
    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty { lines[lines.count - 1] += raw.dropFirst() }
            else { lines.append(raw) }
        }
        return lines
    }

    static func property(_ line: String) -> (String, String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let name = line[..<colon].split(separator: ";").first.map { $0.uppercased() } ?? ""
        let value = String(line[line.index(after: colon)...]).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\,", with: ",")
        return (name, value)
    }

    static func parseVCF(_ text: String, sink: ItemSink) {
        var card: [String: [String]] = [:]
        for line in unfold(text) {
            if line.uppercased().hasPrefix("BEGIN:VCARD") { card = [:]; continue }
            if line.uppercased().hasPrefix("END:VCARD") {
                let name = card["FN"]?.first ?? card["N"]?.first?.split(separator: ";").reversed().joined(separator: " ")
                guard let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { continue }
                let details = [card["ORG"]?.first?.replacingOccurrences(of: ";", with: " "), card["TITLE"]?.first, card["NOTE"]?.first].compactMap { $0 }.joined(separator: " · ")
                sink.add(Item(source: .contacts, kind: .contact, timestamp: nil, title: n, body: details.isEmpty ? nil : details,
                              counterpart: n, category: card["CATEGORIES"]?.first,
                              meta: ["phones": String(card["TEL"]?.count ?? 0), "emails": String(card["EMAIL"]?.count ?? 0), "birthday": card["BDAY"]?.first ?? ""],
                              identity: ["vcard", n.lowercased(), card["TEL"]?.first]))
                continue
            }
            if let (k, v) = property(line) { card[k, default: []].append(v) }
        }
    }

    static func parseICS(_ text: String, sink: ItemSink) {
        var event: [String: String] = [:]
        var inEvent = false
        for line in unfold(text) {
            let upper = line.uppercased()
            if upper.hasPrefix("BEGIN:VEVENT") { event = [:]; inEvent = true; continue }
            if upper.hasPrefix("END:VEVENT") {
                inEvent = false
                let start = icsDate(event["DTSTART"])
                let end = icsDate(event["DTEND"])
                guard let summary = event["SUMMARY"], !summary.isEmpty else { continue }
                sink.add(Item(source: .calendar, kind: .event, timestamp: start, title: summary, body: event["DESCRIPTION"].map { String($0.prefix(2_000)) },
                              isSelf: true, counterpart: event["LOCATION"], category: event["CATEGORIES"],
                              value: (start != nil && end != nil) ? (end! - start!) / 60 : nil,
                              identity: ["ics", event["UID"], event["DTSTART"]]))
                continue
            }
            if inEvent, let (k, v) = property(line) { event[k] = v }
        }
    }

    static func icsDate(_ s: String?) -> Double? {
        guard let s else { return nil }
        return DateParsing.parse(s.trimmingCharacters(in: .whitespaces))
    }
}

enum GenericParsers {
    /// NEXUS 2.x vault (`nexus-vault.json`) — migrates records from the previous app version.
    static func parseLegacyVault(_ root: Any, sink: ItemSink) -> Bool {
        let rows = J.dicts(root)
        guard let first = rows.first, first["kind"] != nil, first["source"] != nil, first["text"] != nil else { return false }
        let kindMap: [String: ItemKind] = ["message": .message, "post": .post, "comment": .comment, "reaction": .reaction, "saved": .save,
                                           "follow": .follow, "search": .search, "profile": .profile, "media": .media, "event": .event,
                                           "reminder": .reminder, "contact": .contact, "health": .health, "location": .location,
                                           "music": .listen, "file": .file, "activity": .activity, "note": .note]
        for r in rows {
            let sourceName = (J.str(r["source"]) ?? "").lowercased()
            let source = SourceKind.allCases.first { sourceName.contains($0.rawValue) } ?? .legacy
            let ts = J.num(r["timestamp"]).map { $0 + 978_307_200 } ?? J.time(r["timestamp"])
            let meta = (J.dict(r["metadata"]) ?? [:]).compactMapValues { J.str($0) }
            sink.add(Item(source: source, kind: kindMap[J.str(r["kind"]) ?? ""] ?? .activity, timestamp: ts, title: J.str(r["title"]),
                          body: J.str(r["text"]), actor: meta["sender"] ?? meta["author"], threadId: meta["thread"].map { "legacy:" + $0 },
                          counterpart: meta["person"] ?? meta["counterpart"], category: meta["category"],
                          identity: ["legacy", J.str(r["id"])]))
        }
        return true
    }

    /// Unknown JSON: extracts dated, text-bearing objects.
    static func parseJSON(_ root: Any, path: String, sink: ItemSink) {
        let timeKeys = ["timestamp", "time", "date", "created_at", "createdAt", "created", "datetime", "ts", "start", "startDate", "date_time"]
        let textKeys = ["text", "content", "message", "body", "title", "name", "description", "comment", "query", "value", "caption", "note"]
        let category = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        var count = 0
        func walk(_ node: Any, depth: Int) {
            guard depth < 10, count < 200_000 else { return }
            if let obj = node as? [String: Any] {
                let ts = timeKeys.lazy.compactMap { J.time(obj[$0]) }.first
                let text = textKeys.lazy.compactMap { J.str(obj[$0]) }.first { $0.count > 1 && !$0.hasPrefix("{") }
                if let text, ts != nil || obj.count <= 6 {
                    let author = J.str(obj["author"]) ?? J.str(obj["from"]) ?? J.str(obj["sender"]) ?? J.str(obj["user"])
                    sink.add(Item(source: .generic, kind: .activity, timestamp: ts, title: TextUtils.truncate(text, 400),
                                  body: text.count > 400 ? text : nil, actor: author, url: J.str(obj["url"]) ?? J.str(obj["link"]), category: category))
                    count += 1
                    return
                }
                for (_, v) in obj { walk(v, depth: depth + 1) }
            } else if let list = node as? [Any] {
                for v in list { walk(v, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        if count == 0 { sink.warn("\(category): no dated text records were recognized.") }
    }

    static func parseText(_ text: String, path: String, date: Double?, sink: ItemSink) {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        sink.add(Item(source: .notes, kind: .note, timestamp: date, title: name, body: String(cleaned.prefix(20_000)), isSelf: true,
                      category: (path as NSString).pathExtension.lowercased(), identity: ["note", path.lowercased()]))
    }
}
