import AVFoundation
import Observation

/// What the microphone heard: a hit, or one attack of what may be a flam.
nonisolated enum Heard: Sendable {
    case hit(Double)
    case attack(Double, Float)
}

/// One click a beat at a tempo any delay fits in.
private final class SteadyClick: ClickProgram {
    func nextBar() -> ProgramBar? {
        ProgramBar(block: 0, bar: 0, bpm: 100, accents: Array(repeating: .accent, count: 4))
    }
    func rewind(to bar: ProgramBar) {}
}

/// Follows a guided session: which rhythm each exercise has, and where its take belongs.
protocol TakeKeeper: AnyObject {
    func pattern(forBlock block: Int) -> RhythmPattern?
    func keep(_ result: TimingResult, notes: NoteTiming?, offsetIsReliable: Bool, forBlock block: Int)
}

/// Listens to the drummer through the microphone while the click plays, and measures how
/// tightly the hits sit against it. Sound stays on the device and is never saved.
/// Only aggregate timing results go into the journal.
@Observable
final class Listener {
    enum Problem: Equatable {
        /// On the speaker the microphone would hear the click itself as a perfect drummer.
        case needsHeadphones
        case microphoneDenied
        case noMicrophone
        case calibrationTempo
    }

    /// iOS can briefly publish an empty output list during a route transition.
    enum Output: Equatable {
        case unsettled, speaker
        case headphones(String, wireless: Bool)

        var key: String? {
            if case .headphones(let key, _) = self { return key }
            return nil
        }
    }

    private(set) var isListening = false
    private(set) var problem: Problem?
    /// The take so far. Nil until there are enough hits to say anything.
    private(set) var result: TimingResult?
    private(set) var hitCount = 0
    /// The latest hits against the grid, in milliseconds, newest last. For the live display.
    private(set) var recent: [Double] = []
    /// Wireless headphones delay the click by an amount the phone only estimates, so ahead
    /// and behind cannot be trusted with them. The spread still can.
    private(set) var offsetIsReliable = true
    /// The written rhythm being played, when the exercise has one. Set before a take.
    @ObservationIgnored var pattern: RhythmPattern?
    /// The take read against that rhythm, note by note. Kept after the take ends.
    private(set) var notes: NoteTiming?
    /// A calibration take is running: the drummer plays on the click to set the zero.
    private(set) var isCalibrating = false
    /// How the last calibration ended. Nil before one has run.
    private(set) var calibrationSucceeded: Bool?
    /// What the calibration says about the headphones in use, in milliseconds. Nil when
    /// they have not been calibrated, and on the speaker.
    private(set) var calibrationMs: Double?
    /// The first hit of the stretch at the present tempo: where the written rhythm starts.
    @ObservationIgnored private var anchor: TimingHit?
    /// The headphones the take goes through, as the calibration knows them.
    @ObservationIgnored private var route = "none"
    @ObservationIgnored private var missingSince: ContinuousClock.Instant?
    /// What the calibration says the click lags by on these headphones, in milliseconds.
    @ObservationIgnored private var correctionMs = 0.0

    @ObservationIgnored private weak var keeper: TakeKeeper?
    /// The exercise of the guided session this take belongs to.
    @ObservationIgnored private var block: Int?
    /// The click's schedule when that was last checked.
    @ObservationIgnored private var blockSchedule = 0
    @ObservationIgnored private var grouper = StrokeGrouper()
    @ObservationIgnored private var filler = RollFiller()
    @ObservationIgnored private var flamStrokes: [(stroke: Stroke, hand: Hand)] = []
    /// The latest flam's gap, for the live display.
    private(set) var lastFlam: Stroke?
    /// Headphones held against the phone: the click itself is the hit.
    @ObservationIgnored private var isTouching = false

    @ObservationIgnored private var hits: [TimingHit] = []
    @ObservationIgnored private var pendingStart: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var initialSchedule = 0
    @ObservationIgnored private var anchorSchedule = 0
    @ObservationIgnored private var nextNote = 0
    /// Remains true after the earlier tempo has fallen out of the rolling window.
    @ObservationIgnored private var mixedTempo = false
    @ObservationIgnored private weak var metronome: Metronome?
    @ObservationIgnored private var report: ((TimingResult, Bool) -> Void)?
    /// Without a written rhythm, what the click counts decides the grid.
    @ObservationIgnored var subdivision: Subdivision?
    private var countsTriplets: Bool { metronome?.isProgrammed != true && (subdivision ?? metronome?.subdivision) == .triplet }
    /// What the click counted when the take's first hit came. A take keeps one grid.
    @ObservationIgnored private var takeTriplets: Bool?
    #if os(iOS)
    @ObservationIgnored private let input = AVAudioEngine()
    #endif

