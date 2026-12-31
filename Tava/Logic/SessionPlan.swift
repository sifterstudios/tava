import Foundation

/// One stretch of a guided session: an exercise at a tempo for a number of bars.
struct PlanBlock: Identifiable, Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case warmup, focus, again, close
    }

    var id = UUID()
    var name: String
    var category: ExerciseCategory
    var role: Role
    var bpm: Int
    var beats = 4
    var bars: Int
    var clicks = Subdivision.quarter
    /// Why it is in today's session.
    var reason: String
    /// What to do or listen for while playing.
    var cue: String?
    /// The tempo it was last played at, when today's differs.
    var previousBPM: Int?
    /// No tempo of its own: counted in, then left alone.
    var isFree = false
    /// Round two may go up to here if round one was tight. Nil when it should not.
    var ceiling: Int?

    var seconds: Double { Double(bars * beats) * 60 / Double(bpm) }

    /// Bars for about this long, in whole times through the pattern.
    static func bars(for seconds: Double, bpm: Int, beats: Int, patternBars: Int) -> Int {
        let unit = patternBars > 4 ? patternBars : 4 % patternBars == 0 ? 4 : patternBars * 2
        let bars = seconds * Double(bpm) / 60 / Double(beats)
        return max(unit, Int((bars / Double(unit)).rounded()) * unit)
    }
}

/// Today's session: what to play, in order, and why.
struct SessionPlan: Equatable, Sendable {
    enum Angle: String, CaseIterable, Sendable {
        case balance, push, repair, easy

        var title: String {
            switch self {
            case .balance: "Keep it balanced"
            case .push: "Move something up"
            case .repair: "Tidy up"
            case .easy: "Take it easy"
            }
        }
    }

    var angle: Angle
    var blocks: [PlanBlock]
    /// Why the day looks like this, in a sentence.
    var why: String
    /// Exercises that could take a block's place, best first.
    var alternatives: [String]

    var seconds: Double { blocks.reduce(0) { $0 + $1.seconds } }
    /// The exercises worked on, once each, in the order they come.
    var focuses: [PlanBlock] { blocks.filter { $0.role == .focus } }
}

/// A line of the plan as it is read: the warm-up as one, and an exercise once however many
/// rounds it has.
struct PlanItem: Identifiable, Equatable, Sendable {
    var role: PlanBlock.Role
    var blocks: [PlanBlock]
    var id: String { role == .warmup ? "warmup" : blocks[0].name }
    var seconds: Double { blocks.reduce(0) { $0 + $1.seconds } }
}

extension SessionPlan {
    var items: [PlanItem] {
        var items: [PlanItem] = []
        for block in blocks {
            if let index = items.firstIndex(where: { block.role == .warmup ? $0.role == .warmup : $0.role != .warmup && $0.blocks[0].name == block.name }) {
                items[index].blocks.append(block)
            } else {
                items.append(PlanItem(role: block.role, blocks: [block]))
            }
        }
        return items
    }
}

/// What the drummer asked for on top of what the planner would choose.
struct PlanRequest: Equatable, Sendable {
    var minutes: Int
    var angle: SessionPlan.Angle?
    /// Must be in, in this order.
    var pinned: [String] = []
    /// Must not be.
    var dropped: Set<String> = []
    /// How the work is ordered, by name. What is not named comes last.
    var order: [String] = []
    /// Exercises to work on, when the drummer took one out or put one in.
    var count: Int?
    var skipsWarmup = false
    /// What to end on.
    var closing: String?

    static let minuteRange = 5...90
}

/// An exercise as the planner sees it.
struct Candidate: Equatable, Sendable {
    var name: String
    var category: ExerciseCategory
    var pattern: RhythmPattern?
    /// In the library already. Otherwise one Tava knows and could introduce.
    var isOwned: Bool
    var isFavorite = false
    var start: Int
    var target: Int?
    var level = 1
    var opens = false
    var how: String?
    /// Finished practice of it, oldest first.
    var history: [EntrySample] = []
    /// The latest takes Tava listened to, oldest first.
    var takes: [Take] = []

    var key: String { Repertoire.key(name) }
    var last: EntrySample? { history.last }
}

