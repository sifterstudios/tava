import SwiftData
import SwiftUI

/// What the session came to: each exercise once, with where its tempo has been going, one
/// question if something needs explaining, and what it all changes tomorrow.
struct GuidedSummaryView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query private var entries: [PracticeEntry]
    @State private var answered: CoachQuestion.Option?
    @State private var tomorrow: SessionPlan?
    let summary: SessionSummary
    let blocks: [PlanBlock]
    let onDone: () -> Void

    init(summary: SessionSummary, blocks: [PlanBlock], onDone: @escaping () -> Void) {
        self.summary = summary
        self.blocks = blocks
        self.onDone = onDone
        _entries = Query(filter: summary.entryFilter, sort: \.startedAt)
    }

    /// All rounds of one exercise.
    struct Group: Identifiable {
        var name: String
        var category: ExerciseCategory
        var seconds: TimeInterval
        var bpm: Int?
        var timing: Int?
        var gain: Int?
        var id: String { name }
    }

    static func groups(_ lines: [SessionSummary.Line]) -> [Group] {
        var groups: [Group] = []
        for line in lines {
            if let index = groups.firstIndex(where: { $0.name == line.name }) {
                groups[index].seconds += line.seconds
                groups[index].bpm = line.bpm ?? groups[index].bpm
                groups[index].timing = line.timing ?? groups[index].timing
                groups[index].gain = [groups[index].gain, line.gain].compactMap(\.self).max()
            } else {
                groups.append(Group(name: line.name, category: line.category, seconds: line.seconds, bpm: line.bpm, timing: line.timing, gain: line.gain))
            }
        }
        return groups
    }

    var body: some View {
        let warmups = Set(blocks.filter { $0.role == .warmup }.map(\.name))
        let groups = Self.groups(summary.lines)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Metric.medium) {
                    Text("Session done").sectionLabel()
                    Text(Format.duration(summary.seconds))
                        .font(.figure(72))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    // The session is drawn once more, in the order it was played.
                    CodeStrip(parts: summary.lines.enumerated().map { .init(id: $0, category: $1.category, weight: $1.seconds) })
                        .drawnIn(after: 0.1)
                }
                .padding(.vertical, Metric.large)

                if let question = app.guide.question { ask(question).arrives(1) }

                if !warmups.isEmpty {
                    let warm = groups.filter { warmups.contains($0.name) }
                    if !warm.isEmpty {
                        VStack(spacing: 0) {
                        Rule()
                        HStack(spacing: Metric.medium) {
                            SkillSymbol(category: .warmup).font(.subheadline)
                            Text("Warm-up").font(.body.weight(.medium))
                            Spacer(minLength: 0)
                            Text(Format.duration(warm.reduce(0) { $0 + $1.seconds }) + (warm.compactMap(\.bpm).last.map { " · \($0) BPM" } ?? ""))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Color.tavaSecondary)
                        }
                        .padding(.vertical, Metric.medium)
                        .accessibilityElement(children: .combine)
                        }
                        .arrives(2)
                    }
                }
                // The total is there at once; the exercises follow it down the page.
                let played = groups.filter { !warmups.contains($0.name) }
                ForEach(Array(played.enumerated()), id: \.element.id) { index, group in
                    VStack(alignment: .leading, spacing: 0) {
                        Rule()
                        row(group)
                    }
                    .arrives(index + 3)
                }
                if let tomorrow { next(tomorrow) }
            }
            .padding(.horizontal, Metric.large)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.tavaGround)
        .safeAreaInset(edge: .top, spacing: 0) {
            // Keeps the page from sliding up under the clock.
            Color.tavaGround.frame(height: 0).background(Color.tavaGround, ignoresSafeAreaEdges: .top)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onDone) {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: Platform.actionWidth, minHeight: Platform.actionHeight)
            }
            .buttonStyle(.action)
            .pinnedAction()
        }
        .tavaFeedback(.success, trigger: summary.id)
        // A rating or an answer changes tomorrow while it is being looked at.
        .task(id: Changes(ratings: entries.map(\.rating), answers: app.memory.answers.count)) { plan() }
    }

    private struct Changes: Equatable {
        var ratings: [Int?]
        var answers: Int
    }

    private func plan() {
        guard let day = Calendar.current.date(byAdding: .day, value: 1, to: .now) else { return }
        let input = DayPlan.input(context: context, answers: app.memory.answers, now: day, calendar: .current)
        let minutes = app.memory.minutes ?? Planner.usualMinutes(input.entries, calendar: .current)
        withMotion(.unfold) { tomorrow = Planner.plan(PlanRequest(minutes: minutes), input) }
    }

    private func row(_ group: Group) -> some View {
        let own = entries.filter { $0.exerciseName == group.name && $0.canEdit }
        return VStack(alignment: .leading, spacing: Metric.medium) {
            HStack(spacing: Metric.medium) {
                SkillSymbol(category: group.category).font(.subheadline)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.name).font(.body.weight(.medium)).lineLimit(1)
                    HStack(spacing: Metric.small) {
                        Text(Format.duration(group.seconds))
                        if let bpm = group.bpm { Text("\(bpm) BPM") }
                        if let timing = group.timing { TimingLabel(score: timing) }
                    }
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.tavaSecondary)
                }
                Spacer(minLength: Metric.small)
                TempoTrend(values: trend(own.first), color: group.category.color)
                if let gain = group.gain {
                    Label("+\(gain)", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.tavaGain)
                        .accessibilityLabel("\(gain) BPM above your previous best")
                }
            }
            .accessibilityElement(children: .combine)
            if let flams = own.last?.noteTiming?.flams { FlamSummary(flams: flams, color: group.category.color) }
            // What was measured needs no rating.
            if group.timing == nil, let last = own.last {
                LevelPicker(
                    level: Binding(get: { last.canEdit ? last.rating : nil }, set: { value in
                        for entry in own where entry.canEdit { entry.rating = value }
                        context.saveJournal()
                    }),
                    title: Rating.title, label: group.name + " rating")
            }
        }
        .padding(.vertical, Metric.medium)
    }

    /// The best tempo of each of the last ten days with this exercise.
    private func trend(_ entry: PracticeEntry?) -> [Int] {
        guard let exercise = entry?.exercise else { return [] }
        let samples = (exercise.entries ?? []).map { $0.sample(at: .now) }
        return Stats.bpmSeries(samples, exerciseID: exercise.id, calendar: .current).suffix(10).map(\.bpm)
    }

    private func ask(_ question: CoachQuestion) -> some View {
        VStack(alignment: .leading, spacing: Metric.medium) {
            Rule()
            Text(question.text)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let answered {
                Label(answered.result, systemImage: "checkmark")
                    .font(.subheadline)
                    .foregroundStyle(Color.tavaSecondary)
                    .transition(.opacity)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Metric.small) { options(question) }.fixedSize()
                    VStack(alignment: .leading, spacing: Metric.small) { options(question) }
                }
            }
        }
        .padding(.bottom, Metric.large)
    }

    private func options(_ question: CoachQuestion) -> some View {
        ForEach(question.options) { option in
            Button(option.title) {
                app.guide.answer(option)
                withMotion(.unfold) { answered = option }
            }
            .buttonStyle(.actionQuiet)
        }
    }

    private func next(_ plan: SessionPlan) -> some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            Rule()
            Text("Next time").sectionLabel().padding(.top, Metric.medium)
            Text(plan.why)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(plan.focuses.map { $0.isFree ? $0.name : "\($0.name) \($0.bpm)" }.joined(separator: ", "))
                .font(.subheadline)
                .foregroundStyle(Color.tavaSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .padding(.bottom, Metric.large)
        .accessibilityElement(children: .combine)
    }
}

/// A tempo's last days as a line with a dot on today.
struct TempoTrend: View {
    let values: [Int]
    var color = Color.tavaInk

    var body: some View {
        if values.count > 1, let low = values.min(), let high = values.max() {
            Canvas { context, size in
                let span = Double(max(4, high - low))
                func point(_ index: Int) -> CGPoint {
                    CGPoint(
                        x: 3 + (size.width - 6) * Double(index) / Double(values.count - 1),
                        y: size.height - 3 - (size.height - 6) * Double(values[index] - low) / span)
                }
                var line = Path()
                line.move(to: point(0))
                for index in 1..<values.count { line.addLine(to: point(index)) }
                context.stroke(line, with: .color(.tavaMark), style: StrokeStyle(lineWidth: Metric.line, lineJoin: .round))
                let end = point(values.count - 1)
                context.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(color))
            }
            .frame(width: 64, height: 24)
            .accessibilityLabel("Tempo from \(values[0]) to \(values[values.count - 1])")
        }
    }
}
