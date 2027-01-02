import AVFoundation
import Observation
import SwiftData

/// One bar of a guided session: its click, and anything said over it.
nonisolated struct ProgramBar: Sendable {
    /// A few words, starting on a beat of this bar. They may run on into the next.
    struct Cue: Sendable {
        var beat: Double
        var clip: VoiceClip
    }

    /// Which exercise of the session this bar belongs to.
    var block: Int
    /// Counted from the exercise's first bar.
    var bar: Int
    var bpm: Int
    var accents: [BeatAccent]
    var subdivision = Subdivision.quarter
    var cues: [Cue] = []
    /// Clicks before the playing starts, or starts again.
    var isCountIn = false
    var beats: Int { accents.count }
}

/// Spoken words as samples, at the rate they were rendered.
nonisolated struct VoiceClip: Sendable, Equatable {
    var samples: [Float]
    var sampleRate: Double
    var seconds: Double { Double(samples.count) / sampleRate }
}

/// Where the click takes its bars from during a guided session.
protocol ClickProgram: AnyObject {
    /// The next bar to queue, or nil when the session ends.
    func nextBar() -> ProgramBar?
    /// The audio had to start again: carry on from this bar.
    func rewind(to bar: ProgramBar)
}

/// A metronome that plays one pre-rendered bar in a loop, so the beat spacing is exact to
/// the audio sample and does not depend on timers.
@Observable
final class Metronome {
    static let bpmRange = 30...300

    private(set) var bpm: Int
    private(set) var beatsPerBar: Int
    /// One accent per beat of the bar.
    private(set) var accents: [BeatAccent]
    private(set) var subdivision: Subdivision
    private(set) var sound: ClickSound
    private(set) var isPlaying = false
    /// Set while the tempo is being raised step by step towards a target.
    private(set) var trainer: Trainer?

    struct Trainer: Equatable {
        var target: Int
        var step: Int
        var bars: Int
        var entryID: UUID?
    }

    /// A stretch of the scheduled audio played at one tempo.
    private struct Segment {
        var start: AVAudioFramePosition
        var bpm: Int
        var framesPerBeat: Double
        var barFrames: AVAudioFramePosition
        var previousBars: Int
    }

