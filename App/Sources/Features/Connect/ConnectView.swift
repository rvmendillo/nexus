import SwiftUI
import UniformTypeIdentifiers
import NexusKit

struct ConnectView: View {
    @EnvironmentObject var app: AppState
    enum PickerKind: String, Identifiable { case files, folder; var id: String { rawValue } }
    @State private var picker: PickerKind?
    @State private var history: [ImportRecord] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Connect").font(.largeTitle.weight(.bold)).foregroundStyle(.white).padding(.top, 8)
                Text("Bring your data home. Everything is processed on this iPhone — nothing is uploaded.").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                importCard
                if !app.importJobs.isEmpty { jobsCard }
                SectionHeader(title: "Export guides", subtitle: "How to download your data from each service", symbol: "book.fill")
                ForEach(ExportGuide.all) { g in
                    NavigationLink { ExportGuideView(guide: g) } label: {
                        HStack(spacing: 12) {
                            GradientIcon(symbol: g.symbol, colors: g.colors, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.name).font(.headline).foregroundStyle(.white)
                                Text(g.gets).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                            }
                            Spacer()
                            let count = app.analysis.overview.sources.first { $0.name == g.source.rawValue }?.count ?? 0
                            if count > 0 { Text(count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(Theme.mint) }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.white.opacity(0.3))
                        }
                        .glassCard(padding: 12, cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
                SectionHeader(title: "On this iPhone", subtitle: "Read with your permission, on-device", symbol: "iphone")
                DeviceConnectorsList()
                SectionHeader(title: "Accounts", subtitle: "Public profiles and secure sign-in", symbol: "person.badge.key.fill")
                AccountConnectorsList()
                if !history.isEmpty {
                    SectionHeader(title: "Import history", subtitle: "Re-importing the same file is detected; changes are merged without duplicates", symbol: "clock.arrow.circlepath")
                    ForEach(history.prefix(20)) { r in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.fileName).font(.subheadline).foregroundStyle(.white).lineLimit(1)
                                Text("\(Date(timeIntervalSince1970: r.importedAt).formatted(date: .abbreviated, time: .shortened)) · \(r.sources.replacingOccurrences(of: ",", with: ", "))").font(.caption2).foregroundStyle(.white.opacity(0.5))
                            }
                            Spacer()
                            Text("+\(r.inserted) · ↻\(r.updated)").font(.caption.monospacedDigit()).foregroundStyle(Theme.cyan)
                        }
                        .glassCard(padding: 10, cornerRadius: 14)
                    }
                }
            }
            .padding(16).padding(.bottom, 120)
        }
        .cosmicScreen()
        .navigationBarHidden(true)
        .statusBarScrim()
        // One picker sheet for files and folders. Files arrive as local copies made by iOS (works for iCloud,
        // Google Drive, Downloads…); NEXUS keeps that copy in Files › On My iPhone › NEXUS › Imported.
        .sheet(item: $picker) { kind in
            DocumentPicker(types: kind == .files ? ImportTypes.exports : [.folder], allowsMultipleSelection: kind == .files, asCopy: kind == .files) { urls in
                picker = nil
                app.enqueueImport(urls, force: false, localCopy: kind == .files ? .move : .temporary)
            }
            .ignoresSafeArea()
        }
        .task { loadHistory() }
        .onChange(of: app.itemCount) { _, _ in loadHistory() }
    }

    func loadHistory() { history = (try? app.store?.importHistory()) ?? [] }

    var importCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                GradientIcon(symbol: "square.and.arrow.down.on.square.fill", colors: [Theme.pink, Theme.violet], size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import exports & files").font(.headline).foregroundStyle(.white)
                    Text("ZIP (even split Meta exports), JSON, CSV, TXT, HTML, XML, VCF, ICS, MBOX — NEXUS detects the format automatically.").font(.caption).foregroundStyle(.white.opacity(0.65))
                }
            }
            HStack {
                Button { picker = .files } label: { Label("Choose files", systemImage: "doc.badge.plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11) }
                    .buttonStyle(GlowButtonStyle())
                    .accessibilityIdentifier("connect.importFiles")
                Button { picker = .folder } label: { Label("Folder", systemImage: "folder.badge.plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11) }
                    .buttonStyle(GlowButtonStyle(colors: [Theme.violet, Theme.pink]))
            }
            Text("Picked files are copied into NEXUS first and kept in Files › On My iPhone › NEXUS › Imported, so big ZIPs from iCloud or Google Drive import reliably. If a ZIP still won't open, tap it in the Files app to unzip it and import the folder instead.")
                .font(.caption2).foregroundStyle(.white.opacity(0.5))
            Button { Task { await app.scanInbox() } } label: {
                Label("Import everything in Files › NEXUS › Import", systemImage: "tray.and.arrow.down").font(.caption.weight(.semibold))
            }
            .accessibilityIdentifier("connect.scanImportFolder")
        }
        .glassCard()
    }

    var jobsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Imports").font(.headline).foregroundStyle(.white)
                Spacer()
                Button("Clear finished") { app.clearFinishedJobs() }.font(.caption)
            }
            ForEach(app.importJobs.reversed()) { job in ImportJobRow(job: job) }
        }
        .glassCard()
    }
}

