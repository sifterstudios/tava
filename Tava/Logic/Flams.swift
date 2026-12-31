import Foundation

/// One attack in the microphone signal: when, and how hard.
nonisolated struct Attack: Equatable, Sendable {
    /// Samples from the first one ever fed.
    var sample: Int
    /// How loud it got in the first few milliseconds. Only its ratio to another attack's
    /// means anything.
    var strength: Float
}

/// Finds attacks close enough together to be the two strokes of a flam.
///
/// `OnsetDetector` hears a flam as one hit, which is right for timing and useless for
/// judging the flam. This one works in half-millisecond steps on the band where the stick
/// and the head speak, 900 to 2500 Hz. Above it a snare's wires swell for 20 ms after a
/// soft stroke and bury the next one; below it the drum itself is still ringing. It is
/// only used where the notation has a flam: it would split a few other strokes that
/// `OnsetDetector` rightly keeps whole.
///
/// Tuned on 230 recorded strokes of four snare drums, paired at known gaps of 10 to 50 ms.
nonisolated struct FlamDetector: Sendable {
    /// How many times louder than the moment before it an attack must be.
    static let rise: Float = 1.95
    /// Closer than this, two strokes are one sound.
    static let minimumGapSeconds = 0.006

    let sampleRate: Double
    private let hop: Int
    /// A second-order band-pass, constant peak gain.
    private let b0: Float, a1: Float, a2: Float
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private var sum: Float = 0
    private var filled = 0
    private var position = 0
    /// The latest steps, newest last.
    private var steps: [Float]
    private var floor: Float = 0.001
    private var sinceAttack: Int
    /// An attack whose strength is still being measured.
    private var open: (sample: Int, strength: Float, left: Int)?

    /// Steps averaged into one level, and steps before that to compare it with.
    private static let window = 4
    private static let before = 13
    private static let strengthSteps = 8

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        let centre = 1500.0, width = 1600.0
        let w = 2 * Double.pi * centre / sampleRate
        let alpha = sin(w) / (2 * centre / width)
        b0 = Float(alpha / (1 + alpha))
        a1 = Float(-2 * cos(w) / (1 + alpha))
        a2 = Float((1 - alpha) / (1 + alpha))
        hop = max(4, Int((sampleRate * 0.0005).rounded()))
        steps = [Float](repeating: 0, count: Self.window + Self.before)
        sinceAttack = Int(sampleRate)
    }

    mutating func process(_ samples: UnsafeBufferPointer<Float>, attack: (Attack) -> Void) {
        for sample in samples {
            let y = b0 * (sample - x2) - a1 * y1 - a2 * y2
            x2 = x1; x1 = sample; y2 = y1; y1 = y
            sum += y * y
            position += 1
            filled += 1
            guard filled == hop else { continue }
            step((sum / Float(hop)).squareRoot(), attack: attack)
            sum = 0
            filled = 0
        }
    }

    private mutating func step(_ level: Float, attack: (Attack) -> Void) {
        for index in 1..<steps.count { steps[index - 1] = steps[index] }
        steps[steps.count - 1] = level
        sinceAttack += hop
        var now: Float = 0
        for index in Self.before..<steps.count { now += steps[index] }
        now /= Float(Self.window)
        // The loudest moment just before, not the average: a ragged ring has peaks of its
        // own, and only something louder than those is a new stroke.
        var reference: Float = 0
        for index in 0...(Self.before - Self.window) {
            var level: Float = 0
            for offset in 0..<Self.window { level += steps[index + offset] }
            reference = max(reference, level / Float(Self.window))
        }

        if var measuring = open {
            measuring.strength = max(measuring.strength, now)
            measuring.left -= 1
            if measuring.left == 0 {
                attack(Attack(sample: measuring.sample, strength: measuring.strength))
                open = nil
            } else {
                open = measuring
            }
        }
        if now > max(0.0015, floor * 4), now > reference * Self.rise,
            sinceAttack >= Int(sampleRate * Self.minimumGapSeconds)
        {
            // An earlier attack still being measured has had long enough.
            if let measuring = open { attack(Attack(sample: measuring.sample, strength: measuring.strength)) }
            // The stroke began at the first step in the window that stands out.
            let first = (Self.before..<steps.count).first { steps[$0] > max(reference * 1.5, now * 0.4) } ?? Self.before
            let start = position - (steps.count - first) * hop
            open = (start, now, Self.strengthSteps)
            sinceAttack = position - start
        }
        floor = now < floor ? max(now, 0.00002) : floor * 1.000125
    }
}

