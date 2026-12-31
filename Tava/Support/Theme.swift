import SwiftUI

extension Color {
    /// Tava's second brand colour, used for tempo and anything metronome-related.
    static let tavaViolet = Color("Violet")
    /// The page behind everything.
    static let tavaCanvas = Color("Canvas")
    /// Cards and rows that sit on the canvas.
    static let tavaSurface = Color("Surface")
    /// Tiles and wells inside a card.
    static let tavaWell = Color("SurfaceRaised")
}

/// The shape language: corners are almost square and depth comes from shadow, not from
/// rounding. System bars keep their own shape.
enum Tava {
    static let radius: CGFloat = 3
    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

/// A button that sits above the page on a shadow and sinks when pressed.
struct RaisedButtonStyle: ButtonStyle {
    var isProminent = true
    var tint: Color = .accentColor
    /// Set to false for a label that brings its own size, like a square icon button.
    var padded = true

    func makeBody(configuration: Configuration) -> some View {
        Raised(configuration: configuration, style: self)
    }

    private struct Raised: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @State private var isHovered = false
        let configuration: Configuration
        let style: RaisedButtonStyle

        var body: some View {
            let pressed = configuration.isPressed
            // The dark variants of both brand tints are lighter, so they need dark text.
            let onTint: Color = colorScheme == .dark ? .black : .white
            configuration.label
                .padding(.horizontal, style.padded ? 16 : 0)
                .padding(.vertical, style.padded ? Platform.buttonPadding : 0)
                .frame(minHeight: Platform.minimumTarget)
                .foregroundStyle(style.isProminent ? onTint : Color.primary)
                .background(style.isProminent ? style.tint : Color.tavaSurface, in: Tava.shape)
                .overlay {
                    if !style.isProminent {
                        Tava.shape.strokeBorder(Color.primary.opacity(0.08))
                    }
                }
                .shadow(
                    color: (style.isProminent ? style.tint : Color.black)
                        .opacity(pressed || !isEnabled ? 0.08 : (style.isProminent ? 0.38 : 0.14)),
                    radius: pressed ? 2 : 9, y: pressed ? 1 : 5)
                .offset(y: pressed ? 2 : 0)
                // Under a pointer the button answers before the click.
                .brightness(isHovered && isEnabled && !pressed ? (colorScheme == .dark ? 0.07 : -0.05) : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .animation(.snappy(duration: 0.14), value: pressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .contentShape(.rect)
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == RaisedButtonStyle {
    /// The main action on a screen.
    static var raised: RaisedButtonStyle { RaisedButtonStyle() }
    static func raised(tint: Color) -> RaisedButtonStyle { RaisedButtonStyle(tint: tint) }
    /// A supporting action next to a main one.
    static var raisedQuiet: RaisedButtonStyle { RaisedButtonStyle(isProminent: false) }
    static var raisedIcon: RaisedButtonStyle { RaisedButtonStyle(isProminent: false, padded: false) }
}

/// Today and Insights can be narrower than the window when the sidebar is visible.
struct DashboardScrollView<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    // Allow two 336-point Insights cards, the 16-point gap and 32 points of margins.
    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 720
    var widePadding: CGFloat = 16
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        GeometryReader { geometry in
            let wide = sizeClass == .regular && geometry.size.width >= minimumWidth
            ScrollView {
                content(wide)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, wide ? widePadding : 16)
                    .padding(.bottom, 24)
                    #if os(macOS)
                    // A window's toolbar has no large title to keep the content off it.
                    .padding(.top, 12)
                    #endif
            }
        }
        .background(Color.tavaCanvas)

    }
}

/// Keeps a column of content at a comfortable reading width and centres it on wide screens.
struct ReadableWidth: ViewModifier {
    var width: CGFloat = 720

    func body(content: Content) -> some View {
        content
            // Sheets inside a cover do not inherit the style set at the root.
            .listStyle(.plain)
            #if os(macOS)
            // A list in a Mac sheet has no height of its own and collapses to nothing.
            // Hiding its background lets the canvas run edge to edge in the window.
            .scrollContentBackground(.hidden)
            .frame(minWidth: 320, minHeight: 380)
            #endif
            .frame(maxWidth: width)
            .frame(maxWidth: .infinity)
            .background(Color.tavaCanvas)
    }
}

/// The fields of an editor sheet: a plain list under a finger, and on the Mac the grouped
/// form the system's own settings use, sized to what it holds.
struct EditorForm<Content: View>: View {
    var width: CGFloat = 460
    /// Set for a long form, which then scrolls inside the sheet instead of outgrowing the window.
    var height: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        #if os(macOS)
        if let height {
            Form { content }
                .formStyle(.grouped)
                .frame(width: width, height: height)
        } else {
            Form { content }
                .formStyle(.grouped)
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
        }
        #else
        List { content }
            .readableWidth()
        #endif
    }
}

/// A row that answers the pointer. In a list the tint fills the row; elsewhere it sits
/// behind the content.
private struct RowHover: ViewModifier {
    var inList: Bool
    var isSelected = false
    @State private var isHovered = false

