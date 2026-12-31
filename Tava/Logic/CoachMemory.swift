import Foundation
import Observation

/// What the drummer told the coach, and what that changes.
struct CoachAnswer: Codable, Equatable, Sendable {
    enum Effect: String, Codable, Sendable {
        /// Tomorrow is lighter.
        case tiredHands
        /// This exercise goes down, or up, next time.
        case tooFast, tooEasy
        /// Out of the plans for two weeks.
        case rest
        /// Plans get shorter.
        case shorter
        /// Good to know; the plan stays as it is.
        case none
    }

    var date: Date
    var kind: CoachQuestion.Kind
    /// The exercise asked about, as `Repertoire.key`. Empty when it was about the session.
    var exercise: String
    var effect: Effect
}

/// One question with its answers. There is nothing to type: each answer is one tap and
/// changes something the drummer can see.
struct CoachQuestion: Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case dropped, skipped, untested, cutShort
    }

    struct Option: Equatable, Sendable, Identifiable {
        var title: String
        var effect: CoachAnswer.Effect
        /// What will happen, shown once it is chosen.
        var result: String
        var id: String { title }
    }

    var kind: Kind
    var exercise: String
    var text: String
    var options: [Option]
    var id: String { kind.rawValue + exercise }
}

/// How a guided session went against its plan.
struct SessionTrace: Codable, Equatable, Sendable {
    var date: Date
    var plannedSeconds: Double
    var playedSeconds: Double
    /// Exercises left early, as `Repertoire.key`.
    var skipped: [String]
}

extension Coach {
    /// Days before the same thing is asked again.
    static let askAgainDays = 10.0

    /// A question only when something in the session needs explaining and the answer would
    /// change the next plan. Most sessions end without one, and never more than one a day.
    static func question(
        played: [EntrySample], history: [EntrySample], traces: [SessionTrace], answers: [CoachAnswer], now: Date, calendar: Calendar
    ) -> CoachQuestion? {
        guard !answers.contains(where: { calendar.isDate($0.date, inSameDayAs: now) }) else { return nil }
        func isNew(_ kind: CoachQuestion.Kind, _ exercise: String) -> Bool {
            !answers.contains { $0.kind == kind && $0.exercise == exercise && now.timeIntervalSince($0.date) < askAgainDays * 86_400 }
        }

        // Much looser than usual at a tempo that is normally fine.
        let drops = played.compactMap { entry -> (EntrySample, Double)? in
            guard let score = entry.timing, let bpm = entry.bpm else { return nil }
            let before = history.filter {
                $0.name == entry.name && $0.start < entry.start && $0.sessionID != entry.sessionID && abs(($0.bpm ?? 0) - bpm) <= 4
            }.compactMap(\.timing).suffix(6)
            guard before.count >= 3 else { return nil }
            let drop = Double(before.reduce(0, +)) / Double(before.count) - Double(score)
            return drop >= 15 && isNew(.dropped, Repertoire.key(entry.name)) ? (entry, drop) : nil
        }
        if let (entry, _) = drops.max(by: { $0.1 < $1.1 }), let bpm = entry.bpm {
            return CoachQuestion(
                kind: .dropped, exercise: Repertoire.key(entry.name),
                text: "\(entry.name) at \(bpm) was looser than you usually play it. What was it?",
                options: [
                    .init(title: "Tired hands", effect: .tiredHands, result: "Your next session is lighter."),
                    .init(title: "Too fast today", effect: .tooFast, result: "It comes back at \(max(30, bpm - lowerStep))."),
                    .init(title: "Just an off day", effect: .none, result: "Then nothing changes."),
                ])
        }

        // Left early twice in the last three guided sessions.
        let recent = traces.suffix(3)
        if let skipped = recent.last?.skipped.first(where: { name in
            recent.filter { $0.skipped.contains(name) }.count >= 2 && isNew(.skipped, name)
        }) {
            let title = played.first { Repertoire.key($0.name) == skipped }?.name ?? skipped.prefix(1).uppercased() + skipped.dropFirst()
            return CoachQuestion(
                kind: .skipped, exercise: skipped, text: "You have cut \(title) short twice. Leave it out for a while?",
                options: [
                    .init(title: "Rest it two weeks", effect: .rest, result: "It stays in your library and out of the plan."),
                    .init(title: "Keep it", effect: .none, result: "It stays in."),
                ])
        }

        // Three days at one tempo with nothing measured and nothing said: no way to know
        // whether to move it.
        for entry in played where entry.timing == nil && entry.rating == nil {
            guard let bpm = entry.bpm, entry.category != .warmup, entry.category != .improvisation,
                isNew(.untested, Repertoire.key(entry.name)) else { continue }
            let same = (history + [entry]).filter { $0.name == entry.name }.sorted { $0.start < $1.start }.suffix(6)
            guard Set(same.map { calendar.startOfDay(for: $0.start) }).count >= 3,
                same.allSatisfy({ $0.bpm == bpm && $0.timing == nil && $0.rating == nil }) else { continue }
            return CoachQuestion(
                kind: .untested, exercise: Repertoire.key(entry.name), text: "Three days of \(entry.name) at \(bpm). How does it sit?",
                options: [
                    .init(title: "Easy", effect: .tooEasy, result: "Next time it goes up to \(bpm + raiseStep)."),
                    .init(title: "Still work", effect: .none, result: "It stays at \(bpm)."),
                    .init(title: "Too fast", effect: .tooFast, result: "It comes back at \(max(30, bpm - lowerStep))."),
                ])
        }

        // Stopped well before the end twice running.
        let last = traces.suffix(2)
        if last.count == 2, last.allSatisfy({ $0.playedSeconds < $0.plannedSeconds * 0.6 }), isNew(.cutShort, "") {
            return CoachQuestion(
                kind: .cutShort, exercise: "", text: "You stopped early twice. Would shorter sessions fit better?",
                options: [
                    .init(title: "Yes, shorter", effect: .shorter, result: "Your plans get shorter from now on."),
                    .init(title: "No, just busy", effect: .none, result: "The length stays."),
                ])
        }
        return nil
    }
}

