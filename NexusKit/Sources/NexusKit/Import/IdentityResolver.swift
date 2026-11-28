import Foundation

/// Works out which imported speaker is the user, so language analysis only uses their own words.
public enum IdentityResolver {
    static let key = "identity.aliases"
    static let manualKey = "identity.manual"

    public static func aliases(in store: VaultStore) -> [String] {
        store.codable([String].self, for: key) ?? []
    }

    public static func isManual(in store: VaultStore) -> Bool { store.string(manualKey) == "1" }

    /// Saves the user's chosen names and re-labels all messages.
    public static func setAliases(_ names: [String], manual: Bool = true, store: VaultStore) throws {
        var seen = Set<String>()
        let cleaned = names.compactMap(TextUtils.clean).filter { seen.insert(TextUtils.personKey($0)).inserted }
        store.setCodable(cleaned, for: key)
        store.set(manual ? "1" : nil, for: manualKey)
        try store.applyIdentity(aliases: cleaned)
        store.bumpDataVersion()
    }

    /// Ranked guesses for "which speaker is you".
    public static func candidates(store: VaultStore) -> [VaultStore.ActorStat] {
        (try? store.actorStats(limit: 25).stats) ?? []
    }

    /// Automatic detection after an import (never overrides a manual choice).
    @discardableResult
    public static func autoResolve(store: VaultStore, hints: [String]) throws -> [String] {
        var names = aliases(in: store)
        if isManual(in: store) {
            try store.applyIdentity(aliases: names)
            return names
        }
        let (stats, totalThreads) = try store.actorStats(limit: 25)
        let hintKeys = Set(hints.map(TextUtils.personKey))
        for h in hints where !names.contains(where: { TextUtils.personKey($0) == TextUtils.personKey(h) }) { names.append(h) }
        // Speakers matching a profile name are certainly the user.
        for s in stats where hintKeys.contains(TextUtils.personKey(s.name)) && !names.contains(s.name) { names.append(s.name) }
        // Otherwise the person present in most threads is the archive owner.
        if let top = stats.first, totalThreads >= 2 {
            let second = stats.dropFirst().first?.threads ?? 0
            let dominant = Double(top.threads) >= max(2, Double(totalThreads) * 0.5) && Double(second) <= Double(top.threads) * 0.75
            if dominant && !names.contains(where: { TextUtils.personKey($0) == TextUtils.personKey(top.name) }) { names.append(top.name) }
        }
        store.setCodable(names, for: key)
        try store.applyIdentity(aliases: names)
        return names
    }
}
