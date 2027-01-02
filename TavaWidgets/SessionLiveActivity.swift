import ActivityKit
import SwiftUI
import WidgetKit

/// The running practice session on the Lock Screen and in the Dynamic Island.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .padding(16)
                .activityBackgroundTint(Color.activityGround)
                .activitySystemActionForegroundColor(Color.activityInk)
                .widgetURL(URL(string: "tava://session"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol)
                        .font(.title2)
                        .foregroundStyle(Color.activityInk)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ExerciseClock(state: context.state)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: 96, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.exerciseName)
                        .font(.headline)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DetailLine(state: context.state)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: context.state.runningSince == nil ? "pause.fill" : context.state.symbol)
                    .foregroundStyle(Color.activityInk)
            } compactTrailing: {
                ExerciseClock(state: context.state)
                    .font(.caption.monospacedDigit())
                    .frame(width: 52, alignment: .trailing)
            } minimal: {
                Image(systemName: context.state.runningSince == nil ? "pause.fill" : "metronome.fill")
                    .foregroundStyle(Color.activityInk)
            }
            .widgetURL(URL(string: "tava://session"))
        }
    }
}

private struct LockScreenView: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: state.symbol)
                .font(.title2)
                .foregroundStyle(Color.activityInk)
                .frame(width: 44, height: 44)
                .background(Color.activityInk.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.exerciseName)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.opacity)
                DetailLine(state: state)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ExerciseClock(state: state)
                .font(.system(.title, design: .monospaced).weight(.bold).monospacedDigit())
                .frame(maxWidth: 104, alignment: .trailing)
        }
        .foregroundStyle(Color.activityInk)
    }
}

/// Counts up by itself while the exercise runs; shows the frozen time while paused.
private struct ExerciseClock: View {
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        Group {
            if let since = state.runningSince {
                Text(timerInterval: since...Date.distantFuture, countsDown: false)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(SharedFormat.clock(state.pausedElapsed))
                    .opacity(0.75)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

private struct DetailLine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: SessionActivityAttributes.ContentState

    var body: some View {
        let parts = [
            state.runningSince == nil ? "Paused" : nil,
            state.bpm.map { "\($0) BPM" },
            state.detail,
        ].compactMap { $0 }
        Text(parts.isEmpty ? "Practising" : parts.joined(separator: " · "))
            .lineLimit(1)
            // The system animates an update; the tempo rolls to its new value in it.
            .contentTransition(reduceMotion ? .identity : .numericText())
    }
}
