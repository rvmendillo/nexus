import Foundation
import GRDB

public struct PersonaExchange: Codable, Sendable, Hashable {
    public var prompt: String
    public var reply: [String]
}

/// How a specific person texts, learned from their real messages (used by Conversation Twin).
public struct PersonaStyle: Codable, Sendable {
    public var name: String
    public var isSelf: Bool
    public var messageCount = 0
    public var averageWords = 0.0
    public var medianWords = 0
    public var shortShare = 0.0
    public var emojiRate = 0.0
    public var topEmojis: [String] = []
    public var lowercaseStartRate = 0.0
    public var endsWithPeriodRate = 0.0
    public var questionRate = 0.0
    public var exclamationRate = 0.0
    public var laughStyle: String?
    public var greetings: [String] = []
    public var catchphrases: [String] = []
    public var topWords: [String] = []
    public var languageMix = "English"
    public var burstSize = 1.0
    public var replyDelayMinutes: Double?
    public var activeHours: [Int] = []
    public var samples: [String] = []
    public var exchanges: [PersonaExchange] = []
    public var styleSummary = ""
    public var confidence = 0.0

    public init(name: String, isSelf: Bool) { self.name = name; self.isSelf = isSelf }
}

public enum PersonaAnalyzer {
    static let laughs = ["hahahaha", "hahaha", "haha", "hehehe", "hehe", "lol", "lmao", "😂", "🤣", "hihi", "xd"]
    static let greetingWords = ["hi", "hello", "hey", "yo", "uy", "huy", "musta", "kumusta", "good morning", "gm", "morning", "hoy", "sup", "beh", "bes", "pre", "pare", "oy"]

