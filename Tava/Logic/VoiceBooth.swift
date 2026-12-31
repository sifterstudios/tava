import AVFoundation

/// Speaks the names and the counts of a guided session. Words are rendered to samples ahead
/// of time, so they can be laid on the beat instead of being started near it.
final class VoiceBooth {
    private var clips: [String: VoiceClip] = [:]
    private var pending: [String: Task<VoiceClip?, Never>] = [:]
    /// Kept while it renders: letting it go ends the rendering.
    private let synthesizer = AVSpeechSynthesizer()
    private let render: ((String) async -> VoiceClip?)?

    static let counts = ["One", "Two", "Three", "Four", "Five", "Six", "Seven"]

    /// `render` replaces the system voice in tests.
    init(render: ((String) async -> VoiceClip?)? = nil) {
        self.render = render
    }

    /// Words that are ready now. A line that is not is left out rather than said late.
    func clip(_ text: String) -> VoiceClip? { clips[text] }

    /// Renders what is not ready yet, in order.
    func prepare(_ lines: [String]) async {
        for line in lines where clips[line] == nil {
            guard !Task.isCancelled else { return }
            let task = pending[line] ?? Task { await (render ?? speak)(line).map(Self.trimmed) }
            pending[line] = task
            if let clip = await task.value { clips[line] = clip }
            pending[line] = nil
        }
    }

    /// The best English voice on the device. Better ones can be downloaded in the system's
    /// Accessibility settings, and are then used by themselves.
    static let voice: AVSpeechSynthesisVoice? = {
        let english = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice)
        }
        let best = english.map(\.quality.rawValue).max() ?? 0
        guard best > AVSpeechSynthesisVoiceQuality.default.rawValue else { return AVSpeechSynthesisVoice(language: "en-US") }
        return english.filter { $0.quality.rawValue == best }.min { $0.identifier < $1.identifier }
    }()

    private func speak(_ line: String) async -> VoiceClip? {
        let utterance = AVSpeechUtterance(string: line)
        utterance.voice = Self.voice
        // Brisk: there is a bar or two to say it in.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.08
        let (stream, continuation) = AsyncStream<VoiceClip>.makeStream()
        // Called on a thread of the system's choosing.
        synthesizer.write(utterance) { @Sendable buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else {
                continuation.finish()
                return
            }
            continuation.yield(VoiceClip(samples: Self.samples(of: buffer), sampleRate: buffer.format.sampleRate))
        }
        // A voice that never answers must not hold up the ones after it.
        let timeout = Task {
            try? await Task.sleep(for: .seconds(4))
            continuation.finish()
        }
        defer { timeout.cancel() }
        var all: VoiceClip?
        for await part in stream {
            if all == nil { all = part } else { all?.samples += part.samples }
        }
        return all
    }

    private nonisolated static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        let count = Int(buffer.frameLength)
        if let floats = buffer.floatChannelData { return Array(UnsafeBufferPointer(start: floats[0], count: count)) }
        if let words = buffer.int16ChannelData {
            return UnsafeBufferPointer(start: words[0], count: count).map { Float($0) / 32768 }
        }
        if let words = buffer.int32ChannelData {
            return UnsafeBufferPointer(start: words[0], count: count).map { Float($0) / 2_147_483_648 }
        }
        return []
    }

    /// Cuts the silence at both ends, so a word starts on its beat, and evens the level.
    static func trimmed(_ clip: VoiceClip) -> VoiceClip {
        let peak = clip.samples.reduce(0) { max($0, abs($1)) }
        guard peak > 0.001, let first = clip.samples.firstIndex(where: { abs($0) > peak * 0.06 }),
            let last = clip.samples.lastIndex(where: { abs($0) > peak * 0.02 }) else { return clip }
        let gain = 0.8 / peak
        return VoiceClip(samples: clip.samples[first...last].map { $0 * gain }, sampleRate: clip.sampleRate)
    }
}
