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
    /// Tava's signal colour, as in the app's design system. The extension shares no code
    /// with the app, so the two values are repeated here.
    static let tavaTeal = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x2D / 255, green: 0xD4 / 255, blue: 0xBF / 255, alpha: 1)
            : UIColor(red: 0x0B / 255, green: 0x7F / 255, blue: 0x75 / 255, alpha: 1)
    })
}
