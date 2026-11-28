import XCTest
import ZIPFoundation
@testable import NexusKit

final class ImportTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func write(_ rel: String, _ text: String, in base: URL? = nil) throws {
        let url = (base ?? dir).appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Instagram JSON export with Meta's Latin-1 mojibake ("Ã©" = "é", "ð\u009f\u0098\u0082" = 😂).
    func makeInstagramZip() throws -> URL {
        let root = dir.appendingPathComponent("instagram-rey-2026")
        try write("personal_information/personal_information/personal_information.json", #"""
        {"profile_user":[{"string_map_data":{"Name":{"value":"Rey Mendillo"},"Username":{"value":"rey.m"}}}]}
        """#, in: root)
        try write("your_instagram_activity/messages/inbox/ana_123/message_1.json", #"""
        {"participants":[{"name":"Ana Cruz"},{"name":"Rey Mendillo"}],
         "messages":[
          {"sender_name":"Ana Cruz","timestamp_ms":1700000300000,"content":"CafÃ© later? ð\u009f\u0098\u0082"},
          {"sender_name":"Rey Mendillo","timestamp_ms":1700000200000,"content":"Sure! See you at 5"},
          {"sender_name":"Ana Cruz","timestamp_ms":1700000100000,"content":"Hi Rey","reactions":[{"reaction":"â\u009d¤","actor":"Rey Mendillo"}]},
          {"sender_name":"Rey Mendillo","timestamp_ms":1700000000000,"photos":[{"uri":"a.jpg"}]}
         ],"title":"Ana Cruz","thread_path":"inbox/ana_123"}
        """#, in: root)
        try write("your_instagram_activity/messages/inbox/ben_456/message_1.json", #"""
        {"participants":[{"name":"Ben"},{"name":"Rey Mendillo"}],"messages":[{"sender_name":"Ben","timestamp_ms":1700100000000,"content":"Game tonight?"},{"sender_name":"Rey Mendillo","timestamp_ms":1700100060000,"content":"Yes!!"}],"title":"Ben","thread_path":"inbox/ben_456"}
        """#, in: root)
        try write("your_instagram_activity/likes/liked_posts.json", #"""
        {"likes_media_likes":[{"title":"natgeo","string_list_data":[{"href":"https://www.instagram.com/p/x","value":"ð\u009f\u0091\u008d","timestamp":1690000000}]}]}
        """#, in: root)
        try write("connections/followers_and_following/followers_1.json", #"""
        [{"title":"","media_list_data":[],"string_list_data":[{"href":"https://www.instagram.com/ana","value":"ana","timestamp":1600000000}]}]
        """#, in: root)
        try write("logged_information/recent_searches/word_or_phrase_searches.json", #"""
        {"searches_keyword":[{"title":"","string_map_data":{"Search":{"value":"hiking trails"},"Time":{"timestamp":1695000000}}}]}
        """#, in: root)
        try write("preferences/your_topics/your_topics.json", #"""
        {"topics_your_topics":[{"string_map_data":{"Name":{"value":"Photography"}}},{"string_map_data":{"Name":{"value":"Basketball"}}}]}
        """#, in: root)
        try write("media/posts/202301/photo.jpg", "jpegbytes", in: root)
        let zip = dir.appendingPathComponent("instagram-rey.zip")
        try FileManager.default.zipItem(at: root, to: zip, shouldKeepParent: true)
        return zip
    }

    func testInstagramZipImportFixesMojibakeAndDetectsOwner() throws {
        let store = try VaultStore.inMemory()
        let engine = ImportEngine(store: store)
        let summary = try engine.run(url: try makeInstagramZip()) { _ in }
        XCTAssertFalse(summary.alreadyImported)
        XCTAssertEqual(summary.sources, ["instagram"])
        XCTAssertGreaterThanOrEqual(summary.inserted, 10)
        XCTAssertEqual(summary.media.count, 1)
        XCTAssertTrue(summary.ownerNames.contains("Rey Mendillo"))

        let messages = try store.items(sql: "SELECT * FROM item WHERE kind = 'message' ORDER BY timestamp")
        XCTAssertEqual(messages.count, 6)
        XCTAssertTrue(messages.contains { $0.body == "Café later? 😂" }, "mojibake must be repaired")
        let mine = messages.filter { $0.isSelf == true }
        XCTAssertEqual(mine.count, 3)
        XCTAssertEqual(mine.first?.body, "[1 photo]")
        let convs = try store.conversations()
        XCTAssertEqual(convs.count, 2)
        XCTAssertEqual(convs.first(where: { $0.title == "Ana Cruz" })?.messageCount, 4)
        XCTAssertEqual(convs.first(where: { $0.title == "Ana Cruz" })?.selfCount, 2)

        let interests = try store.items(sql: "SELECT * FROM item WHERE kind = 'interest'")
        XCTAssertEqual(Set(interests.compactMap { $0.title }), ["Photography", "Basketball"])
        let searches = try store.items(sql: "SELECT * FROM item WHERE kind = 'search'")
        XCTAssertEqual(searches.first?.title, "hiking trails")
        let likes = try store.items(sql: "SELECT * FROM item WHERE kind = 'like'")
        XCTAssertEqual(likes.first?.counterpart, "👍")
        XCTAssertEqual(likes.first?.title, "natgeo")
    }

    func testReimportIsDetectedAndRescanAddsNoDuplicates() throws {
        let store = try VaultStore.inMemory()
        let engine = ImportEngine(store: store)
        let zip = try makeInstagramZip()
        let first = try engine.run(url: zip) { _ in }
        let count = try store.itemCount()
        let second = try engine.run(url: zip) { _ in }
        XCTAssertTrue(second.alreadyImported)
        XCTAssertEqual(try store.itemCount(), count)
        let rescan = try engine.run(url: zip, options: ImportOptions(forceRescan: true)) { _ in }
        XCTAssertFalse(rescan.alreadyImported)
        XCTAssertEqual(rescan.inserted, 0)
        XCTAssertEqual(rescan.unchanged, first.inserted)
        XCTAssertEqual(try store.itemCount(), count, "rescan must not duplicate")
    }

    func testUpdatedExportInsertsOnlyNewRecords() throws {
        let store = try VaultStore.inMemory()
        let engine = ImportEngine(store: store)
        let a = dir.appendingPathComponent("watch-history.json")
        try #"[{"header":"YouTube","title":"Watched Swift Concurrency Deep Dive","titleUrl":"https://youtube.com/watch?v=1","subtitles":[{"name":"Apple Dev"}],"time":"2024-03-01T10:00:00.000Z","products":["YouTube"]}]"#
            .write(to: a, atomically: true, encoding: .utf8)
        _ = try engine.run(url: a) { _ in }
        try #"[{"header":"YouTube","title":"Watched Swift Concurrency Deep Dive","titleUrl":"https://youtube.com/watch?v=1","subtitles":[{"name":"Apple Dev"}],"time":"2024-03-01T10:00:00.000Z","products":["YouTube"]},{"header":"YouTube","title":"Watched Lo-fi Beats","time":"2024-03-02T10:00:00Z","products":["YouTube"]},{"header":"Search","title":"Searched for best ramen manila","time":"2024-03-03T10:00:00Z","products":["Search"]}]"#
            .write(to: a, atomically: true, encoding: .utf8)
        let s = try engine.run(url: a) { _ in }
        XCTAssertFalse(s.alreadyImported)
        XCTAssertEqual(s.inserted, 2)
        XCTAssertEqual(s.unchanged, 1)
        let watch = try store.items(sql: "SELECT * FROM item WHERE kind = 'watch' ORDER BY timestamp")
        XCTAssertEqual(watch.first?.title, "Swift Concurrency Deep Dive")
        XCTAssertEqual(watch.first?.counterpart, "Apple Dev")
        XCTAssertEqual(watch.first?.source, "youtube")
        XCTAssertEqual(try store.items(sql: "SELECT * FROM item WHERE kind = 'search'").first?.title, "best ramen manila")
    }

    func testMessengerE2EEExport() throws {
        let store = try VaultStore.inMemory()
        let f = dir.appendingPathComponent("messages/e2ee_cutover/ana_1/message_1.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"participants":["Ana","Rey"],"threadName":"Ana","messages":[{"isUnsent":false,"media":[],"reactions":[],"senderName":"Ana","text":"Kumusta?","timestamp":1710000000000,"type":"text"},{"isUnsent":true,"senderName":"Rey","text":"oops","timestamp":1710000001000},{"isUnsent":false,"senderName":"Rey","text":"Okay lang!","timestamp":1710000002000,"type":"text"}]}"#
            .write(to: f, atomically: true, encoding: .utf8)
        let s = try ImportEngine(store: store).run(url: dir.appendingPathComponent("messages")) { _ in }
        XCTAssertEqual(s.inserted, 2)
        let items = try store.items(sql: "SELECT * FROM item ORDER BY timestamp")
        XCTAssertEqual(items.map { $0.body }, ["Kumusta?", "Okay lang!"])
        XCTAssertEqual(items.first?.source, "messenger")
    }

    func testWhatsAppIOSAndAndroidFormats() throws {
        let store = try VaultStore.inMemory()
        let ios = dir.appendingPathComponent("WhatsApp Chat with Mia.txt")
        try """
        [25/12/2023, 9:15:02 PM] Mia: Merry Christmas!! 🎄
        [25/12/2023, 9:16:10 PM] Rey: Merry Christmas Mia
        see you tomorrow
        [26/12/2023, 8:00:00 AM] Mia: \u{200E}image omitted
        """.write(to: ios, atomically: true, encoding: .utf8)
        let s1 = try ImportEngine(store: store).run(url: ios) { _ in }
        XCTAssertEqual(s1.inserted, 3)
        let msgs = try store.items(sql: "SELECT * FROM item WHERE source='whatsapp' ORDER BY timestamp")
        XCTAssertEqual(msgs[1].body, "Merry Christmas Mia\nsee you tomorrow")
        XCTAssertEqual(msgs[2].body, "[photo]")
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour], from: msgs[0].date!)
        XCTAssertEqual(comps.year, 2023); XCTAssertEqual(comps.month, 12); XCTAssertEqual(comps.day, 25); XCTAssertEqual(comps.hour, 21)
        XCTAssertEqual(try store.conversations().first?.title, "Mia")

        let android = dir.appendingPathComponent("WhatsApp Chat with Team.txt")
        try """
        12/31/23, 22:15 - Messages and calls are end-to-end encrypted.
        12/31/23, 22:15 - Jo: Happy new year team
        12/31/23, 22:16 - Rey: 🎉🎉
        """.write(to: android, atomically: true, encoding: .utf8)
        let s2 = try ImportEngine(store: store).run(url: android) { _ in }
        XCTAssertEqual(s2.inserted, 2)
        let team = try store.items(sql: "SELECT * FROM item WHERE counterpart = 'Team' ORDER BY timestamp")
        let c2 = Calendar.current.dateComponents([.month, .day], from: team[0].date!)
        XCTAssertEqual(c2.month, 12); XCTAssertEqual(c2.day, 31)
    }

    func testTelegramChatGPTSpotifyNetflixVCardICS() throws {
        let store = try VaultStore.inMemory()
        let engine = ImportEngine(store: store)
        let tg = dir.appendingPathComponent("result.json")
        try #"{"personal_information":{"user_id":42,"first_name":"Rey","last_name":"M"},"chats":{"list":[{"name":"Lia","type":"personal_chat","id":7,"messages":[{"id":1,"type":"message","date":"2024-01-01T10:00:00","date_unixtime":"1704103200","from":"Lia","from_id":"user7","text":"hello"},{"id":2,"type":"message","date_unixtime":"1704103260","from":"Rey M","from_id":"user42","text":["see ",{"type":"link","text":"https://x.y"}]}]}]}}"#
            .write(to: tg, atomically: true, encoding: .utf8)
        _ = try engine.run(url: tg) { _ in }
        let tgItems = try store.items(sql: "SELECT * FROM item WHERE source='telegram' ORDER BY timestamp")
        XCTAssertEqual(tgItems.count, 2)
        XCTAssertEqual(tgItems[1].body, "see https://x.y")
        XCTAssertEqual(tgItems[1].isSelf, true)
        XCTAssertEqual(tgItems[0].isSelf, false)

        let gpt = dir.appendingPathComponent("conversations.json")
        try #"[{"title":"Trip plan","create_time":1700000000.5,"conversation_id":"c1","mapping":{"a":{"message":{"id":"m1","author":{"role":"user"},"create_time":1700000001,"content":{"content_type":"text","parts":["Plan a 3 day trip to Baguio"]}}},"b":{"message":{"id":"m2","author":{"role":"assistant"},"create_time":1700000002,"content":{"content_type":"text","parts":["Day 1: ..."]}}},"c":{"message":null}}}]"#
            .write(to: gpt, atomically: true, encoding: .utf8)
        _ = try engine.run(url: gpt) { _ in }
        let ai = try store.items(sql: "SELECT * FROM item WHERE source='chatgpt' ORDER BY timestamp")
        XCTAssertEqual(ai.count, 2)
        XCTAssertEqual(ai[0].isSelf, true)
        XCTAssertEqual(ai[0].title, "Trip plan")

        let sp = dir.appendingPathComponent("StreamingHistory_music_0.json")
        try #"[{"endTime":"2024-02-01 08:00","artistName":"Ben&Ben","trackName":"Kathang Isip","msPlayed":240000},{"endTime":"2024-02-01 08:05","artistName":"IV of Spades","trackName":"Mundo","msPlayed":5000}]"#
            .write(to: sp, atomically: true, encoding: .utf8)
        _ = try engine.run(url: sp) { _ in }
        let listens = try store.items(sql: "SELECT * FROM item WHERE kind='listen' ORDER BY timestamp")
        XCTAssertEqual(listens.map { $0.counterpart }, ["Ben&Ben", "IV of Spades"])
        XCTAssertEqual(listens[1].category, "skipped")

        let nf = dir.appendingPathComponent("ViewingActivity.csv")
        try "Profile Name,Start Time,Duration,Attributes,Title,Supplemental Video Type,Device Type,Bookmark,Latest Bookmark,Country\nRey,2024-01-05 20:00:00,00:45:00,,Dark: Season 1: Secrets,,iPhone,00:45:00,00:45:00,PH (Philippines)\nRey,2024-01-05 19:58:00,00:01:00,,Dark (Trailer),TRAILER,iPhone,,,PH\n"
            .write(to: nf, atomically: true, encoding: .utf8)
        _ = try engine.run(url: nf) { _ in }
        let watches = try store.items(sql: "SELECT * FROM item WHERE source='netflix'")
        XCTAssertEqual(watches.count, 1)
        XCTAssertEqual(watches.first?.value ?? 0, 45, accuracy: 0.01)

        let vcf = dir.appendingPathComponent("contacts.vcf")
        try "BEGIN:VCARD\nVERSION:3.0\nFN:Ana Cruz\nORG:Acme;\nTEL:+63 900\nEND:VCARD\nBEGIN:VCARD\nFN:Ben\nEND:VCARD\n".write(to: vcf, atomically: true, encoding: .utf8)
        _ = try engine.run(url: vcf) { _ in }
        XCTAssertEqual(try store.items(sql: "SELECT * FROM item WHERE kind='contact'").count, 2)

        let ics = dir.appendingPathComponent("cal.ics")
        try "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nDTSTART:20240310T090000Z\nDTEND:20240310T100000Z\nSUMMARY:Gym session\nLOCATION:BGC\nEND:VEVENT\nEND:VCALENDAR\n".write(to: ics, atomically: true, encoding: .utf8)
        _ = try engine.run(url: ics) { _ in }
        let ev = try store.items(sql: "SELECT * FROM item WHERE kind='event'")
        XCTAssertEqual(ev.first?.title, "Gym session")
        XCTAssertEqual(ev.first?.value ?? 0, 60, accuracy: 0.01)
    }

    func testIdentityCanBeChangedByUser() throws {
        let store = try VaultStore.inMemory()
        _ = try ImportEngine(store: store).run(url: try makeInstagramZip()) { _ in }
        try IdentityResolver.setAliases(["Ana Cruz"], store: store)
        let anaSelf = try store.items(sql: "SELECT * FROM item WHERE kind='message' AND isSelf = 1")
        XCTAssertTrue(anaSelf.allSatisfy { $0.actor == "Ana Cruz" })
        XCTAssertEqual(anaSelf.count, 2)
    }

    func testFullTextSearch() throws {
        let store = try VaultStore.inMemory()
        _ = try ImportEngine(store: store).run(url: try makeInstagramZip()) { _ in }
        let hits = try store.search("game tonight")
        XCTAssertEqual(hits.first?.body, "Game tonight?")
        XCTAssertTrue(try store.search("café").contains { $0.body?.hasPrefix("Café") == true })
    }

    func testMojibakeFixAndHTMLStrip() {
        XCTAssertEqual(TextUtils.fixMojibake("Ã±"), "ñ")
        XCTAssertEqual(TextUtils.fixMojibake("already ñ and 😂"), "already ñ and 😂")
        XCTAssertEqual(TextUtils.stripHTML("<p>Hello &amp; <b>bye</b></p><script>x</script>"), "Hello & bye")
        XCTAssertEqual(DateParsing.parse("1700000000000"), 1_700_000_000)
        XCTAssertNotNil(DateParsing.parse("Wed Oct 10 20:19:24 +0000 2018"))
        XCTAssertNotNil(DateParsing.parse("20240310T090000Z"))
        XCTAssertNotNil(DateParsing.parse("20240310"))
        XCTAssertNotNil(DateParsing.parse("2024-01-05 20:00:00"))
    }

    func testCSVParserHandlesQuotesAndNewlines() {
        let t = CSVTable(text: "a,b\n\"x, y\",\"line1\nline2\"\n\"q\"\"uote\",z\n")
        XCTAssertEqual(t.header, ["a", "b"])
        XCTAssertEqual(t.rows.count, 2)
        XCTAssertEqual(t.rows[0], ["x, y", "line1\nline2"])
        XCTAssertEqual(t.rows[1][0], "q\"uote")
    }

    func testSHA256MatchesKnownVector() {
        var h = PureSHA256()
        h.update(Data("abc".utf8))
        XCTAssertEqual(h.finalizeHex(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(SHA256Digest.hex(of: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
