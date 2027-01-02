import SwiftData
import SwiftUI

/// A free-practice chooser belongs to one pause. A later exercise or a resume on
/// another device supersedes it, even if the same session is still on screen.
struct FreePracticeChoice {
    private let sessionID: UUID
    private let entryID: UUID
    private let elapsed: TimeInterval
    private let resumeOnCancel: Bool

    init?(
        entry: PracticeEntry, in session: PracticeSession, context: ModelContext,
        metronome: Metronome? = nil, now: Date = .now
    ) {
        guard session.modelContext != nil, !session.isDeleted, session.endedAt == nil,
            PracticeStore.currentEntry(of: session) === entry, entry.plannedSeconds == nil
        else { return nil }
        sessionID = session.id
        entryID = entry.id
        resumeOnCancel = entry.isRunning
        if resumeOnCancel { PracticeStore.pauseCurrent(in: session, context: context, now: now) }
        elapsed = entry.accumulated
        // Leave the click playing, but stop raising the recorded tempo while choosing.
        if let metronome, metronome.trainer?.entryID == entryID { metronome.holdTempo() }
    }

    func isCurrent(in session: PracticeSession?) -> Bool {
        guard let session, session.modelContext != nil, !session.isDeleted, session.endedAt == nil,
            session.id == sessionID, let entry = PracticeStore.currentEntry(of: session)
        else { return false }
        return entry.id == entryID && !entry.isRunning && entry.plannedSeconds == nil && entry.accumulated == elapsed
    }

    func cancel(in session: PracticeSession?, now: Date = .now) {
        guard resumeOnCancel, let session, isCurrent(in: session),
            let entry = PracticeStore.currentEntry(of: session), let context = session.modelContext
        else { return }
        PracticeStore.resume(entry, now: now)
        context.saveJournal()
    }
}

