import Charts
import SwiftData
import SwiftUI

// MARK: Picker

/// Chooses what to practise next, in place: favourites first, then the rest by skill area.
/// The same field searches the library and names a new exercise, so adding one needs no
/// form of its own.
struct ExercisePicker: View {
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @FocusState private var isFieldFocused: Bool

    var title = "Choose exercise"
    var onCancel: (() -> Void)?
    let onPick: (Exercise) -> Void

    private var name: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matches: [Exercise] {
        name.isEmpty ? exercises : exercises.filter { $0.name.localizedStandardContains(name) }
    }

    /// A name that no exercise has yet can be added as one.
    private var isNew: Bool {
        !name.isEmpty && !exercises.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Metric.medium) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Spacer()
                if let onCancel {
                    Button("Cancel", action: onCancel)
                        .secondaryAction()
                }
            }
            .padding(.horizontal, Metric.large)
            .padding(.top, Metric.medium)
            TextField("Search", text: $search, prompt: Text("Search, or name a new exercise").foregroundStyle(Color.tavaSecondary))
                .fieldWell(focused: $isFieldFocused)
                .padding(.horizontal, Metric.large)
                .padding(.vertical, Metric.small)
            if isNew {
                NewExerciseRow(name: name) { created in
                    search = ""
                    onPick(created)
                }
                .padding(.horizontal, Metric.large)
                .padding(.bottom, Metric.small)
            }
            Rule()
            if exercises.isEmpty && name.isEmpty {
                EmptyLibrary { isFieldFocused = true }
                    .frame(maxHeight: .infinity)
            } else if matches.isEmpty {
                Text("Nothing in the library is called that.")
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PanelList {
                    let favourites = matches.filter(\.isFavorite)
                    if !favourites.isEmpty {
                        TitledSection("Favourites") {
                            ForEach(favourites) { row($0) }
                        }
                    }
                    ForEach(ExerciseCategory.allCases) { category in
                        let rows = matches.filter { $0.category == category && !$0.isFavorite }
                        if !rows.isEmpty {
                            TitledSection(category.title) {
                                ForEach(rows) { row($0) }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color.tavaGround)
    }

    private func row(_ exercise: Exercise) -> some View {
        Button {
            onPick(exercise)
        } label: {
            ExerciseRow(exercise: exercise)
        }
        .buttonStyle(.plain)
        .hoverRow()
    }
}

/// Adds an exercise from a name alone: pick its skill area and it exists. Target tempo and
/// notes are set on the exercise itself afterwards.
struct NewExerciseRow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("newExerciseCategory") private var category = ExerciseCategory.rudiments
    let name: String
    /// False where the name is already on screen in a field of its own.
    var showsName = true
    let onCreate: (Exercise) -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
            : AnyLayout(HStackLayout(spacing: Metric.small))
        layout {
            Picker("Skill area", selection: $category) {
                ForEach(ExerciseCategory.allCases) { category in
                    Label(category.title, systemImage: category.symbol).tag(category)
                }
            }
            .labelsHidden()
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button {
                let exercise = Exercise(name: name, category: category)
                context.insert(exercise)
                context.saveJournal()
                onCreate(exercise)
            } label: {
                Label(showsName ? "Add “\(name)”" : "Add", systemImage: "plus")
                    .lineLimit(1)
            }
            .buttonStyle(.actionQuiet)
        }
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        HStack(spacing: Metric.medium) {
            SkillSymbol(category: exercise.category)
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            Spacer(minLength: 0)
            if exercise.isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(Color.tavaInk)
                    .accessibilityLabel("Favourite")
            }
        }
        // One height whether or not there is a tempo line under the name.
        .frame(minHeight: 36)
        .contentShape(.rect)
    }

    private var subtitle: String? {
        let last = PracticeStore.lastBPM(for: exercise)
        switch (last, exercise.targetBPM) {
        case let (last?, target?): return "\(last) BPM, target \(target)"
        case let (last?, nil): return "\(last) BPM"
        case let (nil, target?): return "Target \(target) BPM"
        case (nil, nil): return nil
        }
    }
}

