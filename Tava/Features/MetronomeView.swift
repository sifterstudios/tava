import SwiftUI

struct MetronomeView: View {
    @Environment(Metronome.self) private var metronome

    /// A screen to go into and back out of on iPhone and iPad, a window on the Mac.
    var body: some View {
            ScrollView {
                VStack(spacing: 20) {
                    BeatDots()
                    TempoDial(bpm: metronome.bpm) { metronome.setBPM($0) }
                    SubdivisionPicker()

                    HStack(spacing: Metric.medium) {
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
                    .buttonStyle(.action)

                    TrainerPanel()
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color.tavaGround)
            .navigationTitle("Metronome")
            .inlineTitle()
    }
}

/// The clicks inside each beat, as four small drawn notes. One tap chooses one; a tap on
/// the chosen one goes back to plain beats.
struct SubdivisionPicker: View {
    @Environment(Metronome.self) private var metronome
    /// The notes are drawn, so they grow with the text size by hand, up to what four fit.
    @ScaledMetric(relativeTo: .body) private var scale = 1.3

    var body: some View {
        let size = min(scale, 2)
        HStack(spacing: Metric.tight) {
            ForEach(Subdivision.allCases) { subdivision in
                let isChosen = subdivision == metronome.subdivision
                Button {
                    metronome.setSubdivision(metronome.subdivision.tapped(subdivision))
                } label: {
                    VStack(spacing: Metric.small) {
                        SubdivisionGlyph(subdivision: subdivision, scale: size)
                            .foregroundStyle(isChosen ? Color.tavaInk : Color.tavaSecondary)
                        Rectangle()
                            .fill(isChosen ? Color.tavaInk : Color.clear)
                            .frame(width: 28 * size, height: Metric.liveLine)
                    }
                    .frame(width: max(Platform.height(56, mac: 44), 40 * size), height: max(Platform.minimumTarget, 22 * size + 20))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(subdivision.title)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Clicks per beat")
        .tavaFeedback(.selection, trigger: metronome.subdivision)
    }
}

/// One beat filled with its clicks: a quarter note, two eighths, a triplet, four
/// sixteenths. Drawn as the notation draws them, in the colour of the text around it.
struct SubdivisionGlyph: View {
    let subdivision: Subdivision
    var scale: CGFloat = 1.3

    var body: some View {
        Canvas { context, size in
            let ink = GraphicsContext.Shading.foreground
            let notes = subdivision.rawValue
            let head = CGSize(width: 6, height: 4.5)
            let gap: CGFloat = notes == 4 ? 7 : 9
            let width = CGFloat(notes - 1) * gap + head.width
            let left = (size.width - width) / 2
            let bottom = size.height - 1
            let top: CGFloat = 6
            for note in 0..<notes {
                let x = left + CGFloat(note) * gap
                var oval = Path(ellipseIn: CGRect(x: x, y: bottom - head.height, width: head.width, height: head.height))
                oval = oval.applying(CGAffineTransform(translationX: -(x + head.width / 2), y: -(bottom - head.height / 2))
                    .concatenating(CGAffineTransform(rotationAngle: -0.35))
                    .concatenating(CGAffineTransform(translationX: x + head.width / 2, y: bottom - head.height / 2)))
                context.fill(oval, with: ink)
                var stem = Path()
                stem.move(to: CGPoint(x: x + head.width - 0.6, y: bottom - head.height / 2))
                stem.addLine(to: CGPoint(x: x + head.width - 0.6, y: top))
                context.stroke(stem, with: ink, lineWidth: 1.2)
            }
            if notes > 1 {
                let from = left + head.width - 1.2, to = left + width
                context.fill(Path(CGRect(x: from, y: top, width: to - from, height: 2.5)), with: ink)
                if notes == 4 {
                    context.fill(Path(CGRect(x: from, y: top + 4, width: to - from, height: 2.5)), with: ink)
                }
            }
            if notes == 3 {
                context.draw(
                    Text("3").font(.system(size: 8, weight: .semibold, design: .monospaced)).foregroundStyle(.foreground),
                    at: CGPoint(x: left + width / 2 + 1, y: 1), anchor: .center)
            }
        }
        .frame(width: 36, height: 22)
        .scaleEffect(scale)
        .frame(width: 36 * scale, height: 22 * scale)
        .accessibilityHidden(true)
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
        let color = isSounding ? Color.tavaInk : Color.tavaSecondary
        switch accent {
        case .accent:
            Circle().fill(color).frame(width: 18, height: 18)
                .scaleEffect(isSounding ? 1.25 : 1)
        case .normal:
            Circle().fill(color).frame(width: 11, height: 11)
                .scaleEffect(isSounding ? 1.25 : 1)
        case .mute:
            Circle().strokeBorder(color, lineWidth: Metric.line).frame(width: 11, height: 11)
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
                .foregroundStyle(Color.tavaSecondary)
        }
    }
}

/// Sets up and runs the tempo trainer: the click speeds up by itself towards a target.
struct TrainerPanel: View {
    @Environment(Metronome.self) private var metronome
    @AppStorage("trainer.target") private var target = 140
    @AppStorage("trainer.step") private var step = 5
    @AppStorage("trainer.bars") private var bars = 4

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.medium) {
            Text("Speed up gradually")
                .sectionLabel()
            if let trainer = metronome.trainer {
                Text("Going up \(trainer.step) BPM every \(trainer.bars) \(trainer.bars == 1 ? "bar" : "bars") to \(trainer.target).")
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
                ProgressView(
                    value: Double(min(metronome.bpm, trainer.target)),
                    total: Double(trainer.target))
                    .tint(.tavaInk)
                Button("Stay at this tempo") { metronome.holdTempo() }
                    .font(.subheadline.weight(.semibold))
            } else {
                FieldRow(label: "Up to") {
                    ValueStepper(text: "\(target) BPM", value: $target, range: Metronome.bpmRange, step: 5, label: "Up to")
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
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
        }
        .padding(.top, Metric.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rule() }
    }
}
