import SwiftData
import SwiftUI

@main
struct TavaApp: App {
    @State private var journal = AppContainer.make()
    @State private var app = AppModel()
    @State private var metronome = Metronome()
    @State private var weather = WeatherProvider()

    var body: some Scene {
        WindowGroup {
            if let journal {
                RootView()
                    #if os(macOS)
                    .frame(minWidth: 780, minHeight: 560)
                    #endif
                    // Set outside RootView so its covers and sheets get them too.
                    .listStyle(.plain)
                    .scrollDismissesKeyboard(.interactively)
                    .modelContainer(journal.store)
                    .environment(\.localJournalOnly, journal.localOnly)
                    .environment(app)
                    .environment(metronome)
                    .environment(weather)
            } else {
                ContentUnavailableView {
                    Label("Couldn’t open your journal", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Check the free space on this device and try again. Don’t delete the app. It may contain unsynced practice.")
                } actions: {
                    Button("Try again") { journal = AppContainer.make() }
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1120, height: 780)
        .windowResizability(.contentMinSize)
        #endif
        .commands { commands }

        #if os(macOS)
        // The standard Settings window, opened with Command-comma.
        Settings {
            if let journal {
                SettingsView()
                    .listStyle(.plain)
                    .modelContainer(journal.store)
                    .environment(\.localJournalOnly, journal.localOnly)
                    .environment(app)
                    .environment(metronome)
                    .environment(weather)
                    .frame(width: 480, height: 560)
            }
        }
        #endif
    }

    /// Menu commands, which also give an iPad with a keyboard its shortcuts.
    @CommandsBuilder
    private var commands: some Commands {
        CommandMenu("Practice") {
            Button(app.isSessionPresented ? "Show Session" : "Start Practice") {
                guard let journal else { return }
                PracticeStore.startSession(in: journal.store.mainContext)
                app.isSessionPresented = true
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])

            Button(metronome.isPlaying ? "Stop Click" : "Start Click") { metronome.toggle() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
        }
        CommandGroup(after: .toolbar) {
            Button("Today") { app.tab = .today }.keyboardShortcut("1")
            Button("Journal") { app.tab = .journal }.keyboardShortcut("2")
            Button("Library") { app.tab = .library }.keyboardShortcut("3")
            Button("Insights") { app.tab = .insights }.keyboardShortcut("4")
        }
    }
}

@Observable
final class AppModel {
    enum Tab: Hashable {
        case today, journal, library, insights
    }

    var tab: Tab = .today
    var isSessionPresented = false

    init() {
        // Lets screenshots and UI tests open on a given tab.
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "journal": tab = .journal
        case "library": tab = .library
        case "insights": tab = .insights
        default: break
        }
    }

    /// Starts timing an exercise, opening a session if none is running, and shows it.
    func practise(_ exercise: Exercise, context: ModelContext) {
        let session = PracticeStore.startSession(in: context)
        PracticeStore.startEntry(for: exercise, in: session, context: context)
        isSessionPresented = true
    }

    /// Starts a routine from its first step and shows the session.
    func practise(_ routine: PracticeRoutine, context: ModelContext) {
        guard PracticeStore.startRoutine(routine, context: context) != nil else { return }
        isSessionPresented = true
    }
}

struct AppContainer {
    let store: ModelContainer
    let localOnly: Bool

    static let models: [any PersistentModel.Type] = [
        Exercise.self, PracticeSession.self, PracticeEntry.self, DayLog.self,
        PracticeRoutine.self, RoutineStep.self,
    ]
    static let schema = Schema(models)

    static func make() -> AppContainer? {
        if ProcessInfo.processInfo.arguments.contains("-demoData") {
            let container = inMemory()
            DemoData.seed(into: container.mainContext)
            return AppContainer(store: container, localOnly: true)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") {
            CloudSchema.initialize()
        }
        #endif
        return open { database in
            try ModelContainer(for: schema, configurations: journalConfiguration(database))
        }
    }

    /// Keep the pre-widget store in Application Support. With the App Groups entitlement,
    /// SwiftData's automatic location would put the journal in the widget container.
    static func journalConfiguration(_ database: ModelConfiguration.CloudKitDatabase) -> ModelConfiguration {
        ModelConfiguration(schema: schema, groupContainer: .none, cloudKitDatabase: database)
    }

    /// Both attempts use the same on-disk store. Never accept real entries into a temporary journal.
    static func open(using makeStore: (ModelConfiguration.CloudKitDatabase) throws -> ModelContainer) -> AppContainer? {
        if let synced = try? makeStore(.automatic) {
            return AppContainer(store: synced, localOnly: false)
        }
        guard let local = try? makeStore(.none) else { return nil }
        return AppContainer(store: local, localOnly: true)
    }

    static func inMemory() -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        // An in-memory store has no file to fail on.
        return try! ModelContainer(for: schema, configurations: configuration)
    }
}

extension EnvironmentValues {
    @Entry var localJournalOnly = false
}
