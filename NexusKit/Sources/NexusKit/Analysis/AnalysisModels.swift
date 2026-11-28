import Foundation

public struct NamedCount: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var count: Int
    public var id: String { name }
    public init(name: String, count: Int) { self.name = name; self.count = count }
}

public struct NamedScore: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var score: Double
    public var detail: String
    public var id: String { name }
    public init(name: String, score: Double, detail: String = "") { self.name = name; self.score = score; self.detail = detail }
}

public struct TimePoint: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var date: Double
    public var count: Int
    public var selfCount: Int
    public var sentiment: Double?
    public var id: String { key }
}

public struct Evidence: Codable, Hashable, Sendable, Identifiable {
    public var text: String
    public var itemId: String?
    public var source: String?
    public var date: Double?
    public var id: String { (itemId ?? "") + text }
    public init(text: String, itemId: String? = nil, source: String? = nil, date: Double? = nil) {
        self.text = text; self.itemId = itemId; self.source = source; self.date = date
    }
}

public struct Overview: Codable, Sendable {
    public var totalItems = 0
    public var sources: [NamedCount] = []
    public var kinds: [NamedCount] = []
    public var firstDate: Double?
    public var lastDate: Double?
    public var activeDays = 0
    public var longestStreak = 0
    public var monthly: [TimePoint] = []
    public var heatmap: [[Int]] = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    public var selfMessages = 0
    public var receivedMessages = 0
    public var wordsWritten = 0
    public var conversations = 0
    public var topWords: [NamedCount] = []
    public var topPhrases: [NamedCount] = []
    public var topEmojis: [NamedCount] = []
    public var topHashtags: [NamedCount] = []
    public var topArtists: [NamedCount] = []
    public var topTracks: [NamedCount] = []
    public var topChannels: [NamedCount] = []
    public var topSearches: [NamedCount] = []
    public var topPlaces: [NamedCount] = []
    public var topCommunities: [NamedCount] = []
    public var topTitles: [NamedCount] = []
    public var busiestDay: NamedCount?
    public var averageSentiment = 0.0
    public var listeningHours = 0.0
    public var watchCount = 0
    public init() {}
}

public struct PersonStat: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var sources: [String]
    public var total: Int
    public var sent: Int
    public var received: Int
    public var first: Double?
    public var last: Double?
    public var initiatedBySelf: Int
    public var initiatedByThem: Int
    public var replyMinutesSelf: Double?
    public var replyMinutesThem: Double?
    public var sentimentToThem: Double
    public var sentimentFromThem: Double
    public var lateNightShare: Double
    public var topWords: [String]
    public var topEmojis: [String]
    public var sharedInterests: [String]
    public var closeness: Double
    public var tier: String
    public var monthly: [NamedCount]
    public var threadIds: [String]
    public var isGroupOnly: Bool
}

public struct LanguageProfile: Codable, Sendable {
    public var words = 0
    public var messages = 0
    public var uniqueWords = 0
    public var vocabularyRichness = 0.0
    public var averageWords = 0.0
    public var averageWordLength = 0.0
    public var longWordShare = 0.0
    public var categoryRates: [String: Double] = [:]
    public var questionRate = 0.0
    public var exclamationRate = 0.0
    public var emojiRate = 0.0
    public var capsRate = 0.0
    public var lowercaseStartRate = 0.0
    public var endsWithPeriodRate = 0.0
    public var laughRate = 0.0
    public var languages: [NamedCount] = []
    public var sentimentMean = 0.0
    public var sentimentSD = 0.0
    public var positiveShare = 0.0
    public var negativeShare = 0.0
    public var analyticIndex = 50.0
    public var cloutIndex = 50.0
    public var authenticityIndex = 50.0
    public var toneIndex = 50.0
    public var emotions: [String: Double] = [:]
    public var timeFocus: [String: Double] = [:]
    public var moodByWeekday: [Double] = Array(repeating: 0, count: 7)
    public init() {}
}

public struct RhythmProfile: Codable, Sendable {
    public var hourly: [Double] = Array(repeating: 0, count: 24)
    public var weekday: [Double] = Array(repeating: 0, count: 7)
    public var peakHour = 12
    public var chronotype = "Unknown"
    public var lateNightShare = 0.0
    public var weekendShare = 0.0
    public var regularity = 0.5
    public var activeDaysPerWeek = 0.0
    public var averageSleepHours: Double?
    public var averageSteps: Double?
    public var workoutsPerMonth: Double?
    public var planningItemsPerMonth: Double?
    public init() {}
}

public struct InterestScore: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var symbol: String
    public var score: Double
    public var raw: Double
    public var signals: Int
    public var sources: [String]
    public var trend: Double
    public var evidence: [Evidence]
    public var entities: [NamedCount]
    public var domain: String
    public var firstSeen: Double?
    public var lastSeen: Double?
}

public struct InterestProfile: Codable, Sendable {
    public var categories: [InterestScore] = []
    public var diversity = 0.0
    public var platformTopics: [NamedCount] = []
    public var entities: [NamedCount] = []
    public init() {}
}

public struct TraitDriver: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var value: String
    public var z: Double
    public var weight: Double
    public var effect: Double
    public var id: String { name }
}

public struct TraitEstimate: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var score: Double
    public var low: Double
    public var high: Double
    public var confidence: Double
    public var confidenceLabel: String
    public var observed: Double
    public var selfReport: Double?
    public var drivers: [TraitDriver]
    public var summary: String
    public var highMeaning: String
    public var lowMeaning: String
}

