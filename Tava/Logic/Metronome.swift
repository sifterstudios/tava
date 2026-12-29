import AVFoundation
import Observation

/// A metronome that plays one pre-rendered bar in a loop, so the beat spacing is exact to
/// the audio sample and does not depend on timers.
@Observable
final class Metronome {
    static let bpmRange = 30...300

    private(set) var bpm: Int
    private(set) var beatsPerBar: Int
    private(set) var accentFirstBeat: Bool
    private(set) var sound: ClickSound
    private(set) var isPlaying = false

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var isWired = false
    @ObservationIgnored private var click: AVAudioPCMBuffer?
    @ObservationIgnored private var framesPerBeat: Double = 0
    @ObservationIgnored private var barFrames: AVAudioFramePosition = 0
    @ObservationIgnored private var taps: [Date] = []
    @ObservationIgnored private var interruptionTask: Task<Void, Never>?
    @ObservationIgnored private var configurationTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedBPM = defaults.integer(forKey: "metronome.bpm")
        bpm = storedBPM == 0 ? 100 : Self.clamp(storedBPM)
        let storedBeats = defaults.integer(forKey: "metronome.beats")
        beatsPerBar = (1...12).contains(storedBeats) ? storedBeats : 4
        accentFirstBeat = defaults.object(forKey: "metronome.accent") as? Bool ?? true
        sound = ClickSound(rawValue: defaults.string(forKey: "metronome.sound") ?? "") ?? .wood
    }

    static func clamp(_ bpm: Int) -> Int {
        min(max(bpm, bpmRange.lowerBound), bpmRange.upperBound)
    }

    // MARK: Settings

    func followSessionTempo(_ tempo: Int?) {
        if let tempo {
            setBPM(tempo)
        } else if isPlaying {
            stop()
        }
    }

    func setBPM(_ value: Int) {
        let clamped = Self.clamp(value)
        guard clamped != bpm else { return }
        bpm = clamped
        defaults.set(clamped, forKey: "metronome.bpm")
        restartIfPlaying()
    }

    func setBeatsPerBar(_ value: Int) {
        guard value != beatsPerBar, (1...12).contains(value) else { return }
        beatsPerBar = value
        defaults.set(value, forKey: "metronome.beats")
        restartIfPlaying()
    }

    func setAccentFirstBeat(_ value: Bool) {
        guard value != accentFirstBeat else { return }
        accentFirstBeat = value
        defaults.set(value, forKey: "metronome.accent")
        restartIfPlaying()
    }

    func setSound(_ value: ClickSound) {
        guard value != sound else { return }
        sound = value
        click = nil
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

    func start() {
        guard !isPlaying else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // Mixing lets the click play over a backing track from another app.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let click = try loadClick()
            if !isWired {
                engine.attach(player)
                isWired = true
            }
            engine.connect(player, to: engine.mainMixerNode, format: click.format)
            if !engine.isRunning {
                try engine.start()
            }
            try schedule(click)
            player.play()
            isPlaying = true
            observeInterruptions()
        } catch {
            stop()
        }
    }

    func stop() {
        interruptionTask?.cancel()
        interruptionTask = nil
        configurationTask?.cancel()
        configurationTask = nil
        if isWired { player.stop() }
        if engine.isRunning {
            engine.stop()
        }
        isPlaying = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The beat sounding now, counted from zero, or nil when stopped.
    func currentBeat() -> Int? {
        guard isPlaying, framesPerBeat > 0, barFrames > 0,
            let nodeTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let frame = ((playerTime.sampleTime % barFrames) + barFrames) % barFrames
        return min(Int(Double(frame) / framesPerBeat), beatsPerBar - 1)
    }

    private func restartIfPlaying() {
        guard isPlaying else { return }
        // A route change can stop the engine before its notification reaches the main actor.
        guard engine.isRunning else { return stop() }
        do {
            let click = try loadClick()
            player.stop()
            try schedule(click)
            player.play()
        } catch {
            stop()
        }
    }

    private func schedule(_ click: AVAudioPCMBuffer) throws {
        guard let bar = Self.renderBar(
            click: click, bpm: bpm, beats: beatsPerBar, accentFirstBeat: accentFirstBeat)
        else { throw CocoaError(.fileReadCorruptFile) }
        framesPerBeat = click.format.sampleRate * 60 / Double(bpm)
        barFrames = AVAudioFramePosition(bar.frameLength)
        player.scheduleBuffer(bar, at: nil, options: .loops)
    }

    /// One bar of clicks with silence between them.
    static func renderBar(
        click: AVAudioPCMBuffer, bpm: Int, beats: Int, accentFirstBeat: Bool
    ) -> AVAudioPCMBuffer? {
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
        for beat in 0..<beats {
            let offset = Int((framesPerBeat * Double(beat)).rounded())
            let length = min(Int(click.frameLength), Int(total) - offset)
            guard length > 0 else { continue }
            let gain: Float = (accentFirstBeat && beat != 0) ? 0.5 : 1
            for channel in 0..<channels {
                for frame in 0..<length {
                    target[channel][offset + frame] = source[channel][frame] * gain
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
    }
}
