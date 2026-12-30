import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @Query(sort: \PracticeEntry.startedAt, order: .reverse) private var entries: [PracticeEntry]
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var isMetronomePresented = false
    @State private var isSettingsPresented = false
    @State private var editing: PracticeEntry?

    var body: some View {
        NavigationStack {
            // Align ticks with midnight so the check-in never lingers on yesterday's date.
            TimelineView(.periodic(from: Calendar.current.startOfDay(for: .now), by: 30)) { _ in
                let now = Date.now
                content(now: now)
                    .navigationSubtitle(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Metronome", systemImage: "metronome") { isMetronomePresented = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { isSettingsPresented = true }
                }
            }
            .sheet(isPresented: $isMetronomePresented) {
                MetronomeView()
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $isSettingsPresented) {
                SettingsView()
            }
            .sheet(item: $editing) { entry in
                EntryEditor(entry: entry)
            }
        }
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

        return ScrollView {
            VStack(spacing: 16) {
                streakCard(week, today: today, streak: streak, best: best, practisedToday: todaySeconds > 0)
                goalCard(todaySeconds: todaySeconds)
                TodayRoutinesCard()
                CheckInCard(day: today)
                    .id(today)
                if !todayEntries.isEmpty {
                    practiceCard(todayEntries, now: now)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.tavaCanvas)
        .navigationDestination(for: Date.self) { DayDetailView(day: $0) }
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

                HStack(spacing: 6) {
                    ForEach(week) { day in
                        NavigationLink(value: day.day) {
                            DayTile(day: day, today: today, goalSeconds: goalSeconds)
                        }
                        .buttonStyle(.plain)
                        .disabled(day.day > today)
                    }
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

    private func goalCard(todaySeconds: TimeInterval) -> some View {
        let goal = goalSeconds
        let progress = min(todaySeconds / goal, 1)
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.duration(todaySeconds))
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("of \(Format.duration(goal)) today")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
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

                Button {
                    PracticeStore.startSession(in: context)
                    app.isSessionPresented = true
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

    var body: some View {
        let isToday = day.day == today
        let isFuture = day.day > today
        let share = min(day.seconds / goalSeconds, 1)
        VStack(spacing: 6) {
            Text(day.day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption2.weight(isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.tavaWell)
                Rectangle().fill(.tint)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .scaleEffect(y: share, anchor: .bottom)
                    .animation(.smooth, value: share)
                Group {
                    if share >= 1 {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.white)
                    } else if isToday {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(day.seconds > 0 ? Color.white : Color.orange)
                    }
                }
                .font(.subheadline.weight(.bold))
                .frame(maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(Tava.shape)
            .overlay {
                Tava.shape.strokeBorder(isToday ? Color.accentColor : Color.clear, lineWidth: 2)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(day.seconds > 0 ? Format.duration(day.seconds) : (isFuture ? "Not yet" : "No practice"))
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
                    if let rating = entry.rating {
                        Label("\(rating)", systemImage: "star.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(.yellow)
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
