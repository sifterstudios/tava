import AVFoundation
import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import Tava

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
    return calendar
}()

private func date(_ day: Int, hour: Int = 12, month: Int = 3) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

private func sample(
    day: Int, minutes: Double, category: ExerciseCategory = .rudiments, exercise: UUID? = nil,
    bpm: Int? = nil, rating: Int? = nil
) -> EntrySample {
    EntrySample(
        start: date(day), seconds: minutes * 60, category: category, exerciseID: exercise,
        name: "x", bpm: bpm, rating: rating)
}

@MainActor
struct StatsTests {
    @Test func theWeekStartsOnTheCalendarsFirstWeekday() {
        var monday = Calendar(identifier: .gregorian)
        monday.timeZone = TimeZone(identifier: "UTC")!
        monday.firstWeekday = 2
        // 30 December 2026 is a Wednesday.
        let wednesday = monday.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 15))!
        let week = Stats.week(containing: wednesday, calendar: monday)
        #expect(week.count == 7)
        #expect(monday.component(.day, from: week[0]) == 28)
        #expect(monday.component(.month, from: week[6]) == 1)
        #expect(monday.component(.day, from: week[6]) == 3)

        var sunday = monday
        sunday.firstWeekday = 1
        #expect(sunday.component(.day, from: Stats.week(containing: wednesday, calendar: sunday)[0]) == 27)
    }

    @Test func weekAndStreakUseLocalDayStartsWhenMidnightIsSkipped() throws {
        var chile = Calendar(identifier: .gregorian)
        chile.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        chile.firstWeekday = 1
        // Sunday 8 September 2024 began at 01:00. Monday began at 00:00.
        let starts = try (7...14).map { day in
            let noon = try #require(chile.date(from: DateComponents(year: 2024, month: 9, day: day, hour: 12)))
            return chile.startOfDay(for: noon)
        }
        let week = Stats.week(containing: starts[2], calendar: chile)
        #expect(week == Array(starts.dropFirst()))
        let entries = starts.prefix(3).map { EntrySample(start: $0, seconds: 90, category: .grooves, name: "x") }
        let totals = Stats.dailyTotals(entries, from: starts[1], through: starts[7], calendar: chile)
        #expect(totals.map(\.day) == week)
        #expect(totals.map(\.seconds) == [90, 90, 0, 0, 0, 0, 0])
        let days = Stats.practicedDays(entries, calendar: chile)
        #expect(Stats.currentStreak(practicedDays: days, today: starts[2], calendar: chile) == 3)
        #expect(Stats.longestStreak(practicedDays: days, calendar: chile) == 3)
    }

    @Test func pulseSplitsAtBucketEdgesAndSaturates() {
        // 20-minute buckets from 06:00. The two takes share the middle bucket.
        let first = EntrySample(start: date(1, hour: 6).addingTimeInterval(600), seconds: 1800, category: .fills, name: "x")
        let second = EntrySample(start: date(1, hour: 6).addingTimeInterval(1800), seconds: 900, category: .fills, name: "y")
        let pulse = Stats.dayPulse([first, second], day: date(1), calendar: calendar)
        #expect(pulse.count == 54)
        #expect(Array(pulse.prefix(3)) == [0.5, 1, 0.25])
        #expect(pulse.dropFirst(3).allSatisfy { $0 == 0 })
    }

    @Test func pulseFoldsEarlyPracticeWithoutShiftingIt() {
        let early = EntrySample(start: date(1, hour: 4), seconds: 600, category: .fills, name: "x")
        let crossing = EntrySample(start: date(1, hour: 5), seconds: 5100, category: .fills, name: "y")
        let pulse = Stats.dayPulse([early], day: date(1), calendar: calendar)
        #expect(pulse.first == 0.5)
        let combined = Stats.dayPulse([early, crossing], day: date(1), calendar: calendar)
        #expect(Array(combined.prefix(2)) == [1, 0.25])
        #expect(combined.dropFirst(2).allSatisfy { $0 == 0 })
    }

    @Test func pulseStopsAtMidnightAndIgnoresEmptyTakes() {
        let late = EntrySample(start: date(2, hour: 0).addingTimeInterval(-600), seconds: 1800, category: .fills, name: "x")
        let entries = [late, sample(day: 1, minutes: 0), sample(day: 1, minutes: -10)]
        let pulse = Stats.dayPulse(entries, day: date(1), calendar: calendar)
        #expect(pulse.last == 0.5)
        #expect(pulse.dropLast().allSatisfy { $0 == 0 })
        #expect(Stats.dayPulse(entries, day: date(2), calendar: calendar).allSatisfy { $0 == 0 })
        #expect(Stats.dayPulse(entries, day: date(1), calendar: calendar, buckets: 0).isEmpty)
    }

    @Test func pulseUsesLocalHoursAcrossBothClockChanges() {
        for six in [date(29, hour: 6), date(25, hour: 6, month: 10)] {
            let take = EntrySample(start: six, seconds: 3600, category: .fills, name: "x")
            let pulse = Stats.dayPulse([take], day: six, calendar: calendar)
            #expect(Array(pulse.prefix(3)) == [1, 1, 1])
            #expect(pulse.dropFirst(3).allSatisfy { $0 == 0 })
            // A full 23- or 25-hour day divided into 54 fractional buckets.
            let fullDay = Stats.dayPulse([take], day: six, calendar: calendar, fromHour: 0)
            let hours = six == date(29, hour: 6) ? 23.0 : 25.0
            #expect(abs(fullDay.reduce(0, +) - 54 / hours) < 0.0001)
        }
    }

    @Test func pulseEndsAtLocalMidnightAfterASkippedMidnight() throws {
        var chile = Calendar(identifier: .gregorian)
        chile.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let day = try #require(chile.date(from: DateComponents(year: 2024, month: 9, day: 8, hour: 23)))
        let late = EntrySample(start: day, seconds: 7200, category: .fills, name: "x")
        let following = EntrySample(start: day.addingTimeInterval(3600), seconds: 900, category: .fills, name: "y")
        let pulse = Stats.dayPulse([late, following], day: day, calendar: chile)
        #expect(Array(pulse.suffix(3)) == [1, 1, 1])
        #expect(pulse.dropLast(3).allSatisfy { $0 == 0 })
    }

    @Test func dailyTotalsFillEmptyDaysWithZero() {
        let totals = Stats.dailyTotals(
            [sample(day: 1, minutes: 30), sample(day: 1, minutes: 15), sample(day: 3, minutes: 20)],
            from: date(1), through: date(4), calendar: calendar)
        #expect(totals.map(\.seconds) == [2700, 0, 1200, 0])
        #expect(totals.first?.day == calendar.startOfDay(for: date(1)))
    }

    @Test func entriesLateAtNightCountOnTheirOwnDay() {
        let late = EntrySample(start: date(1, hour: 23), seconds: 600, category: .grooves, name: "x")
        let early = EntrySample(start: date(2, hour: 0), seconds: 300, category: .grooves, name: "x")
        let totals = Stats.dailyTotals([late, early], from: date(1), through: date(2), calendar: calendar)
        #expect(totals.map(\.seconds) == [600, 300])
    }

    @Test func streaksStayWithinTheSelectedPeriod() {
        let entries = (1...10).map { sample(day: $0, minutes: 30) }
        let week = Stats.dailyTotals(entries, from: date(5), through: date(11), calendar: calendar)
        let streaks = Stats.streaks(in: week, calendar: calendar)
        #expect(streaks.current == 6)
        #expect(streaks.best == 6)
    }

    @Test func streakCountsBackFromToday() {
        let days = Set([5, 6, 7].map { calendar.startOfDay(for: date($0)) })
        #expect(Stats.currentStreak(practicedDays: days, today: date(7), calendar: calendar) == 3)
    }

    @Test func streakSurvivesUntilTodayIsOver() {
        let days = Set([5, 6].map { calendar.startOfDay(for: date($0)) })
        #expect(Stats.currentStreak(practicedDays: days, today: date(7), calendar: calendar) == 2)
        #expect(Stats.currentStreak(practicedDays: days, today: date(8), calendar: calendar) == 0)
    }

    @Test func streakIsZeroWithNoPractice() {
        #expect(Stats.currentStreak(practicedDays: [], today: date(7), calendar: calendar) == 0)
        #expect(Stats.longestStreak(practicedDays: [], calendar: calendar) == 0)
    }

    @Test func longestStreakFindsTheLongestRun() {
        let days = Set([1, 2, 4, 5, 6, 7, 10].map { calendar.startOfDay(for: date($0)) })
        #expect(Stats.longestStreak(practicedDays: days, calendar: calendar) == 4)
    }

    @Test func streakCrossesTheDaylightSavingChange() {
        // Clocks go forward in Oslo on 29 March 2026.
        let days = Set([28, 29, 30].map { calendar.startOfDay(for: date($0)) })
        #expect(Stats.currentStreak(practicedDays: days, today: date(30), calendar: calendar) == 3)
        #expect(Stats.longestStreak(practicedDays: days, calendar: calendar) == 3)
    }

    @Test func zeroLengthEntriesDoNotCountAsPractice() {
        #expect(Stats.practicedDays([sample(day: 1, minutes: 0)], calendar: calendar).isEmpty)
    }

    @Test func categoryTotalsAreSortedLargestFirst() {
        let totals = Stats.categoryTotals([
            sample(day: 1, minutes: 10, category: .fills),
            sample(day: 1, minutes: 40, category: .grooves),
            sample(day: 2, minutes: 15, category: .fills),
            sample(day: 2, minutes: 0, category: .reading),
        ])
        #expect(totals.map(\.category) == [.grooves, .fills])
        #expect(totals.map(\.seconds) == [2400, 1500])
    }

    @Test func bpmSeriesKeepsTheBestTempoPerDay() {
        let id = UUID()
        let series = Stats.bpmSeries(
            [
                sample(day: 2, minutes: 5, exercise: id, bpm: 110),
                sample(day: 1, minutes: 5, exercise: id, bpm: 100),
                sample(day: 2, minutes: 5, exercise: id, bpm: 104),
                sample(day: 3, minutes: 5, exercise: id),
                sample(day: 3, minutes: 5, exercise: UUID(), bpm: 200),
            ], exerciseID: id, calendar: calendar)
        #expect(series.map(\.bpm) == [100, 110])
        #expect(series.map(\.day) == [1, 2].map { calendar.startOfDay(for: date($0)) })
    }
}

@MainActor
struct PracticeStoreTests {
    let container = AppContainer.inMemory()
    var context: ModelContext { container.mainContext }
    let start = date(1)

    private func exercise(_ name: String = "Paradiddle", target: Int? = 160) -> Exercise {
        let exercise = Exercise(name: name, category: .rudiments, targetBPM: target)
        context.insert(exercise)
        return exercise
    }

    #if os(macOS)
    @Test func librarySelectionSurvivesSavingAndArchivingButNotDeletion() throws {
        let item = exercise()
        var draft = PracticeRoutine()
        func library() throws -> LibraryItems {
            try LibraryItems(
                exercises: context.fetch(FetchDescriptor<Exercise>()),
                routines: context.fetch(FetchDescriptor<PracticeRoutine>()),
                draft: draft)
        }

        let exerciseKey = item.paneID
        let routineKey = draft.paneID
        #expect(try library().routine(for: routineKey) === draft)
        var isDraft = true
        PracticeStore.setRoutineName("Warm-up", for: draft, isDraft: &isDraft, context: context)
        let saved = draft
        draft = PracticeRoutine()
        item.isArchived = true
        try context.save()
        let updated = try library()
        #expect(updated.exercise(for: exerciseKey) === item)
        #expect(updated.routine(for: routineKey) === saved)
        #expect(updated.routine(for: draft.paneID) === draft)

        context.delete(saved)
        context.delete(item)
        try context.save()
        let afterDeletion = try library()
        #expect(afterDeletion.exercise(for: exerciseKey) == nil)
        #expect(afterDeletion.routine(for: routineKey) == nil)
    }
    #endif

    @Test func firstTempoStartsBelowTheTarget() {
        #expect(PracticeStore.startingTempo(target: 160) == 130)
        #expect(PracticeStore.startingTempo(target: 100) == 80)
        #expect(PracticeStore.startingTempo(target: 45) == 40)
        #expect(PracticeStore.startingTempo(target: 40) == 30)
        #expect(PracticeStore.startingTempo(target: 35) == 30)
        #expect(PracticeStore.startingTempo(target: 30) == 30)
        #expect(PracticeStore.startingTempo(target: nil) == nil)
    }

    @Test func aJournalIsEmptyUntilSomethingIsAdded() {
        #expect(PracticeStore.isEmpty(context))
        context.insert(DayLog(day: start))
        #expect(!PracticeStore.isEmpty(context))
    }

    @Test func aRoutineWithoutStepsSkipsWelcome() throws {
        context.insert(PracticeRoutine(name: "Warm-up"))
        try context.save()
        #expect(!PracticeStore.isEmpty(context))
    }

    @Test func aSessionAwaitingItsFirstExerciseSkipsWelcome() throws {
        PracticeStore.startSession(in: context, now: start)
        try context.save()
        #expect(!PracticeStore.isEmpty(context))
    }

