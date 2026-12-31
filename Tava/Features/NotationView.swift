import SwiftUI

/// A rudiment as it is written: one line, stems up, beamed by the beat, the sticking under
/// each note. With a take, each note also carries a mark for where it was played: left of
/// the note is ahead of the click, right is behind.
struct NotationView: View {
    let pattern: RhythmPattern
    var timing: NoteTiming?
    @ScaledMetric(relativeTo: .caption) private var scale: CGFloat = 1

    init(pattern: RhythmPattern, timing: NoteTiming? = nil) {
        self.pattern = pattern
        self.timing = timing
    }

    /// Milliseconds a mark at full length stands for.
    private static let range = 30.0

    private var marks: [NoteResult]? {
        guard let timing, timing.notes.count == pattern.notes.count else { return nil }
        return timing.notes
    }

    /// Leave space for the last head or the closing rest.
    private var span: Double {
        guard !pattern.endsWithRest, let last = pattern.notes.last else { return pattern.length }
        return last.start + (pattern.notes.map(\.duration).min() ?? last.duration)
    }

    /// Width in unscaled points. At narrow widths keep the score scrollable
    /// instead of dropping adjacent labels or drawing grace notes over stems.
    var minimumWidth: CGFloat {
        let notes = pattern.notes
        var pointsPerBeat = 0.0
        var lastLabel: Double?
        for note in notes {
            if note.id > 0 {
                let clearance = 12 + Double(note.graces) * 6
                pointsPerBeat = max(pointsPerBeat, clearance / (note.start - notes[note.id - 1].start))
            }
            if let ms = marks?[note.id].offsetMs, abs(ms) > NoteTiming.tolerance {
                if let lastLabel { pointsPerBeat = max(pointsPerBeat, 30 / (note.start - lastLabel)) }
                lastLabel = note.start
            }
        }
        return ceil(40 + span * pointsPerBeat)
    }

