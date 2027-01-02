import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// The Pulse design system. Tava is drawn like a record sleeve that is nothing but its
// data: a matte ground, thin lines of ink, light monospaced figures, and colour only as
// the small code of a skill area. Every screen takes its colours, spacing, shapes and
// type from here. DESIGN.md describes the rules; this file is where they are enforced.

// MARK: Colour

extension Color {
    /// A colour with a value for each appearance, given as 0xRRGGBB.
    ///
    /// The closures are `@Sendable` so they belong to no actor: SwiftUI resolves a colour
    /// that is changing on its render thread, and one bound to the main actor stops the
    /// app there.
    init(light: UInt32, dark: UInt32) {
        #if os(iOS)
        self.init(uiColor: UIColor { @Sendable traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
        #endif
    }

    // Ground and ink. Matte black at night, uncoated paper by day.

    /// The page behind everything. There are no cards on it: rules divide it.
    static let tavaGround = Color(light: 0xF3F2EE, dark: 0x0B0B0C)
    /// A field or a track set into the ground.
    static let tavaWell = Color(light: 0xE6E5E0, dark: 0x1A1A1B)
    /// Text, data lines and the main action.
    static let tavaInk = Color(light: 0x121212, dark: 0xEDEDEA)
    /// Text on the main action: the ground showing through the ink.
    static let tavaOnInk = Color(light: 0xF3F2EE, dark: 0x0B0B0C)
    /// Secondary control outlines and data marks, distinct from decorative rules.
    static let tavaMark = tavaInk.opacity(0.52)
    /// Supporting text: a reason, a unit, a caption. Dark enough to read at small sizes.
    static let tavaSecondary = Color(light: 0x5E5E5B, dark: 0xA6A6A2)
    /// Hairlines, and the part of a track not yet filled.
    static let tavaRule = Color(light: 0xC6C5BE, dark: 0x3A3A3C)

    // Signals. The only colour besides the skill codes, and each has one meaning.

    /// Live: a switch that is on, the recording dot, a hit off the mark.
    static let tavaLive = Color(light: 0xD8431F, dark: 0xFF5A36)
    /// A new best or a target reached.
    static let tavaGain = Color(light: 0x207936, dark: 0x5FD38A)
}

#if os(iOS)
nonisolated private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
nonisolated private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

extension ExerciseCategory {
    /// This skill area's code colour, the same in every list, strip and chart. It marks;
    /// it never colours text.
    var color: Color {
        switch self {
        case .warmup: Color(light: 0xD9480F, dark: 0xFF9F5A)
        case .rudiments: Color(light: 0x1098AD, dark: 0x5AC8C8)
        case .technique: Color(light: 0x5F3DC4, dark: 0x8F8CFF)
        case .grooves: Color(light: 0xE03131, dark: 0xFF6B6B)
        case .fills: Color(light: 0xC2255C, dark: 0xFF7EB6)
        case .independence: Color(light: 0x2F9E44, dark: 0x6BD68A)
        case .reading: Color(light: 0x8D6E4A, dark: 0xC9A27A)
        case .repertoire: Color(light: 0x1C5FD6, dark: 0x6FA8FF)
        case .improvisation: Color(light: 0xB38109, dark: 0xF2C94C)
        case .other: Color(light: 0x6F6F6A, dark: 0x9A9A95)
        }
    }
}

// MARK: Measures

/// Spacing, shape and stroke. Views use these names, never a number of their own.
enum Metric {
    /// Inside a tight group: a symbol and its label, two lines of one row.
    static let tight: CGFloat = 4
    /// Between the parts of one row or control.
    static let small: CGFloat = 8
    /// Between rows of one group.
    static let medium: CGFloat = 12
    /// Section padding, and the page's side margin.
    static let large: CGFloat = 16
    /// The side inset of a list row, matching what the platform gives its own rows.
    static var rowInset: CGFloat { Platform.height(16, mac: 8) }
    /// Between groups on a page.
    static let section: CGFloat = 24

    /// The corner of a button, a field or a well. Nothing is rounder than this.
    static let radius: CGFloat = 4
    /// A hairline.
    static let hair: CGFloat = 1
    /// A data line.
    static let line: CGFloat = 1.5
    /// The data line that is now.
    static let liveLine: CGFloat = 2.5
}

enum Surface {
    static var well: RoundedRectangle { RoundedRectangle(cornerRadius: Metric.radius, style: .continuous) }
}

// MARK: Type

extension Font {
    /// A figure the screen is about: the clock, the tempo, the streak. Light and
    /// monospaced, so it reads as a measurement and its digits do not jump.
    static func figure(_ size: CGFloat) -> Font {
        .system(size: size, weight: .light, design: .monospaced)
    }
}

extension View {
    /// The heading of a section: small monospaced capitals, like the legend on a sleeve.
    func sectionLabel() -> some View {
        font(.system(.caption, design: .monospaced).weight(.medium))
            .textCase(.uppercase)
            .tracking(1)
            .foregroundStyle(Color.tavaSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// The heading of a group of fields. A Mac column form sets a heading flush against the
    /// row above it, so there it brings its own space.
    func formHeading() -> some View {
        sectionLabel()
            #if os(macOS)
            .padding(.top, Metric.medium)
            #endif
    }

    /// The style of content: ink for text and for the system's own buttons, and the live
    /// colour for a switch that is on.
    func tavaContentStyle() -> some View {
        tint(Color.tavaInk)
            .foregroundStyle(Color.tavaInk)
            .toggleStyle(SwitchToggleStyle(tint: .tavaLive))
    }

    /// The style a window starts from. On the Mac the main window's sidebar is left to the
    /// system: ink forced onto it would make the selected item's label vanish into its
    /// own highlight. Each tab takes the content style for itself.
    func tavaStyle(sidebar: Bool = false) -> some View {
        #if os(macOS)
        Group {
            if sidebar { self } else { tavaContentStyle() }
        }
        .background(Color.tavaGround)
        .containerBackground(Color.tavaGround, for: .window)
        .toolbarBackground(Color.tavaGround, for: .windowToolbar)
        #else
        tavaContentStyle()
            .background(Color.tavaGround)
        #endif
    }

    /// The one action pinned under a scrolling page. It carries the ground with it, so the
    /// rows passing beneath are cut cleanly at a rule and never show around the button.
    func pinnedAction() -> some View {
        padding(.horizontal, Metric.large)
            .padding(.vertical, Metric.small)
            .frame(maxWidth: .infinity)
            .background(Color.tavaGround)
            .overlay(alignment: .top) { Rule() }
    }

    /// A supporting action inside the content. On the Mac the system would draw it as a
    /// rounded grey button, so it takes the outline; under a finger it stays plain text.
    func secondaryAction() -> some View {
        #if os(macOS)
        buttonStyle(.actionQuiet)
        #else
        self
        #endif
    }
}

// MARK: Motion

/// The one motion language. Motion in Tava is an instrument's, not a toy's: it answers a
/// touch, shows where something went, or lets a measurement settle, and then it is over.
/// Nothing bounces. Views name one of these; they never write a duration or a curve of
/// their own. What follows the sound (the lit beat, the light on the note, the count) is
/// not here: it is read from the audio clock on every frame.
nonisolated enum Motion: CaseIterable, Sendable {
    /// A button letting go. Pressing down is not animated: the press shows at once.
    case press
    /// A mark arriving or leaving: a tick, a hint, a label taking another's place.
    case quick
    /// Content the app swaps where it stands: one set of controls for another.
    case swap
    /// Something stepped by hand: a bar of the five steps, a number under a stepper.
    case step
    /// Something opening, closing or making room: an editor under its row, a plan reflowing.
    case unfold
    /// One exercise giving way to the next.
    case page
    /// A measurement finding its new value: a meter, a line of the pulse plot, the wheel.
    case settle
    /// A line being drawn, once: the mark on the welcome, a finished session's strip.
    case draw

    /// Seconds until it has arrived. For a spring, the time it is felt to take.
    var duration: Double {
        switch self {
        case .press: 0.14
        case .quick: 0.16
        case .swap: 0.22
        case .step: 0.26
        case .unfold: 0.32
        case .page: 0.35
        case .settle: 0.4
        case .draw: 0.6
        }
    }

    /// True when it changes where things are or how large. Those stop under Reduce Motion;
    /// a change of opacity or colour stays, because it still says what happened.
    var movesThings: Bool {
        switch self {
        case .press, .quick, .swap: false
        case .step, .unfold, .page, .settle, .draw: true
        }
    }

    var animation: Animation {
        switch self {
        // A fade is eased out gently. A steeper curve is over in its first frames and
        // reads as a cut.
        case .press, .quick, .swap: .easeOut(duration: duration)
        // What the app moves leaves fast and lands softly.
        case .page: .timingCurve(0.23, 1, 0.32, 1, duration: duration)
        // What the user moves, and what gives way to it, is a spring with no bounce. A
        // second tap retargets it from where it is, at the speed it has.
        case .step, .unfold, .settle: .spring(duration: duration, bounce: 0)
        // A line crossing the screen starts and ends gently.
        case .draw: .timingCurve(0.77, 0, 0.175, 1, duration: duration)
        }
    }

    /// The animation to use, given the Reduce Motion setting. Movement is dropped; a change
    /// of exercise is still cross-faded.
    func animation(reduced: Bool) -> Animation? {
        guard reduced else { return animation }
        if self == .page { return Motion.swap.animation }
        return movesThings ? nil : animation
    }

    /// The system's Reduce Motion setting, for code that is not a view.
    @MainActor static var isReduced: Bool {
        #if os(iOS)
        UIAccessibility.isReduceMotionEnabled
        #else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }
}

/// Changes state with one of the motions, honouring Reduce Motion. Use it in place of
/// `withAnimation`.
@MainActor
func withMotion<Result>(_ motion: Motion, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(motion.animation(reduced: Motion.isReduced), body)
}

private struct MotionOnChange<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let motion: Motion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduced: reduceMotion), value: value)
    }
}

private struct Rolling<Trigger: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let number: Double?
    let trigger: Trigger

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : number.map { .numericText(value: $0) } ?? .numericText())
            .animation(Motion.step.animation(reduced: reduceMotion), value: trigger)
    }
}

