import Foundation
import AuthenticationServices
import CryptoKit
import UIKit
import NexusKit

/// Account connectors. Public ones need only a username; OAuth ones use the system sign-in sheet
/// (PKCE / device flow / dynamic registration) — tokens stay on this iPhone.
enum WebConnectors {
    static func getJSON(_ url: URL, token: String? = nil, headers: [String: String] = [:]) async throws -> Any {
        var req = URLRequest(url: url)
        req.setValue("NEXUS-iOS/3.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "NEXUS", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: http.statusCode == 404 ? "Account not found." : http.statusCode == 429 ? "The service is rate-limiting requests. Try again in a few minutes." : "The service returned an error (\(http.statusCode))."])
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    static func dicts(_ v: Any?) -> [[String: Any]] { (v as? [Any])?.compactMap { $0 as? [String: Any] } ?? [] }
    static func str(_ v: Any?) -> String? { v as? String }

    // MARK: GitHub (public)

    static func github(username: String, token: String? = nil) async throws -> [Item] {
        var items: [Item] = []
        let user = username.trimmingCharacters(in: .whitespaces)
        for page in 1...3 {
            let repos = dicts(try await getJSON(URL(string: "https://api.github.com/users/\(user)/repos?per_page=100&sort=updated&page=\(page)")!, token: token))
            for r in repos {
                items.append(Item(source: .github, kind: .post, timestamp: DateParsing.parse(str(r["created_at"])), title: str(r["full_name"]),
                                  body: [str(r["description"]), str(r["language"]).map { "Language: \($0)" }].compactMap { $0 }.joined(separator: "\n"),
                                  isSelf: true, url: str(r["html_url"]), category: str(r["language"]) ?? "repository",
                                  value: (r["stargazers_count"] as? NSNumber)?.doubleValue, identity: ["gh-repo", str(r["full_name"])]))
            }
            if repos.count < 100 { break }
        }
        let starred = dicts(try await getJSON(URL(string: "https://api.github.com/users/\(user)/starred?per_page=100")!, token: token))
        for r in starred {
            items.append(Item(source: .github, kind: .like, timestamp: nil, title: str(r["full_name"]), body: str(r["description"]), isSelf: true,
                              url: str(r["html_url"]), category: str(r["language"]) ?? "starred", identity: ["gh-star", str(r["full_name"])]))
        }
        let events = dicts(try await getJSON(URL(string: "https://api.github.com/users/\(user)/events/public?per_page=100")!, token: token))
        for e in events {
            let type = (str(e["type"]) ?? "Event").replacingOccurrences(of: "Event", with: "")
            let repo = (e["repo"] as? [String: Any]).flatMap { str($0["name"]) } ?? ""
            items.append(Item(source: .github, kind: .activity, timestamp: DateParsing.parse(str(e["created_at"])), title: "\(type) · \(repo)", isSelf: true,
                              category: "github \(type.lowercased())", identity: ["gh-event", str(e["id"])]))
        }
        return items
    }

    // MARK: Bluesky (public AppView, no login)

    static func bluesky(handle: String) async throws -> [Item] {
        var items: [Item] = []
        var cursor: String?
        let actor = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
        for _ in 0..<10 {
            var comps = URLComponents(string: "https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed")!
            comps.queryItems = [URLQueryItem(name: "actor", value: actor), URLQueryItem(name: "limit", value: "100")] + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            guard let root = try await getJSON(comps.url!) as? [String: Any] else { break }
            for f in dicts(root["feed"]) {
                guard let post = f["post"] as? [String: Any], let record = post["record"] as? [String: Any] else { continue }
                let author = (post["author"] as? [String: Any]).flatMap { str($0["handle"]) }
                let mine = author == actor
                items.append(Item(source: .bluesky, kind: mine ? .post : .like, timestamp: DateParsing.parse(str(record["createdAt"])), body: str(record["text"]),
                                  actor: author, isSelf: mine, counterpart: mine ? nil : author, url: str(post["uri"]), identity: ["bsky", str(post["uri"]), mine ? "post" : "repost"]))
            }
            cursor = str(root["cursor"])
            if cursor == nil { break }
        }
        return items
    }

    // MARK: Mastodon (public statuses by handle)

    static func mastodon(handle: String, token: String? = nil) async throws -> [Item] {
        let parts = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@ ")).split(separator: "@")
        guard parts.count == 2 else { throw NSError(domain: "NEXUS", code: 1, userInfo: [NSLocalizedDescriptionKey: "Use the full handle, like name@mastodon.social"]) }
        let user = String(parts[0]), instance = String(parts[1])
        guard let account = try await getJSON(URL(string: "https://\(instance)/api/v1/accounts/lookup?acct=\(user)")!, token: token) as? [String: Any], let id = str(account["id"]) else { return [] }
        var items: [Item] = []
        var maxID: String?
        for _ in 0..<10 {
            let url = URL(string: "https://\(instance)/api/v1/accounts/\(id)/statuses?limit=40" + (maxID.map { "&max_id=\($0)" } ?? ""))!
            let statuses = dicts(try await getJSON(url, token: token))
            if statuses.isEmpty { break }
            for s in statuses {
                let content = TextUtils.stripHTML(str(s["content"]) ?? "")
                let tags = dicts(s["tags"]).compactMap { str($0["name"]) }
                items.append(Item(source: .mastodon, kind: s["reblog"] is NSNull || s["reblog"] == nil ? .post : .like, timestamp: DateParsing.parse(str(s["created_at"])),
                                  body: content, isSelf: true, url: str(s["url"]), category: tags.isEmpty ? nil : tags.map { "#\($0)" }.joined(separator: " "),
                                  identity: ["mastodon", str(s["id"])]))
            }
            maxID = str(statuses.last?["id"])
        }
        return items
    }

    // MARK: Reddit (public JSON)

    static func reddit(username: String) async throws -> [Item] {
        var items: [Item] = []
        for (path, kind) in [("comments", ItemKind.comment), ("submitted", .post)] {
            var after: String?
            for _ in 0..<5 {
                let url = URL(string: "https://www.reddit.com/user/\(username)/\(path).json?limit=100&raw_json=1" + (after.map { "&after=\($0)" } ?? ""))!
                guard let root = try await getJSON(url) as? [String: Any], let data = root["data"] as? [String: Any] else { break }
                for child in dicts(data["children"]) {
                    guard let d = child["data"] as? [String: Any] else { continue }
                    let sub = str(d["subreddit"])
                    items.append(Item(source: .reddit, kind: kind, timestamp: (d["created_utc"] as? NSNumber)?.doubleValue, title: str(d["title"]),
                                      body: str(d["body"]) ?? str(d["selftext"]), isSelf: true, counterpart: sub.map { "r/\($0)" },
                                      url: str(d["permalink"]).map { "https://reddit.com\($0)" }, category: sub, identity: ["reddit", str(d["name"])]))
                }
                after = str(data["after"])
                if after == nil { break }
            }
        }
        return items
    }

    // MARK: Hacker News (Algolia)

    static func hackerNews(username: String) async throws -> [Item] {
        var items: [Item] = []
        for page in 0..<5 {
            guard let root = try await getJSON(URL(string: "https://hn.algolia.com/api/v1/search_by_date?tags=author_\(username)&hitsPerPage=200&page=\(page)")!) as? [String: Any] else { break }
            let hits = dicts(root["hits"])
            for h in hits {
                let isStory = (h["_tags"] as? [String])?.contains("story") == true
                items.append(Item(source: .hackernews, kind: isStory ? .post : .comment, timestamp: (h["created_at_i"] as? NSNumber)?.doubleValue,
                                  title: str(h["title"]) ?? str(h["story_title"]), body: str(h["comment_text"]).map(TextUtils.stripHTML) ?? str(h["story_text"]),
                                  isSelf: true, url: str(h["url"]), identity: ["hn", str(h["objectID"])]))
            }
            if hits.count < 200 { break }
        }
        return items
    }

    // MARK: Chess

    static func chessCom(username: String) async throws -> [Item] {
        guard let root = try await getJSON(URL(string: "https://api.chess.com/pub/player/\(username.lowercased())/games/archives")!) as? [String: Any],
              let archives = root["archives"] as? [String] else { return [] }
        var items: [Item] = []
        for a in archives.suffix(12) {
            guard let url = URL(string: a), let month = try await getJSON(url) as? [String: Any] else { continue }
            for g in dicts(month["games"]) {
                let white = (g["white"] as? [String: Any]) ?? [:], black = (g["black"] as? [String: Any]) ?? [:]
                let meWhite = (str(white["username"]) ?? "").lowercased() == username.lowercased()
                let me = meWhite ? white : black, opp = meWhite ? black : white
                items.append(Item(source: .chess, kind: .activity, timestamp: (g["end_time"] as? NSNumber)?.doubleValue,
                                  title: "Chess (\(str(g["time_class"]) ?? "game")) vs \(str(opp["username"]) ?? "?")", body: "Result: \(str(me["result"]) ?? "?")",
                                  isSelf: true, counterpart: str(opp["username"]), url: str(g["url"]), category: "chess",
                                  value: (me["rating"] as? NSNumber)?.doubleValue, identity: ["chesscom", str(g["url"])]))
            }
        }
        return items
    }

    static func lichess(username: String) async throws -> [Item] {
        var req = URLRequest(url: URL(string: "https://lichess.org/api/games/user/\(username)?max=300&moves=false")!)
        req.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        var items: [Item] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let g = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            let players = g["players"] as? [String: Any] ?? [:]
            let white = (players["white"] as? [String: Any])?["user"] as? [String: Any]
            let black = (players["black"] as? [String: Any])?["user"] as? [String: Any]
            let meWhite = (str(white?["name"]) ?? "").lowercased() == username.lowercased()
            let opp = meWhite ? str(black?["name"]) : str(white?["name"])
            let winner = str(g["winner"])
            let result = winner == nil ? "draw" : ((winner == "white") == meWhite ? "win" : "loss")
            items.append(Item(source: .chess, kind: .activity, timestamp: (g["createdAt"] as? NSNumber)?.doubleValue,
                              title: "Lichess (\(str(g["speed"]) ?? "game")) vs \(opp ?? "?")", body: "Result: \(result)", isSelf: true, counterpart: opp,
                              category: "chess", identity: ["lichess", str(g["id"])]))
        }
        return items
    }

    // MARK: RSS / Atom (blogs, Letterboxd, Substack, YouTube channel feeds)

    static func feed(url: URL, source: SourceKind = .rss, kind: ItemKind = .post) async throws -> [Item] {
        let (data, _) = try await URLSession.shared.data(from: url)
        let parser = FeedParser(data: data)
        return parser.parse().map { e in
            Item(source: source, kind: kind, timestamp: DateParsing.parse(e.date), title: e.title, body: TextUtils.truncate(TextUtils.stripHTML(e.summary), 2_000),
                 isSelf: true, url: e.link, category: parser.feedTitle, identity: ["feed", e.link ?? e.title])
        }
    }

    static func letterboxd(username: String) async throws -> [Item] {
        try await feed(url: URL(string: "https://letterboxd.com/\(username)/rss/")!, source: .letterboxd, kind: .watch)
    }
}

final class FeedParser: NSObject, XMLParserDelegate {
    struct Entry { var title = ""; var link: String?; var date: String?; var summary = "" }
    private let data: Data
    private var entries: [Entry] = []
    private var current: Entry?
    private var text = ""
    private(set) var feedTitle: String?

