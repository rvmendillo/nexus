import Foundation
import GRDB

/// Aggregates gathered in one streaming pass over the vault; shared by all downstream models.
final class AnalysisContext {
    // Time
    var dataStart: Double?
    var dataEnd: Double?
    var dayCounts: [Int: Int] = [:]
    var selfDayCounts: [Int: Int] = [:]
    var monthly: [String: (count: Int, selfCount: Int, sentSum: Double, sentN: Int, date: Double)] = [:]
    var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    var selfHourly = Array(repeating: 0, count: 24)
    var selfWeekday = Array(repeating: 0, count: 7)
    var moodWeekday = Array(repeating: (0.0, 0), count: 7)

    // Totals
    var total = 0
    var sourceCounts: [String: Int] = [:]
    var kindCounts: [String: Int] = [:]
    var selfMessages = 0
    var receivedMessages = 0
    var groupSelfMessages = 0
    var expressiveCount = 0
    var consumptionCount = 0
    var savesCount = 0
    var planningCount = 0
    var eventsCount = 0
    var remindersCount = 0
    var journalCount = 0
    var listenMs = 0.0
    var watchCount = 0

    // Conversations & people
    var conversations: [String: Conversation] = [:]
    var threadState: [String: (ts: Double, isSelf: Bool?)] = [:]
    var people: [String: PersonAcc] = [:]

    // Language
    var words = 0
    var styleMessages = 0
    var vocab = Set<String>()
    var ttrSample: [String] = []
    var wordLengthSum = 0
    var longWords = 0
    var cat: [Lexicon.Category: Int] = [:]
    var englishWords = 0
    var englishArticles = 0
    var englishPrepositions = 0
    var questions = 0
    var exclaims = 0
    var emojiTotal = 0
    var capsMessages = 0
    var lowercaseStarts = 0
    var periodEnds = 0
    var laughs = 0
    var langCounts: [String: Int] = [:]
    var sentSum = 0.0
    var sentSq = 0.0
    var sentN = 0
    var posMsgs = 0
    var negMsgs = 0
    var wordFreq: [String: Int] = [:]
    var bigramFreq: [String: Int] = [:]
    var emojiFreq: [String: Int] = [:]
    var hashtagFreq: [String: Int] = [:]
    var lexMemo: [String: [Lexicon.Category]] = [:]

    // Interests & entities
    var interest: [String: InterestAcc] = [:]
    var platformTopics: [String: Int] = [:]
    var artists: [String: Double] = [:]
    var tracks: [String: Int] = [:]
    var channels: [String: Int] = [:]
    var searches: [String: Int] = [:]
    var places: [String: Int] = [:]
    var communities: [String: Int] = [:]
    var titles: [String: Int] = [:]
    var categoryPairs: [String: Int] = [:]

    // Health
    var stepsSum = 0.0, stepsDays = 0
    var sleepSum = 0.0, sleepDays = 0
    var workouts = 0

    // Years
    var years: [Int: YearAcc] = [:]

    // Goals & career
    var goalStatements: [Evidence] = []
    var careerTitles: [String] = []

    final class PersonAcc {
        var names: [String: Int] = [:]
        var sources = Set<String>()
        var sent = 0, received = 0
        var first: Double?, last: Double?
        var initiatedSelf = 0, initiatedThem = 0
        var replySelf: [Double] = [], replyThem: [Double] = []
        var sentToSum = 0.0, sentToN = 0, sentFromSum = 0.0, sentFromN = 0
        var lateNight = 0
        var wordFreq: [String: Int] = [:]
        var emojiFreq: [String: Int] = [:]
        var interestHits: [String: Int] = [:]
        var monthly: [String: Int] = [:]
        var threads = Set<String>()
        var oneToOne = false
        var displayName: String { names.max { $0.value < $1.value }?.key ?? "Someone" }
    }

    final class InterestAcc {
        var raw = 0.0, recent = 0.0, older = 0.0
        var signals = 0
        var sources = Set<String>()
        var first: Double?, last: Double?
        var evidence: [(Double, Evidence)] = []
        var entities: [String: Int] = [:]
    }

    final class YearAcc {
        var total = 0, sent = 0
        var people: [String: Int] = [:]
        var artists: [String: Int] = [:]
        var words: [String: Int] = [:]
        var interests: [String: Double] = [:]
        var places: [String: Int] = [:]
        var months: [Int: Int] = [:]
        var sentSum = 0.0, sentN = 0
        var newPeople = 0
    }

    func person(_ name: String) -> PersonAcc {
        let key = TextUtils.personKey(name)
        if let p = people[key] { p.names[name, default: 0] += 1; return p }
        let p = PersonAcc()
        p.names[name] = 1
        people[key] = p
        return p
    }

    func year(_ ts: Double) -> YearAcc {
        let y = Calendar.current.component(.year, from: Date(timeIntervalSince1970: ts))
        if let a = years[y] { return a }
        let a = YearAcc()
        years[y] = a
        return a
    }

    func lexCategories(_ w: String) -> [Lexicon.Category] {
        if let c = lexMemo[w] { return c }
        let c = Lexicon.Matcher.shared.categories(of: w)
        if lexMemo.count < 300_000 { lexMemo[w] = c }
        return c
    }
}