/// Rows of a finished page coming in one after another, each a little after the last.
private struct Arrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let order: Int
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : Metric.small)
            .onAppear {
                // The wait is capped, so a long list is never held back by its own entrance.
                let wait = reduceMotion ? 0 : Double(min(order, 8)) * 0.04
                withAnimation((reduceMotion ? Motion.swap : Motion.page).animation.delay(wait)) { isShown = true }
            }
    }
}

/// Something drawn from its leading edge, once, when it appears.
private struct DrawnIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let wait: Double
    @State private var isDrawn = false

    func body(content: Content) -> some View {
        content
            .mask {
                Rectangle().scaleEffect(x: isDrawn || reduceMotion ? 1 : 0, anchor: .leading)
            }
            .onAppear {
                withAnimation(Motion.draw.animation(reduced: reduceMotion)?.delay(wait)) { isDrawn = true }
            }
    }
}

extension AnyTransition {
    /// One exercise giving way to the next: the new name rises into place as the old one
    /// leaves upwards, the way a page of a method book is turned. Under Reduce Motion it
    /// is a cross-fade. Animate it with `Motion.page`.
    static func nextExercise(reduced: Bool) -> AnyTransition {
        reduced
            ? .opacity
            : .asymmetric(
                insertion: .offset(y: Metric.section).combined(with: .opacity),
                removal: .offset(y: -Metric.large).combined(with: .opacity))
    }
}