struct EmptyLibrary: View {
    @Environment(\.modelContext) private var context
    let onCreate: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No exercises yet", systemImage: "music.note.list")
        } description: {
            Text("Start with warm-ups, grooves, fills and rudiments, all written out with tempos, or add your own.")
        } actions: {
            // Only the horizontal layout needs unbroken labels. At large text sizes
            // even a single button can be wider than the column.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metric.small) { actions }
                    .fixedSize()
                VStack(spacing: Metric.small) { actions }
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Add Tava’s exercises") {
            PracticeStore.addStarterExercises(to: context)
        }
        .buttonStyle(.action)
        Button("Add the 40 rudiments") {
            Rudiments.add(to: context)
        }
        .secondaryAction()
        Button("New exercise", action: onCreate)
            .secondaryAction()
    }
}

// MARK: Editing an exercise

/// Allow temporary whitespace in the field, never in the stored name. Clearing the
/// whole field restores the name from before typing, including after repeated backspaces.
struct ExerciseNameEdit {
    private var original: String?
    private var lastWrite: String?
    private var draft: String?

    func text(for name: String) -> String {
        lastWrite == name ? draft ?? name : name
    }

    mutating func set(_ text: String, on exercise: Exercise) {
        guard let context = exercise.modelContext, !exercise.isDeleted else { return }
        if lastWrite != exercise.name { original = exercise.name }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? original ?? exercise.name : trimmed
        draft = text
        lastWrite = name
        guard exercise.name != name else { return }
        exercise.name = name
        context.saveJournal()
    }
}

/// The fields of an exercise, edited where the exercise is shown. Every change is saved
/// as it is made.
struct ExerciseFields: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    @State private var name = ExerciseNameEdit()
    @FocusState private var notesFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            FieldRow(label: "Name") {
                TextField("Name", text: Binding(
                    get: { name.text(for: exercise.name) },
                    set: { name.set($0, on: exercise) }))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
            }
            FieldRow(label: "Skill area") {
                Picker("Skill area", selection: Binding(get: { exercise.category }, set: { exercise.category = $0 })) {
                    ForEach(ExerciseCategory.allCases) { category in
                        Label(category.title, systemImage: category.symbol).tag(category)
                    }
                }
                .labelsHidden()
            }
            FieldRow(label: "Target tempo") {
                if let target = exercise.targetBPM {
                    ValueStepper(
                        text: "\(target) BPM", value: Binding(get: { exercise.targetBPM ?? target }, set: { exercise.targetBPM = $0 }),
                        range: Metronome.bpmRange, step: 5, label: "Target tempo")
                    Button { exercise.targetBPM = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
                    }
                    .buttonStyle(.actionIcon)
                    .accessibilityLabel("Remove target")
                } else {
                    Button("Add target") { exercise.targetBPM = 120 }
                        .buttonStyle(.actionQuiet)
                }
            }
            .motion(.swap, value: exercise.targetBPM == nil)
            TextField(
                "Notes", text: $exercise.notes, prompt: Text("Sticking, book and page, things to watch").foregroundStyle(Color.tavaSecondary),
                axis: .vertical
            )
            .labelsHidden()
            .font(.body.monospaced())
            .lineLimit(2...6)
            .fieldWell(focused: $notesFocused)
        }
        .padding(.vertical, Metric.small)
        .onChange(of: exercise.categoryRaw) { context.saveJournal() }
        .onChange(of: exercise.targetBPM) { context.saveJournal() }
        .onChange(of: exercise.notes) { context.saveJournal() }
    }
}

// MARK: Library

#if os(macOS)
/// Resolve against the entire current library, including archived and filtered-out rows.
struct LibraryItems {
    let exercises: [Exercise]
    let routines: [PracticeRoutine]
    let draft: PracticeRoutine

    func exercise(for selection: PaneID?) -> Exercise? {
        guard case .exercise(let id) = selection else { return nil }
        return exercises.first { $0.id == id }
    }

