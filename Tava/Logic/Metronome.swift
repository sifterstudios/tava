import AVFoundation
import Observation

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
    }

    /// A stretch of the scheduled audio played at one tempo.
    private struct Segment {
        var start: AVAudioFramePosition
        var bpm: Int
        var framesPerBeat: Double
        var barFrames: AVAudioFramePosition
    }

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var isWired = false
    @ObservationIgnored private var click: AVAudioPCMBuffer?
    @ObservationIgnored private var segments: [Segment] = []
    @ObservationIgnored private var trainerTask: Task<Void, Never>?
    @ObservationIgnored private var taps: [Date] = []
    @ObservationIgnored private var interruptionTask: Task<Void, Never>?
    @ObservationIgnored private var configurationTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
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

    func followSessionTempo(_ tempo: Int?) {
        if let tempo {
            setBPM(tempo)
        } else if isPlaying {
            stop()
        }
    }

    /// Sets the tempo by hand. This ends a running tempo trainer.
    func setBPM(_ value: Int) {
        let clamped = Self.clamp(value)
        guard clamped != bpm else { return }
        endTrainer()
        bpm = clamped
        defaults.set(clamped, forKey: "metronome.bpm")
        restartIfPlaying()
    }

    func setBeatsPerBar(_ value: Int) {
        guard value != beatsPerBar, (1...12).contains(value) else { return }
        beatsPerBar = value
        defaults.set(value, forKey: "metronome.beats")
        setAccents(Self.fit(accents, to: value))
    }

    /// Steps one beat through normal, accented and silent.
    func cycleAccent(beat: Int) {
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
        guard value != subdivision else { return }
        subdivision = value
        defaults.set(value.rawValue, forKey: "metronome.subdivision")
        restartIfPlaying()
    }

    // MARK: Tempo trainer

    /// Raises the tempo by `step` every `bars` bars until it reaches `target`, starting the
    /// click if needed. The whole ramp is scheduled as audio, so every change lands exactly
    /// on a bar line.
    func startTrainer(to target: Int, step: Int, bars: Int) {
        let target = Self.clamp(target)
        guard target > bpm, step > 0, bars > 0 else { return }
        trainer = Trainer(target: target, step: step, bars: bars)
        if isPlaying {
            restartIfPlaying()
        } else {
            start()
        }
        guard isPlaying else { return endTrainer() }
        trainerTask?.cancel()
        trainerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, let trainer = self.trainer else { return }
                if let playing = self.position()?.segment.bpm, playing != self.bpm {
                    self.bpm = playing
                    self.defaults.set(playing, forKey: "metronome.bpm")
                }
                if self.bpm >= trainer.target {
                    self.trainer = nil
                    return
                }
            }
        }
    }

    /// Stops raising the tempo and keeps the click at the tempo reached.
    func holdTempo() {
        guard trainer != nil else { return }
        endTrainer()
        restartIfPlaying()
    }

    private func endTrainer() {
        trainerTask?.cancel()
        trainerTask = nil
        trainer = nil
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
        endTrainer()
        if isWired { player.stop() }
        if engine.isRunning {
            engine.stop()
        }
        isPlaying = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The beat sounding now, counted from zero, or nil when stopped.
    func currentBeat() -> Int? {
        guard let (segment, frame) = position(), segment.framesPerBeat > 0, segment.barFrames > 0
        else { return nil }
        let inBar = (frame - segment.start) % segment.barFrames
        return min(Int(Double(inBar) / segment.framesPerBeat), beatsPerBar - 1)
    }

    /// Which stretch of the schedule is sounding, read from the audio clock.
    private func position() -> (segment: Segment, frame: AVAudioFramePosition)? {
        guard isPlaying,
            let nodeTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: nodeTime)
        else { return nil }
        let frame = max(0, playerTime.sampleTime)
        guard let segment = segments.last(where: { $0.start <= frame }) else { return nil }
        return (segment, frame)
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
        let tempos = trainer.map { Self.ramp(from: bpm, to: $0.target, step: $0.step) } ?? [bpm]
        var planned: [Segment] = []
        var start: AVAudioFramePosition = 0
        for (index, tempo) in tempos.enumerated() {
            guard let bar = Self.renderBar(
                click: click, bpm: tempo, accents: accents, subdivision: subdivision)
            else { throw CocoaError(.fileReadCorruptFile) }
            let frames = AVAudioFramePosition(bar.frameLength)
            planned.append(Segment(
                start: start, bpm: tempo,
                framesPerBeat: click.format.sampleRate * 60 / Double(tempo), barFrames: frames))
            if index == tempos.count - 1 {
                // The last tempo, or the only one, repeats until stopped.
                player.scheduleBuffer(bar, at: nil, options: .loops)
            } else {
                let bars = trainer?.bars ?? 1
                for _ in 0..<bars {
                    player.scheduleBuffer(bar, at: nil, options: [])
                }
                start += frames * AVAudioFramePosition(bars)
            }
        }
        segments = planned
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
