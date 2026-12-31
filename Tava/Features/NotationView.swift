import SwiftUI

/// A rudiment as it is written: one line, stems up, beamed by the beat, the sticking under
/// each note. With a take, each note also carries a mark for where it was played: left of
/// the note is ahead of the click, right is behind.
struct NotationView: View {
    let pattern: RhythmPattern
    var timing: NoteTiming?

    /// Milliseconds a mark at full length stands for.
    private static let range = 30.0

    private var marks: [NoteResult]? {
        guard let timing, timing.notes.count == pattern.notes.count else { return nil }
        return timing.notes
    }

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .frame(height: marks == nil ? 100 : 138)
        .accessibilityElement()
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
        let inset: CGFloat = notes.contains { $0.graces > 0 } ? 20 : 10
        let width = size.width - inset - 10
        // The last note needs room for itself, not for the whole of its length.
        let span = pattern.endsWithRest ? pattern.length : pattern.length - (notes.last?.duration ?? 0) + min(notes.last?.duration ?? 0, notes.map(\.duration).min() ?? 0)
        func x(_ note: RhythmNote) -> CGFloat { inset + width * note.start / span + 4 }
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
            let centre = inset + width * (span - 0.5) / span + 4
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
        var lastLabel = -CGFloat.infinity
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
            // The number only where a note is out, and only where there is room for it.
            if out, centre - lastLabel >= 26 {
                let rounded = Int(offset.rounded())
                context.draw(
                    Text(rounded > 0 ? "+\(rounded)" : "\(rounded)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Color.tavaLive),
                    at: CGPoint(x: centre, y: laneY + 14))
                lastLabel = centre
            }
        }
    }
}

/// The written rhythm of the exercise being played, the take marked on it, and what each
/// hand did. Shows nothing for an exercise Tava has no notation for.
struct NotationPanel: View {
    @Environment(Listener.self) private var listener
    let name: String
    /// The stored reading, shown when no take is running.
    var stored: NoteTiming?

    var body: some View {
        if let pattern = Rudiments.pattern(named: name) {
            let timing = listener.isListening && !listener.isCalibrating ? listener.notes : stored
            VStack(alignment: .leading, spacing: Metric.small) {
                NotationView(pattern: pattern, timing: timing)
                if let timing, timing.notes.count == pattern.notes.count {
                    NoteSummary(timing: timing)
                }
            }
        }
    }
}

/// A take's reading in words: each hand against the click, and the lane's legend.
struct NoteSummary: View {
    let timing: NoteTiming

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            HStack(spacing: Metric.large) {
                if let right = timing.rightMs { hand("Right", right) }
                if let left = timing.leftMs { hand("Left", left) }
                Spacer(minLength: 0)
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
    let advice: Advice
    /// The tempo in use now. With `apply`, a button offers the advised one when it differs.
    var current: Int?
    var apply: ((Int) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            if let apply, let current {
                // In a session the tempo is already on screen: say only what to do with it.
                HStack(alignment: .firstTextBaseline) {
                    Text("Coach")
                        .sectionLabel()
                    Spacer(minLength: Metric.small)
                    if current != advice.bpm {
                        Button("Set \(advice.bpm)") { apply(advice.bpm) }
                            .buttonStyle(.actionQuiet)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
                    Text("\(advice.bpm)")
                        .font(.figure(34))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(Color.tavaSecondary)
                        Text("BPM")
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer(minLength: 0)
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
        case .atTarget: "At your target"
        }
    }
}