    func routine(for selection: PaneID?) -> PracticeRoutine? {
        guard case .routine(let id) = selection else { return nil }
        return routines.first { $0.id == id } ?? (draft.id == id ? draft : nil)
    }
}
#endif

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(sort: \PracticeRoutine.createdAt) private var routines: [PracticeRoutine]
    #if os(macOS)
    @State private var selection: PaneID?
    @State private var draft = PracticeRoutine()
    #endif
    @State private var search = ""
    @State private var isCreating = false
    @State private var newName = ""
    @FocusState private var isNewNameFocused: Bool

    private var matches: [Exercise] {
        search.isEmpty ? exercises : exercises.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        #if os(macOS)
        let items = LibraryItems(exercises: exercises, routines: routines, draft: draft)
        TwoPane(selection: $selection, title: { items.exercise(for: $0)?.name }) {
            list
                .task {
                    guard selection == nil, let name = Demo.openExercise,
                        let exercise = exercises.first(where: { $0.name == name })
                    else { return }
                    selection = .exercise(exercise.id)
                }
        } detail: { selection in
            if let exercise = items.exercise(for: selection) {
                ExerciseDetailView(exercise: exercise)
            } else if let routine = items.routine(for: selection) {
                RoutineEditorView(routine: routine, isDraft: routine === draft)
            } else {
                PanePlaceholder(title: "Choose an exercise or a routine", symbol: "music.note.list")
            }
        }
        // The saved routine keeps its key and editor focus. New routine gets a fresh key.
        .onChange(of: routines.contains { $0 === draft }) { _, saved in
            if saved { draft = PracticeRoutine() }
        }
        #else
        list
        #endif
    }

    private var libraryRows: some View {
        PanelList {
            if isCreating {
                // A new exercise is named right here, at the top of the list.
                Section {
                    VStack(alignment: .leading, spacing: Metric.small) {
                        TextField("Name", text: $newName, prompt: Text("Name of the new exercise").foregroundStyle(Color.tavaSecondary))
                            .fieldWell(focused: $isNewNameFocused)
                        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        // One row of a fixed height, so the list never has to resize the
                        // row as the name is typed.
                        HStack(spacing: Metric.medium) {
                            Button("Cancel") { closeNew() }
                                .buttonStyle(.actionQuiet)
                            if name.isEmpty {
                                Spacer()
                            } else {
                                NewExerciseRow(name: name, showsName: false) { _ in closeNew() }
                            }
                        }
                    }
                    .padding(.vertical, Metric.small)
                    .id("new-exercise")
                    .onAppear { isNewNameFocused = true }
                }
            }
            if search.isEmpty {
                #if os(macOS)
                LibraryRoutinesSection(routines: routines, draft: draft)
                #else
                LibraryRoutinesSection(routines: routines)
                #endif
            }
            if exercises.isEmpty {
                EmptyLibrary { withMotion(.unfold) { isCreating = true } }
                    .listRowBackground(Color.clear)
            } else {
                ForEach(ExerciseCategory.allCases) { category in
                    let rows = matches.filter { $0.category == category && !$0.isArchived }
                    if !rows.isEmpty {
                        TitledSection(category.title) {
                            ForEach(rows) { row($0) }
                        }
                    }
                }
                let archived = matches.filter(\.isArchived)
                if !archived.isEmpty {
                    TitledSection("Archived") {
                        ForEach(archived) { row($0) }
                    }
                }
            }
        }
        .readableWidth()
    }

    private var list: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                libraryRows
                    .onChange(of: isCreating) {
                        if isCreating { proxy.scrollTo("new-exercise", anchor: .top) }
                    }
            }
            .searchable(text: $search, prompt: "Search exercises")
            .overlay {
                if !isCreating && !search.isEmpty && matches.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .tavaTrailing) {
                    let missing = Rudiments.missing(from: exercises.map(\.name)).count
                    Menu("Add", systemImage: "plus") {
                        Button("New exercise", systemImage: "plus") {
                            search = ""
                            withMotion(.unfold) { isCreating = true }
                        }
                        let own = Repertoire.missing(from: exercises.map(\.name)).count
                        if own > 0 {
                            Button("Add \(own) written-out exercises", systemImage: "music.quarternote.3") {
                                Repertoire.add(to: context)
                            }
                        }
                        if missing > 0 {
                            Button(
                                missing == Rudiments.all.count ? "Add the 40 rudiments" : "Add the \(missing) missing rudiments",
                                systemImage: "square.stack.3d.up"
                            ) {
                                Rudiments.add(to: context)
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: Exercise.self) { exercise in
                ExerciseDetailView(exercise: exercise)
            }
            .navigationDestination(for: PracticeRoutine.self) { routine in
                RoutineEditorView(routine: routine)
            }
        }
    }

    private func closeNew() {
        newName = ""
        withMotion(.unfold) { isCreating = false }
    }

    private func row(_ exercise: Exercise) -> some View {
        PaneLink(value: exercise) {
            ExerciseRow(exercise: exercise)
        }
        .swipeActions(edge: .leading) {
            Button(exercise.isFavorite ? "Unfavourite" : "Favourite", systemImage: exercise.isFavorite ? "star.slash" : "star") {
                withMotion(.quick) { exercise.isFavorite.toggle() }
                context.saveJournal()
            }
        }
        .swipeActions(edge: .trailing) {
            Button(exercise.isArchived ? "Restore" : "Archive", systemImage: exercise.isArchived ? "tray.and.arrow.up" : "archivebox") {
                // The row travels to where it now belongs instead of vanishing from here.
                withMotion(.unfold) { exercise.isArchived.toggle() }
                context.saveJournal()
            }
        }
    }
}