    var body: some View {
        let width = minimumWidth * scale
        let canvas = Canvas { context, size in
            context.scaleBy(x: scale, y: scale)
            draw(in: &context, size: CGSize(width: size.width / scale, height: size.height / scale))
        }
        ViewThatFits(in: .horizontal) {
            canvas.frame(minWidth: width)
            ScrollView(.horizontal) { canvas.frame(width: width) }
        }
        .frame(height: (marks == nil ? 100 : 138) * scale)
        // In a wide Mac pane the notes would drift apart and stop reading as groups.
        .frame(maxWidth: 560 * scale, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Notation")
        .accessibilityValue(spoken)
    }

    var spoken: String {
        let sticking = pattern.notes.map { note in
            let grace = note.hand == .right ? "left grace, " : "right grace, "
            return String(repeating: grace, count: note.graces) + (note.hand == .right ? "right" : "left")
        }.joined(separator: ", ")
        guard let marks, let timing else { return sticking }
        let readings = marks.map { mark in
            "Note \(mark.note + 1), " + (mark.offsetMs.map { timing.description(of: $0) } ?? "too few hits")
        }
        return sticking + ". " + readings.joined(separator: ". ")
    }

    // MARK: Drawing

    /// How many beams a note of this length carries.
    private static func beams(_ duration: Double) -> Int {
        if duration < 0.16 { return 3 }
        if duration < 0.3 { return 2 }
        if duration < 0.95 { return 1 }
        return 0
    }

    /// Triplet values are thirds and sixths of a beat, never an eighth or a sixteenth.
    private static func isTriplet(_ duration: Double) -> Bool {
        let sixths = duration * 6
        let eighths = duration * 8
        return abs(sixths - sixths.rounded()) < 0.01 && abs(eighths - eighths.rounded()) > 0.01
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let notes = pattern.notes
        let ink = GraphicsContext.Shading.color(.tavaInk)
        let quiet = GraphicsContext.Shading.color(.tavaSecondary)
        let width = size.width - 40
        let span = self.span
        func x(_ note: RhythmNote) -> CGFloat { 20 + width * note.start / span }
        let gap = notes.map { width * $0.duration / span }.min() ?? width
        let line: CGFloat = 68
        let top: CGFloat = 32
        let head = CGSize(width: min(9, max(5.5, gap * 0.62)), height: min(6.5, max(4.5, gap * 0.46)))
        let stroke = StrokeStyle(lineWidth: Metric.line, lineCap: .butt)

        // The line the drum is written on.
        var staff = Path()
        staff.move(to: CGPoint(x: 0, y: line))
        staff.addLine(to: CGPoint(x: size.width, y: line))
        context.stroke(staff, with: .color(.tavaRule), lineWidth: Metric.hair)

        for note in notes {
            let centre = x(note)
            let stemX = centre + head.width / 2 - 0.75
            context.fill(
                Path(ellipseIn: CGRect(x: centre - head.width / 2, y: line - head.height / 2, width: head.width, height: head.height)),
                with: ink)
            var stem = Path()
            stem.move(to: CGPoint(x: stemX, y: line))
            stem.addLine(to: CGPoint(x: stemX, y: top))
            context.stroke(stem, with: ink, style: stroke)

            // Grace notes: small heads just before the note, one for a flam, two for a drag.
            for grace in 0..<note.graces {
                let graceX = centre - head.width / 2 - 5 - CGFloat(grace) * 5.5
                context.fill(Path(ellipseIn: CGRect(x: graceX - 2, y: line - 1.75, width: 4, height: 3.5)), with: ink)
                var small = Path()
                small.move(to: CGPoint(x: graceX + 1.6, y: line))
                small.addLine(to: CGPoint(x: graceX + 1.6, y: line - 17))
                context.stroke(small, with: ink, lineWidth: 1)
                if note.graces == 1 {
                    var flag = Path()
                    flag.move(to: CGPoint(x: graceX + 1.6, y: line - 17))
                    flag.addQuadCurve(to: CGPoint(x: graceX + 5, y: line - 9),
                                      control: CGPoint(x: graceX + 7, y: line - 13))
                    context.stroke(flag, with: ink, lineWidth: 1)
                    var slash = Path()
                    slash.move(to: CGPoint(x: graceX - 2.5, y: line - 8))
                    slash.addLine(to: CGPoint(x: graceX + 5.5, y: line - 14))
                    context.stroke(slash, with: ink, lineWidth: 1)
                }
            }
            if note.graces == 2 {
                var beam = Path()
                let first = centre - head.width / 2 - 5 + 1.6
                beam.move(to: CGPoint(x: first - 5.5, y: line - 17))
                beam.addLine(to: CGPoint(x: first, y: line - 17))
                beam.move(to: CGPoint(x: first - 5.5, y: line - 13))
                beam.addLine(to: CGPoint(x: first, y: line - 13))
                context.stroke(beam, with: ink, lineWidth: 2)
            }
            if note.isBuzz {
                context.draw(
                    Text("z").font(.system(size: 13, weight: .heavy, design: .serif)).foregroundStyle(Color.tavaInk),
                    at: CGPoint(x: stemX, y: (line + top) / 2 + 4))
            }
            if note.isAccent {
                var accent = Path()
                accent.move(to: CGPoint(x: centre - 4.5, y: top - 14))
                accent.addLine(to: CGPoint(x: centre + 4.5, y: top - 10.5))
                accent.addLine(to: CGPoint(x: centre - 4.5, y: top - 7))
                context.stroke(accent, with: ink, style: StrokeStyle(lineWidth: Metric.line, lineJoin: .miter))
            }
            if abs(note.duration - 0.75) < 0.01 || abs(note.duration - 1.5) < 0.01 {
                context.fill(Path(ellipseIn: CGRect(x: centre + head.width / 2 + 3, y: line - 5, width: 2.5, height: 2.5)), with: ink)
            }
            context.draw(
                Text(note.hand.rawValue).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.tavaSecondary),
                at: CGPoint(x: centre, y: line + 17))
        }

        if pattern.endsWithRest {
            let centre = 20 + width * (span - 0.5) / span
            var rest = Path()
            rest.move(to: CGPoint(x: centre - 2, y: line - 5))
            rest.addQuadCurve(to: CGPoint(x: centre + 4, y: line - 7),
                              control: CGPoint(x: centre + 1, y: line - 2))
            rest.addLine(to: CGPoint(x: centre - 1, y: line + 8))
            context.stroke(rest, with: ink, style: stroke)
            context.fill(Path(ellipseIn: CGRect(x: centre - 4, y: line - 8, width: 5, height: 5)), with: ink)
        }

        // Beams, one group of notes at a time.
        let groups = Dictionary(grouping: notes) { Int(($0.start + 0.0001) / pattern.group) }
        for group in groups.values {
            let beamed = group.filter { Self.beams($0.duration) > 0 }
            guard !beamed.isEmpty else { continue }
            func stemX(_ note: RhythmNote) -> CGFloat { x(note) + head.width / 2 - 0.75 }
            for level in 1...3 {
                var index = 0
                while index < beamed.count {
                    guard Self.beams(beamed[index].duration) >= level else {
                        index += 1
                        continue
                    }
                    var end = index
                    while end + 1 < beamed.count, Self.beams(beamed[end + 1].duration) >= level,
                        beamed[end + 1].id == beamed[end].id + 1 { end += 1 }
                    // Break the secondary beam between two sixteenth triplets.
                    if level == 2, pattern.tupletSize == 3, Self.isTriplet(beamed[index].duration) {
                        end = min(end, index + 2)
                    }
                    let y = top + CGFloat(level - 1) * 5 + 1.5
                    var from = stemX(beamed[index])
                    var to = stemX(beamed[end])
                    if index == end {
                        // A note alone at this level gets a stub towards its neighbour, or
                        // a flag when it has none.
                        let stub = min(7, gap * 0.5)
                        if beamed.count == 1 {
                            var flag = Path()
                            flag.move(to: CGPoint(x: from, y: y - 1.5))
                            flag.addLine(to: CGPoint(x: from + 6, y: y + 7))
                            context.stroke(flag, with: ink, lineWidth: 2)
                            index = end + 1
                            continue
                        }
                        if index == 0 { to = from + stub } else { from = to - stub }
                    }
                    var beam = Path()
                    beam.move(to: CGPoint(x: from - 0.75, y: y))
                    beam.addLine(to: CGPoint(x: to + 0.75, y: y))
                    context.stroke(beam, with: ink, lineWidth: 3)
                    index = end + 1
                }
            }
            // A number over each run of triplets.
            var index = 0
            while index < beamed.count {
                guard Self.isTriplet(beamed[index].duration) else {
                    index += 1
                    continue
                }
                var end = index
                while end + 1 < beamed.count, Self.isTriplet(beamed[end + 1].duration),
                    abs(beamed[end + 1].duration - beamed[index].duration) < 0.01 { end += 1 }
                let size = pattern.tupletSize
                var start = index
                while start + size - 1 <= end {
                    let middle = (stemX(beamed[start]) + stemX(beamed[start + size - 1])) / 2
                    // Clear of an accent that sits where the number would go.
                    let crowded = beamed[start...(start + size - 1)].contains { $0.isAccent && abs(x($0) - middle) < 12 }
                    context.draw(
                        Text("\(size)").font(.system(size: 11, weight: .semibold).italic()).foregroundStyle(Color.tavaInk),
                        at: CGPoint(x: middle, y: crowded ? top - 24 : top - 10))
                    start += size
                }
                index = end + 1
            }
        }

        // Where each note was played.
        guard let marks else { return }
        let laneY = line + 40
        let reach = max(4, min(20, gap / 2 - 1.5))
        var lane = Path()
        lane.move(to: CGPoint(x: 0, y: laneY))
        lane.addLine(to: CGPoint(x: size.width, y: laneY))
        context.stroke(lane, with: .color(.tavaRule), lineWidth: Metric.hair)
        for (note, mark) in zip(notes, marks) {
            let centre = x(note)
            var tick = Path()
            tick.move(to: CGPoint(x: centre, y: laneY - 6))
            tick.addLine(to: CGPoint(x: centre, y: laneY + 6))
            context.stroke(tick, with: quiet, lineWidth: Metric.hair)
            guard let offset = mark.offsetMs else { continue }
            let out = abs(offset) > NoteTiming.tolerance
            let shift = CGFloat(min(Self.range, max(-Self.range, offset)) / Self.range) * reach
            let bar = CGRect(x: min(centre, centre + shift), y: laneY - 4, width: max(2, abs(shift)), height: 8)
            context.fill(Path(bar), with: out ? .color(.tavaLive) : ink)
            if out {
                let rounded = Int(offset.rounded())
                context.draw(
                    Text(rounded > 0 ? "+\(rounded)" : "\(rounded)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Color.tavaLive),
                    at: CGPoint(x: centre, y: laneY + 14))
            }
        }
    }
}

/// The written rhythm of the exercise being played, the take marked on it, and what each
/// hand did. Shows nothing for an exercise Tava has no notation for.
struct NotationPanel: View {
    @Environment(Listener.self) private var listener
    let pattern: RhythmPattern
    /// The stored reading, shown when no take is running.
    var stored: NoteTiming?

