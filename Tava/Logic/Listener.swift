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

    @ObservationIgnored private var hits: [TimingHit] = []
    @ObservationIgnored private var pendingStart: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var initialSchedule = 0
    @ObservationIgnored private weak var metronome: Metronome?
    @ObservationIgnored private var report: ((TimingResult, Bool) -> Void)?
    /// What the click counts decides the grid. Set directly only where there is no click.
    @ObservationIgnored var subdivision: Subdivision?
    private var countsTriplets: Bool { (subdivision ?? metronome?.subdivision) == .triplet }
    /// What the click counted when the take's first hit came. A take keeps one grid.
    @ObservationIgnored private var takeTriplets: Bool?
    #if os(iOS)
    @ObservationIgnored private let input = AVAudioEngine()
    #endif

    /// Screenshots and UI tests get a steady, slightly early drummer instead of a microphone.
    private let isSimulated: Bool

    init(simulated: Bool = ProcessInfo.processInfo.arguments.contains("-demoData")) {
        isSimulated = simulated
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
                if !isListening { metronome.listener = nil }
            }
        }
        if isSimulated {
            if !metronome.isPlaying { metronome.start() }
            guard metronome.isPlaying else { return }
            self.report = report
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
        guard Self.headphones() != nil else {
            problem = .needsHeadphones
            return
        }
        metronome.start(listening: true)
        guard metronome.isPlaying else {
            problem = .noMicrophone
            return
        }
        // Switching categories can change the route, particularly on Bluetooth.
        guard let wireless = Self.headphones() else {
            metronome.restartForPlaybackOnly()
            problem = .needsHeadphones
            return
        }
        offsetIsReliable = !wireless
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
                // The microphone reports a hit a little late and the click is heard a little
                // after it is scheduled. Take both out before comparing.
                self.record(atHostSeconds: captured - session.inputLatency - session.outputLatency)
            }
        }
        watchRoute(wireless: wireless)
        #endif
    }

    func stop() {
        pendingStart = nil
        metronome?.listener = nil
        guard isListening else { return }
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
        if !hitCount.isMultiple(of: 4) { result = Timing.analyse(hits, triplets: takeTriplets ?? countsTriplets) }
        if let result { report?(result, offsetIsReliable) }
        report = nil
        hits = []
        recent = []
    }

    private func begin() {
        hits = []
        recent = []
        result = nil
        hitCount = 0
        takeTriplets = nil
        initialSchedule = metronome?.scheduleCount ?? 0
        isListening = true
    }

    #if os(iOS)
    private func watchRoute(wireless: Bool) {
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                guard let current = Self.headphones() else {
                    self.stop()
                    self.problem = .needsHeadphones
                    return
                }
                // Do not mix two different latency estimates in one take.
                if current != wireless || !self.input.isRunning {
                    self.stop()
                    return
                }
            }
        }
    }
    #endif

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
            result = nil
            hitCount = 0
        }
        if takeTriplets == nil { takeTriplets = countsTriplets }
        hits.append(hit)
        // Ten minutes of fast sixteenths. Beyond that the oldest hits make room.
        if hits.count > 6000 { hits.removeFirst(hits.count - 6000) }
        hitCount += 1
        if hitCount.isMultiple(of: 4) || result == nil {
            result = Timing.analyse(hits, triplets: takeTriplets ?? countsTriplets)
        }
        // Keep what has been measured even if the app is closed mid-take.
        if hitCount.isMultiple(of: 32), let result { report?(result, offsetIsReliable) }
        // Replot all visible marks when the grid or the wireless centre changes.
        let offset = result?.offsetMs ?? 0
        recent = Timing.deviations(
            Array(hits.suffix(24)), grid: result?.grid ?? Timing.grid(for: hits, triplets: takeTriplets ?? countsTriplets), around: offset
        ).map { offsetIsReliable ? $0 : $0 - offset }
    }

    private func simulate(_ metronome: Metronome) {
        var random = SeededGenerator(seed: 7)
        var step = 0
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(15_000 / max(metronome.bpm, 30))))
                guard let self, !Task.isCancelled else { return }
                guard metronome.isPlaying else { return self.stop() }
                let msPerBeat = 60_000 / Double(metronome.bpm)
                let late = Double.random(in: -11...9, using: &random) + Double.random(in: -8...4, using: &random)
                self.add(TimingHit(beat: Double(step % 16) / 4 + late / msPerBeat, msPerBeat: msPerBeat))
                step += 1
            }
        }
    }

    #if os(iOS)
    /// Nil on the speaker or the earpiece. Otherwise whether the headphones are wireless.
    private static func headphones() -> Bool? {
        // For trying the microphone path where no headphones can be plugged in, such as the
        // simulator. The click then counts as hits, so the numbers mean nothing.
        if ProcessInfo.processInfo.arguments.contains("-listenOnSpeaker") { return false }
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        if outputs.contains(where: { [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP].contains($0) }) { return true }
        if outputs.contains(where: { [.headphones, .usbAudio, .lineOut].contains($0) }) { return false }
        return nil
    }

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
