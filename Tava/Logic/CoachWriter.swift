import Foundation
import FoundationModels

/// Lets the model on the device choose between plans the rules allow, and say why in its
/// own words. It is given facts and nothing else, runs without a network, and what it
/// writes is checked before it is shown. Where there is no model, the rules' own choice and
/// sentence stand.
enum CoachWriter {
    struct Day: Equatable, Sendable {
        var angle: SessionPlan.Angle
        var sentence: String
    }

    @Generable
    struct Choice {
        @Guide(description: "The kind of session that suits today best", .anyOf(["balance", "push", "repair"]))
        var angle: String
        @Guide(description: "One plain sentence, at most 18 words, naming one exercise from that option and what happened with it last time")
        var sentence: String
    }

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static func facts(_ block: PlanBlock) -> String {
        "\(block.name): \(block.reason). Today's tempo is \(block.bpm)."
    }

    /// `options` are complete plans, one for each angle on offer.
    static func choose(among options: [SessionPlan]) async -> Day? {
        guard isAvailable, options.count > 1 else { return nil }
        let facts = options.map { "Option \($0.angle.rawValue):\n" + $0.focuses.map(facts).joined(separator: "\n") }.joined(separator: "\n\n")
        let session = LanguageModelSession(instructions: """
            You plan practice for an experienced drummer. Choose one of the options and say why. \
            Speak to the drummer as "you". Be concrete and calm. No praise, no exclamation marks, no questions. \
            Never mention anything that is not in the facts. \
            Write a whole sentence that links what happened to what you do today, such as \
            "Flam tap was uneven at 95 last time, so you take it at 88 today."
            """)
        guard let choice = try? await session.respond(to: facts, generating: Choice.self).content,
            let angle = SessionPlan.Angle(rawValue: choice.angle),
            let plan = options.first(where: { $0.angle == angle }),
            let sentence = checked(choice.sentence, plan: plan.focuses)
        else { return nil }
        return Day(angle: angle, sentence: sentence)
    }

    /// A sentence is used only if it is short, asks nothing, and says of one exercise in the
    /// plan what happened and what tempo that leads to today. Every number in it has to be
    /// that exercise's own: a wrong tempo is worse than no sentence, and so are words that
    /// would fit any day.
    static func checked(_ text: String, plan: [PlanBlock]) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”")))
        let known = Set(plan.map(\.name) + Repertoire.names)
        /// The name as words of its own: "dragged" is not "Drag".
        func words(_ name: String) -> String { "(?<!\\w)\(NSRegularExpression.escapedPattern(for: name))(?!\\w)" }
        func names(_ name: String, in text: String) -> Bool {
            text.range(of: words(name), options: [.regularExpression, .caseInsensitive]) != nil
        }
        guard (12...150).contains(text.count), !text.contains("?"), !text.contains("!"), !text.contains("\n"),
            text.contains(", so "),
            // "Flam tap" is not about "Flam", also when only "Flam" is in the plan.
            let name = known.filter({ names($0, in: text) }).max(by: { $0.count < $1.count }),
            let block = plan.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { return nil }
        // One exercise, not one's trouble and another's tempo.
        // In one pass: an exercise can be called anything, also what stands in for it here.
        let rest = text.replacingOccurrences(of: words(name), with: "\n", options: [.regularExpression, .caseInsensitive])
        guard !known.contains(where: { names($0, in: rest) }) else { return nil }
        func numbers(_ text: String) -> Set<String> {
            Set(text.split { !$0.isNumber }.map(String.init))
        }
        // Where the tempo leads is the last number said.
        let last = text.split { !$0.isNumber }.last.map(String.init)
        guard last == String(block.bpm), numbers(text).isSubset(of: numbers(facts(block))) else { return nil }
        return text.hasSuffix(".") ? text : text + "."
    }
}
