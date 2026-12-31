import AVFoundation
import Foundation
import Observation
import SwiftData

/// Plays a planned session as one piece: the click never stops, a voice names what comes
/// next and counts it in, and each exercise is logged as its own entry with its own take.
@Observable
final class GuidedSession: ClickProgram, TakeKeeper {
    enum Phase: Equatable {
        case idle, starting, playing, paused, finished
    }

    struct Result: Equatable {
        var timing: TimingResult?
        var notes: NoteTiming?
        var offsetIsReliable = true
    }

    private(set) var phase = Phase.idle
    private(set) var blocks: [PlanBlock] = []
    /// The exercise sounding now.
    private(set) var index = 0
    private(set) var results: [Int: Result] = [:]
    private(set) var summary: SessionSummary?
    /// Asked once the session is over, if anything needs asking.
    private(set) var question: CoachQuestion?
    /// The sound could not be started.
    private(set) var failed = false

    var speaks: Bool {
        didSet { defaults.set(speaks, forKey: "guide.speaks") }
    }
    var listens: Bool {
        didSet {
            defaults.set(listens, forKey: "guide.listens")
            if listens != oldValue { followListens() }
        }
    }

    var isActive: Bool { phase != .idle }
    var current: PlanBlock? { blocks.indices.contains(index) ? blocks[index] : nil }
    var next: PlanBlock? { blocks.indices.contains(index + 1) ? blocks[index + 1] : nil }

    @ObservationIgnored let voice: VoiceBooth
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var angle = SessionPlan.Angle.balance
    @ObservationIgnored private weak var metronome: Metronome?
    @ObservationIgnored private weak var listener: Listener?
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var memory: CoachMemory?
    @ObservationIgnored private var exercises: [String: Exercise] = [:]
    @ObservationIgnored private var session: PracticeSession?
    /// The log entries of each block. A block taken up again after a pause keeps its own.
    @ObservationIgnored private var entries: [Int: PracticeEntry] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var voiceTask: Task<Void, Never>?
    /// How much later than scheduled the click is heard, in seconds.
    @ObservationIgnored private var soundDelay = 0.0
    @ObservationIgnored private var plannedSeconds = 0.0
    @ObservationIgnored private var skipped: [String] = []

    /// The next bar to hand to the click.
    @ObservationIgnored private var cursor = (block: 0, bar: 0)
    /// Count-in bars left before `cursor` is played, and how many there were.
    @ObservationIgnored private var countIn = (left: 0, of: 0)
    @ObservationIgnored private var hasEnded = false
    /// The bar last heard. If something else stops the click, this is where to pick up.
    @ObservationIgnored private var heard: ProgramBar?
    /// The exercise is being counted in, which is not time spent playing it: its clock
    /// stands still, in the journal too, so an app closed now has logged nothing.
    @ObservationIgnored private var isCountingIn = false
    /// One for each time the click is started, so what waited for an earlier one can tell.
    @ObservationIgnored private var run = 0

    init(voice: VoiceBooth = VoiceBooth(), defaults: UserDefaults = .standard) {
        self.voice = voice
        self.defaults = defaults
        speaks = defaults.object(forKey: "guide.speaks") as? Bool ?? true
        listens = defaults.object(forKey: "guide.listens") as? Bool ?? true
    }

    // MARK: Start

    /// Gets the first words ready while the plan is on screen, so starting is immediate.
    func warmUp(_ plan: SessionPlan) {
        guard phase == .idle, speaks else { return }
        let lines = VoiceBooth.counts.prefix(4) + plan.blocks.prefix(3).map(Self.announcement)
        voiceTask?.cancel()
        voiceTask = Task { [voice] in await voice.prepare(Array(lines)) }
    }

    /// Takes over the screen at once; the returned task ends when the click is running.
    @discardableResult
    func start(
        _ plan: SessionPlan, context: ModelContext, metronome: Metronome, listener: Listener, memory: CoachMemory
    ) -> Task<Void, Never>? {
        guard phase == .idle || phase == .finished, !plan.blocks.isEmpty, PracticeStore.activeSession(in: context) == nil else { return nil }
        phase = .starting
        failed = false
        summary = nil
        question = nil
        results = [:]
        entries = [:]
        skipped = []
        blocks = plan.blocks
        angle = plan.angle
        plannedSeconds = plan.seconds
        index = 0
        self.context = context
        self.metronome = metronome
        self.listener = listener
        self.memory = memory
        resolveExercises(in: context)
        prepareVoice()
        return Task { await begin() }
    }

