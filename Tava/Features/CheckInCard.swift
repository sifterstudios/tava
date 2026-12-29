import SwiftData
import SwiftUI

/// The daily check-in: one tap for how the day felt, one for the weather, and an optional
/// line of text. Used on Today and on each day in the journal.
struct CheckInCard: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherProvider.self) private var weatherProvider
    @AppStorage("autoWeather") private var autoWeather = false
    @Query private var logs: [DayLog]
    @State private var note = ""
    @State private var didLoadNote = false

    let day: Date

    init(day: Date) {
        self.day = day
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        _logs = Query(
            filter: #Predicate<DayLog> { $0.day >= start && $0.day < end },
            sort: \.updatedAt, order: .reverse)
    }

    private var log: DayLog? { logs.first }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text(isToday ? "How is today?" : "How was the day?")
                    .font(.headline)
                moodRow
                Divider()
                weatherRow
                Divider()
                TextField("A line about the day (optional)", text: $note, axis: .vertical)
                    .lineLimit(1...4)
                    .onChange(of: note) { _, newValue in saveNote(newValue) }
            }
        }
        .task(id: log?.id) {
            if !didLoadNote || note.isEmpty {
                note = log?.note ?? ""
                didLoadNote = true
            }
        }
        .task {
            if isToday, autoWeather, log?.weather == nil {
                await fillWeather()
            }
        }
    }

    private var moodRow: some View {
        HStack(spacing: 0) {
            ForEach(Mood.range, id: \.self) { value in
                let isSelected = log?.mood == value
                Button {
                    edit { $0.mood = isSelected ? nil : value }
                } label: {
                    VStack(spacing: 4) {
                        Text(Mood.emoji(value))
                            .font(.system(size: 34))
                            .scaleEffect(isSelected ? 1.2 : 1)
                            .saturation(log?.mood == nil || isSelected ? 1 : 0.15)
                            .opacity(log?.mood == nil || isSelected ? 1 : 0.6)
                        Text(Mood.title(value))
                            .font(.caption2.weight(isSelected ? .bold : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Mood.title(value))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.snappy, value: log?.mood)
        .sensoryFeedback(.selection, trigger: log?.mood)
    }

    private var weatherRow: some View {
        HStack {
            Menu {
                Button("Use current weather", systemImage: "location") {
                    autoWeather = true
                    Task { await fillWeather() }
                }
                Divider()
                ForEach(WeatherKind.allCases) { kind in
                    Button(kind.title, systemImage: kind.symbol) {
                        edit {
                            $0.weather = kind
                            $0.temperatureC = nil
                        }
                    }
                }
                if log?.weather != nil {
                    Divider()
                    Button("Remove weather", systemImage: "xmark", role: .destructive) {
                        edit {
                            $0.weather = nil
                            $0.temperatureC = nil
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if let weather = log?.weather {
                        WeatherIcon(kind: weather)
                        Text(weatherText(weather))
                            .foregroundStyle(.primary)
                    } else {
                        Image(systemName: "cloud.sun")
                        Text("Add weather")
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            Spacer()
            if weatherProvider.isLoading {
                ProgressView()
            } else if let failure = weatherProvider.failure, log?.weather == nil {
                Text(failure == .locationDenied ? "Location is off. Pick one instead." : "Couldn't get the weather. Pick one instead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func weatherText(_ weather: WeatherKind) -> String {
        if let temperature = log?.temperatureC {
            return "\(weather.title), \(Format.temperature(temperature))"
        }
        return weather.title
    }

    private func fillWeather() async {
        guard let reading = await weatherProvider.current() else { return }
        edit {
            $0.weather = reading.kind
            $0.temperatureC = reading.temperatureC
        }
    }

    private func saveNote(_ text: String) {
        guard text != (log?.note ?? "") else { return }
        edit { $0.note = text }
    }

    private func edit(_ change: (DayLog) -> Void) {
        let log = PracticeStore.dayLogForEditing(day, in: context)
        change(log)
        if log.isEmpty {
            context.delete(log)
        }
        context.saveJournal()
    }
}
