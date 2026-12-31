import AVFoundation
import Foundation
import SwiftData
import Testing

@testable import Tava

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
    return calendar
}()

private func date(_ day: Int, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
}

private func scratch() -> UserDefaults { UserDefaults(suiteName: "GuidedTests-\(UUID())")! }

// MARK: What Tava can write out

@MainActor
struct RepertoireTests {
    @Test func everyExerciseIsWrittenOutAndGoesRoundInItsBar() {
        let all = Repertoire.rudiments + Repertoire.all
        #expect(Set(all.map { Repertoire.key($0.name) }).count == all.count)
        for exercise in all {
            #expect(exercise.start < exercise.target, "\(exercise.name)")
            #expect((1...3).contains(exercise.level) && !exercise.how.isEmpty)
            guard exercise.category != .improvisation else { continue }
            guard let pattern = exercise.pattern else {
                Issue.record("\(exercise.name) has no notation")
                continue
            }
            let bars = pattern.length / Double(pattern.beatsPerBar)
            let rounds = 1 / bars
            #expect(abs(bars - bars.rounded()) < 0.001 || abs(rounds - rounds.rounded()) < 0.001, "\(exercise.name) drifts against the bar")
            #expect(pattern.notes.allSatisfy { $0.start + $0.duration <= pattern.length + 0.001 }, "\(exercise.name)")
            let written = pattern.rows(of: 4).reduce(0) { $0 + $1.pattern.notes.count }
            #expect(written == pattern.notes.count, "\(exercise.name)")
        }
        let opens = Repertoire.warmups.allSatisfy { $0.opens }
        #expect(opens)
        #expect(Set(Repertoire.all.map(\.category)).isSuperset(of: [.warmup, .technique, .grooves, .fills, .independence, .reading, .improvisation]))
    }

    @Test func kitPatternsReadLikeADrumTab() throws {
        let rock = try #require(RhythmPattern(kit: ["h x-x-", "s --o-", "k o---"], stepsPerBeat: 2))
        #expect(rock.isKit && rock.length == 2 && rock.notes.map(\.start) == [0, 1])
        #expect(rock.notes[0].drums == [.hihat, .kick] && rock.notes[1].drums == [.hihat, .snare])
        #expect(RhythmPattern(kit: ["h x-x-", "s --o"], stepsPerBeat: 2) == nil, "lines of different lengths")
        #expect(RhythmPattern(kit: ["h -x-x"], stepsPerBeat: 2) == nil, "nothing on the first beat")
        #expect(RhythmPattern(kit: ["q x---"], stepsPerBeat: 2) == nil, "no such drum")
        #expect(NotationView(pattern: rock).spoken == "1 hi-hat and kick, 2 hi-hat and snare")
    }

    @Test func stickingTypedInNotesBecomesNotation() throws {
        let typed = try #require(RhythmPattern(typed: ">R L R R >L R L L"))
        #expect(typed.length == 2 && typed.notes.map(\.isAccent) == [true, false, false, false, true, false, false, false])
        #expect(try #require(RhythmPattern(typed: "lR L R")).notes[0].graces == 1)
        for prose in ["Relax", "Left hand lead", "Book page 12", "R", "R L R L R", ""] { #expect(RhythmPattern(typed: prose) == nil, "\(prose)") }
    }

    @Test func addingFillsTheLibraryOnce() throws {
        let container = AppContainer.inMemory()
        let context = container.mainContext
        context.insert(Exercise(name: " shuffle", category: .grooves))
        #expect(Repertoire.add(to: context) == Repertoire.all.count - 1)
        #expect(Repertoire.add(to: context) == 0)
    }
}

// MARK: The plan

@MainActor
struct PlannerTests {
    private func candidates(_ change: (inout Candidate) -> Void = { _ in }) -> [Candidate] {
        (Repertoire.rudiments + Repertoire.all).map {
            var candidate = Candidate(
                name: $0.name, category: $0.category, pattern: $0.pattern, isOwned: false, start: $0.start, target: $0.target,
                level: $0.level, opens: $0.opens, how: $0.how)
            change(&candidate)
            return candidate
        }
    }

    private func entry(_ name: String, day: Int, bpm: Int?, timing: Int? = nil, rating: Int? = nil, minutes: Double = 5, category: ExerciseCategory = .rudiments) -> EntrySample {
        EntrySample(start: date(day), seconds: minutes * 60, category: category, exerciseID: nil, name: name, bpm: bpm, rating: rating, timing: timing, sessionID: UUID())
    }

    private func input(_ candidates: [Candidate], day: Int = 20, log: DaySample? = nil, answers: [CoachAnswer] = []) -> Planner.Input {
        Planner.Input(candidates: candidates, entries: candidates.flatMap(\.history).sorted { $0.start < $1.start }, day: log, answers: answers, now: date(day), calendar: calendar)
    }

    /// A drummer who has played everything for three weeks, well enough to go up.
    private func practised() -> [Candidate] {
        candidates { candidate in
            candidate.isOwned = true
            let bpm = candidate.start + 4
            candidate.history = [1, 6, 11, 16].map { entry(candidate.name, day: $0, bpm: bpm, rating: 4, category: candidate.category) }
        }
    }

    @Test func noMoreThanTwoThingsGoUpWhateverIsPutIn() {
        let ready = practised().map { candidate in
            var candidate = candidate
            candidate.target = 200
            return candidate
        }
        let mine = ["Flam tap", "Shuffle", "Single paradiddle", "Double stroke open roll"]
        let plan = Planner.plan(PlanRequest(minutes: 45, pinned: mine, closing: "Trade fours"), input(ready))
        #expect(Set(mine).isSubset(of: Set(plan.blocks.map(\.name))) && plan.blocks.last?.name == "Trade fours")
        let up = Set(plan.blocks.filter { $0.role != .warmup && $0.bpm > $0.previousBPM ?? $0.bpm }.map(\.name))
        #expect(up.count == 2, "\(up)")
        #expect(plan.blocks.filter { $0.reason.contains("Ready to go up") }.allSatisfy { $0.ceiling == nil })
    }

    @Test func roundsOfOneSessionAreOneVerdict() throws {
        var flam = try #require(candidates().first { $0.name == "Flam tap" })
        flam.isOwned = true
        flam.target = 200
        let session = UUID()
        func rounds(_ rating: Int, _ ids: [UUID]) -> [EntrySample] {
            ids.enumerated().map { EntrySample(start: date(10 + $0), seconds: 200, category: .rudiments, exerciseID: nil, name: "Flam tap", bpm: 80, rating: rating, timing: nil, sessionID: $1) }
        }
        flam.history = rounds(3, Array(repeating: session, count: 4))
        #expect(Planner.tempo(for: flam, answers: [], easy: false).move == .hold)
        flam.history = rounds(3, (0..<4).map { _ in UUID() })
        #expect(Planner.tempo(for: flam, answers: [], easy: false).move == .lower)
        flam.history = rounds(5, [session, session])
        #expect(Planner.tempo(for: flam, answers: [], easy: false).move == .hold)
        flam.history = rounds(5, [UUID(), UUID()])
        #expect(Planner.tempo(for: flam, answers: [], easy: false).move == .raise)
    }