/// Plans a session from the journal. The rules follow what is known about how skills are
/// learned; docs/coaching.md says which rule rests on what.
enum Planner {
    struct Input: Sendable {
        var candidates: [Candidate]
        var entries: [EntrySample]
        var day: DaySample?
        var answers: [CoachAnswer] = []
        var now: Date
        var calendar: Calendar
    }

    /// Where an exercise should be played next, and what says so.
    struct Tempo: Equatable, Sendable {
        var bpm: Int
        var move: Advice.Move
        var reason: String
        var focus: String?
    }

    /// One thing going up at a time is progress; several is a gamble.
    static let maximumRaises = 2
    /// No single exercise for longer than this without a change.
    static let longestBlock = 240.0

    // MARK: Tempo

    /// Raises only on evidence: tight takes, good ratings, or the drummer saying so. With
    /// none, it stays where it was.
    static func tempo(for candidate: Candidate, answers: [CoachAnswer], easy: Bool) -> Tempo {
        let limit = candidate.target ?? Metronome.bpmRange.upperBound
        guard let last = candidate.history.last(where: { $0.bpm != nil }), let bpm = last.bpm else {
            let start = min(candidate.start, limit)
            return Tempo(bpm: easy ? max(40, start - 5) : start, move: .hold, reason: candidate.isOwned ? "First time at a tempo" : "New to you")
        }
        var result = Tempo(bpm: bpm, move: bpm >= limit ? .atTarget : .hold, reason: "Last at \(bpm)")
        let told = answers.last { $0.exercise == candidate.key && $0.date > last.start }
        // Rounds of one session are one verdict.
        let sessions = bySession(candidate.history.filter { $0.bpm != nil })
        let rated = sessions.compactMap { rounds in rounds.last { $0.bpm == bpm && $0.rating != nil }?.rating }.suffix(2)
        if told?.effect == .tooFast {
            result = Tempo(bpm: max(Metronome.bpmRange.lowerBound, bpm - Coach.lowerStep), move: .lower, reason: "You said \(bpm) was too fast")
        } else if told?.effect == .tooEasy, bpm < limit {
            result = Tempo(bpm: min(limit, bpm + Coach.raiseStep), move: .raise, reason: "You said \(bpm) felt easy")
        } else if let take = candidate.takes.last, take.start >= last.start,
            let advice = Coach.advice(candidate.takes, target: candidate.target, pattern: candidate.pattern)
        {
            result = Tempo(bpm: advice.bpm, move: advice.move, reason: advice.reason, focus: advice.focus)
        } else if rated.count == 2, rated.allSatisfy({ $0 >= 4 }), bpm < limit {
            result = Tempo(bpm: min(limit, bpm + Coach.raiseStep), move: .raise, reason: "Solid twice at \(bpm)")
        } else if let rating = last.rating, rating <= 2 {
            result = Tempo(bpm: max(Metronome.bpmRange.lowerBound, bpm - Coach.lowerStep), move: .lower, reason: "Shaky at \(bpm) last time")
        }
        // Four sessions on one spot with a verdict each time: come at it from below.
        let lately = sessions.suffix(4)
        if result.move == .hold, lately.count == 4, lately.allSatisfy({ rounds in
            rounds.allSatisfy { $0.bpm == bpm } && rounds.contains { $0.timing != nil || $0.rating != nil }
        }) {
            result = Tempo(
                bpm: max(Metronome.bpmRange.lowerBound, bpm - Coach.lowerStep), move: .lower,
                reason: "Four sessions at \(bpm). Easier today, then past it", focus: result.focus)
        }
        if easy, result.move == .raise {
            result = Tempo(bpm: bpm, move: .hold, reason: "Holding at \(bpm) today", focus: result.focus)
        }
        return result
    }

    /// Entries of one session together, oldest first. One without a session stands alone.
    private static func bySession(_ history: [EntrySample]) -> [[EntrySample]] {
        var groups: [[EntrySample]] = [], place: [UUID: Int] = [:]
        for entry in history {
            if let id = entry.sessionID, let index = place[id] {
                groups[index].append(entry)
            } else {
                if let id = entry.sessionID { place[id] = groups.count }
                groups.append([entry])
            }
        }
        return groups
    }

