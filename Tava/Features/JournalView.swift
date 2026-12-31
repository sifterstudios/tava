import SwiftData
import SwiftUI

/// Every day with practice or a check-in, newest first.
struct JournalView: View {
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(sort: \DayLog.day, order: .reverse) private var logs: [DayLog]
    @State private var pickedDay = Date.now
    @State private var loggingDay: Date?
    #if os(macOS)
    @State private var selection: PaneID?
    #endif
    @State private var path: [Date] = []

    private func open(_ date: Date, logging: Bool = false) {
        let day = Calendar.current.startOfDay(for: date)
        pickedDay = day
        loggingDay = logging ? day : nil
        #if os(macOS)
        selection = .day(day)
        #else
        // The toolbar and the day links share a single destination.
        path = [day]
        #endif
    }

    private struct DaySummary: Identifiable {
        var day: Date
        var seconds: TimeInterval = 0
        var categories: [ExerciseCategory] = []
        var mood: Int?
        var weather: WeatherKind?
        var id: Date { day }
    }

    private struct Month: Identifiable {
        var start: Date
        var days: [DaySummary]
        var id: Date { start }
    }

    private var months: [Month] {
        let calendar = Calendar.current
        let now = Date.now
        var days: [Date: DaySummary] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.startedAt)
            var summary = days[day] ?? DaySummary(day: day)
            summary.seconds += entry.elapsed(at: now)
            if !summary.categories.contains(entry.category) {
                summary.categories.append(entry.category)
            }
            days[day] = summary
        }
        for log in PracticeStore.latestLogs(logs, calendar: calendar) {
            let day = calendar.startOfDay(for: log.day)
            var summary = days[day] ?? DaySummary(day: day)
            summary.mood = log.mood
            summary.weather = log.weather
            days[day] = summary
        }
        let grouped = Dictionary(grouping: days.values) { summary in
            calendar.dateInterval(of: .month, for: summary.day)?.start ?? summary.day
        }
        return grouped
            .map { Month(start: $0.key, days: $0.value.sorted { $0.day > $1.day }) }
            .sorted { $0.start > $1.start }
    }

    var body: some View {
        #if os(macOS)
        TwoPane(selection: $selection, title: { selection in
            guard case .day(let day) = selection else { return nil }
            return day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        }) {
            list
        } detail: { selection in
            if case .day(let day) = selection {
                DayDetailView(day: day, loggingDay: $loggingDay)
            } else {
                PanePlaceholder(title: "Choose a day", symbol: "calendar")
            }
        }
        #else
        list
        #endif
    }

    private var list: some View {
        NavigationStack(path: $path) {
            let months = months
            Group {
                if months.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing logged yet", systemImage: "calendar")
                    } description: {
                        Text("Days you practise or check in show up here.")
                    } actions: {
                        Button("Log past practice") { open(.now, logging: true) }
                            .buttonStyle(.action)
                    }
                } else {
                    PanelList {
                        ForEach(months) { month in
                            Section {
                                ForEach(month.days) { day in
                                    PaneLink(value: day.day) {
                                        row(day)
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(month.start.formatted(.dateTime.month(.wide).year()))
                                    Spacer()
                                    Text(Format.duration(month.days.reduce(0) { $0 + $1.seconds }))
                                }
                                .sectionLabel()
                                .background(Color.tavaGround)
                            }
                        }
                    }
                    .readableWidth()
                }
            }
            .navigationTitle("Journal")
            #if os(macOS)
            // The date control shows the day that is open, however it was opened.
            .onChange(of: selection) {
                if case .day(let day) = selection { pickedDay = day }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .tavaTrailing) {
                    // Any day can be opened, also one with nothing logged yet: that is how
                    // a check-in or a practice is added for a date.
                    DatePicker("Open a day", selection: Binding(
                        get: { pickedDay },
                        set: { open($0) }), in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .accessibilityLabel("Open a day")
                }
                ToolbarItem(placement: .tavaTrailing) {
                    // A date picker need not send a change for its already-selected date.
                    Button("Open selected day", systemImage: "arrow.right.circle") { open(pickedDay) }
                        .accessibilityValue(pickedDay.formatted(date: .long, time: .omitted))
                }
                ToolbarItem(placement: .tavaTrailing) {
                    Button("Log past practice", systemImage: "plus") { open(.now, logging: true) }
                }
            }
            .navigationDestination(for: Date.self) { day in
                DayDetailView(day: day, loggingDay: $loggingDay)
            }
        }
    }

    private func row(_ day: DaySummary) -> some View {
        HStack(spacing: Metric.medium) {
            VStack(spacing: 0) {
                Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.tavaSecondary)
                Text(day.day.formatted(.dateTime.day()))
                    .font(.system(.title3, design: .monospaced))
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: Metric.tight) {
                Text(day.seconds > 0 ? Format.duration(day.seconds) : "No practice")
                    .font(.body.weight(.medium))
                    .foregroundStyle(day.seconds > 0 ? .primary : .secondary)
                if !day.categories.isEmpty {
                    HStack(spacing: Metric.tight) {
                        ForEach(day.categories.prefix(6)) { category in
                            SkillSymbol(category: category, size: 20)
                                .font(.caption2)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.categories.map(\.title).formatted(.list(type: .and)))
                }
            }
            Spacer(minLength: 0)
            if let weather = day.weather {
                WeatherIcon(kind: weather)
            }
            if let mood = day.mood {
                LevelGlyph(level: mood)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Felt \(Mood.title(mood))")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct DayDetailView: View {
    @Query private var entries: [PracticeEntry]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLogging = false
    private static let practiceID = "practice"
    @Binding private var loggingDay: Date?

    let day: Date

    init(day: Date, loggingDay: Binding<Date?> = .constant(nil)) {
        self.day = day
        _loggingDay = loggingDay
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.dateInterval(of: .day, for: day)?.end ?? start
        _entries = Query(
            filter: #Predicate<PracticeEntry> { $0.startedAt >= start && $0.startedAt < end },
            sort: \.startedAt)
    }

    var body: some View {
        let now = Date.now
        ScrollViewReader { proxy in
            PanelList {
                Section {
                    CheckInPanel(day: day, ruled: false)
                        .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                Section {
                    // List needs a row for each scroll target, including the logging controls.
                    EntryRows(entries: entries, now: now)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
                    VStack(alignment: .leading, spacing: 0) {
                        if !entries.isEmpty { Rule() }
                        if isLogging {
                            LogPracticeFields(day: day) {
                                withAnimation(reduceMotion ? nil : .snappy) { isLogging = false }
                            }
                        } else {
                            Button("Add practice", systemImage: "plus") {
                                withAnimation(reduceMotion ? nil : .snappy) { isLogging = true }
                            }
                            .secondaryAction()
                            .padding(.vertical, Metric.medium)
                        }
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
                    .id(Self.practiceID)
                } header: {
                    HStack {
                        Text("Practice")
                        Spacer()
                        Text(Format.duration(entries.reduce(0) { $0 + $1.elapsed(at: now) }))
                    }
                    .sectionLabel()
                }
            }
            .environment(\.entryScrollProxy, proxy)
            .task(id: isLogging) {
                guard isLogging else { return }
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(250)) }
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .default) {
                    proxy.scrollTo(Self.practiceID, anchor: .bottom)
                }
            }
        }
        .readableWidth()
        // Consume each request once, even when the Mac pane already shows today.
        .onChange(of: loggingDay, initial: true) {
            guard loggingDay == day else { return }
            isLogging = true
            loggingDay = nil
        }
        .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .inlineTitle()
    }
}
