import Foundation

enum GoogleParser {
    /// Google "My Activity" JSON (YouTube, Search, Chrome, Maps, Gemini, Play …).
    static func isMyActivity(_ root: Any) -> Bool {
        guard let first = J.dicts(root).first else { return false }
        return first["header"] != nil && first["time"] != nil && first["title"] != nil
    }

    static func parseMyActivity(_ root: Any, path: String, sink: ItemSink) {
        for r in J.dicts(root) {
            guard var title = J.str(r["title"]) else { continue }
            let header = J.str(r["header"]) ?? ""
            let products = (J.arr(r["products"]) ?? []).compactMap { J.str($0) }
            let ts = J.time(r["time"])
            var kind: ItemKind = .activity
            for (prefix, k) in [("Watched ", ItemKind.watch), ("Searched for ", .search), ("Visited ", .view), ("Viewed ", .view),
                                ("Listened to ", .listen), ("Liked ", .like), ("Subscribed to ", .follow), ("Read ", .read), ("Used ", .activity),
                                ("Prompted ", .aiChat), ("Asked ", .aiChat)] where title.hasPrefix(prefix) {
                kind = k
                title = String(title.dropFirst(prefix.count))
                break
            }
            let source: SourceKind
            if header.contains("YouTube") || products.contains(where: { $0.contains("YouTube") }) { source = .youtube }
            else if header.contains("Gemini") || products.contains(where: { $0.contains("Gemini") }) { source = .gemini; if kind == .activity { kind = .aiChat } }
            else { source = .google }
            let channel = J.dicts(r["subtitles"]).first.flatMap { J.str($0["name"]) }
            let details = J.dicts(r["details"]).compactMap { J.str($0["name"]) }
            if details.contains(where: { $0.contains("From Google Ads") }) { continue }
            let response = J.dicts(r["safeHtmlItem"]).compactMap { J.str($0["html"]) }.map(TextUtils.stripHTML).joined(separator: "\n")
            sink.add(Item(source: source, kind: kind, timestamp: ts, title: title, body: response.isEmpty ? nil : String(response.prefix(4_000)),
                          isSelf: true, counterpart: channel, url: J.str(r["titleUrl"]), category: header.isEmpty ? nil : header))
        }
    }

    static func parseChrome(_ root: Any, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        for r in J.dicts(d["Browser History"]) {
            guard let url = J.str(r["url"]), !url.hasPrefix("chrome://") else { continue }
            sink.add(Item(source: .google, kind: .view, timestamp: J.time(r["time_usec"]), title: J.str(r["title"]) ?? url,
                          isSelf: true, url: url, category: "Chrome"))
        }
    }

    static func parseSemanticLocation(_ root: Any, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        for obj in J.dicts(d["timelineObjects"]) {
            if let visit = J.dict(obj["placeVisit"]) {
                let loc = J.dict(visit["location"]) ?? [:]
                let lat = J.num(loc["latitudeE7"]).map { $0 / 1e7 }
                let lon = J.num(loc["longitudeE7"]).map { $0 / 1e7 }
                let dur = J.dict(visit["duration"]) ?? [:]
                let start = J.time(dur["startTimestamp"]) ?? J.time(dur["startTimestampMs"])
                let end = J.time(dur["endTimestamp"]) ?? J.time(dur["endTimestampMs"])
                sink.add(Item(source: .location, kind: .location, timestamp: start, title: J.str(loc["name"]) ?? J.str(loc["address"]) ?? "Place",
                              body: J.str(loc["address"]), category: J.str(loc["semanticType"]) ?? "visit",
                              value: (start != nil && end != nil) ? (end! - start!) / 60 : nil, lat: lat, lon: lon))
            } else if let seg = J.dict(obj["activitySegment"]) {
                let dur = J.dict(seg["duration"]) ?? [:]
                let type = (J.str(seg["activityType"]) ?? "MOVING").replacingOccurrences(of: "_", with: " ").capitalized
                sink.add(Item(source: .location, kind: .activity, timestamp: J.time(dur["startTimestamp"]) ?? J.time(dur["startTimestampMs"]),
                              title: type, category: "travel", value: J.num(seg["distance"])))
            }
        }
    }

