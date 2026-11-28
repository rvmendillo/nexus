import XCTest
import ZIPFoundation
@testable import NexusKit

final class ParserCoverageTests: XCTestCase {
    var dir: URL!
    var store: VaultStore!
    var engine: ImportEngine!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-cov-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = try VaultStore.inMemory()
        engine = ImportEngine(store: store)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    @discardableResult
    func importText(_ name: String, _ text: String) throws -> ImportSummary {
        let url = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return try engine.run(url: url) { _ in }
    }

    func items(_ sql: String) throws -> [Item] { try store.items(sql: sql) }

    func testTwitterArchiveZip() throws {
        let root = dir.appendingPathComponent("twitter-archive")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("data"), withIntermediateDirectories: true)
        try #"window.YTD.account.part0 = [{"account":{"username":"rey","accountId":"42","accountDisplayName":"Rey M"}}]"#.write(to: root.appendingPathComponent("data/account.js"), atomically: true, encoding: .utf8)
        try #"window.YTD.tweets.part0 = [{"tweet":{"full_text":"Learning SwiftUI today #ios","created_at":"Wed Oct 10 20:19:24 +0000 2018","entities":{"hashtags":[{"text":"ios"}]}}},{"tweet":{"full_text":"RT @x: cool","created_at":"Thu Oct 11 20:19:24 +0000 2018"}}]"#.write(to: root.appendingPathComponent("data/tweets.js"), atomically: true, encoding: .utf8)
        try #"window.YTD.direct_messages.part0 = [{"dmConversation":{"conversationId":"42-7","messages":[{"messageCreate":{"senderId":"7","recipientId":"42","text":"yo","createdAt":"2020-01-01T10:00:00.000Z"}},{"messageCreate":{"senderId":"42","recipientId":"7","text":"hey!","createdAt":"2020-01-01T10:01:00.000Z"}}]}}]"#.write(to: root.appendingPathComponent("data/direct-messages.js"), atomically: true, encoding: .utf8)
        try #"window.YTD.personalization.part0 = [{"p13nData":{"interests":{"interests":[{"name":"Technology","isDisabled":false},{"name":"Hidden","isDisabled":true}]}}}]"#.write(to: root.appendingPathComponent("data/personalization.js"), atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("twitter.zip")
        try FileManager.default.zipItem(at: root, to: zip)
        let s = try engine.run(url: zip) { _ in }
        XCTAssertEqual(s.sources, ["twitter"])
        XCTAssertEqual(try items("SELECT * FROM item WHERE kind='post'").first?.category, "ios")
        XCTAssertEqual(try items("SELECT * FROM item WHERE kind='like'").count, 1)
        let dms = try items("SELECT * FROM item WHERE kind='message' ORDER BY timestamp")
        XCTAssertEqual(dms.map { $0.isSelf }, [false, true])
        XCTAssertEqual(try items("SELECT * FROM item WHERE kind='interest'").map { $0.title }, ["Technology"])
    }

    func testTikTokSnapchatDiscord() throws {
        try importText("user_data_tiktok.json", #"{"Activity":{"Search History":{"SearchList":[{"Date":"2024-02-01 10:00:00","SearchTerm":"pasta recipe"}]},"Video Browsing History":{"VideoList":[{"Date":"2024-02-01 11:00:00","Link":"https://tiktok.com/v/1"}]}},"Direct Messages":{"Chat History":{"ChatHistory":{"Chat History with ana:":[{"Date":"2024-02-01 12:00:00","From":"ana","Content":"lol"},{"Date":"2024-02-01 12:01:00","From":"me","Content":"haha"}]}}}}"#)
        XCTAssertEqual(try items("SELECT * FROM item WHERE source='tiktok' AND kind='search'").first?.title, "pasta recipe")
        let tkMsgs = try items("SELECT * FROM item WHERE source='tiktok' AND kind='message' ORDER BY timestamp")
        XCTAssertEqual(tkMsgs.map { $0.isSelf }, [false, true])

        let snapRoot = dir.appendingPathComponent("snap/json")
        try FileManager.default.createDirectory(at: snapRoot, withIntermediateDirectories: true)
        try #"{"bestie":[{"From":"bestie","Media Type":"TEXT","Created":"2024-03-01 10:00:00 UTC","Content":"see u","IsSender":false},{"From":"me","Media Type":"TEXT","Created":"2024-03-01 10:01:00 UTC","Content":"ok!","IsSender":true}]}"#.write(to: snapRoot.appendingPathComponent("chat_history.json"), atomically: true, encoding: .utf8)
        try #"{"Interest Categories":["Comedy","Fitness"]}"#.write(to: snapRoot.appendingPathComponent("user_profile.json"), atomically: true, encoding: .utf8)
        _ = try engine.run(url: dir.appendingPathComponent("snap")) { _ in }
        XCTAssertEqual(try items("SELECT * FROM item WHERE source='snapchat' AND kind='message'").count, 2)
        XCTAssertEqual(Set(try items("SELECT * FROM item WHERE source='snapchat' AND kind='interest'").compactMap { $0.title }), ["Comedy", "Fitness"])

        let ch = dir.appendingPathComponent("package/messages/c123")
        try FileManager.default.createDirectory(at: ch, withIntermediateDirectories: true)
        try #"{"id":"123","type":0,"name":"general","guild":{"id":"9","name":"Gamers"}}"#.write(to: ch.appendingPathComponent("channel.json"), atomically: true, encoding: .utf8)
        try #"[{"ID":1,"Timestamp":"2024-01-01 10:00:00","Contents":"gg everyone","Attachments":""}]"#.write(to: ch.appendingPathComponent("messages.json"), atomically: true, encoding: .utf8)
        _ = try engine.run(url: dir.appendingPathComponent("package")) { _ in }
        let disc = try items("SELECT * FROM item WHERE source='discord'")
        XCTAssertEqual(disc.first?.body, "gg everyone")
        XCTAssertEqual(disc.first?.isSelf, true)
        XCTAssertEqual(try store.conversations().first { $0.source == "discord" }?.title, "Gamers · #general")
    }

    func testLinkedInRedditCSVs() throws {
        try importText("Connections.csv", "Notes:\n\"When exporting your connection data...\"\n\nFirst Name,Last Name,URL,Email Address,Company,Position,Connected On\nAna,Cruz,https://linkedin.com/in/ana,,Acme,Designer,05 Jan 2023\n")
        let conn = try items("SELECT * FROM item WHERE source='linkedin'")
        XCTAssertEqual(conn.first?.title, "Ana Cruz")
        XCTAssertEqual(conn.first?.category, "Designer @ Acme")
        XCTAssertNotNil(conn.first?.timestamp)
        try importText("comments.csv", "id,permalink,date,ip,subreddit,gildings,link,parent,body,media\nabc,/r/swift/comments/x,2024-01-01 10:00:00 UTC,,swift,0,,,Great answer!,\n")
        let rc = try items("SELECT * FROM item WHERE source='reddit'")
        XCTAssertEqual(rc.first?.kind, "comment")
        XCTAssertEqual(rc.first?.counterpart, "r/swift")
    }

    func testGoogleLocationChromeKeepAndMyActivityGemini() throws {
        try importText("2023_JANUARY.json", #"{"timelineObjects":[{"placeVisit":{"location":{"latitudeE7":145547000,"longitudeE7":1210244000,"name":"BGC High Street","address":"Taguig"},"duration":{"startTimestamp":"2023-01-05T10:00:00Z","endTimestamp":"2023-01-05T12:00:00Z"}}},{"activitySegment":{"duration":{"startTimestamp":"2023-01-05T09:30:00Z"},"distance":5000,"activityType":"IN_PASSENGER_VEHICLE"}}]}"#)
        let place = try items("SELECT * FROM item WHERE kind='location'").first
        XCTAssertEqual(place?.title, "BGC High Street")
        XCTAssertEqual(place?.lat ?? 0, 14.5547, accuracy: 0.0001)
        XCTAssertEqual(place?.value ?? 0, 120, accuracy: 0.1)
        try importText("Timeline.json", #"{"semanticSegments":[{"startTime":"2024-05-01T08:00:00.000+08:00","endTime":"2024-05-01T09:00:00.000+08:00","visit":{"topCandidate":{"placeId":"p1","semanticType":"HOME","placeLocation":{"latLng":"14.55°, 121.02°"}}}}]}"#)
        XCTAssertEqual(try items("SELECT * FROM item WHERE category='HOME'").first?.lat ?? 0, 14.55, accuracy: 0.001)
        try importText("BrowserHistory.json", #"{"Browser History":[{"title":"Swift.org","url":"https://swift.org","time_usec":1700000000000000},{"title":"x","url":"chrome://settings","time_usec":1700000000000000}]}"#)
        XCTAssertEqual(try items("SELECT * FROM item WHERE category='Chrome'").count, 1)
        try importText("Keep/note.json", #"{"title":"Groceries","textContent":"","listContent":[{"text":"eggs","isChecked":true}],"isTrashed":false,"userEditedTimestampUsec":1700000000000000,"labels":[{"name":"Home"}]}"#)
        XCTAssertEqual(try items("SELECT * FROM item WHERE kind='note'").first?.category, "Home")
        try importText("MyActivity.json", #"[{"header":"Gemini Apps","title":"Prompted How do I learn Swift?","time":"2024-06-01T10:00:00Z","products":["Gemini Apps"]}]"#)
        let gem = try items("SELECT * FROM item WHERE source='gemini'").first
        XCTAssertEqual(gem?.kind, "aiChat")
        XCTAssertEqual(gem?.title, "How do I learn Swift?")
    }

    func testAppleHealthXMLAggregatesDaily() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <HealthData locale="en_US">
         <Record type="HKQuantityTypeIdentifierStepCount" unit="count" startDate="2024-01-01 08:00:00 +0800" endDate="2024-01-01 09:00:00 +0800" value="3000"/>
         <Record type="HKQuantityTypeIdentifierStepCount" unit="count" startDate="2024-01-01 18:00:00 +0800" endDate="2024-01-01 19:00:00 +0800" value="2500"/>
         <Record type="HKQuantityTypeIdentifierRestingHeartRate" unit="count/min" startDate="2024-01-01 08:00:00 +0800" endDate="2024-01-01 08:00:00 +0800" value="60"/>
         <Record type="HKQuantityTypeIdentifierRestingHeartRate" unit="count/min" startDate="2024-01-01 20:00:00 +0800" endDate="2024-01-01 20:00:00 +0800" value="64"/>
         <Record type="HKCategoryTypeIdentifierSleepAnalysis" startDate="2024-01-01 23:00:00 +0800" endDate="2024-01-02 06:30:00 +0800" value="HKCategoryValueSleepAnalysisAsleepCore"/>
         <Workout workoutActivityType="HKWorkoutActivityTypeRunning" duration="30" durationUnit="min" startDate="2024-01-01 06:00:00 +0800" endDate="2024-01-01 06:30:00 +0800"/>
        </HealthData>
        """
        let folder = dir.appendingPathComponent("apple_health_export")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try xml.write(to: folder.appendingPathComponent("export.xml"), atomically: true, encoding: .utf8)
        _ = try engine.run(url: folder) { _ in }
        XCTAssertEqual(try items("SELECT * FROM item WHERE title='Steps'").first?.value, 5500)
        XCTAssertEqual(try items("SELECT * FROM item WHERE title='Resting heart rate'").first?.value, 62)
        XCTAssertEqual(try items("SELECT * FROM item WHERE title='Sleep (hours)'").first?.value ?? 0, 7.5, accuracy: 0.01)
        XCTAssertEqual(try items("SELECT * FROM item WHERE kind='workout'").first?.title, "Running")
    }

    func testMboxAndClaudeAndLegacy() throws {
        try importText("mail.mbox", """
        From 1@x Mon Jan 01 00:00:00 2024
        From: Ana <ana@example.com>
        To: Rey <rey@example.com>
        Subject: =?UTF-8?B?SGVsbG8g8J+Ri4==?=
        Date: Mon, 1 Jan 2024 10:00:00 +0000
        Message-ID: <a1@x>
        Content-Type: text/plain; charset=utf-8

        Hi Rey, see you soon.

        From 2@x Mon Jan 01 00:00:00 2024
        From: Rey <rey@example.com>
        To: Ana <ana@example.com>
        Subject: Re: Hello
        Date: Mon, 1 Jan 2024 11:00:00 +0000
        X-Gmail-Labels: Sent
        Message-ID: <a2@x>
        Content-Type: text/plain

        Sounds good!
        """)
        let mails = try items("SELECT * FROM item WHERE kind='email' ORDER BY timestamp")
        XCTAssertEqual(mails.count, 2)
        XCTAssertTrue(mails[0].title?.hasPrefix("Hello") ?? false)
        XCTAssertEqual(mails[0].actor, "Ana")
        XCTAssertEqual(mails[1].isSelf, true)

        try importText("claude/conversations.json", #"[{"uuid":"u1","name":"Trip","created_at":"2024-01-01T10:00:00Z","chat_messages":[{"uuid":"m1","sender":"human","text":"Plan Siargao","created_at":"2024-01-01T10:00:00Z"},{"uuid":"m2","sender":"assistant","text":"","content":[{"type":"text","text":"Day 1..."}],"created_at":"2024-01-01T10:00:05Z"}]}]"#)
        let cl = try items("SELECT * FROM item WHERE source='claude' ORDER BY timestamp")
        XCTAssertEqual(cl.map { $0.isSelf }, [true, false])
        XCTAssertEqual(cl[1].body, "Day 1...")

        try importText("nexus-vault.json", #"[{"id":"r1","source":"Instagram ZIP","kind":"message","timestamp":700000000,"title":"Chat","text":"old message","metadata":{"sender":"Ana"}}]"#)
        let legacy = try items("SELECT * FROM item WHERE body='old message'").first
        XCTAssertEqual(legacy?.source, "instagram")
        XCTAssertEqual(legacy?.actor, "Ana")
        XCTAssertEqual(legacy?.timestamp ?? 0, 700_000_000 + 978_307_200, accuracy: 1)
    }

    func testGenericCSVAndJSONFallbacks() throws {
        try importText("my_log.csv", "Date,Note,Mood\n2024-01-01,Started journaling,good\n2024-01-02,Went hiking,great\n")
        let rows = try items("SELECT * FROM item WHERE category='my_log' ORDER BY timestamp")
        XCTAssertEqual(rows.map { $0.title }, ["Started journaling", "Went hiking"])
        try importText("data.json", #"{"entries":[{"created_at":"2024-02-02T10:00:00Z","text":"Some event happened"}]}"#)
        XCTAssertEqual(try items("SELECT * FROM item WHERE category='data'").first?.title, "Some event happened")
    }
}
