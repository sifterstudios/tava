import Charts
import SwiftData
import SwiftUI

struct InsightsView: View {
    enum Period: String, CaseIterable, Identifiable {
        case week = "Week"
        case month = "Month"
        case quarter = "3 months"
        case year = "Year"

        var id: String { rawValue }

        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            case .year: 365
            }
        }
    }

    @Query(sort: \PracticeEntry.startedAt) private var entries: [PracticeEntry]
    @Query(sort: \DayLog.day) private var logs: [DayLog]
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var period: Period = .month
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var chosenExerciseID: UUID?

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "No practice yet", systemImage: "chart.xyaxis.line",
                        description: Text("Once you've practised, your time, tempo and how your days felt show up here."))
                } else {
                    content
                }
            }
            .navigationTitle("Insights")
        }
    }

    private var content: some View {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -(period.days - 1), to: today) ?? today
        let all = entries.map { $0.sample(at: now) }
        let samples = all.filter { $0.start >= from }
        let days = PracticeStore.latestLogs(logs.filter { $0.day >= from }, calendar: calendar).map(\.sample)
        let totals = Stats.dailyTotals(samples, from: from, through: today, calendar: calendar)
        let totalSeconds = totals.reduce(0) { $0 + $1.seconds }
        let streaks = Stats.streaks(in: totals, calendar: calendar)

        return ScrollView {
            VStack(spacing: 16) {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                let tiles = [
                    StatTile(title: "Total", value: Format.duration(totalSeconds)),
                    StatTile(title: "Per day", value: Format.duration(totalSeconds / Double(period.days))),
                    StatTile(title: "Days practised", value: "\(totals.filter { $0.seconds > 0 }.count) of \(period.days)"),
                    StatTile(
                        title: "Streak (best \(streaks.best))",
                        value: streaks.current == 1 ? "1 day" : "\(streaks.current) days"),
                ]
                let wide = sizeClass == .regular
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: wide ? 4 : 2), spacing: 10) {
                    ForEach(tiles.indices, id: \.self) { tiles[$0] }
                }

                timeCard(totals)
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) {
                            categoryCard(Stats.categoryTotals(samples), total: totalSeconds)
                            moodCard(Stats.moodBreakdown(samples, days: days, calendar: calendar))
                        }
                        VStack(spacing: 16) {
                            tempoCard(all: all, from: from)
                            weatherCard(Stats.weatherBreakdown(samples, days: days, calendar: calendar))
                        }
                    }
                } else {
                    categoryCard(Stats.categoryTotals(samples), total: totalSeconds)
                    tempoCard(all: all, from: from)
                    moodCard(Stats.moodBreakdown(samples, days: days, calendar: calendar))
                    weatherCard(Stats.weatherBreakdown(samples, days: days, calendar: calendar))
                }
            }
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.tavaCanvas)
    }

    // MARK: Time

    private func timeCard(_ totals: [DayTotal]) -> some View {
        let unit: Calendar.Component = period == .year ? .weekOfYear : .day
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text(period == .year ? "Time per week" : "Time per day")
                    .font(.headline)
                Chart(totals) { day in
                    BarMark(x: .value("Day", day.day, unit: unit), y: .value("Hours", day.seconds / 3600))
                        .foregroundStyle(.tint)
                        .clipShape(.rect(cornerRadius: 1))
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let hours = value.as(Double.self) {
                                Text(hours < 1 && hours > 0 ? "\(Int(hours * 60))m" : "\(hours.formatted(.number.precision(.fractionLength(0...1))))h")
                            }
                        }
                    }
                }
                .frame(height: 170)
                .accessibilityLabel("Practice time, \(period.rawValue.lowercased())")
            }
        }
    }

    // MARK: Categories

    private func categoryCard(_ categories: [CategoryTotal], total: TimeInterval) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Where the time went")
                    .font(.headline)
                if categories.isEmpty {
                    emptyNote("No practice in this period.")
                } else {
                    let largest = categories.first?.seconds ?? 1
                    ForEach(categories) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(item.category.title, systemImage: item.category.symbol)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(Format.duration(item.seconds)) · \(Int((item.seconds / max(total, 1) * 100).rounded()))%")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geometry in
                                Rectangle()
                                    .fill(item.category.color)
                                    .frame(width: max(6, geometry.size.width * item.seconds / largest))
                            }
                            .frame(height: 8)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: Tempo

    private func tempoCard(all: [EntrySample], from: Date) -> some View {
        let withTempo = Set(all.filter { $0.bpm != nil }.compactMap(\.exerciseID))
        let options = exercises.filter { withTempo.contains($0.id) }
        // Default to the exercise most recently practised with a tempo.
        let latest = all.last { $0.bpm != nil && $0.exerciseID != nil }?.exerciseID
        let chosen = options.first { $0.id == chosenExerciseID } ?? options.first { $0.id == latest } ?? options.first

        return Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Tempo")
                        .font(.headline)
                    Spacer()
                    if let chosen {
                        Menu {
                            Picker("Exercise", selection: Binding(
                                get: { chosen.id },
                                set: { chosenExerciseID = $0 }
                            )) {
                                ForEach(options) { Text($0.name).tag($0.id) }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(chosen.name)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                        }
                    }
                }
                if let chosen {
                    let series = Stats.bpmSeries(all, exerciseID: chosen.id, calendar: .current)
                        .filter { $0.day >= from }
                    if series.isEmpty {
                        emptyNote("No tempo logged for this in the period.")
                    } else {
                        if let first = series.first, let last = series.last, series.count > 1 {
                            let change = last.bpm - first.bpm
                            Text("\(first.bpm) → \(last.bpm) BPM (\(change >= 0 ? "+" : "")\(change))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(change >= 0 ? Color.green : Color.secondary)
                        }
                        BPMChart(series: series, target: chosen.targetBPM)
                            .frame(height: 190)
                    }
                } else {
                    emptyNote("Set a tempo while practising and the progress shows here.")
                }
            }
        }
    }

    // MARK: Mood and weather

    private func moodCard(_ rows: [FactorRow<Int>]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("How you felt")
                    .font(.headline)
                if rows.isEmpty {
                    emptyNote("Check in on Today to see how your mood lines up with your practice.")
                } else {
                    factorHeader
                    ForEach(rows) { row in
                        factorRow(row) {
                            Text(Mood.emoji(row.key))
                                .font(.title3)
                            Text(Mood.title(row.key))
                        }
                    }
                    lowDataNote(rows.map(\.days))
                }
            }
        }
    }

    private func weatherCard(_ rows: [FactorRow<WeatherKind>]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Weather")
                    .font(.headline)
                if rows.isEmpty {
                    emptyNote("Add the weather in your check-in to see if it makes a difference.")
                } else {
                    factorHeader
                    ForEach(rows) { row in
                        factorRow(row) {
                            WeatherIcon(kind: row.key)
                                .frame(width: 26)
                            Text(row.key.title)
                        }
                    }
                    lowDataNote(rows.map(\.days))
                }
            }
        }
    }

    private var factorHeader: some View {
        HStack {
            Text("Days like this")
            Spacer()
            Text("Avg. time")
                .frame(width: 76, alignment: .trailing)
            Text("Rating")
                .frame(width: 56, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func factorRow<Key, Label: View>(
        _ row: FactorRow<Key>, @ViewBuilder label: () -> Label
    ) -> some View {
        HStack {
            label()
            Text("\(row.days)d")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(row.days == 1 ? "1 day" : "\(row.days) days")
            Spacer()
            Text(Format.duration(row.averageMinutes * 60))
                .monospacedDigit()
                .frame(width: 76, alignment: .trailing)
                .accessibilityLabel("average \(Format.duration(row.averageMinutes * 60))")
            Text(row.averageRating.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
                .accessibilityLabel(row.averageRating.map { "rating \($0.formatted(.number.precision(.fractionLength(1))))" } ?? "no rating")
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    /// With only a few days behind each row, the averages say little yet.
    @ViewBuilder
    private func lowDataNote(_ dayCounts: [Int]) -> some View {
        if dayCounts.reduce(0, +) < 14 {
            emptyNote("Based on few days so far. This gets more telling with time.")
        }
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}
