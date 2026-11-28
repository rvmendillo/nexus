import Foundation

enum LifeModel {
    static func build(ctx: AnalysisContext, analysis: VaultAnalysis) -> LifeAnalysis {
        var life = LifeAnalysis()
        let interests = analysis.interests
        let p = analysis.personality
        let lang = analysis.language
        let rhythm = analysis.rhythm
        let people = analysis.people
        func trait(_ id: String) -> Double { p.traits.first { $0.id == id }?.score ?? 50 }

        // MARK: Life wheel (attention by domain)
        var attention: [LifeDomain: Double] = [:]
        var signals: [LifeDomain: Int] = [:]
        var trend: [LifeDomain: Double] = [:]
        for c in interests.categories {
            guard let d = LifeDomain(rawValue: c.domain) else { continue }
            attention[d, default: 0] += c.raw
            signals[d, default: 0] += c.signals
            trend[d, default: 0] += c.trend * c.raw
        }
        let r = lang.categoryRates
        let words = Double(max(1, lang.words))
        attention[.relationships, default: 0] += Double(ctx.selfMessages + ctx.receivedMessages) * 0.05 + (r["social"] ?? 0) * words / 400
        attention[.family, default: 0] += (r["family"] ?? 0) * words / 100
        attention[.career, default: 0] += (r["work"] ?? 0) * words / 150
        attention[.learning, default: 0] += Double(ctx.kindCounts["aiChat"] ?? 0) * 0.3 + Double(ctx.kindCounts["read"] ?? 0)
        attention[.health, default: 0] += Double(ctx.workouts) * 2 + Double(ctx.stepsDays) * 0.2 + (r["health"] ?? 0) * words / 200
        attention[.finances, default: 0] += (r["money"] ?? 0) * words / 200 + Double(ctx.kindCounts["purchase"] ?? 0) * 0.5
        attention[.meaning, default: 0] += (r["religion"] ?? 0) * words / 100 + Double(ctx.journalCount) * 2
        attention[.home, default: 0] += (r["home"] ?? 0) * words / 200
        let maxA = max(1, attention.values.max() ?? 1)
        life.wheel = LifeDomain.allCases.map { d in
            let a = attention[d] ?? 0
            let score = a > 0 ? 100 * log(a + 1) / log(maxA + 1) : 0
            let t = (attention[d] ?? 0) > 0 ? (trend[d] ?? 0) / max(1, attention[d] ?? 1) : 0
            return DomainScore(id: d.rawValue, name: d.title, symbol: d.symbol, attention: (score * 10).rounded() / 10,
                               sentiment: domainSentiment(d, lang: lang), trend: Stats.clamp(t, -1, 1), signals: signals[d] ?? 0)
        }

        // MARK: Chapters
        life.chapters = chapters(ctx: ctx, analysis: analysis)
        if let last = life.chapters.last { life.currentChapter = last.title }

        // MARK: Strengths
        var strengths: [Finding] = []
        let active = people.filter { $0.total >= 20 }
        if active.count >= 12 || trait("extraversion") >= 65 {
            strengths.append(Finding(title: "Social connector", detail: "You keep \(active.count) active relationships going and show up across many conversations. People are a real source of energy for you.",
                                     evidence: ["\(active.count) people with 20+ messages", "\(ctx.selfMessages.formatted()) messages sent"], confidence: 0.75, symbol: "person.3.fill"))
        }
        if let best = people.first, best.total >= 300, let f = best.first, let l = best.last, l - f > 365 * 86_400 {
            let years = (l - f) / (365 * 86_400)
            strengths.append(Finding(title: "Deep, lasting bonds", detail: String(format: "You've sustained a close connection with %@ for %.1f years (%@ messages). Long-running relationships like this are a strong predictor of wellbeing.", best.name, years, best.total.formatted()),
                                     evidence: ["\(best.name): \(best.total) messages"], confidence: 0.8, symbol: "heart.circle.fill"))
        }
        let learningIds: Set<String> = ["education", "science", "ai", "books", "psychology", "programming", "languages", "tech"]
        let learningCats = interests.categories.prefix(8).filter { learningIds.contains($0.id) }
        if learningCats.count >= 2 || trait("openness") >= 65 {
            strengths.append(Finding(title: "Curious learner", detail: "Learning-oriented topics (\(learningCats.map { $0.name }.joined(separator: ", "))) rank high in your attention, suggesting you actively build knowledge.",
                                     evidence: learningCats.map { "\($0.name): \($0.signals) signals" }, confidence: 0.7, symbol: "graduationcap.fill"))
        }
        if rhythm.regularity >= 0.6 || trait("conscientiousness") >= 65 {
            strengths.append(Finding(title: "Consistent & dependable", detail: String(format: "Your activity follows a steady rhythm (regularity %.0f%%, active %.1f days a week) — a sign of reliable habits.", rhythm.regularity * 100, rhythm.activeDaysPerWeek),
                                     evidence: [String(format: "Regularity %.0f%%", rhythm.regularity * 100)], confidence: 0.6, symbol: "calendar.badge.checkmark"))
        }
        if (r["gratitude"] ?? 0) + (r["polite"] ?? 0) > 1.2 || trait("agreeableness") >= 68 {
            strengths.append(Finding(title: "Warm & appreciative communicator", detail: String(format: "You use gratitude and courtesy words often (%.1f per 100 words) and keep a positive tone with people.", (r["gratitude"] ?? 0) + (r["polite"] ?? 0)),
                                     evidence: ["Tone index \(Int(lang.toneIndex))/100"], confidence: 0.65, symbol: "hands.sparkles.fill"))
        }
        let creative = interests.categories.prefix(8).filter { ["art", "photography", "writing", "music"].contains($0.id) }
        if !creative.isEmpty && trait("openness") >= 55 {
            strengths.append(Finding(title: "Creative streak", detail: "Creative interests (\(creative.map { $0.name }.joined(separator: ", "))) are a consistent thread in your data.",
                                     evidence: creative.map { "\($0.name) score \(Int($0.score))" }, confidence: 0.6, symbol: "paintpalette.fill"))
        }
        if let w = rhythm.workoutsPerMonth, w >= 6 {
            strengths.append(Finding(title: "Physically active", detail: String(format: "You log about %.0f workouts a month — strong support for energy and mood.", w), evidence: ["\(ctx.workouts) workouts"], confidence: 0.8, symbol: "figure.run"))
        } else if let s = rhythm.averageSteps, s >= 8_000 {
            strengths.append(Finding(title: "Active daily movement", detail: String(format: "You average %.0f steps a day.", s), evidence: ["\(ctx.stepsDays) days of step data"], confidence: 0.8, symbol: "figure.walk"))
        }
        if trait("neuroticism") <= 38 && lang.sentimentSD < 0.35 && lang.words > 1_000 {
            strengths.append(Finding(title: "Emotionally steady", detail: "Your language shows relatively few stress words and small mood swings — you tend to stay level.", evidence: [String(format: "Mood variability %.2f", lang.sentimentSD)], confidence: 0.55, symbol: "leaf.fill"))
        }
        let replyTimes = people.prefix(10).compactMap { $0.replyMinutesSelf }
        if !replyTimes.isEmpty, replyTimes.sorted()[replyTimes.count / 2] < 8 {
            strengths.append(Finding(title: "Highly responsive", detail: String(format: "Your median reply to close contacts is about %.0f minutes — people can count on you.", replyTimes.sorted()[replyTimes.count / 2]), evidence: [], confidence: 0.6, symbol: "bolt.fill"))
        }
        let langs = lang.languages.map { $0.name }
        if langs.contains("Taglish (mixed)") || (langs.contains("Filipino") && langs.contains("English")) {
            strengths.append(Finding(title: "Bilingual communicator", detail: "You move easily between English and Filipino — code-switching is linked with social flexibility and nuance.", evidence: lang.languages.prefix(3).map { "\($0.name): \($0.count) messages" }, confidence: 0.7, symbol: "character.bubble.fill"))
        }
        life.strengths = strengths

        // MARK: Growth areas
        var growth: [Finding] = []
        if rhythm.lateNightShare >= 0.18 {
            growth.append(Finding(title: "Late-night screen time", detail: String(format: "%.0f%% of your activity happens between midnight and 5am. Shifting some of it earlier is one of the easiest wins for sleep, mood and focus.", rhythm.lateNightShare * 100),
                                  evidence: ["Peak hour: \(rhythm.peakHour):00"], confidence: 0.75, symbol: "moon.zzz.fill"))
        }
        if (r["negemo"] ?? 0) > 2.6 || (r["anxiety"] ?? 0) > 0.6 {
            growth.append(Finding(title: "Stress shows up in your words", detail: String(format: "Negative-emotion words appear at %.1f per 100 (typical ≈1.6). Noticing the triggers — people, times or topics — can help.", r["negemo"] ?? 0),
                                  evidence: [String(format: "Anxiety words %.2f per 100", r["anxiety"] ?? 0)], confidence: 0.55, symbol: "waveform.path.ecg"))
        }
        let totalMsgs = Double(max(1, people.map { $0.total }.reduce(0, +)))
        let top3 = Double(people.prefix(3).map { $0.total }.reduce(0, +)) / totalMsgs
        if people.count >= 5 && top3 > 0.7 {
            growth.append(Finding(title: "Concentrated social circle", detail: String(format: "%.0f%% of your conversations involve just 3 people. Close bonds are great; a few more regular connections add resilience.", top3 * 100),
                                  evidence: people.prefix(3).map { $0.name }, confidence: 0.65, symbol: "circle.hexagongrid.fill"))
        }
        let init_ = people.reduce((0, 0)) { ($0.0 + $1.initiatedBySelf, $0.1 + $1.initiatedByThem) }
        if init_.0 + init_.1 >= 30, Double(init_.0) / Double(init_.0 + init_.1) < 0.32 {
            growth.append(Finding(title: "Mostly waiting to be reached", detail: String(format: "Others start %.0f%% of your conversations. Reaching out first a bit more often strengthens relationships.", 100 * Double(init_.1) / Double(init_.0 + init_.1)),
                                  evidence: [], confidence: 0.6, symbol: "arrow.uturn.left.circle"))
        }
        let consumptionShare = Double(ctx.consumptionCount) / Double(max(1, ctx.consumptionCount + ctx.expressiveCount))
        if ctx.consumptionCount > 500 && consumptionShare > 0.85 {
            growth.append(Finding(title: "Consuming more than creating", detail: String(format: "%.0f%% of your activity is scrolling, watching, liking or listening. Turning a favourite interest into something you make could be rewarding.", consumptionShare * 100),
                                  evidence: ["\(ctx.consumptionCount.formatted()) consumption records"], confidence: 0.6, symbol: "play.rectangle.on.rectangle"))
        }
        if let steps = rhythm.averageSteps, steps < 5_000 {
            growth.append(Finding(title: "Low daily movement", detail: String(format: "Average %.0f steps/day. Adding a 15-minute walk is a small change with outsized benefits.", steps), evidence: [], confidence: 0.75, symbol: "figure.walk"))
        }
        if let sleep = rhythm.averageSleepHours, sleep < 6.5 {
            growth.append(Finding(title: "Short sleep", detail: String(format: "You average %.1f hours of sleep. Most adults do best with 7–9.", sleep), evidence: [], confidence: 0.75, symbol: "bed.double.fill"))
        }
        if ctx.savesCount > 100 && ctx.savesCount > ctx.kindCounts["read", default: 0] * 5 {
            growth.append(Finding(title: "Saved for later… often never", detail: "You save far more than you revisit (\(ctx.savesCount.formatted()) saves). A weekly 15-minute 'saved items' review turns inspiration into action.", evidence: [], confidence: 0.5, symbol: "bookmark.slash.fill"))
        }
        if (r["swear"] ?? 0) > 1.0 || (r["anger"] ?? 0) > 1.0 {
            growth.append(Finding(title: "Frustration in conversations", detail: "Anger and swearing appear more than usual. It may reflect banter — or recurring frustrations worth addressing.", evidence: [String(format: "Swear %.1f, anger %.1f per 100 words", r["swear"] ?? 0, r["anger"] ?? 0)], confidence: 0.45, symbol: "flame.fill"))
        }
        if interests.diversity > 0.85 && interests.categories.count > 15 {
            growth.append(Finding(title: "Attention spread thin", detail: "Your interests span many areas with no clear centre of gravity. Choosing one or two to go deep on could make progress more satisfying.", evidence: [], confidence: 0.4, symbol: "scope"))
        }
        life.growthAreas = growth

        // MARK: Goals
        var goals: [Finding] = []
        var seen = Set<String>()
        for g in ctx.goalStatements.reversed() where goals.count < 12 {
            let key = String(TextUtils.words(g.text).prefix(6).joined(separator: " "))
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let lower = g.text.lowercased()
            let matched = InterestTaxonomy.match(words: TextUtils.words(lower), lowerText: lower)
            let area = matched.compactMap { InterestTaxonomy.byId[$0]?.domain.title }.first ?? "Personal"
            let when = g.date.map { DateParsing.monthKey($0) } ?? ""
            goals.append(Finding(title: TextUtils.truncate(g.text.prefix(1).uppercased() + g.text.dropFirst(), 110), detail: "\(area)\(when.isEmpty ? "" : " · said in \(when)")", evidence: [], confidence: 0.5, symbol: "flag.fill"))
        }
        life.goals = goals

        // MARK: Directions
        life.directions = directions(analysis: analysis, ctx: ctx, growth: growth)

        // MARK: Risks / blind spots
        var risks: [Finding] = []
        if let fading = people.first(where: { $0.tier == "Fading" && $0.total >= 200 }) {
            risks.append(Finding(title: "A once-close tie is fading", detail: "You exchanged \(fading.total.formatted()) messages with \(fading.name), but it's been quiet lately. If that matters to you, a short check-in can revive it.", evidence: [], confidence: 0.6, symbol: "person.fill.questionmark"))
        }
        if rhythm.lateNightShare > 0.25 && (r["negemo"] ?? 0) > 2.0 {
            risks.append(Finding(title: "Late nights + low mood", detail: "Late-night activity and negative-emotion words rise together in your data. These often reinforce each other.", evidence: [], confidence: 0.45, symbol: "exclamationmark.triangle.fill"))
        }
        life.risks = risks

        // MARK: Recent changes (last 90 days vs the year before)
        life.recentChanges = recentChanges(analysis: analysis, ctx: ctx)
        life.lifeSummary = summarize(analysis: analysis, life: life)
        return life
    }