/// The running practice session: pick an exercise, watch the clock, set the tempo.
struct SessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Metronome.self) private var metronome
    @Environment(AppModel.self) private var app
    /// Inline, the session is a pane in a window instead of a screen of its own.
    var isInline = false
    let onFinish: (SessionSummary) -> Void
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalClass
    @State private var isLandscapeWide = false
    @State private var isPickerPresented = false
    @State private var freeChoice: FreePracticeChoice?
    @State private var summary: SessionSummary?
    @State private var finishedCount = 0

    private var session: PracticeSession? { activeSessions.first }

    /// The session as its own screen on a tablet in landscape. The Mac's desk is a column.
    private var isWide: Bool { !isInline && sizeClass == .regular && verticalClass == .regular && isLandscapeWide }

    private struct SessionTempo: Equatable {
        let id: UUID
        let bpm: Int?
    }

    private var sessionTempo: SessionTempo? {
        guard let session, let entry = PracticeStore.currentEntry(of: session) else { return nil }
        return SessionTempo(id: entry.id, bpm: entry.bpm)
    }

    var body: some View {
        Group {
            if app.guide.isActive {
                GuidedView(isInline: isInline) { if !isInline { dismiss() } }
            } else if isInline {
                inline
            } else {
                stack
            }
        }
        .safeAreaInset(edge: .top) { SaveWarning() }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 900 } action: { isLandscapeWide = $0 }
        // Inline, the window's own runner keeps the routine moving.
        .modifier(RoutineRunner(session: isInline || app.guide.isActive ? nil : session))
        .onAppear {
            // Keep the screen on: the phone sits on a stand while both hands are busy.
            Platform.keepScreenAwake(true)
        }
        // Also covers Practise now from the Library and returning from the standalone click.
        .onChange(of: sessionTempo, initial: true) { _, tempo in
            metronome.followSessionTempo(tempo?.bpm, entryID: tempo?.id)
        }
        .onChange(of: freeChoice?.isCurrent(in: session)) { _, current in
            if current == false { closeChooser() }
        }
        .onDisappear {
            Platform.keepScreenAwake(false)
        }
        .tavaFeedback(.success, trigger: finishedCount)
    }

    private var stack: some View {
        NavigationStack {
            // A container of its own, so the chooser, the session and the summary can
            // cross-fade. As the stack's root itself they would cut.
            ZStack {
                if let summary {
                    // The session screen turns into its own summary. Done leaves it.
                    SessionSummaryView(summary: summary) { dismiss() }
                } else if let session {
                    if session.sortedEntries.isEmpty || isPickerPresented {
                        // Choosing happens here, in the session, with its clock still in the bar.
                        let isFirst = session.sortedEntries.isEmpty
                        ExercisePicker(
                            title: isFirst ? "What are you practising?" : "What's next?",
                            onCancel: isFirst ? nil : { cancelChoosing() }
                        ) { exercise in
                            start(exercise)
                        }
                        // A column on a tablet, not a list as wide as the screen.
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                        .background(Color.tavaGround)
                    } else {
                        sessionBody(session)
                    }
                } else {
                    ContentUnavailableView("No session running", systemImage: "music.note")
                }
            }
            // What comes in can be used at once. The animation belongs to the container and
            // not to the call that changes the state, so it shares one update with the
            // journal: a finished session goes straight to its summary.
            .motion(.quick, value: isPickerPresented)
            .motion(.swap, value: summary)
            #if os(iOS)
            .toolbar(summary == nil ? .automatic : .hidden, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .tavaLeading) {
                    if let session, session.sortedEntries.isEmpty {
                        Button("Cancel", systemImage: "xmark") {
                            // The first picker has no running exercise to minimise.
                            guard session.modelContext != nil, !session.isDeleted, session.sortedEntries.isEmpty else { return }
                            PracticeStore.finishSession(session, context: context)
                            dismiss()
                        }
                    } else {
                        Button("Minimise", systemImage: "chevron.down") { dismiss() }
                    }
                }
                ToolbarItem(placement: .principal) {
                    if let session {
                        TimelineView(.periodic(from: .now, by: 1)) { timeline in
                            Text(Format.clock(session.elapsed(at: timeline.date)))
                                .font(.headline.monospacedDigit())
                                .accessibilityLabel("Session time \(Format.duration(session.elapsed(at: timeline.date)))")
                        }
                    }
                }
                ToolbarItem(placement: .tavaTrailing) {
                    Button("Finish") { finishSession() }
                        .fontWeight(.semibold)
                        .disabled(session.map { PracticeStore.hasRemoteTimer($0) } ?? false)
                }
            }
            .inlineTitle()
        }
    }

    /// The session as part of a window: its clock and Finish sit above it, and choosing an
    /// exercise happens in place.
    private var inline: some View {
        VStack(spacing: 0) {
            if let session {
                let isFirst = session.sortedEntries.isEmpty
                if !isFirst {
                    // The clock stays visible while choosing and shows only played time.
                    HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
                        TimelineView(.periodic(from: .now, by: 1)) { timeline in
                            Text(Format.clock(session.elapsed(at: timeline.date)))
                                .font(.title2.weight(.semibold).monospacedDigit())
                                .accessibilityLabel("Session time \(Format.duration(session.elapsed(at: timeline.date)))")
                        }
                        Text("this session")
                            .font(.subheadline)
                            .foregroundStyle(Color.tavaSecondary)
                        Spacer()
                        Button("Finish session") { finishSession() }
                            .buttonStyle(.actionQuiet)
                            .disabled(PracticeStore.hasRemoteTimer(session))
                    }
                    .padding(.horizontal, Metric.large)
                    .padding(.vertical, Metric.medium)
                    Rule()
                }
                if isFirst || isPickerPresented {
                    ExercisePicker(
                        title: isFirst ? "What are you practising?" : "What's next?",
                        onCancel: { isFirst ? finishSession() : cancelChoosing() }
                    ) { exercise in
                        start(exercise)
                    }
                } else {
                    sessionBody(session)
                }
            }
        }
        .motion(.quick, value: isPickerPresented)
        .onChange(of: sessionTempo?.id) {
            // Practise now in Library can make the choice while this picker is offscreen.
            // Leave it open when an automatic routine simply advances to its next step.
            if let session, let current = PracticeStore.currentEntry(of: session), current.plannedSeconds == nil {
                closeChooser()
            }
        }
    }

    private func sessionBody(_ session: PracticeSession) -> some View {
        let current = PracticeStore.currentEntry(of: session)
        let finished = session.sortedEntries.filter(\.isFinished).reversed()
        return ScrollView {
            VStack(spacing: Metric.large) {
                // One exercise alone is not a sequence: a strip of one would be a bar of colour.
                let parts = CodeStrip.parts(for: session, now: .now)
                if parts.count > 1 {
                    // Only free practice changes its proportions as the clock runs.
                    let growing = current?.isRunning == true && current?.plannedSeconds == nil && !finished.isEmpty
                    if growing {
                        TimelineView(.periodic(from: .now, by: 30)) { timeline in
                            CodeStrip(parts: CodeStrip.parts(for: session, now: timeline.date))
                        }
                    } else {
                        CodeStrip(parts: parts)
                    }
                }
                if let current {
                    if current.plannedSeconds != nil, session.advancesAutomatically,
                        session.routineRunnerID != PracticeStore.runnerID
                    {
                        Panel {
                            VStack(spacing: Metric.small) {
                                Text("To control this routine here, first stop using the timer on your other device.")
                                    .font(.subheadline)
                                Button("Run timer on this device") {
                                    PracticeStore.takeOverRoutine(session, context: context)
                                }
                                .buttonStyle(.action)
                            }
                        }
                    }
                    CurrentEntryPanel(
                        entry: current,
                        stepLabel: routineStep(of: session, for: current),
                        nextName: PracticeStore.nextRoutineStep(of: session)?.exercise?.name,
                        onNext: { next(from: current, in: session) },
                        onChoose: { isPickerPresented = true },
                        isWide: isWide
                    )
                    .disabled(PracticeStore.hasRemoteTimer(session))
                } else {
                    Panel {
                        VStack(spacing: 14) {
                            Image(systemName: "music.note.list")
                                .font(.largeTitle)
                                .foregroundStyle(Color.tavaInk)
                            Text(prompt(for: session, hasFinished: !finished.isEmpty))
                                .font(.title3.weight(.semibold))
                            Button {
                                isPickerPresented = true
                            } label: {
                                Label("Choose exercise", systemImage: "plus")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                            }
                            .buttonStyle(.action)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Metric.medium)
                    }
                }

                if !finished.isEmpty {
                    Panel {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Done this session")
                                .sectionLabel()
                                .padding(.bottom, Metric.small)
                            let done = Array(finished)
                            ForEach(Array(done.enumerated()), id: \.element.id) { index, entry in
                                EntryRow(
                                    entry: entry, now: .now, showsChevron: false,
                                    isLast: index == done.count - 1)
                                    .transition(.opacity)
                            }
                        }
                    }
                }
            }
            .padding(Metric.large)
            .frame(maxWidth: isWide ? 1100 : 640)
            .frame(maxWidth: .infinity)
            // What was just finished takes its row under the exercise that follows.
            .motion(.unfold, value: finished.count)
        }
        .background(Color.tavaGround)
    }

    /// "Step 2 of 5" while the current entry is one of the routine's planned steps.
    private func routineStep(of session: PracticeSession, for entry: PracticeEntry) -> String? {
        guard entry.plannedSeconds != nil, let ids = session.orderedStepIDs,
            ids.indices.contains(session.routinePosition)
        else { return nil }
        return "Step \(session.routinePosition + 1) of \(ids.count)"
    }

    private func prompt(for session: PracticeSession, hasFinished: Bool) -> String {
        if session.orderedStepIDs != nil, PracticeStore.nextRoutineStep(of: session) == nil, hasFinished {
            return "Routine complete"
        }
        return hasFinished ? "What's next?" : "What are you practising?"
    }

    /// In a routine, Next goes straight to the next step. Otherwise it asks what to practise.
    private func next(from entry: PracticeEntry, in session: PracticeSession) {
        guard PracticeStore.currentEntry(of: session) === entry else { return }
        if entry.plannedSeconds != nil {
            PracticeStore.advanceRoutine(session, context: context)
            finishedCount += 1
        } else {
            guard let choice = FreePracticeChoice(
                entry: entry, in: session, context: context, metronome: metronome)
            else { return }
            freeChoice = choice
            isPickerPresented = true
        }
    }

    private func closeChooser() {
        isPickerPresented = false
        freeChoice = nil
    }

    private func cancelChoosing() {
        freeChoice?.cancel(in: session)
        closeChooser()
    }

    private func start(_ exercise: Exercise) {
        defer { closeChooser() }
        guard let session, session.modelContext != nil, !session.isDeleted, session.endedAt == nil,
            isPickerPresented || session.sortedEntries.isEmpty, freeChoice?.isCurrent(in: session) != false,
            exercise.modelContext != nil, !exercise.isDeleted, !exercise.isArchived
        else { return }
        metronome.updateTrainer()
        PracticeStore.startEntry(for: exercise, in: session, context: context)
        finishedCount += 1
    }

    private func finishSession() {
        guard freeChoice?.isCurrent(in: session) != false else {
            closeChooser()
            return
        }
        closeChooser()
        metronome.stop()
        if let session {
            if PracticeStore.finishSession(session, context: context) {
                let finished = SessionSummary(session: session)
                // In a window the desk shows the summary; on its own screen the session does.
                if isInline {
                    onFinish(finished)
                } else {
                    Platform.keepScreenAwake(false)
                    summary = finished
                }
                return
            }
        }
        if !isInline { dismiss() }
    }
}