public final class AnalysisEngine: @unchecked Sendable {
    public struct Progress: Sendable {
        public var phase: String
        public var fraction: Double
    }

    public let store: VaultStore
    public init(store: VaultStore) { self.store = store }

    static let goalRegex = try! NSRegularExpression(pattern: #"(?i)\b(i want to|i wanna|i'm going to|im going to|i will|i'll start|my goal|my dream|i need to|i plan to|planning to|i hope to|i wish i could|someday i|one day i|this year i|gusto kong|gusto ko na|balak kong|balak ko|pangarap ko|sana makapag|sana maka|i'm trying to|im trying to)\b[^.!?\n]{6,140}"#)

    private static let tlMarkers: Set<String> = ["ang", "ng", "sa", "na", "ko", "mo", "ako", "ikaw", "siya", "hindi", "oo", "po", "lang", "naman", "kasi", "pero", "talaga", "yung", "ba", "ka", "sila", "kami", "tayo", "ito", "wala", "may", "gusto", "sana", "nga", "din", "rin", "pa", "mga", "kayo", "natin", "diba", "ano", "bakit", "saan", "kailan", "sige", "tara", "grabe", "ganun", "ganyan", "dito", "dyan", "kaya", "lahat"]
    private static let enMarkers: Set<String> = ["the", "and", "is", "are", "you", "to", "of", "it", "that", "in", "for", "this", "with", "my", "me", "was", "so", "what", "have", "be", "not", "but", "can", "will", "just", "do", "how", "we", "they", "if", "would", "there", "about", "all", "when", "from", "your"]
    private static let laughTokens: Set<String> = ["haha", "hahaha", "hahahaha", "hehe", "hehehe", "lol", "lmao", "lmfao", "hihi", "xd", "rofl", "😂", "🤣"]

    public func compute(selfReport: [Int]? = nil, progress: @escaping @Sendable (Progress) -> Void = { _ in }) throws -> VaultAnalysis {
        let ctx = AnalysisContext()
        let totalCount = max(1, try store.itemCount())
        progress(Progress(phase: "Preparing", fraction: 0.02))
        try store.writer.read { db in
            for c in try Conversation.fetchAll(db) { ctx.conversations[c.id] = c }
            if let range = try Row.fetchOne(db, sql: "SELECT min(timestamp) AS a, max(timestamp) AS b FROM item WHERE timestamp IS NOT NULL") {
                ctx.dataStart = range["a"]
                ctx.dataEnd = range["b"]
            }
            let cursor = try Item.fetchCursor(db, sql: "SELECT * FROM item ORDER BY timestamp")
            var n = 0
            while let item = try cursor.next() {
                self.accumulate(item, ctx: ctx)
                n += 1
                if n % 5_000 == 0 {
                    progress(Progress(phase: "Reading your history", fraction: 0.05 + 0.6 * Double(n) / Double(totalCount)))
                }
            }
        }
        progress(Progress(phase: "Understanding people", fraction: 0.68))
        var analysis = VaultAnalysis()
        analysis.dataVersion = store.dataVersion
        analysis.computedAt = Date().timeIntervalSince1970
        analysis.overview = buildOverview(ctx)
        analysis.people = buildPeople(ctx)
        progress(Progress(phase: "Reading your language", fraction: 0.74))
        analysis.language = buildLanguage(ctx)
        analysis.rhythm = buildRhythm(ctx)
        analysis.interests = buildInterests(ctx)
        progress(Progress(phase: "Estimating personality", fraction: 0.8))
        analysis.personality = PersonalityModel.build(ctx: ctx, overview: analysis.overview, people: analysis.people, language: analysis.language,
                                                      rhythm: analysis.rhythm, interests: analysis.interests, selfReport: selfReport)
        progress(Progress(phase: "Mapping your life", fraction: 0.86))
        analysis.life = LifeModel.build(ctx: ctx, analysis: analysis)
        analysis.goalStatements = Array(ctx.goalStatements.suffix(40).reversed())
        progress(Progress(phase: "Building knowledge graph", fraction: 0.9))
        analysis.graph = GraphBuilder.build(ctx: ctx, analysis: analysis)
        progress(Progress(phase: "Writing your synthesis", fraction: 0.94))
        analysis.years = YearBuilder.build(ctx: ctx)
        analysis.synthesis = SynthesisBuilder.build(analysis: analysis)
        analysis.insights = InsightBuilder.build(analysis: analysis)
        analysis.story = StoryBuilder.build(analysis: analysis)
        analysis.quiz = QuizBuilder.build(analysis: analysis)
        progress(Progress(phase: "Done", fraction: 1))
        return analysis
    }

    // MARK: Accumulation

    private func accumulate(_ item: Item, ctx: AnalysisContext) {
        ctx.total += 1
        ctx.sourceCounts[item.source, default: 0] += 1
        ctx.kindCounts[item.kind, default: 0] += 1
        let kind = item.itemKind
        let source = item.sourceKind
        let isSelf = item.isSelf == true
        let ts = item.timestamp

        var local: Double = 0
        var dayIndex = 0
        var hour = 0
        var weekday = 0
        if let ts {
            let offset = Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: ts)))
            local = ts + offset
            dayIndex = Int(floor(local / 86_400))
            hour = Int(local.truncatingRemainder(dividingBy: 86_400) / 3_600)
            weekday = ((dayIndex + 4) % 7 + 7) % 7
            ctx.dayCounts[dayIndex, default: 0] += 1
            let mk = DateParsing.monthKey(ts)
            var m = ctx.monthly[mk] ?? (0, 0, 0, 0, ts)
            m.count += 1
            if isSelf || ItemKind.consumption.contains(kind) { m.selfCount += 1 }
            ctx.monthly[mk] = m
            ctx.year(ts).total += 1
            ctx.year(ts).months[Calendar.current.component(.month, from: Date(timeIntervalSince1970: ts)), default: 0] += 1
        }
        let selfActivity = isSelf || (ItemKind.consumption.contains(kind) && kind != .follow && kind != .interest)
        if ts != nil && selfActivity && hour >= 0 && hour < 24 {
            ctx.heat[weekday][hour] += 1
            ctx.selfHourly[hour] += 1
            ctx.selfWeekday[weekday] += 1
            ctx.selfDayCounts[dayIndex, default: 0] += 1
        }
        if ItemKind.expressive.contains(kind) { ctx.expressiveCount += 1 }
        if ItemKind.consumption.contains(kind) { ctx.consumptionCount += 1 }
        switch kind {
        case .save: ctx.savesCount += 1
        case .event: ctx.eventsCount += 1; ctx.planningCount += 1
        case .reminder: ctx.remindersCount += 1; ctx.planningCount += 1
        case .journal: ctx.journalCount += 1
        case .note: ctx.planningCount += 1
        case .workout: ctx.workouts += 1
        case .watch: ctx.watchCount += 1
        case .profile where item.category == "career": if let t = item.title { ctx.careerTitles.append(t) }
        default: break
        }

        // Messages: people, initiations, replies
        if kind == .message {
            let thread = item.threadId ?? ""
            let conv = ctx.conversations[thread]
            let oneToOne = conv.map { !$0.isGroup } ?? true
            var personName: String?
            if isSelf {
                ctx.selfMessages += 1
                if !oneToOne { ctx.groupSelfMessages += 1 }
                personName = oneToOne ? (item.counterpart ?? conv?.title) : nil
            } else {
                ctx.receivedMessages += 1
                personName = item.actor
            }
            if let name = personName, !name.isEmpty, name != "Unknown" {
                let p = ctx.person(name)
                p.sources.insert(item.source)
                p.threads.insert(thread)
                if oneToOne { p.oneToOne = true }
                if isSelf { p.sent += 1 } else { p.received += 1 }
                if let ts {
                    if p.first == nil { p.first = ts }
                    p.last = ts
                    p.monthly[DateParsing.monthKey(ts), default: 0] += 1
                    if hour < 5 { p.lateNight += 1 }
                    let y = ctx.year(ts)
                    if y.people[TextUtils.personKey(name)] == nil && (p.sent + p.received) <= 1 { y.newPeople += 1 }
                    y.people[TextUtils.personKey(name), default: 0] += 1
                }
                if let body = item.body, item.category == nil {
                    let s = Lexicon.sentiment(body)
                    if isSelf { p.sentToSum += s; p.sentToN += 1 } else { p.sentFromSum += s; p.sentFromN += 1 }
                    if !isSelf {
                        for w in TextUtils.words(String(body.prefix(300))) where w.count > 2 && !Lexicon.stopwords.contains(w) && p.wordFreq.count < 4_000 {
                            p.wordFreq[w, default: 0] += 1
                        }
                    }
                    for e in TextUtils.emojis(in: body).prefix(6) { p.emojiFreq[String(e), default: 0] += 1 }
                }
            }
            if let ts, oneToOne, let item_ = Optional(item) {
                if let state = ctx.threadState[thread], ts - state.ts < 6 * 3_600 {
                    if let prevSelf = state.isSelf, item_.isSelf != nil, prevSelf != isSelf {
                        let minutes = (ts - state.ts) / 60
                        if let name = personName ?? item_.counterpart, minutes >= 0 {
                            let p = ctx.person(name)
                            if isSelf { if p.replySelf.count < 3_000 { p.replySelf.append(minutes) } }
                            else { if p.replyThem.count < 3_000 { p.replyThem.append(minutes) } }
                        }
                    }
                } else if let name = personName {
                    let p = ctx.person(name)
                    if isSelf { p.initiatedSelf += 1 } else { p.initiatedThem += 1 }
                }
                ctx.threadState[thread] = (ts, item_.isSelf)
            }
        }

        // Self-authored language
        let selfText = isSelf && ItemKind.expressive.contains(kind) && item.category != "media" && item.category != "sticker" && item.category != "voice"
        var text = item.body ?? ""
        if kind != .message && kind != .aiChat, let t = item.title, !text.contains(t) { text = t + (text.isEmpty ? "" : " " + text) }
        if selfText && !text.isEmpty {
            analyzeSelfText(text, kind: kind, ts: ts, weekday: weekday, ctx: ctx)
        }

        // Interests
        // In conversations the counterpart is a person: their name must never count as an interest
        // ("Maya", "Joy", "Grace"...). For likes/follows/watches it is an account or artist and is useful.
        let personal = kind == .message || kind == .email || kind == .aiChat
        let parts = personal ? [item.title, item.body, item.category] : [item.title, item.body, item.counterpart, item.category]
        let snippet = String((parts.compactMap { $0 }.joined(separator: " ")).prefix(600))
        let lower = snippet.lowercased()
        let words = TextUtils.words(lower)
        var matched: Set<String>
        if kind == .listen && item.category != "podcast" {
            matched = ["music"]
        } else {
            matched = InterestTaxonomy.match(words: words, lowerText: lower)
            if let implied = InterestTaxonomy.implied(source: source, kind: kind, category: item.category) { matched.insert(implied) }
        }
        if kind == .interest, let t = item.title { ctx.platformTopics[t, default: 0] += 1 }
        if !matched.isEmpty {
            let weight: Double
            switch kind {
            case .interest: weight = 3
            case .search: weight = 1.5
            case .save, .purchase, .workout: weight = 1.4
            case .like, .view, .watch, .listen, .read, .follow: weight = 1.2
            case .message: weight = isSelf ? 1.0 : 0.25
            case .post, .comment, .note, .journal, .aiChat, .email: weight = isSelf ? 1.0 : 0.4
            default: weight = 0.5
            }
            let recentCut = (ctx.dataEnd ?? Date().timeIntervalSince1970) - 180 * 86_400
            for id in matched {
                let acc = ctx.interest[id] ?? AnalysisContext.InterestAcc()
                acc.raw += weight
                acc.signals += 1
                acc.sources.insert(item.source)
                if let ts {
                    if acc.first == nil || ts < acc.first! { acc.first = ts }
                    if acc.last == nil || ts > acc.last! { acc.last = ts }
                    if ts >= recentCut { acc.recent += weight } else { acc.older += weight }
                    ctx.year(ts).interests[id, default: 0] += weight
                }
                if acc.evidence.count < 6 || weight >= (acc.evidence.map { $0.0 }.min() ?? 0) {
                    let label = TextUtils.truncate((item.title ?? item.body ?? item.counterpart ?? "").replacingOccurrences(of: "\n", with: " "), 120)
                    if !label.isEmpty {
                        acc.evidence.append((weight + (ts ?? 0) / 1e12, Evidence(text: label, itemId: item.id, source: item.source, date: ts)))
                        if acc.evidence.count > 8 { acc.evidence.sort { $0.0 > $1.0 }; acc.evidence.removeLast(acc.evidence.count - 6) }
                    }
                }
                if let entity = entityName(item) { acc.entities[entity, default: 0] += 1 }
                ctx.interest[id] = acc
            }
            if matched.count >= 2 {
                let sorted = matched.sorted()
                for i in 0..<sorted.count { for j in (i + 1)..<sorted.count { ctx.categoryPairs[sorted[i] + "|" + sorted[j], default: 0] += 1 } }
            }
            if kind == .message, let p = (isSelf ? item.counterpart : item.actor).map({ ctx.people[TextUtils.personKey($0)] }) ?? nil {
                for id in matched { p.interestHits[id, default: 0] += 1 }
            }
        }

        // Entities
        switch kind {
        case .listen:
            if let a = item.counterpart, item.category != "podcast" {
                ctx.artists[a, default: 0] += (item.value ?? 180_000) / 3_600_000
                if let ts { ctx.year(ts).artists[a, default: 0] += 1 }
            }
            if let t = item.title, item.category != "skipped" { ctx.tracks[t + " — " + (item.counterpart ?? ""), default: 0] += 1 }
            ctx.listenMs += item.value ?? 0
        case .watch:
            if let c = item.counterpart { ctx.channels[c, default: 0] += 1 }
            if let t = item.title, source == .netflix || source == .letterboxd { ctx.titles[String(t.split(separator: ":").first ?? Substring(t)), default: 0] += 1 }
        case .search:
            if let q = item.title?.lowercased(), q.count > 2 { ctx.searches[q, default: 0] += 1 }
        case .location:
            if let p = item.title, p != "Location point", p != "Visited place" {
                ctx.places[p, default: 0] += 1
                if let ts { ctx.year(ts).places[p, default: 0] += 1 }
            }
        case .follow, .post, .comment, .like:
            if let c = item.counterpart, c.hasPrefix("r/") { ctx.communities[c, default: 0] += 1 }
            else if source == .reddit, let c = item.category { ctx.communities["r/" + c, default: 0] += 1 }
        case .health:
            if item.title == "Steps", let v = item.value { ctx.stepsSum += v; ctx.stepsDays += 1 }
            if item.title == "Sleep (hours)", let v = item.value { ctx.sleepSum += v; ctx.sleepDays += 1 }
        case .read:
            if let t = item.title { ctx.titles[t, default: 0] += 1 }
        default:
            break
        }
    }

    private func entityName(_ item: Item) -> String? {
        switch item.itemKind {
        case .listen: return item.counterpart
        case .watch: return item.counterpart ?? item.title.map { String($0.prefix(60)) }
        case .follow, .interest: return item.title.map { String($0.prefix(60)) }
        case .read: return item.title.map { String($0.prefix(60)) }
        case .search: return item.title.map { String($0.prefix(60)) }
        case .location: return item.title
        default:
            if let c = item.counterpart, c.hasPrefix("r/") { return c }
            return nil
        }
    }

    private func analyzeSelfText(_ text: String, kind: ItemKind, ts: Double?, weekday: Int, ctx: AnalysisContext) {
        let lower = text.lowercased()
        let words = TextUtils.words(lower)
        guard !words.isEmpty || !TextUtils.emojis(in: text).isEmpty else { return }
        ctx.words += words.count
        let styleKind = kind == .message || kind == .comment || kind == .post
        if styleKind { ctx.styleMessages += 1 }
        var tl = 0, en = 0
        for (i, w) in words.enumerated() {
            if ctx.vocab.count < 250_000 { ctx.vocab.insert(w) }
            if ctx.ttrSample.count < 5_000 { ctx.ttrSample.append(w) }
            ctx.wordLengthSum += w.count
            if w.count > 6 { ctx.longWords += 1 }
            for c in ctx.lexCategories(w) { ctx.cat[c, default: 0] += 1 }
            if AnalysisEngine.tlMarkers.contains(w) { tl += 1 }
            if AnalysisEngine.enMarkers.contains(w) { en += 1 }
            if AnalysisEngine.laughTokens.contains(w) || w.hasPrefix("hahah") { ctx.laughs += 1 }
            if w.count > 2 && !Lexicon.stopwords.contains(w) && !w.allSatisfy({ $0.isNumber }) {
                ctx.wordFreq[w, default: 0] += 1
                if let ts { ctx.year(ts).words[w, default: 0] += 1 }
            }
            _ = i
        }
        for clause in lower.split(whereSeparator: { ".,!?;:\n()\"".contains($0) }) {
            let cw = TextUtils.words(String(clause))
            guard cw.count >= 2 else { continue }
            for k in 0..<(cw.count - 1) where cw[k].count > 2 && cw[k + 1].count > 2 && !Lexicon.stopwords.contains(cw[k]) && !Lexicon.stopwords.contains(cw[k + 1]) {
                ctx.bigramFreq[cw[k] + " " + cw[k + 1], default: 0] += 1
            }
        }
        for c in Lexicon.Matcher.shared.phraseCategories(in: lower) { ctx.cat[c, default: 0] += 1 }
        let language = tl > 0 && en > 0 && min(tl, en) * 3 >= max(tl, en) ? "Taglish (mixed)" : tl > en ? "Filipino" : en > 0 ? "English" : "Other / short"
        ctx.langCounts[language, default: 0] += 1
        if language == "English" {
            ctx.englishWords += words.count
            for w in words {
                if ["a", "an", "the"].contains(w) { ctx.englishArticles += 1 }
                if ["to", "of", "in", "for", "on", "with", "at", "by", "from", "about", "into", "over", "after", "under", "between", "through", "during", "before", "without", "within"].contains(w) { ctx.englishPrepositions += 1 }
            }
        }
        if styleKind {
            if text.contains("?") { ctx.questions += 1 }
            if text.contains("!") { ctx.exclaims += 1 }
            let letters = text.filter { $0.isLetter }
            if letters.count >= 4 && letters.allSatisfy({ $0.isUppercase }) { ctx.capsMessages += 1 }
            if let first = text.first(where: { $0.isLetter }), first.isLowercase { ctx.lowercaseStarts += 1 }
            if text.trimmingCharacters(in: .whitespaces).hasSuffix(".") { ctx.periodEnds += 1 }
        }
        let emojis = TextUtils.emojis(in: text)
        ctx.emojiTotal += emojis.count
        for e in emojis { ctx.emojiFreq[String(e), default: 0] += 1 }
        if text.contains("#") {
            for token in text.split(whereSeparator: { $0.isWhitespace }) where token.hasPrefix("#") && token.count > 2 {
                ctx.hashtagFreq[token.lowercased(), default: 0] += 1
            }
        }
        let s = Lexicon.sentiment(text)
        if s != 0 || words.count >= 3 {
            ctx.sentSum += s; ctx.sentSq += s * s; ctx.sentN += 1
            if s > 0.25 { ctx.posMsgs += 1 } else if s < -0.25 { ctx.negMsgs += 1 }
            if let ts {
                let mk = DateParsing.monthKey(ts)
                if var m = ctx.monthly[mk] { m.sentSum += s; m.sentN += 1; ctx.monthly[mk] = m }
                let y = ctx.year(ts)
                y.sentSum += s; y.sentN += 1
                ctx.moodWeekday[weekday].0 += s
                ctx.moodWeekday[weekday].1 += 1
            }
        }
        if let ts { ctx.year(ts).sent += kind == .message ? 1 : 0 }
        if kind != .aiChat || text.count < 400 {
            let ns = text as NSString
            if let m = AnalysisEngine.goalRegex.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 1_000))) {
                let sentence = ns.substring(with: m.range).trimmingCharacters(in: .whitespacesAndNewlines)
                if ctx.goalStatements.count >= 400 { ctx.goalStatements.removeFirst(100) }
                ctx.goalStatements.append(Evidence(text: sentence, source: nil, date: ts))
            }
        }
    }

    // MARK: Builders

    private func top(_ dict: [String: Int], _ n: Int, minCount: Int = 1) -> [NamedCount] {
        dict.filter { $0.value >= minCount }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(n).map { NamedCount(name: $0.key, count: $0.value) }
    }

    private func buildOverview(_ ctx: AnalysisContext) -> Overview {
        var o = Overview()
        o.totalItems = ctx.total
        o.sources = top(ctx.sourceCounts, 50)
        o.kinds = top(ctx.kindCounts, 50)
        o.firstDate = ctx.dataStart
        o.lastDate = ctx.dataEnd
        o.activeDays = ctx.dayCounts.count
        let days = ctx.dayCounts.keys.sorted()
        var best = 0, run = 0, prev = Int.min
        for d in days { run = (d == prev + 1) ? run + 1 : 1; best = max(best, run); prev = d }
        o.longestStreak = best
        o.monthly = ctx.monthly.map { TimePoint(key: $0.key, date: $0.value.date, count: $0.value.count, selfCount: $0.value.selfCount,
                                               sentiment: $0.value.sentN > 2 ? $0.value.sentSum / Double($0.value.sentN) : nil) }
            .sorted { $0.key < $1.key }
        o.heatmap = ctx.heat
        o.selfMessages = ctx.selfMessages
        o.receivedMessages = ctx.receivedMessages
        o.wordsWritten = ctx.words
        o.conversations = ctx.conversations.values.filter { $0.messageCount > 0 }.count
        o.topWords = top(ctx.wordFreq, 60, minCount: 2)
        o.topPhrases = top(ctx.bigramFreq, 30, minCount: 3)
        o.topEmojis = top(ctx.emojiFreq, 20)
        o.topHashtags = top(ctx.hashtagFreq, 20)
        o.topArtists = ctx.artists.sorted { $0.value > $1.value }.prefix(25).map { NamedCount(name: $0.key, count: max(1, Int(($0.value * 10).rounded()))) }
        o.topTracks = top(ctx.tracks, 25)
        o.topChannels = top(ctx.channels, 25)
        o.topSearches = top(ctx.searches, 30)
        o.topPlaces = top(ctx.places, 25)
        o.topCommunities = top(ctx.communities, 20)
        o.topTitles = top(ctx.titles, 25)
        if let busiest = ctx.dayCounts.max(by: { $0.value < $1.value }) {
            let date = Date(timeIntervalSince1970: Double(busiest.key) * 86_400 - Double(TimeZone.current.secondsFromGMT()))
            o.busiestDay = NamedCount(name: DateParsing.dayKey(date.timeIntervalSince1970 + 43_200), count: busiest.value)
        }
        o.averageSentiment = ctx.sentN > 0 ? ctx.sentSum / Double(ctx.sentN) : 0
        o.listeningHours = ctx.listenMs / 3_600_000
        o.watchCount = ctx.watchCount
        return o
    }

    private func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    private func buildPeople(_ ctx: AnalysisContext) -> [PersonStat] {
        let end = ctx.dataEnd ?? Date().timeIntervalSince1970
        let all = ctx.people.filter { $0.value.sent + $0.value.received >= 2 }
        let maxTotal = Double(all.values.map { $0.sent + $0.received }.max() ?? 1)
        var stats: [PersonStat] = all.map { key, p in
            let total = p.sent + p.received
            let volume = log(Double(total) + 1) / log(maxTotal + 1)
            let recency: Double = p.last.map { exp(-(end - $0) / (240 * 86_400)) } ?? 0
            let balance = total > 0 ? 1 - abs(Double(p.sent - p.received)) / Double(total) : 0
            let span: Double = (p.first != nil && p.last != nil) ? min(1, (p.last! - p.first!) / (730 * 86_400)) : 0
            let oneToOneBoost = p.oneToOne ? 1.0 : 0.55
            let closeness = 100 * oneToOneBoost * (0.45 * volume + 0.25 * recency + 0.15 * balance + 0.15 * span)
            let distinct = p.wordFreq.filter { $0.value >= 2 && (ctx.wordFreq[$0.key] ?? 0) <= $0.value * 8 }
                .sorted { $0.value > $1.value }.prefix(8).map { $0.key }
            let months = p.monthly.sorted { $0.key < $1.key }.suffix(36).map { NamedCount(name: $0.key, count: $0.value) }
            return PersonStat(id: key, name: p.displayName, sources: p.sources.sorted(), total: total, sent: p.sent, received: p.received,
                              first: p.first, last: p.last, initiatedBySelf: p.initiatedSelf, initiatedByThem: p.initiatedThem,
                              replyMinutesSelf: median(p.replySelf), replyMinutesThem: median(p.replyThem),
                              sentimentToThem: p.sentToN > 0 ? p.sentToSum / Double(p.sentToN) : 0,
                              sentimentFromThem: p.sentFromN > 0 ? p.sentFromSum / Double(p.sentFromN) : 0,
                              lateNightShare: total > 0 ? Double(p.lateNight) / Double(total) : 0,
                              topWords: Array(distinct), topEmojis: p.emojiFreq.sorted { $0.value > $1.value }.prefix(5).map { $0.key },
                              sharedInterests: p.interestHits.filter { $0.value >= 3 }.sorted { $0.value > $1.value }.prefix(4).compactMap { InterestTaxonomy.byId[$0.key]?.name },
                              closeness: (closeness * 10).rounded() / 10, tier: "", monthly: months, threadIds: Array(p.threads).sorted(),
                              isGroupOnly: !p.oneToOne)
        }
        stats.sort { $0.closeness > $1.closeness }
        for i in stats.indices {
            let p = stats[i]
            let recentlyActive = (p.last ?? 0) > end - 120 * 86_400
            if i < 5 && p.closeness >= 35 && recentlyActive { stats[i].tier = "Inner circle" }
            else if p.closeness >= 30 && recentlyActive { stats[i].tier = "Close" }
            else if !recentlyActive && p.total >= 50 { stats[i].tier = "Fading" }
            else if p.closeness >= 15 { stats[i].tier = "Regular" }
            else { stats[i].tier = "Acquaintance" }
        }
        return Array(stats.prefix(400))
    }

    private func buildLanguage(_ ctx: AnalysisContext) -> LanguageProfile {
        var l = LanguageProfile()
        let w = Double(max(1, ctx.words))
        let m = Double(max(1, ctx.styleMessages))
        l.words = ctx.words
        l.messages = ctx.styleMessages
        l.uniqueWords = ctx.vocab.count
        let sample = ctx.ttrSample.prefix(3_000)
        l.vocabularyRichness = sample.count >= 300 ? Double(Set(sample).count) / Double(sample.count) : 0
        l.averageWords = ctx.styleMessages > 0 ? w / m : 0
        l.averageWordLength = ctx.words > 0 ? Double(ctx.wordLengthSum) / w : 0
        l.longWordShare = ctx.words > 0 ? Double(ctx.longWords) / w : 0
        for c in Lexicon.Category.allCases { l.categoryRates[c.rawValue] = 100 * Double(ctx.cat[c] ?? 0) / w }
        if ctx.englishWords >= 200 {
            l.categoryRates["article"] = 100 * Double(ctx.englishArticles) / Double(ctx.englishWords)
            l.categoryRates["preposition"] = 100 * Double(ctx.englishPrepositions) / Double(ctx.englishWords)
        }
        l.questionRate = Double(ctx.questions) / m
        l.exclamationRate = Double(ctx.exclaims) / m
        l.emojiRate = Double(ctx.emojiTotal) / m
        l.capsRate = Double(ctx.capsMessages) / m
        l.lowercaseStartRate = Double(ctx.lowercaseStarts) / m
        l.endsWithPeriodRate = Double(ctx.periodEnds) / m
        l.laughRate = Double(ctx.laughs) / m
        l.languages = top(ctx.langCounts, 5)
        if ctx.sentN > 0 {
            l.sentimentMean = ctx.sentSum / Double(ctx.sentN)
            l.sentimentSD = sqrt(max(0, ctx.sentSq / Double(ctx.sentN) - l.sentimentMean * l.sentimentMean))
            l.positiveShare = Double(ctx.posMsgs) / Double(ctx.sentN)
            l.negativeShare = Double(ctx.negMsgs) / Double(ctx.sentN)
        }
        let r = l.categoryRates
        func v(_ k: String) -> Double { r[k] ?? 0 }
        // Pennebaker-style summary indices, re-centred for conversational text (50 = typical).
        let analytic = (v("article") + v("preposition")) - (v("i") + v("you") + v("they") + v("negation") + v("tentative") * 0.5)
        l.analyticIndex = Stats.clamp(50 + analytic * 3.2, 1, 99)
        l.cloutIndex = Stats.clamp(50 + (v("we") + v("you") * 0.6 + v("social") * 0.15 - v("i") * 0.8 - v("tentative") * 0.5) * 6, 1, 99)
        l.authenticityIndex = Stats.clamp(50 + (v("i") * 0.8 + v("insight") * 0.6 + v("feel") * 0.6 - v("certainty") * 0.4 - v("they") * 0.4) * 5, 1, 99)
        l.toneIndex = Stats.clamp(50 + 50 * tanh((v("posemo") - v("negemo") - 2.5) / 3.5), 1, 99)
        l.emotions = ["Joy": v("posemo"), "Love": v("love"), "Sadness": v("sadness"), "Anger": v("anger"), "Fear": v("fear") + v("anxiety"), "Surprise": v("surprise")]
        l.timeFocus = ["Past": v("past"), "Future": v("future"), "Present": max(0, v("time") - v("past") * 0.3)]
        l.moodByWeekday = ctx.moodWeekday.map { $0.1 > 0 ? $0.0 / Double($0.1) : 0 }
        return l
    }

    private func buildRhythm(_ ctx: AnalysisContext) -> RhythmProfile {
        var r = RhythmProfile()
        let total = Double(max(1, ctx.selfHourly.reduce(0, +)))
        r.hourly = ctx.selfHourly.map { Double($0) / total }
        let wtotal = Double(max(1, ctx.selfWeekday.reduce(0, +)))
        r.weekday = ctx.selfWeekday.map { Double($0) / wtotal }
        let smoothed = (0..<24).map { h in Double(ctx.selfHourly[(h + 23) % 24]) * 0.5 + Double(ctx.selfHourly[h]) + Double(ctx.selfHourly[(h + 1) % 24]) * 0.5 }
        r.peakHour = smoothed.enumerated().max { $0.element < $1.element }?.offset ?? 12
        r.lateNightShare = Double(ctx.selfHourly[0..<5].reduce(0, +)) / total
        r.weekendShare = (r.weekday[0] + r.weekday[6])
        // Circular mean of activity hour → chronotype
        var sx = 0.0, sy = 0.0
        for (h, c) in ctx.selfHourly.enumerated() {
            let a = Double(h) / 24 * 2 * Double.pi
            sx += cos(a) * Double(c); sy += sin(a) * Double(c)
        }
        var meanHour = atan2(sy, sx) / (2 * Double.pi) * 24
        if meanHour < 0 { meanHour += 24 }
        let morning = r.hourly[5..<10].reduce(0, +)
        if total < 30 { r.chronotype = "Not enough data" }
        else if r.lateNightShare > 0.16 || meanHour >= 22 || meanHour < 4 || r.peakHour < 4 { r.chronotype = "Night owl" }
        else if morning > 0.25 || (meanHour >= 5 && meanHour < 12) { r.chronotype = "Early bird" }
        else if meanHour >= 12 && meanHour < 17.5 { r.chronotype = "Daytime person" }
        else { r.chronotype = "Evening person" }
        // Regularity: how similar each week's activity profile is to the average (0…1)
        let days = ctx.selfDayCounts.keys.sorted()
        if let first = days.first, let last = days.last, last > first {
            let weeks = Double(last - first + 1) / 7
            r.activeDaysPerWeek = min(7, Double(days.count) / max(1, weeks))
            let counts = (first...last).map { Double(ctx.selfDayCounts[$0] ?? 0) }
            let mean = counts.reduce(0, +) / Double(counts.count)
            let sd = sqrt(counts.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(counts.count))
            let cv = mean > 0 ? sd / mean : 3
            r.regularity = Stats.clamp(1 / (1 + cv) * (r.activeDaysPerWeek / 7 * 0.5 + 0.5), 0, 1)
        }
        if ctx.sleepDays > 3 { r.averageSleepHours = ctx.sleepSum / Double(ctx.sleepDays) }
        if ctx.stepsDays > 3 { r.averageSteps = ctx.stepsSum / Double(ctx.stepsDays) }
        if let s = ctx.dataStart, let e = ctx.dataEnd, e > s {
            let months = max(1, (e - s) / (30 * 86_400))
            if ctx.workouts > 0 { r.workoutsPerMonth = Double(ctx.workouts) / months }
            if ctx.planningCount > 0 { r.planningItemsPerMonth = Double(ctx.planningCount) / months }
        }
        return r
    }

    private func buildInterests(_ ctx: AnalysisContext) -> InterestProfile {
        var p = InterestProfile()
        let maxRaw = ctx.interest.values.map { $0.raw }.max() ?? 1
        // Trend = change in *share of attention* (last 6 months vs before), so it's independent of how
        // many years of history an export covers and of overall activity going up or down.
        let totalRecent = ctx.interest.values.reduce(0) { $0 + $1.recent }
        let totalOlder = ctx.interest.values.reduce(0) { $0 + $1.older }
        var scores: [InterestScore] = []
        for (id, acc) in ctx.interest {
            guard let cat = InterestTaxonomy.byId[id], acc.signals >= 2 else { continue }
            let score = 100 * log(acc.raw + 1) / log(maxRaw + 1)
            var trend = 0.0
            if totalRecent > 0, totalOlder > 0 {
                let recentShare = acc.recent / totalRecent, olderShare = acc.older / totalOlder
                if recentShare + olderShare > 0 { trend = (recentShare - olderShare) / (recentShare + olderShare) }
            }
            scores.append(InterestScore(id: id, name: cat.name, symbol: cat.symbol, score: (score * 10).rounded() / 10, raw: acc.raw,
                                        signals: acc.signals, sources: acc.sources.sorted(), trend: trend,
                                        evidence: acc.evidence.sorted { $0.0 > $1.0 }.prefix(6).map { $0.1 },
                                        entities: top(acc.entities, 8), domain: cat.domain.rawValue, firstSeen: acc.first, lastSeen: acc.last))
        }
        p.categories = scores.sorted { $0.raw > $1.raw }
        let total = p.categories.map { $0.raw }.reduce(0, +)
        if total > 0, p.categories.count > 1 {
            let h = -p.categories.map { $0.raw / total }.map { $0 * log($0) }.reduce(0, +)
            p.diversity = h / log(Double(InterestTaxonomy.categories.count))
        }
        p.platformTopics = top(ctx.platformTopics, 40)
        var ents: [String: Int] = [:]
        for (k, v) in ctx.channels { ents[k, default: 0] += v }
        for (k, v) in ctx.artists { ents[k, default: 0] += max(1, Int(v * 4)) }
        for (k, v) in ctx.communities { ents[k, default: 0] += v }
        for (k, v) in ctx.hashtagFreq { ents[k, default: 0] += v }
        p.entities = top(ents, 60, minCount: 2)
        return p
    }
}

enum Stats {
    static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, x)) }
    /// Standard normal CDF.
    static func phi(_ z: Double) -> Double { 0.5 * (1 + erf(z / sqrt(2))) }
    static func z(_ x: Double, mean: Double, sd: Double) -> Double { clamp((x - mean) / sd, -3, 3) }
}
