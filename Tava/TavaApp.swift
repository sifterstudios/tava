import SwiftData
import SwiftUI

@main
struct TavaApp: App {
    @State private var journal = AppContainer.make()
    @State private var app = AppModel()
    @State private var metronome = Metronome()
    @State private var weather = WeatherProvider()
    @State private var sleep = SleepProvider.shared
    @State private var listener = Listener()

    var body: some Scene {
        #if os(macOS)
        // All scenes share one session presenter. A second journal window would
        // also run the same routine timer.
        Window("Tava", id: "journal") { journalView }
            .defaultSize(width: 1360, height: 840)
            .windowResizability(.contentMinSize)
            .commands { commands }

        // A small window of its own, so the click can sit beside a score or a video.
        Window("Metronome", id: "metronome") {
            MetronomeView()
                .tavaStyle()
                .environment(metronome)
                .frame(minWidth: 360, idealWidth: 420, minHeight: 600, idealHeight: 640)
        }
        .defaultSize(width: 420, height: 640)
        // Beside the journal, not on top of the session it is opened from.
        .defaultPosition(.topTrailing)
        .windowResizability(.contentMinSize)
        .keyboardShortcut("m", modifiers: [.command, .shift])
        #else
        WindowGroup { journalView }
            .commands { commands }
        #endif

        #if os(macOS)
        // The standard Settings window, opened with Command-comma.
        Settings {
            if let journal {
                SettingsView()
                    .tavaStyle()
                    .modelContainer(journal.store)
                    .environment(\.localJournalOnly, journal.localOnly)
                    .environment(app)
                    .environment(metronome)
                    .environment(weather)
                    .environment(sleep)
                    .environment(listener)
            } else {
                journalUnavailable.frame(width: 480, height: 440)
            }
        }
        #endif
    }

    @ViewBuilder
    private var journalView: some View {
        if let journal {
            RootView()
                .tavaStyle(sidebar: true)
                .preferredColorScheme(Demo.appearance)
                #if os(macOS)
                // Today's three columns beside the sidebar need this much. Narrower, and
                // the outer columns slide under the sidebar and past the window's edge.
                .frame(minWidth: 1280, minHeight: 700)
                #else
                // Set outside RootView so the session cover gets them too. On the Mac
                // this would also flatten the sidebar, so each tab sets it for itself.
                .listStyle(.plain)
                #endif
                .scrollDismissesKeyboard(.interactively)
                .modelContainer(journal.store)
                .environment(\.localJournalOnly, journal.localOnly)
                .environment(app)
                .environment(metronome)
                .environment(weather)
                .environment(sleep)
                .environment(listener)
        } else {
            journalUnavailable
        }
    }

    private var journalUnavailable: some View {
        ContentUnavailableView {
            Label("Couldn’t open your journal", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Check the free space on this device and try again. Don’t delete the app. It may contain unsynced practice.")
        } actions: {
            Button("Try again") { journal = AppContainer.make() }
        }
    }

    private var commands: some Commands {
        PracticeCommands(journal: journal, app: app, metronome: metronome)
    }
}

extension FocusedValues {
    /// Nil until the journal is open and the welcome screen is out of the way.
    @Entry var hasActiveSession: Bool?
}

/// Menu commands, which also give an iPad with a keyboard its shortcuts.
private struct PracticeCommands: Commands {
    let journal: AppContainer?
    let app: AppModel
    let metronome: Metronome
    @FocusedValue(\.hasActiveSession) private var hasActiveSession

    var body: some Commands {
        CommandMenu("Practice") {
            Button(hasActiveSession == true ? "Show Session" : "Start Practice") {
                guard let journal, hasActiveSession != nil else { return }
                app.showPractice(in: journal.store.mainContext)
            }
            .disabled(hasActiveSession == nil)
            #if os(iOS)
            .disabled(app.isSessionPresented)
            #endif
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

    /// The session Tava leads, the plan for it, and what the coach was told.
    let guide: GuidedSession
    let memory: CoachMemory
    let day = DayPlan()

    var tab: Tab = Demo.openExercise == nil ? .today : .library
    #if os(macOS)
    /// A past day opened from Today's pulse plot, shown over the desk.
    var shownDay: Date?
    var isSessionDeskVisible: Bool { tab == .today && shownDay == nil }
    #else
    var isSessionPresented = false
    #endif

    init() {
        // Sample journals leave no trace in the real coach's notes.
        let defaults = Demo.isOn ? Demo.freshDefaults() : .standard
        guide = GuidedSession(defaults: defaults)
        memory = CoachMemory(defaults: defaults)
        // Lets screenshots and UI tests open on a given tab.
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "journal": tab = .journal
        case "library": tab = .library
        case "insights": tab = .insights
        default: break
        }
    }

    /// A day opened from the pulse plot can cover the desk even when Today is selected.
    func showSession() {
        #if os(macOS)
        shownDay = nil
        tab = .today
        #else
        isSessionPresented = true
        #endif
    }

    /// Opening a session, including one timed elsewhere, never changes its timer.
    func showPractice(in context: ModelContext) {
        PracticeStore.startSession(in: context)
        showSession()
    }

    /// Starts timing an exercise, opening a session if none is running, and shows it.
    /// A guided session gives way: what it logged stays, and the session goes on by hand.
    func practise(_ exercise: Exercise, context: ModelContext) {
        guide.leave()
        let session = PracticeStore.startSession(in: context)
        PracticeStore.startEntry(for: exercise, in: session, context: context)
        showSession()
    }

    /// Plays a planned session through, exercise by exercise.
    func play(_ plan: SessionPlan, context: ModelContext, metronome: Metronome, listener: Listener) {
        guard guide.start(plan, context: context, metronome: metronome, listener: listener, memory: memory) != nil else { return }
        showSession()
    }

    /// Starts a routine and shows the session. One that moves on by itself is led by Tava;
    /// the others wait for Next on every step.
    func practise(_ routine: PracticeRoutine, context: ModelContext, metronome: Metronome, listener: Listener) {
        if routine.autoAdvance {
            return play(DayPlan.plan(for: routine, answers: memory.answers), context: context, metronome: metronome, listener: listener)
        }
        guard PracticeStore.startRoutine(routine, context: context) != nil else { return }
        showSession()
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
        if Demo.isOn {
            let container = inMemory()
            DemoData.seed(into: container.mainContext, sleep: .shared)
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
        let container = try! ModelContainer(for: schema, configurations: configuration)
        // Nothing to save to, and the autosave timer can fire after a test let the store go.
        container.mainContext.autosaveEnabled = false
        return container
    }
}

extension EnvironmentValues {
    @Entry var localJournalOnly = false
}
