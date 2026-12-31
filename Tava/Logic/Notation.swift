import Foundation

/// Which hand plays a stroke.
enum Hand: String, Codable, Sendable {
    case right = "R"
    case left = "L"
}

/// A drum or cymbal of the kit, and where it sits on the staff.
enum Drum: Character, CaseIterable, Sendable {
    case crash = "c", hihat = "h", ride = "r", tom = "t", snare = "s", ghost = "g", floorTom = "f", kick = "k", pedal = "p"

    /// Half-spaces down from the top line of the staff.
    var position: Int {
        switch self {
        case .crash: -2
        case .hihat: -1
        case .ride: 0
        case .tom: 1
        case .snare, .ghost: 3
        case .floorTom: 5
        case .kick: 7
        case .pedal: 9
        }
    }

    var isCymbal: Bool { self == .crash || self == .hihat || self == .ride || self == .pedal }

    var title: String {
        switch self {
        case .crash: "crash"
        case .hihat: "hi-hat"
        case .ride: "ride"
        case .tom: "tom"
        case .snare: "snare"
        case .ghost: "ghost note"
        case .floorTom: "floor tom"
        case .kick: "kick"
        case .pedal: "hi-hat foot"
        }
    }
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
    /// What sounds together here. Rudiments are written on the snare alone.
    var drums: [Drum] = [.snare]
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
    /// Written on a full staff for the kit, without a hand for each note.
    var isKit = false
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

    /// A bar for the kit, one line per drum as in a drum tab: the drum's letter, then one
    /// character per step. `-` is nothing, `>` an accent, anything else a stroke.
    /// `["h x-x-x-x-", "s --o---o-", "k o---o---"]` with two steps to the beat is a rock beat.
    init?(kit lines: [String], stepsPerBeat: Int) {
        var steps: [Int: [Drum]] = [:]
        var accents: Set<Int> = []
        var count = 0
        for line in lines {
            let text = line.filter { !$0.isWhitespace && $0 != "|" }
            guard let letter = text.first, let drum = Drum(rawValue: letter) else { return nil }
            for (index, mark) in text.dropFirst().enumerated() where mark != "-" {
                steps[index, default: []].append(drum)
                if mark == ">" { accents.insert(index) }
            }
            guard count == 0 || count == text.count - 1 else { return nil }
            count = text.count - 1
        }
        let starts = steps.keys.sorted()
        // The first beat must sound: there is no sign here for a rest at the bar line.
        guard stepsPerBeat > 0, count > 0, starts.first == 0 else { return nil }
        length = Double(count) / Double(stepsPerBeat)
        isKit = true
        notes = starts.enumerated().map { index, step in
            let next = index + 1 < starts.count ? starts[index + 1] : count
            // A note is written up to the next one or the end of its beat, whichever is first.
            let beatEnd = (step / stepsPerBeat + 1) * stepsPerBeat
            return RhythmNote(
                id: index, start: Double(step) / Double(stepsPerBeat),
                duration: Double(min(next, beatEnd) - step) / Double(stepsPerBeat), hand: .right,
                isAccent: accents.contains(step), drums: steps[step] ?? [])
        }
    }

    /// The time signature's top number: the shortest usual bar this goes round evenly in.
    var beatsPerBar: Int {
        func fits(_ beats: Double) -> Bool {
            let bars = beats / length, rounds = length / beats
            return abs(bars - bars.rounded()) < 0.001 && bars >= 0.999 || abs(rounds - rounds.rounded()) < 0.001 && rounds >= 0.999
        }
        return [4, 3, 2, 5, 6, 7].first { fits(Double($0)) } ?? 4
    }

    /// Bars in one time through, at least one.
    var bars: Int { max(1, Int((length / Double(beatsPerBar)).rounded())) }

    /// The click that carries this rhythm best.
    var clicks: Subdivision { timingGrid.isMultiple(of: 3) && !isKit ? .triplet : .quarter }

    var hasFlams: Bool { notes.contains { $0.graces == 1 } }

    /// One drum and nothing but whole strokes. Only here can a stroke hidden by the ring be
    /// told from everything else: a drag's grace notes would count as strokes of their own.
    var isPlainRoll: Bool { !isKit && !notes.contains { $0.graces > 0 } }

    /// The time in beats from the note before this one, also from the last to the first.
    func gap(before index: Int) -> Double {
        guard notes.indices.contains(index) else { return length }
        return index > 0 ? notes[index].start - notes[index - 1].start : length + notes[0].start - notes[notes.count - 1].start
    }

    /// The shortest of those.
    var shortestGap: Double { notes.indices.map { gap(before: $0) }.min() ?? length }

    /// The pattern cut into lines of at most `beats`, each with the place of its first note.
    func rows(of beats: Double) -> [(pattern: RhythmPattern, first: Int, start: Double)] {
        guard length > beats + 0.001 else { return [(self, 0, 0)] }
        var rows: [(RhythmPattern, Int, Double)] = []
        var start = 0.0
        while start < length - 0.001 {
            let own = notes.filter { $0.start >= start - 0.001 && $0.start < start + beats - 0.001 }
            guard let first = own.first else { start += beats; continue }
            var row = self
            row.notes = own.enumerated().map { index, note in
                var note = note
                note.id = index
                note.start -= start
                return note
            }
            row.length = min(beats, length - start)
            row.endsWithRest = endsWithRest && start + beats >= length - 0.001
            rows.append((row, first.id, start))
            start += beats
        }
        return rows
    }

    /// A sticking the drummer typed, such as `R L R R L R L L`. Threes are triplets and the
    /// rest sixteenths. `>` before a hand is an accent. Nil when the text is anything else.
    init?(typed text: String) {
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard (2...32).contains(tokens.count) else { return nil }
        var accents: Set<Int> = [], strokes: [String] = []
        for token in tokens {
            var body = token[...]
            let isAccent = body.first == ">"
            if isAccent { body = body.dropFirst() }
            let graces = body.prefix { $0 == "l" || $0 == "r" }
            let hands = body.dropFirst(graces.count)
            guard graces.count <= 2, hands == "R" || hands == "L" || hands == "Rz" || hands == "Lz" else { return nil }
            if isAccent { accents.insert(strokes.count) }
            strokes.append(String(body))
        }
        let value = tokens.count.isMultiple(of: 3) && !tokens.count.isMultiple(of: 4) || tokens.count == 12 ? 1.0 / 3 : 0.25
        // A length no bar goes round in would drift against the click's accent.
        guard [1.0, 2, 3, 4, 6, 8].contains(where: { abs($0 - Double(tokens.count) * value) < 0.001 }) else { return nil }
        self.init(sticking: strokes.joined(separator: " "), values: Array(repeating: value, count: strokes.count), accents: accents)
    }

    /// Note values written compactly: `s` a sixteenth, `e` an eighth, `q` a quarter,
    /// `d` a dotted eighth, `z` a thirty-second, `t` an eighth-note triplet, `x` a sixteenth-note triplet, or a
    /// number of beats. `s*8` is eight of them.
    static func values(_ text: String) -> [Double] {
        let named: [String: Double] = ["z": 0.125, "s": 0.25, "e": 0.5, "q": 1, "d": 0.75, "t": 1.0 / 3, "x": 1.0 / 6]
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