    /// On-device Google Maps Timeline export (2024+).
    static func parseTimelineSegments(_ root: Any, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        for seg in J.dicts(d["semanticSegments"]) {
            let start = J.time(seg["startTime"])
            if let visit = J.dict(seg["visit"]), let top = J.dict(visit["topCandidate"]) {
                let latLng = J.str(J.dict(top["placeLocation"])?["latLng"])
                let (lat, lon) = parseLatLng(latLng)
                let type = J.str(top["semanticType"]) ?? "visit"
                sink.add(Item(source: .location, kind: .location, timestamp: start, title: type == "UNKNOWN" ? "Visited place" : type.capitalized,
                              category: type, lat: lat, lon: lon, identity: ["gtimeline", J.str(top["placeId"]), start.map { String($0) }]))
            } else if let act = J.dict(seg["activity"]) {
                let type = (J.str(J.dict(act["topCandidate"])?["type"]) ?? "MOVING").replacingOccurrences(of: "_", with: " ").capitalized
                sink.add(Item(source: .location, kind: .activity, timestamp: start, title: type, category: "travel", value: J.num(act["distanceMeters"])))
            }
        }
    }

    static func parseLatLng(_ s: String?) -> (Double?, Double?) {
        guard let s else { return (nil, nil) }
        let parts = s.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "geo:", with: "").split(separator: ",")
        guard parts.count == 2 else { return (nil, nil) }
        return (Double(parts[0].trimmingCharacters(in: .whitespaces)), Double(parts[1].trimmingCharacters(in: .whitespaces)))
    }

    /// Raw location Records.json — down-sampled to one point per hour.
    static func parseRecords(_ root: Any, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        var lastHour: Int = -1
        for r in J.dicts(d["locations"]) {
            guard let ts = J.time(r["timestamp"]) ?? J.time(r["timestampMs"]) else { continue }
            let hour = Int(ts / 3600)
            if hour == lastHour { continue }
            lastHour = hour
            let lat = J.num(r["latitudeE7"]).map { $0 / 1e7 }
            let lon = J.num(r["longitudeE7"]).map { $0 / 1e7 }
            sink.add(Item(source: .location, kind: .location, timestamp: ts, title: "Location point", category: "raw", lat: lat, lon: lon))
        }
    }

    static func parseKeep(_ root: Any, sink: ItemSink) {
        guard let d = J.dict(root), d["textContent"] != nil || d["listContent"] != nil else { return }
        if J.bool(d["isTrashed"]) == true { return }
        var body = J.str(d["textContent"]) ?? ""
        for li in J.dicts(d["listContent"]) {
            body += "\n" + (J.bool(li["isChecked"]) == true ? "☑︎ " : "☐ ") + (J.str(li["text"]) ?? "")
        }
        let labels = J.dicts(d["labels"]).compactMap { J.str($0["name"]) }
        sink.add(Item(source: .notes, kind: .note, timestamp: J.time(d["userEditedTimestampUsec"]) ?? J.time(d["createdTimestampUsec"]),
                      title: J.str(d["title"]), body: body, isSelf: true, category: labels.isEmpty ? "Google Keep" : labels.joined(separator: ", ")))
    }
}

