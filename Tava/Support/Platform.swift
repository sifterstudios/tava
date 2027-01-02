import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Launch arguments for screenshots and tests. `-demoData` fills an in-memory journal;
/// `-demoDataDark` and `-demoDataLight` do the same and force that appearance.
enum Demo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-demoData") || appearance != nil

    /// Tests and the demo run without a sound, so they can run while someone uses the
    /// computer. The clock and the bars are the same. `-demoSound` turns the demo's on.
    static let isSilent = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || isOn && !ProcessInfo.processInfo.arguments.contains("-demoSound")

    /// An empty set of defaults of the demo's own.
    static func freshDefaults() -> UserDefaults {
        UserDefaults.standard.removePersistentDomain(forName: "tava.demo")
        return UserDefaults(suiteName: "tava.demo") ?? .standard
    }

    static var appearance: ColorScheme? {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demoDataDark") { return .dark }
        if arguments.contains("-demoDataLight") { return .light }
        return nil
    }

    /// `-demoOpen <name>` starts on that exercise in the Library, for screenshots of the
    /// Mac where nothing can click. Put it before `-demoDataDark`: after it, AppKit reads
    /// the pair as a setting and the name as a file to open, and no window appears.
    static var openExercise: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard isOn, let flag = arguments.firstIndex(of: "-demoOpen"), arguments.indices.contains(flag + 1)
        else { return nil }
        return arguments[flag + 1]
    }

    /// `-demoScreen metronome` opens the metronome, and `-demoScreen session` starts an
    /// exercise with a tempo, for screenshots of the two screens that hold the tempo dial.
    static var screen: String? {
        isOn ? UserDefaults.standard.string(forKey: "demoScreen") : nil
    }
}

/// The few places where iPhone/iPad and Mac need different calls.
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

    /// Vertical padding inside an action button. Mac buttons are flatter.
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

    /// Feedback that depends on what changed: nil for a change that should stay silent.
    func tavaFeedback<Trigger: Equatable>(
        trigger: Trigger, _ feedback: @escaping (Trigger, Trigger) -> SensoryFeedback?
    ) -> some View {
        #if os(iOS)
        sensoryFeedback(trigger: trigger, feedback)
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
                Rule()
                SessionAccessory(session: session)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color.tavaGround)
            }
        }
        #endif
    }
}