extension View {
    /// Animates what depends on `value` with one of the motions, honouring Reduce Motion.
    /// Use it in place of `animation(_:value:)`.
    func motion<Value: Equatable>(_ motion: Motion, value: Value) -> some View {
        modifier(MotionOnChange(motion: motion, value: value))
    }

    /// A number that rolls because it changed, up or down with its value.
    func rolls(_ number: Int) -> some View {
        modifier(Rolling(number: Double(number), trigger: number))
    }

    /// Text holding figures that rolls when `trigger` changes.
    func rolls<Trigger: Equatable>(on trigger: Trigger) -> some View {
        modifier(Rolling(number: nil, trigger: trigger))
    }

    /// A row of a page that is shown once, such as a session's summary. Rows arrive in
    /// `order`. They can be used while they arrive.
    func arrives(_ order: Int) -> some View {
        modifier(Arrival(order: order))
    }

    /// Draws the view from its leading edge when it first appears.
    func drawnIn(after wait: Double = 0) -> some View {
        modifier(DrawnIn(wait: wait))
    }
}

// MARK: Section

/// A hairline across the page.
struct Rule: View {
    var body: some View {
        Rectangle()
            .fill(Color.tavaRule)
            .frame(height: Metric.hair)
            .accessibilityHidden(true)
    }
}

