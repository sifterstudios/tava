import Foundation
import SwiftData

// Every stored property has a default or is optional, relationships are optional and
// nothing is marked unique. CloudKit sync requires all three.

@Model
final class Exercise {
    var id: UUID = UUID()
    var name: String = ""
    var categoryRaw: String = ExerciseCategory.other.rawValue
    var targetBPM: Int?
    var notes: String = ""
    var isFavorite: Bool = false
    var isArchived: Bool = false
    var createdAt: Date = Date.now

    @Relationship(deleteRule: .nullify, inverse: \PracticeEntry.exercise)
    var entries: [PracticeEntry]? = []

    /// Deleting an exercise takes it out of the routines that used it.
    @Relationship(deleteRule: .cascade, inverse: \RoutineStep.exercise)
    var routineSteps: [RoutineStep]? = []

    /// The latest takes Tava listened to, newest first. A handful is all the coach reads.
    @MainActor var recentTakes: [Take] {
        (entries ?? []).filter { $0.timingScore != nil && $0.bpm != nil }
            .sorted { $0.startedAt > $1.startedAt }.prefix(6).compactMap(\.take)
    }

    /// What to play next, from those takes.
    @MainActor var advice: Advice? {
        Coach.advice(recentTakes, target: targetBPM, pattern: Rudiments.pattern(named: name))
    }

    init(name: String, category: ExerciseCategory, targetBPM: Int? = nil, notes: String = "") {
        self.name = name
        self.categoryRaw = category.rawValue
        self.targetBPM = targetBPM
        self.notes = notes
    }

    var category: ExerciseCategory {
        get { ExerciseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
}

@Model
final class PracticeSession {
    var id: UUID = UUID()
    var startedAt: Date = Date.now
    /// Nil while the session is in progress.
    var endedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \PracticeEntry.session)
    var entries: [PracticeEntry]? = []

    /// The routine this session is following, if it was started from one.
    var routine: PracticeRoutine?
    /// Keep the original order even when steps are moved or deleted during practice.
    var routineStepIDs: [UUID]?
    /// The installation responsible for automatic changes, shared via CloudKit.
    /// Nil for manual routines, free practice and sessions from older builds.
    var routineRunnerID: UUID?
    /// Index in routineStepIDs, counted from zero.
    var routinePosition: Int = 0

    init(startedAt: Date = .now) {
        self.startedAt = startedAt
    }

    /// Early routine sessions only stored the position and the routine relationship.
    var orderedStepIDs: [UUID]? {
        routineStepIDs ?? routine?.sortedSteps.map(\.id)
    }

    var advancesAutomatically: Bool {
        routineRunnerID != nil || (routineStepIDs == nil && routine?.autoAdvance == true)
    }

    var sortedEntries: [PracticeEntry] {
        (entries ?? []).sorted { $0.startedAt < $1.startedAt }
    }

    func elapsed(at now: Date) -> TimeInterval {
        (entries ?? []).reduce(0) { $0 + $1.elapsed(at: now) }
    }
}

/// One exercise practised for a stretch of time, with the tempo reached.
@Model
final class PracticeEntry {
    var id: UUID = UUID()
    var session: PracticeSession?
    var exercise: Exercise?
    /// Copied from the exercise so history survives a rename or delete.
    var exerciseName: String = ""
    var categoryRaw: String = ExerciseCategory.other.rawValue
    var startedAt: Date = Date.now
    /// Seconds counted before the latest resume.
    var accumulated: TimeInterval = 0
    /// When the timer was last started. Nil while paused or finished.
    var resumedAt: Date?
    var isFinished: Bool = false
    var bpm: Int?
    /// 1 (rough) to 5 (great).
    var rating: Int?
    var note: String = ""
    /// How long a routine planned for this entry. Nil outside routines.
    var plannedSeconds: Double?
    /// The latest take Tava listened to: 0 (loose) to 100 (tight). Nil if none.
    var timingScore: Int?
    /// How far from the click the hits landed on average, in milliseconds. Negative is early.
    var timingOffsetMs: Double?
    /// How much the hits scattered around that average, in milliseconds.
    var timingSpreadMs: Double?
    var timingHits: Int?
    /// The take read against the exercise's notation, note by note, as JSON.
    var timingNotes: Data?

    init(exercise: Exercise?, name: String, category: ExerciseCategory, startedAt: Date = .now) {
        self.exercise = exercise
        self.exerciseName = name
        self.categoryRaw = category.rawValue
        self.startedAt = startedAt
    }

    var category: ExerciseCategory {
        ExerciseCategory(rawValue: categoryRaw) ?? .other
    }

    var isRunning: Bool { resumedAt != nil && !isFinished }

    func elapsed(at now: Date) -> TimeInterval {
        accumulated + (resumedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    /// The stored note-by-note reading of the latest take.
    @MainActor var noteTiming: NoteTiming? {
        get { timingNotes.flatMap { try? JSONDecoder().decode(NoteTiming.self, from: $0) } }
        set { timingNotes = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// The take as the coach reads it. Nil when Tava did not listen to this entry.
    @MainActor var take: Take? {
        guard let timingScore, let bpm else { return nil }
        return Take(start: startedAt, bpm: bpm, score: timingScore, offsetMs: timingOffsetMs, notes: noteTiming)
    }

    func sample(at now: Date) -> EntrySample {
        EntrySample(
            start: startedAt,
            seconds: elapsed(at: now),
            category: category,
            exerciseID: exercise?.id,
            name: exerciseName,
            bpm: bpm,
            rating: rating,
            timing: timingScore,
            sessionID: bpm == nil ? nil : session?.id
        )
    }
}

/// The quick daily check-in: how the day felt and what the weather was.
@Model
final class DayLog {
    var id: UUID = UUID()
    /// Start of the day in the calendar the log was made in.
    var day: Date = Date.now
    /// 1 (rough) to 5 (great).
    var mood: Int?
    var weatherRaw: String?
    var temperatureC: Double?
    var note: String = ""
    var updatedAt: Date = Date.now

    init(day: Date) {
        self.day = day
    }

    var weather: WeatherKind? {
        get { weatherRaw.flatMap(WeatherKind.init(rawValue:)) }
        set { weatherRaw = newValue?.rawValue }
    }

    var isEmpty: Bool { mood == nil && weatherRaw == nil && note.isEmpty }

    var sample: DaySample { DaySample(day: day, mood: mood, weather: weather) }
}

/// A saved list of exercises with planned minutes, practised in order.
@Model
final class PracticeRoutine {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date.now
    /// Move to the next step by itself when the planned time is up.
    var autoAdvance: Bool = true

    @Relationship(deleteRule: .cascade, inverse: \RoutineStep.routine)
    var steps: [RoutineStep]? = []

    @Relationship(deleteRule: .nullify, inverse: \PracticeSession.routine)
    var sessions: [PracticeSession]? = []

    init(name: String = "") {
        self.name = name
    }

    /// Steps in order. A step whose exercise was deleted on another device is skipped.
    var sortedSteps: [RoutineStep] {
        (steps ?? [])
            .filter { $0.exercise != nil }
            .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
    }

    var totalMinutes: Int {
        sortedSteps.reduce(0) { $0 + $1.minutes }
    }
}

@Model
final class RoutineStep {
    var id: UUID = UUID()
    var order: Int = 0
    var minutes: Int = 10
    var routine: PracticeRoutine?
    var exercise: Exercise?

    init(exercise: Exercise, minutes: Int, order: Int) {
        self.exercise = exercise
        self.minutes = minutes
        self.order = order
    }
}
