import AVFoundation
import SwiftData
import SwiftUI

/// The routines on Today: one tap starts a whole planned session.
struct TodayRoutinesPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener
    @Query(sort: \PracticeRoutine.createdAt) private var routines: [PracticeRoutine]
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]

    var body: some View {
        let startable = routines.filter { !$0.sortedSteps.isEmpty }
        if !startable.isEmpty {
            Panel {
                VStack(alignment: .leading, spacing: Metric.medium) {
                    Text("Routines")
                        .sectionLabel()
                    ForEach(startable) { routine in
                        Button {
                            app.practise(routine, context: context, metronome: metronome, listener: listener)
                        } label: {
                            VStack(alignment: .leading, spacing: Metric.small) {
                                HStack(spacing: Metric.medium) {
                                    RoutineSummary(routine: routine)
                                    Spacer(minLength: 0)
                                    Image(systemName: "play.fill")
                                        .font(.caption)
                                }
                                // The routine in code: a block per exercise, as wide as its minutes.
                                CodeStrip(parts: routine.sortedSteps.enumerated().map { index, step in
                                    .init(
                                        id: index, category: step.exercise?.category ?? .other,
                                        weight: Double(step.minutes))
                                })
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(!activeSessions.isEmpty)
                        .hoverPanelRow()
                        .accessibilityHint("Starts the routine")
                        if routine.id != startable.last?.id {
                            Rule()
                        }
                    }
                    if !activeSessions.isEmpty {
                        Text("Finish the running session to start a routine.")
                            .font(.caption)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                }
            }
        }
    }
}

struct RoutineSummary: View {
    let routine: PracticeRoutine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(routine.name.isEmpty ? "Untitled routine" : routine.name)
                .font(.body.weight(.medium))
                .lineLimit(1)
            let count = routine.sortedSteps.count
            Text("\(count) \(count == 1 ? "exercise" : "exercises"), \(Format.duration(TimeInterval(routine.totalMinutes * 60)))")
                .font(.caption)
                .foregroundStyle(Color.tavaSecondary)
        }
    }
}

/// The routines at the top of the Library.
struct LibraryRoutinesSection: View {
    private static let hint = "A routine is a list of exercises with planned minutes. Start it from Today and Tava moves through it for you."
    @Environment(\.modelContext) private var context
    @Environment(\.paneSelection) private var paneSelection
    let routines: [PracticeRoutine]
    var draft: PracticeRoutine? = nil

    var body: some View {
        Section {
            ForEach(routines) { routine in
                PaneLink(value: routine) {
                    RoutineSummary(routine: routine)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        if paneSelection?.wrappedValue == routine.paneID {
                            paneSelection?.wrappedValue = nil
                        }
                        context.delete(routine)
                        context.saveJournal()
                    }
                }
            }
            if let draft {
                PaneLink(value: draft) {
                    Label("New routine", systemImage: "plus")
                        .foregroundStyle(Color.tavaInk)
                }
            } else {
                NavigationLink {
                    RoutineEditorView()
                } label: {
                    Label("New routine", systemImage: "plus")
                        .foregroundStyle(Color.tavaInk)
                }
            }
            #if os(macOS)
            // A Mac list cuts a footer to one line, so here the hint is a row.
            if routines.isEmpty {
                Text(Self.hint)
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #endif
        } header: {
            Text("Routines")
                .sectionLabel()
        } footer: {
            #if os(iOS)
            if routines.isEmpty {
                Text(Self.hint)
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
            }
            #endif
        }
    }
}

/// Edits a routine in place: its name, its steps and their minutes.
struct RoutineEditorView: View {
    @Environment(\.paneSelection) private var paneSelection
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var routine: PracticeRoutine
    @State private var isDraft: Bool
    @State private var isPickerPresented = false
    @FocusState private var isNameFocused: Bool
    @State private var hasAppeared = false

    init(routine: PracticeRoutine? = nil, isDraft: Bool = false) {
        _routine = State(initialValue: routine ?? PracticeRoutine())
        _isDraft = State(initialValue: isDraft || routine == nil)
    }

    private var name: Binding<String> {
        Binding(get: { routine.name }) { value in
            PracticeStore.setRoutineName(value, for: routine, isDraft: &isDraft, context: context)
        }
    }

