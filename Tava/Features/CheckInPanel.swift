import SwiftData
import SwiftUI

/// The daily check-in: one tap for how the day felt, the weather and last night's sleep,
/// which fill in by themselves when allowed, and an optional line of text. Used on Today and on each day in the journal.
struct CheckInPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherProvider.self) private var weatherProvider
    @Environment(SleepProvider.self) private var sleepProvider
    @AppStorage("autoWeather") private var autoWeather = false
    @AppStorage("autoSleep") private var autoSleep = false
    @Query private var logs: [DayLog]
    @FocusState private var isNoteFocused: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: Date
    /// False where the panel is the first thing under a bar.
    let ruled: Bool

    init(day: Date, ruled: Bool = true) {
        self.day = day
        self.ruled = ruled
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.dateInterval(of: .day, for: day)?.end ?? start
        _logs = Query(
            filter: #Predicate<DayLog> { $0.day >= start && $0.day < end },
            sort: PracticeStore.latestFirst)
    }

    private var log: DayLog? { logs.first }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Panel(ruled: ruled) {
            VStack(alignment: .leading, spacing: 14) {
                Text(isToday ? "How is today?" : "How was the day?")
                    .sectionLabel()
                moodRow
                Divider()
                weatherRow
                Divider()
                sleepRow
                if sleepProvider.storageFailed {
                    Text("Sleep storage is unavailable. Changes may be lost when Tava closes.")
                        .font(.caption)
                        .foregroundStyle(Color.tavaSecondary)
                }
                Divider()
                TextField("A line about the day (optional)", text: Binding(
                    get: { log?.note ?? "" },
                    set: { value in edit { $0.note = value } }
                ), axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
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
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Metric.tight))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(Mood.range, id: \.self) { value in
                let isSelected = log?.mood == value
                Button {
                    edit { $0.mood = isSelected ? nil : value }
                } label: {
                    VStack(spacing: Metric.small) {
                        // Five steps from rough to great, filled up to the one chosen.
                        Rectangle()
                            .fill((log?.mood ?? 0) >= value ? Color.tavaInk : Color.tavaMark)
                            .frame(height: isSelected ? 10 : 6)
                            .accessibilityHidden(true)
                            .frame(height: 10, alignment: .bottom)
                        Text(Mood.title(value))
                            .font(.system(.caption2, design: .monospaced).weight(isSelected ? .bold : .regular))
                            .foregroundStyle(isSelected ? Color.tavaInk : Color.tavaSecondary)
                    }
                    .padding(.horizontal, 1.5)
                    .frame(maxWidth: .infinity, minHeight: Platform.height(56, mac: 48))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Mood.title(value))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: log?.mood)
        .tavaFeedback(.selection, trigger: log?.mood)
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
                HStack(spacing: Metric.small) {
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
                        .foregroundStyle(Color.tavaMark)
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
                    .foregroundStyle(Color.tavaSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    /// Last night's sleep. Health fills it in; days Health knows nothing about can be set by
    /// hand. It is kept on this device, apart from the synced check-in.
    private var sleepRow: some View {
        HStack {
            Menu {
                if SleepProvider.isAvailable {
                    Button("Read from Health", systemImage: "heart.text.square") {
                        autoSleep = true
                        Task { await sleepProvider.refresh(askFirst: true) }
                    }
                    Divider()
                }
                ForEach(Array(stride(from: 4.0, through: 10.0, by: 0.5)), id: \.self) { hours in
                    Button(Coach.sleepText(hours)) {
                        setSleep(hours)
                    }
                }
                if slept != nil {
                    Divider()
                    Button("Remove sleep", systemImage: "xmark", role: .destructive) {
                        setSleep(nil)
                    }
                }
            } label: {
                HStack(spacing: Metric.small) {
                    Image(systemName: "bed.double.fill")
                        .accessibilityHidden(true)
                    if let hours = slept {
                        Text("Slept \(Format.sleep(hours))")
                            .foregroundStyle(.primary)
                    } else {
                        Text("Add sleep")
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(Color.tavaMark)
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            Spacer()
            if isToday, sleepProvider.isLoading {
                ProgressView()
            } else if isToday, autoSleep, slept == nil, sleepProvider.foundNothing || sleepProvider.failed {
                Text(sleepProvider.failed ? "Couldn't read Health. Pick the hours instead." : "No sleep in Health. Pick the hours instead.")
                    .font(.caption)
                    .foregroundStyle(Color.tavaSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private var slept: Double? { sleepProvider.hours(on: day) }

    private func weatherText(_ weather: WeatherKind) -> String {
        if let temperature = log?.temperatureC {
            return "\(weather.title), \(Format.temperature(temperature))"
        }
        return weather.title
    }

    private func setSleep(_ hours: Double?) {
        sleepProvider.set(hours, on: day)
    }

    private func edit(_ change: (DayLog) -> Void) {
        let log = PracticeStore.dayLogForEditing(day, in: context)
        change(log)
        context.saveJournal()
    }
}
