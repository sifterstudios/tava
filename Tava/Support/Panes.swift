import SwiftData
import SwiftUI

/// Keep only a stable key in the pane. A sync can remove the model while it is selected.
enum PaneID: Hashable {
    case exercise(UUID)
    case routine(UUID)
    case day(Date)
}

protocol PaneItem {
    var paneID: PaneID { get }
}

extension Exercise: PaneItem {
    var paneID: PaneID { .exercise(id) }
}

extension PracticeRoutine: PaneItem {
    var paneID: PaneID { .routine(id) }
}

extension Date: PaneItem {
    var paneID: PaneID { .day(self) }
}

extension EnvironmentValues {
    /// Set by a two-pane screen. When present, rows select into the detail pane instead of
    /// pushing a new screen.
    @Entry var paneSelection: Binding<PaneID?>? = nil
}

/// A row that pushes on iPhone and iPad and selects on the Mac.
struct PaneLink<Value: PaneItem & Hashable, Label: View>: View {
    let value: Value
    @ViewBuilder var label: Label
    @Environment(\.paneSelection) private var selection

    var body: some View {
        if let selection {
            let isSelected = selection.wrappedValue == value.paneID
            Button {
                selection.wrappedValue = value.paneID
            } label: {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .hoverRow(isSelected: isSelected)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            NavigationLink(value: value) { label }
        }
    }
}

#if os(macOS)
/// A list beside the thing selected in it, the way a desktop app shows a collection.
struct TwoPane<Master: View, Detail: View>: View {
    @Binding var selection: PaneID?
    var masterWidth: CGFloat = 360
    /// The heading above the detail, since a pane has no navigation bar to carry one.
    var title: (PaneID?) -> String? = { _ in nil }
    @ViewBuilder var master: Master
    @ViewBuilder var detail: (PaneID?) -> Detail

    var body: some View {
        HStack(spacing: 0) {
            master
                .frame(width: masterWidth)
            Rectangle()
                .fill(Color.tavaRule)
                .frame(width: Metric.hair)
                .accessibilityHidden(true)
            NavigationStack {
                VStack(alignment: .leading, spacing: 0) {
                    if let title = title(selection) {
                        Text(title)
                            .font(.title2.bold())
                            // Lined up with the readable column the detail's list sits in.
                            .padding(.horizontal, Metric.small)
                            .frame(maxWidth: 720, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Metric.large)
                            .padding(.bottom, Metric.small)
                    }
                    detail(selection)
                }
            }
            // A new selection is a new screen, with its own scroll position and state.
            .id(selection)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.paneSelection, $selection)
        .background(Color.tavaGround)
    }
}

struct PanePlaceholder: View {
    let title: String
    let symbol: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.tavaGround)
    }
}
#endif