/// Fills in the strokes a ringing snare hides from `OnsetDetector`.
///
/// That one is steady on a whole kit, but on a live snare it loses strokes closer than
/// about 110 ms: of recorded sixteenths at 170 it heard a third. `FlamDetector` still
/// hears those. It also hears the ring of toms and cymbals, so this is only for a rhythm
/// written for one drum, and only for strokes about as loud as the playing around them.
nonisolated struct RollFiller: Sendable {
    /// Softer than this against the playing, it is ring.
    static let share: Float = 0.25
    /// Closer than this to the last hit it is more likely a flam than a roll, whose
    /// strokes are 69 ms apart at the fastest we have on record.
    static let gap = 0.060
    /// Further from the last hit than this the drum has stopped ringing and `OnsetDetector`
    /// needs no help: a sound of its own there is a stick or the room.
    static let reach = 0.250
    /// The next written stroke has to come at least this soon for anything to hide it.
    static let fast = 0.200
    /// Nearer to the last hit than this share of the written time, it is not that stroke.
    static let early = 0.6
    /// The same stroke, heard by both.
    static let same = 0.035

    private var last = -Double.infinity
    private var level: Float = 0

    /// A hit from `OnsetDetector`. False when it has been filled in already.
    mutating func isNew(hit time: Double) -> Bool {
        guard time - last >= Self.same else { return false }
        last = time
        return true
    }

    /// True when this attack is a stroke that was missed. `written` is the time from
    /// the last stroke to the next one in the notation: a roll can end on a long note.
    mutating func isMissed(attack time: Double, strength: Float, written: Double) -> Bool {
        defer { level = max(strength, level * 0.9) }
        guard written <= Self.fast, time - last >= max(Self.gap, written * Self.early), time - last <= Self.reach,
            strength >= level * Self.share else { return false }
        last = time
        return true
    }
}

/// One stroke as the drummer meant it: the main note, and the grace note before it if one
/// was heard apart from it.
nonisolated struct Stroke: Equatable, Sendable {
    /// When the main note sounded, in seconds.
    var time: Double
    /// From the grace note to the main note. Nil when only one sound was heard.
    var graceMs: Double?
    /// How loud the grace note was against the main note, 0 to 1.
    var graceLevel: Double?
}

/// Gathers attacks into strokes. A stroke is complete once nothing more can belong to it.
nonisolated struct StrokeGrouper: Sendable {
    /// Attacks closer than this are the same stick landing: some drums and pads speak
    /// faintly about 10 ms before the stroke proper. Of 1,700 flams in published
    /// play-alongs, 5 were tighter than 14 ms.
    static let sameStroke = 0.013
    /// The longest gap still played as one flam. Slow demonstrations reach 90 ms.
    static let reach = 0.100
    /// A grace note is softer than the note it leads to.
    static let graceCeiling: Float = 0.87
    /// This far apart it is a second stick for certain, and a grace note as loud as its
    /// main note is a fault to hear, not a stroke and its ring.
    static let certain = 0.030
    /// Softer than this against the main note, it is the room and not a grace note.
    static let graceFloor: Float = 0.04
    /// The same for a whole stroke against the playing around it.
    static let strokeFloor: Float = 0.05

    private var pending: [(time: Double, strength: Float)] = []
    /// Shortened when the written notes come closer together than a wide flam.
    var reach = StrokeGrouper.reach
    /// How loud the playing is: up at once with a louder stroke, down slowly.
    private var level: Float = 0

    /// Adds an attack and returns the stroke it proves finished, if any.
    mutating func add(time: Double, strength: Float) -> Stroke? {
        if let first = pending.first, time - first.time > reach {
            let done = close()
            pending = [(time, strength)]
            return done
        }
        if let last = pending.last, time - last.time < Self.sameStroke {
            // The stroke is where it is loud, not where the drum first stirred.
            pending[pending.count - 1] = (strength > last.strength * 2 ? time : last.time, max(last.strength, strength))
        } else {
            pending.append((time, strength))
        }
        return nil
    }

    /// The stroke in hand, once `now` is past anything that could still join it.
    mutating func flush(before now: Double = .infinity) -> Stroke? {
        guard let first = pending.first, now - first.time > reach else { return nil }
        return close()
    }

    private mutating func close() -> Stroke? {
        defer { pending = [] }
        guard let main = pending.max(by: { $0.strength < $1.strength }) else { return nil }
        // Down also when this one is too soft, or one loud accent would silence a quiet
        // passage for good.
        defer { level = max(main.strength, level * 0.9) }
        guard main.strength >= level * Self.strokeFloor else { return nil }
        guard let first = pending.first(where: { $0.strength >= main.strength * Self.graceFloor }) else { return nil }
        guard first.time < main.time, first.strength < main.strength * Self.graceCeiling else {
            if let last = pending.last, last.time - first.time >= Self.certain, last.strength >= first.strength * 0.6 {
                return Stroke(time: last.time, graceMs: (last.time - first.time) * 1000, graceLevel: min(1, Double(first.strength / last.strength)))
            }
            // Something louder first is a stroke and its ring.
            return Stroke(time: first.time, graceMs: nil, graceLevel: nil)
        }
        return Stroke(
            time: main.time, graceMs: (main.time - first.time) * 1000,
            graceLevel: Double(first.strength / main.strength))
    }
}