    private func begin() async {
        let run = run
        // The first name and its count are worth a moment's wait. More is not.
        if speaks {
            let first = [Self.announcement(blocks[0])] + VoiceBooth.counts.prefix(blocks[0].beats)
            for _ in 0..<16 where first.contains(where: { voice.clip($0) == nil }) {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        guard phase == .starting, run == self.run else { return }
        await play(from: (0, 0))
    }

    /// Exercises by name. One the library lacks is added now that it is being played.
    private func resolveExercises(in context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        exercises = Dictionary(all.map { (Repertoire.key($0.name), $0) }) { first, second in first.isArchived ? second : first }
        for block in blocks where exercises[Repertoire.key(block.name)] == nil {
            let made = Repertoire.known(block.name)?.made() ?? Exercise(name: block.name, category: block.category)
            context.insert(made)
            exercises[Repertoire.key(block.name)] = made
        }
    }

    private func prepareVoice() {
        voiceTask?.cancel()
        guard speaks else { return }
        let beats = blocks.map(\.beats).max() ?? 4
        let first = blocks.dropFirst(index).first.map { [Self.announcement($0)] } ?? []
        let lines = first + VoiceBooth.counts.prefix(beats) + blocks.dropFirst(index + 1).map(Self.announcement) + [Self.ending]
        voiceTask = Task { [voice] in await voice.prepare(lines) }
    }

    private func play(from place: (block: Int, bar: Int)) async {
        guard let metronome, let listener, blocks.indices.contains(place.block) else { return }
        run += 1
        let run = run
        hasEnded = false
        heard = nil
        moveCursor(to: place, countingIn: true)
        metronome.startProgram(self)
        if listens, Listener.isAvailable {
            await listener.start(with: metronome, keeper: self)
            guard phase == .starting, run == self.run else { return }
            if !metronome.isProgrammed {
                // A microphone that will not start is no reason not to play. Anything else
                // that stopped the click while waiting, such as a call, is a pause.
                guard listener.problem == .noMicrophone else { return park(at: place) }
                moveCursor(to: place, countingIn: true)
                metronome.startProgram(self)
            }
        }
        // On the speaker, or without a microphone, the session plays all the same.
        if !metronome.isPlaying { metronome.start() }
        guard metronome.isPlaying, metronome.isProgrammed else {
            failed = true
            return park(at: place)
        }
        failed = false
        phase = .playing
        soundDelay = listener.heardDelay
        enter(place.block, at: place.bar, countingIn: true)
        guard phase == .playing else { return }
        // Listening was switched while the microphone was starting.
        if listens != listener.isListening, listener.problem == nil { followListens() }
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self, !Task.isCancelled, self.phase == .playing else { return }
                self.follow()
            }
        }
    }

    private func park(at place: (block: Int, bar: Int)) {
        metronome?.stop()
        phase = .paused
        cursor = place
    }

    /// Listening was turned on or off. Off means now: the microphone closes, or does not
    /// open if it was about to.
    private func followListens() {
        guard phase == .playing || phase == .starting, let metronome, let listener else { return }
        if !listens { return listener.stop() }
        guard phase == .playing, Listener.isAvailable else { return }
        let run = run
        Task {
            await listener.start(with: metronome, keeper: self)
            guard phase == .playing, run == self.run else { return }
            if !listens { return listener.stop() }
            soundDelay = listener.heardDelay
        }
    }

    /// False once another device has taken the session over, ended it or deleted it. From
    /// then on nothing here may write to it. Whether that device is playing just now does not
    /// matter: it may have finished the exercise before we heard of it.
    private var ownsSession: Bool {
        guard let session else { return true }
        return session.modelContext != nil && !session.isDeleted && session.endedAt == nil && session.routineRunnerID == PracticeStore.runnerID
    }

    /// Keeps the page and the log with the sound.
    func follow() {
        guard let metronome else { return }
        guard ownsSession else { return leave() }
        if !metronome.isPlaying { return pause() }
        if metronome.isProgramOver { return finish() }
        guard let bar = metronome.programPosition()?.bar else { return }
        heard = bar
        if bar.block != index { enter(bar.block, at: bar.bar, countingIn: bar.isCountIn) }
        if isCountingIn, !bar.isCountIn { startClock() }
    }