extension CodeStrip {
    /// Entries keep the categories and planned times they started with. Only upcoming
    /// steps come from the editable routine, in the order captured when it began.
    static func parts(for session: PracticeSession, now: Date) -> [Part] {
        var parts = session.sortedEntries.enumerated().map { index, entry in
            Part(id: index, category: entry.category, weight: entry.plannedSeconds ?? entry.elapsed(at: now))
        }
        guard PracticeStore.currentEntry(of: session)?.plannedSeconds != nil,
            let ids = session.orderedStepIDs, ids.indices.contains(session.routinePosition),
            let routine = session.routine
        else { return parts }

        let steps = Dictionary(routine.sortedSteps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in ids.dropFirst(session.routinePosition + 1) {
            guard let step = steps[id], let exercise = step.exercise else { continue }
            parts.append(Part(id: parts.count, category: exercise.category, weight: Double(step.minutes) * 60, isAhead: true))
        }
        return parts
    }
}

private struct CurrentEntryPanel: View {
    #if os(macOS)
    @Environment(AppModel.self) private var app
    #endif
    @Environment(\.modelContext) private var context
    @Environment(Metronome.self) private var metronome
    @AppStorage("trainer.step") private var step = 5
    @AppStorage("trainer.bars") private var bars = 4
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var entry: PracticeEntry
    let stepLabel: String?
    let nextName: String?
    let onNext: () -> Void
    let onChoose: () -> Void
    /// Two columns, where the screen is wide enough for both.
    var isWide = false

