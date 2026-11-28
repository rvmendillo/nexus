import Foundation

/// Instagram, Facebook and Messenger "Download Your Information" JSON exports.
enum MetaParsers {
    static func source(for path: String, context: ParseContext, isMessage: Bool) -> SourceKind {
        let p = path.lowercased()
        let instagram = p.contains("instagram") || context.platform == .instagram
        if instagram { return .instagram }
        if isMessage { return .messenger }
        if p.contains("messenger") { return .messenger }
        return .facebook
    }

    static func fix(_ s: String?) -> String? { s.map(TextUtils.fixMojibake) }

    // MARK: Messages (classic snake_case + Messenger E2EE camelCase)

    static func isMessageFile(_ root: Any) -> Bool {
        guard let d = root as? [String: Any], let msgs = d["messages"] as? [Any] else { return false }
        return d["participants"] != nil || msgs.isEmpty == false
    }

    static func parseMessages(_ root: Any, path: String, context: ParseContext, sink: ItemSink) {
        guard let d = J.dict(root) else { return }
        let source = source(for: path, context: context, isMessage: true)
        let participantsRaw = J.arr(d["participants"]) ?? []
        let participants: [String] = participantsRaw.compactMap { p in
            if let s = p as? String { return fix(s) }
            return fix(J.str(J.dict(p)?["name"]))
        }
        let title = fix(J.str(d["title"]) ?? J.str(d["threadName"])) ?? participants.filter { context.isOwner($0) != true }.joined(separator: ", ")
        let threadPath = J.str(d["thread_path"]) ?? folderKey(path) ?? title
        let threadId = "\(source.rawValue):" + StableHash.hex(threadPath.lowercased())
        sink.add(conversation: Conversation(id: threadId, source: source, title: title.isEmpty ? "Conversation" : title,
                                            participants: participants, isGroup: participants.count > 2))
        for m in J.dicts(d["messages"]) {
            let sender = fix(J.str(m["sender_name"]) ?? J.str(m["senderName"])) ?? "Unknown"
            let ts = J.time(m["timestamp_ms"]) ?? J.time(m["timestamp"])
            var text = fix(J.str(m["content"]) ?? J.str(m["text"]))
            if J.bool(m["is_unsent"]) == true || J.bool(m["isUnsent"]) == true { continue }
            var category: String? = nil
            var url: String? = J.str(J.dict(m["share"])?["link"])
            if let photos = J.arr(m["photos"]) ?? J.arr(m["media"]), !photos.isEmpty, text == nil {
                category = "media"
                text = "[\(photos.count) photo\(photos.count == 1 ? "" : "s")]"
            }
            if J.arr(m["videos"])?.isEmpty == false && text == nil { category = "media"; text = "[video]" }
            if J.arr(m["audio_files"])?.isEmpty == false && text == nil { category = "voice"; text = "[voice message]" }
            if let sticker = J.dict(m["sticker"]), text == nil { category = "sticker"; text = "[sticker]"; url = url ?? J.str(sticker["uri"]) }
            if J.arr(m["gifs"])?.isEmpty == false && text == nil { category = "gif"; text = "[GIF]" }
            if url != nil && text == nil { text = url }
            guard let body = text else { continue }
            let reactions = J.dicts(m["reactions"]).compactMap { fix(J.str($0["reaction"])) }
            var meta: [String: String]? = nil
            if !reactions.isEmpty { meta = ["reactions": reactions.joined()] }
            let others = participants.filter { $0 != sender }
            sink.add(Item(source: source, kind: .message, timestamp: ts, body: body, actor: sender,
                          isSelf: context.isOwner(sender), threadId: threadId,
                          counterpart: others.count == 1 ? others[0] : title, url: url, category: category, meta: meta))
        }
    }

    static func folderKey(_ path: String) -> String? {
        let comps = path.split(separator: "/")
        guard comps.count >= 2 else { return nil }
        return comps.dropLast().suffix(2).joined(separator: "/")
    }

    // MARK: Profile / owner detection

    static func ownerName(from root: Any) -> String? {
        if let d = J.dict(root) {
            if let profile = J.dict(d["profile_v2"]), let name = J.dict(profile["name"]), let full = J.str(name["full_name"]) { return fix(full) }
            for user in J.dicts(d["profile_user"]) {
                if let map = J.dict(user["string_map_data"]) {
                    if let n = J.str(J.dict(map["Name"])?["value"]) { return fix(n) }
                    if let n = J.str(J.dict(map["Username"])?["value"]) { return fix(n) }
                }
            }
        }
        return nil
    }

