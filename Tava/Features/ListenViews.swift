import Charts
import SwiftData
import SwiftUI

/// The part of the tempo card that listens: a button to start, then each hit as a dot
/// either side of the click, and the take's tightness.
struct ListenPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener
    @Bindable var entry: PracticeEntry

    var body: some View {
        VStack(spacing: 10) {
            if listener.isListening {
                TimingLane(deviations: listener.recent, showDirection: listener.offsetIsReliable)
                    .frame(height: 44)
                if let result = listener.result {
                    reading(
                        score: result.score, spread: result.spreadMs,
                        offset: listener.offsetIsReliable ? result.offsetMs : nil)
                } else {
                    Text(listener.hitCount == 0 ? "Listening. Play along with the click." : "\(listener.hitCount) hits. Keep going.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button {
                    listener.stop()
                } label: {
                    Label("Stop listening", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.raisedQuiet)
                .font(.subheadline.weight(.semibold))
            } else {
                if let score = entry.timingScore, let spread = entry.timingSpreadMs {
                    reading(score: score, spread: spread, offset: entry.timingOffsetMs)
                }
                Button {
                    Task { await listener.start(with: metronome, report: save) }
                } label: {
                    Label(entry.timingScore == nil ? "Listen to my timing" : "Listen again", systemImage: "ear")
                        .frame(maxWidth: .infinity, minHeight: Platform.height(32))
                }
                .buttonStyle(.raisedQuiet)
                .font(.subheadline.weight(.semibold))
                if let problem = listener.problem {
                    Text(Self.explanation(problem))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        // A take belongs to one exercise, and to a session that is on screen.
        .onChange(of: entry.id) { listener.stop() }
        .onChange(of: phase) {
            if phase == .background { listener.stop() }
        }
        .onDisappear { listener.stop() }
    }

    private func reading(score: Int, spread: Double, offset: Double?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(score)")
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(score)))
            VStack(alignment: .leading, spacing: 1) {
                Text("Tightness, of 100")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        { [entry, context] result, offsetIsReliable in
            guard entry.modelContext != nil, !entry.isDeleted else { return }
            entry.timingScore = result.score
            entry.timingSpreadMs = result.spreadMs
            entry.timingOffsetMs = offsetIsReliable ? result.offsetMs : nil
            entry.timingHits = result.hits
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
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: width * 10 / range)
                Rectangle()
                    .fill(Color.primary.opacity(0.5))
                    .frame(width: 2)
                ForEach(Array(deviations.enumerated()), id: \.offset) { index, deviation in
                    let clamped = min(range, max(-range, deviation))
                    let age = Double(deviations.count - 1 - index)
                    Rectangle()
                        .fill(abs(deviation) <= 10 ? Color.accentColor : Color.orange)
                        .frame(width: 4, height: geometry.size.height * 0.6)
                        .opacity(max(0.12, 1 - age / 24))
                        .position(x: middle + clamped / range * (middle - 2), y: geometry.size.height / 2)
                }
            }
            .clipShape(Tava.shape)
            .overlay(alignment: .bottomLeading) { if showDirection { edge("ahead") } }
            .overlay(alignment: .bottomTrailing) { if showDirection { edge("behind") } }
        }
        .accessibilityHidden(true)
    }

    private func edge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
    }
}

/// The timing score of an entry in a row of facts about it.
struct TimingLabel: View {
    let score: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "waveform.path")
            Text("\(score)")
        }
        .foregroundStyle(.tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tightness \(score) of 100")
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
                .foregroundStyle(.tint)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            if series.count <= 40 {
                PointMark(x: .value("Day", point.day, unit: .day), y: .value("Tightness", point.bpm))
                    .symbolSize(28)
                    .foregroundStyle(.tint)
            }
        }
        .chartYScale(domain: 0...100)
        .chartXScale(domain: from...through)
        .chartPlotStyle { $0.padding(.trailing, 28) }
        .chartXAxis { AxisMarks(preset: .extended) }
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
