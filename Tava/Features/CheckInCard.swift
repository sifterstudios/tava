import SwiftData
import SwiftUI

/// The daily check-in: one tap for how the day felt, one for the weather, and an optional
/// line of text. Used on Today and on each day in the journal.
struct CheckInCard: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherProvider.self) private var weatherProvider
    @AppStorage("autoWeather") private var autoWeather = false
    @Query private var logs: [DayLog]
    @FocusState private var isNoteFocused: Bool

    let day: Date

    init(day: Date) {
        self.day = day
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.dateInterval(of: .day, for: day)?.end ?? start
        _logs = Query(
            filter: #Predicate<DayLog> { $0.day >= start && $0.day < end },
            sort: PracticeStore.latestFirst)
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
                TextField("A line about the day (optional)", text: Binding(
                    get: { log?.note ?? "" },
                    set: { value in edit { $0.note = value } }
                ), axis: .vertical)
                .lineLimit(1...4)
                .focused($isNoteFocused)
                #if os(iOS)
                .toolbar {
                    if isNoteFocused {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("Done") { isNoteFocused = false }
                        }
                    }
                }
                #endif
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
                if isToday {
                    Button("Use current weather", systemImage: "location") {
                        autoWeather = true
                        Task { await weatherProvider.fillToday(in: context, replaceExisting: true) }
                    }
                    Divider()
                }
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
                            .accessibilityHidden(true)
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
            if isToday, weatherProvider.isLoading {
                ProgressView()
            } else if isToday, autoWeather, let failure = weatherProvider.failure, log?.weather == nil {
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

    private func edit(_ change: (DayLog) -> Void) {
        let log = PracticeStore.dayLogForEditing(day, in: context)
        change(log)
        context.saveJournal()
    }
}