    /// Screenshots and UI tests get a steady, slightly early drummer instead of a microphone.
    private let isSimulated: Bool
    private let defaults: UserDefaults

    /// Asks to use the microphone, where the caller has no way of its own.
    private let permission: @MainActor () async -> Bool

    init(
        simulated: Bool = Demo.isOn, defaults: UserDefaults = .standard,
        permission: @escaping @MainActor () async -> Bool = Listener.requestPermission
    ) {
        isSimulated = simulated
        self.permission = permission
        self.defaults = defaults
    }

    static func requestPermission() async -> Bool {
        #if os(iOS)
        await AVAudioApplication.requestRecordPermission()
        #else
        false
        #endif
    }

    static let isAvailable: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()

    /// Starts a take. The click is started if it is not playing; a tempo ramp carries on.
    /// `report` gets the take as it grows and once more when it ends, with whether ahead
    /// and behind can be trusted.
    func start(
        with metronome: Metronome, requestPermission: (@MainActor () async -> Bool)? = nil,
        keeper: TakeKeeper? = nil, report: ((TimingResult, Bool) -> Void)? = nil
    ) async {
        guard !isListening, pendingStart == nil, !Task.isCancelled else { return }
        let request = UUID()
        pendingStart = request
        problem = nil
        self.metronome = metronome
        self.keeper = keeper
        if keeper != nil { pattern = nil }
        metronome.listener = self
        defer {
            if pendingStart == request {
                pendingStart = nil
                if !isListening {
                    isCalibrating = false
                    metronome.listener = nil
                }
            }
        }
        if isSimulated {
            if !metronome.isPlaying { metronome.start() }
            guard metronome.isPlaying else { return }
            self.report = report
            route = "demo"
            correctionMs = Calibration.correction(for: route, in: defaults) ?? 0
            begin()
            if keeper != nil { simulateProgram(metronome) } else { simulate(metronome) }
            return
        }
        #if os(iOS)
        let allowed = await (requestPermission ?? permission)()
        // The session may have ended or another take started during the prompt.
        guard pendingStart == request, !Task.isCancelled else { return }
        guard allowed else {
            problem = .microphoneDenied
            return
        }
        let before = await settledOutput()
        guard pendingStart == request, !Task.isCancelled else { return }
        guard before.key != nil else {
            problem = .needsHeadphones
            return
        }
        metronome.start(listening: true)
        guard metronome.isPlaying else {
            problem = .noMicrophone
            return
        }
        // Switching categories can change the route, particularly on Bluetooth.
        let schedule = metronome.scheduleCount
        let output = await settledOutput()
        guard pendingStart == request, !Task.isCancelled else {
            // A replacement take starts its own schedule. Only undo ours.
            if metronome.scheduleCount == schedule { metronome.restartForPlaybackOnly() }
            return
        }
        guard case .headphones(let key, let wireless) = output else {
            metronome.restartForPlaybackOnly()
            problem = .needsHeadphones
            return
        }
        route = key
        let known = Calibration.correction(for: route, in: defaults)
        correctionMs = known ?? 0
        // Calibrated headphones can be trusted for ahead and behind, wireless or not.
        offsetIsReliable = !wireless || known != nil
        let node = input.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            metronome.restartForPlaybackOnly()
            problem = .noMicrophone
            return
        }
        let (stream, continuation) = AsyncStream<Heard>.makeStream(bufferingPolicy: .bufferingNewest(128))
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(format.sampleRate, continuation))
        do {
            try input.start()
        } catch {
            node.removeTap(onBus: 0)
            metronome.restartForPlaybackOnly()
            problem = .noMicrophone
            return
        }
        self.report = report
        begin()
        let session = AVAudioSession.sharedInstance()
        task = Task { [weak self] in
            for await heard in stream {
                guard let self, !Task.isCancelled else { return }
                guard self.checkRoute(self.currentOutput) else {
                    if self.isListening { continue }
                    return
                }
                // The microphone reports a hit a little late and the click is heard a little
                // after it is scheduled. Take both out before comparing.
                let delay = session.inputLatency + session.outputLatency + self.correctionMs / 1000
                switch heard {
                case .hit(let captured): self.hear(hit: captured - delay)
                case .attack(let captured, let strength): self.hear(attack: captured - delay, strength: strength)
                }
            }
        }
        watchRoute()
        #endif
    }

    func stop() {
        pendingStart = nil
        metronome?.listener = nil
        guard isListening else {
            isCalibrating = false
            return
        }
        task?.cancel()
        task = nil
        watch?.cancel()
        watch = nil
        #if os(iOS)
        if !isSimulated {
            input.inputNode.removeTap(onBus: 0)
            input.stop()
        }
        #endif
        isListening = false
        #if os(iOS)
        // Give the click back its playback-only session, so the phone is not left set up
        // to record. Costs a short gap in the click. If the click has stopped, its next
        // start does the same.
        if !isSimulated, let metronome, metronome.isPlaying { metronome.restartForPlaybackOnly() }
        #endif
        if !isCalibrating { completeTake() }
        report = nil
        keeper = nil
        block = nil
        hits = []
        recent = []
        if isCalibrating {
            // A calibration is not a take: leave nothing of it on screen.
            isCalibrating = false
            result = nil
            hitCount = 0
        }
    }

    /// The last reading of a take, including the hits since the latest live one.
    private func completeTake() {
        if let stroke = grouper.flush() { take(stroke) }
        if !hitCount.isMultiple(of: 4) { result = practiceResult() }
        if pattern != nil { notes = readNotes() }
        guard let result else { return }
        report?(result, offsetIsReliable)
        if let block { keeper?.keep(result, notes: notes, offsetIsReliable: offsetIsReliable, forBlock: block) }
    }

    private func readNotes() -> NoteTiming? {
        guard let pattern else { return nil }
        var reading = NoteTiming.analyse(hits, pattern: pattern, anchor: anchor, reliable: offsetIsReliable)
        reading?.flams = FlamReading.read(flamStrokes)
        return reading
    }

    // MARK: Hits

    /// A rhythm with flams is heard attack by attack; everything else hit by hit.
    private var hearsFlams: Bool { !isCalibrating && pattern?.hasFlams == true }

    /// One drum or pad: strokes its ring hides can be told from the ring of a kit.
    private var fillsRolls: Bool { !isCalibrating && pattern?.isPlainRoll == true }

    /// Beats in seconds at the present tempo.
    private func seconds(_ beats: Double) -> Double? { metronome.map { beats * 60 / Double($0.bpm) } }

    private func hear(hit seconds: Double) {
        guard enterBlock(at: seconds) else { return }
        guard !hearsFlams, !fillsRolls || filler.isNew(hit: seconds) else { return }
        record(atHostSeconds: seconds)
    }

    private func hear(attack seconds: Double, strength: Float) {
        guard enterBlock(at: seconds) else { return }
        guard hearsFlams else {
            // Every hit is matched to a note, so the one expected next is known.
            if fillsRolls, let pattern, let written = self.seconds(pattern.gap(before: nextNote)),
                filler.isMissed(attack: seconds, strength: strength, written: written)
            {
                record(atHostSeconds: seconds)
            }
            return
        }
        if let stroke = grouper.add(time: seconds, strength: strength) { take(stroke) }
    }

    private func take(_ stroke: Stroke) {
        let before = hits.count
        record(atHostSeconds: stroke.time)
        guard hits.count > before, let pattern, !pattern.notes.isEmpty, hits.last?.writtenOffsetMs != nil else { return }
        // The note this stroke was matched to is the one before the next expected.
        let note = pattern.notes[(nextNote + pattern.notes.count - 1) % pattern.notes.count]
        guard note.graces == 1 else { return }
        lastFlam = stroke
        flamStrokes.append((stroke, note.hand))
        if flamStrokes.count > 400 { flamStrokes.removeFirst() }
    }

    /// In a guided session each exercise is a take of its own. The stroke that opens one can
    /// land a little before its bar. False for a sound from an exercise that is over.
    @discardableResult private func enterBlock(at seconds: Double) -> Bool {
        guard keeper != nil, let metronome,
            let bar = metronome.programPosition(atHostSeconds: seconds + Self.earlySeconds)?.bar else { return true }
        let schedule = metronome.scheduleCount
        defer { blockSchedule = schedule }
        switch Self.move(to: bar.block, from: block, sameSchedule: schedule == blockSchedule) {
        case .over: return false
        case .stay: return true
        case .enter: break
        }
        if block != nil { completeTake() }
        block = bar.block
        pattern = keeper?.pattern(forBlock: bar.block)
        begin()
        return true
    }

    /// The two detectors can report a few milliseconds out of order, so a sound from just
    /// before the line may come after one from just past it. Only a new schedule, as when
    /// the drummer goes back, leads to an earlier exercise.
    static func move(to next: Int, from block: Int?, sameSchedule: Bool) -> Move {
        guard let block else { return .enter }
        if next == block { return .stay }
        return next < block && sameSchedule ? .over : .enter
    }

    enum Move { case stay, enter, over }

    /// Where the written rhythm starts, from the click's own bars: a late entry does not
    /// turn the pattern round. Only with a delay that is known.
    private func programAnchor(for hit: TimingHit) -> TimingHit? {
        guard keeper != nil, offsetIsReliable, let metronome else { return nil }
        return Self.programAnchor(for: hit) { metronome.programPosition(atHostSeconds: $0) }
    }

    /// How early a stroke can be and still belong to the bar it opens.
    static let earlySeconds = 0.06

    /// A first note a little ahead of its bar lands in the bar before, often the count-in.
    /// Looking just past it keeps the rhythm from being read a whole bar off.
    static func programAnchor(for hit: TimingHit, position: (Double) -> (bar: ProgramBar, beat: Double)?) -> TimingHit? {
        guard let seconds = hit.hostSeconds, let place = position(seconds + earlySeconds) else { return nil }
        let beats = Double(place.bar.bar * place.bar.beats) + place.beat
        return TimingHit(beat: 0, msPerBeat: hit.msPerBeat, hostSeconds: seconds + earlySeconds - beats * hit.msPerBeat / 1000)
    }

    private func practiceResult() -> TimingResult? {
        var reading = Timing.analyse(hits, triplets: takeTriplets ?? countsTriplets, notesPerBeat: pattern?.timingGrid)
        if mixedTempo { reading?.bpm = 0 }
        return reading
    }

    private func begin() {
        hits = []
        recent = []
        result = nil
        notes = nil
        anchor = nil
        mixedTempo = false
        hitCount = 0
        takeTriplets = nil
        missingSince = nil
        flamStrokes = []
        lastFlam = nil
        grouper = StrokeGrouper()
        filler = RollFiller()
        if let pattern, let gap = seconds(pattern.shortestGap) { grouper.reach = min(StrokeGrouper.reach, gap * 0.6) }
        initialSchedule = metronome?.scheduleCount ?? 0
        isListening = true
    }

    #if os(iOS)
    private func watchRoute() {
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                guard self.checkRoute(self.currentOutput) else {
                    if self.isListening { continue }
                    return
                }
                if !self.input.isRunning {
                    self.stop()
                    return
                }
            }
        }
    }
    #endif

    /// Check before accepting a hit as well as during silence. Two wireless routes
    /// can have different corrections, even when the input engine keeps running.
    func checkRoute(_ current: Output, now: ContinuousClock.Instant = .now) -> Bool {
        if current == .unsettled {
            // Discard uncertain hits. Leave the input running for two polling
            // intervals in case the same output returns.
            let since = missingSince ?? now
            missingSince = since
            if now - since < .milliseconds(500) { return false }
        }
        missingSince = nil
        guard current.key == route else {
            stop()
            if current.key == nil { problem = .needsHeadphones }
            return false
        }
        return true
    }

    private func record(atHostSeconds seconds: Double) {
        guard let metronome else { return }
        // Ignore the first 300 ms of a restarted clock, even if the drummer
        // waits several beats before playing again.
        let skip = metronome.scheduleCount == initialSchedule ? 0.0 : 0.3
        // Playing along with the count-in is not part of the take.
        if metronome.isProgrammed, metronome.programPosition(atHostSeconds: seconds + Self.earlySeconds)?.bar.isCountIn != false { return }
        guard let pulse = metronome.pulse(atHostSeconds: seconds, ignoringFirst: skip) else { return }
        add(TimingHit(beat: pulse.beat, msPerBeat: pulse.msPerBeat, hostSeconds: seconds))
    }

    func add(_ hit: TimingHit) {
        // Switching the click between triplets and straight notes mid-take would judge what
        // was already played by the new grid. End the take there, as it stood.
        if let takeTriplets, takeTriplets != countsTriplets {
            let wasListening = isListening
            stop()
            self.takeTriplets = nil
            if wasListening { return }
            hits = []
            anchor = nil
            mixedTempo = false
            notes = nil
            result = nil
            hitCount = 0
        }
        if takeTriplets == nil { takeTriplets = countsTriplets }
        // Meter and accent edits can restart the click without changing its BPM.
        let schedule = metronome?.scheduleCount ?? 0
        if let anchor, anchor.msPerBeat != hit.msPerBeat { mixedTempo = true }
        if anchor?.msPerBeat != hit.msPerBeat || schedule != anchorSchedule {
            anchorSchedule = schedule
            anchor = programAnchor(for: hit) ?? hit
            nextNote = 0
            notes = nil
        }
        var measured = hit
        if !isCalibrating, let pattern, let anchor {
            measured.writtenOffsetMs = pattern.offset(of: hit, from: anchor, reliable: offsetIsReliable, next: &nextNote)
            // A click without host times can still place an odd grid on a pickup.
            if measured.writtenOffsetMs == nil, !pattern.timingGrid.isMultiple(of: 2) {
                measured.beat -= (anchor.beat * 2).rounded() / 2
            }
        }
        hits.append(measured)
        // Ten minutes of fast sixteenths. Beyond that the oldest hits make room.
        if hits.count > 6000 { hits.removeFirst(hits.count - 6000) }
        hitCount += 1
        if isCalibrating {
            // One hit to a click, so a long delay is not mistaken for the next sixteenth.
            result = Timing.analyse(hits, notesPerBeat: 1)
            if hitCount >= (isTouching ? Calibration.touchHitsNeeded : Calibration.hitsNeeded) { finishCalibration() }
            return
        }
        if hitCount.isMultiple(of: 4) || result == nil {
            result = practiceResult()
        }
        if pattern != nil, hitCount.isMultiple(of: 8) { notes = readNotes() }
        // Keep what has been measured even if the app is closed mid-take.
        if hitCount.isMultiple(of: 32), let result { report?(result, offsetIsReliable) }
        // Replot all visible marks when the grid or the wireless centre changes.
        let offset = result?.offsetMs ?? 0
        let grid = result?.grid ?? pattern?.timingGrid ?? Timing.grid(for: hits, triplets: takeTriplets ?? countsTriplets)
        recent = Timing.deviations(Array(hits.suffix(24)), grid: grid, around: offset)
            .map { offsetIsReliable ? $0 : $0 - offset }
    }

    /// Starts a take that sets the zero for these headphones: the drummer plays on every
    /// click, and where those hits land becomes "on the click" from then on.
    func calibrate(
        with metronome: Metronome, touching: Bool = false,
        requestPermission: (@MainActor () async -> Bool)? = nil
    ) async {
        guard !isListening, pendingStart == nil, !Task.isCancelled else { return }
        isTouching = touching
        calibrationSucceeded = nil
        // Beyond half a beat, latency looks like an early hit on the following beat.
        guard metronome.isProgrammed || metronome.bpm <= Calibration.maximumBPM, metronome.trainer == nil else {
            problem = .calibrationTempo
            return
        }
        hitCount = 0
        result = nil
        notes = nil
        isCalibrating = true
        await start(with: metronome, requestPermission: requestPermission)
    }

    /// Measures the headphones by themselves: held against the phone, it hears each click as
    /// it leaves them, with no drummer in between. Plays a click of its own, so what the
    /// drummer has set on the metronome is left alone.
    func measureHeadphones(
        with metronome: Metronome, within longest: Duration = .seconds(15),
        requestPermission: (@MainActor () async -> Bool)? = nil
    ) async {
        guard !isListening, pendingStart == nil else { return }
        metronome.stop()
        let clicks = SteadyClick()
        metronome.startProgram(clicks)
        await calibrate(with: metronome, touching: true, requestPermission: requestPermission)
        let limit = ContinuousClock.now + longest
        while isCalibrating, metronome.isPlaying, ContinuousClock.now < limit {
            try? await Task.sleep(for: .milliseconds(100))
        }
        // Nothing heard in all that time, or not evenly.
        if isCalibrating {
            stop()
            calibrationSucceeded = false
        }
        metronome.stop()
        withExtendedLifetime(clicks) {}
    }

    private func finishCalibration() {
        // A click has no hand in it: anything but a narrow spread is noise in the room.
        if let measured = Timing.analyse(hits, notesPerBeat: 1, minimum: isTouching ? Calibration.touchHitsNeeded : Timing.minimumHits),
            !isTouching || measured.spreadMs <= Calibration.touchSpreadMs,
            let first = hits.first, Calibration.validBeats(hits),
            let residual = Calibration.residual(measured.offsetMs, previous: correctionMs, msPerBeat: first.msPerBeat) {
            calibrationSucceeded = Calibration.store(
                offsetMs: residual, spreadMs: measured.spreadMs, hits: measured.hits,
                previous: correctionMs, route: route, needed: isTouching ? Calibration.touchHitsNeeded : Calibration.hitsNeeded,
                in: defaults)
            if calibrationSucceeded == true {
                Calibration.remember(route: route, name: headphoneName ?? "Headphones", measured: isTouching, in: defaults)
            }
        } else {
            calibrationSucceeded = false
        }
        stop()
        refreshCalibration()
    }

    /// Forgets what was measured for the headphones in use.
    func clearCalibration() {
        if let key = currentOutput.key { Calibration.clear(route: key, in: defaults) }
        calibrationSucceeded = nil
        refreshCalibration()
    }

    /// What the headphones in use call themselves.
    var headphoneName: String? {
        if isSimulated { return "Demo headphones" }
        #if os(iOS)
        return AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName
        #else
        return nil
        #endif
    }

    /// How long after it is scheduled the click reaches the drummer, so the page can move
    /// with what is heard.
    var heardDelay: Double {
        #if os(iOS)
        guard !isSimulated else { return 0 }
        return AVAudioSession.sharedInstance().outputLatency + (calibrationMs ?? 0) / 1000
        #else
        return 0
        #endif
    }

    private var currentOutput: Output {
        if isSimulated { return .headphones("demo", wireless: false) }
        #if os(iOS)
        // Classify and identify the same port from a single route snapshot.
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if ProcessInfo.processInfo.arguments.contains("-listenOnSpeaker") {
            return .headphones("test-speaker", wireless: false)
        }
        guard !outputs.isEmpty else { return .unsettled }
        for output in outputs {
            let wireless = [AVAudioSession.Port.bluetoothA2DP, .bluetoothLE, .bluetoothHFP].contains(output.portType)
            if wireless || [.headphones, .usbAudio, .lineOut].contains(output.portType) {
                return .headphones("\(output.portType.rawValue).\(output.uid)", wireless: wireless)
            }
        }
        #endif
        return .speaker
    }

    private func settledOutput() async -> Output {
        let output = currentOutput
        guard output == .unsettled else { return output }
        try? await Task.sleep(for: .milliseconds(250))
        return currentOutput
    }

    /// Looks up the calibration of whatever is plugged in or paired now.
    func refreshCalibration() {
        let current = currentOutput.key
        if current != route { calibrationSucceeded = nil }
        calibrationMs = current.flatMap { Calibration.correction(for: $0, in: defaults) }
    }

    func observeCalibration() async {
        refreshCalibration()
        #if os(iOS)
        guard !isSimulated else { return }
        let changes = NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification).map { _ in () }
        for await _ in changes {
            if currentOutput == .unsettled { _ = await settledOutput() }
            guard !Task.isCancelled else { return }
            refreshCalibration()
        }
        #endif
    }

    /// The steady drummer, following a guided session from exercise to exercise.
    private func simulateProgram(_ metronome: Metronome) {
        var random = SeededGenerator(seed: 11)
        task = Task { [weak self] in
            var last = -1.0
            var at = (block: -1, bar: -1)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(12))
                guard let self, !Task.isCancelled else { return }
                guard metronome.isPlaying else { return self.stop() }
                let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
                guard let position = metronome.programPosition(atHostSeconds: now), !position.bar.isCountIn else { continue }
                if at != (position.bar.block, position.bar.bar) { last = -0.001 }
                at = (position.bar.block, position.bar.bar)
                self.enterBlock(at: now)
                guard let pattern = self.pattern else { continue }
                let start = Double(position.bar.bar * position.bar.beats)
                let ms = 60_000 / Double(position.bar.bpm)
                for note in pattern.notes {
                    // Every time this note comes round within the bar, once passed.
                    var beat = note.start - start.truncatingRemainder(dividingBy: pattern.length)
                    while beat < -0.0005 { beat += pattern.length }
                    while beat < Double(position.bar.beats) - 0.0005 {
                        if beat > last, beat <= position.beat {
                            let late = Double.random(in: -8...7, using: &random) + (note.hand == .left ? 5 : 0)
                            let time = now + (beat - position.beat) * ms / 1000 + late / 1000
                            if note.graces == 1 {
                                self.take(Stroke(time: time, graceMs: 27 + Double.random(in: -5...5, using: &random), graceLevel: 0.35))
                            } else {
                                self.record(atHostSeconds: time)
                            }
                        }
                        beat += pattern.length
                    }
                }
                last = position.beat
            }
        }
    }

    private func simulate(_ metronome: Metronome) {
        var random = SeededGenerator(seed: 7)
        var step = 0
        var beats = 0.0
        var seconds = 1000.0
        var wait = 0.25
        var tempo = metronome.bpm
        var schedule = metronome.scheduleCount
        // The written rhythm if there is one, or plain sixteenths.
        let calibrating = isCalibrating
        let touching = isTouching
        let written = calibrating ? nil : pattern
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(60_000 * wait / Double(tempo))))
                guard let self, !Task.isCancelled else { return }
                guard metronome.isPlaying else { return self.stop() }
                if tempo != metronome.bpm || schedule != metronome.scheduleCount {
                    tempo = metronome.bpm
                    schedule = metronome.scheduleCount
                    step = 0
                    beats = 0
                }
                let note = written.map { $0.notes[step % $0.notes.count] }
                let length = calibrating ? 1 : note?.duration ?? 0.25
                let msPerBeat = 60_000 / Double(tempo)
                // A little ahead all round, with a left hand that trails the right.
                let hand = Double.random(in: -11...9, using: &random) + Double.random(in: -8...4, using: &random)
                    + (note?.hand == .left ? 13 : 0)
                // The click itself, out of a pair of wireless headphones, has no hand in it.
                let late = (calibrating && touching ? 142 + Double.random(in: -1.5...1.5, using: &random) : hand) - self.correctionMs
                // Clock times too, so the take can be read against the written rhythm.
                self.add(TimingHit(
                    beat: beats.truncatingRemainder(dividingBy: 4) + late / msPerBeat, msPerBeat: msPerBeat,
                    hostSeconds: seconds + late / 1000))
                seconds += length * msPerBeat / 1000
                wait = length
                beats += length
                step += 1
            }
        }
    }

    #if os(iOS)
    /// Runs on the audio thread, so it must not belong to the main actor.
    private nonisolated static func tap(
        _ sampleRate: Double, _ continuation: AsyncStream<Heard>.Continuation
    ) -> AVAudioNodeTapBlock {
        let detector = Detector(sampleRate: sampleRate)
        return { buffer, when in
            guard let data = buffer.floatChannelData, when.isHostTimeValid else { return }
            let start = AVAudioTime.seconds(forHostTime: when.hostTime)
            let before = detector.fed
            let samples = UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
            // No list is built here: the audio thread should not allocate.
            detector.process(samples) { onset in
                continuation.yield(.hit(start + Double(onset - before) / sampleRate))
            } attack: { attack in
                continuation.yield(.attack(start + Double(attack.sample - before) / sampleRate, attack.strength))
            }
        }
    }
    #endif
}

/// Holds the detector for the one audio thread that feeds it.
private nonisolated final class Detector: @unchecked Sendable {
    private var detector: OnsetDetector
    private var flams: FlamDetector
    private(set) var fed = 0

    init(sampleRate: Double) {
        detector = OnsetDetector(sampleRate: sampleRate)
        flams = FlamDetector(sampleRate: sampleRate)
    }

    func process(_ samples: UnsafeBufferPointer<Float>, onset: (Int) -> Void, attack: (Attack) -> Void) {
        // In steps this short the two report nearly in the order things happened.
        for start in stride(from: 0, to: samples.count, by: 96) {
            let part = UnsafeBufferPointer(rebasing: samples[start..<min(samples.count, start + 96)])
            detector.process(part, onset: onset)
            flams.process(part, attack: attack)
        }
        fed += samples.count
    }
}
