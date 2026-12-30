import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The few places where iPhone/iPad and Mac need different calls. Everything else is shared.
enum Platform {
    /// Keeps the display on during a session. A Mac at a desk does not need it.
    static func keepScreenAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    /// Smallest comfortable control height: a finger on iOS, a pointer on the Mac.
    static var minimumTarget: CGFloat {
        #if os(iOS)
        44
        #else
        30
        #endif
    }

    /// Vertical padding inside a raised button. Mac buttons are flatter.
    static var buttonPadding: CGFloat {
        #if os(iOS)
        10
        #else
        2
        #endif
    }

    /// A screen's main action spans the width on a phone and is a normal button on the Mac.
    static var actionWidth: CGFloat {
        #if os(iOS)
        .infinity
        #else
        220
        #endif
    }

    static var actionHeight: CGFloat {
        #if os(iOS)
        36
        #else
        26
        #endif
    }

    /// A control height: the given value under a finger, a pointer-sized one on the Mac.
    static func height(_ touch: CGFloat, mac: CGFloat = 26) -> CGFloat {
        #if os(iOS)
        touch
        #else
        mac
        #endif
    }

    static func successHaptic() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    /// Posted at midnight and, on iOS, when the clock or time zone changes.
    static var dayOrClockChanged: Notification.Name {
        #if os(iOS)
        UIApplication.significantTimeChangeNotification
        #else
        .NSCalendarDayChanged
        #endif
    }
}

extension ToolbarItemPlacement {
    static var tavaLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .cancellationAction
        #endif
    }

    /// The Mac sheet needs a confirmation action to show Done.
    static var tavaDone: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .confirmationAction
        #endif
    }

    static var tavaTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}

extension View {
    func tavaFeedback<Trigger: Equatable>(_ feedback: SensoryFeedback, trigger: Trigger) -> some View {
        #if os(iOS)
        sensoryFeedback(feedback, trigger: trigger)
        #else
        self
        #endif
    }

    func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    func largeTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    /// Gives a sheet without a list a size on the Mac, where sheets do not size themselves.
    func macSheetSize(width: CGFloat = 460, height: CGFloat = 520) -> some View {
        #if os(macOS)
        frame(minWidth: width, minHeight: height)
        #else
        self
        #endif
    }

    /// The session takes the whole screen on iPhone and iPad. On the Mac it lives in the
    /// Today window, so asking to show it only clears the request; RootView switches section.
    func sessionCover<Cover: View>(
        isPresented: Binding<Bool>, onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #else
        onChange(of: isPresented.wrappedValue) { _, shown in
            if shown { isPresented.wrappedValue = false }
        }
        #endif
    }

    /// The running session's bar: above the tab bar on iOS, along the bottom of the window on Mac.
    @ViewBuilder
    func sessionBar(_ session: PracticeSession?) -> some View {
        #if os(iOS)
        tabViewBottomAccessory(isEnabled: session != nil) {
            if let session {
                SessionAccessory(session: session)
            }
        }
        #else
        VStack(spacing: 0) {
            self
            if let session {
                Divider()
                SessionAccessory(session: session)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color.tavaSurface)
            }
        }
        #endif
    }
}
