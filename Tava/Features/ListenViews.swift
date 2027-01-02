import Charts
import SwiftData
import SwiftUI

/// The part of the tempo panel that listens: a button to start, then each hit as a tick
/// either side of the click, and the take's tightness.
struct ListenPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var entry: PracticeEntry

    /// What the panel is doing, which decides what it shows.
    private enum Mode { case calibrating, listening, idle }
    private var mode: Mode { listener.isCalibrating ? .calibrating : listener.isListening ? .listening : .idle }

    var body: some View {
        VStack(spacing: 10) {
            if listener.isCalibrating {
                Text("Calibrating")
                    .sectionLabel()
                Text("\(min(listener.hitCount, Calibration.hitsNeeded)) of \(Calibration.hitsNeeded)")
                    .font(.figure(34))
                    .rolls(min(listener.hitCount, Calibration.hitsNeeded))
                Text("One hit on every beat. Skip subdivisions. Tava measures how late these headphones play it.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    listener.stop()
                } label: {
                    Text("Cancel")
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.actionQuiet)
                .font(.subheadline.weight(.semibold))
            } else if listener.isListening {
                TimingLane(deviations: listener.recent, showDirection: listener.offsetIsReliable)
                    .frame(height: 44)
                if let result = listener.result {
                    reading(
                        score: result.score, spread: result.spreadMs,
                        offset: listener.offsetIsReliable ? result.offsetMs : nil)
                } else {
                    Text(listener.hitCount == 0 ? "Listening. Play along with the click." : "\(listener.hitCount) hits. Keep going.")
                        .font(.subheadline)
                        .foregroundStyle(Color.tavaSecondary)
                }
                Button {
                    listener.stop()
                } label: {
                    Label("Stop listening", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.actionQuiet)
                .font(.subheadline.weight(.semibold))
            } else {
                if let score = entry.timingScore, let spread = entry.timingSpreadMs {
                    reading(score: score, spread: spread, offset: entry.timingOffsetMs)
                    if let context = entry.timingContext {
                        Text(context)
                            .font(.caption)
                            .foregroundStyle(Color.tavaSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Button {
                    listener.pattern = Score.pattern(named: entry.exerciseName, notes: entry.exercise?.notes ?? "")
                    Task { await listener.start(with: metronome, report: save) }
                } label: {
                    Label(entry.timingScore == nil ? "Listen to my timing" : "Listen again", systemImage: "ear")
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.actionQuiet)
                .font(.subheadline.weight(.semibold))
                if let problem = listener.problem {
                    Text(Self.explanation(problem))
                        .font(.footnote)
                        .foregroundStyle(Color.tavaSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                calibration
            }
        }
        // The panel changes height between waiting, listening and calibrating. It opens
        // and closes once per change; the hits themselves are never animated.
        .motion(.unfold, value: mode)
        .motion(.unfold, value: listener.result == nil)
        .motion(.unfold, value: listener.calibrationSucceeded)
        .tavaFeedback(trigger: listener.calibrationSucceeded) { _, succeeded in
            succeeded.map { $0 ? .success : .error }
        }
        .task { await listener.observeCalibration() }
        // A take belongs to one exercise, and to a session that is on screen.
        .onChange(of: entry.id) { listener.stop() }
        .onChange(of: phase) {
            if phase == .background { listener.stop() }
        }
        .onDisappear { listener.stop() }
    }

    /// The zero for ahead and behind: measured once for each pair of headphones.
    private var calibration: some View {
        VStack(spacing: Metric.tight) {
            let controls = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.tight))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Metric.small))
            controls {
                Text(listener.calibrationMs.map { "Headphones calibrated, \(Int($0.rounded())) ms" } ?? "Headphones not calibrated")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Metric.small) }
                if listener.calibrationMs != nil {
                    Button { listener.clearCalibration() } label: {
                        Text("Forget").frame(minHeight: Platform.minimumTarget).contentShape(.rect)
                    }
                    .secondaryAction()
                    .font(.subheadline.weight(.semibold))
                }
                Button {
                    Task { await listener.calibrate(with: metronome) }
                } label: {
                    Text(listener.calibrationMs == nil ? "Calibrate" : "Redo")
                        .frame(minHeight: Platform.minimumTarget).contentShape(.rect)
                }
                .secondaryAction()
                .font(.subheadline.weight(.semibold))
            }
            if let succeeded = listener.calibrationSucceeded {
                Text(succeeded
                    ? "Calibrated. Ahead and behind are now measured from where you hear the click."
                    : "Couldn’t measure a steady delay. Try again with one hit per beat at a slower tempo.")
                    .font(.footnote)
                    .foregroundStyle(succeeded ? Color.tavaSecondary : Color.tavaLive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else if listener.calibrationMs == nil {
                Text("Wireless headphones play the click late. Calibrate once and Tava can tell ahead from behind on every note.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func reading(score: Int, spread: Double, offset: Double?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(score)")
                .font(.figure(34))
                .rolls(score)
            VStack(alignment: .leading, spacing: 1) {
                Text("Tightness, of 100")
                    .font(.caption)
                    .foregroundStyle(Color.tavaSecondary)
                Text(([("±\(Int(spread.rounded())) ms")] + (offset.map { [Timing.offsetText($0)] } ?? [])).joined(separator: " · "))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tightness \(score) of 100")
        .accessibilityValue(
            "Scatter \(Int(spread.rounded())) milliseconds" + (offset.map { ", \(Timing.offsetText($0))" } ?? ""))
    }

    /// The listener keeps the entry it started with, so a take that ends because the
    /// exercise changed is still saved to the right one.
    private var save: (TimingResult, Bool) -> Void {
        { [entry, context, listener] result, offsetIsReliable in
            guard entry.modelContext != nil, !entry.isDeleted else { return }
            entry.record(result, notes: listener.notes, offsetIsReliable: offsetIsReliable)
            context.saveJournal()
        }
    }

    static func explanation(_ problem: Listener.Problem) -> String {
        switch problem {
        case .needsHeadphones:
            "Put the click in headphones first. On the speaker Tava would hear its own click and count it as you."
        case .microphoneDenied:
            "Tava may not use the microphone. Allow it in the Settings app, under Tava."
        case .noMicrophone:
            "No microphone is available right now."
        case .calibrationTempo:
            "Use a steady tempo of \(Calibration.maximumBPM) BPM or less so the delay is shorter than half a beat."
        }
    }
}

/// Each recent hit as a mark left (ahead) or right (behind) of the click in the middle.
struct TimingLane: View {
    let deviations: [Double]
    let showDirection: Bool
    /// Milliseconds from the middle to either edge.
    var range = 40.0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let middle = width / 2
            ZStack {
                Rectangle().fill(Color.tavaWell)
                // The band a tight player stays inside.
                Rectangle()
                    .fill(Color.tavaInk.opacity(0.14))
                    .frame(width: width * 10 / range)
                Rectangle()
                    .fill(Color.tavaInk.opacity(0.5))
                    .frame(width: 2)
                ForEach(Array(deviations.enumerated()), id: \.offset) { index, deviation in
                    let clamped = min(range, max(-range, deviation))
                    // Shorten older ticks instead of fading them into the lane.
                    let age = CGFloat(deviations.count - 1 - index) / CGFloat(max(1, deviations.count - 1))
                    Rectangle()
                        .fill(abs(deviation) <= 10 ? Color.tavaInk : Color.tavaLive)
                        .frame(width: 4, height: geometry.size.height * (0.6 - 0.4 * age))
                        .position(x: middle + clamped / range * (middle - 2), y: geometry.size.height / 2)
                }
            }
            // A first score can change the panel layout on the very hit that produced it.
            // Never interpolate a measured tick from its previous position.
            .transaction { $0.animation = nil }
            .clipShape(Surface.well)
            .overlay(alignment: .bottomLeading) { if showDirection { edge("ahead") } }
            .overlay(alignment: .bottomTrailing) { if showDirection { edge("behind") } }
        }
        .accessibilityHidden(true)
    }

    private func edge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(Color.tavaSecondary)
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
    }
}

/// The timing score of an entry in a row of facts about it.
struct TimingLabel: View {
    let score: Int
    var context: String?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "waveform.path")
            Text("\(score)")
            if let context {
                Text(context)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.tavaInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tightness \(score) of 100")
        .accessibilityValue(context ?? "")
    }
}