    private var tint: Color {
        if isSelected { return Color.accentColor.opacity(0.18) }
        return isHovered ? Color.primary.opacity(0.06) : Color.clear
    }

    func body(content: Content) -> some View {
        if inList {
            // The selection fills the row. The hover tint is drawn inside it, so resting
            // the pointer never asks the list to rebuild its rows.
            content
                .background {
                    if isHovered && !isSelected {
                        Tava.shape.fill(Color.primary.opacity(0.06)).padding(.horizontal, -6).padding(.vertical, -3)
                    }
                }
                .listRowBackground(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                .onHover { isHovered = $0 }
        } else {
            content
                .background { Tava.shape.fill(tint).padding(.horizontal, -8) }
                .onHover { isHovered = $0 }
        }
    }
}

extension View {
    /// Tints a list row while the pointer rests on it, and while it is the selected one.
    func hoverRow(isSelected: Bool = false) -> some View {
        modifier(RowHover(inList: true, isSelected: isSelected))
    }

    /// The same answer for a clickable row inside a card.
    func hoverCardRow() -> some View {
        modifier(RowHover(inList: false))
    }

    func readableWidth(_ width: CGFloat = 720) -> some View { modifier(ReadableWidth(width: width)) }

    /// The square tinted tile behind a row's symbol.
    func iconTile(_ color: Color, size: CGFloat = 34) -> some View {
        frame(width: size, height: size)
            .background(color.opacity(0.15), in: Tava.shape)
    }
}

extension ExerciseCategory {
    /// A fixed colour per category so the same category looks the same in every chart.
    var color: Color {
        switch self {
        case .warmup: .orange
        case .rudiments: .teal
        case .technique: .indigo
        case .grooves: .pink
        case .fills: .yellow
        case .independence: .purple
        case .reading: .brown
        case .repertoire: .blue
        case .improvisation: .mint
        case .other: .gray
        }
    }
}

extension WeatherKind {
    var color: Color {
        switch self {
        case .clear: .orange
        case .partlyCloudy: .yellow
        case .cloudy, .fog, .wind: .gray
        case .rain: .blue
        case .snow: .cyan
        case .thunder: .indigo
        }
    }
}

/// The weather symbol in one colour per kind. The system's multicolour clouds are white
/// and vanish on a light card.
struct WeatherIcon: View {
    let kind: WeatherKind

    var body: some View {
        Image(systemName: kind.symbol)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(kind.color)
            .accessibilityLabel(kind.title)
    }
}

enum Format {
    /// Match the journal row, which rounds to the nearest second before dropping seconds.
    static func entryMinutes(_ seconds: TimeInterval) -> Int {
        Int(seconds.rounded()) / 60
    }

    /// "1h 25m", "25m" or "40s".
    static func duration(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        if whole == 0 { return "0m" }
        if whole < 60 { return "\(whole)s" }
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        if hours == 0 { return "\(minutes)m" }
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }

    /// A running clock: "04:07" or "1:04:07".
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let secs = whole % 60
        if hours > 0 {
            return "\(hours):" + String(format: "%02d:%02d", minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// "7 h 20 min", "8 h" or "40 min".
    static func sleep(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

/// The card used for grouped content outside lists.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.tavaSurface, in: Tava.shape)
            .overlay { Tava.shape.strokeBorder(Color.primary.opacity(0.06)) }
            .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
    }
}

/// Five tappable dots for rating how an exercise went.
struct RatingPicker: View {
    @Binding var rating: Int?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Mood.range, id: \.self) { value in
                Button {
                    rating = rating == value ? nil : value
                } label: {
                    Image(systemName: (rating ?? 0) >= value ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle((rating ?? 0) >= value ? Color.yellow : Color.secondary)
                        .frame(width: Platform.height(44, mac: 32), height: Platform.height(44, mac: 32))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(value) of 5")
                .accessibilityAddTraits((rating ?? 0) == value ? .isSelected : [])
            }
        }
        .tavaFeedback(.selection, trigger: rating)
    }
}

/// A tempo control: minus, the number, plus. Holding a button keeps stepping.
struct BPMStepper: View {
    let bpm: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 18) {
            stepButton("minus", by: -1)
            VStack(spacing: 0) {
                Text("\(bpm)")
                    .font(.system(size: 56, weight: .bold, design: .default))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bpm)))
                    .animation(.snappy, value: bpm)
                Text("BPM")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 130)
            .accessibilityElement(children: .combine)
            stepButton("plus", by: 1)
        }
    }

    private func stepButton(_ symbol: String, by delta: Int) -> some View {
        Button {
            onChange(bpm + delta)
        } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: Platform.height(56, mac: 36), height: Platform.height(56, mac: 36))
        }
        .buttonStyle(.raisedIcon)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(delta > 0 ? "Faster" : "Slower")
    }
}
