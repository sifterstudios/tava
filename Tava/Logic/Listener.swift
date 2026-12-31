import AVFoundation
import Observation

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
    private var countsTriplets: Bool { (subdivision ?? metronome?.subdivision) == .triplet }
    /// What the click counted when the take's first hit came. A take keeps one grid.
    @ObservationIgnored private var takeTriplets: Bool?
    #if os(iOS)
    @ObservationIgnored private let input = AVAudioEngine()
    #endif

    /// Screenshots and UI tests get a steady, slightly early drummer instead of a microphone.
    private let isSimulated: Bool
    private let defaults: UserDefaults

    init(simulated: Bool = Demo.isOn, defaults: UserDefaults = .standard) {
        isSimulated = simulated
        self.defaults = defaults
    }

    private static func requestPermission() async -> Bool {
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
        with metronome: Metronome, requestPermission: @MainActor () async -> Bool = Listener.requestPermission,
        report: ((TimingResult, Bool) -> Void)? = nil
    ) async {
        guard !isListening, pendingStart == nil, !Task.isCancelled else { return }
        let request = UUID()
        pendingStart = request
        problem = nil
        self.metronome = metronome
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
            simulate(metronome)
            return
        }
        #if os(iOS)
        let allowed = await requestPermission()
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
        let (stream, continuation) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(64))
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
            for await captured in stream {
                guard let self, !Task.isCancelled else { return }
                guard self.checkRoute(self.currentOutput) else {
                    if self.isListening { continue }
                    return
                }
                // The microphone reports a hit a little late and the click is heard a little
                // after it is scheduled. Take both out before comparing.
                self.record(
                    atHostSeconds: captured - session.inputLatency - session.outputLatency - self.correctionMs / 1000)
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
        // Include the last one to three hits since the most recent live reading.
        if !hitCount.isMultiple(of: 4), !isCalibrating {
            result = practiceResult()
        }
        if let pattern, !isCalibrating {
            notes = NoteTiming.analyse(hits, pattern: pattern, anchor: anchor, reliable: offsetIsReliable)
        }
        if !isCalibrating, let result { report?(result, offsetIsReliable) }
        report = nil
        hits = []
        recent = []
        if isCalibrating {
            // A calibration is not a take: leave nothing of it on screen.
            isCalibrating = false
            result = nil
            hitCount = 0
        }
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
            anchor = hit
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
            if hitCount >= Calibration.hitsNeeded { finishCalibration() }
            return
        }
        if hitCount.isMultiple(of: 4) || result == nil {
            result = practiceResult()
        }
        if let pattern, hitCount.isMultiple(of: 8) {
            notes = NoteTiming.analyse(hits, pattern: pattern, anchor: anchor, reliable: offsetIsReliable)
        }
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
        with metronome: Metronome, requestPermission: @MainActor () async -> Bool = Listener.requestPermission
    ) async {
        guard !isListening, pendingStart == nil, !Task.isCancelled else { return }
        calibrationSucceeded = nil
        // Beyond half a beat, latency looks like an early hit on the following beat.
        guard metronome.bpm <= Calibration.maximumBPM, metronome.trainer == nil else {
            problem = .calibrationTempo
            return
        }
        hitCount = 0
        result = nil
        notes = nil
        isCalibrating = true
        await start(with: metronome, requestPermission: requestPermission)
    }

    private func finishCalibration() {
        if let result, let first = hits.first, Calibration.validBeats(hits),
            let residual = Calibration.residual(result.offsetMs, previous: correctionMs, msPerBeat: first.msPerBeat) {
            calibrationSucceeded = Calibration.store(
                offsetMs: residual, spreadMs: result.spreadMs, hits: result.hits,
                previous: correctionMs, route: route, in: defaults)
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
                let late = Double.random(in: -11...9, using: &random) + Double.random(in: -8...4, using: &random)
                    + (note?.hand == .left ? 13 : 0) - self.correctionMs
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
        _ sampleRate: Double, _ continuation: AsyncStream<Double>.Continuation
    ) -> AVAudioNodeTapBlock {
        let detector = Detector(sampleRate: sampleRate)
        return { buffer, when in
            guard let data = buffer.floatChannelData, when.isHostTimeValid else { return }
            let start = AVAudioTime.seconds(forHostTime: when.hostTime)
            let before = detector.fed
            let samples = UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
            // No list is built here: the audio thread should not allocate.
            detector.process(samples) { onset in
                continuation.yield(start + Double(onset - before) / sampleRate)
            }
        }
    }
    #endif
}

/// Holds the detector for the one audio thread that feeds it.
private nonisolated final class Detector: @unchecked Sendable {
    private var detector: OnsetDetector
    private(set) var fed = 0

    init(sampleRate: Double) {
        detector = OnsetDetector(sampleRate: sampleRate)
    }

    func process(_ samples: UnsafeBufferPointer<Float>, onset: (Int) -> Void) {
        detector.process(samples, onset: onset)
        fed += samples.count
    }
}
