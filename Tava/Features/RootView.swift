import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(WeatherProvider.self) private var weather
    @Environment(SleepProvider.self) private var sleep
    @AppStorage("autoWeather") private var autoWeather = false
    @AppStorage("autoSleep") private var autoSleep = false
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("Today", systemImage: "sun.max", value: AppModel.Tab.today) {
                TodayView().tabContent()
            }
            Tab("Journal", systemImage: "calendar", value: AppModel.Tab.journal) {
                JournalView().tabContent()
            }
            Tab("Library", systemImage: "music.note.list", value: AppModel.Tab.library) {
                LibraryView().tabContent()
            }
            Tab("Insights", systemImage: "chart.xyaxis.line", value: AppModel.Tab.insights) {
                InsightsView().tabContent()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: phase, initial: true) {
            refreshWeather()
            refreshSleep()
        }
        .onChange(of: autoWeather) { refreshWeather() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshWeather()
        }
        .safeAreaInset(edge: .top) { SaveWarning() }
        #if os(macOS)
        // The window owns the routine clock, even while navigating back to the desk.
        .modifier(RoutineRunner(session: app.guide.isActive ? nil : activeSessions.first))
        .sessionBar(app.isSessionDeskVisible ? nil : activeSessions.first)
        #else
        .modifier(RoutineRunner(session: app.isSessionPresented || app.guide.isActive ? nil : activeSessions.first))
        .sessionBar(activeSessions.first)
        #endif
        .focusedSceneValue(\.hasActiveSession, !activeSessions.isEmpty)
        .modifier(WelcomeOnFirstRun())
        #if os(iOS)
        // The one cover in the app: at the kit the session takes the whole screen.
        .fullScreenCover(isPresented: $app.isSessionPresented) {
            SessionView { _ in }
        }
        .modifier(SessionActivitySync())
        #endif
        .onOpenURL { url in
            if url.scheme == "tava", url.host() == "session", PracticeStore.activeSession(in: context) != nil {
                app.showSession()
            }
        }
    }

    private func refreshWeather() {
        guard phase == .active, autoWeather else { return }
        Task { await weather.fillToday(in: context) }
    }

    private func refreshSleep() {
        guard phase == .active, autoSleep else { return }
        Task { await sleep.refresh() }
    }
}

private extension View {
    /// A tab's lists are plain rows on the ground. The sidebar keeps the system's look.
    func tabContent() -> some View {
        #if os(macOS)
        listStyle(.plain)
            .tavaContentStyle()
        #else
        self
        #endif
    }
}

/// The bar above the tab bar while a session is running. Tapping it reopens the session.
struct SessionAccessory: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: PracticeSession

    var body: some View {
        Button {
            app.showSession()
        } label: {
            HStack(spacing: 10) {
                let entry = PracticeStore.currentEntry(of: session)
                let isRunning = entry?.isRunning == true
                // One symbol that turns from running to paused, so the bar does not blink.
                Image(systemName: isRunning ? "record.circle" : "pause.circle")
                    .foregroundStyle(isRunning ? Color.tavaLive : Color.tavaInk)
                    .symbolEffect(.pulse, isActive: isRunning && !reduceMotion)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .accessibilityLabel(isRunning ? "Running" : "Paused")
                    .motion(.swap, value: isRunning)
                Text(entry?.exerciseName ?? "Practice in progress")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .motion(.swap, value: entry?.exerciseName)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(Format.clock(session.elapsed(at: timeline.date)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
            .padding(.horizontal, Metric.large)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .tavaContentStyle()
        .accessibilityHint("Opens the session")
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
