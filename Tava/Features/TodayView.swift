import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @Environment(SleepProvider.self) private var sleep
    @Query(Self.latestLogs) private var logs: [DayLog]
    /// Today's check-in is among the last few, also when two devices each made one.
    private static var latestLogs: FetchDescriptor<DayLog> {
        var descriptor = FetchDescriptor<DayLog>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        descriptor.fetchLimit = 4
        return descriptor
    }
    #if os(iOS)
    @State private var isMetronomePresented = false
    @State private var isSettingsPresented = false
    /// Choosing an exercise for the plan, in place of another one if it is named.
    @State private var choice: PlanChoice?
    #else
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
                        // Keep the day clear of the window toolbar.
                        .padding(.top, Metric.medium)
                        .background(Color.tavaGround)
                        .transition(.opacity)
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                Button("Today", systemImage: "chevron.left") { app.shownDay = nil }
                            }
                        }
                }
            }
            // The day is laid over the desk and lifted off it again; it does not cut.
            .motion(.quick, value: app.shownDay)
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
        .task {
            switch Demo.screen {
            case "metronome":
                #if os(macOS)
                openWindow(id: "metronome")
                #else
                isMetronomePresented = true
                #endif
            case "session":
                let named = FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == "Four on a hand" })
                guard activeSessions.isEmpty, let exercise = try? context.fetch(named).first else { return }
                app.practise(exercise, context: context)
                PracticeStore.currentEntry(of: PracticeStore.startSession(in: context))?.editableBPM = 120
            default:
                break
            }
        }
        #if os(iOS)
        .navigationDestination(isPresented: $isMetronomePresented) { MetronomeView() }
        .navigationDestination(isPresented: $isSettingsPresented) { SettingsView() }
        .navigationDestination(item: $choice) { choice in
            ExercisePicker(title: choice.replacing.map { "Instead of \($0)" } ?? "Add to today") { exercise in
                app.day.put(exercise.name, inPlaceOf: choice.replacing)
                self.choice = nil
            }
        }
        #endif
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

    /// On the Mac the week leads its column; elsewhere it follows what to play next.
    private var ruledPosition: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    private var goalSeconds: TimeInterval { Double(max(goalMinutes, 1)) * 60 }

    private func content(now: Date) -> some View {
        let calendar = Calendar.current
        // A clock change or synced journal can put saved entries on a future day.
        let tomorrow = calendar.dateInterval(of: .day, for: now)?.end ?? now
        let samples = entries.compactMap { $0.startedAt < tomorrow ? $0.sample(at: now) : nil }
        let today = calendar.startOfDay(for: now)
        let days = Stats.week(containing: now, calendar: calendar)
        let weekStart = days.first ?? today
        let weekSamples = samples.filter { $0.start >= weekStart }
        let week = Stats.dailyTotals(
            weekSamples, from: weekStart, through: days.last ?? today, calendar: calendar)
        let todaySeconds = week.first { $0.day == today }?.seconds ?? 0
        let practiced = Stats.practicedDays(samples, calendar: calendar)
        let streak = Stats.currentStreak(practicedDays: practiced, today: now, calendar: calendar)
        let best = Stats.longestStreak(practicedDays: practiced, calendar: calendar)
        // Oldest first, as the same day reads in the Journal.
        let todayEntries = Array(entries.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }.reversed())

        #if os(macOS)
        // A desk, not a feed: the streak on the left, the session in the middle where it
        // stays visible, the day's notes on the right. Each side scrolls on its own.
        return HStack(alignment: .top, spacing: Metric.large) {
            ScrollView {
                VStack(spacing: Metric.large) {
                    positionPanel(week, samples: weekSamples, today: today, streak: streak, best: best, todaySeconds: todaySeconds)
                    TodayRoutinesPanel()
                }
                .padding(.bottom, Metric.large)
            }
            .scrollIndicators(.never)
            // The sides give up width first, so the session keeps room in a small window.
            .frame(minWidth: 250, idealWidth: 320, maxWidth: 320)
            SessionDesk(journal: planKey(entries, now: now))
                .frame(minWidth: 420)
                .layoutPriority(1)
                .padding(.bottom, Metric.large)
            ScrollView {
                VStack(spacing: Metric.large) {
                    CheckInPanel(day: today, ruled: false)
                        .id(today)
                    if !todayEntries.isEmpty {
                        practicePanel(todayEntries, now: now)
                    }
                }
                .padding(.bottom, Metric.large)
            }
            .scrollIndicators(.never)
            .revealsOpenRows()
            .frame(minWidth: 240, idealWidth: 300, maxWidth: 300)
        }
        .padding(.horizontal, Metric.large)
        .padding(.top, Metric.small)
        .background(Color.tavaGround)
        #else
        return DashboardScrollView(widePadding: Metric.section) { wide in
            // Changing the layout keeps the note field and its focus alive during a resize.
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Metric.large))
                : AnyLayout(VStackLayout(spacing: Metric.large))
            layout {
                VStack(spacing: Metric.large) {
                    // What to play comes first; where the week stands follows.
                    // A phone pins the one large target above the tab bar instead.
                    if activeSessions.isEmpty {
                        PlanPanel(journal: planKey(entries, now: now), ruled: false) { choice = PlanChoice(replacing: $0) }
                        if sizeClass != .compact { startButton }
                        Button("Practise freely") { app.showPractice(in: context) }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: Platform.minimumTarget)
                            .contentShape(.rect)
                    } else if sizeClass != .compact {
                        startButton
                    }
                    TodayRoutinesPanel()
                    positionPanel(week, samples: weekSamples, today: today, streak: streak, best: best, todaySeconds: todaySeconds)
                }
                VStack(spacing: Metric.large) {
                    CheckInPanel(day: today)
                        .id(today)
                    if !todayEntries.isEmpty {
                        practicePanel(todayEntries, now: now)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if sizeClass == .compact {
                startButton
                    .pinnedAction()
            }
        }
        #endif
    }

    /// The streak, the week's pulse plot and today's minutes against the goal.
    private func positionPanel(
        _ week: [DayTotal], samples: [EntrySample], today: Date, streak: Int, best: Int, todaySeconds: TimeInterval
    ) -> some View {
        let note = streakNote(streak: streak, best: best, practisedToday: todaySeconds > 0)
        let progress = min(todaySeconds / goalSeconds, 1)
        return Panel(ruled: ruledPosition) {
            VStack(alignment: .leading, spacing: Metric.large) {
                // The streak on the left, today's time against the goal on the right.
                let header = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.small))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Metric.small))
                header {
                    HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
                        Text("\(streak)")
                            .font(.figure(56))
                            .rolls(streak)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("day streak")
                                .font(.headline)
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Color.tavaSecondary)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(streak)-day streak. \(note)")
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Metric.small) }
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                        Text(Format.duration(todaySeconds))
                            .font(.figure(28))
                            .rolls(on: Format.duration(todaySeconds))
                        Text(progress >= 1 ? "goal reached" : "of \(Format.duration(goalSeconds)) today")
                            .font(.subheadline)
                            .foregroundStyle(Color.tavaSecondary)
                            .contentTransition(.opacity)
                            .motion(.quick, value: progress >= 1)
                    }
                    .accessibilityElement(children: .combine)
                }

                // The week as a pulse plot: one line per day, rising where there was practice.
                VStack(spacing: 0) {
                    ForEach(week) { day in
                        DayPulse(
                            day: day, today: today, goalSeconds: goalSeconds,
                            values: day.day > today ? [] : Stats.dayPulse(samples, day: day.day, calendar: .current))
                    }
                    PulseAxis()
                }

                LineMeter(value: progress)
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

    /// The one large target: play today's session, or get back to what is running.
    @ViewBuilder
    private var startButton: some View {
        if activeSessions.isEmpty {
            PlayPlanButton()
        } else {
            Button {
                app.showSession()
            } label: {
                Label("Continue practice", systemImage: "arrow.up.forward")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.action)
        }
    }

    /// Changes when something the plan rests on does: the day, what was played last, how it
    /// was rated, how the day and the night were, or an answer to the coach.
    private func planKey(_ entries: [PracticeEntry], now: Date) -> Int {
        var hasher = Hasher()
        hasher.combine(Calendar.current.startOfDay(for: now))
        hasher.combine(entries.count)
        hasher.combine(app.memory.answers.count)
        hasher.combine(sleep.hours(on: now))
        for log in logs {
            hasher.combine(log.day)
            hasher.combine(log.mood)
        }
        for entry in entries.prefix(12) {
            hasher.combine(entry.isFinished)
            hasher.combine(entry.rating)
            hasher.combine(entry.bpm)
        }
        return hasher.finalize()
    }

    private func practicePanel(_ todayEntries: [PracticeEntry], now: Date) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 0) {
                Text("Practised today")
                    .sectionLabel()
                    .padding(.bottom, Metric.small)
                EntryRows(entries: todayEntries, now: now)
            }
        }
    }
}

