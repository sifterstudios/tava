#if os(macOS)
import SwiftData
import SwiftUI

/// The middle of Today on the Mac: the session runs here, in the window, instead of in a
/// sheet. With no session it is today's plan, one click from playing.
struct SessionDesk: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var summary: SessionSummary?
    /// Practising without the plan, or choosing something for it.
    @State private var isFree = false
    @State private var choice: PlanChoice?
    let journal: Int

    /// What the desk holds, in the order the body decides it.
    private var holding: Int {
        if app.guide.isActive { return 0 }
        if summary != nil, activeSessions.isEmpty { return 1 }
        if choice != nil { return 2 }
        if activeSessions.isEmpty { return isFree ? 3 : 4 }
        return 5
    }

    var body: some View {
        ZStack {
            if app.guide.isActive {
                GuidedView(isInline: true) {}
            } else if let summary, activeSessions.isEmpty {
                // The desk shows what the session came to until it is put away.
                SessionSummaryView(summary: summary) { self.summary = nil }
            } else if let choice {
                ExercisePicker(
                    title: choice.replacing.map { "Instead of \($0)" } ?? "Add to today", onCancel: { self.choice = nil }
                ) { exercise in
                    app.day.put(exercise.name, inPlaceOf: choice.replacing)
                    self.choice = nil
                }
            } else if activeSessions.isEmpty, isFree {
                ExercisePicker(title: "What are you practising?", onCancel: { isFree = false }) { exercise in
                    isFree = false
                    app.practise(exercise, context: context)
                }
            } else if activeSessions.isEmpty {
                ScrollView {
                    PlanPanel(journal: journal, ruled: false) { choice = PlanChoice(replacing: $0) }
                        .padding(.horizontal, Metric.large)
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom) {
                    HStack(spacing: Metric.small) {
                        Button("Practise freely") { isFree = true }.buttonStyle(.actionQuiet)
                        PlayPlanButton()
                    }
                    .frame(maxWidth: 640)
                    .pinnedAction()
                }
            } else {
                SessionView(isInline: true) { summary = $0 }
                    .id(activeSessions.first?.id)
            }
        }
        // The desk changes what it holds with a short cross-fade; the columns beside it stay.
        .motion(.quick, value: holding)
        // Starting from the Library, a suggestion or a routine supersedes a previous
        // summary, even if the desk was offscreen when the new session started.
        .onChange(of: activeSessions.first?.id, initial: true) { _, id in
            if id != nil { (summary, choice, isFree) = (nil, nil, false) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The desk is the middle of three columns, ruled off from its neighbours.
        .overlay(alignment: .leading) { Rectangle().fill(Color.tavaRule).frame(width: Metric.hair) }
        .overlay(alignment: .trailing) { Rectangle().fill(Color.tavaRule).frame(width: Metric.hair) }
    }
}
#endif
