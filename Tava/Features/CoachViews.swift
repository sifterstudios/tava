import SwiftData
import SwiftUI

// MARK: What to practise next

/// Up to three exercises worth playing next, each with the reason. One tap starts it.
struct SuggestionsPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \Exercise.name) private var exercises: [Exercise]

    let samples: [EntrySample]
    let now: Date
    var ruled = true

    var body: some View {
        // What is being played right now needs no suggesting.
        let playing = PracticeStore.activeSession(in: context).flatMap(PracticeStore.currentEntry)?.exercise?.id
        let suggestions = Coach.suggestions(
            samples, exercises: exercises.map(\.info), now: now, calendar: .current
        ).filter { $0.exerciseID != playing }
        if !suggestions.isEmpty {
            Panel(ruled: ruled) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Practise next")
                        .sectionLabel()
                        .padding(.bottom, Metric.small)
                    ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        Button {
                            if let exercise = exercises.first(where: { $0.id == suggestion.exerciseID }) {
                                app.practise(exercise, context: context)
                            }
                        } label: {
                            row(suggestion, isLast: index == suggestions.count - 1)
                        }
                        .buttonStyle(.plain)
                        .hoverPanelRow()
                        .accessibilityHint("Starts timing this exercise")
                    }
                }
            }
        }
    }

    private func row(_ suggestion: Suggestion, isLast: Bool) -> some View {
        LogRow(isLast: isLast, category: suggestion.category) {
            HStack(spacing: Metric.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(suggestion.reason)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.tavaSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(Color.tavaInk)
            }
        }
        .contentShape(.rect)
    }
}

extension Exercise {
    var info: ExerciseInfo {
        ExerciseInfo(
            id: id, name: name, category: category, targetBPM: targetBPM,
            isFavorite: isFavorite, isArchived: isArchived)
    }
}

// MARK: Skill wheel

/// The eight areas of drumming as a radar chart. A spoke reaches further out the more
/// time the area got and the better it went.
struct SkillWheelPanel: View {
    let wheel: SkillWheel?

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: Metric.medium) {
                Text("Your playing, all round")
                    .sectionLabel()
                if let wheel {
                    SkillWheelChart(areas: wheel.areas)
                        .frame(height: 290)
                        .frame(maxWidth: 420)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Skill wheel")
                        .accessibilityValue(spoken(wheel))
                    if let strongest = wheel.strongest {
                        line("Strongest", [strongest])
                    }
                    if !wheel.thinnest.isEmpty {
                        line("Thinnest", wheel.thinnest)
                    }
                    Text("Further out means more of your time and better results: your ratings, your timing, and your tempo against your targets.")
                        .font(.footnote)
                        .foregroundStyle(Color.tavaSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("After an hour of practice in this period, a wheel here shows how strong each area of your drumming is and what you leave out.")
                        .font(.subheadline)
                        .foregroundStyle(Color.tavaSecondary)
                }
            }
        }
    }

    private func line(_ title: String, _ areas: [ExerciseCategory]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
            Text(title)
                .foregroundStyle(Color.tavaSecondary)
                .frame(width: 78, alignment: .leading)
            Text(areas.map(\.title).joined(separator: ", "))
                .fontWeight(.semibold)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func spoken(_ wheel: SkillWheel) -> String {
        wheel.areas
            .map { "\($0.category.title) \(Int(($0.level * 100).rounded())) of 100" }
            .joined(separator: ", ")
    }
}

struct SkillWheelChart: View {
    let areas: [AreaLevel]