    static func domainSentiment(_ d: LifeDomain, lang: LanguageProfile) -> Double {
        let r = lang.categoryRates
        switch d {
        case .relationships: return Stats.clamp(((r["posemo"] ?? 0) - (r["negemo"] ?? 0)) / 6, -1, 1)
        case .health: return Stats.clamp(-(r["anxiety"] ?? 0) / 2, -1, 1)
        case .career: return Stats.clamp(((r["achievement"] ?? 0) - (r["negemo"] ?? 0) * 0.5) / 3, -1, 1)
        default: return Stats.clamp(lang.sentimentMean * 2, -1, 1)
        }
    }

    // MARK: Chapters via change-points in monthly activity mix

    static func chapters(ctx: AnalysisContext, analysis: VaultAnalysis) -> [LifeChapter] {
        let months = analysis.overview.monthly.filter { $0.count > 0 }
        guard months.count >= 3 else {
            guard let first = months.first, let last = months.last else { return [] }
            return [makeChapter(start: first.date, end: last.date, analysis: analysis, ctx: ctx, index: 0)]
        }
        // Feature vector per month: log volume, self share, sentiment, people mix (top 8), interest mix by year.
        let topPeople = analysis.people.prefix(8)
        let monthKeys = months.map { $0.key }
        var vectors: [[Double]] = []
        for m in months {
            var v: [Double] = [log(Double(m.count) + 1) / 10, Double(m.selfCount) / Double(max(1, m.count)), (m.sentiment ?? 0)]
            for p in topPeople {
                let c = Double(p.monthly.first { $0.name == m.key }?.count ?? 0)
                v.append(c / Double(max(1, m.count)))
            }
            vectors.append(v)
        }
        func dist(_ a: [Double], _ b: [Double]) -> Double {
            var s = 0.0
            for i in 0..<min(a.count, b.count) { s += (a[i] - b[i]) * (a[i] - b[i]) }
            return sqrt(s)
        }
        var scores: [(Int, Double)] = []
        for i in 3..<max(3, vectors.count) {
            let prev = (i - 3..<i).map { vectors[$0] }
            let avg = (0..<vectors[i].count).map { k in prev.map { $0[k] }.reduce(0, +) / 3 }
            let next = (i..<min(vectors.count, i + 2)).map { vectors[$0] }
            let navg = (0..<vectors[i].count).map { k in next.map { $0[k] }.reduce(0, +) / Double(next.count) }
            scores.append((i, dist(avg, navg)))
        }
        let mean = scores.map { $0.1 }.reduce(0, +) / Double(max(1, scores.count))
        let sd = sqrt(scores.map { ($0.1 - mean) * ($0.1 - mean) }.reduce(0, +) / Double(max(1, scores.count)))
        var cuts: [Int] = []
        for (i, s) in scores.sorted(by: { $0.1 > $1.1 }) where s > mean + 0.6 * sd {
            if cuts.allSatisfy({ abs($0 - i) >= 4 }) && i >= 3 && i <= vectors.count - 2 { cuts.append(i) }
            if cuts.count >= 6 { break }
        }
        // Long histories without clear breaks get yearly chapters.
        if cuts.isEmpty && months.count > 18 {
            var lastYear = monthKeys.first!.prefix(4)
            for (i, k) in monthKeys.enumerated() where k.prefix(4) != lastYear { cuts.append(i); lastYear = k.prefix(4) }
            cuts = Array(cuts.suffix(6))
        }
        cuts.sort()
        var bounds = [0] + cuts + [months.count]
        var seenBounds = Set<Int>()
        bounds = bounds.filter { seenBounds.insert($0).inserted }
        var chapters: [LifeChapter] = []
        for i in 0..<(bounds.count - 1) {
            let s = months[bounds[i]].date
            let e = months[max(bounds[i], bounds[i + 1] - 1)].date + 31 * 86_400
            chapters.append(makeChapter(start: s, end: e, analysis: analysis, ctx: ctx, index: i))
        }
        return chapters
    }

