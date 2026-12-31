import Foundation
import SwiftData

/// Sample data for screenshots and UI tests, used when the app is launched with
/// `-demoData`. It is kept in memory and never touches the real journal.
enum DemoData {
    /// What the sample drummer has been playing, some of it in their own words.
    static let exercises: [(String, ExerciseCategory, Int?)] = [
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

    static func seed(
        into context: ModelContext, sleep nights: SleepProvider? = nil, now: Date = .now, calendar: Calendar = .current
    ) {
        var random = SeededGenerator(seed: 42)
        let exercises = Self.exercises.map { name, category, bpm in
            Exercise(name: name, category: category, targetBPM: bpm)
        }
        exercises.forEach(context.insert)
        exercises[0].isFavorite = true
        exercises[2].isFavorite = true

        // The rest of Tava's exercises are there and not played yet.
        Repertoire.add(to: context)

        let warmUp = PracticeRoutine(name: "Morning warm-up")
        context.insert(warmUp)
        for (index, minutes) in [(0, 5), (2, 10), (4, 15)] {
            PracticeStore.addStep(exercises[index], minutes: minutes, to: warmUp, context: context)
        }

        let today = calendar.startOfDay(for: now)
        let weathers: [WeatherKind] = [.clear, .partlyCloudy, .cloudy, .rain, .snow, .cloudy, .rain, .clear]

        for offset in (0..<75).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weather = weathers[(offset / 2) % weathers.count]
            let mood = min(5, max(1, 3 + Int.random(in: -2...2, using: &random) + (weather == .clear ? 1 : 0)))
            let log = DayLog(day: day)
            log.mood = mood
            log.weather = weather
            log.temperatureC = Double(Int.random(in: -6...9, using: &random))
            // Short nights now and then, and playing that suffers a little for it.
            let sleep = Double(Int.random(in: 11...17, using: &random)) / 2 + Double(Int.random(in: 0...2, using: &random)) / 6
            nights?.set(sleep, on: day, calendar: calendar)
            let rested = sleep >= 7 ? 1 : 0
            context.insert(log)

            // A rest day now and then, never today.
            if offset != 0, Int.random(in: 0..<7, using: &random) == 0 { continue }

            // Mostly after work, some mornings and late evenings.
            let hour = [8, 17, 20, 17, 8, 17][offset % 6]
            let session = PracticeSession(startedAt: day.addingTimeInterval(TimeInterval(hour * 3600)))
            context.insert(session)
            var clock = session.startedAt
            let count = offset == 0 ? 2 : Int.random(in: 2...5, using: &random)
            // Reading was dropped a month ago and free play two weeks ago, as happens.
            let played = exercises.indices.filter { ($0 != 10 || offset > 30) && ($0 != 11 || offset > 16) }
            for index in played.shuffled(using: &random).prefix(count) {
                let exercise = exercises[index]
                let minutes = Int.random(in: 8...35, using: &random) + mood * 3
                let entry = PracticeEntry(
                    exercise: exercise, name: exercise.name, category: exercise.category, startedAt: clock)
                entry.accumulated = TimeInterval(minutes * 60)
                entry.isFinished = true
                if let target = exercise.targetBPM {
                    // Tempo creeps up over the weeks, with good days a little ahead.
                    let progress = Double(75 - offset) / 75
                    let base = Double(target) * (0.62 + 0.36 * progress)
                    entry.bpm = Int(base) + mood * 2 + rested * 5 + Int.random(in: -4...4, using: &random)
                }
                if exercise.category == .rudiments || exercise.category == .grooves {
                    // Tighter over the weeks, looser after a short night.
                    let trend = 48 + 30 * Double(75 - offset) / 75
                    let score = Int(trend) + rested * 8 + Int.random(in: -6...6, using: &random)
                    entry.timingBPM = entry.bpm
                    entry.timingScore = min(98, max(20, score))
                    entry.timingSpreadMs = Double(100 - (entry.timingScore ?? 0)) * 0.4
                    entry.timingOffsetMs = Double(Int.random(in: -12...4, using: &random))
                    entry.timingHits = Int.random(in: 200...900, using: &random)
                    if let pattern = Rudiments.pattern(named: exercise.name) {
                        // A left hand that trails, less so as the weeks go by.
                        let lag = 6 + 12 * Double(offset) / 75
                        let notes = pattern.notes.map { note in
                            NoteResult(
                                note: note.id, hits: 40,
                                offsetMs: (entry.timingOffsetMs ?? 0) + (note.hand == .left ? lag : 0)
                                    + Double(Int.random(in: -3...3, using: &random)))
                        }
                        func hand(_ hand: Hand) -> Double? {
                            let own = zip(pattern.notes, notes).compactMap { $0.hand == hand ? $1.offsetMs : nil }
                            return own.isEmpty ? nil : own.reduce(0, +) / Double(own.count)
                        }
                        entry.noteTiming = NoteTiming(
                            notes: notes, rightMs: hand(.right), leftMs: hand(.left), cycles: 40,
                            // Flams that settle over the weeks.
                            flams: pattern.hasFlams ? FlamReading(
                                played: 80, open: 74, gapMs: 28 + Double(Int.random(in: -3...3, using: &random)),
                                spreadMs: 4 + 9 * Double(offset) / 75, rightGapMs: 27, leftGapMs: 29 + 8 * Double(offset) / 75,
                                graceLevel: 0.4) : nil)
                    }
                }
                entry.rating = min(5, max(1, mood + rested - 1 + Int.random(in: 0...1, using: &random)))
                context.insert(entry)
                entry.session = session
                clock = clock.addingTimeInterval(TimeInterval(minutes * 60))
            }
            session.endedAt = clock
        }
        try? context.save()
    }
}

/// A small deterministic generator, so demo data is the same on every launch.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
