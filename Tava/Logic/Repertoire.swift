import Foundation
import SwiftData

/// An exercise Tava knows: written out, with a tempo to start from and one to aim for.
struct KnownExercise: Equatable, Sendable, Identifiable {
    var name: String
    var category: ExerciseCategory
    var pattern: RhythmPattern?
    /// Where a drummer who practises regularly starts, and the tempo to aim for.
    var start: Int
    var target: Int
    /// 1 for anyone who can play time, 3 for work that takes months.
    var level = 1
    /// Good to begin on: large, even motions.
    var opens = false
    /// What to do, in one line.
    var how: String
    var id: String { name }
}

/// The exercises built into Tava, beside the 40 rudiments. They are common property of
/// drummers, written out for Tava. A plan can use one before it is in the library; playing
/// it adds it.
enum Repertoire {
    static let all: [KnownExercise] = warmups + technique + grooves + fills + independence + reading + improvisation

    /// Rudiments worth planning for, with tempos. The rest are there to be picked by hand.
    static let rudiments: [KnownExercise] = [
        rudiment("Single stroke roll", 80, 160, 1, "Even heights, even sound. Listen for a weaker hand."),
        rudiment("Double stroke open roll", 70, 140, 1, "The second stroke as loud as the first."),
        rudiment("Single paradiddle", 75, 150, 1, "Accents up, everything else low."),
        rudiment("Five stroke roll", 60, 120, 1, "Let the doubles rebound into the accent."),
        rudiment("Six stroke roll", 60, 120, 2, "Accents on both ends, doubles between."),
        rudiment("Paradiddle-diddle", 65, 130, 2, "It never changes hands. Play it both ways round."),
        rudiment("Double paradiddle", 70, 140, 2, "Two accents in the space of three beats."),
        rudiment("Seven stroke roll", 60, 110, 2, "Three doubles, then land."),
        rudiment("Nine stroke roll", 55, 110, 2, "Four even doubles, then land."),
        rudiment("Triple stroke roll", 50, 90, 3, "Three from one drop. The third needs fingers."),
        rudiment("Flam", 60, 110, 1, "Grace note low and first. The same gap on both hands."),
        rudiment("Flam tap", 50, 100, 2, "Three on each hand. Keep the taps low."),
        rudiment("Flam accent", 60, 120, 2, "Taps low, so the next grace note is ready."),
        rudiment("Flam paradiddle", 50, 95, 3, "The hand that taps is the hand that graces next."),
        rudiment("Swiss army triplet", 40, 80, 3, "Two in a row on the lead hand, the other fills."),
        rudiment("Drag", 60, 110, 1, "Two soft bounces, then the note."),
        rudiment("Single drag tap", 60, 110, 2, "Drag soft, tap accented."),
        rudiment("Single ratamacue", 50, 95, 3, "Drag into the triplet and land on the beat."),
    ]

    private static func rudiment(_ name: String, _ start: Int, _ target: Int, _ level: Int, _ how: String) -> KnownExercise {
        KnownExercise(
            name: name, category: .rudiments, pattern: Rudiments.pattern(named: name), start: start, target: target,
            level: level, how: how)
    }

    private static func hands(
        _ name: String, _ category: ExerciseCategory, _ sticking: String, _ values: String, accents: Set<Int> = [],
        _ start: Int, _ target: Int, level: Int = 1, opens: Bool = false, _ how: String
    ) -> KnownExercise {
        KnownExercise(
            name: name, category: category,
            pattern: RhythmPattern(sticking: sticking, values: RhythmPattern.values(values), accents: accents),
            start: start, target: target, level: level, opens: opens, how: how)
    }

    private static func kit(
        _ name: String, _ category: ExerciseCategory, _ steps: Int, _ lines: [String],
        _ start: Int, _ target: Int, level: Int = 1, _ how: String
    ) -> KnownExercise {
        KnownExercise(
            name: name, category: category, pattern: RhythmPattern(kit: lines, stepsPerBeat: steps),
            start: start, target: target, level: level, how: how)
    }

    static let warmups: [KnownExercise] = [
        hands("Eight on a hand", .warmup, "R R R R R R R R L L L L L L L L", "e*16", 90, 150, opens: true,
              "Full strokes from the wrist. Let the stick come back by itself."),
        hands("Four on a hand", .warmup, "R R R R L L L L", "e*8", 90, 150, opens: true,
              "The change of hands should not be heard."),
        hands("Doubles in eighths", .warmup, "R R L L R R L L", "e*8", 90, 150, opens: true,
              "Two full strokes a side. No bounce yet."),
        hands("Triplets hand to hand", .warmup, "R L R L R L R L R L R L", "t*12", accents: [0, 3, 6, 9], 80, 140, opens: true,
              "The accent changes hands on every beat."),
        hands("Singles into doubles", .warmup, "R L R L R R L L", "s*8", 70, 130, opens: true,
              "Four singles, two doubles. One even stream."),
        hands("Doubles in sixteenths", .warmup, "R R L L R R L L", "s*8", 70, 130, opens: true,
              "Now let them bounce, and keep the second stroke up."),
        hands("Accent and three taps", .warmup, "R R R R L L L L", "s*8", accents: [0, 4], 60, 110, level: 2, opens: true,
              "Throw the accent down, let the taps stay low."),
    ]

