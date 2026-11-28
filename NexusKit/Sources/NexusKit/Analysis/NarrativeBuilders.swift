import Foundation

enum Fmt {
    static func pct(_ x: Double) -> String { String(format: "%.0f%%", x * 100) }
    static func date(_ ts: Double?) -> String {
        guard let ts else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "MMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
    static func hour(_ h: Int) -> String {
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12)\(h < 12 ? "am" : "pm")"
    }
    static func list(_ xs: [String]) -> String {
        switch xs.count {
        case 0: return ""
        case 1: return xs[0]
        case 2: return "\(xs[0]) and \(xs[1])"
        default: return xs.dropLast().joined(separator: ", ") + " and " + xs.last!
        }
    }
}

enum SynthesisBuilder {
    static func build(analysis a: VaultAnalysis) -> Synthesis {
        var s = Synthesis()
        guard !a.isEmpty else {
            s.headline = "Your universe is waiting to be filled."
            s.sections = [SynthesisSection(title: "Getting started", body: "Import an Instagram, Facebook, Messenger, WhatsApp, Google or Spotify export — or connect on-device sources — and NEXUS will build a complete, private picture of you here.", symbol: "sparkles", confidence: 0)]
            return s
        }
        let p = a.personality
        let traits = p.traits.sorted { abs($0.score - 50) > abs($1.score - 50) }
        let topInterests = a.interests.categories.prefix(5).map { $0.name }
        let inner = a.people.filter { $0.tier == "Inner circle" }.prefix(5).map { $0.name }
        let values = p.values.prefix(3).map { $0.name.lowercased() }
        s.headline = "\(p.archetype) — driven by \(Fmt.list(values)), most absorbed in \(Fmt.list(Array(topInterests.prefix(3))).lowercased())."

        func traitWord(_ t: TraitEstimate) -> String {
            let level = t.score >= 65 ? "high" : t.score <= 35 ? "low" : "moderate"
            return "\(level) \(t.name.lowercased()) (\(Int(t.score)))"
        }
        s.sections.append(SynthesisSection(title: "Who you are, in data", body: "\(p.archetypeDescription) The clearest signals are \(Fmt.list(traits.prefix(3).map(traitWord))). On a Jungian-style scale this reads as \(p.typeCode), and your Holland interest code is \(p.hollandCode). \(p.evidenceSummary)", symbol: "person.crop.circle.badge.checkmark", confidence: p.overallConfidence))

        let interestDetail = a.interests.categories.prefix(4).map { c -> String in
            let ents = c.entities.prefix(2).map { $0.name }
            return ents.isEmpty ? c.name : "\(c.name) (\(Fmt.list(ents)))"
        }
        s.sections.append(SynthesisSection(title: "What drives you", body: "Your strongest values appear to be \(Fmt.list(values)). Day to day that shows up as attention to \(Fmt.list(interestDetail)). Your interests are \(a.interests.diversity > 0.75 ? "broad and varied" : a.interests.diversity > 0.5 ? "focused on a handful of themes" : "concentrated on a few passions").", symbol: "flame.fill", confidence: min(0.9, Double(a.interests.categories.count) / 10)))

        let comm = p.communication.map { ax -> String in ax.value > 0.25 ? ax.right.lowercased() : ax.value < -0.25 ? ax.left.lowercased() : "" }.filter { !$0.isEmpty }
        var connect = "You've exchanged \((a.overview.selfMessages + a.overview.receivedMessages).formatted()) messages with \(a.people.count) people."
        if !inner.isEmpty { connect += " Your inner circle right now: \(Fmt.list(inner))." }
        if !comm.isEmpty { connect += " Your style comes across as \(Fmt.list(Array(comm.prefix(4))))." }
        if let fading = a.people.first(where: { $0.tier == "Fading" }) { connect += " \(fading.name) was once a big part of your conversations but has gone quiet." }
        s.sections.append(SynthesisSection(title: "How you connect", body: connect, symbol: "person.2.wave.2.fill", confidence: min(0.9, Double(a.overview.selfMessages) / 2_000)))

        var attention = "Across \(a.overview.totalItems.formatted()) records, your attention goes mostly to \(Fmt.list(Array(topInterests.prefix(4))).lowercased())."
        if let artist = a.overview.topArtists.first { attention += " Musically you return to \(artist.name) most (\(String(format: "%.0f", a.overview.listeningHours)) hours listened overall)." }
        if let ch = a.overview.topChannels.first { attention += " Your most-watched channel is \(ch.name)." }
        if let search = a.overview.topSearches.first { attention += " Your most repeated search: “\(search.name)”." }
        s.sections.append(SynthesisSection(title: "Where your attention goes", body: attention, symbol: "eye.fill", confidence: 0.75))

        let r = a.rhythm
        var rhythm = "You're a \(r.chronotype.lowercased()) — most active around \(Fmt.hour(r.peakHour))."
        rhythm += String(format: " About %.0f%% of your activity is after midnight, and your routine regularity is %.0f%%.", r.lateNightShare * 100, r.regularity * 100)
        if let sleep = r.averageSleepHours { rhythm += String(format: " You average %.1f hours of sleep.", sleep) }
        if let steps = r.averageSteps { rhythm += String(format: " Average steps: %.0f a day.", steps) }
        s.sections.append(SynthesisSection(title: "Your rhythms", body: rhythm, symbol: "clock.fill", confidence: 0.7))

        let l = a.language
        let emotions = p.emotions.prefix(2).map { $0.name.lowercased() }
        var emo = String(format: "Your overall tone is %@ (tone %.0f/100), with %@ the most frequent emotions in your words.", l.toneIndex > 60 ? "upbeat" : l.toneIndex < 42 ? "on the heavier side" : "balanced", l.toneIndex, Fmt.list(emotions))
        if let best = l.moodByWeekday.enumerated().max(by: { $0.element < $1.element }) {
            emo += " You sound happiest on \(Calendar.current.weekdaySymbols[best.offset])s."
        }
        s.sections.append(SynthesisSection(title: "Your emotional landscape", body: emo, symbol: "heart.text.square.fill", confidence: min(0.85, Double(l.words) / 5_000)))

        var chapter = a.life.currentChapter.isEmpty ? "" : "You're currently in “\(a.life.currentChapter)”. "
        let shifts = a.life.recentChanges.prefix(3).map { $0.title.prefix(1).lowercased() + $0.title.dropFirst() }
        if !shifts.isEmpty { chapter += "Recent shifts: \(Fmt.list(shifts))." }
        if !chapter.isEmpty { s.sections.append(SynthesisSection(title: "Current chapter & trajectory", body: chapter, symbol: "book.pages.fill", confidence: 0.6)) }

        var edges = ""
        if !a.life.strengths.isEmpty { edges += "Strengths: \(Fmt.list(a.life.strengths.prefix(3).map { $0.title.lowercased() }))." }
        if !a.life.growthAreas.isEmpty { edges += " Growth edges: \(Fmt.list(a.life.growthAreas.prefix(3).map { $0.title.lowercased() }))." }
        if !edges.isEmpty { s.sections.append(SynthesisSection(title: "Strengths & growth edges", body: edges.trimmingCharacters(in: .whitespaces), symbol: "dial.medium.fill", confidence: 0.6)) }

        if !a.life.directions.isEmpty {
            s.sections.append(SynthesisSection(title: "Where this could lead", body: a.life.directions.prefix(3).map { "\($0.title): \($0.why)" }.joined(separator: "\n\n"), symbol: "arrow.triangle.turn.up.right.diamond.fill", confidence: 0.5))
        }
        let missing = p.coverage.filter { !$0.available }.map { $0.name.lowercased() }
        s.sections.append(SynthesisSection(title: "How sure is this?", body: "Overall confidence is \(Int(p.overallConfidence * 100))%. " + (missing.isEmpty ? "All major evidence types are present." : "Adding \(Fmt.list(Array(missing.prefix(3)))) would sharpen the picture.") + " Treat this as a mirror built from patterns, not a verdict.", symbol: "checkmark.seal.fill", confidence: p.overallConfidence))

        s.keyFacts = keyFacts(a)
        s.profileCard = profileCard(a)
        return s
    }