    init(data: Data) { self.data = data }

    func parse() -> [Entry] {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
        return entries
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "item" || name == "entry" { current = Entry() }
        if name == "link", current != nil, let href = attributes["href"] { current?.link = href }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if current == nil {
            if name == "title", feedTitle == nil { feedTitle = t }
            return
        }
        switch name {
        case "title": current?.title = t
        case "link": if !t.isEmpty { current?.link = t }
        case "pubDate", "published", "updated", "dc:date": if current?.date == nil { current?.date = t }
        case "description", "summary", "content", "content:encoded": if current?.summary.isEmpty == true { current?.summary = t }
        case "item", "entry": if let c = current { entries.append(c) }; current = nil
        default: break
        }
    }
}

/// System sign-in sheet for OAuth flows.
@MainActor
final class OAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = OAuthSession()
    private var session: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }

    func authorize(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let callback { cont.resume(returning: callback) } else { cont.resume(throwing: error ?? URLError(.userCancelledAuthentication)) }
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            session = s
            s.start()
        }
    }

    nonisolated static func pkce() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = Data(bytes).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        return (verifier, challenge)
    }
}

extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}

/// OAuth connectors. Mastodon registers its own app automatically; Spotify/Google/GitHub/Facebook
/// use a client ID you create once in their developer console (free, no secret required).
enum OAuthConnectors {
    static func query(_ url: URL, _ name: String) -> String? {
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        return c?.queryItems?.first { $0.name == name }?.value ?? c?.fragment.flatMap { frag in
            URLComponents(string: "?" + frag)?.queryItems?.first { $0.name == name }?.value
        }
    }

