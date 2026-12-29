import AppIntents
import Observation

/// "Start practice" for Siri, Shortcuts, Spotlight and the Action button.
nonisolated struct StartPracticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Start practice"
    static let description = IntentDescription("Opens Tava and starts a practice session, or returns to the one that is running.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.wantsPractice = true
        return .result()
    }
}

// Not isolated to the main actor: the system looks these types up at run time and does not
// find conformances that are tied to an actor.
nonisolated struct TavaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartPracticeIntent(),
            phrases: [
                "Start practice in \(.applicationName)",
                "Start practising in \(.applicationName)",
                "Practise with \(.applicationName)",
            ],
            shortTitle: "Start practice",
            systemImageName: "play.fill"
        )
    }
}

/// Where an intent leaves its request for the interface to pick up. The intent can run
/// before any view exists, so it cannot start the session itself.
@Observable
final class IntentInbox {
    static let shared = IntentInbox()
    var wantsPractice = false
}