/// An exercise's tightness over time, from the takes Tava listened to.
struct TimingChart: View {
    let series: [BPMPoint]

    var body: some View {
        let calendar = Calendar.current
        let lastDay = calendar.startOfDay(for: series.last?.day ?? .now)
        let firstDay = calendar.startOfDay(for: series.first?.day ?? lastDay)
        let from = min(firstDay, calendar.date(byAdding: .day, value: -13, to: lastDay) ?? firstDay)
        let through = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
        Chart(series) { point in
            LineMark(x: .value("Day", point.day, unit: .day), y: .value("Tightness", point.bpm))
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.tavaInk)
                .lineStyle(StrokeStyle(lineWidth: Metric.liveLine, lineCap: .round))
            if series.count <= 40 {
                PointMark(x: .value("Day", point.day, unit: .day), y: .value("Tightness", point.bpm))
                    .symbolSize(28)
                    .foregroundStyle(Color.tavaInk)
            }
        }
        .chartYScale(domain: 0...100)
        .chartXScale(domain: from...through)
        .dayAxis(from: from, through: through)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100])
        }
        .accessibilityLabel("Tightness over time")
        .accessibilityValue(
            series.count > 1
                ? "From \(series.first?.bpm ?? 0) to \(series.last?.bpm ?? 0) of 100 over \(series.count) days"
                : "\(series.first?.bpm ?? 0) of 100")
    }
}
