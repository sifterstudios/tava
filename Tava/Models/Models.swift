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

    init(startedAt: Date = .now) {
        self.startedAt = startedAt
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

    func sample(at now: Date) -> EntrySample {
        EntrySample(
            start: startedAt,
            seconds: elapsed(at: now),
            category: category,
            exerciseID: exercise?.id,
            name: exerciseName,
            bpm: bpm,
            rating: rating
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