    static func makeChapter(start: Double, end: Double, analysis: VaultAnalysis, ctx: AnalysisContext, index: Int) -> LifeChapter {
        let startKey = DateParsing.monthKey(start), endKey = DateParsing.monthKey(end - 86_400)
        let monthsIn = analysis.overview.monthly.filter { $0.key >= startKey && $0.key <= endKey }
        let activity = monthsIn.map { $0.count }.reduce(0, +)
        let sentiments = monthsIn.compactMap { $0.sentiment }
        let mood = sentiments.isEmpty ? 0 : sentiments.reduce(0, +) / Double(sentiments.count)
        var peopleCounts: [(String, Int)] = []
        for p in analysis.people.prefix(60) {
            let c = p.monthly.filter { $0.name >= startKey && $0.name <= endKey }.map { $0.count }.reduce(0, +)
            if c > 0 { peopleCounts.append((p.name, c)) }
        }
        let people = peopleCounts.sorted { $0.1 > $1.1 }.prefix(3).map { $0.0 }
        let startYear = Calendar.current.component(.year, from: Date(timeIntervalSince1970: start))
        let endYear = Calendar.current.component(.year, from: Date(timeIntervalSince1970: end - 86_400))
        var interestScores: [String: Double] = [:]
        for y in startYear...max(startYear, endYear) { for (k, v) in ctx.years[y]?.interests ?? [:] { interestScores[k, default: 0] += v } }
        let interests = interestScores.sorted { $0.value > $1.value }.prefix(3).compactMap { InterestTaxonomy.byId[$0.key]?.name }
        let span = startYear == endYear ? "\(startYear)" : "\(startYear)–\(endYear)"
        let moodWord = mood > 0.15 ? "bright" : mood < -0.05 ? "challenging" : "steady"
        let theme: String
        if let i = interests.first, let p = people.first { theme = "\(i) & \(p.split(separator: " ").first.map(String.init) ?? p)" }
        else if let i = interests.first { theme = i }
        else if let p = people.first { theme = "Time with \(p)" }
        else { theme = "A new chapter" }
        let title = "\(span) · \(theme)"
        var summary = "A \(moodWord) period with \(activity.formatted()) recorded moments"
        if !people.isEmpty { summary += ", centred on \(people.joined(separator: ", "))" }
        if !interests.isEmpty { summary += ", and a focus on \(interests.joined(separator: ", ").lowercased())" }
        summary += "."
        return LifeChapter(id: "chapter-\(index)-\(startKey)", title: title, start: start, end: end, summary: summary, people: people,
                           interests: interests, sources: [], mood: mood, activity: activity, highlights: [])
    }

