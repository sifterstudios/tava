import CoreLocation
import Observation
import SwiftData
import WeatherKit

struct WeatherReading: Equatable, Sendable {
    var kind: WeatherKind
    var temperatureC: Double
}

/// Reads the current weather for where the phone is. Location is only asked for when the
/// person chooses to fill in the weather automatically.
@Observable
final class WeatherProvider {
    enum Failure: Equatable {
        case locationDenied
        case unavailable
    }

    private(set) var isLoading = false
    private(set) var failure: Failure?

    func fillToday(in context: ModelContext, replaceExisting: Bool = false) async {
        let day = Calendar.current.startOfDay(for: .now)
        let previous = PracticeStore.dayLog(for: day, in: context)?.weather
        guard replaceExisting || previous == nil, let reading = await current(),
            UserDefaults.standard.bool(forKey: "autoWeather")
        else { return }
        Self.apply(reading, for: day, replacing: previous, in: context)
    }

    /// A location request may finish after midnight or after the user picked weather by hand.
    static func apply(
        _ reading: WeatherReading, for day: Date, replacing previous: WeatherKind?,
        in context: ModelContext, now: Date = .now, calendar: Calendar = .current
    ) {
        guard calendar.isDate(day, inSameDayAs: now),
            PracticeStore.dayLog(for: day, in: context, calendar: calendar)?.weather == previous
        else { return }
        let log = PracticeStore.dayLogForEditing(day, in: context, calendar: calendar)
        log.weather = reading.kind
        log.temperatureC = reading.temperatureC
        context.saveJournal()
    }

    private func current() async -> WeatherReading? {
        guard !isLoading else { return nil }
        isLoading = true
        failure = nil
        defer { isLoading = false }

        guard let location = await currentLocation() else {
            if failure == nil { failure = .unavailable }
            return nil
        }
        do {
            let weather = try await WeatherService.shared.weather(for: location, including: .current)
            return WeatherReading(
                kind: Self.kind(for: weather.condition),
                temperatureC: weather.temperature.converted(to: .celsius).value
            )
        } catch {
            failure = .unavailable
            return nil
        }
    }

    /// The first location fix, or nil if none arrives within half a minute. Without the
    /// limit a phone that can't find itself would leave the check-in loading forever.
    private func currentLocation() async -> CLLocation? {
        let search = Task { await firstLocation() }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(30))
            search.cancel()
        }
        defer { timeout.cancel() }
        return await search.value
    }

    private func firstLocation() async -> CLLocation? {
        #if os(iOS)
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        #else
        // The Mac has no service sessions; ask through a manager kept alive for the lookup.
        let manager = CLLocationManager()
        manager.requestWhenInUseAuthorization()
        defer { withExtendedLifetime(manager) {} }
        #endif
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location {
                    return location
                }
                if update.authorizationDenied || update.authorizationDeniedGlobally {
                    failure = .locationDenied
                    return nil
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    static func kind(for condition: WeatherCondition) -> WeatherKind {
        switch condition {
        case .clear, .mostlyClear, .hot, .frigid:
            .clear
        case .partlyCloudy, .sunShowers, .sunFlurries:
            .partlyCloudy
        case .cloudy, .mostlyCloudy:
            .cloudy
        case .foggy, .haze, .smoky, .blowingDust:
            .fog
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain, .hail:
            .rain
        case .snow, .heavySnow, .flurries, .sleet, .wintryMix, .blizzard, .blowingSnow:
            .snow
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms,
            .tropicalStorm, .hurricane:
            .thunder
        case .breezy, .windy:
            .wind
        @unknown default:
            .cloudy
        }
    }
}