    @Test(arguments: [false, true]) func anyLengthIsFilledSensibly(experienced: Bool) {
        let input = input(experienced ? practised() : candidates())
        for minutes in stride(from: 5, through: 90, by: 5) {
            let plan = Planner.plan(PlanRequest(minutes: minutes), input)
            let share = plan.seconds / Double(minutes * 60)
            #expect((0.85...1.15).contains(share), "\(minutes) min became \(plan.seconds / 60)")
            #expect(plan.blocks.first?.role == .warmup)
            #expect(plan.blocks.allSatisfy { $0.seconds <= 420 && $0.bars > 0 }, "\(minutes) min has a block that goes on too long")
            #expect((plan.blocks.last?.role == .close) == (minutes >= 20))
            #expect(!plan.why.isEmpty && plan.blocks.allSatisfy { !$0.reason.isEmpty })
            if plan.focuses.count > 1 {
                #expect(zip(plan.blocks, plan.blocks.dropFirst()).allSatisfy { $0.name != $1.name }, "the same thing twice running at \(minutes)")
            }
            // Warm-ups share one click, so they run into each other.
            #expect(Set(plan.blocks.filter { $0.role == .warmup }.map(\.bpm)).count == 1)
        }
    }

    @Test func atMostTwoThingsGoUpAndOneIsNew() {
        let ready = practised()
        for angle in [nil, SessionPlan.Angle.push] {
            let plan = Planner.plan(PlanRequest(minutes: 60, angle: angle), input(ready))
            #expect(plan.focuses.filter { ($0.previousBPM ?? 999) < $0.bpm }.count <= Planner.maximumRaises)
        }
        var some = ready
        for index in some.indices where index.isMultiple(of: 2) { some[index].history = [] }
        let plan = Planner.plan(PlanRequest(minutes: 60), input(some))
        let new = Set(some.filter { $0.history.isEmpty }.map(\.name))
        #expect(plan.focuses.filter { new.contains($0.name) }.count <= 1)
    }

    @Test func aHardDayRaisesNothing() {
        for (log, answers) in [
            (DaySample(day: date(20), mood: nil, weather: nil, sleepHours: 5), []),
            (DaySample(day: date(20), mood: 1, weather: nil, sleepHours: 8), []),
            (nil, [CoachAnswer(date: date(19, hour: 20), kind: .dropped, exercise: "flam", effect: .tiredHands)]),
        ] as [(DaySample?, [CoachAnswer])] {
            let plan = Planner.plan(PlanRequest(minutes: 45), input(practised(), log: log, answers: answers))
            #expect(plan.angle == .easy && plan.why.contains("today"))
            #expect(plan.focuses.allSatisfy { ($0.previousBPM ?? 0) <= $0.bpm ? $0.previousBPM == nil : true })
            #expect(plan.blocks.allSatisfy { $0.ceiling == nil || $0.ceiling! >= $0.bpm })
        }
    }

    @Test func theTempoFollowsWhatHappened() {
        var candidate = candidates().first { $0.name == "Single paradiddle" }!
        #expect(Planner.tempo(for: candidate, answers: [], easy: false).bpm == candidate.start)
        candidate.history = [entry(candidate.name, day: 10, bpm: 90)]
        #expect(Planner.tempo(for: candidate, answers: [], easy: false).bpm == 90, "no evidence, no change")
        candidate.history = [entry(candidate.name, day: 9, bpm: 90, rating: 4), entry(candidate.name, day: 10, bpm: 90, rating: 5)]
        #expect(Planner.tempo(for: candidate, answers: [], easy: false).move == .raise)
        candidate.history = [entry(candidate.name, day: 10, bpm: 90, rating: 1)]
        #expect(Planner.tempo(for: candidate, answers: [], easy: false).move == .lower)
        let fast = CoachAnswer(date: date(11), kind: .untested, exercise: "single paradiddle", effect: .tooFast)
        #expect(Planner.tempo(for: candidate, answers: [fast], easy: false).bpm == 90 - Coach.lowerStep)
        candidate.history = (6...9).map { entry(candidate.name, day: $0, bpm: 90, rating: 3) }
        #expect(Planner.tempo(for: candidate, answers: [], easy: false).bpm == 90 - Coach.lowerStep, "stuck")
        candidate.history = [entry(candidate.name, day: 10, bpm: 90, rating: 1)]
        // Said before it was last played: used up.
        candidate.history.append(entry(candidate.name, day: 12, bpm: 82))
        #expect(Planner.tempo(for: candidate, answers: [fast], easy: false).bpm == 82)
    }

    @Test func whatIsLeftOutComesBack() throws {
        var played = practised()
        for index in played.indices where played[index].category == .independence { played[index].history = [] }
        let plan = Planner.plan(PlanRequest(minutes: 45), input(played))
        #expect(plan.focuses.contains { $0.category == .independence })
        #expect(plan.focuses.first { $0.category == .independence }?.reason.contains("independence") == true)
        #expect(Set(plan.focuses.map(\.category)).count >= 3)
    }

    @Test func yesterdaysWorkMakesTodayDifferent() {
        let today = Planner.plan(PlanRequest(minutes: 30), input(practised()))
        var played = practised()
        for index in played.indices where today.focuses.contains(where: { $0.name == played[index].name }) {
            played[index].history.append(entry(played[index].name, day: 20, bpm: played[index].start + 4, category: played[index].category))
        }
        var next = input(played)
        next.now = date(21)
        let tomorrow = Planner.plan(PlanRequest(minutes: 30), next)
        #expect(Set(tomorrow.focuses.map(\.name)) != Set(today.focuses.map(\.name)))
    }

    @Test func aBigJournalIsPlannedAtOnce() {
        var big = practised()
        for index in big.indices {
            big[index].history = (0..<200).map { entry(big[index].name, day: 1 + $0 % 19, bpm: 90, timing: 70, category: big[index].category) }.sorted { $0.start < $1.start }
        }
        let input = input(big)
        let clock = ContinuousClock()
        let time = clock.measure { _ = Planner.plan(PlanRequest(minutes: 45), input) }
        // 12,000 entries. Pressing Longer must not be felt; this is a slow debug build.
        #expect(time < .milliseconds(400), "\(time)")
    }

    @Test func oneExercisePlayedForYearsIsPlannedAtOnce() throws {
        var item = try #require(practised().first { $0.name == "Flam tap" })
        let start = date(1)
        item.history = (0..<5000).map {
            var entry = entry(item.name, day: 1, bpm: 90, category: item.category)
            entry.start = start.addingTimeInterval(Double($0) * 60)
            entry.sessionID = UUID()
            return entry
        }
        let time = ContinuousClock().measure { _ = Planner.tempo(for: item, answers: [], easy: false) }
        #expect(time < .milliseconds(200), "\(time)")
    }
}

// MARK: Changing the plan

@MainActor
struct DayPlanTests {
    // A context does not keep its container alive.
    private let container = AppContainer.inMemory()

    private func setUp() -> (DayPlan, CoachMemory, ModelContext) {
        let context = container.mainContext
        Repertoire.add(to: context)
        let memory = CoachMemory(defaults: scratch())
        let day = DayPlan()
        day.refresh(context: context, memory: memory, now: date(20), calendar: calendar)
        return (day, memory, context)
    }