    @Test func welcomeDoesNotSeedOverALateImport() throws {
        #expect(PracticeStore.isEmpty(context))
        let other = ModelContext(container)
        other.insert(Exercise(name: "Roll", category: .rudiments))
        try other.save()
        PracticeStore.addWelcomeExercises(to: context)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == 1)
    }

    @Test func welcomeOnlySeedsOnce() throws {
        PracticeStore.addWelcomeExercises(to: context)
        PracticeStore.addWelcomeExercises(to: context)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == PracticeStore.starterExercises.count)
    }

    @Test func starterExercisesMakeTheJournalNonEmpty() {
        PracticeStore.addStarterExercises(to: context)
        #expect(!PracticeStore.isEmpty(context))
    }

    @Test func failedDiskStoresNeverOpenATemporaryJournal() {
        var attempts = 0
        let result = AppContainer.open { _ in
            attempts += 1
            throw CocoaError(.fileReadUnknown)
        }
        #expect(result == nil)
        #expect(attempts == 2)
    }

    @Test func localFallbackReportsUnavailableSync() {
        var attempts = 0
        let result = AppContainer.open { _ in
            attempts += 1
            if attempts == 1 { throw CocoaError(.fileReadUnknown) }
            return container
        }
        #expect(result?.localOnly == true)
        #expect(result?.store === container)
    }

    @Test func saveFailureRemainsVisibleUntilRetrySucceeds() {
        let status = JournalSave()
        status.attempt { throw CocoaError(.fileWriteOutOfSpace) }
        #expect(status.failed)
        status.attempt { try context.save() }
        #expect(!status.failed)
    }

    @Test func startingASessionTwiceReusesTheRunningOne() {
        let first = PracticeStore.startSession(in: context, now: start)
        let second = PracticeStore.startSession(in: context, now: start.addingTimeInterval(60))
        #expect(first === second)
        #expect(PracticeStore.activeSession(in: context) === first)
    }

    @Test func syncedSessionsUseTheSameOrderForDisplayAndEditing() throws {
        let older = PracticeSession(startedAt: start)
        let newer = PracticeSession(startedAt: start.addingTimeInterval(10))
        context.insert(older)
        context.insert(newer)
        try context.save()
        let sessions = try context.fetch(PracticeStore.activeSessions)
        #expect(sessions.first === newer)
        #expect(PracticeStore.startSession(in: context) === newer)
        #expect(sessions.last === older)
    }

    @Test func libraryStartIsImmediatelyVisibleToAnotherContext() throws {
        let item = exercise()
        AppModel().practise(item, context: context)
        let reopened = ModelContext(container)
        let session = try #require(PracticeStore.activeSession(in: reopened))
        let current = try #require(PracticeStore.currentEntry(of: session))
        #expect(current.exerciseName == item.name)
        #expect(current.isRunning)
    }

    @Test func timerCountsOnlyWhileRunning() {
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise(), in: session, context: context, now: start)
        #expect(entry.elapsed(at: start.addingTimeInterval(90)) == 90)

        PracticeStore.pause(entry, now: start.addingTimeInterval(100))
        #expect(entry.elapsed(at: start.addingTimeInterval(500)) == 100)
        #expect(!entry.isRunning)

        PracticeStore.resume(entry, now: start.addingTimeInterval(600))
        #expect(entry.elapsed(at: start.addingTimeInterval(630)) == 130)

        PracticeStore.finish(entry, now: start.addingTimeInterval(660))
        #expect(entry.isFinished)
        #expect(entry.elapsed(at: start.addingTimeInterval(9999)) == 160)
    }

    @Test func choosingTheNextExerciseDoesNotLogTheGap() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: exercise("A"), in: session, context: context, now: start)
        let choice = try #require(FreePracticeChoice(
            entry: first, in: session, context: context, now: start.addingTimeInterval(14)))
        let picked = start.addingTimeInterval(19)
        #expect(session.elapsed(at: picked) == 14)
        let activity = try #require(SessionActivity.state(for: session, now: picked))
        #expect(activity.runningSince == nil)
        #expect(activity.pausedElapsed == 14)
        let second = PracticeStore.startEntry(for: exercise("B"), in: session, context: context, now: picked)
        #expect(first.isFinished && first.accumulated == 14)
        #expect(!choice.isCurrent(in: session))
        PracticeStore.pauseCurrent(in: session, context: context, now: start.addingTimeInterval(29))
        choice.cancel(in: session, now: start.addingTimeInterval(30))
        #expect(!second.isRunning)
        #expect(session.elapsed(at: start.addingTimeInterval(35)) == 24)
        #expect(PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(35)))
        let summary = SessionSummary(session: session)
        #expect(summary.seconds == 24)
        #expect(summary.lines.map(\.seconds) == [14, 10])
    }

    @Test func cancellingNextResumesOnlyTheClockThatNextPaused() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise(), in: session, context: context, now: start)
        let choice = try #require(FreePracticeChoice(
            entry: entry, in: session, context: context, now: start.addingTimeInterval(14)))
        choice.cancel(in: session, now: start.addingTimeInterval(19))
        #expect(entry.isRunning)
        #expect(!context.hasChanges)
        let later = start.addingTimeInterval(30)
        #expect(entry.elapsed(at: later) == 25)
        #expect(SessionActivity.state(for: session, now: later)?.runningSince == start.addingTimeInterval(5))

        PracticeStore.pauseCurrent(in: session, context: context, now: later)
        // A resume and subsequent pause elsewhere invalidates the original choice.
        #expect(!choice.isCurrent(in: session))
        choice.cancel(in: session, now: start.addingTimeInterval(31))
        #expect(!entry.isRunning)
        let alreadyPaused = try #require(FreePracticeChoice(
            entry: entry, in: session, context: context, now: start.addingTimeInterval(32)))
        alreadyPaused.cancel(in: session, now: start.addingTimeInterval(40))
        #expect(!entry.isRunning)
        #expect(entry.accumulated == 25)
    }

    @Test func finishingFromTheChooserAfterReopeningKeepsOnlyPlayedTime() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise(), in: session, context: context, now: start)
        _ = try #require(FreePracticeChoice(
            entry: entry, in: session, context: context, now: start.addingTimeInterval(14)))
        let reopened = ModelContext(container)
        let saved = try #require(PracticeStore.activeSession(in: reopened))
        let later = start.addingTimeInterval(3600)
        #expect(saved.elapsed(at: later) == 14)
        #expect(PracticeStore.currentEntry(of: saved)?.isRunning == false)
        #expect(PracticeStore.finishSession(saved, context: reopened, now: later))
        let summary = SessionSummary(session: saved)
        #expect(summary.seconds == 14)
        #expect(summary.lines.first?.seconds == 14)
        #expect(SessionActivity.state(for: saved, now: later) == nil)
    }

    @Test func pausingTwiceDoesNotCountTimeTwice() {
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise(), in: session, context: context, now: start)
        PracticeStore.pause(entry, now: start.addingTimeInterval(50))
        PracticeStore.pause(entry, now: start.addingTimeInterval(80))
        #expect(entry.accumulated == 50)
    }

    @Test func startingTheNextExerciseFinishesTheCurrentOne() {
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: exercise("A"), in: session, context: context, now: start)
        let second = PracticeStore.startEntry(
            for: exercise("B"), in: session, context: context, now: start.addingTimeInterval(300))
        #expect(first.isFinished)
        #expect(first.accumulated == 300)
        #expect(PracticeStore.currentEntry(of: session) === second)
        #expect(session.elapsed(at: start.addingTimeInterval(360)) == 360)
    }

    @Test func tempoIsOnlyLoggedOnceChosenThenCarriesOver() {
        let paradiddle = exercise()
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: paradiddle, in: session, context: context, now: start)
        // The target is a goal, not something that was played.
        #expect(first.bpm == nil)
        first.bpm = 132
        let second = PracticeStore.startEntry(
            for: paradiddle, in: session, context: context, now: start.addingTimeInterval(120))
        #expect(second.bpm == 132)

        let free = PracticeStore.startEntry(
            for: exercise("Free play", target: nil), in: session, context: context,
            now: start.addingTimeInterval(240))
        #expect(free.bpm == nil)
    }

    @Test func finishingKeepsRealEntriesAndDropsAccidentalOnes() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        PracticeStore.startEntry(for: exercise("A"), in: session, context: context, now: start)
        PracticeStore.startEntry(
            for: exercise("B"), in: session, context: context, now: start.addingTimeInterval(600))
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(602))

        let entries = try context.fetch(FetchDescriptor<PracticeEntry>())
        #expect(entries.map(\.exerciseName) == ["A"])
        #expect(session.endedAt == start.addingTimeInterval(602))
        #expect(PracticeStore.activeSession(in: context) == nil)
    }

    @Test func finishingTwiceOnlyReportsTheFirstFinish() {
        let session = PracticeStore.startSession(in: context, now: start)
        PracticeStore.startEntry(for: exercise("A"), in: session, context: context, now: start)
        let end = start.addingTimeInterval(60)
        let first = PracticeStore.finishSession(session, context: context, now: end)
        let second = PracticeStore.finishSession(session, context: context, now: end.addingTimeInterval(1))
        #expect(first)
        #expect(!second)
        #expect(session.endedAt == end)
    }

    @Test func finishingAnEmptySessionDeletesIt() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let kept = PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(30))
        let repeated = PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(31))
        #expect(!repeated)
        #expect(!kept)
        #expect(try context.fetch(FetchDescriptor<PracticeSession>()).isEmpty)
    }

    @Test func editingTimeKeepsExactSecondsAndFollowsSyncedChanges() {
        let entry = PracticeStore.logPast(
            exercise: exercise(), start: start, minutes: 1, bpm: nil, rating: nil, context: context)
        entry.accumulated = 23.5
        var time = EntryTimeEdit()
        time.set(0, on: entry)
        #expect(entry.accumulated == 23.5)
        time.set(1, on: entry)
        #expect(entry.accumulated == 60)
        #expect(time.minimum(for: entry.accumulated) == 0)
        time.set(0, on: entry)
        #expect(entry.accumulated == 23.5)
        entry.accumulated = 152.75
        #expect(time.minimum(for: entry.accumulated) == 1)
        time.set(3, on: entry)
        #expect(entry.accumulated == 180)
        time.set(2, on: entry)
        #expect(entry.accumulated == 152.75)
    }

    @Test func entryBindingsIgnoreRunningAndDeletedEntries() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise(), in: session, context: context, now: start)
        let rating = entry.edit(\.rating, fallback: nil)
        rating.wrappedValue = 2
        #expect(entry.rating == nil)
        try #require(PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(30)))
        let summary = SessionSummary(session: session)
        #expect(summary.lines.first?.id == entry.id)
        rating.wrappedValue = 4
        #expect(entry.rating == 4)
        #expect(!context.hasChanges)
        rating.wrappedValue = nil
        #expect(entry.rating == nil)
        let note = entry.edit(\.note, fallback: "")
        note.wrappedValue = "Looser grip"
        #expect(entry.note == "Looser grip")
        #expect(entry.accumulated == 30)
        PracticeStore.delete(entry, context: context)
        rating.wrappedValue = 5
        note.wrappedValue = "stale"
        #expect(rating.wrappedValue == nil)
        #expect(note.wrappedValue.isEmpty)
        #expect(try context.fetch(FetchDescriptor<PracticeEntry>()).isEmpty)
    }

    @Test func editingAnExercisePreservesItsNameAndHistory() {
        let item = exercise()
        let entry = PracticeStore.logPast(
            exercise: item, start: start, minutes: 1, bpm: nil, rating: nil, context: context)
        var name = ExerciseNameEdit()
        name.set("P", on: item)
        name.set("   ", on: item)
        #expect(item.name == "Paradiddle")
        #expect(name.text(for: item.name) == "   ")
        name.set("  Singles  ", on: item)
        #expect(item.name == "Singles")
        item.category = .technique
        #expect(item.categoryRaw == ExerciseCategory.technique.rawValue)
        #expect(entry.category == .rudiments)
        #expect(entry.exerciseName == "Paradiddle")
        item.name = "Synced"
        #expect(name.text(for: item.name) == "Synced")
        name.set("", on: item)
        #expect(item.name == "Synced")
    }

    @Test func practiceTimesStayInsideTheSelectedLocalDay() throws {
        let now = date(3, hour: 0)
        let today = try #require(PracticeDay(day: now, now: now, calendar: calendar))
        #expect(today.initial == now)
        #expect(today.bounds == now...now)
        #expect(PracticeDay(day: date(4), now: now, calendar: calendar) == nil)
        for day in [date(29), date(25, month: 10)] {
            let next = try #require(calendar.dateInterval(of: .day, for: day)?.end)
            let window = try #require(PracticeDay(day: day, now: next, calendar: calendar))
            #expect(calendar.component(.hour, from: window.initial) == 17)
            #expect(window.bounds.lowerBound == calendar.startOfDay(for: day))
            #expect(window.bounds.upperBound == next.addingTimeInterval(-1))
            #expect(!window.bounds.contains(next))
        }
    }

    @Test func ratingsAndMoodUseDifferentWordsOnTheSameScale() {
        #expect(Mood.range.map(Rating.title) == ["Rough", "Shaky", "Okay", "Solid", "Tight"])
        #expect(Mood.range.map(Mood.title) == ["Rough", "Low", "Okay", "Good", "Great"])
    }

    @Test func loggingPastPracticeCreatesAFinishedSession() throws {
        let entry = PracticeStore.logPast(
            exercise: exercise(), start: start, minutes: 25, bpm: 120, rating: 4, context: context)
        #expect(entry.isFinished)
        #expect(entry.elapsed(at: .distantFuture) == 1500)
        #expect(entry.session?.endedAt == start.addingTimeInterval(1500))
        #expect(PracticeStore.activeSession(in: context) == nil)
    }

    @Test func deletingTheLastEntryRemovesItsSession() throws {
        let entry = PracticeStore.logPast(
            exercise: exercise(), start: start, minutes: 25, bpm: nil, rating: nil, context: context)
        PracticeStore.delete(entry, context: context)
        #expect(try context.fetch(FetchDescriptor<PracticeEntry>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<PracticeSession>()).isEmpty)
    }

    @Test func deletingAnExerciseKeepsItsHistory() throws {
        let paradiddle = exercise()
        PracticeStore.logPast(
            exercise: paradiddle, start: start, minutes: 25, bpm: 120, rating: nil, context: context)
        context.delete(paradiddle)
        try context.save()
        let entries = try context.fetch(FetchDescriptor<PracticeEntry>())
        #expect(entries.count == 1)
        #expect(entries[0].exerciseName == "Paradiddle")
        #expect(entries[0].exercise == nil)
    }

    @Test func thereIsOneDayLogPerDay() throws {
        let morning = PracticeStore.dayLogForEditing(date(1, hour: 8), in: context, calendar: calendar)
        morning.mood = 4
        try context.save()
        let evening = PracticeStore.dayLogForEditing(date(1, hour: 22), in: context, calendar: calendar)
        #expect(morning === evening)
        #expect(PracticeStore.dayLog(for: date(2), in: context, calendar: calendar) == nil)
        #expect(try context.fetch(FetchDescriptor<DayLog>()).count == 1)
    }

    @Test func editingAShortDayDoesNotOverwriteTheNextDaysCheckIn() throws {
        var chile = Calendar(identifier: .gregorian)
        chile.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let sunday = try #require(chile.date(from: DateComponents(year: 2024, month: 9, day: 8, hour: 12)))
        let monday = try #require(chile.date(from: DateComponents(year: 2024, month: 9, day: 9, hour: 12)))
        let next = PracticeStore.dayLogForEditing(monday, in: context, calendar: chile)
        next.mood = 5
        try context.save()
        PracticeStore.dayLogForEditing(sunday, in: context, calendar: chile).mood = 2
        #expect(next.mood == 5)
    }

    @Test func newestCheckInWinsEvenWhenItClearsFields() throws {
        let old = DayLog(day: date(1, hour: 0))
        old.updatedAt = date(1, hour: 8)
        old.mood = 5
        old.weather = .clear
        let latest = DayLog(day: old.day)
        latest.updatedAt = date(1, hour: 9)
        latest.weather = .rain
        context.insert(latest)
        context.insert(old)
        try context.save()
        #expect(PracticeStore.dayLog(for: start, in: context, calendar: calendar) === latest)
        let resolved = PracticeStore.latestLogs([latest, old], calendar: calendar)
        #expect(resolved.map(\.weather) == [.rain])
        latest.weather = nil
        #expect(PracticeStore.latestLogs([old, latest], calendar: calendar).isEmpty)
    }

    @Test func lateWeatherDoesNotOverrideManualWeatherOrCrossMidnight() throws {
        let reading = WeatherReading(kind: .clear, temperatureC: 17)
        WeatherProvider.apply(reading, for: start, replacing: nil, in: context, now: date(2), calendar: calendar)
        #expect(try context.fetch(FetchDescriptor<DayLog>()).isEmpty)
        let log = PracticeStore.dayLogForEditing(start, in: context, calendar: calendar)
        log.weather = .rain
        WeatherProvider.apply(reading, for: start, replacing: nil, in: context, now: start, calendar: calendar)
        #expect(log.weather == .rain)
        #expect(log.temperatureC == nil)
        WeatherProvider.apply(reading, for: start, replacing: .rain, in: context, now: start, calendar: calendar)
        #expect(log.weather == .clear)
        #expect(log.temperatureC == 17)
    }

    @Test func coachUsesHeardTempoAndLatestMatchingPatternOnly() throws {
        let item = exercise()
        let pattern = try #require(Rudiments.pattern(named: item.name))
        let reading = NoteTiming(notes: pattern.notes.map { NoteResult(note: $0.id, hits: 9, offsetMs: 2) },
                                 rightMs: 2, leftMs: 2, cycles: 9)
        let entry = PracticeStore.logPast(
            exercise: item, start: start, minutes: 10, bpm: 120, rating: 3, context: context)
        entry.timingScore = 90
        entry.noteTiming = reading
        #expect(item.guidance(for: pattern).advice?.bpm == 120)
        #expect(entry.timingBPM == nil)
        entry.edit(\.editableBPM, fallback: nil).wrappedValue = 124
        #expect(entry.timingBPM == 120)
        item.name = "Single paradiddle"
        #expect(item.guidance(for: Rudiments.pattern(named: item.name)).timing == reading)
        #expect(item.guidance(for: pattern).advice?.bpm == 120)
        item.name = "Single stroke roll"
        let roll = try #require(Rudiments.pattern(named: item.name))
        #expect(pattern.notes.count == roll.notes.count)
        #expect(item.guidance(for: roll).timing == nil && item.guidance(for: roll).advice == nil)
        let short = PracticeStore.logPast(
            exercise: item, start: date(2), minutes: 10, bpm: 120, rating: 3, context: context)
        short.timingScore = 92
        short.exerciseName = "Paradiddle"
        #expect(item.guidance(for: pattern).timing == nil)
        short.timingBPM = 0
        #expect(item.guidance(for: pattern).advice == nil)
    }

    @Test func exportIncludesEverything() throws {
        let paradiddle = exercise()
        let entry = PracticeStore.logPast(
            exercise: paradiddle, start: start, minutes: 10, bpm: 120, rating: 3, context: context)
        entry.timingScore = 89
        entry.timingOffsetMs = -2.5
        entry.timingSpreadMs = 4.75
        entry.timingHits = 24
        entry.timingBPM = 100
        entry.noteTiming = NoteTiming(notes: [NoteResult(note: 0, hits: 9, offsetMs: 0)],
                                      rightMs: 0, leftMs: nil, cycles: 9, isRelative: true)
        let day = PracticeStore.dayLogForEditing(start, in: context, calendar: calendar)
        day.weather = .snow
        try context.save()

        let export = try JournalExport(context: context, sleep: ["2026-03-01": 7.5], now: start)
        #expect(export.exercises.map(\.name) == ["Paradiddle"])
        #expect(export.entries.first?.seconds == 600)
        #expect(export.entries.first?.exerciseID == paradiddle.id)
        #expect(export.days.first?.weather == "snow")

        let url = try export.write()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(JournalExport.self, from: Data(contentsOf: url))
        #expect(decoded.entries.count == 1)
        #expect(decoded.entries.first?.bpm == 120)
        #expect(decoded.entries.first?.timingScore == 89)
        #expect(decoded.entries.first?.timingOffsetMs == -2.5)
        #expect(decoded.entries.first?.timingSpreadMs == 4.75)
        #expect(decoded.entries.first?.timingHits == 24)
        #expect(decoded.entries.first?.timingBPM == 100)
        #expect(decoded.entries.first?.timingNotes == entry.noteTiming)
        #expect(decoded.entries.first?.timingNotes?.isRelative == true)
        #expect(decoded.sleep == ["2026-03-01": 7.5])
        #expect(try JournalExport(context: context, now: start).sleep == nil)
    }

    @Test func exportPreservesSessionsAndUnfinishedTimers() throws {
        let item = exercise()
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: item, in: session, context: context, now: start)
        let second = PracticeStore.startEntry(
            for: item, in: session, context: context, now: start.addingTimeInterval(30))
        PracticeStore.pause(second, now: start.addingTimeInterval(40))
        PracticeStore.resume(second, now: start.addingTimeInterval(50))
        let export = try JournalExport(context: context, now: start.addingTimeInterval(60))
        #expect(export.sessions.map(\.id) == [session.id])
        #expect(export.sessions.first?.endedAt == nil)
        #expect(export.entries.map(\.sessionID) == [session.id, session.id])
        #expect(export.entries.map(\.id) == [first.id, second.id])
        #expect(export.entries.map(\.isFinished) == [true, false])
        #expect(export.entries.last?.resumedAt == second.resumedAt)
        #expect(export.entries.last?.accumulated == 10)
        #expect(export.entries.last?.seconds == 20)
    }

    @Test func demoDataFillsEveryScreen() throws {
        let sleep = SleepProvider(url: nil)
        DemoData.seed(into: context, sleep: sleep, now: start, calendar: calendar)
        #expect(sleep.nights.count == 75)
        #expect(!sleep.storageFailed)
        #expect(try context.fetch(FetchDescriptor<Exercise>()).count == PracticeStore.starterExercises.count)
        #expect(try context.fetch(FetchDescriptor<DayLog>()).count == 75)
        #expect(try context.fetch(FetchDescriptor<PracticeEntry>()).count > 100)
        #expect(PracticeStore.activeSession(in: context) == nil)
    }
}