enum SpotifyParser {
    static func parse(file: String, root: Any, sink: ItemSink) {
        let f = file.lowercased()
        if f.hasPrefix("streaminghistory") || f.hasPrefix("streaming_history") || f.hasPrefix("endsong") {
            for r in J.dicts(root) {
                let ms = J.num(r["msPlayed"]) ?? J.num(r["ms_played"]) ?? 0
                let ts = J.time(r["endTime"]) ?? J.time(r["ts"])
                if let track = J.str(r["trackName"]) ?? J.str(r["master_metadata_track_name"]) {
                    let artist = J.str(r["artistName"]) ?? J.str(r["master_metadata_album_artist_name"])
                    sink.add(Item(source: .spotify, kind: .listen, timestamp: ts, title: track, actor: nil, isSelf: true,
                                  counterpart: artist, url: J.str(r["spotify_track_uri"]),
                                  category: ms < 30_000 ? "skipped" : (J.str(r["master_metadata_album_album_name"]) ?? "music"), value: ms))
                } else if let episode = J.str(r["episodeName"]) ?? J.str(r["episode_name"]) {
                    let show = J.str(r["podcastName"]) ?? J.str(r["episode_show_name"])
                    sink.add(Item(source: .spotify, kind: .listen, timestamp: ts, title: episode, isSelf: true, counterpart: show,
                                  category: "podcast", value: ms))
                }
            }
        } else if f.hasPrefix("yourlibrary") {
            guard let d = J.dict(root) else { return }
            for t in J.dicts(d["tracks"]) {
                sink.add(Item(source: .spotify, kind: .save, timestamp: nil, title: J.str(t["track"]), isSelf: true, counterpart: J.str(t["artist"]), category: "liked songs"))
            }
            for a in J.dicts(d["artists"]) { sink.add(Item(source: .spotify, kind: .follow, timestamp: nil, title: J.str(a["name"]), category: "artist")) }
            for s in J.dicts(d["shows"]) { sink.add(Item(source: .spotify, kind: .follow, timestamp: nil, title: J.str(s["name"]), counterpart: J.str(s["publisher"]), category: "podcast")) }
        } else if f.hasPrefix("playlist") {
            guard let d = J.dict(root) else { return }
            for p in J.dicts(d["playlists"]) {
                let name = J.str(p["name"]) ?? "Playlist"
                for i in J.dicts(p["items"]) {
                    guard let t = J.dict(i["track"]) else { continue }
                    sink.add(Item(source: .spotify, kind: .save, timestamp: J.time(i["addedDate"]), title: J.str(t["trackName"]), isSelf: true,
                                  counterpart: J.str(t["artistName"]), category: "playlist: \(name)"))
                }
            }
        } else if f.hasPrefix("inferences") {
            for inf in (J.arr(J.dict(root)?["inferences"]) ?? []).compactMap({ J.str($0) }) {
                let label = inf.replacingOccurrences(of: "^[0-9]P_(Custom_)?(Auto_)?", with: "", options: .regularExpression).replacingOccurrences(of: "_", with: " ")
                sink.add(Item(source: .spotify, kind: .interest, timestamp: nil, title: label, category: "inferred segment"))
            }
        } else if f.hasPrefix("searchqueries") {
            for s in J.dicts(root) {
                if let q = J.str(s["searchQuery"]) { sink.add(Item(source: .spotify, kind: .search, timestamp: J.time(s["searchTime"]), title: q, isSelf: true)) }
            }
        } else if f.hasPrefix("marquee") {
            for m in J.dicts(root) {
                sink.add(Item(source: .spotify, kind: .interest, timestamp: nil, title: J.str(m["artistName"]), category: J.str(m["segment"]) ?? "artist affinity"))
            }
        }
    }
}

enum AIChatParser {
    static func isChatGPT(_ root: Any) -> Bool { J.dicts(root).first?["mapping"] != nil }
    static func isClaude(_ root: Any) -> Bool { J.dicts(root).first?["chat_messages"] != nil }

    static func parseChatGPT(_ root: Any, sink: ItemSink) {
        for conv in J.dicts(root) {
            let id = J.str(conv["conversation_id"]) ?? J.str(conv["id"]) ?? StableHash.hex(J.str(conv["title"]) ?? "chat")
            let title = J.str(conv["title"]) ?? "ChatGPT conversation"
            let threadId = "chatgpt:" + id
            var count = 0
            for (_, nodeAny) in J.dict(conv["mapping"]) ?? [:] {
                guard let node = J.dict(nodeAny), let msg = J.dict(node["message"]),
                      let role = J.str(J.dict(msg["author"])?["role"]), role == "user" || role == "assistant" else { continue }
                let content = J.dict(msg["content"]) ?? [:]
                let parts = (J.arr(content["parts"]) ?? []).compactMap { $0 as? String }
                let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                count += 1
                sink.add(Item(source: .chatgpt, kind: .aiChat, timestamp: J.time(msg["create_time"]) ?? J.time(conv["create_time"]),
                              title: role == "user" ? title : nil, body: text, actor: role == "user" ? "You" : "ChatGPT",
                              isSelf: role == "user", threadId: threadId, counterpart: "ChatGPT", category: role,
                              identity: ["chatgpt", J.str(msg["id"]) ?? text]))
            }
            if count > 0 { sink.add(conversation: Conversation(id: threadId, source: .chatgpt, title: title, participants: ["You", "ChatGPT"], isGroup: false)) }
        }
    }