struct PlanChoice: Hashable, Identifiable {
    var replacing: String?
    var id: Self { self }
}

/// One day of the week as a line of the pulse plot: the weekday, the day's practice as a
/// line that rises where it happened, and the time. Today's line is the heavy one.
private struct DayPulse: View {
    let day: DayTotal
    let today: Date
    let goalSeconds: Double
    let values: [Double]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var weekdayWidth: CGFloat = 36
    @ScaledMetric(relativeTo: .caption) private var durationWidth: CGFloat = 76
    #if os(macOS)
    @Environment(AppModel.self) private var app
    #endif

    private var isToday: Bool { day.day == today }
    private var isFuture: Bool { day.day > today }
    private var share: Double { min(day.seconds / goalSeconds, 1) }

    var body: some View {
        let date = day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        Group {
            if isFuture {
                // A static row has no keyboard or accessibility action to open a future day.
                row.accessibilityElement(children: .ignore)
            } else {
                #if os(macOS)
                Button { app.shownDay = day.day } label: { row }
                #else
                NavigationLink(value: day.day) { row }
                #endif
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isToday ? "Today, \(date)" : date)
        .accessibilityValue(practiceDescription)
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

    private var row: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.tight))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: Metric.medium))
        return layout {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(.caption, design: .monospaced).weight(isToday ? .bold : .regular))
                .textCase(.uppercase)
                .foregroundStyle(isToday ? Color.tavaInk : Color.tavaSecondary)
                .frame(minWidth: weekdayWidth, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            PulseLine(values: values)
                .stroke(
                    Color.tavaInk.opacity(isFuture ? 0.3 : isToday ? 1 : 0.6),
                    style: StrokeStyle(lineWidth: isToday ? Metric.liveLine : Metric.line, lineJoin: .round))
                .frame(height: 22)
                // The line settles when the practice behind it changed: a session running
                // beside it on the Mac, an entry logged or edited. It is not drawn in.
                .motion(.settle, value: values)
                .accessibilityHidden(true)
            HStack(spacing: Metric.tight) {
                Text(day.seconds > 0 ? Format.duration(day.seconds) : "–")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(isToday ? Color.tavaInk : Color.tavaSecondary)
                // A day that reached the goal is ticked.
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .opacity(share >= 1 ? 1 : 0)
                    .motion(.quick, value: share >= 1)
                    .accessibilityHidden(true)
            }
            .frame(minWidth: typeSize.isAccessibilitySize ? nil : durationWidth, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, typeSize.isAccessibilitySize ? Metric.small : 0)
        .frame(minHeight: Platform.minimumTarget)
        .contentShape(.rect)
    }
}

