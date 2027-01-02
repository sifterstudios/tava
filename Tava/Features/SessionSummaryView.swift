import SwiftData
import SwiftUI

/// What a finished session added up to, with each tempo compared to the best before it.
struct SessionSummary: Equatable, Identifiable {
    struct Line: Equatable, Identifiable {
        var id: UUID
        var name: String
        var category: ExerciseCategory
        var seconds: TimeInterval
        var bpm: Int?
        var timing: Int?
        var timingContext: String?
        /// The best tempo logged for this exercise before this session, if any.
        var previousBest: Int?

        /// How far above the previous best this tempo is. Nil when it is not a new best
        /// or there is nothing to compare with.
        var gain: Int? {
            guard let bpm, let previousBest, bpm > previousBest else { return nil }
            return bpm - previousBest
        }
    }

    var seconds: TimeInterval
    var id: UUID
    var lines: [Line]

    var bests: Int { lines.filter { $0.gain != nil }.count }

    var entryFilter: Predicate<PracticeEntry> {
        let ids = lines.map(\.id)
        return #Predicate<PracticeEntry> { ids.contains($0.id) }
    }

    init(session: PracticeSession, now: Date = .now) {
        id = session.id
        let entries = session.sortedEntries
        seconds = entries.reduce(0) { $0 + $1.elapsed(at: now) }
        // An exercise practised twice in the session is compared with what came before
        // the session, not with its own earlier entry.
        let inSession = Set(entries.map(\.id))
        lines = entries.map { entry in
            let earlier = (entry.exercise?.entries ?? [])
                .filter { !inSession.contains($0.id) && $0.startedAt < session.startedAt }
                .compactMap(\.bpm)
            return Line(
                id: entry.id, name: entry.exerciseName, category: entry.category,
                seconds: entry.elapsed(at: now), bpm: entry.bpm, timing: entry.timingScore,
                timingContext: entry.timingContext, previousBest: earlier.max())
        }
    }
}

/// What the session came to, shown where the session was: the time, then each exercise
/// with its tempo, its timing, any new best, and a bar to say how it went.
struct SessionSummaryView: View {
    @Query private var entries: [PracticeEntry]
    let summary: SessionSummary
    let onDone: () -> Void

    init(summary: SessionSummary, onDone: @escaping () -> Void) {
        self.summary = summary
        self.onDone = onDone
        _entries = Query(filter: summary.entryFilter)
    }

    var body: some View {
        let editable = Dictionary(entries.filter(\.canEdit).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Metric.tight) {
                    Text("Session done")
                        .sectionLabel()
                    Text(Format.duration(summary.seconds))
                        .font(.figure(72))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(headline(summary))
                        .font(.subheadline)
                        .foregroundStyle(Color.tavaSecondary)
                }
                .padding(.vertical, Metric.large)
                .accessibilityElement(children: .combine)

                // The total is there at once; the exercises follow it down the page.
                ForEach(Array(summary.lines.enumerated()), id: \.element.id) { index, line in
                    VStack(alignment: .leading, spacing: 0) {
                    Rule()
                    VStack(alignment: .leading, spacing: Metric.small) {
                        HStack(spacing: Metric.medium) {
                            SkillSymbol(category: line.category)
                                .font(.subheadline)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: Metric.small) {
                                    Text(Format.duration(line.seconds))
                                    if let bpm = line.bpm {
                                        Text("\(bpm) BPM")
                                    }
                                    if let timing = line.timing, line.timingContext == nil {
                                        TimingLabel(score: timing)
                                    }
                                }
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Color.tavaSecondary)
                                if let timing = line.timing, let context = line.timingContext {
                                    TimingLabel(score: timing, context: context)
                                        .font(.system(.caption, design: .monospaced))
                                }
                            }
                            Spacer(minLength: 0)
                            if let gain = line.gain {
                                Label("+\(gain)", systemImage: "arrow.up.right")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.tavaGain)
                                    .accessibilityLabel("\(gain) BPM above your previous best")
                            }
                        }
                        .accessibilityElement(children: .combine)
                        // Rated here, once the playing is over, instead of during it.
                        if let entry = editable[line.id] {
                            LevelPicker(
                                level: entry.edit(\.rating, fallback: nil),
                                title: Rating.title, label: line.name + " rating")
                        }
                    }
                    .padding(.vertical, Metric.medium)
                    }
                    .arrives(index + 1)
                }
            }
            .padding(.horizontal, Metric.large)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.tavaGround)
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
    }

    private func headline(_ summary: SessionSummary) -> String {
        let count = summary.lines.count
        let exercises = "\(count) \(count == 1 ? "exercise" : "exercises")"
        switch summary.bests {
        case 0: return exercises
        case 1: return "\(exercises), 1 new best tempo"
        default: return "\(exercises), \(summary.bests) new best tempos"
        }
    }
}