    /// The clock of the exercise starts at its first bar.
    private func startClock() {
        isCountingIn = false
        guard let entry = entries[index], ownsSession else { return }
        PracticeStore.resume(entry)
        context?.saveJournal()
    }

    /// Stops the clock of the exercise without closing it. It never holds more than its bars.
    private func holdClock() {
        guard let entry = entries[index], !entry.isFinished, ownsSession else { return }
        PracticeStore.pause(entry)
        if let planned = entry.plannedSeconds { entry.accumulated = min(entry.accumulated, planned) }
    }

    /// When the exercise ends if nothing else happens: what is played plus the bars left.
    private func setDeadline(from bar: Int) {
        guard let entry = entries[index], blocks.indices.contains(index) else { return }
        entry.plannedSeconds = entry.accumulated + Double(max(0, blocks[index].bars - bar)) * barSeconds(blocks[index])
    }

    /// The log moves to this block, to be played from this bar.
    private func enter(_ block: Int, at bar: Int, countingIn: Bool) {
        guard let context, blocks.indices.contains(block), let exercise = exercises[Repertoire.key(blocks[block].name)] else { return }
        guard ownsSession else { return leave() }
        if block != index { holdClock() }
        index = block
        isCountingIn = countingIn
        if session == nil {
            let new = PracticeSession()
            context.insert(new)
            new.routineRunnerID = PracticeStore.runnerID
            session = new
        }
        guard let session, session.modelContext != nil, !session.isDeleted else { return }
        if let own = entries[block], !own.isFinished {
            setDeadline(from: bar)
            if !countingIn { PracticeStore.resume(own) }
            context.saveJournal()
            return
        }
        entries[block] = PracticeStore.beginGuidedEntry(
            for: exercise, in: session, seconds: blocks[block].seconds, bpm: blocks[block].isFree ? nil : blocks[block].bpm,
            isRunning: !countingIn, context: context)
    }

    // MARK: What is heard now

    /// The bar and beat reaching the drummer's ears, or nil when nothing plays.
    func heardPosition() -> (bar: ProgramBar, beat: Double)? {
        guard phase == .playing, let metronome else { return nil }
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        return metronome.programPosition(atHostSeconds: now - soundDelay) ?? metronome.programPosition()
    }

    /// Beats into the exercise's rhythm, or nil while it is counted in.
    func patternBeat(length: Double) -> Double? {
        guard let position = heardPosition(), !position.bar.isCountIn, position.bar.block == index, length > 0 else { return nil }
        return (Double(position.bar.bar * position.bar.beats) + position.beat).truncatingRemainder(dividingBy: length)
    }

    /// Seconds left of the exercise, and of the whole session.
    func remaining() -> (block: Double, session: Double) {
        guard let current else { return (0, 0) }
        var done = 0.0
        if let position = heardPosition(), position.bar.block == index, !position.bar.isCountIn {
            done = Double(position.bar.bar * position.bar.beats) + position.beat
        } else if phase != .playing, cursor.block == index {
            done = Double(cursor.bar * current.beats)
        }
        let left = max(0, current.seconds - done * 60 / Double(current.bpm))
        return (left, left + blocks.dropFirst(index + 1).reduce(0) { $0 + $1.seconds })
    }

    // MARK: Control

    func pause() {
        guard phase == .playing, let metronome else { return }
        let bar = metronome.programPosition()?.bar ?? heard
        phase = .paused
        loop?.cancel()
        if let bar { cursor = (bar.block, bar.isCountIn ? bar.bar : wholeBar(bar.bar, in: bar.block)) } else { cursor = (index, 0) }
        metronome.stop()
        guard ownsSession else { return leave() }
        holdClock()
        context?.saveJournal()
    }

    func resume() async {
        guard phase == .paused else { return }
        guard ownsSession else { return leave() }
        phase = .starting
        await play(from: cursor)
    }

    /// On to the next exercise, counted in.
    func skip() {
        guard phase == .playing || phase == .paused else { return }
        guard ownsSession else { return leave() }
        let block = blocks[index]
        let played = entries[index]?.elapsed(at: .now) ?? 0
        if block.role != .warmup, played < block.seconds * 0.6 { skipped.append(Repertoire.key(block.name)) }
        guard blocks.indices.contains(index + 1) else { return finish() }
        if phase == .paused {
            cursor = (index + 1, 0)
            holdClock()
            index += 1
            return
        }
        moveCursor(to: (index + 1, 0), countingIn: true)
        metronome?.requeueProgram()
        enter(index + 1, at: 0, countingIn: true)
    }