    @Test func lengthSwapAndRemoveDoWhatTheySay() throws {
        let (day, memory, _) = setUp()
        day.setMinutes(30, memory: memory)
        #expect(memory.minutes == 30)
        let before = try #require(day.plan)
        #expect(before.focuses.count == 4)

        let other = try #require(before.alternatives.first)
        day.swap(before.focuses[1].name, for: other)
        var names = before.focuses.map(\.name)
        names[1] = other
        #expect(day.plan?.focuses.map(\.name) == names, "it takes the place of the one it replaces")

        day.remove(names[0])
        #expect(day.plan?.focuses.map(\.name) == Array(names.dropFirst()))
        let longer = try #require(day.plan)
        #expect(abs(longer.seconds - 1800) < 270, "the others get its time")

        day.add(names[0])
        #expect(day.plan?.focuses.last?.name == names[0] && day.plan?.focuses.count == 4)

        day.setWarmup(false)
        #expect(day.plan?.blocks.contains { $0.role == .warmup } == false)
        let close = try #require(day.plan?.blocks.last)
        day.swap(close.name, for: "One idea, many ways" == close.name ? "Trade fours" : "One idea, many ways")
        #expect(day.plan?.blocks.last?.role == .close && day.plan?.blocks.last?.name != close.name)

        day.setMinutes(10, memory: memory)
        #expect(day.plan?.focuses.count == 2 && day.plan?.focuses.contains { $0.name == other } == true, "what was put in by hand stays")
        day.setMinutes(30, memory: memory)

        #expect(day.isAltered)
        day.reset()
        #expect(day.plan?.focuses.map(\.name) == before.focuses.map(\.name))
    }

    @Test func aPlanIsKeptAsARoutineAndPlaysAsOne() throws {
        let (day, _, context) = setUp()
        let plan = try #require(day.plan)
        let routine = DayPlan.save(plan, as: "Tuesday", context: context)
        #expect(routine.sortedSteps.compactMap(\.exercise?.name) == plan.blocks.map(\.name), "rounds and all")
        let replay = DayPlan.plan(for: routine, answers: [], now: date(20))
        #expect(replay.blocks.map(\.name) == routine.sortedSteps.compactMap(\.exercise?.name))
        #expect(replay.blocks.allSatisfy { !$0.isFree })

        let count = try context.fetchCount(FetchDescriptor<Exercise>())
        func round(_ name: String) -> PlanBlock {
            PlanBlock(name: name, category: .technique, role: .focus, bpm: 80, bars: 20, reason: "")
        }
        let rounds = SessionPlan(angle: .balance, blocks: [round("Brand new"), round("Shuffle"), round("Brand new")], why: "", alternatives: [])
        let steps = DayPlan.save(rounds, as: "Rounds", context: context).sortedSteps
        #expect(steps.count == 3 && steps[0].exercise === steps[2].exercise)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == count + 1, "two rounds of a new thing are one exercise")

        let timed = PracticeRoutine(name: "Timed")
        context.insert(timed)
        let roll = try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Shuffle" })
        PracticeStore.addStep(roll, minutes: 1, to: timed, context: context)
        let minute = try #require(DayPlan.plan(for: timed, answers: [], now: date(20)).blocks.first)
        #expect(abs(minute.seconds - 60) <= Double(minute.beats) * 30 / Double(minute.bpm), "to the nearest bar")

        let song = Exercise(name: "Song with the band", category: .repertoire)
        context.insert(song)
        PracticeStore.addStep(song, minutes: 4, to: routine, context: context)
        let last = try #require(DayPlan.plan(for: routine, answers: [], now: date(20)).blocks.last)
        #expect(last.isFree && abs(last.seconds - 240) < 10, "no click over something that never had one")
    }

    @Test func anArchivedExerciseIsNotBroughtBack() throws {
        let (day, memory, context) = setUp()
        let all = try context.fetch(FetchDescriptor<Exercise>())
        for exercise in all where exercise.category == .grooves { exercise.isArchived = true }
        day.refresh(context: context, memory: memory, now: date(20), calendar: calendar)
        #expect(day.plan?.blocks.contains { $0.category == .grooves } == false)
        #expect(day.plan?.alternatives.contains("Shuffle") == false)
    }
}

// MARK: Questions and words

@MainActor
struct CoachQuestionTests {
    private func entry(_ name: String, day: Int, bpm: Int, timing: Int? = nil, rating: Int? = nil, session: UUID = UUID()) -> EntrySample {
        EntrySample(start: date(day), seconds: 300, category: .rudiments, exerciseID: nil, name: name, bpm: bpm, rating: rating, timing: timing, sessionID: session)
    }

    private func ask(_ played: [EntrySample], _ history: [EntrySample] = [], traces: [SessionTrace] = [], answers: [CoachAnswer] = []) -> CoachQuestion? {
        Coach.question(played: played, history: history, traces: traces, answers: answers, now: date(20, hour: 13), calendar: calendar)
    }

    @Test func anOrdinarySessionIsNotQuestioned() {
        let history = (10...15).map { entry("Flam", day: $0, bpm: 80, timing: 75) }
        #expect(ask([entry("Flam", day: 20, bpm: 80, timing: 70)], history) == nil)
        #expect(ask([entry("Flam", day: 20, bpm: 100, timing: 40)], history) == nil, "a new tempo is meant to be looser")
        #expect(ask([entry("Drag", day: 20, bpm: 80, timing: 30)]) == nil, "nothing to compare with")
    }

    @Test func aDropIsAskedAboutOnceAndNotAgainForTenDays() throws {
        let history = (10...15).map { entry("Flam", day: $0, bpm: 80, timing: 75) }
        let bad = [entry("Flam", day: 20, bpm: 80, timing: 50)]
        let question = try #require(ask(bad, history))
        #expect(question.kind == .dropped && question.text.contains("Flam") && question.options.count == 3)
        #expect(Set(question.options.map(\.effect)).count == question.options.count, "answers that change the same thing are one answer")
        func answered(_ day: Int) -> [CoachAnswer] { [CoachAnswer(date: date(day), kind: .dropped, exercise: "flam", effect: .none)] }
        #expect(ask(bad, history, answers: answered(20)) == nil, "one a day")
        #expect(ask(bad, history, answers: answered(14)) == nil)
        #expect(ask(bad, history, answers: answered(5)) != nil)
    }

    @Test func otherReasonsToAsk() {
        let trace = { (day: Int, played: Double, skipped: [String]) in SessionTrace(date: date(day), plannedSeconds: 1200, playedSeconds: played, skipped: skipped) }
        #expect(ask([entry("Drag", day: 20, bpm: 80, timing: 80)], traces: [trace(19, 1200, ["drag"]), trace(20, 1200, ["drag"])])?.kind == .skipped)
        #expect(ask([], traces: [trace(19, 300, []), trace(20, 400, [])])?.kind == .cutShort)
        #expect(ask([], traces: [trace(19, 1200, []), trace(20, 400, [])]) == nil)
        let flat = [16, 18].map { entry("Drag", day: $0, bpm: 80) }
        #expect(ask([entry("Drag", day: 20, bpm: 80)], flat)?.kind == .untested)
        #expect(ask([entry("Drag", day: 20, bpm: 80, rating: 3)], flat) == nil)
    }