struct ImportJobRow: View {
    let job: AppState.ImportJob
    @EnvironmentObject var app: AppState
    @State private var importingMedia = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: job.error != nil ? "xmark.octagon.fill" : job.phase == "Done" ? "checkmark.circle.fill" : job.phase == "Already imported" ? "checkmark.seal.fill" : "arrow.down.circle")
                    .foregroundStyle(job.error != nil ? Theme.coral : job.phase == "Done" || job.phase == "Already imported" ? Theme.mint : Theme.cyan)
                Text(job.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                Spacer()
                Text(job.phase).font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            if job.summary == nil && job.error == nil {
                ProgressView(value: job.fraction).tint(Theme.cyan)
                if !job.detail.isEmpty { Text(job.detail).font(.caption2).foregroundStyle(.white.opacity(0.5)).lineLimit(1) }
            }
            if let s = job.summary {
                Text(s.headline).font(.caption.weight(.semibold)).foregroundStyle(Theme.cyan)
                if !s.sources.isEmpty { Text("Recognized: " + s.sources.map { SourceKind.from($0).displayName }.joined(separator: ", ")).font(.caption2).foregroundStyle(.white.opacity(0.6)) }
                if !s.ownerNames.isEmpty { Text("You were identified as: \(s.ownerNames.joined(separator: ", "))").font(.caption2).foregroundStyle(.white.opacity(0.6)) }
                ForEach(s.warnings.prefix(3), id: \.self) { Text("⚠️ " + $0).font(.caption2).foregroundStyle(Theme.gold) }
                if s.alreadyImported {
                    Button("Rescan for updates") { app.rescan(job) }.font(.caption.weight(.semibold))
                }
                if s.media.count > 40 {
                    Button(importingMedia ? "Adding photos…" : "Add \(min(300, s.media.count)) most recent photos & videos for visual analysis") {
                        importingMedia = true
                        Task { await app.importMedia(from: job, limit: 300); importingMedia = false }
                    }
                    .font(.caption.weight(.semibold)).disabled(importingMedia)
                }
            }
            if let e = job.error { Text(e).font(.caption).foregroundStyle(Theme.coral) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.04)))
    }
}

struct ExportGuide: Identifiable {
    let id: String
    let name: String
    let source: SourceKind
    let symbol: String
    let colors: [Color]
    let gets: String
    let steps: [String]
    let link: URL?