    var body: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            // Leave room for a label outside every spoke.
            let radius = max(20, min(geometry.size.width / 2 - 68, geometry.size.height / 2 - 40))
            ZStack {
                ForEach(1...4, id: \.self) { ring in
                    polygon(center, areas.map { _ in radius * Double(ring) / 4 })
                        .stroke(ring == 4 ? Color.tavaRule : Color.tavaRule.opacity(0.5), lineWidth: Metric.hair)
                }
                Path { path in
                    for index in areas.indices {
                        path.move(to: center)
                        path.addLine(to: point(center, radius, index))
                    }
                }
                .stroke(Color.tavaRule.opacity(0.5), lineWidth: Metric.hair)

                // A spoke at zero still shows as a small shape instead of a line.
                let reach = areas.map { radius * max($0.level, 0.04) }
                polygon(center, reach)
                    .fill(Color.tavaInk.opacity(0.30))
                polygon(center, reach)
                    .stroke(Color.tavaInk, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                ForEach(areas.indices, id: \.self) { index in
                    Circle()
                        .fill(Color.tavaInk)
                        .frame(width: 8, height: 8)
                        .position(point(center, reach[index], index))
                }

                ForEach(areas.indices, id: \.self) { index in
                    let area = areas[index]
                    VStack(spacing: 2) {
                        SkillSymbol(category: area.category, size: 22)
                            .font(.caption)
                        Text(area.category.title)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(area.level < 0.25 ? .secondary : .primary)
                    }
                    .fixedSize()
                    .position(labelPoint(center, radius, index))
                }
            }
        }
    }

    private func angle(_ index: Int) -> Double {
        -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(max(areas.count, 1))
    }

    private func point(_ center: CGPoint, _ radius: Double, _ index: Int) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle(index)), y: center.y + radius * sin(angle(index)))
    }

    /// Labels to the sides sit further out than those above and below, since text is wide.
    private func labelPoint(_ center: CGPoint, _ radius: Double, _ index: Int) -> CGPoint {
        let a = angle(index)
        return CGPoint(x: center.x + (radius + 40) * cos(a), y: center.y + (radius + 24) * sin(a))
    }

    private func polygon(_ center: CGPoint, _ radii: [Double]) -> Path {
        Path { path in
            for index in radii.indices {
                let next = point(center, radii[index], index)
                if index == 0 { path.move(to: next) } else { path.addLine(to: next) }
            }
            path.closeSubpath()
        }
    }
}

// MARK: Factors

/// What the days Tava knows about say helps or hurts, clearest first.
struct FactorsPanel: View {
    let effects: [FactorEffect]

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Text("What affects your playing")
                    .sectionLabel()
                ForEach(effects) { effect in
                    row(effect)
                    if effect.id != effects.last?.id {
                        Divider()
                    }
                }
                Text("Form is how a day's practice went, from 0 to 100: your ratings, your timing, and your tempo against your own best. A pattern here is a hint, not proof.")
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ effect: FactorEffect) -> some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            // One heading per factor: its symbol and what the days say. A finding names its
            // own subject; the others are introduced by it.
            Label(
                effect.isClear ? Self.verdict(effect) : Self.introduced(effect),
                systemImage: effect.kind.symbol
            )
            .font(effect.isClear ? .body.weight(.semibold) : .subheadline)
            .foregroundStyle(effect.isClear ? Color.tavaInk : Color.tavaSecondary)
            .fixedSize(horizontal: false, vertical: true)
            if effect.canCompare {
                ForEach(effect.groups) { group in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(group.label.prefix(1).uppercased() + group.label.dropFirst())
                            Spacer()
                            Text("form \(Int(group.form.rounded())) · \(group.days) days")
                                .monospacedDigit()
                                .foregroundStyle(Color.tavaSecondary)
                        }
                        .font(.caption)
                        LineMeter(
                            value: group.form / 100,
                            color: group.form == effect.groups.first?.form && effect.isClear ? .tavaInk : .tavaMark)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(group.label): form \(Int(group.form.rounded())), \(group.days) days")
                }
            }
        }
    }

    /// "Days off: no clear difference so far."
    static func introduced(_ effect: FactorEffect) -> String {
        let verdict = verdict(effect)
        return "\(effect.kind.title): \(verdict.prefix(1).lowercased())\(verdict.dropFirst())"
    }

    static func verdict(_ effect: FactorEffect) -> String {
        if effect.isClear, let best = effect.groups.first {
            let leaders = effect.groups.prefix { $0.form == best.form }.map(\.label)
            return "You play best \(leaders.joined(separator: " and "))."
        }
        if effect.canCompare {
            return "No clear difference so far."
        }
        if effect.days > 0 {
            return "Not enough days to compare yet."
        }
        switch effect.kind {
        case .sleep:
            return SleepProvider.isAvailable
                ? "Let Tava read your sleep from Health in Settings, and this fills in by itself."
                : "Add last night's sleep on Today, and this fills in. Sleep stays on each device."
        case .mood: return "Tap how the day feels on Today, and this fills in."
        case .weather: return "Turn on automatic weather in Settings, and this fills in."
        case .timeOfDay, .rest: return "Rate what you play or log a tempo, and this fills in."
        }
    }
}