    /// Another minute of this one.
    func stay() {
        guard phase == .playing, let position = metronome?.programPosition()?.bar, position.block == index else { return }
        guard ownsSession else { return leave() }
        let pattern = pattern(forBlock: index)
        let wasLeaving = cursor.block > index || cursor.bar > blocks[index].bars - 1 - nameBars(before: index + 1)
        let before = blocks[index].seconds
        blocks[index].bars += PlanBlock.bars(for: 60, bpm: blocks[index].bpm, beats: blocks[index].beats, patternBars: pattern?.bars ?? 4)
        if let planned = entries[index]?.plannedSeconds { entries[index]?.plannedSeconds = planned + blocks[index].seconds - before }
        context?.saveJournal()
        // The way out may be queued already. Then take a fresh run at it.
        if wasLeaving { restart(at: position.bar) }
    }

    /// Changes the tempo of this exercise, here and in its later rounds.
    func changeTempo(by delta: Int) {
        guard phase == .playing || phase == .paused, let block = current else { return }
        guard ownsSession else { return leave() }
        let bpm = Metronome.clamp(block.bpm + delta)
        guard bpm != block.bpm else { return }
        for later in blocks.indices where later >= index && blocks[later].name == block.name {
            blocks[later].bpm = bpm
            // The drummer has decided. The coach does not move it again today.
            blocks[later].ceiling = nil
        }
        entries[index]?.editableBPM = bpm
        context?.saveJournal()
        if phase == .playing { restart(at: metronome?.programPosition()?.bar.bar ?? 0) }
    }

    private func restart(at bar: Int) {
        let bar = wholeBar(bar, in: index)
        moveCursor(to: (index, bar), countingIn: true)
        metronome?.requeueProgram()
        // Counted in again, off the clock, and the bars left may take another time than before.
        holdClock()
        isCountingIn = true
        setDeadline(from: bar)
        context?.saveJournal()
    }

    /// The start of the round of the pattern this bar is in, so a restart begins on one.
    private func wholeBar(_ bar: Int, in block: Int) -> Int {
        let length = pattern(forBlock: block)?.bars ?? 1
        return max(0, bar / length * length)
    }

    func finish() {
        guard phase == .playing || phase == .paused else { return }
        loop?.cancel()
        voiceTask?.cancel()
        // Ends the take first, so its result reaches the entry.
        metronome?.stop()
        voiceTask = nil
        guard let session, let context, ownsSession else { return reset() }
        holdClock()
        let entries = session.sortedEntries
        let seconds = entries.reduce(0) { $0 + $1.elapsed(at: .now) }
        guard PracticeStore.finishSession(session, context: context) else { return reset() }
        let played = session.sortedEntries.map { $0.sample(at: .now) }
        let history = session.sortedEntries.compactMap(\.exercise).reduce(into: [UUID: Exercise]()) { $0[$1.id] = $1 }
            .values.flatMap { $0.entries ?? [] }.filter { $0.session?.id != session.id }.map { $0.sample(at: .now) }
        if let memory {
            memory.record(SessionTrace(date: .now, plannedSeconds: plannedSeconds, playedSeconds: seconds, skipped: skipped))
            question = Coach.question(
                played: played, history: history, traces: memory.traces, answers: memory.answers + memory.asked, now: .now, calendar: .current)
            // Shown is asked, answered or not.
            if let question { memory.recordAsked(question) }
        }
        summary = SessionSummary(session: session)
        self.session = nil
        phase = .finished
    }

    func answer(_ option: CoachQuestion.Option) {
        guard let question else { return }
        memory?.record(option, to: question)
    }

    /// Puts the summary away.
    func close() {
        guard phase == .finished else { return }
        reset()
    }

    /// Lets go of the session as it stands, for another exercise or another device to go on
    /// with. Nothing is closed and there is no summary.
    func leave() {
        guard isActive else { return }
        loop?.cancel()
        voiceTask?.cancel()
        // Ends the take first, so its result reaches the entry.
        if phase != .finished { metronome?.stop() }
        if ownsSession, phase != .finished {
            holdClock()
            context?.saveJournal()
        }
        reset()
    }

