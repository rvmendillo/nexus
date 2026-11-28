import XCTest
@testable import NexusKit

final class PrintSampleTests: XCTestCase {
    func testPrintSample() throws {
        let mode = ProcessInfo.processInfo.environment["NEXUS_PRINT_SAMPLE"]
        guard mode == "1" || mode == "demo" else { return }
        let store: VaultStore
        if mode == "demo" { store = try VaultStore.inMemory(); try DemoData.load(into: store) } else { store = try AnalysisTests.makeStore() }
        let a = try AnalysisEngine(store: store).compute()
        print("HEADLINE:", a.synthesis.headline)
        for s in a.synthesis.sections { print("##", s.title, "\n", s.body) }
        for t in a.personality.traits { print("TRAIT", t.name, t.score, t.low, t.high, t.confidenceLabel, "|", t.summary) }
        print("TYPE", a.personality.typeCode, a.personality.archetype, a.personality.hollandCode)
        print("VALUES", a.personality.values.prefix(4).map { "\($0.name) \($0.score)" })
        print("STRENGTHS", a.life.strengths.map { $0.title })
        print("GROWTH", a.life.growthAreas.map { $0.title })
        print("GOALS", a.life.goals.map { $0.title })
        print("DIRECTIONS", a.life.directions.map { $0.title })
        print("CHAPTERS", a.life.chapters.map { $0.title })
        print("STORY", a.story.map { $0.title })
        print("INSIGHTS", a.insights.prefix(8).map { "\($0.title): \($0.value)" })
        print("PROFILE CARD\n", a.synthesis.profileCard)
        print("GRAPH", a.graph.nodes.count, "nodes", a.graph.edges.count, "edges")
    }
}
