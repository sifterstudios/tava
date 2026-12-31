import SwiftUI

/// Today and Insights can be narrower than the window when the sidebar is visible.
struct DashboardScrollView<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    // Allow two 336-point Insights columns, the 16-point gap and 32 points of margins.
    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 720
    var widePadding: CGFloat = Metric.large
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        GeometryReader { geometry in
            let wide = sizeClass == .regular && geometry.size.width >= minimumWidth
            ScrollView {
                content(wide)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, wide ? widePadding : Metric.large)
                    .padding(.bottom, Metric.section)
                    #if os(macOS)
                    // A window's toolbar has no large title to keep the content off it.
                    .padding(.top, Metric.medium)
                    #endif
            }
            #if os(iOS)
            // Solid ink charts ghost through a soft edge and swallow the status bar.
            .scrollEdgeEffectStyle(.hard, for: .top)
            #endif
        }
        .background(Color.tavaGround)
    }
}

/// Keeps a column of content at a comfortable reading width and centres it on wide screens.
struct ReadableWidth: ViewModifier {
    var width: CGFloat = 720

    func body(content: Content) -> some View {
        content
            // The ground shows between the groups, as it does between panels.
            .scrollContentBackground(.hidden)
            .listStyle(.plain)
            #if os(macOS)
            // A list in a Mac sheet has no height of its own and collapses to nothing.
            .frame(minWidth: 320, minHeight: 380)
            #endif
            .frame(maxWidth: width)
            .frame(maxWidth: .infinity)
            .background(Color.tavaGround)
            .presentationBackground(Color.tavaGround)
    }
}

/// A list drawn on the ground itself: no grouped boxes, only the rules between rows.
struct PanelList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            #if os(iOS)
            content
                .listRowBackground(Color.tavaGround)
                .listRowSeparatorTint(Color.tavaRule)
            #else
            content
            #endif
        }
    }
}

/// The fields of an editor sheet: a plain list under a finger, and on the Mac the system's
/// column form, sized to what it holds.
struct EditorForm<Content: View>: View {
    var width: CGFloat = 460
    /// Set for a long form, which then scrolls inside the sheet instead of outgrowing the window.
    var height: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        #if os(macOS)
        // The system's column form: labels and controls on the ground, with no boxes.
        let form = Form { content }
            .formStyle(.columns)
            .padding(Metric.section)
        Group {
            if let height {
                // Unlike grouped forms, a column form does not supply its own scrolling.
                ScrollView {
                    form.frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: width, height: height)
            } else {
                form.frame(width: width).fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(Color.tavaGround)
        .presentationBackground(Color.tavaGround)
        #else
        PanelList { content }
            .readableWidth()
        #endif
    }
}

#if os(macOS)
/// Draw hover feedback inside the row so pointer movement never changes the list's row background.
private struct RowHover: ViewModifier {
    var inList: Bool
    var isSelected = false
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                if isHovered && !isSelected {
                    Surface.well.fill(Color.tavaInk.opacity(0.10))
                        .padding(.horizontal, inList ? -6 : -Metric.small)
                        .padding(.vertical, inList ? -3 : 0)
                }
            }
            .onHover { isHovered = $0 }
    }
}
#endif

extension View {
    func hoverRow(isSelected: Bool = false) -> some View {
        #if os(macOS)
        modifier(RowHover(inList: true, isSelected: isSelected))
            .listRowBackground(isSelected ? Color.tavaInk.opacity(0.18) : Color.clear)
        #else
        self
        #endif
    }

    func hoverPanelRow() -> some View {
        #if os(macOS)
        modifier(RowHover(inList: false))
        #else
        self
        #endif
    }

    func readableWidth(_ width: CGFloat = 720) -> some View { modifier(ReadableWidth(width: width)) }
}

/// Pair a colour code with the category symbol and spoken name.
struct SkillSymbol: View {
    let category: ExerciseCategory
    var size: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: category.symbol)
                .foregroundStyle(Color.tavaInk)
                .frame(width: size, height: size - 6)
            CodeBlock(color: category.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.title)
    }
}

/// The weather symbol, drawn in ink like every other symbol in a row.
struct WeatherIcon: View {
    let kind: WeatherKind

    var body: some View {
        Image(systemName: kind.symbol)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Color.tavaInk)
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

/// A stepper with its name and its value. Under a finger the value sits beside the name; in
/// a Mac column form the name is the label and the value goes with the control.
struct StepperField: View {
    let title: String
    let text: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    var body: some View {
        #if os(macOS)
        LabeledContent(title) {
            Stepper(value: $value, in: range, step: step) {
                Text(text).monospacedDigit()
            }
        }
        #else
        Stepper(value: $value, in: range, step: step) {
            LabeledContent(title, value: text)
        }
        #endif
    }
}

/// Five tappable stars for rating how an exercise went.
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
                        .foregroundStyle((rating ?? 0) >= value ? Color.tavaInk : Color.tavaMark)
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
                    .font(.figure(64))
                    .contentTransition(.numericText(value: Double(bpm)))
                    .animation(.snappy, value: bpm)
                Text("BPM")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.tavaSecondary)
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
        .buttonStyle(.actionIcon)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(delta > 0 ? "Faster" : "Slower")
    }
}
