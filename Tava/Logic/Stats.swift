import Foundation

/// A practice entry reduced to plain values, so the statistics can be computed and tested
/// without a database.
struct EntrySample: Equatable, Sendable {
    var start: Date
    var seconds: TimeInterval
    var category: ExerciseCategory
    var exerciseID: UUID?
    var name: String
    var bpm: Int?
    var rating: Int?
    /// Timing score of the take Tava listened to, 0 to 100.
    var timing: Int?
    /// Groups repeated takes of one exercise for tempo comparisons.
    var sessionID: UUID?
}

struct DaySample: Equatable, Sendable {
    var day: Date
    var mood: Int?
    var weather: WeatherKind?
    var sleepHours: Double?
}

struct DayTotal: Identifiable, Equatable, Sendable {
    var day: Date
    var seconds: TimeInterval
    var id: Date { day }
}

struct CategoryTotal: Identifiable, Equatable, Sendable {
    var category: ExerciseCategory
    var seconds: TimeInterval
    var id: String { category.rawValue }
}

struct BPMPoint: Identifiable, Equatable, Sendable {
    var day: Date
    var bpm: Int
    var id: Date { day }
}

enum Stats {
    /// Like the Journal and daily totals, attribute a take to its start day. Stop its
    /// line at midnight and fold any time before the first visible hour into the first
    /// bucket, without moving the rest of the take later in the day.
    static func dayPulse(
        _ samples: [EntrySample], day: Date, calendar: Calendar, buckets: Int = 54, fromHour: Int = 6
    ) -> [Double] {
        guard buckets > 0 else { return [] }
        var values = [Double](repeating: 0, count: buckets)
        guard let interval = calendar.dateInterval(of: .day, for: day),
            (0..<24).contains(fromHour),
            let from = calendar.date(bySettingHour: fromHour, minute: 0, second: 0, of: interval.start),
            from < interval.end
        else { return values }
        let span = interval.end.timeIntervalSince(from)
        let width = span / Double(buckets)
        for sample in samples where sample.start >= interval.start && sample.start < interval.end && sample.seconds > 0 {
            let start = sample.start.timeIntervalSince(from)
            let end = min(span, start + sample.seconds)
            // Step by integer index. With fractional widths, dividing a boundary by
            // the width can round back into the preceding bucket and stall a cursor.
            for index in values.indices {
                let lower = index == 0 ? start : Double(index) * width
                if lower >= end { break }
                let upper = Double(index + 1) * width
                let overlap = min(upper, end) - max(lower, start)
                if overlap > 0 { values[index] = min(1, values[index] + overlap / width) }
            }
        }
        return values
    }

    static func secondsByDay(_ entries: [EntrySample], calendar: Calendar) -> [Date: TimeInterval] {
        var totals: [Date: TimeInterval] = [:]
        for entry in entries {
            totals[calendar.startOfDay(for: entry.start), default: 0] += entry.seconds
        }
        return totals
    }

    /// One total per day from `from` through `through`, with zero for days without practice.
    static func dailyTotals(
        _ entries: [EntrySample], from: Date, through: Date, calendar: Calendar
    ) -> [DayTotal] {
        let totals = secondsByDay(entries, calendar: calendar)
        var result: [DayTotal] = []
        var day = calendar.startOfDay(for: from)
        let last = calendar.startOfDay(for: through)
        while day <= last {
            result.append(DayTotal(day: day, seconds: totals[day] ?? 0))
            guard let next = calendar.dateInterval(of: .day, for: day)?.end else { break }
            day = next
        }
        return result
    }

    /// The seven days of the calendar week that holds `date`, starting on the calendar's
    /// first weekday.
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        // A day can start at 01:00. Don't carry that hour into the other days.
        return (0..<7).compactMap { index in
            guard let day = calendar.date(byAdding: .day, value: index - offset, to: today) else { return nil }
            return calendar.startOfDay(for: day)
        }
    }

    /// Consecutive days with practice, ending today. A day not yet practised does not break
    /// the streak until it is over, so the count ending yesterday still stands.
    static func currentStreak(practicedDays: Set<Date>, today: Date, calendar: Calendar) -> Int {
        // The instant before the local day starts always belongs to the preceding day.
        func previousDay(before start: Date) -> Date {
            calendar.startOfDay(for: start.addingTimeInterval(-1))
        }
        var day = calendar.startOfDay(for: today)
        if !practicedDays.contains(day) {
            day = previousDay(before: day)
        }
        var count = 0
        while practicedDays.contains(day) {
            count += 1
            day = previousDay(before: day)
        }
        return count
    }

    static func longestStreak(practicedDays: Set<Date>, calendar: Calendar) -> Int {
        var best = 0
        var run = 0
        var previous: Date?
        for day in practicedDays.sorted() {
            if let previous, calendar.dateInterval(of: .day, for: previous)?.end == day {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previous = day
        }
        return best
    }

    static func practicedDays(_ entries: [EntrySample], calendar: Calendar) -> Set<Date> {
        Set(entries.filter { $0.seconds > 0 }.map { calendar.startOfDay(for: $0.start) })
    }

    /// Use the same date window as the time and day-count figures in Insights.
    static func streaks(in totals: [DayTotal], calendar: Calendar) -> (current: Int, best: Int) {
        guard let today = totals.last?.day else { return (0, 0) }
        let days = Set(totals.filter { $0.seconds > 0 }.map(\.day))
        return (
            currentStreak(practicedDays: days, today: today, calendar: calendar),
            longestStreak(practicedDays: days, calendar: calendar)
        )
    }

    /// Time per category, largest first.
    static func categoryTotals(_ entries: [EntrySample]) -> [CategoryTotal] {
        var totals: [ExerciseCategory: TimeInterval] = [:]
        for entry in entries {
            totals[entry.category, default: 0] += entry.seconds
        }
        return totals
            .filter { $0.value > 0 }
            .map { CategoryTotal(category: $0.key, seconds: $0.value) }
            .sorted { ($0.seconds, $1.category.rawValue) > ($1.seconds, $0.category.rawValue) }
    }

    /// The best timing score on each day for one exercise, oldest first.
    static func timingSeries(_ entries: [EntrySample], exerciseID: UUID, calendar: Calendar) -> [BPMPoint] {
        var best: [Date: Int] = [:]
        for entry in entries where entry.exerciseID == exerciseID {
            guard let timing = entry.timing else { continue }
            let day = calendar.startOfDay(for: entry.start)
            best[day] = max(best[day] ?? 0, timing)
        }
        return best.map { BPMPoint(day: $0.key, bpm: $0.value) }.sorted { $0.day < $1.day }
    }

    /// The highest tempo reached on each day for one exercise, oldest first.
    static func bpmSeries(_ entries: [EntrySample], exerciseID: UUID, calendar: Calendar) -> [BPMPoint] {
        var best: [Date: Int] = [:]
        for entry in entries where entry.exerciseID == exerciseID {
            guard let bpm = entry.bpm else { continue }
            let day = calendar.startOfDay(for: entry.start)
            best[day] = max(best[day] ?? 0, bpm)
        }
        return best.map { BPMPoint(day: $0.key, bpm: $0.value) }.sorted { $0.day < $1.day }
    }
}