    static func keyFacts(_ a: VaultAnalysis) -> [String] {
        var f: [String] = []
        f.append("\(a.overview.totalItems.formatted()) records from \(a.overview.sources.count) sources, \(Fmt.date(a.overview.firstDate)) – \(Fmt.date(a.overview.lastDate)).")
        if let p = a.people.first { f.append("Closest by activity: \(p.name) (\(p.total.formatted()) messages).") }
        if let i = a.interests.categories.first { f.append("Top interest: \(i.name).") }
        f.append("Type: \(a.personality.typeCode) · \(a.personality.archetype).")
        f.append("Chronotype: \(a.rhythm.chronotype), peak \(Fmt.hour(a.rhythm.peakHour)).")
        if let w = a.overview.topWords.first { f.append("Most-used word: “\(w.name)” (\(w.count)×).") }
        return f
    }

    /// Compact grounding text the assistant and twin use to answer about the user.
    static func profileCard(_ a: VaultAnalysis) -> String {
        let p = a.personality
        var lines: [String] = []
        lines.append("Data: \(a.overview.totalItems) records, \(a.overview.sources.prefix(6).map { "\($0.name) \($0.count)" }.joined(separator: ", ")); span \(Fmt.date(a.overview.firstDate))–\(Fmt.date(a.overview.lastDate)).")
        lines.append("Personality (0-100): " + p.traits.map { "\($0.name) \(Int($0.score)) [\($0.confidenceLabel.lowercased())]" }.joined(separator: "; ") + ". Type \(p.typeCode), archetype \(p.archetype), Holland \(p.hollandCode).")
        lines.append("Values: " + p.values.prefix(4).map { $0.name }.joined(separator: ", ") + ".")
        lines.append("Interests: " + a.interests.categories.prefix(8).map { c in c.name + (c.entities.isEmpty ? "" : " (" + c.entities.prefix(3).map { $0.name }.joined(separator: ", ") + ")") }.joined(separator: "; ") + ".")
        lines.append("People: " + a.people.prefix(8).map { "\($0.name) – \($0.tier.lowercased()), \($0.total) msgs" }.joined(separator: "; ") + ".")
        lines.append("Rhythm: \(a.rhythm.chronotype), peak \(Fmt.hour(a.rhythm.peakHour)), late-night \(Fmt.pct(a.rhythm.lateNightShare)), regularity \(Fmt.pct(a.rhythm.regularity)).")
        lines.append(String(format: "Language: %.1f words/message, tone %.0f/100, languages %@.", a.language.averageWords, a.language.toneIndex, a.language.languages.prefix(3).map { $0.name }.joined(separator: ", ")))
        lines.append("Life focus: " + a.life.wheel.sorted { $0.attention > $1.attention }.prefix(4).map { $0.name }.joined(separator: ", ") + ". Current chapter: \(a.life.currentChapter).")
        if !a.life.strengths.isEmpty { lines.append("Strengths: " + a.life.strengths.prefix(4).map { $0.title }.joined(separator: "; ") + ".") }
        if !a.life.growthAreas.isEmpty { lines.append("Growth areas: " + a.life.growthAreas.prefix(4).map { $0.title }.joined(separator: "; ") + ".") }
        if !a.life.goals.isEmpty { lines.append("Stated goals: " + a.life.goals.prefix(4).map { $0.title }.joined(separator: " | ") + ".") }
        if let artist = a.overview.topArtists.first { lines.append("Top artist: \(artist.name). Top words: \(a.overview.topWords.prefix(8).map { $0.name }.joined(separator: ", ")).") }
        return lines.joined(separator: "\n")
    }
}

