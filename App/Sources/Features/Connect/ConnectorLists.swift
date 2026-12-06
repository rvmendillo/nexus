import SwiftUI
import NexusKit

struct ConnectorRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var colors: [Color] = [Theme.cyan, Theme.violet]
    let key: String
    let action: () async throws -> String
    @EnvironmentObject var app: AppState
    @State private var running = false
    @State private var status: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                GradientIcon(symbol: symbol, colors: colors, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.white)
                    Text(status ?? app.store?.string("connector.\(key)") ?? subtitle).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                }
                Spacer()
                Button {
                    running = true
                    error = nil
                    Task {
                        do {
                            let s = try await action()
                            status = s
                            app.store?.set(s, for: "connector.\(key)")
                        } catch { self.error = error.localizedDescription }
                        running = false
                    }
                } label: {
                    if running { ProgressView().tint(Theme.cyan) } else {
                        Text(app.store?.string("connector.\(key)") == nil ? "Connect" : "Sync").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(Theme.cyan.opacity(0.2)))
                    }
                }
                .disabled(running)
            }
            if let error { Text(error).font(.caption2).foregroundStyle(Theme.coral) }
        }
        .glassCard(padding: 12, cornerRadius: 16)
    }
}

struct DeviceConnectorsList: View {
    @EnvironmentObject var app: AppState
    @State private var photoStatus = ""

    func ingest(_ items: [Item], _ label: String) async -> String {
        let r = await app.ingest(items, label: label)
        return "\(items.count.formatted()) records · \(r.inserted) new, \(r.updated) updated · \(Date().formatted(date: .abbreviated, time: .shortened))"
    }

    var body: some View {
        VStack(spacing: 8) {
            ConnectorRow(title: "Contacts", subtitle: "Names, companies, birthdays → relationship map", symbol: "person.crop.circle.fill", key: "contacts") { await ingest(try await DeviceConnectors.contacts(), "Contacts") }
            ConnectorRow(title: "Calendar", subtitle: "3 years of events → routines and time use", symbol: "calendar", colors: [Theme.coral, Theme.gold], key: "calendar") { await ingest(try await DeviceConnectors.calendar(), "Calendar") }
            ConnectorRow(title: "Reminders", subtitle: "Tasks and lists → goals and planning style", symbol: "checklist", colors: [Theme.gold, Theme.coral], key: "reminders") { await ingest(try await DeviceConnectors.reminders(), "Reminders") }
            ConnectorRow(title: "Photos", subtitle: "Dates, places and what's in recent photos (Vision)", symbol: "photo.on.rectangle.angled", colors: [Theme.pink, Theme.gold], key: "photos") {
                await ingest(try await DeviceConnectors.photos { s in Task { @MainActor in app.toast = s } }, "Photos")
            }
            ConnectorRow(title: "Health", subtitle: "Steps, sleep, heart rate, workouts (2 years)", symbol: "heart.fill", colors: [Theme.pink, Theme.coral], key: "health") { await ingest(try await DeviceConnectors.health(), "Health") }
            ConnectorRow(title: "Music library", subtitle: "Songs, artists, play counts", symbol: "music.note.list", colors: [Theme.pink, Theme.violet], key: "music") { await ingest(try await DeviceConnectors.musicLibrary(), "Music") }
            ConnectorRow(title: "Motion & steps", subtitle: "Last 7 days of steps from this iPhone", symbol: "figure.walk", colors: [Theme.mint, Theme.cyan], key: "motion") { await ingest(try await DeviceConnectors.pedometer(), "Steps") }
            ConnectorRow(title: "Check in here", subtitle: "Add your current place to the timeline", symbol: "location.fill", colors: [Theme.mint, Color.green], key: "location") {
                guard let item = await LocationSnapshot().current() else { throw ConnectorError.denied("your location") }
                return await ingest([item], "Location")
            }
        }
    }
}

