import Foundation

/// Mini-IPIP (Donnellan et al., 2006) — 20 public-domain IPIP items for a short Big Five self-report.
public enum MiniIPIP {
    public struct Question: Sendable, Hashable, Identifiable {
        public let id: Int
        public let text: String
        public let trait: String
        public let reversed: Bool
    }

    public static let questions: [Question] = [
        .init(id: 1, text: "I am the life of the party.", trait: "extraversion", reversed: false),
        .init(id: 2, text: "I sympathize with others' feelings.", trait: "agreeableness", reversed: false),
        .init(id: 3, text: "I get chores done right away.", trait: "conscientiousness", reversed: false),
        .init(id: 4, text: "I have frequent mood swings.", trait: "neuroticism", reversed: false),
        .init(id: 5, text: "I have a vivid imagination.", trait: "openness", reversed: false),
        .init(id: 6, text: "I don't talk a lot.", trait: "extraversion", reversed: true),
        .init(id: 7, text: "I am not interested in other people's problems.", trait: "agreeableness", reversed: true),
        .init(id: 8, text: "I often forget to put things back in their proper place.", trait: "conscientiousness", reversed: true),
        .init(id: 9, text: "I am relaxed most of the time.", trait: "neuroticism", reversed: true),
        .init(id: 10, text: "I am not interested in abstract ideas.", trait: "openness", reversed: true),
        .init(id: 11, text: "I talk to a lot of different people at parties.", trait: "extraversion", reversed: false),
        .init(id: 12, text: "I feel others' emotions.", trait: "agreeableness", reversed: false),
        .init(id: 13, text: "I like order.", trait: "conscientiousness", reversed: false),
        .init(id: 14, text: "I get upset easily.", trait: "neuroticism", reversed: false),
        .init(id: 15, text: "I have difficulty understanding abstract ideas.", trait: "openness", reversed: true),
        .init(id: 16, text: "I keep in the background.", trait: "extraversion", reversed: true),
        .init(id: 17, text: "I am not really interested in others.", trait: "agreeableness", reversed: true),
        .init(id: 18, text: "I make a mess of things.", trait: "conscientiousness", reversed: true),
        .init(id: 19, text: "I seldom feel blue.", trait: "neuroticism", reversed: true),
        .init(id: 20, text: "I do not have a good imagination.", trait: "openness", reversed: true)
    ]

    /// Approximate published means / SDs used to convert raw item means to percentiles.
    static let norms: [String: (Double, Double)] = [
        "extraversion": (2.97, 0.85), "agreeableness": (3.83, 0.73), "conscientiousness": (3.43, 0.81),
        "neuroticism": (2.62, 0.81), "openness": (3.69, 0.72)
    ]

    /// Percentile (0–100) per trait from 20 answers on a 1–5 scale (0 = unanswered).
    public static func score(_ answers: [Int]) -> [String: Double] {
        guard answers.count == 20 else { return [:] }
        var sums: [String: (Double, Int)] = [:]
        for (i, q) in questions.enumerated() where answers[i] >= 1 && answers[i] <= 5 {
            let v = Double(q.reversed ? 6 - answers[i] : answers[i])
            sums[q.trait, default: (0, 0)].0 += v
            sums[q.trait, default: (0, 0)].1 += 1
        }
        var out: [String: Double] = [:]
        for (trait, (s, n)) in sums where n >= 2 {
            let (m, sd) = norms[trait] ?? (3, 0.8)
            out[trait] = 100 * Stats.phi(Stats.z(s / Double(n), mean: m, sd: sd))
        }
        return out
    }
}

enum PersonalityModel {
    struct Feature {
        let name: String
        let display: String
        let value: Double?
        let mean: Double
        let sd: Double
        let label: String
        var z: Double? { value.map { Stats.z($0, mean: mean, sd: sd) } }
    }

    static let traitInfo: [(id: String, name: String, high: String, low: String)] = [
        ("openness", "Openness", "Curious, imaginative, drawn to ideas, art and new experiences.", "Practical, familiar-loving, prefers proven ways."),
        ("conscientiousness", "Conscientiousness", "Organized, dependable, plans ahead and follows through.", "Flexible and spontaneous; may postpone or improvise."),
        ("extraversion", "Extraversion", "Energized by people, talkative, socially active.", "Reserved and independent; recharges alone or in small circles."),
        ("agreeableness", "Agreeableness", "Warm, cooperative, considerate and appreciative.", "Direct and skeptical; prioritizes candor over harmony."),
        ("neuroticism", "Emotional sensitivity", "Feels emotions intensely; more prone to worry and stress.", "Even-tempered and resilient under pressure.")
    ]

