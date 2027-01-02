import SwiftData
import SwiftUI

// Editing happens where the thing is. A practice entry opens under its own row, a past
// practice is logged in a row of the day it belongs to, and nothing is put in a sheet.

// MARK: Five steps

/// How an exercise went, on the same five steps as how a day felt.
enum Rating {
    static func title(_ value: Int) -> String {
        switch value {
        case 1: "Rough"
        case 2: "Shaky"
        case 3: "Okay"
        case 4: "Solid"
        default: "Tight"
        }
    }
}

/// Five steps on one bar, filled up to the one chosen, with a word under each. Tapping the
/// chosen step clears it. Used for how the day felt and for how an exercise went.
struct LevelPicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var level: Int?
    /// The word for each step, from 1 to 5.
    let title: (Int) -> String
    var label = "Rating"

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Metric.tight))
            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(Mood.range, id: \.self) { value in
                let isSelected = level == value
                Button {
                    level = isSelected ? nil : value
                } label: {
                    VStack(spacing: Metric.small) {
                        Rectangle()
                            .fill((level ?? 0) >= value ? Color.tavaInk : Color.tavaMark)
                            .frame(height: isSelected ? 10 : 6)
                            .accessibilityHidden(true)
                            .frame(height: 10, alignment: .bottom)
                        Text(title(value))
                            .font(.system(.caption2, design: .monospaced).weight(isSelected ? .bold : .regular))
                            .foregroundStyle(isSelected ? Color.tavaInk : Color.tavaSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 1.5)
                    .frame(maxWidth: .infinity, minHeight: Platform.height(56, mac: 44))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label), \(title(value))")
                .accessibilityValue("\(value) of 5")
                .accessibilityHint(isSelected ? "Clears the selection" : "Selects this step")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        // The bar follows the finger: a second tap retargets it from where it is.
        .motion(.step, value: level)
        .tavaFeedback(.selection, trigger: level)
    }
}

/// A chosen step shown small, beside other figures in a row.
struct LevelGlyph: View {
    let level: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Mood.range, id: \.self) { step in
                Rectangle()
                    .fill(step <= level ? Color.tavaInk : Color.tavaMark)
                    .frame(width: 4, height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating, \(Rating.title(level)), \(level) of 5")
    }
}

// MARK: Rows of an editor

extension View {
    /// The padding belongs to the field's tap target too.
    func fieldWell(focused: FocusState<Bool>.Binding) -> some View {
        textFieldStyle(.plain)
            .focused(focused)
            .padding(Metric.small)
            .background(Color.tavaWell, in: Surface.well)
            .contentShape(.rect)
            .onTapGesture { focused.wrappedValue = true }
    }
}

/// One line of an in-place editor: what it is on the left, its control on the right.
struct FieldRow<Control: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let label: String
    @ViewBuilder var control: Control

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.tight))
            : AnyLayout(HStackLayout(spacing: Metric.small))
        layout {
            Text(label)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            control
        }
        .frame(minHeight: Platform.height(44, mac: 30))
    }
}

/// Minus, the value, plus: the same control on every platform, so an editor in a list row
/// looks the same under a finger and under a pointer.
struct ValueStepper: View {
    let text: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    let label: String
    var spokenValue: String?
    @State private var stepFeedback = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Metric.small) {
                decrease
                reading.fixedSize()
                increase
            }
            VStack(spacing: Metric.tight) {
                reading
                HStack(spacing: Metric.small) {
                    decrease
                    increase
                }
            }
        }
        // Each step is felt, so a held button can be counted without looking.
        .tavaFeedback(.selection, trigger: stepFeedback)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue ?? text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: step)
            case .decrement: change(by: -step)
            @unknown default: break
            }
        }
    }

    private var reading: some View {
        Text(text)
            .font(.system(.body, design: .monospaced))
            .rolls(value)
            .frame(minWidth: 64)
    }

    private var decrease: some View { button("minus", by: -step, name: "Less") }
    private var increase: some View { button("plus", by: step, name: "More") }

    private func button(_ symbol: String, by delta: Int, name: String) -> some View {
        Button {
            change(by: delta)
        } label: {
            Image(systemName: symbol)
                .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
        }
        .buttonStyle(.actionIcon)
        .buttonRepeatBehavior(.enabled)
        .disabled(adjusted(by: delta) == value)
        .accessibilityLabel(name)
    }

    private func adjusted(by delta: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, value + delta))
    }

    private func change(by delta: Int) {
        let next = adjusted(by: delta)
        guard next != value else { return }
        value = next
        // A sync can also change the binding. Only a step taken here should be felt.
        stepFeedback.toggle()
    }
}