struct AccountConnectorsList: View {
    @EnvironmentObject var app: AppState
    @State private var prompt: AccountPrompt?
    @State private var deviceCode: (String, URL)?
    @Environment(\.openURL) var openURL

    struct AccountPrompt: Identifiable {
        let id: String
        let title: String
        let field: String
        let help: String
        let run: (String) async throws -> [Item]
    }

    var accounts: [(String, String, String, [Color], AccountPrompt)] {
        [
            ("GitHub", "Repos, stars and activity (public username)", "chevron.left.forwardslash.chevron.right", [Color.gray, Theme.violet],
             AccountPrompt(id: "github", title: "GitHub", field: "Username", help: "Public data, no sign-in needed.", run: { try await WebConnectors.github(username: $0) })),
            ("Bluesky", "Your posts and reposts", "cloud.fill", [Color.blue, Theme.cyan],
             AccountPrompt(id: "bluesky", title: "Bluesky", field: "Handle (e.g. name.bsky.social)", help: "Uses Bluesky's public API.", run: { try await WebConnectors.bluesky(handle: $0) })),
            ("Mastodon (sign in)", "Posts, favourites and bookmarks", "bubble.left.and.text.bubble.right.fill", [Theme.violet, Color.purple],
             AccountPrompt(id: "mastodon", title: "Mastodon", field: "Your server (e.g. mastodon.social)", help: "Signs in securely — NEXUS registers itself with your server automatically.", run: { try await OAuthConnectors.mastodon(instance: $0) })),
            ("Reddit", "Posts and comments (public username)", "bubble.left.circle.fill", [Theme.coral, Theme.gold],
             AccountPrompt(id: "reddit", title: "Reddit", field: "Username", help: "Public posts and comments.", run: { try await WebConnectors.reddit(username: $0) })),
            ("Hacker News", "Stories and comments", "newspaper.fill", [Theme.gold, Theme.coral],
             AccountPrompt(id: "hn", title: "Hacker News", field: "Username", help: "Public data via the HN search API.", run: { try await WebConnectors.hackerNews(username: $0) })),
            ("Chess.com", "Games and ratings (last 12 months)", "checkerboard.rectangle", [Theme.mint, Color.green],
             AccountPrompt(id: "chesscom", title: "Chess.com", field: "Username", help: "Public games.", run: { try await WebConnectors.chessCom(username: $0) })),
            ("Lichess", "Recent games", "checkerboard.rectangle", [Color.gray, Theme.cyan],
             AccountPrompt(id: "lichess", title: "Lichess", field: "Username", help: "Public games.", run: { try await WebConnectors.lichess(username: $0) })),
            ("Letterboxd", "Films you've logged", "film.fill", [Theme.mint, Theme.coral],
             AccountPrompt(id: "letterboxd", title: "Letterboxd", field: "Username", help: "Your public diary feed.", run: { try await WebConnectors.letterboxd(username: $0) })),
            ("Blog / RSS feed", "Any blog, Substack, Medium or YouTube channel feed", "dot.radiowaves.up.forward", [Theme.gold, Theme.pink],
             AccountPrompt(id: "rss", title: "Feed", field: "Feed URL", help: "Paste an RSS or Atom URL.", run: { s in guard let u = URL(string: s) else { throw URLError(.badURL) }; return try await WebConnectors.feed(url: u) })),
            ("Spotify (sign in)", "Top artists & tracks, recent plays", "music.note", [Theme.mint, Color.green],
             AccountPrompt(id: "spotify", title: "Spotify", field: "Your Spotify app Client ID", help: "One-time setup: developer.spotify.com › Create app › add Redirect URI nexus://oauth/spotify › copy the Client ID here. No secret needed (PKCE).", run: { try await OAuthConnectors.spotify(clientID: $0) })),
            ("Google (sign in)", "YouTube, Calendar, Gmail senders, Contacts, Tasks, Drive + Takeout ZIPs in Drive", "g.circle.fill", [Theme.cyan, Theme.mint],
             AccountPrompt(id: "google", title: "Google", field: "iOS OAuth Client ID", help: "One-time setup in console.cloud.google.com: enable YouTube Data, Calendar, Gmail, People, Tasks and Drive APIs; OAuth consent screen in Testing with you as test user; Credentials › OAuth client ID › iOS, bundle com.rey.nexus. Read-only. Later syncs reuse the saved sign-in. Search history and Maps Timeline have no API — export them (Takeout / Maps › Export Timeline) or keep a Takeout ZIP in Drive.", run: { id in
                 let r = try await GoogleConnector.connect(clientID: id, services: GoogleConnector.Service.allCases)
                 await MainActor.run {
                     if !r.takeoutFiles.isEmpty { AppState.shared.enqueueImport(r.takeoutFiles, force: false, localCopy: .move) }
                     if let note = r.notes.first { AppState.shared.toast = note }
                 }
                 return r.items
             })),
            ("Facebook (sign in)", "Pages you like and your posts via Graph API", "f.circle.fill", [Color.blue, Theme.violet],
             AccountPrompt(id: "facebook", title: "Facebook", field: "Your Facebook App ID", help: "One-time setup: developers.facebook.com › Create app (Consumer) › add Facebook Login › keep it in Development mode. For full history including Messenger, use the export guide above.", run: { try await OAuthConnectors.facebook(appID: $0) }))
        ]
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(accounts, id: \.0) { a in
                Button { prompt = a.4 } label: {
                    HStack(spacing: 12) {
                        GradientIcon(symbol: a.2, colors: a.3, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.0).font(.headline).foregroundStyle(.white)
                            Text(app.store?.string("connector.\(a.4.id)") ?? a.1).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill").foregroundStyle(Theme.cyan)
                    }
                    .glassCard(padding: 12, cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }
            Button {
                prompt = AccountPrompt(id: "github-oauth", title: "GitHub (sign in)", field: "OAuth App Client ID (Device Flow enabled)", help: "Includes private repositories. Create an OAuth App at github.com/settings/developers and enable Device Flow.", run: { id in
                    try await OAuthConnectors.githubDevice(clientID: id) { code, url in Task { @MainActor in deviceCode = (code, url) } }
                })
            } label: { Text("GitHub with private repos (device sign-in)").font(.caption.weight(.semibold)) }
        }
        .sheet(item: $prompt) { p in AccountPromptSheet(prompt: p).presentationDetents([.medium]) }
        .alert("Enter this code on GitHub", isPresented: Binding(get: { deviceCode != nil }, set: { if !$0 { deviceCode = nil } })) {
            Button("Copy & open GitHub") { if let d = deviceCode { UIPasteboard.general.string = d.0; openURL(d.1) } }
            Button("Close", role: .cancel) {}
        } message: { Text(deviceCode?.0 ?? "") }
    }
}

struct AccountPromptSheet: View {
    let prompt: AccountConnectorsList.AccountPrompt
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var value = ""
    @State private var running = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(prompt.field, text: $value).textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: { Text(prompt.help) }
                if let error { Text(error).foregroundStyle(.red) }
                Button(running ? "Connecting…" : "Connect") {
                    running = true
                    app.store?.set(value, for: "connector.input.\(prompt.id)")
                    Task {
                        do {
                            let items = try await prompt.run(value.trimmingCharacters(in: .whitespaces))
                            let r = await app.ingest(items, label: prompt.title)
                            app.store?.set("\(items.count) records · \(r.inserted) new · \(Date().formatted(date: .abbreviated, time: .shortened))", for: "connector.\(prompt.id)")
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                        running = false
                    }
                }
                .disabled(value.isEmpty || running)
            }
            .navigationTitle(prompt.title)
            .onAppear { value = app.store?.string("connector.input.\(prompt.id)") ?? "" }
        }
    }
}
