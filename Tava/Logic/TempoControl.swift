import Foundation

/// What a tap and a hold on plus or minus do to the tempo.
enum TempoStep {
    /// A tap moves by `step`, one BPM unless the screen says otherwise.
    static func tapped(_ bpm: Int, up: Bool, by step: Int = 1) -> Int {
        Metronome.clamp(bpm + (up ? step : -step))
    }

    /// A hold goes to the next ten in that direction: 123 up is 130, 123 down is 120, and
    /// from a ten it is a whole ten further.
    static func held(_ bpm: Int, up: Bool) -> Int {
        Metronome.clamp(up ? (bpm / 10 + 1) * 10 : ((bpm + 9) / 10 - 1) * 10)
    }

    /// How long a press lasts before it counts as a hold, and the time between its jumps.
    static let holdDelay = Duration.milliseconds(450)
    static let holdInterval = Duration.milliseconds(400)
}

/// One turn of the tempo dial, from the finger going down to it lifting. Angles are in
/// radians and grow clockwise on screen, so clockwise is faster.
struct TempoTurn {
    /// One tick of the scale. A full turn is 90 BPM, so the tens close the ring evenly.
    static let degreesPerBPM = 4.0
    /// Closer to the middle than this share of the radius, an angle says too little.
    static let deadZone = 0.24

    private let start: Int
    private var last: Double?
    /// Degrees turned since the start, kept within the ends of the scale.
    private var turned = 0.0

    init(from bpm: Int, at angle: Double) {
        start = Metronome.clamp(bpm)
        last = angle
    }

    static func angle(of point: CGPoint, around centre: CGPoint) -> Double {
        atan2(point.y - centre.y, point.x - centre.x)
    }

    /// The tempo after the finger moved to `angle`.
    mutating func move(to angle: Double) -> Int {
        defer { last = angle }
        guard let last else { return bpm }
        var delta = angle - last
        // The short way round: a finger never moves half a turn between two samples.
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        // Turning past an end is not stored, so turning back answers at once.
        let low = Double(Metronome.bpmRange.lowerBound - start) * Self.degreesPerBPM
        let high = Double(Metronome.bpmRange.upperBound - start) * Self.degreesPerBPM
        turned = min(high, max(low, turned + delta * 180 / .pi))
        return bpm
    }

    /// The finger crossed the middle. Carry on from where it comes out.
    mutating func skipCentre() {
        last = nil
    }

    var bpm: Int { start + Int((turned / Self.degreesPerBPM).rounded()) }
}

/// Scrolling over the dial with a wheel or two fingers on a trackpad.
struct TempoScroll {
    /// Points of trackpad travel to one BPM.
    static let pointsPerBPM = 6.0
    /// Points travelled that have not yet made a whole BPM.
    private var travelled = 0.0

    /// Whole BPM to move for one scroll event. `delta` is positive for up, as the hand
    /// moved. A wheel reports notches and each is one BPM; a trackpad reports points.
    mutating func steps(for delta: Double, precise: Bool) -> Int {
        guard precise else { return Int(delta.rounded(.awayFromZero)) }
        travelled += delta
        let whole = (travelled / Self.pointsPerBPM).rounded(.towardZero)
        travelled -= whole * Self.pointsPerBPM
        return Int(whole)
    }
}

/// A tempo typed as a number.
enum TempoEntry {
    /// The digits of what was typed, and no more than a tempo has.
    static func digits(_ text: String) -> String {
        String(text.filter { ("0"..."9").contains($0) }.prefix(3))
    }

    /// The tempo it stands for, brought inside the range. Nil when no number was typed.
    static func bpm(from text: String) -> Int? {
        Int(digits(text)).map(Metronome.clamp)
    }
}

extension Subdivision {
    /// What one tap on a subdivision chooses: that one, or plain beats when it already is.
    func tapped(_ other: Subdivision) -> Subdivision {
        other == self ? .quarter : other
    }
}

/// Holds a tempo that is still moving, and hands it on once when it comes to rest. The
/// click is scheduled afresh for every tempo it is given, so a dial that passes twenty
/// tempos on its way must not give it twenty.
@Observable
final class TempoSettle {
    /// The tempo shown while it moves. Nil at rest.
    private(set) var pending: Int?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var commit: (Int) -> Void = { _ in }

    /// Shows `bpm` now. With `rest`, it is handed on after that long without another;
    /// without, only `finish()` hands it on.
    func propose(_ bpm: Int, rest: Duration? = .milliseconds(180), commit: @escaping (Int) -> Void) {
        pending = bpm
        self.commit = commit
        task?.cancel()
        task = rest.map { rest in
            Task { [weak self] in
                try? await Task.sleep(for: rest)
                guard !Task.isCancelled else { return }
                self?.finish()
            }
        }
    }

    /// The movement ended: hand the tempo on now.
    func finish() {
        guard let bpm = pending else { return }
        let action = commit
        cancel()
        action(bpm)
    }

    /// Another way of setting the tempo took over. Drop what was moving.
    func cancel() {
        task?.cancel()
        task = nil
        pending = nil
        commit = { _ in }
    }
}
