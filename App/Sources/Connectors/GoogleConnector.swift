import Foundation
import Security
import NexusKit

/// Google sign-in (OAuth 2.0 + PKCE, iOS client — no secret, no API key) and read-only sync of
/// YouTube, Calendar, Gmail metadata, Contacts, Tasks and Drive (incl. Takeout ZIPs found in Drive).
/// Tokens live in the Keychain; the refresh token lets later syncs run without signing in again.
enum GoogleConnector {
    enum Service: String, CaseIterable, Identifiable {
        case youtube, calendar, gmail, contacts, tasks, drive
        var id: String { rawValue }
        var title: String {
            switch self {
            case .youtube: return "YouTube"
            case .calendar: return "Calendar"
            case .gmail: return "Gmail (senders & subjects only)"
            case .contacts: return "Contacts"
            case .tasks: return "Tasks"
            case .drive: return "Drive (find Takeout exports)"
            }
        }
        var scope: String {
            switch self {
            case .youtube: return "https://www.googleapis.com/auth/youtube.readonly"
            case .calendar: return "https://www.googleapis.com/auth/calendar.readonly"
            case .gmail: return "https://www.googleapis.com/auth/gmail.metadata"
            case .contacts: return "https://www.googleapis.com/auth/contacts.readonly"
            case .tasks: return "https://www.googleapis.com/auth/tasks.readonly"
            case .drive: return "https://www.googleapis.com/auth/drive.readonly"
            }
        }
    }

    struct Result {
        var items: [Item] = []
        /// Takeout ZIPs downloaded from Drive, ready to import.
        var takeoutFiles: [URL] = []
        var notes: [String] = []
    }

    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    // MARK: Auth

