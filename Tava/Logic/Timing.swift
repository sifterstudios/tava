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
}

struct TimingResult: Equatable, Sendable {
    var hits: Int
    /// Notes per beat the playing fits best: 4 for sixteenths, 3 for triplets, 6 for sextuplets.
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
    static let grids = [4, 3, 6]

    /// How far each hit is from the nearest grid line, in milliseconds. Negative is early.
    static func deviations(_ hits: [TimingHit], grid: Int) -> [Double] {
        hits.map { hit in
            let steps = hit.beat * Double(grid)
            return (steps - steps.rounded()) / Double(grid) * hit.msPerBeat
        }
    }

    static func analyse(_ hits: [TimingHit]) -> TimingResult? {
        guard hits.count >= minimumHits else { return nil }
        var best: (grid: Int, offset: Double, spread: Double)?
        for grid in grids {
            let all = deviations(hits, grid: grid).sorted()
            let offset = median(all)
            // The middle of the scatter, so a few stray hits do not decide the number.
            let spread = 1.4826 * median(all.map { abs($0 - offset) }.sorted())
            // A finer grid always fits a little better. It has to fit clearly better to win.
            if best == nil || spread < best!.spread * 0.8 - 0.5 {
                best = (grid, offset, spread)
            }
        }
        guard let best else { return nil }
        return TimingResult(
            hits: hits.count, grid: best.grid, offsetMs: best.offset, spreadMs: best.spread,
            score: score(spreadMs: best.spread))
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
