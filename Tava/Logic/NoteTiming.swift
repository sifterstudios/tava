import Foundation

/// How one written note was played over a take: how often it was hit, and where those
/// hits sat against the note's place on the click.
struct NoteResult: Equatable, Sendable, Codable {
    /// The note's place in the pattern.
    var note: Int
    var hits: Int
    /// The middle of the hits, in milliseconds from where the note belongs. Negative is
    /// ahead of the click. Nil when the note was not hit often enough to say.
    var offsetMs: Double?
}

/// A take read against the notation: each note, each hand, and the note furthest out.
struct NoteTiming: Equatable, Sendable, Codable {
    var notes: [NoteResult]
    /// Where each hand sat on average, when the pattern uses both and both were heard.
    var rightMs: Double?
    var leftMs: Double?
    /// Times through the pattern that were heard.
    var cycles: Int
    /// True when the marks compare notes with each other, without a trusted click.
    var isRelative: Bool?
    /// How the flams were played, when the pattern has any.
    var flams: FlamReading?

    func description(of ms: Double) -> String {
        guard isRelative == true else { return Timing.offsetText(ms) }
        let amount = Int(abs(ms).rounded())
        if amount == 0 { return "at the take’s average" }
        return "\(amount) ms \(ms < 0 ? "earlier" : "later") than the take’s average"
    }

    /// The note furthest from its place, if any is out by more than `tolerance`.
    func worst(beyond tolerance: Double = NoteTiming.tolerance) -> NoteResult? {
        notes.filter { abs($0.offsetMs ?? 0) > tolerance }.max { abs($0.offsetMs ?? 0) < abs($1.offsetMs ?? 0) }
    }

    /// How far the left hand trails the right, in milliseconds. Negative when it leads.
    var leftBehindRightMs: Double? {
        guard let rightMs, let leftMs else { return nil }
        return leftMs - rightMs
    }

    /// The same reading with its average taken out: what is left when the click's own
    /// delay is unknown, which is how the notes and hands sit against each other.
    var centred: NoteTiming {
        let offsets = notes.compactMap(\.offsetMs)
        guard !offsets.isEmpty else { return self }
        let mean = offsets.reduce(0, +) / Double(offsets.count)
        var copy = self
        copy.isRelative = true
        copy.notes = notes.map { NoteResult(note: $0.note, hits: $0.hits, offsetMs: $0.offsetMs.map { $0 - mean }) }
        copy.rightMs = rightMs.map { $0 - mean }
        copy.leftMs = leftMs.map { $0 - mean }
        return copy
    }

    /// Closer to the click than this counts as on it.
    static let tolerance = 10.0
    /// A note needs this many hits before its middle means anything.
    static let minimumHitsPerNote = 3

    /// Reads a take against a pattern. The pattern is taken to start with the take's first
    /// hit, on the nearest beat or half beat, and to go round without a break from there.
    /// Only the latest stretch at one tempo is read: across a tempo change there is no
    /// telling which note a hit was. `anchor` is that stretch's first hit, when the caller
    /// has kept it after the oldest hits made room.
    static func analyse(
        _ hits: [TimingHit], pattern: RhythmPattern, anchor: TimingHit? = nil, reliable: Bool = true
    ) -> NoteTiming? {
        guard pattern.length.isFinite, pattern.length > 0, pattern.notes.count > 1,
            let last = hits.last, last.msPerBeat.isFinite, last.msPerBeat > 0 else { return nil }
        let msPerBeat = last.msPerBeat
        let run = hits.suffix(from: hits.lastIndex {
            $0.msPerBeat != msPerBeat || $0.hostSeconds == nil
        }.map { $0 + 1 } ?? hits.startIndex)
        // An anchor outside the buffer is useful only when the whole buffer is one run.
        let retained = anchor.flatMap { hit -> TimingHit? in
            guard hit.msPerBeat == msPerBeat, let time = hit.hostSeconds,
                let start = run.first?.hostSeconds, run.count == hits.count || time >= start else { return nil }
            return hit
        }
        guard let first = retained ?? run.first, let origin = first.hostSeconds, origin.isFinite,
            first.beat.isFinite else { return nil }
        // With unknown headphone delay, snapping before centring can rotate the sticking.
        let phase = reliable ? first.beat - (first.beat * 2).rounded() / 2 : 0
        let starts = pattern.notes.map(\.start)
        var reach = [Double](repeating: 0, count: starts.count)
        for index in starts.indices {
            let before = index == 0 ? starts[index] + pattern.length - starts[starts.count - 1] : starts[index] - starts[index - 1]
            let after = index == starts.count - 1 ? pattern.length - starts[index] + starts[0] : starts[index + 1] - starts[index]
            reach[index] = min(before, after) / 2
        }

        var heard = [[Double]](repeating: [], count: starts.count)
        var furthest = 0.0
        for hit in run {
            guard let seconds = hit.hostSeconds, seconds.isFinite, seconds >= origin else { continue }
            let played = phase + (seconds - origin) * 1000 / msPerBeat
            guard played.isFinite else { continue }
            var position = played.truncatingRemainder(dividingBy: pattern.length)
            if position < 0 { position += pattern.length }
            // A half-gap belongs to neither note, including when large host times
            // round a mathematical tie a fraction of a microsecond to either side.
            let epsilon = max(1e-9, (seconds.ulp + origin.ulp) * 1000 / msPerBeat + played.ulp)
            for index in starts.indices {
                var distance = position - starts[index]
                if index == 0, distance > pattern.length / 2 { distance -= pattern.length }
                guard abs(distance) + epsilon < reach[index] else { continue }
                heard[index].append(distance * msPerBeat)
                furthest = max(furthest, ((played - distance - starts[index]) / pattern.length).rounded())
                break
            }
        }

        guard let completed = Int(exactly: furthest), completed < Int.max else { return nil }
        let cycles = completed + 1
        let notes = heard.enumerated().map { index, offsets in
            NoteResult(
                note: index, hits: offsets.count,
                offsetMs: offsets.count >= minimumHitsPerNote ? median(offsets.sorted()) : nil)
        }
        guard notes.contains(where: { $0.offsetMs != nil }) else { return nil }
        func hand(_ hand: Hand) -> Double? {
            // A kit part does not say which hand plays what.
            guard !pattern.isKit else { return nil }
            let offsets = zip(pattern.notes, notes).compactMap { $0.hand == hand ? $1.offsetMs : nil }
            return offsets.isEmpty ? nil : offsets.reduce(0, +) / Double(offsets.count)
        }
        let timing = NoteTiming(notes: notes, rightMs: hand(.right), leftMs: hand(.left), cycles: cycles)
        return reliable ? timing : timing.centred
    }

