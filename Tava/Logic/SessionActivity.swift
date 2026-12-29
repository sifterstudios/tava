import ActivityKit
import SwiftData
import SwiftUI
import WidgetKit

/// Keeps the Lock Screen and Dynamic Island in step with the running session.
///
/// The clock on the Lock Screen counts by itself from a start date, so the activity only
/// needs an update when something changes: a new exercise, a pause, a tempo.
enum SessionActivity {
    typealias State = SessionActivityAttributes.ContentState

    private static var lastSent: State?

    /// What the activity should show for a session, or nil when there is none.
    static func state(for session: PracticeSession?, now: Date) -> State? {
        guard let session else { return nil }
        guard let entry = PracticeStore.currentEntry(of: session) else {
            return State(
                exerciseName: "Choose what's next", symbol: "music.note.list", runningSince: nil,
                pausedElapsed: 0, bpm: nil, detail: nil)
        }
        let elapsed = entry.elapsed(at: now)
        return State(
            exerciseName: entry.exerciseName,
            symbol: entry.category.symbol,
            // Whole seconds, so the state only changes when something real does.
            runningSince: entry.isRunning ? entry.resumedAt.map { $0.addingTimeInterval(-entry.accumulated) } : nil,
            pausedElapsed: entry.isRunning ? 0 : elapsed.rounded(.down),
            bpm: entry.bpm,
            detail: nil
        )
    }

    /// Starts, updates or ends the activity so it matches the session.
    static func sync(with session: PracticeSession?, now: Date = .now) async {
        let wanted = state(for: session, now: now)
        let running = Activity<SessionActivityAttributes>.activities

        guard let wanted, let session else {
            lastSent = nil
            for activity in running {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }
        if let activity = running.first {
            guard wanted != lastSent else { return }
            lastSent = wanted
            await activity.update(ActivityContent(state: wanted, staleDate: nil))
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            lastSent = wanted
            _ = try? Activity.request(
                attributes: SessionActivityAttributes(sessionStart: session.startedAt),
                content: ActivityContent(state: wanted, staleDate: nil))
        }
    }
}

/// Follows the session once a second while the app is open, and refreshes the widgets'
/// numbers whenever the app leaves the foreground or a session ends.
struct SessionActivitySync: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(AppModel.self) private var app
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]

    func body(content: Content) -> some View {
        content
            .task {
                while !Task.isCancelled {
                    await SessionActivity.sync(with: PracticeStore.activeSession(in: context))
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            .onChange(of: phase, initial: true) { writeSnapshot() }
            .onChange(of: activeSessions.count) { writeSnapshot() }
            .onChange(of: goalMinutes) { writeSnapshot() }
            .onOpenURL { url in
                if url.host() == "session", !activeSessions.isEmpty {
                    app.isSessionPresented = true
                }
            }
    }

    private func writeSnapshot() {
        let snapshot = WidgetData.snapshot(in: context, goalMinutes: goalMinutes)
        if snapshot.save() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

enum WidgetData {
    /// Today's time and the streak, from the journal.
    static func snapshot(
        in context: ModelContext, goalMinutes: Int, now: Date = .now, calendar: Calendar = .current
    ) -> WidgetSnapshot {
        let entries = (try? context.fetch(FetchDescriptor<PracticeEntry>())) ?? []
        let samples = entries.map { $0.sample(at: now) }
        let today = calendar.startOfDay(for: now)
        let todaySeconds = Stats.secondsByDay(samples, calendar: calendar)[today] ?? 0
        let streak = Stats.currentStreak(
            practicedDays: Stats.practicedDays(samples, calendar: calendar), today: now, calendar: calendar)
        return WidgetSnapshot(day: today, todaySeconds: todaySeconds, goalMinutes: goalMinutes, streak: streak)
    }
}