    /// Builds a style profile for `name` (or for the user when `isSelf`).
    public static func build(store: VaultStore, name: String, isSelf: Bool, aliases: [String] = []) throws -> PersonaStyle {
        var style = PersonaStyle(name: name, isSelf: isSelf)
        let key = TextUtils.personKey(name)
        let actorNames: [String] = try store.writer.read { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT actor FROM item WHERE kind = 'message' AND actor IS NOT NULL")
        }.filter { isSelf ? false : TextUtils.personKey($0) == key }

        let threadIds: [String] = try store.writer.read { db in
            if isSelf {
                return try String.fetchAll(db, sql: "SELECT threadId FROM item WHERE kind = 'message' AND isSelf = 1 AND threadId IS NOT NULL GROUP BY threadId ORDER BY count(*) DESC LIMIT 80")
            }
            guard !actorNames.isEmpty else { return [] }
            let ph = Array(repeating: "?", count: actorNames.count).joined(separator: ",")
            return try String.fetchAll(db, sql: "SELECT threadId FROM item WHERE kind = 'message' AND actor IN (\(ph)) AND threadId IS NOT NULL GROUP BY threadId ORDER BY count(*) DESC LIMIT 60",
                                       arguments: StatementArguments(actorNames))
        }
        let actorKeys = Set(actorNames.map(TextUtils.personKey))
        func isPersona(_ item: Item) -> Bool {
            if isSelf { return item.isSelf == true }
            return item.actor.map { actorKeys.contains(TextUtils.personKey($0)) } ?? false
        }

        var lengths: [Int] = []
        var emojiCount = 0, lowerStarts = 0, periodEnds = 0, questions = 0, exclaims = 0
        var emojiFreq: [String: Int] = [:], laughFreq: [String: Int] = [:], greetFreq: [String: Int] = [:]
        var wordFreq: [String: Int] = [:], phraseFreq: [String: Int] = [:]
        var hourFreq = Array(repeating: 0, count: 24)
        var bursts: [Int] = []
        var delays: [Double] = []
        var tl = 0, en = 0
        var samples: [String] = []
        var exchanges: [PersonaExchange] = []

        for tid in threadIds {
            let msgs = try store.messages(threadId: tid, limit: 20_000)
            var i = 0
            while i < msgs.count {
                let m = msgs[i]
                guard isPersona(m), let body = m.body, m.category == nil else { i += 1; continue }
                // Collect the burst (consecutive persona messages within 3 minutes)
                var burst: [String] = [body]
                var j = i + 1
                while j < msgs.count, isPersona(msgs[j]), let b = msgs[j].body, msgs[j].category == nil,
                      let t0 = msgs[j - 1].timestamp, let t1 = msgs[j].timestamp, t1 - t0 < 180 {
                    burst.append(b); j += 1
                }
                bursts.append(burst.count)
                // The prompt is what others said right before (within 6h)
                var prompt: [String] = []
                var k = i - 1
                while k >= 0, !isPersona(msgs[k]), prompt.count < 2 {
                    if let b = msgs[k].body, msgs[k].category == nil { prompt.insert(b, at: 0) }
                    if let t0 = msgs[k].timestamp, let t1 = m.timestamp, t1 - t0 > 6 * 3_600 { break }
                    k -= 1
                }
                if !prompt.isEmpty, exchanges.count < 3_000 {
                    exchanges.append(PersonaExchange(prompt: prompt.joined(separator: "\n"), reply: burst))
                    if let tPrev = msgs[i - 1].timestamp, let tNow = m.timestamp, tNow - tPrev < 6 * 3_600 { delays.append((tNow - tPrev) / 60) }
                }
                for text in burst {
                    let words = TextUtils.words(text)
                    lengths.append(words.count)
                    let emojis = TextUtils.emojis(in: text)
                    emojiCount += emojis.count
                    for e in emojis { emojiFreq[String(e), default: 0] += 1 }
                    if let first = text.first(where: { $0.isLetter }), first.isLowercase { lowerStarts += 1 }
                    if text.trimmingCharacters(in: .whitespaces).hasSuffix(".") { periodEnds += 1 }
                    if text.contains("?") { questions += 1 }
                    if text.contains("!") { exclaims += 1 }
                    let lower = text.lowercased()
                    for l in laughs where lower.contains(l) { laughFreq[l, default: 0] += 1; break }
                    for g in greetingWords where lower.hasPrefix(g) { greetFreq[g, default: 0] += 1 }
                    for (idx, w) in words.enumerated() {
                        if ["ang", "ng", "sa", "na", "ko", "mo", "ako", "lang", "naman", "kasi", "pero", "talaga", "yung", "po", "ba", "din", "rin", "nga"].contains(w) { tl += 1 }
                        if ["the", "and", "is", "are", "you", "to", "of", "it", "that", "what", "this", "have", "with"].contains(w) { en += 1 }
                        if w.count > 2 && !Lexicon.stopwords.contains(w) { wordFreq[w, default: 0] += 1 }
                        if idx + 1 < words.count { phraseFreq[w + " " + words[idx + 1], default: 0] += 1 }
                        if idx + 2 < words.count { phraseFreq[w + " " + words[idx + 1] + " " + words[idx + 2], default: 0] += 1 }
                    }
                    if let ts = m.timestamp { hourFreq[Calendar.current.component(.hour, from: Date(timeIntervalSince1970: ts))] += 1 }
                    if samples.count < 400 && words.count >= 2 && words.count <= 40 { samples.append(text) }
                }
                i = j
            }
        }
        let n = lengths.count
        style.messageCount = n
        guard n > 0 else {
            style.styleSummary = "No messages from \(name) were found yet."
            return style
        }
        let dn = Double(n)
        style.averageWords = Double(lengths.reduce(0, +)) / dn
        style.medianWords = lengths.sorted()[n / 2]
        style.shortShare = Double(lengths.filter { $0 <= 3 }.count) / dn
        style.emojiRate = Double(emojiCount) / dn
        style.topEmojis = emojiFreq.sorted { $0.value > $1.value }.prefix(6).map { $0.key }
        style.lowercaseStartRate = Double(lowerStarts) / dn
        style.endsWithPeriodRate = Double(periodEnds) / dn
        style.questionRate = Double(questions) / dn
        style.exclamationRate = Double(exclaims) / dn
        style.laughStyle = laughFreq.max { $0.value < $1.value }?.key
        style.greetings = greetFreq.sorted { $0.value > $1.value }.prefix(3).map { $0.key }
        style.catchphrases = phraseFreq.filter { $0.value >= 3 && !$0.key.split(separator: " ").allSatisfy { Lexicon.stopwords.contains(String($0)) } }
            .sorted { $0.value > $1.value }.prefix(10).map { $0.key }
        style.topWords = wordFreq.sorted { $0.value > $1.value }.prefix(20).map { $0.key }
        style.languageMix = tl > 0 && en > 0 && Double(min(tl, en)) / Double(max(tl, en)) > 0.33 ? "Taglish (mixes English and Filipino)" : tl > en ? "Mostly Filipino" : "Mostly English"
        style.burstSize = bursts.isEmpty ? 1 : Double(bursts.reduce(0, +)) / Double(bursts.count)
        style.replyDelayMinutes = delays.isEmpty ? nil : delays.sorted()[delays.count / 2]
        style.activeHours = hourFreq.enumerated().sorted { $0.element > $1.element }.prefix(3).map { $0.offset }
        // Keep a diverse, recent-leaning sample
        style.samples = Array(samples.suffix(60))
        style.exchanges = Array(exchanges.suffix(1_200))
        style.confidence = min(1, log(dn + 1) / log(2_000))
        style.styleSummary = describe(style)
        return style
    }