    /// Ready to go up, on a day when enough goes up already.
    static func held(_ tempo: Tempo, history: [EntrySample]) -> Tempo {
        guard tempo.move == .raise, let bpm = history.last(where: { $0.bpm != nil })?.bpm else { return tempo }
        return Tempo(bpm: bpm, move: .hold, reason: "Ready to go up. Today it holds at \(bpm)", focus: tempo.focus)
    }

    // MARK: The day

    /// A short night, a rough day, tired hands or far more playing than usual: nothing goes
    /// up and nothing hard is added.
    static func strain(_ input: Input) -> String? {
        let today = input.calendar.startOfDay(for: input.now)
        if input.answers.contains(where: { $0.effect == .tiredHands && input.now.timeIntervalSince($0.date) < 36 * 3600 }) {
            return "Your hands were tired last time, so nothing goes up today."
        }
        if let sleep = input.day?.sleepHours, sleep < 6 { return "Short night, so nothing goes up today." }
        if let mood = input.day?.mood, mood <= 1 { return "Rough day, so nothing goes up today." }
        guard let recent = input.calendar.date(byAdding: .day, value: -2, to: today),
            let before = input.calendar.date(byAdding: .day, value: -28, to: today) else { return nil }
        var lately = 0.0, usual = 0.0
        for entry in input.entries where entry.start >= before {
            if entry.start >= recent { lately += entry.seconds } else { usual += entry.seconds }
        }
        // Twice the usual three days, and at least two hours of it.
        if lately > 7200, usual > 0, lately > 2 * usual / 26 * 3 {
            return "You have played twice your usual these three days, so today is lighter."
        }
        return nil
    }

