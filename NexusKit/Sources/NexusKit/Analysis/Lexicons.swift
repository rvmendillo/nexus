import Foundation

/// Hand-built psycholinguistic word lists (English + Filipino/Taglish) used for transparent,
/// explainable language features. Prefix entries end in "*" and match any continuation.
public enum Lexicon {
    public enum Category: String, CaseIterable, Codable, Sendable {
        case posemo, negemo, anxiety, anger, sadness, social, family, friends, work, achievement, leisure, home, money
        case religion, health, body, insight, cause, discrepancy, tentative, certainty, see, hear, feel
        case i, we, you, they, article, preposition, negation, swear, assent, netspeak, polite, gratitude
        case future, past, love, fear, surprise, ingest, motion, space, time
    }

    static let raw: [Category: [String]] = [
        .posemo: ["happy", "happi*", "glad", "joy*", "love*", "lovely", "great", "good", "nice", "awesome", "amazing", "wonderful", "fantastic", "excellent", "best", "beautiful", "fun", "funny", "excit*", "enjoy*", "proud", "grateful", "thank*", "cool", "yay", "wow", "perfect", "sweet", "cute", "hope*", "laugh*", "smile*", "win*", "success*", "calm", "relax*", "peace*", "blessed", "masaya", "saya", "ganda", "maganda", "galing", "astig", "sarap", "masarap", "kilig", "salamat", "yehey", "solid", "panalo", "swerte", "ayos", "okay", "ok", "haha*", "hehe*", "lol", "lmao", "😂", "🤣", "😊", "😍", "🥰", "❤️", "❤", "😁", "😄", "👍", "🙏", "🥳", "🎉", "😘", "💕", "💖", "✨"],
        .negemo: ["sad", "sadd*", "angry", "anger", "mad", "hate*", "hurt*", "pain*", "awful", "terrible", "horrible", "bad", "worst", "worr*", "fear*", "scar*", "afraid", "anxi*", "stress*", "upset", "cry*", "crie*", "tired", "exhaust*", "lonely", "alone", "depress*", "annoy*", "frustrat*", "disappoint*", "sick", "ugh", "damn", "sucks", "fail*", "lost", "broke*", "malungkot", "lungkot", "galit", "inis", "badtrip", "pagod", "takot", "sakit", "masakit", "nakakainis", "nakakalungkot", "iyak", "umiyak", "hirap", "mahirap", "problema", "sayang", "😢", "😭", "😡", "😠", "😞", "😔", "😩", "😫", "💔", "😤", "😰", "😟"],
        .anxiety: ["worr*", "anxi*", "nervous", "afraid", "fear*", "scar*", "panic*", "stress*", "uneasy", "tense", "overthink*", "kabado", "kinakabahan", "takot", "praning", "😰", "😟", "😬"],
        .anger: ["angry", "anger", "mad", "hate*", "annoy*", "furious", "pissed", "rage", "irritat*", "galit", "inis", "nakakainis", "bwisit", "buwisit", "badtrip", "😡", "😠", "🤬", "😤"],
        .sadness: ["sad", "sadd*", "cry*", "crie*", "tears", "lonely", "miss", "missed", "missing", "grief", "griev*", "depress*", "hurt*", "heartbr*", "malungkot", "lungkot", "iyak", "umiyak", "namimiss", "miss na", "😢", "😭", "💔", "😞", "😔"],
        .social: ["friend*", "talk*", "chat*", "meet*", "met", "call*", "text*", "message*", "share*", "together", "party", "parties", "hang*", "people", "group", "team", "everyone", "anyone", "someone", "guys", "barkada", "tropa", "kaibigan", "kasama", "usap", "kita tayo", "gala", "lakad", "inuman", "we", "us", "our", "you", "your"],
        .family: ["family", "families", "mom", "mother", "dad", "father", "parent*", "sister*", "brother*", "son", "daughter", "kid*", "child*", "baby", "babies", "wife", "husband", "cousin*", "aunt*", "uncle*", "grand*", "nanay", "tatay", "mama", "papa", "ate", "kuya", "bunso", "lola", "lolo", "tita", "tito", "pamilya", "anak", "pinsan"],
        .friends: ["friend*", "buddy", "buddies", "bestie", "bff", "pal", "pals", "mate", "mates", "barkada", "tropa", "kaibigan", "pare", "pre", "bes", "beshie", "dude", "bro", "sis"],
        .work: ["work*", "job*", "office", "boss", "meeting*", "project*", "deadline*", "client*", "task*", "career", "company", "business", "shift", "salary", "colleague*", "coworker*", "manager", "intern*", "resume", "interview*", "trabaho", "opisina", "sahod", "kliyente", "school", "class*", "exam*", "study*", "studied", "homework", "thesis", "professor", "teacher*"],
        .achievement: ["achiev*", "accomplish*", "success*", "win*", "won", "goal*", "improv*", "progress*", "finish*", "complet*", "earn*", "master*", "best", "better", "effort*", "skill*", "promot*", "award*", "champion*", "pass", "passed", "graduat*", "nagawa", "natapos", "pumasa", "kaya ko"],
        .leisure: ["game*", "gaming", "movie*", "film*", "netflix", "music", "song*", "play*", "fun", "party", "trip*", "travel*", "vacation*", "beach*", "chill*", "relax*", "watch*", "series", "anime", "concert*", "gym", "hobby", "hobbies", "laro", "nood", "gala", "bakasyon", "kanta", "tugtog"],
        .home: ["home", "house", "room", "bed", "kitchen", "apartment", "condo", "clean*", "laundry", "garden*", "bahay", "kwarto", "kusina", "uwi", "umuwi"],
        .money: ["money", "cash", "pay*", "paid", "price*", "cost*", "buy*", "bought", "sell*", "sold", "bank*", "debt*", "loan*", "invest*", "save", "saving*", "budget*", "salary", "rich", "broke", "expens*", "afford*", "pera", "bayad", "utang", "presyo", "mahal ng", "ipon", "₱", "php", "$"],
        .religion: ["god", "jesus", "lord", "church", "pray*", "bless*", "faith", "spirit*", "bible", "heaven", "mass", "amen", "diyos", "panginoon", "simbahan", "dasal", "magdasal", "🙏"],
        .health: ["health*", "sick*", "doctor*", "hospital*", "medic*", "pain", "fever", "flu", "covid", "vitamin*", "diet*", "exercis*", "workout*", "sleep*", "slept", "tired", "headache", "therapy", "mental", "gamot", "ospital", "lagnat", "sakit", "tulog", "puyat"],
        .body: ["body", "head", "face", "eye*", "hand*", "hair", "heart", "skin", "weight", "fat", "muscle*", "stomach", "teeth", "katawan", "mukha", "buhok", "tiyan"],
        .insight: ["think*", "thought*", "know*", "knew", "realiz*", "understand*", "understood", "learn*", "consider*", "believe*", "idea*", "mean*", "feel like", "figure*", "discover*", "reason*", "isip*", "naisip", "alam", "intindi", "natutunan"],
        .cause: ["because", "since", "therefore", "thus", "hence", "reason*", "cause*", "effect*", "why", "so that", "due", "kasi", "dahil", "kaya", "para"],
        .discrepancy: ["should", "would", "could", "need*", "must", "wish*", "hope*", "want*", "ought", "if only", "sana", "dapat", "kailangan", "gusto", "kung"],
        .tentative: ["maybe", "perhaps", "might", "possibl*", "probabl*", "guess*", "seem*", "somewhat", "sort of", "kind of", "kinda", "sorta", "unsure", "unclear", "depends", "wonder*", "baka", "siguro", "parang", "ata", "yata", "medyo", "ewan"],
        .certainty: ["always", "never", "definitely", "certain*", "sure", "absolutely", "clearly", "obviously", "totally", "completely", "exactly", "truly", "literally", "everything", "nothing", "talaga", "sigurado", "syempre", "siyempre", "palagi", "lagi", "hindi kailanman"],
        .see: ["see", "saw", "seen", "look*", "watch*", "view*", "notice*", "sight", "color*", "bright", "picture*", "photo*", "tingin", "nakita", "kita"],
        .hear: ["hear*", "heard", "listen*", "sound*", "voice", "loud", "quiet", "music", "song*", "rinig", "narinig", "pakinggan"],
        .feel: ["feel*", "felt", "touch*", "hold*", "warm*", "cold", "soft", "hard", "hot", "ramdam", "pakiramdam"],
        .i: ["i", "me", "my", "mine", "myself", "i'm", "im", "i've", "ive", "i'll", "ill", "i'd", "id", "ako", "ko", "akin", "sarili ko", "ako'y"],
        .we: ["we", "us", "our", "ours", "ourselves", "we're", "were", "we've", "we'll", "tayo", "natin", "atin", "kami", "namin", "amin"],
        .you: ["you", "your", "yours", "yourself", "you're", "youre", "you've", "you'll", "u", "ur", "ikaw", "ka", "mo", "iyo", "kayo", "niyo", "nyo", "inyo"],
        .they: ["they", "them", "their", "theirs", "they're", "he", "him", "his", "she", "her", "hers", "sila", "nila", "kanila", "siya", "niya", "kaniya"],
        .article: ["a", "an", "the", "ang", "ng", "mga", "si", "ni"],
        .preposition: ["to", "of", "in", "for", "on", "with", "at", "by", "from", "about", "into", "over", "after", "under", "between", "through", "during", "before", "without", "within", "sa", "para sa", "mula", "tungkol"],
        .negation: ["no", "not", "never", "none", "nobody", "nothing", "nowhere", "neither", "nor", "don't", "dont", "doesn't", "doesnt", "didn't", "didnt", "can't", "cant", "won't", "wont", "isn't", "isnt", "aren't", "wasn't", "hindi", "di", "wala", "huwag", "wag", "ayaw"],
        .swear: ["fuck*", "shit*", "damn", "bitch*", "ass", "asshole", "crap", "hell", "wtf", "putang*", "puta", "gago", "gaga", "tangina", "tanga", "bobo", "ulol", "pakshet", "leche", "punyeta", "tarantado"],
        .assent: ["yes", "yeah", "yep", "yup", "ok", "okay", "okey", "sure", "agree*", "right", "alright", "true", "oo", "opo", "sige", "g", "game", "tara"],
        .netspeak: ["lol", "lmao", "lmfao", "rofl", "omg", "btw", "idk", "imo", "tbh", "brb", "ttyl", "smh", "jk", "haha*", "hehe*", "hihi", "xd", "char", "charot", "chos", "sana all", "pls", "plz", "thx", "ty"],
        .polite: ["please", "pls", "plz", "sorry", "excuse me", "pardon", "kindly", "would you", "could you", "po", "opo", "pasensya", "paumanhin", "pakisuyo", "paki"],
        .gratitude: ["thank*", "thanks", "thx", "ty", "grateful", "appreciat*", "salamat", "maraming salamat", "tenks", "🙏"],
        .future: ["will", "gonna", "going to", "tomorrow", "soon", "later", "next", "plan*", "future", "someday", "bukas", "mamaya", "balang araw", "susunod"],
        .past: ["was", "were", "had", "did", "yesterday", "ago", "before", "used to", "remember*", "back then", "kahapon", "dati", "noon", "nung"],
        .love: ["love*", "lov*", "adore", "darling", "babe", "baby", "honey", "sweetheart", "crush", "mahal", "iloveyou", "ily", "❤️", "❤", "😍", "🥰", "😘", "💕", "💖", "💗"],
        .fear: ["fear*", "afraid", "scar*", "terrif*", "horror", "nightmare", "takot", "nakakatakot", "😱", "😨"],
        .surprise: ["wow", "omg", "whoa", "surpris*", "unexpect*", "shock*", "can't believe", "grabe", "luh", "weh", "talaga ba", "😮", "😲", "🤯", "😱"],
        .ingest: ["eat*", "ate", "food*", "dinner", "lunch", "breakfast", "coffee", "drink*", "drank", "beer", "pizza", "rice", "hungry", "kain*", "kumain", "pagkain", "gutom", "inom", "kape", "ulam", "merienda"],
        .motion: ["go", "going", "went", "walk*", "run*", "ran", "drive*", "drove", "move*", "travel*", "arriv*", "leav*", "left", "punta", "pumunta", "alis", "dating", "lakad", "takbo"],
        .space: ["here", "there", "where", "near", "far", "place*", "inside", "outside", "around", "up", "down", "dito", "doon", "diyan", "saan", "malapit", "malayo"],
        .time: ["now", "today", "tonight", "time", "day*", "week*", "month*", "year*", "hour*", "minute*", "morning", "night", "early", "late", "ngayon", "araw", "gabi", "umaga", "linggo", "buwan", "taon"]
    ]

