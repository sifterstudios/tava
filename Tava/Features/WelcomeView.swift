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
                    Text("A practice journal that shows where your hours go and whether they are working.")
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
                    point(
                        "cloud.sun", "Note the day in two taps",
                        "How you felt and the weather. Insights then shows what your good days have in common.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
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
                .buttonStyle(.glassProminent)

                Button("Start with an empty library") { finish() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                Text("Twelve common exercises you can rename or delete. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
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
