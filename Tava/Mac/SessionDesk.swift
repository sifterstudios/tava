#if os(macOS)
import SwiftData
import SwiftUI

/// The middle of Today on the Mac: the session runs here, in the window, instead of in a
/// sheet. With no session it is the list of what to practise, one click from playing.
struct SessionDesk: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var summary: SessionSummary?

    var body: some View {
        Group {
            if activeSessions.isEmpty {
                ExercisePicker(isInline: true, title: "What are you practising?") { exercise in
                    app.practise(exercise, context: context)
                }
            } else {
                SessionView(isInline: true) { summary = $0 }
                    .id(activeSessions.first?.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.tavaPanel, in: Surface.panel)
        .clipShape(Surface.panel)
        .sheet(item: $summary) { summary in
            SessionSummaryView(summary: summary)
        }
    }
}
#endif
