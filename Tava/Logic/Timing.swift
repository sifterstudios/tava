import Foundation

/// Finds the moment each drum hit starts in a stream of microphone samples.
///
/// It looks at how fast the signal changes rather than how loud it is, so the long ring of
/// a tom or a cymbal does not hide the next stroke. Nothing is kept but the hit times.
nonisolated struct OnsetDetector: Sendable {
    let sampleRate: Double
    /// Samples per analysis step, about two milliseconds.
    private let hop: Int
    /// Hits closer together than this are one hit: 35 ms is faster than a clean double.
    private let refractory: Int
    private let decay: Float
    private let rise: Float
    private let levelScale: Float

    private var previous: Float = 0
    private var window: [Float] = []
    private var envelope: Float = 0
    private var floor: Float = 0.001
    private var sinceOnset: Int
    private var position = 0

    /// - Parameters:
    ///   - rise: how many times louder than what is still ringing a new attack must be.
    ///   - decaySeconds: how fast the memory of the last attack fades. Set from recordings
    ///     of snare rudiments where a 60 ms decay hid the second stroke of fast doubles.
    init(sampleRate: Double, rise: Float = 2, decaySeconds: Double = 0.03, refractorySeconds: Double = 0.035) {
        self.sampleRate = sampleRate
        self.rise = rise
        // Above the 48 kHz calibration rate the same attack spans more, smaller
        // sample differences. Keep its level at the calibrated scale. At lower
        // rates the input has already lost high frequencies, so keep the sensitivity.
        levelScale = Float(max(1, sampleRate / 48_000))
        hop = max(16, Int(sampleRate * 0.002))
        refractory = Int(sampleRate * refractorySeconds)
        decay = Float(exp(-Double(max(16, Int(sampleRate * 0.002))) / (sampleRate * decaySeconds)))
        sinceOnset = Int(sampleRate)
        window.reserveCapacity(hop)
    }

    /// Feeds the next samples and returns where hits start, counted in samples from the
    /// first sample ever fed.
    mutating func process(_ samples: UnsafeBufferPointer<Float>) -> [Int] {
        var onsets: [Int] = []
        process(samples) { onsets.append($0) }
        return onsets
    }

    /// The same without building a list, for the audio thread.
    mutating func process(_ samples: UnsafeBufferPointer<Float>, onset: (Int) -> Void) {
        for sample in samples {
            // The change from one sample to the next: large in a stick attack, small in a ring.
            window.append(abs(sample - previous))
            previous = sample
            position += 1
            guard window.count == hop else { continue }

            // The average over the step, not its peak: steadier on noisy sound such as a
            // snare's wires or a cymbal, so the next stroke is judged against the sound
            // itself and not against one stray spike.
            let level = window.reduce(0, +) / Float(hop) * levelScale
            if level > max(0.004, floor * 4), level > envelope * rise, sinceOnset >= refractory {
                let peak = window.max() ?? 0
                let first = window.firstIndex { $0 >= peak * 0.3 } ?? 0
                onset(position - hop + first)
                sinceOnset = hop - first
            } else {
                sinceOnset += hop
            }
            envelope = max(level, envelope * decay)
            // The quietest the room gets: drops at once, creeps up slowly.
            floor = level < floor ? max(level, 0.00002) : floor * 1.0005
            window.removeAll(keepingCapacity: true)
        }
    }
}

/// Where one hit fell: its place in the bar, in beats, and how long a beat was then.
struct TimingHit: Equatable, Sendable {
    var beat: Double
    var msPerBeat: Double
    /// Consecutive microphone hits can straddle a bar line or even several bars.
    var hostSeconds: Double? = nil
    /// Signed distance to the actual written stroke, when notation is available.
    var writtenOffsetMs: Double? = nil
}

struct TimingResult: Equatable, Sendable {
    var hits: Int
    /// Zero for a reading that spans more than one tempo.
    var bpm: Int
    /// Notes per beat. Written grids span quarters through thirty-seconds.
    /// Free playing uses 4, 3 or 6 from the click. Calibration always uses 1.
    var grid: Int
    /// Where the hits sit against the click, in milliseconds. Negative is ahead of it.
    var offsetMs: Double
    /// How much the hits scatter around that, in milliseconds. Small is tight.
    var spreadMs: Double
    /// 0 to 100 from the spread alone: 100 is machine-tight, 0 is a scatter of 40 ms or more.
    var score: Int
}

enum Timing {
    /// Fewer hits than this say too little.
    static let minimumHits = 16

    /// The grid to judge by. It comes from what the click is set to, never from which grid
    /// the hits happen to fit: loose sixteenths fit a sextuplet grid rather well.
    static func grid(for hits: [TimingHit], triplets: Bool) -> Int {
        guard triplets else { return 4 }
        // More than four and a half notes to the beat is sextuplets.
        let gaps = zip(hits, hits.dropFirst()).compactMap { previous, next -> Double? in
            // A gap spanning a tempo step has no single beat length.
            guard previous.msPerBeat == next.msPerBeat else { return nil }
            if let from = previous.hostSeconds, let to = next.hostSeconds {
                return (to - from) * 1000 / next.msPerBeat
            }
            return next.beat - previous.beat
        }.filter { $0 > 0 }.sorted()
        // Allow for subtraction of large host timestamps at exactly 4.5 notes per beat.
        return !gaps.isEmpty && median(gaps) < 1 / 4.5 - 1e-8 ? 6 : 3
    }

