import SwiftData
import SwiftUI

/// Every day with practice or a check-in, newest first.
struct JournalView: View {
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(sort: \DayLog.day, order: .reverse) private var logs: [DayLog]
    @State private var isLogging = false

    @State private var isChoosingDay = false
    @State private var selectedDay = Date.now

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
                DayDetailView(day: day)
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
                        Button("Log past practice") { isLogging = true }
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
                    Button("Check in for a date", systemImage: "calendar.badge.plus") {
                        selectedDay = .now
                        isChoosingDay = true
                    }
                }
                ToolbarItem(placement: .tavaTrailing) {
                    Button("Log past practice", systemImage: "plus") { isLogging = true }
                }
            }
            .sheet(isPresented: $isLogging) {
                LogPastSheet(day: .now)
            }
            .sheet(isPresented: $isChoosingDay) {
                NavigationStack {
                    ScrollView {
                        #if os(macOS)
                        // A Mac's date field is the compact one; the month grid is tiny here.
                        DatePicker("Day", selection: $selectedDay, in: ...Date.now, displayedComponents: .date)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, Metric.medium)
                        #else
                        DatePicker("Day", selection: $selectedDay, in: ...Date.now, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                        #endif
                        CheckInPanel(day: selectedDay, ruled: false)
                            .id(Calendar.current.startOfDay(for: selectedDay))
                    }
                    .padding(.horizontal)
                    .macSheetSize(height: 330)
                    .navigationTitle("Check in")
                    .inlineTitle()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isChoosingDay = false }
                        }
                    }
                    .safeAreaInset(edge: .top) { SaveWarning() }
                }
            }
            .navigationDestination(for: Date.self) { day in
                DayDetailView(day: day)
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

struct DayDetailView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [PracticeEntry]
    @State private var editing: PracticeEntry?
    @State private var isLogging = false

    let day: Date

    init(day: Date) {
        self.day = day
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
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button {
                        editing = entry
                    } label: {
                        EntryRow(entry: entry, now: now, isLast: index == entries.count - 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(!entry.isFinished)
                    // The row draws its own rule, in line with its text.
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Metric.rowInset, bottom: 0, trailing: Metric.rowInset))
                    .swipeActions {
                        if entry.isFinished {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                PracticeStore.delete(entry, context: context)
                            }
                        }
                    }
                }
                Button("Add practice", systemImage: "plus") { isLogging = true }
                    .secondaryAction()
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
        .sheet(item: $editing) { entry in
            EntryEditor(entry: entry)
        }
        .sheet(isPresented: $isLogging) {
            LogPastSheet(day: day)
        }
    }
}

