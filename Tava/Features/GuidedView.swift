import SwiftData
import SwiftUI

/// The session as it plays: what to play now, large enough to read from behind the kit,
/// how it is going, and what comes next. Nothing has to be touched from start to finish.
struct GuidedView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isWide = false
    var isInline = false
    let onLeave: () -> Void

    private var guide: GuidedSession { app.guide }
    private var isStand: Bool { isWide && !isInline }

    var body: some View {
        Group {
            if let summary = guide.summary {
                GuidedSummaryView(summary: summary, blocks: guide.blocks) {
                    // Leave first: an empty session must not show for a moment.
                    onLeave()
                    guide.close()
                }
                .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    bar
                    SessionStrip()
                        .padding(.horizontal, Metric.large)
                        .padding(.bottom, Metric.small)
                    page
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 0) {
                        NextUp()
                        GuideControls()
                    }
                    .pinnedAction()
                }
            }
        }
        .background(Color.tavaGround)
        .motion(.page, value: guide.phase)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 820 } action: { isWide = $0 }
        .onChange(of: guide.phase) { _, phase in
            // Nothing was played long enough to keep.
            if phase == .idle { onLeave() }
        }
        .tavaFeedback(.impact(weight: .medium), trigger: guide.index)
        // Pausing, resuming, another minute and a tempo step are felt, so none of them
        // needs a second look at the screen.
        .tavaFeedback(trigger: guide.phase) { before, now in
            Self.isPauseOrResume(from: before, to: now) ? .impact(weight: .light) : nil
        }
        .tavaFeedback(trigger: Touch(index: guide.index, bars: guide.current?.bars, bpm: guide.current?.bpm)) { before, now in
            guard before.index == now.index, before.bars != nil, now.bars != nil else { return nil }
            return before.bars != now.bars ? .impact(weight: .light) : .selection
        }
    }

    // Starting can be visible while Listen waits for the microphone, or coalesced with playing.
    static func isPauseOrResume(from before: GuidedSession.Phase, to now: GuidedSession.Phase) -> Bool {
        (before == .playing && now == .paused) ||
            (before == .paused && (now == .starting || now == .playing))
    }

    /// What a button of the session changed in the exercise that is playing.
    private struct Touch: Equatable {
        var index: Int
        var bars: Int?
        var bpm: Int?
    }

    private var bar: some View {
        HStack(spacing: Metric.small) {
            if !isInline {
                Button("Minimise", systemImage: "chevron.down") { onLeave() }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: Platform.minimumTarget, minHeight: Platform.minimumTarget)
                    .contentShape(.rect)
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let left = guide.remaining().session
                Text(Format.clock(left.rounded(.up)) + " left")
                    .font(.headline.monospacedDigit())
                    .accessibilityLabel("\(Format.duration(left)) left of the session")
            }
            .frame(maxWidth: .infinity, alignment: isInline ? .leading : .center)
            Menu {
                Toggle("Voice", systemImage: "waveform", isOn: Binding(get: { guide.speaks }, set: { guide.speaks = $0 }))
                if Listener.isAvailable {
                    Toggle("Listen to my timing", systemImage: "ear", isOn: Binding(get: { guide.listens }, set: { guide.listens = $0 }))
                }
                Button("Finish now", systemImage: "stop.fill") { guide.finish() }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: Platform.minimumTarget, minHeight: Platform.minimumTarget)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Session options")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Metric.small)
        .padding(.leading, isInline ? Metric.small : 0)
        .frame(minHeight: 48)
    }

    private var page: some View {
        ScrollView {
            if let block = guide.current {
                // Rotating a tablet moves the parts. It does not make new ones.
                let layout = isStand
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: Metric.section * 2))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.large))
                layout {
                    VStack(alignment: .leading, spacing: Metric.medium) {
                        title(block)
                            .id(guide.index)
                            .transition(.nextExercise(reduced: reduceMotion))
                        TempoFigure(block: block, size: isStand ? 148 : 84)
                            .id(guide.index)
                        BeatBar(beats: block.beats, color: block.category.color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: Metric.large) {
                        if let pattern = guide.pattern(forBlock: guide.index) {
                            NotationView(
                                pattern: pattern,
                                playhead: Playhead(color: block.category.color) { [guide] in guide.patternBeat(length: pattern.length) })
                                .id(guide.index)
                                .transition(.opacity)
                        } else if !block.isFree {
                            Text("No notation for this one. Write its sticking in the notes, such as R L R R, and it shows here.")
                                .font(.footnote)
                                .foregroundStyle(Color.tavaSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let cue = block.cue {
                            Text(cue)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        LiveReading(index: guide.index, color: block.category.color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(Metric.large)
                .frame(maxWidth: isStand ? 1280 : 640)
                .frame(maxWidth: .infinity)
                // A tablet stands on the far side of the kit.
                .environment(\.dynamicTypeSize, isStand ? max(typeSize, .accessibility1) : typeSize)
                .motion(.page, value: guide.index)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .opacity(guide.phase == .paused ? 0.55 : 1)
    }

    private func title(_ block: PlanBlock) -> some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            HStack(spacing: Metric.small) {
                CodeBlock(color: block.category.color)
                Text(block.role == .warmup ? "Warm-up" : block.role == .focus || block.role == .again ? block.category.title : "To end on")
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
            }
            Text(block.name)
                .font(.largeTitle.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
            if block.role != .warmup, block.role != .close, !block.reason.isEmpty, block.reason != block.cue {
                Text(block.reason)
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The session as a strip that fills as it is played.
private struct SessionStrip: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let guide = app.guide
        TimelineView(.animation(minimumInterval: 0.1, paused: guide.phase != .playing)) { _ in
            let left = guide.remaining().block
            Canvas { context, size in
                let gap = min(3, size.width / CGFloat(max(1, guide.blocks.count)) / 2)
                let total = max(1, guide.blocks.reduce(0) { $0 + $1.seconds })
                let width = size.width - gap * CGFloat(max(0, guide.blocks.count - 1))
                var x: CGFloat = 0
                for (index, block) in guide.blocks.enumerated() {
                    let own = width * block.seconds / total
                    let rect = CGRect(x: x, y: 0, width: own, height: size.height)
                    let color = block.category.color
                    if index < guide.index {
                        context.fill(Path(rect), with: .color(color))
                    } else {
                        context.fill(Path(rect), with: .color(color.opacity(0.28)))
                        if index == guide.index {
                            let share = 1 - left / max(0.1, block.seconds)
                            context.fill(Path(CGRect(x: x, y: 0, width: own * share, height: size.height)), with: .color(color))
                        }
                    }
                    x += own + gap
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exercise \(guide.index + 1) of \(guide.blocks.count)")
    }
}

/// The tempo, or the count while the exercise is counted in.
private struct TempoFigure: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let block: PlanBlock
    var size: CGFloat = 84
    /// The tempo a held button has reached. The exercise is counted in again once, when
    /// the button is let go, and not for every ten on the way.
    @State private var settle = TempoSettle()

    var body: some View {
        let guide = app.guide
        let bpm = settle.pending ?? block.bpm
        HStack(alignment: .firstTextBaseline, spacing: Metric.medium) {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: guide.phase != .playing)) { _ in
                let count = countNow
                Text(count.map(String.init) ?? (block.isFree ? "–" : "\(bpm)"))
                    .font(.figure(size))
                    .foregroundStyle(count == nil ? AnyShapeStyle(Color.tavaInk) : AnyShapeStyle(block.category.color))
                    .contentTransition(.identity)
                    .lineLimit(1)
                    .accessibilityLabel(block.isFree ? "Your own time" : "\(bpm) beats per minute")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(block.isFree ? "own time" : "BPM").font(.headline)
                if let before = block.previousBPM, !block.isFree {
                    Text("from \(before)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            Spacer(minLength: 0)
            if !block.isFree {
                HStack(spacing: Metric.small) {
                    button("minus", up: false, "Slower")
                    button("plus", up: true, "Faster")
                }
            }
        }
    }

    /// The beat of the last bar of a count-in, from one.
    private var countNow: Int? {
        guard let position = app.guide.heardPosition(), position.bar.isCountIn, position.bar.bar < block.bars else { return nil }
        return min(position.bar.beats, max(1, Int(position.beat) + 1))
    }

    /// A tap moves two BPM. Held, it goes on in tens.
    private func button(_ symbol: String, up: Bool, _ name: String) -> some View {
        TempoStepButton(symbol: symbol, name: name, side: Platform.minimumTarget) {
            guard app.guide.current?.id == block.id else { return }
            settle.cancel()
            app.guide.changeTempo(by: up ? 2 : -2)
        } onHold: {
            settle.propose(TempoStep.held(settle.pending ?? block.bpm, up: up), rest: nil) { tempo in
                guard let now = app.guide.current, now.id == block.id else { return }
                app.guide.changeTempo(by: tempo - now.bpm)
            }
        } onRelease: {
            settle.finish()
        }
    }
}

/// The beats of the bar as blocks. The one sounding is lit and fades until the next.
private struct BeatBar: View {
    @Environment(AppModel.self) private var app
    let beats: Int
    let color: Color

    var body: some View {
        let guide = app.guide
        TimelineView(.animation(paused: guide.phase != .playing)) { _ in
            let position = guide.heardPosition()
            Canvas { context, size in
                let gap: CGFloat = 4
                let width = (size.width - gap * CGFloat(beats - 1)) / CGFloat(beats)
                for beat in 0..<beats {
                    let rect = CGRect(x: CGFloat(beat) * (width + gap), y: 0, width: width, height: size.height)
                    context.fill(Path(rect), with: .color(.tavaWell))
                    if let position, Int(position.beat) == beat {
                        let age = position.beat - Double(beat)
                        context.fill(Path(rect), with: .color(color.opacity(1 - 0.7 * age)))
                    }
                }
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// How this exercise is going: each hit against the click, how tight it is, and the flams.
private struct LiveReading: View {
    @Environment(AppModel.self) private var app
    @Environment(Listener.self) private var listener
    let index: Int
    let color: Color

    var body: some View {
        // The reading takes its place when listening starts; nothing above it moves.
        reading.motion(.unfold, value: listener.isListening)
    }

    @ViewBuilder
    private var reading: some View {
        if app.guide.current?.isFree != true {
            if listener.isListening {
                VStack(alignment: .leading, spacing: Metric.medium) {
                    TimingLane(deviations: listener.recent, showDirection: listener.offsetIsReliable)
                        .frame(height: 44)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        // Takes its room from the start, so nothing moves when it comes.
                        Text(listener.result.map { "\($0.score)" } ?? "00")
                            .font(.figure(40))
                            .opacity(listener.result == nil ? 0.18 : 1)
                            .rolls(listener.result?.score ?? 0)
                            .motion(.swap, value: listener.result == nil)
                        Text(words)
                            .font(.subheadline.weight(.semibold))
                            .contentTransition(.opacity)
                            .motion(.swap, value: words)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        // Where the last exercise ended up, to play against in round two.
                        if let before = earlier {
                            Text("round one \(before)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color.tavaSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if let flams = listener.notes?.flams { FlamSummary(flams: flams, color: color) }
                }
            } else if Listener.isAvailable, app.guide.listens, let problem = listener.problem {
                Text(problem == .needsHeadphones ? "With the click in headphones, Tava hears how tight you play." : ListenPanel.explanation(problem))
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var earlier: Int? {
        let guide = app.guide
        guard let block = guide.current, block.role == .again,
            let first = guide.blocks.indices.last(where: { $0 < index && guide.blocks[$0].name == block.name }) else { return nil }
        return guide.results[first]?.timing?.score
    }

    /// A word that can be taken in while playing.
    private var words: String {
        guard let result = listener.result else { return listener.hitCount == 0 ? "Listening" : "Settling in" }
        let feel = result.score >= Coach.tightScore ? "Locked in" : result.score >= 65 ? "Steady" : result.score >= Coach.looseScore ? "A little loose" : "Loose"
        guard listener.offsetIsReliable, abs(result.offsetMs) > 8 else { return feel }
        return feel + (result.offsetMs < 0 ? ", ahead of the click" : ", behind the click")
    }
}

/// What comes after this, and when.
private struct NextUp: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let guide = app.guide
        VStack(spacing: 0) {
            HStack(spacing: Metric.medium) {
                if let next = guide.next {
                    CodeBlock(color: next.category.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.role == .again ? next.name + " again" : next.name)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                        Text(next.isFree ? "Your own time" : "\(next.bpm) BPM")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.tavaSecondary)
                    }
                } else {
                    Text("Last one").font(.body.weight(.medium))
                }
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text((guide.next == nil || typeSize.isAccessibilitySize ? "" : "in ") + Format.clock(guide.remaining().block.rounded(.up)))
                        .font(.system(.title3, design: .monospaced))
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            .padding(.bottom, Metric.small)
            // What comes next changes with the exercise: cross-faded, so the line is never empty.
            .motion(.swap, value: guide.index)
        }
        .frame(maxWidth: 640)
        .accessibilityElement(children: .combine)
    }
}

private struct GuideControls: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let guide = app.guide
        VStack(spacing: Metric.small) {
            if guide.failed {
                Text("The click couldn’t start. Check that no call is active, then try again.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaLive)
                    .transition(.opacity)
            }
            HStack(spacing: Metric.small) {
                if guide.phase == .paused {
                    button("Finish", "stop.fill") { guide.finish() }.buttonStyle(.actionQuiet)
                    button("Skip", "forward.fill") { guide.skip() }.buttonStyle(.actionQuiet)
                    button("Resume", "play.fill") { Task { await guide.resume() } }.buttonStyle(.action)
                } else {
                    button("+1 min", "arrow.trianglehead.clockwise") { guide.stay() }.buttonStyle(.actionQuiet)
                        .accessibilityLabel("Another minute of this")
                    button(guide.next == nil ? "Finish" : "Skip", guide.next == nil ? "stop.fill" : "forward.fill") { guide.skip() }
                        .buttonStyle(.actionQuiet)
                    // Sticks in hand: stopping is what has to be found without looking.
                    button("Pause", "pause.fill") { guide.pause() }.buttonStyle(.action)
                }
            }
            .disabled(guide.phase == .starting)
        }
        // Faster than the page: the controls under the finger change first.
        .motion(.quick, value: guide.phase)
        .motion(.unfold, value: guide.failed)
        .frame(maxWidth: 640)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                // The largest text leaves room for the music: symbols alone, named for VoiceOver.
                if typeSize.isAccessibilitySize {
                    Label(title, systemImage: symbol).labelStyle(.iconOnly)
                } else {
                    Label(title, systemImage: symbol)
                }
            }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: Platform.height(40))
        }
    }
}
