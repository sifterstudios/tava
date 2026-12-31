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
    /// The app's ink. The extension shares no code with the app; in a widget the system's
    /// own primary colour is that ink in both appearances.
    static let tavaTeal = Color.primary
}