    var body: some View {
        let timing = listener.isListening && !listener.isCalibrating ? listener.notes : stored
        VStack(alignment: .leading, spacing: Metric.small) {
            NotationView(pattern: pattern, timing: timing)
            if let timing, timing.notes.count == pattern.notes.count {
                NoteSummary(timing: timing)
            }
        }
    }
}

/// A take's reading in words: each hand against the click, and the lane's legend.
struct NoteSummary: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let timing: NoteTiming

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            let hands = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
                : AnyLayout(HStackLayout(spacing: Metric.large))
            hands {
                if let right = timing.rightMs { hand("Right", right) }
                if let left = timing.leftMs { hand("Left", left) }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(Color.tavaSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        if let lag = timing.leftBehindRightMs, abs(lag) >= Coach.handLagMs {
            let size = Int(abs(lag).rounded())
            let lagText = lag > 0 ? "Left hand \(size) ms after the right." : "Right hand \(size) ms after the left."
            return timing.isRelative == true ? lagText + " Marks compare notes with the take’s average." : lagText
        }
        if timing.isRelative == true { return "Minus is earlier than the take’s average, plus is later." }
        return "Minus is ahead of the click, plus is behind."
    }

    private func hand(_ title: String, _ ms: Double) -> some View {
        let shown = Int(ms.rounded())
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .sectionLabel()
            Text(shown == 0 ? "0 ms" : shown > 0 ? "+\(shown) ms" : "−\(-shown) ms")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(abs(ms) > NoteTiming.tolerance ? Color.tavaLive : Color.tavaInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) hand")
        .accessibilityValue(timing.description(of: ms))
    }
}

/// What the coach says to do next with an exercise, and a way to take the tempo.
struct AdvicePanel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let advice: Advice
    /// The tempo in use now. With `apply`, a button offers the advised one when it differs.
    var current: Int?
    var apply: ((Int) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Metric.small))
            if let apply {
                header {
                    Text("Coach")
                        .sectionLabel()
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Metric.small) }
                    if current != advice.bpm {
                        Button("Set \(advice.bpm)") { apply(advice.bpm) }
                            .buttonStyle(.actionQuiet)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            } else {
                header {
                    Text("\(advice.bpm)")
                        .font(.figure(34))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(Color.tavaSecondary)
                        Text("BPM")
                            .font(.subheadline.weight(.semibold))
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                }
            }
            Text(advice.reason)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let focus = advice.focus {
                Text(focus)
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        switch advice.move {
        case .raise: "Move up to"
        case .lower: "Drop back to"
        case .hold: "Stay at"
        case .atTarget: "Target reached"
        }
    }
}