    /// The length this drummer usually plays, on a multiple of five.
    static func usualMinutes(_ entries: [EntrySample], calendar: Calendar) -> Int {
        let days = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.start) }
            .sorted { $0.key > $1.key }.prefix(10).map { $0.value.reduce(0) { $0 + $1.seconds } / 60 }.sorted()
        guard days.count >= 3 else { return 20 }
        return min(45, max(10, Int((days[days.count / 2] / 5).rounded()) * 5))
    }

    // MARK: Choosing

    private struct Scored {
        var candidate: Candidate
        var tempo: Tempo
        var score: Double
        var reason: String
        var isHeld = false
    }

    static func plan(_ request: PlanRequest, _ input: Input) -> SessionPlan {
        let minutes = min(PlanRequest.minuteRange.upperBound, max(PlanRequest.minuteRange.lowerBound, request.minutes))
        let strain = strain(input)
        let easy = strain != nil || request.angle == .easy
        let practised = Stats.practicedDays(input.entries, calendar: input.calendar).count
        let ability = practised < 10 ? 1 : practised < 40 ? 2 : 3
        let resting = Set(input.answers.filter { $0.effect == .rest && input.now.timeIntervalSince($0.date) < 14 * 86_400 }.map(\.exercise))
        let dropped = Set(request.dropped.map(Repertoire.key)), pinned = request.pinned.map(Repertoire.key)
        let usable = input.candidates.filter { !dropped.contains($0.key) && (!resting.contains($0.key) || pinned.contains($0.key)) }

        // Choose the day's angle from what the takes say, unless the drummer did.
        let tempos = Dictionary(usable.map { ($0.key, tempo(for: $0, answers: input.answers, easy: easy)) }, uniquingKeysWith: { first, _ in first })
        let raises = usable.filter { tempos[$0.key]?.move == .raise }.count
        let loose = usable.filter { tempos[$0.key]?.move == .lower }.count
        let angle = request.angle ?? (easy ? .easy : loose >= 2 && loose > raises ? .repair : raises >= 2 ? .push : .balance)

        let areaSeconds = recentAreas(input)
        let ranked = usable.filter { $0.category != .warmup && !$0.opens }.map { candidate in
            score(candidate, tempo: tempos[candidate.key]!, angle: angle, areas: areaSeconds, input: input)
        }.sorted { ($0.score, $1.candidate.name) > ($1.score, $0.candidate.name) }

        // Shape: a warm-up, the work, and from twenty minutes something to end on.
        let total = Double(minutes) * 60
        let warmSeconds = request.skipsWarmup ? 0 : min(480, max(75, total * 0.2))
        let closes = minutes >= 20
        let closeSeconds = closes ? min(360, max(120, total * 0.12)) : 0
        let count = request.count ?? (minutes < 10 ? 1 : minutes < 20 ? 2 : minutes < 30 ? 3 : minutes < 45 ? 4 : minutes < 60 ? 5 : 6)

        var chosen: [Scored] = pinned.compactMap { key in ranked.first { $0.candidate.key == key } }
        let asked = request.closing.map(Repertoire.key).flatMap { key in ranked.first { $0.candidate.key == key } }
        chosen.removeAll { $0.candidate.key == asked?.candidate.key }
        var closing = closes ? asked ?? ranked.first { item in
            (item.candidate.category == .improvisation || item.candidate.category == .repertoire)
                && !chosen.contains { $0.candidate.key == item.candidate.key }
                && item.candidate.level <= ability
        } : nil
        var newcomers = chosen.filter { $0.candidate.history.isEmpty }.count
        var raised = chosen.filter { $0.tempo.move == .raise }.count
        // With no journal everything is new. Otherwise one new thing a session is plenty.
        let newLimit = practised < 3 ? count : easy ? 0 : 1
        let raising = Set(ranked.filter { $0.tempo.move == .raise }.map(\.candidate.name))
        while chosen.count < count {
            let areas = chosen.map(\.candidate.category), isFull = raised >= maximumRaises
            let next = ranked.filter { item in
                let candidate = item.candidate
                return !chosen.contains { $0.candidate.key == candidate.key }
                    && candidate.category != .improvisation && candidate.key != closing?.candidate.key
                    && (candidate.level <= ability || candidate.isOwned && !candidate.history.isEmpty) && !(easy && candidate.level > 2)
                    && (!candidate.history.isEmpty || newcomers < newLimit || candidate.isFavorite)
            }.max { a, b in
                // Once enough goes up, being ready to go up no longer speaks for a thing.
                func due(_ item: Scored) -> Double { item.score - (isFull && raising.contains(item.candidate.name) ? 1 : 0) }
                func value(_ item: Scored) -> Double { due(item) * pow(0.4, Double(areas.filter { $0 == item.candidate.category }.count)) }
                return (value(a), b.candidate.name) < (value(b), a.candidate.name)
            }
            guard var next else { break }
            if next.candidate.history.isEmpty { newcomers += 1 }
            if next.tempo.move == .raise {
                if raised >= maximumRaises {
                    next.tempo = held(next.tempo, history: next.candidate.history)
                    next.reason = next.tempo.reason
                    next.isHeld = true
                } else {
                    raised += 1
                }
            }
            chosen.append(next)
        }

        // What was put in by hand and what it ends on count towards the limit too.
        var goingUp = 0
        func limit(_ item: inout Scored) {
            guard item.tempo.move == .raise else { return }
            goingUp += 1
            guard goingUp > maximumRaises else { return }
            item.tempo = held(item.tempo, history: item.candidate.history)
            // It may not go up in round two either.
            item.isHeld = true
            item.reason = item.tempo.reason
        }
        for index in chosen.indices { limit(&chosen[index]) }
        if closing != nil { limit(&closing!) }

        if !request.order.isEmpty {
            let order = request.order.map(Repertoire.key)
            chosen = chosen.enumerated().sorted { a, b in
                (order.firstIndex(of: a.element.candidate.key) ?? 99, a.offset) < (order.firstIndex(of: b.element.candidate.key) ?? 99, b.offset)
            }.map(\.element)
        }

        var blocks = request.skipsWarmup ? [] : warmup(seconds: warmSeconds, candidates: usable, input: input, easy: easy, pinned: pinned)
        let used = blocks.reduce(0) { $0 + $1.seconds }
        if !chosen.isEmpty {
            // Longer work comes round again instead of going on: coming back to a thing is
            // harder than staying with it, and stays learned better.
            let share = max(60, total - used - closeSeconds) / Double(chosen.count)
            let rounds = max(1, Int((share / 210).rounded(.up)))
            for round in 0..<rounds {
                for item in chosen {
                    blocks.append(block(
                        item, seconds: min(longestBlock, share / Double(rounds)), role: round == 0 ? .focus : .again,
                        reason: round == 0 ? item.reason : "Round \(round + 1)"))
                }
            }
        }
        if let closing { blocks.append(block(closing, seconds: closeSeconds, role: .close, reason: "To end on")) }

        let taken = Set(blocks.map { Repertoire.key($0.name) })
        return SessionPlan(
            angle: angle, blocks: blocks, why: strain ?? why(angle: angle, chosen: chosen),
            alternatives: ranked.filter { !taken.contains($0.candidate.key) && $0.candidate.level <= max(2, ability) }.map(\.candidate.name))
    }

    /// Seconds per skill area over the last four weeks.
    private static func recentAreas(_ input: Input) -> [ExerciseCategory: TimeInterval] {
        guard let from = input.calendar.date(byAdding: .day, value: -27, to: input.calendar.startOfDay(for: input.now)) else { return [:] }
        return input.entries.reduce(into: [:]) { if $1.start >= from { $0[$1.category, default: 0] += $1.seconds } }
    }

    private static func score(
        _ candidate: Candidate, tempo: Tempo, angle: SessionPlan.Angle, areas: [ExerciseCategory: TimeInterval], input: Input
    ) -> Scored {
        // Each thing that speaks for it, with the words for it. The strongest gives the reason.
        var points: [(Double, String?)] = [(0.4, nil)]
        let days = candidate.last.map {
            input.calendar.dateComponents([.day], from: input.calendar.startOfDay(for: $0.start), to: input.calendar.startOfDay(for: input.now)).day ?? 0
        }
        if let days {
            // Shaky things come back soon, settled ones are left longer.
            let interval: Double = switch tempo.move {
            case .lower: 1
            case .raise, .hold: 2
            case .atTarget: 7
            }
            points.append((min(1.2, 0.6 * Double(days) / interval), days >= 14 ? "Not played for \(days) days" : nil))
        }
        let total = ExerciseCategory.skillAreas.reduce(0) { $0 + (areas[$1] ?? 0) }
        if total > 1800, ExerciseCategory.skillAreas.contains(candidate.category) {
            let share = (areas[candidate.category] ?? 0) / total
            if share < 0.05 {
                let area = candidate.category.title.lowercased()
                points.append((share == 0 ? 1.8 : 1.2, share == 0 ? "No \(area) in four weeks" : "Hardly any \(area) in four weeks"))
            }
        }
        switch tempo.move {
        case .raise: points.append((angle == .push ? 1.6 : 0.9, tempo.reason + (tempo.reason.hasSuffix(".") ? "" : ". Up to \(tempo.bpm).")))
        case .lower: points.append((angle == .repair ? 1.6 : 1.0, tempo.reason))
        case .hold, .atTarget: if tempo.focus != nil { points.append((0.7, tempo.focus)) }
        }
        if let target = candidate.target, case let bpm = tempo.bpm, !candidate.history.isEmpty, bpm < target, Double(bpm) >= Double(target) * 0.92 {
            points.append((angle == .push ? 1.0 : 0.6, "\(target - bpm) BPM from your target of \(target)"))
        }
        // What is written out can be shown and heard note by note.
        if candidate.pattern != nil { points.append((0.3, nil)) }
        if candidate.isFavorite { points.append((0.35, nil)) }
        if candidate.history.isEmpty { points.append((candidate.isOwned ? 0.5 : 0.15, candidate.how.map { "New. \($0)" } ?? "New to you")) }
        var score = points.reduce(0) { $0 + $1.0 }
        // Once a day is what sleep can work on.
        if days == 0 { score *= 0.3 }
        let reason = points.filter { $0.1 != nil }.max { $0.0 < $1.0 }?.1
            ?? candidate.last.flatMap { last in last.bpm.map { "At \($0) BPM \(days == 0 ? "earlier today" : days == 1 ? "yesterday" : "\(days ?? 0) days ago")" } }
            ?? candidate.how ?? "In your library"
        return Scored(candidate: candidate, tempo: tempo, score: score, reason: reason)
    }

    private static func block(_ item: Scored, seconds: Double, role: PlanBlock.Role, reason: String) -> PlanBlock {
        let pattern = item.candidate.pattern
        let beats = pattern?.beatsPerBar ?? 4
        return PlanBlock(
            name: item.candidate.name, category: item.candidate.category, role: role, bpm: item.tempo.bpm, beats: beats,
            bars: PlanBlock.bars(for: seconds, bpm: item.tempo.bpm, beats: beats, patternBars: pattern?.bars ?? 4),
            clicks: pattern?.clicks ?? .quarter, reason: reason, cue: item.tempo.focus ?? item.candidate.how,
            previousBPM: item.candidate.history.last { $0.bpm != nil }?.bpm.flatMap { $0 == item.tempo.bpm ? nil : $0 },
            // One step a day: what already goes up today does not go up twice.
            ceiling: item.tempo.move == .hold && !item.isHeld ? item.candidate.target : nil)
    }

    /// Large motions first, all at one tempo so the click never changes: one long piece in
    /// which only the exercise moves.
    private static func warmup(
        seconds: Double, candidates: [Candidate], input: Input, easy: Bool, pinned: [String]
    ) -> [PlanBlock] {
        let openers = candidates.filter { $0.opens || $0.category == .warmup && ($0.isFavorite || pinned.contains($0.key)) }
        guard !openers.isEmpty else { return [] }
        let past = openers.flatMap(\.history).filter { $0.bpm != nil }.sorted { $0.start < $1.start }
        var bpm = past.last?.bpm ?? 80
        // Up when the last three days of warming up here went well.
        let days = Dictionary(grouping: past.filter { $0.bpm == bpm }) { input.calendar.startOfDay(for: $0.start) }
        let marks = past.suffix(12).filter { $0.bpm == bpm }.compactMap { entry in
            entry.timing.map(Double.init) ?? entry.rating.map { Double($0) * 20 }
        }
        if !easy, days.count >= 3, marks.count >= 3, marks.reduce(0, +) / Double(marks.count) >= 75 { bpm += 5 }
        bpm = min(140, max(60, easy ? bpm - 5 : bpm))

        let count = min(openers.count, max(2, Int((seconds / 55).rounded())))
        let order = openers.sorted { a, b in
            let known = Repertoire.warmups.map(\.name)
            return (known.firstIndex(of: a.name) ?? 99, a.name) < (known.firstIndex(of: b.name) ?? 99, b.name)
        }
        // The first is always the same; which others follow turns from day to day.
        let day = input.calendar.ordinality(of: .day, in: .era, for: input.now) ?? 0
        let rest = Array(order.dropFirst().enumerated())
        let others = rest.sorted { a, b in
            let first = pinned.contains(a.element.key), second = pinned.contains(b.element.key)
            if first != second { return first }
            return (a.offset + day) % max(1, rest.count) < (b.offset + day) % max(1, rest.count)
        }.prefix(count - 1).sorted { $0.offset < $1.offset }.map(\.element)
        return ([order[0]] + others).map { opener in
            let pattern = opener.pattern
            let beats = pattern?.beatsPerBar ?? 4
            return PlanBlock(
                name: opener.name, category: opener.category, role: .warmup, bpm: bpm, beats: beats,
                bars: PlanBlock.bars(for: seconds / Double(count), bpm: bpm, beats: beats, patternBars: pattern?.bars ?? 4),
                clicks: .quarter, reason: opener.how ?? "Warm-up", cue: opener.how)
        }
    }

    private static func why(angle: SessionPlan.Angle, chosen: [Scored]) -> String {
        guard let first = chosen.max(by: { $0.score < $1.score }) else { return "A short warm-up." }
        if chosen.allSatisfy({ $0.candidate.history.isEmpty }) {
            return "A first look at where you are. Tomorrow builds on it."
        }
        if let up = chosen.first(where: { $0.tempo.move == .raise }) { return "\(up.candidate.name) is ready for \(up.tempo.bpm)." }
        if let down = chosen.first(where: { $0.tempo.move == .lower }) { return "\(down.candidate.name) goes back to \(down.tempo.bpm) to get even." }
        let reason = first.reason.hasSuffix(".") ? first.reason : first.reason + "."
        return "First up, \(first.candidate.name). \(reason)"
    }
}
