import Foundation

enum ExerciseCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case warmup, rudiments, technique, grooves, fills, independence, reading, repertoire, improvisation, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmup: "Warm-up"
        case .rudiments: "Rudiments"
        case .technique: "Technique"
        case .grooves: "Grooves"
        case .fills: "Fills"
        case .independence: "Independence"
        case .reading: "Reading"
        case .repertoire: "Songs"
        case .improvisation: "Improvisation"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .warmup: "flame"
        case .rudiments: "hand.raised.fingers.spread"
        case .technique: "bolt"
        case .grooves: "waveform"
        case .fills: "sparkles"
        case .independence: "arrow.triangle.branch"
        case .reading: "book"
        case .repertoire: "music.note.list"
        case .improvisation: "wand.and.stars"
        case .other: "circle.grid.2x2"
        }
    }
}

enum WeatherKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case clear, partlyCloudy, cloudy, fog, rain, snow, thunder, wind

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: "Clear"
        case .partlyCloudy: "Partly cloudy"
        case .cloudy: "Cloudy"
        case .fog: "Fog"
        case .rain: "Rain"
        case .snow: "Snow"
        case .thunder: "Thunder"
        case .wind: "Windy"
        }
    }

    var symbol: String {
        switch self {
        case .clear: "sun.max.fill"
        case .partlyCloudy: "cloud.sun.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .thunder: "cloud.bolt.rain.fill"
        case .wind: "wind"
        }
    }
}

enum Mood {
    static let range = 1...5

    static func emoji(_ value: Int) -> String {
        switch value {
        case 1: "😫"
        case 2: "😕"
        case 3: "😐"
        case 4: "🙂"
        default: "🤩"
        }
    }

    static func title(_ value: Int) -> String {
        switch value {
        case 1: "Rough"
        case 2: "Low"
        case 3: "Okay"
        case 4: "Good"
        default: "Great"
        }
    }
}

enum ClickSound: String, CaseIterable, Identifiable, Sendable {
    case wood, click, digital

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wood: "Woodblock"
        case .click: "Click"
        case .digital: "Digital"
        }
    }
}
