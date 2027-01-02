import SwiftData
import SwiftUI

/// Today's session, ready to play: how long, what is in it and why. Everything about it can
/// be changed here, and one button starts it.
struct PlanPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(SleepProvider.self) private var sleep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Goes up when something the plan rests on has changed.
    let journal: Int
    var ruled = true
    /// Opens the library to put an exercise in, in place of the one named if there is one.
    let onChoose: (String?) -> Void

    @State private var isWarmupOpen = false
    @State private var savedRoutine = false

    private var day: DayPlan { app.day }

    var body: some View {
        Panel(ruled: ruled) {
            VStack(alignment: .leading, spacing: Metric.large) {
                if let plan = day.plan {
                    header(plan)
                    length(plan)
                    VStack(alignment: .leading, spacing: 0) {
                        let items = plan.items
                        ForEach(items) { item in
                            Group {
                                if item.role == .warmup { warmup(item, isLast: item.id == items.last?.id) } else {
                                    row(item, plan: plan, isLast: item.id == items.last?.id)
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    footer(plan)
                }
            }
            // Rows make room for each other as the session is made shorter, longer or different.
            .motion(.unfold, value: day.plan)
        }
        .task(id: journal) {
            day.refresh(context: context, memory: app.memory, sleep: sleep)
        }
        .task(id: day.plan?.blocks.first?.name) {
            // The first words are made ready while the plan is being looked at.
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil, let plan = day.plan else { return }
            app.guide.warmUp(plan)
        }
        .tavaFeedback(.selection, trigger: day.request.minutes)
    }

    private func header(_ plan: SessionPlan) -> some View {
        VStack(alignment: .leading, spacing: Metric.small) {
            HStack {
                Text("Today’s session")
                    .sectionLabel()
                Spacer()
                Menu {
                    Picker("Kind of session", selection: Binding(get: { plan.angle }, set: { day.setAngle($0) })) {
                        ForEach(SessionPlan.Angle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if day.isAltered {
                        Button("Back to Tava’s plan", systemImage: "arrow.counterclockwise") { day.reset() }
                    }
                } label: {
                    HStack(spacing: Metric.tight) {
                        Text(plan.angle.title)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: Platform.minimumTarget)
                    .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
            }
            if let why = day.why {
                Text(why)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .id(why)
            }
        }
    }

    /// Shorter or longer. The plan follows as it is pressed.
    private func length(_ plan: SessionPlan) -> some View {
        VStack(spacing: Metric.medium) {
            HStack(spacing: Metric.medium) {
                step("minus", by: -5, name: "Shorter")
                HStack(alignment: .firstTextBaseline, spacing: Metric.small) {
                    Text("\(day.request.minutes)")
                        .font(.figure(56))
                        .rolls(day.request.minutes)
                    Text("min")
                        .font(.headline)
                        .foregroundStyle(Color.tavaSecondary)
                }
                .frame(maxWidth: .infinity)
                step("plus", by: 5, name: "Longer")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Session length")
            .accessibilityValue("\(day.request.minutes) minutes")
            .accessibilityAdjustableAction { direction in
                change(by: direction == .increment ? 5 : -5)
            }
            CodeStrip(parts: plan.blocks.enumerated().map { .init(id: $0, category: $1.category, weight: $1.seconds) })
                // The rows below say the same in words.
                .accessibilityHidden(true)
        }
    }

    private func step(_ symbol: String, by delta: Int, name: String) -> some View {
        Button { change(by: delta) } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.medium))
                .frame(width: Platform.height(56, mac: 36), height: Platform.height(48, mac: 32))
        }
        .buttonStyle(.actionIcon)
        .buttonRepeatBehavior(.enabled)
        .disabled(!PlanRequest.minuteRange.contains(day.request.minutes + delta))
        .accessibilityLabel(name)
    }

    private func change(by delta: Int) { day.setMinutes(day.request.minutes + delta, memory: app.memory) }

    // MARK: Rows

    private func warmup(_ item: PlanItem, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LogRow(isLast: isLast || isWarmupOpen, category: .warmup) {
                HStack(spacing: Metric.medium) {
                    Button { withMotion(.unfold) { isWarmupOpen.toggle() } } label: {
                        text(
                            "Warm-up", facts: "\(item.blocks[0].bpm) BPM · \(Self.minutes(item.seconds))",
                            reason: item.blocks.map(\.name).joined(separator: ", "))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(isWarmupOpen ? "Hides what is in it" : "Shows what is in it")
                    options("Warm-up") {
                        Button("Skip the warm-up", systemImage: "minus.circle") { day.setWarmup(false) }
                    }
                }
            }
            if isWarmupOpen {
                ForEach(item.blocks) { block in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.name).font(.subheadline.weight(.medium))
                        Text(block.reason).font(.caption).foregroundStyle(Color.tavaSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 28 + Metric.medium)
                    .padding(.bottom, Metric.medium)
                    .transition(.opacity)
                }
                if !isLast { Rule() }
            }
        }
    }

    private func row(_ item: PlanItem, plan: SessionPlan, isLast: Bool) -> some View {
        let block = item.blocks[0]
        return LogRow(isLast: isLast, category: block.category) {
            HStack(spacing: Metric.medium) {
                text(block.name, facts: facts(item), reason: block.reason)
                    .frame(maxWidth: .infinity, alignment: .leading)
                options(block.name) {
                    let others = Self.alternatives(plan, to: block)
                    if !others.isEmpty {
                        Section("Play instead") {
                            ForEach(others, id: \.self) { other in
                                Button(other) { day.swap(block.name, for: other) }
                            }
                        }
                    }
                    Button("From the library…", systemImage: "music.note.list") { onChoose(block.name) }
                    if item.role != .close, plan.focuses.count > 1 {
                        Button("Leave out today", systemImage: "minus.circle") { day.remove(block.name) }
                    }
                }
            }
        }
    }

    private func facts(_ item: PlanItem) -> String {
        let block = item.blocks[0]
        let tempo = block.isFree ? nil : block.previousBPM.map { "\($0) → \(block.bpm) BPM" } ?? "\(block.bpm) BPM"
        let time = item.blocks.count > 1 ? "\(item.blocks.count) × \(Self.minutes(block.seconds))" : Self.minutes(block.seconds)
        return [tempo, time].compactMap(\.self).joined(separator: " · ")
    }

    /// To the nearest half minute, so the rows add up to the session.
    static func minutes(_ seconds: Double) -> String {
        let halves = max(1, Int((seconds / 30).rounded()))
        return (halves > 1 ? "\(halves / 2)" : "") + (halves.isMultiple(of: 2) ? "" : "½") + " min"
    }

    private func text(_ name: String, facts: String, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.body.weight(.medium))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            Text(facts)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.tavaSecondary)
                .contentTransition(reduceMotion ? .identity : .numericText())
            Text(reason)
                .font(.caption)
                .foregroundStyle(Color.tavaSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func options(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        Menu { content() } label: {
            Image(systemName: "ellipsis")
                .frame(width: Platform.minimumTarget, height: Platform.minimumTarget)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Change \(name)")
    }

    /// The same kind of work first, then the best of the rest.
    static func alternatives(_ plan: SessionPlan, to block: PlanBlock) -> [String] {
        let same = plan.alternatives.filter { Repertoire.known($0)?.category == block.category }
        return Array((same.prefix(3) + plan.alternatives.filter { !same.prefix(3).contains($0) }).prefix(6))
    }

    private func footer(_ plan: SessionPlan) -> some View {
        HStack(spacing: Metric.large) {
            Menu {
                ForEach(plan.alternatives.prefix(8), id: \.self) { name in
                    Button(name) { day.add(name) }
                }
                Divider()
                Button("From the library…", systemImage: "music.note.list") { onChoose(nil) }
                if day.request.skipsWarmup {
                    Button("Warm-up", systemImage: ExerciseCategory.warmup.symbol) { day.setWarmup(true) }
                }
            } label: {
                Label("Add", systemImage: "plus")
                    .frame(minHeight: Platform.minimumTarget)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            Spacer(minLength: 0)
            Button {
                DayPlan.save(plan, as: "Session, \(Date.now.formatted(.dateTime.day().month(.wide)))", context: context)
                savedRoutine = true
            } label: {
                Label(savedRoutine ? "Saved in Library" : "Save as routine", systemImage: savedRoutine ? "checkmark" : "square.and.arrow.down")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .frame(minHeight: Platform.minimumTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(savedRoutine)
            .motion(.swap, value: savedRoutine)
            .tavaFeedback(trigger: savedRoutine) { _, saved in saved ? .success : nil }
        }
        .font(.subheadline.weight(.semibold))
        .onChange(of: plan.blocks.map(\.name)) { savedRoutine = false }
    }
}

/// Starts today's session. The one large target of the page.
struct PlayPlanButton: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener

    var body: some View {
        Button {
            guard let plan = app.day.plan else { return }
            app.play(plan, context: context, metronome: metronome, listener: listener)
        } label: {
            Label("Play \(app.day.request.minutes) minutes", systemImage: "play.fill")
                .font(.headline)
                .rolls(app.day.request.minutes)
                .frame(maxWidth: .infinity, minHeight: Platform.height(36))
        }
        .buttonStyle(.action)
        .disabled(app.day.plan?.blocks.isEmpty != false)
    }
}
