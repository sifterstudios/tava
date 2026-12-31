import Combine
import CoreData
import SwiftData
import SwiftUI

/// Keep the session presenter and deep-link handler outside the welcome.
struct WelcomeOnFirstRun: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.localJournalOnly) private var localOnly
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    @State private var waitingForImport = true

    func body(content: Content) -> some View {
        if hasSeenWelcome || ProcessInfo.processInfo.arguments.contains("-demoData") {
            content
        } else {
            ZStack {
                if waitingForImport {
                    ProgressView("Opening journal…")
                } else {
                    WelcomeView { hasSeenWelcome = true }
                }
            }
            .task {
                guard PracticeStore.isEmpty(context) else {
                    hasSeenWelcome = true
                    return
                }
                // Give an initial iCloud import a chance without blocking offline use.
                if !localOnly {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                }
                checkJournal()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
                .receive(on: RunLoop.main)) { notification in
                let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event,
                    event.type == .import, event.endDate != nil else { return }
                checkJournal()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
                .receive(on: RunLoop.main)) { _ in
                if !PracticeStore.isEmpty(context) { hasSeenWelcome = true }
            }
        }
    }

    private func checkJournal() {
        if PracticeStore.isEmpty(context) {
            waitingForImport = false
        } else {
            hasSeenWelcome = true
        }
    }
}

struct WelcomeView: View {
    @Environment(\.modelContext) private var context
    let finish: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("Welcome to Tava")
                        .font(.largeTitle.bold())
                    Text("A practice coach for drummers. It shows where your hours go, whether they are working, and what to play next.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 32)

                VStack(alignment: .leading, spacing: 22) {
                    point(
                        "timer", "Time what you practise",
                        "Start a session, pick an exercise and play. Tava keeps the time for each one.")
                    point(
                        "metronome", "Follow your tempo",
                        "Use the click, and the tempo you reached is logged. Each exercise gets a chart of its tempo over time.")
                    if Listener.isAvailable {
                        point(
                            "ear", "Let Tava hear your timing",
                            "With the click in headphones, Tava listens to your hits and shows how tightly you sit on it. Nothing is recorded.")
                    }
                    point(
                        "scope", "See your drumming all round",
                        "A wheel shows how strong each area is, from rudiments to reading, and Tava suggests what to play next.")
                    point(
                        "bed.double", "Find what helps",
                        "Sleep, mood, time of day and weather are set against how you played. Most of it fills in by itself.")
                }
            }
            .frame(maxWidth: Self.columnWidth, alignment: .leading)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button {
                    PracticeStore.addWelcomeExercises(to: context)
                    finish()
                } label: {
                    Text("Start with drum exercises")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.raised)

                Button("Start with an empty library") { finish() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: Platform.height(44))
                Text("Twelve common exercises you can rename or delete. The 40 rudiments are in the Library’s Add menu. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: Self.columnWidth)
            .padding(.horizontal, 24)
            .padding(.bottom, Platform.height(8, mac: 28))
            .frame(maxWidth: .infinity)
        }
        #if os(macOS)
        .background(Color.tavaCanvas)
        #endif
    }

    /// A phone fills its width. A window keeps the text and its buttons in one column.
    private static var columnWidth: CGFloat {
        #if os(macOS)
        520
        #else
        .infinity
        #endif
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
