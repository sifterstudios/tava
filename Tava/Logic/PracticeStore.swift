import Foundation
import Observation
import SwiftData

/// The rules for running a practice session. Timers are stored as timestamps, so a session
/// keeps counting while the app is in the background and survives the app being closed.
enum PracticeStore {
    // Two devices can start sessions offline. Show the same one that startSession will reuse.
    static var activeSessions: FetchDescriptor<PracticeSession> {
        FetchDescriptor<PracticeSession>(
            predicate: #Predicate { $0.endedAt == nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse), SortDescriptor(\.id)]
        )
    }

    static func activeSession(in context: ModelContext) -> PracticeSession? {
        var descriptor = activeSessions
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    @discardableResult
    static func startSession(in context: ModelContext, now: Date = .now) -> PracticeSession {
        if let active = activeSession(in: context) { return active }
        let session = PracticeSession(startedAt: now)
        context.insert(session)
        return session
    }

    static func currentEntry(of session: PracticeSession) -> PracticeEntry? {
        session.sortedEntries.last { !$0.isFinished }
    }

    /// Starts timing an exercise. Whatever was being timed is finished first. The tempo
    /// starts from the last one used for this exercise, if any. If another
    /// phone controls the timer, leave its entry in place until explicit takeover.
    @discardableResult
    static func startEntry(
        for exercise: Exercise, in session: PracticeSession, context: ModelContext, now: Date = .now
    ) -> PracticeEntry {
        if hasRemoteTimer(session), let current = currentEntry(of: session) { return current }
        catchUpRoutine(session, context: context, now: now)
        session.routine = nil
        session.routineStepIDs = nil
        session.routineRunnerID = nil
        session.routinePosition = 0
        return beginEntry(for: exercise, in: session, context: context, now: now)
    }

    private static func beginEntry(
        for exercise: Exercise, in session: PracticeSession, plannedSeconds: TimeInterval? = nil,
        context: ModelContext, now: Date
    ) -> PracticeEntry {
        if let current = currentEntry(of: session) {
            finish(current, now: now)
        }
        let entry = PracticeEntry(
            exercise: exercise, name: exercise.name, category: exercise.category, startedAt: now)
        entry.resumedAt = now
        entry.plannedSeconds = plannedSeconds
        // A tempo is only logged once it has been played or chosen. The target is a goal,
        // so a first go at an exercise starts without one.
        entry.bpm = lastBPM(for: exercise)
        context.insert(entry)
        entry.session = session
        context.saveJournal()
        return entry
    }

    /// Starts the log of one exercise in a guided session. It carries its planned length and
    /// this device as its keeper, so if the app is closed mid-session the entry ends where
    /// the exercise would have, instead of counting on.
    static func beginGuidedEntry(
        for exercise: Exercise, in session: PracticeSession, seconds: TimeInterval, bpm: Int?,
        context: ModelContext, now: Date = .now
    ) -> PracticeEntry {
        session.routineStepIDs = []
        session.routineRunnerID = runnerID
        let entry = beginEntry(for: exercise, in: session, plannedSeconds: seconds, context: context, now: now)
        entry.bpm = bpm
        context.saveJournal()
        return entry
    }

    /// Where the tempo starts the first time an exercise is played: a fifth under the
    /// target, on a multiple of five, so there is room to work up to it.
    static func startingTempo(target: Int?) -> Int? {
        guard let target else { return nil }
        // Prefer at least 40 BPM, unless that would already reach the goal.
        let minimum = target > 40 ? 40 : Metronome.bpmRange.lowerBound
        return max(minimum, Int((Double(target) * 0.8 / 5).rounded()) * 5)
    }

    static func lastBPM(for exercise: Exercise) -> Int? {
        (exercise.entries ?? [])
            .filter { $0.bpm != nil }
            .max { $0.startedAt < $1.startedAt }?
            .bpm
    }

    static func pause(_ entry: PracticeEntry, now: Date = .now) {
        guard let resumedAt = entry.resumedAt else { return }
        entry.accumulated += max(0, now.timeIntervalSince(resumedAt))
        entry.resumedAt = nil
    }

    static func resume(_ entry: PracticeEntry, now: Date = .now) {
        guard entry.resumedAt == nil, !entry.isFinished else { return }
        if let session = entry.session, hasRemoteTimer(session) { return }
        entry.resumedAt = now
    }

    static func finish(_ entry: PracticeEntry, now: Date = .now) {
        pause(entry, now: now)
        entry.isFinished = true
    }

    /// Ends the session. Entries shorter than five seconds are dropped as accidental, and a
    /// session left with nothing in it is deleted.
    /// Returns true only when this call ended a session worth keeping.
    @discardableResult
    static func finishSession(_ session: PracticeSession, context: ModelContext, now: Date = .now) -> Bool {
        guard session.modelContext != nil, !session.isDeleted,
            session.endedAt == nil, !hasRemoteTimer(session)
        else { return false }
        catchUpRoutine(session, context: context, now: now)
        for entry in session.entries ?? [] {
            finish(entry, now: now)
            if entry.accumulated < 5 {
                context.delete(entry)
            }
        }
        let kept = (session.entries ?? []).filter { $0.accumulated >= 5 }
        if kept.isEmpty {
            context.delete(session)
        } else {
            session.endedAt = now
        }
        context.saveJournal()
        return !kept.isEmpty
    }

    /// Records practice after the fact, as its own finished session.
    @discardableResult
    static func logPast(
        exercise: Exercise, start: Date, minutes: Int, bpm: Int?, rating: Int?, context: ModelContext
    ) -> PracticeEntry {
        let seconds = TimeInterval(minutes * 60)
        let session = PracticeSession(startedAt: start)
        session.endedAt = start.addingTimeInterval(seconds)
        context.insert(session)
        let entry = PracticeEntry(
            exercise: exercise, name: exercise.name, category: exercise.category, startedAt: start)
        entry.accumulated = seconds
        entry.isFinished = true
        entry.bpm = bpm
        entry.rating = rating
        context.insert(entry)
        entry.session = session
        context.saveJournal()
        return entry
    }

    static func delete(_ entry: PracticeEntry, context: ModelContext) {
        let session = entry.session
        context.delete(entry)
        if let session, session.endedAt != nil, (session.entries ?? []).allSatisfy({ $0 === entry }) {
            context.delete(session)
        }
        context.saveJournal()
    }

    // MARK: Routines

    /// Keep the local ID out of backups so restoring to another phone cannot
    /// duplicate the timer owner. If storage is unavailable, use a process-local ID.
    static let runnerID = (try? loadRunnerID(in: .applicationSupportDirectory)) ?? UUID()

    static func loadRunnerID(in directory: URL) throws -> UUID {
        var url = directory.appending(path: "routine-runner-id")
        let id: UUID
        if FileManager.default.fileExists(atPath: url.path),
            let existing = UUID(uuidString: try String(contentsOf: url, encoding: .utf8))
        {
            if try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true {
                return existing
            }
            id = existing
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            id = UUID()
            try id.uuidString.write(to: url, atomically: true, encoding: .utf8)
        }
        // A previous launch may have stopped between writing and setting this flag.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return id
    }

    /// A completed routine has no timer to take over. The session can still be finished.
    static func hasRemoteTimer(_ session: PracticeSession) -> Bool {
        guard let owner = session.routineRunnerID, owner != runnerID else { return false }
        return currentEntry(of: session)?.plannedSeconds != nil
    }

    /// Opening a synced session is passive. A user can explicitly take over after
    /// a reinstall or when moving to another phone. The runner then catches up.
    static func takeOverRoutine(_ session: PracticeSession, context: ModelContext) {
        guard session.endedAt == nil, session.advancesAutomatically,
            currentEntry(of: session)?.plannedSeconds != nil
        else { return }
        session.routineRunnerID = runnerID
        if session.routineStepIDs == nil { session.routineStepIDs = session.orderedStepIDs }
        context.saveJournal()
    }

    @discardableResult
    static func startRoutine(
        _ routine: PracticeRoutine, context: ModelContext, now: Date = .now
    ) -> PracticeSession? {
        let steps = routine.sortedSteps
        guard let first = steps.first, let exercise = first.exercise,
            activeSession(in: context) == nil
        else { return nil }
        let session = PracticeSession(startedAt: now)
        context.insert(session)
        session.routine = routine
        session.routineStepIDs = steps.map(\.id)
        session.routineRunnerID = routine.autoAdvance ? runnerID : nil
        _ = beginEntry(
            for: exercise, in: session, plannedSeconds: TimeInterval(first.minutes * 60),
            context: context, now: now)
        return session
    }

    static func nextRoutineStep(of session: PracticeSession) -> RoutineStep? {
        guard session.endedAt == nil, let ids = session.orderedStepIDs,
            ids.indices.contains(session.routinePosition), let steps = session.routine?.sortedSteps
        else { return nil }
        // A removed exercise or step is skipped without shifting the current position.
        for id in ids.dropFirst(session.routinePosition + 1) {
            if let step = steps.first(where: { $0.id == id }) { return step }
        }
        return nil
    }

    /// Next on the last step stops the clock but leaves the session open.
    @discardableResult
    static func advanceRoutine(
        _ session: PracticeSession, context: ModelContext, now: Date = .now
    ) -> PracticeEntry? {
        guard !hasRemoteTimer(session) else { return nil }
        // If Next beat the timer after wake, honour the elapsed boundaries only once.
        if catchUpRoutine(session, context: context, now: now) > 0 {
            return currentEntry(of: session)
        }
        guard session.endedAt == nil, let current = currentEntry(of: session),
            current.plannedSeconds != nil
        else { return nil }
        return moveOn(from: current, in: session, context: context, now: now)
    }

    private static func moveOn(
        from current: PracticeEntry, in session: PracticeSession, context: ModelContext, now: Date
    ) -> PracticeEntry? {
        guard let step = nextRoutineStep(of: session), let exercise = step.exercise,
            let index = session.routineStepIDs?.firstIndex(of: step.id)
        else {
            finish(current, now: now)
            context.saveJournal()
            return nil
        }
        session.routinePosition = index
        return beginEntry(
            for: exercise, in: session, plannedSeconds: TimeInterval(step.minutes * 60),
            context: context, now: now)
    }

    /// Split at the original deadlines even when the phone slept through several steps.
    /// Timer ticks and explicit actions both respect an existing owner.
    @discardableResult
    static func catchUpRoutine(
        _ session: PracticeSession, context: ModelContext, now: Date = .now, timerID: UUID? = nil
    ) -> Int {
        guard session.endedAt == nil, !hasRemoteTimer(session) else { return 0 }
        if let timerID, timerID != session.routineRunnerID { return 0 }
        // An explicit action upgrades a pre-snapshot session. Its first timer
        // must still be claimed explicitly, never by an observing phone.
        if session.routineStepIDs == nil, session.routine != nil,
            currentEntry(of: session)?.plannedSeconds != nil
        {
            if session.advancesAutomatically { session.routineRunnerID = runnerID }
            session.routineStepIDs = session.orderedStepIDs
            context.saveJournal()
        }
        guard session.routineRunnerID != nil else { return 0 }
        var ended = 0
        while let current = currentEntry(of: session), current.isRunning,
            let planned = current.plannedSeconds, current.elapsed(at: now) >= planned
        {
            let boundary = now.addingTimeInterval(planned - current.elapsed(at: now))
            ended += 1
            if moveOn(from: current, in: session, context: context, now: boundary) == nil { break }
        }
        return ended
    }

    /// Pause the exercise actually in progress, including immediately after wake.
    static func pauseCurrent(in session: PracticeSession, context: ModelContext, now: Date = .now) {
        guard !hasRemoteTimer(session) else { return }
        catchUpRoutine(session, context: context, now: now)
        if let current = currentEntry(of: session) {
            pause(current, now: now)
            context.saveJournal()
        }
    }

    /// Persist the first meaningful keystroke before SwiftUI can dismiss the editor.
    /// A detached, previously saved routine may have been deleted on another phone.
    static func setRoutineName(
        _ name: String, for routine: PracticeRoutine, isDraft: inout Bool, context: ModelContext
    ) {
        if isDraft {
            routine.name = name
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            context.insert(routine)
            isDraft = false
        } else {
            guard routine.modelContext != nil, !routine.isDeleted else { return }
            routine.name = name
        }
        context.saveJournal()
    }

    /// Adds an exercise to the end of a routine.
    @discardableResult
    static func addStep(
        _ exercise: Exercise, minutes: Int = 10, to routine: PracticeRoutine, context: ModelContext
    ) -> RoutineStep {
        let order = ((routine.steps ?? []).map(\.order).max() ?? -1) + 1
        let step = RoutineStep(exercise: exercise, minutes: minutes, order: order)
        context.insert(step)
        step.routine = routine
        context.saveJournal()
        return step
    }

    /// Writes the order of the steps back after a move or delete.
    static func reorder(_ steps: [RoutineStep], context: ModelContext) {
        for (index, step) in steps.enumerated() {
            step.order = index
        }
        context.saveJournal()
    }

    // MARK: Day log

    static var latestFirst: [SortDescriptor<DayLog>] {
        [SortDescriptor(\.updatedAt, order: .reverse), SortDescriptor(\.id)]
    }

    /// Resolve the whole check-in before looking at individual factors. A newer nil clears
    /// that field, and an empty log keeps an earlier check-in from resurfacing after sync.
    static func latestLogs(_ logs: [DayLog], calendar: Calendar) -> [DayLog] {
        var seen = Set<Date>()
        return logs.sorted(using: latestFirst).filter {
            seen.insert(calendar.startOfDay(for: $0.day)).inserted && !$0.isEmpty
        }
    }

    static func dayLog(for date: Date, in context: ModelContext, calendar: Calendar = .current) -> DayLog? {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.dateInterval(of: .day, for: date)?.end else { return nil }
        let descriptor = FetchDescriptor<DayLog>(
            predicate: #Predicate { $0.day >= start && $0.day < end },
            sortBy: latestFirst
        )
        return try? context.fetch(descriptor).first
    }

    /// The most recently edited log for this day, created if needed.
    static func dayLogForEditing(
        _ date: Date, in context: ModelContext, calendar: Calendar = .current
    ) -> DayLog {
        if let existing = dayLog(for: date, in: context, calendar: calendar) {
            existing.updatedAt = .now
            return existing
        }
        let log = DayLog(day: calendar.startOfDay(for: date))
        context.insert(log)
        return log
    }

    /// True when nothing has been added or logged yet.
    static func isEmpty(_ context: ModelContext) -> Bool {
        // A routine can be saved before it has steps, and a running session before
        // it has entries. A failed read isn't evidence of an empty journal either.
        func empty<T: PersistentModel>(_ type: T.Type) -> Bool {
            var descriptor = FetchDescriptor<T>()
            descriptor.fetchLimit = 1
            return (try? context.fetchCount(descriptor)) == 0
        }
        return empty(Exercise.self) && empty(PracticeEntry.self) && empty(DayLog.self)
            && empty(PracticeRoutine.self) && empty(PracticeSession.self) && empty(RoutineStep.self)
    }

    /// An import can land between showing the welcome and choosing the starter set.
    static func addWelcomeExercises(to context: ModelContext) {
        guard isEmpty(context) else { return }
        addStarterExercises(to: context)
    }

    // MARK: Starter library

    static let starterExercises: [(String, ExerciseCategory, Int?)] = [
        ("Single stroke roll", .rudiments, 180),
        ("Double stroke roll", .rudiments, 160),
        ("Paradiddle", .rudiments, 160),
        ("Flam accent", .rudiments, 120),
        ("Stick control, page 5", .technique, 120),
        ("Moeller accents", .technique, 100),
        ("Bass drum doubles", .technique, 110),
        ("16th-note groove", .grooves, 100),
        ("Shuffle", .grooves, 90),
        ("Four-way coordination", .independence, 80),
        ("Sight-reading", .reading, nil),
        ("Free play", .improvisation, nil),
    ]

    static func addStarterExercises(to context: ModelContext) {
        for (name, category, bpm) in starterExercises {
            context.insert(Exercise(name: name, category: category, targetBPM: bpm))
        }
        context.saveJournal()
    }
}

extension ModelContext {
    /// Keep pending edits for a retry, including the timer state when Finish failed.
    func saveJournal() {
        JournalSave.shared.attempt { try save() }
    }
}

@Observable
final class JournalSave {
    static let shared = JournalSave()
    private(set) var failed = false

    func attempt(_ save: () throws -> Void) {
        do {
            try save()
            failed = false
        } catch {
            failed = true
        }
    }
}