    static func describe(_ s: PersonaStyle) -> String {
        var parts: [String] = []
        parts.append(s.averageWords < 5 ? "short, punchy messages (about \(Int(s.averageWords.rounded())) words)" : s.averageWords < 12 ? "medium-length messages (about \(Int(s.averageWords.rounded())) words)" : "long, detailed messages (about \(Int(s.averageWords.rounded())) words)")
        if s.burstSize > 1.4 { parts.append(String(format: "often sends %.1f messages in a row", s.burstSize)) }
        if s.lowercaseStartRate > 0.6 { parts.append("usually types in lowercase") }
        if s.endsWithPeriodRate < 0.1 { parts.append("rarely ends with a period") }
        if s.emojiRate > 0.3 { parts.append("uses emoji a lot (\(s.topEmojis.prefix(3).joined()))") } else if s.emojiRate < 0.05 { parts.append("hardly uses emoji") }
        if let l = s.laughStyle { parts.append("laughs with “\(l)”") }
        parts.append(s.languageMix.lowercased())
        if !s.catchphrases.isEmpty { parts.append("often says “\(s.catchphrases.prefix(3).joined(separator: "”, “"))”") }
        return Fmt.list(parts).prefix(1).uppercased() + String(Fmt.list(parts).dropFirst()) + "."
    }

    // MARK: Retrieval of real exchanges

    /// The persona's real replies to the most similar past prompts (TF-IDF cosine on word sets).
    public static func similarExchanges(_ style: PersonaStyle, to text: String, limit: Int = 8) -> [PersonaExchange] {
        let query = Set(TextUtils.words(text).filter { $0.count > 1 })
        guard !query.isEmpty else { return Array(style.exchanges.suffix(limit)) }
        var df: [String: Int] = [:]
        let docs = style.exchanges.map { Set(TextUtils.words($0.prompt)) }
        for d in docs { for w in d where query.contains(w) { df[w, default: 0] += 1 } }
        let N = Double(max(1, docs.count))
        var scored: [(Double, Int)] = []
        for (i, d) in docs.enumerated() {
            var s = 0.0
            for w in query where d.contains(w) { s += log(N / Double(df[w] ?? 1)) + 0.5 }
            if s > 0 { scored.append((s / sqrt(Double(d.count) + 1) + Double(i) / N * 0.05, i)) }
        }
        let top = scored.sorted { $0.0 > $1.0 }.prefix(limit).map { style.exchanges[$0.1] }
        return top.isEmpty ? Array(style.exchanges.suffix(limit)) : Array(top)
    }

    /// Applies the persona's surface habits to generated text so it reads like them.
    public static func stylize(_ text: String, style: PersonaStyle, seed: Int = 0) -> [String] {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "^\"|\"$", with: "", options: .regularExpression)
        if let colon = t.range(of: "^\(NSRegularExpression.escapedPattern(for: style.name)):\\s*", options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(colon) }
        if style.lowercaseStartRate > 0.7 { t = t.lowercased() }
        if let laugh = style.laughStyle {
            for l in laughs where l != laugh && t.lowercased().contains(l) { t = t.replacingOccurrences(of: l, with: laugh, options: .caseInsensitive) }
        }
        var lines: [String]
        if style.burstSize > 1.4 {
            lines = t.components(separatedBy: CharacterSet(charactersIn: "\n")).flatMap { line -> [String] in
                line.count > 60 ? line.split(separator: ".", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) } : [line]
            }.filter { !$0.isEmpty }
        } else {
            lines = [t.replacingOccurrences(of: "\n+", with: " ", options: .regularExpression)]
        }
        if style.endsWithPeriodRate < 0.15 {
            lines = lines.map { $0.hasSuffix(".") && !$0.hasSuffix("...") ? String($0.dropLast()) : $0 }
        }
        if style.emojiRate > 0.25, let e = style.topEmojis.first, !lines.isEmpty, TextUtils.emojis(in: lines.last!).isEmpty, (seed % 3) != 0 {
            lines[lines.count - 1] += " " + e
        }
        return Array(lines.prefix(4))
    }
}

/// Builds compact, relevant context for the assistant from the vault + analysis (RAG).
public enum ContextBuilder {
    public struct Context: Sendable {
        public var profile: String
        public var evidence: [Item]
        public var files: [LibraryFile]
        public var people: [PersonStat]
        public var text: String
        public var citations: [String]
    }