    static func parseClaude(_ root: Any, sink: ItemSink) {
        for conv in J.dicts(root) {
            let id = J.str(conv["uuid"]) ?? StableHash.hex(J.str(conv["name"]) ?? "chat")
            let title = J.str(conv["name"]) ?? "Claude conversation"
            let threadId = "claude:" + id
            var count = 0
            for m in J.dicts(conv["chat_messages"]) {
                let sender = J.str(m["sender"]) ?? "human"
                var text = J.str(m["text"]) ?? ""
                if text.isEmpty { text = J.dicts(m["content"]).compactMap { J.str($0["text"]) }.joined(separator: "\n") }
                guard !text.isEmpty else { continue }
                count += 1
                sink.add(Item(source: .claude, kind: .aiChat, timestamp: J.time(m["created_at"]), title: sender == "human" ? title : nil, body: text,
                              actor: sender == "human" ? "You" : "Claude", isSelf: sender == "human", threadId: threadId, counterpart: "Claude",
                              category: sender == "human" ? "user" : "assistant", identity: ["claude", J.str(m["uuid"]) ?? text]))
            }
            if count > 0 { sink.add(conversation: Conversation(id: threadId, source: .claude, title: title, participants: ["You", "Claude"], isGroup: false)) }
        }
    }
}

