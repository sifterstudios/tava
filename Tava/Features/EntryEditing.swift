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
                .accessibilityLabel(title(value))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.snappy, value: level)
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
        .accessibilityHidden(true)
    }
}

// MARK: Rows of an editor

/// One line of an in-place editor: what it is on the left, its control on the right.
struct FieldRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: Metric.medium) {
            Text(label)
            Spacer(minLength: Metric.small)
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

    var body: some View {
        HStack(spacing: Metric.small) {
            button("minus", by: -step, name: "Less")
            Text(text)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 64)
            button("plus", by: step, name: "More")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: step)
            case .decrement: change(by: -step)
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, by delta: Int, name: String) -> some View {
        Button {
            change(by: delta)
        } label: {
            Image(systemName: symbol)
                .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
        }
        .buttonStyle(.actionIcon)
        .buttonRepeatBehavior(.enabled)
        .disabled(!range.contains(value + delta))
        .accessibilityLabel(name)
    }

    private func change(by delta: Int) {
        value = min(range.upperBound, max(range.lowerBound, value + delta))
    }
}

// MARK: A practice entry, edited under its row

/// The fields of a finished entry: how long, the tempo, how it went and a note. Every
/// change is saved as it is made; there is nothing to confirm or cancel.
struct EntryEditFields: View {
    @Environment(\.modelContext) private var context
    @Bindable var entry: PracticeEntry
    let onClose: () -> Void
    @State private var minutes: Int
    private let originalMinutes: Int

    init(entry: PracticeEntry, onClose: @escaping () -> Void) {
        self.entry = entry
        self.onClose = onClose
        originalMinutes = Format.entryMinutes(entry.accumulated)
        _minutes = State(initialValue: originalMinutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            FieldRow(label: "Time") {
                // Zero on the stepper stands for the original time of under a minute.
                ValueStepper(
                    text: Format.duration(minutes == originalMinutes ? entry.accumulated : TimeInterval(minutes * 60)),
                    value: $minutes, range: min(1, originalMinutes)...600, label: "Time")
            }
            FieldRow(label: "Tempo") {
                if let bpm = entry.bpm {
                    ValueStepper(
                        text: "\(bpm) BPM",
                        value: Binding(get: { bpm }, set: { entry.bpm = $0 }),
                        range: Metronome.bpmRange, label: "Tempo")
                    Button { entry.bpm = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: Platform.height(44, mac: 28), height: Platform.height(36, mac: 26))
                    }
                    .buttonStyle(.actionIcon)
                    .accessibilityLabel("Remove tempo")
                } else {
                    Button("Add tempo") {
                        entry.bpm = PracticeStore.startingTempo(target: entry.exercise?.targetBPM) ?? 100
                    }
                    .buttonStyle(.actionQuiet)
                }
            }
            if let score = entry.timingScore, let spread = entry.timingSpreadMs {
                FieldRow(label: "Timing") {
                    Text(
                        "\(score) of 100 · ±\(Int(spread.rounded())) ms"
                            + (entry.timingOffsetMs.map { " · \(Timing.offsetText($0))" } ?? ""))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Color.tavaSecondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            Text("How did it go?")
                .sectionLabel()
                .padding(.top, Metric.small)
            LevelPicker(level: $entry.rating, title: Rating.title)
            TextField("Note", text: $entry.note, prompt: Text("What worked, what to fix next time"), axis: .vertical)
                .labelsHidden()
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .padding(Metric.small)
                .background(Color.tavaWell, in: Surface.well)
            HStack {
                Button("Delete entry", role: .destructive) {
                    PracticeStore.delete(entry, context: context)
                }
                .buttonStyle(.actionQuiet)
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(.actionQuiet)
            }
            .padding(.top, Metric.tight)
        }
        .padding(.bottom, Metric.medium)
        .onChange(of: minutes) {
            // Leave the exact time alone unless the minutes were changed.
            if minutes > 0, minutes != originalMinutes {
                entry.accumulated = TimeInterval(minutes * 60)
            }
            context.saveJournal()
        }
        .onChange(of: entry.bpm) { context.saveJournal() }
        .onChange(of: entry.rating) { context.saveJournal() }
        .onChange(of: entry.note) { context.saveJournal() }
    }
}

/// The practice entries of a day or a session as rows. A finished entry opens under its
/// own row when chosen, and one is open at a time.
struct EntryRows: View {
    let entries: [PracticeEntry]
    let now: Date
    @State private var open: UUID?

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            let isOpen = open == entry.id
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.snappy) { open = isOpen ? nil : entry.id }
                } label: {
                    EntryRow(entry: entry, now: now, isOpen: isOpen, isLast: true)
                }
                .buttonStyle(.plain)
                .disabled(!entry.isFinished)
                .hoverPanelRow()
                .accessibilityHint(isOpen ? "Closes the editor" : "Opens this entry for editing")
                if isOpen {
                    EntryEditFields(entry: entry) {
                        withAnimation(.snappy) { open = nil }
                    }
                }
                if index < entries.count - 1 { Rule() }
            }
        }
    }
}

// MARK: Logging practice done elsewhere

/// A row that logs practice after the fact, filled in where it sits in the day.
struct LogPracticeFields: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @State private var exercise: Exercise?
    @State private var start: Date
    @State private var minutes = 20
    @State private var bpm: Int?
    @State private var rating: Int?
    let onClose: () -> Void

    init(day: Date, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let calendar = Calendar.current
        if calendar.isDateInToday(day) {
            _start = State(initialValue: .now)
        } else {
            _start = State(initialValue: calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? day)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            FieldRow(label: "Exercise") {
                if exercises.isEmpty {
                    Text("Add one in the Library first")
                        .foregroundStyle(Color.tavaSecondary)
                } else {
                    Picker("Exercise", selection: $exercise) {
                        Text("Choose").tag(Exercise?.none)
                        ForEach(exercises) { exercise in
                            Text(exercise.name).tag(Exercise?.some(exercise))
                        }
                    }
                    .labelsHidden()
                }
            }
            FieldRow(label: "When") {
                DatePicker("When", selection: $start, in: ...Date.now, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
            FieldRow(label: "Time") {
                ValueStepper(
                    text: Format.duration(TimeInterval(minutes * 60)), value: $minutes, range: 1...600, step: 5,
                    label: "Time")
            }
            FieldRow(label: "Tempo") {
                if let bpm {
                    ValueStepper(
                        text: "\(bpm) BPM", value: Binding(get: { bpm }, set: { self.bpm = $0 }),
                        range: Metronome.bpmRange, label: "Tempo")
                } else {
                    Button("Add tempo") {
                        bpm = exercise.flatMap { PracticeStore.lastBPM(for: $0) }
                            ?? PracticeStore.startingTempo(target: exercise?.targetBPM) ?? 100
                    }
                    .buttonStyle(.actionQuiet)
                }
            }
            Text("How did it go?")
                .sectionLabel()
                .padding(.top, Metric.small)
            LevelPicker(level: $rating, title: Rating.title)
            HStack {
                Button("Cancel", action: onClose)
                    .buttonStyle(.actionQuiet)
                Spacer()
                Button("Log it") {
                    guard let exercise else { return }
                    PracticeStore.logPast(
                        exercise: exercise, start: start, minutes: minutes, bpm: bpm, rating: rating, context: context)
                    onClose()
                }
                .buttonStyle(.action)
                .disabled(exercise == nil)
            }
            .padding(.top, Metric.tight)
        }
        .padding(.vertical, Metric.medium)
    }
}
