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
        /// The best tempo logged for this exercise before this session, if any.
        var previousBest: Int?
        var rating: Int?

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
                seconds: entry.elapsed(at: now), bpm: entry.bpm, timing: entry.timingScore, previousBest: earlier.max(),
                rating: entry.rating)
        }
    }
}

struct SessionSummaryView: View {
    @Environment(\.dismiss) private var dismiss
    let summary: SessionSummary

    var body: some View {
        NavigationStack {
            // A short summary fits its sheet. A session can have any number of entries, so a
            // long one scrolls on the Mac instead of outgrowing the window.
            EditorForm(height: summary.lines.count > 5 ? 540 : nil) {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Color.tavaSignal)
                        Text(Format.duration(summary.seconds))
                            .font(.system(size: 44, weight: .bold, design: .default))
                            .monospacedDigit()
                        Text(headline(summary))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .accessibilityElement(children: .combine)
                }

                Section("What you practised") {
                    ForEach(summary.lines) { line in
                        HStack(spacing: 12) {
                            Image(systemName: line.category.symbol)
                                .font(.subheadline)
                                .foregroundStyle(line.category.color)
                                .iconTile(line.category.color)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.name)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    Text(Format.duration(line.seconds))
                                    if let bpm = line.bpm {
                                        Text("\(bpm) BPM")
                                            .foregroundStyle(Color.tavaTempo)
                                    }
                                    if let timing = line.timing {
                                        TimingLabel(score: timing)
                                    }
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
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
                    }
                }
            }
            .navigationTitle("Session done")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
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
