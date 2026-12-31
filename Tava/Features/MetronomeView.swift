import SwiftUI

struct MetronomeView: View {
    @Environment(Metronome.self) private var metronome
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    BeatDots()
                    BPMStepper(bpm: metronome.bpm) { metronome.setBPM($0) }
                    Slider(
                        value: Binding(
                            get: { Double(metronome.bpm) },
                            set: { metronome.setBPM(Int($0.rounded())) }
                        ),
                        in: Double(Metronome.bpmRange.lowerBound)...Double(Metronome.bpmRange.upperBound)
                    )
                    .tint(.tavaTempo)
                    .accessibilityLabel("Tempo")
                    .accessibilityValue("\(metronome.bpm) beats per minute")

                    SubdivisionPicker()

                    HStack(spacing: 12) {
                        Button {
                            metronome.tapTempo()
                        } label: {
                            Label("Tap", systemImage: "hand.tap")
                                .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                        }
                        .buttonStyle(.actionQuiet)

                        Menu {
                            Picker("Beats per bar", selection: Binding(
                                get: { metronome.beatsPerBar },
                                set: { metronome.setBeatsPerBar($0) }
                            )) {
                                ForEach(1...12, id: \.self) { beats in
                                    Text("\(beats) beats").tag(beats)
                                }
                            }
                        } label: {
                            Label("\(metronome.beatsPerBar) per bar", systemImage: "square.grid.3x1.below.line.grid.1x2")
                                .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                        }
                        .buttonStyle(.actionQuiet)
                    }
                    .font(.subheadline.weight(.semibold))

                    Button {
                        metronome.toggle()
                    } label: {
                        Label(metronome.isPlaying ? "Stop" : "Start", systemImage: metronome.isPlaying ? "stop.fill" : "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: Platform.height(36))
                    }
                    .buttonStyle(.action(fill: .tavaTempoFill))

                    TrainerCard(suggestedTarget: nil)
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Metronome")
            .inlineTitle()
            #if os(iOS)
            // On the Mac the metronome is a window with its own close button.
            .toolbar {
                ToolbarItem(placement: .tavaDone) {
                    Button("Done") { dismiss() }
                }
            }
            #endif
        }
    }
}

struct SubdivisionPicker: View {
    @Environment(Metronome.self) private var metronome

    var body: some View {
        Picker("Clicks per beat", selection: Binding(
            get: { metronome.subdivision },
            set: { metronome.setSubdivision($0) }
        )) {
            ForEach(Subdivision.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// One dot per beat in the bar. The sounding beat lights up, read from the audio clock.
/// Tapping a dot steps that beat through normal, accented and silent.
struct BeatDots: View {
    @Environment(Metronome.self) private var metronome

    var paused = false

    var body: some View {
        TimelineView(.animation(paused: paused || !metronome.isPlaying)) { _ in
            let current = metronome.currentBeat()
            let count = metronome.accents.count
            ViewThatFits(in: .horizontal) {
                row(0..<count, current: current)
                VStack(spacing: 0) {
                    let split = (count + 1) / 2
                    row(0..<split, current: current)
                    row(split..<count, current: current)
                }
            }
        }
        .tavaFeedback(.selection, trigger: metronome.accents)
    }

    private func row(_ beats: Range<Int>, current: Int?) -> some View {
        let accents = metronome.accents
        return HStack(spacing: 0) {
            ForEach(beats, id: \.self) { beat in
                let accent = accents[beat]
                Button {
                    metronome.cycleAccent(beat: beat)
                } label: {
                    dot(accent, isSounding: beat == current)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Beat \(beat + 1)")
                .accessibilityValue(accent.title)
                .accessibilityHint("Changes how loud this beat is")
            }
        }
    }

    @ViewBuilder
    private func dot(_ accent: BeatAccent, isSounding: Bool) -> some View {
        let color = isSounding ? Color.tavaTempo : Color.secondary
        switch accent {
        case .accent:
            Circle().fill(color).frame(width: 18, height: 18)
                .scaleEffect(isSounding ? 1.25 : 1)
        case .normal:
            Circle().fill(color).frame(width: 11, height: 11)
                .scaleEffect(isSounding ? 1.25 : 1)
        case .mute:
            Circle().strokeBorder(color, lineWidth: 1.5).frame(width: 11, height: 11)
        }
    }
}

/// Explain when the ramp needs a larger step than the saved preference.
struct TrainerStepNotice: View {
    @Environment(Metronome.self) private var metronome
    let bpm: Int
    let target: Int
    let step: Int

    var body: some View {
        let actual = Metronome.affordableStep(
            from: bpm, to: Metronome.clamp(target), step: step, beats: metronome.beatsPerBar)
        if actual > step {
            Text("For this range and bar length, the step will be +\(actual) BPM.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Sets up and runs the tempo trainer: the click speeds up by itself towards a target.
struct TrainerCard: View {
    @Environment(Metronome.self) private var metronome
    @AppStorage("trainer.target") private var storedTarget = 140
    @AppStorage("trainer.step") private var step = 5
    @AppStorage("trainer.bars") private var bars = 4

    /// The exercise's target tempo when shown in a session.
    let suggestedTarget: Int?

    private var target: Int { suggestedTarget ?? storedTarget }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Speed up gradually", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline)
            if let trainer = metronome.trainer {
                Text("Going up \(trainer.step) BPM every \(trainer.bars) \(trainer.bars == 1 ? "bar" : "bars") to \(trainer.target).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(
                    value: Double(min(metronome.bpm, trainer.target)),
                    total: Double(trainer.target))
                    .tint(.tavaTempo)
                Button("Stay at this tempo") { metronome.holdTempo() }
                    .font(.subheadline.weight(.semibold))
            } else {
                if suggestedTarget == nil {
                    Stepper(value: $storedTarget, in: Metronome.bpmRange, step: 5) {
                        LabeledContent("Up to", value: "\(storedTarget) BPM")
                    }
                }
                HStack {
                    Picker("Step", selection: $step) {
                        ForEach([1, 2, 5, 10], id: \.self) { Text("+\($0) BPM").tag($0) }
                    }
                    Spacer()
                    Picker("Every", selection: $bars) {
                        ForEach([1, 2, 4, 8, 16], id: \.self) { Text("every \($0) \($0 == 1 ? "bar" : "bars")").tag($0) }
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                TrainerStepNotice(bpm: metronome.bpm, target: target, step: step)
                Button {
                    metronome.startTrainer(to: target, step: step, bars: bars)
                } label: {
                    Label("Speed up to \(target)", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.actionQuiet)
                .disabled(target <= metronome.bpm)
                if target <= metronome.bpm {
                    Text("The tempo is already at or above \(target).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tavaWell, in: Surface.well)
    }
}
