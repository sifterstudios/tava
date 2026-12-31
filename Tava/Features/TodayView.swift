import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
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
                        .background(Color.tavaCanvas)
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
                    streakCard(week, today: today, streak: streak, best: best, practisedToday: todaySeconds > 0)
                    goalCard(todaySeconds: todaySeconds, showsStart: false)
                    SuggestionsCard(samples: samples, now: now)
                    TodayRoutinesCard()
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            // The sides give up width first, so the session keeps room in a small window.
            // The minimums are the cards' own: narrower, and they spill out of their column.
            .frame(minWidth: 272, idealWidth: 320, maxWidth: 320)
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
            .frame(minWidth: 262, idealWidth: 300, maxWidth: 300)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Color.tavaCanvas)
        #else
        return DashboardScrollView(widePadding: 24) { wide in
            // Changing the layout keeps the note field and its focus alive during a resize.
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                : AnyLayout(VStackLayout(spacing: 16))
            layout {
                VStack(spacing: 16) {
                    streakCard(week, today: today, streak: streak, best: best, practisedToday: todaySeconds > 0)
                    goalCard(todaySeconds: todaySeconds)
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
        #endif
    }

    /// The streak and the week it runs through. This is the first thing on the screen:
    /// the point of the app is to come back tomorrow.
    private func streakCard(
        _ week: [DayTotal], today: Date, streak: Int, best: Int, practisedToday: Bool
    ) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "flame.fill")
                        .font(.title)
                        .foregroundStyle(streak > 0 ? Color.orange : Color.secondary)
                        .symbolEffect(.bounce, value: streak)
                    Text("\(streak)")
                        .font(.system(size: 52, weight: .heavy))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(streak)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("day streak")
                            .font(.headline)
                        Text(streakNote(streak: streak, best: best, practisedToday: practisedToday))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(streak)-day streak. \(streakNote(streak: streak, best: best, practisedToday: practisedToday))")

                let strip = HStack(spacing: 6) {
                    ForEach(week) { day in
                        DayTile(day: day, today: today, goalSeconds: goalSeconds)
                            .frame(width: typeSize.isAccessibilitySize ? largeTileWidth : nil)
                    }
                }
                if typeSize.isAccessibilitySize {
                    ScrollView(.horizontal) { strip }
                        .defaultScrollAnchor(.init(x: CGFloat(week.prefix { $0.day < today }.count) / 6, y: 0))
                } else {
                    strip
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

    private func goalCard(todaySeconds: TimeInterval, showsStart: Bool = true) -> some View {
        let goal = goalSeconds
        let progress = min(todaySeconds / goal, 1)
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text(Format.duration(todaySeconds))
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("of \(Format.duration(goal)) today")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if progress >= 1 {
                        Label("Goal reached", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .accessibilityElement(children: .combine)

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.tavaWell)
                        Rectangle().fill(.tint)
                            .frame(width: geometry.size.width * progress)
                            .animation(.smooth, value: progress)
                    }
                }
                .frame(height: 8)
                .clipShape(Tava.shape)
                .accessibilityHidden(true)

                if showsStart {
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
                    .buttonStyle(.raised)
                }
            }
        }
    }

    private func practiceCard(_ todayEntries: [PracticeEntry], now: Date) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text("Practised today")
                    .font(.headline)
                    .padding(.bottom, 6)
                ForEach(todayEntries) { entry in
                    Button {
                        editing = entry
                    } label: {
                        EntryRow(entry: entry, now: now)
                    }
                    .buttonStyle(.plain)
                    .disabled(!entry.isFinished)
                    .hoverCardRow()
                    if entry.id != todayEntries.last?.id {
                        Divider()
                    }
                }
            }
        }
    }
}

/// One day of the week strip: the weekday, a square that fills with the share of the goal
/// reached, and the time practised.
private struct DayTile: View {
    let day: DayTotal
    let today: Date
    let goalSeconds: Double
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
        Button { app.shownDay = day.day } label: { tile }
        #else
        NavigationLink(value: day.day) { tile }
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

    private var tile: some View {
        VStack(spacing: 6) {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption2.weight(isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
            ZStack {
                Rectangle().fill(Color.tavaWell)
                if isToday && share < 1 {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(share > 0 ? Color.accentColor : Color.orange)
                }
                // Keep the part of the flame over the fill white, even at half a goal.
                Rectangle().fill(.tint)
                    .overlay {
                        if share >= 1 {
                            Image(systemName: "checkmark")
                        } else if isToday {
                            Image(systemName: "flame.fill")
                        }
                    }
                    .foregroundStyle(.white)
                    .mask { Rectangle().scaleEffect(y: share, anchor: .bottom) }
                    .animation(.smooth, value: share)
            }
            .font(.subheadline.weight(.bold))
            .clipShape(Tava.shape)
            .padding(isToday ? 4 : 0)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if isToday {
                    Tava.shape.strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .opacity(isFuture ? 0.45 : 1)
            Text(day.seconds > 0 ? Format.duration(day.seconds) : "–")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}

/// One line of practice history: what, how long, and the tempo and rating if given.
struct EntryRow: View {
    let entry: PracticeEntry
    let now: Date
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.category.symbol)
                .font(.subheadline)
                .foregroundStyle(entry.category.color)
                .iconTile(entry.category.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.exerciseName)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(entry.isFinished ? Format.duration(entry.elapsed(at: now)) : "In progress")
                    if let bpm = entry.bpm {
                        Text("\(bpm) BPM")
                            .foregroundStyle(Color.tavaViolet)
                    }
                    if let timing = entry.timingScore {
                        TimingLabel(score: timing)
                    }
                    if let rating = entry.rating {
                        // Only the star is yellow: yellow digits cannot be read on a light card.
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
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
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}
