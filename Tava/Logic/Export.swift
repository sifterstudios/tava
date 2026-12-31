import Foundation
import SwiftData

/// Everything in the journal as one JSON document, so the data is never locked in the app.
struct JournalExport: Codable {
    struct ExerciseRow: Codable {
        var id: UUID
        var createdAt: Date
        var name: String
        var category: String
        var targetBPM: Int?
        var notes: String
        var isFavorite: Bool
        var isArchived: Bool
    }

    struct SessionRow: Codable {
        var id: UUID
        var startedAt: Date
        var endedAt: Date?
        var routineID: UUID?
        var routinePosition: Int?
        var routineStepIDs: [UUID]?
        var autoAdvance: Bool?
    }

    struct EntryRow: Codable {
        var id: UUID
        var sessionID: UUID?
        var exerciseID: UUID?
        var exercise: String
        var category: String
        var start: Date
        var seconds: Double
        var plannedSeconds: Double?
        var accumulated: Double
        var resumedAt: Date?
        var isFinished: Bool
        var bpm: Int?
        var rating: Int?
        var note: String
        var timingScore: Int?
        var timingOffsetMs: Double?
        var timingSpreadMs: Double?
        var timingHits: Int?
        var timingBPM: Int?
        var timingNotes: NoteTiming?
    }

    struct DayRow: Codable {
        var id: UUID
        var updatedAt: Date
        var day: Date
        var mood: Int?
        var weather: String?
        var temperatureC: Double?
        var note: String
    }

    struct RoutineRow: Codable {
        struct Step: Codable {
            var id: UUID
            var exerciseID: UUID?
            var exercise: String
            var minutes: Int
        }

        var id: UUID
        var name: String
        var createdAt: Date
        var autoAdvance: Bool
        var steps: [Step]
    }

    var exportedAt: Date
    /// Missing in exports made before routines existed.
    var routines: [RoutineRow]?
    var exercises: [ExerciseRow]
    var sessions: [SessionRow]
    var entries: [EntryRow]
    var days: [DayRow]
    /// Hours asleep by the day the night ended on, "2026-12-31". Kept on this device only,
    /// so an export is the one way to carry it elsewhere. Missing in older exports.
    var sleep: [String: Double]?

    /// What the coach asked and was told. Also kept on this device only.
    var coach: [CoachAnswer]?

    init(context: ModelContext, sleep: [String: Double] = [:], coach: [CoachAnswer] = [], now: Date = .now) throws {
        exportedAt = now
        self.coach = coach.isEmpty ? nil : coach
        self.sleep = sleep.isEmpty ? nil : sleep
        exercises = try context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)])).map {
            ExerciseRow(
                id: $0.id, createdAt: $0.createdAt, name: $0.name, category: $0.categoryRaw,
                targetBPM: $0.targetBPM, notes: $0.notes, isFavorite: $0.isFavorite, isArchived: $0.isArchived)
        }
        routines = try context.fetch(FetchDescriptor<PracticeRoutine>(sortBy: [SortDescriptor(\.createdAt)])).map {
            RoutineRow(
                id: $0.id, name: $0.name, createdAt: $0.createdAt, autoAdvance: $0.autoAdvance,
                steps: $0.sortedSteps.map {
                    RoutineRow.Step(
                        id: $0.id, exerciseID: $0.exercise?.id, exercise: $0.exercise?.name ?? "", minutes: $0.minutes)
                })
        }
        sessions = try context.fetch(FetchDescriptor<PracticeSession>(sortBy: [SortDescriptor(\.startedAt)])).map {
            SessionRow(
                id: $0.id, startedAt: $0.startedAt, endedAt: $0.endedAt, routineID: $0.routine?.id,
                routinePosition: $0.orderedStepIDs == nil ? nil : $0.routinePosition,
                routineStepIDs: $0.orderedStepIDs,
                autoAdvance: $0.orderedStepIDs == nil ? nil : $0.advancesAutomatically)
        }
        entries = try context.fetch(FetchDescriptor<PracticeEntry>(sortBy: [SortDescriptor(\.startedAt)])).map {
            EntryRow(
                id: $0.id, sessionID: $0.session?.id, exerciseID: $0.exercise?.id,
                exercise: $0.exerciseName, category: $0.categoryRaw,
                start: $0.startedAt, seconds: $0.elapsed(at: now), plannedSeconds: $0.plannedSeconds,
                accumulated: $0.accumulated, resumedAt: $0.resumedAt, isFinished: $0.isFinished,
                bpm: $0.bpm, rating: $0.rating, note: $0.note,
                timingScore: $0.timingScore, timingOffsetMs: $0.timingOffsetMs,
                timingSpreadMs: $0.timingSpreadMs, timingHits: $0.timingHits,
                timingBPM: $0.timingBPM, timingNotes: $0.noteTiming)
        }
        days = try context.fetch(FetchDescriptor<DayLog>(sortBy: [SortDescriptor(\.day)])).map {
            DayRow(
                id: $0.id, updatedAt: $0.updatedAt, day: $0.day,
                mood: $0.mood, weather: $0.weatherRaw, temperatureC: $0.temperatureC,
                note: $0.note)
        }
    }

    /// Writes the export to a temporary file and returns where it is.
    func write() throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let name = "tava-\(exportedAt.formatted(.iso8601.year().month().day())).json"
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        try encoder.encode(self).write(to: url, options: .atomic)
        return url
    }
}
