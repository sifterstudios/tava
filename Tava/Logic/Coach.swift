import Foundation

/// An exercise reduced to plain values, for the same reason as `EntrySample`.
struct ExerciseInfo: Equatable, Sendable {
    var id: UUID
    var name: String
    var category: ExerciseCategory
    var targetBPM: Int?
    var isFavorite = false
    var isArchived = false
}

extension ExerciseCategory {
    /// The areas a drummer's playing is made of. Warm-up and Other are time, not skills.
    static let skillAreas: [ExerciseCategory] = [
        .rudiments, .technique, .grooves, .fills, .independence, .reading, .repertoire, .improvisation,
    ]
}

/// One spoke of the skill wheel.
struct AreaLevel: Identifiable, Equatable, Sendable {
    var category: ExerciseCategory
    var seconds: TimeInterval
    /// 0 to 1: the time given to this area against an even share of all eight.
    var attention: Double
    /// 0 to 1: how well it went, from ratings, tempo against targets and timing. Nil when
    /// nothing in the area was rated, measured or had a target.
    var quality: Double?
    /// 0 to 1: how far out the spoke reaches.
    var level: Double
    var id: String { category.rawValue }
}

struct SkillWheel: Equatable, Sendable {
    var areas: [AreaLevel]
    var totalSeconds: TimeInterval
    var strongest: ExerciseCategory?
    /// The weakest areas, weakest first. At most three.
    var thinnest: [ExerciseCategory]
}

/// How well one stretch of practice went, from 0 to 100.
struct FormPoint: Equatable, Sendable {
    var start: Date
    var seconds: TimeInterval
    var value: Double
}

enum FactorKind: String, CaseIterable, Sendable {
    case sleep, mood, timeOfDay, rest, weather

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .mood: "Mood"
        case .timeOfDay: "Time of day"
        case .rest: "Days off"
        case .weather: "Weather"
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "bed.double.fill"
        case .mood: "heart"
        case .timeOfDay: "clock"
        case .rest: "calendar"
        case .weather: "cloud.sun.fill"
        }
    }
}

struct FactorGroup: Identifiable, Equatable, Sendable {
    /// Completes "You play best …", for example "after 7 h of sleep or more".
    var label: String
    var form: Double
    var days: Int
    var id: String { label }
}

/// What one circumstance does to how well practice goes.
struct FactorEffect: Identifiable, Equatable, Sendable {
    var kind: FactorKind
    /// Groups with enough days to compare, best first.
    var groups: [FactorGroup]
    /// Days that have both this circumstance and a form value.
    var days: Int
    var id: String { kind.rawValue }

    /// Form points between the best and the worst group.
    var difference: Double {
        guard let best = groups.first, let worst = groups.last, groups.count > 1 else { return 0 }
        return best.form - worst.form
    }

    var canCompare: Bool { groups.count > 1 }
    var isClear: Bool { canCompare && difference >= Coach.clearDifference }
}

/// Turns the journal into advice: what is strong, what is thin and what helps. `Planner` turns it into what to play.
/// Rules a drummer could check by hand, on plain values so they can be tested.
enum Coach {
    /// Days each side of a comparison needs before it is shown.
    static let minimumDays = 4
    /// Form points two groups must differ by before Tava calls it a difference.
    static let clearDifference = 6.0
    /// Under this much practice the wheel would mostly show chance.
    static let minimumWheelSeconds: TimeInterval = 3600

    // MARK: Skill wheel