// MARK: Detail

struct ExerciseDetailView: View {
    @Environment(\.paneSelection) private var paneSelection
    @Environment(Metronome.self) private var metronome
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var isEditing = false
    private static let fieldsID = "fields"
    @State private var editingEntry: UUID?

    let exercise: Exercise

    var body: some View {
        let now = Date.now
        let entries = (exercise.entries ?? []).sorted { $0.startedAt > $1.startedAt }
        let samples = entries.map { $0.sample(at: now) }
        let series = Stats.bpmSeries(samples, exerciseID: exercise.id, calendar: .current)
        let total = samples.reduce(0) { $0 + $1.seconds }

        ScrollViewReader { proxy in
        PanelList {
            if isEditing {
                Section {
                    ExerciseFields(exercise: exercise)
                        .id(Self.fieldsID)
                }
            }
            Section {
                HStack {
                    StatFigure(title: "Total time", value: Format.duration(total))
                    StatFigure(title: "Best tempo", value: series.map(\.bpm).max().map { "\($0)" } ?? "–")
                    StatFigure(title: "Times", value: "\(entries.count)")
                }
                #if os(macOS)
                .padding(.bottom, 10)
                #endif
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            let pattern = exercise.pattern
            let guidance = exercise.guidance(for: pattern)
            if let pattern {
                let latest = guidance.timing
                TitledSection("Notation") {
                    VStack(alignment: .leading, spacing: Metric.small) {
                        NotationView(pattern: pattern, timing: latest)
                        if let latest, latest.notes.count == pattern.notes.count {
                            NoteSummary(timing: latest)
                        }
                    }
                    .padding(.vertical, Metric.small)
                }
            }

            if let advice = guidance.advice {
                TitledSection("Next") {
                    AdvicePanel(advice: advice)
                        .padding(.vertical, Metric.small)
                }
            }

            TitledSection("Tempo") {
                if series.isEmpty {
                    Text("Log a tempo while practising this and the progress shows here.")
                        .font(.subheadline)
                        .foregroundStyle(Color.tavaSecondary)
                } else {
                    BPMChart(series: series, target: exercise.targetBPM)
                        .frame(height: 200)
                        .padding(.vertical, Metric.small)
                }
            }

            let timing = Stats.timingSeries(samples, exerciseID: exercise.id, calendar: .current)
            if !timing.isEmpty {
                TitledSection("Timing") {
                    TimingChart(series: timing)
                        .frame(height: 160)
                        .padding(.vertical, Metric.small)
                }
            }

            if !exercise.notes.isEmpty {
                TitledSection("Notes") {
                    // Monospaced, so the small l of a grace note cannot be read as a capital I.
                    Text(exercise.notes)
                        .font(.body.monospaced())
                }
            }

            if !entries.isEmpty {
                TitledSection("History") {
                    ForEach(entries.prefix(30)) { entry in
                        let isOpen = editingEntry == entry.id && entry.canEdit
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                withMotion(.unfold) { editingEntry = isOpen ? nil : entry.id }
                            } label: {
                                HStack {
                                    Text(entry.startedAt.formatted(.dateTime.day().month().year()))
                                    Spacer()
                                    if let bpm = entry.bpm {
                                        Text("\(bpm) BPM")
                                    }
                                    Text(Format.duration(entry.elapsed(at: now)))
                                        .foregroundStyle(Color.tavaSecondary)
                                        .frame(minWidth: 56, alignment: .trailing)
                                }
                                .font(.system(.subheadline, design: .monospaced))
                                .frame(minHeight: Platform.height(44, mac: 28))
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .disabled(!entry.isFinished)
                            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
                            .accessibilityHint(isOpen ? "Closes the editor" : "Opens this entry for editing")
                            if isOpen {
                                EntryEditFields(entry: entry) {
                                    withMotion(.unfold) { editingEntry = nil }
                                }
                            }
                        }
                    }
                }
            }

            Section {
                ConfirmDeleteRow(title: "Delete exercise", question: "Delete \(exercise.name)?") {
                    guard exercise.modelContext != nil, !exercise.isDeleted else { return }
                    paneSelection?.wrappedValue = nil
                    context.delete(exercise)
                    context.saveJournal()
                    if paneSelection == nil { dismiss() }
                }
            } footer: {
                Text("Practice already logged stays in the journal.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
            }
        }
        .onChange(of: isEditing) {
            // The fields open at the top of the page, which may be scrolled out of view.
            if isEditing { withMotion(.unfold) { proxy.scrollTo(Self.fieldsID, anchor: .top) } }
        }
        }

        .readableWidth()
        .navigationTitle(exercise.name)
        .largeTitle()
        .toolbar {
            ToolbarItem(placement: .tavaTrailing) {
                Button(isEditing ? "Done" : "Edit") {
                    withMotion(.unfold) { isEditing.toggle() }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                metronome.updateTrainer()
                app.practise(exercise, context: context)
            } label: {
                Label("Practise now", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: Platform.actionWidth, minHeight: Platform.actionHeight)
            }
            .buttonStyle(.action)
            .pinnedAction()
        }
    }
}

struct StatFigure: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.tavaSecondary)
            Text(value)
                .font(.system(.title3, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // A figure rolls to its new value when the period or the data changes.
                .rolls(on: value)
        }
        .padding(Metric.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Highest tempo per day for one exercise, with the target as a dashed line.
struct BPMChart: View {
    let series: [BPMPoint]
    let target: Int?

    var body: some View {
        let values = series.map(\.bpm) + (target.map { [$0] } ?? [])
        let low = (values.min() ?? 60) - 8
        let high = (values.max() ?? 120) + 8
        // Always show at least two weeks, so the first few points sit on a day axis
        // instead of one day stretched across the chart.
        let calendar = Calendar.current
        let lastDay = calendar.startOfDay(for: series.last?.day ?? .now)
        let firstDay = calendar.startOfDay(for: series.first?.day ?? lastDay)
        let from = min(firstDay, calendar.date(byAdding: .day, value: -13, to: lastDay) ?? firstDay)
        let through = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
        Chart {
            ForEach(series) { point in
                LineMark(x: .value("Day", point.day, unit: .day), y: .value("BPM", point.bpm))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.tavaInk)
                    .lineStyle(StrokeStyle(lineWidth: Metric.liveLine, lineCap: .round))
                if series.count <= 40 {
                    PointMark(x: .value("Day", point.day, unit: .day), y: .value("BPM", point.bpm))
                        .symbolSize(28)
                        .foregroundStyle(Color.tavaInk)
                }
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .lineStyle(StrokeStyle(lineWidth: Metric.hair, dash: [4, 4]))
                    .foregroundStyle(Color.tavaSecondary)
                    // The line climbs towards the target on the right, so the label goes left.
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target \(target)")
                            .font(.caption2)
                            .foregroundStyle(Color.tavaSecondary)
                    }
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(domain: from...through)
        .dayAxis(from: from, through: through)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4))
        }
        .accessibilityLabel("Tempo over time")
        .accessibilityValue(summary)
    }

    private var summary: String {
        guard let first = series.first, let last = series.last else { return "No data" }
        return "From \(first.bpm) to \(last.bpm) beats per minute"
    }
}

extension View {
    /// A date axis that leaves out a label too close to the right edge to fit. The chart
    /// would otherwise cut it to "Dec…".
    func dayAxis(from: Date, through: Date) -> some View {
        let lastThatFits = through.addingTimeInterval(-through.timeIntervalSince(from) * 0.12)
        // Exercise history is unbounded. Annual ticks would all read "Jan 1".
        let years = Calendar.current.dateComponents([.year], from: from, to: through).year ?? 0
        let format: Date.FormatStyle = years > 0
            ? .dateTime.month(.abbreviated).year()
            : .dateTime.month(.abbreviated).day()
        return chartXAxis {
            AxisMarks { value in
                AxisGridLine()
                if let day = value.as(Date.self), day <= lastThatFits {
                    AxisValueLabel(format: format)
                }
            }
        }
    }
}