    static func postForm(_ url: URL, _ form: [String: String], headers: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        var comps = URLComponents()
        comps.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    // Mastodon: dynamic client registration → no setup needed.
    static func mastodon(instance: String) async throws -> [Item] {
        let host = instance.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")).replacingOccurrences(of: "https://", with: "")
        let redirect = "nexus://oauth/mastodon"
        let app = try await postForm(URL(string: "https://\(host)/api/v1/apps")!, ["client_name": "NEXUS", "redirect_uris": redirect, "scopes": "read"])
        guard let clientID = app["client_id"] as? String, let secret = app["client_secret"] as? String else { throw URLError(.badServerResponse) }
        var c = URLComponents(string: "https://\(host)/oauth/authorize")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "scope", value: "read")]
        let callback = try await OAuthSession.shared.authorize(url: c.url!, callbackScheme: "nexus")
        guard let code = query(callback, "code") else { throw URLError(.userCancelledAuthentication) }
        let token = try await postForm(URL(string: "https://\(host)/oauth/token")!, ["grant_type": "authorization_code", "code": code, "client_id": clientID, "client_secret": secret, "redirect_uri": redirect, "scope": "read"])
        guard let access = token["access_token"] as? String,
              let me = try await WebConnectors.getJSON(URL(string: "https://\(host)/api/v1/accounts/verify_credentials")!, token: access) as? [String: Any],
              let acct = me["acct"] as? String else { throw URLError(.userAuthenticationRequired) }
        var items = try await WebConnectors.mastodon(handle: "\(acct)@\(host)", token: access)
        for (path, kind) in [("favourites", ItemKind.like), ("bookmarks", .save)] {
            let list = WebConnectors.dicts(try await WebConnectors.getJSON(URL(string: "https://\(host)/api/v1/\(path)?limit=40")!, token: access))
            for s in list {
                items.append(Item(source: .mastodon, kind: kind, timestamp: DateParsing.parse(s["created_at"] as? String), body: TextUtils.stripHTML(s["content"] as? String ?? ""),
                                  isSelf: true, counterpart: (s["account"] as? [String: Any])?["acct"] as? String, url: s["url"] as? String, identity: ["mastodon-\(path)", s["id"] as? String]))
            }
        }
        return items
    }

    // Spotify: Authorization Code + PKCE (needs only a Client ID; add redirect nexus://oauth/spotify in the dashboard).
    static func spotify(clientID: String) async throws -> [Item] {
        let redirect = "nexus://oauth/spotify"
        let (verifier, challenge) = OAuthSession.pkce()
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "redirect_uri", value: redirect),
                        URLQueryItem(name: "code_challenge_method", value: "S256"), URLQueryItem(name: "code_challenge", value: challenge),
                        URLQueryItem(name: "scope", value: "user-top-read user-read-recently-played user-library-read playlist-read-private user-follow-read")]
        let callback = try await OAuthSession.shared.authorize(url: c.url!, callbackScheme: "nexus")
        guard let code = query(callback, "code") else { throw URLError(.userCancelledAuthentication) }
        let token = try await postForm(URL(string: "https://accounts.spotify.com/api/token")!, ["grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "client_id": clientID, "code_verifier": verifier])
        guard let access = token["access_token"] as? String else { throw URLError(.userAuthenticationRequired) }
        var items: [Item] = []
        for range in ["short_term", "medium_term", "long_term"] {
            let artists = (try await WebConnectors.getJSON(URL(string: "https://api.spotify.com/v1/me/top/artists?limit=50&time_range=\(range)")!, token: access) as? [String: Any])?["items"]
            for (rank, a) in WebConnectors.dicts(artists).enumerated() {
                let genres = (a["genres"] as? [String]) ?? []
                items.append(Item(source: .spotify, kind: .interest, timestamp: nil, title: a["name"] as? String, body: genres.joined(separator: ", "),
                                  category: "top artist (\(range.replacingOccurrences(of: "_", with: " ")))", value: Double(rank + 1), identity: ["sp-top-artist", range, a["id"] as? String]))
            }
            let tracks = (try await WebConnectors.getJSON(URL(string: "https://api.spotify.com/v1/me/top/tracks?limit=50&time_range=\(range)")!, token: access) as? [String: Any])?["items"]
            for (rank, t) in WebConnectors.dicts(tracks).enumerated() {
                let artist = WebConnectors.dicts(t["artists"]).first?["name"] as? String
                items.append(Item(source: .spotify, kind: .interest, timestamp: nil, title: t["name"] as? String, counterpart: artist,
                                  category: "top track (\(range.replacingOccurrences(of: "_", with: " ")))", value: Double(rank + 1), identity: ["sp-top-track", range, t["id"] as? String]))
            }
        }
        let recent = (try await WebConnectors.getJSON(URL(string: "https://api.spotify.com/v1/me/player/recently-played?limit=50")!, token: access) as? [String: Any])?["items"]
        for r in WebConnectors.dicts(recent) {
            guard let t = r["track"] as? [String: Any] else { continue }
            let artist = WebConnectors.dicts(t["artists"]).first?["name"] as? String
            items.append(Item(source: .spotify, kind: .listen, timestamp: DateParsing.parse(r["played_at"] as? String), title: t["name"] as? String, isSelf: true,
                              counterpart: artist, category: "music", value: (t["duration_ms"] as? NSNumber)?.doubleValue))
        }
        return items
    }

    // Google (YouTube + Calendar): PKCE with an iOS OAuth client ID; redirect uses the reversed client ID scheme.
    static func google(clientID: String) async throws -> [Item] {
        let scheme = clientID.components(separatedBy: ".").reversed().joined(separator: ".")
        let redirect = "\(scheme):/oauth2redirect"
        let (verifier, challenge) = OAuthSession.pkce()
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "response_type", value: "code"),
                        URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/youtube.readonly https://www.googleapis.com/auth/calendar.readonly"),
                        URLQueryItem(name: "code_challenge", value: challenge), URLQueryItem(name: "code_challenge_method", value: "S256")]
        let callback = try await OAuthSession.shared.authorize(url: c.url!, callbackScheme: scheme)
        guard let code = query(callback, "code") else { throw URLError(.userCancelledAuthentication) }
        let token = try await postForm(URL(string: "https://oauth2.googleapis.com/token")!, ["code": code, "client_id": clientID, "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier])
        guard let access = token["access_token"] as? String else { throw URLError(.userAuthenticationRequired) }
        var items: [Item] = []
        let subs = (try? await WebConnectors.getJSON(URL(string: "https://www.googleapis.com/youtube/v3/subscriptions?part=snippet&mine=true&maxResults=50")!, token: access) as? [String: Any])?["items"]
        for s in WebConnectors.dicts(subs) {
            let sn = s["snippet"] as? [String: Any] ?? [:]
            items.append(Item(source: .youtube, kind: .follow, timestamp: DateParsing.parse(sn["publishedAt"] as? String), title: sn["title"] as? String, body: sn["description"] as? String,
                              category: "subscription", identity: ["yt-sub", s["id"] as? String]))
        }
        let liked = (try? await WebConnectors.getJSON(URL(string: "https://www.googleapis.com/youtube/v3/videos?part=snippet&myRating=like&maxResults=50")!, token: access) as? [String: Any])?["items"]
        for v in WebConnectors.dicts(liked) {
            let sn = v["snippet"] as? [String: Any] ?? [:]
            items.append(Item(source: .youtube, kind: .like, timestamp: DateParsing.parse(sn["publishedAt"] as? String), title: sn["title"] as? String, isSelf: true,
                              counterpart: sn["channelTitle"] as? String, identity: ["yt-like", v["id"] as? String]))
        }
        let timeMin = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-365 * 86_400))
        let events = (try? await WebConnectors.getJSON(URL(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events?maxResults=2500&singleEvents=true&timeMin=\(timeMin)")!, token: access) as? [String: Any])?["items"]
        for e in WebConnectors.dicts(events) {
            let start = (e["start"] as? [String: Any]).flatMap { ($0["dateTime"] as? String) ?? ($0["date"] as? String) }
            items.append(Item(source: .calendar, kind: .event, timestamp: DateParsing.parse(start), title: e["summary"] as? String, body: e["description"] as? String,
                              isSelf: true, counterpart: e["location"] as? String, category: "Google Calendar", identity: ["gcal", e["id"] as? String]))
        }
        return items
    }

    // GitHub device flow (needs an OAuth App client ID with Device Flow enabled).
    static func githubDevice(clientID: String, showCode: @escaping (String, URL) -> Void) async throws -> [Item] {
        let start = try await postForm(URL(string: "https://github.com/login/device/code")!, ["client_id": clientID, "scope": "read:user repo"])
        guard let device = start["device_code"] as? String, let userCode = start["user_code"] as? String,
              let verify = (start["verification_uri"] as? String).flatMap(URL.init(string:)) else { throw URLError(.badServerResponse) }
        showCode(userCode, verify)
        let interval = (start["interval"] as? NSNumber)?.doubleValue ?? 5
        for _ in 0..<120 {
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            let r = try await postForm(URL(string: "https://github.com/login/oauth/access_token")!, ["client_id": clientID, "device_code": device, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
            if let token = r["access_token"] as? String {
                guard let me = try await WebConnectors.getJSON(URL(string: "https://api.github.com/user")!, token: token) as? [String: Any], let login = me["login"] as? String else { break }
                return try await WebConnectors.github(username: login, token: token)
            }
            if (r["error"] as? String) == "access_denied" || (r["error"] as? String) == "expired_token" { break }
        }
        throw URLError(.userAuthenticationRequired)
    }

    // Facebook Graph (your own app in Development mode can read your own likes/posts).
    static func facebook(appID: String) async throws -> [Item] {
        let redirect = "fb\(appID)://authorize"
        var c = URLComponents(string: "https://www.facebook.com/v21.0/dialog/oauth")!
        c.queryItems = [URLQueryItem(name: "client_id", value: appID), URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "response_type", value: "token"),
                        URLQueryItem(name: "scope", value: "public_profile,user_likes,user_posts")]
        let callback = try await OAuthSession.shared.authorize(url: c.url!, callbackScheme: "fb\(appID)")
        guard let token = query(callback, "access_token") else { throw URLError(.userCancelledAuthentication) }
        var items: [Item] = []
        let likes = (try? await WebConnectors.getJSON(URL(string: "https://graph.facebook.com/v21.0/me/likes?fields=name,category,created_time&limit=100&access_token=\(token)")!) as? [String: Any])?["data"]
        for l in WebConnectors.dicts(likes) {
            items.append(Item(source: .facebook, kind: .follow, timestamp: DateParsing.parse(l["created_time"] as? String), title: l["name"] as? String, isSelf: true,
                              category: l["category"] as? String, identity: ["fb-like", l["id"] as? String]))
        }
        let posts = (try? await WebConnectors.getJSON(URL(string: "https://graph.facebook.com/v21.0/me/posts?fields=message,created_time,permalink_url&limit=100&access_token=\(token)")!) as? [String: Any])?["data"]
        for p in WebConnectors.dicts(posts) {
            guard let msg = p["message"] as? String else { continue }
            items.append(Item(source: .facebook, kind: .post, timestamp: DateParsing.parse(p["created_time"] as? String), body: msg, isSelf: true,
                              url: p["permalink_url"] as? String, identity: ["fb-post", p["id"] as? String]))
        }
        return items
    }
}
