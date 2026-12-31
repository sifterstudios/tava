import Foundation

/// Which hand plays a stroke.
enum Hand: String, Codable, Sendable {
    case right = "R"
    case left = "L"
}

/// One stroke of a written rhythm: when it starts in the pattern, how long it lasts, which
/// hand plays it, and what is written on it.
struct RhythmNote: Equatable, Sendable, Identifiable {
    var id: Int
    /// Beats from the start of the pattern.
    var start: Double
    /// Written length in beats, excluding any following rest.
    var duration: Double
    var hand: Hand
    var isAccent = false
    /// Grace notes before the stroke: one for a flam, two for a drag.
    var graces = 0
    /// A buzzed stroke of a multiple bounce roll.
    var isBuzz = false
}

/// A rhythm as it is written and played round and round: a rudiment, for now.
struct RhythmPattern: Equatable, Sendable {
    var notes: [RhythmNote]
    /// Beats in one time through.
    var length: Double
    /// Beats that are beamed together: 1, or 1.5 where the rudiment is written in 6/8.
    var group = 1.0

    /// The ten and eleven stroke rolls finish with an eighth rest.
    var endsWithRest = false
    /// A sextuplet can be played and written as two groups of three.
    var tupletSize = 3

    /// The grid is fixed by the score before listening. A sixteenth grid cannot
    /// represent a roll in thirty-seconds or a ratamacue’s sixteenth triplet.
    var timingGrid: Int {
        if notes.contains(where: { $0.duration == 0.125 }) { return 8 }
        if notes.contains(where: { $0.duration == 1.0 / 6 }) { return 6 }
        if notes.contains(where: { $0.duration == 1.0 / 3 }) { return 3 }
        if notes.contains(where: { $0.duration == 0.25 }) { return 4 }
        return notes.contains(where: { $0.duration == 0.5 }) ? 2 : 1
    }

    /// Assign timing to written strokes, including rests and half-beat pickups.
    /// Chronological order resolves jitter around a midpoint for the overall
    /// spread. Per-note marks still exclude ambiguous hits.
    func offset(of hit: TimingHit, from anchor: TimingHit, reliable: Bool, next: inout Int) -> Double? {
        guard let time = hit.hostSeconds, let origin = anchor.hostSeconds, hit.msPerBeat > 0 else { return nil }
        let phase = reliable ? anchor.beat - (anchor.beat * 2).rounded() / 2 : 0
        let elapsed = phase + (time - origin) * 1000 / hit.msPerBeat
        guard elapsed.isFinite else { return nil }
        func distance(_ index: Int) -> Double {
            let delta = elapsed - notes[index].start
            return (delta - (delta / length).rounded() * length) * hit.msPerBeat
        }
        var nearest = next
        var offset = distance(next)
        for index in notes.indices {
            let candidate = distance(index)
            // Two milliseconds is one detector hop on either side of a tie.
            if abs(candidate) + (nearest == next ? 4 : 0) < abs(offset) {
                nearest = index
                offset = candidate
            }
        }
        next = (nearest + 1) % notes.count
        return offset
    }

    /// The sticking and the note values side by side. `sticking` is one token per stroke,
    /// separated by spaces: a capital is the hand, small letters before it are grace
    /// notes, a `z` after it is a buzz, and a doubled capital is a diddle of two strokes.
    /// `values` gives each stroke's length in beats, in the same order.
    init?(sticking: String, values: [Double], accents: Set<Int> = []) {
        var strokes: [(hand: Hand, graces: Int, buzz: Bool)] = []
        for token in sticking.split(whereSeparator: \.isWhitespace) {
            let graces = token.prefix { $0.isLowercase && $0 != "z" }.count
            let body = token.dropFirst(graces)
            let buzz = body.hasSuffix("z")
            let hands = body.filter { $0 == "R" || $0 == "L" }.compactMap { Hand(rawValue: String($0)) }
            guard !hands.isEmpty else { return nil }
            for (index, hand) in hands.enumerated() {
                strokes.append((hand, index == 0 ? graces : 0, buzz))
            }
        }
        guard strokes.count == values.count, values.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        var start = 0.0
        notes = []
        for (index, stroke) in strokes.enumerated() {
            notes.append(RhythmNote(
                id: index, start: start, duration: values[index], hand: stroke.hand,
                isAccent: accents.contains(index), graces: stroke.graces, isBuzz: stroke.buzz))
            start += values[index]
        }
        length = start
    }

    /// Note values written compactly: `s` a sixteenth, `e` an eighth, `q` a quarter,
    /// `z` a thirty-second, `t` an eighth-note triplet, `x` a sixteenth-note triplet, or a
    /// number of beats. `s*8` is eight of them.
    static func values(_ text: String) -> [Double] {
        let named: [String: Double] = ["z": 0.125, "s": 0.25, "e": 0.5, "q": 1, "t": 1.0 / 3, "x": 1.0 / 6]
        var values: [Double] = []
        for token in text.split(separator: " ") {
            let parts = token.split(separator: "*")
            guard let value = named[String(parts[0])] ?? Double(parts[0]) else { continue }
            let count = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
            values += Array(repeating: value, count: count)
        }
        return values
    }
}

