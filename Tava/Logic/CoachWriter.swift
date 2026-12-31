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
        @Guide(description: "One plain sentence, at most 18 words, telling the drummer why, using only the facts given")
        var sentence: String
    }

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static func facts(_ plan: SessionPlan, minutes: Int) -> String {
        (["The session is \(minutes) minutes."] + plan.focuses.map { "\($0.name) at \($0.bpm) BPM. \($0.reason)" }).joined(separator: "\n")
    }

    /// `options` are complete plans, one for each angle on offer.
    static func choose(among options: [SessionPlan], minutes: Int) async -> Day? {
        guard isAvailable, options.count > 1 else { return nil }
        let facts = options.map { "Option \($0.angle.rawValue):\n" + self.facts($0, minutes: minutes) }.joined(separator: "\n\n")
        let session = LanguageModelSession(instructions: """
            You plan practice for an experienced drummer. Choose one of the options and say why. \
            Speak to the drummer as "you". Be concrete and calm. No praise, no exclamation marks, no questions. \
            Never mention anything that is not in the facts.
            """)
        guard let choice = try? await session.respond(to: facts, generating: Choice.self).content,
            let angle = SessionPlan.Angle(rawValue: choice.angle),
            let plan = options.first(where: { $0.angle == angle }),
            let sentence = checked(choice.sentence, facts: self.facts(plan, minutes: minutes))
        else { return nil }
        return Day(angle: angle, sentence: sentence)
    }

    /// A sentence is used only if it is short, asks nothing, and every number in it was in
    /// the facts. A made-up tempo is worse than no sentence.
    static func checked(_ text: String, facts: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”")))
        guard (12...150).contains(text.count), !text.contains("?"), !text.contains("!"), !text.contains("\n") else { return nil }
        func numbers(_ text: String) -> Set<String> {
            Set(text.split { !$0.isNumber }.map(String.init))
        }
        guard numbers(text).isSubset(of: numbers(facts)) else { return nil }
        return text.hasSuffix(".") ? text : text + "."
    }
}