@MainActor
struct MetronomeTests {
    @Test func sessionTempoReplacesStandaloneTempo() {
        let metronome = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!)
        metronome.setBPM(90)
        metronome.followSessionTempo(132)
        #expect(metronome.bpm == 132)
        #expect(!metronome.isPlaying)
    }

    @Test func barPlacesAccentsAtRoundedFrameOffsetsWithSilenceBetween() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let click = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1))
        click.frameLength = 1
        let source = try #require(click.floatChannelData)
        source[0][0] = 1
        source[1][0] = 0.5
        let bar = try #require(Metronome.renderBar(click: click, bpm: 137, accents: [.accent, .normal, .normal]))
        let samples = try #require(bar.floatChannelData)
        let frames = 44100.0 * 60 / 137
        #expect(bar.frameLength == UInt32((frames * 3).rounded()))
        #expect(samples[0][0] == 1)
        #expect(samples[0][1] == 0)
        #expect(samples[0][Int(frames.rounded())] == 0.5)
        #expect(samples[1][Int((2 * frames).rounded())] == 0.25)
        #expect(samples[1][Int(bar.frameLength) - 1] == 0)
        #expect(Metronome.renderBar(click: click, bpm: 0, accents: [.normal, .normal, .normal]) == nil)
    }

    private func impulse() throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let click = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1))
        click.frameLength = 1
        try #require(click.floatChannelData)[0][0] = 1
        return click
    }

    @Test func subdivisionsAddQuieterClicksBetweenBeats() throws {
        let bar = try #require(Metronome.renderBar(
            click: try impulse(), bpm: 120, accents: [.accent, .normal], subdivision: .triplet))
        let samples = try #require(bar.floatChannelData)[0]
        let beat = 44100.0 * 60 / 120
        #expect(bar.frameLength == UInt32(beat * 2))
        #expect(samples[0] == 1)
        #expect(samples[Int((beat / 3).rounded())] == 0.25)
        #expect(samples[Int((beat * 2 / 3).rounded())] == 0.25)
        #expect(samples[Int(beat)] == 0.5)
        #expect(samples[Int((beat * 4 / 3).rounded())] == 0.25)
        let sounding = (0..<Int(bar.frameLength)).filter { samples[$0] != 0 }
        #expect(sounding.count == 6)
    }

    @Test func aSilentBeatAlsoSilencesItsSubdivisions() throws {
        let bar = try #require(Metronome.renderBar(
            click: try impulse(), bpm: 120, accents: [.normal, .mute], subdivision: .sixteenth))
        let samples = try #require(bar.floatChannelData)[0]
        let beat = Int(44100.0 * 60 / 120)
        #expect((beat..<Int(bar.frameLength)).allSatisfy { samples[$0] == 0 })
        #expect((0..<beat).filter { samples[$0] != 0 }.count == 4)
    }

    @Test func aLongSixteenthDoesNotRingIntoASilentBeat() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let click = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2646))
        click.frameLength = 2646 // 60 ms, like the woodblock
        try #require(click.floatChannelData)[0].update(repeating: 0.5, count: 2646)
        let bar = try #require(Metronome.renderBar(
            click: click, bpm: 300, accents: [.accent, .mute], subdivision: .sixteenth))
        let samples = try #require(bar.floatChannelData)[0]
        #expect(samples[8819] > 0)
        #expect((8820..<17640).allSatisfy { samples[$0] == 0 })
    }

    @Test func tappingABeatStepsThroughNormalAccentedAndSilent() {
        let defaults = UserDefaults(suiteName: "MetronomeTests-\(UUID())")!
        let metronome = Metronome(defaults: defaults)
        #expect(metronome.accents == [.accent, .normal, .normal, .normal])
        metronome.cycleAccent(beat: 1)
        metronome.cycleAccent(beat: 0)
        #expect(metronome.accents == [.mute, .accent, .normal, .normal])
        metronome.cycleAccent(beat: 9)
        #expect(Metronome(defaults: defaults).accents == [.mute, .accent, .normal, .normal])
    }

    @Test func longBarsWrapToKeepBeatButtonsTappable() throws {
        let m = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!)
        for (beats, rows) in [(4, 1), (12, 2)] {
            m.setBeatsPerBar(beats)
            let renderer = ImageRenderer(content: BeatDots().environment(m))
            renderer.proposedSize = ProposedViewSize(width: 300, height: nil)
            // cgImage exists on both iOS and macOS; the renderer's scale is 1.
            let image = try #require(renderer.cgImage)
            let size = CGSize(width: image.width, height: image.height)
            #expect(size.width <= 300)
            #expect(size.height == CGFloat(rows * 44))
        }
    }

    @Test func theAccentPatternFollowsTheBarLength() {
        let metronome = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!)
        metronome.cycleAccent(beat: 3)
        metronome.setBeatsPerBar(6)
        #expect(metronome.accents == [.accent, .normal, .normal, .accent, .normal, .normal])
        metronome.setBeatsPerBar(2)
        #expect(metronome.accents == [.accent, .normal])
    }

    @Test func anOlderSettingWithoutAFirstBeatAccentIsKept() {
        let defaults = UserDefaults(suiteName: "MetronomeTests-\(UUID())")!
        defaults.set(false, forKey: "metronome.accent")
        defaults.set(3, forKey: "metronome.beats")
        #expect(Metronome(defaults: defaults).accents == [.normal, .normal, .normal])
    }

    @Test func theTrainerRampEndsExactlyOnTheTarget() {
        #expect(Metronome.ramp(from: 100, to: 120, step: 5) == [100, 105, 110, 115, 120])
        #expect(Metronome.ramp(from: 100, to: 112, step: 5) == [100, 105, 110, 112])
        #expect(Metronome.ramp(from: 100, to: 100, step: 5) == [100])
        #expect(Metronome.ramp(from: 100, to: 90, step: 5) == [100])
    }

    @Test func aLongRampInSmallStepsUsesBiggerStepsToStayInsideTheAudioBudget() {
        // An ordinary ramp is left alone.
        #expect(Metronome.affordableStep(from: 100, to: 160, step: 5, beats: 4) == 5)
        #expect(Metronome.affordableStep(from: 60, to: 200, step: 2, beats: 4) == 2)

        // The worst case: the whole range, one BPM at a time, twelve beats to the bar.
        let step = Metronome.affordableStep(from: 30, to: 300, step: 1, beats: 12)
        #expect(step > 1)
        let seconds = Metronome.ramp(from: 30, to: 300, step: step)
            .reduce(0.0) { $0 + 12 * 60 / Double($1) }
        #expect(seconds <= Metronome.rampBudgetSeconds)
        let finer = Metronome.ramp(from: 30, to: 300, step: step - 1)
            .reduce(0.0) { $0 + 12 * 60 / Double($1) }
        #expect(finer > Metronome.rampBudgetSeconds)
    }

    @Test func theTrainerDoesNotStartWhenAlreadyAtTheTarget() {
        let metronome = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!)
        metronome.setBPM(120)
        metronome.startTrainer(to: 110, step: 5, bars: 4)
        #expect(metronome.trainer == nil)
        #expect(!metronome.isPlaying)
    }

    /// Advance real player time without a hardware route, sleeps or audible output.
    private struct OfflineClick {
        let engine = AVAudioEngine()
        let metronome: Metronome
        let output: AVAudioPCMBuffer

        init() throws {
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            output = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
            metronome = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!, engine: engine)
            metronome.setBeatsPerBar(2)
            metronome.setBPM(120)
        }

        func render(_ frames: Int) throws {
            var remaining = frames
            while remaining > 0 {
                let count = AVAudioFrameCount(min(remaining, 4096))
                let status = try engine.renderOffline(count, to: output)
                try #require(status == .success)
                remaining -= Int(count)
            }
        }
    }

    #if os(iOS)
    @Test func stopWhileAwaitingPermissionInvalidatesOnlyTheOldRequest() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        let listener = Listener(simulated: false)
        var prompts = 0
        await listener.start(with: m, requestPermission: {
            prompts += 1
            await listener.start(with: m, requestPermission: { prompts += 1; return false })
            m.stop()
            await listener.start(with: m, requestPermission: { prompts += 1; return false })
            return true
        })
        #expect(prompts == 2)
        #expect(listener.problem == .microphoneDenied)
        #expect(!m.isPlaying && !listener.isListening)
        #expect(m.listener == nil)
    }
    #endif

    #if os(iOS)
    @Test func cancellingCalibrationDuringPermissionDoesNotPoisonNextStart() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        let listener = Listener(simulated: false)
        await listener.calibrate(with: m, requestPermission: {
            #expect(listener.isCalibrating)
            listener.stop()
            #expect(!listener.isCalibrating)
            await listener.start(with: m, requestPermission: {
                #expect(!listener.isCalibrating)
                return false
            })
            return true
        })
        #expect(!listener.isListening && listener.problem == .microphoneDenied)
        #expect(m.listener == nil)
    }
    #endif

    @Test func emptyOutputDescriptionsPauseHitsWithoutEndingAWiredTake() async throws {
        let click = try OfflineClick()
        defer { click.metronome.stop() }
        let listener = Listener(simulated: true)
        await listener.start(with: click.metronome)
        let now = ContinuousClock.now
        let wired = Listener.Output.headphones("demo", wireless: false)
        #expect(listener.checkRoute(wired, now: now))
        #expect(!listener.checkRoute(.unsettled, now: now))
        #expect(!listener.checkRoute(.unsettled, now: now + .milliseconds(250)))
        #expect(listener.isListening && listener.problem == nil)
        #expect(listener.checkRoute(wired, now: now + .milliseconds(300)))
        #expect(!listener.checkRoute(.unsettled, now: now + .seconds(1)))
        #expect(listener.isListening)
        #expect(!listener.checkRoute(.unsettled, now: now + .milliseconds(1500)))
        #expect(!listener.isListening && listener.problem == .needsHeadphones)
    }

    @Test func calibrationDoesNotReportATakeOrKeepCancelledHits() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let name = "calibration-\\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let listener = Listener(simulated: true, defaults: defaults)
        var reports: [Int] = []
        await listener.start(with: m, report: { result, _ in reports.append(result.hits) })
        func play(_ count: Int, offset: Double, spacing: Double = 0.5) {
            for i in 0..<count {
                listener.add(TimingHit(beat: Double(i % 4) + offset / 500, msPerBeat: 500,
                                       hostSeconds: 1_000 + Double(i) * spacing + offset / 1000))
            }
        }
        play(19, offset: 0)
        listener.stop()
        await listener.calibrate(with: m)
        play(18, offset: 180)
        #expect(listener.result?.grid == 1)
        listener.stop()
        #expect(listener.hitCount == 0 && listener.result == nil && listener.calibrationMs == nil)
        await listener.calibrate(with: m)
        play(24, offset: 180)
        #expect(listener.calibrationSucceeded == true && !listener.isListening && !listener.isCalibrating)
        #expect(abs(try #require(listener.calibrationMs) - 180) < 0.001)
        await listener.calibrate(with: m)
        play(24, offset: -10)
        #expect(abs(try #require(listener.calibrationMs) - 170) < 0.001)
        await listener.calibrate(with: m)
        play(24, offset: -10, spacing: 0.25)
        #expect(listener.calibrationSucceeded == false)
        #expect(abs(try #require(listener.calibrationMs) - 170) < 0.001)
        listener.clearCalibration()
        #expect(listener.calibrationMs == nil && listener.calibrationSucceeded == nil)
        await listener.calibrate(with: m)
        play(24, offset: -250)
        #expect(listener.calibrationSucceeded == false && listener.calibrationMs == nil)
        await listener.calibrate(with: m)
        play(23, offset: 10)
        #expect(!listener.checkRoute(.headphones("another wireless pair", wireless: true)))
        #expect(!listener.isListening && !listener.isCalibrating && listener.result == nil)
        #expect(listener.calibrationMs == nil && listener.hitCount == 0)
        await listener.start(with: m, report: { result, _ in reports.append(result.hits) })
        play(17, offset: 0)
        #expect(!listener.checkRoute(.speaker))
        #expect(listener.problem == .needsHeadphones)
        #expect(reports == [19, 17])
        m.setBPM(200)
        await listener.calibrate(with: m)
        #expect(listener.problem == .calibrationTempo && !listener.isCalibrating)
    }

    @Test func steadyCalibrationWorksAtPracticeTemposAndAcrossARedoWrap() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let name = "calibration-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let listener = Listener(simulated: true, defaults: defaults)
        func calibrate(at bpm: Int, delay: Double) async throws {
            m.setBPM(bpm)
            let period = 60_000 / Double(bpm)
            let previous = listener.calibrationMs ?? 0
            await listener.calibrate(with: m)
            try #require(listener.isCalibrating)
            for index in 0..<24 {
                let residual = delay - previous + (index.isMultiple(of: 2) ? -5 : 5)
                listener.add(TimingHit(beat: Double(index % 4) + residual / period, msPerBeat: period,
                                       hostSeconds: 900_000 + (Double(index) * period + residual) / 1000))
            }
            #expect(listener.calibrationSucceeded == true)
            #expect(abs(try #require(listener.calibrationMs) - delay) < 0.001)
        }
        for bpm in [60, 73, 90, 107, 120] { try await calibrate(at: bpm, delay: 180) }
        // A residual of -280 is displayed as +220 on the 500 ms grid.
        try await calibrate(at: 120, delay: -100)
        try await calibrate(at: 120, delay: 150)
        #expect(Calibration.residual(100, previous: 150, msPerBeat: 500) == nil)
        m.setBPM(121)
        await listener.calibrate(with: m)
        #expect(listener.problem == .calibrationTempo)
        #expect(ListenPanel.explanation(.calibrationTempo).contains("120 BPM"))
        #expect(!listener.isListening && !listener.isCalibrating)
    }

    @Test func anAccentEditStartsANewPatternWithoutLosingTheTake() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let listener = Listener(simulated: true)
        listener.pattern = Rudiments.pattern(named: "Paradiddle")
        await listener.start(with: m)
        func play(at start: Double, late: Double) {
            for index in 0..<24 {
                let beat = Double(index) / 4 + late / 500
                listener.add(TimingHit(beat: beat, msPerBeat: 500, hostSeconds: start + beat / 2))
            }
        }
        play(at: 5, late: -12)
        m.cycleAccent(beat: 0)
        play(at: 10.08, late: 6)
        listener.stop()
        let notes = try #require(listener.notes)
        #expect(notes.cycles == 3 && notes.notes.allSatisfy { $0.hits == 3 })
        #expect(abs(try #require(notes.leftMs) - 6) < 0.001)
        #expect(listener.result?.hits == 48)
    }

    @Test func stoppingClickFlushesTheWholeTakeBeforeTheSummary() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        let listener = Listener(simulated: true)
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let exercise = Exercise(name: "Roll", category: .rudiments)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context)
        var reports: [Int] = []
        await listener.start(with: m, report: { result, _ in
            #expect(!m.isPlaying)
            reports.append(result.hits)
            entry.timingScore = result.score
        })
        try #require(m.isPlaying && listener.isListening)
        for _ in 0..<19 { listener.add(TimingHit(beat: 0, msPerBeat: 500)) }
        m.stop()
        #expect(!listener.isListening && listener.recent.isEmpty)
        #expect(PracticeStore.finishSession(session, context: context, now: entry.startedAt.addingTimeInterval(8)))
        #expect(SessionSummary(session: session).lines.first?.timing == 100)
        #expect(reports == [19])
        await listener.start(with: m, report: { result, _ in reports.append(result.hits) })
        #expect(listener.hitCount == 0 && listener.result == nil)
        for _ in 0..<35 { listener.add(TimingHit(beat: 0, msPerBeat: 500)) }
        listener.stop()
        #expect(m.isPlaying)
        m.stop()
        #expect(reports == [19, 32, 35])
    }

    @Test func changingGridEndsTheTakeEvenBeforeTheNextHit() async throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let listener = Listener(simulated: true)
        var reports: [TimingResult] = []
        await listener.start(with: m, report: { result, _ in reports.append(result) })
        for i in 0..<19 { listener.add(TimingHit(beat: Double(i % 8) / 4, msPerBeat: 500)) }
        m.setSubdivision(.sixteenth)
        #expect(listener.isListening)
        let before = m.scheduleCount
        m.setSubdivision(.triplet)
        #expect(!listener.isListening && listener.recent.isEmpty)
        #expect(m.isPlaying && m.listener == nil)
        #expect(m.scheduleCount == before + 1)
        #expect(reports.map(\.hits) == [19])
        #expect(reports.first?.grid == 4)
        await listener.start(with: m, report: { result, _ in reports.append(result) })
        for i in 0..<17 { listener.add(TimingHit(beat: Double(i % 6) / 3, msPerBeat: 500)) }
        m.setSubdivision(.quarter)
        #expect(!listener.isListening)
        #expect(reports.map(\.grid) == [4, 3])
        #expect(reports.map(\.hits) == [19, 17])
    }

    @Test func aFullTimingWindowStillReportsOnlyEvery32Hits() async throws {
        let click = try OfflineClick()
        let listener = Listener(simulated: true)
        defer { click.metronome.stop() }
        click.metronome.setSubdivision(.triplet)
        var reports = 0
        await listener.start(with: click.metronome, report: { _, _ in reports += 1 })
        for i in 0..<6016 {
            // 3,008 triplets followed by 3,008 sextuplets. Only the rolling
            // window has a majority of sextuplet gaps.
            let beat = i < 3008 ? Double(i) / 3 : Double(3008 + i) / 6
            listener.add(TimingHit(beat: beat.truncatingRemainder(dividingBy: 2),
                                   msPerBeat: i == 0 ? 600 : 500, hostSeconds: beat / 2))
        }
        #expect(listener.result?.bpm == 0)
        #expect(listener.hitCount == 6016)
        #expect(listener.result?.hits == 6000)
        #expect(listener.result?.grid == 6)
        #expect(reports == 6016 / 32)
    }

    @Test func listeningPreservesCompletedBarsOfTheRamp() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        m.startTrainer(to: 140, step: 5, bars: 2)
        try click.render(44100 + 100)
        m.start(listening: true)
        try click.render(100)
        m.restartForPlaybackOnly()
        try click.render(44100)
        m.updateTrainer()
        #expect(m.bpm == 125)
        #expect(m.trainer?.target == 140)
    }

    @Test func endingATakeCannotReviveAnInterruptedClick() throws {
        let click = try OfflineClick()
        let m = click.metronome
        m.start(listening: true)
        let schedule = m.scheduleCount
        click.engine.stop()
        m.restartForPlaybackOnly()
        #expect(!m.isPlaying && !click.engine.isRunning)
        #expect(m.scheduleCount == schedule)
    }

    @Test func changingMeterRechecksTheBudgetAndKeepsCompletedBars() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        m.setBeatsPerBar(1)
        m.startTrainer(to: 200, step: 1, bars: 2)
        #expect(m.trainer?.step == 1)
        try click.render(22050 + 100)
        m.setBeatsPerBar(12)
        let step = Metronome.affordableStep(from: 120, to: 200, step: 1, beats: 12)
        #expect(step > 1)
        #expect(m.trainer?.step == step)
        m.cycleAccent(beat: 2)
        try click.render(22050 * 12 - 1)
        m.updateTrainer()
        #expect(m.bpm == 120)
        try click.render(1)
        m.updateTrainer()
        #expect(m.bpm == 120 + step)
    }

    @Test func nextHoldsTheLastPlayedTempoWhileChoosing() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let exercise = Exercise(name: "Roll", category: .rudiments)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context)
        entry.bpm = 120
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        try click.render(44100 + 100)
        _ = try #require(FreePracticeChoice(entry: entry, in: session, context: context, metronome: m))
        #expect(entry.bpm == 125)
        #expect(m.isPlaying && m.trainer == nil)
        try click.render(44100 * 3)
        m.updateTrainer()
        #expect(entry.bpm == 125)
        #expect(!entry.isRunning)
    }

    @Test func advancingToAnUnplayedExerciseStopsTheClickAndTrainer() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let routine = PracticeRoutine(name: "Warm-up")
        context.insert(routine)
        for name in ["Roll", "Shuffle"] {
            let exercise = Exercise(name: name, category: .rudiments, targetBPM: 160)
            context.insert(exercise)
            PracticeStore.addStep(exercise, minutes: 1, to: routine, context: context)
        }
        let start = date(1)
        let session = try #require(PracticeStore.startRoutine(routine, context: context, now: start))
        let first = try #require(PracticeStore.currentEntry(of: session))
        first.bpm = 120
        m.startTrainer(to: 160, step: 5, bars: 1, entry: first)
        try #require(m.isPlaying)
        // Advance before the first audio render. The node has no valid clock yet.
        let now = start.addingTimeInterval(70)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: now) == 1)
        let next = try #require(PracticeStore.currentEntry(of: session))
        m.followSessionTempo(next.bpm)
        #expect(!m.isPlaying && m.trainer == nil)
        #expect(next.bpm == nil)
        #expect(SessionActivity.state(for: session, now: now)?.bpm == nil)
        #expect(PracticeStore.finishSession(session, context: context, now: now))
        let summary = SessionSummary(session: session)
        #expect(summary.lines.map(\.bpm) == [120, nil])
        #expect(summary.bests == 0)
        let samples = session.sortedEntries.map { $0.sample(at: now) }
        let id = try #require(next.exercise?.id)
        #expect(Stats.bpmSeries(samples, exerciseID: id, calendar: calendar).isEmpty)
    }

    @Test func trainerSkipsClosedAndDeletedJournalRecords() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let exercise = Exercise(name: "Roll", category: .rudiments, targetBPM: 120)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context)
        entry.bpm = 120
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        entry.isFinished = true
        try click.render(44100)
        m.updateTrainer()
        #expect(entry.bpm == 120)

        entry.isFinished = false
        m.setBPM(120)
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        session.endedAt = .now
        try click.render(44100)
        m.updateTrainer()
        #expect(entry.bpm == 120)
        #expect(context.hasChanges)

        session.endedAt = nil
        entry.bpm = 120
        try context.save()
        m.setBPM(120)
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        context.delete(entry)
        try click.render(44100)
        m.updateTrainer()
        #expect(context.hasChanges)
        try context.save()
        try click.render(42336)
        m.updateTrainer()
        #expect(try context.fetchCount(FetchDescriptor<PracticeEntry>()) == 0)
    }

    @Test func trainerUsesThePlayerClockThroughEditsAndTargetLoops() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        m.startTrainer(to: 132, step: 10, bars: 2)
        try #require(m.isPlaying)
        try click.render(44100 + 100)
        m.setSubdivision(.sixteenth)
        try click.render(44100 - 1)
        m.updateTrainer()
        #expect(m.bpm == 120)
        #expect(m.currentBeat() == 1)
        try click.render(1)
        m.updateTrainer()
        #expect(m.bpm == 130)
        #expect(m.currentBeat() == 0)
        let bar130 = Int((44100.0 * 120 / 130).rounded())
        let bar132 = Int((44100.0 * 120 / 132).rounded())
        try click.render(2 * bar130 + 3 * bar132)
        m.updateTrainer()
        #expect(m.bpm == 132)
        #expect(m.trainer == nil)
        #expect(m.currentBeat() == 0)
        try click.render(1024)
        let samples = try #require(click.output.floatChannelData)[0]
        #expect((0..<1024).contains { abs(samples[$0]) > 0.01 })
        try click.render(Int((44100.0 * 60 / 132).rounded()) - 1024)
        #expect(m.currentBeat() == 1)
    }

    @Test func sessionLogsTheReachedTempoWithoutAViewAndStopsAtTheNextExercise() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let exercise = Exercise(name: "Roll", category: .rudiments, targetBPM: 140)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context)
        entry.bpm = 120
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        try click.render(44100 + 100)
        m.updateTrainer()
        let reopened = ModelContext(container)
        #expect(try reopened.fetch(FetchDescriptor<PracticeEntry>()).first?.bpm == 125)
        m.followSessionTempo(entry.bpm, entryID: entry.id)
        #expect(m.trainer != nil)
        m.followSessionTempo(125, entryID: UUID())
        #expect(m.trainer == nil)
        #expect(m.bpm == 125)
        m.startTrainer(to: 150, step: 5, bars: 1)
        m.followSessionTempo(125, entryID: entry.id)
        #expect(m.trainer == nil)

        // A manual edit can match the next step before the view observes it.
        m.startTrainer(to: 150, step: 5, bars: 1, entry: entry)
        entry.bpm = 130
        try click.render(42336)
        m.updateTrainer()
        try click.render(40708)
        m.updateTrainer()
        #expect(m.bpm == 135)
        #expect(entry.bpm == 130)
    }

    @Test func trainerCapturesStepsBetweenPollsAndRespectsManualTempo() throws {
        let click = try OfflineClick()
        let m = click.metronome
        defer { m.stop() }
        m.startTrainer(to: 140, step: 5, bars: 1)
        try click.render(44100 + 100)
        m.holdTempo()
        #expect(m.bpm == 125)
        #expect(m.trainer == nil)
        #expect(m.isPlaying)
        m.startTrainer(to: 140, step: 5, bars: 1)
        try click.render(42336 + 100)
        m.setSound(.digital)
        #expect(m.bpm == 130)
        m.setBPM(115)
        try click.render(50000)
        m.updateTrainer()
        #expect(m.trainer == nil)
        #expect(m.bpm == 115)
        m.setBPM(120)
        let container = AppContainer.inMemory()
        let context = container.mainContext
        let exercise = Exercise(name: "Roll", category: .rudiments, targetBPM: 120)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context)
        entry.bpm = 120
        m.startTrainer(to: 140, step: 5, bars: 1, entry: entry)
        try click.render(44100 + 100)
        m.stop()
        #expect(entry.bpm == 125)
        #expect(m.bpm == 125)
        #expect(m.currentBeat() == nil)
        #expect(!m.isPlaying && m.trainer == nil)
    }

    @Test func tempoComesFromTheAverageGapBetweenTaps() {
        let taps = [0, 0.5, 1.0, 1.5].map { Date(timeIntervalSinceReferenceDate: $0) }
        #expect(Metronome.tempo(fromTaps: taps) == 120)
        #expect(Metronome.tempo(fromTaps: Array(taps.prefix(1))) == nil)
    }

    @Test func tempoStaysInsideTheSupportedRange() {
        #expect(Metronome.clamp(10) == 30)
        #expect(Metronome.clamp(999) == 300)
        let fast = [0, 0.05].map { Date(timeIntervalSinceReferenceDate: $0) }
        #expect(Metronome.tempo(fromTaps: fast) == 300)
    }

    @Test func tapsMoreThanTwoSecondsApartStartOver() {
        let metronome = Metronome(defaults: UserDefaults(suiteName: "MetronomeTests-\(UUID())")!)
        let origin = Date(timeIntervalSinceReferenceDate: 0)
        #expect(metronome.tapTempo(now: origin) == nil)
        #expect(metronome.tapTempo(now: origin.addingTimeInterval(5)) == nil)
        #expect(metronome.tapTempo(now: origin.addingTimeInterval(5.75)) == 80)
    }

    @Test func editorMinutesFollowTheJournalAtSecondBoundaries() {
        #expect(Format.entryMinutes(20) == 0)
        #expect(Format.duration(20) == "20s")
        #expect(Format.entryMinutes(179.4) == 2)
        #expect(Format.duration(179.4) == "2m")
        #expect(Format.entryMinutes(179.6) == 3)
        #expect(Format.duration(179.6) == "3m")
    }

    @Test func formatsDurationsAndClocks() {
        #expect(Format.duration(0) == "0m")
        #expect(Format.duration(40) == "40s")
        #expect(Format.duration(25 * 60) == "25m")
        #expect(Format.duration(3600) == "1h")
        #expect(Format.duration(5100) == "1h 25m")
        #expect(Format.clock(247) == "04:07")
        #expect(Format.clock(3847) == "1:04:07")
    }
}