    @Test func answersAreKeptAndShortenThePlan() throws {
        let defaults = scratch()
        let memory = CoachMemory(defaults: defaults)
        memory.record(SessionTrace(date: .now, plannedSeconds: 1800, playedSeconds: 640, skipped: []))
        let question = CoachQuestion(kind: .cutShort, exercise: "", text: "", options: [])
        memory.record(.init(title: "Yes", effect: .shorter, result: ""), to: question)
        #expect(memory.minutes == 10)
        memory.recordAsked(question)
        #expect(ask([], traces: Array(repeating: SessionTrace(date: .now, plannedSeconds: 1800, playedSeconds: 600, skipped: []), count: 2), answers: CoachMemory(defaults: defaults).asked.map {
            CoachAnswer(date: date(20), kind: $0.kind, exercise: $0.exercise, effect: $0.effect)
        }) == nil, "left unanswered is not asked again")
        let again = CoachMemory(defaults: defaults)
        #expect(again.minutes == 10 && again.answers == memory.answers && again.traces.count == 1)
    }

    @Test func aPairOfHeadphonesIsMeasuredOnceAndKnownByName() async throws {
        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        let defaults = scratch()
        let metronome = Metronome(defaults: scratch(), engine: engine)
        metronome.setBPM(190)
        let listener = Listener(simulated: true, defaults: defaults)
        // In real time, on a computer that may be busy.
        await listener.measureHeadphones(with: metronome, within: .seconds(120))
        #expect(listener.calibrationSucceeded == true)
        let known = Calibration.known(in: defaults)
        #expect(known.count == 1 && known.first?.isMeasured == true && known.first?.name == "Demo headphones")
        #expect(abs((known.first?.delayMs ?? 0) - 142) < 2)
        #expect(metronome.bpm == 190 && !metronome.isPlaying, "the drummer’s own click is left alone")
        listener.clearCalibration()
        #expect(Calibration.known(in: defaults).isEmpty)
    }

    @Test func onlyTrueAndUsefulWordsAreShown() {
        func block(_ name: String, _ bpm: Int, _ reason: String) -> PlanBlock {
            PlanBlock(name: name, category: .rudiments, role: .focus, bpm: bpm, bars: 8, clicks: .quarter, reason: reason)
        }
        let plan = [block("Flam", 80, "Shaky at 88 last time"), block("Drag", 153, "7 BPM from your target of 160")]
        let good = "Flam was shaky at 88 last time, so you take it at 80 today"
        #expect(CoachWriter.checked(good, plan: plan) == good + ".")
        let dragged = "You dragged on Flam at 88 last time, so you take it at 80 today."
        #expect(CoachWriter.checked(dragged, plan: plan) == dragged)
        // An exercise can be called anything, also a dash.
        let dash = "– was shaky at 88 last time, so you take it at 80 today."
        #expect(CoachWriter.checked(dash, plan: [block("–", 80, "Shaky at 88 last time")]) == dash)
        #expect(CoachWriter.checked("Drag was uneven last time, so play Flam at 80 today.", plan: [plan[0]]) == nil, "Drag is not in this plan")
        for bad in [
            "Drag was 7 BPM from your target of 160 last time, so you take it at 160 today.",
            "Flam was shaky at 88 last time, so you take it at 153 today.",
            "Flam was shaky at 95 last time, so you take it at 80 today.",
            "The session is long, so there is enough time for all the parts.",
            "Flam was shaky at 88 last time. Today's tempo is 80.",
            "Flam tap was shaky at 88 last time, so you take it at 80 today.",
            "Drag was 7 BPM from your target of 160 last time, so you take Flam at 80 today.",
            "Flam was shaky at 88, so will you take it at 80?", "Great work on Flam, so take it at 80!",
        ] {
            #expect(CoachWriter.checked(bad, plan: plan) == nil, "\(bad)")
        }
    }
}

// MARK: Flams

@MainActor
struct FlamTests {
    private static let rate = 48000.0

    /// Snare-like strokes at the given times: noise and a ring that both die away.
    private func audio(_ strokes: [(time: Double, level: Float)], seconds: Double) -> [Float] {
        var random = SeededGenerator(seed: 5)
        var samples = (0..<Int(seconds * Self.rate)).map { _ in Float.random(in: -0.0004...0.0004, using: &random) }
        for stroke in strokes {
            let start = Int(stroke.time * Self.rate)
            for index in 0..<Int(0.12 * Self.rate) where start + index < samples.count {
                let t = Double(index) / Self.rate
                let click = Float(exp(-t / 0.004)) * Float.random(in: -1...1, using: &random)
                let ring = Float(exp(-t / 0.03) * sin(2 * .pi * 210 * t)) * 0.5
                samples[start + index] += stroke.level * (click + ring) * Float(min(1, t / 0.0004))
            }
        }
        return samples
    }

    private func strokes(in samples: [Float]) -> [Stroke] {
        var detector = FlamDetector(sampleRate: Self.rate), grouper = StrokeGrouper()
        var heard: [Stroke] = []
        // As the microphone delivers it.
        for start in stride(from: 0, to: samples.count, by: 4096) {
            samples[start..<min(samples.count, start + 4096)].withUnsafeBufferPointer { part in
                detector.process(part) { attack in
                    if let stroke = grouper.add(time: Double(attack.sample) / Self.rate, strength: attack.strength) { heard.append(stroke) }
                }
            }
        }
        if let last = grouper.flush() { heard.append(last) }
        return heard
    }

    @Test(arguments: [18.0, 30, 45]) func theGapOfAFlamIsMeasured(gap: Double) throws {
        let hits = (0..<16).map { 0.2 + Double($0) * 0.5 }
        let written = hits.flatMap { hit -> [(time: Double, level: Float)] in [(hit - gap / 1000, 0.12), (hit, 0.6)] }
        let heard = strokes(in: audio(written, seconds: 8.5))
        #expect(heard.count == 16)
        let reading = try #require(FlamReading.read(heard.enumerated().map { (stroke: $1, hand: $0.isMultiple(of: 2) ? Hand.right : .left) }))
        #expect(reading.isReadable)
        let measured = try #require(reading.gapMs)
        #expect(abs(measured - gap) < 3)
        #expect(zip(heard, hits).allSatisfy { abs($0.time - $1) < 0.004 }, "timing is taken from the main note")
    }

    @Test func singleStrokesAreNotFlams() {
        let hits = (0..<16).map { 0.2 + Double($0) * 0.4 }
        let heard = strokes(in: audio(hits.map { ($0, 0.6) }, seconds: 7))
        #expect(heard.count == 16 && heard.allSatisfy { $0.graceMs == nil })
    }

    /// Hits as the listener counts them for a rhythm on one drum, and without the filler.
    private func rolls(in samples: [Float], written: Double) -> (filled: [Double], plain: [Double]) {
        var onsets = OnsetDetector(sampleRate: Self.rate), attacks = FlamDetector(sampleRate: Self.rate), filler = RollFiller()
        var filled: [Double] = [], plain: [Double] = []
        for start in stride(from: 0, to: samples.count, by: 96) {
            samples[start..<min(samples.count, start + 96)].withUnsafeBufferPointer { part in
                onsets.process(part) { let time = Double($0) / Self.rate; plain.append(time); if filler.isNew(hit: time) { filled.append(time) } }
                attacks.process(part) { let time = Double($0.sample) / Self.rate; if filler.isMissed(attack: time, strength: $0.strength, written: written) { filled.append(time) } }
            }
        }
        return (filled, plain)
    }