/// CSV exports recognised by their header row.
enum CSVExportParser {
    static func parse(table t: CSVTable, path: String, context: ParseContext, sink: ItemSink) -> Bool {
        let file = (path as NSString).lastPathComponent.lowercased()
        // Netflix
        if t.has("Profile Name", "Start Time", "Title") {
            let supp = t.column("Supplemental Video Type")
            for r in t.rows where t.value(r, supp) == nil {
                sink.add(Item(source: .netflix, kind: .watch, timestamp: DateParsing.parse(t.value(r, t.column("Start Time"))),
                              title: t.value(r, t.column("Title")), isSelf: true, category: t.value(r, t.column("Device Type")),
                              value: durationMinutes(t.value(r, t.column("Duration")))))
            }
            return true
        }
        if t.has("Title", "Date") && t.header.count == 2 && file.contains("netflix") {
            for r in t.rows { sink.add(Item(source: .netflix, kind: .watch, timestamp: DateParsing.parse(t.value(r, t.column("Date"))), title: t.value(r, t.column("Title")), isSelf: true)) }
            return true
        }
        // Letterboxd
        if t.has("Letterboxd URI", "Name") {
            let kind: ItemKind = file.contains("watchlist") ? .save : .watch
            for r in t.rows {
                sink.add(Item(source: .letterboxd, kind: kind, timestamp: DateParsing.parse(t.value(r, t.column("Watched Date", "Date"))),
                              title: t.value(r, t.column("Name")), body: t.value(r, t.column("Review")), isSelf: true,
                              url: t.value(r, t.column("Letterboxd URI")), category: t.value(r, t.column("Year")),
                              value: Double(t.value(r, t.column("Rating")) ?? "")))
            }
            return true
        }
        // Goodreads
        if t.has("Book Id", "Title", "Author") {
            for r in t.rows {
                let shelf = t.value(r, t.column("Exclusive Shelf")) ?? ""
                sink.add(Item(source: .goodreads, kind: shelf == "to-read" ? .save : .read,
                              timestamp: DateParsing.parse(t.value(r, t.column("Date Read"))) ?? DateParsing.parse(t.value(r, t.column("Date Added"))),
                              title: t.value(r, t.column("Title")), body: t.value(r, t.column("My Review")), isSelf: true,
                              counterpart: t.value(r, t.column("Author")), category: t.value(r, t.column("Bookshelves")) ?? shelf,
                              value: Double(t.value(r, t.column("My Rating")) ?? "")))
            }
            return true
        }
        // Amazon order history
        if t.has("Order Date", "Product Name") {
            for r in t.rows {
                let total = t.value(r, t.column("Total Owed", "Item Total", "Unit Price")).flatMap { Double($0.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression)) }
                sink.add(Item(source: .amazon, kind: .purchase, timestamp: DateParsing.parse(t.value(r, t.column("Order Date"))),
                              title: t.value(r, t.column("Product Name")), isSelf: true, category: t.value(r, t.column("Category")), value: total,
                              identity: ["amazon", t.value(r, t.column("Order ID")), t.value(r, t.column("Product Name"))]))
            }
            return true
        }
        // Strava
        if t.has("Activity ID", "Activity Date", "Activity Type") {
            for r in t.rows {
                sink.add(Item(source: .strava, kind: .workout, timestamp: DateParsing.parse(t.value(r, t.column("Activity Date"))),
                              title: t.value(r, t.column("Activity Name")), body: t.value(r, t.column("Activity Description")), isSelf: true,
                              category: t.value(r, t.column("Activity Type")), value: Double(t.value(r, t.column("Distance")) ?? "")))
            }
            return true
        }
        // Apple Music (privacy export)
        if t.has("Track Description", "Date Played") || t.has("Song Name", "Event Start Timestamp") || t.has("Track Name", "Event Start Timestamp") {
            for r in t.rows {
                let desc = t.value(r, t.column("Track Description", "Song Name", "Track Name")) ?? ""
                var title = desc
                var artist = t.value(r, t.column("Artist Name", "Container Artist Name"))
                if artist == nil, let dash = desc.range(of: " - ") { artist = String(desc[..<dash.lowerBound]); title = String(desc[dash.upperBound...]) }
                let ts = DateParsing.parse(t.value(r, t.column("Event Start Timestamp", "Date Played")))
                let ms = Double(t.value(r, t.column("Play Duration Milliseconds")) ?? "")
                guard !title.isEmpty else { continue }
                sink.add(Item(source: .appleMusic, kind: .listen, timestamp: ts, title: title, isSelf: true, counterpart: artist, category: "music", value: ms))
            }
            return true
        }
        // LinkedIn
        if t.has("First Name", "Last Name", "Connected On") {
            for r in t.rows {
                let name = [t.value(r, t.column("First Name")), t.value(r, t.column("Last Name"))].compactMap { $0 }.joined(separator: " ")
                sink.add(Item(source: .linkedin, kind: .follow, timestamp: DateParsing.parse(t.value(r, t.column("Connected On"))), title: name,
                              counterpart: name, url: t.value(r, t.column("URL")),
                              category: [t.value(r, t.column("Position")), t.value(r, t.column("Company"))].compactMap { $0 }.joined(separator: " @ ")))
            }
            return true
        }
        if t.has("CONVERSATION ID", "FROM", "CONTENT") {
            var titles: [String: String] = [:]
            for r in t.rows {
                guard let content = t.value(r, t.column("CONTENT")) else { continue }
                let cid = t.value(r, t.column("CONVERSATION ID")) ?? "linkedin"
                let threadId = "linkedin:" + cid
                let from = t.value(r, t.column("FROM"))
                titles[threadId] = t.value(r, t.column("CONVERSATION TITLE")) ?? t.value(r, t.column("TO")) ?? from ?? "LinkedIn conversation"
                sink.add(Item(source: .linkedin, kind: .message, timestamp: DateParsing.parse(t.value(r, t.column("DATE"))),
                              title: t.value(r, t.column("SUBJECT")), body: TextUtils.stripHTML(content), actor: from,
                              isSelf: context.isOwner(from), threadId: threadId, counterpart: t.value(r, t.column("TO"))))
            }
            for (id, title) in titles { sink.add(conversation: Conversation(id: id, source: .linkedin, title: title, participants: [])) }
            return true
        }
        if file.hasPrefix("shares") && t.has("ShareCommentary") {
            for r in t.rows { sink.add(Item(source: .linkedin, kind: .post, timestamp: DateParsing.parse(t.value(r, t.column("Date"))), body: t.value(r, t.column("ShareCommentary")), isSelf: true, url: t.value(r, t.column("ShareLink")))) }
            return true
        }
        if file.hasPrefix("comments") && t.has("Message", "Link") {
            for r in t.rows { sink.add(Item(source: .linkedin, kind: .comment, timestamp: DateParsing.parse(t.value(r, t.column("Date"))), body: t.value(r, t.column("Message")), isSelf: true, url: t.value(r, t.column("Link")))) }
            return true
        }
        if file.hasPrefix("reactions") && t.has("Type", "Link") {
            for r in t.rows { sink.add(Item(source: .linkedin, kind: .reaction, timestamp: DateParsing.parse(t.value(r, t.column("Date"))), title: t.value(r, t.column("Type")), isSelf: true, url: t.value(r, t.column("Link")))) }
            return true
        }
        if file.hasPrefix("skills") && t.has("Name") {
            for r in t.rows { sink.add(Item(source: .linkedin, kind: .interest, timestamp: nil, title: t.value(r, t.column("Name")), category: "skill")) }
            return true
        }
        if t.has("Company Name", "Title", "Started On") {
            for r in t.rows {
                sink.add(Item(source: .linkedin, kind: .profile, timestamp: DateParsing.parse(t.value(r, t.column("Started On"))),
                              title: "\(t.value(r, t.column("Title")) ?? "Role") at \(t.value(r, t.column("Company Name")) ?? "company")",
                              body: t.value(r, t.column("Description")), isSelf: true, category: "career"))
            }
            return true
        }
        if t.has("School Name", "Degree Name") {
            for r in t.rows {
                sink.add(Item(source: .linkedin, kind: .profile, timestamp: DateParsing.parse(t.value(r, t.column("Start Date"))),
                              title: [t.value(r, t.column("Degree Name")), t.value(r, t.column("School Name"))].compactMap { $0 }.joined(separator: " — "),
                              body: t.value(r, t.column("Notes")), isSelf: true, category: "education"))
            }
            return true
        }
        if t.has("Content Title", "Content Type") {
            for r in t.rows {
                sink.add(Item(source: .linkedin, kind: .read, timestamp: DateParsing.parse(t.value(r, t.column("Content Last Watched Date (if viewed)", "Content Completed At (if completed)"))),
                              title: t.value(r, t.column("Content Title")), body: t.value(r, t.column("Content Description")), isSelf: true, category: "learning"))
            }
            return true
        }
        if file.hasPrefix("profile") && t.has("First Name", "Last Name", "Headline") {
            for r in t.rows {
                let name = [t.value(r, t.column("First Name")), t.value(r, t.column("Last Name"))].compactMap { $0 }.joined(separator: " ")
                if !name.isEmpty { sink.ownerHint(name) }
                sink.add(Item(source: .linkedin, kind: .profile, timestamp: nil, title: t.value(r, t.column("Headline")), body: t.value(r, t.column("Summary")),
                              actor: name, isSelf: true, category: t.value(r, t.column("Industry"))))
            }
            return true
        }
        // Reddit
        if t.has("permalink", "subreddit", "body") && !t.has("title") {
            for r in t.rows { sink.add(Item(source: .reddit, kind: .comment, timestamp: DateParsing.parse(t.value(r, t.column("date"))), body: t.value(r, t.column("body")), isSelf: true, counterpart: t.value(r, t.column("subreddit")).map { "r/\($0)" }, url: t.value(r, t.column("permalink")), category: t.value(r, t.column("subreddit")))) }
            return true
        }
        if t.has("permalink", "subreddit", "title") {
            for r in t.rows { sink.add(Item(source: .reddit, kind: .post, timestamp: DateParsing.parse(t.value(r, t.column("date"))), title: t.value(r, t.column("title")), body: t.value(r, t.column("body")), isSelf: true, counterpart: t.value(r, t.column("subreddit")).map { "r/\($0)" }, url: t.value(r, t.column("url", "permalink")), category: t.value(r, t.column("subreddit")))) }
            return true
        }
        if file.contains("subscribed_subreddits") && t.has("subreddit") {
            for r in t.rows { sink.add(Item(source: .reddit, kind: .follow, timestamp: nil, title: t.value(r, t.column("subreddit")).map { "r/\($0)" }, category: "subreddit")) }
            return true
        }
        if file.contains("votes") && t.has("permalink", "direction") {
            for r in t.rows where t.value(r, t.column("direction")) == "up" {
                let link = t.value(r, t.column("permalink")) ?? ""
                let sub = link.components(separatedBy: "/r/").dropFirst().first?.split(separator: "/").first.map(String.init)
                sink.add(Item(source: .reddit, kind: .like, timestamp: nil, title: sub.map { "r/\($0)" }, isSelf: true, url: link, category: sub))
            }
            return true
        }
        if file.contains("saved") && t.has("permalink") {
            for r in t.rows { sink.add(Item(source: .reddit, kind: .save, timestamp: nil, title: t.value(r, t.column("permalink")), isSelf: true, url: t.value(r, t.column("permalink")))) }
            return true
        }
        if t.has("from", "to", "body") && t.has("date") {
            for r in t.rows {
                let from = t.value(r, t.column("from"))
                let thread = "reddit:" + (t.value(r, t.column("thread_id")) ?? StableHash.hex((t.value(r, t.column("to")) ?? "") + (from ?? "")))
                sink.add(Item(source: .reddit, kind: .message, timestamp: DateParsing.parse(t.value(r, t.column("date"))), title: t.value(r, t.column("subject")),
                              body: t.value(r, t.column("body")), actor: from, isSelf: context.isOwner(from), threadId: thread, counterpart: t.value(r, t.column("to"))))
            }
            return true
        }
        // YouTube subscriptions (Takeout CSV)
        if t.has("Channel Id", "Channel Title") {
            for r in t.rows { sink.add(Item(source: .youtube, kind: .follow, timestamp: nil, title: t.value(r, t.column("Channel Title")), url: t.value(r, t.column("Channel Url")), category: "subscription")) }
            return true
        }
        return false
    }

    static func durationMinutes(_ s: String?) -> Double? {
        guard let s else { return nil }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        return parts[0] * 60 + parts[1] + parts[2] / 60
    }

    /// Fallback for unknown CSV files: picks date / text / author columns by header names.
    static func parseGeneric(table t: CSVTable, path: String, sink: ItemSink) {
        let dateCol = t.column("date", "time", "timestamp", "created", "created_at", "datetime", "start time", "date played")
            ?? t.header.firstIndex { $0.lowercased().contains("date") || $0.lowercased().contains("time") }
        let textCol = t.column("text", "message", "content", "body", "comment", "note", "description", "title", "name", "query", "subject")
            ?? t.header.firstIndex { h in ["text", "message", "title", "name"].contains { h.lowercased().contains($0) } }
        let authorCol = t.column("from", "sender", "author", "user", "username")
        let category = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        guard textCol != nil || dateCol != nil else {
            for r in t.rows.prefix(50_000) {
                let joined = zip(t.header, r).map { "\($0): \($1)" }.joined(separator: " · ")
                sink.add(Item(source: .generic, kind: .activity, timestamp: nil, title: String(joined.prefix(300)), category: category))
            }
            return
        }
        for r in t.rows.prefix(300_000) {
            let text = t.value(r, textCol) ?? zip(t.header, r).filter { !$0.1.isEmpty }.prefix(4).map { "\($0): \($1)" }.joined(separator: " · ")
            guard !text.isEmpty else { continue }
            sink.add(Item(source: .generic, kind: .activity, timestamp: DateParsing.parse(t.value(r, dateCol)), title: text, actor: t.value(r, authorCol), category: category))
        }
    }
}