enum InsightBuilder {
    static func build(analysis a: VaultAnalysis) -> [InsightCard] {
        var cards: [InsightCard] = []
        guard !a.isEmpty else { return cards }
        let o = a.overview
        cards.append(InsightCard(title: "Your universe", value: o.totalItems.formatted(), detail: "records across \(o.sources.count) sources since \(Fmt.date(o.firstDate))", symbol: "sparkles", category: "Overview"))
        if let p = a.people.first { cards.append(InsightCard(title: "Most talked-to", value: p.name, detail: "\(p.total.formatted()) messages · \(p.tier)", symbol: "person.fill", category: "People")) }
        if let p = a.people.first(where: { ($0.replyMinutesThem ?? 999) < 5 && $0.total > 100 }) { cards.append(InsightCard(title: "Fastest responder", value: p.name, detail: String(format: "replies to you in about %.0f min", p.replyMinutesThem ?? 0), symbol: "bolt.fill", category: "People")) }
        if let p = a.people.filter({ $0.total > 50 }).max(by: { $0.lateNightShare < $1.lateNightShare }), p.lateNightShare > 0.15 { cards.append(InsightCard(title: "Late-night person", value: p.name, detail: "\(Fmt.pct(p.lateNightShare)) of your chats happen after midnight", symbol: "moon.stars.fill", category: "People")) }
        if let p = a.people.filter({ $0.total > 50 }).max(by: { $0.sentimentFromThem < $1.sentimentFromThem }) { cards.append(InsightCard(title: "Brings the good vibes", value: p.name, detail: "the most positive messages you receive", symbol: "sun.max.fill", category: "People")) }
        if let w = o.topWords.first { cards.append(InsightCard(title: "Your signature word", value: "“\(w.name)”", detail: "used \(w.count.formatted()) times", symbol: "quote.bubble.fill", category: "Language")) }
        if let e = o.topEmojis.first { cards.append(InsightCard(title: "Favourite emoji", value: e.name, detail: "sent \(e.count.formatted()) times", symbol: "face.smiling", category: "Language")) }
        if let ph = o.topPhrases.first { cards.append(InsightCard(title: "Phrase you repeat", value: "“\(ph.name)”", detail: "\(ph.count) times", symbol: "text.quote", category: "Language")) }
        cards.append(InsightCard(title: "Words you've written", value: o.wordsWritten.formatted(), detail: String(format: "≈ %.0f novels", Double(o.wordsWritten) / 80_000), symbol: "pencil.line", category: "Language"))
        if a.language.laughRate > 0.1 { cards.append(InsightCard(title: "Laugh rate", value: Fmt.pct(a.language.laughRate), detail: "of your messages include haha/lol/😂", symbol: "face.smiling.inverse", category: "Language")) }
        if let lang = a.language.languages.first { cards.append(InsightCard(title: "Main language", value: lang.name, detail: "\(lang.count.formatted()) messages", symbol: "character.bubble", category: "Language")) }
        if let i = a.interests.categories.first { cards.append(InsightCard(title: "Biggest interest", value: i.name, detail: "\(i.signals.formatted()) signals from \(i.sources.count) sources", symbol: i.symbol, category: "Interests")) }
        if let rising = a.interests.categories.first(where: { $0.trend > 0.4 && $0.signals > 10 }) { cards.append(InsightCard(title: "Rising interest", value: rising.name, detail: "growing fast in recent months", symbol: "chart.line.uptrend.xyaxis", category: "Interests")) }
        if let artist = o.topArtists.first { cards.append(InsightCard(title: "Top artist", value: artist.name, detail: String(format: "%.0f hours of music overall", o.listeningHours), symbol: "music.note", category: "Media")) }
        if let ch = o.topChannels.first { cards.append(InsightCard(title: "Most-watched channel", value: ch.name, detail: "\(ch.count) videos", symbol: "play.rectangle.fill", category: "Media")) }
        if let t = o.topTitles.first { cards.append(InsightCard(title: "Most-watched title", value: t.name, detail: "\(t.count) sessions", symbol: "film.fill", category: "Media")) }
        if let s = o.topSearches.first { cards.append(InsightCard(title: "Most repeated search", value: "“\(s.name)”", detail: "\(s.count) times", symbol: "magnifyingglass", category: "Curiosity")) }
        if let pl = o.topPlaces.first { cards.append(InsightCard(title: "Most visited place", value: pl.name, detail: "\(pl.count) visits", symbol: "mappin.circle.fill", category: "Places")) }
        cards.append(InsightCard(title: "Chronotype", value: a.rhythm.chronotype, detail: "peak activity around \(Fmt.hour(a.rhythm.peakHour))", symbol: "clock.fill", category: "Rhythm"))
        if let d = o.busiestDay { cards.append(InsightCard(title: "Busiest day ever", value: d.name, detail: "\(d.count.formatted()) recorded moments", symbol: "flame.fill", category: "Rhythm")) }
        cards.append(InsightCard(title: "Longest streak", value: "\(o.longestStreak) days", detail: "of consecutive activity", symbol: "calendar", category: "Rhythm"))
        if let best = a.language.moodByWeekday.enumerated().max(by: { $0.element < $1.element }), a.language.words > 500 { cards.append(InsightCard(title: "Happiest day", value: Calendar.current.weekdaySymbols[best.offset], detail: "your words are most positive", symbol: "sun.and.horizon.fill", category: "Mood")) }
        cards.append(InsightCard(title: "Personality type", value: a.personality.typeCode, detail: a.personality.archetype, symbol: "brain.head.profile", category: "Personality"))
        if let v = a.personality.values.first { cards.append(InsightCard(title: "Core value", value: v.name, detail: v.detail, symbol: "star.fill", category: "Personality")) }
        if let st = a.life.strengths.first { cards.append(InsightCard(title: "Strength", value: st.title, detail: st.detail, symbol: st.symbol, category: "Life")) }
        if let g = a.life.growthAreas.first { cards.append(InsightCard(title: "Growth edge", value: g.title, detail: g.detail, symbol: g.symbol, category: "Life")) }
        if let ch = a.life.recentChanges.first { cards.append(InsightCard(title: "What changed", value: ch.title, detail: ch.detail, symbol: ch.symbol, category: "Life")) }
        for y in a.years.suffix(3) { cards.append(InsightCard(title: "\(y.year) in one line", value: y.topPeople.first?.name ?? "\(y.total) records", detail: y.highlights.first ?? "", symbol: "calendar.circle.fill", category: "Years")) }
        return cards
    }
}