    static func build(ctx: AnalysisContext, overview: Overview, people: [PersonStat], language: LanguageProfile,
                      rhythm: RhythmProfile, interests: InterestProfile, selfReport: [Int]?) -> PersonalityProfile {
        let r = language.categoryRates
        let hasText = language.words >= 150
        func rate(_ k: String) -> Double? { hasText ? r[k] : nil }
        let activePeople = people.filter { $0.total >= 20 }.count
        let msgsPerDay: Double? = {
            guard ctx.selfMessages > 20, let s = ctx.dataStart, let e = ctx.dataEnd, e > s else { return nil }
            let days = Double(max(1, ctx.selfDayCounts.count))
            return Double(ctx.selfMessages) / days
        }()
        let initiations = people.reduce((0, 0)) { ($0.0 + $1.initiatedBySelf, $0.1 + $1.initiatedByThem) }
        let initiationRatio: Double? = initiations.0 + initiations.1 >= 10 ? Double(initiations.0) / Double(initiations.0 + initiations.1) : nil
        let replies = people.compactMap { $0.replyMinutesSelf }
        let medianReply: Double? = replies.isEmpty ? nil : replies.sorted()[replies.count / 2]
        let groupShare: Double? = ctx.selfMessages >= 30 ? Double(ctx.groupSelfMessages) / Double(ctx.selfMessages) : nil
        let reciprocity: Double? = {
            let top = people.prefix(15).filter { $0.total >= 20 }
            guard !top.isEmpty else { return nil }
            return top.map { 1 - abs(Double($0.sent - $0.received)) / Double($0.total) }.reduce(0, +) / Double(top.count)
        }()
        let selfActivityTotal = ctx.selfHourly.reduce(0, +)
        let late: Double? = selfActivityTotal >= 50 ? rhythm.lateNightShare : nil
        let regularity: Double? = ctx.selfDayCounts.count >= 30 ? rhythm.regularity : nil
        let planning: Double? = rhythm.planningItemsPerMonth.map { log($0 + 1) }
        let diversity: Double? = interests.categories.count >= 3 ? interests.diversity : nil
        func interestShare(_ ids: [String]) -> Double? {
            let total = interests.categories.map { $0.raw }.reduce(0, +)
            guard total > 0, interests.categories.count >= 3 else { return nil }
            return interests.categories.filter { ids.contains($0.id) }.map { $0.raw }.reduce(0, +) / total
        }
        let artsShare = interestShare(["art", "photography", "writing", "books", "music", "film", "languages", "anime"])
        let ideasShare = interestShare(["science", "ai", "psychology", "education", "programming", "tech", "news"])
        let socialFunShare = interestShare(["food", "travel", "sports", "basketball", "comedy", "relationships"])
        let volatility: Double? = ctx.sentN >= 50 ? language.sentimentSD : nil
        let vocabRich: Double? = language.vocabularyRichness > 0 ? language.vocabularyRichness : nil
        let longWords: Double? = hasText ? language.longWordShare : nil
        let emoji: Double? = language.messages >= 30 ? language.emojiRate : nil
        let exclaim: Double? = language.messages >= 30 ? language.exclamationRate : nil
        let formality: Double? = language.messages >= 30 ? (1 - language.lowercaseStartRate) * 0.6 + language.endsWithPeriodRate * 0.4 : nil
        let words: Double? = language.messages >= 30 ? language.averageWords : nil
        let toPeople: Double? = {
            let s = people.prefix(20).filter { $0.sent >= 10 }.map { $0.sentimentToThem }
            return s.isEmpty ? nil : s.reduce(0, +) / Double(s.count)
        }()

        let F: [String: Feature] = [
            "article": Feature(name: "article", display: "Articles (a, the)", value: rate("article"), mean: 4.0, sd: 1.8, label: "per 100 words"),
            "preposition": Feature(name: "preposition", display: "Prepositions", value: rate("preposition"), mean: 10, sd: 2.5, label: "per 100 words"),
            "longWords": Feature(name: "longWords", display: "Long words", value: longWords.map { $0 * 100 }, mean: 15, sd: 5, label: "% of words"),
            "vocab": Feature(name: "vocab", display: "Vocabulary richness", value: vocabRich, mean: 0.33, sd: 0.07, label: "unique-word ratio"),
            "insight": Feature(name: "insight", display: "Insight words", value: rate("insight"), mean: 2.0, sd: 0.9, label: "per 100 words"),
            "tentative": Feature(name: "tentative", display: "Tentative words", value: rate("tentative"), mean: 2.0, sd: 0.9, label: "per 100 words"),
            "certainty": Feature(name: "certainty", display: "Certainty words", value: rate("certainty"), mean: 1.3, sd: 0.7, label: "per 100 words"),
            "i": Feature(name: "i", display: "I / me / ko / ako", value: rate("i"), mean: 5.5, sd: 2.5, label: "per 100 words"),
            "we": Feature(name: "we", display: "We / tayo / kami", value: rate("we"), mean: 0.8, sd: 0.6, label: "per 100 words"),
            "you": Feature(name: "you", display: "You / ikaw / mo", value: rate("you"), mean: 2.5, sd: 1.5, label: "per 100 words"),
            "social": Feature(name: "social", display: "Social words", value: rate("social"), mean: 9, sd: 3.5, label: "per 100 words"),
            "friends": Feature(name: "friends", display: "Friend words", value: rate("friends"), mean: 0.35, sd: 0.35, label: "per 100 words"),
            "family": Feature(name: "family", display: "Family words", value: rate("family"), mean: 0.4, sd: 0.4, label: "per 100 words"),
            "posemo": Feature(name: "posemo", display: "Positive emotion", value: rate("posemo"), mean: 4.5, sd: 2.0, label: "per 100 words"),
            "negemo": Feature(name: "negemo", display: "Negative emotion", value: rate("negemo"), mean: 1.6, sd: 0.9, label: "per 100 words"),
            "anxiety": Feature(name: "anxiety", display: "Anxiety words", value: rate("anxiety"), mean: 0.25, sd: 0.25, label: "per 100 words"),
            "anger": Feature(name: "anger", display: "Anger words", value: rate("anger"), mean: 0.45, sd: 0.4, label: "per 100 words"),
            "sadness": Feature(name: "sadness", display: "Sadness words", value: rate("sadness"), mean: 0.4, sd: 0.3, label: "per 100 words"),
            "swear": Feature(name: "swear", display: "Swearing", value: rate("swear"), mean: 0.3, sd: 0.4, label: "per 100 words"),
            "negation": Feature(name: "negation", display: "Negations", value: rate("negation"), mean: 1.8, sd: 0.9, label: "per 100 words"),
            "achievement": Feature(name: "achievement", display: "Achievement words", value: rate("achievement"), mean: 1.3, sd: 0.7, label: "per 100 words"),
            "work": Feature(name: "work", display: "Work & school words", value: rate("work"), mean: 1.6, sd: 1.2, label: "per 100 words"),
            "discrepancy": Feature(name: "discrepancy", display: "Should/need/sana words", value: rate("discrepancy"), mean: 1.6, sd: 0.8, label: "per 100 words"),
            "gratitude": Feature(name: "gratitude", display: "Gratitude", value: rate("gratitude"), mean: 0.5, sd: 0.5, label: "per 100 words"),
            "polite": Feature(name: "polite", display: "Politeness (please/sorry/po)", value: rate("polite"), mean: 0.5, sd: 0.5, label: "per 100 words"),
            "emoji": Feature(name: "emoji", display: "Emoji per message", value: emoji, mean: 0.25, sd: 0.35, label: "per message"),
            "exclaim": Feature(name: "exclaim", display: "Exclamations", value: exclaim, mean: 0.15, sd: 0.2, label: "share of messages"),
            "formality": Feature(name: "formality", display: "Writing formality", value: formality, mean: 0.45, sd: 0.2, label: "capitalization/punctuation"),
            "words": Feature(name: "words", display: "Words per message", value: words, mean: 7, sd: 4, label: "average"),
            "people": Feature(name: "people", display: "Active relationships", value: activePeople > 0 ? log(Double(activePeople) + 1) : nil, mean: log(15), sd: 0.8, label: "people with 20+ messages"),
            "volume": Feature(name: "volume", display: "Messages per active day", value: msgsPerDay.map { log($0 + 1) }, mean: log(20), sd: 1.0, label: "self-sent"),
            "initiation": Feature(name: "initiation", display: "Starts conversations", value: initiationRatio, mean: 0.5, sd: 0.15, label: "share of conversation starts"),
            "replySpeed": Feature(name: "replySpeed", display: "Reply speed", value: medianReply.map { -log($0 + 1) }, mean: -log(16), sd: 1.2, label: "faster = higher"),
            "group": Feature(name: "group", display: "Group-chat share", value: groupShare, mean: 0.3, sd: 0.2, label: "of your messages"),
            "reciprocity": Feature(name: "reciprocity", display: "Balanced exchanges", value: reciprocity, mean: 0.75, sd: 0.12, label: "sent/received balance"),
            "warmth": Feature(name: "warmth", display: "Warmth toward others", value: toPeople, mean: 0.12, sd: 0.12, label: "sentiment you send"),
            "late": Feature(name: "late", display: "Late-night activity", value: late, mean: 0.1, sd: 0.08, label: "share 00:00–04:59"),
            "regularity": Feature(name: "regularity", display: "Routine regularity", value: regularity, mean: 0.45, sd: 0.15, label: "0–1"),
            "planning": Feature(name: "planning", display: "Planning tools use", value: planning, mean: log(6), sd: 1.0, label: "events/reminders/notes per month"),
            "diversity": Feature(name: "diversity", display: "Interest breadth", value: diversity, mean: 0.6, sd: 0.15, label: "0–1 entropy"),
            "arts": Feature(name: "arts", display: "Arts & culture focus", value: artsShare, mean: 0.25, sd: 0.15, label: "share of interests"),
            "ideas": Feature(name: "ideas", display: "Ideas & learning focus", value: ideasShare, mean: 0.2, sd: 0.12, label: "share of interests"),
            "socialFun": Feature(name: "socialFun", display: "Social-leisure focus", value: socialFunShare, mean: 0.25, sd: 0.15, label: "share of interests"),
            "volatility": Feature(name: "volatility", display: "Mood swings in text", value: volatility, mean: 0.35, sd: 0.1, label: "sentiment SD")
        ]

        // Indicator weights per trait (sign = direction), drawn from published language/behaviour correlates.
        let weights: [String: [(String, Double)]] = [
            "openness": [("vocab", 0.8), ("longWords", 0.6), ("article", 0.5), ("preposition", 0.3), ("insight", 0.4), ("tentative", 0.2), ("diversity", 1.0), ("arts", 0.7), ("ideas", 0.6), ("i", -0.2)],
            "conscientiousness": [("achievement", 0.6), ("work", 0.4), ("negation", -0.4), ("swear", -0.6), ("anger", -0.3), ("late", -0.6), ("regularity", 0.8), ("planning", 0.8), ("formality", 0.4), ("certainty", 0.2)],
            "extraversion": [("social", 0.6), ("we", 0.5), ("posemo", 0.4), ("friends", 0.4), ("people", 0.9), ("volume", 0.7), ("initiation", 0.6), ("group", 0.5), ("exclaim", 0.4), ("emoji", 0.3), ("socialFun", 0.4), ("tentative", -0.3)],
            "agreeableness": [("posemo", 0.5), ("family", 0.4), ("gratitude", 0.7), ("polite", 0.6), ("swear", -0.7), ("anger", -0.7), ("negation", -0.3), ("you", 0.2), ("replySpeed", 0.3), ("reciprocity", 0.4), ("warmth", 0.6)],
            "neuroticism": [("negemo", 0.8), ("anxiety", 0.8), ("sadness", 0.6), ("anger", 0.4), ("i", 0.5), ("volatility", 0.6), ("late", 0.4), ("discrepancy", 0.3), ("certainty", -0.2), ("posemo", -0.4), ("swear", 0.2)]
        ]

        let selfScores = selfReport.map(MiniIPIP.score) ?? [:]
        var profile = PersonalityProfile()
        profile.hasSelfReport = !selfScores.isEmpty
        let textEvidence = Double(language.words) / (Double(language.words) + 4_000)

        for info in traitInfo {
            let ws = weights[info.id] ?? []
            var num = 0.0, den = 0.0, available = 0.0, possible = 0.0
            var drivers: [TraitDriver] = []
            for (name, w) in ws {
                possible += abs(w)
                guard let f = F[name], let z = f.z else { continue }
                available += abs(w)
                num += w * z
                den += abs(w)
                let shown: String
                if let v = f.value {
                    switch name {
                    case "people": shown = "\(activePeople)"
                    case "volume": shown = String(format: "%.0f", msgsPerDay ?? 0)
                    case "replySpeed": shown = medianReply.map { $0 < 60 ? String(format: "%.0f min", $0) : String(format: "%.1f h", $0 / 60) } ?? "–"
                    case "planning": shown = String(format: "%.1f/mo", rhythm.planningItemsPerMonth ?? 0)
                    case "initiation", "group", "late", "reciprocity", "exclaim", "diversity", "arts", "ideas", "socialFun", "regularity", "formality", "vocab":
                        shown = String(format: "%.0f%%", v * 100)
                    default: shown = String(format: "%.2f", v)
                    }
                } else { shown = "–" }
                drivers.append(TraitDriver(name: f.display, value: "\(shown) \(f.label)", z: z, weight: w, effect: w * z))
            }
            let coverage = possible > 0 ? available / possible : 0
            let rawZ = den > 0 ? (num / den) * 1.6 : 0
            let reliability = Stats.clamp(0.15 + 0.45 * textEvidence + 0.35 * coverage, 0.1, 0.85) * (den > 0 ? 1 : 0.2)
            let observedZ = rawZ * reliability
            var finalZ = observedZ
            var selfPct: Double? = nil
            if let s = selfScores[info.id] {
                selfPct = s
                let sz = inversePhi(s / 100)
                finalZ = (observedZ * reliability + sz * 0.8) / (reliability + 0.8)
            }
            let combinedReliability = selfPct == nil ? reliability : min(0.92, reliability + 0.35)
            let halfWidth = 1.4 * sqrt(max(0.02, 1 - combinedReliability))
            let score = 100 * Stats.phi(finalZ)
            let low = 100 * Stats.phi(finalZ - halfWidth)
            let high = 100 * Stats.phi(finalZ + halfWidth)
            let label = combinedReliability >= 0.65 ? "Good evidence" : combinedReliability >= 0.45 ? "Moderate evidence" : combinedReliability >= 0.3 ? "Limited evidence" : "Very early estimate"
            drivers.sort { abs($0.effect) > abs($1.effect) }
            let summary = traitSummary(id: info.id, name: info.name, score: score, drivers: drivers)
            profile.traits.append(TraitEstimate(id: info.id, name: info.name, score: round1(score), low: round1(low), high: round1(high),
                                                confidence: combinedReliability, confidenceLabel: label, observed: round1(100 * Stats.phi(observedZ)),
                                                selfReport: selfPct.map(round1), drivers: Array(drivers.prefix(8)), summary: summary,
                                                highMeaning: info.high, lowMeaning: info.low))
            if let s = selfPct, abs(s - 100 * Stats.phi(observedZ)) > 25, reliability > 0.3 {
                profile.contradictions.append("\(info.name): you rate yourself \(Int(s)) but your data suggests about \(Int(100 * Stats.phi(observedZ))). People often behave differently online than how they see themselves — worth reflecting on, not a verdict.")
            }
            let strongPos = drivers.filter { $0.effect > 0.6 }
            let strongNeg = drivers.filter { $0.effect < -0.6 }
            if let p = strongPos.first, let n = strongNeg.first {
                profile.contradictions.append("\(info.name) has mixed signals: “\(p.name)” points up while “\(n.name)” points down.")
            }
        }

        func trait(_ id: String) -> Double { profile.traits.first { $0.id == id }?.score ?? 50 }
        let o = trait("openness"), c = trait("conscientiousness"), e = trait("extraversion"), a = trait("agreeableness"), n = trait("neuroticism")
        profile.typeCode = (e >= 50 ? "E" : "I") + (o >= 50 ? "N" : "S") + (a >= 50 ? "F" : "T") + (c >= 50 ? "J" : "P")
        profile.typeClarity = ["E/I": abs(e - 50) * 2, "N/S": abs(o - 50) * 2, "F/T": abs(a - 50) * 2, "J/P": abs(c - 50) * 2]
        (profile.archetype, profile.archetypeDescription) = archetype(o: o, c: c, e: e, a: a, n: n)

        // Values (Schwartz) from interests + language
        var values: [String: Double] = [:]
        for cat in interests.categories {
            guard let def = InterestTaxonomy.byId[cat.id] else { continue }
            for v in def.values { values[v, default: 0] += cat.raw }
        }
        let wsum = max(1, values.values.reduce(0, +))
        for k in values.keys { values[k] = values[k]! / wsum * 100 }
        if hasText {
            values["achievement", default: 0] += (r["achievement"] ?? 0) * 6
            values["benevolence", default: 0] += ((r["family"] ?? 0) + (r["gratitude"] ?? 0) + (r["friends"] ?? 0)) * 6
            values["tradition", default: 0] += (r["religion"] ?? 0) * 10
            values["hedonism", default: 0] += (r["leisure"] ?? 0) * 4
            values["security", default: 0] += ((r["money"] ?? 0) + (r["health"] ?? 0) + (r["home"] ?? 0)) * 3
            values["self-direction", default: 0] += (r["insight"] ?? 0) * 4
        }
        let maxV = max(1, values.values.max() ?? 1)
        let valueNames: [String: String] = ["self-direction": "Self-direction", "stimulation": "Stimulation", "hedonism": "Enjoyment", "achievement": "Achievement",
                                            "power": "Status & influence", "security": "Security", "conformity": "Conformity", "tradition": "Tradition & faith",
                                            "benevolence": "Care for close ones", "universalism": "Universalism"]
        let valueDetail: [String: String] = ["self-direction": "Independence, curiosity, choosing your own path", "stimulation": "Novelty, excitement, variety",
                                             "hedonism": "Pleasure, fun, enjoying life", "achievement": "Competence, ambition, success",
                                             "power": "Influence, resources, recognition", "security": "Safety, stability, health",
                                             "conformity": "Self-discipline, respecting expectations", "tradition": "Faith, culture, heritage",
                                             "benevolence": "Loyalty and care for family & friends", "universalism": "Nature, fairness, the wider world"]
        profile.values = values.map { NamedScore(name: valueNames[$0.key] ?? $0.key, score: round1(100 * $0.value / maxV), detail: valueDetail[$0.key] ?? "") }
            .sorted { $0.score > $1.score }

        // RIASEC from interests + career titles
        var riasec: [String: Double] = ["R": 0, "I": 0, "A": 0, "S": 0, "E": 0, "C": 0]
        for cat in interests.categories { if let def = InterestTaxonomy.byId[cat.id] { riasec[def.riasec, default: 0] += cat.raw } }
        for t in ctx.careerTitles.map({ $0.lowercased() }) {
            if ["engineer", "developer", "programmer", "analyst", "scientist", "research"].contains(where: t.contains) { riasec["I", default: 0] += 20 }
            if ["design", "artist", "writer", "editor", "creative", "photograph"].contains(where: t.contains) { riasec["A", default: 0] += 20 }
            if ["teacher", "nurse", "counsel", "support", "coach", "hr"].contains(where: t.contains) { riasec["S", default: 0] += 20 }
            if ["manager", "founder", "sales", "lead", "director", "head", "marketing"].contains(where: t.contains) { riasec["E", default: 0] += 20 }
            if ["account", "admin", "operations", "clerk", "finance", "audit"].contains(where: t.contains) { riasec["C", default: 0] += 20 }
            if ["technician", "mechanic", "operator", "construction", "electric"].contains(where: t.contains) { riasec["R", default: 0] += 20 }
        }
        riasec["S", default: 0] += a / 10 + e / 20
        riasec["E", default: 0] += e / 15
        riasec["C", default: 0] += c / 12
        riasec["I", default: 0] += o / 15
        riasec["A", default: 0] += o / 15
        let maxR = max(1, riasec.values.max() ?? 1)
        let riasecNames = ["R": "Realistic (hands-on)", "I": "Investigative (thinker)", "A": "Artistic (creator)", "S": "Social (helper)", "E": "Enterprising (persuader)", "C": "Conventional (organizer)"]
        profile.riasec = riasec.map { NamedScore(name: riasecNames[$0.key] ?? $0.key, score: round1(100 * $0.value / maxR), detail: $0.key) }.sorted { $0.score > $1.score }
        profile.hollandCode = profile.riasec.prefix(3).map { $0.detail }.joined()

        // Communication & cognition axes
        func axis(_ name: String, _ left: String, _ right: String, _ z: Double?, _ detail: String) -> StyleAxis? {
            guard let z else { return nil }
            return StyleAxis(name: name, left: left, right: right, value: Stats.clamp(z / 2, -1, 1), detail: detail)
        }
        profile.communication = [
            axis("Message length", "Brief", "Expansive", F["words"]?.z, String(format: "%.1f words per message", language.averageWords)),
            axis("Expressiveness", "Reserved", "Expressive", combine(F["emoji"]?.z, F["exclaim"]?.z), String(format: "%.2f emoji and %.0f%% exclamations per message", language.emojiRate, language.exclamationRate * 100)),
            axis("Formality", "Casual", "Formal", F["formality"]?.z, String(format: "%.0f%% start lowercase, %.0f%% end with a period", language.lowercaseStartRate * 100, language.endsWithPeriodRate * 100)),
            axis("Initiative", "Responsive", "Initiating", F["initiation"]?.z, initiationRatio.map { String(format: "You start %.0f%% of conversations", $0 * 100) } ?? ""),
            axis("Pace", "Unhurried", "Quick to reply", F["replySpeed"]?.z, medianReply.map { String(format: "Median reply %.0f min", $0) } ?? ""),
            axis("Warmth", "Matter-of-fact", "Warm", combine(F["posemo"]?.z, F["gratitude"]?.z, F["warmth"]?.z), String(format: "%.1f positive words per 100", r["posemo"] ?? 0)),
            axis("Curiosity", "Declarative", "Inquisitive", language.messages >= 30 ? Stats.z(language.questionRate, mean: 0.15, sd: 0.1) : nil, String(format: "%.0f%% of messages ask something", language.questionRate * 100))
        ].compactMap { $0 }
        profile.cognitive = [
            axis("Thinking style", "Narrative / personal", "Analytical", hasText ? (language.analyticIndex - 50) / 20 : nil, String(format: "Analytic index %.0f/100", language.analyticIndex)),
            axis("Certainty", "Tentative", "Certain", combine(F["certainty"]?.z, F["tentative"]?.z.map { -$0 }), String(format: "%.1f certain vs %.1f tentative words per 100", r["certainty"] ?? 0, r["tentative"] ?? 0)),
            axis("Time focus", "Past", "Future", hasText ? Stats.z((r["future"] ?? 0) - (r["past"] ?? 0) * 0.5, mean: 0, sd: 0.8) : nil, String(format: "%.1f future vs %.1f past words per 100", r["future"] ?? 0, r["past"] ?? 0)),
            axis("Focus", "Self-focused", "Others-focused", hasText ? Stats.z(((r["we"] ?? 0) + (r["you"] ?? 0)) - (r["i"] ?? 0) * 0.5, mean: 0.6, sd: 1.5) : nil, String(format: "I %.1f · we %.1f · you %.1f per 100", r["i"] ?? 0, r["we"] ?? 0, r["you"] ?? 0))
        ].compactMap { $0 }
        profile.emotions = language.emotions.map { NamedScore(name: $0.key, score: round1($0.value), detail: "per 100 words") }.sorted { $0.score > $1.score }
        profile.chronotype = rhythm.chronotype

        profile.coverage = [
            CoverageItem(name: "Your own words", amount: "\(language.words.formatted()) words", available: language.words >= 150),
            CoverageItem(name: "Conversations", amount: "\(people.count) people · \((ctx.selfMessages + ctx.receivedMessages).formatted()) messages", available: ctx.selfMessages >= 30),
            CoverageItem(name: "Interests & media", amount: "\(ctx.consumptionCount.formatted()) likes, views, listens, searches", available: ctx.consumptionCount >= 30),
            CoverageItem(name: "Daily rhythm", amount: "\(ctx.selfDayCounts.count) active days", available: ctx.selfDayCounts.count >= 30),
            CoverageItem(name: "Planning (calendar/reminders/notes)", amount: "\(ctx.planningCount) items", available: ctx.planningCount >= 10),
            CoverageItem(name: "Health & activity", amount: ctx.stepsDays > 0 || ctx.workouts > 0 ? "\(ctx.stepsDays) days, \(ctx.workouts) workouts" : "Not connected", available: ctx.stepsDays > 7 || ctx.workouts > 3),
            CoverageItem(name: "Self-report questionnaire", amount: profile.hasSelfReport ? "Completed" : "Not taken", available: profile.hasSelfReport)
        ]
        profile.overallConfidence = profile.traits.map { $0.confidence }.reduce(0, +) / Double(max(1, profile.traits.count))
        let sources = ctx.sourceCounts.count
        profile.evidenceSummary = "Based on \(language.words.formatted()) of your own words, \(ctx.selfMessages.formatted()) sent messages, \(people.count) people and \(ctx.total.formatted()) records from \(sources) source\(sources == 1 ? "" : "s")."
        profile.caveats = [
            "These are probabilistic estimates from behaviour and language — not a diagnosis or a fixed label.",
            "Ranges show uncertainty. Narrow ranges mean more independent evidence agrees.",
            "People write differently across apps and audiences; adding more sources makes estimates more stable."
        ]
        if language.words < 1_500 { profile.caveats.insert("Language evidence is still thin (\(language.words) words). Import message exports where you are the sender to sharpen results.", at: 0) }
        if IdentityResolverCheck.noSelf(ctx) { profile.caveats.insert("NEXUS hasn't identified which speaker is you yet. Set it in Settings → Identity so your own messages are analyzed.", at: 0) }
        return profile
    }

