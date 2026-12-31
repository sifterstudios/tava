import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .caption2) private var largeTileWidth: CGFloat = 52
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var isMetronomePresented = false
    @State private var isSettingsPresented = false
    @State private var editing: PracticeEntry?
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        #if os(macOS)
        // The day covers the desk instead of being pushed. A pushed day crashed SwiftUI
        // once another tab had been visited, and the desk underneath keeps its session.
        NavigationStack {
            ZStack {
                dashboard
                if let day = app.shownDay {
                    DayDetailView(day: day)
                        // Keeps the day's card off the toolbar, as the desk's own cards are.
                        .padding(.top, 12)
                        .background(Color.tavaGround)
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                Button("Today", systemImage: "chevron.left") { app.shownDay = nil }
                            }
                        }
                }
            }
        }
        #else
        NavigationStack { dashboard }
        #endif
    }

    private var dashboard: some View {
        // Schedule a tick at midnight as well as every half minute during practice.
        TimelineView(.periodic(from: Calendar.current.startOfDay(for: .now), by: 30)) { _ in
            let now = Date.now
            content(now: now)
                .navigationSubtitle(subtitle(now))
        }
        #if os(macOS)
        // A covered text field can still receive keyboard input. Keep the window toolbar
        // outside this group so Metronome stays available on the day.
        .disabled(app.shownDay != nil)
        .opacity(app.shownDay == nil ? 1 : 0)
        .allowsHitTesting(app.shownDay == nil)
        .accessibilityHidden(app.shownDay != nil)
        #endif
        .navigationTitle(title)
        #if os(iOS)
        // Declared outside the timeline, whose content is rebuilt every half minute.
        .navigationDestination(for: Date.self) { DayDetailView(day: $0) }
        #endif
        .toolbar {
            ToolbarItem(placement: .tavaTrailing) {
                Button("Metronome", systemImage: "metronome") {
                    #if os(macOS)
                    // Its own window, so it can sit beside other apps.
                    openWindow(id: "metronome")
                    #else
                    isMetronomePresented = true
                    #endif
                }
            }
            #if os(iOS)
            // The Mac has Settings in the app menu, on Command-comma.
            ToolbarItem(placement: .tavaTrailing) {
                Button("Settings", systemImage: "gearshape") { isSettingsPresented = true }
            }
            #endif
        }
        .sheet(isPresented: $isMetronomePresented) {
            MetronomeView()
                .macSheetSize()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isSettingsPresented) {
            SettingsView()
        }
        .sheet(item: $editing) { entry in
            EntryEditor(entry: entry)
        }
    }

    /// While a day covers the desk on the Mac, the window is titled for that day.
    private var title: String {
        #if os(macOS)
        if let day = app.shownDay { return day.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        #endif
        return "Today"
    }

    private func subtitle(_ now: Date) -> String {
        #if os(macOS)
        if app.shownDay != nil { return "" }
        #endif
        return now.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var goalSeconds: TimeInterval { Double(max(goalMinutes, 1)) * 60 }

    private func content(now: Date) -> some View {
        let calendar = Calendar.current
        // A clock change or synced journal can put saved entries on a future day.
        let tomorrow = calendar.dateInterval(of: .day, for: now)?.end ?? now
        let samples = entries.compactMap { $0.startedAt < tomorrow ? $0.sample(at: now) : nil }
        let today = calendar.startOfDay(for: now)
        let days = Stats.week(containing: now, calendar: calendar)
        let week = Stats.dailyTotals(
            samples, from: days.first ?? today, through: days.last ?? today, calendar: calendar)
        let todaySeconds = week.first { $0.day == today }?.seconds ?? 0
        let practiced = Stats.practicedDays(samples, calendar: calendar)
        let streak = Stats.currentStreak(practicedDays: practiced, today: now, calendar: calendar)
        let best = Stats.longestStreak(practicedDays: practiced, calendar: calendar)
        let todayEntries = entries.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }

        #if os(macOS)
        // A desk, not a feed: the streak on the left, the session in the middle where it
        // stays visible, the day's notes on the right. Each side scrolls on its own.
        return HStack(alignment: .top, spacing: 16) {
            ScrollView {
                VStack(spacing: 16) {
                    positionPanel(week, today: today, streak: streak, best: best, todaySeconds: todaySeconds)
                    SuggestionsCard(samples: samples, now: now)
                    TodayRoutinesCard()
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            // The sides give up width first, so the session keeps room in a small window.
            .frame(minWidth: 250, idealWidth: 320, maxWidth: 320)
            SessionDesk()
                .frame(minWidth: 420)
                .layoutPriority(1)
                .padding(.bottom, 16)
            ScrollView {
                VStack(spacing: 16) {
                    CheckInCard(day: today)
                        .id(today)
                    if !todayEntries.isEmpty {
                        practiceCard(todayEntries, now: now)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            .frame(minWidth: 240, idealWidth: 300, maxWidth: 300)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Color.tavaGround)
        #else
        return DashboardScrollView(widePadding: 24) { wide in
            // Changing the layout keeps the note field and its focus alive during a resize.
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                : AnyLayout(VStackLayout(spacing: 16))
            layout {
                VStack(spacing: 16) {
                    positionPanel(week, today: today, streak: streak, best: best, todaySeconds: todaySeconds)
                    // A phone pins the one large target above the tab bar instead.
                    if sizeClass != .compact { startButton }
                    SuggestionsCard(samples: samples, now: now)
                    TodayRoutinesCard()
                }
                VStack(spacing: 16) {
                    CheckInCard(day: today)
                        .id(today)
                    if !todayEntries.isEmpty {
                        practiceCard(todayEntries, now: now)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if sizeClass == .compact {
                startButton
                    .padding(.horizontal, Metric.large)
                    .padding(.bottom, Metric.small)
            }
        }
        #endif
    }

    /// Where the drummer is: the streak, the week as a line of seven stations, and today's
    /// minutes against the goal. The first thing on the screen, because the point of the
    /// app is to come back tomorrow.
    private func positionPanel(
        _ week: [DayTotal], today: Date, streak: Int, best: Int, todaySeconds: TimeInterval
    ) -> some View {
        let note = streakNote(streak: streak, best: best, practisedToday: todaySeconds > 0)
        let progress = min(todaySeconds / goalSeconds, 1)
        return Panel {
            VStack(alignment: .leading, spacing: Metric.large) {
                HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
                    Text("\(streak)")
                        .font(.figure(52))
                        .contentTransition(.numericText(value: Double(streak)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("day streak")
                            .font(.panelTitle)
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(streak)-day streak. \(note)")

                let strip = HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.element.id) { index, day in
                        DayStop(
                            day: day, today: today, goalSeconds: goalSeconds,
                            place: RoutePlace(index: index, count: week.count))
                            .frame(width: typeSize.isAccessibilitySize ? largeTileWidth : nil)
                    }
                }
                if typeSize.isAccessibilitySize {
                    ScrollView(.horizontal) { strip }
                        .defaultScrollAnchor(.init(x: CGFloat(week.prefix { $0.day < today }.count) / 6, y: 0))
                } else {
                    strip
                }

                VStack(alignment: .leading, spacing: Metric.small) {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.tight))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(Format.duration(todaySeconds))
                            .font(.figure(28))
                            .contentTransition(.numericText())
                        Text("of \(Format.duration(goalSeconds)) today")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        if progress >= 1 {
                            Label("Goal reached", systemImage: "checkmark")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.tavaSignal)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    LineMeter(value: progress)
                }
            }
        }
    }

    private func streakNote(streak: Int, best: Int, practisedToday: Bool) -> String {
        if streak == 0 { return best > 0 ? "Best \(best). Start a new one today." : "Practise today to start one." }
        if !practisedToday {
            let reminder = "Practise today to keep it going."
            return best > streak ? "Best \(best). \(reminder)" : reminder
        }
        return streak >= best ? "Your longest so far." : "Best \(best)."
    }

    /// The one large target: start, or get back to what is running.
    private var startButton: some View {
        Button {
            app.showPractice(in: context)
        } label: {
            Label(
                activeSessions.isEmpty ? "Start practice" : "Continue practice",
                systemImage: activeSessions.isEmpty ? "play.fill" : "arrow.up.forward"
            )
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.action)
    }

    private func practiceCard(_ todayEntries: [PracticeEntry], now: Date) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 0) {
                Text("Practised today")
                    .font(.panelTitle)
                    .padding(.bottom, Metric.small)
                ForEach(Array(todayEntries.enumerated()), id: \.element.id) { index, entry in
                    Button {
                        editing = entry
                    } label: {
                        EntryRow(
                            entry: entry, now: now,
                            place: .init(index: index, count: todayEntries.count),
                            nextColor: todayEntries.dropFirst(index + 1).first?.category.color)
                    }
                    .buttonStyle(.plain)
                    .disabled(!entry.isFinished)
                    .hoverCardRow()
                }
            }
        }
    }
}

/// One day of the week as a station on the week's line: the weekday above, the time
/// practised below. A day with practice is filled, a day that reached the goal carries a
/// tick, and today is the station you are standing at.
private struct DayStop: View {
    let day: DayTotal
    let today: Date
    let goalSeconds: Double
    let place: RoutePlace
    #if os(macOS)
    @Environment(AppModel.self) private var app
    #endif

    private var isToday: Bool { day.day == today }
    private var isFuture: Bool { day.day > today }
    private var share: Double { min(day.seconds / goalSeconds, 1) }

    var body: some View {
        let date = day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        link
            .buttonStyle(.plain)
            .disabled(isFuture)
            .accessibilityLabel(isToday ? "Today, \(date)" : date)
            .accessibilityValue(practiceDescription)
    }

    @ViewBuilder
    private var link: some View {
        #if os(macOS)
        Button { app.shownDay = day.day } label: { stop }
        #else
        NavigationLink(value: day.day) { stop }
        #endif
    }

    private var practiceDescription: String {
        if isFuture { return "Not yet" }
        guard day.seconds > 0 else { return "No practice" }
        let duration = Duration.seconds(max(1, day.seconds.rounded()))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        if share >= 1 { return "\(duration), goal reached" }
        let percent = Int(share * 100)
        return percent == 0 ? "\(duration), less than 1% of goal" : "\(duration), \(percent)% of goal"
    }

    private var stop: some View {
        VStack(spacing: Metric.small) {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption2.weight(isToday ? .heavy : .medium))
                .foregroundStyle(isToday ? Color.tavaInk : Color.secondary)
            ZStack {
                // The line is travelled up to today and ruled after it.
                HStack(spacing: 0) {
                    Rectangle().fill(isFuture ? Color.tavaRule : Color.tavaSignal)
                        .opacity(place == .first || place == .only ? 0 : 1)
                    Rectangle().fill(isFuture || isToday ? Color.tavaRule : Color.tavaSignal)
                        .opacity(place == .last || place == .only ? 0 : 1)
                }
                .frame(height: Metric.line)
                station
            }
            .frame(height: 30)
            Text(day.seconds > 0 ? Format.duration(day.seconds) : "–")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var station: some View {
        if isToday {
            ZStack {
                Circle().fill(Color.tavaInk)
                Circle().strokeBorder(Color.tavaSignal, lineWidth: Metric.line)
                if share >= 1 {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(Color.tavaOnInk)
                }
            }
            .frame(width: 30, height: 30)
        } else if day.seconds > 0 {
            ZStack {
                Circle().fill(Color.tavaSignal)
                if share >= 1 {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.tavaOnInk)
                }
            }
            // A short day is a small station; a day at the goal is a full one.
            .frame(width: share >= 1 ? 22 : 14, height: share >= 1 ? 22 : 14)
        } else {
            Station(state: .ahead, color: .tavaRule)
        }
    }
}

/// One line of practice history: a station on its skill area's line, with what, how long,
/// and the tempo, timing and rating if given.
struct EntryRow: View {
    let entry: PracticeEntry
    let now: Date
    var showsChevron = true
    var place: RoutePlace = .only
    /// The colour of the next entry's line, so the route changes colour between them.
    var nextColor: Color?

    var body: some View {
        RouteStop(
            place: place, state: entry.isFinished ? .passed : .current,
            color: entry.category.color, nextColor: nextColor
        ) {
            HStack(spacing: Metric.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.exerciseName)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: Metric.small) {
                        Text(entry.isFinished ? Format.duration(entry.elapsed(at: now)) : "In progress")
                        if let bpm = entry.bpm {
                            Text("\(bpm) BPM")
                                .foregroundStyle(Color.tavaTempo)
                        }
                        if let timing = entry.timingScore {
                            TimingLabel(score: timing)
                        }
                        if let rating = entry.rating {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                Text("\(rating)")
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Rated \(rating) of 5")
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if entry.isFinished, showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .contentShape(.rect)
    }
}
