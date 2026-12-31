import Foundation
import Observation
import SwiftData

/// Today's session as it stands on Today: what the planner chose, and what the drummer has
/// changed about it. Reads the journal once per change, so altering the plan is immediate.
@Observable
final class DayPlan {
    private(set) var plan: SessionPlan?
    private(set) var request = PlanRequest(minutes: 20)
    /// The reason in the model's words, while the plan it was written for stands.
    private(set) var sentence: String?

    /// What the drummer put in. The rest of a plan may change with its length; this stays.
    @ObservationIgnored private var handPicked: [String] = []
    @ObservationIgnored private var input: Planner.Input?
    @ObservationIgnored private var day: Date?
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// What the model was last asked about, so the same day is not asked twice.
    @ObservationIgnored private var written: (options: [[String]], day: CoachWriter.Day?)?

    var why: String? { sentence ?? plan?.why }
    var isAltered: Bool {
        request.angle != nil || !request.pinned.isEmpty || !request.dropped.isEmpty || request.count != nil || request.skipsWarmup || request.closing != nil
    }

    /// Reads the journal and plans again. What the drummer changed today is kept.
    func refresh(context: ModelContext, memory: CoachMemory, sleep: SleepProvider? = nil, now: Date = .now, calendar: Calendar = .current) {
        let input = Self.input(context: context, answers: memory.answers, sleep: sleep, now: now, calendar: calendar)
        self.input = input
        let today = calendar.startOfDay(for: now)
        if day != today { (request, handPicked) = (PlanRequest(minutes: 20), []) }
        day = today
        request.minutes = memory.minutes ?? Planner.usualMinutes(input.entries, calendar: calendar)
        replan()
        write()
    }

    private func replan() {
        guard let input else { return }
        var request = request
        if request.angle == nil, let chosen = written?.day { request.angle = chosen.angle }
        let new = Planner.plan(request, input)
        // The sentence speaks of this kind of session, and of one exercise at one tempo.
        if let said = sentence, new.angle != plan?.angle || CoachWriter.checked(said, plan: new.focuses) == nil { sentence = nil }
        plan = new
    }

    // MARK: Changes

    func setMinutes(_ minutes: Int, memory: CoachMemory) {
        let minutes = min(PlanRequest.minuteRange.upperBound, max(PlanRequest.minuteRange.lowerBound, minutes))
        guard minutes != request.minutes else { return }
        memory.minutes = minutes
        request.minutes = minutes
        request.count = nil
        request.pinned = handPicked
        replan()
    }

    func setAngle(_ angle: SessionPlan.Angle) {
        request.angle = angle
        replan()
    }

    /// Puts another exercise in this one's place.
    func swap(_ name: String, for other: String) {
        guard let plan else { return }
        if plan.blocks.last?.role == .close, plan.blocks.last?.name == name {
            request.closing = other
            return replan()
        }
        keepOrder(of: plan, replacing: name, with: other)
        request.pinned = request.order
        handPicked = handPicked.filter { $0 != name } + [other]
        request.dropped.insert(name)
        request.dropped.remove(other)
        replan()
    }

    func put(_ name: String, inPlaceOf other: String?) {
        if let other { swap(other, for: name) } else { add(name) }
    }

    /// Leaves an exercise out. The others get its time.
    func remove(_ name: String) {
        guard let plan, plan.focuses.count > 1 || !plan.focuses.contains(where: { $0.name == name }) else { return }
        keepOrder(of: plan)
        if plan.focuses.contains(where: { $0.name == name }) {
            request.count = plan.focuses.count - 1
            request.pinned = plan.focuses.map(\.name).filter { $0 != name }
        }
        request.dropped.insert(name)
        handPicked.removeAll { $0 == name }
        replan()
    }

    func add(_ name: String) {
        guard let plan, !plan.focuses.contains(where: { $0.name == name }) else { return }
        keepOrder(of: plan)
        request.order.append(name)
        request.count = plan.focuses.count + 1
        request.pinned = plan.focuses.map(\.name) + [name]
        handPicked.append(name)
        request.dropped.remove(name)
        replan()
    }

    func setWarmup(_ on: Bool) {
        request.skipsWarmup = !on
        replan()
    }

    func reset() {
        request = PlanRequest(minutes: request.minutes)
        handPicked = []
        replan()
        write()
    }

    private func keepOrder(of plan: SessionPlan, replacing name: String? = nil, with other: String = "") {
        request.order = plan.focuses.map { $0.name == name ? other : $0.name }
    }

    // MARK: Words

    /// Asks the model on this device which of the plans the rules allow suits the day.
    /// Never over a change the drummer made, and not on a day the rules made light.
    private func write() {
        guard CoachWriter.isAvailable, let input, !isAltered, Planner.strain(input) == nil else { return }
        let minutes = request.minutes
        var options: [SessionPlan] = []
        for angle in [SessionPlan.Angle.balance, .push, .repair] {
            let option = Planner.plan(PlanRequest(minutes: minutes, angle: angle), input)
            if !options.contains(where: { $0.focuses.map(\.name) == option.focuses.map(\.name) }) { options.append(option) }
        }
        let key = options.map { $0.focuses.map { "\($0.name) \($0.bpm)" } }
        guard written?.options != key else { return }
        writing?.cancel()
        // What it chose for other options does not stand for these.
        if written != nil {
            written = nil
            sentence = nil
            replan()
        }
        writing = Task { [weak self] in
            let choice = await CoachWriter.choose(among: options)
            guard let self, !Task.isCancelled, !self.isAltered, self.request.minutes == minutes else { return }
            self.written = (key, choice)
            guard let choice else { return }
            self.replan()
            self.sentence = choice.sentence
        }
    }