    static let all: [ExportGuide] = [
        ExportGuide(id: "ig", name: "Instagram", source: .instagram, symbol: "camera.circle.fill", colors: [Theme.pink, Theme.gold], gets: "DMs, likes, comments, saves, follows, searches, topics", steps: ["Open Instagram › Settings › Accounts Center › Your information and permissions.", "Tap Download your information › Download or transfer information.", "Choose your Instagram account › All available information.", "Choose Download to device. Date range: All time. Format: JSON (important). Media quality: Low.", "Tap Create files. Meta emails you when it's ready (minutes to a few days).", "Download every ZIP part, then import them all here at once."], link: URL(string: "https://accountscenter.instagram.com/info_and_permissions/dyi/")),
        ExportGuide(id: "fb", name: "Facebook & Messenger", source: .facebook, symbol: "f.circle.fill", colors: [Color.blue, Theme.violet], gets: "Messenger chats, posts, comments, reactions, friends, pages, searches, ad interests", steps: ["Open Accounts Center › Your information and permissions › Download your information.", "Select your Facebook account › All available information.", "Format: JSON, Date range: All time, Media quality: Low.", "For end-to-end encrypted Messenger chats: Messenger › Settings › Privacy & safety › End-to-end encrypted chats › Message storage › Download secure storage data.", "Import every ZIP part here — NEXUS merges them and never duplicates."], link: URL(string: "https://accountscenter.facebook.com/info_and_permissions/dyi/")),
        ExportGuide(id: "wa", name: "WhatsApp", source: .whatsapp, symbol: "phone.bubble.fill", colors: [Theme.mint, Color.green], gets: "Chats with friends and groups", steps: ["Open a chat › tap the contact or group name.", "Scroll down › Export Chat › Without Media.", "Choose NEXUS from the share sheet (or Save to Files and import).", "Repeat for each chat you want to include."], link: nil),
        ExportGuide(id: "tg", name: "Telegram", source: .telegram, symbol: "paperplane.circle.fill", colors: [Theme.cyan, Color.blue], gets: "All chats and groups", steps: ["Open Telegram Desktop › Settings › Advanced › Export Telegram data.", "Choose Personal chats (and groups if you like). Format: Machine-readable JSON.", "Copy result.json to your iPhone and import it."], link: URL(string: "https://desktop.telegram.org")),
        ExportGuide(id: "google", name: "Google Takeout", source: .google, symbol: "g.circle.fill", colors: [Theme.cyan, Theme.mint], gets: "YouTube history, searches, Chrome, Maps timeline, Keep, Gmail, Gemini", steps: ["Open takeout.google.com.", "Select: My Activity, YouTube and YouTube Music, Chrome, Keep, Maps (your places), Mail (optional, large).", "For My Activity and YouTube choose JSON format (Multiple formats › JSON).", "Export once as .zip, download, then import the ZIP(s).", "Maps Timeline is now on-device: Google Maps › Settings › Personal content › Export Timeline data."], link: URL(string: "https://takeout.google.com")),
        ExportGuide(id: "spotify", name: "Spotify", source: .spotify, symbol: "music.note", colors: [Theme.mint, Color.green], gets: "Listening history, library, playlists, inferred interests", steps: ["Open spotify.com/account › Account privacy.", "Request Account data and Extended streaming history.", "Download the ZIPs from the email and import them.", "Or connect Spotify in Accounts below for your top artists and recent plays."], link: URL(string: "https://www.spotify.com/account/privacy/")),
        ExportGuide(id: "x", name: "X (Twitter)", source: .twitter, symbol: "at.circle.fill", colors: [Color.gray, Theme.cyan], gets: "Posts, likes, DMs, inferred interests", steps: ["Settings › Your account › Download an archive of your data.", "Verify, wait for the email, download the ZIP and import it."], link: URL(string: "https://x.com/settings/download_your_data")),
        ExportGuide(id: "tiktok", name: "TikTok", source: .tiktok, symbol: "music.note.tv.fill", colors: [Theme.pink, Theme.cyan], gets: "Watch history, likes, searches, comments, DMs", steps: ["Profile › ☰ › Settings and privacy › Account › Download your data.", "Choose JSON, request, then download and import."], link: nil),
        ExportGuide(id: "snap", name: "Snapchat", source: .snapchat, symbol: "camera.viewfinder", colors: [Theme.gold, Color.yellow], gets: "Chats, friends, interest categories, places", steps: ["Open accounts.snapchat.com › My Data.", "Select JSON export, submit, then download and import the ZIP."], link: URL(string: "https://accounts.snapchat.com/accounts/downloadmydata")),
        ExportGuide(id: "linkedin", name: "LinkedIn", source: .linkedin, symbol: "briefcase.fill", colors: [Color.blue, Theme.cyan], gets: "Connections, messages, posts, skills, career history", steps: ["Settings › Data privacy › Get a copy of your data.", "Choose the larger archive, request, then download and import."], link: URL(string: "https://www.linkedin.com/mypreferences/d/download-my-data")),
        ExportGuide(id: "reddit", name: "Reddit", source: .reddit, symbol: "bubble.left.circle.fill", colors: [Theme.coral, Theme.gold], gets: "Posts, comments, votes, subscriptions, messages", steps: ["Open reddit.com/settings/data-request and request your data.", "Download the ZIP and import it — or use the Reddit username connector below."], link: URL(string: "https://www.reddit.com/settings/data-request")),
        ExportGuide(id: "discord", name: "Discord", source: .discord, symbol: "gamecontroller.fill", colors: [Theme.violet, Color.blue], gets: "Messages you sent, servers, channels", steps: ["User Settings › Data & Privacy › Request all of my data.", "Download package.zip from the email and import it."], link: nil),
        ExportGuide(id: "chatgpt", name: "ChatGPT", source: .chatgpt, symbol: "sparkles", colors: [Theme.mint, Theme.cyan], gets: "Your conversations — great for the twin and interests", steps: ["ChatGPT › Settings › Data controls › Export data.", "Import the ZIP (or conversations.json) from the email."], link: nil),
        ExportGuide(id: "claude", name: "Claude", source: .claude, symbol: "sparkles", colors: [Theme.gold, Theme.coral], gets: "Your conversations", steps: ["Claude › Settings › Privacy › Export data.", "Import the ZIP or conversations.json."], link: nil),
        ExportGuide(id: "netflix", name: "Netflix", source: .netflix, symbol: "tv.fill", colors: [Theme.coral, Color.red], gets: "Everything you've watched", steps: ["Account › Download your personal information (or Profile › Viewing activity › Download all).", "Import the ZIP or ViewingActivity.csv."], link: URL(string: "https://www.netflix.com/account/getmyinfo")),
        ExportGuide(id: "health", name: "Apple Health", source: .health, symbol: "heart.fill", colors: [Theme.pink, Theme.coral], gets: "Years of steps, sleep, heart rate, workouts", steps: ["Health app › your profile picture › Export All Health Data.", "Save export.zip to Files and import it — or connect Health below for the last 2 years."], link: nil),
        ExportGuide(id: "apple", name: "Apple Music history", source: .appleMusic, symbol: "music.note", colors: [Theme.pink, Theme.violet], gets: "Play history", steps: ["Open privacy.apple.com › Request a copy of your data › Apple Media Services information.", "Import the Apple Music Play Activity CSV."], link: URL(string: "https://privacy.apple.com")),
        ExportGuide(id: "amazon", name: "Amazon", source: .amazon, symbol: "cart.fill", colors: [Theme.gold, Theme.coral], gets: "Order history", steps: ["Request your data at Amazon Privacy Central (Your Orders).", "Import the Retail.OrderHistory CSV."], link: URL(string: "https://www.amazon.com/hz/privacy-central/data-requests/preview.html")),
        ExportGuide(id: "goodreads", name: "Goodreads", source: .goodreads, symbol: "book.fill", colors: [Theme.gold, Color.brown], gets: "Books read, ratings, shelves", steps: ["My Books › Import and export › Export Library.", "Import the CSV."], link: URL(string: "https://www.goodreads.com/review/import")),
        ExportGuide(id: "letterboxd", name: "Letterboxd", source: .letterboxd, symbol: "film.fill", colors: [Theme.mint, Theme.coral], gets: "Films watched, ratings, reviews", steps: ["Settings › Import & Export › Export your data.", "Import the ZIP — or use the Letterboxd username connector below."], link: URL(string: "https://letterboxd.com/settings/data/"))
    ]
}

