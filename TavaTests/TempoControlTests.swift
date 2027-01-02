import AVFoundation
import Foundation
import Testing

@testable import Tava

/// S30: the arithmetic behind the tempo dial, its buttons, the typed number and the
/// subdivision row.
@MainActor
struct TempoControlTests {
    private func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// Turns from `start` through `degrees` in steps a finger could make.
    private func turned(from bpm: Int, by degrees: Double, startingAt start: Double = -90) -> Int {
        var turn = TempoTurn(from: bpm, at: radians(start))
        var result = bpm
        let steps = max(1, Int(abs(degrees) / 7))
        for step in 1...steps {
            var angle = start + degrees * Double(step) / Double(steps)
            // What atan2 reports: between minus and plus half a turn.
            angle = (angle + 180).truncatingRemainder(dividingBy: 360)
            if angle < 0 { angle += 360 }
            result = turn.move(to: radians(angle - 180))
        }
        return result
    }

    @Test func aTapMovesOneAndAHoldGoesToTheNextTen() {
        #expect(TempoStep.tapped(123, up: true) == 124)
        #expect(TempoStep.tapped(123, up: false) == 122)
        #expect(TempoStep.tapped(120, up: true, by: 2) == 122)
        #expect(TempoStep.held(123, up: true) == 130)
        #expect(TempoStep.held(130, up: true) == 140)
        #expect(TempoStep.held(123, up: false) == 120)
        #expect(TempoStep.held(120, up: false) == 110)
        #expect(TempoStep.held(129, up: false) == 120)
        #expect(TempoStep.held(121, up: true) == 130)
    }

    @Test func stepsStopAtTheEndsOfTheRange() {
        #expect(TempoStep.tapped(300, up: true) == 300)
        #expect(TempoStep.tapped(30, up: false) == 30)
        #expect(TempoStep.held(295, up: true) == 300)
        #expect(TempoStep.held(300, up: true) == 300)
        #expect(TempoStep.held(34, up: false) == 30)
        #expect(TempoStep.held(30, up: false) == 30)
    }

    @Test func aHeldButtonWalksTheTens() {
        var bpm = 123
        var passed: [Int] = []
        for _ in 0..<4 {
            bpm = TempoStep.held(bpm, up: true)
            passed.append(bpm)
        }
        #expect(passed == [130, 140, 150, 160])
    }

    @Test func aQuarterTurnClockwiseIsAboutTwentyTwo() {
        let faster = turned(from: 120, by: 90)
        #expect(faster == 142 || faster == 143)
        let slower = turned(from: 120, by: -90)
        #expect(slower == 97 || slower == 98)
        #expect(turned(from: 120, by: 4) == 121)
        #expect(turned(from: 120, by: -4) == 119)
        #expect(turned(from: 120, by: 1) == 120)
    }

    @Test func aTurnCarriesOnPastTheSeamOfTheCircle() {
        // From nine o'clock on through twelve, where atan2 jumps from plus to minus.
        #expect(turned(from: 100, by: 180, startingAt: 170) == 145)
        #expect(turned(from: 100, by: -180, startingAt: -170) == 55)
        // More than a whole turn.
        #expect(turned(from: 60, by: 540) == 195)
    }

    @Test func theDialStopsAtTheEndsAndAnswersAtOnceOnTheWayBack() {
        var turn = TempoTurn(from: 295, at: radians(0))
        #expect(turn.move(to: radians(90)) == 300)
        #expect(turn.move(to: radians(170)) == 300)
        // Eight degrees back is two BPM down, with no overshoot to unwind first.
        #expect(turn.move(to: radians(162)) == 298)

        var low = TempoTurn(from: 32, at: radians(0))
        #expect(low.move(to: radians(-120)) == 30)
        #expect(low.move(to: radians(-112)) == 32)
    }

    @Test func crossingTheMiddleDoesNotSpinTheDial() {
        var turn = TempoTurn(from: 120, at: radians(-90))
        // The finger goes through the centre and comes out on the other side.
        turn.skipCentre()
        #expect(turn.move(to: radians(90)) == 120)
        #expect(turn.move(to: radians(98)) == 122)
    }

    @Test func theAngleGrowsClockwiseOnScreen() {
        let centre = CGPoint(x: 100, y: 100)
        let top = TempoTurn.angle(of: CGPoint(x: 100, y: 0), around: centre)
        let right = TempoTurn.angle(of: CGPoint(x: 200, y: 100), around: centre)
        let bottom = TempoTurn.angle(of: CGPoint(x: 100, y: 200), around: centre)
        #expect(top < right && right < bottom)
        var turn = TempoTurn(from: 120, at: top)
        #expect(turn.move(to: right) > 120)
    }

    @Test func aTypedTempoIsBroughtInsideTheRange() {
        #expect(TempoEntry.bpm(from: "120") == 120)
        #expect(TempoEntry.bpm(from: "999") == 300)
        #expect(TempoEntry.bpm(from: "301") == 300)
        #expect(TempoEntry.bpm(from: "7") == 30)
        #expect(TempoEntry.bpm(from: "0") == 30)
        #expect(TempoEntry.bpm(from: "029") == 30)
        #expect(TempoEntry.bpm(from: "30") == 30)
        #expect(TempoEntry.bpm(from: "300") == 300)
        #expect(TempoEntry.bpm(from: "") == nil)
        #expect(TempoEntry.bpm(from: "abc") == nil)
        #expect(TempoEntry.bpm(from: "12a") == 30)
        #expect(TempoEntry.bpm(from: " 96 ") == 96)
        #expect(TempoEntry.bpm(from: "-90") == 90)
        // A fourth digit is not taken, so a slip cannot turn 120 into 1200.
        #expect(TempoEntry.digits("12045") == "120")
        #expect(TempoEntry.digits("1x2 0") == "120")
        // Digits of other scripts are not read as a tempo the field cannot show.
        #expect(TempoEntry.bpm(from: "١٢٠") == nil)
    }

