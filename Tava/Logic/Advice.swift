import Foundation

/// One take Tava listened to, reduced to plain values so the advice can be tested.
struct Take: Equatable, Sendable {
    var start: Date
    var bpm: Int
    /// Tightness, 0 to 100.
    var score: Int
    /// Where the take sat against the click. Nil when that could not be trusted.
    var offsetMs: Double?
    var notes: NoteTiming?
}

/// What to do next with one exercise: the tempo to play, and the one thing to listen for.
struct Advice: Equatable, Sendable {
    enum Move: Equatable, Sendable {
        case raise, hold, lower, atTarget
    }

    var move: Move
    /// The tempo to play next.
    var bpm: Int
    /// Why that tempo, in a sentence.
    var reason: String
    /// What in the playing to work on, when the takes agree on something.
    var focus: String?
}

extension Coach {
    /// A take at least this tight counts towards moving up.
    static let tightScore = 80
    /// Takes under this are too loose to learn the movement at that speed.
    static let looseScore = 55
    static let tightTakesToRaise = 3
    static let raiseStep = 4
    static let lowerStep = 8
    /// A hand has to trail the other by this much, take after take, to be worth saying.
    static let handLagMs = 8.0
    /// The same for sitting ahead of or behind the click.
    static let steadyOffsetMs = 12.0

    /// Reads the takes of one exercise, oldest or newest first, and says what to play
    /// next. Nil until Tava has listened to it at a tempo.
    static func advice(_ takes: [Take], target: Int?, pattern: RhythmPattern? = nil) -> Advice? {
        let takes = takes.sorted { $0.start < $1.start }
        guard let latest = takes.last else { return nil }
        let bpm = latest.bpm
        // The run of takes at this tempo, back to the last time it changed.
        let here = Array(takes.reversed().prefix { $0.bpm == bpm }.reversed())
        let tight = here.reversed().prefix { $0.score >= tightScore }.count
        let focus = focus(here, pattern: pattern)

        if here.count >= 2, here.suffix(2).allSatisfy({ $0.score < looseScore }) {
            let slower = max(Metronome.bpmRange.lowerBound, bpm - lowerStep)
            return Advice(
                move: .lower, bpm: slower,
                reason: "Two loose takes in a row at \(bpm). Get it even at \(slower) first.", focus: focus)
        }
        if tight >= tightTakesToRaise {
            if let target, bpm >= target {
                return Advice(
                    move: .atTarget, bpm: bpm,
                    reason: "Tight at your target of \(target). Set a higher target when you want more.", focus: focus)
            }
            let faster = min(target ?? Metronome.bpmRange.upperBound, bpm + raiseStep, Metronome.bpmRange.upperBound)
            return Advice(
                move: .raise, bpm: faster,
                reason: "\(tight) tight takes in a row at \(bpm). Time to move up.", focus: focus)
        }
        let missing = tightTakesToRaise - tight
        let reason = tight == 0
            ? "Stay at \(bpm) until \(tightTakesToRaise) takes in a row score \(tightScore) or more."
            : "\(tight) of \(tightTakesToRaise) tight takes at \(bpm). \(missing) more and you move up."
        return Advice(move: .hold, bpm: bpm, reason: reason, focus: focus)
    }

    /// The one thing the latest takes agree on: a hand that trails, a note that is out, or
    /// a lean to one side of the click. Needs the two latest takes to say the same.
    private static func focus(_ takes: [Take], pattern: RhythmPattern?) -> String? {
        let read = takes.suffix(2).compactMap(\.notes)
        if read.count == 2, let first = read[0].leftBehindRightMs, let second = read[1].leftBehindRightMs,
            first.sign == second.sign, min(abs(first), abs(second)) >= handLagMs
        {
            let lag = Int(((abs(first) + abs(second)) / 2).rounded())
            let (slow, other) = first > 0 ? ("left", "right") : ("right", "left")
            return "Your \(slow) hand lands \(lag) ms after your \(other). Start the pattern with the \(slow) for a few minutes."
        }
        if let pattern, read.count == 2, let worst = read[1].worst(), let now = worst.offsetMs,
            read[0].notes.indices.contains(worst.note), let before = read[0].notes[worst.note].offsetMs,
            before.sign == now.sign, abs(before) > NoteTiming.tolerance, pattern.notes.indices.contains(worst.note)
        {
            let note = pattern.notes[worst.note]
            let side = now < 0 ? "early" : "late"
            return "Note \(worst.note + 1) of \(pattern.notes.count), a \(note.hand == .right ? "right" : "left"), "
                + "comes \(Int(abs(now).rounded())) ms \(side). Play it alone with the note before it."
        }
        let offsets = takes.suffix(2).compactMap(\.offsetMs)
        if offsets.count == 2, offsets[0].sign == offsets[1].sign, offsets.map(abs).min() ?? 0 >= steadyOffsetMs {
            let size = Int(((abs(offsets[0]) + abs(offsets[1])) / 2).rounded())
            return offsets[0] < 0
                ? "You sit \(size) ms ahead of the click. Let it lead and lay back on it."
                : "You sit \(size) ms behind the click. Aim to land with it, not after it."
        }
        return nil
    }
}
