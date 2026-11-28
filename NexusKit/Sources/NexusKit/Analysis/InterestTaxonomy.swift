import Foundation

/// Interest categories with keyword evidence. Each category also maps to life domains,
/// Holland (RIASEC) codes and Schwartz values for downstream analysis.
public struct InterestCategory: Sendable, Hashable, Codable {
    public let id: String
    public let name: String
    public let symbol: String
    public let keywords: [String]
    public let domain: LifeDomain
    public let riasec: String
    public let values: [String]
}

public enum LifeDomain: String, CaseIterable, Codable, Sendable {
    case relationships, family, career, learning, health, fun, creativity, finances, meaning, home, community

    public var title: String {
        switch self {
        case .relationships: return "Relationships"
        case .family: return "Family"
        case .career: return "Career & Work"
        case .learning: return "Learning & Growth"
        case .health: return "Health & Fitness"
        case .fun: return "Fun & Recreation"
        case .creativity: return "Creativity"
        case .finances: return "Finances"
        case .meaning: return "Meaning & Spirituality"
        case .home: return "Home & Environment"
        case .community: return "Community & Causes"
        }
    }

    public var symbol: String {
        switch self {
        case .relationships: return "person.2.fill"
        case .family: return "house.and.flag.fill"
        case .career: return "briefcase.fill"
        case .learning: return "graduationcap.fill"
        case .health: return "heart.fill"
        case .fun: return "gamecontroller.fill"
        case .creativity: return "paintpalette.fill"
        case .finances: return "banknote.fill"
        case .meaning: return "sparkles"
        case .home: return "leaf.fill"
        case .community: return "globe.asia.australia.fill"
        }
    }
}