    static func ownerUsername(from root: Any) -> String? {
        guard let d = J.dict(root) else { return nil }
        for user in J.dicts(d["profile_user"]) {
            if let map = J.dict(user["string_map_data"]), let n = J.str(J.dict(map["Username"])?["value"]) { return fix(n) }
        }
        return nil
    }

    // MARK: Generic activity files

    static func kind(for path: String) -> (ItemKind, String)? {
        let p = path.lowercased()
        let file = (p as NSString).lastPathComponent.replacingOccurrences(of: ".json", with: "")
        let skip = ["security_and_login", "login_activity", "logins", "devices", "account_activity", "ip_address", "password", "two-factor", "browser_cookies", "information_about_you/device", "autofill", "contact_info", "your_off-meta_activity_settings", "notification", "camera_information", "preferences/settings", "fundraiser"]
        if skip.contains(where: { p.contains($0) }) { return nil }
        if p.contains("story") && (p.contains("interaction") || p.contains("sticker")) { return (.reaction, file) }
        if p.contains("liked") || p.contains("likes") { return (p.contains("page") ? .follow : .like, file) }
        if p.contains("reaction") { return (.reaction, file) }
        if p.contains("comment") { return (.comment, file) }
        if p.contains("saved") || p.contains("collections") { return (.save, file) }
        if p.contains("search") { return (.search, file) }
        if p.contains("follow") || p.contains("friend") || p.contains("connections") || p.contains("close_friends") { return (.follow, file) }
        if p.contains("topics") || p.contains("interest") || p.contains("ads_information") || p.contains("advertisers") || p.contains("ads_and_topics") { return (.interest, file) }
        if p.contains("watched") || p.contains("videos_watched") { return (.watch, file) }
        if p.contains("viewed") || p.contains("impressions") || p.contains("seen") || p.contains("visited") || p.contains("link_history") { return (.view, file) }
        if p.contains("event") { return (.event, file) }
        if p.contains("location") || p.contains("check-in") || p.contains("places") { return (.location, file) }
        if p.contains("posts") || p.contains("stories") || p.contains("content/") || p.contains("reels") || p.contains("your_posts") || p.contains("status_updates") { return (.post, file) }
        if p.contains("groups") || p.contains("pages") { return (.activity, file) }
        if p.contains("profile") || p.contains("personal_information") { return (.profile, file) }
        return (.activity, file)
    }