    static func combine(_ zs: Double?...) -> Double? {
        let v = zs.compactMap { $0 }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) * 1.2
    }

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    /// Inverse normal CDF (Acklam's approximation).
    static func inversePhi(_ p: Double) -> Double {
        let p = Stats.clamp(p, 0.0001, 0.9999)
        let a = [-39.6968302866538, 220.946098424521, -275.928510446969, 138.357751867269, -30.6647980661472, 2.50662827745924]
        let b = [-54.4760987982241, 161.585836858041, -155.698979859887, 66.8013118877197, -13.2806815528857]
        let c = [-0.00778489400243029, -0.322396458041136, -2.40075827716184, -2.54973253934373, 4.37466414146497, 2.93816398269878]
        let d = [0.00778469570904146, 0.32246712907004, 2.445134137143, 3.75440866190742]
        let pl = 0.02425
        if p < pl {
            let q = sqrt(-2 * log(p))
            return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
        } else if p <= 1 - pl {
            let q = p - 0.5, r = q * q
            return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1)
        } else {
            let q = sqrt(-2 * log(1 - p))
            return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
        }
    }

    static func traitSummary(id: String, name: String, score: Double, drivers: [TraitDriver]) -> String {
        let level = score >= 70 ? "high" : score >= 57 ? "moderately high" : score > 43 ? "middle-of-the-range" : score > 30 ? "moderately low" : "low"
        func phrase(_ d: TraitDriver) -> String { (d.z >= 0 ? "high " : "low ") + d.name.lowercased() }
        let ups = drivers.filter { $0.effect > 0.15 }.prefix(2).map(phrase)
        let downs = drivers.filter { $0.effect < -0.15 }.prefix(2).map(phrase)
        var s = "Your \(name.lowercased()) looks \(level)."
        if !ups.isEmpty { s += " Pushing it up: \(ups.joined(separator: " and "))." }
        if !downs.isEmpty { s += " Pulling it down: \(downs.joined(separator: " and "))." }
        if drivers.isEmpty { s += " There isn't enough evidence yet, so this is a neutral starting point." }
        return s
    }

    static func archetype(o: Double, c: Double, e: Double, a: Double, n: Double) -> (String, String) {
        let ranked = [("O", o), ("C", c), ("E", e), ("A", a), ("S", 100 - n)].sorted { abs($0.1 - 50) > abs($1.1 - 50) }
        let k = Set(ranked.prefix(2).map { $0.0 + ($0.1 >= 50 ? "+" : "-") })
        let table: [(Set<String>, String, String)] = [
            (["O+", "E+"], "The Explorer-Connector", "Curious and sociable — you collect people, places and ideas, and you're energized by sharing them."),
            (["O+", "C+"], "The Visionary Builder", "Imaginative but disciplined — you like big ideas and the structure to make them real."),
            (["O+", "A+"], "The Empathic Creative", "Thoughtful and warm — creativity and care for others shape how you engage."),
            (["E+", "A+"], "The Warm Connector", "People-first and generous — relationships are your engine and your support system."),
            (["C+", "A+"], "The Steady Supporter", "Reliable and kind — others count on you to show up and follow through."),
            (["C+", "S+"], "The Calm Achiever", "Composed and organized — you stay steady and get things done."),
            (["O+", "E-"], "The Deep Thinker", "Inward and curious — you prefer depth over breadth and ideas over small talk."),
            (["E-", "C+"], "The Quiet Strategist", "Reserved and deliberate — you plan carefully and work independently."),
            (["O+", "S-"], "The Sensitive Dreamer", "Imaginative and emotionally attuned — you feel deeply and think in possibilities."),
            (["E+", "C-"], "The Spontaneous Spark", "Social and in-the-moment — you bring energy and adapt on the fly."),
            (["E+", "S+"], "The Confident Catalyst", "Outgoing and steady — you energize groups without getting rattled."),
            (["A-", "C+"], "The Straight Shooter", "Direct and dependable — you value candor and results."),
            (["O-", "C+"], "The Grounded Realist", "Practical and organized — you trust what works and build on it."),
            (["E-", "A+"], "The Loyal Confidant", "Low-key and caring — a small, trusted circle matters more than a big crowd."),
            (["E-", "S-"], "The Reflective Observer", "Quiet and perceptive — you notice a lot and process it inwardly.")
        ]
        for (keys, name, desc) in table where keys.isSubset(of: k) || keys == k { return (name, desc) }
        return ("The Balanced Navigator", "Your traits sit close together — you flex between styles depending on the situation.")
    }
}

enum IdentityResolverCheck {
    static func noSelf(_ ctx: AnalysisContext) -> Bool { ctx.selfMessages == 0 && ctx.receivedMessages > 50 }
}