@MainActor
struct RoutineTests {
    let container = AppContainer.inMemory()
    var context: ModelContext { container.mainContext }
    let start = date(1)

    private func routine(_ minutes: [Int], autoAdvance: Bool = true) -> PracticeRoutine {
        let routine = PracticeRoutine(name: "Warm-up")
        routine.autoAdvance = autoAdvance
        context.insert(routine)
        for (index, minutes) in minutes.enumerated() {
            let exercise = Exercise(name: "E\(index)", category: .rudiments, targetBPM: 100 + index)
            context.insert(exercise)
            PracticeStore.addStep(exercise, minutes: minutes, to: routine, context: context)
        }
        return routine
    }

    #if os(macOS)
    @Test func showingPracticeRevealsTheDeskThroughDayDetailsAndTabChanges() throws {
        let app = AppModel()
        app.shownDay = start
        app.tab = .library
        app.practise(routine([1, 1]), context: context)
        #expect(app.isSessionDeskVisible)
        let session = try #require(PracticeStore.activeSession(in: context))
        let boundary = session.startedAt.addingTimeInterval(60)
        app.shownDay = start
        #expect(!app.isSessionDeskVisible)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: boundary, timerID: PracticeStore.runnerID) == 1)
        // The session bar reveals the same session without starting another timer.
        app.showSession()
        #expect(app.isSessionDeskVisible)
        #expect(PracticeStore.activeSession(in: context) === session)
        for tab in [AppModel.Tab.today, .journal, .library, .insights] {
            app.shownDay = start
            app.tab = tab
            #expect(!app.isSessionDeskVisible)
            app.showPractice(in: context)
            #expect(app.tab == .today)
            #expect(app.shownDay == nil)
            #expect(PracticeStore.activeSession(in: context) === session)
        }
        let end = boundary.addingTimeInterval(60)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: end, timerID: PracticeStore.runnerID) == 1)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: end, timerID: PracticeStore.runnerID) == 0)
    }
    #endif

    @Test func startingARoutineBeginsItsFirstStep() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10]), context: context, now: start))
        let entry = try #require(PracticeStore.currentEntry(of: session))
        #expect(entry.exerciseName == "E0")
        #expect(entry.plannedSeconds == 300)
        #expect(entry.bpm == nil)
        #expect(PracticeStore.nextRoutineStep(of: session)?.exercise?.name == "E1")
    }

    @Test func sessionStripKeepsThePlanAndSkipsRemovedSteps() throws {
        let plan = routine([1, 2, 3, 4], autoAdvance: false)
        let steps = plan.sortedSteps
        steps[0].exercise?.category = .warmup
        steps[2].exercise?.category = .fills
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        steps[0].minutes = 10
        steps[0].exercise?.category = .other
        steps[1].exercise = nil
        steps[2].order = 5
        let strip = CodeStrip.parts(for: session, now: start)
        #expect(strip.map(\.category) == [.warmup, .fills, .rudiments])
        #expect(strip.map(\.weight) == [60, 180, 240])
        #expect(strip.map(\.isAhead) == [false, true, true])
        let next = start.addingTimeInterval(30)
        _ = try #require(PracticeStore.advanceRoutine(session, context: context, now: next))
        let advanced = CodeStrip.parts(for: session, now: next)
        #expect(advanced.map(\.weight) == [60, 180, 240])
        #expect(advanced.map(\.isAhead) == [false, false, true])
    }

    @Test func anEmptyRoutineDoesNotStartASession() {
        #expect(PracticeStore.startRoutine(routine([]), context: context, now: start) == nil)
        #expect(PracticeStore.activeSession(in: context) == nil)
    }

    @Test func nothingMovesBeforeThePlannedTime() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10]), context: context, now: start))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(299)) == 0)
        #expect(PracticeStore.currentEntry(of: session)?.exerciseName == "E0")
    }

    @Test func aStepEndsAtExactlyItsPlannedTimeEvenWhenNoticedLate() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10]), context: context, now: start))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(330)) == 1)
        let entries = session.sortedEntries
        #expect(entries.map(\.exerciseName) == ["E0", "E1"])
        #expect(entries[0].isFinished)
        #expect(entries[0].accumulated == 300)
        #expect(entries[1].startedAt == start.addingTimeInterval(300))
        #expect(entries[1].elapsed(at: start.addingTimeInterval(330)) == 30)
        #expect(entries[1].plannedSeconds == 600)
    }

    @Test func anAutomaticStepInvalidatesTheActivityPresentation() async throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        await confirmation("The observed exercise changed") { changed in
            _ = withObservationTracking {
                SessionActivity.presentation(for: session)
            } onChange: { changed() }
            PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(70))
        }
        let next = try #require(SessionActivity.presentation(for: session))
        #expect(next.state.exerciseName == "E1")
        #expect(next.state.bpm == nil)
        #expect(next.state.runningSince == start.addingTimeInterval(60))
        #expect(next == SessionActivity.presentation(for: session))
    }

    @Test func theWidgetStopsAtTheEndOfAnAutomaticRoutineEvenWhenTheAppSleeps() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        let entry = try #require(PracticeStore.currentEntry(of: session))
        PracticeStore.pause(entry, now: start.addingTimeInterval(30))
        PracticeStore.resume(entry, now: start.addingTimeInterval(90))
        let now = start.addingTimeInterval(100)
        let snapshot = try WidgetData.snapshot(in: context, goalMinutes: 60, now: now, calendar: calendar)
        let end = start.addingTimeInterval(240)
        let late = start.addingTimeInterval(3600)
        #expect(snapshot.current(on: end.addingTimeInterval(-10), calendar: calendar).todaySeconds == 170)
        #expect(snapshot.timelineDates(from: now, calendar: calendar) == [now, end, date(2, hour: 0)])
        let stopped = snapshot.current(on: late, calendar: calendar)
        #expect(!stopped.isRunning)
        #expect(stopped.todaySeconds == 180)
        let beforeCatchUp = try WidgetData.snapshot(in: context, goalMinutes: 60, now: late, calendar: calendar)
        #expect(beforeCatchUp.todaySeconds == 180)
        PracticeStore.catchUpRoutine(session, context: context, now: late)
        #expect(session.elapsed(at: late) == stopped.todaySeconds)
    }

    @Test func aManualRoutineDoesNotStopTheWidgetAtItsPlannedTime() throws {
        let plan = routine([1], autoAdvance: false)
        _ = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        let snapshot = try WidgetData.snapshot(in: context, goalMinutes: 60, now: start, calendar: calendar)
        #expect(snapshot.current(on: start.addingTimeInterval(600), calendar: calendar).todaySeconds == 600)
    }

    @Test func aLongAbsenceMovesThroughSeveralStepsAndStopsAtTheEnd() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10, 5]), context: context, now: start))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(3 * 3600)) == 3)
        #expect(session.sortedEntries.map(\.accumulated) == [300, 600, 300])
        #expect(PracticeStore.currentEntry(of: session) == nil)
        #expect(session.elapsed(at: start.addingTimeInterval(9 * 3600)) == 1200)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(4 * 3600)) == 0)
    }

    @Test func aPausedStepWaits() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10]), context: context, now: start))
        let entry = try #require(PracticeStore.currentEntry(of: session))
        PracticeStore.pause(entry, now: start.addingTimeInterval(60))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(3600)) == 0)
        PracticeStore.resume(entry, now: start.addingTimeInterval(3600))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(3600 + 240)) == 1)
        #expect(entry.accumulated == 300)
    }

    @Test func manualRoutinesOnlyMoveWhenAsked() throws {
        let session = try #require(
            PracticeStore.startRoutine(routine([5, 10], autoAdvance: false), context: context, now: start))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(900)) == 0)
        let next = try #require(
            PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(900)))
        #expect(next.exerciseName == "E1")
        #expect(session.sortedEntries[0].accumulated == 900)
        #expect(PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(1000)) == nil)
    }

    @Test func anExercisePickedByHandIsNotTimedByTheRoutine() throws {
        let session = try #require(PracticeStore.startRoutine(routine([5, 10]), context: context, now: start))
        let other = Exercise(name: "Other", category: .fills)
        context.insert(other)
        PracticeStore.startEntry(for: other, in: session, context: context, now: start.addingTimeInterval(60))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(7200)) == 0)
        #expect(PracticeStore.currentEntry(of: session)?.exerciseName == "Other")
    }

    @Test func stepsKeepTheirOrderAfterAMove() throws {
        let routine = routine([1, 2, 3])
        var steps = routine.sortedSteps
        steps.move(fromOffsets: [2], toOffset: 0)
        PracticeStore.reorder(steps, context: context)
        #expect(routine.sortedSteps.map(\.minutes) == [3, 1, 2])
        #expect(routine.totalMinutes == 6)
    }

    @Test func deletingAnExerciseRemovesItFromRoutines() throws {
        let routine = routine([5, 10])
        let first = try #require(routine.sortedSteps.first?.exercise)
        context.delete(first)
        try context.save()
        #expect(routine.sortedSteps.map(\.minutes) == [10])
    }

    @Test func deletingARoutineKeepsLoggedPractice() throws {
        let routine = routine([5])
        let session = try #require(PracticeStore.startRoutine(routine, context: context, now: start))
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(120))
        context.delete(routine)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<PracticeEntry>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<RoutineStep>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Exercise>()).count == 1)
    }

    @Test func finishBeforeFirstTickAfterWakeSplitsTheTime() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(90))
        #expect(session.sortedEntries.map(\.accumulated) == [60, 30])
    }

    @Test func leavingThePlanAfterSleepSplitsElapsedStepsAndStaysFree() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2, 3]), context: context, now: start))
        let other = Exercise(name: "Other", category: .fills)
        context.insert(other)
        PracticeStore.startEntry(for: other, in: session, context: context, now: start.addingTimeInterval(90))
        #expect(session.sortedEntries.map(\.accumulated) == [60, 30, 0])
        #expect(PracticeStore.nextRoutineStep(of: session) == nil)
        #expect(PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(180)) == nil)
        #expect(PracticeStore.currentEntry(of: session)?.exerciseName == "Other")
    }

    @Test func nextOnLastManualStepStopsItsClock() throws {
        let session = try #require(
            PracticeStore.startRoutine(routine([1], autoAdvance: false), context: context, now: start))
        #expect(PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(90)) == nil)
        #expect(PracticeStore.currentEntry(of: session) == nil)
        #expect(session.elapsed(at: start.addingTimeInterval(300)) == 90)
    }

    @Test func deletingCurrentExerciseDoesNotSkipItsSuccessor() throws {
        let plan = routine([1, 2, 3])
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        context.delete(try #require(plan.sortedSteps.first?.exercise))
        try context.save()
        #expect(PracticeStore.nextRoutineStep(of: session)?.exercise?.name == "E1")
        PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(500))
        #expect(session.sortedEntries.map(\.exerciseName) == ["E0", "E1", "E2"])
        #expect(session.sortedEntries.map(\.accumulated) == [60, 120, 180])
    }

    @Test func reorderingDoesNotRepeatTheCurrentExercise() throws {
        let plan = routine([1, 2, 3])
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        var steps = plan.sortedSteps
        steps.move(fromOffsets: [1], toOffset: 0)
        PracticeStore.reorder(steps, context: context)
        #expect(PracticeStore.nextRoutineStep(of: session)?.exercise?.name == "E1")
    }

    @Test func deletingRunningRoutineStillStopsTheCurrentTimer() throws {
        let plan = routine([1, 2])
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        context.delete(plan)
        try context.save()
        PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(500))
        #expect(session.elapsed(at: start.addingTimeInterval(500)) == 60)
        #expect(PracticeStore.currentEntry(of: session) == nil)
    }

    @Test func staleStartCannotReplaceAnActiveSession() throws {
        let session = PracticeStore.startSession(in: context, now: start)
        let plan = routine([1, 2])
        #expect(PracticeStore.startRoutine(plan, context: context, now: start) == nil)
        #expect(session.routine == nil)
    }

    @Test func onlyTheStartingDeviceRunsTheAutomaticTimer() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        let now = start.addingTimeInterval(90)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: now, timerID: UUID()) == 0)
        let reopened = ModelContext(container)
        let saved = try #require(PracticeStore.activeSession(in: reopened))
        #expect(PracticeStore.catchUpRoutine(saved, context: reopened, now: now, timerID: PracticeStore.runnerID) == 1)
        #expect(saved.sortedEntries.map(\.exerciseName) == ["E0", "E1"])
    }

    @Test func pauseAfterWakePausesTheRightExercise() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        PracticeStore.pauseCurrent(in: session, context: context, now: start.addingTimeInterval(90))
        #expect(session.sortedEntries.map(\.accumulated) == [60, 30])
        let paused = try #require(PracticeStore.currentEntry(of: session))
        #expect(!paused.isRunning)
        PracticeStore.resume(paused, now: start.addingTimeInterval(200))
        PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(300))
        #expect(session.sortedEntries.map(\.accumulated) == [60, 120])
    }

    @Test func nextAfterWakeDoesNotAdvanceTwice() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2, 3]), context: context, now: start))
        let next = PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(90))
        #expect(next?.exerciseName == "E1")
        #expect(next?.elapsed(at: start.addingTimeInterval(90)) == 30)
        #expect(session.sortedEntries.first?.accumulated == 60)
    }

    @Test func invalidPositionCannotSubscriptThePlan() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        for position in [-2, Int.max] {
            session.routinePosition = position
            #expect(PracticeStore.nextRoutineStep(of: session) == nil)
        }
    }

    @Test func removedFutureStepIsSkippedAndManualTimeIsNotRewritten() throws {
        let plan = routine([1, 2, 3], autoAdvance: false)
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        context.delete(plan.sortedSteps[1])
        plan.autoAdvance = true
        try context.save()
        let now = start.addingTimeInterval(120)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: now) == 0)
        let next = PracticeStore.advanceRoutine(session, context: context, now: now)
        #expect(next?.exerciseName == "E2")
        #expect(session.sortedEntries.first?.accumulated == 120)
    }

    @Test func exportPreservesThePlanAndTheRunningStep() throws {
        let plan = routine([1, 2])
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        let now = start.addingTimeInterval(90)
        PracticeStore.catchUpRoutine(session, context: context, now: now)
        let export = try JournalExport(context: context, now: now)
        let data = try JSONEncoder().encode(export)
        let decoded = try JSONDecoder().decode(JournalExport.self, from: data)
        let routine = try #require(decoded.routines?.first)
        #expect(routine.steps.map(\.minutes) == [1, 2])
        #expect(decoded.sessions.first?.routineID == routine.id)
        #expect(decoded.sessions.first?.routinePosition == 1)
        #expect(decoded.sessions.first?.routineStepIDs == routine.steps.map(\.id))
        #expect(decoded.sessions.first?.autoAdvance == true)
        #expect(decoded.entries.map(\.plannedSeconds) == [60, 120])
        #expect(decoded.entries.map(\.seconds) == [60, 30])
    }

    @Test func earlierRoutineSessionCanStillAdvanceManually() throws {
        let plan = routine([1, 2], autoAdvance: false)
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        session.routineStepIDs = nil
        try context.save()
        let now = start.addingTimeInterval(90)
        #expect(PracticeStore.nextRoutineStep(of: session)?.exercise?.name == "E1")
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: now) == 0)
        let next = PracticeStore.advanceRoutine(session, context: context, now: now)
        #expect(next?.exerciseName == "E1")
        #expect(session.sortedEntries.first?.accumulated == 90)
        #expect(session.routineRunnerID == nil)
    }

    @Test func earlierAutomaticSessionSplitsTimeBeforeFinish() throws {
        let plan = routine([1, 2, 3])
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        session.routineStepIDs = nil
        session.routineRunnerID = nil
        try context.save()
        let kept = PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(210))
        #expect(kept)
        #expect(SessionSummary(session: session).lines.map(\.seconds) == [60, 120, 30])
        #expect(session.sortedEntries.map(\.accumulated) == [60, 120, 30])
    }

    @Test func finishingManualRoutineAfterPauseKeepsAllPlayedTime() throws {
        let session = try #require(
            PracticeStore.startRoutine(routine([1, 2], autoAdvance: false), context: context, now: start))
        PracticeStore.pauseCurrent(in: session, context: context, now: start.addingTimeInterval(90))
        let first = try #require(PracticeStore.currentEntry(of: session))
        PracticeStore.resume(first, now: start.addingTimeInterval(180))
        PracticeStore.advanceRoutine(session, context: context, now: start.addingTimeInterval(210))
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(360))
        #expect(session.sortedEntries.map(\.accumulated) == [120, 150])
    }

    @Test func pauseAtExactBoundaryThenFinishDoesNotDoubleCount() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2]), context: context, now: start))
        let boundary = start.addingTimeInterval(60)
        PracticeStore.pauseCurrent(in: session, context: context, now: boundary)
        let second = try #require(PracticeStore.currentEntry(of: session))
        #expect(second.exerciseName == "E1")
        #expect(!second.isRunning)
        PracticeStore.resume(second, now: start.addingTimeInterval(90))
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(210))
        #expect(session.sortedEntries.map(\.accumulated) == [60, 120])
    }

    @Test func runnerIdentityIsLocalPersistentAndExcludedFromBackup() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = try PracticeStore.loadRunnerID(in: directory)
        #expect(try PracticeStore.loadRunnerID(in: directory) == id)
        let file = directory.appending(path: "routine-runner-id")
        let values = try file.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
        try FileManager.default.removeItem(at: file)
        #expect(try PracticeStore.loadRunnerID(in: directory) != id)
    }

    @Test func restoredSessionCanTransferItsTimerWithoutReplayingSteps() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2, 3]), context: context, now: start))
        let original = UUID()
        session.routineRunnerID = original
        let now = start.addingTimeInterval(210)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: now, timerID: PracticeStore.runnerID) == 0)
        #expect(session.routineRunnerID == original)
        PracticeStore.takeOverRoutine(session, context: context)
        let reopened = ModelContext(container)
        let saved = try #require(PracticeStore.activeSession(in: reopened))
        #expect(PracticeStore.catchUpRoutine(saved, context: reopened, now: now, timerID: original) == 0)
        #expect(PracticeStore.catchUpRoutine(saved, context: reopened, now: now, timerID: PracticeStore.runnerID) == 2)
        #expect(saved.sortedEntries.map(\.accumulated) == [60, 120, 0])
        #expect(saved.elapsed(at: now) == 210)
    }

    @Test func explicitTakeoverRespectsManualAndPausedSessions() throws {
        let plan = routine([1, 2], autoAdvance: false)
        let session = try #require(PracticeStore.startRoutine(plan, context: context, now: start))
        PracticeStore.takeOverRoutine(session, context: context)
        #expect(session.routineRunnerID == nil)
        let first = try #require(PracticeStore.currentEntry(of: session))
        PracticeStore.pause(first, now: start.addingTimeInterval(30))
        session.routineStepIDs = nil
        plan.autoAdvance = true
        #expect(PracticeStore.catchUpRoutine(session, context: context, timerID: PracticeStore.runnerID) == 0)
        #expect(session.routineRunnerID == nil)
        PracticeStore.takeOverRoutine(session, context: context)
        #expect(session.routineRunnerID == PracticeStore.runnerID)
        #expect(session.routineStepIDs == plan.sortedSteps.map(\.id))
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: start.addingTimeInterval(100)) == 0)
        #expect(session.elapsed(at: start.addingTimeInterval(100)) == 30)
    }

    @Test func firstTypedCharacterPersistsBeforeLeavingTheEditor() throws {
        let draft = PracticeRoutine()
        var isDraft = true
        PracticeStore.setRoutineName(" ", for: draft, isDraft: &isDraft, context: context)
        #expect(isDraft)
        #expect(try context.fetch(FetchDescriptor<PracticeRoutine>()).isEmpty)
        PracticeStore.setRoutineName("M", for: draft, isDraft: &isDraft, context: context)
        #expect(!isDraft)
        let reopened = ModelContext(container)
        #expect(try reopened.fetch(FetchDescriptor<PracticeRoutine>()).map(\.name) == ["M"])
        PracticeStore.setRoutineName("Morning", for: draft, isDraft: &isDraft, context: context)
        #expect(try context.fetch(FetchDescriptor<PracticeRoutine>()).map(\.name) == ["Morning"])
        context.delete(draft)
        try context.save()
        PracticeStore.setRoutineName("Late edit", for: draft, isDraft: &isDraft, context: context)
        #expect(try context.fetch(FetchDescriptor<PracticeRoutine>()).isEmpty)
    }

    @Test(arguments: ["pause", "next", "finish", "choose", "catchUp"])
    func anotherPhoneCannotAdvanceBeforeTakingOver(_ action: String) throws {
        let session = try #require(PracticeStore.startRoutine(routine([1, 2, 3]), context: context, now: start))
        let owner = UUID()
        session.routineRunnerID = owner
        let now = start.addingTimeInterval(90)
        switch action {
        case "pause": PracticeStore.pauseCurrent(in: session, context: context, now: now)
        case "next": PracticeStore.advanceRoutine(session, context: context, now: now)
        case "finish":
            let kept = PracticeStore.finishSession(session, context: context, now: now)
            #expect(!kept)
        case "choose":
            let other = Exercise(name: "Other", category: .fills)
            context.insert(other)
            PracticeStore.startEntry(for: other, in: session, context: context, now: now)
        default: PracticeStore.catchUpRoutine(session, context: context, now: now)
        }
        #expect(session.routineRunnerID == owner)
        #expect(session.endedAt == nil)
        #expect(session.sortedEntries.count == 1)
        #expect(session.sortedEntries.first?.isRunning == true)
        #expect(session.routinePosition == 0)
    }

    @Test func existingRunnerFileIsExcludedEvenAfterInterruptedSetup() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "routine-runner-id")
        let id = UUID()
        try id.uuidString.write(to: file, atomically: true, encoding: .utf8)
        #expect(try PracticeStore.loadRunnerID(in: directory) == id)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func unreadableRunnerFileIsNotOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "routine-runner-id")
        let unreadable = Data([0xff, 0xff])
        try unreadable.write(to: file)
        #expect(throws: (any Error).self) { try PracticeStore.loadRunnerID(in: directory) }
        #expect(try Data(contentsOf: file) == unreadable)
        #expect(throws: (any Error).self) { try PracticeStore.loadRunnerID(in: file) }
    }

    @Test func showingPracticeReopensARemoteRoutineWithoutTakingOver() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1]), context: context, now: start))
        let entry = try #require(PracticeStore.currentEntry(of: session))
        let owner = UUID()
        session.routineRunnerID = owner
        let app = AppModel()
        app.showPractice(in: context)
        #if os(macOS)
        #expect(app.isSessionDeskVisible)
        #else
        #expect(app.isSessionPresented)
        #endif
        #expect(try context.fetchCount(PracticeStore.activeSessions) == 1)
        #expect(PracticeStore.currentEntry(of: session) === entry)
        #expect(session.routineRunnerID == owner)
        #expect(entry.isRunning)
    }

    @Test func pausedTimerNeedsTakeoverButCompletedRoutineDoesNot() throws {
        let session = try #require(PracticeStore.startRoutine(routine([1]), context: context, now: start))
        let entry = try #require(PracticeStore.currentEntry(of: session))
        let now = start.addingTimeInterval(30)
        PracticeStore.pauseCurrent(in: session, context: context, now: now)
        session.routineRunnerID = UUID()
        #expect(PracticeStore.hasRemoteTimer(session))
        PracticeStore.resume(entry, now: now)
        #expect(!entry.isRunning)
        PracticeStore.takeOverRoutine(session, context: context)
        #expect(!PracticeStore.hasRemoteTimer(session))
        PracticeStore.resume(entry, now: now)
        let end = start.addingTimeInterval(60)
        #expect(PracticeStore.catchUpRoutine(session, context: context, now: end) == 1)
        let owner = UUID()
        session.routineRunnerID = owner
        #expect(!PracticeStore.hasRemoteTimer(session))
        PracticeStore.takeOverRoutine(session, context: context)
        #expect(session.routineRunnerID == owner)
        PracticeStore.finishSession(session, context: context, now: end)
        #expect(session.endedAt == end)
        #expect(entry.accumulated == 60)
    }
}