    // MARK: Directions

    static func directions(analysis: VaultAnalysis, ctx: AnalysisContext, growth: [Finding]) -> [Direction] {
        var out: [Direction] = []
        let code = analysis.personality.hollandCode
        let top = analysis.interests.categories.prefix(6).map { $0.name }
        let careerMap: [(String, String, String, [String])] = [
            ("IA", "Creative technology", "Your profile combines analytical curiosity with creative interests — a fit for UX engineering, data visualization, product design or creative coding.", ["Build one small project that mixes code and design", "Share it publicly (GitHub, Behance, LinkedIn)", "Find 2 people doing this work and ask how they started"]),
            ("IR", "Engineering & building", "You lean investigative and hands-on — engineering, development and technical problem-solving suit how you think.", ["Pick a technical skill to deepen for 8 weeks", "Ship a tangible project", "Document what you learn"]),
            ("IE", "Tech leadership & product", "Curiosity plus enterprising energy points toward product management, technical leadership or founding.", ["Lead a small initiative end-to-end", "Practice writing one-page proposals", "Learn the basics of product discovery"]),
            ("IS", "Teaching, research or health science", "You mix curiosity with care for people — education, research, or health-related science could be meaningful.", ["Explain something you know to someone weekly", "Explore a course in a field you admire", "Volunteer your skills once a month"]),
            ("AS", "Content, education & community creation", "Creative and people-oriented — creating content that teaches or connects others fits you.", ["Start a weekly creative output habit", "Choose one platform and post consistently", "Collaborate with a friend on a project"]),
            ("AE", "Brand, marketing or entrepreneurship", "Creativity plus initiative suits brand building, marketing, or starting something of your own.", ["Validate one small idea with 10 people", "Learn basic marketing analytics", "Set a 30-day launch goal"]),
            ("SE", "People leadership & community building", "You're energized by people and influence — leading teams, organizing communities or sales/partnerships suit you.", ["Organize one gathering this month", "Mentor someone", "Practice structured feedback conversations"]),
            ("EC", "Operations & business management", "You like getting things moving and keeping them organized — operations, project or business management fit.", ["Run a personal project with a simple tracker", "Learn spreadsheet modelling", "Take ownership of a recurring process"]),
            ("RC", "Technical operations & skilled trades", "Practical and organized — technical operations, systems or skilled craft work align with your strengths.", ["Pick a certification to pursue", "Build a routine around practice", "Find a mentor in the field"])
        ]
        let letters = Array(code)
        if letters.count >= 2 {
            let pair = Set([letters[0], letters[1]].map(String.init))
            if let m = careerMap.first(where: { Set($0.0.map(String.init)) == pair }) {
                out.append(Direction(title: m.1, why: m.2 + " (Holland code \(code); top interests: \(top.prefix(3).joined(separator: ", "))).", steps: m.3, fit: 0.7, domain: LifeDomain.career.title))
            }
        }
        if let learn = analysis.interests.categories.first(where: { ["ai", "programming", "science", "psychology", "languages", "business", "finance"].contains($0.id) && $0.trend > 0 }) {
            out.append(Direction(title: "Go deeper in \(learn.name)", why: "\(learn.name) is rising in your recent attention (\(learn.signals) signals). Turning momentum into structured learning compounds quickly.", steps: ["Choose one course or book and finish it", "Set a weekly 3-hour learning block", "Create something that uses what you learn"], fit: 0.65, domain: LifeDomain.learning.title))
        }
        if let fading = analysis.people.first(where: { $0.tier == "Fading" && $0.total >= 100 }) {
            out.append(Direction(title: "Reconnect with people who mattered", why: "Some important connections (like \(fading.name)) have gone quiet. Relationships are the strongest long-term driver of wellbeing.", steps: ["Send one 'thinking of you' message this week", "Schedule a call or meet-up", "Keep a short list of people to check in with monthly"], fit: 0.6, domain: LifeDomain.relationships.title))
        }
        if growth.contains(where: { $0.title.contains("Late-night") || $0.title.contains("sleep") || $0.title.contains("Short sleep") }) {
            out.append(Direction(title: "Protect your sleep window", why: "Late-night activity is one of the clearest patterns in your data. Better sleep improves mood, focus and willpower across every other goal.", steps: ["Set a phone-down time 30 min before bed", "Move late chats earlier in the evening", "Track how you feel for two weeks"], fit: 0.7, domain: LifeDomain.health.title))
        }
        if analysis.interests.categories.contains(where: { ["fitness", "basketball", "sports"].contains($0.id) }) && (analysis.rhythm.workoutsPerMonth ?? 0) < 6 {
            out.append(Direction(title: "Turn sports interest into a routine", why: "You follow sports and fitness closely, but your activity data shows fewer workouts than your interest suggests.", steps: ["Pick two fixed weekly sessions", "Play with friends to stay consistent", "Log workouts so NEXUS can track progress"], fit: 0.55, domain: LifeDomain.health.title))
        }
        if let creative = analysis.interests.categories.first(where: { ["photography", "art", "writing", "music"].contains($0.id) }) {
            out.append(Direction(title: "Create, don't just collect, \(creative.name.lowercased())", why: "\(creative.name) appears repeatedly in what you save and watch. Making your own work builds skill and confidence.", steps: ["Make one small piece each week", "Share it with one person for feedback", "Collect your best work in one place"], fit: 0.55, domain: LifeDomain.creativity.title))
        }
        if analysis.interests.categories.contains(where: { $0.id == "finance" }) {
            out.append(Direction(title: "Build a simple money system", why: "Money topics come up in your searches and conversations. A simple system reduces stress and frees attention.", steps: ["Automate a fixed % to savings on payday", "Track spending categories for one month", "Learn one investing basic per week"], fit: 0.5, domain: LifeDomain.finances.title))
        }
        if out.isEmpty {
            out.append(Direction(title: "Add more of your story", why: "NEXUS gives sharper direction with more data. Message exports where you're the sender are the most informative.", steps: ["Import Instagram/Facebook/Messenger JSON exports", "Connect Calendar and Reminders", "Take the 2-minute personality questionnaire"], fit: 0.4, domain: "Getting started"))
        }
        return out.sorted { $0.fit > $1.fit }
    }

