import SwiftUI

extension Color {
    /// Tava's second brand colour, used for tempo and anything metronome-related.
    static let tavaViolet = Color("Violet")
}

extension ExerciseCategory {
    /// A fixed colour per category so the same category looks the same in every chart.
    var color: Color {
        switch self {
        case .warmup: .orange
        case .rudiments: .teal
        case .technique: .indigo
        case .grooves: .pink
        case .fills: .yellow
        case .independence: .purple
        case .reading: .brown
        case .repertoire: .blue
        case .improvisation: .mint
        case .other: .gray
        }
    }
}

extension WeatherKind {
    var color: Color {
        switch self {
        case .clear: .orange
        case .partlyCloudy: .yellow
        case .cloudy, .fog, .wind: .gray
        case .rain: .blue
        case .snow: .cyan
        case .thunder: .indigo
        }
    }
}

/// The weather symbol in one colour per kind. The system's multicolour clouds are white
/// and vanish on a light card.
struct WeatherIcon: View {
    let kind: WeatherKind

    var body: some View {
        Image(systemName: kind.symbol)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(kind.color)
            .accessibilityLabel(kind.title)
    }
}

enum Format {
    /// Match the journal row, which rounds to the nearest second before dropping seconds.
    static func entryMinutes(_ seconds: TimeInterval) -> Int {
        Int(seconds.rounded()) / 60
    }

    /// "1h 25m", "25m" or "40s".
    static func duration(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        if whole == 0 { return "0m" }
        if whole < 60 { return "\(whole)s" }
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        if hours == 0 { return "\(minutes)m" }
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }

    /// A running clock: "04:07" or "1:04:07".
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = whole % 60
        if hours > 0 {
            return "\(hours):" + String(format: "%02d:%02d", minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

/// The card used for grouped content outside lists.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }
}

/// Five tappable dots for rating how an exercise went.
struct RatingPicker: View {
    @Binding var rating: Int?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Mood.range, id: \.self) { value in
                Button {
                    rating = rating == value ? nil : value
                } label: {
                    Image(systemName: (rating ?? 0) >= value ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle((rating ?? 0) >= value ? Color.yellow : Color.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(value) of 5")
                .accessibilityAddTraits((rating ?? 0) == value ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
    }
}

/// A tempo control: minus, the number, plus. Holding a button keeps stepping.
struct BPMStepper: View {
    let bpm: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 18) {
            stepButton("minus", by: -1)
            VStack(spacing: 0) {
                Text("\(bpm)")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bpm)))
                    .animation(.snappy, value: bpm)
                Text("BPM")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 130)
            .accessibilityElement(children: .combine)
            stepButton("plus", by: 1)
        }
    }

    private func stepButton(_ symbol: String, by delta: Int) -> some View {
        Button {
            onChange(bpm + delta)
        } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 56, height: 56)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(delta > 0 ? "Faster" : "Slower")
    }
}