enum StoryBuilder {
    static func build(analysis a: VaultAnalysis) -> [StoryChapter] {
        guard !a.isEmpty else { return [] }
        let hero = "our hero"
        var chapters: [StoryChapter] = []
        let topInterest = a.interests.categories.first
        chapters.append(StoryChapter(id: "intro", title: "Once upon a time…", pages: [
            "Once upon a time, in a sky full of glowing stars, lived \(hero) — a curious soul with a story worth telling.",
            "Every message sent, every song played and every place visited became a little star. Altogether there were \(a.overview.totalItems.formatted()) of them!",
            "A friendly star-sprite named Nexi gathered them up and said, “Let's turn these stars into a storybook.” And so our adventure begins."
        ], scene: StoryScene(season: "starry", timeOfDay: "night", mood: "bright", setting: setting(for: topInterest?.id), companion: "Nexi"),
            facts: [Evidence(text: "\(a.overview.totalItems.formatted()) records from \(a.overview.sources.count) sources")], start: a.overview.firstDate, end: a.overview.lastDate))

        for (i, ch) in a.life.chapters.suffix(8).enumerated() {
            let month = Calendar.current.component(.month, from: Date(timeIntervalSince1970: ch.start))
            let season = month == 12 ? "festive" : (3...5).contains(month) ? "summer" : (6...10).contains(month) ? "rainy" : "breezy"
            let mood = ch.mood > 0.15 ? "bright" : ch.mood < -0.05 ? "stormy" : "calm"
            let interestId = InterestTaxonomy.categories.first { $0.name == ch.interests.first }?.id
            var pages: [String] = []
            pages.append("Chapter \(i + 1): \(ch.title). It was a \(season) time, and \(hero) had \(ch.activity.formatted()) little moments to remember.")
            if !ch.people.isEmpty {
                pages.append("Through it all, \(Fmt.list(ch.people)) \(ch.people.count == 1 ? "was" : "were") never far away — sharing jokes, plans and late-night talks.")
            }
            if !ch.interests.isEmpty {
                pages.append("Our hero's heart lit up for \(Fmt.list(ch.interests).lowercased()). Nexi twirled and said, “That's what makes your star shine!”")
            }
            let ending = mood == "bright" ? "The sun stayed warm and the days felt light." : mood == "stormy" ? "Some days were cloudy and hard — but every storm passes, and our hero kept going." : "Life moved at a gentle, steady pace."
            pages.append(ending + " And the chapter closed with a smile.")
            chapters.append(StoryChapter(id: "ch-\(ch.id)", title: ch.title, pages: pages,
                                         scene: StoryScene(season: season, timeOfDay: a.rhythm.chronotype == "Night owl" ? "night" : i % 2 == 0 ? "day" : "sunset", mood: mood, setting: setting(for: interestId), companion: i % 2 == 0 ? "Nexi" : "Pip"),
                                         facts: [Evidence(text: ch.summary)] + ch.people.map { Evidence(text: "Featuring \($0)") }, start: ch.start, end: ch.end))
        }

        var finale = ["And now our hero stands at the edge of a new page."]
        if let st = a.life.strengths.first { finale.append("They carry a special power: \(st.title.lowercased()).") }
        if let d = a.life.directions.first { finale.append("Nexi pointed toward the horizon: “Maybe next… \(d.title.lowercased())?”") }
        finale.append("The stars kept twinkling, waiting for the next chapter to be written. The end — for now. ✨")
        chapters.append(StoryChapter(id: "finale", title: "The next page", pages: finale,
                                     scene: StoryScene(season: "starry", timeOfDay: "sunset", mood: "bright", setting: "meadow", companion: "Nexi"),
                                     facts: a.life.strengths.prefix(2).map { Evidence(text: $0.title) }, start: nil, end: nil))
        return chapters
    }