// MARK: A practice entry, edited under its row

@MainActor
extension PracticeEntry {
    var canEdit: Bool { modelContext != nil && !isDeleted && isFinished }

    /// A control can outlive its row briefly after a sync or a delete. Never write back
    /// through a stale binding or save unrelated changes when the model refreshes.
    func edit<Value>(_ field: ReferenceWritableKeyPath<PracticeEntry, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { self.canEdit ? self[keyPath: field] : fallback },
            set: { value in
                guard self.canEdit, let context = self.modelContext else { return }
                self[keyPath: field] = value
                context.saveJournal()
            })
    }
}

/// Keep the original seconds available when stepping back, even for a take under a
/// minute. A duration synced from elsewhere starts a new edit at the synced value.
struct EntryTimeEdit {
    private var original: TimeInterval?
    private var lastWrite: TimeInterval?

    func minimum(for seconds: TimeInterval) -> Int {
        min(1, Format.entryMinutes(lastWrite == seconds ? original ?? seconds : seconds))
    }

    mutating func set(_ minutes: Int, on entry: PracticeEntry) {
        guard entry.canEdit, let context = entry.modelContext else { return }
        let seconds = entry.accumulated
        guard (minimum(for: seconds)...600).contains(minutes), minutes != Format.entryMinutes(seconds) else { return }
        if seconds != lastWrite { original = seconds }
        let start = original ?? seconds
        let updated = minutes == Format.entryMinutes(start) ? start : TimeInterval(minutes * 60)
        lastWrite = updated
        entry.accumulated = updated
        context.saveJournal()
    }
}

/// The fields of a finished entry, saved synchronously with each edit.
struct EntryEditFields: View {
    @Environment(\.modelContext) private var context
    let entry: PracticeEntry
    let onClose: () -> Void
    @State private var time = EntryTimeEdit()
    @FocusState private var noteFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if entry.canEdit { fields }
    }

    private var fields: some View {
        let tempo = entry.edit(\.editableBPM, fallback: nil)
        return VStack(alignment: .leading, spacing: Metric.small) {
            FieldRow(label: "When") {
                Text(entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(Color.tavaSecondary)
            }
            FieldRow(label: "Time") {
                ValueStepper(
                    text: Format.duration(entry.accumulated),
                    value: Binding(
                        get: { entry.canEdit ? Format.entryMinutes(entry.accumulated) : 0 },
                        set: { time.set($0, on: entry) }),
                    range: time.minimum(for: entry.accumulated)...600, label: "Time")
            }
            FieldRow(label: "Tempo") {
                if let bpm = entry.bpm {
                    ValueStepper(
                        text: "\(bpm) BPM",
                        value: Binding(get: { tempo.wrappedValue ?? bpm }, set: { tempo.wrappedValue = $0 }),
                        range: Metronome.bpmRange, label: "Tempo")
                    Button { tempo.wrappedValue = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
                    }
                    .buttonStyle(.actionIcon)
                    .accessibilityLabel("Remove tempo")
                } else {
                    Button("Add tempo") {
                        guard entry.canEdit else { return }
                        tempo.wrappedValue = PracticeStore.startingTempo(target: entry.exercise?.targetBPM) ?? 100
                    }
                    .buttonStyle(.actionQuiet)
                }
            }
            .motion(.swap, value: entry.bpm == nil)
            if let score = entry.timingScore, let spread = entry.timingSpreadMs {
                FieldRow(label: "Timing") {
                    Text(
                        "\(score) of 100 · ±\(Int(spread.rounded())) ms"
                            + (entry.timingOffsetMs.map { " · \(Timing.offsetText($0))" } ?? ""))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Color.tavaSecondary)
                        .multilineTextAlignment(.trailing)
                }
                if let hits = entry.timingHits {
                    Text(entry.timingContext.map { "\($0) over \(hits) hits." } ?? "Measured over \(hits) hits against the click.")
                        .font(.footnote)
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            Text("How did it go?")
                .sectionLabel()
                .padding(.top, Metric.small)
            LevelPicker(level: entry.edit(\.rating, fallback: nil), title: Rating.title, label: entry.exerciseName + " rating")
            TextField("Note", text: entry.edit(\.note, fallback: ""), prompt: Text("What worked, what to fix next time").foregroundStyle(Color.tavaSecondary), axis: .vertical)
                .labelsHidden()
                .lineLimit(1...4)
                .fieldWell(focused: $noteFocused)
            let actions = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: Metric.small))
            actions {
                ConfirmDeleteRow(title: "Delete entry", question: "Delete this entry? It cannot be brought back.") {
                    guard entry.canEdit else { return }
                    onClose()
                    PracticeStore.delete(entry, context: context)
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                Button("Done", action: onClose)
                    .buttonStyle(.actionQuiet)
            }
            .padding(.top, Metric.tight)
        }
        .padding(.bottom, Metric.medium)
    }
}

