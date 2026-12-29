import Charts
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
            // Re-read the clock every half minute so a running session keeps the totals moving.
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                content(now: timeline.date)
                    .navigationSubtitle(timeline.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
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

    private func content(now: Date) -> some View {
        let calendar = Calendar.current
        let samples = entries.map { $0.sample(at: now) }
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let week = Stats.dailyTotals(samples, from: weekStart, through: today, calendar: calendar)
        let todaySeconds = week.last?.seconds ?? 0
        let streak = Stats.currentStreak(
            practicedDays: Stats.practicedDays(samples, calendar: calendar), today: now, calendar: calendar)
        let todayEntries = entries.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }

        return ScrollView {
            VStack(spacing: 16) {
                hero(todaySeconds: todaySeconds, streak: streak)
                TodayRoutinesCard()
                CheckInCard(day: today)
                    .id(today)
                weekCard(week)
                if !todayEntries.isEmpty {
                    practiceCard(todayEntries, now: now)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func hero(todaySeconds: TimeInterval, streak: Int) -> some View {
        let goal = Double(max(goalMinutes, 1) * 60)
        let progress = min(todaySeconds / goal, 1)
        return Card {
            VStack(spacing: 18) {
                HStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .stroke(.tint.opacity(0.18), lineWidth: 14)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.smooth, value: progress)
                        Image(systemName: progress >= 1 ? "checkmark" : "music.note")
                            .font(.title.weight(.semibold))
                            .foregroundStyle(.tint)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 104, height: 104)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(Format.duration(todaySeconds))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("of \(Format.duration(goal)) today")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if streak > 0 {
                            Label("\(streak)-day streak", systemImage: "flame.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.top, 4)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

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
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }
        }
    }

    private func weekCard(_ week: [DayTotal]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Last 7 days")
                        .font(.headline)
                    Spacer()
                    Text(Format.duration(week.reduce(0) { $0 + $1.seconds }))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Chart(week) { day in
                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("Minutes", day.minutes),
                        width: .ratio(0.6)
                    )
                    .clipShape(.rect(cornerRadius: 5))
                    .foregroundStyle(.tint)
                    RuleMark(y: .value("Goal", Double(goalMinutes)))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let minutes = value.as(Double.self) {
                                Text("\(Int(minutes))m")
                            }
                        }
                    }
                }
                .frame(height: 120)
                .accessibilityLabel("Practice time for the last 7 days")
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
                .frame(width: 34, height: 34)
                .background(entry.category.color.opacity(0.15), in: .circle)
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
