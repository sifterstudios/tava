#if os(iOS)
import ActivityKit
#endif
import SwiftData
import SwiftUI
import WidgetKit

/// Keeps the Lock Screen and Dynamic Island in step with the running session.
///
/// The clock on the Lock Screen counts by itself from a start date, so the activity only
/// needs an update when something changes: a new exercise, a pause, a tempo.
final class SessionActivity {
    typealias State = SessionActivityAttributes.ContentState

    nonisolated struct Presentation: Equatable, Sendable {
        let sessionID: UUID
        let state: State
    }

    private var pending: Task<UUID?, Never>?

    static func presentation(for session: PracticeSession?) -> Presentation? {
        guard let session, let state = state(for: session, now: .now) else { return nil }
        return Presentation(sessionID: session.id, state: state)
    }

    /// What the activity should show for a session, or nil when there is none.
    static func state(for session: PracticeSession?, now: Date) -> State? {
        guard let session, session.endedAt == nil else { return nil }
        guard let entry = PracticeStore.currentEntry(of: session) else {
            return State(
                exerciseName: "Choose what's next", symbol: "music.note.list", runningSince: nil,
                pausedElapsed: 0, bpm: nil, detail: nil)
        }
        let elapsed = entry.elapsed(at: now)
        return State(
            // ActivityKit limits the encoded attributes and state to 4 KB.
            exerciseName: String(decoding: entry.exerciseName.utf8.prefix(512), as: UTF8.self),
            symbol: entry.category.symbol,
            runningSince: entry.isRunning ? entry.resumedAt.map { $0.addingTimeInterval(-entry.accumulated) } : nil,
            pausedElapsed: entry.isRunning ? 0 : elapsed.rounded(.down),
            bpm: entry.bpm,
            detail: nil
        )
    }

    nonisolated enum Action: Equatable {
        case start, keep(Int), endAll
    }

    /// Reattach to at most one activity after a relaunch. If this session's activity
    /// disappeared while we were running, respect the user's dismissal.
    nonisolated static func action(
        for sessionID: UUID?, existing: [UUID], presented: UUID?, canStart: Bool
    ) -> Action {
        guard let sessionID else { return .endAll }
        if let index = existing.firstIndex(of: sessionID) { return .keep(index) }
        return canStart && presented != sessionID ? .start : .endAll
    }

    func sync(_ wanted: Presentation?, isActive: Bool) {
        // Serialize updates so a late tempo change can't overwrite a pause or finish.
        let previous = pending
        pending = Task {
            let presented = await previous?.value
            return await Self.apply(wanted, isActive: isActive, presented: presented)
        }
    }

    @concurrent
    private static func apply(_ wanted: Presentation?, isActive: Bool, presented: UUID?) async -> UUID? {
        #if os(iOS)
        let running = Activity<SessionActivityAttributes>.activities
        let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        var presentedSessionID = enabled && wanted != nil ? presented : nil
        let action = Self.action(
            for: enabled ? wanted?.sessionID : nil, existing: running.map { $0.attributes.sessionID },
            presented: presentedSessionID, canStart: isActive)
        for (index, activity) in running.enumerated() {
            if action == .keep(index), let wanted {
                presentedSessionID = wanted.sessionID
                if activity.content.state != wanted.state {
                    await activity.update(ActivityContent(state: wanted.state, staleDate: nil))
                }
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        if action == .start, let wanted {
            let activity = try? Activity.request(
                attributes: SessionActivityAttributes(sessionID: wanted.sessionID),
                content: ActivityContent(state: wanted.state, staleDate: nil))
            if activity != nil { presentedSessionID = wanted.sessionID }
        }
        return presentedSessionID
        #else
        return nil
        #endif
    }
}

/// Observe changes to the exercise, including edits made in the full-screen session.
/// The system advances the timer, so idle sessions need no polling or database fetches.
struct SessionActivitySync: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(AppModel.self) private var app
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]

    @State private var activity = SessionActivity()

    func body(content: Content) -> some View {
        let presentation = SessionActivity.presentation(for: activeSessions.first)
        return content
            .onChange(of: presentation) {
                activity.sync(presentation, isActive: phase == .active)
            }
            .onChange(of: phase, initial: true) {
                activity.sync(presentation, isActive: phase == .active)
                writeSnapshot()
            }
            .onChange(of: presentation?.sessionID) { writeSnapshot() }
            .onChange(of: presentation?.state.runningSince) { writeSnapshot() }
            .onChange(of: goalMinutes) { writeSnapshot() }
            .onReceive(NotificationCenter.default.publisher(for: Platform.dayOrClockChanged)) { _ in
                writeSnapshot()
            }
            .onOpenURL { url in
                if url.scheme == "tava", url.host() == "session", PracticeStore.activeSession(in: context) != nil {
                    app.isSessionPresented = true
                }
            }
    }

    private func writeSnapshot() {
        // A failed fetch shouldn't replace a valid snapshot with an empty day.
        if let snapshot = try? WidgetData.snapshot(in: context, goalMinutes: goalMinutes), snapshot.save() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

enum WidgetData {
    /// Today's time and the streak, from the journal.
    static func snapshot(
        in context: ModelContext, goalMinutes: Int, now: Date = .now, calendar: Calendar = .current
    ) throws -> WidgetSnapshot {
        let entries = try context.fetch(FetchDescriptor<PracticeEntry>())
        let today = calendar.startOfDay(for: now)
        var practicedDays = Set<Date>()
        var seconds: TimeInterval = 0
        var latest = today
        var runningUntil: Date?
        for entry in entries {
            let end = timerEnd(for: entry)
            let elapsed = entry.elapsed(at: min(now, end ?? now))
            guard elapsed > 0 || entry.isRunning else { continue }
            let day = calendar.startOfDay(for: entry.startedAt)
            if elapsed > 0 { practicedDays.insert(day) }
            guard day == today else { continue }
            seconds += elapsed
            latest = max(latest, entry.startedAt)
            if let end, end > now { runningUntil = max(runningUntil ?? end, end) }
        }
        let streak = Stats.currentStreak(practicedDays: practicedDays, today: now, calendar: calendar)
        return WidgetSnapshot(
            asOf: runningUntil == nil ? latest : now, todaySeconds: seconds, goalMinutes: goalMinutes,
            streak: streak, runningUntil: runningUntil)
    }

    /// Match catchUpRoutine without changing the journal while the app is asleep.
    private static func timerEnd(for entry: PracticeEntry) -> Date? {
        guard entry.isRunning, let resumed = entry.resumedAt else { return nil }
        guard let planned = entry.plannedSeconds, let session = entry.session,
            session.advancesAutomatically else { return .distantFuture }
        let boundary = resumed.addingTimeInterval(planned - entry.accumulated)
        guard let ids = session.orderedStepIDs, ids.indices.contains(session.routinePosition),
            let steps = session.routine?.sortedSteps else { return boundary }
        // Follow the original order and skip removed steps, just like nextRoutineStep.
        let remaining = Set(ids.dropFirst(session.routinePosition + 1))
        let minutes = steps.filter { remaining.contains($0.id) }.reduce(0) { $0 + $1.minutes }
        return boundary.addingTimeInterval(TimeInterval(minutes * 60))
    }
}
