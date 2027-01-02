import SwiftUI

/// Where a playing rhythm is right now, read afresh for every frame.
struct Playhead {
    var color: Color
    /// Beats from the start of the pattern, or nil while nothing is being played.
    var beat: () -> Double?
}

/// An exercise as it is written: a rudiment on one line with its sticking, or a bar for the
/// kit on a full staff with the count. More than four beats go on lines of their own. With a
/// take, each note also carries a mark for where it was played: left of the note is ahead of
/// the click, right is behind.
struct NotationView: View {
    let pattern: RhythmPattern
    var timing: NoteTiming?
    var playhead: Playhead?

    init(pattern: RhythmPattern, timing: NoteTiming? = nil, playhead: Playhead? = nil) {
        self.pattern = pattern
        self.timing = timing
        self.playhead = playhead
    }

    private var marks: [NoteResult]? {
        guard let timing, timing.notes.count == pattern.notes.count else { return nil }
        return timing.notes
    }

    private var rows: [ScoreRow] {
        pattern.rows(of: 4).map { row in
            ScoreRow(
                pattern: row.pattern, marks: marks.map { Array($0[row.first..<(row.first + row.pattern.notes.count)]) },
                start: row.start, playhead: playhead)
        }
    }

    var minimumWidth: CGFloat { rows.map(\.minimumWidth).max() ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            ForEach(rows, id: \.start) { $0 }
        }
        // The lane for a take opens under the notes; the notes stay where they are.
        .motion(.unfold, value: marks == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Notation")
        .accessibilityValue(spoken)
    }

    var spoken: String {
        let written = pattern.isKit
            ? pattern.notes.map { note in
                "\(ScoreRow.count(note.start, triplets: pattern.timingGrid.isMultiple(of: 3)).spoken) " + note.drums.map(\.title).formatted(.list(type: .and))
            }.joined(separator: ", ")
            : pattern.notes.map { note in
                let grace = note.hand == .right ? "left grace, " : "right grace, "
                return String(repeating: grace, count: note.graces) + (note.hand == .right ? "right" : "left")
            }.joined(separator: ", ")
        guard let marks, let timing else { return written }
        let readings = marks.map { mark in
            "Note \(mark.note + 1), " + (mark.offsetMs.map { timing.description(of: $0) } ?? "too few hits")
        }
        return written + ". " + readings.joined(separator: ". ")
    }
}

/// One line of a score.
private struct ScoreRow: View {
    let pattern: RhythmPattern
    var marks: [NoteResult]?
    /// Beats from the start of the whole pattern.
    var start = 0.0
    var playhead: Playhead?
    @ScaledMetric(relativeTo: .caption) private var scale: CGFloat = 1

    /// Milliseconds a mark at full length stands for.
    private static let range = 30.0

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

    private var height: CGFloat { (pattern.isKit ? 108 : 100) + (marks == nil ? 0 : 38) }

