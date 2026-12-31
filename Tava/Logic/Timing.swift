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

    private var previous: Float = 0
    private var window: [Float] = []
    private var envelope: Float = 0
    private var floor: Float = 0.001
    private var sinceOnset: Int
    private var position = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        hop = max(16, Int(sampleRate * 0.002))
        refractory = Int(sampleRate * 0.035)
        decay = Float(exp(-Double(max(16, Int(sampleRate * 0.002))) / (sampleRate * 0.06)))
        sinceOnset = Int(sampleRate)
        window.reserveCapacity(hop)
    }

    /// Feeds the next samples and returns where hits start, counted in samples from the
    /// first sample ever fed.
    mutating func process(_ samples: UnsafeBufferPointer<Float>) -> [Int] {
        var onsets: [Int] = []
        for sample in samples {
            // The change from one sample to the next: large in a stick attack, small in a ring.
            window.append(abs(sample - previous))
            previous = sample
            position += 1
            guard window.count == hop else { continue }

            let peak = window.max() ?? 0
            if peak > max(0.02, floor * 4), peak > envelope * 2, sinceOnset >= refractory {
                let first = window.firstIndex { $0 >= peak * 0.3 } ?? 0
                onsets.append(position - hop + first)
                sinceOnset = hop - first
            } else {
                sinceOnset += hop
            }
            envelope = max(peak, envelope * decay)
            // The quietest the room gets: drops at once, creeps up slowly.
            floor = peak < floor ? max(peak, 0.0001) : floor * 1.0005
            window.removeAll(keepingCapacity: true)
        }
        return onsets
    }
}

/// Where one hit fell: its place in the bar, in beats, and how long a beat was then.
struct TimingHit: Equatable, Sendable {
    var beat: Double
    var msPerBeat: Double
    /// Consecutive microphone hits can straddle a bar line or even several bars.
    var hostSeconds: Double? = nil
}

struct TimingResult: Equatable, Sendable {
    var hits: Int
    /// Notes per beat the hits are judged against: 4 for sixteenths and anything coarser,
    /// 3 for triplets, 6 for sextuplets.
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
            let cell = hit.msPerBeat / Double(grid)
            let steps = hit.beat * Double(grid)
            let nearest = (steps - steps.rounded()) * cell
            return nearest - ((nearest - offsetMs) / cell).rounded() * cell
        }
    }

    /// `triplets` says the click is counting triplets, so that is what is being played.
    static func analyse(_ hits: [TimingHit], triplets: Bool = false) -> TimingResult? {
        guard hits.count >= minimumHits else { return nil }
        let grid = grid(for: hits, triplets: triplets)
        // Where in the cell the hits gather, found on a circle so that a steady player near
        // the half-way point is not split between two grid lines.
        var x = 0.0, y = 0.0
        for hit in hits {
            let angle = 2 * Double.pi * hit.beat * Double(grid)
            x += cos(angle)
            y += sin(angle)
        }
        let cell = median(hits.map(\.msPerBeat).sorted()) / Double(grid)
        // Round-off in sin/cos must not pick the direction for cancelling phases
        // or flip a take exactly halfway between two lines from behind to ahead.
        let tolerance = Double(hits.count) * 1e-12
        let centre: Double
        if let slowest = hits.map(\.msPerBeat).max(), hits.contains(where: { $0.msPerBeat != slowest }) {
            // Across a tempo ramp the same lateness is a different share of the cell at each
            // tempo, so a circle does not add up. Look for the lateness itself, in
            // milliseconds, that the hits gather around most closely. Smaller offsets are
            // tried first and win a tie.
            let reach = Int((slowest / Double(grid)).rounded(.up))
            var best = (cost: Double.infinity, offset: 0.0)
            for step in 0...reach {
                for candidate in step == 0 ? [0.0] : [Double(step) / 2, -Double(step) / 2] {
                    let cost = deviations(hits, grid: grid, around: candidate)
                        .reduce(0) { $0 + abs($1 - candidate) }
                    if cost < best.cost - 1e-9 { best = (cost, candidate) }
                }
            }
            centre = best.offset
        } else if hypot(x, y) < tolerance {
            centre = 0
        } else if x < 0 && abs(y) < tolerance {
            centre = cell / 2
        } else {
            centre = atan2(y, x) / (2 * .pi) * cell
        }
        let all = deviations(hits, grid: grid, around: centre).sorted()
        let offset = median(all)
        // The middle of the scatter, so a few stray hits do not decide the number.
        let spread = 1.4826 * median(all.map { abs($0 - offset) }.sorted())
        return TimingResult(
            hits: hits.count, grid: grid, offsetMs: offset, spreadMs: spread, score: score(spreadMs: spread))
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