public enum InterestTaxonomy {
    public static let categories: [InterestCategory] = [
        .init(id: "music", name: "Music", symbol: "music.note", keywords: ["music", "song", "songs", "album", "playlist", "concert", "band", "singer", "spotify", "guitar", "piano", "drums", "lyrics", "gig", "festival", "rapper", "kpop", "opm", "kanta", "tugtog", "karaoke", "dj", "vinyl"], domain: .fun, riasec: "A", values: ["hedonism", "stimulation"]),
        .init(id: "film", name: "Movies & TV", symbol: "film", keywords: ["movie", "movies", "film", "films", "netflix", "series", "episode", "season", "cinema", "trailer", "actor", "actress", "director", "hbo", "disney", "marvel", "kdrama", "drama", "teleserye", "sine", "documentary", "letterboxd"], domain: .fun, riasec: "A", values: ["hedonism"]),
        .init(id: "gaming", name: "Gaming", symbol: "gamecontroller.fill", keywords: ["game", "games", "gaming", "gamer", "playstation", "ps5", "xbox", "nintendo", "switch", "steam", "valorant", "dota", "mlbb", "mobile legends", "minecraft", "roblox", "genshin", "fortnite", "league of legends", "codm", "esports", "rank", "ranked"], domain: .fun, riasec: "R", values: ["hedonism", "stimulation"]),
        .init(id: "basketball", name: "Basketball", symbol: "basketball.fill", keywords: ["basketball", "nba", "pba", "uaap", "lakers", "warriors", "celtics", "dunk", "hoops", "court", "ballin", "lebron", "curry", "gilas", "liga"], domain: .health, riasec: "R", values: ["achievement", "stimulation"]),
        .init(id: "sports", name: "Sports", symbol: "sportscourt.fill", keywords: ["football", "soccer", "volleyball", "tennis", "badminton", "boxing", "ufc", "f1", "formula 1", "baseball", "golf", "swimming", "cycling", "match", "tournament", "league", "fifa", "olympics", "pickleball", "billiards"], domain: .health, riasec: "R", values: ["achievement", "stimulation"]),
        .init(id: "fitness", name: "Fitness & Training", symbol: "figure.strengthtraining.traditional", keywords: ["gym", "workout", "fitness", "exercise", "run", "running", "marathon", "lift", "lifting", "cardio", "yoga", "pilates", "protein", "gains", "steps", "hiit", "crossfit", "calisthenics", "strava", "jog", "jogging", "training"], domain: .health, riasec: "R", values: ["achievement", "security"]),
        .init(id: "food", name: "Food & Cooking", symbol: "fork.knife", keywords: ["food", "foodie", "recipe", "cook", "cooking", "bake", "baking", "restaurant", "cafe", "coffee", "ramen", "pizza", "burger", "sushi", "dessert", "kain", "kainan", "lutong", "ulam", "sarap", "samgyup", "milktea", "buffet", "chef", "brunch"], domain: .fun, riasec: "R", values: ["hedonism"]),
        .init(id: "travel", name: "Travel", symbol: "airplane", keywords: ["travel", "trip", "flight", "airport", "beach", "island", "vacation", "hotel", "resort", "tour", "passport", "abroad", "backpack", "itinerary", "boracay", "palawan", "siargao", "baguio", "cebu", "japan", "korea", "bangkok", "singapore", "gala", "roadtrip", "staycation", "travel vlog"], domain: .fun, riasec: "S", values: ["stimulation", "self-direction"]),
        .init(id: "nature", name: "Nature & Outdoors", symbol: "leaf.fill", keywords: ["nature", "hike", "hiking", "mountain", "trail", "camping", "camp", "sunset", "sunrise", "ocean", "forest", "outdoor", "outdoors", "surf", "surfing", "diving", "snorkel", "waterfall", "bundok", "dagat"], domain: .home, riasec: "R", values: ["universalism", "stimulation"]),
        .init(id: "tech", name: "Technology", symbol: "iphone", keywords: ["tech", "technology", "iphone", "android", "apple", "samsung", "laptop", "gadget", "gadgets", "pc", "computer", "software", "hardware", "app", "apps", "ios", "macbook", "smartphone", "review", "unboxing", "startup"], domain: .learning, riasec: "I", values: ["self-direction", "achievement"]),
        .init(id: "programming", name: "Programming", symbol: "chevron.left.forwardslash.chevron.right", keywords: ["code", "coding", "programming", "developer", "swiftui", "swift code", "python", "javascript", "typescript", "react", "github", "api", "backend", "frontend", "database", "sql", "bug", "deploy", "xcode", "algorithm", "leetcode", "devops", "kotlin", "java", "rust", "flutter"], domain: .career, riasec: "I", values: ["self-direction", "achievement"]),
        .init(id: "ai", name: "AI & Data", symbol: "cpu", keywords: ["ai", "artificial intelligence", "machine learning", "ml", "chatgpt", "gpt", "llm", "claude", "gemini", "neural", "deep learning", "data science", "dataset", "model", "prompt", "midjourney", "stable diffusion", "automation", "analytics"], domain: .learning, riasec: "I", values: ["self-direction", "achievement"]),
        .init(id: "science", name: "Science", symbol: "atom", keywords: ["science", "physics", "chemistry", "biology", "space", "nasa", "astronomy", "universe", "research", "experiment", "scientist", "quantum", "planet", "evolution", "math", "mathematics"], domain: .learning, riasec: "I", values: ["universalism", "self-direction"]),
        .init(id: "business", name: "Business & Entrepreneurship", symbol: "chart.line.uptrend.xyaxis", keywords: ["business", "entrepreneur", "startup", "marketing", "sales", "brand", "branding", "ecommerce", "shopee", "lazada", "negosyo", "client", "clients", "revenue", "product", "founder", "side hustle", "freelance", "freelancing", "strategy", "management", "leadership"], domain: .career, riasec: "E", values: ["achievement", "power"]),
        .init(id: "finance", name: "Money & Investing", symbol: "banknote.fill", keywords: ["invest", "investing", "investment", "stocks", "stock market", "crypto", "bitcoin", "ethereum", "binance", "trading", "forex", "savings", "budget", "finance", "financial", "money", "passive income", "ipon", "pera", "bank", "insurance", "mutual fund", "pse", "gcash", "paymaya", "maya wallet"], domain: .finances, riasec: "C", values: ["security", "power", "achievement"]),
        .init(id: "fashion", name: "Fashion & Style", symbol: "tshirt.fill", keywords: ["fashion", "outfit", "ootd", "style", "clothes", "sneakers", "shoes", "streetwear", "dress", "nike", "adidas", "uniqlo", "shopping", "thrift", "ukay", "jacket", "watch", "watches"], domain: .creativity, riasec: "A", values: ["hedonism", "power"]),
        .init(id: "beauty", name: "Beauty & Self-care", symbol: "sparkles", keywords: ["skincare", "makeup", "beauty", "hair", "nails", "salon", "spa", "fragrance", "perfume", "grooming", "self care", "selfcare", "glow"], domain: .health, riasec: "A", values: ["hedonism"]),
        .init(id: "art", name: "Art & Design", symbol: "paintpalette.fill", keywords: ["art", "artist", "drawing", "draw", "painting", "paint", "design", "designer", "illustration", "sketch", "figma", "canva", "photoshop", "graphic", "ui", "ux", "museum", "gallery", "animation", "3d", "blender"], domain: .creativity, riasec: "A", values: ["self-direction", "universalism"]),
        .init(id: "photography", name: "Photography & Video", symbol: "camera.fill", keywords: ["photography", "photo", "photos", "camera", "photographer", "shoot", "lens", "sony", "canon", "fujifilm", "editing", "lightroom", "video", "videography", "vlog", "vlogger", "filmmaking", "capcut", "reels", "content creator", "youtube channel"], domain: .creativity, riasec: "A", values: ["self-direction", "stimulation"]),
        .init(id: "books", name: "Books & Reading", symbol: "book.fill", keywords: ["book", "books", "reading", "read", "novel", "author", "goodreads", "kindle", "library", "poetry", "poem", "fiction", "literature", "manga", "comics", "webtoon", "wattpad"], domain: .learning, riasec: "A", values: ["self-direction", "universalism"]),
        .init(id: "writing", name: "Writing", symbol: "pencil.and.outline", keywords: ["writing", "write", "writer", "blog", "blogging", "journal", "journaling", "essay", "story", "stories", "article", "newsletter", "copywriting", "substack", "medium"], domain: .creativity, riasec: "A", values: ["self-direction"]),
        .init(id: "education", name: "Education & Learning", symbol: "graduationcap.fill", keywords: ["school", "university", "college", "class", "course", "courses", "study", "studying", "exam", "exams", "lecture", "tutorial", "learn", "learning", "thesis", "scholarship", "degree", "review", "board exam", "udemy", "coursera", "certification"], domain: .learning, riasec: "I", values: ["achievement", "self-direction"]),
        .init(id: "career", name: "Career & Jobs", symbol: "briefcase.fill", keywords: ["job", "jobs", "career", "hiring", "interview", "resume", "cv", "linkedin", "promotion", "salary", "office", "work", "company", "internship", "remote", "wfh", "applying", "offer", "manager"], domain: .career, riasec: "E", values: ["achievement", "security"]),
        .init(id: "spirituality", name: "Faith & Spirituality", symbol: "sun.max.fill", keywords: ["god", "jesus", "church", "faith", "prayer", "pray", "bible", "worship", "spiritual", "meditation", "mindfulness", "blessed", "mass", "christian", "catholic", "iglesia", "simbahan", "devotion", "religion"], domain: .meaning, riasec: "S", values: ["tradition", "benevolence"]),
        .init(id: "psychology", name: "Psychology & Self-growth", symbol: "brain.head.profile", keywords: ["psychology", "mindset", "motivation", "productivity", "habits", "self improvement", "self-improvement", "personality", "mbti", "therapy", "mental health", "anxiety", "growth", "discipline", "stoic", "stoicism", "philosophy", "purpose", "self help", "podcast"], domain: .learning, riasec: "S", values: ["self-direction", "achievement"]),
        .init(id: "news", name: "News & Society", symbol: "newspaper.fill", keywords: ["news", "politics", "election", "government", "president", "senate", "policy", "economy", "law", "rights", "protest", "issue", "current events", "balita", "halalan"], domain: .community, riasec: "E", values: ["universalism", "power"]),
        .init(id: "causes", name: "Causes & Volunteering", symbol: "hand.raised.fill", keywords: ["volunteer", "charity", "donate", "donation", "fundraiser", "environment", "climate", "sustainability", "advocacy", "community", "outreach", "relief", "animal rescue", "equality"], domain: .community, riasec: "S", values: ["benevolence", "universalism"]),
        .init(id: "pets", name: "Pets & Animals", symbol: "pawprint.fill", keywords: ["dog", "dogs", "puppy", "cat", "cats", "kitten", "pet", "pets", "aso", "pusa", "vet", "animal", "animals", "fur baby", "furbaby"], domain: .home, riasec: "S", values: ["benevolence"]),
        .init(id: "cars", name: "Cars & Motors", symbol: "car.fill", keywords: ["car", "cars", "motorcycle", "motor", "bike", "ride", "riding", "drive", "driving", "toyota", "honda", "mitsubishi", "ford", "tesla", "ev", "turbo", "racing", "auto"], domain: .fun, riasec: "R", values: ["stimulation", "power"]),
        .init(id: "anime", name: "Anime & Pop Culture", symbol: "sparkles.tv.fill", keywords: ["anime", "manga", "otaku", "cosplay", "naruto", "one piece", "jujutsu", "demon slayer", "attack on titan", "studio ghibli", "kpop", "bts", "blackpink", "twice", "idol", "fandom", "comic con"], domain: .fun, riasec: "A", values: ["hedonism", "stimulation"]),
        .init(id: "comedy", name: "Comedy & Memes", symbol: "face.smiling.inverse", keywords: ["meme", "memes", "funny", "comedy", "joke", "jokes", "standup", "stand-up", "prank", "skit", "humor", "hugot", "banat", "lt", "laughtrip"], domain: .fun, riasec: "A", values: ["hedonism"]),
        .init(id: "relationships", name: "Love & Relationships", symbol: "heart.circle.fill", keywords: ["relationship", "dating", "date", "boyfriend", "girlfriend", "partner", "crush", "love", "romance", "anniversary", "wedding", "married", "jowa", "bf", "gf", "single", "valentine"], domain: .relationships, riasec: "S", values: ["benevolence", "hedonism"]),
        .init(id: "family", name: "Family & Parenting", symbol: "figure.2.and.child.holdinghands", keywords: ["family", "parents", "mom", "dad", "kids", "baby", "parenting", "pamilya", "anak", "nanay", "tatay", "siblings", "reunion", "birthday", "christmas", "noche buena"], domain: .family, riasec: "S", values: ["benevolence", "security", "tradition"]),
        .init(id: "home", name: "Home & DIY", symbol: "hammer.fill", keywords: ["home", "house", "interior", "decor", "furniture", "diy", "renovation", "garden", "gardening", "plants", "plantito", "plantita", "ikea", "cleaning", "organize", "minimalism"], domain: .home, riasec: "R", values: ["security"]),
        .init(id: "health", name: "Health & Wellness", symbol: "cross.case.fill", keywords: ["health", "healthy", "diet", "nutrition", "sleep", "doctor", "hospital", "medicine", "vitamins", "wellness", "weight loss", "fasting", "keto", "mental health", "therapy", "checkup"], domain: .health, riasec: "S", values: ["security"]),
        .init(id: "languages", name: "Languages & Culture", symbol: "character.bubble.fill", keywords: ["language", "languages", "japanese", "korean", "spanish", "french", "mandarin", "nihongo", "duolingo", "translate", "culture", "heritage", "history", "historical", "museum"], domain: .learning, riasec: "A", values: ["universalism", "self-direction"]),
        .init(id: "shopping", name: "Shopping & Deals", symbol: "bag.fill", keywords: ["shopee", "lazada", "amazon", "order", "sale", "discount", "voucher", "deal", "deals", "shopping", "cart", "checkout", "unboxing", "haul", "add to cart", "free shipping"], domain: .finances, riasec: "C", values: ["hedonism"]),
        .init(id: "productivity", name: "Productivity & Organization", symbol: "checklist", keywords: ["productivity", "todo", "to-do", "notion", "calendar", "planner", "schedule", "routine", "habit", "habits", "goals", "organize", "organizing", "time management", "focus", "deep work"], domain: .career, riasec: "C", values: ["achievement", "conformity"])
    ]

