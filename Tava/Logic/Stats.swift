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
}

struct DaySample: Equatable, Sendable {
    var day: Date
    var mood: Int?
    var weather: WeatherKind?
}

struct DayTotal: Identifiable, Equatable, Sendable {
    var day: Date
    var seconds: TimeInterval
    var id: Date { day }
    var minutes: Double { seconds / 60 }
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

/// How practice went on the days that share one mood or one kind of weather.
struct FactorRow<Key: Hashable & Sendable>: Identifiable, Sendable {
    var key: Key
    var days: Int
    /// Mean practice time over those days, counting days without practice as zero.
    var averageMinutes: Double
    /// Mean exercise rating on those days, if any exercise was rated.
    var averageRating: Double?
    var id: Key { key }
}

enum Stats {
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

    /// Use the same date window as the time and day-count tiles in Insights.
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

    static func moodBreakdown(
        _ entries: [EntrySample], days: [DaySample], calendar: Calendar
    ) -> [FactorRow<Int>] {
        breakdown(entries, days: days, calendar: calendar) { $0.mood }
            .sorted { $0.key < $1.key }
    }

    static func weatherBreakdown(
        _ entries: [EntrySample], days: [DaySample], calendar: Calendar
    ) -> [FactorRow<WeatherKind>] {
        breakdown(entries, days: days, calendar: calendar) { $0.weather }
            .sorted { ($0.averageMinutes, $1.key.rawValue) > ($1.averageMinutes, $0.key.rawValue) }
    }

    private static func breakdown<Key: Hashable & Sendable>(
        _ entries: [EntrySample], days: [DaySample], calendar: Calendar, key: (DaySample) -> Key?
    ) -> [FactorRow<Key>] {
        // A day can have more than one log if two devices created it before syncing.
        var keyByDay: [Date: Key] = [:]
        for day in days {
            if let value = key(day) {
                keyByDay[calendar.startOfDay(for: day.day)] = value
            }
        }
        var seconds: [Date: TimeInterval] = [:]
        var ratings: [Date: [Int]] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.start)
            seconds[day, default: 0] += entry.seconds
            if let rating = entry.rating {
                ratings[day, default: []].append(rating)
            }
        }
        let grouped = Dictionary(grouping: keyByDay.keys) { keyByDay[$0]! }
        return grouped.map { key, dates in
            let minutes = dates.reduce(0) { $0 + (seconds[$1] ?? 0) } / 60
            let rated = dates.flatMap { ratings[$0] ?? [] }
            return FactorRow(
                key: key,
                days: dates.count,
                averageMinutes: minutes / Double(dates.count),
                averageRating: rated.isEmpty ? nil : Double(rated.reduce(0, +)) / Double(rated.count)
            )
        }
    }
}
