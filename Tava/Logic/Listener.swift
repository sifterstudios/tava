import AVFoundation
import Observation

/// Listens to the drummer through the microphone while the click plays, and measures how
/// tightly the hits sit against it. Only the time of each hit is kept; no sound is stored
/// and nothing leaves the device.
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
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var schedule = 0
    @ObservationIgnored private var ignoreUntil = 0.0
    @ObservationIgnored private weak var metronome: Metronome?
    @ObservationIgnored private var report: ((TimingResult, Bool) -> Void)?
    #if os(iOS)
    @ObservationIgnored private let input = AVAudioEngine()
    #endif

    /// Screenshots and UI tests get a steady, slightly early drummer instead of a microphone.
    static let isSimulated = ProcessInfo.processInfo.arguments.contains("-demoData")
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
        with metronome: Metronome, entry: PracticeEntry? = nil,
        report: ((TimingResult, Bool) -> Void)? = nil
    ) async {
        guard !isListening else { return }
        problem = nil
        self.metronome = metronome
        self.report = report
        if Self.isSimulated {
            if !metronome.isPlaying { metronome.start() }
            begin()
            simulate(metronome)
            return
        }
        #if os(iOS)
        guard await AVAudioApplication.requestRecordPermission() else {
            problem = .microphoneDenied
            return
        }
        guard let wireless = Self.headphones() else {
            problem = .needsHeadphones
            return
        }
        offsetIsReliable = !wireless
        // The audio session has to change, which means restarting the click.
        let ramp = metronome.trainer
        metronome.stop()
        metronome.listens = true
        metronome.start()
        if let ramp {
            metronome.startTrainer(to: ramp.target, step: ramp.step, bars: ramp.bars, entry: entry)
        }
        guard metronome.isPlaying else {
            metronome.listens = false
            return
        }
        let node = input.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            metronome.listens = false
            problem = .noMicrophone
            return
        }
        let (stream, continuation) = AsyncStream<Double>.makeStream()
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(format.sampleRate, continuation))
        do {
            try input.start()
        } catch {
            node.removeTap(onBus: 0)
            metronome.listens = false
            problem = .noMicrophone
            return
        }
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
        #endif
        watchClick(metronome)
    }

    func stop() {
        guard isListening else { return }
        task?.cancel()
        task = nil
        watch?.cancel()
        watch = nil
        #if os(iOS)
        if !Self.isSimulated {
            input.inputNode.removeTap(onBus: 0)
            input.stop()
        }
        #endif
        // The click keeps its session until it next starts; restarting it now would be heard.
        metronome?.listens = false
        isListening = false
        if let result { report?(result, offsetIsReliable) }
        report = nil
    }

    private func begin() {
        hits = []
        recent = []
        result = nil
        hitCount = 0
        ignoreUntil = 0
        schedule = metronome?.scheduleCount ?? 0
        isListening = true
    }

    /// The take ends with the click: without it there is nothing to compare with. It also
    /// ends when the headphones go.
    private func watchClick(_ metronome: Metronome) {
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                if !metronome.isPlaying { self.stop() }
                #if os(iOS)
                // Headphones pulled out mid-take: the click is now in the room.
                if !Self.isSimulated, Self.headphones() == nil {
                    self.stop()
                    self.problem = .needsHeadphones
                }
                #endif
            }
        }
    }

    private func record(atHostSeconds seconds: Double) {
        guard let metronome else { return }
        // A tempo change restarts the click's clock. Hits around it cannot be placed.
        if metronome.scheduleCount != schedule {
            schedule = metronome.scheduleCount
            ignoreUntil = seconds + 0.3
        }
        guard seconds >= ignoreUntil, let pulse = metronome.pulse(atHostSeconds: seconds) else { return }
        add(TimingHit(beat: pulse.beat, msPerBeat: pulse.msPerBeat))
    }

    func add(_ hit: TimingHit) {
        hits.append(hit)
        // Ten minutes of fast sixteenths. Beyond that the oldest hits make room.
        if hits.count > 6000 { hits.removeFirst(hits.count - 6000) }
        hitCount += 1
        let grid = result?.grid ?? 4
        if hits.count % 4 == 0 || result == nil {
            result = Timing.analyse(hits)
        }
        // Keep what has been measured even if the app is closed mid-take.
        if hits.count % 32 == 0, let result { report?(result, offsetIsReliable) }
        let centre = result?.offsetMs ?? 0
        recent = Array((recent + [Timing.deviations([hit], grid: grid)[0] - (offsetIsReliable ? 0 : centre)]).suffix(24))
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
            for onset in detector.process(samples) {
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

    func process(_ samples: UnsafeBufferPointer<Float>) -> [Int] {
        defer { fed += samples.count }
        return detector.process(samples)
    }
}
