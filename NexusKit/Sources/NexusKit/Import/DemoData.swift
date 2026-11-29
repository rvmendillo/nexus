import Foundation

/// A deterministic, clearly fictional sample life ("Alex Rivera") for previews, demos and UI tests.
/// Every record is tagged with `DemoData.importId`, so it can be removed without touching real data.
public enum DemoData {
    public static let importId = "demo:sample-life"
    public static let selfName = "Alex Rivera"
    static let threadPrefix = "demo-thread:"
    static let flagKey = "demo.loaded"

    private struct Friend {
        let name: String
        let weight: Double
        let source: SourceKind
        let lines: [String]
    }

    /// Builds about 9,000 records across messaging, social, music, video, search, places and health.
    public static func make(now: Date = Date()) -> (items: [Item], conversations: [Conversation]) {
        var rng = SeededRandom(seed: 2026)
        let end = now.timeIntervalSince1970
        let start = end - 3 * 365 * 86_400
        var items: [Item] = []
        var conversations: [Conversation] = []

        let friends: [Friend] = [
            Friend(name: "Maya Santos", weight: 1.0, source: .messenger,
                   lines: ["hahaha grabe ka 😂", "kain tayo later?", "omg did you finish the project?", "miss you na!", "that cafe was so good", "sige sige, see you!", "send the pics pls 📸", "proud of you talaga"]),
            Friend(name: "Leo Garcia", weight: 0.7, source: .whatsapp,
                   lines: ["game later? 🏀", "bro that dunk lol", "gym 6am tomorrow", "did you watch the finals?", "let's run this weekend", "new PR today 💪"]),
            Friend(name: "Mom", weight: 0.55, source: .messenger,
                   lines: ["Kumain ka na?", "Ingat ka anak ❤️", "Tawag ka mamaya", "Proud kami sayo", "Wag magpuyat ha", "Uwi ka this Sunday?"]),
            Friend(name: "Jamie Cruz", weight: 0.45, source: .instagram,
                   lines: ["your story 😍", "where is this??", "we should shoot photos again", "that sunset tho", "new reel is fire 🔥"]),
            Friend(name: "Sam Lee", weight: 0.3, source: .whatsapp,
                   lines: ["can you review my PR?", "the build is green now", "standup in 5", "nice fix on the parser", "coffee break?"]),
            Friend(name: "Nina Reyes", weight: 0.2, source: .messenger,
                   lines: ["happy birthday!! 🎉", "long time no see", "how's work?", "let's catch up soon", "congrats on the new role!"]),
        ]
        let selfLines = [
            "haha true 😂", "omw!", "sige tara!", "I'm so tired today", "finished the app build finally 🎉", "let's plan the Japan trip",
            "learning SwiftUI animations tonight", "thank you so much ❤️", "can't sleep, coding lol", "that song is on repeat",
            "basketball later?", "I want to read more this year", "feeling grateful today", "work was intense but good",
            "running 5k tomorrow morning", "who's up for ramen?", "proud of us", "let's do a photo walk this weekend",
        ]

        for f in friends {
            let thread = threadPrefix + StableHash.hex(f.name)
            conversations.append(Conversation(id: thread, source: f.source, title: f.name, participants: [selfName, f.name]))
        }

        // Messages: 7,000 over three years, more in the last year, with late-night bursts.
        let messageCount = 7_000
        for i in 0..<messageCount {
            let pick = rng.next() * friends.reduce(0) { $0 + $1.weight }
            var acc = 0.0
            var friend = friends[0]
            for f in friends { acc += f.weight; if pick <= acc { friend = f; break } }
            let progress = pow(Double(i) / Double(messageCount), 0.8)
            let day = floor(progress * 3 * 365)
            let lateNight = rng.next() < 0.14
            let hour = lateNight ? 23 + rng.next() * 2.5 : 8 + rng.next() * 14
            let ts = start + day * 86_400 + hour * 3_600 + Double(i % 50) * 20
            guard ts < end else { continue }
            let mine = rng.next() < 0.52
            let text = mine ? selfLines[Int(rng.next() * Double(selfLines.count)) % selfLines.count]
                            : friend.lines[Int(rng.next() * Double(friend.lines.count)) % friend.lines.count]
            items.append(Item(source: friend.source, kind: .message, timestamp: ts, body: text, actor: mine ? selfName : friend.name, isSelf: mine,
                              threadId: threadPrefix + StableHash.hex(friend.name), counterpart: friend.name,
                              identity: ["demo-msg", String(i)], selfFixed: true))
        }

        // A friend you've drifted from: lots of messages early on, nothing in the last eight months.
        let oldFriend = "Paolo Mendoza"
        let oldThread = threadPrefix + StableHash.hex(oldFriend)
        conversations.append(Conversation(id: oldThread, source: .messenger, title: oldFriend, participants: [selfName, oldFriend]))
        let oldLines = ["tara kape this weekend!", "remember college? haha grabe", "next time ulit, promise!", "happy new year pare! 🎆", "game night sa bahay?"]
        for i in 0..<320 {
            let ts = start + Double(i) / 320 * (end - start - 260 * 86_400) + 19 * 3_600
            let mine = i % 2 == 0
            items.append(Item(source: .messenger, kind: .message, timestamp: ts, body: mine ? selfLines[i % selfLines.count] : oldLines[i % oldLines.count],
                              actor: mine ? selfName : oldFriend, isSelf: mine, threadId: oldThread, counterpart: oldFriend,
                              identity: ["demo-old", String(i)], selfFixed: true))
        }

        // Instagram: posts, likes, comments, saves and follows.
        let captions = ["Golden hour in the city 🌇", "Weekend hike, worth every step", "New setup, new ideas 💻", "Ramen night with the crew 🍜",
                        "First 10K done! 🏃", "Tokyo dreams ✈️", "Film photos from the beach", "Late night build session"]
        for i in 0..<90 {
            let ts = start + Double(i) * 12 * 86_400 + 18 * 3_600
            items.append(Item(source: .instagram, kind: .post, timestamp: ts, body: captions[i % captions.count], actor: selfName, isSelf: true,
                              category: "photography", identity: ["demo-post", String(i)]))
        }
        let accounts = ["natgeo", "nba", "swiftlang", "streetphotography", "foodiemanila", "japantravel", "runnersworld", "lofi.beats"]
        let interestsByAccount = ["natgeo": "travel", "nba": "basketball", "swiftlang": "programming", "streetphotography": "photography",
                                  "foodiemanila": "food", "japantravel": "travel", "runnersworld": "fitness", "lofi.beats": "music"]
        for i in 0..<900 {
            let account = accounts[Int(rng.next() * Double(accounts.count)) % accounts.count]
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .instagram, kind: .like, timestamp: ts, title: "Liked a post by \(account)", isSelf: true, counterpart: account,
                              category: interestsByAccount[account], identity: ["demo-like", String(i)]))
        }
        for i in 0..<160 {
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .instagram, kind: .comment, timestamp: ts, body: ["so good!! 🔥", "where is this?", "congrats!!", "need this", "haha legend"][i % 5],
                              isSelf: true, counterpart: accounts[i % accounts.count], identity: ["demo-comment", String(i)]))
        }
        for (i, account) in accounts.enumerated() {
            items.append(Item(source: .instagram, kind: .follow, timestamp: start + Double(i) * 30 * 86_400, title: account, isSelf: true, counterpart: account,
                              identity: ["demo-follow", account]))
        }
        for topic in ["Basketball", "Photography", "Japanese food", "Software development", "Running", "Travel", "Indie music"] {
            items.append(Item(source: .instagram, kind: .interest, timestamp: nil, title: topic, isSelf: true, identity: ["demo-interest", topic]))
        }

        // Music, video, search, books, shows.
        let tracks: [(String, String)] = [("Kathang Isip", "Ben&Ben"), ("Mundo", "IV of Spades"), ("Anti-Hero", "Taylor Swift"), ("Habang Buhay", "Zack Tabudlo"),
                                          ("Nights", "Frank Ocean"), ("Pink + White", "Frank Ocean"), ("Maybe the Night", "Ben&Ben"), ("Sunday Best", "Surfaces")]
        for i in 0..<1_800 {
            let t = tracks[Int(pow(rng.next(), 1.4) * Double(tracks.count)) % tracks.count]
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .spotify, kind: .listen, timestamp: ts, title: t.0, isSelf: true, counterpart: t.1, category: "music",
                              value: 190_000 + rng.next() * 60_000, identity: ["demo-listen", String(i)]))
        }
        let videos: [(String, String, String)] = [("SwiftUI animations deep dive", "Apple Developer", "programming"), ("NBA top 10 plays", "NBA", "basketball"),
                                                  ("How transformers work", "AI Explained", "ai"), ("Tokyo in 4K", "Travel Diaries", "travel"),
                                                  ("Beginner film photography", "Shoot Film", "photography"), ("Marathon training tips", "Run Club", "fitness"),
                                                  ("Lo-fi beats to code to", "Lofi Girl", "music"), ("Easy tonkotsu ramen", "Food Lab", "food")]
        for i in 0..<700 {
            let v = videos[Int(rng.next() * Double(videos.count)) % videos.count]
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .youtube, kind: .watch, timestamp: ts, title: v.0, isSelf: true, counterpart: v.1, category: v.2, identity: ["demo-watch", String(i)]))
        }
        let searches = ["best ramen near me", "swiftui matchedGeometryEffect", "cheap flights to tokyo", "basketball shoes for wide feet", "how to improve 10k time",
                        "film camera for beginners", "llama.cpp metal performance", "japan rail pass worth it", "meal prep high protein", "how to sleep earlier"]
        for i in 0..<320 {
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .google, kind: .search, timestamp: ts, title: searches[i % searches.count], isSelf: true, identity: ["demo-search", String(i)]))
        }
        let books = [("Atomic Habits", "James Clear"), ("The Pragmatic Programmer", "Hunt & Thomas"), ("Norwegian Wood", "Haruki Murakami"), ("Born a Crime", "Trevor Noah")]
        for (i, b) in books.enumerated() {
            items.append(Item(source: .goodreads, kind: .read, timestamp: start + Double(i) * 200 * 86_400, title: b.0, isSelf: true, counterpart: b.1, category: "books",
                              value: Double(4 + i % 2), identity: ["demo-book", b.0]))
        }
        let shows = ["Stranger Things", "The Bear", "Attack on Titan", "Our Planet"]
        for i in 0..<60 {
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .netflix, kind: .watch, timestamp: ts, title: shows[i % shows.count], isSelf: true, category: "tv", identity: ["demo-show", String(i)]))
        }

        // Places and health.
        let places: [(String, Double, Double)] = [("Home", 14.5547, 121.0244), ("Office", 14.5509, 121.0503), ("Court", 14.5794, 121.0359),
                                                 ("Cafe", 14.5648, 121.0293), ("Tokyo", 35.6762, 139.6503), ("Beach", 13.9416, 120.6163)]
        for i in 0..<400 {
            let p = places[i % 40 == 0 ? 4 + (i / 40) % 2 : Int(rng.next() * 4) % 4]
            let ts = start + rng.next() * (end - start)
            items.append(Item(source: .location, kind: .location, timestamp: ts, title: p.0, isSelf: true, lat: p.1, lon: p.2, identity: ["demo-place", String(i)]))
        }
        for i in 0..<220 {
            let ts = start + Double(i) * 5 * 86_400 + 6 * 3_600
            guard ts < end else { break }
            items.append(Item(source: .health, kind: .workout, timestamp: ts, title: i % 3 == 0 ? "Basketball" : "Running", isSelf: true, category: "workout",
                              value: 30 + rng.next() * 40, identity: ["demo-workout", String(i)]))
        }
        for d in stride(from: 0, to: 3 * 365, by: 2) {
            let ts = start + Double(d) * 86_400 + 21 * 3_600
            items.append(Item(source: .health, kind: .health, timestamp: ts, title: "Steps", isSelf: true, category: "steps",
                              value: (6_000 + rng.next() * 7_000).rounded(), identity: ["demo-steps", String(d)]))
        }

        // A few AI chats and notes, so reflection-style analysis has material.
        let reflections = ["How can I balance work and training for a marathon?", "Help me plan a 10-day Japan itinerary on a budget",
                           "Explain how on-device language models work", "What are good habits for better sleep?"]
        for (i, r) in reflections.enumerated() {
            items.append(Item(source: .chatgpt, kind: .aiChat, timestamp: end - Double(200 - i * 40) * 86_400, body: r, actor: selfName, isSelf: true,
                              identity: ["demo-ai", String(i)]))
        }
        return (items, conversations)
    }

    /// Loads the sample life (idempotent: loading twice updates in place, never duplicates).
    @discardableResult
    public static func load(into store: VaultStore, now: Date = Date()) throws -> VaultStore.UpsertResult {
        let (items, conversations) = make(now: now)
        try store.upsert(conversations: conversations)
        let result = try store.upsert(items, importId: importId)
        try store.refreshConversationStats()
        if IdentityResolver.aliases(in: store).isEmpty { try IdentityResolver.setAliases([selfName], store: store) }
        store.set("1", for: flagKey)
        store.bumpDataVersion()
        return result
    }

    /// True when the vault contains sample records (a flag, so it's instant even on huge vaults).
    public static func isLoaded(in store: VaultStore) -> Bool { store.string(flagKey) == "1" }

    /// Removes every sample record and conversation, leaving real data untouched.
    public static func remove(from store: VaultStore) throws {
        try store.writer.write { db in
            try db.execute(sql: "DELETE FROM item WHERE importId = ?", arguments: [importId])
            try db.execute(sql: "DELETE FROM conversation WHERE id LIKE ?", arguments: [threadPrefix + "%"])
        }
        let aliases = IdentityResolver.aliases(in: store)
        if aliases == [selfName] { try IdentityResolver.setAliases([], store: store) }
        store.set(nil, for: flagKey)
        store.bumpDataVersion()
    }
}