    public static func build(question: String, store: VaultStore, analysis: VaultAnalysis?, budget: Int = 3_600) -> Context {
        let q = question.lowercased()
        var sections: [String] = []
        var citations: [String] = []
        let profile = analysis?.synthesis.profileCard ?? ""
        // People mentioned by name
        var mentioned: [PersonStat] = []
        if let people = analysis?.people {
            for p in people.prefix(200) {
                let first = p.name.split(separator: " ").first.map { String($0).lowercased() } ?? p.name.lowercased()
                if first.count >= 3, q.contains(first) || q.contains(p.name.lowercased()) { mentioned.append(p) }
                if mentioned.count >= 3 { break }
            }
        }
        for p in mentioned {
            sections.append("PERSON \(p.name): \(p.total) messages (you sent \(p.sent), received \(p.received)), \(p.tier.lowercased()), active \(Fmt.date(p.first))–\(Fmt.date(p.last)). You start \(p.initiatedBySelf) conversations, they start \(p.initiatedByThem). Their typical words: \(p.topWords.prefix(6).joined(separator: ", ")). Shared topics: \(p.sharedInterests.joined(separator: ", ")).")
        }
        // Year mentioned
        if let a = analysis, let yr = a.years.first(where: { q.contains(String($0.year)) }) {
            sections.append("YEAR \(yr.year): \(yr.total) records, \(yr.messagesSent) messages sent. Top people: \(yr.topPeople.map { $0.name }.joined(separator: ", ")). Top interests: \(yr.topInterests.map { $0.name }.joined(separator: ", ")). Busiest month: \(yr.busiestMonth). \(yr.highlights.joined(separator: " "))")
        }
        // Topic-level analysis snippets
        if let a = analysis {
            if ["personality", "trait", "mbti", "introvert", "extrovert", "who am i", "describe me", "type"].contains(where: q.contains) {
                sections.append("PERSONALITY: " + a.personality.traits.map { "\($0.name) \(Int($0.score)) (range \(Int($0.low))–\(Int($0.high)), \($0.confidenceLabel.lowercased())): \($0.summary)" }.joined(separator: " | "))
            }
            if ["strength", "weakness", "improve", "goal", "direction", "career", "future", "should i", "advice", "life"].contains(where: q.contains) {
                sections.append("LIFE: strengths – " + a.life.strengths.map { $0.title + ": " + $0.detail }.prefix(4).joined(separator: " ") + " | growth – " + a.life.growthAreas.map { $0.title + ": " + $0.detail }.prefix(4).joined(separator: " ") + " | directions – " + a.life.directions.prefix(3).map { $0.title + ": " + $0.why }.joined(separator: " "))
            }
            if ["interest", "hobby", "hobbies", "like", "love", "into", "music", "watch"].contains(where: q.contains) {
                sections.append("INTERESTS: " + a.interests.categories.prefix(10).map { "\($0.name) \(Int($0.score)) [\($0.entities.prefix(3).map { $0.name }.joined(separator: ", "))]" }.joined(separator: "; "))
            }
        }
        // Full-text evidence
        var evidence: [Item] = []
        let stop = Lexicon.stopwords
        let keywords = TextUtils.words(q).filter { $0.count > 2 && !stop.contains($0) && !["what", "who", "when", "where", "how", "why", "tell", "show", "about", "does", "did", "have", "has", "the", "my", "me"].contains($0) }
        if !keywords.isEmpty, let hits = try? store.search(keywords.joined(separator: " "), limit: 40) {
            var perSource: [String: Int] = [:]
            for h in hits where (perSource[h.source] ?? 0) < 6 {
                perSource[h.source, default: 0] += 1
                evidence.append(h)
                if evidence.count >= 14 { break }
            }
        }
        for p in mentioned {
            if let tid = p.threadIds.first, let msgs = try? store.messages(threadId: tid, limit: 20_000).suffix(12) { evidence.append(contentsOf: msgs) }
        }
        var lines: [String] = []
        for item in evidence {
            let who = item.isSelf == true ? "You" : (item.actor ?? SourceKind.from(item.source).displayName)
            let line = "[\(Fmt.date(item.timestamp)) · \(SourceKind.from(item.source).displayName) · \(ItemKind.from(item.kind).displayName.lowercased())] \(who): \(TextUtils.truncate((item.title.map { $0 + " " } ?? "") + (item.body ?? ""), 220).replacingOccurrences(of: "\n", with: " "))"
            lines.append(line)
            citations.append(item.id)
        }
        let files = (try? store.searchFiles(keywords.joined(separator: " "), limit: 3)) ?? []
        for f in files {
            lines.append("[file \(f.name)] \(TextUtils.truncate(f.summary ?? f.extractedText ?? "", 300))")
        }
        var text = ""
        for s in sections where text.count + s.count < budget { text += s + "\n" }
        if !lines.isEmpty {
            text += "RELEVANT RECORDS:\n"
            for l in lines where text.count + l.count < budget { text += "- " + l + "\n" }
        }
        return Context(profile: profile, evidence: evidence, files: files, people: mentioned, text: text, citations: citations)
    }
}
