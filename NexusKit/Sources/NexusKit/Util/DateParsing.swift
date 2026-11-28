import Foundation

/// Tolerant date parsing for the many timestamp formats found in personal data exports.
public enum DateParsing {
    private static let lock = NSLock()
    private static var formatterCache: [String: DateFormatter] = [:]

    private static func formatter(_ format: String, utc: Bool = true) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        let key = format + (utc ? "|utc" : "|local")
        if let f = formatterCache[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = utc ? TimeZone(identifier: "UTC") : TimeZone.current
        f.dateFormat = format
        formatterCache[key] = f
        return f
    }

    /// Unix timestamp from a number that may be seconds, milliseconds or microseconds.
    public static func fromEpoch(_ value: Double) -> Double? {
        guard value > 0 else { return nil }
        var v = value
        if v > 1e17 { v /= 1e9 }        // nanoseconds
        else if v > 1e14 { v /= 1e6 }   // microseconds
        else if v > 1e11 { v /= 1e3 }   // milliseconds
        guard v > 315_532_800, v < 4_102_444_800 else { return nil } // 1980...2100
        return v
    }

    private static let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let formats: [(String, Bool)] = [
        ("yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ", true),
        ("yyyy-MM-dd'T'HH:mm:ss.SSSZ", true),
        ("yyyy-MM-dd'T'HH:mm:ssZ", true),
        ("yyyy-MM-dd'T'HH:mm:ss", false),
        ("yyyy-MM-dd'T'HH:mm", false),
        ("yyyy-MM-dd HH:mm:ss 'UTC'", true),
        ("yyyy-MM-dd HH:mm:ss.SSS 'UTC'", true),
        ("yyyy-MM-dd HH:mm:ss Z", true),
        ("yyyy-MM-dd HH:mm:ssZ", true),
        ("yyyy-MM-dd HH:mm:ss", false),
        ("yyyy-MM-dd HH:mm", false),
        ("yyyy/MM/dd HH:mm:ss", false),
        ("yyyy-MM-dd", false),
        ("yyyy/MM/dd", false),
        ("EEE MMM dd HH:mm:ss Z yyyy", true),          // Twitter
        ("EEE, dd MMM yyyy HH:mm:ss Z", true),          // RFC 2822 (email, RSS)
        ("EEE, d MMM yyyy HH:mm:ss Z", true),
        ("d MMM yyyy HH:mm:ss Z", true),
        ("dd MMM yyyy, HH:mm", false),                   // LinkedIn
        ("MMM d, yyyy, h:mm:ss a", false),               // Google Takeout HTML
        ("MMM d, yyyy, h:mm a", false),
        ("MMM d, yyyy h:mm:ss a", false),
        ("MMM d, yyyy", false),
        ("MMMM d, yyyy", false),
        ("MM/dd/yyyy HH:mm:ss", false),
        ("MM/dd/yyyy HH:mm", false),
        ("MM/dd/yyyy", false),
        ("M/d/yy", false),
        ("dd.MM.yyyy HH:mm:ss", false),
        ("dd.MM.yyyy", false),
        ("yyyyMMdd'T'HHmmss'Z'", true),                 // iCalendar UTC
        ("yyyyMMdd'T'HHmmss", false),
        ("yyyyMMdd", false)
    ]

    public static func parse(_ raw: String?) -> Double? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.allSatisfy({ $0.isNumber || $0 == "." }), let number = Double(s), let ts = fromEpoch(number) {
            return ts
        }
        if let d = isoFull.date(from: s) ?? isoPlain.date(from: s) { return d.timeIntervalSince1970 }
        // Normalise " UTC" / "Z" suffix variations and narrow no-break spaces used by some locales
        s = s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
        for (format, utc) in formats {
            if let d = formatter(format, utc: utc).date(from: s) { return d.timeIntervalSince1970 }
        }
        // Google Takeout: "Jan 3, 2024, 10:15:02 PM PST" → drop the zone abbreviation
        if let r = s.range(of: " [A-Z]{2,5}$", options: .regularExpression) {
            let trimmed = String(s[..<r.lowerBound])
            for (format, utc) in formats {
                if let d = formatter(format, utc: utc).date(from: trimmed) { return d.timeIntervalSince1970 }
            }
        }
        return nil
    }

    /// Date-only key in the device time zone (yyyy-MM-dd).
    public static func dayKey(_ ts: Double) -> String {
        formatter("yyyy-MM-dd", utc: false).string(from: Date(timeIntervalSince1970: ts))
    }

    public static func monthKey(_ ts: Double) -> String {
        formatter("yyyy-MM", utc: false).string(from: Date(timeIntervalSince1970: ts))
    }
}