    static func recentChanges(analysis: VaultAnalysis, ctx: AnalysisContext) -> [Finding] {
        guard let end = ctx.dataEnd else { return [] }
        var out: [Finding] = []
        let recentStart = end - 90 * 86_400
        let prevStart = end - 455 * 86_400
        let monthly = analysis.overview.monthly
        let recent = monthly.filter { $0.date >= recentStart }
        let prev = monthly.filter { $0.date >= prevStart && $0.date < recentStart }
        if !recent.isEmpty && prev.count >= 3 {
            let r = Double(recent.map { $0.count }.reduce(0, +)) / Double(recent.count)
            let p = Double(prev.map { $0.count }.reduce(0, +)) / Double(prev.count)
            if p > 0 {
                let change = (r - p) / p
                if abs(change) > 0.25 {
                    out.append(Finding(title: change > 0 ? "More active lately" : "Quieter lately", detail: String(format: "Your recent monthly activity is %@%.0f%% compared with the previous year.", change > 0 ? "+" : "", change * 100), evidence: [], confidence: 0.7, symbol: change > 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill"))
                }
            }
            let rs = recent.compactMap { $0.sentiment }, ps = prev.compactMap { $0.sentiment }
            if rs.count >= 2 && ps.count >= 3 {
                let d = rs.reduce(0, +) / Double(rs.count) - ps.reduce(0, +) / Double(ps.count)
                if abs(d) > 0.06 {
                    out.append(Finding(title: d > 0 ? "Your tone has brightened" : "Your tone has dipped", detail: "The emotional tone of your messages has shifted \(d > 0 ? "upward" : "downward") over the last three months.", evidence: [], confidence: 0.55, symbol: d > 0 ? "sun.max.fill" : "cloud.rain.fill"))
                }
            }
        }
        let rising = analysis.people.filter { p in
            guard let f = p.first else { return false }
            return f >= end - 120 * 86_400 && p.total >= 40
        }.prefix(2)
        for p in rising {
            out.append(Finding(title: "New connection: \(p.name)", detail: "You started talking with \(p.name) recently and have already exchanged \(p.total) messages.", evidence: [], confidence: 0.7, symbol: "person.badge.plus"))
        }
        for c in analysis.interests.categories.prefix(12) where c.trend > 0.45 && c.signals > 15 {
            out.append(Finding(title: "Growing interest: \(c.name)", detail: "\(c.name) is showing up much more in recent months than before.", evidence: c.evidence.prefix(2).map { $0.text }, confidence: 0.6, symbol: "chart.line.uptrend.xyaxis"))
        }
        return Array(out.prefix(8))
    }

    static func summarize(analysis: VaultAnalysis, life: LifeAnalysis) -> String {
        let wheel = life.wheel.sorted { $0.attention > $1.attention }
        let topDomains = wheel.prefix(3).map { $0.name.lowercased() }
        let low = wheel.filter { $0.attention < 25 }.prefix(2).map { $0.name.lowercased() }
        var s = "Right now your attention centres on \(topDomains.joined(separator: ", "))."
        if !low.isEmpty { s += " Areas getting less attention in your data: \(low.joined(separator: " and "))." }
        if let st = life.strengths.first { s += " A clear strength: \(st.title.lowercased())." }
        if let g = life.growthAreas.first { s += " The most actionable growth area: \(g.title.lowercased())." }
        return s
    }
}
