import XCTest
import NexusKit
@testable import NEXUS

final class AppSmokeTests: XCTestCase {
    @MainActor
    func testCoreVersionIsLinked() {
        XCTAssertFalse(NexusKitInfo.version.isEmpty)
    }

    @MainActor
    func testModelCatalogIsConsistent() {
        let ids = ModelCatalog.presets.map { $0.id }
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate model ids")
        for m in ModelCatalog.presets {
            XCTAssertGreaterThan(m.bytes, 100_000_000, m.id)
            XCTAssertEqual(m.sha256.count, 64, m.id)
            XCTAssertTrue(m.url.absoluteString.hasPrefix("https://huggingface.co/"), m.id)
            if m.mmprojFile != nil { XCTAssertNotNil(m.mmprojBytes, m.id); XCTAssertEqual(m.mmprojSHA256?.count, 64, m.id) }
        }
        XCTAssertNotNil(ModelCatalog.preset(ModelCatalog.defaultChatModelID))
    }

    @MainActor
    func testFitKeepsSystemPromptAndNewestTurns() {
        let turns: [ChatTurn] = [.system("S")] + (0..<20).map { .user(String(repeating: "x", count: 500) + "\($0)") }
        let fitted = AIHub.fit(turns, maxCharacters: 2_000)
        XCTAssertEqual(fitted.first?.role, .system)
        XCTAssertTrue(fitted.last?.content.hasSuffix("19") ?? false)
        XCTAssertLessThanOrEqual(fitted.map { $0.content.count }.reduce(0, +), 2_600)
    }

    @MainActor
    func testRGBConversion() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20))
        let img = renderer.image { ctx in UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20)) }
        let rgb = RGBImage(image: img, maxDimension: 896)
        XCTAssertNotNil(rgb)
        XCTAssertEqual(rgb!.pixels.count, rgb!.width * rgb!.height * 3)
        XCTAssertGreaterThan(rgb!.pixels[0], 200)
    }

    @MainActor
    func testLifeReportPDFFromSampleLife() throws {
        let store = try VaultStore.inMemory()
        try DemoData.load(into: store)
        let analysis = try AnalysisEngine(store: store).compute(selfReport: nil)
        let url = try LifeReport.make(analysis: analysis, narrative: "A short summary of the year.", name: "Alex Rivera")
        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: Array("%PDF".utf8)))
        let pages = CGPDFDocument(url as CFURL)?.numberOfPages ?? 0
        XCTAssertGreaterThanOrEqual(pages, 2, "a full report spans several pages")
        try? FileManager.default.removeItem(at: url)
    }

    @MainActor
    func testStagingMovesPrivateCopiesAndKeepsNamesUnique() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pick-\(UUID().uuidString).zip")
        try Data("PK".utf8).write(to: tmp)
        XCTAssertTrue(AppState.isPrivateCopy(tmp))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keep-\(UUID().uuidString)", isDirectory: true)
        let first = AppState.uniqueDestination(for: "export.zip", in: folder)
        let moved = try AppState.stage(tmp, to: first, move: true)
        XCTAssertEqual(moved.lastPathComponent, "export.zip")
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path), "a private copy is moved, not duplicated")
        XCTAssertEqual(AppState.uniqueDestination(for: "export.zip", in: folder).lastPathComponent, "export 2.zip")
        try? FileManager.default.removeItem(at: folder)
    }

    @MainActor
    func testBadgesAndShareableInsightFromSampleLife() throws {
        let store = try VaultStore.inMemory()
        try DemoData.load(into: store)
        let analysis = try AnalysisEngine(store: store).compute(selfReport: nil)
        let badges = BadgeBook.badges(for: analysis)
        XCTAssertGreaterThanOrEqual(badges.count, 12)
        XCTAssertTrue(badges.contains { $0.earned }, "the sample life should earn some badges")
        XCTAssertTrue(badges.allSatisfy { (0...1).contains($0.progress) })
        let card = try XCTUnwrap(analysis.insights.first)
        let image = try XCTUnwrap(ShareableInsightCard.render(card))
        XCTAssertEqual(image.size.width * image.scale, 1080, accuracy: 1)
    }

    @MainActor
    func testMarkdownBlocksRender() {
        _ = MarkdownText(text: "# Title\n- a\n- b\n1. one\n```\ncode\n```\n> quote\nplain **bold**").body
    }
}