    var body: some View {
        let width = minimumWidth * scale
        let canvas = Canvas { context, size in
            context.scaleBy(x: scale, y: scale)
            draw(in: &context, size: CGSize(width: size.width / scale, height: size.height / scale))
        }
        .background { light }
        ViewThatFits(in: .horizontal) {
            canvas.frame(minWidth: width)
            ScrollView(.horizontal) { canvas.frame(width: width) }
        }
        .frame(height: height * scale)
        // In a wide Mac pane the notes would drift apart and stop reading as groups.
        .frame(maxWidth: 560 * scale, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The note sounding now, lit from behind. Its own layer, so the score is drawn once.
    @ViewBuilder
    private var light: some View {
        if let playhead {
            TimelineView(.animation) { _ in
                let beat = playhead.beat()
                Canvas { context, size in
                    guard let beat else { return }
                    let at = beat - start
                    guard at > -0.001, at < pattern.length, let note = pattern.notes.last(where: { $0.start <= at + 0.001 }) else { return }
                    let x = 20 * scale + (size.width - 40 * scale) * note.start / span
                    // Bright as it lands, then settling, over the length of the note.
                    let age = min(1, (at - note.start) / max(0.25, note.duration))
                    let width = (note.isAccent ? 20 : 16) * scale
                    context.fill(
                        Path(roundedRect: CGRect(x: x - width / 2, y: 6 * scale, width: width, height: (pattern.isKit ? 100 : 92) * scale), cornerRadius: Metric.radius),
                        with: .color(playhead.color.opacity(0.55 - 0.33 * age)))
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// What is counted on a place in the bar: the number on a beat, and the syllables between.
    static func count(_ beat: Double, triplets: Bool) -> (text: String, spoken: String) {
        let number = Int(beat + 0.001) % 4 + 1
        let part = beat + 0.001 - Double(Int(beat + 0.001))
        if part < 0.05 { return ("\(number)", "\(number)") }
        if triplets { return part < 0.5 ? ("&", "\(number) and") : ("a", "\(number) a") }
        if part < 0.4 { return ("e", "\(number) e") }
        return part < 0.6 ? ("&", "\(number) and") : ("a", "\(number) a")
    }

    // MARK: Drawing

    /// How many beams a note of this length carries.
    private static func beams(_ duration: Double) -> Int {
        if duration < 0.16 { return 3 }
        if duration < 0.3 { return 2 }
        // A quarter note inside a triplet.
        if abs(duration - 2.0 / 3) < 0.01 { return 0 }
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
        let isKit = pattern.isKit
        // The line of a rudiment, or the top line of the kit's staff.
        let line: CGFloat = isKit ? 46 : 68
        let top: CGFloat = isKit ? 22 : 32
        let space: CGFloat = 7
        func y(_ drum: Drum) -> CGFloat { isKit ? line + CGFloat(drum.position) * space / 2 : line }
        let head = CGSize(width: min(9, max(5.5, gap * 0.62)), height: min(6.5, max(4.5, gap * 0.46)))
        let stroke = StrokeStyle(lineWidth: Metric.line, lineCap: .butt)

        // The line the drum is written on.
        var staff = Path()
        for index in 0..<(isKit ? 5 : 1) {
            staff.move(to: CGPoint(x: 0, y: line + CGFloat(index) * space))
            staff.addLine(to: CGPoint(x: size.width, y: line + CGFloat(index) * space))
        }
        context.stroke(staff, with: .color(.tavaRule), lineWidth: Metric.hair)

        for note in notes {
            let centre = x(note)
            let stemX = centre + head.width / 2 - 0.75
            for drum in note.drums {
                let place = CGPoint(x: centre, y: y(drum))
                if drum.isCymbal {
                    let half = head.height / 2 + 0.25
                    var cross = Path()
                    cross.move(to: CGPoint(x: place.x - half, y: place.y - half))
                    cross.addLine(to: CGPoint(x: place.x + half, y: place.y + half))
                    cross.move(to: CGPoint(x: place.x - half, y: place.y + half))
                    cross.addLine(to: CGPoint(x: place.x + half, y: place.y - half))
                    context.stroke(cross, with: ink, lineWidth: 1.5)
                } else {
                    let size = drum == .ghost ? CGSize(width: head.width * 0.7, height: head.height * 0.75) : head
                    context.fill(
                        Path(ellipseIn: CGRect(x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width, height: size.height)),
                        with: ink)
                }
                if drum == .ghost {
                    for side in [-1.0, 1.0] {
                        var bracket = Path()
                        let x = place.x + side * (head.width / 2 + 0.5)
                        bracket.move(to: CGPoint(x: x, y: place.y - 4))
                        bracket.addQuadCurve(to: CGPoint(x: x, y: place.y + 4), control: CGPoint(x: x + side * 2.5, y: place.y))
                        context.stroke(bracket, with: ink, lineWidth: 1)
                    }
                }
            }
            var stem = Path()
            stem.move(to: CGPoint(x: stemX, y: note.drums.map(y).max() ?? line))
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
                // In a space of the staff, never on a line.
                let dotY = isKit ? line + 2.5 * space : line - 3.75
                context.fill(Path(ellipseIn: CGRect(x: centre + head.width / 2 + 3, y: dotY - 1.25, width: 2.5, height: 2.5)), with: ink)
            }
            // The hand that plays it, or on the kit where it falls in the count.
            let count = Self.count(start + note.start, triplets: pattern.timingGrid.isMultiple(of: 3))
            let onBeat = abs(note.start - note.start.rounded()) < 0.01
            context.draw(
                Text(isKit ? count.text : note.hand.rawValue)
                    .font(.system(size: 11, weight: isKit && onBeat ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(isKit && onBeat ? Color.tavaInk : Color.tavaSecondary),
                at: CGPoint(x: centre, y: isKit ? line + 50 : line + 17))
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
            // A long and a short share a beat of triplets: the number needs a bracket.
            if group.contains(where: { abs($0.duration - 2.0 / 3) < 0.01 }), let first = group.first, let last = group.last {
                let from = x(first) - 2, to = x(last) + head.width
                var bracket = Path()
                bracket.move(to: CGPoint(x: from, y: top - 5))
                bracket.addLine(to: CGPoint(x: from, y: top - 9))
                bracket.addLine(to: CGPoint(x: (from + to) / 2 - 6, y: top - 9))
                bracket.move(to: CGPoint(x: (from + to) / 2 + 6, y: top - 9))
                bracket.addLine(to: CGPoint(x: to, y: top - 9))
                bracket.addLine(to: CGPoint(x: to, y: top - 5))
                context.stroke(bracket, with: ink, lineWidth: 1)
                context.draw(
                    Text("3").font(.system(size: 11, weight: .semibold).italic()).foregroundStyle(Color.tavaInk),
                    at: CGPoint(x: (from + to) / 2, y: top - 9))
            }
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
        let laneY: CGFloat = isKit ? 118 : line + 40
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
                    .transition(.opacity)
            }
        }
        .motion(.unfold, value: timing?.notes.count == pattern.notes.count)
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
            if timing.rightMs != nil || timing.leftMs != nil || timing.flams == nil {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let flams = timing.flams { FlamSummary(flams: flams) }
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

/// How the flams were: each one's gap would be a cloud of numbers, so this shows where they
/// sit and how far they stray, on a scale from one sound to two.
struct FlamSummary: View {
    let flams: FlamReading
    var color = Color.tavaInk

    /// Milliseconds at the right end of the scale.
    private static let range = 60.0

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Flams")
                    .sectionLabel()
                if flams.isReadable, let gap = flams.gapMs {
                    Text("\(Int(gap.rounded())) ms" + (flams.spreadMs.map { " ±\(Int($0.rounded()))" } ?? ""))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(flams.width)
                        .font(.subheadline)
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            if flams.isReadable, let gap = flams.gapMs {
                GeometryReader { geometry in
                    let unit = geometry.size.width / Self.range
                    let spread = max(1.5, flams.spreadMs ?? 0)
                    let from = max(0, gap - spread), to = min(Self.range, gap + spread)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.tavaWell)
                        ForEach([FlamReading.tightMs, FlamReading.wideMs], id: \.self) { edge in
                            Rectangle().fill(Color.tavaRule).frame(width: Metric.hair).offset(x: edge * unit)
                        }
                        Rectangle()
                            .fill(flams.isEven ? color : Color.tavaLive)
                            .frame(width: max(3, (to - from) * unit), height: 8)
                            .offset(x: from * unit)
                    }
                    .motion(.settle, value: gap)
                }
                .frame(height: 16)
                .clipShape(Surface.well)
                .accessibilityHidden(true)
            }
            Text(flams.summary)
                .font(.caption)
                .foregroundStyle(Color.tavaSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
                            .transition(.opacity)
                    }
                }
                .motion(.quick, value: current == advice.bpm)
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