    var body: some View {
        // Keep Listen mounted while a tablet rotates. Replacing its view ends a take.
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: Metric.section))
            : AnyLayout(VStackLayout(spacing: Metric.large))
        layout {
            clock
            Panel(ruled: !isWide) { VStack(spacing: 14) { tempo } }
        }
    }

    private var clock: some View {
        VStack(spacing: Metric.large) {
            Panel(ruled: false) {
                VStack(alignment: .leading, spacing: Metric.medium) {
                    // What is being played: its name, then its skill area, then the clock.
                    // A new exercise rises into place, as it does in a guided session, so a
                    // glance shows that the page has turned. The clock itself never moves.
                    VStack(alignment: .leading, spacing: Metric.medium) {
                        Text(entry.exerciseName)
                            .font(.title.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Metric.small) {
                            CodeBlock(color: entry.category.color)
                            Label(entry.category.title, systemImage: entry.category.symbol)
                                .font(.subheadline)
                                .foregroundStyle(Color.tavaSecondary)
                        }
                        // The sticking, or whatever else the drummer wrote down to have at the kit.
                        if let notes = entry.exercise?.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.callout.monospaced())
                                .foregroundStyle(Color.tavaSecondary)
                                .lineLimit(3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(entry.id)
                    .transition(.nextExercise(reduced: reduceMotion))
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        // One column, so the clock stays on the left edge when a routine adds its meter.
                        VStack(alignment: .leading, spacing: Metric.medium) {
                            Text(Format.clock(entry.elapsed(at: timeline.date)))
                                .font(.figure(84))
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                                // Digits are replaced, never blended: the clock reads at any instant.
                                .contentTransition(.identity)
                                .opacity(entry.isRunning ? 1 : 0.55)
                                .motion(.swap, value: entry.isRunning)
                                .accessibilityLabel("Exercise time \(Format.duration(entry.elapsed(at: timeline.date)))")
                            if let planned = entry.plannedSeconds, let stepLabel {
                                let elapsed = entry.elapsed(at: timeline.date)
                                VStack(alignment: .leading, spacing: Metric.small) {
                                    LineMeter(value: elapsed / planned, color: entry.category.color)
                                    Text("\(stepLabel) · \(Format.clock(max(0, planned - elapsed))) left of \(Format.duration(planned))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Color.tavaSecondary)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(stepLabel), \(Format.duration(max(0, planned - elapsed))) left")
                            }
                        }
                    }
                    let controls = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: Metric.medium))
                        : AnyLayout(HStackLayout(spacing: Metric.medium))
                    controls {
                        Button {
                            if entry.isRunning, let session = entry.session {
                                PracticeStore.pauseCurrent(in: session, context: context)
                                metronome.stop()
                            } else {
                                PracticeStore.resume(entry)
                                context.saveJournal()
                            }
                        } label: {
                            Label(entry.isRunning ? "Pause" : "Resume", systemImage: entry.isRunning ? "pause.fill" : "play.fill")
                                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                                .font(.headline)
                                .lineLimit(1)
                                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                                .frame(minHeight: Platform.height(40))
                        }
                        .buttonStyle(.actionQuiet)

                        Button(action: onNext) {
                            // Sticks in hand: the way onwards is the largest target on the screen.
                            Label(nextName.map { "Next: \($0)" } ?? "Next", systemImage: "forward.fill")
                                .font(.headline)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                .frame(maxWidth: .infinity, minHeight: Platform.height(40))
                        }
                        .buttonStyle(.action)
                    }
                    .motion(.swap, value: entry.isRunning)
                    // Felt under the finger, so pausing needs no second look.
                    .tavaFeedback(.impact(weight: .light), trigger: entry.isRunning)
                    if entry.plannedSeconds != nil {
                        Button("Choose another exercise", action: onChoose)
                            .secondaryAction()
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .frame(maxWidth: .infinity)
                .motion(.page, value: entry.id)
            }
        }
    }

    @ViewBuilder
    private var tempo: some View {
        if let bpm = entry.bpm {
            VStack(spacing: 14) {
                HStack {
                    Text("Tempo")
                        .sectionLabel()
                    Spacer()
                    if let target = entry.exercise?.targetBPM {
                        Label("Target \(target)", systemImage: bpm >= target ? "checkmark" : "flag")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(bpm >= target ? Color.tavaGain : Color.tavaSecondary)
                    }
                    Menu {
                        Button("No tempo for this", systemImage: "xmark", role: .destructive) {
                            metronome.stop()
                            entry.editableBPM = nil
                            context.saveJournal()
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Tempo options")
                }
                // Beside the clock there is room for the whole ring. Under it, the top of the
                // ring keeps the beats and the click's button on the first screen.
                TempoDial(bpm: bpm, isArc: !isWide) { value in
                    // A routine may advance or the tempo may be removed before release.
                    guard !entry.isDeleted, !entry.isFinished, entry.bpm != nil else { return }
                    setBPM(value)
                }
                .id(entry.id)
                SubdivisionPicker()
                #if os(macOS)
                // The desk stays mounted under a day. Only its visible dots need the audio clock.
                BeatDots(paused: !app.isSessionDeskVisible)
                #else
                BeatDots()
                #endif
                HStack(spacing: Metric.medium) {
                    Button {
                        if let tapped = metronome.tapTempo() {
                            entry.editableBPM = tapped
                            context.saveJournal()
                        }
                    } label: {
                        Label("Tap", systemImage: "hand.tap")
                            .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                    }
                    .buttonStyle(.actionQuiet)

                    Button {
                        if !metronome.isPlaying { metronome.setBPM(bpm) }
                        metronome.toggle()
                    } label: {
                        Label(
                            metronome.isPlaying ? "Stop click" : "Start click",
                            systemImage: metronome.isPlaying ? "stop.fill" : "metronome.fill"
                        )
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                    }
                    // Next is the one solid action in a session; the click is an outline.
                    .buttonStyle(.actionQuiet)
                }
                .font(.subheadline.weight(.semibold))
                trainerRow(bpm: bpm)
                SessionGuidance(entry: entry, apply: setBPM)
                if Listener.isAvailable {
                    Rule()
                    ListenPanel(entry: entry)
                }
            }
        } else {
            SessionGuidance(entry: entry, apply: setBPM)
            Button {
                setBPM(PracticeStore.startingTempo(target: entry.exercise?.targetBPM) ?? metronome.bpm)
            } label: {
                VStack(spacing: 2) {
                    Label("Add tempo", systemImage: "metronome")
                        .font(.headline)
                    if let target = entry.exercise?.targetBPM {
                        Text("Target \(target) BPM")
                            .font(.footnote)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.tavaInk)
        }
    }

    /// Offers to speed up to the exercise's target, or shows that it is happening.
    @ViewBuilder
    private func trainerRow(bpm: Int) -> some View {
        if let trainer = metronome.trainer {
            HStack {
                Label("Speeding up to \(trainer.target) (+\(trainer.step) BPM)", systemImage: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(Color.tavaInk)
                Spacer()
                Button("Stay here") { metronome.holdTempo() }
            }
            .font(.footnote.weight(.semibold))
        } else if let target = entry.exercise?.targetBPM, target > bpm {
            TrainerStepNotice(bpm: bpm, target: target, step: step)
            Button {
                metronome.setBPM(bpm)
                metronome.startTrainer(to: target, step: step, bars: bars, entry: entry)
            } label: {
                Label("Speed up gradually to \(target)", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.tavaInk)
        }
    }

    private func setBPM(_ value: Int) {
        let clamped = Metronome.clamp(value)
        entry.editableBPM = clamped
        metronome.setBPM(clamped)
        context.saveJournal()
    }
}

/// Keep the history lookup outside the timer and the live microphone display.
private struct SessionGuidance: View {
    let entry: PracticeEntry
    let apply: (Int) -> Void

    var body: some View {
        let pattern = Score.pattern(named: entry.exerciseName, notes: entry.exercise?.notes ?? "")
        let guidance = entry.exercise?.guidance(for: pattern)
        if let pattern {
            if entry.bpm != nil { Rule() }
            NotationPanel(pattern: pattern, stored: guidance?.timing ?? entry.noteTiming)
        }
        if let advice = guidance?.advice {
            if entry.bpm != nil || pattern != nil { Rule() }
            AdvicePanel(advice: advice, current: entry.bpm, apply: apply)
        }
        if entry.bpm == nil && (pattern != nil || guidance?.advice != nil) { Rule() }
    }
}