/// Changes a finished entry: how long, the tempo, the rating and a note.
struct EntryEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Int
    @State private var hasTempo: Bool
    @State private var bpm: Int
    @State private var rating: Int?
    @State private var note: String

    let entry: PracticeEntry
    private let originalMinutes: Int

    init(entry: PracticeEntry) {
        self.entry = entry
        originalMinutes = Format.entryMinutes(entry.accumulated)
        _minutes = State(initialValue: originalMinutes)
        _hasTempo = State(initialValue: entry.bpm != nil)
        _bpm = State(initialValue: entry.bpm ?? PracticeStore.startingTempo(target: entry.exercise?.targetBPM) ?? 100)
        _rating = State(initialValue: entry.rating)
        _note = State(initialValue: entry.note)
    }

    var body: some View {
        NavigationStack {
            EditorForm {
                Section {
                    LabeledContent("Exercise", value: entry.exerciseName)
                    LabeledContent("When", value: entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                    // Zero on the stepper represents the original sub-minute duration.
                    Stepper(value: $minutes, in: min(1, originalMinutes)...600) {
                        let seconds = minutes == originalMinutes ? entry.accumulated : TimeInterval(minutes * 60)
                        LabeledContent("Time", value: Format.duration(seconds))
                    }
                }
                TempoSection(hasTempo: $hasTempo, bpm: $bpm)
                if let score = entry.timingScore, let spread = entry.timingSpreadMs {
                    Section {
                        LabeledContent("Tightness", value: "\(score) of 100")
                        LabeledContent("Scatter", value: "±\(Int(spread.rounded())) ms")
                        if let offset = entry.timingOffsetMs {
                            LabeledContent("Against the click", value: Timing.offsetText(offset))
                        }
                    } header: {
                        Text("Timing")
                            .formHeading()
                    } footer: {
                        Text("Measured by listening to \(entry.timingHits ?? 0) hits against the click.")
                            .font(.footnote)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                }
                TitledSection("How did it go?") {
                    RatingPicker(rating: $rating)
                        .frame(maxWidth: .infinity)
                }
                TitledSection("Note") {
                    // The hint is a prompt, not the field's label: a Mac form shows labels beside the field.
                    TextField("Note", text: $note, prompt: Text("What worked, what to fix next time"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(2...6)
                }
                Section {
                    Button("Delete entry", role: .destructive) {
                        PracticeStore.delete(entry, context: context)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit practice")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
    }

    private func save() {
        // Leave the exact time alone unless the minutes were changed.
        if minutes > 0, minutes != originalMinutes {
            entry.accumulated = TimeInterval(minutes * 60)
        }
        entry.bpm = hasTempo ? bpm : nil
        entry.rating = rating
        entry.note = note
        context.saveJournal()
        dismiss()
    }
}

struct TempoSection: View {
    @Binding var hasTempo: Bool
    @Binding var bpm: Int

    var body: some View {
        Section {
            Toggle("Tempo", isOn: $hasTempo.animation())
            if hasTempo {
                Stepper(value: $bpm, in: Metronome.bpmRange) {
                    Text("\(bpm) BPM")
                        .monospacedDigit()
                }
            }
        }
    }
}

/// Logs practice after the fact, for sessions done away from the phone.
struct LogPastSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @State private var exercise: Exercise?
    @State private var start: Date
    @State private var minutes = 20
    @State private var hasTempo = false
    @State private var bpm = 100
    @State private var rating: Int?
    @State private var isCreating = false

    init(day: Date) {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) {
            _start = State(initialValue: .now)
        } else {
            _start = State(initialValue: calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? day)
        }
    }

    var body: some View {
        NavigationStack {
            EditorForm {
                Section {
                    if exercises.isEmpty {
                        Button("New exercise", systemImage: "plus") { isCreating = true }
                    } else {
                        Picker("Exercise", selection: $exercise) {
                            Text("Choose").tag(Exercise?.none)
                            ForEach(exercises) { exercise in
                                Text(exercise.name).tag(Exercise?.some(exercise))
                            }
                        }
                    }
                    DatePicker("When", selection: $start, in: ...Date.now)
                    StepperField(
                        title: "Time", text: Format.duration(TimeInterval(minutes * 60)),
                        value: $minutes, range: 1...600, step: 5)
                }
                TempoSection(hasTempo: $hasTempo, bpm: $bpm)
                TitledSection("How did it go?") {
                    RatingPicker(rating: $rating)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Log practice")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(exercise == nil)
                }
            }
            .sheet(isPresented: $isCreating) {
                ExerciseEditor(exercise: nil) { exercise = $0 }
            }
            .onChange(of: exercise) { _, newValue in
                guard let exercise = newValue else { return }
                bpm = PracticeStore.lastBPM(for: exercise)
                    ?? PracticeStore.startingTempo(target: exercise.targetBPM) ?? 100
            }
        }
    }

    private func save() {
        guard let exercise else { return }
        PracticeStore.logPast(
            exercise: exercise, start: start, minutes: minutes, bpm: hasTempo ? bpm : nil,
            rating: rating, context: context)
        dismiss()
    }
}
