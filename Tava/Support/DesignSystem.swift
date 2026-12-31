import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// The Line map design system. Practice is drawn the way a metro map draws a city: a skill
// area is a line with its own colour, an exercise is a station, a routine or a session is
// a route. Every screen takes its colours, spacing, shapes and type from here.
// DESIGN.md describes the rules; this file is where they are enforced.

// MARK: Colour

extension Color {
    /// A colour with a value for each appearance, given as 0xRRGGBB.
    init(light: UInt32, dark: UInt32) {
        #if os(iOS)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
        #endif
    }

    // Ground and ink. Midnight enamel at night, porcelain tile by day.

    /// The page behind everything.
    static let tavaGround = Color(light: 0xEEF1F8, dark: 0x0B1430)
    /// A panel resting on the ground.
    static let tavaPanel = Color(light: 0xFFFFFF, dark: 0x14224A)
    /// A well, track or field set into a panel.
    static let tavaWell = Color(light: 0xE4E9F4, dark: 0x1E3060)
    /// Text and the main action.
    static let tavaInk = Color(light: 0x0F1B3D, dark: 0xF4F6FB)
    /// Text on the main action: the ground showing through the ink.
    static let tavaOnInk = Color(light: 0xFFFFFF, dark: 0x0B1430)
    /// Hairlines, and the part of a line not yet travelled.
    static let tavaRule = Color(light: 0xC9D1E3, dark: 0x2C3F73)

    // Signals.

    /// Tava's own line: links, switches and selection.
    static let tavaSignal = Color(light: 0x0B7F75, dark: 0x2DD4BF)
    /// Tempo and the click, and nothing else.
    static let tavaTempo = Color(light: 0xA85A00, dark: 0xFFC857)
    /// The click's own button: amber under midnight ink in both appearances.
    static let tavaTempoFill = Color(light: 0xFFB627, dark: 0xFFC857)
    /// Off the mark or running live: a loose hit, the recording dot.
    static let tavaAlert = Color(light: 0xD9480F, dark: 0xFF8A5B)
    /// A new best or a target reached.
    static let tavaGain = Color(light: 0x23803A, dark: 0x5FD38A)
}

#if os(iOS)
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

extension ExerciseCategory {
    /// The colour of this skill area's line, the same in every chart, list and route.
    var color: Color {
        switch self {
        case .warmup: Color(light: 0xD9480F, dark: 0xFF9F5A)
        case .rudiments: Color(light: 0x1C7ED6, dark: 0x5CB8FF)
        case .technique: Color(light: 0x6741D9, dark: 0xA08BFF)
        case .grooves: Color(light: 0xE03131, dark: 0xFF6B6B)
        case .fills: Color(light: 0xC2255C, dark: 0xFF7EB6)
        case .independence: Color(light: 0x2F9E44, dark: 0x5FD38A)
        case .reading: Color(light: 0x8D6E4A, dark: 0xD0A97A)
        case .repertoire: Color(light: 0x364FC7, dark: 0x8098FF)
        case .improvisation: Color(light: 0x0C8599, dark: 0x5FE0E0)
        case .other: Color(light: 0x6B7280, dark: 0x9AA6C4)
        }
    }
}

// MARK: Measures

/// Spacing, shape and stroke. Views use these names, never a number of their own.
enum Metric {
    /// Inside a tight group: an icon and its label, two lines of one row.
    static let tight: CGFloat = 4
    /// Between the parts of one row or control.
    static let small: CGFloat = 8
    /// Between rows of one group.
    static let medium: CGFloat = 12
    /// Panel padding, and between panels.
    static let large: CGFloat = 16
    /// Between groups on a page.
    static let section: CGFloat = 24

    /// The corner of a panel.
    static let panelRadius: CGFloat = 20
    /// The corner of a well or a field inside a panel.
    static let wellRadius: CGFloat = 12
    /// The stroke of a route line and of a station's ring.
    static let line: CGFloat = 4
    /// A station on a line.
    static let station: CGFloat = 16
    /// The station you are at.
    static let currentStation: CGFloat = 22
}

enum Surface {
    static var panel: RoundedRectangle { RoundedRectangle(cornerRadius: Metric.panelRadius, style: .continuous) }
    static var well: RoundedRectangle { RoundedRectangle(cornerRadius: Metric.wellRadius, style: .continuous) }
}

// MARK: Type

extension Font {
    /// The one number a screen is about: the clock, the tempo, the streak.
    static func figure(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded).monospacedDigit()
    }

    /// The heading of a panel or a pane.
    static let panelTitle = Font.system(.headline, design: .rounded, weight: .bold)
}

// MARK: Root

extension View {
    /// The style every window and sheet starts from: the ink, the rounded face and the
    /// signal colour for the system's own controls.
    func tavaStyle() -> some View {
        fontDesign(.rounded)
            .tint(Color.tavaSignal)
            .foregroundStyle(Color.tavaInk)
    }
}

// MARK: Panel

/// A group of content resting on the ground. Depth comes from the tone of the panel, never
/// from a shadow or a border.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Metric.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.tavaPanel, in: Surface.panel)
    }
}

// MARK: Actions

/// A capsule button. The main action on a screen is ink; a supporting one is an outline.
struct ActionButtonStyle: ButtonStyle {
    enum Rank {
        case main, quiet, icon
    }

