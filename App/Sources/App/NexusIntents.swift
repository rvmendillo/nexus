import AppIntents
import NexusKit

struct AskNexusIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask NEXUS"
    static var description = IntentDescription("Ask NEXUS a question about your life, people, habits or files.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Question")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult {
        ChatLaunchRequest.shared.pending = question
        AppState.shared.selectedTab = .chat
        return .result()
    }
}

struct TodaysInsightIntent: AppIntent {
    static var title: LocalizedStringResource = "Today's NEXUS insight"
    static var description = IntentDescription("Hear a fact NEXUS discovered about you.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AppState.shared.bootstrap()
        let cards = AppState.shared.analysis.insights
        guard !cards.isEmpty else { return .result(dialog: "Import some data into NEXUS first, and I'll have insights for you.") }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let card = cards[day % cards.count]
        return .result(dialog: "\(card.title): \(card.value). \(card.detail)")
    }
}

struct NexusShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskNexusIntent(), phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) about me"], shortTitle: "Ask NEXUS", systemImageName: "sparkles")
        AppShortcut(intent: TodaysInsightIntent(), phrases: ["\(.applicationName) insight", "What does \(.applicationName) know about me"], shortTitle: "Today's insight", systemImageName: "lightbulb.max.fill")
    }
}
