import XCTest
@testable import NexusKit

final class DemoDataTests: XCTestCase {
    func testDemoLifeLoadsIdempotentlyAndAnalyzes() throws {
        let store = try VaultStore.inMemory()
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let first = try DemoData.load(into: store, now: now)
        XCTAssertGreaterThan(first.inserted, 8_000)
        XCTAssertTrue(DemoData.isLoaded(in: store))
        let again = try DemoData.load(into: store, now: now)
        XCTAssertEqual(again.inserted, 0, "loading sample data twice must not duplicate")
        XCTAssertEqual(try store.itemCount(), first.inserted)

        let a = try AnalysisEngine(store: store).compute(selfReport: nil)
        XCTAssertEqual(a.people.first?.name, "Maya Santos")
        XCTAssertTrue(a.interests.categories.contains { $0.id == "basketball" })
        XCTAssertTrue(a.interests.categories.contains { $0.id == "music" })
        XCTAssertGreaterThan(a.graph.nodes.count, 10)
        XCTAssertFalse(a.story.isEmpty)
        XCTAssertFalse(a.synthesis.headline.isEmpty)
        XCTAssertEqual(a.personality.traits.count, 5)
    }

    func testDemoRemovalKeepsRealData() throws {
        let store = try VaultStore.inMemory()
        try store.upsert([Item(source: .journal, kind: .journal, timestamp: 1_700_000_000, body: "real entry", actor: "You", isSelf: true, identity: ["journal", "1"])])
        try DemoData.load(into: store)
        try DemoData.remove(from: store)
        XCTAssertFalse(DemoData.isLoaded(in: store))
        XCTAssertEqual(try store.itemCount(), 1)
        XCTAssertTrue(try store.conversations().isEmpty)
    }
}
