import XCTest
@testable import NexusKit

final class AnalysisTests: XCTestCase {
    /// Deterministic synthetic life: 3 years, 6 friends, Taglish chats, music, YouTube, searches, workouts.
    static func makeStore(messages: Int = 6_000) throws -> VaultStore {
        let store = try VaultStore.inMemory()
        var items: [Item] = []
        var rng = SeededRandom(seed: 42)
        let friends = ["Ana Cruz", "Ben Santos", "Carla Reyes", "Dino Lim", "Ella Tan", "Franco Diaz"]
        let selfLines = ["haha grabe talaga 😂", "sige tara gym later!", "I really love this song", "thanks so much, salamat!", "coding again tonight, deploying the app", "sana makapag travel tayo sa Japan", "I want to learn machine learning this year", "pagod na ako sa work huhu", "basketball tomorrow? 🏀", "omg that's amazing!!", "can't sleep lol", "let's watch the new marvel movie"]
        let theirLines = ["kumusta ka?", "game ka mamaya?", "haha oo nga", "did you see the NBA game?", "miss na kita!", "send pics pls", "ang sarap ng food dito", "anong plano bukas?", "congrats sa new job!", "ingat ka ha"]
        let start = 1_640_995_200.0 // 2022-01-01
        for t in 0..<6 { _ = t }
        for f in friends {
            let tid = "whatsapp:" + StableHash.hex(f)
            try store.upsert(conversations: [Conversation(id: tid, source: .whatsapp, title: f, participants: [f, "Rey"])])
        }
        for i in 0..<messages {
            let fi = min(friends.count - 1, Int(pow(rng.next(), 1.8) * Double(friends.count)))
            let f = friends[fi]
            let tid = "whatsapp:" + StableHash.hex(f)
            let day = Double(i) / Double(messages) * 1_000
            let hour = rng.next() < 0.2 ? 1.0 : 9 + rng.next() * 13
            let ts = start + floor(day) * 86_400 + hour * 3_600 + Double(i % 60) * 30
            let mine = rng.next() < 0.5
            let text = mine ? selfLines[Int(rng.next() * Double(selfLines.count))] : theirLines[Int(rng.next() * Double(theirLines.count))]
            items.append(Item(source: .whatsapp, kind: .message, timestamp: ts, body: text, actor: mine ? "Rey" : f, isSelf: mine, threadId: tid, counterpart: f))
        }
        for i in 0..<1_500 {
            let artists = ["Ben&Ben", "IV of Spades", "Taylor Swift", "Zack Tabudlo"]
            items.append(Item(source: .spotify, kind: .listen, timestamp: start + Double(i) * 50_000, title: "Track \(i % 40)", isSelf: true, counterpart: artists[i % 4], category: "music", value: 200_000))
        }
        for i in 0..<600 {
            let titles = ["Swift tutorial for beginners", "NBA highlights", "How to train a neural network", "Japan travel vlog", "Lo-fi beats to study"]
            items.append(Item(source: .youtube, kind: .watch, timestamp: start + Double(i) * 120_000, title: titles[i % 5], isSelf: true, counterpart: ["Apple Dev", "NBA", "AI Explained", "Travel PH", "Lofi Girl"][i % 5]))
        }
        for i in 0..<200 {
            items.append(Item(source: .google, kind: .search, timestamp: start + Double(i) * 400_000, title: ["best ramen manila", "basketball shoes", "learn python", "cheap flights tokyo"][i % 4], isSelf: true))
        }
        for i in 0..<120 {
            items.append(Item(source: .health, kind: .workout, timestamp: start + Double(i) * 700_000, title: "Running", isSelf: true, category: "workout", value: 35))
        }
        items.append(Item(source: .instagram, kind: .interest, timestamp: nil, title: "Basketball"))
        items.append(Item(source: .instagram, kind: .interest, timestamp: nil, title: "Photography"))
        try store.upsert(items)
        try store.refreshConversationStats()
        try IdentityResolver.setAliases(["Rey"], store: store)
        return store
    }

