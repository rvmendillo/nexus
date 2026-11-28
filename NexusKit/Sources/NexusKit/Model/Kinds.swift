import Foundation

/// Where a record came from. Raw values are persisted.
public enum SourceKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case instagram, facebook, messenger, whatsapp, telegram, twitter, google, youtube, spotify, appleMusic
    case netflix, tiktok, linkedin, snapchat, discord, reddit, chatgpt, claude, gemini, health, amazon
    case goodreads, letterboxd, strava, email, contacts, calendar, reminders, photos, music, location
    case motion, files, notes, github, mastodon, bluesky, hackernews, chess, rss, journal, generic, legacy

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .instagram: return "Instagram"
        case .facebook: return "Facebook"
        case .messenger: return "Messenger"
        case .whatsapp: return "WhatsApp"
        case .telegram: return "Telegram"
        case .twitter: return "X (Twitter)"
        case .google: return "Google"
        case .youtube: return "YouTube"
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .netflix: return "Netflix"
        case .tiktok: return "TikTok"
        case .linkedin: return "LinkedIn"
        case .snapchat: return "Snapchat"
        case .discord: return "Discord"
        case .reddit: return "Reddit"
        case .chatgpt: return "ChatGPT"
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .health: return "Health"
        case .amazon: return "Amazon"
        case .goodreads: return "Goodreads"
        case .letterboxd: return "Letterboxd"
        case .strava: return "Strava"
        case .email: return "Email"
        case .contacts: return "Contacts"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .photos: return "Photos"
        case .music: return "Music Library"
        case .location: return "Location"
        case .motion: return "Motion & Steps"
        case .files: return "Files"
        case .notes: return "Notes"
        case .github: return "GitHub"
        case .mastodon: return "Mastodon"
        case .bluesky: return "Bluesky"
        case .hackernews: return "Hacker News"
        case .chess: return "Chess"
        case .rss: return "Feeds"
        case .journal: return "Journal"
        case .generic: return "Imported data"
        case .legacy: return "NEXUS 2 vault"
        }
    }

    public var symbol: String {
        switch self {
        case .instagram: return "camera.circle.fill"
        case .facebook: return "f.circle.fill"
        case .messenger: return "bubble.left.and.bubble.right.fill"
        case .whatsapp: return "phone.bubble.fill"
        case .telegram: return "paperplane.circle.fill"
        case .twitter: return "at.circle.fill"
        case .google: return "g.circle.fill"
        case .youtube: return "play.rectangle.fill"
        case .spotify, .appleMusic, .music: return "music.note"
        case .netflix: return "tv.fill"
        case .tiktok: return "music.note.tv.fill"
        case .linkedin: return "briefcase.fill"
        case .snapchat: return "camera.viewfinder"
        case .discord: return "gamecontroller.fill"
        case .reddit: return "bubble.left.circle.fill"
        case .chatgpt, .claude, .gemini: return "sparkles"
        case .health: return "heart.fill"
        case .amazon: return "cart.fill"
        case .goodreads: return "book.fill"
        case .letterboxd: return "film.fill"
        case .strava: return "figure.run"
        case .email: return "envelope.fill"
        case .contacts: return "person.crop.circle.fill"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .photos: return "photo.on.rectangle.angled"
        case .location: return "location.fill"
        case .motion: return "figure.walk"
        case .files: return "doc.fill"
        case .notes: return "note.text"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .mastodon: return "bubble.left.and.text.bubble.right.fill"
        case .bluesky: return "cloud.fill"
        case .hackernews: return "newspaper.fill"
        case .chess: return "checkerboard.rectangle"
        case .rss: return "dot.radiowaves.up.forward"
        case .journal: return "book.closed.fill"
        case .generic: return "tray.full.fill"
        case .legacy: return "archivebox.fill"
        }
    }

    public static func from(_ raw: String?) -> SourceKind { raw.flatMap(SourceKind.init(rawValue:)) ?? .generic }
}

/// What a record represents. Raw values are persisted.
public enum ItemKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case message, post, comment, reaction, like, save, follow, search, view, watch, listen, read
    case event, reminder, contact, note, location, health, workout, purchase, email, aiChat
    case profile, interest, media, activity, file, journal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .message: return "Messages"
        case .post: return "Posts"
        case .comment: return "Comments"
        case .reaction: return "Reactions"
        case .like: return "Likes"
        case .save: return "Saved"
        case .follow: return "Follows & friends"
        case .search: return "Searches"
        case .view: return "Viewed"
        case .watch: return "Watched"
        case .listen: return "Listening"
        case .read: return "Reading"
        case .event: return "Events"
        case .reminder: return "Reminders"
        case .contact: return "Contacts"
        case .note: return "Notes"
        case .location: return "Places"
        case .health: return "Health"
        case .workout: return "Workouts"
        case .purchase: return "Purchases"
        case .email: return "Email"
        case .aiChat: return "AI chats"
        case .profile: return "Profile"
        case .interest: return "Interest signals"
        case .media: return "Photos & videos"
        case .activity: return "Activity"
        case .file: return "Files"
        case .journal: return "Journal"
        }
    }

    public var symbol: String {
        switch self {
        case .message: return "bubble.left.fill"
        case .post: return "square.and.pencil"
        case .comment: return "text.bubble.fill"
        case .reaction: return "face.smiling.fill"
        case .like: return "heart.fill"
        case .save: return "bookmark.fill"
        case .follow: return "person.2.fill"
        case .search: return "magnifyingglass"
        case .view: return "eye.fill"
        case .watch: return "play.circle.fill"
        case .listen: return "headphones"
        case .read: return "book.fill"
        case .event: return "calendar"
        case .reminder: return "checklist"
        case .contact: return "person.crop.circle"
        case .note: return "note.text"
        case .location: return "mappin.and.ellipse"
        case .health: return "heart.text.square.fill"
        case .workout: return "figure.run"
        case .purchase: return "bag.fill"
        case .email: return "envelope.fill"
        case .aiChat: return "sparkles"
        case .profile: return "person.text.rectangle.fill"
        case .interest: return "star.fill"
        case .media: return "photo.fill"
        case .activity: return "bolt.fill"
        case .file: return "doc.fill"
        case .journal: return "book.closed.fill"
        }
    }

    public static func from(_ raw: String?) -> ItemKind { raw.flatMap(ItemKind.init(rawValue:)) ?? .activity }

    /// Kinds that are mainly authored expression (used for language-based analysis).
    public static let expressive: Set<ItemKind> = [.message, .post, .comment, .note, .email, .aiChat, .journal]
    /// Kinds that are consumption/attention signals.
    public static let consumption: Set<ItemKind> = [.like, .save, .view, .watch, .listen, .read, .search, .follow, .interest]
}
