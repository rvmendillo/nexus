import Foundation

enum WhatsAppParser {
    // [12/31/23, 10:15:32 PM] Name: text   |   12/31/23, 22:15 - Name: text   |   31.12.23, 22:15 - Name: text
    static let line = try! NSRegularExpression(pattern: #"^‎?\[?(\d{1,4})[./-](\d{1,2})[./-](\d{1,4}),?\s+(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*([AaPp]\.?\s?[Mm]\.?)?\]?\s*[-–]?\s*(.*)$"#)

    static func looksLikeWhatsApp(_ head: String) -> Bool {
        let lines = head.split(separator: "\n", maxSplits: 12).map(String.init)
        let hits = lines.filter { line.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
        return hits.count >= max(2, lines.count / 3)
    }

    static func parse(text: String, chatName: String, context: ParseContext, sink: ItemSink) {
        struct Raw { var a: Int; var b: Int; var c: Int; var h: Int; var m: Int; var s: Int; var ampm: String?; var rest: String }
        var raws: [Raw] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let l = rawLine.replacingOccurrences(of: "\u{202F}", with: " ")
            let ns = l as NSString
            if let match = line.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) {
                func g(_ i: Int) -> String? {
                    let r = match.range(at: i)
                    return r.location == NSNotFound ? nil : ns.substring(with: r)
                }
                raws.append(Raw(a: Int(g(1) ?? "") ?? 0, b: Int(g(2) ?? "") ?? 0, c: Int(g(3) ?? "") ?? 0,
                                h: Int(g(4) ?? "") ?? 0, m: Int(g(5) ?? "") ?? 0, s: Int(g(6) ?? "0") ?? 0,
                                ampm: g(7), rest: g(8) ?? ""))
            } else if !raws.isEmpty, !l.isEmpty {
                raws[raws.count - 1].rest += "\n" + l
            }
        }
        guard !raws.isEmpty else { return }
        // Resolve day/month order from the data itself.
        let yearFirst = raws.contains { $0.a > 31 }
        let dayFirst = !yearFirst && (raws.contains { $0.a > 12 } || (!raws.contains { $0.b > 12 } && Locale.current.identifier.hasPrefix("en_US") == false))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let threadId = "whatsapp:" + StableHash.hex(chatName.lowercased())
        var participants = Set<String>()
        for r in raws {
            var year = yearFirst ? r.a : r.c
            let month = yearFirst ? r.b : (dayFirst ? r.b : r.a)
            let day = yearFirst ? r.c : (dayFirst ? r.a : r.b)
            if year < 100 { year += 2000 }
            var hour = r.h
            if let ap = r.ampm?.lowercased() {
                if ap.hasPrefix("p") && hour < 12 { hour += 12 }
                if ap.hasPrefix("a") && hour == 12 { hour = 0 }
            }
            let ts = cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: r.m, second: r.s))?.timeIntervalSince1970
            let rest = r.rest
            guard let colon = rest.range(of: ": ") else { continue } // system message
            let sender = String(rest[..<colon.lowerBound]).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{200E}", with: "")
            var body = String(rest[colon.upperBound...]).replacingOccurrences(of: "\u{200E}", with: "")
            guard !sender.isEmpty, sender.count < 60 else { continue }
            var category: String? = nil
            if body.contains("<attached:") || body.hasSuffix("omitted") || body.contains("<Media omitted>") {
                category = "media"
                body = body.contains("image") || body.contains("PHOTO") ? "[photo]" : body.contains("video") || body.contains("VIDEO") ? "[video]" : body.contains("audio") || body.contains("AUDIO") ? "[voice message]" : body.contains("sticker") || body.contains("STICKER") ? "[sticker]" : "[attachment]"
            }
            if body == "This message was deleted" || body == "You deleted this message" { continue }
            participants.insert(sender)
            sink.add(Item(source: .whatsapp, kind: .message, timestamp: ts, body: body, actor: sender,
                          isSelf: context.isOwner(sender), threadId: threadId, counterpart: chatName, category: category))
        }
        sink.add(conversation: Conversation(id: threadId, source: .whatsapp, title: chatName, participants: Array(participants).sorted(), isGroup: participants.count > 2))
    }

    static func chatName(from path: String, archiveName: String) -> String {
        let candidates = [(path as NSString).lastPathComponent, (archiveName as NSString).lastPathComponent]
        for c in candidates {
            let base = (c as NSString).deletingPathExtension
            for prefix in ["WhatsApp Chat with ", "WhatsApp Chat - ", "Chat de WhatsApp con ", "WhatsApp-Chat mit "] where base.hasPrefix(prefix) {
                return String(base.dropFirst(prefix.count))
            }
            if base != "_chat" && !base.isEmpty && !base.lowercased().hasPrefix("whatsapp chat") { return base }
        }
        return "WhatsApp chat"
    }
}

