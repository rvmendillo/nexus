import XCTest
import NexusKit
@testable import NEXUS

final class AppSmokeTests: XCTestCase {
    func testCoreVersionIsLinked() {
        XCTAssertFalse(NexusKitInfo.version.isEmpty)
    }

    func testChatFormatRendersPrompt() {
        let prompt = ChatFormat.llama3.render([.system("S"), .user("U")])
        XCTAssertTrue(prompt.hasSuffix("<|start_header_id|>assistant<|end_header_id|>\n\n"))
    }
}