@MainActor
struct WidgetAndActivityTests {
    let container = AppContainer.inMemory()
    var context: ModelContext { container.mainContext }
    let start = date(10)

    @Test func theJournalStaysInThePrivateAppContainer() {
        let original = URL.applicationSupportDirectory.appending(path: "default.store")
        for database in [ModelConfiguration.CloudKitDatabase.automatic, .none] {
            let configuration = AppContainer.journalConfiguration(database)
            #expect(configuration.groupAppContainerIdentifier == nil)
            #expect(configuration.url.standardizedFileURL == original.standardizedFileURL)
        }
    }

    @Test func theActivityShowsTheRunningExerciseFromItsEffectiveStart() throws {
        let exercise = Exercise(name: "Paradiddle", category: .rudiments, targetBPM: 160)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context, now: start)
        #expect(SessionActivity.state(for: session, now: start)?.exerciseName == "Choose what's next")

        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        entry.bpm = 160
        PracticeStore.pause(entry, now: start.addingTimeInterval(90))
        let paused = try #require(SessionActivity.state(for: session, now: start.addingTimeInterval(500)))
        #expect(paused.runningSince == nil)
        #expect(paused.pausedElapsed == 90)

        PracticeStore.resume(entry, now: start.addingTimeInterval(600))
        let running = try #require(SessionActivity.state(for: session, now: start.addingTimeInterval(630)))
        #expect(running.exerciseName == "Paradiddle")
        #expect(running.bpm == 160)
        // 90 seconds were already on the clock, so it counts from 90 seconds before the resume.
        #expect(running.runningSince == start.addingTimeInterval(510))
        #expect(running == SessionActivity.state(for: session, now: start.addingTimeInterval(900)))
        #expect(SessionActivity.state(for: nil, now: start) == nil)
    }

    @Test func theActivityFollowsOneSessionAndRespectsDismissal() {
        let id = UUID()
        let old = UUID()
        #expect(SessionActivity.action(for: id, existing: [old, id, id], presented: nil, canStart: true) == .keep(1))
        #expect(SessionActivity.action(for: nil, existing: [old, id], presented: id, canStart: true) == .endAll)
        #expect(SessionActivity.action(for: id, existing: [old], presented: old, canStart: true) == .start)
        #expect(SessionActivity.action(for: id, existing: [], presented: id, canStart: true) == .endAll)
        #expect(SessionActivity.action(for: id, existing: [], presented: nil, canStart: false) == .endAll)
    }

    @Test func longExerciseNamesFitActivityKitAndFinishClearsThePresentation() throws {
        let exercise = Exercise(name: String(repeating: "🥁", count: 2000), category: .rudiments)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context, now: start)
        PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        let presentation = try #require(SessionActivity.presentation(for: session))
        #expect(presentation.sessionID == session.id)
        #expect(try JSONEncoder().encode(presentation.state).count < 4000)
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(30))
        #expect(SessionActivity.presentation(for: session) == nil)
    }

    @Test func theWidgetNumbersComeFromTheJournal() throws {
        let exercise = Exercise(name: "Shuffle", category: .grooves)
        context.insert(exercise)
        for day in [8, 9, 10] {
            PracticeStore.logPast(
                exercise: exercise, start: date(day), minutes: 20 + day, bpm: nil, rating: nil, context: context)
        }
        let snapshot = try WidgetData.snapshot(in: context, goalMinutes: 60, now: date(10, hour: 20), calendar: calendar)
        #expect(snapshot.todaySeconds == 1800)
        #expect(snapshot.streak == 3)
        #expect(snapshot.progress == 0.5)
    }

    @Test func widgetAdvancesOnlyWhileRunningAndStopsAtLocalMidnight() throws {
        let exercise = Exercise(name: "Shuffle", category: .grooves)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        let initial = try WidgetData.snapshot(in: context, goalMinutes: 60, now: start, calendar: calendar)
        #expect(initial.streak == 0)
        let now = start.addingTimeInterval(60)
        #expect(initial.current(on: now, calendar: calendar).streak == 1)
        let running = try WidgetData.snapshot(in: context, goalMinutes: 60, now: now, calendar: calendar)
        let dates = running.timelineDates(from: now, calendar: calendar)
        #expect(dates.first == now)
        #expect(dates.last == date(11, hour: 0))
        #expect(running.current(on: dates[1], calendar: calendar).todaySeconds == 360)
        let tomorrow = running.current(on: date(11, hour: 0), calendar: calendar)
        #expect(tomorrow.todaySeconds == 0)
        #expect(!tomorrow.isRunning)
        #expect(tomorrow.streak == 1)

        PracticeStore.pause(entry, now: now)
        let paused = try WidgetData.snapshot(in: context, goalMinutes: 60, now: now, calendar: calendar)
        #expect(paused.timelineDates(from: now, calendar: calendar) == [now, date(11, hour: 0)])
        #expect(paused.current(on: dates[1], calendar: calendar).todaySeconds == 60)
    }

    @Test func finishingAnAccidentalEntryClearsItsWidgetTimeAndStreak() throws {
        let exercise = Exercise(name: "Shuffle", category: .grooves)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context, now: start)
        PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        let end = start.addingTimeInterval(4)
        PracticeStore.finishSession(session, context: context, now: end)
        let snapshot = try WidgetData.snapshot(in: context, goalMinutes: 60, now: end, calendar: calendar)
        #expect(snapshot.current(on: end.addingTimeInterval(600), calendar: calendar).todaySeconds == 0)
        #expect(snapshot.streak == 0)
        #expect(!snapshot.isRunning)
    }

    @Test func aWestwardTimeZoneChangeDoesNotLoseAfternoonPractice() throws {
        let exercise = Exercise(name: "Shuffle", category: .grooves)
        context.insert(exercise)
        PracticeStore.logPast(exercise: exercise, start: start, minutes: 10, bpm: nil, rating: nil, context: context)
        let now = date(10, hour: 16)
        let snapshot = try WidgetData.snapshot(in: context, goalMinutes: 60, now: now, calendar: calendar)
        var london = calendar
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        #expect(snapshot.current(on: now, calendar: london).todaySeconds == 600)
    }

    @Test func afterMidnightTheWidgetStartsTheDayAtZeroAndKeepsTheStreakOneDay() {
        let snapshot = WidgetSnapshot(
            asOf: calendar.startOfDay(for: date(10)), todaySeconds: 3600, goalMinutes: 60, streak: 4)
        #expect(snapshot.current(on: date(10, hour: 23), calendar: calendar) == snapshot)

        let nextDay = snapshot.current(on: date(11, hour: 1), calendar: calendar)
        #expect(nextDay.todaySeconds == 0)
        #expect(nextDay.streak == 4)
        #expect(nextDay.asOf == calendar.startOfDay(for: date(11)))

        #expect(snapshot.current(on: date(12, hour: 1), calendar: calendar).streak == 0)
    }

    @Test func aDayWithoutPracticeDoesNotCarryAStreakForward() {
        let rest = WidgetSnapshot(
            asOf: calendar.startOfDay(for: date(10)), todaySeconds: 0, goalMinutes: 60, streak: 4)
        #expect(rest.current(on: date(11), calendar: calendar).streak == 0)
    }

    @Test func theSnapshotIsOnlyRewrittenWhenItChanges() {
        let defaults = UserDefaults(suiteName: "WidgetTests-\(UUID())")!
        let snapshot = WidgetSnapshot(asOf: date(10), todaySeconds: 60, goalMinutes: 60, streak: 1)
        #expect(!snapshot.save(to: nil))
        #expect(snapshot.save(to: defaults))
        #expect(!snapshot.save(to: defaults))
        #expect(WidgetSnapshot.load(from: defaults) == snapshot)
    }

    @Test func sharedFormatsMatchTheApp() {
        #expect(SharedFormat.duration(0) == "0m")
        #expect(SharedFormat.duration(5100) == "1h 25m")
        #expect(SharedFormat.duration(3600) == "1h")
        #expect(SharedFormat.clock(3847) == "1:04:07")
    }
}

@MainActor
struct SessionSummaryTests {
    let container = AppContainer.inMemory()
    var context: ModelContext { container.mainContext }
    let start = date(20)

    @Test func summariesSeparateTheScoredTempoFromTheTempoReached() throws {
        let item = Exercise(name: "Flam", category: .rudiments)
        context.insert(item)
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: item, in: session, context: context, now: start)
        entry.bpm = 100
        entry.timingScore = 88
        #expect(entry.timingContext == nil && entry.take?.bpm == 100)
        entry.editableBPM = 120
        try context.save()
        let line = try #require(SessionSummary(session: session).lines.first)
        #expect(line.bpm == 120 && line.timing == 88)
        #expect(line.timingContext == "Measured at 100 BPM")
        let samples = [entry.sample(at: start.addingTimeInterval(30))]
        #expect(Stats.bpmSeries(samples, exerciseID: item.id, calendar: calendar).first?.bpm == 120)
        #expect(Stats.timingSeries(samples, exerciseID: item.id, calendar: calendar).first?.bpm == 88)
        let export = try JournalExport(context: context)
        #expect(export.entries.first?.bpm == 120 && export.entries.first?.timingBPM == 100)
        entry.timingBPM = 0
        #expect(SessionSummary(session: session).lines.first?.timingContext == "Measured at mixed tempos")
        #expect(entry.take == nil)
    }

    @Test func aTempoAboveThePreviousBestCountsAsAGain() throws {
        let paradiddle = Exercise(name: "Paradiddle", category: .rudiments, targetBPM: 160)
        let shuffle = Exercise(name: "Shuffle", category: .grooves)
        context.insert(paradiddle)
        context.insert(shuffle)
        PracticeStore.logPast(exercise: paradiddle, start: date(18), minutes: 10, bpm: 120, rating: nil, context: context)
        PracticeStore.logPast(exercise: paradiddle, start: date(19), minutes: 10, bpm: 112, rating: nil, context: context)

        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: paradiddle, in: session, context: context, now: start)
        first.bpm = 126
        let second = PracticeStore.startEntry(
            for: shuffle, in: session, context: context, now: start.addingTimeInterval(600))
        second.bpm = 90
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(900))

        let summary = SessionSummary(session: session, now: start.addingTimeInterval(5000))
        #expect(summary.seconds == 900)
        #expect(summary.lines.map(\.name) == ["Paradiddle", "Shuffle"])
        #expect(summary.lines[0].previousBest == 120)
        #expect(summary.lines[0].gain == 6)
        // Nothing to compare with the first time a tempo is logged.
        #expect(summary.lines[1].previousBest == nil)
        #expect(summary.lines[1].gain == nil)
        #expect(summary.bests == 1)
    }

    @Test func summaryRatingsOnlyResolveSurvivingTakesFromThisSession() throws {
        let item = Exercise(name: "Doubles", category: .rudiments)
        context.insert(item)
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: item, in: session, context: context, now: start)
        let second = PracticeStore.startEntry(for: item, in: session, context: context, now: start.addingTimeInterval(60))
        try #require(PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(120)))
        let summary = SessionSummary(session: session)
        let query = FetchDescriptor<PracticeEntry>(predicate: summary.entryFilter)
        let unrelated = PracticeStore.logPast(
            exercise: item, start: date(19), minutes: 3, bpm: nil, rating: 1, context: context)
        #expect(try context.fetch(query).count == 2)
        PracticeStore.delete(first, context: context)
        let remaining = try context.fetch(query)
        #expect(remaining.count == 1)
        let surviving = try #require(remaining.first)
        surviving.edit(\.rating, fallback: nil).wrappedValue = 5
        #expect(second.rating == 5)
        #expect(unrelated.rating == 1)
        PracticeStore.delete(second, context: context)
        #expect(try context.fetch(query).isEmpty)
        #expect(summary.lines.count == 2)
    }

    @Test func summaryUsesPreSessionHistoryAndSurvivesDeletion() throws {
        let exercise = Exercise(name: "Flam", category: .rudiments)
        context.insert(exercise)
        let session = PracticeStore.startSession(in: context, now: start)
        let entry = PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        entry.bpm = 110
        PracticeStore.logPast(exercise: exercise, start: date(19), minutes: 1, bpm: 100, rating: nil, context: context)
        PracticeStore.logPast(
            exercise: exercise, start: start.addingTimeInterval(10), minutes: 1, bpm: 120, rating: nil, context: context)
        let kept = PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(90))
        try #require(kept)
        let summary = SessionSummary(session: session)
        context.delete(exercise)
        try context.save()
        let orphan = SessionSummary(session: session)
        context.delete(session)
        try context.save()
        #expect(summary.lines.first?.gain == 10)
        #expect(orphan.lines.first?.name == "Flam")
        #expect(orphan.lines.first?.bpm == 110)
        #expect(orphan.bests == 0)
    }

    @Test func matchingOrMissingThePreviousBestIsNotAGain() throws {
        let exercise = Exercise(name: "Flam accent", category: .rudiments)
        context.insert(exercise)
        PracticeStore.logPast(exercise: exercise, start: date(18), minutes: 10, bpm: 110, rating: nil, context: context)
        let session = PracticeStore.startSession(in: context, now: start)
        let same = PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        same.bpm = 110
        let slower = PracticeStore.startEntry(
            for: exercise, in: session, context: context, now: start.addingTimeInterval(60))
        slower.bpm = 104
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(120))
        let summary = SessionSummary(session: session)
        #expect(summary.lines.map(\.gain) == [nil, nil])
        #expect(summary.bests == 0)
    }

    @Test func anExercisePractisedTwiceIsComparedWithBeforeTheSession() throws {
        let exercise = Exercise(name: "Doubles", category: .technique)
        context.insert(exercise)
        PracticeStore.logPast(exercise: exercise, start: date(18), minutes: 10, bpm: 100, rating: nil, context: context)
        let session = PracticeStore.startSession(in: context, now: start)
        let first = PracticeStore.startEntry(for: exercise, in: session, context: context, now: start)
        first.bpm = 104
        let second = PracticeStore.startEntry(
            for: exercise, in: session, context: context, now: start.addingTimeInterval(60))
        second.bpm = 108
        PracticeStore.finishSession(session, context: context, now: start.addingTimeInterval(120))
        #expect(SessionSummary(session: session).lines.map(\.gain) == [4, 8])
    }
}

