#if os(iOS)
import ActivityKit
#endif
import Foundation

/// What the Lock Screen and Dynamic Island show for a running practice session. Compiled
/// into both the app, which starts and updates the activity, and the widget extension,
/// which draws it.
nonisolated struct SessionActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var exerciseName: String
        /// SF Symbol for the exercise's category.
        var symbol: String
        /// The moment the exercise clock would have started had it never been paused. Nil
        /// while paused, or between exercises.
        var runningSince: Date?
        /// Seconds on the exercise clock while it is not running.
        var pausedElapsed: TimeInterval
        var bpm: Int?
        /// For example "Step 2 of 5" in a routine.
        var detail: String?
    }

    var sessionID: UUID
}

#if os(iOS)
// Live Activities exist on iPhone and iPad only. The Mac keeps the plain values.
extension SessionActivityAttributes: ActivityAttributes {}
#endif