    static let technique: [KnownExercise] = [
        hands("Walking accents", .technique, "R L R L R L R L R L R L R L R L", "s*16", accents: [0, 5, 10, 15], 65, 120, level: 2,
              "The accent moves one sixteenth later on each beat."),
        hands("Reverse paradiddle", .technique, "R R L R L L R L", "s*8", accents: [0, 4], 65, 130, level: 2,
              "The double leads. Accent its first note."),
        hands("Inward paradiddle", .technique, "R L L R L R R L", "s*8", accents: [0, 4], 65, 130, level: 2,
              "The double sits in the middle."),
        hands("Triplets on one hand", .technique, "R R R L L L", "t*6", accents: [0, 3], 60, 110, level: 2,
              "One whip of the arm for three notes."),
        hands("Threes across four", .technique, "R L R L R L R L R L R L R L R L", "s*16", accents: [0, 3, 6, 9, 12, 15], 60, 110, level: 3,
              "Accents every three notes. Keep hearing the beat."),
        hands("Accents in pairs", .technique, "R L R L R L R L", "s*8", accents: [0, 1, 6, 7], 65, 120, level: 2,
              "Two up, four down, two up."),
        kit("Kick pairs", .technique, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "k o-o-----o-o-----"], 70, 120,
            "Two kicks of the same weight. Heel or toe, stay loose."),
        kit("Kick doubles in sixteenths", .technique, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "k oo------oo------"], 55, 95, level: 3,
            "The second one louder than you think."),
    ]

    static let grooves: [KnownExercise] = [
        kit("Eighth-note rock", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "k o-------o-------"], 75, 140,
            "Kick and hi-hat land as one sound."),
        kit("Rock with a push", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "k o-----o-o-------"], 70, 130,
            "The kick before three leans into it. The hi-hat does not."),
        kit("Four on the floor", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "k o---o---o---o---"], 90, 128,
            "Backbeat and kick exactly together."),
        kit("Sixteenth-note hats", .grooves, 4, ["h xxxxxxxxxxxxxxxx", "s ----o-------o---", "k o-------o-------"], 65, 105, level: 2,
            "Both hands on the hats. The right one drops to the snare."),
        kit("Backbeat with ghosts", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s ----o-------o---", "g -------g-g-----g", "k o-------o-o-----"], 60, 100, level: 2,
            "Ghost notes an inch off the head."),
        kit("Half-time", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s --------o-------", "k o-----o-----o---"], 80, 140,
            "One backbeat, on three. Leave it room."),
        kit("Shuffle", .grooves, 3, ["h x-xx-xx-xx-x", "s ---o-----o--", "k o-----o-----"], 80, 140,
            "Long, short. The short one belongs to the next beat."),
        kit("Half-time shuffle", .grooves, 3, ["h x-xx-xx-xx-x", "s ------o-----", "g -g--g--g--g-", "k o-------o---"], 60, 95, level: 3,
            "Ghosts inside every triplet, one backbeat on three."),
        kit("Bossa nova", .grooves, 4, ["h x-x-x-x-x-x-x-x-", "s o-----o-----o---", "k o-----o-o-----o-"], 80, 140, level: 2,
            "Feet steady, cross-stick over the top."),
        kit("Train beat", .grooves, 4, ["g gggg-ggggggg-ggg", "s ----o-------o---", "k o---o---o---o---"], 75, 125, level: 2,
            "Snare never stops. Accent two and four."),
    ]

    static let fills: [KnownExercise] = [
        kit("Sixteenths round the kit", .fills, 4, ["s oooo------------", "t ----oooo--------", "f --------oooooooo", "k o---o---o---o---"], 65, 120,
            "Same volume on every drum."),
        kit("Hands and two kicks", .fills, 4, ["s oo------oo------", "t ----oo----------", "f ------------oo--", "k --oo--oo--oo--oo"], 60, 110, level: 2,
            "Four even notes. The kicks as strong as the hands."),
        kit("Triplets round the kit", .fills, 3, ["s ooo---------", "t ---ooo------", "f ------oooooo", "k o--o--o--o--"], 70, 130,
            "Start each drum with the other hand."),
        kit("Hand, hand, kick triplets", .fills, 3, ["s oo----oo----", "t ---oo-------", "f ---------oo-", "k --o--o--o--o"], 65, 125, level: 2,
            "Three to a beat, the foot last."),
        kit("Groove and fill", .fills, 4, [
            "h x-x-x-x-x-x-x-x-x-x-x-x---------", "s ----o-------o-------o---oo------", "t --------------------------oo----",
            "f ----------------------------oooo", "k o-------o-------o-------o---o---"], 70, 120,
            "The fill takes exactly two beats. Land on one."),
    ]

    static let independence: [KnownExercise] = [
        kit("Jazz ride and hi-hat", .independence, 3, ["r x--x-xx--x-x", "p ---x-----x--"], 90, 160,
            "Quarter notes lead. The skip note is light."),
        kit("Ride with snare on the third", .independence, 3, ["r x--x-xx--x-x", "g --g--g--g--g", "p ---x-----x--"], 80, 140, level: 2,
            "Snare with the skip note, softer than the ride."),
        kit("Kick against the ride", .independence, 3, ["r x--x-xx--x-x", "k --o-----o---", "p ---x-----x--"], 75, 130, level: 3,
            "The ride must not move when the kick lands."),
        kit("Snare on the e", .independence, 4, ["h x-x-x-x-x-x-x-x-", "s -o---o---o---o--", "k o---o---o---o---"], 55, 95, level: 2,
            "Right hand and kick hold. Left sits one sixteenth later."),
        kit("Snare on the a", .independence, 4, ["h x-x-x-x-x-x-x-x-", "s ---o---o---o---o", "k o---o---o---o---"], 55, 95, level: 2,
            "Late, not rushed. It belongs just before the beat."),
        kit("Samba feet, singles on top", .independence, 4, ["s oooooooooooooooo", "k o--oo--oo--oo--o", "p --x---x---x---x-"], 55, 100, level: 3,
            "Feet first, for as long as it takes. Then the hands."),
    ]

    static let reading: [KnownExercise] = [
        hands("Sixteenth families", .reading, "R L R L R R L R L R R L", "s*4 e s s s s e d s", 65, 110,
              "Four shapes of a beat. Say them before you play them."),
        hands("Eighths, triplets, sixteenths", .reading, "R L R L R L R L R L R L R L R L R L R L R L R L", "e*4 t*6 s*8 t*6", 60, 100, level: 2,
              "Change the notes, never the beat."),
        hands("Offbeat reading", .reading, "R L R L R R R L R R R", "s*4 e e s s e e e", 65, 110, level: 2,
              "Look one beat ahead of your hands."),
    ]

    static let improvisation: [KnownExercise] = [
        KnownExercise(name: "Trade fours", category: .improvisation, start: 90, target: 140,
                      how: "Four bars of time, four bars of you. Keep counting."),
        KnownExercise(name: "One idea, many ways", category: .improvisation, start: 80, target: 130,
                      how: "Pick a short phrase. Move it round the kit, turn it over."),
    ]

    private static let byName: [String: KnownExercise] = {
        var known: [String: KnownExercise] = [:]
        for exercise in rudiments + all { known[key(exercise.name)] = exercise }
        for rudiment in Rudiments.all {
            for alias in rudiment.aliases { known[key(alias)] = known[key(rudiment.name)] }
        }
        return known
    }()

    static func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespaces).lowercased() }

    /// Every exercise and rudiment Tava has a name for.
    static let names: [String] = (rudiments + all).map(\.name) + Rudiments.all.flatMap { [$0.name] + $0.aliases }

    static func known(_ name: String) -> KnownExercise? { byName[key(name)] }

    /// The exercises the library does not have yet, going by name.
    static func missing(from names: [String]) -> [KnownExercise] {
        let have = Set(names.map(key))
        return all.filter { !have.contains(key($0.name)) }
    }

    @discardableResult
    static func add(to context: ModelContext) -> Int {
        let names = (try? context.fetch(FetchDescriptor<Exercise>()))?.map(\.name) ?? []
        let new = missing(from: names)
        for exercise in new { context.insert(exercise.made()) }
        context.saveJournal()
        return new.count
    }
}

extension KnownExercise {
    /// A library entry for this exercise.
    func made() -> Exercise {
        Exercise(name: name, category: category, targetBPM: target, notes: how)
    }
}

/// Finds the notation for an exercise: one Tava knows by name, or the sticking the drummer
/// wrote in its notes.
enum Score {
    static func pattern(named name: String, notes: String = "") -> RhythmPattern? {
        Rudiments.pattern(named: name) ?? Repertoire.known(name)?.pattern ?? RhythmPattern(typed: notes)
    }
}

extension Exercise {
    @MainActor var pattern: RhythmPattern? { Score.pattern(named: name, notes: notes) }
}