    /// Compiled lookup (exact words + prefix stems), built once.
    public final class Matcher: @unchecked Sendable {
        public static let shared = Matcher()
        private var exact: [String: [Category]] = [:]
        private var prefixes: [(String, Category)] = []
        private var phrases: [(String, Category)] = []

        init() {
            for (cat, words) in Lexicon.raw {
                for w in words {
                    if w.contains(" ") { phrases.append((w, cat)) }
                    else if w.hasSuffix("*") { prefixes.append((String(w.dropLast()), cat)) }
                    else { exact[w, default: []].append(cat) }
                }
            }
            prefixes.sort { $0.0.count > $1.0.count }
        }

        public func categories(of word: String) -> [Category] {
            if let c = exact[word] { return c }
            var found: [Category] = []
            for (p, cat) in prefixes where word.count >= p.count && word.hasPrefix(p) && !found.contains(cat) { found.append(cat) }
            return found
        }

        public func phraseCategories(in lowerText: String) -> [Category] {
            phrases.compactMap { lowerText.contains($0.0) ? $0.1 : nil }
        }
    }

    // MARK: Sentiment (valence −4…+4)

    static let valence: [String: Double] = {
        var v: [String: Double] = [:]
        let pos4 = ["love", "amazing", "awesome", "fantastic", "wonderful", "excellent", "perfect", "best", "incredible", "outstanding", "superb", "brilliant", "ecstatic", "thrilled", "blessed", "masayang-masaya", "😍", "🥰", "❤️", "❤", "💖", "💕"]
        let pos3 = ["happy", "great", "beautiful", "excited", "glad", "proud", "grateful", "thankful", "delighted", "joy", "lovely", "fun", "enjoy", "enjoyed", "win", "won", "success", "congrats", "congratulations", "yay", "masaya", "maganda", "galing", "astig", "sarap", "salamat", "panalo", "kilig", "😂", "🤣", "😊", "😁", "😄", "🥳", "🎉", "😘", "✨"]
        let pos2 = ["good", "nice", "cool", "funny", "cute", "sweet", "hope", "smile", "laugh", "like", "liked", "glad", "calm", "relaxed", "safe", "free", "thanks", "thank", "pretty", "interesting", "haha", "hahaha", "hehe", "lol", "ayos", "okay", "solid", "nice one", "yes", "👍", "🙏", "😉", "🙂"]
        let pos1 = ["ok", "fine", "sure", "alright", "agree", "well", "better", "easy", "ready", "oo", "sige", "pwede"]
        let neg1 = ["tired", "bored", "busy", "late", "hard", "difficult", "weird", "meh", "ugh", "pagod", "antok", "hirap", "ewan"]
        let neg2 = ["bad", "sad", "sorry", "miss", "worried", "worry", "stress", "stressed", "annoying", "annoyed", "upset", "sick", "lost", "fail", "failed", "problem", "mad", "malungkot", "lungkot", "inis", "badtrip", "sayang", "problema", "sakit", "😕", "😟", "😔", "😞"]
        let neg3 = ["angry", "hate", "awful", "terrible", "horrible", "hurt", "pain", "cry", "crying", "afraid", "scared", "anxious", "lonely", "depressed", "disappointed", "frustrated", "galit", "iyak", "umiyak", "takot", "nakakainis", "nakakalungkot", "😢", "😭", "😡", "😠", "💔", "😤", "😩"]
        let neg4 = ["worst", "hopeless", "devastated", "miserable", "disgusting", "furious", "suicidal", "worthless", "🤬"]
        for w in pos4 { v[w] = 4 }
        for w in pos3 { v[w] = 3 }
        for w in pos2 { v[w] = 2 }
        for w in pos1 { v[w] = 1 }
        for w in neg1 { v[w] = -1 }
        for w in neg2 { v[w] = -2 }
        for w in neg3 { v[w] = -3 }
        for w in neg4 { v[w] = -4 }
        return v
    }()

