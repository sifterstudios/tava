import Foundation
import SwiftData

/// The 40 standard snare drum rudiments, with the sticking of each. A capital letter is a
/// full stroke, a small one a grace note. They go in the library as ordinary exercises.
enum Rudiments {
    struct Rudiment: Equatable, Sendable {
        var name: String
        var sticking: String
        /// Names the same rudiment already goes by in the starter set.
        var aliases: [String] = []
    }

    static let all: [Rudiment] = [
        // Rolls
        Rudiment(name: "Single stroke roll", sticking: "R L R L  R L R L"),
        Rudiment(name: "Single stroke four", sticking: "R L R L  R L R L"),
        Rudiment(name: "Single stroke seven", sticking: "R L R L R L R  L R L R L R L"),
        Rudiment(name: "Multiple bounce roll", sticking: "Rz Lz Rz Lz"),
        Rudiment(name: "Triple stroke roll", sticking: "R R R  L L L"),
        Rudiment(name: "Double stroke open roll", sticking: "R R L L  R R L L", aliases: ["Double stroke roll"]),
        Rudiment(name: "Five stroke roll", sticking: "R R L L R  L L R R L"),
        Rudiment(name: "Six stroke roll", sticking: "R L L R R L"),
        Rudiment(name: "Seven stroke roll", sticking: "R R L L R R L"),
        Rudiment(name: "Nine stroke roll", sticking: "R R L L R R L L R"),
        Rudiment(name: "Ten stroke roll", sticking: "R R L L R R L L R L"),
        Rudiment(name: "Eleven stroke roll", sticking: "R R L L R R L L R R L"),
        Rudiment(name: "Thirteen stroke roll", sticking: "R R L L R R L L R R L L R"),
        Rudiment(name: "Fifteen stroke roll", sticking: "R R L L R R L L R R L L R R L"),
        Rudiment(name: "Seventeen stroke roll", sticking: "R R L L R R L L R R L L R R L L R"),
        // Diddles
        Rudiment(name: "Single paradiddle", sticking: "R L R R  L R L L", aliases: ["Paradiddle"]),
        Rudiment(name: "Double paradiddle", sticking: "R L R L R R  L R L R L L"),
        Rudiment(name: "Triple paradiddle", sticking: "R L R L R L R R  L R L R L R L L"),
        Rudiment(name: "Paradiddle-diddle", sticking: "R L R R L L"),
        // Flams
        Rudiment(name: "Flam", sticking: "lR  rL"),
        Rudiment(name: "Flam accent", sticking: "lR L R  rL R L"),
        Rudiment(name: "Flam tap", sticking: "lR R  rL L"),
        Rudiment(name: "Flamacue", sticking: "lR L R L lR"),
        Rudiment(name: "Flam paradiddle", sticking: "lR L R R  rL R L L"),
        Rudiment(name: "Single flammed mill", sticking: "lR R L R  rL L R L"),
        Rudiment(name: "Flam paradiddle-diddle", sticking: "lR L R R L L  rL R L L R R"),
        Rudiment(name: "Pataflafla", sticking: "lR L R rL  lR L R rL"),
        Rudiment(name: "Swiss army triplet", sticking: "lR R L  lR R L"),
        Rudiment(name: "Inverted flam tap", sticking: "lR L  rL R"),
        Rudiment(name: "Flam drag", sticking: "lR L L R  rL R R L"),
        // Drags
        Rudiment(name: "Drag", sticking: "llR  rrL"),
        Rudiment(name: "Single drag tap", sticking: "llR L  rrL R"),
        Rudiment(name: "Double drag tap", sticking: "llR llR L  rrL rrL R"),
        Rudiment(name: "Lesson 25", sticking: "llR L R  llR L R"),
        Rudiment(name: "Single dragadiddle", sticking: "RR L R R  LL R L L"),
        Rudiment(name: "Drag paradiddle no. 1", sticking: "R llR L R R  L rrL R L L"),
        Rudiment(name: "Drag paradiddle no. 2", sticking: "R llR llR L R R  L rrL rrL R L L"),
        Rudiment(name: "Single ratamacue", sticking: "llR L R L  rrL R L R"),
        Rudiment(name: "Double ratamacue", sticking: "llR llR L R L  rrL rrL R L R"),
        Rudiment(name: "Triple ratamacue", sticking: "llR llR llR L R L  rrL rrL rrL R L R"),
    ]

    /// The rudiments the library does not have yet, going by name.
    static func missing(from names: [String]) -> [Rudiment] {
        let have = Set(names.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return all.filter { rudiment in
            !([rudiment.name] + rudiment.aliases).contains { have.contains($0.lowercased()) }
        }
    }

    /// Adds the rudiments that are missing and returns how many that was.
    @discardableResult
    static func add(to context: ModelContext) -> Int {
        let names = (try? context.fetch(FetchDescriptor<Exercise>()))?.map(\.name) ?? []
        let new = missing(from: names)
        for rudiment in new {
            // A long sticking reads better with one hand's lead per line.
            let sticking = rudiment.sticking.count > 20
                ? rudiment.sticking.replacingOccurrences(of: "  ", with: "\n") : rudiment.sticking
            context.insert(Exercise(name: rudiment.name, category: .rudiments, notes: sticking))
        }
        context.saveJournal()
        return new.count
    }
}