    /// How far each hit is from its grid line, in milliseconds. Negative is early. A player
    /// who sits steadily `around` some offset has every hit measured from the same line,
    /// also when that offset is close to half-way between two lines.
    static func deviations(_ hits: [TimingHit], grid: Int, around offsetMs: Double = 0) -> [Double] {
        hits.map { hit in
            if let offset = hit.writtenOffsetMs { return offset }
            let cell = hit.msPerBeat / Double(grid)
            let steps = hit.beat * Double(grid)
            let nearest = (steps - steps.rounded()) * cell
            return nearest - ((nearest - offsetMs) / cell).rounded() * cell
        }
    }

    /// `triplets` says the click is counting triplets, so that is what is being played.
    /// `notesPerBeat` fixes the grid instead, for a take where what is played is known.
    static func analyse(_ hits: [TimingHit], triplets: Bool = false, notesPerBeat: Int? = nil, minimum: Int = minimumHits) -> TimingResult? {
        guard hits.count >= minimum, notesPerBeat ?? 1 > 0,
            hits.allSatisfy({ $0.beat.isFinite && $0.msPerBeat.isFinite && $0.msPerBeat > 0 }) else { return nil }
        let grid = notesPerBeat ?? grid(for: hits, triplets: triplets)
        guard let tempo = Int(exactly: (60_000 / hits[0].msPerBeat).rounded()) else { return nil }
        let mixed = hits.contains { $0.msPerBeat != hits[0].msPerBeat }
        let bpm = mixed ? 0 : tempo
        let centre: Double
        if hits.allSatisfy({ $0.writtenOffsetMs != nil }) {
            // Once a hit has a written place, wrapping it to a neighbouring grid
            // line can make alternating early and late groups look machine-tight.
            centre = 0
        } else if mixed, let slowest = hits.map(\.msPerBeat).max() {
            centre = rampCentre(hits, grid: grid, slowestCell: slowest / Double(grid))
        } else {
            centre = circularCentre(hits, grid: grid)
        }
        let all = deviations(hits, grid: grid, around: centre).sorted()
        let offset = median(all)
        // The middle of the scatter, so a few stray hits do not decide the number.
        let spread = 1.4826 * median(all.map { abs($0 - offset) }.sorted())
        return TimingResult(
            hits: hits.count, bpm: bpm, grid: grid, offsetMs: offset, spreadMs: spread, score: score(spreadMs: spread))
    }

    /// At one tempo a circle keeps hits near the midpoint together.
    private static func circularCentre(_ hits: [TimingHit], grid: Int) -> Double {
        var x = 0.0, y = 0.0
        for hit in hits {
            let angle = 2 * Double.pi * hit.beat * Double(grid)
            x += cos(angle)
            y += sin(angle)
        }
        let cell = hits[0].msPerBeat / Double(grid)
        let tolerance = Double(hits.count) * 1e-12
        if hypot(x, y) < tolerance { return 0 }
        if x < 0 && abs(y) < tolerance { return cell / 2 }
        return atan2(y, x) / (2 * .pi) * cell
    }

    /// Across tempos, minimise the sum of distances to the nearest grid lines in ms.
    /// Search both directions out to one slowest cell, at half-ms intervals.
    private static func rampCentre(_ hits: [TimingHit], grid: Int, slowestCell: Double) -> Double {
        let reach = Int((2 * slowestCell).rounded(.up))
        let start = -Double(reach) / 2
        let last = 2 * reach
        var changes = [Double](repeating: 0, count: last + 1)
        var slope = 0.0
        // Each hit's distance is a triangle wave. It changes by ±0.5 ms per step,
        // reversing at each grid line and midpoint. Accumulate just those turns
        // instead of rescanning up to 6,000 hits for every candidate.
        let placed = deviations(hits, grid: grid, around: start)
        for (hit, position) in zip(hits, placed) {
            let cell = hit.msPerBeat / Double(grid)
            let delta = position - start
            var change = delta > 0 ? 1.0 : -1.0
            slope -= change / 2
            // A half-cell in milliseconds is exactly 'cell' half-ms steps.
            var turn = max(0, 2 * delta + (delta > 0 ? 0 : cell))
            while turn < Double(last) {
                // Split a turn between samples in proportion to the step on each side.
                let index = Int(turn)
                let fraction = turn - Double(index)
                changes[index] += change * (1 - fraction)
                changes[index + 1] += change * fraction
                change = -change
                turn += cell
            }
        }
        // Only differences in cost matter. Integrate from a zero baseline.
        var cost = 0.0
        for index in 0..<last {
            slope += changes[index]
            changes[index] = cost
            cost += slope
        }
        changes[last] = cost
        // Try smaller offsets first, then positive before negative for exact ties.
        let tolerance = Double(hits.count) * 1e-10
        let halfway = Int(slowestCell.rounded(.up))
        var best = reach
        var nearest = reach
        for step in 1...reach {
            if changes[reach + step] < changes[best] - tolerance { best = reach + step }
            if changes[reach - step] < changes[best] - tolerance { best = reach - step }
            if step == halfway { nearest = best }
        }
        // A small tempo change can make a neighbouring line fit a fraction better
        // and turn a near-zero offset into a whole note interval. Go beyond half
        // a cell only if it saves more than one detector hop (2 ms) per hit.
        if changes[nearest] - changes[best] <= 2 * Double(hits.count) + tolerance { best = nearest }
        return Double(best - reach) / 2
    }

    static func score(spreadMs: Double) -> Int {
        Int((100 * max(0, 1 - spreadMs / 40)).rounded())
    }

    private static func median(_ sorted: [Double]) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// "On the click", "6 ms ahead" or "9 ms behind".
    static func offsetText(_ ms: Double) -> String {
        let rounded = Int(ms.rounded())
        if abs(rounded) < 4 { return "on the click" }
        return rounded < 0 ? "\(-rounded) ms ahead" : "\(rounded) ms behind"
    }
}
