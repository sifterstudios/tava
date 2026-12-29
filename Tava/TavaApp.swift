import SwiftData
import SwiftUI

@main
struct TavaApp: App {
    private let container = AppContainer.make()
    @State private var app = AppModel()
    @State private var metronome = Metronome()
    @State private var weather = WeatherProvider()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(metronome)
                .environment(weather)
        }
        .modelContainer(container)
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
}

enum AppContainer {
    static let schema = Schema([Exercise.self, PracticeSession.self, PracticeEntry.self, DayLog.self])

    static func make() -> ModelContainer {
        if ProcessInfo.processInfo.arguments.contains("-demoData") {
            let container = inMemory()
            DemoData.seed(into: container.mainContext)
            return container
        }
        // iCloud sync when the person is signed in; the same store works without it.
        if let synced = try? ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .automatic))
        {
            return synced
        }
        if let local = try? ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
        {
            return local
        }
        return inMemory()
    }

    static func inMemory() -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        // An in-memory store has no file to fail on.
        return try! ModelContainer(for: schema, configurations: configuration)
    }
}
