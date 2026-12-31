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
    static func analyse(_ hits: [TimingHit], pattern: RhythmPattern, anchor: TimingHit? = nil) -> NoteTiming? {
        guard pattern.length > 0, pattern.notes.count > 1, let last = hits.last else { return nil }
        let msPerBeat = last.msPerBeat
        let run = Array(hits.reversed().prefix { $0.msPerBeat == msPerBeat && $0.hostSeconds != nil }.reversed())
        guard let first = anchor?.msPerBeat == msPerBeat ? anchor : run.first, let origin = first.hostSeconds
        else { return nil }
        let startBeat = (first.beat * 2).rounded() / 2
        // A hit belongs to the nearest note, but only within half the gap to the note's
        // closest neighbour: further out it could as well be the neighbour played badly.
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
            guard let seconds = hit.hostSeconds, seconds >= origin else { continue }
            let played = first.beat - startBeat + (seconds - origin) * 1000 / msPerBeat
            furthest = max(furthest, played)
            var position = played.truncatingRemainder(dividingBy: pattern.length)
            if position < 0 { position += pattern.length }
            var best = 0
            var bestDistance = Double.infinity
            for (index, start) in starts.enumerated() {
                // The first note is also the one just past the end of the pattern.
                for candidate in [start, start + pattern.length, start - pattern.length] {
                    let distance = position - candidate
                    if abs(distance) < abs(bestDistance) {
                        bestDistance = distance
                        best = index
                    }
                }
            }
            if abs(bestDistance) < reach[best] {
                heard[best].append(bestDistance * msPerBeat)
            }
        }

        let cycles = Int(furthest / pattern.length) + 1
        let notes = heard.enumerated().map { index, offsets in
            NoteResult(
                note: index, hits: offsets.count,
                offsetMs: offsets.count >= minimumHitsPerNote ? median(offsets.sorted()) : nil)
        }
        guard notes.contains(where: { $0.offsetMs != nil }) else { return nil }
        func hand(_ hand: Hand) -> Double? {
            let offsets = zip(pattern.notes, notes).compactMap { $0.hand == hand ? $1.offsetMs : nil }
            return offsets.isEmpty ? nil : offsets.reduce(0, +) / Double(offsets.count)
        }
        return NoteTiming(notes: notes, rightMs: hand(.right), leftMs: hand(.left), cycles: cycles)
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
    /// Larger than this is not latency but a drummer on the wrong beat.
    static let limitMs = 250.0

    private static func key(_ route: String) -> String { "calibration." + route }

    /// The correction for a pair of headphones, in milliseconds. Nil when never calibrated.
    static func correction(for route: String, in defaults: UserDefaults = .standard) -> Double? {
        defaults.object(forKey: key(route)) as? Double
    }

    /// Stores what a calibration take found: the drummer aimed at the click and landed
    /// `offsetMs` from it, with the correction that was already in use.
    @discardableResult
    static func store(
        offsetMs: Double, spreadMs: Double, hits: Int, previous: Double, route: String, in defaults: UserDefaults = .standard
    ) -> Bool {
        let correction = previous + offsetMs
        guard hits >= hitsNeeded, spreadMs <= maximumSpreadMs, abs(correction) <= limitMs else { return false }
        defaults.set(correction, forKey: key(route))
        return true
    }

    static func clear(route: String, in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(route))
    }
}