    static func signIn(clientID: String, services: [Service]) async throws -> String {
        let scheme = clientID.components(separatedBy: ".").reversed().joined(separator: ".")
        let redirect = "\(scheme):/oauth2redirect"
        let (verifier, challenge) = OAuthSession.pkce()
        let scopes = (["openid", "email", "profile"] + services.map(\.scope)).joined(separator: " ")
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "redirect_uri", value: redirect),
                        URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "scope", value: scopes),
                        URLQueryItem(name: "access_type", value: "offline"), URLQueryItem(name: "prompt", value: "consent"),
                        URLQueryItem(name: "include_granted_scopes", value: "true"),
                        URLQueryItem(name: "code_challenge", value: challenge), URLQueryItem(name: "code_challenge_method", value: "S256")]
        let callback = try await OAuthSession.shared.authorize(url: c.url!, callbackScheme: scheme)
        guard let code = OAuthConnectors.query(callback, "code") else { throw URLError(.userCancelledAuthentication) }
        let token = try await OAuthConnectors.postForm(tokenURL, ["code": code, "client_id": clientID, "redirect_uri": redirect,
                                                                  "grant_type": "authorization_code", "code_verifier": verifier])
        guard let access = token["access_token"] as? String else { throw URLError(.userAuthenticationRequired) }
        if let refresh = token["refresh_token"] as? String { Keychain.set(refresh, for: "google.refresh") }
        Keychain.set(clientID, for: "google.client")
        UserDefaults.standard.set(services.map(\.rawValue), forKey: "google.services")
        return access
    }

    static var isSignedIn: Bool { Keychain.get("google.refresh") != nil }

    static func signOut() {
        if let refresh = Keychain.get("google.refresh") {
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke?token=\(refresh)")!)
            req.httpMethod = "POST"
            URLSession.shared.dataTask(with: req).resume()
        }
        Keychain.delete("google.refresh")
        Keychain.delete("google.client")
    }

    /// Fresh access token from the stored refresh token (nil if not signed in or revoked).
    static func refreshedToken() async -> String? {
        guard let refresh = Keychain.get("google.refresh"), let client = Keychain.get("google.client") else { return nil }
        let token = try? await OAuthConnectors.postForm(tokenURL, ["client_id": client, "refresh_token": refresh, "grant_type": "refresh_token"])
        return token?["access_token"] as? String
    }

    /// Signs in when needed, then syncs the chosen services.
    static func connect(clientID: String, services: [Service]) async throws -> Result {
        let token: String
        if let t = await refreshedToken(), Keychain.get("google.client") == clientID,
           Set(UserDefaults.standard.stringArray(forKey: "google.services") ?? []).isSuperset(of: services.map(\.rawValue)) {
            token = t
        } else {
            token = try await signIn(clientID: clientID, services: services)
        }
        return await sync(token: token, services: services)
    }

    // MARK: Sync

    static func sync(token: String, services: [Service]) async -> Result {
        var r = Result()
        for s in services {
            do {
                switch s {
                case .youtube: r.items += try await youtube(token)
                case .calendar: r.items += try await calendar(token)
                case .gmail: r.items += try await gmail(token)
                case .contacts: r.items += try await contacts(token)
                case .tasks: r.items += try await tasks(token)
                case .drive:
                    let (items, zips) = try await drive(token)
                    r.items += items
                    r.takeoutFiles += zips
                }
            } catch {
                r.notes.append("\(s.title): \(error.localizedDescription)")
            }
        }
        return r
    }

    private static func get(_ url: String, _ token: String) async throws -> [String: Any] {
        (try await WebConnectors.getJSON(URL(string: url)!, token: token) as? [String: Any]) ?? [:]
    }

    private static func youtube(_ t: String) async throws -> [Item] {
        var items: [Item] = []
        var page: String?
        repeat {
            let d = try await get("https://www.googleapis.com/youtube/v3/subscriptions?part=snippet&mine=true&maxResults=50" + (page.map { "&pageToken=\($0)" } ?? ""), t)
            for s in WebConnectors.dicts(d["items"]) {
                let sn = s["snippet"] as? [String: Any] ?? [:]
                items.append(Item(source: .youtube, kind: .follow, timestamp: DateParsing.parse(sn["publishedAt"] as? String), title: sn["title"] as? String,
                                  body: sn["description"] as? String, isSelf: true, category: "subscription", identity: ["yt-sub", s["id"] as? String]))
            }
            page = d["nextPageToken"] as? String
        } while page != nil && items.count < 1_000
        page = nil
        var likes = 0
        repeat {
            let d = try await get("https://www.googleapis.com/youtube/v3/videos?part=snippet&myRating=like&maxResults=50" + (page.map { "&pageToken=\($0)" } ?? ""), t)
            for v in WebConnectors.dicts(d["items"]) {
                let sn = v["snippet"] as? [String: Any] ?? [:]
                items.append(Item(source: .youtube, kind: .like, timestamp: DateParsing.parse(sn["publishedAt"] as? String), title: sn["title"] as? String, isSelf: true,
                                  counterpart: sn["channelTitle"] as? String, identity: ["yt-like", v["id"] as? String]))
                likes += 1
            }
            page = d["nextPageToken"] as? String
        } while page != nil && likes < 2_000
        return items
    }

    private static func calendar(_ t: String) async throws -> [Item] {
        let timeMin = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3 * 365 * 86_400))
        var items: [Item] = []
        var page: String?
        repeat {
            let d = try await get("https://www.googleapis.com/calendar/v3/calendars/primary/events?maxResults=2500&singleEvents=true&timeMin=\(timeMin)" + (page.map { "&pageToken=\($0)" } ?? ""), t)
            for e in WebConnectors.dicts(d["items"]) {
                let start = (e["start"] as? [String: Any]).flatMap { ($0["dateTime"] as? String) ?? ($0["date"] as? String) }
                items.append(Item(source: .calendar, kind: .event, timestamp: DateParsing.parse(start), title: e["summary"] as? String, body: e["description"] as? String,
                                  isSelf: true, counterpart: e["location"] as? String, category: "Google Calendar", identity: ["gcal", e["id"] as? String]))
            }
            page = d["nextPageToken"] as? String
        } while page != nil && items.count < 10_000
        return items
    }

    /// Senders, recipients, subjects and dates only (gmail.metadata scope cannot read bodies).
    private static func gmail(_ t: String) async throws -> [Item] {
        let list = try await get("https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=500", t)
        var items: [Item] = []
        for m in WebConnectors.dicts(list["messages"]).prefix(500) {
            guard let id = m["id"] as? String else { continue }
            let d = try await get("https://gmail.googleapis.com/gmail/v1/users/me/messages/\(id)?format=metadata&metadataHeaders=From&metadataHeaders=To&metadataHeaders=Subject", t)
            let headers = Dictionary(WebConnectors.dicts((d["payload"] as? [String: Any])?["headers"]).compactMap { h -> (String, String)? in
                guard let n = h["name"] as? String, let v = h["value"] as? String else { return nil }
                return (n.lowercased(), v)
            }, uniquingKeysWith: { a, _ in a })
            let labels = d["labelIds"] as? [String] ?? []
            let sent = labels.contains("SENT")
            let ts = (d["internalDate"] as? String).flatMap(Double.init).map { $0 / 1000 }
            items.append(Item(source: .email, kind: .email, timestamp: ts, title: headers["subject"], body: d["snippet"] as? String,
                              actor: sent ? nil : headers["from"], isSelf: sent, counterpart: sent ? headers["to"] : headers["from"],
                              category: "Gmail", identity: ["gmail", id], selfFixed: true))
        }
        return items
    }

    private static func contacts(_ t: String) async throws -> [Item] {
        var items: [Item] = []
        var page: String?
        repeat {
            let d = try await get("https://people.googleapis.com/v1/people/me/connections?personFields=names,organizations,birthdays&pageSize=1000" + (page.map { "&pageToken=\($0)" } ?? ""), t)
            for p in WebConnectors.dicts(d["connections"]) {
                guard let name = WebConnectors.dicts(p["names"]).first?["displayName"] as? String else { continue }
                let org = WebConnectors.dicts(p["organizations"]).first.flatMap { $0["name"] as? String }
                items.append(Item(source: .contacts, kind: .contact, timestamp: nil, title: name, body: org, counterpart: name,
                                  category: "Google Contacts", identity: ["gcontact", p["resourceName"] as? String]))
            }
            page = d["nextPageToken"] as? String
        } while page != nil && items.count < 10_000
        return items
    }

    private static func tasks(_ t: String) async throws -> [Item] {
        var items: [Item] = []
        let lists = try await get("https://tasks.googleapis.com/tasks/v1/users/@me/lists?maxResults=100", t)
        for l in WebConnectors.dicts(lists["items"]) {
            guard let lid = l["id"] as? String else { continue }
            let d = try await get("https://tasks.googleapis.com/tasks/v1/lists/\(lid)/tasks?maxResults=100&showCompleted=true&showHidden=true", t)
            for task in WebConnectors.dicts(d["items"]) {
                items.append(Item(source: .reminders, kind: .reminder, timestamp: DateParsing.parse((task["completed"] ?? task["updated"]) as? String),
                                  title: task["title"] as? String, body: task["notes"] as? String, isSelf: true,
                                  category: (task["status"] as? String) == "completed" ? "done" : "open", identity: ["gtask", task["id"] as? String]))
            }
        }
        return items
    }

    /// Lists recent Drive files and downloads any Google Takeout ZIPs (largest 4) so they import like local exports.
    private static func drive(_ t: String) async throws -> ([Item], [URL]) {
        let q = "trashed=false".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let d = try await get("https://www.googleapis.com/drive/v3/files?pageSize=300&orderBy=modifiedTime%20desc&fields=files(id,name,mimeType,modifiedTime,size)&q=\(q)", t)
        var items: [Item] = []
        var takeout: [(String, String, Int64)] = []
        for f in WebConnectors.dicts(d["files"]) {
            guard let id = f["id"] as? String, let name = f["name"] as? String else { continue }
            items.append(Item(source: .files, kind: .file, timestamp: DateParsing.parse(f["modifiedTime"] as? String), title: name, isSelf: true,
                              category: "Google Drive", identity: ["gdrive", id]))
            if name.lowercased().hasPrefix("takeout") && name.lowercased().hasSuffix(".zip") {
                takeout.append((id, name, Int64((f["size"] as? String) ?? "") ?? 0))
            }
        }
        var files: [URL] = []
        for (id, name, _) in takeout.sorted(by: { $0.2 > $1.2 }).prefix(4) {
            var req = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(id)?alt=media")!)
            req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
            let (tmp, response) = try await URLSession.shared.download(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            files.append(dest)
        }
        return (items, files)
    }
}

/// Minimal Keychain wrapper for OAuth refresh tokens (this device only, after first unlock).
enum Keychain {
    static func set(_ value: String, for key: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "nexus", kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "nexus", kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "nexus", kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}
