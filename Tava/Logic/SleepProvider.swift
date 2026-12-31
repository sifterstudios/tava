import Foundation
import Observation
import SwiftData

#if os(iOS)
import HealthKit
#endif

/// Reads how long the person slept from Health, so sleep can be compared with how practice
/// went without anyone typing it in. Only on iPhone and iPad; the hours sync to the Mac
/// with the rest of the journal.
@Observable
final class SleepProvider {
    private(set) var isLoading = false
    /// The last read found no nights. Health never says whether access was refused, so
    /// this covers both "not allowed" and "nothing tracks my sleep".
    private(set) var foundNothing = false

    #if os(iOS)
    private let store = HKHealthStore()
    #endif

    static var isAvailable: Bool {
        #if os(iOS)
        HKHealthStore.isHealthDataAvailable()
        #else
        false
        #endif
    }

    /// Fills in the nights of the last `days` days. `askFirst` shows the Health permission
    /// sheet if it has not been answered yet.
    func refresh(
        in context: ModelContext, askFirst: Bool = false, days: Int = 90, now: Date = .now,
        calendar: Calendar = .current
    ) async {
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
            var nights: [Date: Double] = [:]
            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                    let hours = Sleep.hours(asleep: asleep, wakeDay: day, calendar: calendar)
                else { continue }
                nights[calendar.startOfDay(for: day)] = hours
            }
            foundNothing = nights.isEmpty
            guard UserDefaults.standard.bool(forKey: "autoSleep") else { return }
            Self.apply(nights, in: context, calendar: calendar)
        } catch {
            foundNothing = true
        }
        #endif
    }

    /// Where Health has a night, it is the truth. Days it knows nothing about keep what the
    /// person entered by hand.
    static func apply(_ nights: [Date: Double], in context: ModelContext, calendar: Calendar = .current) {
        var changed = false
        for (day, hours) in nights {
            let existing = PracticeStore.dayLog(for: day, in: context, calendar: calendar)
            if let value = existing?.sleepHours, abs(value - hours) < 0.02 { continue }
            if let existing {
                existing.sleepHours = hours
            } else {
                let log = DayLog(day: calendar.startOfDay(for: day))
                // A check-in made on another device for this day must win over a log that
                // only holds sleep. The next read adds the sleep to that one.
                log.updatedAt = log.day
                log.sleepHours = hours
                context.insert(log)
            }
            changed = true
        }
        if changed { context.saveJournal() }
    }
}
