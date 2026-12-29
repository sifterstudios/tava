import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<PracticeSession> { $0.endedAt == nil }) private var activeSessions: [PracticeSession]

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Today", systemImage: "sun.max", value: AppModel.Tab.today) {
                TodayView()
            }
            Tab("Journal", systemImage: "calendar", value: AppModel.Tab.journal) {
                JournalView()
            }
            Tab("Library", systemImage: "music.note.list", value: AppModel.Tab.library) {
                LibraryView()
            }
            Tab("Insights", systemImage: "chart.xyaxis.line", value: AppModel.Tab.insights) {
                InsightsView()
            }
        }
        .safeAreaInset(edge: .top) { SaveWarning() }
        .tabViewBottomAccessory(isEnabled: activeSessions.first != nil) {
            if let session = activeSessions.first {
                SessionAccessory(session: session)
            }
        }
        .fullScreenCover(isPresented: $app.isSessionPresented) {
            SessionView()
        }
    }
}

/// The bar above the tab bar while a session is running. Tapping it reopens the session.
private struct SessionAccessory: View {
    @Environment(AppModel.self) private var app
    let session: PracticeSession

    var body: some View {
        Button {
            app.isSessionPresented = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "record.circle")
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse)
                Text(PracticeStore.currentEntry(of: session)?.exerciseName ?? "Practice in progress")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(Format.clock(session.elapsed(at: timeline.date)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the running session")
    }
}

struct SaveWarning: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        if JournalSave.shared.failed {
            HStack {
                Text("Changes haven’t been saved. Keep Tava open and check free space.")
                Button("Retry") { context.saveJournal() }
            }
            .padding()
            .background(.regularMaterial)
        }
    }
}