    @Test(arguments: [140, 170, 200]) func aRingingSnareDoesNotHideFastSixteenths(bpm: Int) {
        // Wires that go on hissing, as on a live snare.
        var random = SeededGenerator(seed: 9)
        let hits = (0..<64).map { 0.2 + Double($0) * 15 / Double(bpm) }
        var samples = [Float](repeating: 0, count: Int((hits[63] + 0.5) * Self.rate))
        for hit in hits {
            let start = Int(hit * Self.rate)
            for index in 0..<Int(0.4 * Self.rate) where start + index < samples.count {
                let t = Double(index) / Self.rate
                let wires = Float(0.3 * exp(-t / 0.09)) * Float.random(in: -1...1, using: &random)
                let stick = Float(exp(-t / 0.006) * sin(2 * .pi * 1500 * t))
                samples[start + index] += 0.5 * (wires + stick)
            }
        }
        let heard = rolls(in: samples, written: 15 / Double(bpm))
        #expect(heard.plain.count < 60, "or this roll is too easy to show anything")
        #expect((62...64).contains(heard.filled.count), "\(heard.filled.count) of 64")
        #expect(heard.filled.allSatisfy { time in hits.contains { abs($0 - time) < 0.005 } })
    }

    /// What the filler makes of attacks after a stroke at 0, with nothing from the main detector.
    private func filled(_ attacks: [(time: Double, strength: Float)], written: Double) -> [Double] {
        var filler = RollFiller()
        _ = filler.isMissed(attack: 0, strength: 0.1, written: written)
        _ = filler.isNew(hit: 0)
        var filled: [Double] = []
        for attack in attacks where filler.isMissed(attack: attack.time, strength: attack.strength, written: written) { filled.append(attack.time) }
        return filled
    }

    @Test func aStickNoiseInSlowPlayingIsNotAStroke() {
        #expect(filled([(0.5, 0.03)], written: 1).isEmpty, "halfway through a long rest")
        #expect(filled([(0.125, 0.03)], written: 0.25).isEmpty, "halfway between eighths at 120")
        #expect(filled([(0.5, 0.03)], written: 0.1).isEmpty, "long after a fast passage has stopped")
        #expect(filled([(0.05, 0.09)], written: 0.1).isEmpty, "too soon to be the next one")
        #expect(filled([(0.1, 0.09), (0.2, 0.08)], written: 0.1) == [0.1, 0.2], "a roll is still filled in")
        var fresh = RollFiller()
        let first = fresh.isMissed(attack: 3, strength: 0.03, written: 0.1)
        #expect(!first, "nothing has been played yet")
    }

    @Test func onlyPlainStrokesOnOneDrumAreFilledIn() throws {
        #expect(try #require(Score.pattern(named: "Single stroke roll", notes: "")).isPlainRoll)
        for name in ["Single drag tap", "Flam", "Flam drag"] {
            #expect(!(try #require(Score.pattern(named: name, notes: "")).isPlainRoll), "\(name)")
        }
        #expect(!(try #require(RhythmPattern(kit: ["h x-x-", "s --o-", "k o---"], stepsPerBeat: 2)).isPlainRoll))
        #expect(try #require(RhythmPattern(typed: ">R L R R >L R L L")).shortestGap == 0.25)
    }

    @Test func aQuietPassageAfterALoudAccentIsHeard() {
        var grouper = StrokeGrouper()
        var heard = 0
        for (index, strength) in ([0.5] + Array(repeating: 0.02, count: 20) as [Float]).enumerated()
        where grouper.add(time: Double(index) * 0.5, strength: strength) != nil { heard += 1 }
        // The first few pass for the room, until the ear has settled.
        #expect(heard >= 14, "\(heard)")
    }

    @Test func soundsReportedOutOfOrderDoNotReopenTheExerciseBefore() {
        #expect(Listener.move(to: 0, from: nil, sameSchedule: false) == .enter)
        #expect(Listener.move(to: 2, from: 1, sameSchedule: true) == .enter)
        #expect(Listener.move(to: 1, from: 2, sameSchedule: true) == .over, "and it is not heard as part of the new one")
        #expect(Listener.move(to: 1, from: 2, sameSchedule: false) == .enter, "the drummer went back")
        #expect(Listener.move(to: 2, from: 2, sameSchedule: false) == .stay)
    }

    @Test func aRollEndingOnALongNoteIsFilledInOnlyWhileItRolls() throws {
        let roll = try #require(Score.pattern(named: "Nine stroke roll", notes: "")), beat = 0.5
        #expect(roll.gap(before: 1) == 0.125 && roll.gap(before: 0) == 1 && roll.shortestGap == 0.125)
        var filler = RollFiller(), next = 0
        var heard: [Double] = []
        let anchor = TimingHit(beat: 0, msPerBeat: beat * 1000, hostSeconds: 0)
        func hit(_ time: Double) {
            heard.append(time)
            _ = roll.offset(of: TimingHit(beat: 0, msPerBeat: beat * 1000, hostSeconds: time), from: anchor, reliable: true, next: &next)
        }
        // The main detector hears the first stroke of each time round and nothing else.
        for round in 0..<2 {
            let start = Double(round) * roll.length * beat
            _ = filler.isMissed(attack: start, strength: 0.1, written: roll.gap(before: next) * beat)
            if filler.isNew(hit: start) { hit(start) }
            // Eight more strokes, then a stick noise 150 ms into the long note.
            for (time, strength) in (1...8).map({ (start + Double($0) * 0.0625, Float(0.1)) }) + [(start + 0.65, 0.03)] {
                if filler.isMissed(attack: time, strength: strength, written: roll.gap(before: next) * beat) { hit(time) }
            }
        }
        #expect(heard.count == 18, "\(heard)")
    }

    /// The ones below are what real recordings of flam rudiments got wrong.
    @Test func aFaintSoundJustBeforeAStrokeIsPartOfIt() {
        let hits = (0..<16).map { 0.2 + Double($0) * 0.4 }
        let heard = strokes(in: audio(hits.flatMap { hit -> [(time: Double, level: Float)] in [(hit - 0.010, 0.05), (hit, 0.6)] }, seconds: 7))
        #expect(heard.count == 16 && heard.allSatisfy { $0.graceMs == nil })
        #expect(zip(heard, hits).allSatisfy { abs($0.time - $1) < 0.004 }, "timed where it is loud")
    }

    @Test func aGraceNoteAsLoudAsTheMainNoteIsHeardAndNamed() throws {
        let hits = (0..<16).map { 0.2 + Double($0) * 0.5 }
        let heard = strokes(in: audio(hits.flatMap { hit -> [(time: Double, level: Float)] in [(hit - 0.045, 0.6), (hit, 0.55)] }, seconds: 8.5))
        let reading = try #require(FlamReading.read(heard.enumerated().map { (stroke: $1, hand: $0.isMultiple(of: 2) ? Hand.right : .left) }))
        #expect(heard.count == 16 && reading.open == 16)
        #expect(reading.summary.contains("Keep that stick lower"))
    }

    /// Closer than 30 ms, two sounds as loud as each other can be one stroke and its ring.
    @Test(arguments: [(0.025, false), (0.035, true)]) func equallyLoudSoundsAreAFlamOnlyWhenWellApart(gap: Double, isFlam: Bool) {
        var grouper = StrokeGrouper()
        _ = grouper.add(time: 1, strength: 0.1)
        _ = grouper.add(time: 1 + gap, strength: 0.1)
        #expect((grouper.flush()?.graceMs != nil) == isFlam)
    }

    @Test func aSlowWideFlamIsOneStroke() {
        let hits = (0..<12).map { 0.3 + Double($0) * 0.7 }
        let heard = strokes(in: audio(hits.flatMap { hit -> [(time: Double, level: Float)] in [(hit - 0.090, 0.12), (hit, 0.6)] }, seconds: 9))
        #expect(heard.count == 12 && heard.allSatisfy { abs(($0.graceMs ?? 0) - 90) < 4 })
    }