    var body: some View {
        // Adding a step swaps the editor for the exercise list, the way a session chooses
        // its next exercise, and swaps back.
        ZStack {
            if isPickerPresented {
                ExercisePicker(title: "Add to the routine", onCancel: { withMotion(.quick) { isPickerPresented = false } }) { exercise in
                    withMotion(.quick) { isPickerPresented = false }
                    if isDraft {
                        context.insert(routine)
                        isDraft = false
                    }
                    guard routine.modelContext != nil, !routine.isDeleted else { return }
                    PracticeStore.addStep(exercise, to: routine, context: context)
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(Color.tavaGround)
            } else {
                editor
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        let steps = routine.sortedSteps
        PanelList {
            Section {
                TextField("Name, for example Morning warm-up", text: name)
                    .focused($isNameFocused)
                    #if os(macOS)
                    // In a pane the name field is the heading; make it look like one.
                    .font(.title2.bold())
                    .textFieldStyle(.plain)
                    #endif
            }

            Section {
                ForEach(steps) { step in
                    StepRow(step: step)
                }
                .onMove { source, destination in
                    guard steps == routine.sortedSteps, source.allSatisfy(steps.indices.contains),
                        (0...steps.count).contains(destination)
                    else { return }
                    var moved = steps
                    moved.move(fromOffsets: source, toOffset: destination)
                    PracticeStore.reorder(moved, context: context)
                }
                .onDelete { offsets in
                    guard steps == routine.sortedSteps, offsets.allSatisfy(steps.indices.contains) else { return }
                    var kept = steps
                    for index in offsets {
                        context.delete(steps[index])
                    }
                    kept.remove(atOffsets: offsets)
                    PracticeStore.reorder(kept, context: context)
                }
                Button("Add exercise", systemImage: "plus") {
                    // Otherwise the keyboard comes back over the list when the picker closes.
                    isNameFocused = false
                    withMotion(.quick) { isPickerPresented = true }
                }
                .secondaryAction()
            } header: {
                HStack {
                    Text("Exercises")
                    Spacer()
                    if !steps.isEmpty {
                        Text(Format.duration(TimeInterval(routine.totalMinutes * 60)))
                    }
                }
                .sectionLabel()
            }

            Section {
                Toggle("Move on automatically", isOn: $routine.autoAdvance)
            } footer: {
                Text("Tava plays the routine as one piece: the click keeps going, a voice names the next exercise and counts it in. Turn it off to move on yourself with Next.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
            }

            if !isDraft {
                Section {
                    ConfirmDeleteRow(title: "Delete routine", question: "Delete this routine?") {
                        guard routine.modelContext != nil, !routine.isDeleted else { return }
                        paneSelection?.wrappedValue = nil
                        context.delete(routine)
                        context.saveJournal()
                        if paneSelection == nil { dismiss() }
                    }
                } footer: {
                    Text("Practice already logged stays in the journal.")
                        .font(.footnote)
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
        }
        .readableWidth()
        .navigationTitle(isDraft ? "New routine" : (routine.name.isEmpty ? "Untitled routine" : routine.name))
        .inlineTitle()
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .tavaTrailing) {
                EditButton()
            }
            #endif
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                isNameFocused = false
                app.practise(routine, context: context, metronome: metronome, listener: listener)
            } label: {
                Label("Start routine", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: Platform.actionWidth, minHeight: Platform.actionHeight)
            }
            .buttonStyle(.action)
            .disabled(steps.isEmpty || !activeSessions.isEmpty)
            .pinnedAction()
        }
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            if routine.name.isEmpty { isNameFocused = true }
        }
        .onChange(of: routine.autoAdvance) {
            if routine.modelContext != nil { context.saveJournal() }
        }
    }
}

private struct StepRow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    let step: RoutineStep

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
            : AnyLayout(HStackLayout(spacing: Metric.medium))
        let name = step.exercise?.name ?? "Exercise"
        layout {
            HStack(spacing: Metric.medium) {
                if let exercise = step.exercise {
                    SkillSymbol(category: exercise.category)
                        .font(.subheadline)
                }
                Text(name)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            }
            .accessibilityHidden(true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            ValueStepper(
                text: Format.duration(TimeInterval(step.minutes * 60)),
                value: Binding(get: { step.minutes }, set: { minutes in
                    guard step.modelContext != nil, !step.isDeleted else { return }
                    step.minutes = minutes
                    context.saveJournal()
                }),
                range: 1...180, label: name,
                spokenValue: step.minutes == 1 ? "1 minute" : "\(step.minutes) minutes")
        }
    }
}

/// Keeps a running routine moving while the app is open, whichever screen is showing.
struct RoutineRunner: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(Metronome.self) private var metronome
    let session: PracticeSession?

    func body(content: Content) -> some View {
        // The full-screen cover can suspend the presenting view's task. Only the
        // visible view owns the clock, and it checks immediately on presentation.
        let running = session?.routineRunnerID == PracticeStore.runnerID ? session : nil
        content.task(id: running?.id) {
            guard let running else { return }
            while !Task.isCancelled, running.modelContext != nil {
                if PracticeStore.catchUpRoutine(running, context: context, timerID: PracticeStore.runnerID) > 0 {
                    metronome.followSessionTempo(PracticeStore.currentEntry(of: running)?.bpm)
                    Cue.play()
                }
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
            }
        }
    }
}

/// The short signal that an exercise's time is up.
enum Cue {
    private static var player: AVAudioPlayer?

    static func play() {
        Platform.successHaptic()
        guard !Demo.isSilent, let url = Bundle.main.url(forResource: "digital", withExtension: "wav") else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = 2
        player?.play()
    }
}
