import CoreLocation
import Observation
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

    func current() async -> WeatherReading? {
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

    private func currentLocation() async -> CLLocation? {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        do {
            var updates = 0
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location {
                    return location
                }
                if update.authorizationDenied || update.authorizationDeniedGlobally {
                    failure = .locationDenied
                    return nil
                }
                updates += 1
                // Updates keep coming while the permission prompt is up; give up only
                // after it has been answered and still no location arrives.
                if updates > 30, !update.authorizationRequestInProgress {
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