/// A group of content on the ground, closed off from the one above by a rule. There are
/// no cards, shadows or fills: the rule is the only container.
struct Panel<Content: View>: View {
    /// False for the first group under a bar, which already has an edge above it.
    var ruled = true
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.vertical, Metric.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { if ruled { Rule() } }
    }
}

/// A list section headed in the section label style. The heading keeps the ground behind
/// it, so rows scrolling under a pinned heading do not show through.
struct TitledSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            Text(title)
                .formHeading()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.tavaGround)
        }
    }
}

// MARK: Actions

/// A square-cornered button. The main action on a screen is solid ink; a supporting one
/// is a hairline outline.
struct ActionButtonStyle: ButtonStyle {
    enum Rank {
        case main, quiet, icon
    }

    var rank: Rank = .main

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, style: self)
    }

    private struct Face: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        #if os(macOS)
        @State private var isHovered = false
        #endif
        let configuration: Configuration
        let style: ActionButtonStyle

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .fontWeight(.semibold)
                .padding(.horizontal, style.rank == .icon ? 0 : Metric.large)
                .padding(.vertical, style.rank == .icon ? 0 : Platform.buttonPadding)
                .frame(minHeight: Platform.minimumTarget)
                .foregroundStyle(style.rank == .main ? Color.tavaOnInk : Color.tavaInk)
                .background {
                    if style.rank == .main {
                        Surface.well.fill(Color.tavaInk)
                    } else {
                        Surface.well.strokeBorder(Color.tavaMark, lineWidth: Metric.hair)
                    }
                }
                .opacity(pressed ? 0.7 : 1)
                .opacity(isEnabled ? 1 : 0.35)
                // The button gives a little under the finger. The press shows at once and
                // only the release is eased, so a tap is never answered late.
                .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
                .animation(pressed ? nil : Motion.press.animation, value: pressed)
                .motion(.quick, value: isEnabled)
                .contentShape(.rect)
                #if os(macOS)
                .opacity(isHovered && isEnabled && !pressed ? 0.86 : 1)
                .animation(Motion.press.animation, value: isHovered)
                .onHover { isHovered = $0 }
                #endif
        }
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    /// The main action on a screen.
    static var action: ActionButtonStyle { ActionButtonStyle() }
    /// A supporting action next to a main one.
    static var actionQuiet: ActionButtonStyle { ActionButtonStyle(rank: .quiet) }
    /// A square button holding one symbol.
    static var actionIcon: ActionButtonStyle { ActionButtonStyle(rank: .icon) }
}

// MARK: Skill codes

/// The code of a skill area, paired with its name or symbol.
struct CodeBlock: View {
    var color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: 14, height: 6)
            .accessibilityHidden(true)
    }
}

/// A run of code blocks: the exercises of a routine or a session in order, each as wide
/// as its share of the time.
struct CodeStrip: View {
    struct Part: Identifiable {
        var id: Int
        var category: ExerciseCategory
        var weight: Double
        /// Not yet played: drawn as an outline.
        var isAhead = false
    }