    /// Walks any Meta activity JSON and turns record-like objects into items.
    static func parseActivity(_ root: Any, path: String, context: ParseContext, sink: ItemSink) {
        guard let (kind, category) = kind(for: path) else { return }
        let source = source(for: path, context: context, isMessage: false)
        var emitted = 0
        func emit(_ obj: [String: Any]) -> Bool {
            var texts: [String] = []
            var urls: [String] = []
            var ts: Double? = J.time(obj["timestamp"]) ?? J.time(obj["creation_timestamp"]) ?? J.time(obj["start_timestamp"])
            var counterpart: String? = nil
            var author: String? = nil

            if let t = J.str(obj["title"]).map(TextUtils.fixMojibake) { texts.append(t) }
            if let n = J.str(obj["name"]).map(TextUtils.fixMojibake) { texts.append(n) }
            for entry in J.dicts(obj["string_list_data"]) {
                if ts == nil { ts = J.time(entry["timestamp"]) }
                if let v = J.str(entry["value"]).map(TextUtils.fixMojibake) { texts.append(v); counterpart = counterpart ?? v }
                if let h = J.str(entry["href"]) { urls.append(h) }
            }
            if let map = J.dict(obj["string_map_data"]) {
                for key in map.keys.sorted() {
                    guard let v = J.dict(map[key]) else { continue }
                    if let t = J.time(v["timestamp"]), ts == nil || ["time", "date"].contains(where: key.lowercased().contains) { ts = t }
                    if let s = J.str(v["value"]).map(TextUtils.fixMojibake) {
                        let k = key.lowercased()
                        if k.contains("owner") || k.contains("author") || k.contains("username") { counterpart = s }
                        texts.append(k == "comment" || k == "search" || k == "name" || k == "interest" || k == "query" ? s : "\(key): \(s)")
                    }
                    if let h = J.str(v["href"]) { urls.append(h) }
                }
            }
            for lv in J.dicts(obj["label_values"]) {
                if let v = J.str(lv["value"]).map(TextUtils.fixMojibake) {
                    let label = J.str(lv["label"]) ?? ""
                    texts.append(label.isEmpty ? v : "\(label): \(v)")
                    if label.lowercased().contains("owner") || label.lowercased().contains("author") { counterpart = v }
                }
                if let h = J.str(lv["href"]) { urls.append(h) }
                if ts == nil { ts = J.time(lv["timestamp_value"]) }
            }
            for d in J.dicts(obj["data"]) {
                if let post = J.str(d["post"]).map(TextUtils.fixMojibake) { texts.append(post) }
                if let c = J.dict(d["comment"]) {
                    if let s = J.str(c["comment"]).map(TextUtils.fixMojibake) { texts.append(s) }
                    author = J.str(c["author"]).map(TextUtils.fixMojibake)
                    if ts == nil { ts = J.time(c["timestamp"]) }
                }
                if let r = J.dict(d["reaction"]) {
                    if let s = J.str(r["reaction"]) { texts.append(s) }
                    author = J.str(r["actor"]).map(TextUtils.fixMojibake)
                }
                if let s = J.str(d["text"]).map(TextUtils.fixMojibake) { texts.append(s) }
                if let s = J.str(d["name"]).map(TextUtils.fixMojibake) { texts.append(s) }
            }
            for a in J.dicts(obj["attachments"]) {
                for d in J.dicts(a["data"]) {
                    if let ext = J.dict(d["external_context"]) {
                        if let u = J.str(ext["url"]) { urls.append(u) }
                        if let n = J.str(ext["name"]).map(TextUtils.fixMojibake) { texts.append(n) }
                    }
                    if let s = J.str(d["text"]).map(TextUtils.fixMojibake) { texts.append(s) }
                    if let place = J.dict(d["place"]), let n = J.str(place["name"]).map(TextUtils.fixMojibake) { texts.append("📍 \(n)") }
                    if let media = J.dict(d["media"]), let t = J.str(media["title"]).map(TextUtils.fixMojibake) { texts.append(t) }
                }
            }
            for media in J.dicts(obj["media"]) {
                if let t = J.str(media["title"]).map(TextUtils.fixMojibake) { texts.append(t) }
                if ts == nil { ts = J.time(media["creation_timestamp"]) }
            }
            var seen = Set<String>()
            let unique = texts.filter { !$0.isEmpty && seen.insert($0).inserted }
            guard !unique.isEmpty || !urls.isEmpty else { return false }
            let title = unique.first
            let body = unique.dropFirst().joined(separator: "\n")
            let selfFlag: Bool? = (kind == .post || kind == .comment || kind == .search || kind == .like || kind == .save) ? (author.map { context.isOwner($0) ?? true } ?? true) : nil
            sink.add(Item(source: source, kind: kind, timestamp: ts, title: title, body: body.isEmpty ? nil : body,
                          actor: author, isSelf: selfFlag, counterpart: counterpart, url: urls.first, category: category))
            emitted += 1
            return true
        }

        func walk(_ node: Any, depth: Int) {
            guard depth < 8, emitted < 300_000 else { return }
            if let obj = node as? [String: Any] {
                let recordLike = obj["timestamp"] != nil || obj["creation_timestamp"] != nil || obj["string_map_data"] != nil
                    || obj["string_list_data"] != nil || obj["label_values"] != nil || obj["start_timestamp"] != nil
                    || (obj["name"] != nil && obj.count <= 4)
                if recordLike && emit(obj) { return }
                for (_, v) in obj { walk(v, depth: depth + 1) }
            } else if let list = node as? [Any] {
                if list.allSatisfy({ $0 is String }) && depth <= 2 {
                    for s in list.compactMap({ $0 as? String }) where kind == .interest || kind == .follow || kind == .activity {
                        sink.add(Item(source: source, kind: kind == .activity ? .interest : kind, timestamp: nil,
                                      title: TextUtils.fixMojibake(s), category: category))
                        emitted += 1
                    }
                    return
                }
                for v in list { walk(v, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
    }
}