    static func wheel(_ entries: [EntrySample], exercises: [ExerciseInfo]) -> SkillWheel? {
        let areas = ExerciseCategory.skillAreas
        var seconds: [ExerciseCategory: TimeInterval] = [:]
        var ratingSum: [ExerciseCategory: Double] = [:]
        var ratingWeight: [ExerciseCategory: Double] = [:]
        var timingSum: [ExerciseCategory: Double] = [:]
        var timingWeight: [ExerciseCategory: Double] = [:]
        var bestBPM: [ExerciseCategory: [UUID: Int]] = [:]
        for entry in entries where areas.contains(entry.category) {
            seconds[entry.category, default: 0] += entry.seconds
            let weight = max(entry.seconds, 60)
            if let rating = entry.rating {
                ratingSum[entry.category, default: 0] += Double(rating - 1) / 4 * weight
                ratingWeight[entry.category, default: 0] += weight
            }
            if let timing = entry.timing {
                timingSum[entry.category, default: 0] += Double(timing) / 100 * weight
                timingWeight[entry.category, default: 0] += weight
            }
            if let id = entry.exerciseID, let bpm = entry.bpm {
                bestBPM[entry.category, default: [:]][id] = max(bestBPM[entry.category]?[id] ?? 0, bpm)
            }
        }
        let total = seconds.values.reduce(0, +)
        guard total >= minimumWheelSeconds else { return nil }

        // Keep the tempo with the category recorded at practice time, even after an edit.
        var targets: [UUID: Int] = [:]
        for exercise in exercises { targets[exercise.id] = exercise.targetBPM }

        let levels = areas.map { area -> AreaLevel in
            let time = seconds[area] ?? 0
            let attention = min(1, time / total * Double(areas.count))
            var parts: [Double] = []
            if let weight = ratingWeight[area], weight > 0 { parts.append(ratingSum[area]! / weight) }
            if let weight = timingWeight[area], weight > 0 { parts.append(timingSum[area]! / weight) }
            let shares = (bestBPM[area] ?? [:]).compactMap { id, best -> Double? in
                guard let target = targets[id], target > 0 else { return nil }
                return min(1, Double(best) / Double(target))
            }
            if !shares.isEmpty { parts.append(shares.reduce(0, +) / Double(shares.count)) }
            let quality = parts.isEmpty ? nil : parts.reduce(0, +) / Double(parts.count)
            // Time carries the spoke out; how well it went moves it between half and all of
            // that. An area nobody has rated sits in the middle of that range.
            let level = attention * (0.5 + 0.5 * (quality ?? 0.5))
            return AreaLevel(category: area, seconds: time, attention: attention, quality: quality, level: level)
        }
        let ranked = levels.sorted { ($0.level, $1.category.rawValue) > ($1.level, $0.category.rawValue) }
        return SkillWheel(
            areas: levels,
            totalSeconds: total,
            strongest: ranked.first.flatMap { $0.level > 0 ? $0.category : nil },
            thinnest: ranked.reversed().filter { $0.level < 0.25 }.prefix(3).map(\.category)
        )
    }

    // MARK: Form

    /// A form value for every entry that was rated, measured, or played at a tempo on an
    /// exercise with an earlier tempo to compare with.
    static func form(_ entries: [EntrySample]) -> [FormPoint] {
        var best: [UUID: Int] = [:]
        var points: [FormPoint] = []
        for entry in entries.sorted(by: { $0.start < $1.start }) {
            var parts: [Double] = []
            if let rating = entry.rating {
                parts.append(Double(rating - 1) / 4 * 100)
            }
            if let timing = entry.timing {
                parts.append(Double(timing))
            }
            if let id = entry.exerciseID, let bpm = entry.bpm {
                if let previous = best[id], previous > 0 {
                    // A fifth under the earlier best counts as nothing, the best or above as all.
                    let share = (Double(bpm) / Double(previous) - 0.8) / 0.2
                    parts.append(min(1, max(0, share)) * 100)
                }
                best[id] = max(best[id] ?? 0, bpm)
            }
            guard !parts.isEmpty else { continue }
            points.append(FormPoint(
                start: entry.start, seconds: entry.seconds, value: parts.reduce(0, +) / Double(parts.count)))
        }
        return points
    }

    private static func mean(_ points: [FormPoint]) -> Double {
        let weight = points.reduce(0) { $0 + max($1.seconds, 60) }
        return points.reduce(0) { $0 + $1.value * max($1.seconds, 60) } / weight
    }

    static func formByDay(_ points: [FormPoint], calendar: Calendar) -> [Date: Double] {
        Dictionary(grouping: points) { calendar.startOfDay(for: $0.start) }.mapValues(mean)
    }

    // MARK: Factors