    private func reset() {
        run += 1
        isCountingIn = false
        phase = .idle
        session = nil
        entries = [:]
        exercises = [:]
        blocks = []
        results = [:]
        summary = nil
        question = nil
    }

    // MARK: The click's bars

    static let ending = "That's it."

    static func announcement(_ block: PlanBlock) -> String {
        switch block.role {
        case _ where block.isFree: block.name
        case .warmup: block.name
        case .focus, .close: "\(block.name), \(block.bpm)"
        case .again: "\(block.name) again, \(block.bpm)"
        }
    }

    /// Same click, same bar: the next exercise can start on the very next beat.
    private func isSeamless(into block: Int) -> Bool {
        guard blocks.indices.contains(block), block > 0 else { return false }
        let from = blocks[block - 1], to = blocks[block]
        return !from.isFree && !to.isFree && from.bpm == to.bpm && from.beats == to.beats && from.clicks == to.clicks
    }

    private func barSeconds(_ block: PlanBlock) -> Double { Double(block.beats) * 60 / Double(block.bpm) }

    /// Bars it takes to say a block's name at the tempo it is said over.
    private func nameBars(before block: Int) -> Int {
        guard speaks, blocks.indices.contains(block) else { return 0 }
        let over = isSeamless(into: block) ? blocks[block - 1] : blocks[block]
        let seconds = voice.clip(Self.announcement(blocks[block]))?.seconds ?? 1.6
        return max(1, Int((seconds / barSeconds(over)).rounded(.up)))
    }

    private func countInBars(for block: PlanBlock) -> Int {
        guard speaks else { return 1 }
        let seconds = voice.clip(Self.announcement(block))?.seconds ?? 1.6
        return max(1, Int((seconds / barSeconds(block)).rounded(.up))) + 1
    }

    private func moveCursor(to place: (block: Int, bar: Int), countingIn: Bool) {
        cursor = place
        let bars = countingIn && blocks.indices.contains(place.block) ? countInBars(for: blocks[place.block]) : 0
        countIn = (bars, bars)
    }

    func nextBar() -> ProgramBar? {
        guard blocks.indices.contains(cursor.block) else {
            guard !hasEnded, let last = blocks.last else { return nil }
            // One last beat to land on.
            hasEnded = true
            var bar = ProgramBar(
                block: blocks.count - 1, bar: last.bars, bpm: last.bpm,
                accents: [.accent] + Array(repeating: .mute, count: max(0, last.beats - 1)), isCountIn: true)
            if speaks, let clip = voice.clip(Self.ending) { bar.cues = [.init(beat: 1, clip: clip)] }
            return bar
        }
        let block = blocks[cursor.block]
        // Its own time from here: nothing but the count-in is heard.
        let isSilent = block.isFree && countIn.left == 0
        let accents = isSilent
            ? Array(repeating: BeatAccent.mute, count: block.beats)
            : [BeatAccent.accent] + Array(repeating: BeatAccent.normal, count: max(0, block.beats - 1))
        var bar = ProgramBar(
            block: cursor.block, bar: cursor.bar, bpm: block.bpm, accents: accents, subdivision: block.clicks, isCountIn: countIn.left > 0)
        if countIn.left > 0 {
            // Counted in on plain beats.
            bar.subdivision = .quarter
            if speaks {
                if countIn.left == countIn.of, countIn.of > 1, let clip = voice.clip(Self.announcement(block)) {
                    bar.cues = [.init(beat: 0, clip: clip)]
                }
                if countIn.left == 1 { bar.cues += counts(block) }
            }
            countIn.left -= 1
            return bar
        }
        if speaks, isSeamless(into: cursor.block + 1) {
            let left = block.bars - cursor.bar
            if left == 1 {
                bar.cues = counts(block)
            } else if left == 1 + nameBars(before: cursor.block + 1), let clip = voice.clip(Self.announcement(blocks[cursor.block + 1])) {
                bar.cues = [.init(beat: 0, clip: clip)]
            }
        }
        cursor.bar += 1
        if cursor.bar >= block.bars {
            let following = cursor.block + 1
            adapt(following)
            moveCursor(to: (following, 0), countingIn: !isSeamless(into: following))
        }
        return bar
    }

