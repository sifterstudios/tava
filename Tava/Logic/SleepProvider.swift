import Foundation
import Observation

#if os(iOS)
import HealthKit
#endif

/// How long the person slept each night, so sleep can be compared with how practice went.
///
/// On iPhone and iPad the nights are read from Health, with nothing typed in. They are kept
/// in a file on this device only: health data must not be stored in iCloud, so sleep is
/// never part of the synced journal and is left out of device backups.
@Observable
final class SleepProvider {
    private(set) var isLoading = false
    /// The last read from Health worked and held no nights.
    private(set) var foundNothing = false
    /// The last read from Health failed.
    private(set) var failed = false
    /// Hours asleep by the day the night ended on, keyed "2026-12-31".
    private(set) var nights: [String: Double] = [:]

    @ObservationIgnored private let url: URL?
    #if os(iOS)
    @ObservationIgnored private let store = HKHealthStore()
    #endif

    /// The app's own store. With demo data it lives in memory and starts empty.
    static let shared = SleepProvider(
        url: ProcessInfo.processInfo.arguments.contains("-demoData") ? nil : defaultURL)

    static var defaultURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "sleep.json")
    }

    static var isAvailable: Bool {
        #if os(iOS)
        HKHealthStore.isHealthDataAvailable()
        #else
        false
        #endif
    }

    /// `url` nil keeps the nights in memory only.
    init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
            let saved = try? JSONDecoder().decode([String: Double].self, from: data)
        {
            nights = saved
        }
    }

    // MARK: The nights

    static func key(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func hours(on day: Date, calendar: Calendar = .current) -> Double? {
        nights[Self.key(day, calendar: calendar)]
    }

    /// Sets the hours by hand, or removes them with nil.
    func set(_ hours: Double?, on day: Date, calendar: Calendar = .current) {
        nights[Self.key(day, calendar: calendar)] = hours
        save()
    }

    /// Where Health has a night, it is the truth. Days it knows nothing about keep what the
    /// person entered by hand.
    func merge(_ fromHealth: [Date: Double], calendar: Calendar = .current) {
        var changed = false
        for (day, hours) in fromHealth {
            let key = Self.key(day, calendar: calendar)
            if let value = nights[key], abs(value - hours) < 0.02 { continue }
            nights[key] = hours
            changed = true
        }
        if changed { save() }
    }

    /// The days of the journal with each one's night added, plus the nights of days that
    /// have no check-in.
    func samples(merging days: [DaySample], calendar: Calendar = .current) -> [DaySample] {
        var left = nights
        var result = days.map { day in
            var day = day
            day.sleepHours = left.removeValue(forKey: Self.key(day.day, calendar: calendar))
            return day
        }
        for (key, hours) in left {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { continue }
            result.append(DaySample(day: day, sleepHours: hours))
        }
        return result
    }

    private func save() {
        guard var url else { return }
        guard let data = try? JSONEncoder().encode(nights) else { return }
        try? data.write(to: url, options: .atomic)
        // An atomic write replaces the file, so the flag has to be set again each time.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    // MARK: Health

    /// Reads the nights of the last `days` days from Health. `askFirst` shows the Health
    /// permission sheet if it has not been answered yet.
    func refresh(askFirst: Bool = false, days: Int = 90, now: Date = .now, calendar: Calendar = .current) async {
        #if os(iOS)
        guard Self.isAvailable, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let type = HKCategoryType(.sleepAnalysis)
        let today = calendar.startOfDay(for: now)
        guard let from = calendar.date(byAdding: .day, value: -days, to: today) else { return }
        do {
            if askFirst {
                try await store.requestAuthorization(toShare: [], read: [type])
            }
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.categorySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: now))],
                sortDescriptors: [SortDescriptor(\.startDate)])
            let asleepValues = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
            let asleep = try await descriptor.result(for: store)
                .filter { asleepValues.contains($0.value) }
                .map { DateInterval(start: $0.startDate, end: $0.endDate) }
            var found: [Date: Double] = [:]
            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                    let hours = Sleep.hours(asleep: asleep, wakeDay: day, calendar: calendar)
                else { continue }
                found[calendar.startOfDay(for: day)] = hours
            }
            failed = false
            foundNothing = found.isEmpty
            guard UserDefaults.standard.bool(forKey: "autoSleep") else { return }
            merge(found, calendar: calendar)
        } catch {
            failed = true
            foundNothing = false
        }
        #endif
    }
}