    @Test func theRoomIsNotAStroke() {
        var grouper = StrokeGrouper()
        var heard: [Stroke] = []
        // A stroke every half second, a rustle between them and one right before each.
        for beat in 0..<8 {
            let time = Double(beat) * 0.5
            for (at, strength) in [(time - 0.06, 0.003), (time, 0.1), (time + 0.25, 0.004)] as [(Double, Float)] {
                if let stroke = grouper.add(time: at, strength: strength) { heard.append(stroke) }
            }
        }
        if let last = grouper.flush() { heard.append(last) }
        let played = heard.filter { $0.time >= 0 }
        #expect(played.count == 8 && played.allSatisfy { $0.graceMs == nil }, "\(played)")
    }

    private func reading(_ gaps: [Double?], level: Double = 0.4) -> FlamReading {
        FlamReading.read(gaps.enumerated().map { (Stroke(time: Double($0), graceMs: $1, graceLevel: $1 == nil ? nil : level), $0.isMultiple(of: 2) ? .right : .left) })!
    }

    @Test func consistencyIsJudgedNotWidth() {
        #expect(reading(Array(repeating: 20, count: 12)).isEven && reading(Array(repeating: 40, count: 12)).isEven)
        #expect(!reading([10, 40, 22, 48, 15, 36, 12, 44, 28, 50]).isEven)
        let hands = reading((0..<12).map { $0.isMultiple(of: 2) ? 20 : 34 })
        #expect(hands.handsDiffer && !hands.isEven && hands.summary.contains("left hand"))
        #expect(!reading(Array(repeating: nil, count: 12)).isReadable)
        #expect(reading(Array(repeating: nil, count: 12)).summary.contains("one stroke"))
        #expect(reading([20, 20]).summary.contains("few more"))
    }

    @Test func unevenFlamsHoldTheTempo() throws {
        let pattern = try #require(Rudiments.pattern(named: "Flam tap"))
        func takes(_ flams: FlamReading) -> [Take] {
            (1...Coach.tightTakesToRaise).map { day in
                let notes = NoteTiming(notes: pattern.notes.map { NoteResult(note: $0.id, hits: 20, offsetMs: 0) }, rightMs: 0, leftMs: 0, cycles: 20, flams: flams)
                return Take(start: date(day), bpm: 80, score: 92, offsetMs: 0, notes: notes)
            }
        }
        #expect(Coach.advice(takes(reading(Array(repeating: 25, count: 12))), target: 100, pattern: pattern)?.move == .raise)
        #expect(Coach.advice(takes(reading([10, 40, 22, 48, 15, 36, 12, 44, 28, 50])), target: 100, pattern: pattern)?.move == .hold)
    }

    @Test func aReadingSurvivesTheJournalAndOldOnesStillOpen() throws {
        let entry = PracticeEntry(exercise: nil, name: "Flam", category: .rudiments)
        entry.noteTiming = NoteTiming(notes: [], rightMs: 1, leftMs: 2, cycles: 8, flams: reading(Array(repeating: 25, count: 12)))
        #expect(entry.noteTiming?.flams?.gapMs == 25)
        let old = Data(#"{"notes":[],"rightMs":1,"leftMs":2,"cycles":8}"#.utf8)
        #expect(try JSONDecoder().decode(NoteTiming.self, from: old).flams == nil)
    }
}

// MARK: Playing it

@MainActor
struct GuidedSessionTests {
    /// Runs the audio clock by hand: no speaker, no waiting.
    private final class Stage {
        let engine = AVAudioEngine()
        let metronome: Metronome
        let output: AVAudioPCMBuffer
        let guide: GuidedSession
        let container = AppContainer.inMemory()
        var context: ModelContext { container.mainContext }
        let memory = CoachMemory(defaults: scratch())
        let listener = Listener(simulated: false, defaults: scratch())
        var heard: [Float] = []
        var keeps = false

        init(speaks: Bool = false) throws {
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            output = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
            metronome = Metronome(defaults: scratch(), engine: engine)
            // A word is half a second of a steady level, to be found again in the output.
            guide = GuidedSession(voice: VoiceBooth { _ in VoiceClip(samples: Array(repeating: 0.8, count: 11025), sampleRate: 22050) }, defaults: scratch())
            guide.speaks = speaks
            guide.listens = false
        }

        func start(_ blocks: [PlanBlock]) async throws {
            let plan = SessionPlan(angle: .balance, blocks: blocks, why: "", alternatives: [])
            await guide.start(plan, context: context, metronome: metronome, listener: listener, memory: memory)?.value
            try #require(guide.phase == .playing)
        }

        func play(_ seconds: Double) throws {
            var left = Int(seconds * 44100)
            while left > 0, metronome.isPlaying {
                let count = min(left, 4096)
                try #require(try engine.renderOffline(AVAudioFrameCount(count), to: output) == .success)
                if keeps { heard += UnsafeBufferPointer(start: output.floatChannelData![0], count: count) }
                left -= count
                metronome.topUpProgram()
                guide.follow()
            }
        }

        var entries: [PracticeEntry] { ((try? context.fetch(FetchDescriptor<PracticeEntry>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []) }

        /// As if the exercise had been going for this long by the wall clock.
        func age(_ entry: PracticeEntry, _ seconds: Double) { entry.accumulated += seconds }
    }

    private func block(_ name: String, _ bpm: Int, bars: Int = 4, role: PlanBlock.Role = .focus, category: ExerciseCategory = .rudiments, clicks: Subdivision = .quarter) -> PlanBlock {
        PlanBlock(name: name, category: category, role: role, bpm: bpm, bars: bars, clicks: clicks, reason: "")
    }

    @Test func theClickNeverStopsAndEveryChangeIsOnABarLine() async throws {
        let stage = try Stage()
        stage.keeps = true
        // Same tempo runs straight on; a new tempo gets a bar of count-in at the new one.
        try await stage.start([block("Flam", 120, bars: 2), block("Drag", 120, bars: 2), block("Flam tap", 150, bars: 2)])
        try stage.play(2 + 4 + 4 + 1.6 + 3.2 + 0.4)
        var expected: [Double] = (0..<20).map { Double($0) * 0.5 }
        expected += (0..<12).map { 10 + Double($0) * 0.4 }
        expected.append(14.8)
        var found: [Double] = []
        for (index, sample) in stage.heard.enumerated() where abs(sample) > 0.05 {
            let time = Double(index) / 44100
            if time - (found.last ?? -1) > 0.2 { found.append(time) }
        }
        #expect(found.count == expected.count, "\(found)")
        // Every click starts the same way, so they are this far apart to the sample or two.
        for (a, b) in zip(found, expected) { #expect(abs(a - found[0] - b) < 0.0005, "\(a) should be \(b)") }
    }

    @Test func theVoiceCountsOnTheBeatWithoutStoppingTheClick() async throws {
        let stage = try Stage(speaks: true)
        stage.keeps = true
        await stage.guide.voice.prepare(VoiceBooth.counts + ["Drag, 120", "Flam, 120", GuidedSession.ending])
        try await stage.start([block("Flam", 120, bars: 4), block("Drag", 120, bars: 4)])
        try stage.play(20)
        /// The voice in the tests is a level of 0.8 for half a second.
        func isSpoken(_ time: Double) -> Bool { stage.heard[Int(time * 44100)...].prefix(400).allSatisfy { $0 > 0.4 } }
        // Name over the first bar, count over the second, then play.
        #expect(isSpoken(0.3) && !isSpoken(1.3) && isSpoken(2.3) && isSpoken(3.3) && !isSpoken(4.3))
        // The next name comes two bars before its exercise and the count right before it.
        #expect(!isSpoken(6.3) && isSpoken(8.3) && !isSpoken(9.3) && isSpoken(10.3) && isSpoken(11.3) && !isSpoken(12.3))
    }

    @Test func eachExerciseIsLoggedOnItsOwn() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120), block("Shuffle", 130, category: .grooves), block("Flam", 120, role: .again)])
        #expect(stage.entries.map(\.exerciseName) == ["Flam"])
        try stage.play(2 + 8 + 1)
        #expect(stage.entries.map(\.exerciseName) == ["Flam", "Shuffle"])
        try stage.play(1 + 8 + 2)
        #expect(stage.guide.index == 2)
        let entries = stage.entries
        #expect(entries.map(\.bpm) == [120, 130, 120] && entries.map(\.isFinished) == [true, true, false])
        #expect(entries.allSatisfy { $0.plannedSeconds != nil } && Set(entries.compactMap(\.session?.id)).count == 1)
        #expect(entries[1].exercise?.targetBPM == 140, "one that was not in the library is added with its target")
        #expect(entries[0].exercise === entries[2].exercise)