/// The hours under the pulse plot, which runs from six in the morning to midnight.
private struct PulseAxis: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var weekdayWidth: CGFloat = 36
    @ScaledMetric(relativeTo: .caption) private var durationWidth: CGFloat = 76

    var body: some View {
        // Stacked rows at the largest text sizes have no shared time axis to label.
        if !typeSize.isAccessibilitySize {
            HStack(spacing: Metric.medium) {
                Color.clear.frame(width: weekdayWidth, height: 1)
                HStack {
                    Text("06")
                    Spacer()
                    Text("12")
                    Spacer()
                    Text("18")
                    Spacer()
                    Text("24")
                }
                Color.clear.frame(width: durationWidth, height: 1)
            }
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(Color.tavaSecondary)
            .padding(.top, Metric.tight)
            .accessibilityHidden(true)
        }
    }
}

/// One line of practice history: the skill code, what was played, how long, and the tempo,
/// timing and rating if given.
struct EntryRow: View {
    let entry: PracticeEntry
    let now: Date
    var showsChevron = true
    /// Its editor is showing under it.
    var isOpen = false
    let isLast: Bool

    var body: some View {
        LogRow(isLast: isLast, category: entry.category) {
            HStack(spacing: Metric.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.exerciseName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    HStack(spacing: Metric.small) {
                        Text(entry.isFinished ? Format.duration(entry.elapsed(at: now)) : "In progress")
                        if let bpm = entry.bpm {
                            Text("\(bpm) BPM")
                        }
                        if let timing = entry.timingScore, entry.timingContext == nil {
                            TimingLabel(score: timing)
                        }
                        if let rating = entry.rating {
                            LevelGlyph(level: rating)
                        }
                    }
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.tavaSecondary)
                    if let timing = entry.timingScore, let context = entry.timingContext {
                        TimingLabel(score: timing, context: context)
                            .font(.system(.caption, design: .monospaced))
                    }
                }
                Spacer(minLength: 0)
                if entry.isFinished, showsChevron {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .motion(.unfold, value: isOpen)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.tavaMark)
                        .accessibilityHidden(true)
                }
            }
        }
        .contentShape(.rect)
    }
}
