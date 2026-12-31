import SwiftData
import SwiftUI

/// Every day with practice or a check-in, newest first.
struct JournalView: View {
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(sort: \DayLog.day, order: .reverse) private var logs: [DayLog]
    @State private var pickedDay = Date.now
    /// The day to show with its "add practice" row unfolded.
    @State private var loggingDay: Date?
    #if os(iOS)
    @State private var opened: OpenedDay?
    #endif

    struct OpenedDay: Hashable, Identifiable {
        let day: Date
        let logging: Bool
        var id: Date { day }
    }

    private func open(_ day: Date, logging: Bool) {
        let day = Calendar.current.startOfDay(for: day)
        loggingDay = logging ? day : nil
        #if os(iOS)
        opened = OpenedDay(day: day, logging: logging)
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
        TwoPane(title: { selection in
            guard case .day(let day) = selection else { return nil }
            return day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        }) {
            list
        } detail: { selection in
            if case .day(let day) = selection {
                DayDetailView(day: day, logging: loggingDay == day)
            } else {
                PanePlaceholder(title: "Choose a day", symbol: "calendar")
            }
        }
        #else
        list
        #endif
    }

    private var list: some View {
        NavigationStack {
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
            .toolbar {
                ToolbarItem(placement: .tavaTrailing) {
                    // Any day can be opened, also one with nothing logged yet: that is how
                    // a check-in or a practice is added for a date.
                    DatePicker("Open a day", selection: $pickedDay, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                        .accessibilityLabel("Open a day")
                }
                ToolbarItem(placement: .tavaTrailing) {
                    DayOpener(label: "Log past practice", symbol: "plus") { open in
                        open(.now, true)
                    } onOpen: { open($0, logging: $1) }
                }
            }
            .background {
                // Opens the picked day the way the platform shows a day.
                DayOpener(trigger: pickedDay) { open($0, logging: $1) }
            }
            .navigationDestination(for: Date.self) { day in
                DayDetailView(day: day)
            }
            #if os(iOS)
            .navigationDestination(item: $opened) { opened in
                DayDetailView(day: opened.day, logging: opened.logging)
            }
            #endif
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
                // The day's mood as a signal strength, one bar per step from rough to great.
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(Mood.range, id: \.self) { level in
                        Rectangle()
                            .fill(level <= mood ? Color.tavaInk : Color.tavaRule)
                            .frame(width: 3, height: CGFloat(level * 3))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Felt \(Mood.title(mood))")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A control in the Journal that opens a day. On the Mac it selects the day in the pane
/// beside the list; on iPhone and iPad the Journal pushes it.
private struct DayOpener: View {
    @Environment(\.paneSelection) private var paneSelection
    var label: String?
    var symbol: String?
    var trigger: Date?
    var action: ((_ open: (Date, Bool) -> Void) -> Void)?
    let onOpen: (Date, Bool) -> Void

    init(label: String, symbol: String, action: @escaping ((Date, Bool) -> Void) -> Void, onOpen: @escaping (Date, Bool) -> Void) {
        self.label = label
        self.symbol = symbol
        self.action = action
        self.onOpen = onOpen
    }

    init(trigger: Date, onOpen: @escaping (Date, Bool) -> Void) {
        self.trigger = trigger
        self.onOpen = onOpen
    }

    var body: some View {
        if let label, let symbol, let action {
            Button(label, systemImage: symbol) { action(open) }
        } else {
            Color.clear
                .onChange(of: trigger) { _, day in
                    if let day { open(day, false) }
                }
        }
    }

    private func open(_ day: Date, _ logging: Bool) {
        onOpen(day, logging)
        paneSelection?.wrappedValue = .day(Calendar.current.startOfDay(for: day))
    }
}

struct DayDetailView: View {
    @Query private var entries: [PracticeEntry]
    @State private var isLogging: Bool

    let day: Date

    /// `logging` opens the day with its "add practice" row already unfolded.
    init(day: Date, logging: Bool = false) {
        self.day = day
        _isLogging = State(initialValue: logging)
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.dateInterval(of: .day, for: day)?.end ?? start
        _entries = Query(
            filter: #Predicate<PracticeEntry> { $0.startedAt >= start && $0.startedAt < end },
            sort: \.startedAt)
    }

    var body: some View {
        let now = Date.now
        PanelList {
            Section {
                CheckInPanel(day: day, ruled: false)
                    .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            Section {
                // One list row holds the day's entries, so an entry can open under itself.
                VStack(alignment: .leading, spacing: 0) {
                    EntryRows(entries: entries, now: now)
                    if !entries.isEmpty { Rule() }
                    if isLogging {
                        LogPracticeFields(day: day) {
                            withAnimation(.snappy) { isLogging = false }
                        }
                    } else {
                        Button("Add practice", systemImage: "plus") {
                            withAnimation(.snappy) { isLogging = true }
                        }
                        .secondaryAction()
                        .padding(.vertical, Metric.medium)
                    }
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
            } header: {
                HStack {
                    Text("Practice")
                    Spacer()
                    Text(Format.duration(entries.reduce(0) { $0 + $1.elapsed(at: now) }))
                }
                .sectionLabel()
            }
        }
        .readableWidth()
        .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .inlineTitle()
    }
}

