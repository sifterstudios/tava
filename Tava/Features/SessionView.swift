import SwiftData
import SwiftUI

/// The running practice session: pick an exercise, watch the clock, set the tempo.
struct SessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Metronome.self) private var metronome
    /// Inline, the session is a pane in a window instead of a screen of its own.
    var isInline = false
    let onFinish: (SessionSummary) -> Void
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var isPickerPresented = false
    @State private var finishedCount = 0

    private var session: PracticeSession? { activeSessions.first }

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
            if isInline { inline } else { stack }
        }
        .safeAreaInset(edge: .top) { SaveWarning() }
        // Inline, the window's own runner keeps the routine moving.
        .modifier(RoutineRunner(session: isInline ? nil : session))
        .onAppear {
            // Keep the screen on: the phone sits on a stand while both hands are busy.
            Platform.keepScreenAwake(true)
            if !isInline, let session, session.sortedEntries.isEmpty {
                isPickerPresented = true
            }
        }
        // Also covers Practise now from the Library and returning from the standalone click.
        .onChange(of: sessionTempo, initial: true) { _, tempo in
            metronome.followSessionTempo(tempo?.bpm, entryID: tempo?.id)
        }
        .onDisappear {
            Platform.keepScreenAwake(false)
        }
        .tavaFeedback(.success, trigger: finishedCount)
    }

    private var stack: some View {
        NavigationStack {
            Group {
                if let session {
                    sessionBody(session)
                } else {
                    ContentUnavailableView("No session running", systemImage: "music.note")
                }
            }
            .toolbar {
                ToolbarItem(placement: .tavaLeading) {
                    Button("Minimise", systemImage: "chevron.down") { dismiss() }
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
            .sheet(isPresented: $isPickerPresented) {
                ExercisePicker { exercise in
                    start(exercise)
                }
            }
        }
    }

    /// The session as part of a window: its clock and Finish sit above it, and choosing an
    /// exercise happens in place.
    private var inline: some View {
        VStack(spacing: 0) {
            if let session {
                let isFirst = session.sortedEntries.isEmpty
                if !isFirst {
                    // Stays up while choosing what's next: the session is still running.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TimelineView(.periodic(from: .now, by: 1)) { timeline in
                            Text(Format.clock(session.elapsed(at: timeline.date)))
                                .font(.title2.weight(.semibold).monospacedDigit())
                                .accessibilityLabel("Session time \(Format.duration(session.elapsed(at: timeline.date)))")
                        }
                        Text("this session")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Finish session") { finishSession() }
                            .buttonStyle(.raisedQuiet)
                            .disabled(PracticeStore.hasRemoteTimer(session))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    Divider()
                }
                if isFirst || isPickerPresented {
                    ExercisePicker(
                        isInline: true,
                        title: isFirst ? "What are you practising?" : "What's next?",
                        onCancel: { isFirst ? finishSession() : (isPickerPresented = false) }
                    ) { exercise in
                        start(exercise)
                        isPickerPresented = false
                    }
                } else {
                    sessionBody(session)
                }
            }
        }
        .onChange(of: sessionTempo?.id) {
            // Practise now in Library can make the choice while this picker is offscreen.
            // Leave it open when an automatic routine simply advances to its next step.
            if let session, let current = PracticeStore.currentEntry(of: session), current.plannedSeconds == nil {
                isPickerPresented = false
            }
        }
    }

    private func sessionBody(_ session: PracticeSession) -> some View {
        let current = PracticeStore.currentEntry(of: session)
        let finished = session.sortedEntries.filter(\.isFinished).reversed()
        return ScrollView {
            VStack(spacing: 16) {
                if let current {
                    if current.plannedSeconds != nil, session.advancesAutomatically,
                        session.routineRunnerID != PracticeStore.runnerID
                    {
                        Card {
                            VStack(spacing: 8) {
                                Text("To control this routine here, first stop using the timer on your other device.")
                                    .font(.subheadline)
                                Button("Run timer on this device") {
                                    PracticeStore.takeOverRoutine(session, context: context)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                    CurrentEntryCard(
                        entry: current,
                        stepLabel: routineStep(of: session, for: current),
                        nextName: PracticeStore.nextRoutineStep(of: session)?.exercise?.name,
                        onNext: { next(from: current, in: session) },
                        onChoose: { isPickerPresented = true }
                    )
                    .disabled(PracticeStore.hasRemoteTimer(session))
                } else {
                    Card {
                        VStack(spacing: 14) {
                            Image(systemName: "music.note.list")
                                .font(.largeTitle)
                                .foregroundStyle(.tint)
                            Text(prompt(for: session, hasFinished: !finished.isEmpty))
                                .font(.title3.weight(.semibold))
                            Button {
                                isPickerPresented = true
                            } label: {
                                Label("Choose exercise", systemImage: "plus")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                            }
                            .buttonStyle(.raised)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }

                if !finished.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Done this session")
                                .font(.headline)
                                .padding(.bottom, 6)
                            ForEach(Array(finished)) { entry in
                                EntryRow(entry: entry, now: .now, showsChevron: false)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.tavaCanvas)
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
            isPickerPresented = true
        }
    }

    private func start(_ exercise: Exercise) {
        guard let session else { return }
        metronome.updateTrainer()
        PracticeStore.startEntry(for: exercise, in: session, context: context)
        finishedCount += 1
    }

    private func finishSession() {
        metronome.stop()
        if let session {
            if PracticeStore.finishSession(session, context: context) {
                onFinish(SessionSummary(session: session))
            }
        }
        if !isInline { dismiss() }
    }
}

private struct CurrentEntryCard: View {
    #if os(macOS)
    @Environment(AppModel.self) private var app
    #endif
    @Environment(\.modelContext) private var context
    @Environment(Metronome.self) private var metronome
    @AppStorage("trainer.step") private var step = 5
    @AppStorage("trainer.bars") private var bars = 4
    @Bindable var entry: PracticeEntry
    let stepLabel: String?
    let nextName: String?
    let onNext: () -> Void
    let onChoose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Card {
                VStack(spacing: 10) {
                    Label(entry.category.title, systemImage: entry.category.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(entry.category.color)
                    Text(entry.exerciseName)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    // The sticking, or whatever else the drummer wrote down to have at the kit.
                    if let notes = entry.exercise?.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        Text(Format.clock(entry.elapsed(at: timeline.date)))
                            .font(.system(size: 64, weight: .bold, design: .default))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .opacity(entry.isRunning ? 1 : 0.45)
                            .accessibilityLabel("Exercise time \(Format.duration(entry.elapsed(at: timeline.date)))")
                        if let planned = entry.plannedSeconds, let stepLabel {
                            let elapsed = entry.elapsed(at: timeline.date)
                            VStack(spacing: 6) {
                                ProgressView(value: min(elapsed, planned), total: planned)
                                Text("\(stepLabel) · \(Format.clock(max(0, planned - elapsed))) left of \(Format.duration(planned))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(stepLabel), \(Format.duration(max(0, planned - elapsed))) left")
                        }
                    }
                    HStack(spacing: 12) {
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
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                        }
                        .buttonStyle(.raisedQuiet)

                        Button(action: onNext) {
                            Label("Next", systemImage: "forward.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                        }
                        .buttonStyle(.raised)
                    }
                    if entry.plannedSeconds != nil {
                        HStack {
                            if let nextName {
                                Text("Next: \(nextName)")
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Choose another", action: onChoose)
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            Card {
                tempo
            }

            Card {
                VStack(spacing: 6) {
                    Text("How is it going?")
                        .font(.headline)
                    RatingPicker(rating: $entry.rating)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: entry.rating) { context.saveJournal() }
    }

    @ViewBuilder
    private var tempo: some View {
        if let bpm = entry.bpm {
            VStack(spacing: 14) {
                HStack {
                    Text("Tempo")
                        .font(.headline)
                    Spacer()
                    if let target = entry.exercise?.targetBPM {
                        Text("Target \(target)")
                            .font(.subheadline)
                            .foregroundStyle(bpm >= target ? Color.green : Color.secondary)
                    }
                    Menu {
                        Picker("Clicks per beat", selection: Binding(
                            get: { metronome.subdivision },
                            set: { metronome.setSubdivision($0) }
                        )) {
                            ForEach(Subdivision.allCases) { Text($0.title).tag($0) }
                        }
                        Button("No tempo for this", systemImage: "xmark", role: .destructive) {
                            metronome.stop()
                            entry.bpm = nil
                            context.saveJournal()
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Tempo options")
                }
                BPMStepper(bpm: bpm) { setBPM($0) }
                #if os(macOS)
                // The desk stays mounted under a day. Only its visible dots need the audio clock.
                BeatDots(paused: !app.isSessionDeskVisible)
                #else
                BeatDots()
                #endif
                HStack(spacing: 12) {
                    Button {
                        if let tapped = metronome.tapTempo() {
                            entry.bpm = tapped
                            context.saveJournal()
                        }
                    } label: {
                        Label("Tap", systemImage: "hand.tap")
                            .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                    }
                    .buttonStyle(.raisedQuiet)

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
                    .buttonStyle(.raised(tint: .tavaViolet))
                }
                .font(.subheadline.weight(.semibold))
                trainerRow(bpm: bpm)
                if Listener.isAvailable {
                    Divider()
                    ListenPanel(entry: entry)
                }
            }
        } else {
            Button {
                setBPM(PracticeStore.startingTempo(target: entry.exercise?.targetBPM) ?? metronome.bpm)
            } label: {
                VStack(spacing: 2) {
                    Label("Add tempo", systemImage: "metronome")
                        .font(.headline)
                    if let target = entry.exercise?.targetBPM {
                        Text("Target \(target) BPM")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.tavaViolet)
        }
    }

    /// Offers to speed up to the exercise's target, or shows that it is happening.
    @ViewBuilder
    private func trainerRow(bpm: Int) -> some View {
        if let trainer = metronome.trainer {
            HStack {
                Label("Speeding up to \(trainer.target) (+\(trainer.step) BPM)", systemImage: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(Color.tavaViolet)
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
            .foregroundStyle(Color.tavaViolet)
        }
    }

    private func setBPM(_ value: Int) {
        let clamped = Metronome.clamp(value)
        entry.bpm = clamped
        metronome.setBPM(clamped)
        context.saveJournal()
    }
}