    func rewind(to bar: ProgramBar) {
        hasEnded = false
        // The last beat of all is not a bar of the exercise.
        guard blocks.indices.contains(bar.block), bar.bar < blocks[bar.block].bars else {
            cursor = (blocks.count, 0)
            countIn = (0, 0)
            return
        }
        cursor = (bar.block, bar.bar)
        countIn = bar.isCountIn ? (1, 2) : (0, 0)
        // The bar is played again from its start, so the exercise ends that much later.
        guard phase == .playing, bar.block == index, !bar.isCountIn, !isCountingIn, let entry = entries[index], ownsSession else { return }
        holdClock()
        setDeadline(from: bar.bar)
        PracticeStore.resume(entry)
        context?.saveJournal()
    }

    /// The numbers of the bar on its beats. Faster than speech, every second one.
    private func counts(_ block: PlanBlock) -> [ProgramBar.Cue] {
        let step = 60 / Double(block.bpm) < 0.3 ? 2 : 1
        return stride(from: 0, to: block.beats, by: step).compactMap { beat in
            guard VoiceBooth.counts.indices.contains(beat), let clip = voice.clip(VoiceBooth.counts[beat]) else { return nil }
            return ProgramBar.Cue(beat: Double(beat), clip: clip)
        }
    }

    // MARK: Between rounds

    /// Round two answers round one: up a step if it was tight, back if it was loose.
    private func adapt(_ block: Int) {
        guard blocks.indices.contains(block), blocks[block].role == .again,
            let before = (0..<block).last(where: { blocks[$0].name == blocks[block].name }),
            let result = results[before], let timing = result.timing, timing.hits >= 32, blocks[before].bpm == blocks[block].bpm
        else { return }
        let bpm = blocks[block].bpm
        let flams = result.notes?.flams
        var changed = bpm
        // The same limit as the plan: two things a day.
        let up = Set(blocks.filter { $0.role != .warmup && $0.bpm > $0.previousBPM ?? $0.bpm }.map(\.name)).count
        if up < Planner.maximumRaises, timing.score >= Coach.tightScore, flams?.isReadable != true || flams?.isEven == true, angle != .easy,
            let ceiling = blocks[block].ceiling {
            changed = min(ceiling, bpm + Coach.raiseStep)
        } else if timing.score < Coach.looseScore {
            changed = max(Metronome.bpmRange.lowerBound, bpm - Coach.lowerStep)
        }
        guard changed != bpm else { return }
        let seconds = blocks[block].seconds
        let words = changed > bpm ? "Round one was tight. Up to \(changed)." : "Round one was loose. Down to \(changed)."
        for later in blocks.indices where later >= block && blocks[later].name == blocks[block].name {
            blocks[later].previousBPM = bpm
            blocks[later].bpm = changed
            blocks[later].reason = words
            // One step a day.
            blocks[later].ceiling = nil
            blocks[later].bars = PlanBlock.bars(
                for: seconds, bpm: changed, beats: blocks[later].beats, patternBars: pattern(forBlock: later)?.bars ?? 4)
        }
        if speaks { prepareVoice() }
    }

    // MARK: Takes

    func pattern(forBlock block: Int) -> RhythmPattern? {
        guard blocks.indices.contains(block) else { return nil }
        let exercise = exercises[Repertoire.key(blocks[block].name)]
        return Score.pattern(named: blocks[block].name, notes: exercise?.notes ?? "")
    }

    func keep(_ result: TimingResult, notes: NoteTiming?, offsetIsReliable: Bool, forBlock block: Int) {
        // A pause splits a block into two takes. The longer one speaks for it.
        // Nothing to be on time with.
        guard blocks.indices.contains(block), !blocks[block].isFree, ownsSession else { return }
        if let known = results[block]?.timing, known.hits > result.hits { return }
        results[block] = Result(timing: result, notes: notes, offsetIsReliable: offsetIsReliable)
        guard let entry = entries[block], entry.modelContext != nil, !entry.isDeleted else { return }
        entry.record(result, notes: notes, offsetIsReliable: offsetIsReliable)
        context?.saveJournal()
    }
}

extension PracticeEntry {
    /// Stores what Tava heard while this was played.
    @MainActor func record(_ result: TimingResult, notes: NoteTiming?, offsetIsReliable: Bool) {
        noteTiming = notes
        timingBPM = result.bpm
        timingScore = result.score
        timingSpreadMs = result.spreadMs
        timingOffsetMs = offsetIsReliable ? result.offsetMs : nil
        timingHits = result.hits
    }
}
