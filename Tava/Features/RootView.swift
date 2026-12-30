import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(WeatherProvider.self) private var weather
    @AppStorage("autoWeather") private var autoWeather = false
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]

    @State private var pendingSummary: SessionSummary?
    @State private var summary: SessionSummary?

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
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: phase, initial: true) { refreshWeather() }
        .onChange(of: autoWeather) { refreshWeather() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshWeather()
        }
        .safeAreaInset(edge: .top) { SaveWarning() }
        .modifier(RoutineRunner(session: app.isSessionPresented ? nil : activeSessions.first))
        #if os(macOS)
        // On Today the session is on screen; elsewhere a bar leads back to it.
        .sessionBar(app.tab == .today ? nil : activeSessions.first)
        .onChange(of: app.isSessionPresented) { _, shown in
            if shown { app.tab = .today }
        }
        #else
        .sessionBar(activeSessions.first)
        #endif
        .focusedSceneValue(\.hasActiveSession, !activeSessions.isEmpty)
        .modifier(WelcomeOnFirstRun())
        .sessionCover(isPresented: $app.isSessionPresented, onDismiss: {
            // Wait until the cover has released its presenter.
            summary = pendingSummary
            pendingSummary = nil
        }) {
            SessionView { pendingSummary = $0 }
        }
        .sheet(item: $summary) { summary in
            SessionSummaryView(summary: summary)
        }
        #if os(iOS)
        .modifier(SessionActivitySync())
        #endif
        .onOpenURL { url in
            if url.scheme == "tava", url.host() == "session", PracticeStore.activeSession(in: context) != nil {
                app.isSessionPresented = true
            }
        }
    }

    private func refreshWeather() {
        guard phase == .active, autoWeather else { return }
        Task { await weather.fillToday(in: context) }
    }
}

/// The bar above the tab bar while a session is running. Tapping it reopens the session.
struct SessionAccessory: View {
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