        for entry in entries { stage.age(entry, 20) }
        try stage.play(12)
        #expect(stage.guide.phase == .finished && !stage.metronome.isPlaying)
        #expect(stage.guide.summary?.lines.map(\.name) == ["Flam", "Shuffle", "Flam"])
        #expect(PracticeStore.activeSession(in: stage.context) == nil)
        #expect(stage.memory.traces.count == 1)
        stage.guide.close()
        #expect(stage.guide.phase == .idle)
    }

    @Test func pauseGoesBackToTheStartOfTheRoundAndKeepsOneEntry() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 120)])
        try stage.play(2 + 7)
        stage.guide.pause()
        #expect(stage.guide.phase == .paused && !stage.metronome.isPlaying)
        #expect(stage.entries.last?.isRunning == false)
        let left = stage.guide.remaining().block
        #expect(abs(left - 10) < 0.1, "three bars of eight were played, not \(left) s")
        await stage.guide.resume()
        try stage.play(0.2)
        #expect(stage.metronome.programPosition()?.bar.isCountIn == true, "counted in again")
        try stage.play(2)
        #expect(stage.metronome.programPosition()?.bar.bar == 3)
        #expect(stage.entries.count == 1 && stage.entries[0].isRunning)
    }

    @Test func somethingElseStoppingTheClickPauses() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8)])
        try stage.play(7)
        stage.metronome.stop()
        stage.guide.follow()
        #expect(stage.guide.phase == .paused)
        await stage.guide.resume()
        try stage.play(2.2)
        #expect(stage.metronome.programPosition()?.bar.bar == 2, "and it picks up where it was")
    }

    @Test func skipStayAndTempoTakeEffectAtOnce() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 100, bars: 8), block("Flam", 120, bars: 8, role: .again)])
        try stage.play(3)
        stage.guide.changeTempo(by: 4)
        #expect(stage.guide.blocks.map(\.bpm) == [124, 100, 124] && stage.entries[0].bpm == 124)
        try stage.play(0.1)
        #expect(stage.metronome.programPosition()?.bar.bpm == 124)
        stage.guide.skip()
        #expect(stage.guide.index == 1)
        try stage.play(0.1)
        #expect(stage.metronome.programPosition()?.bar.bpm == 100)
        let bars = stage.guide.blocks[1].bars
        stage.guide.stay()
        #expect(stage.guide.blocks[1].bars == bars + 24)
        #expect(stage.guide.index == 1)

        // Asked for in the last bar, when the way out is queued already.
        stage.guide.skip()
        try stage.play(2 + 14)
        stage.guide.stay()
        try stage.play(4)
        #expect(stage.guide.phase == .playing && stage.guide.index == 2)
    }

    @Test func roundTwoAnswersRoundOne() async throws {
        func second(score: Int, ceiling: Int?) async throws -> PlanBlock {
            let stage = try Stage()
            var again = block("Flam", 100, bars: 8, role: .again)
            again.ceiling = ceiling
            try await stage.start([block("Flam", 100, bars: 4), block("Drag", 100, bars: 4), again])
            stage.guide.keep(TimingResult(hits: 60, bpm: 100, grid: 1, offsetMs: 0, spreadMs: 5, score: score), notes: nil, offsetIsReliable: true, forBlock: 0)
            try stage.play(20)
            return stage.guide.blocks[2]
        }
        let up = try await second(score: Coach.tightScore + 2, ceiling: 140)
        #expect(up.bpm == 100 + Coach.raiseStep && up.previousBPM == 100 && up.reason.contains("tight"))
        let score95_nil = try await second(score: 95, ceiling: nil)
        #expect(score95_nil.bpm == 100, "it went up today already")
        let score95_102 = try await second(score: 95, ceiling: 102)
        #expect(score95_102.bpm == 102)
        let score40_140 = try await second(score: 40, ceiling: 140)
        #expect(score40_140.bpm == 100 - Coach.lowerStep)
        let score70_140 = try await second(score: 70, ceiling: 140)
        #expect(score70_140.bpm == 100)
    }

    @Test func aSessionOfYourOwnTimeHasNoClickAndNoTempo() async throws {
        let stage = try Stage()
        stage.keeps = true
        var free = block("Song", 100, bars: 4, category: .repertoire)
        free.isFree = true
        try await stage.start([free])
        try stage.play(9)
        #expect(stage.entries[0].bpm == nil)
        #expect(stage.heard[0..<44100].contains { abs($0) > 0.05 }, "it is counted in")
        #expect(!stage.heard[(3 * 44100)..<(8 * 44100)].contains { abs($0) > 0.01 })
    }

    @Test func anEarlyFirstNoteDoesNotTurnTheRhythmRound() throws {
        let pattern = try #require(Score.pattern(named: "Groove and fill", notes: ""))
        #expect(pattern.length == 8)
        let ms = 600.0
        // One bar of count-in from zero, then the exercise.
        func position(_ seconds: Double) -> (bar: ProgramBar, beat: Double)? {
            let beats = seconds * 1000 / ms
            let bar = Int((beats / 4).rounded(.down)) - 1
            return (ProgramBar(block: 0, bar: max(0, bar), bpm: 100, accents: Array(repeating: .normal, count: 4), isCountIn: bar < 0),
                    beats - Double(bar + 1) * 4)
        }
        for early in [-8.0, 0, 8] {
            var next = 0
            var anchor: TimingHit?
            for round in 0..<2 {
                for note in pattern.notes {
                    let beat = Double(round) * pattern.length + note.start
                    let hit = TimingHit(beat: beat.truncatingRemainder(dividingBy: 4) + early / ms, msPerBeat: ms, hostSeconds: ((beat + 4) * ms + early) / 1000)
                    if anchor == nil { anchor = Listener.programAnchor(for: hit, position: position) }
                    let offset = pattern.offset(of: hit, from: try #require(anchor), reliable: true, next: &next)
                    #expect(abs(try #require(offset) - early) < 0.01, "beat \(beat), \(early) ms")
                }
            }
        }
    }

    @Test func testsMakeNoSound() {
        let engine = AVAudioEngine()
        #expect(Demo.isSilent)
        guard Demo.isSilent else { return }
        let metronome = Metronome(defaults: scratch(), engine: engine)
        metronome.start()
        #expect(engine.mainMixerNode.outputVolume == 0)
        metronome.stop()
    }

    @Test func theCountInIsNotTimePlayed() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 100)])
        let entry = stage.entries[0]
        #expect(entry.plannedSeconds == 16 && !entry.isRunning)
        try stage.play(1)
        let session = try #require(entry.session)
        PracticeStore.catchUpRoutine(session, context: stage.context, now: .now.addingTimeInterval(3600))
        #expect(!entry.isFinished && entry.accumulated == 0, "closed during the count-in, nothing was played")
        try stage.play(1.2)
        #expect(entry.isRunning)
    }

    @Test func goingOnAfterAPauseLosesNoTime() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 100)])
        let entry = stage.entries[0]
        try stage.play(2 + 6.2)
        for _ in 0..<3 {
            stage.guide.pause()
            entry.accumulated = 6
            await stage.guide.resume()
            #expect(abs((entry.plannedSeconds ?? 0) - 16) < 0.01, "three bars played and five to go")
            try stage.play(2.2)
        }
    }

    @Test func aBarPlayedAgainMovesTheEnd() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 100)])
        let entry = stage.entries[0]
        try stage.play(2 + 7)
        // Three and a half bars, then the click starts over on its fourth.
        entry.resumedAt = nil
        entry.accumulated = 7
        PracticeStore.resume(entry)
        stage.metronome.restartForPlaybackOnly()
        #expect(entry.isRunning && abs((entry.plannedSeconds ?? 0) - 17) < 0.6)
        try stage.play(0.1)
        #expect(stage.metronome.programPosition()?.bar.bar == 3)
    }

    @Test func theLastBeatPlayedAgainIsStillTheEnd() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 4)])
        stage.age(stage.entries[0], 20)
        try stage.play(2 + 8 + 0.3)
        #expect(stage.guide.phase == .playing && stage.metronome.programPosition()?.bar.bar == 4, "on the last beat")
        stage.metronome.restartForPlaybackOnly()
        try stage.play(2.5)
        #expect(stage.guide.phase == .finished)
    }

    @Test func aSlowerTempoMovesTheEnd() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8), block("Drag", 100)])
        try stage.play(2 + 8.2)
        let entry = stage.entries[0]
        // Four bars at 120 on the clock.
        entry.resumedAt = nil
        entry.accumulated = 8
        PracticeStore.resume(entry)
        stage.guide.changeTempo(by: -60)
        #expect(abs((entry.plannedSeconds ?? 0) - 24) < 0.6, "eight seconds played and four bars at 60 to go")
        try stage.play(8 + 9)
        stage.guide.pause()
        #expect(!entry.isFinished)
        await stage.guide.resume()
        #expect(stage.entries.count == 1)
    }

    @Test func anotherDeviceTakingOverStopsThisOne() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120), block("Drag", 120)])
        try stage.play(3)
        let session = try #require(stage.entries[0].session)
        let other = UUID()
        session.routineRunnerID = other
        try stage.play(12)
        #expect(stage.guide.phase == .idle && !stage.metronome.isPlaying)
        #expect(stage.entries.count == 1 && !stage.entries[0].isFinished && session.routineRunnerID == other)

        // It took over and had finished the exercise before this one heard of it.
        let late = try Stage()
        try await late.start([block("Flam", 120), block("Drag", 120)])
        try late.play(3)
        let entry = late.entries[0]
        PracticeStore.finish(entry)
        entry.session?.routineRunnerID = other
        try late.play(12)
        #expect(late.guide.phase == .idle && late.entries.count == 1 && entry.session?.routineRunnerID == other)

        let ended = try Stage()
        try await ended.start([block("Flam", 120), block("Drag", 120)])
        try ended.play(3)
        ended.entries[0].session?.endedAt = .now
        try ended.play(12)
        #expect(ended.guide.phase == .idle && ended.entries.count == 1)
    }

    @Test func anotherExerciseEndsTheGuidingAndKeepsWhatWasPlayed() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120), block("Drag", 120)])
        try stage.play(5)
        let session = try #require(stage.entries[0].session)
        stage.guide.leave()
        #expect(stage.guide.phase == .idle && !stage.metronome.isPlaying && session.endedAt == nil)
        let song = Exercise(name: "Song", category: .repertoire)
        stage.context.insert(song)
        PracticeStore.startEntry(for: song, in: session, context: stage.context)
        stage.guide.follow()
        #expect(stage.entries.map(\.exerciseName) == ["Flam", "Song"] && stage.entries.map(\.isFinished) == [true, false])
    }

    @Test func turningListeningOffClosesTheMicrophoneAtOnce() async throws {
        let stage = try Stage()
        let plan = SessionPlan(angle: .balance, blocks: [block("Flam", 120)], why: "", alternatives: [])
        stage.guide.listens = true
        let simulated = Listener(simulated: true, defaults: scratch())
        let starting = stage.guide.start(plan, context: stage.context, metronome: stage.metronome, listener: simulated, memory: stage.memory)
        await starting?.value
        #expect(stage.guide.phase == .playing && simulated.isListening)
        stage.guide.listens = false
        #expect(!simulated.isListening && stage.metronome.isPlaying, "the microphone closes and the click goes on")
        stage.metronome.stop()
        stage.guide.follow()
        #expect(stage.guide.phase == .paused)
    }

    @Test func turningListeningOffWhileTheMicrophoneStartsKeepsItClosed() async throws {
        let stage = try Stage()
        stage.guide.listens = true
        let (asked, ask) = AsyncStream<Void>.makeStream(), (answered, answer) = AsyncStream<Void>.makeStream()
        let listener = Listener(simulated: false, defaults: scratch()) {
            ask.finish()
            for await _ in answered {}
            return true
        }
        let plan = SessionPlan(angle: .balance, blocks: [block("Flam", 120)], why: "", alternatives: [])
        let starting = stage.guide.start(plan, context: stage.context, metronome: stage.metronome, listener: listener, memory: stage.memory)
        for await _ in asked {}
        #expect(stage.guide.phase == .starting)
        stage.guide.listens = false
        answer.finish()
        await starting?.value
        #expect(!listener.isListening && listener.problem == nil, "it never got as far as looking for headphones")
        #expect(stage.guide.phase == .playing && stage.metronome.isPlaying)
    }

    @Test func nothingPlayedLeavesNothingBehind() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120)])
        try stage.play(1)
        // However long that took on a busy computer.
        stage.age(stage.entries[0], -600)
        stage.guide.finish()
        #expect(stage.guide.phase == .idle && stage.guide.summary == nil)
        #expect(try stage.context.fetchCount(FetchDescriptor<PracticeSession>()) == 0)
        #expect(stage.metronome.bpm == 100 && !stage.metronome.isProgrammed, "the click is the drummer’s own again")
    }

    @Test func anAppClosedMidSessionEndsTheExerciseWhereItWouldHave() async throws {
        let stage = try Stage()
        try await stage.start([block("Flam", 120, bars: 8)])
        let entry = stage.entries[0], session = try #require(entry.session)
        let planned = try #require(entry.plannedSeconds)
        try stage.play(2.2)
        // Opened again an hour later: nothing was following any more.
        PracticeStore.catchUpRoutine(session, context: stage.context, now: .now.addingTimeInterval(3600))
        #expect(entry.isFinished && abs(entry.accumulated - planned) < 0.5)
    }
}