extension EnvironmentValues {
    /// The page that can scroll to a newly expanded practice entry.
    @Entry var entryScrollProxy: ScrollViewProxy? = nil
}

extension View {
    func revealsOpenRows() -> some View {
        ScrollViewReader { proxy in
            environment(\.entryScrollProxy, proxy)
        }
    }
}

/// One finished entry at a time opens under its own row on Today or a Journal day.
struct EntryRows: View {
    let entries: [PracticeEntry]
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.entryScrollProxy) private var proxy
    @State private var open: UUID?
    @State private var pendingReveal: UUID?

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            let isOpen = open == entry.id && entry.canEdit
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withMotion(.unfold) { open = isOpen ? nil : entry.id }
                    pendingReveal = open
                } label: {
                    EntryRow(entry: entry, now: now, isOpen: isOpen, isLast: true)
                }
                .buttonStyle(.plain)
                .disabled(!entry.isFinished)
                .hoverPanelRow()
                .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
                .accessibilityHint(isOpen ? "Closes the editor" : "Opens this entry for editing")
                if isOpen {
                    EntryEditFields(entry: entry) {
                        withMotion(.unfold) { open = nil }
                        pendingReveal = nil
                    }
                    .task {
                        // One scroll per tap, even if List later recycles this editor.
                        guard let id = pendingReveal, let proxy else { return }
                        if !reduceMotion { try? await Task.sleep(for: .milliseconds(300)) }
                        guard !Task.isCancelled, entry.canEdit, id == entry.id, id == pendingReveal else { return }
                        pendingReveal = nil
                        withMotion(.unfold) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
                if index < entries.count - 1 { Rule() }
            }
            .id(entry.id)
        }
    }
}

// MARK: Logging practice done elsewhere

/// A time-only picker must not roll a take into a different journal day. The last
/// selectable instant is now or the end of the local day, including on clock changes.
struct PracticeDay {
    let bounds: ClosedRange<Date>
    let initial: Date

    init?(day: Date, now: Date, calendar: Calendar) {
        guard let interval = calendar.dateInterval(of: .day, for: day), interval.start <= now else { return nil }
        let last = min(now, interval.end.addingTimeInterval(-1))
        bounds = interval.start...last
        let evening = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? interval.start
        initial = now < interval.end ? now : min(last, max(interval.start, evening))
    }
}

