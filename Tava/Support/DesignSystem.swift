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
                .animation(.easeOut(duration: 0.12), value: pressed)
                .contentShape(.rect)
                #if os(macOS)
                .opacity(isHovered && isEnabled && !pressed ? 0.86 : 1)
                .animation(.easeOut(duration: 0.12), value: isHovered)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                let filled = geometry.size.width * min(1, max(0, value))
                // Separate the mark from the faint track with a sliver of ground.
                Rectangle().fill(Color.tavaRule)
                    .padding(.leading, min(geometry.size.width, filled + Metric.hair))
                Rectangle().fill(color)
                    .frame(width: filled)
                    .animation(reduceMotion ? nil : .smooth, value: value)
            }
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