    var rank: Rank = .main
    /// Fills the main action with a signal colour instead of ink: amber for the click.
    var fill: Color?

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, style: self)
    }

    private struct Face: View {
        @Environment(\.isEnabled) private var isEnabled
        #if os(macOS)
        @State private var isHovered = false
        #endif
        let configuration: Configuration
        let style: ActionButtonStyle

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .fontWeight(.bold)
                .padding(.horizontal, style.rank == .icon ? 0 : Metric.large)
                .padding(.vertical, style.rank == .icon ? 0 : Platform.buttonPadding)
                .frame(minHeight: Platform.minimumTarget)
                .foregroundStyle(foreground)
                .background { background }
                .scaleEffect(pressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(.snappy(duration: 0.14), value: pressed)
                .contentShape(.capsule)
                #if os(macOS)
                .brightness(isHovered && isEnabled && !pressed ? 0.06 : 0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
                #endif
        }

        private var foreground: Color {
            switch style.rank {
            case .main: style.fill == nil ? .tavaOnInk : Color(light: 0x0B1430, dark: 0x0B1430)
            case .quiet, .icon: .tavaInk
            }
        }

        @ViewBuilder
        private var background: some View {
            switch style.rank {
            case .main: Capsule().fill(style.fill ?? Color.tavaInk)
            case .quiet, .icon: Capsule().strokeBorder(Color.tavaInk, lineWidth: 1.5)
            }
        }
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    /// The main action on a screen.
    static var action: ActionButtonStyle { ActionButtonStyle() }
    /// The main action of a tempo control, in the click's colour.
    static func action(fill: Color) -> ActionButtonStyle { ActionButtonStyle(fill: fill) }
    /// A supporting action next to a main one.
    static var actionQuiet: ActionButtonStyle { ActionButtonStyle(rank: .quiet) }
    /// A round button holding one symbol.
    static var actionIcon: ActionButtonStyle { ActionButtonStyle(rank: .icon) }
}

// MARK: The route line

/// Where a station is relative to the traveller.
enum StationState {
    /// Already played.
    case passed
    /// Where you are now.
    case current
    /// Still ahead.
    case ahead
}

/// One station: a disc on its line. Passed stations are filled, the current one is the
/// ground with the line's colour as a ring, and the ones ahead are hollow.
struct Station: View {
    var state: StationState = .passed
    var color: Color = .tavaSignal

    var body: some View {
        let size = state == .current ? Metric.currentStation : Metric.station
        ZStack {
            switch state {
            case .passed:
                Circle().fill(color)
            case .current:
                Circle().fill(Color.tavaInk)
                Circle().strokeBorder(color, lineWidth: Metric.line)
            case .ahead:
                Circle().fill(Color.tavaPanel)
                Circle().strokeBorder(color, lineWidth: Metric.line - 1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A row on a vertical route: its station, the line running through it to the rows above
/// and below, and the row's content beside it. Rows must touch for the line to join up.
/// Where a row sits on its route, which decides how far the line runs through it.
enum RoutePlace {
    case first, middle, last, only

    /// The place of row `index` among `count` rows.
    init(index: Int, count: Int) {
        if count <= 1 { self = .only } else if index == 0 { self = .first } else if index == count - 1 { self = .last } else { self = .middle }
    }
}

struct RouteStop<Content: View>: View {
    var place: RoutePlace = .middle
    var state: StationState = .passed
    var color: Color = .tavaSignal
    /// The colour of the line leaving this station, when the next one is on another line.
    var nextColor: Color?
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .center, spacing: Metric.medium) {
            Station(state: state, color: color)
                .frame(width: Metric.currentStation)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Metric.small)
        .background(alignment: .leading) {
            GeometryReader { geometry in
                let x = Metric.currentStation / 2
                let middle = geometry.size.height / 2
                if place == .middle || place == .last {
                    segment(from: 0, to: middle, x: x, color: state == .ahead ? Color.tavaRule : color)
                }
                if place == .middle || place == .first {
                    segment(
                        from: middle, to: geometry.size.height, x: x,
                        color: state == .passed ? (nextColor ?? color) : Color.tavaRule)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func segment(from: CGFloat, to: CGFloat, x: CGFloat, color: Color) -> some View {
        Path { path in
            path.move(to: CGPoint(x: x, y: from))
            path.addLine(to: CGPoint(x: x, y: to))
        }
        .stroke(color, style: StrokeStyle(lineWidth: Metric.line, lineCap: .butt))
    }
}

/// A horizontal route: stations spread along one line, for the week or a routine's steps.
/// The line is coloured up to the current station and ruled after it.
struct RouteStrip: View {
    struct Stop: Identifiable {
        var id: Int
        var state: StationState
        var color: Color
    }

    let stops: [Stop]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stops) { stop in
                Station(state: stop.state, color: stop.color)
                    .frame(maxWidth: .infinity)
                    .frame(height: Metric.currentStation)
            }
        }
        .background {
            GeometryReader { geometry in
                let step = geometry.size.width / CGFloat(max(stops.count, 1))
                let y = geometry.size.height / 2
                ForEach(stops.dropLast()) { stop in
                    Path { path in
                        path.move(to: CGPoint(x: step * (CGFloat(stop.id) + 0.5), y: y))
                        path.addLine(to: CGPoint(x: step * (CGFloat(stop.id) + 1.5), y: y))
                    }
                    .stroke(stop.state == .passed ? stop.color : Color.tavaRule, lineWidth: Metric.line)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A track that fills along its length: time against a goal, form against 100.
struct LineMeter: View {
    var value: Double
    var color: Color = .tavaSignal
    var height: CGFloat = Metric.line * 2

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.tavaWell)
                Capsule().fill(color)
                    .frame(width: max(height, geometry.size.width * min(1, max(0, value))))
                    .opacity(value > 0 ? 1 : 0)
                    .animation(.smooth, value: value)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
