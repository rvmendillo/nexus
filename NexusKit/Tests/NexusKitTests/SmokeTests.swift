import XCTest
import GRDB
@testable import NexusKit

final class SmokeTests: XCTestCase {
    func testVersion() { XCTAssertEqual(NexusKitInfo.version, "3.0.0") }
    func testFTS5() throws {
        let q = try DatabaseQueue()
        try q.write { db in
            try db.execute(sql: "CREATE VIRTUAL TABLE t USING fts5(body, tokenize='unicode61 remove_diacritics 2')")
            try db.execute(sql: "INSERT INTO t(body) VALUES ('hello world'), ('kumusta ka na')")
            let n = try Int.fetchOne(db, sql: "SELECT count(*) FROM t WHERE t MATCH 'kumusta'")
            XCTAssertEqual(n, 1)
        }
    }
}
