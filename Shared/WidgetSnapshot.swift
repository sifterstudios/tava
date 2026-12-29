import Foundation

/// The few numbers the Home Screen and Lock Screen widgets show. The app writes them to
/// storage shared with the widget extension; the widgets never open the journal itself.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let appGroup = "group.no.sifterstudios.tava"
    private static let key = "widgetSnapshot"

    /// A practice timestamp on the reported day, or the measurement time while running.
    /// Using the entry time instead of midnight avoids rolling back a day on a westward trip.
    var asOf: Date
    var todaySeconds: TimeInterval
    var goalMinutes: Int
    /// Streak counted through the reported day.
    var streak: Int
    /// Nil when stopped, distant future for free practice and manual routines.
    var runningUntil: Date?
    var isRunning: Bool { runningUntil != nil }

    /// The numbers as they stand on `date`. After midnight today's time is zero, and the
    /// streak is kept for one more day, until that day too passes without practice.
    func current(on date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: date)
        // A snapshot taken at the exact start still has yesterday's streak.
        let advancedStreak = isRunning && todaySeconds == 0 && date > asOf ? streak + 1 : streak
        if calendar.isDate(asOf, inSameDayAs: today) {
            guard let runningUntil, date > asOf else { return self }
            let through = min(date, runningUntil)
            return WidgetSnapshot(
                asOf: through, todaySeconds: todaySeconds + through.timeIntervalSince(asOf),
                goalMinutes: goalMinutes, streak: advancedStreak,
                runningUntil: date < runningUntil ? runningUntil : nil)
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        let keepsStreak = yesterday.map { calendar.isDate(asOf, inSameDayAs: $0) } == true
            && (todaySeconds > 0 || isRunning)
        return WidgetSnapshot(
            asOf: today, todaySeconds: 0, goalMinutes: goalMinutes, streak: keepsStreak ? advancedStreak : 0)
    }

    /// Advance a running total without waking the app or requesting a reload each time.
    func timelineDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        guard let midnight = calendar.dateInterval(of: .day, for: now)?.end else { return [now] }
        var dates = [now]
        if let end = current(on: now, calendar: calendar).runningUntil {
            var next = now.addingTimeInterval(300)
            while next < min(end, midnight) {
                dates.append(next)
                next = next.addingTimeInterval(300)
            }
            if end < midnight { dates.append(end) }
        }
        dates.append(midnight)
        return dates
    }

    var progress: Double {
        min(todaySeconds / Double(max(goalMinutes, 1) * 60), 1)
    }

    static func load(from defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns true if the stored numbers changed.
    @discardableResult
    func save(to defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> Bool {
        guard let defaults, Self.load(from: defaults) != self,
              let data = try? JSONEncoder().encode(self) else { return false }
        defaults.set(data, forKey: Self.key)
        return true
    }
}

nonisolated enum SharedFormat {
    /// "1h 25m", "25m" or "0m".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// "04:07" or "1:04:07".
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        let hours = whole / 3600
        let rest = String(format: "%02d:%02d", (whole % 3600) / 60, whole % 60)
        return hours > 0 ? "\(hours):\(rest)" : rest
    }
}