enum TelegramParser {
    static func matches(_ root: Any) -> Bool {
        guard let d = J.dict(root) else { return false }
        if J.dict(d["chats"]) != nil { return true }
        if d["messages"] != nil, d["type"] != nil, d["id"] != nil, d["participants"] == nil { return true }
        return false
    }

    static func parse(_ root: Any, context: inout ParseContext, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        if let info = J.dict(d["personal_information"]) {
            let name = [J.str(info["first_name"]), J.str(info["last_name"])].compactMap { $0 }.joined(separator: " ")
            if !name.isEmpty { context.addOwner(name); sink.ownerHint(name) }
            if let uid = J.str(info["user_id"]) { context.ownerIds.insert("user" + uid) }
        }
        var chats: [[String: Any]] = []
        if let list = J.dict(d["chats"]).flatMap({ J.dicts($0["list"]) }) { chats = list }
        else if d["messages"] != nil { chats = [d] }
        for chat in chats {
            let name = J.str(chat["name"]) ?? "Telegram chat"
            let type = J.str(chat["type"]) ?? ""
            let threadId = "telegram:" + (J.str(chat["id"]) ?? StableHash.hex(name))
            var participants = Set<String>()
            for m in J.dicts(chat["messages"]) where J.str(m["type"]) == "message" {
                let from = J.str(m["from"]) ?? "Unknown"
                let text = flatten(m["text"])
                var body = text
                if body.isEmpty {
                    if m["photo"] != nil { body = "[photo]" } else if let mt = J.str(m["media_type"]) { body = "[\(mt.replacingOccurrences(of: "_", with: " "))]" } else { continue }
                }
                let ts = J.time(m["date_unixtime"]) ?? J.time(m["date"])
                let fromId = J.str(m["from_id"])
                let isSelf: Bool? = fromId.map { context.ownerIds.contains($0) } ?? context.isOwner(from)
                participants.insert(from)
                sink.add(Item(source: .telegram, kind: .message, timestamp: ts, body: body, actor: from,
                              isSelf: (context.ownerIds.isEmpty ? context.isOwner(from) : isSelf), threadId: threadId, counterpart: name,
                              category: type.contains("group") || type.contains("channel") ? "group" : nil, selfFixed: !context.ownerIds.isEmpty && fromId != nil))
            }
            sink.add(conversation: Conversation(id: threadId, source: .telegram, title: name, participants: Array(participants).sorted(),
                                                isGroup: type.contains("group") || type.contains("channel")))
        }
    }

    static func flatten(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let list = v as? [Any] {
            return list.map { part -> String in
                if let s = part as? String { return s }
                return J.str(J.dict(part)?["text"]) ?? ""
            }.joined()
        }
        return ""
    }
}

enum DiscordParser {
    static func parseChannel(_ root: Any, path: String, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        let folder = (path as NSString).deletingLastPathComponent
        let threadId = "discord:" + StableHash.hex(folder.lowercased())
        var title = J.str(d["name"]) ?? "Discord channel"
        if let guild = J.dict(d["guild"]), let g = J.str(guild["name"]) { title = "\(g) · #\(title)" }
        let recipients = (J.arr(d["recipients"]) ?? []).compactMap { J.str($0) }
        sink.add(conversation: Conversation(id: threadId, source: .discord, title: title, participants: recipients, isGroup: J.dict(d["guild"]) != nil || recipients.count > 2))
    }