@MainActor
struct DashboardTests {
    @Test func columnsNeedBothRegularSizeClassAndEnoughSpaceBesideTheSidebar() {
        func usesColumns(width: CGFloat, sizeClass: UserInterfaceSizeClass, typeSize: DynamicTypeSize = .large) -> Bool? {
            var result: Bool?
            let dashboard = DashboardScrollView { wide in
                result = wide
                return Color.clear
            }
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.dynamicTypeSize, typeSize)
            .frame(width: width, height: 600)
            _ = ImageRenderer(content: dashboard).cgImage
            return result
        }

        #expect(usesColumns(width: 600, sizeClass: .regular) == false)
        #expect(usesColumns(width: 820, sizeClass: .regular) == true)
        #expect(usesColumns(width: 820, sizeClass: .compact) == false)
        #if os(iOS)
        // The Mac has no Dynamic Type, so the minimum width does not grow there.
        #expect(usesColumns(width: 820, sizeClass: .regular, typeSize: .accessibility1) == false)
        #endif
    }
}

@MainActor
struct CoachTests {
    private func info(_ id: UUID, _ name: String = "x", _ category: ExerciseCategory = .rudiments, target: Int? = nil) -> ExerciseInfo {
        ExerciseInfo(id: id, name: name, category: category, targetBPM: target)
    }

    // S16
    @Test func theWheelNeedsAnHourOfPractice() {
        #expect(Coach.wheel([sample(day: 1, minutes: 59)], exercises: []) == nil)
        #expect(Coach.wheel([sample(day: 1, minutes: 60)], exercises: []) != nil)
        // Warm-up is time, not a skill.
        #expect(Coach.wheel([sample(day: 1, minutes: 90, category: .warmup)], exercises: []) == nil)
    }

    @Test func aSpokeReachesFurtherWithMoreTimeAndBetterResults() throws {
        let wheel = try #require(Coach.wheel(
            [
                sample(day: 1, minutes: 60, category: .rudiments, rating: 5),
                sample(day: 1, minutes: 60, category: .grooves, rating: 1),
                sample(day: 2, minutes: 60, category: .fills),
                sample(day: 2, minutes: 6, category: .reading, rating: 5),
            ], exercises: []))
        func level(_ area: ExerciseCategory) -> Double { wheel.areas.first { $0.category == area }!.level }
        #expect(wheel.areas.map(\.category) == ExerciseCategory.skillAreas)
        #expect(level(.rudiments) == 1)
        #expect(level(.grooves) == 0.5)
        #expect(level(.fills) == 0.75)
        #expect(level(.reading) < level(.grooves))
        #expect(level(.independence) == 0)
        #expect(wheel.strongest == .rudiments)
        #expect(wheel.thinnest.count == 3)
        #expect(!wheel.thinnest.contains(.rudiments))
    }

    @Test func changingCategoryDoesNotMovePastTemposToAnotherSpoke() throws {
        let id = UUID()
        let wheel = try #require(Coach.wheel(
            [sample(day: 1, minutes: 30, exercise: id, bpm: 150),
             sample(day: 2, minutes: 30, category: .grooves, exercise: id, bpm: 75)],
            exercises: [info(id, "Roll", .grooves, target: 150)]))
        #expect(wheel.areas.first { $0.category == .rudiments }?.quality == 1)
        #expect(wheel.areas.first { $0.category == .grooves }?.quality == 0.5)
    }

    @Test func tempoAgainstTheTargetCountsTowardsTheSpoke() throws {
        let near = UUID(), far = UUID()
        let wheel = try #require(Coach.wheel(
            [
                sample(day: 1, minutes: 60, category: .rudiments, exercise: near, bpm: 150),
                sample(day: 1, minutes: 60, category: .grooves, exercise: far, bpm: 50),
            ],
            exercises: [info(near, target: 150), info(far, "y", .grooves, target: 100)]))
        #expect(wheel.areas.first { $0.category == .rudiments }?.quality == 1)
        #expect(wheel.areas.first { $0.category == .grooves }?.quality == 0.5)
    }

    // S17
    @Test func formComesFromRatingsTimingAndTempoAgainstTheEarlierBest() {
        let id = UUID()
        let points = Coach.form([
            sample(day: 1, minutes: 10, exercise: id, bpm: 100),
            sample(day: 2, minutes: 10, exercise: id, bpm: 90),
            sample(day: 3, minutes: 10, exercise: id, bpm: 120, rating: 3),
            sample(day: 4, minutes: 10, rating: 5),
            EntrySample(start: date(5), seconds: 600, category: .grooves, name: "x", timing: 70),
            sample(day: 6, minutes: 10),
        ])
        // The first tempo has nothing to compare with, and an unrated entry says nothing.
        #expect(points.map { ($0.value * 10).rounded() / 10 } == [50, 75, 100, 70])
    }

    private func nights(_ hours: [Double], ratings: [Int]) -> ([EntrySample], [DaySample]) {
        let entries = ratings.enumerated().map { sample(day: $0.offset * 2 + 1, minutes: 30, rating: $0.element) }
        let days = hours.enumerated().map { DaySample(day: date($0.offset * 2 + 1), sleepHours: $0.element) }
        return (entries, days)
    }

    @Test func sleepIsCalledOutWhenBothSidesHaveFourDaysAndDiffer() throws {
        let (entries, days) = nights([8, 8, 7.5, 7, 6, 6, 5.5, 5], ratings: [5, 5, 4, 5, 2, 3, 2, 2])
        let effects = Coach.factors(entries, days: days, calendar: calendar)
        let sleep = try #require(effects.first)
        #expect(sleep.kind == .sleep)
        #expect(sleep.isClear)
        #expect(sleep.groups.map(\.label) == ["after 7 h of sleep or more", "after less than 7 h of sleep"])
        #expect(sleep.groups.map(\.days) == [4, 4])
        #expect(FactorsPanel.verdict(sleep) == "You play best after 7 h of sleep or more.")
        // Every one of these days follows a day off, so there is nothing to compare.
        let rest = try #require(effects.first { $0.kind == .rest })
        #expect(!rest.canCompare)
        #expect(FactorsPanel.verdict(rest) == "Not enough days to compare yet.")
        #expect(FactorsPanel.verdict(try #require(effects.first { $0.kind == .mood })) == "Tap how the day feels on Today, and this fills in.")
    }

    @Test func aSmallDifferenceIsNotCalledADifference() throws {
        let (entries, days) = nights([8, 8, 8, 7.5, 7, 6, 6, 6, 5.5, 5], ratings: [4, 4, 4, 4, 4, 4, 4, 4, 4, 3])
        let sleep = try #require(Coach.factors(entries, days: days, calendar: calendar).first { $0.kind == .sleep })
        #expect(sleep.canCompare)
        #expect(!sleep.isClear)
        #expect(FactorsPanel.verdict(sleep) == "No clear difference so far.")
    }

    @Test func threeDaysOnOneSideIsTooFew() throws {
        let (entries, days) = nights([8, 8, 8, 8, 5, 5, 5], ratings: [5, 5, 5, 5, 1, 1, 1])
        let sleep = try #require(Coach.factors(entries, days: days, calendar: calendar).first { $0.kind == .sleep })
        #expect(!sleep.canCompare)
        #expect(sleep.days == 7)
    }

    @Test func moodAndWeatherCompareDistinctDaysAtTheSixPointBoundary() throws {
        let entries = (1...8).map { day in
            EntrySample(start: date(day), seconds: 600, category: .fills, name: "x", timing: day <= 4 ? 76 : 70)
        }
        let days = (1...8).map { day in
            DaySample(day: date(day), mood: day <= 4 ? 4 : 3, weather: day <= 4 ? .rain : .clear)
        }
        let effects = Coach.factors(entries + entries, days: days, calendar: calendar)
        let mood = try #require(effects.first { $0.kind == .mood })
        let weather = try #require(effects.first { $0.kind == .weather })
        #expect(mood.groups.map(\.days) == [4, 4])
        #expect(FactorsPanel.verdict(mood) == "You play best on days you feel good.")
        #expect(FactorsPanel.verdict(weather) == "You play best in grey or wet weather.")
    }

    @Test func equallyGoodTimesOfDayAreBothNamed() throws {
        let entries = (1...4).flatMap { day in
            [8, 14, 20].map { hour in
                EntrySample(start: date(day, hour: hour), seconds: 120, category: .fills, name: "x", rating: hour == 20 ? 1 : 5)
            }
        }
        let time = try #require(Coach.factors(entries, days: [], calendar: calendar).first { $0.kind == .timeOfDay })
        #expect(time.days == 4)
        #expect(FactorsPanel.verdict(time) == "You play best in the afternoon and in the morning.")
    }

    @Test func timeOfDayAndDaysOffAreReadFromThePracticeItself() throws {
        var entries: [EntrySample] = []
        // Mornings on days 1 to 4, evenings on days 6, 8, 10 and 12.
        for day in 1...4 {
            entries.append(EntrySample(start: date(day, hour: 8), seconds: 1800, category: .grooves, name: "x", rating: 5))
        }
        for day in [6, 8, 10, 12] {
            entries.append(EntrySample(start: date(day, hour: 20), seconds: 1800, category: .grooves, name: "x", rating: 2))
        }
        let effects = Coach.factors(entries, days: [], calendar: calendar)
        let time = try #require(effects.first { $0.kind == .timeOfDay })
        #expect(time.groups.map(\.label) == ["in the morning", "in the evening"])
        #expect(time.isClear)
        let rest = try #require(effects.first { $0.kind == .rest })
        // Day 1 has no day before it to judge by, which leaves three days after practising:
        // one short of enough to compare.
        #expect(rest.groups.map(\.label) == ["after a day off"])
        #expect(rest.days == 7)
        #expect(!rest.canCompare)
    }

    // S18
    @Test func thereAreNoSuggestionsFromTwoDaysOfPractice() {
        let id = UUID()
        let entries = [sample(day: 1, minutes: 30, exercise: id), sample(day: 2, minutes: 30, exercise: id)]
        #expect(Coach.suggestions(entries, exercises: [info(id), info(UUID(), "r", .reading)], now: date(3), calendar: calendar).isEmpty)
    }

    @Test func aNeglectedAreaIsSuggestedWithItsLeastRecentExercise() throws {
        let roll = UUID(), old = UUID(), newer = UUID()
        let entries = [
            sample(day: 1, minutes: 30, exercise: roll), sample(day: 2, minutes: 30, exercise: roll),
            sample(day: 3, minutes: 30, exercise: roll),
            EntrySample(start: date(1, month: 1), seconds: 600, category: .reading, exerciseID: newer, name: "b"),
        ]
        let suggestions = Coach.suggestions(
            entries,
            exercises: [info(roll, "Roll"), info(old, "Syncopation", .reading), info(newer, "Etude", .reading)],
            now: date(4), calendar: calendar)
        let first = try #require(suggestions.first)
        #expect(first.kind == .neglected)
        #expect(first.exerciseID == old)
        #expect(first.reason == "No reading in four weeks")
    }

    @Test func tempoRulesPickNearTargetStalledAndForgotten() {
        let near = UUID(), stalled = UUID(), forgotten = UUID(), archived = UUID()
        var entries = [
            sample(day: 20, minutes: 20, exercise: near, bpm: 150),
            EntrySample(start: date(1, month: 2), seconds: 3600, category: .rudiments, exerciseID: forgotten, name: "f"),
            EntrySample(start: date(1, month: 2), seconds: 3600, category: .rudiments, exerciseID: archived, name: "a"),
        ]
        for (day, bpm) in [(10, 100), (12, 104), (14, 104), (16, 102), (18, 104)] {
            entries.append(sample(day: day, minutes: 20, exercise: stalled, bpm: bpm))
        }
        var gone = info(archived, "Archived")
        gone.isArchived = true
        let suggestions = Coach.suggestions(
            entries,
            exercises: [info(near, "Paradiddle", target: 160), info(stalled, "Shuffle"), info(forgotten, "Flam"), gone],
            now: date(21), calendar: calendar)
        #expect(suggestions.map(\.kind) == [.nearTarget, .stalled, .forgotten])
        #expect(suggestions.map(\.reason) == [
            "10 BPM from your target of 160",
            "No new best in three sessions. Start at 95 BPM and build up.",
            "Not played for 48 days",
        ])
    }

    @Test func stalledCountsDistinctSessionsEvenOnTheSameDay() throws {
        let context = ModelContext(AppContainer.inMemory())
        let roll = Exercise(name: "Roll", category: .rudiments)
        context.insert(roll)
        let entries = [(1, 9), (2, 9), (3, 9), (3, 16)].map { day, hour in
            PracticeStore.logPast(
                exercise: roll, start: date(day, hour: hour), minutes: 10, bpm: 100, rating: nil, context: context)
        }
        func stalled() -> Bool {
            Coach.suggestions(
                entries.map { $0.sample(at: date(4)) }, exercises: [roll.info], now: date(4), calendar: calendar
            ).contains { $0.kind == .stalled }
        }
        #expect(stalled())
        // Two stretches of the same exercise in a single session count once.
        entries[3].session = entries[2].session
        #expect(!stalled())
    }

    @Test func aBriefVisitToAnAreaCountsInTheReason() {
        let entries = (1...3).map { sample(day: $0, minutes: 30) } + [sample(day: 2, minutes: 0.5, category: .reading)]
        let suggestions = Coach.suggestions(
            entries, exercises: [info(UUID(), "Etude", .reading)], now: date(3), calendar: calendar)
        #expect(suggestions.first?.reason == "Only 30s of reading in four weeks")
    }

    @Test func looseTimingIsSuggestedWithASlowerTempo() throws {
        let id = UUID()
        let entries = (1...3).map {
            EntrySample(start: date($0), seconds: 600, category: .rudiments, exerciseID: id, name: "x", bpm: 120, timing: 40)
        }
        let suggestion = try #require(Coach.suggestions(entries, exercises: [info(id)], now: date(4), calendar: calendar).first)
        #expect(suggestion.kind == .loose)
        #expect(suggestion.reason == "Your loosest timing lately. Try 110 BPM.")
    }

    // S17
    @Test func sleepWindowEndsAtLocalSixOnBothClockChanges() {
        for (month, day) in [(3, 29), (10, 25)] {
            let nap = DateInterval(start: date(day, hour: 17, month: month), end: date(day, hour: 19, month: month))
            #expect(Sleep.hours(asleep: [nap], wakeDay: nap.start, calendar: calendar) == 1)
            #expect(Sleep.hours(asleep: [nap], wakeDay: date(day + 1, month: month), calendar: calendar) == 1)
        }
    }

    @Test func aNightCountsOverlappingSourcesOnceAndStopsAtTheWindow() throws {
        func span(_ fromDay: Int, _ fromHour: Int, _ toDay: Int, _ toHour: Int) -> DateInterval {
            DateInterval(start: date(fromDay, hour: fromHour), end: date(toDay, hour: toHour))
        }
        let asleep = [
            span(9, 23, 10, 3), span(10, 2, 10, 6),  // watch and phone overlap by an hour
            span(10, 14, 10, 15),  // a nap
            span(10, 17, 10, 20),  // only the hour before 18:00 belongs to this day
            span(9, 12, 9, 13),  // the day before
        ]
        #expect(Sleep.hours(asleep: asleep, wakeDay: date(10), calendar: calendar) == 9)
        #expect(Sleep.hours(asleep: asleep, wakeDay: date(12), calendar: calendar) == nil)
        #expect(Coach.sleepText(7) == "7 h")
        #expect(Coach.sleepText(7.5) == "7½ h")
        #expect(Format.sleep(7.34) == "7 h 20 min")
        #expect(Format.sleep(8) == "8 h")
        #expect(Format.sleep(0.55) == "33 min")
    }

    @Test func sleepStaysInAFileOnTheDeviceAndOutOfTheSyncedJournal() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sleep-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let sleep = SleepProvider(url: url)
        sleep.set(6.5, on: date(5), calendar: calendar)
        #expect(try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        sleep.set(8, on: date(6, hour: 23), calendar: calendar)
        #expect(try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Health wins where it has a night and leaves the other days alone.
        sleep.merge([calendar.startOfDay(for: date(5)): 7.25, calendar.startOfDay(for: date(7)): 5], calendar: calendar)
        #expect(sleep.hours(on: date(5, hour: 3), calendar: calendar) == 7.25)
        #expect(sleep.hours(on: date(6), calendar: calendar) == 8)
        sleep.set(nil, on: date(7), calendar: calendar)
        #expect(sleep.hours(on: date(7), calendar: calendar) == nil)

        #expect(!sleep.storageFailed)
        let reopened = SleepProvider(url: url)
        #expect(reopened.nights == ["2026-03-05": 7.25, "2026-03-06": 8])
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Nothing about sleep is a field of the synced day log.
        #expect(!Mirror(reflecting: DayLog(day: date(5))).children.contains { $0.label?.contains("sleep") == true })
        #expect(SleepProvider(url: nil).nights.isEmpty)
    }

    @Test func localSleepDatesSurviveCalendarChangesAndTravel() throws {
        let sleep = SleepProvider(url: nil)
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        sleep.set(7, on: date(29, hour: 0), calendar: buddhist)
        #expect(sleep.nights == ["2026-03-29": 7])
        #expect(sleep.hours(on: date(29, hour: 23), calendar: calendar) == 7)
        var west = calendar
        west.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        #expect(sleep.hours(on: date(29, hour: 0), calendar: west) == nil)
        let localDay = try #require(west.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        #expect(sleep.samples(merging: [], calendar: west) == [DaySample(day: localDay, sleepHours: 7)])
        #expect(sleep.samples(merging: [], calendar: buddhist).first?.day == date(29, hour: 0))
    }

    @Test func unreadableSleepHistoryCannotBeOverwrittenByARefresh() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sleep-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let damaged = Data("{".utf8)
        try damaged.write(to: url)
        let sleep = SleepProvider(url: url)
        sleep.merge([date(5): 6], calendar: calendar)
        #expect(sleep.storageFailed)
        #expect(try Data(contentsOf: url) == damaged)
    }

    @Test func aFailedSleepWriteIsVisibleAndCanRecover() throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }
        let url = parent.appending(path: "sleep.json")
        let sleep = SleepProvider(url: url)
        try Data().write(to: parent)
        sleep.set(7, on: date(1), calendar: calendar)
        #expect(sleep.storageFailed)
        try FileManager.default.removeItem(at: parent)
        sleep.set(6, on: date(2), calendar: calendar)
        #expect(!sleep.storageFailed)
        #expect(SleepProvider(url: url).nights == ["2026-03-01": 7, "2026-03-02": 6])
    }

    @Test func reopeningRepairsAMissingBackupExclusion() throws {
        var url = FileManager.default.temporaryDirectory.appending(path: "sleep-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{}".utf8).write(to: url)
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try url.setResourceValues(values)
        _ = SleepProvider(url: url)
        #expect(try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func nightsJoinTheCheckInsOfTheirDaysForComparison() {
        let sleep = SleepProvider(url: nil)
        sleep.set(7, on: date(5), calendar: calendar)
        sleep.set(6, on: date(9), calendar: calendar)
        let days = sleep.samples(
            merging: [DaySample(day: date(5, hour: 0), mood: 4), DaySample(day: date(6, hour: 0), mood: 2)],
            calendar: calendar
        ).sorted { $0.day < $1.day }
        #expect(days.map(\.sleepHours) == [7, nil, 6])
        #expect(days.map(\.mood) == [4, 2, nil])
        #expect(days.last?.day == calendar.startOfDay(for: date(9)))
    }

    // S19
    @Test func theRudimentsAreFortyAndSkipWhatTheLibraryHas() throws {
        #expect(Rudiments.all.count == 40)
        #expect(Set(Rudiments.all.map { $0.name.lowercased() }).count == 40)
        #expect(Rudiments.all.allSatisfy { !$0.sticking.isEmpty })
        let context = ModelContext(AppContainer.inMemory())
        PracticeStore.addStarterExercises(to: context)
        context.insert(Exercise(name: " flam TAP", category: .technique))
        // The starter set has the single and double stroke rolls, the paradiddle and the flam accent.
        #expect(Rudiments.add(to: context) == 35)
        #expect(Rudiments.add(to: context) == 0)
        let all = try context.fetch(FetchDescriptor<Exercise>())
        let ratamacue = try #require(all.first { $0.name == "Triple ratamacue" })
        #expect(ratamacue.category == .rudiments)
        #expect(ratamacue.notes == "llR llR llR L R L\nrrL rrL rrL R L R")
        #expect(all.first { $0.name == "Flam" }?.notes == "lR  rL")
    }
}