    let parts: [Part]
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.tight) {
            strip
            if differentiate {
                Text(parts.map { $0.category.title }.joined(separator: " · "))
                    .font(.caption)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.map { $0.category.title }.formatted(.list(type: .and)))
    }

    private var strip: some View {
        GeometryReader { geometry in
            let gap = min(3, geometry.size.width / CGFloat(max(1, parts.count)) / 2)
            let total = max(parts.reduce(0) { $0 + max($1.weight, 0.01) }, 0.01)
            let width = max(0, geometry.size.width - gap * CGFloat(max(parts.count - 1, 0)))
            HStack(spacing: gap) {
                ForEach(parts) { part in
                    Rectangle()
                        .fill(part.isAhead ? Color.clear : part.category.color)
                        .overlay {
                            if part.isAhead { Rectangle().strokeBorder(part.category.color, lineWidth: Metric.hair) }
                        }
                        .frame(width: width * max(part.weight, 0.01) / total)
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// A row of a log: the skill code, the row's content, and a rule under it unless it is
/// the last of its group.
struct LogRow<Content: View>: View {
    let isLast: Bool
    let category: ExerciseCategory
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .center, spacing: Metric.medium) {
            SkillSymbol(category: category)
                .font(.subheadline)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Metric.medium)
        .overlay(alignment: .bottom) {
            if !isLast { Rule() }
        }
    }
}

// MARK: Measures of progress

/// A thin track that fills along its length: time against a goal, form against 100.
struct LineMeter: View {
    var value: Double
    var color: Color = .tavaInk

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                let filled = geometry.size.width * min(1, max(0, value))
                // Separate the mark from the faint track with a sliver of ground.
                Rectangle().fill(Color.tavaRule)
                    .padding(.leading, min(geometry.size.width, filled + Metric.hair))
                Rectangle().fill(color)
                    .frame(width: filled)
            }
            // The mark and its track move as one, so the sliver between them holds.
            .motion(.settle, value: value)
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

// MARK: The pulse

/// One line of a pulse plot: flat where nothing happened, rising where it did. `values`
/// are amplitudes from 0 to 1, evenly spaced along the line.
nonisolated struct PulseLine: SwiftUI.Shape {
    var values: [Double]

    /// A line can settle from one reading to the next. It is never animated in: a peak
    /// only moves when the practice behind it changed.
    var animatableData: Readings {
        get { Readings(values: values) }
        set { values = newValue.values }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let baseline = rect.maxY - 1
        path.move(to: CGPoint(x: rect.minX, y: baseline))
        guard values.count > 1 else {
            path.addLine(to: CGPoint(x: rect.maxX, y: baseline))
            return path
        }
        let step = rect.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let x = rect.minX + step * CGFloat(index)
            let y = baseline - (rect.height - 2) * min(1, max(0, value))
            path.addLine(to: CGPoint(x: x, y: value > 0 ? y : baseline))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: baseline))
        return path
    }
}

/// A row of measurements that can move together from one reading to the next: the values
/// of a pulse line, the spokes of the skill wheel. A row with fewer values counts the
/// missing ones as zero.
nonisolated struct Readings: VectorArithmetic, Sendable {
    var values: [Double]

    static var zero: Readings { Readings(values: []) }

    static func + (lhs: Readings, rhs: Readings) -> Readings { combine(lhs, rhs, +) }
    static func - (lhs: Readings, rhs: Readings) -> Readings { combine(lhs, rhs, -) }

    mutating func scale(by factor: Double) {
        for index in values.indices { values[index] *= factor }
    }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    private static func combine(_ lhs: Readings, _ rhs: Readings, _ operation: (Double, Double) -> Double) -> Readings {
        let count = max(lhs.values.count, rhs.values.count)
        return Readings(values: (0..<count).map { index in
            operation(
                index < lhs.values.count ? lhs.values[index] : 0,
                index < rhs.values.count ? rhs.values[index] : 0)
        })
    }
}