    @Test func aWheelMovesOneForANotchAndATrackpadByDistance() {
        var wheel = TempoScroll()
        #expect(wheel.steps(for: 1, precise: false) == 1)
        #expect(wheel.steps(for: -3, precise: false) == -3)
        #expect(wheel.steps(for: 0.1, precise: false) == 1)
        #expect(wheel.steps(for: 0, precise: false) == 0)

        var trackpad = TempoScroll()
        #expect(trackpad.steps(for: 2, precise: true) == 0)
        #expect(trackpad.steps(for: 2, precise: true) == 0)
        #expect(trackpad.steps(for: 2, precise: true) == 1)
        #expect(trackpad.steps(for: 30, precise: true) == 5)
        #expect(trackpad.steps(for: -13, precise: true) == -2)
        // What was left over counts towards the next BPM down.
        #expect(trackpad.steps(for: -5, precise: true) == -1)
    }

    @Test func tappingTheChosenSubdivisionGoesBackToBeats() {
        #expect(Subdivision.quarter.tapped(.triplet) == .triplet)
        #expect(Subdivision.triplet.tapped(.triplet) == .quarter)
        #expect(Subdivision.triplet.tapped(.sixteenth) == .sixteenth)
        #expect(Subdivision.quarter.tapped(.quarter) == .quarter)
    }

    @Test func aTurnThroughTwentyTemposHandsOnOne() async throws {
        let settle = TempoSettle()
        var handed: [Int] = []
        for bpm in 101...120 {
            settle.propose(bpm, rest: .milliseconds(20)) { handed.append($0) }
            #expect(settle.pending == bpm)
        }
        #expect(handed.isEmpty)
        settle.finish()
        #expect(handed == [120])
        #expect(settle.pending == nil)
        // The rest that was waiting does not hand it on a second time.
        try await Task.sleep(for: .milliseconds(60))
        #expect(handed == [120])
        settle.finish()
        #expect(handed == [120])
    }

    @Test func aTempoAtRestIsHandedOnByItself() async throws {
        let settle = TempoSettle()
        var handed: [Int] = []
        settle.propose(96, rest: .milliseconds(20)) { handed.append($0) }
        settle.propose(97, rest: .milliseconds(20)) { handed.append($0) }
        // Other tests share the main actor, so wait for the rest and not for a fixed time.
        for _ in 0..<500 where handed.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(handed == [97])
        #expect(settle.pending == nil)
    }

    @Test func aHeldButtonHandsOnOnlyWhenLetGo() async throws {
        let settle = TempoSettle()
        var handed: [Int] = []
        settle.propose(130, rest: nil) { handed.append($0) }
        settle.propose(140, rest: nil) { handed.append($0) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(handed.isEmpty && settle.pending == 140)
        settle.finish()
        #expect(handed == [140])
    }

    @Test func anotherWayOfSettingTheTempoDropsWhatWasMoving() async throws {
        let settle = TempoSettle()
        var handed: [Int] = []
        settle.propose(130, rest: .milliseconds(20)) { handed.append($0) }
        settle.cancel()
        try await Task.sleep(for: .milliseconds(60))
        #expect(handed.isEmpty && settle.pending == nil)
    }

    private func offlineClick() throws -> Metronome {
        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        return Metronome(defaults: UserDefaults(suiteName: "TempoControlTests-\(UUID())")!, engine: engine)
    }

    @Test func laterTempoChoicesSupersedeAnUnsettledDial() throws {
        let click = try offlineClick()
        click.setBPM(100)
        let dial = TempoSettle()
        func turn() {
            click.trackDial(dial)
            dial.propose(150, rest: nil) { click.setBPM($0) }
        }
        let now = Date.now
        turn()
        _ = click.tapTempo(now: now)
        dial.finish()
        #expect(click.bpm == 100)
        turn()
        _ = click.tapTempo(now: now.addingTimeInterval(0.5))
        dial.finish()
        #expect(click.bpm == 120)
        turn()
        click.setBPM(120)
        dial.finish()
        #expect(click.bpm == 120)
        turn()
        click.startTrainer(to: 140, step: 5, bars: 4)
        defer { click.stop() }
        dial.finish()
        #expect(click.trainer?.target == 140)
        #expect(click.bpm == 120)
        turn()
        click.trackDial(TempoSettle())
        #expect(dial.pending == nil)
        turn()
        dial.finish()
        #expect(click.bpm == 150 && click.trainer == nil)
    }

    /// Acceptance 6: with the click playing, a turn schedules it afresh once.
    @Test func theClickIsScheduledOnceForATurn() throws {
        let metronome = try offlineClick()
        metronome.setBPM(100)
        let settle = TempoSettle()
        var turn = TempoTurn(from: metronome.bpm, at: radians(-90))
        metronome.start()
        defer { metronome.stop() }
        try #require(metronome.isPlaying)
        let before = metronome.scheduleCount
        for degrees in stride(from: -86.0, through: -10, by: 4) {
            let bpm = turn.move(to: radians(degrees))
            settle.propose(bpm, rest: nil) {
                metronome.setBPM($0)
            }
        }
        #expect(metronome.bpm == 100)
        settle.finish()
        #expect(metronome.bpm == 120)
        #expect(metronome.scheduleCount == before + 1)
    }
}
