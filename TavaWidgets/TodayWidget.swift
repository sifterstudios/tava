import SwiftUI
import WidgetKit

/// Today's practice time against the goal, and the streak.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TavaToday", provider: TodayProvider()) { entry in
            TodayWidgetView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today's practice")
        .description("Your practice time today against your goal, and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct TodayProvider: TimelineProvider {
    private static let sample = WidgetSnapshot(
        asOf: Calendar.current.startOfDay(for: .now), todaySeconds: 45 * 60, goalMinutes: 60, streak: 5)

    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: .now, snapshot: context.isPreview ? Self.sample : stored(on: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let snapshot = stored(on: now)
        let entries = snapshot.timelineDates(from: now, calendar: calendar).map { date in
            TodayEntry(date: date, snapshot: snapshot.current(on: date, calendar: calendar))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func stored(on date: Date) -> WidgetSnapshot {
        let empty = WidgetSnapshot(
            asOf: Calendar.current.startOfDay(for: date), todaySeconds: 0, goalMinutes: 60, streak: 0)
        return (WidgetSnapshot.load() ?? empty).current(on: date)
    }
}

struct TodayWidgetView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        let duration = SharedFormat.duration(snapshot.todaySeconds)
        let goal = SharedFormat.duration(Double(snapshot.goalMinutes * 60))
        let streak = "\(snapshot.streak)-day streak"
        switch family {
        case .accessoryCircular:
            Gauge(value: snapshot.progress) {
                Image(systemName: "music.note")
            } currentValueLabel: {
                VStack(spacing: 0) {
                    Text(duration)
                    HStack(spacing: 1) {
                        Image(systemName: "flame.fill")
                        Text("\(snapshot.streak)")
                    }
                    .font(.caption2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel("Practice today")
            .accessibilityValue("\(duration) of \(goal), \(streak)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(streak, systemImage: "flame.fill")
                    .font(.caption.weight(.semibold))
                Text("\(duration) of \(goal)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Gauge(value: snapshot.progress) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
            }
        default:
            VStack(alignment: .leading, spacing: 3) {
                ZStack {
                    Circle()
                        .stroke(Color.tavaInk.opacity(0.15), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: snapshot.progress)
                        .stroke(Color.tavaInk, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: snapshot.progress >= 1 ? "checkmark" : "music.note")
                        .font(.headline)
                        .foregroundStyle(Color.tavaInk)
                }
                .frame(width: 48, height: 48)
                Spacer(minLength: 0)
                Text(duration)
                    .font(.system(.title, design: .monospaced).weight(.bold))
                    // When the widget reloads after practice, the time rolls up to its new value.
                    .contentTransition(reduceMotion ? .identity : .numericText(value: snapshot.todaySeconds))
                Text("of \(goal) today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if snapshot.streak > 0 {
                    Label(streak, systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.tavaInk)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