    static let negators: Set<String> = ["not", "no", "never", "don't", "dont", "doesn't", "didn't", "isn't", "wasn't", "can't", "cant", "won't", "hindi", "di", "wala", "ayaw"]
    static let intensifiers: [String: Double] = ["very": 1.3, "really": 1.25, "so": 1.2, "super": 1.3, "extremely": 1.5, "too": 1.15, "sobrang": 1.3, "grabe": 1.25, "talaga": 1.15, "napaka": 1.3, "ang": 1.05]

    /// Compound sentiment in −1…1 for a short text (lexicon + negation + intensifiers + emoji).
    public static func sentiment(_ text: String) -> Double {
        let words = TextUtils.words(text)
        var score = 0.0
        var hits = 0
        for (i, w) in words.enumerated() {
            guard var s = valence[w] else { continue }
            if i > 0, let boost = intensifiers[words[i - 1]] { s *= boost }
            let window = words[max(0, i - 3)..<i]
            if window.contains(where: { negators.contains($0) }) { s *= -0.6 }
            score += s
            hits += 1
        }
        for ch in text where TextUtils.isEmoji(ch) {
            if let s = valence[String(ch)] { score += s; hits += 1 }
        }
        if text.contains("!") && score != 0 { score *= 1.1 }
        guard hits > 0 else { return 0 }
        return score / sqrt(score * score + 15)
    }