    // MARK: The journal

    static func input(
        context: ModelContext, answers: [CoachAnswer], sleep: SleepProvider? = nil, now: Date, calendar: Calendar
    ) -> Planner.Input {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let entries = ((try? context.fetch(FetchDescriptor<PracticeEntry>(sortBy: [SortDescriptor(\.startedAt)]))) ?? [])
            .filter { $0.isFinished && $0.startedAt <= now }
        var byExercise: [UUID: [PracticeEntry]] = [:]
        for entry in entries {
            if let id = entry.exercise?.id { byExercise[id, default: []].append(entry) }
        }
        var candidates: [Candidate] = []
        var seen: Set<String> = []
        for exercise in exercises.sorted(by: { !$0.isArchived && $1.isArchived }) {
            // A name put away is not brought back as something new.
            guard seen.insert(Repertoire.key(exercise.name)).inserted, !exercise.isArchived else { continue }
            candidates.append(candidate(exercise, entries: byExercise[exercise.id] ?? [], now: now))
        }
        for known in Repertoire.rudiments + Repertoire.all where seen.insert(Repertoire.key(known.name)).inserted {
            candidates.append(Candidate(
                name: known.name, category: known.category, pattern: known.pattern, isOwned: false, start: known.start,
                target: known.target, level: known.level, opens: known.opens, how: known.how))
        }
        let today = calendar.startOfDay(for: now)
        let log = PracticeStore.dayLog(for: now, in: context, calendar: calendar)
        return Planner.Input(
            candidates: candidates, entries: entries.map { $0.sample(at: now) },
            day: DaySample(day: today, mood: log?.mood, weather: nil, sleepHours: sleep?.hours(on: today, calendar: calendar)),
            answers: answers, now: now, calendar: calendar)
    }

    private static func candidate(_ exercise: Exercise, entries: [PracticeEntry], now: Date) -> Candidate {
        let known = Repertoire.known(exercise.name)
        let pattern = exercise.pattern
        // The same rule as the advice on the exercise itself: a take of another rhythm or
        // without a steady tempo ends the run.
        let takes = entries.reversed().lazy.filter { $0.timingScore != nil }.prefix(Coach.tightTakesToRaise)
            .prefix { Score.pattern(named: $0.exerciseName, notes: exercise.notes) == pattern && $0.measuredBPM != nil }
            .compactMap(\.take)
        return Candidate(
            name: exercise.name, category: exercise.category, pattern: pattern, isOwned: true, isFavorite: exercise.isFavorite,
            start: known?.start ?? PracticeStore.startingTempo(target: exercise.targetBPM) ?? 80,
            target: exercise.targetBPM ?? known?.target, level: known?.level ?? 1, opens: known?.opens ?? false, how: known?.how,
            history: entries.map { $0.sample(at: now) }, takes: takes.reversed())
    }

    /// A routine played as a guided session: its own steps and minutes, with each tempo
    /// where the takes say it should be.
    static func plan(for routine: PracticeRoutine, answers: [CoachAnswer], now: Date = .now) -> SessionPlan {
        var seen: Set<String> = [], goingUp: Set<String> = []
        let blocks = routine.sortedSteps.compactMap { step -> PlanBlock? in
            guard let exercise = step.exercise else { return nil }
            let entries = (exercise.entries ?? []).filter(\.isFinished).sorted { $0.startedAt < $1.startedAt }
            let item = candidate(exercise, entries: entries, now: now)
            var tempo = Planner.tempo(for: item, answers: answers, easy: false)
            if tempo.move == .raise {
                if goingUp.count < Planner.maximumRaises || goingUp.contains(item.key) { goingUp.insert(item.key) } else {
                    tempo = Planner.held(tempo, history: item.history)
                }
            }
            let beats = item.pattern?.beatsPerBar ?? 4
            // Never played to a click, no target and nothing written: it is not ours to time.
            let isFree = item.target == nil && item.pattern == nil && !item.history.contains { $0.bpm != nil }
            return PlanBlock(
                name: exercise.name, category: exercise.category, role: seen.insert(item.key).inserted ? .focus : .again, bpm: tempo.bpm, beats: beats,
                // The minutes are the drummer's own: kept to the nearest bar, not the nearest round.
                bars: max(1, Int((Double(step.minutes) * Double(tempo.bpm) / Double(beats)).rounded())),
                clicks: item.pattern?.clicks ?? .quarter, reason: isFree ? "In your own time" : tempo.reason,
                cue: tempo.focus ?? item.how, isFree: isFree)
        }
        return SessionPlan(angle: .balance, blocks: blocks, why: "", alternatives: [])
    }

    /// The plan as a routine to keep.
    @discardableResult
    static func save(_ plan: SessionPlan, as name: String, context: ModelContext) -> PracticeRoutine {
        let routine = PracticeRoutine(name: name)
        context.insert(routine)
        var library = Dictionary(
            ((try? context.fetch(FetchDescriptor<Exercise>())) ?? []).map { (Repertoire.key($0.name), $0) }
        ) { first, second in first.isArchived ? second : first }
        // As it is played, rounds and all: coming back to a thing is part of the plan.
        for block in plan.blocks {
            let key = Repertoire.key(block.name)
            let exercise = library[key] ?? {
                let made = Repertoire.known(block.name)?.made() ?? Exercise(name: block.name, category: block.category)
                context.insert(made)
                return made
            }()
            library[key] = exercise
            PracticeStore.addStep(exercise, minutes: max(1, Int((block.seconds / 60).rounded())), to: routine, context: context)
        }
        context.saveJournal()
        return routine
    }
}