public struct StyleAxis: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var left: String
    public var right: String
    public var value: Double
    public var detail: String
    public var id: String { name }
}

public struct CoverageItem: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var amount: String
    public var available: Bool
    public var id: String { name }
}

public struct PersonalityProfile: Codable, Sendable {
    public var traits: [TraitEstimate] = []
    public var typeCode = "XXXX"
    public var typeClarity: [String: Double] = [:]
    public var archetype = "The Explorer"
    public var archetypeDescription = ""
    public var values: [NamedScore] = []
    public var riasec: [NamedScore] = []
    public var hollandCode = ""
    public var communication: [StyleAxis] = []
    public var cognitive: [StyleAxis] = []
    public var emotions: [NamedScore] = []
    public var chronotype = ""
    public var coverage: [CoverageItem] = []
    public var overallConfidence = 0.0
    public var evidenceSummary = ""
    public var contradictions: [String] = []
    public var caveats: [String] = []
    public var hasSelfReport = false
    public init() {}
}

public struct Finding: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var evidence: [String]
    public var confidence: Double
    public var symbol: String
    public init(title: String, detail: String, evidence: [String] = [], confidence: Double, symbol: String = "sparkles") {
        self.id = StableHash.hex(title)
        self.title = title; self.detail = detail; self.evidence = evidence; self.confidence = confidence; self.symbol = symbol
    }
}

public struct Direction: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var why: String
    public var steps: [String]
    public var fit: Double
    public var domain: String
    public init(title: String, why: String, steps: [String], fit: Double, domain: String) {
        self.id = StableHash.hex(title)
        self.title = title; self.why = why; self.steps = steps; self.fit = fit; self.domain = domain
    }
}

public struct DomainScore: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var symbol: String
    public var attention: Double
    public var sentiment: Double
    public var trend: Double
    public var signals: Int
}

public struct LifeChapter: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var start: Double
    public var end: Double
    public var summary: String
    public var people: [String]
    public var interests: [String]
    public var sources: [String]
    public var mood: Double
    public var activity: Int
    public var highlights: [Evidence]
}

public struct LifeAnalysis: Codable, Sendable {
    public var wheel: [DomainScore] = []
    public var chapters: [LifeChapter] = []
    public var strengths: [Finding] = []
    public var growthAreas: [Finding] = []
    public var goals: [Finding] = []
    public var directions: [Direction] = []
    public var risks: [Finding] = []
    public var recentChanges: [Finding] = []
    public var currentChapter = ""
    public var lifeSummary = ""
    public init() {}
}

public struct GraphNode: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case me, interest, entity, person, place, domain, source }
    public var id: String
    public var label: String
    public var kind: Kind
    public var weight: Double
    public var group: Int
    public var detail: String
    public var symbol: String
    public var evidence: [Evidence]
}

public struct GraphEdge: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var source: String
    public var target: String
    public var weight: Double
    public var label: String
}

public struct KnowledgeGraph: Codable, Sendable {
    public var nodes: [GraphNode] = []
    public var edges: [GraphEdge] = []
    public init() {}
}

public struct SynthesisSection: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    public var body: String
    public var symbol: String
    public var confidence: Double
    public var id: String { title }
}

public struct Synthesis: Codable, Sendable {
    public var headline = ""
    public var sections: [SynthesisSection] = []
    public var keyFacts: [String] = []
    public var profileCard = ""
    public init() {}
}

public struct InsightCard: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var value: String
    public var detail: String
    public var symbol: String
    public var category: String
    public init(title: String, value: String, detail: String, symbol: String, category: String) {
        self.id = StableHash.hex(title + value)
        self.title = title; self.value = value; self.detail = detail; self.symbol = symbol; self.category = category
    }
}

public struct YearReview: Codable, Hashable, Sendable, Identifiable {
    public var year: Int
    public var total: Int
    public var messagesSent: Int
    public var topPeople: [NamedCount]
    public var topArtists: [NamedCount]
    public var topWords: [NamedCount]
    public var topInterests: [NamedCount]
    public var topPlaces: [NamedCount]
    public var busiestMonth: String
    public var newPeople: Int
    public var mood: Double
    public var highlights: [String]
    public var id: Int { year }
}

public struct StoryScene: Codable, Hashable, Sendable {
    public var season: String
    public var timeOfDay: String
    public var mood: String
    public var setting: String
    public var companion: String
}

public struct StoryChapter: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var pages: [String]
    public var scene: StoryScene
    public var facts: [Evidence]
    public var start: Double?
    public var end: Double?
}

public struct QuizQuestion: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var question: String
    public var options: [String]
    public var answer: Int
    public var explanation: String
}

/// Everything NEXUS knows, computed in one background pass and cached for instant launch.
public struct VaultAnalysis: Codable, Sendable {
    public var dataVersion = 0
    public var computedAt = 0.0
    public var overview = Overview()
    public var people: [PersonStat] = []
    public var language = LanguageProfile()
    public var rhythm = RhythmProfile()
    public var interests = InterestProfile()
    public var personality = PersonalityProfile()
    public var life = LifeAnalysis()
    public var graph = KnowledgeGraph()
    public var synthesis = Synthesis()
    public var insights: [InsightCard] = []
    public var years: [YearReview] = []
    public var story: [StoryChapter] = []
    public var quiz: [QuizQuestion] = []
    public var goalStatements: [Evidence] = []
    public var isEmpty: Bool { overview.totalItems == 0 }
    public init() {}
}