// S20
@MainActor
struct TimingTests {
    private func hits(_ beats: [Double], lateMs: (Int) -> Double = { _ in 0 }, bpm: Double = 120) -> [TimingHit] {
        let msPerBeat = 60_000 / bpm
        return beats.enumerated().map { TimingHit(beat: $0.element + lateMs($0.offset) / msPerBeat, msPerBeat: msPerBeat) }
    }

    @Test func sixteenthsGiveTheOffsetAndTheScatter() throws {
        // Every other hit 15 ms early, the rest 5 ms late: 5 ms ahead on average, 10 either side.
        let played = hits((0..<32).map { Double($0 % 16) / 4 }, lateMs: { $0 % 2 == 0 ? -15 : 5 })
        let result = try #require(Timing.analyse(played))
        #expect(result.grid == 4)
        #expect(result.hits == 32)
        #expect(abs(result.offsetMs + 5) < 0.001)
        #expect(abs(result.spreadMs - 14.826) < 0.001)
        #expect(result.score == 63)
    }

    @Test func tripletsAndSextupletsAreJudgedOnTheirOwnGrid() throws {
        let triplets = try #require(Timing.analyse(hits((0..<24).map { Double($0 % 12) / 3 }), triplets: true))
        #expect(triplets.grid == 3)
        #expect(triplets.score == 100)
        let sextuplets = try #require(Timing.analyse(hits((0..<48).map { Double($0 % 24) / 6 }), triplets: true))
        #expect(sextuplets.grid == 6)
        #expect(sextuplets.score == 100)
        // Clean sixteenths, eighths and quarters stay on the sixteenth grid.
        for step in [0.25, 0.5, 1.0] {
            #expect(Timing.analyse(hits((0..<16).map { Double($0) * step }))?.grid == 4)
        }
    }

    @Test func looseSixteenthsAreNotExcusedByAFinerGrid() throws {
        var random = SeededGenerator(seed: 3)
        let played = hits((0..<200).map { Double($0 % 16) / 4 }, lateMs: { _ in Double.random(in: -30...30, using: &random) })
        let result = try #require(Timing.analyse(played))
        #expect(result.grid == 4)
        #expect(result.score < 50)
    }

    @Test func theGridComesFromTheClickNotFromWhatFitsBest() throws {
        // Sixteenths alternately 25 ms early and late would sit nicely on a sextuplet grid.
        let sloppy = hits((0..<32).map { Double($0 % 16) / 4 }, lateMs: { $0 % 2 == 0 ? -25 : 25 })
        let result = try #require(Timing.analyse(sloppy))
        #expect(result.grid == 4)
        #expect(result.score < 15)
        // Clean triplets with the click on sixteenths are judged as sixteenths, and say so.
        #expect(Timing.analyse(hits((0..<24).map { Double($0 % 12) / 3 }))?.grid == 4)
        #expect(Timing.grid(for: [], triplets: true) == 3)
    }

    @Test func aSteadyPlayerHalfWayBetweenTwoLinesIsStillTight() throws {
        // 62.5 ms is exactly between two sixteenths at 120 BPM.
        let steady = hits((0..<64).map { Double($0 % 16) / 4 }, lateMs: { 62.5 + ($0 % 2 == 0 ? -1 : 1) })
        let result = try #require(Timing.analyse(steady))
        #expect(result.score > 90)
        #expect(abs(abs(result.offsetMs) - 62.5) < 1.5)
        // Every hit is placed on the same side as the offset, none a whole cell away.
        let placed = Timing.deviations(steady, grid: 4, around: result.offsetMs)
        #expect(placed.allSatisfy { abs($0 - result.offsetMs) < 2 })
    }

    @Test func tripletGridUsesTheGapAcrossBarLinesAndTheStrictThreshold() {
        // In a one-beat bar the short gap to the next downbeat changes the median.
        let positions = [0.0, 0.305, 0.61, 0.76, 0.89]
        let played = (0...60).map { index in
            let beat = positions[index % 5]
            return TimingHit(beat: beat, msPerBeat: 500, hostSeconds: (Double(index / 5) + beat) / 2)
        }
        #expect(Timing.grid(for: played, triplets: true) == 6)
        func grid(_ rate: Double) -> Int {
            let hits = (0..<32).map { index in
                TimingHit(beat: 0, msPerBeat: 500, hostSeconds: 1_000_000 + Double(index) / rate / 2)
            }
            return Timing.grid(for: hits, triplets: true)
        }
        #expect(grid(4.49) == 3)
        #expect(grid(4.5) == 3)
        #expect(grid(4.51) == 6)
    }

    @Test func cancellingAndHalfCellPhasesDoNotDependOnBarPosition() throws {
        for start in 0..<16 {
            let beats = (0..<16).map { Double(($0 + start) % 16) / 4 }
            let cancelling = hits(beats, lateMs: { $0.isMultiple(of: 2) ? 0 : 62.5 })
            let result = try #require(Timing.analyse(cancelling))
            #expect(result.score == 0)
            #expect(result.offsetMs == 31.25)
            let half = try #require(Timing.analyse(hits(beats, lateMs: { _ in 62.5 })))
            #expect(half.score == 100)
            #expect(half.offsetMs == 62.5)
        }
    }

    @Test func theSameLatenessAcrossATempoRampIsOneOffsetNotAScatter() throws {
        // Sixteen sixteenths at each tempo from 100 to 160, every hit 60 ms late.
        var ramp: [TimingHit] = []
        for bpm in stride(from: 100.0, through: 160, by: 5) {
            ramp += hits((0..<16).map { Double($0) / 4 }, lateMs: { $0 % 2 == 0 ? 59 : 61 }, bpm: bpm)
        }
        let result = try #require(Timing.analyse(ramp))
        #expect(result.score > 90)
        #expect(abs(result.offsetMs - 60) < 1.5)
        // Two stretches at very different tempos, 20 ms early throughout.
        let two = hits((0..<32).map { Double($0 % 16) / 4 }, lateMs: { _ in -20 }, bpm: 100)
            + hits((0..<32).map { Double($0 % 16) / 4 }, lateMs: { _ in -20 }, bpm: 160)
        let early = try #require(Timing.analyse(two))
        #expect(early.score == 100)
        #expect(abs(early.offsetMs + 20) < 0.001)
        // Loose stays loose across a ramp.
        var random = SeededGenerator(seed: 5)
        var loose: [TimingHit] = []
        for bpm in [100.0, 130, 160] {
            loose += hits((0..<64).map { Double($0 % 16) / 4 }, lateMs: { _ in Double.random(in: -30...30, using: &random) }, bpm: bpm)
        }
        #expect(try #require(Timing.analyse(loose)).score < 50)
    }

    @Test func rampOffsetsBeyondHalfACellNeedClearEvidence() throws {
        let beats = (0..<16).map { Double($0) / 4 }
        for delay in [-60.0, 60.0] {
            let fast = hits(beats, lateMs: { _ in delay }, bpm: 180)
                + hits(beats, lateMs: { _ in delay }, bpm: 240)
            let result = try #require(Timing.analyse(fast))
            #expect(result.score == 100)
            #expect(abs(result.offsetMs - delay) < 0.001)
        }
        // The preceding line is 125 ms away at 120 BPM, 124 ms at 121 BPM.
        // That small difference must not turn two nearly on-time bars into 123 ms early.
        let near = hits(beats, lateMs: { _ in 2 }, bpm: 120)
            + hits(beats, lateMs: { _ in 1 }, bpm: 121)
        #expect(abs(try #require(Timing.analyse(near)).offsetMs - 1.5) < 0.001)
        // At twice the speed both signs are equivalent. Prefer positive on an exact tie.
        let tie = hits(beats, lateMs: { _ in 62.5 }, bpm: 120)
            + hits(beats, lateMs: { _ in 62.5 }, bpm: 240)
        #expect(try #require(Timing.analyse(tie)).offsetMs == 62.5)
    }

    @Test func switchingTheClickToTripletsMidTakeDoesNotRejudgeWhatWasPlayed() {
        let listener = Listener(simulated: false)
        let sloppy = hits((0..<32).map { Double($0 % 16) / 4 }, lateMs: { $0 % 2 == 0 ? -25 : 25 })
        for hit in sloppy { listener.add(hit) }
        let before = listener.result
        #expect((before?.score ?? 100) < 15)
        listener.subdivision = .triplet
        // The straight take is over; the triplets start a new one.
        for hit in hits((0..<4).map { Double($0) / 6 }) { listener.add(hit) }
        #expect(listener.result == nil)
        #expect(listener.hitCount == 4)
    }

    @Test func fifteenHitsAreTooFewAndTheScoreStopsAtZero() {
        #expect(Timing.analyse(hits((0..<15).map { Double($0) / 4 })) == nil)
        #expect(Timing.score(spreadMs: 0) == 100)
        #expect(Timing.score(spreadMs: 10) == 75)
        #expect(Timing.score(spreadMs: 80) == 0)
        #expect(Timing.offsetText(-6.4) == "6 ms ahead")
        #expect(Timing.offsetText(9) == "9 ms behind")
        #expect(Timing.offsetText(-3) == "on the click")
    }

    /// A stick attack: a few milliseconds of noise, then a drum that rings.
    private func drumming(at times: [Double], ring: Double, sampleRate: Double = 48_000, seconds: Double) -> [Float] {
        var random = SeededGenerator(seed: 11)
        var samples = (0..<Int(seconds * sampleRate)).map { _ in Float.random(in: -0.002...0.002, using: &random) }
        for time in times {
            let start = Int(time * sampleRate)
            for index in 0..<Int(ring * 4 * sampleRate) where start + index < samples.count {
                let t = Double(index) / sampleRate
                var value = 0.7 * exp(-t / ring) * sin(2 * .pi * 120 * t)
                if t < 0.003 { value += Double.random(in: -0.5...0.5, using: &random) }
                samples[start + index] = max(-1, min(1, samples[start + index] + Float(value)))
            }
        }
        return samples
    }

    private func onsets(in samples: [Float], chunk: Int, sampleRate: Double = 48_000) -> [Double] {
        var detector = OnsetDetector(sampleRate: sampleRate)
        var found: [Int] = []
        var start = 0
        while start < samples.count {
            let end = min(start + chunk, samples.count)
            samples[start..<end].withUnsafeBufferPointer { found += detector.process($0) }
            start = end
        }
        return found.map { Double($0) / sampleRate }
    }

    @Test func everyHitIsFoundWithinThreeMillisecondsAlsoOverARingingDrum() {
        // Sixteenths at 120 BPM on a drum that rings for well over the gap between hits.
        let times = (0..<24).map { 0.25 + Double($0) * 0.125 }
        let found = onsets(in: drumming(at: times, ring: 0.4, seconds: 4), chunk: 1024)
        #expect(found.count == times.count)
        for (heard, played) in zip(found, times) {
            #expect(abs(heard - played) < 0.003)
        }
    }

    @Test func silenceAndARingAloneAreNotHitsAndChunkingChangesNothing() {
        #expect(onsets(in: drumming(at: [], ring: 0.4, seconds: 2), chunk: 1024).isEmpty)
        // One stroke left to ring for two seconds is one hit.
        #expect(onsets(in: drumming(at: [0.5], ring: 0.5, seconds: 2.5), chunk: 1024).count == 1)
        let samples = drumming(at: [0.3, 0.52, 0.9, 1.4], ring: 0.2, seconds: 2)
        #expect(onsets(in: samples, chunk: 1024) == onsets(in: samples, chunk: 333))
        #expect(onsets(in: samples, chunk: 1024) == onsets(in: samples, chunk: samples.count))
        // A flam's two strokes 20 ms apart count as one hit, 60 ms apart as two.
        #expect(onsets(in: drumming(at: [0.5, 0.52], ring: 0.05, seconds: 1), chunk: 1024).count == 1)
        #expect(onsets(in: drumming(at: [0.5, 0.56], ring: 0.05, seconds: 1), chunk: 1024).count == 2)
    }

    @Test(arguments: [16_000.0, 44_100.0, 48_000.0, 96_000.0])
    func quietSecondStrokeSurvivesChangesOfInputRate(sampleRate: Double) {
        // The same two short 2.5 kHz bursts at every rate, the second half as strong.
        var samples = [Float](repeating: 0, count: Int(sampleRate / 4))
        samples[10] = 0.04 // An isolated spike is not a stroke.
        for (time, strength) in [(0.1, 0.06), (0.16, 0.03)] {
            let start = Int(time * sampleRate)
            for i in 0..<Int(0.004 * sampleRate) {
                samples[start + i] = Float(strength * sin(2 * .pi * 2500 * Double(i) / sampleRate))
            }
        }
        let found = onsets(in: samples, chunk: 333, sampleRate: sampleRate)
        #expect(found.count == 2)
        for (heard, played) in zip(found, [0.1, 0.16]) {
            #expect(abs(heard - played) < 0.003)
        }
    }

    @Test func aHitIsPlacedInTheBarAlsoAfterTheTempoHasStepped() throws {
        // Four beats at 120 BPM, then 132 BPM looping, at 44.1 kHz.
        let fast = 44_100.0 * 60 / 132
        let segments: [(start: AVAudioFramePosition, framesPerBeat: Double, barFrames: AVAudioFramePosition, bpm: Int)] = [
            (0, 22_050, 88_200, 120), (176_400, fast, AVAudioFramePosition((fast * 4).rounded()), 132),
        ]
        let early = try #require(Metronome.pulse(atFrame: 22_050 * 5.25, in: segments))
        #expect(abs(early.beat - 1.25) < 0.0001)
        #expect(early.msPerBeat == 500)
        let late = try #require(Metronome.pulse(atFrame: 176_400 + fast * 6.5, in: segments))
        #expect(abs(late.beat - 2.5) < 0.001)
        #expect(abs(late.msPerBeat - 454.545) < 0.001)
        // After an edit the dead zone starts at the new schedule, not the first hit.
        #expect(Metronome.pulse(atFrame: 13229, in: segments, ignoringFirstFrames: 13230) == nil)
        #expect(Metronome.pulse(atFrame: 44100, in: segments, ignoringFirstFrames: 13230)?.beat == 2)
        #expect(Metronome.pulse(atFrame: -1, in: segments) == nil)
        #expect(Metronome.pulse(atFrame: 10, in: []) == nil)
    }

    @Test func theListenerBuildsATakeFromItsHits() {
        let listener = Listener()
        for index in 0..<15 {
            listener.add(TimingHit(beat: Double(index % 16) / 4, msPerBeat: 500))
        }
        #expect(listener.result == nil)
        #expect(listener.hitCount == 15)
        for index in 15..<64 {
            listener.add(TimingHit(beat: Double(index % 16) / 4 + 0.02, msPerBeat: 500))
        }
        #expect(listener.result?.hits == 64)
        #expect(listener.result?.grid == 4)
        #expect(listener.recent.count == 24)
        #expect(abs((listener.recent.last ?? 0) - 10) < 0.001)
    }

    @Test func theLiveLaneReplotsTheFirstTripletsWhenTheGridIsKnown() {
        let listener = Listener()
        listener.subdivision = .triplet
        for hit in hits((0..<16).map { Double($0 % 12) / 3 }) { listener.add(hit) }
        #expect(listener.result?.grid == 3)
        #expect(listener.recent.count == 16)
        #expect(listener.recent.allSatisfy { abs($0) < 0.001 })
    }

    @Test func justBeforeALoopedBarIsStillEarlyAfterManyBars() throws {
        let frames = 44100.0 * 60 / 131
        let bar = AVAudioFramePosition((frames * 4).rounded())
        let pulse = try #require(Metronome.pulse(
            atFrame: Double(bar * 10000) - 441, in: [(0, frames, bar, 131)]))
        let hit = TimingHit(beat: pulse.beat, msPerBeat: pulse.msPerBeat)
        #expect(abs(Timing.deviations([hit], grid: 4)[0] + 10) < 0.012)
    }

    @Test func theBestTimingOfEachDayMakesTheChart() {
        let id = UUID()
        func entry(_ day: Int, _ timing: Int?, _ exercise: UUID? = nil) -> EntrySample {
            EntrySample(start: date(day), seconds: 60, category: .rudiments, exerciseID: exercise ?? id, name: "x", timing: timing)
        }
        let series = Stats.timingSeries(
            [entry(1, 60), entry(1, 72), entry(2, nil), entry(3, 80), entry(3, 99, UUID())], exerciseID: id, calendar: calendar)
        #expect(series.map(\.bpm) == [72, 80])
    }
}

@MainActor
struct NotationTests {
    /// A drummer playing the pattern round and round, each note `late(note)` ms off.
    private func play(
        _ pattern: RhythmPattern, times: Int, bpm: Double = 120, from beat: Double = 0, at seconds: Double = 50,
        late: (RhythmNote) -> Double = { _ in 0 }
    ) -> [TimingHit] {
        let msPerBeat = 60_000 / bpm
        return (0..<times).flatMap { cycle in
            pattern.notes.map { note in
                let position = beat + Double(cycle) * pattern.length + note.start
                let off = late(note)
                return TimingHit(
                    beat: position.truncatingRemainder(dividingBy: 4) + off / msPerBeat, msPerBeat: msPerBeat,
                    hostSeconds: seconds + (position * msPerBeat + off) / 1000)
            }
        }
    }

    @Test func everyRudimentHasAWrittenRhythm() throws {
        #expect(Rudiments.all.count == 40)
        for rudiment in Rudiments.all {
            let pattern = try #require(Rudiments.pattern(for: rudiment), "\(rudiment.name)")
            #expect(pattern.notes.count > 1, "\(rudiment.name)")
            // Every rudiment fills whole groups, so it can go round against a click.
            let groups = pattern.length / pattern.group
            #expect(abs(groups - groups.rounded()) < 0.001, "\(rudiment.name) is \(pattern.length) beats")
            #expect(pattern.notes.allSatisfy { $0.duration > 0 })
        }
    }

    @Test func denseScoresLeaveRoomForEveryOffTimeLabelAndGrace() throws {
        let roll = try #require(Rudiments.pattern(named: "Seventeen stroke roll"))
        let timing = try #require(NoteTiming.analyse(play(roll, times: 5) { _ in 12 }, pattern: roll))
        let plain = NotationView(pattern: roll).minimumWidth
        let labelled = NotationView(pattern: roll, timing: timing).minimumWidth
        #expect(labelled >= 17 * 30 && labelled > plain)
        let flam = try #require(Rudiments.pattern(named: "Flam paradiddle-diddle"))
        #expect(NotationView(pattern: flam).minimumWidth >= 12 * 18 + 40)
    }

    @Test func pasLeadsTupletsAndRestLengths() throws {
        let four = try #require(Rudiments.pattern(named: "Single stroke four"))
        #expect(four.notes.map(\.hand) == [.right, .left, .right, .left, .right, .left, .right, .left])
        for name in ["Triple stroke roll", "Swiss army triplet"] {
            let pattern = try #require(Rudiments.pattern(named: name))
            #expect(pattern.notes.map(\.duration) == RhythmPattern.values("x*6"))
            #expect(pattern.tupletSize == 3)
        }
        #expect(Rudiments.pattern(named: "Single stroke seven")?.tupletSize == 6)
        for name in ["Ten stroke roll", "Eleven stroke roll"] {
            let pattern = try #require(Rudiments.pattern(named: name))
            #expect(pattern.endsWithRest && pattern.length == 2)
            #expect(pattern.notes.last?.duration == 0.25)
            #expect(pattern.notes.last?.start == 1.25)
            #expect(pattern.notes.last?.isAccent == true)
        }
    }