    static func setting(for interest: String?) -> String {
        switch interest ?? "" {
        case "music", "anime": return "stage"
        case "basketball", "sports", "fitness": return "court"
        case "travel": return "beach"
        case "nature", "pets": return "forest"
        case "food": return "kitchen"
        case "books", "education", "writing", "languages": return "library"
        case "tech", "programming", "ai", "science", "business", "finance": return "city"
        case "gaming": return "arcade"
        case "art", "photography", "fashion", "film": return "studio"
        case "spirituality", "psychology": return "hilltop"
        default: return "meadow"
        }
    }
}

enum QuizBuilder {
    static func build(analysis a: VaultAnalysis) -> [QuizQuestion] {
        var q: [QuizQuestion] = []
        func make(_ question: String, correct: String, others: [String], why: String) {
            var options = Array(Set(others.filter { $0 != correct }).prefix(3)) + [correct]
            guard options.count >= 2 else { return }
            options.sort { StableHash.hex($0 + question) < StableHash.hex($1 + question) }
            q.append(QuizQuestion(id: StableHash.hex(question), question: question, options: options, answer: options.firstIndex(of: correct) ?? 0, explanation: why))
        }
        if a.people.count >= 4 { make("Who have you messaged the most?", correct: a.people[0].name, others: a.people[1...min(5, a.people.count - 1)].map { $0.name }, why: "\(a.people[0].name): \(a.people[0].total.formatted()) messages.") }
        if a.interests.categories.count >= 4 { make("What's your #1 interest according to your data?", correct: a.interests.categories[0].name, others: a.interests.categories[1...3].map { $0.name }, why: "\(a.interests.categories[0].signals) signals.") }
        if a.overview.topWords.count >= 4 { make("Which word do you use most?", correct: a.overview.topWords[0].name, others: a.overview.topWords[3...min(8, a.overview.topWords.count - 1)].map { $0.name }, why: "Used \(a.overview.topWords[0].count) times.") }
        if a.overview.topArtists.count >= 4 { make("Who's your most-played artist?", correct: a.overview.topArtists[0].name, others: a.overview.topArtists[1...3].map { $0.name }, why: "Your top artist by listening time.") }
        if a.overview.topEmojis.count >= 4 { make("Which emoji do you send most?", correct: a.overview.topEmojis[0].name, others: a.overview.topEmojis[1...3].map { $0.name }, why: "Sent \(a.overview.topEmojis[0].count) times.") }
        let hours = ["Morning (6–11am)", "Afternoon (12–5pm)", "Evening (6–10pm)", "Late night (11pm–5am)"]
        let h = a.rhythm.peakHour
        let peak = (6...11).contains(h) ? hours[0] : (12...17).contains(h) ? hours[1] : (18...22).contains(h) ? hours[2] : hours[3]
        make("When are you most active?", correct: peak, others: hours, why: "Your peak hour is \(Fmt.hour(h)).")
        if a.years.count >= 2, let best = a.years.max(by: { $0.total < $1.total }) { make("Which year was your most active?", correct: String(best.year), others: a.years.map { String($0.year) }, why: "\(best.total.formatted()) records in \(best.year).") }
        if let t = a.personality.traits.max(by: { $0.score < $1.score }) { make("Which trait is your highest?", correct: t.name, others: a.personality.traits.map { $0.name }, why: "Estimated \(Int(t.score))/100.") }
        if a.overview.topPlaces.count >= 4 { make("Where do you go most often?", correct: a.overview.topPlaces[0].name, others: a.overview.topPlaces[1...3].map { $0.name }, why: "\(a.overview.topPlaces[0].count) visits.") }
        return q
    }
}
