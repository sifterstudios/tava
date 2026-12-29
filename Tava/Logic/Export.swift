import Foundation
import SwiftData

/// Everything in the journal as one JSON document, so the data is never locked in the app.
struct JournalExport: Codable {
    struct ExerciseRow: Codable {
        var id: UUID
        var name: String
        var category: String
        var targetBPM: Int?
        var notes: String
        var isFavorite: Bool
        var isArchived: Bool
    }

    struct EntryRow: Codable {
        var exerciseID: UUID?
        var exercise: String
        var category: String
        var start: Date
        var seconds: Double
        var bpm: Int?
        var rating: Int?
        var note: String
    }

    struct DayRow: Codable {
        var day: Date
        var mood: Int?
        var weather: String?
        var temperatureC: Double?
        var note: String
    }

    var exportedAt: Date
    var exercises: [ExerciseRow]
    var entries: [EntryRow]
    var days: [DayRow]

    init(context: ModelContext, now: Date = .now) throws {
        exportedAt = now
        exercises = try context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)])).map {
            ExerciseRow(
                id: $0.id, name: $0.name, category: $0.categoryRaw, targetBPM: $0.targetBPM,
                notes: $0.notes, isFavorite: $0.isFavorite, isArchived: $0.isArchived)
        }
        entries = try context.fetch(FetchDescriptor<PracticeEntry>(sortBy: [SortDescriptor(\.startedAt)])).map {
            EntryRow(
                exerciseID: $0.exercise?.id, exercise: $0.exerciseName, category: $0.categoryRaw,
                start: $0.startedAt, seconds: $0.elapsed(at: now), bpm: $0.bpm, rating: $0.rating,
                note: $0.note)
        }
        days = try context.fetch(FetchDescriptor<DayLog>(sortBy: [SortDescriptor(\.day)])).map {
            DayRow(
                day: $0.day, mood: $0.mood, weather: $0.weatherRaw, temperatureC: $0.temperatureC,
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