    static func factors(_ entries: [EntrySample], days: [DaySample], calendar: Calendar) -> [FactorEffect] {
        let points = form(entries)
        let dayForm = formByDay(points, calendar: calendar)
        var logs: [Date: DaySample] = [:]
        for day in days {
            logs[calendar.startOfDay(for: day.day)] = day
        }
        let practised = Stats.practicedDays(entries, calendar: calendar)
        let firstDay = practised.min()

        func effect(_ kind: FactorKind, _ label: (Date) -> String?) -> FactorEffect {
            var groups: [String: [Double]] = [:]
            for (day, value) in dayForm {
                if let label = label(day) {
                    groups[label, default: []].append(value)
                }
            }
            return make(kind, groups)
        }

        // Split sleep at the person's own usual night, so both sides have days in them.
        let nights = dayForm.keys.compactMap { logs[$0]?.sleepHours }.sorted()
        let usual = nights.isEmpty ? 7 : (nights[nights.count / 2] * 2).rounded() / 2
        let sleep = effect(.sleep) { day in
            logs[day]?.sleepHours.map {
                $0 >= usual ? "after \(sleepText(usual)) of sleep or more" : "after less than \(sleepText(usual)) of sleep"
            }
        }
        let mood = effect(.mood) { day in
            logs[day]?.mood.map { $0 >= 4 ? "on days you feel good" : "on days you feel okay or worse" }
        }
        let rest = effect(.rest) { day in
            guard day != firstDay else { return nil }
            let before = calendar.startOfDay(for: day.addingTimeInterval(-1))
            return practised.contains(before) ? "the day after practising" : "after a day off"
        }
        let weather = effect(.weather) { day in
            logs[day]?.weather.map {
                $0 == .clear || $0 == .partlyCloudy ? "in fair weather" : "in grey or wet weather"
            }
        }

        // Two sittings on one day can fall in different parts of it.
        var sittings: [String: [Date: [FormPoint]]] = [:]
        for point in points {
            let hour = calendar.component(.hour, from: point.start)
            let part = hour < 12 ? "in the morning" : hour < 17 ? "in the afternoon" : "in the evening"
            sittings[part, default: [:]][calendar.startOfDay(for: point.start), default: []].append(point)
        }
        var timeOfDay = make(.timeOfDay, sittings.mapValues { $0.values.map(mean) })
        timeOfDay.days = dayForm.count

        return [sleep, mood, timeOfDay, rest, weather].sorted {
            if $0.isClear != $1.isClear { return $0.isClear }
            if $0.canCompare != $1.canCompare { return $0.canCompare }
            if $0.difference != $1.difference { return $0.difference > $1.difference }
            return FactorKind.allCases.firstIndex(of: $0.kind)! < FactorKind.allCases.firstIndex(of: $1.kind)!
        }
    }

    private static func make(_ kind: FactorKind, _ groups: [String: [Double]]) -> FactorEffect {
        FactorEffect(
            kind: kind,
            groups: groups
                .filter { $0.value.count >= minimumDays }
                .map { FactorGroup(label: $0.key, form: $0.value.reduce(0, +) / Double($0.value.count), days: $0.value.count) }
                .sorted { ($0.form, $1.label) > ($1.form, $0.label) },
            days: groups.values.reduce(0) { $0 + $1.count }
        )
    }

    /// "7 h" or "7½ h".
    static func sleepText(_ hours: Double) -> String {
        let halves = Int((hours * 2).rounded())
        return halves % 2 == 0 ? "\(halves / 2) h" : "\(halves / 2)½ h"
    }
}

enum Sleep {
    /// Hours asleep in the night that ended on `wakeDay`: from 18:00 the evening before to
    /// 18:00 that day. Overlapping stretches from two sources count once.
    static func hours(asleep: [DateInterval], wakeDay: Date, calendar: Calendar) -> Double? {
        // Adjacent local evenings can be 23 or 25 hours apart.
        guard let end = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: wakeDay),
            let begin = calendar.date(byAdding: .day, value: -1, to: end)
        else { return nil }
        let window = DateInterval(start: begin, end: end)
        var total: TimeInterval = 0
        var covered = begin
        for interval in asleep.sorted(by: { $0.start < $1.start }) {
            guard let part = interval.intersection(with: window) else { continue }
            let from = max(part.start, covered)
            if part.end > from {
                total += part.end.timeIntervalSince(from)
                covered = part.end
            }
        }
        return total > 0 ? total / 3600 : nil
    }
}