struct ExportGuideView: View {
    let guide: ExportGuide
    @EnvironmentObject var app: AppState
    @Environment(\.openURL) var openURL
    @State private var showImporter = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    GradientIcon(symbol: guide.symbol, colors: guide.colors, size: 56)
                    VStack(alignment: .leading) {
                        Text(guide.name).font(.title2.weight(.bold)).foregroundStyle(.white)
                        Text(guide.gets).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    }
                }
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).frame(width: 24, height: 24).background(Circle().fill(Theme.accentGradient)).foregroundStyle(.black)
                        Text(s).font(.subheadline).foregroundStyle(.white)
                    }
                }
                .glassCard()
                if let link = guide.link {
                    Button { openURL(link) } label: { Label("Open the download page", systemImage: "safari").frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(GlowButtonStyle(colors: guide.colors))
                }
                Button { showImporter = true } label: { Label("I have the file — import it", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(GlowButtonStyle())
                Text("NEXUS keeps a fingerprint of every imported file. Importing the same export again is detected; a newer export only adds what's new and updates what changed.").font(.caption).foregroundStyle(.white.opacity(0.55))
            }
            .padding(16).padding(.bottom, 100)
        }
        .cosmicScreen()
        .navigationTitle(guide.name)
        .navigationBarTitleDisplayMode(.inline)
        .documentPicker(isPresented: $showImporter, types: ImportTypes.exports) { urls in
            app.enqueueImport(urls, force: false, localCopy: .move)
        }
    }
}