    private static func median(_ sorted: [Double]) -> Double {
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// How far the click a drummer hears lags what the phone believes, for each pair of
/// headphones. Found by playing along and kept on the device.
enum Calibration {
    /// Clicks to play before a calibration is trusted, and how tight they must be.
    static let hitsNeeded = 24
    static let maximumSpreadMs = 20.0
    /// The same with the headphones held against the phone, where it hears the click itself.
    static let touchHitsNeeded = 8
    static let touchSpreadMs = 6.0
    /// Larger than this is not latency but a drummer on the wrong beat.
    static let limitMs = 250.0

    static let maximumBPM = Int(30_000 / limitMs)

    /// A tight cluster of double triggers or subdivision hits is not one hit per beat.
    static func validBeats(_ hits: [TimingHit]) -> Bool {
        guard let first = hits.first, first.msPerBeat >= 2 * limitMs,
            hits.allSatisfy({ $0.msPerBeat == first.msPerBeat }) else { return false }
        return zip(hits, hits.dropFirst()).allSatisfy { a, b in
            guard let start = a.hostSeconds, let end = b.hostSeconds else { return false }
            return abs((end - start) * 1000 / first.msPerBeat - 1) < 0.5 - 1e-8
        }
    }

    /// The one-beat grid reports the residual nearest to the previous correction.
    /// On redo the residual can wrap by a whole beat. Only the total delay must
    /// be less than half a beat in magnitude, otherwise its sign is ambiguous.
    static func residual(_ measured: Double, previous: Double, msPerBeat: Double) -> Double? {
        guard msPerBeat.isFinite, msPerBeat >= 2 * limitMs else { return nil }
        let total = previous + measured
        let wrapped = total - (total / msPerBeat).rounded() * msPerBeat
        guard abs(wrapped) < msPerBeat / 2 - 1e-8 else { return nil }
        return wrapped - previous
    }

    private static func key(_ route: String) -> String { "calibration." + route }

    /// The correction for a pair of headphones, in milliseconds. Nil when never calibrated.
    static func correction(for route: String, in defaults: UserDefaults = .standard) -> Double? {
        defaults.object(forKey: key(route)) as? Double
    }

    /// Stores what a calibration take found: the drummer aimed at the click and landed
    /// `offsetMs` from it, with the correction that was already in use.
    @discardableResult
    static func store(
        offsetMs: Double, spreadMs: Double, hits: Int, previous: Double, route: String,
        needed: Int = hitsNeeded, in defaults: UserDefaults = .standard
    ) -> Bool {
        let correction = previous + offsetMs
        guard hits >= needed, (0...maximumSpreadMs).contains(spreadMs), abs(correction) <= limitMs else { return false }
        defaults.set(correction, forKey: key(route))
        return true
    }

    static func clear(route: String, in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(route))
        defaults.removeObject(forKey: noteKey(route))
    }

    // MARK: Known headphones

    /// A pair of headphones Tava has learned.
    struct Headphones: Identifiable, Equatable, Sendable {
        var route: String
        var name: String
        var delayMs: Double
        /// Measured from the click itself, not from playing along.
        var isMeasured: Bool
        var id: String { route }
    }

    private static func noteKey(_ route: String) -> String { "headphones." + route }

    static func remember(route: String, name: String, measured: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(["name": name, "measured": measured ? "1" : "0"], forKey: noteKey(route))
    }

    /// Every pair with a correction, by name. Pairs from before names were kept show as such.
    static func known(in defaults: UserDefaults = .standard) -> [Headphones] {
        defaults.dictionaryRepresentation().compactMap { entry, value in
            guard entry.hasPrefix("calibration."), let delay = value as? Double else { return nil }
            let route = String(entry.dropFirst("calibration.".count))
            let note = defaults.dictionary(forKey: noteKey(route)) as? [String: String]
            return Headphones(route: route, name: note?["name"] ?? "Headphones", delayMs: delay, isMeasured: note?["measured"] == "1")
        }.sorted { ($0.name, $0.route) < ($1.name, $1.route) }
    }
}