/// How the flams of one take were played.
nonisolated struct FlamReading: Equatable, Sendable, Codable {
    /// Flams that were written and hit.
    var played: Int
    /// Those where two strokes were heard.
    var open: Int
    /// The usual gap between grace note and main note, in milliseconds.
    var gapMs: Double?
    /// How much the gap varies around that. Small is consistent.
    var spreadMs: Double?
    /// The usual gap for flams landing on each hand.
    var rightGapMs: Double?
    var leftGapMs: Double?
    /// How loud the grace notes were against the main notes, 0 to 1.
    var graceLevel: Double?

    /// Fewer than this say too little.
    static let minimum = 6
    /// The bands Tava names a gap by. Its own, not a standard: how open a flam should be is
    /// the drummer's choice, and staying in one band is what consistency means.
    static let tightMs = 25.0
    static let wideMs = 45.0
    /// Gaps that vary less than this sound like the same flam every time.
    static let evenMs = 7.0
    /// Hands this far apart play two different flams.
    static let handsApartMs = 8.0

    var openShare: Double { played > 0 ? Double(open) / Double(played) : 0 }

    /// Enough flams were heard as two strokes to describe them.
    var isReadable: Bool { open >= Self.minimum && openShare >= 0.4 && gapMs != nil }

    /// Steady enough to raise the tempo on.
    var isEven: Bool { isReadable && openShare >= 0.6 && (spreadMs ?? .infinity) <= Self.evenMs && !handsDiffer }

    var handsDiffer: Bool {
        guard let rightGapMs, let leftGapMs else { return false }
        return abs(rightGapMs - leftGapMs) >= Self.handsApartMs
    }

    var width: String {
        guard let gapMs else { return "" }
        return gapMs < Self.tightMs ? "tight" : gapMs <= Self.wideMs ? "medium" : "wide"
    }

    /// One line saying what to know about these flams.
    var summary: String {
        guard played >= Self.minimum else { return "Keep going. Tava needs a few more flams." }
        guard isReadable, let gapMs else {
            return "Most flams sound as one stroke. Keep the grace note low and let it land first."
        }
        if handsDiffer, let rightGapMs, let leftGapMs {
            let wider = rightGapMs > leftGapMs ? "right" : "left"
            return "Flams on the \(wider) hand are \(Int(abs(rightGapMs - leftGapMs).rounded())) ms wider. Start both sticks from the same heights."
        }
        if let spreadMs, spreadMs > Self.evenMs {
            return "The gap varies by \(Int(spreadMs.rounded())) ms. Aim for the same flam every time."
        }
        if let graceLevel, graceLevel > 0.7 {
            return "Grace notes are nearly as loud as the main notes. Keep that stick lower."
        }
        return "Even, \(width) flams at \(Int(gapMs.rounded())) ms."
    }

    /// `strokes` are the flams that were written, with the hand the main note is on.
    static func read(_ strokes: [(stroke: Stroke, hand: Hand)]) -> FlamReading? {
        guard !strokes.isEmpty else { return nil }
        func median(_ values: [Double]) -> Double? {
            guard values.count >= 3 else { return nil }
            let sorted = values.sorted(), middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
        func gaps(_ hand: Hand?) -> [Double] {
            strokes.compactMap { hand == nil || $0.hand == hand ? $0.stroke.graceMs : nil }
        }
        let all = gaps(nil)
        let gap = median(all)
        return FlamReading(
            played: strokes.count, open: all.count, gapMs: gap,
            spreadMs: gap.flatMap { centre in median(all.map { abs($0 - centre) }).map { $0 * 1.4826 } },
            rightGapMs: median(gaps(.right)), leftGapMs: median(gaps(.left)),
            graceLevel: median(strokes.compactMap(\.stroke.graceLevel)))
    }
}