extension Rudiments {
    /// The note values and accents of each rudiment, after the Percussive Arts Society's
    /// sheet of the 40 International Drum Rudiments. The sheet writes proportions, not a
    /// speed, so values are chosen to be playable against a click on the beat.
    private static let rhythms: [String: (values: String, accents: Set<Int>)] = [
        "Single stroke roll": ("s*8", []),
        "Single stroke four": ("x*3 e x*3 e", []),
        "Single stroke seven": ("x*6 q x*6 q", []),
        "Multiple bounce roll": ("e*4", []),
        "Triple stroke roll": ("x*6", []),
        "Double stroke open roll": ("s*8", []),
        "Five stroke roll": ("z*4 e z*4 e", [4, 9]),
        "Six stroke roll": ("s z*4 s", [0, 5]),
        "Seven stroke roll": ("z*6 s", [6]),
        "Nine stroke roll": ("z*8 q", [8]),
        "Ten stroke roll": ("z*8 s s", [8, 9]),
        "Eleven stroke roll": ("z*10 s", [10]),
        "Thirteen stroke roll": ("z*12 e", [12]),
        "Fifteen stroke roll": ("z*14 s", [14]),
        "Seventeen stroke roll": ("z*16 q", [16]),
        "Single paradiddle": ("s*8", [0, 4]),
        "Double paradiddle": ("s*12", [0, 6]),
        "Triple paradiddle": ("s*16", [0, 8]),
        "Paradiddle-diddle": ("s*6", [0]),
        "Flam": ("q q", []),
        "Flam accent": ("t*6", [0, 3]),
        "Flam tap": ("s*4", [0, 2]),
        "Flamacue": ("s*4 q", [1]),
        "Flam paradiddle": ("s*8", [0, 4]),
        "Single flammed mill": ("s*8", [0, 4]),
        "Flam paradiddle-diddle": ("s*12", [0, 6]),
        "Pataflafla": ("s*8", [0, 3, 4, 7]),
        "Swiss army triplet": ("x*6", [0, 3]),
        "Inverted flam tap": ("s*4", [0, 2]),
        "Flam drag": ("e s s e e s s e", [0, 4]),
        "Drag": ("q q", []),
        "Single drag tap": ("e*4", [1, 3]),
        "Double drag tap": ("e*6", [2, 5]),
        "Lesson 25": ("s s e s s e", [2, 5]),
        "Single dragadiddle": ("z z s*3 z z s*3", [0, 5]),
        "Drag paradiddle no. 1": ("e s*4 e s*4", [0, 5]),
        "Drag paradiddle no. 2": ("e e s*4 e e s*4", [0, 6]),
        "Single ratamacue": ("x*3 e x*3 e", [3, 7]),
        "Double ratamacue": ("e x*3 e e x*3 e", [4, 9]),
        "Triple ratamacue": ("e e x*3 e e e x*3 e", [5, 11]),
    ]

    /// The rudiments the sheet writes in 6/8, three eighth notes to a group.
    private static let compound: Set<String> = [
        "Double paradiddle", "Paradiddle-diddle", "Flam paradiddle-diddle", "Flam drag", "Double drag tap",
        "Drag paradiddle no. 1", "Double ratamacue",
    ]

    /// The written rhythm of a rudiment.
    static func pattern(for rudiment: Rudiment) -> RhythmPattern? {
        guard let rhythm = rhythms[rudiment.name] else { return nil }
        var pattern = RhythmPattern(
            sticking: rudiment.sticking, values: RhythmPattern.values(rhythm.values), accents: rhythm.accents)
        if compound.contains(rudiment.name) { pattern?.group = 1.5 }
        if rudiment.name == "Single stroke seven" { pattern?.tupletSize = 6 }
        if rudiment.name == "Ten stroke roll" || rudiment.name == "Eleven stroke roll" {
            pattern?.endsWithRest = true
            pattern?.length += 0.5
        }
        return pattern
    }

    private static let namedPatterns: [String: RhythmPattern] = {
        var patterns: [String: RhythmPattern] = [:]
        for rudiment in all {
            let rhythm = pattern(for: rudiment)
            for name in [rudiment.name] + rudiment.aliases { patterns[name.lowercased()] = rhythm }
        }
        return patterns
    }()

    /// The written rhythm of the rudiment an exercise is named after, if it is one.
    static func pattern(named name: String) -> RhythmPattern? {
        namedPatterns[name.trimmingCharacters(in: .whitespaces).lowercased()]
    }
}
