import SwiftUI
import WidgetKit

@main
struct TavaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        SessionLiveActivity()
    }
}

extension Color {
    /// On a widget the system supplies ink for the current appearance and rendering mode.
    static let tavaInk = Color.primary
    /// A Live Activity sits on a dark ground in both appearances.
    static let activityGround = Color.black.opacity(0.8)
    static let activityInk = Color.white
}