    // MARK: Stopwords (EN + TL) for keyword extraction

    public static let stopwords: Set<String> = Set(("a about above after again against all am an and any are aren't as at be because been before being below between both but by can can't cannot could couldn't did didn't do does doesn't doing don't down during each few for from further had hadn't has hasn't have haven't having he he'd he'll he's her here here's hers herself him himself his how how's i i'd i'll i'm i've if in into is isn't it it's its itself let's me more most mustn't my myself no nor not of off on once only or other ought our ours ourselves out over own same shan't she she'd she'll she's should shouldn't so some such than that that's the their theirs them themselves then there there's these they they'd they'll they're they've this those through to too under until up very was wasn't we we'd we'll we're we've were weren't what what's when when's where where's which while who who's whom why why's with won't would wouldn't you you'd you'll you're you've your yours yourself yourselves im ive dont cant didnt doesnt isnt wont ok okay yes yeah yep nope lol haha hahaha hehe oh ah uh um hmm like just also really got get go going gonna know think want one two would could will can thing things lot much many even still well now then also via http https www com amp the sent attachment message photo photos video liked reacted ang ng sa na at ay mga si ni ko mo ka ako ikaw siya kami tayo kayo sila ito iyan iyon yan yun dito diyan doon din rin lang naman pa po opo oo hindi di wala may meron mayroon kung kasi para pero tapos sige ba nga eh ha hala sana talaga yung nung kay kina niya nila natin namin namin akin iyo kanya amin atin inyo kanila mag nag ma na-".split(separator: " ").map(String.init)))
}