    public static let byId: [String: InterestCategory] = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })

    /// Keyword index: single words map directly; phrases are checked by substring.
    static let wordIndex: [String: [String]] = {
        var idx: [String: [String]] = [:]
        for c in categories { for k in c.keywords where !k.contains(" ") { idx[k, default: []].append(c.id) } }
        return idx
    }()
    static let phraseIndex: [(String, String)] = categories.flatMap { c in c.keywords.filter { $0.contains(" ") }.map { ($0, c.id) } }

    /// Category ids matched by a text (each category counted once per text).
    public static func match(words: [String], lowerText: String) -> Set<String> {
        var out = Set<String>()
        for w in words { if let ids = wordIndex[w] { out.formUnion(ids) } }
        for (p, id) in phraseIndex where lowerText.contains(p) { out.insert(id) }
        return out
    }

    /// Category implied by the record's source and kind, regardless of text.
    public static func implied(source: SourceKind, kind: ItemKind, category: String?) -> String? {
        switch (source, kind) {
        case (.spotify, .listen), (.appleMusic, .listen), (.music, _): return category == "podcast" ? "psychology" : "music"
        case (.netflix, _), (.letterboxd, _): return "film"
        case (.goodreads, _): return "books"
        case (.strava, _), (.health, .workout): return "fitness"
        case (.amazon, _): return "shopping"
        case (.chess, _): return "gaming"
        case (.github, _): return "programming"
        case (.chatgpt, _), (.claude, _), (.gemini, _): return "ai"
        default: return nil
        }
    }
}