/// A row that logs practice after the fact, filled in where it sits in the day.
struct LogPracticeFields: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @State private var selectedID: UUID?
    @State private var newName = ""
    @FocusState private var nameFocused: Bool
    @State private var start: Date
    @State private var minutes = 20
    @State private var bpm: Int?
    @State private var rating: Int?
    let day: Date
    let onClose: () -> Void

    init(day: Date, onClose: @escaping () -> Void) {
        self.day = day
        self.onClose = onClose
        _start = State(initialValue: PracticeDay(day: day, now: .now, calendar: .current)?.initial ?? day)
    }

    private var exercise: Exercise? {
        exercises.first { $0.modelContext != nil && !$0.isDeleted && !$0.isArchived && $0.id == selectedID }
    }

    private var suggestedBPM: Int {
        exercise.flatMap { PracticeStore.lastBPM(for: $0) }
            ?? PracticeStore.startingTempo(target: exercise?.targetBPM) ?? 100
    }

    var body: some View {
        let window = PracticeDay(day: day, now: .now, calendar: .current)
        VStack(alignment: .leading, spacing: Metric.small) {
            if exercises.isEmpty {
                TextField("Name", text: $newName, prompt: Text("Name of the new exercise").foregroundStyle(Color.tavaSecondary))
                    .fieldWell(focused: $nameFocused)
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    NewExerciseRow(name: name) { selectedID = $0.id }
                }
            } else {
                FieldRow(label: "Exercise") {
                    Picker("Exercise", selection: $selectedID) {
                        Text("Choose").tag(UUID?.none)
                        ForEach(exercises) { exercise in
                            Text(exercise.name).tag(UUID?.some(exercise.id))
                        }
                    }
                    .labelsHidden()
                }
            }
            if let window {
                FieldRow(label: "When") {
                    DatePicker("When", selection: $start, in: window.bounds, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
            }
            FieldRow(label: "Time") {
                ValueStepper(
                    text: Format.duration(TimeInterval(minutes * 60)), value: $minutes, range: 1...600, step: 5,
                    label: "Time")
            }
            FieldRow(label: "Tempo") {
                if let bpm {
                    ValueStepper(
                        text: "\(bpm) BPM", value: Binding(get: { self.bpm ?? bpm }, set: { self.bpm = $0 }),
                        range: Metronome.bpmRange, label: "Tempo")
                    Button { self.bpm = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
                    }
                    .buttonStyle(.actionIcon)
                    .accessibilityLabel("Remove tempo")
                } else {
                    Button("Add tempo") { bpm = suggestedBPM }
                        .buttonStyle(.actionQuiet)
                }
            }
            .motion(.swap, value: bpm == nil)
            Text("How did it go?")
                .sectionLabel()
                .padding(.top, Metric.small)
            LevelPicker(level: $rating, title: Rating.title)
            HStack {
                Button("Cancel", action: onClose)
                    .buttonStyle(.actionQuiet)
                Spacer()
                Button("Log it") {
                    guard let exercise,
                        PracticeDay(day: day, now: .now, calendar: .current)?.bounds.contains(start) == true
                    else { return }
                    PracticeStore.logPast(
                        exercise: exercise, start: start, minutes: minutes, bpm: bpm, rating: rating, context: context)
                    Platform.successHaptic()
                    onClose()
                }
                .buttonStyle(.action)
                .disabled(exercise == nil || window?.bounds.contains(start) != true)
            }
            .padding(.top, Metric.tight)
        }
        .padding(.vertical, Metric.medium)
        .onChange(of: selectedID) {
            if bpm != nil { bpm = suggestedBPM }
        }
        .onChange(of: exercises.map(\.id)) {
            if exercise == nil { selectedID = nil }
        }
    }
}

/// Keep the second, deliberate tap for deleting a library item in the same row.
struct ConfirmDeleteRow: View {
    let title: String
    let question: String
    let delete: () -> Void
    @State private var confirming = false

    var body: some View {
        Group {
            if confirming {
                VStack(alignment: .leading, spacing: Metric.small) {
                    Text(question)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Cancel") { withMotion(.unfold) { confirming = false } }
                        .buttonStyle(.actionQuiet)
                    Button(title, role: .destructive, action: delete)
                        .buttonStyle(.actionQuiet)
                }
                .onDisappear { confirming = false }
                .transition(.opacity)
            } else {
                Button(title, role: .destructive) { withMotion(.unfold) { confirming = true } }
                    .buttonStyle(.actionQuiet)
                    .transition(.opacity)
            }
        }
        // The question is felt as it opens: the next tap deletes.
        .tavaFeedback(trigger: confirming) { _, asking in asking ? .warning : nil }
    }
}