/// The coach's own notes. Kept on this device: they shape the plan and are not part of the
/// journal that syncs.
@Observable
final class CoachMemory {
    private struct Stored: Codable {
        var answers: [CoachAnswer] = []
        var traces: [SessionTrace] = []
        var asked: [CoachAnswer]?
    }

    private(set) var answers: [CoachAnswer] = []
    private(set) var traces: [SessionTrace] = []
    /// Questions shown, answered or not, so that one left alone is not put again.
    private(set) var asked: [CoachAnswer] = []
    /// Planned minutes, once chosen. Nil follows what the drummer usually plays.
    var minutes: Int? {
        didSet { defaults.set(minutes, forKey: "plan.minutes") }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        minutes = defaults.object(forKey: "plan.minutes") as? Int
        if let data = defaults.data(forKey: "coach.memory"), let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            answers = stored.answers
            traces = stored.traces
            asked = stored.asked ?? []
        }
    }

    func record(_ option: CoachQuestion.Option, to question: CoachQuestion, now: Date = .now) {
        answers.append(CoachAnswer(date: now, kind: question.kind, exercise: question.exercise, effect: option.effect))
        if option.effect == .shorter, let last = traces.last {
            // What was actually played, on a multiple of five.
            minutes = max(PlanRequest.minuteRange.lowerBound, Int((last.playedSeconds / 300).rounded()) * 5)
        }
        save(now: now)
    }

    func recordAsked(_ question: CoachQuestion, now: Date = .now) {
        asked.append(CoachAnswer(date: now, kind: question.kind, exercise: question.exercise, effect: .none))
        save(now: now)
    }

    func record(_ trace: SessionTrace, now: Date = .now) {
        traces.append(trace)
        save(now: now)
    }

    private func save(now: Date) {
        answers.removeAll { now.timeIntervalSince($0.date) > 90 * 86_400 }
        asked.removeAll { now.timeIntervalSince($0.date) > 90 * 86_400 }
        traces = traces.suffix(20)
        defaults.set(try? JSONEncoder().encode(Stored(answers: answers, traces: traces, asked: asked)), forKey: "coach.memory")
    }
}