    /// The guided session being played. While it runs, the tempo and the meter are its own.
    private(set) var isProgrammed = false
    @ObservationIgnored private weak var program: ClickProgram?
    @ObservationIgnored private var programBars: [(start: AVAudioFramePosition, frames: AVAudioFramePosition, framesPerBeat: Double, bar: ProgramBar)] = []
    @ObservationIgnored private var programEnd: AVAudioFramePosition = 0
    @ObservationIgnored private var programDone = false
    @ObservationIgnored private var programTask: Task<Void, Never>?
    @ObservationIgnored private var overlays: [(start: AVAudioFramePosition, samples: [Float])] = []
    @ObservationIgnored private var barCache: [String: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private var bpmBeforeProgram: Int?

    @ObservationIgnored private let engine: AVAudioEngine
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var isWired = false
    @ObservationIgnored private var click: AVAudioPCMBuffer?
    @ObservationIgnored private var segments: [Segment] = []
    @ObservationIgnored private weak var trainerContext: ModelContext?
    @ObservationIgnored private var trainerTask: Task<Void, Never>?
    @ObservationIgnored private var taps: [Date] = []
    @ObservationIgnored private var interruptionTask: Task<Void, Never>?
    @ObservationIgnored private var configurationTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    /// End the take before deactivating the shared session, also during interruptions.
    @ObservationIgnored weak var listener: Listener?
    /// Goes up every time the click is scheduled afresh, which restarts its clock.
    @ObservationIgnored private(set) var scheduleCount = 0

    init(defaults: UserDefaults = .standard, engine: AVAudioEngine = AVAudioEngine()) {
        self.engine = engine
        self.defaults = defaults
        let storedBPM = defaults.integer(forKey: "metronome.bpm")
        bpm = storedBPM == 0 ? 100 : Self.clamp(storedBPM)
        let storedBeats = defaults.integer(forKey: "metronome.beats")
        let beats = (1...12).contains(storedBeats) ? storedBeats : 4
        beatsPerBar = beats
        let firstAccented = defaults.object(forKey: "metronome.accent") as? Bool ?? true
        let stored = (defaults.string(forKey: "metronome.accents") ?? "").compactMap {
            $0.wholeNumberValue.flatMap(BeatAccent.init(rawValue:))
        }
        accents = Self.fit(stored.isEmpty ? [firstAccented ? .accent : .normal] : stored, to: beats)
        subdivision = Subdivision(rawValue: defaults.integer(forKey: "metronome.subdivision")) ?? .quarter
        sound = ClickSound(rawValue: defaults.string(forKey: "metronome.sound") ?? "") ?? .wood
    }

    static func clamp(_ bpm: Int) -> Int {
        min(max(bpm, bpmRange.lowerBound), bpmRange.upperBound)
    }

    // MARK: Settings

    /// A session and the Mac metronome window can both have a dial. Only the last
    /// movement may commit, and a later tap, trainer or coach choice takes precedence.
    @ObservationIgnored private weak var movingDial: TempoSettle?

    func trackDial(_ dial: TempoSettle) {
        if movingDial !== dial { movingDial?.cancel() }
        movingDial = dial
    }

    func followSessionTempo(_ tempo: Int?, entryID: UUID? = nil) {
        guard !isProgrammed else { return }
        if let tempo {
            // An echo from this trainer must not end it. A new exercise at the same
            // tempo, or a standalone trainer, must not inherit the old target.
            if let trainer, trainer.entryID == entryID, tempo == bpm { return }
            setBPM(tempo)
        } else if isPlaying {
            stop()
        }
    }

    /// Sets the tempo by hand. This ends a running tempo trainer.
    func setBPM(_ value: Int) {
        guard !isProgrammed else { return }
        movingDial?.cancel()
        let clamped = Self.clamp(value)
        guard clamped != bpm || trainer != nil else { return }
        endTrainer()
        bpm = clamped
        defaults.set(clamped, forKey: "metronome.bpm")
        restartIfPlaying()
    }

    func setBeatsPerBar(_ value: Int) {
        guard !isProgrammed else { return }
        guard value != beatsPerBar, (1...12).contains(value) else { return }
        beatsPerBar = value
        defaults.set(value, forKey: "metronome.beats")
        setAccents(Self.fit(accents, to: value))
    }

    /// Steps one beat through normal, accented and silent.
    func cycleAccent(beat: Int) {
        guard !isProgrammed else { return }
        guard accents.indices.contains(beat) else { return }
        var changed = accents
        changed[beat] = changed[beat].next
        setAccents(changed)
    }

    private func setAccents(_ value: [BeatAccent]) {
        accents = value
        defaults.set(value.map { String($0.rawValue) }.joined(), forKey: "metronome.accents")
        restartIfPlaying()
    }

    /// Keeps the pattern when the bar gets longer or shorter. New beats are normal.
    static func fit(_ accents: [BeatAccent], to beats: Int) -> [BeatAccent] {
        Array((accents + Array(repeating: .normal, count: max(0, beats - accents.count))).prefix(beats))
    }

    func setSubdivision(_ value: Subdivision) {
        guard !isProgrammed else { return }
        guard value != subdivision else { return }
        let changedGrid = (subdivision == .triplet) != (value == .triplet)
        subdivision = value
        defaults.set(value.rawValue, forKey: "metronome.subdivision")
        // End the take even in silence. Returning to playback-only may already
        // have scheduled the new subdivision.
        let previousSchedule = scheduleCount
        if changedGrid { listener?.stop() }
        if scheduleCount == previousSchedule { restartIfPlaying() }
    }

    // MARK: Tempo trainer

    /// Raises the tempo by `step` every `bars` bars until it reaches `target`, starting the
    /// click if needed. The whole ramp is scheduled as audio, so every change lands exactly
    /// on a bar line.
    func startTrainer(to target: Int, step: Int, bars: Int, entry: PracticeEntry? = nil) {
        guard !isProgrammed else { return }
        let target = Self.clamp(target)
        guard target > bpm, step > 0, bars > 0 else { return }
        movingDial?.cancel()
        trainerContext = entry?.modelContext
        trainer = Trainer(target: target, step: step, bars: bars, entryID: entry?.id)
        if isPlaying {
            restartIfPlaying(resumingTrainer: false)
        } else {
            start()
        }
        guard isPlaying else { return endTrainer() }
        trainerTask?.cancel()
        trainerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, self.trainer != nil else { return }
                self.updateTrainer()
            }
        }
    }

    /// Sample the clock before discarding a schedule, even between UI polls.
    /// Return the full bars already played at this tempo, including before edits.
    @discardableResult
    func updateTrainer() -> Int {
        guard let trainer, let (segment, frame) = position() else { return 0 }
        if segment.bpm > bpm {
            if let id = trainer.entryID { recordTempo(segment.bpm, for: id) }
            bpm = segment.bpm
            defaults.set(bpm, forKey: "metronome.bpm")
        }
        if bpm >= trainer.target {
            endTrainer()
            return 0
        }
        return segment.previousBars + Int((frame - segment.start) / segment.barFrames)
    }

    // A minimised session can finish or be deleted while the click keeps playing.
    // Resolve the entry at each step without retaining it or its context between steps.
    private func recordTempo(_ tempo: Int, for id: UUID) {
        guard let context = trainerContext else { return }
        let descriptor = FetchDescriptor<PracticeEntry>(predicate: #Predicate { $0.id == id })
        guard let entry = try? context.fetch(descriptor).first, !entry.isDeleted, !entry.isFinished,
            let session = entry.session, !session.isDeleted, session.endedAt == nil,
            entry.bpm == bpm
        else {
            trainerContext = nil
            return
        }
        entry.editableBPM = tempo
        context.saveJournal()
    }

    /// Stops raising the tempo and keeps the click at the tempo reached.
    func holdTempo() {
        guard trainer != nil else { return }
        movingDial?.cancel()
        updateTrainer()
        endTrainer()
        restartIfPlaying()
    }

    private func endTrainer() {
        trainerTask?.cancel()
        trainerTask = nil
        trainerContext = nil
        trainer = nil
    }

    /// Seconds of rendered audio a ramp may hold: one bar per tempo. At 44.1 kHz mono this
    /// is about 40 MB.
    static let rampBudgetSeconds = 240.0

    /// The smallest step, at least the one asked for, whose ramp fits the audio budget.
    /// At the widest step only two bars remain. Even at 30 BPM and 12 beats
    /// each, those take at most 48 seconds, well within the fixed budget.
    static func affordableStep(from start: Int, to target: Int, step: Int, beats: Int) -> Int {
        var step = max(1, step)
        while step < target - start {
            let seconds = ramp(from: start, to: target, step: step)
                .reduce(0.0) { $0 + Double(beats) * 60 / Double($1) }
            if seconds <= rampBudgetSeconds { break }
            step += 1
        }
        return step
    }

    /// The tempos a trainer plays, from the start up to and including the target.
    static func ramp(from start: Int, to target: Int, step: Int) -> [Int] {
        guard target > start, step > 0 else { return [start] }
        var tempos = Array(stride(from: start, to: target, by: step))
        tempos.append(target)
        return tempos
    }

    func setSound(_ value: ClickSound) {
        guard value != sound else { return }
        sound = value
        click = nil
        barCache = [:]
        defaults.set(value.rawValue, forKey: "metronome.sound")
        restartIfPlaying()
    }

    /// Sets the tempo from the spacing of repeated taps. Returns the tempo once there are
    /// at least two taps close enough together to count.
    @discardableResult
    func tapTempo(now: Date = .now) -> Int? {
        if let last = taps.last, now.timeIntervalSince(last) > 2 {
            taps.removeAll()
        }
        movingDial?.cancel()
        taps.append(now)
        taps = Array(taps.suffix(5))
        guard let tempo = Self.tempo(fromTaps: taps) else { return nil }
        setBPM(tempo)
        return bpm
    }

    static func tempo(fromTaps taps: [Date]) -> Int? {
        guard taps.count >= 2, let first = taps.first, let last = taps.last else { return nil }
        let interval = last.timeIntervalSince(first) / Double(taps.count - 1)
        guard interval > 0 else { return nil }
        return clamp(Int((60 / interval).rounded()))
    }

    // MARK: Playback

    func toggle() {
        isPlaying ? stop() : start()
    }

    func start(listening: Bool = false) {
        guard !isPlaying || listening else { return }
        // Changing category restarts playback. Keep the ramp, including full bars
        // already played at this tempo, and schedule it just once.
        let completedBars = isPlaying ? updateTrainer() : 0
        if isPlaying { rewindProgram() }
        if isPlaying { stopPlayback() }
        do {
            #if os(iOS)
            if !engine.isInManualRenderingMode {
                let session = AVAudioSession.sharedInstance()
                // Mixing lets the click play over a backing track from another app.
                if listening {
                    // Measurement mode turns off the phone's own level and noise processing,
                    // which would smear where a hit starts. A2DP keeps wireless headphones
                    // in stereo instead of switching them to a headset microphone.
                    try session.setCategory(
                        .playAndRecord, mode: .measurement, options: [.mixWithOthers, .allowBluetoothA2DP])
                } else {
                    try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                }
                try session.setActive(true)
            }
            #endif
            let click = try loadClick()
            if !isWired {
                engine.attach(player)
                isWired = true
            }
            engine.connect(player, to: engine.mainMixerNode, format: click.format)
            // A test that listens to the output renders it without a speaker.
            if Demo.isSilent, !engine.isInManualRenderingMode { engine.mainMixerNode.outputVolume = 0 }
            if !engine.isRunning {
                try engine.start()
            }
            try schedule(click, completedBars: completedBars)
            player.play()
            isPlaying = true
            observeInterruptions()
        } catch {
            stop()
        }
    }

    /// Puts a playing click back on a session that cannot record, keeping any tempo ramp.
    func restartForPlaybackOnly() {
        guard isPlaying else { return }
        // A route change may have stopped the engine before its notification arrived.
        guard engine.isRunning else { return stop() }
        let completedBars = updateTrainer()
        rewindProgram()
        stopPlayback()
        do {
            #if os(iOS)
            if !engine.isInManualRenderingMode {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
            }
            #endif
            let click = try loadClick()
            if !engine.isRunning { try engine.start() }
            try schedule(click, completedBars: completedBars)
            player.play()
            isPlaying = true
            observeInterruptions()
        } catch {
            stop()
        }
    }

    func stop() {
        updateTrainer()
        endTrainer()
        endProgram()
        // The listener must see the click as stopped so it won't reactivate audio.
        // Still shut down input before deactivating the shared session.
        isPlaying = false
        listener?.stop()
        stopPlayback()
    }

    private func stopPlayback() {
        programTask?.cancel()
        programTask = nil
        interruptionTask?.cancel()
        interruptionTask = nil
        configurationTask?.cancel()
        configurationTask = nil
        if isWired { player.stop() }
        if engine.isRunning {
            engine.stop()
        }
        isPlaying = false
        #if os(iOS)
        if !engine.isInManualRenderingMode {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
    }

    /// The beat sounding now, counted from zero, or nil when stopped.
    func currentBeat() -> Int? {
        if isProgrammed { return programPosition().map { max(0, Int($0.beat)) } }
        guard let (segment, frame) = position(), segment.framesPerBeat > 0, segment.barFrames > 0
        else { return nil }
        let inBar = (frame - segment.start) % segment.barFrames
        // Use the same rounded sample boundaries as renderBar.
        return (0..<beatsPerBar).last { beat in
            (Double(beat) * segment.framesPerBeat).rounded() <= Double(inBar)
        }
    }

    /// Where in the bar the click was at a moment on the host clock, in beats from the bar
    /// line, and how long a beat was. Nil when the click is not playing.
    func pulse(atHostSeconds seconds: Double, ignoringFirst skip: Double = 0) -> (beat: Double, msPerBeat: Double)? {
        guard isPlaying, let nodeTime = player.lastRenderTime,
            nodeTime.isSampleTimeValid, nodeTime.isHostTimeValid,
            let playerTime = player.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let anchor = AVAudioTime.seconds(forHostTime: nodeTime.hostTime)
        let frame = Double(playerTime.sampleTime) + (seconds - anchor) * playerTime.sampleRate
        if isProgrammed {
            guard frame >= skip * playerTime.sampleRate,
                let bar = programBars.last(where: { Double($0.start) <= frame }) else { return nil }
            return ((frame - Double(bar.start)) / bar.framesPerBeat, 60_000 / Double(bar.bar.bpm))
        }
        return Self.pulse(
            atFrame: frame, in: segments.map { ($0.start, $0.framesPerBeat, $0.barFrames, $0.bpm) },
            ignoringFirstFrames: skip * playerTime.sampleRate)
    }

    /// The same from a frame of the schedule. The last segment loops.
    static func pulse(
        atFrame frame: Double,
        in segments: [(start: AVAudioFramePosition, framesPerBeat: Double, barFrames: AVAudioFramePosition, bpm: Int)],
        ignoringFirstFrames: Double = 0
    ) -> (beat: Double, msPerBeat: Double)? {
        guard frame >= ignoringFirstFrames, let segment = segments.last(where: { Double($0.start) <= frame }),
            segment.framesPerBeat > 0, segment.barFrames > 0, segment.bpm > 0
        else { return nil }
        let inBar = (frame - Double(segment.start)).truncatingRemainder(dividingBy: Double(segment.barFrames))
        return (inBar / segment.framesPerBeat, 60_000 / Double(segment.bpm))
    }

    /// Which stretch of the schedule is sounding, read from the audio clock.
    private func position() -> (segment: Segment, frame: AVAudioFramePosition)? {
        guard isPlaying,
            let nodeTime = player.lastRenderTime,
            // Before the first render the node can return a timestamp with neither
            // clock set. Passing it to playerTime raises an AVFAudio exception.
            nodeTime.isSampleTimeValid || nodeTime.isHostTimeValid,
            let playerTime = player.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let frame = max(0, playerTime.sampleTime)
        guard let segment = segments.last(where: { $0.start <= frame }) else { return nil }
        return (segment, frame)
    }

    // MARK: Guided session

    /// Queued this far ahead: enough to ride out a busy moment, short enough that a
    /// change to what comes next is heard next.
    private static let programLead = 4.0

    /// Plays the bars `program` hands out, one after the other without a gap. The click
    /// starts if `start()` or a listener has not already done it.
    func startProgram(_ program: ClickProgram) {
        guard !isProgrammed else { return }
        if isPlaying { stop() }
        self.program = program
        bpmBeforeProgram = bpm
        programDone = false
        isProgrammed = true
    }

    private func endProgram() {
        guard isProgrammed else { return }
        isProgrammed = false
        program = nil
        programBars = []
        overlays = []
        if let bpmBeforeProgram { bpm = bpmBeforeProgram }
        bpmBeforeProgram = nil
    }

    private func rewindProgram() {
        guard isProgrammed, let current = programPosition()?.bar ?? programBars.first?.bar else { return }
        program?.rewind(to: current)
    }

    /// Drops what is queued and asks the program afresh. The caller has already moved it.
    func requeueProgram() {
        guard isProgrammed, isPlaying else { return }
        do {
            let click = try loadClick()
            player.stop()
            try scheduleProgram(click)
            player.play()
        } catch {
            stop()
        }
    }

    private func scheduleProgram(_ click: AVAudioPCMBuffer) throws {
        programBars = []
        overlays = []
        programEnd = 0
        programDone = false
        scheduleCount += 1
        try fillProgram(click, playedTo: 0)
        programTask?.cancel()
        programTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.isProgrammed else { return }
                self.topUpProgram()
            }
        }
    }

    /// Keeps enough bars queued.
    func topUpProgram() {
        guard isProgrammed, isPlaying, let click = try? loadClick() else { return }
        do { try fillProgram(click, playedTo: programFrame().map(AVAudioFramePosition.init) ?? 0) } catch { stop() }
    }

    private func fillProgram(_ click: AVAudioPCMBuffer, playedTo frame: AVAudioFramePosition) throws {
        let rate = click.format.sampleRate
        while !programDone, Double(programEnd - frame) < Self.programLead * rate {
            guard let bar = program?.nextBar() else {
                programDone = true
                break
            }
            let framesPerBeat = rate * 60 / Double(bar.bpm)
            for cue in bar.cues {
                overlays.append((programEnd + AVAudioFramePosition(cue.beat * framesPerBeat), Self.resample(cue.clip, to: rate)))
            }
            let buffer = try programBuffer(click, bar: bar)
            player.scheduleBuffer(buffer, at: nil, options: [])
            programBars.append((programEnd, AVAudioFramePosition(buffer.frameLength), framesPerBeat, bar))
            programEnd += AVAudioFramePosition(buffer.frameLength)
            overlays.removeAll { $0.start + AVAudioFramePosition($0.samples.count) <= programEnd }
        }
        // Keep a couple of bars behind: a hit is reported after it was played.
        while programBars.count > 3, programBars[2].start + programBars[2].frames < frame { programBars.removeFirst() }
        if let now = programBars.last(where: { $0.start <= frame }), now.bar.bpm != bpm { bpm = now.bar.bpm }
    }

    private func programBuffer(_ click: AVAudioPCMBuffer, bar: ProgramBar) throws -> AVAudioPCMBuffer {
        let key = "\(bar.bpm).\(bar.subdivision.rawValue)." + bar.accents.map { String($0.rawValue) }.joined()
        let plain: AVAudioPCMBuffer
        if let cached = barCache[key] {
            plain = cached
        } else {
            guard let rendered = Self.renderBar(click: click, bpm: bar.bpm, accents: bar.accents, subdivision: bar.subdivision)
            else { throw CocoaError(.fileReadCorruptFile) }
            if barCache.count > 24 { barCache = [:] }
            barCache[key] = rendered
            plain = rendered
        }
        let end = programEnd + AVAudioFramePosition(plain.frameLength)
        let spoken = overlays.filter { $0.start < end && $0.start + AVAudioFramePosition($0.samples.count) > programEnd }
        guard !spoken.isEmpty else { return plain }
        guard let copy = AVAudioPCMBuffer(pcmFormat: plain.format, frameCapacity: plain.frameLength),
            let source = plain.floatChannelData, let target = copy.floatChannelData
        else { throw CocoaError(.fileReadCorruptFile) }
        copy.frameLength = plain.frameLength
        for channel in 0..<Int(plain.format.channelCount) {
            // The click stays, a little lower under the words.
            for frame in 0..<Int(plain.frameLength) { target[channel][frame] = source[channel][frame] * 0.7 }
            for words in spoken {
                let from = max(programEnd, words.start), to = min(end, words.start + AVAudioFramePosition(words.samples.count))
                for frame in from..<to {
                    let index = Int(frame - programEnd)
                    target[channel][index] = min(1, max(-1, target[channel][index] + words.samples[Int(frame - words.start)]))
                }
            }
        }
        return copy
    }

    /// Speech is rendered at its own rate. Straight lines between samples are plenty for it.
    static func resample(_ clip: VoiceClip, to rate: Double) -> [Float] {
        guard clip.sampleRate != rate, clip.samples.count > 1 else { return clip.samples }
        let step = clip.sampleRate / rate
        return (0..<Int(Double(clip.samples.count - 1) / step)).map { index in
            let place = Double(index) * step, low = Int(place), part = Float(place - Double(low))
            return clip.samples[low] * (1 - part) + clip.samples[low + 1] * part
        }
    }

    /// The frame sounding now, or at a moment on the host clock.
    private func programFrame(atHostSeconds seconds: Double? = nil) -> Double? {
        guard isPlaying, let node = player.lastRenderTime, node.isSampleTimeValid,
            let time = player.playerTime(forNodeTime: node) else { return nil }
        guard node.isHostTimeValid else { return Double(max(0, time.sampleTime)) }
        let now = seconds ?? AVAudioTime.seconds(forHostTime: mach_absolute_time())
        return max(0, Double(time.sampleTime) + (now - AVAudioTime.seconds(forHostTime: node.hostTime)) * time.sampleRate)
    }

    /// The bar sounding now, or at a moment on the host clock, and the beat within it.
    func programPosition(atHostSeconds seconds: Double? = nil) -> (bar: ProgramBar, beat: Double)? {
        guard isProgrammed, let frame = programFrame(atHostSeconds: seconds),
            let bar = programBars.last(where: { Double($0.start) <= frame }) else { return nil }
        return (bar.bar, min(Double(bar.bar.beats), (frame - Double(bar.start)) / bar.framesPerBeat))
    }

    /// True once every bar has been played.
    var isProgramOver: Bool {
        guard isProgrammed, isPlaying, programDone, let frame = programFrame() else { return false }
        return frame >= Double(programEnd)
    }

    private func restartIfPlaying(resumingTrainer: Bool = true) {
        guard isPlaying else { return }
        // A route change can stop the engine before its notification reaches the main actor.
        guard engine.isRunning else { return stop() }
        do {
            let click = try loadClick()
            let completed = resumingTrainer ? updateTrainer() : 0
            rewindProgram()
            player.stop()
            try schedule(click, completedBars: completed)
            player.play()
        } catch {
            stop()
        }
    }

    private func schedule(_ click: AVAudioPCMBuffer, completedBars: Int = 0) throws {
        if isProgrammed { return try scheduleProgram(click) }
        // A meter change can make a previously affordable ramp too large.
        if let current = trainer {
            trainer?.step = Self.affordableStep(
                from: bpm, to: current.target, step: current.step, beats: beatsPerBar)
        }
        let tempos = trainer.map { Self.ramp(from: bpm, to: $0.target, step: $0.step) } ?? [bpm]
        var planned: [Segment] = []
        var start: AVAudioFramePosition = 0
        for (index, tempo) in tempos.enumerated() {
            guard let bar = Self.renderBar(
                click: click, bpm: tempo, accents: accents, subdivision: subdivision)
            else { throw CocoaError(.fileReadCorruptFile) }
            let frames = AVAudioFramePosition(bar.frameLength)
            let previousBars = index == 0 ? completedBars : 0
            planned.append(Segment(
                start: start, bpm: tempo,
                framesPerBeat: click.format.sampleRate * 60 / Double(tempo), barFrames: frames,
                previousBars: previousBars))
            if index == tempos.count - 1 {
                // The last tempo, or the only one, repeats until stopped.
                player.scheduleBuffer(bar, at: nil, options: .loops)
            } else {
                let bars = (trainer?.bars ?? 1) - previousBars
                for _ in 0..<bars {
                    player.scheduleBuffer(bar, at: nil, options: [])
                }
                start += frames * AVAudioFramePosition(bars)
            }
        }
        segments = planned
        scheduleCount += 1
    }

    /// One bar of clicks with silence between them. Each beat sounds at its accent's level;
    /// the clicks between beats are quieter, and a silent beat silences them too.
    static func renderBar(
        click: AVAudioPCMBuffer, bpm: Int, accents: [BeatAccent], subdivision: Subdivision = .quarter
    ) -> AVAudioPCMBuffer? {
        let beats = accents.count
        guard bpmRange.contains(bpm), (1...12).contains(beats),
            !click.format.isInterleaved, click.frameLength > 0 else { return nil }
        let framesPerBeat = click.format.sampleRate * 60 / Double(bpm)
        let total = AVAudioFrameCount((framesPerBeat * Double(beats)).rounded())
        guard total > 0,
            let bar = AVAudioPCMBuffer(pcmFormat: click.format, frameCapacity: total),
            let source = click.floatChannelData,
            let target = bar.floatChannelData
        else { return nil }
        bar.frameLength = total
        let channels = Int(click.format.channelCount)
        for channel in 0..<channels {
            target[channel].update(repeating: 0, count: Int(total))
        }
        let parts = subdivision.rawValue
        for beat in 0..<beats where accents[beat] != .mute {
            // At fast sixteenths the woodblock tail can reach the next beat.
            let next = beat + 1
            let end = next < beats && accents[next] == .mute
                ? Int((framesPerBeat * Double(next)).rounded()) : Int(total)
            for part in 0..<parts {
                let position = Double(beat) + Double(part) / Double(parts)
                let offset = Int((framesPerBeat * position).rounded())
                let length = min(Int(click.frameLength), end - offset)
                guard length > 0 else { continue }
                let gain: Float = part == 0 ? accents[beat].gain : 0.25
                for channel in 0..<channels {
                    // Added, not assigned: at fast tempos one click can run into the next.
                    for frame in 0..<length {
                        target[channel][offset + frame] += source[channel][frame] * gain
                    }
                }
            }
        }
        return bar
    }

    private func loadClick() throws -> AVAudioPCMBuffer {
        if let click { return click }
        guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: buffer)
        click = buffer
        return buffer
    }

    private func observeInterruptions() {
        guard interruptionTask == nil else { return }
        configurationTask = Task { [weak self, engine] in
            let changes = NotificationCenter.default
                .notifications(named: .AVAudioEngineConfigurationChange, object: engine)
                .map { _ in () }
            for await _ in changes {
                guard !Task.isCancelled else { return }
                if !engine.isRunning { self?.stop() }
            }
        }
        #if os(iOS)
        interruptionTask = Task { [weak self] in
            let began = NotificationCenter.default
                .notifications(named: AVAudioSession.interruptionNotification)
                .compactMap { $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt }
                .filter { $0 == AVAudioSession.InterruptionType.began.rawValue }
            for await _ in began {
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        }
        #endif
    }
}