    @Test func stickingsBecomeHandsGraceNotesAndBuzzes() throws {
        let flam = try #require(Rudiments.pattern(named: "Flam tap"))
        #expect(flam.notes.map(\.hand) == [.right, .right, .left, .left])
        #expect(flam.notes.map(\.graces) == [1, 0, 1, 0])
        #expect(flam.notes.map(\.isAccent) == [true, false, true, false])
        let drag = try #require(Rudiments.pattern(named: "Single drag tap"))
        #expect(drag.notes.map(\.graces) == [2, 0, 2, 0])
        #expect(try #require(Rudiments.pattern(named: "Multiple bounce roll")).notes.allSatisfy(\.isBuzz))
        // The starter set's own name for a rudiment finds the same rhythm.
        #expect(Rudiments.pattern(named: " paradiddle ") == Rudiments.pattern(named: "Single paradiddle"))
        #expect(Rudiments.pattern(named: "Blast beat") == nil)
        #expect(RhythmPattern(sticking: "R L", values: [0.25]) == nil)
        #expect(RhythmPattern.values("s*2 e 0.75 t") == [0.25, 0.25, 0.5, 0.75, 1.0 / 3])
    }

    @Test func aTrailingLeftHandShowsOnEveryLeftNote() throws {
        let pattern = try #require(Rudiments.pattern(named: "Single paradiddle"))
        let hits = play(pattern, times: 8) { $0.hand == .left ? 15 : -2 }
        let timing = try #require(NoteTiming.analyse(hits, pattern: pattern))
        #expect(timing.cycles == 8)
        #expect(timing.notes.map(\.hits) == Array(repeating: 8, count: 8))
        for (note, result) in zip(pattern.notes, timing.notes) {
            #expect(abs(try #require(result.offsetMs) - (note.hand == .left ? 15 : -2)) < 0.01)
        }
        #expect(abs(try #require(timing.leftBehindRightMs) - 17) < 0.01)
        #expect(timing.worst()?.offsetMs.map { Int($0.rounded()) } == 15)
        let centred = timing.centred
        #expect(abs(try #require(centred.leftBehindRightMs) - 17) < 0.01)
        #expect(abs(try #require(centred.rightMs) + 8.5) < 0.01)
    }

    @Test func thePatternStartsWhereTheDrummerStarts() throws {
        // Three beats into the bar, the first note late: it is still note one.
        let pattern = try #require(Rudiments.pattern(named: "Double paradiddle"))
        let hits = play(pattern, times: 6, bpm: 96, from: 3) { $0.id == 0 ? 20 : 0 }
        let timing = try #require(NoteTiming.analyse(hits, pattern: pattern))
        #expect(abs(try #require(timing.notes[0].offsetMs) - 20) < 0.01)
        #expect(timing.notes.dropFirst().allSatisfy { abs($0.offsetMs ?? 99) < 0.01 })
    }

    @Test func rollsAndTripletsKeepTheirNotesApart() throws {
        for name in ["Five stroke roll", "Seventeen stroke roll", "Single ratamacue", "Flam accent", "Flam drag"] {
            let pattern = try #require(Rudiments.pattern(named: name))
            let timing = try #require(NoteTiming.analyse(play(pattern, times: 5, bpm: 80) { _ in 6 }, pattern: pattern))
            #expect(timing.notes.allSatisfy { abs(($0.offsetMs ?? 99) - 6) < 0.01 }, "\(name)")
        }
    }

    @Test func aHitBetweenTwoNotesBelongsToNeither() throws {
        let pattern = try #require(Rudiments.pattern(named: "Single stroke roll"))
        var hits = play(pattern, times: 4)
        // Half-way between two sixteenths at 120 BPM.
        hits.append(TimingHit(beat: 0.125, msPerBeat: 500, hostSeconds: 50 + 0.0625))
        let timing = try #require(NoteTiming.analyse(hits, pattern: pattern))
        #expect(timing.notes.map(\.hits).reduce(0, +) == 32)
    }

    @Test func longHostTimesKeepMidpointsUnassignedAndIgnoreNonfiniteHits() throws {
        let pattern = try #require(Rudiments.pattern(named: "Flam accent"))
        var hits = play(pattern, times: 4, bpm: 97, from: 0.5, at: 900_000)
        let first = try #require(hits.first)
        var middle = first
        middle.hostSeconds = try #require(first.hostSeconds) + first.msPerBeat / 6000
        hits += [middle, TimingHit(beat: 0, msPerBeat: first.msPerBeat, hostSeconds: .infinity)]
        let timing = try #require(NoteTiming.analyse(hits, pattern: pattern))
        #expect(timing.notes.allSatisfy { $0.hits == 4 })
        #expect(NoteTiming.analyse([TimingHit(beat: 0, msPerBeat: 0, hostSeconds: 1)], pattern: pattern) == nil)
    }

    @Test func retainedAnchorKeepsTheLeadAcrossSixThousandHitsAndTempoChanges() throws {
        let pattern = try #require(Rudiments.pattern(named: "Paradiddle-diddle"))
        let hits = play(pattern, times: 1003, from: 1.5) { $0.id == 0 ? -15 : 0 }
        let window = Array(hits.dropLast(2).suffix(6000))
        let timing = try #require(NoteTiming.analyse(window, pattern: pattern, anchor: hits.first))
        #expect(timing.cycles == 1003)
        #expect(abs(try #require(timing.notes[0].offsetMs) + 15) < 0.01)
        let slow = play(pattern, times: 4, bpm: 80, at: 900)
        let fast = play(pattern, times: 4, at: 950) { $0.id == 2 ? 12 : 0 }
        let restarted = try #require(NoteTiming.analyse(window + slow + fast, pattern: pattern, anchor: hits.first))
        #expect(restarted.cycles == 4)
        #expect(restarted.worst()?.note == 2)
    }

    @Test func wirelessDelayDoesNotRotateStickingOrClaimAbsoluteTiming() throws {
        let pattern = try #require(Rudiments.pattern(named: "Paradiddle"))
        let hits = play(pattern, times: 5) { $0.hand == .left ? 136 : 120 }
        let timing = try #require(NoteTiming.analyse(hits, pattern: pattern, reliable: false))
        #expect(timing.isRelative == true)
        #expect(abs(try #require(timing.leftBehindRightMs) - 16) < 0.01)
        #expect(abs(try #require(timing.rightMs) + 8) < 0.01)
        var partial = timing
        partial.notes[0].offsetMs = nil
        let spoken = NotationView(pattern: pattern, timing: partial).spoken
        #expect(spoken.contains("too few hits") && spoken.contains("average") && !spoken.contains("click"))
        let flam = try #require(Rudiments.pattern(named: "Flam"))
        #expect(NotationView(pattern: flam).spoken == "left grace, right, right grace, left")
    }

    @Test func onlyTheStretchAtThePresentTempoIsRead() throws {
        let pattern = try #require(Rudiments.pattern(named: "Single paradiddle"))
        let slow = play(pattern, times: 4, bpm: 100) { _ in 30 }
        let fast = play(pattern, times: 4, bpm: 120, at: 80) { _ in -5 }
        let timing = try #require(NoteTiming.analyse(slow + fast, pattern: pattern))
        #expect(timing.notes.allSatisfy { abs(($0.offsetMs ?? 99) + 5) < 0.01 })
        #expect(timing.cycles == 4)
        // Without clock times there is no telling which note a hit was.
        #expect(NoteTiming.analyse((0..<32).map { TimingHit(beat: Double($0 % 16) / 4, msPerBeat: 500) }, pattern: pattern) == nil)
        // Two hits on a note are too few to say where it sits.
        #expect(NoteTiming.analyse(play(pattern, times: 2), pattern: pattern) == nil)
    }

    @Test func looseWrittenHitsStayLooseAcrossTheGridMidpoint() throws {
        let roll = try #require(Rudiments.pattern(named: "Five stroke roll"))
        let listener = Listener(simulated: true)
        listener.pattern = roll
        // Each group of five moves together. Even the shortest gap is 62.5 ms,
        // and there is a long eighth between the early and late groups.
        for hit in play(roll, times: 8, late: { $0.id < 5 ? -28 : 28 }) { listener.add(hit) }
        let result = try #require(listener.result)
        #expect(result.score < 10)
        #expect(abs(result.offsetMs) < 0.01)
        #expect(listener.recent.allSatisfy { abs(abs($0) - 28) < 0.01 })
        let steady = Listener(simulated: true)
        steady.pattern = roll
        for hit in play(roll, times: 8, late: { $0.id < 5 ? 30 : 32 }) { steady.add(hit) }
        #expect(try #require(steady.result).score > 90)
    }

    @Test func sparsePatternsDoNotRewardUnwrittenSubdivisions() throws {
        let flam = try #require(Rudiments.pattern(named: "Flam"))
        let listener = Listener(simulated: true)
        listener.pattern = flam
        for hit in play(flam, times: 16, from: 0.5, late: { $0.id == 0 ? -60 : 60 }) { listener.add(hit) }
        #expect(try #require(listener.result).score == 0)
    }

    @Test func unnamedExercisesKeepTheClickGridAndLiveOffsets() throws {
        for triplets in [false, true] {
            let listener = Listener(simulated: true)
            listener.pattern = Rudiments.pattern(named: "Linear groove")
            listener.subdivision = triplets ? .triplet : .quarter
            let played = (0..<64).map { index -> TimingHit in
                let place = Double(index) / (triplets ? 3 : 4)
                let beat = place + (index.isMultiple(of: 2) ? -0.05 : 0.05)
                return TimingHit(beat: beat.truncatingRemainder(dividingBy: 4), msPerBeat: 500, hostSeconds: 10 + beat / 2)
            }
            for hit in played { listener.add(hit) }
            let result = try #require(listener.result)
            #expect(result.grid == (triplets ? 3 : 4))
            #expect(result.score == 7)
            #expect(listener.notes == nil)
            #expect(listener.recent.allSatisfy { abs(abs($0) - 25) < 0.01 })
        }
    }

    @Test func perfectWrittenRudimentsScoreAsTightOnTheDefaultClick() throws {
        for rudiment in Rudiments.all {
            let pattern = try #require(Rudiments.pattern(for: rudiment))
            let listener = Listener(simulated: true)
            listener.pattern = pattern
            for hit in play(pattern, times: 8, bpm: 96, from: 0.5, late: { _ in 5 }) { listener.add(hit) }
            let result = try #require(listener.result)
            #expect(result.score == 100, "\(rudiment.name)")
            #expect(abs(result.offsetMs - 5) < 0.001, "\(rudiment.name)")
            #expect(listener.recent.allSatisfy { abs($0 - 5) < 0.001 }, "\(rudiment.name)")
        }
        let hits = Array(repeating: TimingHit(beat: 0, msPerBeat: 0), count: 16)
        #expect(Timing.analyse(hits) == nil)
        #expect(Timing.analyse(hits, notesPerBeat: 0) == nil)
    }

    @Test func theListenerReadsATakeAgainstItsPattern() throws {
        let listener = Listener(simulated: true)
        let pattern = try #require(Rudiments.pattern(named: "Single paradiddle"))
        listener.pattern = pattern
        for hit in play(pattern, times: 6, late: { $0.hand == .left ? 12 : 0 }) { listener.add(hit) }
        let timing = try #require(listener.notes)
        #expect(abs(try #require(timing.leftBehindRightMs) - 12) < 0.01)
    }

    @Test func aCalibrationIsKeptOnlyWhenItIsCleanAndPlausible() throws {
        let name = "calibration-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Calibration.correction(for: "pods", in: defaults) == nil)
        #expect(!Calibration.store(offsetMs: 60, spreadMs: 8, hits: 12, previous: 0, route: "pods", in: defaults))
        #expect(!Calibration.store(offsetMs: 60, spreadMs: 30, hits: 24, previous: 0, route: "pods", in: defaults))
        #expect(!Calibration.store(offsetMs: 280, spreadMs: 8, hits: 24, previous: 0, route: "pods", in: defaults))
        #expect(Calibration.correction(for: "pods", in: defaults) == nil)
        #expect(Calibration.store(offsetMs: 60, spreadMs: 8, hits: 24, previous: 0, route: "pods", in: defaults))
        #expect(Calibration.correction(for: "pods", in: defaults) == 60)
        // A second calibration measures what the first left over.
        #expect(Calibration.store(offsetMs: -5, spreadMs: 8, hits: 24, previous: 60, route: "pods", in: defaults))
        #expect(Calibration.correction(for: "pods", in: defaults) == 55)
        #expect(Calibration.correction(for: "wired", in: defaults) == nil)
        Calibration.clear(route: "pods", in: defaults)
        #expect(Calibration.correction(for: "pods", in: defaults) == nil)
    }

    @Test func aLongDelayIsMeasuredWholeWhenOneHitGoesWithEachClick() throws {
        // 180 ms late at 100 BPM is past a sixteenth, which is 150 ms.
        let hits = (0..<24).map { TimingHit(beat: Double($0 % 4) + 180.0 / 600, msPerBeat: 600) }
        #expect(abs(try #require(Timing.analyse(hits, notesPerBeat: 1)).offsetMs - 180) < 0.01)
        #expect(abs(try #require(Timing.analyse(hits)).offsetMs - 30) < 0.01)
    }

    @Test func theNoteReadingSurvivesAnExport() throws {
        let timing = NoteTiming(
            notes: [NoteResult(note: 0, hits: 9, offsetMs: -4), NoteResult(note: 1, hits: 2, offsetMs: nil)],
            rightMs: -4, leftMs: nil, cycles: 9)
        let decoded = try JSONDecoder().decode(NoteTiming.self, from: JSONEncoder().encode(timing))
        #expect(decoded == timing)
    }
}

@MainActor
struct AdviceTests {
    private func take(_ day: Int, bpm: Int = 120, score: Int, offset: Double? = nil, lag: Double? = nil) -> Take {
        let notes = lag.map { NoteTiming(notes: [], rightMs: 0, leftMs: $0, cycles: 10) }
        return Take(start: date(day), bpm: bpm, score: score, offsetMs: offset, notes: notes)
    }

    @Test func threeTightTakesInARowMoveTheTempoUp() throws {
        let advice = try #require(Coach.advice([take(1, score: 82), take(2, score: 90), take(3, score: 85)], target: 160))
        #expect(advice.move == .raise)
        #expect(advice.bpm == 124)
        #expect(advice.reason == "3 tight takes in a row at 120. Time to move up.")
        // Never past the target.
        let near = try #require(Coach.advice((1...3).map { take($0, bpm: 158, score: 90) }, target: 160))
        #expect(near.bpm == 160)
    }

    @Test func aLooseTakeInBetweenStartsTheCountAgain() throws {
        let advice = try #require(
            Coach.advice([take(1, score: 90), take(2, score: 90), take(3, score: 70), take(4, score: 88)], target: 160))
        #expect(advice.move == .hold)
        #expect(advice.bpm == 120)
        #expect(advice.reason == "1 of 3 tight takes at 120. 2 more and you move up.")
        let none = try #require(Coach.advice([take(1, score: 60)], target: nil))
        #expect(none.reason == "Stay at 120 until 3 takes in a row score 80 or more.")
    }

    @Test func tightTakesAtAnotherTempoDoNotCount() throws {
        let advice = try #require(
            Coach.advice([take(1, bpm: 116, score: 90), take(2, bpm: 116, score: 90), take(3, score: 90)], target: nil))
        #expect(advice.move == .hold)
    }

    @Test func twoLooseTakesInARowDropTheTempo() throws {
        let advice = try #require(Coach.advice([take(1, score: 90), take(2, score: 50), take(3, score: 40)], target: 160))
        #expect(advice.move == .lower)
        #expect(advice.bpm == 112)
        #expect(advice.reason == "Two loose takes in a row at 120. Get it even at 112 first.")
        // One bad take is not a reason to slow down.
        #expect(Coach.advice([take(1, score: 90), take(2, score: 40)], target: 160)?.move == .hold)
    }

    @Test func tempoAdviceRespectsClickAndTargetLimits() throws {
        let high = try #require(Coach.advice((1...3).map { take($0, bpm: 300, score: 80) }, target: nil))
        #expect(high.move == .hold && high.bpm == 300)
        let low = try #require(Coach.advice((1...2).map { take($0, bpm: 30, score: 54) }, target: nil))
        #expect(low.move == .hold && low.bpm == 30)
        let near = try #require(Coach.advice([take(1, score: 90)], target: 120))
        #expect(!near.reason.contains("move up"))
        let above = try #require(Coach.advice((1...3).map { take($0, score: 90) }, target: 110))
        #expect(above.reason.contains("above your target"))
    }

    @Test func scoreRemembersTheMeasuredTempoAndFlagsRamps() throws {
        let slow = Array(repeating: TimingHit(beat: 0, msPerBeat: 600), count: 16)
        let fast = Array(repeating: TimingHit(beat: 0, msPerBeat: 500), count: 16)
        #expect(Timing.analyse(slow)?.bpm == 100)
        #expect(Timing.analyse(slow + fast)?.bpm == 0)
    }

    @Test func tightAtTheTargetSaysSo() throws {
        let advice = try #require(Coach.advice((1...3).map { take($0, bpm: 160, score: 90) }, target: 160))
        #expect(advice.move == .atTarget)
        #expect(advice.bpm == 160)
        #expect(Coach.advice([], target: 160) == nil)
    }

    @Test func aHandThatTrailsTwiceIsTheThingToWorkOn() throws {
        let advice = try #require(Coach.advice([take(1, score: 70, lag: 14), take(2, score: 72, lag: 10)], target: nil))
        #expect(advice.focus == "Your left hand lands 12 ms after your right. Start the pattern with the left for a few minutes.")
        let right = try #require(Coach.advice([take(1, score: 70, lag: -9), take(2, score: 72, lag: -11)], target: nil))
        #expect(right.focus?.hasPrefix("Your right hand lands 10 ms after your left.") == true)
        // Once is chance, and so is a small or changing difference.
        #expect(Coach.advice([take(1, score: 70), take(2, score: 72, lag: 14)], target: nil)?.focus == nil)
        #expect(Coach.advice([take(1, score: 70, lag: -14), take(2, score: 72, lag: 14)], target: nil)?.focus == nil)
        #expect(Coach.advice([take(1, score: 70, lag: 5), take(2, score: 72, lag: 14)], target: nil)?.focus == nil)
    }

    @Test func aNoteThatIsOutTwiceIsNamed() throws {
        let pattern = try #require(Rudiments.pattern(named: "Single paradiddle"))
        func read(_ third: Double) -> NoteTiming {
            NoteTiming(
                notes: pattern.notes.map { NoteResult(note: $0.id, hits: 9, offsetMs: $0.id == 3 ? third : 1) },
                rightMs: 3, leftMs: 1, cycles: 9)
        }
        var takes = [18.0, 22].enumerated().map {
            Take(start: date($0.offset + 1), bpm: 120, score: 70, offsetMs: 2, notes: read($0.element))
        }
        takes[1].notes?.notes[5].offsetMs = -33
        #expect(Coach.advice(takes, target: nil, pattern: pattern)?.focus
            == "Note 4 of 8, a right, comes 22 ms late. Play it alone with the note before it.")
    }

    @Test func sittingAheadOfTheClickTwiceIsSaid() throws {
        let ahead = try #require(Coach.advice([take(1, score: 70, offset: -16), take(2, score: 70, offset: -14)], target: nil))
        #expect(ahead.focus == "You sit 15 ms ahead of the click. Let it lead and lay back on it.")
        #expect(Coach.advice([take(1, score: 70, offset: -16), take(2, score: 70, offset: 14)], target: nil)?.focus == nil)
        #expect(Coach.advice([take(1, score: 70, offset: -16), take(2, score: 70)], target: nil)?.focus == nil)
    }
}
