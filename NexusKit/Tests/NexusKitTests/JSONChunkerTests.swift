import XCTest
@testable import NexusKit

final class JSONChunkerTests: XCTestCase {
    func testSplitsTopLevelArrayIntoValidSlices() throws {
        var elements: [[String: Any]] = []
        for i in 0..<1_003 {
            elements.append(["title": "Watched \"video\" [\(i)], {curly} \\ back", "n": i, "tags": ["a", "b,c"], "nested": ["x": [1, 2, ["y": "]"]]]])
        }
        let data = try JSONSerialization.data(withJSONObject: elements, options: [.prettyPrinted])
        var seen: [Int] = []
        var chunks = 0
        let handled = try JSONArrayChunker.forEachChunk(data, maxElements: 100) { chunk in
            chunks += 1
            let arr = try XCTUnwrap(try JSONSerialization.jsonObject(with: chunk) as? [[String: Any]])
            XCTAssertLessThanOrEqual(arr.count, 100)
            seen += arr.compactMap { $0["n"] as? Int }
        }
        XCTAssertTrue(handled)
        XCTAssertEqual(chunks, 11)
        XCTAssertEqual(seen, Array(0..<1_003))
    }

    func testHandlesScalarsBomAndEmptyArrays() throws {
        var out: [Any] = []
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("  [ 1 , \"two\" , true , null , 3.5 ]  ".utf8)
        XCTAssertTrue(try JSONArrayChunker.forEachChunk(bom, maxElements: 2) { out += (try JSONSerialization.jsonObject(with: $0) as? [Any]) ?? [] })
        XCTAssertEqual(out.count, 5)
        var calls = 0
        XCTAssertTrue(JSONArrayChunker.forEachChunk(Data("[]".utf8)) { _ in calls += 1 })
        XCTAssertEqual(calls, 0)
    }

    func testObjectsAreLeftToTheNormalParser() {
        XCTAssertFalse(JSONArrayChunker.forEachChunk(Data("{\"a\": [1, 2]}".utf8)) { _ in XCTFail("should not be called") })
    }

    func testLargeMyActivityImportsInSlices() throws {
        // A Google My Activity-style array big enough to take the sliced path.
        var rows: [[String: Any]] = []
        for i in 0..<2_500 {
            rows.append(["header": "YouTube", "title": "Watched Video number \(i)", "titleUrl": "https://www.youtube.com/watch?v=\(i)",
                         "subtitles": [["name": "Channel \(i % 7)"]], "time": "2024-03-\(String(format: "%02d", i % 28 + 1))T10:00:00.000Z",
                         "products": ["YouTube"]])
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chunk-\(UUID().uuidString)", isDirectory: true)
        let file = dir.appendingPathComponent("Takeout/YouTube and YouTube Music/history/watch-history.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: rows).write(to: file)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try VaultStore.inMemory()
        var options = ImportOptions()
        options.chunkedJSONBytes = 10_000 // force slicing for this small fixture
        let summary = try ImportEngine(store: store).run(url: dir, options: options) { _ in }
        XCTAssertEqual(summary.parsed, 2_500)
        XCTAssertEqual(try store.itemCount(), 2_500)
    }
}