    /// Discord packages only contain the account owner's own messages.
    static func parseMessages(data: Data, path: String, sink: ItemSink) {
        let folder = (path as NSString).deletingLastPathComponent
        let threadId = "discord:" + StableHash.hex(folder.lowercased())
        if path.lowercased().hasSuffix(".json"), let list = try? J.parse(data) as? [Any] {
            for m in J.dicts(list) {
                guard let text = J.str(m["Contents"]) ?? J.str(m["contents"]) else { continue }
                sink.add(Item(source: .discord, kind: .message, timestamp: J.time(m["Timestamp"]) ?? J.time(m["timestamp"]), body: text,
                              actor: "You", isSelf: true, threadId: threadId, selfFixed: true))
            }
        } else {
            let table = CSVTable(text: String(decoding: data, as: UTF8.self))
            let tsCol = table.column("Timestamp"), textCol = table.column("Contents")
            for row in table.rows {
                guard let text = table.value(row, textCol) else { continue }
                sink.add(Item(source: .discord, kind: .message, timestamp: DateParsing.parse(table.value(row, tsCol)), body: text,
                              actor: "You", isSelf: true, threadId: threadId, selfFixed: true))
            }
        }
    }
}

enum TwitterParser {
    static func payload(_ data: Data) -> Any? {
        guard let text = String(data: data, encoding: .utf8), let eq = text.firstIndex(of: "=") else { return nil }
        return try? J.parse(Data(text[text.index(after: eq)...].utf8))
    }

    static func parse(file: String, data: Data, context: inout ParseContext, sink: ItemSink) {
        guard let root = payload(data) else { return }
        let rows = J.dicts(root)
        switch file {
        case "account.js":
            for r in rows {
                if let a = J.dict(r["account"]) {
                    if let n = J.str(a["accountDisplayName"]) { context.addOwner(n); sink.ownerHint(n) }
                    if let u = J.str(a["username"]) { context.addOwner(u) }
                    if let id = J.str(a["accountId"]) { context.ownerIds.insert(id) }
                }
            }
        case "tweets.js", "tweet.js", "community-tweet.js", "note-tweet.js":
            for r in rows {
                guard let t = J.dict(r["tweet"]) ?? J.dict(r["noteTweet"]) else { continue }
                let text = J.str(t["full_text"]) ?? J.str(J.dict(t["core"])?["text"]) ?? ""
                guard !text.isEmpty else { continue }
                let kind: ItemKind = text.hasPrefix("RT @") ? .like : (J.str(t["in_reply_to_screen_name"]) != nil ? .comment : .post)
                let tags = J.dicts(J.dict(t["entities"])?["hashtags"]).compactMap { J.str($0["text"]) }
                sink.add(Item(source: .twitter, kind: kind, timestamp: J.time(t["created_at"]) ?? J.time(t["createdAt"]), body: text,
                              actor: "You", isSelf: kind != .like, counterpart: J.str(t["in_reply_to_screen_name"]),
                              category: tags.isEmpty ? nil : tags.joined(separator: " "),
                              value: J.num(t["favorite_count"])))
            }
        case "like.js":
            for r in rows {
                guard let l = J.dict(r["like"]), let text = J.str(l["fullText"]) else { continue }
                sink.add(Item(source: .twitter, kind: .like, timestamp: nil, body: text, isSelf: true, url: J.str(l["expandedUrl"]),
                              identity: ["twitter-like", J.str(l["tweetId"]) ?? text]))
            }
        case "direct-messages.js", "direct-messages-group.js":
            for r in rows {
                guard let conv = J.dict(r["dmConversation"]) else { continue }
                let cid = J.str(conv["conversationId"]) ?? UUID().uuidString
                let threadId = "twitter:" + cid
                var people = Set<String>()
                for m in J.dicts(conv["messages"]) {
                    guard let mc = J.dict(m["messageCreate"]), let text = J.str(mc["text"]) else { continue }
                    let sender = J.str(mc["senderId"]) ?? "unknown"
                    people.insert(sender)
                    let mine = context.ownerIds.contains(sender)
                    sink.add(Item(source: .twitter, kind: .message, timestamp: J.time(mc["createdAt"]), body: text,
                                  actor: mine ? "You" : "@\(sender)", isSelf: context.ownerIds.isEmpty ? nil : mine, threadId: threadId,
                                  selfFixed: !context.ownerIds.isEmpty))
                }
                sink.add(conversation: Conversation(id: threadId, source: .twitter, title: "DM \(cid.prefix(8))", participants: Array(people), isGroup: file.contains("group")))
            }
        case "personalization.js":
            for r in rows {
                guard let p = J.dict(r["p13nData"]), let interests = J.dict(p["interests"]) else { continue }
                for i in J.dicts(interests["interests"]) where J.bool(i["isDisabled"]) != true {
                    if let n = J.str(i["name"]) { sink.add(Item(source: .twitter, kind: .interest, timestamp: nil, title: n, category: "inferred interest")) }
                }
            }
        case "following.js", "follower.js":
            for r in rows {
                guard let f = J.dict(r["following"]) ?? J.dict(r["follower"]) else { continue }
                sink.add(Item(source: .twitter, kind: .follow, timestamp: nil, title: J.str(f["userLink"]) ?? J.str(f["accountId"]),
                              url: J.str(f["userLink"]), category: file == "following.js" ? "following" : "follower"))
            }
        default:
            break
        }
    }
}

