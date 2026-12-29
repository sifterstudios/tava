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
    /// Tava's teal. The extension has no asset catalog, so the brand colours live here.
    static let tavaTeal = Color(red: 0.10, green: 0.59, blue: 0.61)
    static let tavaViolet = Color(red: 0.55, green: 0.42, blue: 0.94)
}
