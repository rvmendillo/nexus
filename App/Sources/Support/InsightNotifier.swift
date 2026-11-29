import Foundation
import UserNotifications
import NexusKit

/// Opt-in daily insight: one discovery about you each morning, scheduled locally for the next two weeks.
@MainActor
enum InsightNotifier {
    static let key = "notify.dailyInsight"
    private static let ids = (0..<14).map { "nexus.insight.\($0)" }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Returns the resulting state (false if the user declined notifications).
    static func setEnabled(_ on: Bool, analysis: VaultAnalysis) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard on else {
            UserDefaults.standard.set(false, forKey: key)
            center.removePendingNotificationRequests(withIdentifiers: ids)
            return false
        }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        UserDefaults.standard.set(granted, forKey: key)
        if granted { schedule(analysis) }
        return granted
    }

    /// Re-plans the next 14 mornings (call after the analysis changes).
    static func schedule(_ a: VaultAnalysis) {
        guard isEnabled, !a.insights.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        let calendar = Calendar.current
        let offset = calendar.ordinality(of: .day, in: .year, for: Date()) ?? 0
        for d in 0..<ids.count {
            guard let day = calendar.date(byAdding: .day, value: d + 1, to: Date()) else { continue }
            var when = calendar.dateComponents([.year, .month, .day], from: day)
            when.hour = 9
            when.minute = 7
            let card = a.insights[(offset + d) % a.insights.count]
            let content = UNMutableNotificationContent()
            content.title = card.title
            content.body = "\(card.value). \(card.detail)"
            content.sound = .default
            content.threadIdentifier = "nexus.insight"
            center.add(UNNotificationRequest(identifier: ids[d], content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
