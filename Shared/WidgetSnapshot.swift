import Foundation

/// The few numbers the Home Screen and Lock Screen widgets show. The app writes them to
/// storage shared with the widget extension; the widgets never open the journal itself.
nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let appGroup = "group.no.sifterstudios.tava"
    private static let key = "widgetSnapshot"

    /// Start of the day the numbers are for.
    var day: Date
    var todaySeconds: TimeInterval
    var goalMinutes: Int
    /// Streak counted through `day`.
    var streak: Int

    /// The numbers as they stand on `date`. After midnight today's time is zero, and the
    /// streak is kept for one more day, until that day too passes without practice.
    func current(on date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: date)
        if calendar.isDate(day, inSameDayAs: today) { return self }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        let practisedOnDay = todaySeconds > 0
        let keepsStreak = yesterday.map { calendar.isDate(day, inSameDayAs: $0) } == true && practisedOnDay
        return WidgetSnapshot(day: today, todaySeconds: 0, goalMinutes: goalMinutes, streak: keepsStreak ? streak : 0)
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
        guard Self.load(from: defaults) != self, let data = try? JSONEncoder().encode(self) else { return false }
        defaults?.set(data, forKey: Self.key)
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
