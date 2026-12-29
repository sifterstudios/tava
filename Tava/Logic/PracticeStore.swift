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
    /// starts from the last one used for this exercise, then its target.
    @discardableResult
    static func startEntry(
        for exercise: Exercise, in session: PracticeSession, context: ModelContext, now: Date = .now
    ) -> PracticeEntry {
        if let current = currentEntry(of: session) {
            finish(current, now: now)
        }
        let entry = PracticeEntry(
            exercise: exercise, name: exercise.name, category: exercise.category, startedAt: now)
        entry.resumedAt = now
        entry.bpm = lastBPM(for: exercise) ?? exercise.targetBPM
        context.insert(entry)
        entry.session = session
        context.saveJournal()
        return entry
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
        entry.resumedAt = now
    }

    static func finish(_ entry: PracticeEntry, now: Date = .now) {
        pause(entry, now: now)
        entry.isFinished = true
    }

    /// Ends the session. Entries shorter than five seconds are dropped as accidental, and a
    /// session left with nothing in it is deleted.
    static func finishSession(_ session: PracticeSession, context: ModelContext, now: Date = .now) {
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

    /// Starts a session that follows a routine, beginning with its first step. Returns nil
    /// if the routine has no steps.
    @discardableResult
    static func startRoutine(
        _ routine: PracticeRoutine, context: ModelContext, now: Date = .now
    ) -> PracticeSession? {
        guard let first = routine.sortedSteps.first, let exercise = first.exercise else { return nil }
        let session = startSession(in: context, now: now)
        session.routine = routine
        session.routinePosition = 0
        let entry = startEntry(for: exercise, in: session, context: context, now: now)
        entry.plannedSeconds = TimeInterval(first.minutes * 60)
        context.saveJournal()
        return session
    }

    static func nextRoutineStep(of session: PracticeSession) -> RoutineStep? {
        guard let steps = session.routine?.sortedSteps else { return nil }
        let next = session.routinePosition + 1
        return next < steps.count ? steps[next] : nil
    }

    /// Moves the session to the routine's next step. Returns nil at the end of the routine.
    @discardableResult
    static func advanceRoutine(
        _ session: PracticeSession, context: ModelContext, now: Date = .now
    ) -> PracticeEntry? {
        guard let step = nextRoutineStep(of: session), let exercise = step.exercise else { return nil }
        session.routinePosition += 1
        let entry = startEntry(for: exercise, in: session, context: context, now: now)
        entry.plannedSeconds = TimeInterval(step.minutes * 60)
        context.saveJournal()
        return entry
    }

    /// Moves on from every step whose planned time is up, for routines set to advance by
    /// themselves. Each step ends at exactly its planned time, however late this is called,
    /// so a phone that slept through a change still splits the time correctly. After the
    /// last step the clock stops. Returns how many steps ended.
    @discardableResult
    static func catchUpRoutine(
        _ session: PracticeSession, context: ModelContext, now: Date = .now
    ) -> Int {
        guard session.routine?.autoAdvance == true else { return 0 }
        var ended = 0
        while let current = currentEntry(of: session), current.isRunning,
            let planned = current.plannedSeconds, current.elapsed(at: now) >= planned
        {
            let boundary = now.addingTimeInterval(planned - current.elapsed(at: now))
            ended += 1
            if advanceRoutine(session, context: context, now: boundary) == nil {
                finish(current, now: boundary)
                context.saveJournal()
                break
            }
        }
        return ended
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
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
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