    func testFullAnalysisProducesCoherentResults() throws {
        let store = try AnalysisTests.makeStore()
        let started = Date()
        let a = try AnalysisEngine(store: store).compute(selfReport: nil)
        let elapsed = Date().timeIntervalSince(started)
        print("analysis of \(a.overview.totalItems) items took \(elapsed)s")
        XCTAssertGreaterThan(a.overview.totalItems, 8_000)
        XCTAssertEqual(a.people.first?.name, "Ana Cruz", "most frequent friend should rank first")
        XCTAssertTrue(a.people.prefix(6).allSatisfy { $0.sent > 0 && $0.received > 0 })
        XCTAssertGreaterThan(a.language.words, 1_000)
        XCTAssertTrue(a.language.languages.contains { $0.name.contains("Taglish") || $0.name == "Filipino" })
        XCTAssertGreaterThan(a.rhythm.lateNightShare, 0.05)
        XCTAssertEqual(a.overview.topArtists.count, 4)
        let interestIds = a.interests.categories.map { $0.id }
        XCTAssertTrue(interestIds.contains("music"))
        XCTAssertTrue(interestIds.contains("basketball"))
        XCTAssertTrue(interestIds.contains("fitness"))
        // Personality sanity
        XCTAssertEqual(a.personality.traits.count, 5)
        for t in a.personality.traits {
            XCTAssertTrue((0...100).contains(t.score), "\(t.name) out of range")
            XCTAssertLessThanOrEqual(t.low, t.score + 0.01)
            XCTAssertGreaterThanOrEqual(t.high, t.score - 0.01)
            XCTAssertFalse(t.drivers.isEmpty, "\(t.name) should have evidence drivers")
        }
        XCTAssertEqual(a.personality.typeCode.count, 4)
        XCTAssertFalse(a.personality.values.isEmpty)
        XCTAssertEqual(a.personality.hollandCode.count, 3)
        XCTAssertFalse(a.personality.communication.isEmpty)
        // Life
        XCTAssertEqual(a.life.wheel.count, LifeDomain.allCases.count)
        XCTAssertFalse(a.life.chapters.isEmpty)
        XCTAssertFalse(a.life.strengths.isEmpty)
        XCTAssertFalse(a.life.directions.isEmpty)
        XCTAssertTrue(a.life.goals.contains { $0.title.lowercased().contains("machine learning") || $0.title.lowercased().contains("travel") })
        // Graph integrity
        let ids = Set(a.graph.nodes.map { $0.id })
        XCTAssertTrue(ids.contains("me"))
        XCTAssertTrue(a.graph.edges.allSatisfy { ids.contains($0.source) && ids.contains($0.target) })
        XCTAssertGreaterThan(a.graph.nodes.filter { $0.kind == .person }.count, 3)
        // Narrative outputs
        XCTAssertFalse(a.synthesis.sections.isEmpty)
        XCTAssertFalse(a.synthesis.profileCard.isEmpty)
        XCTAssertGreaterThan(a.insights.count, 10)
        XCTAssertGreaterThan(a.story.count, 2)
        XCTAssertTrue(a.story.allSatisfy { !$0.pages.isEmpty })
        XCTAssertGreaterThan(a.quiz.count, 3)
        XCTAssertTrue(a.quiz.allSatisfy { $0.answer < $0.options.count })
        XCTAssertGreaterThanOrEqual(a.years.count, 2)
        // Round-trip through cache
        store.saveAnalysis(a, key: "vault")
        let loaded = store.loadAnalysis(VaultAnalysis.self, key: "vault")
        XCTAssertEqual(loaded?.value.people.first?.name, "Ana Cruz")
    }

    func testSelfReportBlendsIntoTraits() throws {
        let store = try AnalysisTests.makeStore(messages: 1_500)
        let answers = [5, 4, 2, 1, 5, 1, 2, 4, 5, 1, 5, 4, 2, 1, 1, 1, 2, 4, 5, 1]
        let a = try AnalysisEngine(store: store).compute(selfReport: answers)
        XCTAssertTrue(a.personality.hasSelfReport)
        let e = a.personality.traits.first { $0.id == "extraversion" }!
        XCTAssertNotNil(e.selfReport)
        XCTAssertGreaterThan(e.selfReport!, 80)
        XCTAssertGreaterThan(e.confidence, a.personality.traits.first { $0.id == "extraversion" }!.confidence - 0.001)
        let scores = MiniIPIP.score(answers)
        XCTAssertEqual(scores.count, 5)
    }

    func testEmptyVaultIsHandled() throws {
        let store = try VaultStore.inMemory()
        let a = try AnalysisEngine(store: store).compute()
        XCTAssertTrue(a.isEmpty)
        XCTAssertEqual(a.personality.traits.count, 5)
        XCTAssertTrue(a.personality.traits.allSatisfy { abs($0.score - 50) < 1 }, "no evidence → neutral prior")
        XCTAssertFalse(a.synthesis.sections.isEmpty)
    }

    func testPersonaStyleAndRetrieval() throws {
        let store = try AnalysisTests.makeStore(messages: 3_000)
        let style = try PersonaAnalyzer.build(store: store, name: "Ana Cruz", isSelf: false)
        XCTAssertGreaterThan(style.messageCount, 100)
        XCTAssertFalse(style.exchanges.isEmpty)
        XCTAssertTrue(style.languageMix.contains("Taglish") || style.languageMix.contains("Filipino"))
        let similar = PersonaAnalyzer.similarExchanges(style, to: "basketball tomorrow?")
        XCTAssertFalse(similar.isEmpty)
        let me = try PersonaAnalyzer.build(store: store, name: "Rey", isSelf: true)
        XCTAssertGreaterThan(me.messageCount, 100)
        XCTAssertEqual(me.laughStyle != nil, true)
        let styled = PersonaAnalyzer.stylize("Hello there. I'm fine.", style: me)
        XCTAssertFalse(styled.isEmpty)
    }

    func testContextBuilderFindsRelevantRecords() throws {
        let store = try AnalysisTests.makeStore(messages: 2_000)
        let a = try AnalysisEngine(store: store).compute()
        let ctx = ContextBuilder.build(question: "What do I talk about with Ben about basketball?", store: store, analysis: a)
        XCTAssertEqual(ctx.people.first?.name, "Ben Santos")
        XCTAssertFalse(ctx.evidence.isEmpty)
        XCTAssertTrue(ctx.text.contains("PERSON Ben Santos"))
        XCTAssertLessThan(ctx.text.count, 4_000)
    }

    func testSentimentLexicon() {
        XCTAssertGreaterThan(Lexicon.sentiment("I love this, so happy!"), 0.5)
        XCTAssertLessThan(Lexicon.sentiment("this is terrible and I hate it"), -0.4)
        XCTAssertLessThan(Lexicon.sentiment("not good"), 0)
        XCTAssertGreaterThan(Lexicon.sentiment("ang saya grabe 😂"), 0.2)
        XCTAssertEqual(Lexicon.sentiment("the table is brown"), 0)
    }
}

struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
