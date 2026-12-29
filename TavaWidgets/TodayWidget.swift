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
        day: Calendar.current.startOfDay(for: .now), todaySeconds: 45 * 60, goalMinutes: 60, streak: 5)

    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: .now, snapshot: context.isPreview ? Self.sample : stored(on: .now)))
    }

    /// One entry for now and one for midnight, when today's time goes back to zero.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        var entries = [TodayEntry(date: now, snapshot: stored(on: now))]
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            entries.append(TodayEntry(date: midnight, snapshot: stored(on: midnight)))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func stored(on date: Date) -> WidgetSnapshot {
        let empty = WidgetSnapshot(
            day: Calendar.current.startOfDay(for: date), todaySeconds: 0, goalMinutes: 60, streak: 0)
        return (WidgetSnapshot.load() ?? empty).current(on: date)
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: snapshot.progress) {
                Image(systemName: "music.note")
            } currentValueLabel: {
                Text(SharedFormat.duration(snapshot.todaySeconds))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel("Practice today")
            .accessibilityValue(SharedFormat.duration(snapshot.todaySeconds))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Tava", systemImage: "music.note")
                    .font(.caption.weight(.semibold))
                Text("\(SharedFormat.duration(snapshot.todaySeconds)) of \(SharedFormat.duration(Double(snapshot.goalMinutes * 60)))")
                    .font(.headline)
                Gauge(value: snapshot.progress) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(Color.tavaTeal.opacity(0.2), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: snapshot.progress)
                        .stroke(Color.tavaTeal, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: snapshot.progress >= 1 ? "checkmark" : "music.note")
                        .font(.headline)
                        .foregroundStyle(Color.tavaTeal)
                }
                .frame(width: 58, height: 58)
                Spacer(minLength: 0)
                Text(SharedFormat.duration(snapshot.todaySeconds))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.7)
                if snapshot.streak > 0 {
                    Label("\(snapshot.streak)-day streak", systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                } else {
                    Text("of \(SharedFormat.duration(Double(snapshot.goalMinutes * 60))) today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