enum TikTokParser {
    static func matches(_ root: Any) -> Bool {
        guard let d = J.dict(root) else { return false }
        let keys = Set(d.keys.map { $0.lowercased() })
        return keys.contains("activity") || keys.contains("your activity") || (keys.contains("profile") && keys.contains("video"))
            || keys.contains("tiktok live") || keys.contains("direct message") || keys.contains("direct messages")
    }

    static func parse(_ root: Any, context: ParseContext, sink: ItemSink) {
        func kindFor(_ path: [String]) -> ItemKind? {
            let p = path.joined(separator: "/").lowercased()
            if p.contains("login") || p.contains("device") || p.contains("purchase") || p.contains("payment") { return nil }
            if p.contains("chat") || p.contains("message") { return .message }
            if p.contains("search") { return .search }
            if p.contains("comment") { return .comment }
            if p.contains("like") || p.contains("favorite") || p.contains("favourite") { return .like }
            if p.contains("browsing") || p.contains("watch") { return .watch }
            if p.contains("follow") || p.contains("fans") || p.contains("friend") { return .follow }
            if p.contains("share") { return .activity }
            if p.contains("video") || p.contains("post") { return .post }
            return .activity
        }
        var count = 0
        func walk(_ node: Any, path: [String]) {
            guard count < 400_000 else { return }
            if let obj = node as? [String: Any] {
                let date = obj["Date"] ?? obj["date"]
                if date != nil, let kind = kindFor(path) {
                    let ts = J.time(date)
                    let text = J.str(obj["Content"]) ?? J.str(obj["Comment"]) ?? J.str(obj["SearchTerm"]) ?? J.str(obj["comment"])
                        ?? J.str(obj["Title"]) ?? J.str(obj["UserName"]) ?? J.str(obj["Link"]) ?? J.str(obj["link"]) ?? J.str(obj["VideoLink"])
                    guard let body = text else { return }
                    var threadId: String? = nil
                    var counterpart: String? = nil
                    var isSelf: Bool? = kind == .message ? nil : true
                    if kind == .message, let chatKey = path.last(where: { $0.lowercased().contains("chat history with") }) {
                        counterpart = chatKey.replacingOccurrences(of: "Chat History with ", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                        threadId = "tiktok:" + StableHash.hex(chatKey.lowercased())
                        let from = J.str(obj["From"]) ?? J.str(obj["from"])
                        if let from, let counterpart { isSelf = from.lowercased() != counterpart.lowercased() } else { isSelf = nil }
                        if let threadId, let counterpart { sink.add(conversation: Conversation(id: threadId, source: .tiktok, title: counterpart, participants: [counterpart])) }
                        sink.add(Item(source: .tiktok, kind: .message, timestamp: ts, body: body, actor: from, isSelf: isSelf, threadId: threadId, counterpart: counterpart, selfFixed: isSelf != nil))
                    } else {
                        sink.add(Item(source: .tiktok, kind: kind, timestamp: ts, title: body.hasPrefix("http") ? nil : body,
                                      isSelf: isSelf, url: body.hasPrefix("http") ? body : J.str(obj["Link"]),
                                      category: path.suffix(2).joined(separator: " / ")))
                    }
                    count += 1
                    return
                }
                for (k, v) in obj { walk(v, path: path + [k]) }
            } else if let list = node as? [Any] {
                for v in list { walk(v, path: path) }
            }
        }
        walk(root, path: [])
    }
}

enum SnapchatParser {
    static func parse(file: String, root: Any, context: ParseContext, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        switch file {
        case "chat_history.json":
            for (key, value) in d {
                for m in J.dicts(value) {
                    let from = J.str(m["From"]) ?? key
                    let text = J.str(m["Content"]) ?? J.str(m["Text"]) ?? (J.str(m["Media Type"]).map { "[\($0.lowercased())]" })
                    guard let body = text else { continue }
                    let isSender = J.bool(m["IsSender"])
                    let threadId = "snapchat:" + StableHash.hex((J.str(m["Conversation Title"]) ?? key).lowercased())
                    sink.add(Item(source: .snapchat, kind: .message, timestamp: J.time(m["Created"]), body: body, actor: from,
                                  isSelf: isSender ?? context.isOwner(from), threadId: threadId, counterpart: key, selfFixed: isSender != nil))
                }
                let threadId = "snapchat:" + StableHash.hex(key.lowercased())
                sink.add(conversation: Conversation(id: threadId, source: .snapchat, title: key, participants: [key]))
            }
        case "friends.json":
            for (_, value) in d {
                for f in J.dicts(value) {
                    guard let name = J.str(f["Display Name"]) ?? J.str(f["Username"]) else { continue }
                    sink.add(Item(source: .snapchat, kind: .follow, timestamp: J.time(f["Creation Timestamp"]), title: name, category: "friend"))
                }
            }
        case "user_profile.json":
            if let interests = J.arr(d["Interest Categories"]) {
                for i in interests.compactMap({ J.str($0) }) { sink.add(Item(source: .snapchat, kind: .interest, timestamp: nil, title: i, category: "inferred interest")) }
            }
            for e in J.dicts(d["Engagement"]) {
                if let event = J.str(e["Event"]), let occ = J.num(e["Occurrences"]) {
                    sink.add(Item(source: .snapchat, kind: .activity, timestamp: nil, title: event, category: "engagement", value: occ))
                }
            }
        case "location_history.json":
            for (key, value) in d where key.lowercased().contains("visit") || key.lowercased().contains("frequent") || key.lowercased().contains("home") {
                for loc in J.dicts(value) {
                    let name = J.str(loc["City"]) ?? J.str(loc["Location"]) ?? J.str(loc["Region"])
                    sink.add(Item(source: .snapchat, kind: .location, timestamp: J.time(loc["Date"]), title: name, category: key))
                }
            }
        case "search_history.json":
            for (_, value) in d {
                for s in J.dicts(value) {
                    if let q = J.str(s["Search Term"]) { sink.add(Item(source: .snapchat, kind: .search, timestamp: J.time(s["Date and time"]), title: q, isSelf: true)) }
                }
            }
        default:
            break
        }
    }
}
